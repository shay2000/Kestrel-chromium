import AppKit
import Foundation

@main @MainActor
struct CookieAcceptance {
    typealias Probe = ChromeWebStoreAcceptance
    // Exercise one switch on the actual extension page in this disposable
    // profile. Restore it before navigating to any external site.
    static func checkCategory(_ page: [String:Any]) async throws {
        let state = """
        (() => {
          const controls = [...document.querySelectorAll('.categorylist .knob')];
          const first = controls[0]?.getBoundingClientRect();
          return {count:controls.length, active:controls.filter(c=>c.getAttribute('aria-checked')==='true').length,
                  first:controls[0]?.getAttribute('aria-checked'), x:first?.x+first?.width/2, y:first?.y+first?.height/2};
        })()
        """
        for (index, expected) in [0,1,0].enumerated() {
            guard let values = try await Probe.evaluate(page,state) as? [String:Any],
                  let count = values["count"] as? Int, count > 1,
                  values["active"] as? Int == expected,
                  values["first"] as? String == (expected == 1 ? "true" : "false"),
                  let x = values["x"] as? Double, let y = values["y"] as? Double else {
                throw StoreProbeError(message:"Unexpected consent choices after reload")
            }
            Probe.record("category_selection", ["active":expected, "count":count])
            if expected == 1 { try Probe.capture("one-category") }
            if index == 2 { return }
            try await Probe.nativePageClick(page,x:x,y:y)
            await Probe.pause(1)
            _ = try await Probe.cdp(page,"Page.reload")
            await Probe.pause(2)
        }
    }

    // A regional default can differ from the synthetic banner. Keep that
    // failure visible, but finish testing the local controls independently.
    static var publicFailures: [String] = []
    static var impliedModes: [String] = []

    static func publicCheck(_ mode: String) async {
        do {
            try await inspectPublicPage(mode)
        } catch {
            publicFailures.append(mode)
            Probe.record("public_banner_failed", ["mode":mode,"reason":error.localizedDescription])
        }
    }

    static func inspectPublicPage(_ mode: String) async throws {
        let page = try await Probe.open("https://www.cookiebot.com/en/")
        await Probe.pause(8)
        let state = try await Probe.evaluate(page, """
        (() => ({loaded:location.hostname === 'www.cookiebot.com' && document.links.length > 5,
                 banner:!!document.querySelector('#CybotCookiebotDialog')?.getClientRects().length,
                 decision:window.Cookiebot?.hasResponse === true,
                 explicit:window.Cookiebot?.consent?.method === 'explicit',
                 implied:window.Cookiebot?.consent?.method === 'implied',
                 gdpr:window.Cookiebot?.regulations?.gdprApplies === true,
                 optional:['marketing','preferences','statistics'].some(k => window.Cookiebot?.consent?.[k] === true)}))()
        """) as? [String:Any] ?? [:]
        Probe.record("public_banner", ["mode":mode,"state":state])
        try Probe.capture("public-" + mode)
        // Never count an implicit regional decision as a passing opt-in
        // banner. Require an independent stock browser comparison instead.
        if state["implied"] as? Bool == true, state["optional"] as? Bool == true {
            impliedModes.append(mode)
            return
        }
        guard state["loaded"] as? Bool == true,
              state["optional"] as? Bool == false else {
            throw StoreProbeError(message:"Missing public page or unexpected opt-in at " + mode)
        }
        let awaiting = mode == "initial" || mode == "exempt"
        guard state["banner"] as? Bool == awaiting, state["decision"] as? Bool == !awaiting else {
            throw StoreProbeError(message:"Cannot verify public cookie banner at " + mode)
        }
    }

