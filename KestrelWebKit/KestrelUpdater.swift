#if canImport(Sparkle)

import Combine
import Sparkle

/// Owns Sparkle's native updater and exposes menu validation to SwiftUI.
@MainActor
final class KestrelUpdater: ObservableObject {
    private let controller: SPUStandardUpdaterController

#if DEBUG
    @MainActor
    private final class TestFeedDelegate: NSObject, SPUUpdaterDelegate {
        let feedURLStringValue: String?

        init(feedURLString: String?) {
            feedURLStringValue = feedURLString
        }

        func feedURLString(for updater: SPUUpdater) -> String? {
            feedURLStringValue
        }
    }

    private var testFeedDelegate: TestFeedDelegate?

    var effectiveFeedURL: URL? {
        controller.updater.feedURL
    }

    init(testingFeedURLString: String?, startingUpdater: Bool = false) {
        let delegate = TestFeedDelegate(feedURLString: testingFeedURLString)
        testFeedDelegate = delegate
        controller = SPUStandardUpdaterController(
            startingUpdater: startingUpdater,
            updaterDelegate: delegate,
            userDriverDelegate: nil
        )
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }
#endif

    @Published private(set) var canCheckForUpdates = false

    init() {
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}

#endif
