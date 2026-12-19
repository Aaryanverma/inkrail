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

    func testFormattingInsideLiteralBackticksOrAfterBackslash() {
        for text in ["Hello `Name`", "Use ``a ` Name b``", "Folder \\Name", "C:\\notes\\Name", "👋 `first` then `Name`"] {
            let range = (text as NSString).range(of: "Name")
            let style = TextFormatRun(location: range.location, length: range.length, emphasis: .bold)
            let original = Page(text: text, formatting: [style])
            let copy = Page(markdown: original.markdownText)
            XCTAssertEqual(copy.text, text)
            XCTAssertEqual(copy.formatting, [style])
        }
        let untouched = "Name [**link**](file) `code` \\path"
        let style = TextFormatRun(location: 0, length: 4, emphasis: .bold)
        XCTAssertEqual(Page(text: untouched, formatting: [style]).markdownText, "**Name** [**link**](file) `code` \\path")
        XCTAssertEqual(Page(markdown: "`code`").formatting.first?.emphasis, .code)
    }

    func testLiteralAsterisksAndMultiplication() {
        for text in ["6*7*8", "Size 123*45.5*7", "A *literal* word", "# **literal**", "* *literal*",
                     "A *literal* & [name]\u{C}B", "<!--inkrail-inline-->\t**example**"] {
            let copy = Page(markdown: Page(text: text).markdownText)
            XCTAssertEqual(copy.text, text)
            XCTAssertTrue(copy.formatting.isEmpty)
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
