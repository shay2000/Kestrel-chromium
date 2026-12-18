import Foundation
import Sparkle

@MainActor
final class UpdaterFixtureRecorder: NSObject, SPUUpdaterDelegate {
    private let feedURLStringValue: String
    private let outputURL: URL
    private let timeout: TimeInterval

    private var feedRequestCount = 0
    private var didFinishLoading: [String: Any]?
    private var updateFound: [String: Any]?
    private var noUpdate: [String: Any]?
    private var aborted: [String: Any]?
    private var finished: [String: Any]?
    private var downloaded = false
    private var didWriteOutput = false
    private var outputError: String?

    init(feedURLString: String, outputURL: URL, timeout: TimeInterval = 20) {
        feedURLStringValue = feedURLString
        self.outputURL = outputURL
        self.timeout = timeout
    }

    func hasFinished() -> Bool {
        finished != nil && outputError == nil && didWriteOutput
    }

    func exitCodeForFinishedRun() -> Int32 {
        if outputError != nil {
            return 1
        }
        return hasFinished() ? 0 : 3
    }

    func startTimeout() {
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.didWriteOutput else { return }
                self.writeOutput(timedOut: true)
                exit(3)
            }
        }
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        feedRequestCount += 1
        return feedURLStringValue
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        let signing = Self.signingStatusDescription(appcast.signingValidationStatus)
        let payload: [String: Any] = [
            "itemCount": appcast.items.count,
            "signingStatus": signing.name,
            "signingValidationStatus": signing.name,
            "signingStatusRawValue": signing.rawValue,
        ]
        didFinishLoading = payload
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        guard let feed = URL(string: feedURLStringValue),
              item.fileURL == feed.deletingLastPathComponent().appendingPathComponent("payload") else {
            FileHandle.standardError.write(Data("Unexpected fixture enclosure URL\n".utf8))
            exit(2)
        }
        let payload: [String: Any] = [
            "versionString": item.versionString,
            "displayVersionString": item.displayVersionString,
            "fileURL": item.fileURL?.absoluteString ?? NSNull(),
            "contentLength": Int(item.contentLength),
        ]
        updateFound = payload
    }

    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        // Sparkle calls this synchronously before extraction. The fixture
        // contains inert bytes and must never reach the installer.
        downloaded = true
        writeOutput(timedOut: false)
        exit(outputError == nil ? 0 : 1)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let nsError = error as NSError
        var payload: [String: Any] = [
            "code": nsError.code,
            "domain": nsError.domain,
            "description": nsError.localizedDescription,
        ]
        if let reasonNumber = nsError.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber {
            let reason = reasonNumber.int32Value
            payload["reason"] = Int(reason)
            payload["reasonName"] = Self.noUpdateReasonName(reason)
        } else {
            payload["reason"] = NSNull()
            payload["reasonName"] = NSNull()
        }
        noUpdate = payload
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        aborted = Self.errorDescription(error)
    }

    func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: Error?
    ) {
        let check = Self.updateCheckDescription(updateCheck)
        let errorPayload: Any = error.map { Self.errorDescription($0) } ?? NSNull()
        let payload: [String: Any] = [
            "checkType": check.name,
            "updateCheck": check.name,
            "checkRawValue": check.rawValue,
            "updateCheckRawValue": check.rawValue,
            "error": errorPayload,
        ]
        finished = payload
        writeOutput(timedOut: false)
        DispatchQueue.main.async {
            exit(0)
        }
    }

    private func currentPayload(timedOut: Bool) -> [String: Any] {
        let requestedFeed: Any = feedRequestCount > 0 ? feedURLStringValue : NSNull()
        return [
            "feedRequested": feedRequestCount > 0,
            "feedRequestCount": feedRequestCount,
            "requestedFeedURL": requestedFeed,
            "didFinishLoading": didFinishLoading ?? NSNull(),
            "updateFound": updateFound ?? NSNull(),
            "noUpdate": noUpdate ?? NSNull(),
            "aborted": aborted ?? NSNull(),
            "finished": finished ?? NSNull(),
            "timedOut": timedOut,
            "downloaded": downloaded,
        ]
    }

    func writeOutput(timedOut: Bool) {
        guard !didWriteOutput else { return }
        didWriteOutput = true
        do {
            let data = try JSONSerialization.data(
                withJSONObject: currentPayload(timedOut: timedOut),
                options: [.prettyPrinted, .sortedKeys]
            )
            try FileManager.default.createDirectory(
                at: outputURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: outputURL, options: .atomic)
        } catch {
            outputError = String(describing: error)
            FileHandle.standardError.write(
                Data("error: failed to write updater fixture output: \(error)\n".utf8)
            )
        }
    }

    private static func errorDescription(_ error: Error) -> [String: Any] {
        let nsError = error as NSError
        let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        return [
            "underlyingCode": underlying?.code ?? 0,
            "code": nsError.code,
            "domain": nsError.domain,
            "description": nsError.localizedDescription,
        ]
    }

    private static func signingStatusDescription(
        _ status: SPUAppcastSigningValidationStatus
    ) -> (name: String, rawValue: Int) {
        switch status {
        case .skipped:
            return ("skipped", status.rawValue)
        case .succeeded:
            return ("succeeded", status.rawValue)
        case .failed:
            return ("failed", status.rawValue)
        @unknown default:
            return ("unknown", status.rawValue)
        }
    }

    private static func noUpdateReasonName(_ reason: Int32) -> String {
        switch reason {
        case 0:
            return "SPUNoUpdateFoundReasonUnknown"
        case 1:
            return "SPUNoUpdateFoundReasonOnLatestVersion"
        case 2:
            return "SPUNoUpdateFoundReasonOnNewerThanLatestVersion"
        case 3:
            return "SPUNoUpdateFoundReasonSystemIsTooOld"
        case 4:
            return "SPUNoUpdateFoundReasonSystemIsTooNew"
        case 5:
            return "SPUNoUpdateFoundReasonHardwareDoesNotSupportARM64"
        default:
            return "SPUNoUpdateFoundReason(\(reason))"
        }
    }

    private static func updateCheckDescription(
        _ updateCheck: SPUUpdateCheck
    ) -> (name: String, rawValue: Int) {
        switch updateCheck {
        case .updates:
            return ("updates", updateCheck.rawValue)
        case .updatesInBackground:
            return ("updatesInBackground", updateCheck.rawValue)
        case .updateInformation:
            return ("updateInformation", updateCheck.rawValue)
        @unknown default:
            return ("unknown", updateCheck.rawValue)
        }
    }
}

