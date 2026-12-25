import Foundation
import InkrailCore

/// The native buffer must switch letters before AppKit handles the next input event.
@MainActor
protocol LetterEditor: AnyObject {
    func commitComposition()
    func display(_ page: Page, forceSwitch: Bool)
    var selection: NSRange? { get }
    var currentSheetIndex: (() -> Int)? { get set }
    var onSelectSheet: ((Int) -> Void)? { get set }
    func turnSheet(_ page: Page, from previous: Int)
    var onPasteSheets: ((NSRange, String, [TextFormatRun]) -> Void)? { get set }
    func displaySheetEdit(_ page: Page, selection: NSRange, action: String, undo: @escaping @MainActor () -> Void)
}
