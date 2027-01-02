import SwiftUI
import UIKit
import InkrailCore
import UniformTypeIdentifiers

@MainActor
struct PaperEditor: UIViewRepresentable {
    var page: Page
    var currentPage: () -> Page?
    var letterSeal: () -> LetterSeal?
    var preferences: WritingPreferences
    var onChange: (UUID, String, [TextFormatRun]) -> Void
    var onRestoreSeal: (UUID, LetterSeal) -> Void
    var onCaret: (CaretPosition) -> Void
    var onStroke: (StrokeKind) -> Void
    var onEmphasisChange: (TextEmphasis) -> Void
    var onConnect: (any LetterEditor) -> Void

    func makeUIView(context: Context) -> InkTextView {
        // Use TextKit 1 explicitly. It runs the same glyph, ink and paper-roll
        // renderer as the Mac editor and detached PDF layout.
        let storage = NSTextStorage()
        let layout = InkLayoutManager()
        storage.addLayoutManager(layout)
        layout.delegate = layout
        let container = NSTextContainer(size: CGSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        let view = InkTextView(frame: CGRect(x: 0, y: 0, width: 720, height: 480), textContainer: container)
        layout.textView = view
        view.connect(self)
        onConnect(view)
        return view
    }

    func updateUIView(_ view: InkTextView, context: Context) { view.update(self) }
    static func dismantleUIView(_ view: InkTextView, coordinator: ()) { view.disconnect() }
}

/// UIKit normally registers text ranges that become invalid on the next
/// sheet. Only accept our document edits, including their redo operations.
@MainActor
private final class LetterHistoryManager: UndoManager {
    override init() {
        super.init()
        levelsOfUndo = 150
        groupsByEvent = false
        disableUndoRegistration()
    }

    override func removeAllActions() {
        super.removeAllActions()
        disableUndoRegistration()
    }

    func recording(_ body: () -> Void) {
        let disabled = !isUndoRegistrationEnabled
        if disabled { enableUndoRegistration() }
        defer { if disabled { disableUndoRegistration() } }
        body()
    }

    override func undo() { recording { super.undo() } }
    override func redo() { recording { super.redo() } }
}

@MainActor
final class InkTextView: UITextView, LetterEditor, UITextViewDelegate {
    var baseAttributes: [NSAttributedString.Key: Any] = [:]
    var onLayout: (() -> Void)?
    var currentSheetIndex: (() -> Int)?
    var onSelectSheet: ((Int) -> Void)?
    var onPasteSheets: ((NSRange, String, [TextFormatRun]) -> Void)?
    var selection: NSRange? { selectedRange }
    private var parent: PaperEditor?
    private var loaded: Page?
    private var lastSize = CGSize.zero
    private var updating = false
    private var scheduled = false
    private var follow = false
    private var revealFooter = false
    private var lastCaret: CaretPosition?
    private var lastEmphasis: TextEmphasis?
    private var editOrigin: NSRange?
    private var inkLayout: InkLayoutManager? { layoutManager as? InkLayoutManager }
    private var priorSelection = NSRange()
    private var coalescing: (end: Int, time: TimeInterval, deleting: Bool, style: TextEmphasis)?
    private var pendingStroke: (range: NSRange, text: String, y: CGFloat)?
    private var history: LetterHistoryManager?
    override var undoManager: UndoManager? { history ?? super.undoManager }

