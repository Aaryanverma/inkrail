import CommonCrypto
import CryptoKit
import Foundation
import ImageIO
import InkrailCore

extension Bundle {
    static let module = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1])
        .appendingPathComponent("FixtureResources.bundle"))!
}

@main private enum InteractiveLetterCheck {
    private struct Fixtures: Decodable {
        struct Letter: Decodable {
            let name, text: String
            let formatting: [TextFormatRun]
            let seal: LetterSeal
            let expectedWriting: [[String]]
            let expectedMark: String

            var page: Page { Page(text: text, formatting: formatting) }

            func check(_ html: String) {
                let sheets = html.components(separatedBy: #"<div class="writing">"#).dropFirst()
                precondition(sheets.count == expectedWriting.count, name)
                for (sheet, lines) in zip(sheets, expectedWriting) {
                    precondition(sheet.hasPrefix(lines.joined() + "</div>"), name)
                }
                precondition(html.components(separatedBy: expectedMark).count - 1 == 3, name)
            }
        }

        struct InvalidTemplate: Decodable {
            let name, token, replacement: String
        }

        let settings: WritingPreferences
        let polaroid: Polaroid
        let letters: [Letter]
        let invalidTemplates: [InvalidTemplate]
    }

    private static func checkInvalidTemplates(_ fixtures: Fixtures) throws {
        let url = Bundle.module.url(forResource: "InteractiveLetter", withExtension: "html")!
        let template = try String(contentsOf: url, encoding: .utf8)
        let letter = fixtures.letters[0]
        for invalid in fixtures.invalidTemplates {
            let source = template.replacingOccurrences(of: invalid.token, with: invalid.replacement)
            do {
                _ = try InteractiveLetterExport.render(source, for: letter.page, preferences: fixtures.settings,
                                                       seal: letter.seal)
                preconditionFailure(invalid.name)
            } catch CocoaError.fileReadCorruptFile {}
        }
    }

    private struct EncryptedLetter: Decodable {
        let version: Int
        let salt: Data
        let iv: Data
        var ciphertext: Data

