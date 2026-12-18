import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Only a stable GitHub release can be offered. A local preview can upgrade
/// to the stable release with the same three version numbers.
public enum ReleaseCheck: Equatable, Sendable {
    case current
    case available(String)
    case failed(String)

    public static let releasePage = URL(string: "https://github.com/Aaryanverma/inkrail/releases/latest")!

    public static let installedVersion: String? = {
        var info = Bundle.main.infoDictionary
        // SwiftPM's unbundled executable has no app Info.plist.
        if Bundle.main.bundleURL.pathExtension != "app" {
            let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            if let data = try? Data(contentsOf: source.appendingPathComponent("packaging/Info.plist")) {
                info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            }
        }
        let version = (info?["InkrailReleaseVersion"] ?? info?["CFBundleShortVersionString"]) as? String
        return version.flatMap { Version($0)?.name }
    }()

    private struct Version {
        let name: String
        let numbers: [Int32]
        let preview: Bool

        init?(_ tag: String) {
            let name = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let parts = name.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            let numbers = parts[0].split(separator: ".").compactMap { Int32($0) }
            guard numbers.count == 3, numbers.map(String.init).joined(separator: ".") == parts[0] else { return nil }
            if parts.count == 2 {
                guard parts[1].range(of: #"\A[a-zA-Z0-9]+(?:\.[a-zA-Z0-9]+)*\z"#,
                                     options: .regularExpression) != nil else { return nil }
            }
            self.name = name
            self.numbers = numbers
            self.preview = parts.count == 2
        }
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    public static func check() async -> ReleaseCheck {
        await check(installed: installedVersion) { request in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForResource = 10
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
            configuration.urlCache = nil
            let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            return try await session.data(for: request)
        }
    }

    static func check(installed: String?,
                      load: (URLRequest) async throws -> (Data, URLResponse)) async -> ReleaseCheck {
        guard let installed, let current = Version(installed) else {
            return .failed("Inkrail couldn’t read the installed version.")
        }
        let endpoint = URL(string: "https://api.github.com/repos/Aaryanverma/inkrail/releases/latest")!
        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.setValue("Inkrail", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let unavailable = ReleaseCheck.failed("Inkrail couldn’t check for updates. Check your connection or try again later.")
        guard let (data, response) = try? await load(request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return unavailable }
        guard data.count <= 1_048_576,
              let release = try? JSONDecoder().decode(Release.self, from: data),
              !release.draft, !release.prerelease,
              let latest = Version(release.tag_name), !latest.preview else {
            return .failed("Inkrail couldn’t verify the latest release. Try again later.")
        }
        let newer = current.numbers.lexicographicallyPrecedes(latest.numbers)
            || (current.preview && current.numbers == latest.numbers)
        return newer ? .available(latest.name) : .current
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
