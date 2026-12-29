import AppKit
import SwiftUI

@main
@MainActor
struct InkrailApp: App {
    @NSApplicationDelegateAdaptor(InkrailDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var ambientPlayer = AmbientPlayer()

    var body: some Scene {
        Window("Inkrail", id: "writing-desk") {
            WritingDesk()
                .environmentObject(model)
                .environmentObject(ambientPlayer)
                .frame(minWidth: 660, minHeight: 580)
                .onAppear {
                    delegate.model = model
                    SoundEngine.shared.prepare(style: model.preferences.typewriterSound)
                }
                .onChange(of: model.preferences.ambientVolume) { ambientPlayer.setVolume($0) }
                .onChange(of: model.preferences.ambientSound) { selection in
                    // A desk preset may have already started the selected loop.
                    if let playing = ambientPlayer.playing, playing != selection { ambientPlayer.stop() }
                }
                .onChange(of: model.focusMode) { focused in
                    if focused { ambientPlayer.stop() }
                }
                .onDisappear { ambientPlayer.stop() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 820)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Inkrail") {
                    var options: [NSApplication.AboutPanelOptionKey: Any] = [
                        .applicationName: "Inkrail",
                        .credits: NSAttributedString(string: "Made with ❤︎ by Aaryan Verma")
                    ]
                    if let icon = InkrailAppIcon.image() { options[.applicationIcon] = icon }
                    NSApp.orderFrontStandardAboutPanel(options: options)
                }
                Button("Check for Updates…") {
                    model.openStudio(.checkForUpdates)
                }
                .disabled(model.showStudio || model.showLibrary || model.sealEditorPage != nil
                          || model.interactiveExportPage != nil || model.polaroidEditorPage != nil)
            }
            CommandGroup(replacing: .newItem) {
                Button("New Letter") { model.createPage() }.keyboardShortcut("n")
                Button("Add Page") { model.addSheet() }
                    .keyboardShortcut(.return)
                    .disabled(!canChangeSheets)
                Button("Import Text or Markdown…") { model.importText() }.keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { model.saveNow() }.keyboardShortcut("s")
                Button("Export Interactive Letter") { model.exportInteractiveLetter() }
                    .disabled(!model.canSealSelectedPage)
                Button("Export Letter as PDF…") { model.exportPDF() }
                    .disabled(model.selectedPage == nil || model.paperSizeForExport == nil)
                Button("Export Text-Only PDF…") { model.exportPDF(textOnly: true) }
                    .disabled(model.selectedPage == nil || model.paperSizeForExport == nil)
                Button("Export Rich Text (RTF)…") { model.exportRTF() }
                    .disabled(model.selectedPage == nil)
                Button("Export Text…") { model.export() }.keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Export Markdown…") { model.export(markdown: true) }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Make It Yours…") { model.showStudio = true }.keyboardShortcut(",")
            }
            CommandMenu("Writing") {
                Button("Open Letter Box") { model.showLibrary = true }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Previous Page") { model.selectSheet(model.sheetIndex - 1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                    .disabled(!canChangeSheets || model.sheetIndex == 0)
                Button("Next Page") { model.selectSheet(model.sheetIndex + 1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                    .disabled(!canChangeSheets || model.sheetIndex + 1 >= model.selectedSheets.count)
                Button("Remove Blank Page") { model.removeBlankSheet() }
                    .disabled(!canChangeSheets || !model.canRemoveSheet)
                Divider()
                Button(model.selectedSheet?.polaroids.isEmpty == false ? "Edit Polaroids…" : "Add Polaroid…") {
                    model.openPolaroidEditor()
                }
                .disabled(!canChangeSheets)
                Button(model.selectedPage?.seal == nil ? "Seal Letter…" : "Edit Seal…") { model.openSealEditor() }
                    .disabled(!model.canSealSelectedPage)
                Button("Clear Inline Formatting") {
                    NSApp.sendAction(#selector(InkTextView.clearLetterFormatting(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("\\")
                .disabled(model.selectedPage == nil || model.showLibrary || model.showStudio)
                Divider()
                Toggle("Focus Mode", isOn: $model.focusMode)
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Toggle("Night Writing", isOn: $model.preferences.nightMode)
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Toggle("Mechanical Sounds", isOn: $model.preferences.soundEnabled)
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button(ambientPlayer.playing == nil ? "Play Ambient Sound" : "Stop Ambient Sound") {
                    if !ambientPlayer.toggle(model.preferences.ambientSound, volume: model.preferences.ambientVolume),
                       !model.showStudio {
                        model.openStudio(.sound)
                    }
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(ambientPlayer.playing == nil && (model.showLibrary || model.sealEditorPage != nil
                          || model.interactiveExportPage != nil || model.polaroidEditorPage != nil))
                Divider()
                Button("Show Local Files") { model.revealStorage() }
            }
        }
    }

    private var canChangeSheets: Bool {
        model.selectedSheet != nil && !model.showLibrary && !model.showStudio
            && model.sealEditorPage == nil && model.interactiveExportPage == nil && model.polaroidEditorPage == nil
    }
}

@MainActor
final class InkrailDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        InkrailAppIcon.install()
        NSApp.activate(ignoringOtherApps: true)
        // AppKit also creates a transparent, borderless window at launch for
        // cursor badges. Giving it the desk background paints a box over text.
        for window in NSApp.windows where window.canBecomeMain && window.styleMask.contains(.titled) {
            window.titlebarAppearsTransparent = true
            window.backgroundColor = NSColor(calibratedRed: 0.10, green: 0.105, blue: 0.10, alpha: 1)
            window.isMovableByWindowBackground = false
        }
    }
    func applicationDidResignActive(_ notification: Notification) { _ = model?.flush() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        if model.waitForExports({ [weak self] succeeded in
            sender.reply(toApplicationShouldTerminate: succeeded && self?.confirmSavedWriting() == true)
        }) { return .terminateLater }
        return confirmSavedWriting() ? .terminateNow : .terminateCancel
    }

    private func confirmSavedWriting() -> Bool {
        guard let model, !model.saveNow() else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Some writing has not been saved."
        alert.informativeText = "Cancel to export a copy, or quit and lose the unsaved changes."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Without Saving")
        return alert.runModal() == .alertSecondButtonReturn
    }
}