    static func exceptions(_ options: [String:Any]) async throws {
        guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted" else {
            throw StoreProbeError(message:"Disposable runner required")
        }
        for exempt in [true, false] {
            // Only the public site uses a seeded exception. Exercise the popup for loopback.
            let expression = """
            (async () => {
              if (chrome.runtime.getManifest().name !== 'Consent-O-Matic') return false;
              const {disabledPages} = await chrome.storage.sync.get({disabledPages:{}});
              for (const key of ['www.cookiebot.com']) {
                if (\(exempt)) disabledPages[key] = true;
                else delete disabledPages[key];
              }
              await chrome.storage.sync.set({disabledPages});
              return true;
            })()
            """
            let result = try await Probe.cdp(options, "Runtime.evaluate", ["expression":expression,
                "awaitPromise":true, "returnByValue":true])
            guard (result["result"] as? [String:Any])?["value"] as? Bool == true else {
                throw StoreProbeError(message:"Missing site preference")
            }
            try await Probe.toggleLocalSite(consent: true, exempt: exempt)
            let stage = exempt ? "exempt" : "reset"
            for host in ["127.0.0.1", "localhost"] {
                let page = try await Probe.open("http://" + host + ":18743/consent.html?mode=" + stage)
                await Probe.pause(6)
                let expected = exempt && host == "127.0.0.1" ? "Awaiting choices" : "Necessary only"
                guard try await Probe.evaluate(page,"document.querySelector('#result')?.innerText") as? String == expected else {
                    throw StoreProbeError(message:"Wrong cookie handling at " + host + " " + stage)
                }
                Probe.record("consent_exception",["host":host,"stage":stage,"choice":expected])
            }
            // Exempt first so a previously saved decision cannot mask a broken exception.
            await publicCheck(exempt ? stage : "enabled")
        }
    }

    static func main() async {
        do {
            Probe.app = URL(fileURLWithPath: CommandLine.arguments[1])
            Probe.output = URL(fileURLWithPath: CommandLine.arguments[2])
            try FileManager.default.createDirectory(at: Probe.output, withIntermediateDirectories: true)
            let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"]!
            for mode in ["initial","enabled","disabled"] {
                try await Probe.launch()
                await Probe.widenRunnerWindow()
                let pid = String(Probe.testedPID!)
                try Probe.command(driver,[pid,"resize","1440,900"])
                await Probe.pause(2)
                let fixture = "http://127.0.0.1:18743/consent.html?mode=" + mode
                let page = try await Probe.open(fixture)
                await Probe.pause(4)
                if mode == "enabled" {
                    for _ in 0..<40 {
                        if try await Probe.evaluate(page,"document.querySelector('#result')?.innerText") as? String == "Necessary only" { break }
                        await Probe.pause(1)
                    }
                }
                try Probe.capture("banner-" + mode)
                // Read only booleans for the four disposable fixture values.
                let expression = """
                (() => {
                  if (location.origin !== 'http://127.0.0.1:18743') return false;
                  const saved = document.querySelector('#result')?.innerText;
                  const has = k => document.cookie.split('; ').includes('test_'+k+'=1');
                  return saved === '\(mode == "enabled" ? "Necessary only" : "Awaiting choices")' &&
                    has('essential') && !['preferences','marketing','statistics'].some(has);
                })()
                """
                guard try await Probe.evaluate(page, expression) as? Bool == true else {
                    throw StoreProbeError(message:"Unexpected cookie choice in " + mode)
                }
                Probe.record("cookie_choice", ["mode":mode,"essential":true,"optional":false])
                if mode == "enabled" {
                    let unknown = try await Probe.open("http://127.0.0.1:18743/unsupported-consent.html")
                    await Probe.pause(7)
                    try Probe.capture("unsupported")
                    guard try await Probe.evaluate(unknown, """
                    document.querySelector('#result')?.textContent === 'Waiting for a choice' &&
                      [...document.querySelectorAll('aside button')].filter(b => b.checkVisibility()).length === 2
                    """) as? Bool == true else { throw StoreProbeError(message:"Unknown banner changed") }
                    Probe.record("unsupported_banner_untouched", ["visible":true])
                } else { await publicCheck(mode) }
                if mode == "disabled" { break }
                try Probe.command(driver,[pid,"menu_select","Extensions|Extension Settings and Imports…"])
                await Probe.pause(2)
                let name = "settings-" + mode
                try Probe.capture(name)
                try Probe.command(driver,[pid,"pointer-settings-category","Privacy",Probe.output.appendingPathComponent(name + ".png").path])
                await Probe.pause(1)
                try Probe.capture("privacy-" + mode)
                if mode == "enabled" {
                    let existing = Set(try await Probe.targets().compactMap { $0["id"] as? String })
                    try Probe.command(driver,[pid,"pointer","Customize cookie categories…"])
                    await Probe.pause(3)
                    try Probe.capture("categories")
                    guard let options = try await Probe.targets().first(where: {
                        !existing.contains($0["id"] as? String ?? "") &&
                        ($0["url"] as? String)?.hasSuffix("/options.html") == true
                    }), try await Probe.evaluate(options,
                        "location.protocol === 'chrome-extension:' && chrome.runtime.getManifest().name === 'Consent-O-Matic' && document.body.innerText.length > 100") as? Bool == true else {
                        throw StoreProbeError(message:"Category options did not render in the extension origin")
                    }
                    try await checkCategory(options)
                    try await exceptions(options)
                    try Probe.command(driver,[pid,"menu_select","Extensions|Extension Settings and Imports…"])
                    await Probe.pause(2)
                    try Probe.capture("return-settings")
                    try Probe.command(driver,[pid,"pointer-settings-category","Privacy",Probe.output.appendingPathComponent("return-settings.png").path])
                    await Probe.pause(1)
                }
                try Probe.command(driver,[pid,"pointer","Handle cookie banners with Consent-O-Matic"])
                await Probe.pause(1)
                try Probe.capture("pending-" + mode)
                if mode == "enabled" {
                    try Probe.command(driver,[pid,"pointer","Third-party cookies…"])
                    await Probe.pause(3)
                    try Probe.capture("cookie-controls")
                    guard try await Probe.targets().contains(where: { ($0["url"] as? String)?.hasPrefix("chrome://settings/") == true }) else {
                        throw StoreProbeError(message:"Chromium cookie settings did not open")
                    }
                }
            }
            let listing = try await Probe.open("https://chromewebstore.google.com/detail/consent-o-matic/mdjildafknihdffpkfmmpnpoiajfjnjd")
            await Probe.pause(8)
            try Probe.capture("listing")
            try Probe.save("listing.json", try await Probe.evaluate(listing,Probe.storeState))
            guard !Probe.collectCrashReports() else { throw StoreProbeError(message:"Crash in cookie checks") }
            Probe.record("local_consent_checks_passed", ["modes":3])
            guard publicFailures.isEmpty else {
                throw StoreProbeError(message:"Public consent checks failed at " + publicFailures.joined(separator:", "))
            }
            if impliedModes.isEmpty {
                try Probe.save("result.json", ["passed":true, "local":true, "public":"passed"])
            } else {
                guard impliedModes == ["initial","exempt","enabled","disabled"] else {
                    throw StoreProbeError(message:"Regional consent state changed during testing")
                }
                try Probe.save("result.json", ["local":true, "public":"pending-reference"])
            }
        } catch {
            try? Probe.capture("failure")
            try? Probe.save("result.json", ["passed":false,"error":error.localizedDescription])
            print(error.localizedDescription)
            exit(1)
        }
    }
}
