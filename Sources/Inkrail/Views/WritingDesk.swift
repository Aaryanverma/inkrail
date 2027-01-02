import SwiftUI
import InkrailCore

#if os(iOS)
// Touch users cannot hover to reveal the controls.
private let focusOpacity = 0.48
private let focusBarOpacity = 0.48
#else
private let focusOpacity = 0.12
private let focusBarOpacity = 0.06
#endif

@MainActor
struct WritingDesk: View {
    @EnvironmentObject private var model: AppModel
    @InkrailState private var headerHovered = false
    @InkrailState private var footerHovered = false
    @InkrailState private var pendingExport: (page: Page, seal: LetterSeal, options: InteractiveLetterOptions)?

    var body: some View {
        GeometryReader { geometry in
            // Resize the actual paper/editor once; never scale a snapshot of
            // the sheet. Embossing keeps its point size and Roll keeps its bend.
            #if os(iOS)
            let narrow = geometry.size.width < 690
            let headerHeight: CGFloat = geometry.size.height < 530 ? 40 : 58
            let footerHeight: CGFloat = geometry.size.height < 530 ? 40 : 48
            let paperHeight = max(140, geometry.size.height - headerHeight - footerHeight - 4)
            let paperWidth = narrow ? max(1, geometry.size.width - 24) : DeskLayout.paperWidth(
                windowWidth: geometry.size.width, focusMode: model.focusMode,
                widerFocusPaper: model.preferences.widerFocusPaper)
            #else
            let headerHeight: CGFloat = 58, footerHeight: CGFloat = 48
            let paperWidth = DeskLayout.paperWidth(windowWidth: geometry.size.width,
                focusMode: model.focusMode, widerFocusPaper: model.preferences.widerFocusPaper)
            let paperHeight = max(440.0, geometry.size.height - 112)
            #endif
            let scene = DeskSceneLayout(windowWidth: geometry.size.width, windowHeight: geometry.size.height,
                                        paperWidth: paperWidth, paperTop: headerHeight, finish: model.focusMode ? .charcoal : model.preferences.deskFinish,
                                        accent: model.preferences.deskAccent, enabled: !model.focusMode)
            ZStack {
                DeskBackdrop(scene: scene, nightMode: model.preferences.nightMode,
                             lampWarmth: model.preferences.lampWarmth,
                             lampIntensity: model.preferences.lampIntensity)
                VStack(spacing: 0) {
                    header(width: paperWidth)
                        .frame(height: headerHeight)
                        .opacity(model.focusMode && !headerHovered ? focusOpacity : 1)
                        .contentShape(Rectangle())
                        .onHover { headerHovered = $0 }
                    if let page = model.selectedSheet {
                        PaperStage(page: page, deskScene: scene)
                            .frame(width: paperWidth, height: paperHeight)
                            .shadow(color: .black.opacity(0.40), radius: 25, y: 14)
                    }
                    footer
                        .frame(width: max(1, paperWidth - 12), height: footerHeight)
                        .opacity(model.focusMode && !footerHovered ? focusOpacity : 1)
                        .contentShape(Rectangle())
                        .onHover { footerHovered = $0 }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .sheet(isPresented: $model.showLibrary, onDismiss: { model.focusEditor() }) {
            LetterBox().environmentObject(model)
        }
        .sheet(isPresented: $model.showStudio, onDismiss: { model.focusEditor() }) {
            StudioView().environmentObject(model)
        }
        .sheet(item: $model.polaroidEditorPage, onDismiss: { model.focusEditor() }) { sheet in
            let index = model.sheetIndex
            PolaroidSheet(pageNumber: index + 1, existing: sheet.polaroids,
                          otherCount: (model.selectedPage?.photoCount ?? 0) - sheet.polaroids.count) { photos in
                model.setPolaroids(photos, for: sheet.id, on: index)
            }
        }
        .sheet(item: $model.sealEditorPage, onDismiss: { model.focusEditor() }) { page in
            LetterSealSheet(existing: page.seal) { seal, _ in
                model.setSeal(seal, for: page.id)
                if seal != nil { model.selectSheet(model.selectedSheets.count - 1) }
            }
        }
        .sheet(item: $model.interactiveExportPage, onDismiss: {
            if let pendingExport {
                self.pendingExport = nil
                model.saveInteractiveLetter(pendingExport.page, seal: pendingExport.seal, options: pendingExport.options)
            } else {
                model.focusEditor()
            }
        }) { page in
            LetterSealSheet(existing: page.seal, forExport: true, photoCount: page.polaroids.count) { seal, options in
                if let seal, let options { pendingExport = (page, seal, options) }
            }
        }
        .alert("Your writing", isPresented: Binding(
            get: { !model.showLibrary && model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private func header(width: CGFloat) -> some View {
        HStack(spacing: 5) {
            QuietButton(symbol: "tray", label: "Letter box · ⇧⌘O", onDark: true) { model.showLibrary = true }
            QuietButton(symbol: "plus", label: "New letter · ⌘N", onDark: true) { model.createPage() }
            Spacer()
            #if os(iOS)
            TabletEditingControls(compact: width < 480)
            #else
            if #available(macOS 14.0, *) {
                CapsLockIndicator()
            }
            #endif
            let characters = model.selectedPage?.characterCount ?? 0
            Text("\(characters)")
                .font(.custom("Courier", size: 11))
                .tracking(1.4)
                .foregroundColor(Color(hex: 0x9C9E8E))
                .accessibilityLabel(characters == 1 ? "1 character" : "\(characters) characters")
            Circle()
                .fill(model.isDirty ? Color(hex: 0xBCA677) : Color(hex: 0x7D8B69))
                .frame(width: 4, height: 4)
                .padding(.leading, 8)
                .help(model.saveState)
        }
        .frame(width: max(1, width - 12))
        .overlay {
            HStack(spacing: 8) {
                InkrailMakerMark(width: 22)
                    .foregroundColor(Color(hex: 0xBCAC84))
                Text("INKRAIL")
                    .font(.custom("Courier-Bold", size: 10))
                    .tracking(2.7)
                    .foregroundColor(Color(hex: 0xB4B6A5))
            }
            #if os(iOS)
            .opacity(width < 540 ? 0 : 1)
            #endif
            .allowsHitTesting(false)
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            pageButton("chevron.left", label: "Previous page", enabled: model.sheetIndex > 0) {
                model.selectSheet(model.sheetIndex - 1)
            }
            Text("Page \(model.sheetIndex + 1) of \(model.selectedSheets.count)")
                .fixedSize()
            pageButton("chevron.right", label: "Next page", enabled: model.sheetIndex + 1 < model.selectedSheets.count) {
                model.selectSheet(model.sheetIndex + 1)
            }
            Button {
                model.addSheet()
            } label: {
                Label("Add page", systemImage: "doc.badge.plus")
                    .padding(.horizontal, 5)
                    .frame(height: 28)
                    .contentShape(Rectangle())
            }
            .help("Add a page after this one · ⌘Return")
            if model.canRemoveSheet {
                pageButton("minus.circle", label: "Remove blank page") { model.removeBlankSheet() }
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                let words = model.selectedPage?.wordCount ?? 0
                Text(words == 1 ? "1 word" : "\(words) words")
                Text("·")
                Text(model.saveState.lowercased())
            }
            .font(.custom("Courier", size: 10))
            .foregroundColor(Color(hex: 0x969A88).opacity(0.85))
            .lineLimit(2)
        }
        .font(.custom("Courier", size: 11))
        .buttonStyle(.plain)
        .foregroundColor(Color(hex: 0xB8BAAA))
    }

    private func pageButton(_ symbol: String, label: String, enabled: Bool = true,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .help(label)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

#if os(macOS)
@MainActor
private struct CapsLockIndicator: View {
    @InkrailState private var isOn = false
    @InkrailState private var monitor: Any?

    var body: some View {
        Image(systemName: "capslock.fill")
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(Color(hex: 0xBCA677))
            .padding(.trailing, 8)
            .accessibilityLabel("Caps Lock on")
            .opacity(isOn ? 1 : 0)
            .accessibilityHidden(!isOn)
            .onAppear {
                isOn = NSEvent.modifierFlags.contains(.capsLock)
                monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                    isOn = event.modifierFlags.contains(.capsLock)
                    return event
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                isOn = NSEvent.modifierFlags.contains(.capsLock)
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}

#endif

@MainActor
struct PaperStage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var ambientPlayer: AmbientPlayer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let page: Page
    var deskScene: DeskSceneLayout? = nil
    @InkrailState private var caret = CaretPosition()
    @InkrailState private var striking = false
    @InkrailState private var strokeSequence = 0
    @InkrailState private var controlsHovered = false
    @InkrailState private var activeEmphasis: TextEmphasis = []

    private var showsMachine: Bool { !(model.focusMode && model.preferences.hideMachineInFocus) }
    private var controlsOnDarkPaper: Bool { model.preferences.nightMode }

    // Only the live sheet changes. Previews and exports keep the chosen margin art.
    private var paperAppearance: WritingPreferences {
        var appearance = model.preferences
        if model.focusMode { appearance.marginStyle = .none }
        return appearance
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let startPosition = model.preferences.effectivePaperStartPosition
            let rolling = model.preferences.paperMotion == .roll
            let editorHeight = PaperFeedLayout.editorHeight(paperHeight: height, position: startPosition,
                motion: model.preferences.paperMotion, showsMachine: showsMachine)
            let placeholderTop = caret.startPosition == startPosition ? caret.top
                : PaperFeedLayout.topInset(viewportHeight: editorHeight,
                                           lineHeight: model.preferences.fontSize * 1.2, position: startPosition)
            let headX = min(width - 64, max(64, caret.x))
            let railY = caret.railCenterY(paperHeight: height, editorHeight: editorHeight,
                                          position: startPosition, hasText: !page.text.isEmpty)
            ZStack(alignment: .topLeading) {
                LitPaperSurface(size: geometry.size, headX: headX, railY: railY,
                                preferences: paperAppearance, feedOffset: caret.scrollOffset,
                                deskScene: deskScene, showsMachine: showsMachine)
                PaperEditor(
                    page: page, currentPage: { model.selectedSheet },
                    letterSeal: { model.selectedPage?.seal },
                    preferences: model.preferences,
                    onChange: { model.edit($0, text: $1, formatting: $2) },
                    onRestoreSeal: { model.setSeal($1, for: $0) },
                    onCaret: { position in
                        if !showsMachine || caret.cursorBadgeCenterY != position.cursorBadgeCenterY
                            || caret.startPosition != startPosition || caret.followingTextBottom != position.followingTextBottom
                            || caret.sealFrame != position.sealFrame || caret.polaroidFrames != position.polaroidFrames {
                            // Move directly to clear the text, including during scrolling.
                            caret = position
                        } else {
                            // Native scrolling drives the paper; only the carriage
                            // travels horizontally. A return is a quick slide.
                            let motion: Animation? = reduceMotion ? nil : (rolling
                                ? .easeOut(duration: position.x < caret.x - 30 ? 0.065 : 0.045)
                                : .interpolatingSpring(stiffness: 650, damping: 41))
                            withAnimation(motion) { caret = position }
                        }
                    },
                    onStroke: handleStroke,
                    onEmphasisChange: { activeEmphasis = $0 },
                    onConnect: { model.editor = $0 }
                )
                .frame(width: width, height: editorHeight)
                .clipped()
                // The lamp tints the paper underneath the ink. Its shadow
                // falls across both, so the writing stays darker than the sheet.
                if model.preferences.nightMode {
                    NightLighting(size: geometry.size, headX: headX, railY: railY,
                                  preferences: paperAppearance, feedOffset: caret.scrollOffset,
                                  deskScene: deskScene, source: showsMachine ? .capsule : .even)
                }
                ZStack(alignment: .topLeading) {
                    ForEach(caret.polaroidFrames.indices, id: \.self) { row in
                        if let frame = caret.polaroidFrames[row] {
                            PolaroidRow(photos: Array(page.polaroids.dropFirst(2 * row).prefix(2)))
                                .scaleEffect(x: frame.width / PolaroidRow.size.width,
                                             y: frame.height / PolaroidRow.size.height)
                                .position(x: frame.midX, y: frame.midY)
                                .allowsHitTesting(false)
                        }
                    }
                    if let seal = page.seal, let frame = caret.sealFrame {
                        LetterSealMark(seal: seal)
                            .scaleEffect(x: frame.width / CaretPosition.sealSize.width,
                                         y: frame.height / CaretPosition.sealSize.height)
                            .position(x: frame.midX, y: frame.midY)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: width, height: editorHeight, alignment: .topLeading)
                .clipped()
                if page.text.isEmpty && page.polaroids.isEmpty {
                    Text("Begin anywhere.")
                        .foregroundColor(model.preferences.nightMode
                            ? Color(nsColor: model.preferences.caretAndPlaceholderColor).opacity(0.65)
                            : DeskPalette.mutedInk.opacity(0.43))
                        .font(model.preferences.writingFont.font(size: model.preferences.fontSize))
                        .padding(.leading, rolling ? max(0, caret.x) : model.preferences.writingMargin)
                        .padding(.top, max(0, placeholderTop + 3))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if showsMachine {
                    RailView(finish: model.preferences.effectiveRailFinish, style: model.preferences.mechanismStyle,
                             marginStopInset: model.preferences.writingMargin + 2)
                        .frame(width: width + 4)
                        .position(x: width / 2, y: railY)
                        .brightness(model.preferences.nightMode ? -0.22 : 0)
                        .allowsHitTesting(false)
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { model.preferences.nightMode.toggle() }
                        model.focusEditor()
                    } label: {
                        CapsuleView(finish: model.preferences.capsule, style: model.preferences.mechanismStyle,
                                    striking: striking, lampOn: model.preferences.nightMode,
                                    lampWarmth: model.preferences.lampWarmth, lampIntensity: model.preferences.lampIntensity)
                    }
                    .buttonStyle(.plain)
                    .position(x: headX, y: railY)
                    .help("Click the capsule to toggle its lamp · ⌥⌘L")
                    .accessibilityLabel("Toggle capsule lamp")
                }
            }
            .clipShape(PaperOutline(curved: model.preferences.curvedPaper,
                                    feedOffset: rolling ? 0 : caret.scrollOffset))
            .clipped()
            // Keep the icons in place, but let their labels appear below them
            // without being cut off by the paper's lower edge.
            .overlay(alignment: .bottom) {
                Group {
                    #if os(iOS)
                    if width < 570 {
                        ScrollView(.horizontal, showsIndicators: false) { bottomBar.fixedSize() }
                    } else { bottomBar }
                    #else
                    bottomBar
                    #endif
                }
                .padding(.horizontal, width < 585 ? 8 : 30)
                .padding(.bottom, height < 440 ? 8 : 18)
                .opacity(model.focusMode && !controlsHovered ? focusBarOpacity : 1)
                .contentShape(Rectangle())
                .onHover { controlsHovered = $0 }
            }
            .animation(nil, value: caret.scrollOffset)
            .onAppear { model.paperSizeForExport = geometry.size }
            .onChange(of: geometry.size) { model.paperSizeForExport = $0 }
            .onChange(of: page.id) { _ in caret = CaretPosition(); striking = false }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                Text(page.createdAt.formatted(.dateTime.day().month(.wide).year()).uppercased())
                    .tracking(1.1)
                Text(page.createdAt.formatted(.dateTime.day().month(.abbreviated).year()).uppercased())
                Text(page.createdAt.formatted(date: .numeric, time: .omitted))
            }
            .font(.custom("Courier", size: 9))
            .lineLimit(1)
            .foregroundColor(controlsOnDarkPaper ? Color.white.opacity(0.32) : DeskPalette.mutedInk.opacity(0.55))
            Spacer()
            HStack(spacing: 0) {
                emphasisButton(.bold, symbol: "bold", title: "Bold", shortcut: "b")
                emphasisButton(.italic, symbol: "italic", title: "Italic", shortcut: "i")
                emphasisButton(.underline, symbol: "underline", title: "Underline", shortcut: "u")
            }
            .padding(.trailing, 10)
            QuietButton(symbol: "photo.on.rectangle.angled",
                        label: page.polaroids.isEmpty ? "Add Polaroid…" : "Edit Polaroids…",
                        onDark: controlsOnDarkPaper, active: !page.polaroids.isEmpty, themedHoverLabel: true) {
                model.openPolaroidEditor()
            }
            QuietButton(symbol: "seal", label: model.selectedPage?.seal == nil ? "Seal letter…" : "Edit seal…",
                        onDark: controlsOnDarkPaper, active: model.selectedPage?.seal != nil, themedHoverLabel: true) {
                model.openSealEditor()
            }
            .disabled(!model.canSealSelectedPage)
            QuietButton(symbol: model.preferences.soundEnabled ? "speaker.wave.1" : "speaker.slash",
                        label: model.preferences.soundEnabled ? "Mute typewriter · ⇧⌘M" : "Unmute typewriter · ⇧⌘M",
                        onDark: controlsOnDarkPaper, themedHoverLabel: true) {
                model.preferences.soundEnabled.toggle(); model.focusEditor()
            }
            QuietButton(symbol: "music.note", label: "Ambient sounds…",
                        onDark: controlsOnDarkPaper, active: ambientPlayer.playing != nil, themedHoverLabel: true) {
                model.openStudio(.sound)
            }
            .accessibilityValue(ambientPlayer.playing?.label ?? "Off")
            QuietButton(symbol: ambientPlayer.playing == nil ? "play.circle" : "stop.circle",
                        label: "\(ambientPlayer.playing == nil ? "Play" : "Stop") \(model.preferences.ambientSound.label) · ⇧⌘J",
                        onDark: controlsOnDarkPaper, themedHoverLabel: true) {
                if ambientPlayer.toggle(model.preferences.ambientSound, volume: model.preferences.ambientVolume) {
                    model.focusEditor()
                } else {
                    model.openStudio(.sound)
                }
            }
            Menu {
                Button("Export Interactive Letter") { model.exportInteractiveLetter() }
                    .disabled(!model.canSealSelectedPage)
                Button("Export Letter as PDF…") { model.exportPDF() }
                    .disabled(model.paperSizeForExport == nil)
                Button("Export Text-Only PDF…") { model.exportPDF(textOnly: true) }
                    .disabled(model.paperSizeForExport == nil)
                Button("Export Rich Text (RTF)…") { model.exportRTF() }
                Button("Export Markdown…") { model.export(markdown: true) }
                Button("Export Text…") { model.export() }
            } label: {
                DeskControlIcon(symbol: "arrow.up.doc", onDark: controlsOnDarkPaper)
            }
            #if os(macOS)
            .menuStyle(.button)
            #endif
            .buttonStyle(.plain)
            #if os(macOS)
            .menuIndicator(.hidden)
            #endif
            .fixedSize()
            .modifier(DeskControlHover(label: "Export letter", onDark: controlsOnDarkPaper))
            QuietButton(symbol: "viewfinder",
                        label: model.focusMode ? "Exit Focus Mode · ⇧⌘F" : "Enter Focus Mode · ⇧⌘F",
                        onDark: controlsOnDarkPaper, active: model.focusMode, themedHoverLabel: true) {
                model.focusMode.toggle(); model.focusEditor()
            }
            .accessibilityValue(model.focusMode ? "On" : "Off")
            QuietButton(symbol: model.preferences.nightMode ? "sun.max" : "moon",
                        label: model.preferences.nightMode ? "Day writing · ⌥⌘L" : "Night writing · ⌥⌘L",
                        onDark: controlsOnDarkPaper, themedHoverLabel: true) {
                model.preferences.nightMode.toggle(); model.focusEditor()
            }
            QuietButton(symbol: "slider.horizontal.3", label: "Make it yours · ⌘,",
                        onDark: controlsOnDarkPaper, themedHoverLabel: true) { model.showStudio = true }
        }
    }

    private func emphasisButton(_ emphasis: TextEmphasis, symbol: String, title: String,
                                shortcut: KeyEquivalent) -> some View {
        let active = activeEmphasis.contains(emphasis)
        return QuietButton(symbol: symbol, label: "\(title) · ⌘\(shortcut.character.uppercased())",
                           onDark: controlsOnDarkPaper, active: active, themedHoverLabel: true) {
            NotificationCenter.default.post(name: .inkrailToggleEmphasis, object: emphasis)
        }
        .keyboardShortcut(shortcut)
        .accessibilityLabel(title)
        .accessibilityValue(active ? "On" : "Off")
    }

    private func handleStroke(_ kind: StrokeKind) {
        if model.preferences.soundEnabled {
            SoundEngine.shared.play(kind, volume: model.preferences.soundVolume,
                                    style: model.preferences.typewriterSound)
        }
        guard showsMachine, kind != .navigation, kind != .bell else { return }
        strokeSequence += 1
        let sequence = strokeSequence
        striking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.065) {
            if strokeSequence == sequence { striking = false }
        }
    }
}