    func connect(_ parent: PaperEditor) {
        history = LetterHistoryManager()
        delegate = self
        backgroundColor = .clear
        isOpaque = false
        accessibilityLabel = "Letter"
        accessibilityIdentifier = "letter.editor"
        contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .interactive
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = false
        autocapitalizationType = .sentences
        smartDashesType = .no
        smartQuotesType = .no
        smartInsertDeleteType = .no
        onLayout = { [weak self] in self?.scheduleLayout() }
        NotificationCenter.default.addObserver(self, selector: #selector(focus), name: .inkrailFocusEditor, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(emphasisCommand(_:)), name: .inkrailToggleEmphasis, object: nil)
        update(parent)
    }

    func disconnect() {
        commitComposition()
        NotificationCenter.default.removeObserver(self)
        history?.removeAllActions()
        delegate = nil
        parent = nil
    }

    @objc private func focus() {
        guard window != nil, window?.rootViewController?.presentedViewController == nil else { return }
        becomeFirstResponder()
    }

    @objc private func emphasisCommand(_ note: Notification) {
        guard let flag = note.object as? TextEmphasis, window != nil else { return }
        coalescing = nil
        toggleEmphasis(flag)
    }

    func applyWritingStyle(_ prefs: WritingPreferences, runs: [TextFormatRun], restoreTypingFromText: Bool) {
        let attributes = prefs.writingFont.writingAttributes(size: prefs.fontSize, ink: prefs.writingInk)
        tintColor = prefs.caretAndPlaceholderColor.withAlphaComponent(prefs.nightMode ? 0.85 : 0.65)
        applyLetterStyle(attributes, runs: runs, restoreTypingFromText: restoreTypingFromText)
        refreshMarkdownBlocks()
        inkLayout?.wornInk = prefs.usesWornRibbon
        inkLayout?.inkBuildup = prefs.inkBuildup
        inkLayout?.paperRollEnabled = prefs.paperMotion == .roll
        setNeedsDisplay()
    }

    func update(_ next: PaperEditor) {
        let restyle = parent?.preferences != next.preferences
        parent = next
        guard !isComposing, let page = next.currentPage() else { return }
        if loaded?.id != page.id {
            display(page, forceSwitch: true)
        } else if loaded?.text.utf8.elementsEqual(page.text.utf8) != true || loaded?.formatting != page.formatting {
            install(page, selection: NSRange(location: min(selectedRange.location, page.text.utf16.count), length: 0))
        } else {
            if restyle {
                updating = true
                applyWritingStyle(next.preferences, runs: page.formatting, restoreTypingFromText: false)
                updating = false
                lastSize = .zero
                follow = true
            }
            if loaded?.seal != page.seal || loaded?.polaroids != page.polaroids {
                revealFooter = page.seal != nil || !page.polaroids.isEmpty
            }
            loaded = page
            scheduleLayout()
        }
    }

    func commitComposition() {
        if isComposing { unmarkText() }
        if !updating, loaded?.text.utf8.elementsEqual(text.utf8) == false { didChangeText() }
    }

    override func unmarkText() {
        super.unmarkText()
        inkLayout?.composing = false
        if !updating { didChangeText() }
    }

    func display(_ page: Page, forceSwitch: Bool) {
        if forceSwitch || page.id != loaded?.id { history?.removeAllActions() }
        install(page)
    }

    func turnSheet(_ page: Page, from previous: Int) { install(page) }

    func displaySheetEdit(_ page: Page, selection: NSRange, action: String, undo: @escaping @MainActor () -> Void) {
        install(page, selection: selection)
        register(action) { _ in undo() }
    }

    private func install(_ page: Page, selection: NSRange? = nil) {
        guard let parent else { return }
        updating = true
        defer { updating = false }
        coalescing = nil
        editOrigin = nil
        pendingStroke = nil
        loaded = page
        textStorage.setAttributedString(NSAttributedString(string: page.text))
        selectedRange = selection ?? NSRange(location: textStorage.length, length: 0)
        priorSelection = selectedRange
        applyWritingStyle(parent.preferences, runs: page.formatting, restoreTypingFromText: true)
        setContentOffset(.zero, animated: false)
        lastCaret = nil
        follow = true
        revealFooter = page.seal != nil || !page.polaroids.isEmpty
        scheduleLayout()
    }

    private func register(_ action: String, inverse: @escaping @MainActor (InkTextView) -> Void) {
        guard let history else { return }
        history.recording {
            let group = !history.isUndoing && !history.isRedoing
            if group { history.beginUndoGrouping() }
            history.registerUndo(withTarget: self) { editor in
                MainActor.assumeIsolated { inverse(editor) }
            }
            history.setActionName(action)
            if group { history.endUndoGrouping() }
        }
    }

    private func remember(_ page: Page, sheet: Int, caret: NSRange, seal: LetterSeal?, action: String) {
        register(action) { editor in
            guard let parent = editor.parent, editor.loaded?.id == page.id else { return }
            if editor.currentSheetIndex?() != sheet { editor.onSelectSheet?(sheet) }
            guard let other = parent.currentPage(), editor.currentSheetIndex?() == sheet else { return }
            let oldSeal = parent.letterSeal()
            parent.onChange(page.id, page.text, page.formatting)
            if let seal, parent.letterSeal() == nil { parent.onRestoreSeal(page.id, seal) }
            editor.remember(other, sheet: sheet, caret: editor.selectedRange,
                            seal: parent.letterSeal() == nil ? oldSeal : nil, action: action)
            if let restored = parent.currentPage() { editor.install(restored, selection: caret) }
        }
    }

    // UIKeyInput can deliver edits directly, bypassing the delegate (notably
    // with external keyboards). Use the same Markdown path for both routes.
    override func insertText(_ text: String) {
        if parent != nil, pendingStroke == nil,
           !textView(self, shouldChangeTextIn: selectedRange, replacementText: text) { return }
        super.insertText(text)
    }

    override func deleteBackward() {
        if parent != nil, pendingStroke == nil, !isComposing {
            let range = selectedRange
            if range.length > 0 || range.location > 0 {
                editOrigin = range
                let deleted = range.length > 0 ? range :
                    textStorage.mutableString.rangeOfComposedCharacterSequence(at: range.location - 1)
                pendingStroke = (deleted, "", rawCaret.midY)
            }
        }
        super.deleteBackward()
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText input: String) -> Bool {
        guard !updating else { return true }
        if editOrigin == nil { editOrigin = selectedRange }
        if !isComposing {
            if input.contains(Page.sheetSeparator) {
                replace(range, with: NSAttributedString(string: input, attributes: typingAttributes))
                return false
            }
            if let shortcut = markdownReplacement(for: input, at: range) {
                let following = typingAttributes
                replace(shortcut.range, with: shortcut.text)
                typingAttributes = following
                parent?.onStroke(.key)
                return false
            }
        }
        pendingStroke = (range, input, rawCaret.midY)
        return true
    }

    func textViewDidChange(_ textView: UITextView) { didChangeText() }

    func didChangeText() {
        guard !updating, let parent, let page = loaded else { return }
        inkLayout?.composing = isComposing
        guard !isComposing else { return }
        let stroke = pendingStroke
        let origin = editOrigin ?? priorSelection
        pendingStroke = nil
        editOrigin = nil
        let runs = formattingRuns
        let changedText = !page.text.utf8.elementsEqual(text.utf8)
        guard changedText || runs != page.formatting else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let deleting = stroke?.text.isEmpty == true
        let style = activeEmphasis
        let simple = stroke.map {
            origin.length == 0 && (($0.range.length == 0 && $0.text.count == 1 && !$0.text.contains(where: \.isNewline))
                || (deleting && $0.range.length == 1))
        } ?? false
        let continuing = simple && coalescing.map {
            $0.end == origin.location && $0.deleting == deleting && $0.style == style && now - $0.time < 1.2
        } == true
        let oldSeal = parent.letterSeal()
        let sheet = currentSheetIndex?() ?? 0
        updating = true
        refreshMarkdownBlocks(in: stroke.map {
            let start = min($0.range.location, textStorage.length)
            return NSRange(location: start, length: min(textStorage.length - start, $0.text.utf16.count))
        })
        updating = false
        parent.onChange(page.id, text, runs)
        if !continuing {
            remember(page, sheet: sheet, caret: origin, seal: parent.letterSeal() == nil ? oldSeal : nil,
                     action: changedText ? (deleting ? "Delete" : "Typing") : "Formatting")
        }
        loaded = parent.currentPage()
        priorSelection = selectedRange
        coalescing = simple ? (selectedRange.location, now, deleting, style) : nil
        if let stroke, stroke.text.count <= 4 {
            if deleting { parent.onStroke(.erase) }
            else if stroke.text.contains(where: \.isNewline) { parent.onStroke(.carriage) }
            else {
                parent.onStroke(stroke.text == " " ? .space : .key)
                if rawCaret.midY > stroke.y + 6 { parent.onStroke(.carriage) }
                else if stroke.text.count == 1, stroke.range.length == 0,
                        crossedMarginBell(typing: NSRange(location: stroke.range.location, length: stroke.text.utf16.count)) {
                    parent.onStroke(.bell)
                }
            }
        }
        follow = true
        scheduleLayout()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !updating, !isComposing else { return }
        if editOrigin == nil { priorSelection = selectedRange }
        if selectedRange.length == 0 && !isDragging { follow = true }
        scheduleLayout()
    }

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                  suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard range.length > 0 else { return nil }
        let clear = UIAction(title: "Clear Inline Formatting", image: UIImage(systemName: "textformat")) { [weak self] _ in
            self?.clearLetterFormatting(nil)
        }
        return UIMenu(children: suggestedActions + [clear])
    }

