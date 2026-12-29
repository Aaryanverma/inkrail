import XCTest
@testable import InkrailCore

final class PolaroidTests: XCTestCase {
    private func printFixture() throws -> Polaroid {
        struct Fixture: Decodable { let polaroid: Polaroid }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../scripts/fixtures/interactive-letter.json")
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url)).polaroid
    }

    func testSheetPlacementAndMarkdownTransfer() throws {
        let photo = try printFixture()
        let second = photo.withCaption("  A \"day\" \n & <night>  ")
        XCTAssertEqual(second.caption, "A \"day\" & <night>")
        var letter = Page(text: "👋 Hi\n~~~\nraw\u{c}\u{c}bye",
                          formatting: [.init(location: 3, length: 2, emphasis: .bold)],
                          seal: LetterSeal(), polaroids: [photo, second, photo.onSheet(1)])
        let markdown = letter.markdownText
        XCTAssertTrue(markdown.contains("alt=\"A &quot;day&quot; &amp; &lt;night&gt;\""))
        let copy = Page(markdown: markdown)
        XCTAssertEqual(copy.text, letter.text)
        XCTAssertEqual(copy.formatting, letter.formatting)
        XCTAssertEqual(copy.polaroids, letter.polaroids)
        XCTAssertEqual(copy.seal, letter.seal)
        XCTAssertEqual(copy.sheets.map(\.polaroids), [[photo, second], [photo], []])
        var sheets = letter.sheets
        sheets.insert(Page(), at: 1)
        sheets[0].text = "Before\u{c}after"
        letter.sheets = sheets
        XCTAssertEqual(letter.polaroids.map(\.sheet), [1, 1, 3])
        XCTAssertEqual(letter.sheets.last?.seal, copy.seal)
    }

    func testPhotoOnlyLettersKeepSealAndHistory() throws {
        let photo = try printFixture()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Inkrail-tests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try PageRepository(rootURL: root)
        var page = Page(createdAt: Date(timeIntervalSince1970: 100), seal: LetterSeal(), polaroids: [photo])
        XCTAssertEqual(page.wordCount, 0)
        XCTAssertEqual(page.characterCount, 0)
        XCTAssertNotNil(page.seal)
        XCTAssertEqual(Page(markdown: page.markdownText).polaroids, [photo])
        try store.save(page)
        let edit = photo.withCaption("Yesterday")
        page.polaroids = [edit]
        try store.save(page)
        page.polaroids = []
        XCTAssertNil(page.seal)
        try store.save(page)
        let reopened = try PageRepository(rootURL: root)
        XCTAssertEqual(try reopened.load().pages, [page])
        XCTAssertEqual(try reopened.versions(for: page.id).pages.map(\.polaroids), [[edit], [photo]])
    }

    func testBadImagesDoNotDisplaceOtherContent() throws {
        let photo = try printFixture()
        XCTAssertNil(Polaroid(jpeg: photo.jpeg.dropLast(1)))
        var oversized = photo.jpeg
        let frame = try XCTUnwrap(oversized.range(of: Data([0xff, 0xc0])))
        oversized[frame.lowerBound + 5] = 3
        oversized[frame.lowerBound + 7] = 3
        XCTAssertNil(Polaroid(jpeg: oversized))
        let letter = Page(createdAt: Date(timeIntervalSince1970: 100), text: "Still here", polaroids: [photo])
        let bytes = try JSONEncoder().encode(letter)
        var record = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        record["polaroids"] = [NSNull(), ["sheet": 0, "jpeg": "bad"], ["sheet": 8, "jpeg": photo.jpeg.base64EncodedString()],
                               ["sheet": 0, "jpeg": photo.jpeg.base64EncodedString(), "caption": photo.caption]] as [Any]
        let decoded = try JSONDecoder().decode(Page.self, from: JSONSerialization.data(withJSONObject: record))
        XCTAssertEqual(decoded, letter)
        let markup = photo.markdownPhoto(closesFence: false)
        for text in ["~~~\n\n" + markup, markup.replacingOccurrences(of: photo.jpeg.base64EncodedString(), with: "bad")] {
            XCTAssertEqual(Page(markdown: text).text, text)
            XCTAssertTrue(Page(markdown: text).polaroids.isEmpty)
        }
        XCTAssertEqual(Page(polaroids: Array(repeating: photo, count: 10)).polaroids.count, Polaroid.maximumCount)
        XCTAssertEqual(photo.withCaption(String(repeating: "👨‍👩‍👧", count: 40)).caption.count, Polaroid.maximumCaptionLength)
    }
}
