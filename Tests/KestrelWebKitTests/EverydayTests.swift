import XCTest
@testable import KestrelWebKit

final class EverydayTests: XCTestCase {
    func testSiteDetailsOnlyReceiveOrigin() throws {
        for (address, expected) in [
            ("https://example.org:443/a?key=private#b", "https://example.org"),
            ("http://localhost:8080/login", "http://localhost:8080"),
            ("https://[::1]:8080/path", "https://[::1]:8080")
        ] {
            let link = try XCTUnwrap(SiteTools.settingsURL(for: XCTUnwrap(URL(string: address))))
            XCTAssertEqual(link.host, "settings")
            XCTAssertEqual(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
                           [URLQueryItem(name: "site", value: expected)])
        }
        for unsafe in ["file:///tmp/example", "https://user:pass@example.org/", "chrome://settings"] {
            XCTAssertNil(SiteTools.settingsURL(for: try XCTUnwrap(URL(string: unsafe))))
        }
    }

    func testZoomStepsRoundTripAndClamp() {
        let larger = SiteTools.nextZoom(from: 0, larger: true)
        XCTAssertEqual(pow(1.2, larger), 1.1, accuracy: 0.001)
        XCTAssertEqual(SiteTools.nextZoom(from: larger, larger: false), 0)
        XCTAssertEqual(pow(1.2, SiteTools.nextZoom(from: 20, larger: true)), 5, accuracy: 0.001)
        XCTAssertEqual(pow(1.2, SiteTools.nextZoom(from: -20, larger: false)), 0.25, accuracy: 0.001)
    }
}