    override func copy(_ sender: Any?) {
        guard selectedRange.length > 0, let encoded = encodedSelection() else { super.copy(sender); return }
        let selection = textStorage.attributedSubstring(from: selectedRange)
        var item: [String: Any] = [UTType.utf8PlainText.identifier: selection.string, LetterSelection.pasteboardType: encoded]
        item[UTType.rtf.identifier] = try? selection.data(from: NSRange(location: 0, length: selection.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        UIPasteboard.general.items = [item]
    }

    override func cut(_ sender: Any?) {
        guard selectedRange.length > 0, !isComposing else { return }
        copy(sender)
        replace(selectedRange, with: NSAttributedString(string: ""))
    }

    override func paste(_ sender: Any?) {
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: LetterSelection.pasteboardType), let selection = decodeSelection(data) {
            replace(selectedRange, with: selection)
        } else if let data = board.data(forPasteboardType: UTType.rtf.identifier),
                  let rich = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                     documentAttributes: nil) {
            replace(selectedRange, with: styledPaste(rich, plainText: board.string))
        } else if let plain = board.string {
            replace(selectedRange, with: NSAttributedString(string: plain, attributes: typingAttributes))
        } else { super.paste(sender) }
    }

    private func replace(_ range: NSRange, with value: NSAttributedString) {
        guard !isComposing, NSMaxRange(range) <= textStorage.length else { return }
        coalescing = nil
        pendingStroke = nil
        if value.string.contains(Page.sheetSeparator), let onPasteSheets {
            let result = NSMutableAttributedString(attributedString: textStorage)
            result.replaceCharacters(in: range, with: value)
            onPasteSheets(range, result.string, result.letterFormatRuns)
            return
        }
        editOrigin = selectedRange
        updating = true
        textStorage.replaceCharacters(in: range, with: value)
        selectedRange = NSRange(location: range.location + value.length, length: 0)
        updating = false
        didChangeText()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let key = presses.first?.key {
            NotificationCenter.default.post(name: .inkrailCapsLock, object: key.modifierFlags.contains(.alphaShift))
            if [.keyboardLeftArrow, .keyboardRightArrow, .keyboardUpArrow, .keyboardDownArrow].contains(key.keyCode) {
                parent?.onStroke(.navigation)
            }
        }
        super.pressesBegan(presses, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastSize { scheduleLayout() }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if isDragging || isDecelerating { follow = false; revealFooter = false }
        scheduleLayout()
    }

    private var rawCaret: CGRect {
        guard let position = selectedTextRange?.end else { return .zero }
        return super.caretRect(for: position)
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        let raw = super.caretRect(for: position)
        return inkLayout?.projectedRect(raw) ?? raw
    }

    private func scheduleLayout() {
        guard !scheduled, parent != nil else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scheduled = false
            self.updatePaper()
        }
    }

