// Disposable Mac, public pages only. Collect aggregate CDP counters, never
// request URLs, cookies, headers, form values or response bodies.
import AppKit
import Foundation

@main @MainActor
struct BlockerAcceptance {
    typealias Probe = ChromeWebStoreAcceptance
    static var blockedScrollChecks: [String] = []
    static let sites = [
        ("wikipedia", "https://en.wikipedia.org/wiki/Web_browser"),
        ("ars", "https://arstechnica.com/"),
        ("guardian", "https://www.theguardian.com/international"),
        ("verge", "https://www.theverge.com/"),
        ("mdn", "https://developer.mozilla.org/en-US/docs/Web/CSS")
    ]
    static func visit(_ site: String, _ url: String, _ mode: String) async throws {
        let page = try await Probe.open("http://localhost:18743/index.html?visit=" + site + mode)
        _ = try await Probe.cdp(page, "Network.enable")
        _ = try await Probe.cdp(page, "Network.setCacheDisabled", ["cacheDisabled": true])
        var requests = 0, finished = 0, failed = 0, blocked = 0, bytes = 0, status = 0
        Probe.observeNetwork = { event in
            guard let params = event["params"] as? [String: Any] else { return }
            switch event["method"] as? String {
            case "Network.requestWillBeSent": requests += 1
            case "Network.loadingFinished":
                finished += 1
                bytes += params["encodedDataLength"] as? Int ?? 0
            case "Network.loadingFailed":
                if (params["errorText"] as? String)?.contains("ERR_BLOCKED_BY_CLIENT") == true { blocked += 1 }
                else { failed += 1 }
            case "Network.responseReceived":
                if params["type"] as? String == "Document", status == 0,
                   let response = params["response"] as? [String: Any] { status = response["status"] as? Int ?? 0 }
            default: break
            }
        }
        defer { Probe.observeNetwork = nil }
        _ = try await Probe.cdp(page, "Page.navigate", ["url": url])
        await Probe.pause(7)
        let expression = """
        (()=>({title:document.title,chars:document.body?.innerText.length || 0,
          links:document.links.length, images:[...document.images].filter(i=>i.naturalWidth>0).length,
          broken:[...document.images].filter(i=>i.complete && i.currentSrc && !i.naturalWidth).length,
          overflow:document.documentElement.scrollWidth-innerWidth, heading:document.querySelector('h1,h2')?.innerText.slice(0,100),
          dcl:Math.round(performance.getEntriesByType('navigation')[0]?.domContentLoadedEventEnd || 0)}))()
        """
        let state = try await Probe.evaluate(page, expression) as? [String: Any] ?? [:]
        Probe.observeNetwork = nil
        Probe.record("site", ["mode":mode,"site":site,"requests":requests,"finished":finished,
            "failed":failed,"blocked":blocked,"bytes":bytes,"status":status,"page":state])
        let capture = try Probe.capture(mode + "-" + site)
        if mode == "exception" {
            // Verify filtering independently from navigation. An exempt site
            // may present a consent wall. Never accept terms in the audit.
            guard status == 200, (state["chars"] as? Int ?? 0) > 300, blocked == 0 else {
                throw StoreProbeError(message: "Exempt page failed to render without client blocks")
            }
            Probe.record("exception_network", ["site":site, "blocked":blocked, "status":status])
            return
        }
        // The documentation sidebar scrolls independently on a wide display.
        let wheelX = try await Probe.evaluate(page, "Math.floor(innerWidth / 2)") as? Int ?? 400
        let startY = try await Probe.evaluate(page, "scrollY") as? Double ?? 0
        _ = try await Probe.cdp(page, "Input.dispatchMouseEvent",
            ["type":"mouseWheel","x":wheelX,"y":310,"deltaX":0,"deltaY":550])
        await Probe.pause(1)
        let scroll = try await Probe.evaluate(page, "scrollY")
        Probe.record("scroll", ["mode":mode,"site":site,"x":wheelX,"startY":startY,"y":scroll])
        guard status == 200, (state["chars"] as? Int ?? 0) > 300,
              (state["links"] as? Int ?? 0) > 5 else {
            throw StoreProbeError(message: "Inspect the rendered page for " + site)
        }
        guard let endY = scroll as? Double, endY > startY else {
            // Record only this visibly identified legal wall as untested.
            // Other immobile pages remain failures, including ordinary Guardian pages.
            let text = capture.map(\.text).joined(separator: " ")
            guard site == "guardian", text.contains("Legal Terms and Privacy"), text.contains("Continue") else {
                throw StoreProbeError(message: "Wheel did not move the main document")
            }
            blockedScrollChecks.append(mode + "/" + site)
            Probe.record("scroll_unverified", ["mode":mode,"site":site,"reason":"legal terms dialog"])
            print("::warning::Guardian homepage blocked by terms in " + mode + ". Checking its public privacy page separately.")
            try await visit("guardian-privacy", "https://www.theguardian.com/help/privacy-policy", mode)
            return
        }
        if site.hasPrefix("guardian") {
            guard try await Probe.evaluate(page, "location.origin === 'https://www.theguardian.com'") as? Bool == true else {
                throw StoreProbeError(message:"Guardian navigation left the expected origin")
            }
            try Probe.capture(mode + "-" + site + "-scrolled")
        }
        guard ["wikipedia","ars","mdn"].contains(site) else { return }
        // Resolve relative and rewritten links as the browser does. Restrict
        // clicks to visible same-origin article links, excluding account UI.
        let point = try await Probe.evaluate(page, """
        (() => {
          const options = {
            wikipedia: ['#mw-content-text p a', '/wiki/'],
            ars: ['h2 a, h3 a, article a', '/'],
            mdn: ['main p a, main li a', '/en-US/docs/']
          };
          const [selector,prefix] = options['\(site)'];
          for (const a of document.querySelectorAll(selector)) {
            if (a.origin !== location.origin || !a.pathname.startsWith(prefix) ||
                a.pathname === location.pathname || a.pathname.includes(':') || a.hash ||
                a.search || a.target === '_blank' || a.innerText.trim().length < 5) continue;
            if ('\(site)' === 'ars' && !a.pathname.split('/').some(part => /^20[0-9]{2}$/.test(part))) continue;
            a.scrollIntoView({block:'center',behavior:'instant'});
            const r = a.getClientRects()[0];
            if (!r || r.width < 15) continue;
            const x = r.x + r.width/2, y = r.y + r.height/2;
            if (a.contains(document.elementFromPoint(x,y))) return {x,y,path:a.pathname,from:location.pathname};
          }
          return null;
        })()
        """) as? [String:Any]
        guard let point, let x = point["x"] as? Double, let y = point["y"] as? Double,
              let path = point["path"] as? String, let from = point["from"] as? String else {
            throw StoreProbeError(message: "No visible article link")
        }
        await Probe.pause(0.35)
        try await Probe.nativePageClick(page,x:x,y:y)
        await Probe.pause(5)
        try Probe.capture(mode + "-" + site + "-article")
        guard try await Probe.evaluate(page, "location.pathname") as? String == path,
              try await Probe.evaluate(page, "document.body.innerText.length > 300") as? Bool == true else {
            throw StoreProbeError(message: "Article did not render at the selected path")
        }
        func history(_ stage: String) async throws -> (index: Int, steps: [String]) {
            let state = try await Probe.cdp(page, "Page.getNavigationHistory")
            let entries = state["entries"] as? [[String:Any]] ?? []
            let steps = entries.map { row -> String in
                let value = URLComponents(string:row["url"] as? String ?? "")?.percentEncodedPath
                if value == from { return "index" }
                if value == path { return "article" }
                return "other"
            }
            let index = state["currentIndex"] as? Int ?? -1
            Probe.record("history", ["stage":stage,"mode":mode,"site":site,"steps":steps,"index":index])
            return (index, steps)
        }
        var current = try await history("before-back")
        guard let original = current.steps.lastIndex(of: "index"), current.index > original,
              current.index - original <= 8 else {
            throw StoreProbeError(message:"Unexpected history before Back")
        }
        // An article may create several same-path entries (including frames).
        // Verify each keypress moves history. Never repeat a missed key or
        // continue past the measured index of the original page.
        for press in 1...(current.index - original) {
            for down in [true,false] {
                let key = CGEvent(keyboardEventSource:nil, virtualKey:33, keyDown:down)
                key?.flags = .maskCommand
                key?.post(tap:.cghidEventTap)
            }
            var advanced = false
            for _ in 0..<30 {
                await Probe.pause(0.5)
                let state: [String: Any]
                do {
                    state = try await Probe.cdp(page, "Page.getNavigationHistory")
                } catch let error as StoreProbeError where error.message.contains("Not attached to an active page") {
                    // The renderer can detach during Back. Poll the same target
                    // within the existing deadline, without sending another key.
                    Probe.record("history_detached", ["mode": mode, "site": site, "press": press])
                    continue
                }
                if let position = state["currentIndex"] as? Int, position < current.index {
                    advanced = true
                    break
                }
            }
            let next = try await history("after-back")
            guard advanced, next.index < current.index, next.index >= original else { break }
            current = next
            if next.index == original {
                for _ in 0..<30 {
                    if let result = try? await Probe.evaluate(page,
                        "({path:location.pathname,ready:document.body?.innerText.length > 300})") as? [String: Any],
                        result["path"] as? String == from, result["ready"] as? Bool == true {
                        Probe.record("article_and_back", ["mode":mode,"site":site,"presses":press])
                        return
                    }
                    await Probe.pause(0.5)
                }
                break
            }
            guard next.steps.indices.contains(next.index), next.steps[next.index] == "article" else { break }
        }
        try Probe.capture(mode + "-" + site + "-back-failure")
        throw StoreProbeError(message: "Back did not traverse article history to the original page")
    }

