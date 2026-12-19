import Foundation
import InkrailCore

/// The native buffer must switch letters before AppKit handles the next input event.
@MainActor
protocol LetterEditor: AnyObject {
    func commitComposition()
    func display(_ page: Page, forceSwitch: Bool)
    var onPasteSheets: ((NSRange, String, [TextFormatRun]) -> Void)? { get set }
    func displayPaste(_ page: Page, selection: NSRange, undo: @escaping @MainActor () -> Void)
}