func isLoopbackFixtureFeedURL(_ feed: String) -> Bool {
    guard let components = URLComponents(string: feed),
          let scheme = components.scheme?.lowercased(),
          scheme == "http",
          let host = components.host?.lowercased(),
          host == "127.0.0.1" || host == "localhost",
          let port = components.port,
          (1...65535).contains(port),
          components.user == nil,
          components.password == nil,
          components.path == "/appcast.xml",
          components.query == nil,
          components.fragment == nil
    else {
        return false
    }
    return true
}

@MainActor
func runUpdaterFixtureHost() -> Never {
    let environment = ProcessInfo.processInfo.environment
    guard let feed = environment["KESTREL_UPDATER_TEST_FEED"], !feed.isEmpty else {
        FileHandle.standardError.write(
            Data("error: KESTREL_UPDATER_TEST_FEED is required\n".utf8)
        )
        exit(2)
    }
    guard let outputPath = environment["KESTREL_UPDATER_TEST_OUTPUT"], !outputPath.isEmpty else {
        FileHandle.standardError.write(
            Data("error: KESTREL_UPDATER_TEST_OUTPUT is required\n".utf8)
        )
        exit(2)
    }
    guard isLoopbackFixtureFeedURL(feed) else {
        FileHandle.standardError.write(
            Data("error: KESTREL_UPDATER_TEST_FEED must be a loopback HTTP URL with an explicit port and path /appcast.xml\n".utf8)
        )
        exit(2)
    }

    let recorder = UpdaterFixtureRecorder(
        feedURLString: feed,
        outputURL: URL(fileURLWithPath: outputPath)
    )
    recorder.startTimeout()
    if environment["KESTREL_FIXTURE_DOWNLOAD"] == "1" {
        guard Bundle.main.object(forInfoDictionaryKey: "SURequireSignedFeed") as? Bool == true,
              let home = environment["CFFIXED_USER_HOME"],
              let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              cache.resolvingSymlinksInPath().path.hasPrefix(URL(fileURLWithPath: home).resolvingSymlinksInPath().path + "/")
        else {
            FileHandle.standardError.write(Data("Expected signed feed and disposable cache\n".utf8))
            exit(2)
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: recorder,
                                                      userDriverDelegate: nil)
        controller.updater.checkForUpdatesInBackground()
        withExtendedLifetime(controller) { RunLoop.main.run() }
    } else {
        let updater = KestrelUpdater(testingDelegate: recorder, startingUpdater: true)
        updater.checkForUpdateInformationForTesting()
        withExtendedLifetime(updater) { RunLoop.main.run() }
    }
    recorder.writeOutput(timedOut: true)
    exit(recorder.exitCodeForFinishedRun())
}

MainActor.assumeIsolated {
    runUpdaterFixtureHost()
}