    // Public, local-only editor demo. Do not submit, sign in or create a document.
    static func editor(_ mode: String, driver: String) async throws {
        let page = try await Probe.open("https://prosemirror.net/examples/basic/")
        let selector = "document.querySelector('#editor .ProseMirror[contenteditable=true]')"
        for _ in 0..<30 {
            if try await Probe.evaluate(page, "!!" + selector) as? Bool == true { break }
            await Probe.pause(0.5)
        }
        try Probe.capture(mode + "-editor-ready")
        let focus = """
        (() => {
          const editor = \(selector);
          if (!editor || location.origin !== 'https://prosemirror.net') return false;
          editor.scrollIntoView({block:'center',behavior:'instant'});
          const r = editor.getBoundingClientRect();
          const x = r.left + r.width / 2, y = r.top + r.height / 2;
          return editor.contains(document.elementFromPoint(x,y)) ? {x,y} : false;
        })()
        """
        guard let point = try await Probe.evaluate(page, focus) as? [String:Any],
              let x = point["x"] as? Double, let y = point["y"] as? Double else {
            throw StoreProbeError(message: "No visible editor")
        }
        await Probe.pause(0.4)
        try await Probe.nativePageClick(page, x: x, y: y)
        await Probe.pause(0.5)
        guard try await Probe.evaluate(page, "document.hasFocus() && document.activeElement === " + selector) as? Bool == true,
              let before = try await Probe.evaluate(page, selector + ".textContent") as? String,
              !before.contains("Kestrel 東京") else {
            throw StoreProbeError(message: "Editor did not load or gain focus")
        }
        try Probe.command(driver, [String(Probe.testedPID!), "native-key", "Kestrel 東京"])
        await Probe.pause(1)
        try Probe.capture(mode + "-editor-input")
        guard try await Probe.evaluate(page, selector + ".textContent.includes('Kestrel 東京')") as? Bool == true,
              try await Probe.evaluate(page, "document.activeElement === " + selector) as? Bool == true else {
            throw StoreProbeError(message: "Editor did not retain the mixed-script insertion and focus")
        }
        try Probe.command(driver, [String(Probe.testedPID!), "native-keycode", "6", "command"])
        await Probe.pause(1)
        try Probe.capture(mode + "-editor-undo")
        guard try await Probe.evaluate(page, selector + ".textContent") as? String == before else {
            throw StoreProbeError(message: "Native Undo did not restore the editor contents")
        }
        Probe.record("editor_passed", ["mode": mode, "site": "prosemirror"])
    }

