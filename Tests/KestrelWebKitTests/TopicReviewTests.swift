import XCTest
@testable import KestrelWebKit

final class TopicReviewTests: XCTestCase {
    func testScopeAndExclusionPrecedeSummaryAndSimilarity() {
        let group = TabGroup(name: "Transport")
        var vehicle = BrowserTab(title: "Electric vehicle", urlString: "https://one.example/sensitive?q=private")
        vehicle.group = group
        var excluded = BrowserTab(title: "Excluded title", urlString: "https://excluded.example")
        excluded.group = group
        var token = BrowserTab(title: "Agent URL", urlString: "http://127.0.0.1/mcp/example/mcp")
        token.group = group
        let pages = TopicReview.pages([vehicle, excluded, token, BrowserTab(title: "Outside", urlString: "https://outside.example")],
            group: group.id, excluding: [excluded.id])
        XCTAssertEqual(pages, [.init(id: vehicle.id, title: "Electric vehicle", host: "one.example")])
        XCTAssertEqual(TopicReview.summary(pages), "1 page across 1 site · electric, vehicle")
        var evidence = [String]()
        let matches = TopicReview.ranked(pages, query: "car") { query, title in
            evidence.append(title)
            return 0.85
        }
        XCTAssertEqual(evidence, ["Electric vehicle"])
        XCTAssertEqual(matches, [vehicle.id])
    }

    func testExactMatchesPrecedeSemanticResultsAndWorkOffline() {
        let car = BrowserTab(title: "Electric vehicle", urlString: "https://one.example")
        let exact = BrowserTab(title: "Car reviews", urlString: "https://two.example")
        let pages = TopicReview.pages([car, exact], group: nil, excluding: [])
        XCTAssertEqual(TopicReview.ranked(pages, query: "car") { _, _ in 0.9 }, [exact.id, car.id])
        XCTAssertEqual(TopicReview.ranked(pages, query: "car") { _, _ in nil }, [exact.id])
        XCTAssertEqual(TopicReview.ranked(pages, query: "car") { _, _ in .nan }, [exact.id])
    }
}
