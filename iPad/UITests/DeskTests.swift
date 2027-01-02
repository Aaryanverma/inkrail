import XCTest

final class DeskTests: XCTestCase {
    // Only the debug simulator app supports the disposable library below.
    // Never drive the writing desk against a user's installed library.
    #if DEBUG && targetEnvironment(simulator)
    @MainActor
    func testWritingDesk() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["INKRAIL_TEST_LIBRARY"] = UUID().uuidString
        app.launch()
        func button(_ prefix: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        }
        func tap(_ label: String) {
            let control = button(label)
            XCTAssertTrue(control.exists || control.waitForExistence(timeout: 5), label)
            control.tap()
        }
        func capture(_ title: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.lifetime = .keepAlways
            image.name = title
            add(image)
        }
        let editor = app.textViews["letter.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 12))
        tap("New letter")
        editor.tap()
        editor.typeText("January rain")
        XCTAssertEqual(editor.value as? String, "January rain")
        tap("Undo")
        XCTAssertNotEqual(editor.value as? String, "January rain")
        tap("Redo")
        XCTAssertEqual(editor.value as? String, "January rain")
        tap("Add page")
        editor.typeText("The evening train")
        XCTAssertEqual(editor.value as? String, "The evening train")
        tap("Previous page")
        XCTAssertEqual(editor.value as? String, "January rain")
        tap("Next page")
        XCTAssertEqual(editor.value as? String, "The evening train")
        tap("Night writing")
        capture("Night desk")
        tap("Day writing")
        tap("Enter Focus Mode")
        tap("Exit Focus Mode")
        tap("Make it yours")
        XCTAssertTrue(app.staticTexts["Make it yours."].waitForExistence(timeout: 4))
        capture("Studio")
        tap("Type")
        capture("Typeface")
        tap("Desk")
        capture("Scenery")
        tap("Sound")
        capture("Sounds")
        tap("Done")
        tap("Seal letter")
        capture("Seal")
        tap("Apply seal")
        tap("Add Polaroid")
        XCTAssertTrue(button("Choose from Photos").waitForExistence(timeout: 5))
        capture("Photos")
        tap("Cancel")
        tap("Export letter")
        tap("Export Interactive Letter")
        capture("Interactive export")
        tap("Cancel")
        tap("Letter box")
        XCTAssertTrue(app.staticTexts["Your letter box."].waitForExistence(timeout: 4))
        capture("Letter box")
        tap("Done")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        editor.tap()
        editor.typeText(".")
        XCTAssertEqual(editor.value as? String, "The evening train.")
        XCTAssertTrue(app.staticTexts["saved on this ipad"].waitForExistence(timeout: 5))
        capture("Landscape keyboard")
        tap("Dismiss keyboard")
        capture("Landscape desk")
        tap("Export letter")
        tap("Export Markdown")
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 20))
        capture("Files export")
        app.buttons["Cancel"].firstMatch.tap()
    }
    #endif
}