    // Navigate the same target through MDN redirects. Measure actual frames
    // and media time independently of the native controls and autoplay policy.
    static func publicVideo(_ mode: String) async throws {
        let page = try await Probe.open("http://localhost:18743/index.html?video=" + mode)
        _ = try await Probe.cdp(page, "Page.navigate", [
            "url": "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.webm"
        ])
        let start = """
        (() => {
            const v = document.querySelector('video');
            if (!v || v.readyState < 2 || v.error || !v.videoWidth || !v.videoHeight) return false;
            v.muted = true;
            v.currentTime = 0;
            v.play();
            return true;
        })()
        """
        var ready = false
        for _ in 0..<30 {
            await Probe.pause(0.5)
            if try await Probe.evaluate(page, start) as? Bool == true {
                ready = true
                break
            }
        }
        guard ready else {
            try Probe.capture(mode + "-webm-unavailable")
            throw StoreProbeError(message: "No playable MDN WebM document")
        }
        let sample = """
        (() => {
            const v = document.querySelector('video');
            return {seconds:v.currentTime, frames:v.getVideoPlaybackQuality().totalVideoFrames,
                    width:v.videoWidth, height:v.videoHeight, paused:v.paused, error:v.error?.code || 0};
        })()
        """
        let first = try await Probe.evaluate(page, sample) as? [String:Any] ?? [:]
        await Probe.pause(1.25)
        _ = try await Probe.evaluate(page, "document.querySelector('video').pause()")
        let last = try await Probe.evaluate(page, sample) as? [String:Any] ?? [:]
        Probe.record("public_webm", ["mode":mode, "first":first, "last":last])
        try Probe.capture(mode + "-webm")
        guard let t0 = first["seconds"] as? Double, let t1 = last["seconds"] as? Double,
              let n0 = first["frames"] as? Int, let n1 = last["frames"] as? Int,
              t1 - t0 > 0.25, n1 > n0, last["paused"] as? Bool == true,
              last["error"] as? Int == 0 else {
            throw StoreProbeError(message: "MDN WebM did not advance and pause cleanly")
        }
    }

