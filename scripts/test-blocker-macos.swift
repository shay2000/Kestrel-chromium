// Disposable Mac, public pages only. Collect aggregate CDP counters, never
// request URLs, cookies, headers, form values or response bodies.
import AppKit
import Foundation

@main @MainActor
struct BlockerAcceptance {
    typealias Probe = ChromeWebStoreAcceptance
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
        try Probe.capture(mode + "-" + site)
        _ = try await Probe.cdp(page, "Input.dispatchMouseEvent",
            ["type":"mouseWheel","x":400,"y":310,"deltaX":0,"deltaY":550])
        await Probe.pause(1)
        let scroll = try await Probe.evaluate(page, "scrollY")
        Probe.record("scroll", ["mode":mode,"site":site,"y":scroll])
        guard status == 200, (state["chars"] as? Int ?? 0) > 300,
              (state["links"] as? Int ?? 0) > 5 else {
            throw StoreProbeError(message: "Inspect the rendered page for " + site)
        }
        if site == "wikipedia" {
            let point = try await Probe.evaluate(page, """
            (()=>{const a=document.querySelector('a[href="/wiki/World_Wide_Web"]');
              if(!a)return null; a.scrollIntoView({block:'center',behavior:'instant'});
              const r=a.getClientRects()[0];return {x:r.x+r.width/2,y:r.y+r.height/2}})()
            """) as? [String:Double]
            guard let point, let x = point["x"], let y = point["y"] else {
                throw StoreProbeError(message: "Article link missing")
            }
            try await Probe.nativePageClick(page,x:x,y:y)
            await Probe.pause(4)
            try Probe.capture(mode + "-article")
            guard try await Probe.evaluate(page, "location.pathname") as? String == "/wiki/World_Wide_Web" else {
                throw StoreProbeError(message: "Article link did not navigate")
            }
            _ = try await Probe.evaluate(page,"history.back(); true")
            await Probe.pause(2)
            guard try await Probe.evaluate(page,"location.pathname") as? String == "/wiki/Web_browser" else {
                throw StoreProbeError(message: "Back did not return to Web browser")
            }
            Probe.record("article_and_back", ["mode":mode])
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
                await Probe.widenRunnerWindow()
                try await Probe.verifyFiltering(stage: mode == "off" ? "before" : mode)
                if mode == "restored" { break }
                for (site,url) in sites {
                    do { try await visit(site,url,mode) }
                    catch {
                        issues.append(mode + "/" + site + ": " + error.localizedDescription)
                        Probe.record("site_issue", ["issue":issues.last!])
                    }
                }
                let pid = String(Probe.testedPID!)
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
            try Probe.save("result.json", ["blockerPassed":true,"siteIssues":issues])
            if !issues.isEmpty { exit(1) }
        } catch {
            try? Probe.capture("failure")
            try? Probe.save("result.json", ["blockerPassed":false,"error":error.localizedDescription])
            print(error.localizedDescription)
            exit(1)
        }
    }
}