        static func read(from html: String) throws -> Self {
            let start = html.range(of: #"<script\b[^>]*\bid="encrypted-letter"[^>]*>"#, options: .regularExpression)!.upperBound
            let end = html.range(of: "</script>", range: start..<html.endIndex)!.lowerBound
            return try JSONDecoder().decode(Self.self, from: Data(html[start..<end].utf8))
        }

        // Independently consume the public v1 envelope, including the Web Crypto GCM tag layout.
        func open(with password: String) throws -> Data {
            precondition(version == 1 && salt.count == 16 && iv.count == 12 && ciphertext.count > 16)
            let input = password.utf8.map { CChar(bitPattern: $0) }
            var key = [UInt8](repeating: 0, count: 32)
            let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), input, input.count,
                                              Array(salt), salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                              600_000, &key, key.count)
            precondition(status == kCCSuccess)
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv),
                                            ciphertext: ciphertext.dropLast(16), tag: ciphertext.suffix(16))
            return try AES.GCM.open(box, using: SymmetricKey(data: key))
        }
    }

    private static func checkAuthenticationFails(_ envelope: EncryptedLetter, password: String) throws {
        do {
            _ = try envelope.open(with: password)
            preconditionFailure("Invalid credentials or a modified letter must fail authentication.")
        } catch CryptoKitError.authenticationFailure {}
    }

    private static func checkEffect(_ effect: LetterEffect, in html: String) {
        let pattern = #"<html\b[^>]*\bdata-effect="\#(effect.rawValue)""#
        precondition(html.range(of: pattern, options: .regularExpression) != nil, "Missing letter effect \(effect)")
    }

    private static func checkReaderLetter(_ page: Page, preferences: WritingPreferences, seal: LetterSeal,
                                          options: InteractiveLetterOptions) throws -> InteractiveLetterExport.ReaderLetter {
        let letter = try InteractiveLetterExport.readerLetter(for: page, preferences: preferences, seal: seal, options: options)
        precondition(letter.seal == seal, "The card must use the exact stamp selected at export.")
        let prefix = options.password == nil ? "v1." : "p1."
        precondition(letter.link.hasPrefix("https://aaryanverma.github.io/inkrail/reader/#" + prefix))
        precondition(letter.file == "inkrail:" + letter.fragment && letter.linkLength == letter.link.utf8.count)
        let encoded = letter.fragment.dropFirst(prefix.count)
        precondition(encoded.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
        let base64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            + String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        var bytes = Data(base64Encoded: base64)!
        if let password = options.password {
            let envelope = EncryptedLetter(version: 1, salt: bytes.prefix(16), iv: bytes[16..<28],
                                           ciphertext: bytes.dropFirst(28))
            try checkAuthenticationFails(envelope, password: password + " ")
            bytes = try envelope.open(with: password)
        }
        // This producer uses a fixed gzip header. Decode the inner deflate
        // stream with Foundation, independently of the zlib encoder.
        precondition(bytes.starts(with: [0x1f, 0x8b, 8, 0]))
        let json = try (bytes.dropFirst(10).dropLast(8) as NSData).decompressed(using: .zlib) as Data
        let text = String(decoding: json, as: UTF8.self)
        precondition(!text.contains(page.id.uuidString) && !text.contains("privateTitle") && !text.contains("data:font/"))
        if let title = page.privateTitle { precondition(!text.contains(title)) }
        let data = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        let settings = data["settings"] as! [String: Any]
        let wax = settings["seal"] as! [String: String]
        precondition(data["body"] as? String == InteractiveLetterExport.body(for: page))
        precondition(data["effect"] as? String == options.effect.rawValue && data["mac"] as? Bool == true)
        precondition(data["fanPhotos"] as? Bool == (options.fanPhotos && page.polaroids.count > 1))
        precondition(settings["writingFont"] as? String == preferences.writingFont.rawValue)
        precondition(wax == ["text": seal.text, "shape": seal.shape.rawValue, "color": seal.color.rawValue])
        precondition(data["emblemPNG"] as? String == seal.emblemPNG?.base64EncodedString())
        return letter
    }

    private static func checkReaderLimits() {
        typealias Reader = InteractiveLetterExport.ReaderLetter
        func link(length: Int) -> Reader {
            Reader(fragment: String(repeating: "A", count: length - Reader.address.utf8.count - 1), seal: LetterSeal())
        }
        precondition(!link(length: 2_000).suggestFile && link(length: 2_001).suggestFile)
        precondition(link(length: 1_900_000).canCopy && !link(length: 1_900_001).canCopy)
    }

    // Inspect the visible stamp independently of the QR and embedded packet.
    private static func sealPixels(_ card: LetterQRCard) -> Data {
        let source = CGImageSourceCreateWithData(card.png as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        precondition(image.width == 2048 && image.height == 3072)
        let stamp = image.cropping(to: CGRect(x: 920, y: 1024, width: 208, height: 160))!
        let context = CGContext(data: nil, width: 52, height: 40, bitsPerComponent: 8, bytesPerRow: 208,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(stamp, in: CGRect(x: 0, y: 0, width: 52, height: 40))
        return Data(bytes: context.data!, count: 208 * 40)
    }

    private static func checkStationery() throws {
        let preferences = WritingPreferences()
        let grainURL = Bundle.module.url(forResource: "paper-grain", withExtension: "webp")!
        let grain = try Data(contentsOf: grainURL).base64EncodedString()
        let makerURL = Bundle.module.url(forResource: "maker-mark", withExtension: "png")!
        let maker = try Data(contentsOf: makerURL).base64EncodedString()
        for shape in SealShape.allCases {
            for color in SealColor.allCases {
                let seal = LetterSeal(shape: shape, color: color)
                let html = try InteractiveLetterExport.html(for: Page(text: "Hello"), preferences: preferences, seal: seal)
                precondition(html.utf8.count < 650_000, "A short default letter should stay under 650 KB.")
                let name = "letter-seal-\(shape.rawValue)-\(color.rawValue)"
                let waxURL = Bundle.module.url(forResource: name, withExtension: "png")!
                let wax = try Data(contentsOf: waxURL).base64EncodedString()
                // Embed the chosen wax, maker's mark and grain just once each.
                let png = html.components(separatedBy: "data:image/png;base64,")
                let webp = html.components(separatedBy: "data:image/webp;base64,")
                precondition(png.count == 3 && png[1].hasPrefix(wax + "\"") && png[2].hasPrefix(maker + "\""),
                             "Expected \(name).png and maker-mark.png")
                precondition(webp.count == 2 && webp[1].hasPrefix(grain + "\""), "Embed the paper grain once.")
            }
        }
    }

    @MainActor static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("interactive-letter.json")
        let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
        try checkInvalidTemplates(fixtures)
        try checkStationery()
        checkReaderLimits()
        var preferences = fixtures.settings
        for letter in fixtures.letters.dropFirst() {
            try letter.check(InteractiveLetterExport.html(for: letter.page, preferences: preferences, seal: letter.seal))
        }
        // Reuse the first golden letter for the WebKit reader and font checks.
        let sample = fixtures.letters[0]
        let seal = sample.seal
        var page = sample.page
        page.setPrivateTitle("private library label 728")
        let html = try InteractiveLetterExport.html(for: page, preferences: preferences, seal: seal)
        sample.check(html)
        checkEffect(.none, in: html)
        precondition(html.contains("data:font/woff2") && !html.contains("__INKRAIL_FONT_CSS__"))
        precondition(!html.contains(page.privateTitle!) && !html.contains(page.id.uuidString))
        precondition(html.contains("data:image/png;base64,") && html.contains("# literal"))
        precondition(!html.contains("__INKRAIL_WAX__") && !html.contains("__INKRAIL_GRAIN__"))
        precondition(html.contains("&lt;/script&gt; &amp; ✉️"), "The inscription must also be readable without JavaScript.")
        let recordingURL = Bundle.module.url(forResource: "letter-opening", withExtension: "mp3")!
        let recording = try Data(contentsOf: recordingURL)
        let encoded = recording.base64EncodedString()
        precondition(!recording.isEmpty && html.components(separatedBy: encoded).count == 2 &&
                     html.contains(#"<script type="application/octet-stream" id="opening-sound">\#(encoded)</script>"#) &&
                     !html.contains("<audio"), "Embed one opening track for JavaScript without a visible player.")

        // An inscription can contain end-tag text. It must round-trip in the JSON
        // data block without ever being parsed as an HTML end tag.
        let dataStart = html.range(of: #"<script\b[^>]*\btype=["']application/json["'][^>]*>"#,
                                   options: [.regularExpression, .caseInsensitive])!.upperBound
        let dataEnd = html.range(of: "</script>", range: dataStart..<html.endIndex)!.lowerBound
        let json = try JSONSerialization.jsonObject(with: Data(html[dataStart..<dataEnd].utf8)) as! [String: Any]
        let wax = json["seal"] as! [String: String]
        precondition(wax == ["text": seal.text, "shape": "scalloped", "color": "plum"])
        precondition(json["paper"] as? String == "cream" && json["marginStyle"] as? String == "botanical")
        try html.write(to: directory.appendingPathComponent("formatting-check.html"), atomically: true, encoding: .utf8)
        let link = try checkReaderLetter(page, preferences: preferences, seal: seal, options: .init(effect: .snow, password: nil))
        precondition(!link.suggestFile && link.canCopy)
        try link.link.write(to: directory.appendingPathComponent("reader-link.txt"), atomically: true, encoding: .utf8)
        let linkCard = try await LetterQRCard(link)
        precondition(linkCard.direct == true && linkCard.png.range(of: Data(link.file.utf8)) != nil)
        try linkCard.png.write(to: directory.appendingPathComponent("reader-link.png"))


        for style in PaperEmbossing.allCases {
            var test = preferences
            test.paperEmbossing = style
            test.embossingDepth = 0.35
            let letter = try InteractiveLetterExport.html(for: page, preferences: test, seal: seal)
            let opacity = style == .none ? 0 : pow(0.35, 0.72)
            precondition(letter.contains("--mark-alpha:\(opacity);"))
            precondition(letter.contains("--maker-mark:none") == (style != .makerMark))
            precondition(letter.contains("id='motif' d='M") == (style != .makerMark && style != .none))
            try letter.write(to: directory.appendingPathComponent("emboss-\(style.rawValue).html"), atomically: true, encoding: .utf8)
            test.embossingDepth = 0
            let plain = try InteractiveLetterExport.html(for: page, preferences: test, seal: seal)
            precondition(plain.contains(#"data-emboss="none""#) && plain.contains("--maker-mark:none") &&
                         plain.contains("id='motif' d=''"), "Zero relief should leave the sheet unmarked.")
        }

        var multi = page
        let photo = fixtures.polaroid
        let photos = Page(polaroids: [photo, photo.withCaption("")])
        multi.sheets = [page, Page(text: "~~~\n# literal 🐦"), Page(), Page(markdown: "# Closing\n*Until tomorrow*"), photos]
        let pages = try InteractiveLetterExport.html(for: multi, preferences: preferences, seal: seal, effect: .fireworks)
        checkEffect(.fireworks, in: pages)
        let sheets = pages.components(separatedBy: #"<section class="sheet""#)
        precondition(sheets.count == 6 && sheets[1].contains("<strong>Zoë</strong>") && sheets[2].contains("# literal 🐦"))
        precondition(sheets[3].contains(#"<div class="writing"></div>"#) && sheets[4].contains(#"<h1 dir="auto">Closing</h1>"#))
        precondition(sheets[4].contains("<em>Until tomorrow</em>") && sheets[5].contains(#"id="signature-seal""#))
        let jpeg = "data:image/jpeg;base64," + photo.jpeg.base64EncodedString()
        precondition(pages.components(separatedBy: jpeg).count == 3 && sheets[5].components(separatedBy: jpeg).count == 3)
        precondition(sheets[5].contains(#"<figcaption dir="auto">May &lt;/script&gt; &amp; __INKRAIL_WAX__</figcaption>"#))
        precondition(pages.components(separatedBy: #"id="signature-seal""#).count == 2 && !pages.contains(Page.sheetSeparator))
        let fan = #"<script id="photo-fan">"#
        let viewer = #"<dialog id="photo-viewer""#
        let single = try InteractiveLetterExport.html(for: Page(polaroids: [photo]), preferences: preferences,
                                                      seal: seal, fanPhotos: true)
        precondition(!html.contains(viewer) && single.contains(viewer) && pages.contains(viewer))
        precondition(single.components(separatedBy: jpeg).count == 2, "The viewer must reuse the original print.")
        try single.write(to: directory.appendingPathComponent("single-photo.html"), atomically: true, encoding: .utf8)
        precondition(!html.contains(fan) && !single.contains(fan))
        precondition(pages.components(separatedBy: fan).count == 2, "Multiple photos fan out by default.")
        let inline = try InteractiveLetterExport.html(for: multi, preferences: preferences, seal: seal,
                                                      effect: .fireworks, fanPhotos: false)
        precondition(!inline.contains(fan) && inline.contains(viewer) && inline.components(separatedBy: jpeg).count == 3)
        checkEffect(.fireworks, in: inline)
        try pages.write(to: directory.appendingPathComponent("pages-check.html"), atomically: true, encoding: .utf8)

        let snapshots = try [("rainy-window", "Sunday rain"), ("rain-study", "Your desk"),
                             ("fireplace", "The last log"), ("hearth-study", "A quiet evening")].map { name, caption in
            let url = Bundle.module.url(forResource: "desk-" + name, withExtension: "png")!
            return try PolaroidPhoto.load(from: url).withCaption(caption)
        }
        let keepsake = Page(text: "Dear Mira,\n\nRemember that Sunday when the rain washed out the road? We stayed by the fire and finished the whole book aloud.\n\nI found these tucked inside the cover.\n\nA.", polaroids: snapshots)
        let album = try InteractiveLetterExport.html(for: keepsake, preferences: preferences,
                                                     seal: LetterSeal(text: "A", color: .forest))
        try album.write(to: directory.appendingPathComponent("Sunday rain.html"), atomically: true, encoding: .utf8)
        let prints = try checkReaderLetter(keepsake, preferences: preferences, seal: LetterSeal(text: "A", color: .forest),
                                           options: .init(effect: .none, password: nil, fanPhotos: false))
        precondition(prints.suggestFile)
        try prints.file.write(to: directory.appendingPathComponent("reader-photos.inkrail"), atomically: true, encoding: .utf8)
        let printsCard = try await LetterQRCard(prints)
        precondition(printsCard.direct == false && printsCard.png.range(of: Data(prints.file.utf8)) != nil)
        try printsCard.png.write(to: directory.appendingPathComponent("reader-photos.png"))


        let snowy = try InteractiveLetterExport.html(for: page, preferences: preferences, seal: seal, effect: .snow)
        checkEffect(.snow, in: snowy)
        try snowy.write(to: directory.appendingPathComponent("snow-check.html"), atomically: true, encoding: .utf8)

        let portable: [WritingFont: String] = [
            .courier: "CourierPrime-Regular", .courierNew: "Cousine-Regular", .menlo: "IBMPlexMono-Regular",
            .monaco: "Inconsolata", .georgia: "Gelasio", .americanTypewriter: "RobotoSerif",
            .typewriterLight: "RobotoSerif", .typewriterCondensed: "RobotoSerif"
        ]
        let sealFace = try Data(contentsOf: Bundle.module.url(forResource: "CinzelDecorative-Bold", withExtension: "woff2")!)
        for font in WritingFont.allCases {
            var style = preferences
            style.writingFont = font
            let letter = try InteractiveLetterExport.html(for: page, preferences: style, seal: seal, effect: .butterflies)
            checkEffect(.butterflies, in: letter)
            let url = Bundle.module.url(forResource: font.handwritingResource ?? portable[font], withExtension: "woff2")!
            let bytes = try Data(contentsOf: url)
            let parts = letter.components(separatedBy: "data:font/woff2;base64,")
            let hasBoldFile = [.courier, .courierNew, .menlo].contains(font)
            precondition(bytes.starts(with: "wOF2".utf8) && parts.count == (hasBoldFile ? 4 : 3) &&
                         parts[1].hasPrefix(bytes.base64EncodedString() + "\") format(\"woff2\")") &&
                         parts.last!.hasPrefix(sealFace.base64EncodedString() + "\") format(\"woff2\")") &&
                         letter.contains("Inkrail Cinzel Decorative") &&
                         !letter.contains("data:font/ttf") && letter.contains("SIL OPEN FONT LICENSE"),
                         "Incorrect embedded family for \(font.label)")
            if font == .typewriterLight { precondition(letter.contains("--weight:300")) }
            if font == .typewriterCondensed { precondition(letter.contains("--stretch:condensed")) }
            try letter.write(to: directory.appendingPathComponent("font-\(font.rawValue).html"), atomically: true, encoding: .utf8)
            if font == .laBelleAurore {
                try letter.write(to: directory.appendingPathComponent("handwriting-check.html"), atomically: true, encoding: .utf8)
            }
        }

        // A four-pointed star on a transparent 9×9 tile.
        let png = "iVBORw0KGgoAAAANSUhEUgAAAAkAAAAJCAYAAADgkQYQAAAAKklEQVR4nGNgQAMfb+1+iC6GAQgqAimAYYIKMBRikyRJMXluItp3uBQBADW+Yqwo5MF2AAAAAElFTkSuQmCC"
        let emblem = LetterSeal(shape: .oval, color: .plum, emblemPNG: Data(base64Encoded: png))
        let stamped = try InteractiveLetterExport.html(for: page, preferences: preferences, seal: emblem, effect: .poppers)
        checkEffect(.poppers, in: stamped)
        precondition(stamped.contains(#"--emblem:url("data:image/png;base64,\#(png)")"#) && stamped.contains("Personal emblem"))
        precondition(stamped.components(separatedBy: #"<span class="emblem"></span>"#).count == 4,
                     "The signature and both halves of the wax must carry the same emblem.")
        precondition(stamped.components(separatedBy: png).count == 2, "Embed the emblem only once.")
        precondition(!stamped.contains(sealFace.base64EncodedString()), "Emblems do not need an inscription font.")
        try stamped.write(to: directory.appendingPathComponent("emblem-check.html"), atomically: true, encoding: .utf8)

        var example = Page(markdown: """
        Dear Mira,

        The first rain of the season arrived this morning. I opened the kitchen window and found the little blue cup you left on the sill.

        I’m keeping it there. When you come back, I’ll put the kettle on.

        *Always,*
        A.
        """)
        let letter = try InteractiveLetterExport.html(for: example, preferences: preferences,
                                                       seal: LetterSeal(text: "A", shape: .round, color: .oxblood),
                                                       effect: .butterflies)
        try letter.write(to: directory.appendingPathComponent("A letter for you.html"), atomically: true, encoding: .utf8)
        let samplePassword = "little blue cup at dawn"
        let emblemLetter = try checkReaderLetter(page, preferences: preferences, seal: emblem,
                                                 options: .init(effect: .poppers, password: samplePassword))
        let emblemCard = try await LetterQRCard(emblemLetter)
        precondition(emblemCard.png.range(of: Data(emblemLetter.file.utf8)) != nil)
        precondition(emblemCard.png.range(of: Data(png.utf8)) == nil, "Only the sealed packet should carry the emblem data.")
        try emblemCard.png.write(to: directory.appendingPathComponent("reader-emblem.png"))
        let privateStamp = try InteractiveLetterExport.html(for: page, preferences: preferences, seal: emblem,
                                                           effect: .poppers, password: samplePassword)
        precondition(!privateStamp.contains(png) && !privateStamp.contains("Personal emblem"))
        let openedStamp = try EncryptedLetter.read(from: privateStamp).open(with: samplePassword)
        precondition(openedStamp == Data(stamped.utf8), "The personal emblem should be inside the protected letter.")
        let sealed = LetterSeal(text: "For Mira", shape: .round, color: .oxblood)
        example.polaroids = [photo]
        var postscript = Page(markdown: "*P.S.* The kettle is on.")
        postscript.polaroids = [photo.withCaption("Sunday rain")]
        example.sheets = [example, postscript]
        preferences.writingFont = .laBelleAurore
        let locked = try InteractiveLetterExport.html(for: example, preferences: preferences, seal: sealed,
                                                     effect: .fireworks, password: samplePassword)
        precondition(!locked.contains("data-effect") && !locked.contains(fan) && !locked.contains(viewer),
                     "Effects and photo controls belong inside the protected letter.")
        precondition(!locked.contains("data:font/") && !locked.contains("La Belle Aurore"))
        precondition(!locked.contains("data:image/jpeg;base64,") && !locked.contains("__INKRAIL_WAX__"))
        precondition(!locked.contains("Dear Mira") && !locked.contains("The kettle is on.") && !locked.contains("For Mira") && !locked.contains(samplePassword))
        precondition(!locked.contains("data:image/png;base64,") && !locked.contains("data:image/webp;base64,") &&
                     !locked.contains("__INKRAIL_ENCRYPTED__"))
        let first = try EncryptedLetter.read(from: locked)
        let second = try EncryptedLetter.read(from: InteractiveLetterExport.html(for: example, preferences: preferences,
                                                                                 seal: sealed, effect: .fireworks, password: samplePassword))
        precondition(first.salt != second.salt && first.iv != second.iv, "Each export requires a fresh salt and nonce.")
        let original = try InteractiveLetterExport.html(for: example, preferences: preferences, seal: sealed, effect: .fireworks)
        precondition(original.contains(jpeg) && original.contains(fan))
        checkEffect(.fireworks, in: original)
        let decrypted = try first.open(with: samplePassword)
        precondition(decrypted == Data(original.utf8), "Decryption must restore the complete standalone HTML byte for byte.")
        try checkAuthenticationFails(first, password: samplePassword + " ")
        var altered = first
        altered.ciphertext[0] ^= 1
        try checkAuthenticationFails(altered, password: samplePassword)
        try locked.write(to: directory.appendingPathComponent("A locked letter.html"), atomically: true, encoding: .utf8)
        let privateLink = try checkReaderLetter(example, preferences: preferences, seal: sealed,
                                                options: .init(effect: .fireworks, password: samplePassword))
        try privateLink.link.write(to: directory.appendingPathComponent("reader-locked.txt"), atomically: true, encoding: .utf8)
        let privateLinkCard = try await LetterQRCard(privateLink)
        precondition(privateLinkCard.direct == true && privateLinkCard.png.range(of: Data(privateLink.file.utf8)) != nil)
        try privateLinkCard.png.write(to: directory.appendingPathComponent("reader-locked.png"))
        let stamps = [linkCard, printsCard, emblemCard, privateLinkCard].map(sealPixels)
        precondition(Set(stamps).count == stamps.count, "Each card must display its selected stamp at the flap.")

        print("Interactive letters and reader links preserve text, styling and seals, with private library metadata omitted.")
    }
}
