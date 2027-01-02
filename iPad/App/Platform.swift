import UIKit
import SwiftUI

// Keep the shared TextKit and drawing code in the same coordinate system.
typealias NSFont = UIFont
typealias NSColor = UIColor
typealias NSPoint = CGPoint
typealias NSRect = CGRect
typealias NSSize = CGSize

extension UIColor {
    convenience init(calibratedRed: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.init(red: calibratedRed, green: green, blue: blue, alpha: alpha)
    }
}

extension Color {
    init(nsColor: UIColor) { self.init(uiColor: nsColor) }
}

struct DeskPopUp<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var choices: [Value]
    var label: (Value) -> String
    var usesOliveHighlight = false

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(choices, id: \.self) { choice in Text(label(choice)).tag(choice) }
            }
        } label: {
            HStack {
                Text(label(selection)).font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
                    .foregroundStyle(.white).frame(width: 24, height: 24)
                    .background(DeskPalette.accent.gradient, in: RoundedRectangle(cornerRadius: 5))
            }
            .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 4)
            .background(DeskPalette.paper, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DeskPalette.ink.opacity(0.24)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(label(selection))
    }
}

/// In a small window or above a software keyboard, allow the whole dialog
/// to scroll, including the confirmation row.
struct TabletPanel: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { proxy in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .tint(DeskPalette.accent)
        .background(DeskPalette.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
    }
}
