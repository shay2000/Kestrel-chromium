import XCTest
@testable import KestrelWebKit

final class ChromiumExtensionActionsTests: XCTestCase {
    private func action(_ id: String, _ name: String) -> ChromiumExtensionDescriptor {
        ChromiumExtensionDescriptor(id: id, name: name, version: "1",
                                    directory: URL(fileURLWithPath: "/fixture/\(id)"), iconURL: nil,
                                    hasAction: true, serviceWorker: false, nativeMessaging: .none)
    }

    func testKnownEmptyAndUnrelatedPinsNeedNoToolbarLookup() {
        let actions = [action("a", "First"), action("b", "Second")]
        XCTAssertTrue(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: [], temporary: nil).isEmpty)
        XCTAssertTrue(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: ["c"], temporary: nil).isEmpty)
        XCTAssertEqual(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: nil, temporary: nil), actions)
    }

    func testLivePinsPreserveOrderAndExcludeTemporaryActions() {
        let actions = [action("b", "Second"), action("a", "First"), action("c", "Popup")]
        let pins: Set<String> = ["a", "b", "c"]
        XCTAssertEqual(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: pins, temporary: "Popup"),
                       Array(actions.prefix(2)))
        XCTAssertEqual(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: ["a"], temporary: nil),
                       [actions[1]])
        XCTAssertEqual(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: nil, temporary: "Popup"),
                       Array(actions.prefix(2)))
    }

    func testUnpinnedNamesakeStillPreventsAmbiguousMatch() {
        let actions = [action("a", "Same"), action("b", "Same"), action("c", "Unique")]
        XCTAssertTrue(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: ["a"], temporary: nil).isEmpty)
        XCTAssertEqual(ChromiumExtensionDescriptor.toolbarCandidates(actions, pins: nil, temporary: nil),
                       [actions[2]])
    }
}
