import XCTest
@testable import InkrailCore

final class MarkdownTransferTests: XCTestCase {
    func testSignaturesAndBracketedNamesKeepTheirStyles() {
        for line in ["Dear [Name],", "[Name]:", "Dear [unfinished Name", "    Yours, Name", "\tName",
                     "👋\r\n\t**literal** & Name", "    [Name]"] {
            let name = (line as NSString).range(of: "Name")
            let style = TextFormatRun(location: name.location, length: name.length, emphasis: [.bold, .underline])
            let original = Page(text: line, formatting: [style], seal: LetterSeal(text: "A"))
            let copy = Page(markdown: original.markdownText)
            XCTAssertEqual(copy.text, original.text)
            XCTAssertEqual(copy.formatting, [style])
            XCTAssertEqual(copy.seal, original.seal)
        }
    }

    func testOrdinaryLinksAndCodeStayLiteral() {
        let original = "[**link**](path_(x)) ![*alt*](image.png) [*text*][ref]\n    **example**\n\t*literal*\n~~~\n    **literal**\n~~~"
        let copy = Page(markdown: original)
        XCTAssertEqual(copy.text, original)
        XCTAssertTrue(copy.formatting.isEmpty)
        XCTAssertEqual(copy.markdownText, original)
    }

    func testStyleMarkersCannotChangeArithmeticOrDisappearInsideLinks() {
        let examples = [
            ("10*20*30", "10"), ("# 10*20*30", "20"), ("Size 10*20*30", "30"),
            ("Dear [friend](https://example.com)", "friend"), ("![friend](photo.png)", "friend"),
            ("[friend][ref]", "friend"), ("[friend]: notes", "friend"),
            ("[link](notes_(friend))", "friend"), ("🖋\r\n> [a friend](notes)", "friend")
        ]
        for (text, selection) in examples {
            let range = (text as NSString).range(of: selection)
            for emphasis: TextEmphasis in [.bold, .italic, .underline, .strikethrough, .code, [.bold, .italic]] {
                let style = TextFormatRun(location: range.location, length: range.length, emphasis: emphasis)
                let original = Page(text: text, formatting: [style])
                let copy = Page(markdown: original.markdownText)
                XCTAssertEqual(copy.text, text, original.markdownText)
                XCTAssertEqual(copy.formatting, [style], original.markdownText)
            }
        }
    }

    func testFormattingAlongsideLiteralMarkupAndBackslashes() {
        for text in ["Hello `Name`", "Use ``a ` Name b``", "Folder \\Name", "C:\\notes\\Name", "👋 `first` then `Name`",
                     "Name [**link**](file) `code` \\path", "👋 _really_ ~~old~~ <em>text</em> & Name",
                     "An unfinished <em before Name"] {
            let range = (text as NSString).range(of: "Name")
            let style = TextFormatRun(location: range.location, length: range.length, emphasis: .bold)
            let original = Page(text: text, formatting: [style])
            let copy = Page(markdown: original.markdownText)
            XCTAssertEqual(copy.text, text)
            XCTAssertEqual(copy.formatting, [style])
        }
        let untouched = "[`source`](notes) Name [**link**](file) \\path"
        let style = TextFormatRun(location: (untouched as NSString).range(of: "Name").location, length: 4, emphasis: .bold)
        XCTAssertEqual(Page(text: untouched, formatting: [style]).markdownText, "[`source`](notes) **Name** [**link**](file) \\path")
    }

    func testStrayBacktickBeforeFormatting() {
        let text = "It's ` not ' and I mean it"
        let word = (text as NSString).range(of: "mean")
        let examples: [(String, TextEmphasis)] = [("**mean**", .bold), ("<u>mean</u>", .underline)]
        for (markup, emphasis) in examples {
            let style = TextFormatRun(location: word.location, length: word.length, emphasis: emphasis)
            let original = Page(text: text, formatting: [style])
            let oldExport = text.replacingOccurrences(of: "mean", with: markup)
            for markdown in [oldExport, original.markdownText] {
                let copy = Page(markdown: markdown)
                XCTAssertEqual(copy.text, text)
                XCTAssertEqual(copy.formatting, [style])
            }
            let literal = Page(markdown: Page(text: oldExport).markdownText)
            XCTAssertEqual(literal.text, oldExport)
            XCTAssertTrue(literal.formatting.isEmpty)
        }
        let mixed = Page(markdown: "a ` then ``**raw**`` and *word*")
        XCTAssertEqual(mixed.text, "a ` then **raw** and word")
        XCTAssertEqual(mixed.formatting.map(\.emphasis), [.code, .italic])
        let typing = "`**literal**"
        XCTAssertNil(MarkdownShortcut.match(in: typing as NSString, at: typing.utf16.count))
    }

    func testHandwrittenInlineMarkdownStillImportsAsFormatting() {
        let examples: [(String, TextEmphasis)] = [("__word__", .bold), ("_word_", .italic), ("~~word~~", .strikethrough),
                                                  ("`word`", .code), ("<em>word</em>", .italic)]
        for (markdown, emphasis) in examples {
            let page = Page(markdown: markdown)
            XCTAssertEqual(page.text, "word")
            XCTAssertEqual(page.formatting, [TextFormatRun(location: 0, length: 4, emphasis: emphasis)])
        }
    }

    func testLiteralInlineMarkupAndMultiplication() {
        for text in ["6*7*8", "Size 123*45.5*7", "A *literal* word", "# **literal**", "* *literal*",
                     "def __init__(self):", "I _really_ mean it", "`code`", "~~old~~", "<em>text</em>",
                     "> <strong>bold</strong> <u>underline</u> <del>strike</del>", "___literal___\u{C}``a ` b``",
                     "A *literal* & [name]\u{C}B", "<!--inkrail-inline-->\t**example**"] {
            let copy = Page(markdown: Page(text: text).markdownText)
            XCTAssertEqual(copy.text, text)
            XCTAssertTrue(copy.formatting.isEmpty, text)
        }
        XCTAssertNil(MarkdownShortcut.match(in: "6*7*", at: 4))
        XCTAssertEqual(MarkdownShortcut.match(in: "*7*", at: 3)?.emphasis, .italic)
        XCTAssertEqual(Page(markdown: "*7*").text, "7")
        XCTAssertEqual(Page(markdown: "**bold**").formatting.first?.emphasis, .bold)
    }

    func testPageBreaksPreserveIntentionalNewlines() {
        for newline in ["\n", "\r\n", "\r"] {
            let pageBreak = newline + Page.sheetSeparator + newline
            let plain = "one" + newline + pageBreak + pageBreak + newline + "two"
            XCTAssertEqual(Page(plainText: plain).sheets.map(\.text), ["one" + newline, "", newline + "two"])
        }
    }
}