    private func updatePaper() {
        guard let parent, let page = loaded, bounds.width > 1, bounds.height > 1, !isComposing else { return }
        let prefs = parent.preferences
        let start = prefs.effectivePaperStartPosition
        let resized = bounds.size != lastSize
        let font = prefs.writingFont.nsFont(size: prefs.fontSize)
        let top = PaperFeedLayout.topInset(viewportHeight: bounds.height, lineHeight: font.lineHeight, position: start)
        let side = min(prefs.writingMargin, bounds.width * 0.2)
        let insets = UIEdgeInsets(top: top, left: side, bottom: 0, right: side)
        lastSize = bounds.size
        if textContainerInset != insets { textContainerInset = insets }
        layoutManager.ensureLayout(for: textContainer)
        let textBottom = top + max(layoutManager.usedRect(for: textContainer).maxY,
                                    layoutManager.extraLineFragmentRect.maxY, font.lineHeight)
        var bottom = textBottom + CaretPosition.sealSpacing
        var photos = [CGRect]()
        let size = CaretPosition.polaroidRowSize
        let scale = min(1, max(1, bounds.width - 20) / size.width)
        for _ in stride(from: 0, to: page.polaroids.count, by: 2) {
            photos.append(CGRect(x: (bounds.width - size.width * scale) / 2, y: bottom,
                                 width: size.width * scale, height: size.height * scale))
            bottom += size.height * scale
        }
        let seal: CGRect? = page.seal.map { _ in
            let size = CaretPosition.sealSize
            // Scale only the live stamp, never the saved letter or PDF.
            let height = min(size.height, max(44, bounds.height - font.lineHeight - 74))
            let width = size.width * height / size.height
            return CGRect(x: (bounds.width - width) / 2, y: bottom, width: width, height: height)
        }
        let footer = seal ?? photos.last
        let limit = min(bounds.height - 2, PaperFeedLayout.caretLimit(viewportHeight: bounds.height, position: start))
        let extra = max(bounds.height - limit, (footer?.maxY ?? 0) - textBottom + 10)
        if contentInset.bottom != extra { contentInset.bottom = extra }
        let caret = rawCaret
        if (follow || resized || revealFooter) && !isDragging {
            var offset = PaperFeedLayout.desiredScrollOffset(caretBottom: caret.maxY, currentOffset: bounds.minY,
                                                            viewportHeight: bounds.height, position: start)
            if revealFooter, let footer {
                offset = footer.maxY - bounds.height + 10
            } else if let footer, start == .bottom, NSMaxRange(selectedRange) == textStorage.length {
                // Keep the final line and its seal/prints together through a
                // keyboard resize. Tall stacks must leave the caret readable.
                let clearance = min(bounds.height / 2, max(16, bounds.height * 0.22))
                offset = max(offset, min(footer.maxY - bounds.height + 10, caret.minY - clearance))
            } else if caret.minY < offset {
                offset = caret.minY - 8
            } else if caret.maxY > offset + limit {
                offset = caret.maxY - limit
            }
            let target = max(0, min(offset, contentSize.height + extra - bounds.height))
            if abs(target - bounds.minY) > 0.5 {
                let animate = !resized && !revealFooter && prefs.paperMotion == .roll
                    && abs(target - bounds.minY) <= max(80, prefs.fontSize * 4) && !UIAccessibility.isReduceMotionEnabled
                setContentOffset(CGPoint(x: 0, y: target), animated: animate)
            }
        }
        follow = false
        revealFooter = false
        if prefs.paperMotion == .roll, resized || lastCaret?.scrollOffset != bounds.minY {
            // The bend is viewport-relative. Invalidate just the visible band
            // and the extra lines that roll over the lip, even on long drafts.
            let rect = bounds.offsetBy(dx: -side, dy: -top).insetBy(dx: 0, dy: -180)
            let range = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
            layoutManager.invalidateDisplay(forGlyphRange: range)
        }
        let projected = (inkLayout?.projectedRect(caret) ?? caret).offsetBy(dx: 0, dy: -bounds.minY)
        func visible(_ rect: CGRect) -> CGRect? {
            var frame = rect.offsetBy(dx: 0, dy: -bounds.minY)
            if prefs.paperMotion == .roll {
                let roll = PaperRollProjection(width: bounds.width, viewportHeight: bounds.height)
                let width = rect.width * roll.horizontalScale(at: frame.midY)
                let y = roll.projectY(frame.minY)
                frame = CGRect(x: (bounds.width - width) / 2, y: y, width: width, height: roll.projectY(frame.maxY) - y)
            }
            return frame.minY < bounds.height && frame.maxY > 0 ? frame : nil
        }
        let following: CGFloat? = NSMaxRange(selectedRange) < textStorage.length ? CGFloat(textBottom) - bounds.minY : nil
        let result = CaretPosition(x: projected.minX, top: projected.minY, bottom: projected.maxY,
            followingTextBottom: following, polaroidFrames: photos.map(visible), sealFrame: seal.flatMap(visible),
            scrollOffset: max(0, bounds.minY), visible: projected.intersects(CGRect(origin: .zero, size: bounds.size)),
            startPosition: start)
        if result != lastCaret { lastCaret = result; parent.onCaret(result) }
        let emphasis = activeEmphasis
        if lastEmphasis != emphasis { lastEmphasis = emphasis; parent.onEmphasisChange(emphasis) }
    }
}

extension Notification.Name {
    static let inkrailCapsLock = Notification.Name("Inkrail.CapsLock")
}

struct TabletEditingControls: View {
    @EnvironmentObject var model: AppModel
    @State private var capsLock = false
    let compact: Bool
    private var editor: InkTextView? { model.editor as? InkTextView }
    var body: some View {
        HStack(spacing: 0) {
            if capsLock { Image(systemName: "capslock.fill").foregroundStyle(DeskPalette.paper) }
            QuietButton(symbol: "arrow.uturn.backward", label: "Undo", onDark: true) { editor?.undoManager?.undo() }
            QuietButton(symbol: "arrow.uturn.forward", label: "Redo", onDark: true) { editor?.undoManager?.redo() }
            if !compact {
                QuietButton(symbol: "keyboard.chevron.compact.down", label: "Dismiss keyboard", onDark: true) {
                    editor?.resignFirstResponder()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkrailCapsLock)) { capsLock = $0.object as? Bool ?? false }
    }
}
