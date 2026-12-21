import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InkrailCore

final class ReleaseCheckTests: XCTestCase {
    private func check(_ installed: String, _ body: String, status: Int = 200) async -> ReleaseCheck {
        await ReleaseCheck.check(installed: installed) { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/repos/Aaryanverma/inkrail/releases/latest")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Inkrail")
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status,
                                                   httpVersion: nil, headerFields: nil)!)
        }
    }

    func testStableReleasesCompareNumerically() async {
        for (installed, tag, expected) in [
            ("0.1.9", "v0.1.10", ReleaseCheck.available("0.1.10")),
            ("0.1.10", "0.1.10", .current),
            ("0.10.0", "v0.9.12", .current),
            ("0.2.0-rc.1", "v0.2.0", .available("0.2.0")),
            ("1.0.0-beta", "v0.2.1", .current),
            ("1.9.9", "v2.0.0", .available("2.0.0"))
        ] {
            let result = await check(installed, """
                {"tag_name":"\(tag)","draft":false,"prerelease":false,"html_url":"https://example.invalid/"}
                """)
            XCTAssertEqual(result, expected, "\(installed) vs \(tag)")
        }
        XCTAssertEqual(ReleaseCheck.releasePage.absoluteString, "https://github.com/Aaryanverma/inkrail/releases/latest")
    }

    func testUnverifiedReleasesAreNeverReportedAsCurrentOrAvailable() async {
        let tags = ["", "v", "1.0", "1.01.2", "v1.2.3/redirect", "1.0.0-rc", "1.2.3.4", "2147483648.0.0"]
        let invalid = tags.map { #"{"tag_name":"\#($0)","draft":false,"prerelease":false}"# }
        for body in invalid + [
            "invalid", "{}", #"{"tag_name":"v1.0.0"}"#,
            #"{"tag_name":"v1.0.0","draft":true,"prerelease":false}"#,
            #"{"tag_name":"v1.0.0","draft":false,"prerelease":true}"#
        ] {
            guard case .failed = await check("0.2.0", body) else {
                return XCTFail("Accepted an invalid release: \(body)")
            }
        }
    }

    func testErrorsDoNotMasqueradeAsUpToDate() async {
        let body = #"{"tag_name":"v1.0.0","draft":false,"prerelease":false}"#
        for code in [302, 403, 404, 429, 500] {
            guard case .failed = await check("0.2.0", body, status: code) else {
                return XCTFail("Accepted HTTP \(code)")
            }
        }
        let offline = await ReleaseCheck.check(installed: "0.2.0") { _ in throw URLError(.notConnectedToInternet) }
        guard case .failed = offline else { return XCTFail("Expected a network error") }
        let unknown = await ReleaseCheck.check(installed: nil) { _ in
            XCTFail("Should not contact GitHub without a local version")
            throw URLError(.badURL)
        }
        guard case .failed = unknown else { return XCTFail("Expected an installed version error") }
    }
}
