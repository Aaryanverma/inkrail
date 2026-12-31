import SwiftUI

@MainActor
struct LetterQRPreview: View {
    let image: NSImage
    let direct: Bool
    let protected: Bool

    static func confirm(_ card: LetterQRCard, protected: Bool) throws -> Bool {
        guard let image = NSImage(data: card.png) else { throw CocoaError(.fileReadCorruptFile) }
        let view = Self(image: image, direct: card.direct, protected: protected)
        let content = NSHostingController(rootView: view)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: content.view.fittingSize),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Inkrail QR card"
        panel.contentViewController = content
        panel.center()
        defer { panel.orderOut(nil) }
        return NSApp.runModal(for: panel) == .OK
    }

    var body: some View {
        HStack(spacing: 26) {
            Image(nsImage: image)
                .resizable().scaledToFit()
                .frame(width: 320, height: 480)
                .shadow(color: .black.opacity(0.15), radius: 8, y: 5)
                .accessibilityLabel(direct ? "QR code containing the letter" : "QR code opening the Inkrail reader")
            VStack(alignment: .leading, spacing: 16) {
                Text(direct ? "Scan, then tap the seal" : "Send the original PNG")
                    .font(.custom("Georgia", size: 22))
                Text(direct
                     ? "The code holds the entire letter. You can send the PNG, print it, or choose the original PNG in the Inkrail reader."
                     : "This letter is too large for one code. Attach the PNG as a file or document. The recipient scans the code to open the reader, then chooses that PNG.")
                if !direct {
                    Text("A screenshot or printout loses the letter. Sending the card as a photo can also remove it.")
                }
                Text(protected ? "Your seal is visible on the card. The same password protects the letter. Send it separately."
                               : "Anyone with the card can read this letter.")
                    .foregroundColor(.secondary)
                HStack {
                    Button("Cancel") { NSApp.stopModal(withCode: .cancel) }
                        .keyboardShortcut(.cancelAction)
                    Button("Save PNG…") { NSApp.stopModal(withCode: .OK) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(DeskPrimaryButtonStyle())
                }
                .padding(.top, 4)
            }
            .frame(width: 246, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(26)
        .font(.system(size: 14))
        .foregroundColor(DeskPalette.ink)
        .background(DeskPalette.paper)
        .preferredColorScheme(.light)
    }
}
