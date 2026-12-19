import Foundation

// Stand in for SwiftPM's generated accessor when compiling a native check directly.
extension Bundle {
    static let module = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1])
        .appendingPathComponent("FixtureResources.bundle"))!
}