    // The disposable runner uses the bundled extension's own settings channel.
    // Check both the exception and a separate origin that must stay filtered.
    static func checkExceptions() async throws {
        guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
              let worker = try await Probe.targets().first(where: {
                  ($0["type"] as? String) == "service_worker" &&
                  ($0["url"] as? String)?.hasSuffix("/js/background.js") == true
              }), try await Probe.evaluate(worker,
                  "chrome.runtime.getManifest().options_page === 'dashboard.html' && (chrome.runtime.openOptionsPage(), true)") as? Bool == true
        else { throw StoreProbeError(message: "Missing bundled blocker worker") }
        await Probe.pause(2)
        guard let origin = (worker["url"] as? String)?.components(separatedBy: "/js/").first,
              origin.hasPrefix("chrome-extension://") else { throw StoreProbeError(message:"Invalid blocker origin") }
        let options = try await Probe.target(matching: origin + "/dashboard.html")
        func level(_ host: String, set: Int? = nil) async throws -> Int {
            let request = set.map { "what:'setFilteringMode',level:\($0)" } ?? "what:'getFilteringMode'"
            let response = try await Probe.cdp(options, "Runtime.evaluate", [
                "expression":"chrome.runtime.sendMessage({hostname:'\(host)',\(request)})",
                "awaitPromise": true, "returnByValue": true])
            guard let result = response["result"] as? [String:Any], let value = result["value"] as? Int else {
                throw StoreProbeError(message: "No filtering mode for " + host)
            }
            return value
        }
        for host in ["localhost", "www.theguardian.com"] {
            let original = try await level(host)
            func change(_ desired: Int) async throws -> Int {
                if host != "localhost" { return try await level(host, set: desired) }
                try await Probe.toggleLocalSite(consent: false, exempt: desired == 0)
                return try await level(host)
            }
            guard original > 0, try await change(0) == 0 else {
                throw StoreProbeError(message: "Failed to exempt " + host)
            }
            await Probe.pause(1)
            var failure: Error?
            do {
                try await Probe.verifyFiltering(stage: host == "localhost" ? "exempt" : "other-origin")
                if host != "localhost" { try await visit("guardian", "https://www.theguardian.com/international", "exception") }
            } catch { failure = error }
            guard try await change(original) == original else {
                throw StoreProbeError(message: "Failed to restore " + host)
            }
            await Probe.pause(1)
            try await Probe.verifyFiltering(stage: "reset-" + host)
            Probe.record("exception_restored", ["host":host, "level":original])
            if let failure { throw failure }
        }
    }

