/// Choices for a single HTML export. Neither belongs to the saved letter or seal.
struct InteractiveLetterOptions: Sendable {
    let effect: LetterEffect
    let password: String?
}

enum LetterEffect: String, CaseIterable, Sendable {
    case none, butterflies, poppers, snow, fireworks

    var label: String {
        switch self {
        case .none: return "None"
        case .butterflies: return "Butterflies"
        case .poppers: return "Party poppers"
        case .snow: return "Christmas snow"
        case .fireworks: return "New Year fireworks"
        }
    }
}
