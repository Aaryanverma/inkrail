/// Choices for a single export. These stay out of the saved letter and seal.
struct InteractiveLetterOptions: Sendable {
    enum Destination: Sendable { case html, readerLink, qrCard }
    static let defaultFanPhotos = true

    let effect: LetterEffect
    let password: String?
    var fanPhotos = Self.defaultFanPhotos
    var destination = Destination.html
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