    static func main() async {
        do {
            Probe.app = URL(fileURLWithPath: CommandLine.arguments[1])
            Probe.output = URL(fileURLWithPath: CommandLine.arguments[2])
            try FileManager.default.createDirectory(at: Probe.output, withIntermediateDirectories: true)
            let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"]!
            var issues: [String] = []
            for mode in ["on","off","restored"] {
                try await Probe.launch()
                if mode != "restored" {
                    await Probe.widenRunnerWindow()
                }
                await Probe.pause(1)
                try await Probe.verifyFiltering(stage: mode == "off" ? "before" : mode)
                if mode == "restored" {
                    try await checkExceptions()
                    break
                }
                let pid = String(Probe.testedPID!)
                try Probe.command(driver, [pid, "set-document-fullscreen", "on"])
                await Probe.pause(2)
                try Probe.command(driver, [pid, "document-fullscreen-state"])
                for (site,url) in sites {
                    do { try await visit(site,url,mode) }
                    catch {
                        issues.append(mode + "/" + site + ": " + error.localizedDescription)
                        Probe.record("site_issue", ["issue":issues.last!])
                    }
                }
                do { try await editor(mode, driver: driver) }
                catch {
                    issues.append(mode + "/editor: " + error.localizedDescription)
                    Probe.record("site_issue", ["issue":issues.last!])
                }
                do { try await publicVideo(mode) }
                catch {
                    issues.append(mode + "/video: " + error.localizedDescription)
                    Probe.record("site_issue", ["issue":issues.last!])
                }
                try Probe.command(driver, [pid, "exit-document-fullscreen", "off"])
                await Probe.pause(2)
                if mode == "on" {
                    try Probe.command(driver,[pid,"menu_select","Extensions|Built-in Ad Blocking (Restart Required)"])
                } else {
                    try Probe.command(driver,[pid,"menu_select","Extensions|Extension Settings and Imports…"])
                    await Probe.pause(2)
                    try Probe.capture("settings-off")
                    try Probe.command(driver,[pid,"pointer","Block ads with uBlock Origin Lite"])
                    await Probe.pause(1)
                    try Probe.capture("settings-pending")
                }
                await Probe.pause(1)
            }
            guard !Probe.collectCrashReports() else { throw StoreProbeError(message:"Kestrel crashed") }
            try Probe.save("result.json", ["blockerPassed":true,"siteIssues":issues,"unverifiedScroll":blockedScrollChecks])
            if !issues.isEmpty { exit(1) }
        } catch {
            try? Probe.capture("failure")
            try? Probe.save("result.json", ["blockerPassed":false,"error":error.localizedDescription])
            print(error.localizedDescription)
            exit(1)
        }
    }
}
