/// Geometry shared by the native editor and its paper-stage host.
/// Positions and sizes use points in a top-origin coordinate system.
public enum PaperFeedLayout {
    // Top leaves a little more of the viewport visible below the writing line.
    private static func spaceBelowCaret(_ position: PaperStartPosition) -> Double {
        position == .bottom ? 4 : 28
    }

    public static func editorHeight(paperHeight: Double, position: PaperStartPosition,
                                    motion _: PaperMotion = .sheet, showsMachine: Bool = true) -> Double {
        // Without the machine, leave just enough room for the bottom controls.
        #if os(iOS)
        // Recover some space above the keyboard in short landscape windows.
        // Top mode needs more clearance for lines below the insertion point.
        let reserve = position == .bottom ? 34.0 : 14.0
        let compact = min(reserve, max(0, (440 - finite(paperHeight)) / 2))
        let writingLineInset = showsMachine ? 176 - compact : 88.0
        #else
        let writingLineInset = showsMachine ? 176.0 : 88.0
        #endif
        return max(1, finite(paperHeight) - writingLineInset + spaceBelowCaret(position))
    }

    /// Maximum visible caret bottom, measured from the viewport's top edge.
    public static func caretLimit(viewportHeight: Double, position: PaperStartPosition) -> Double {
        let height = finite(viewportHeight)
        return max(position == .bottom ? 1 : 100, height - spaceBelowCaret(position))
    }

    /// Leading whitespace places an empty bottom-starting letter at the feed
    /// line without inserting whitespace characters into the document.
    public static func topInset(viewportHeight: Double, lineHeight: Double,
                                position: PaperStartPosition) -> Double {
        guard position == .bottom else { return 68 }
        return max(68, caretLimit(viewportHeight: viewportHeight, position: position)
                   - max(0, finite(lineHeight)))
    }

    /// Desired clip origin for a caret measured in document coordinates.
    /// The native scroll view remains responsible for constraining the result
    /// to the actual document extent. Top mode preserves an existing offset;
    /// bottom mode feeds backward as text is deleted as well as forward.
    public static func desiredScrollOffset(caretBottom: Double, currentOffset: Double,
                                           viewportHeight: Double,
                                           position: PaperStartPosition) -> Double {
        let required = caretBottom - caretLimit(viewportHeight: viewportHeight, position: position)
        if position == .bottom { return max(0, required) }
        return max(0, max(currentOffset, required))
    }

    private static func finite(_ value: Double) -> Double {
        value.isFinite ? value : 0
    }
}
