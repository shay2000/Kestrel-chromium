// Disposable-runner acceptance of the real Chrome Web Store install flow.
// CDP reads page state and sends pointer input; it never calls an install API.
// Native confirmation is activated through AX or a visible OCR target.
import AppKit
import ApplicationServices
import Foundation
import Vision

struct StoreProbeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

#if !KESTREL_LIFECYCLE_HARNESS
@main
#endif
@MainActor
struct ChromeWebStoreAcceptance {
    static var app = URL(fileURLWithPath: "/")
    static var output = URL(fileURLWithPath: "/")
    static var testedPID: pid_t?
    static var testedPIDs = Set<Int>()
    static var sockets: [String: URLSessionWebSocketTask] = [:]
    static var observeNetwork: (([String: Any]) -> Void)?
    static var nextCommandID = 0
    static let port = 9333
    static var uaProbe = false
    static var additionalLaunchArguments: [String] = []
    static var capturesNativeOutput = false
    static var forcesRendererAccessibility = true
    static let expanded = ProcessInfo.processInfo.environment["KESTREL_EXTENSION_MATRIX"] == "1"
    static let items = [
        (id: "aapbdbdomjkkjkaonfhkkikfgjllcleb", slug: "google-translate", name: "Google Translate"),
        (id: "eimadpbcbfnmbkopoojfekhnkhdbieeh", slug: "dark-reader", name: "Dark Reader")
    ] + (expanded ? [
        (id: "ddkjiahejlhfcafbddmgiahcphecmpfh", slug: "ublock-origin-lite", name: "uBlock Origin Lite"),
        (id: "nngceckbapebfimnlniiiahkandclblb", slug: "bitwarden-password-manager", name: "Bitwarden")
    ] : [])

    static func main() async {
        do {
            guard CommandLine.arguments.count == 3 else {
                throw StoreProbeError(message: "usage: chrome-web-store-test Kestrel.app evidence-directory")
            }
            app = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
            output = URL(fileURLWithPath: CommandLine.arguments[2]).standardizedFileURL
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try await launch(reuse: true)
            try await prepareStoreWindow()
            try await inspectWindowSurfaces(stage: "before-install")
            if let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"], let testedPID {
                let store = "https://chromewebstore.google.com/category/extensions"
                try command(driver, [String(testedPID), "menu_select", "Extensions|Open Chrome Web Store…"])
                let page = try await target(matching: store)
                var renderedStore: [String: Any]?
                for _ in 0..<20 {
                    if let state = (try? await evaluate(page, storeState)) as? [String: Any],
                       let text = state["text"] as? String, text.localizedCaseInsensitiveContains("chrome web store") {
                        renderedStore = state
                        break
                    }
                    await pause(0.5)
                }
                guard let renderedStore else { throw StoreProbeError(message: "The Chrome Web Store did not render after opening its menu entry") }
                try save("store-entry.json", renderedStore)
                try capture("store-entry")
                record("entered_store_from_native_menu", ["url": store])
            }
            var installed = Set<String>()
            var failures: [String] = []
            for item in items {
                do {
                    if expanded && item.slug == "ublock-origin-lite" {
                        try await verifyFiltering(stage: "before")
                    }
                    try await install(id: item.id, slug: item.slug, name: item.name); installed.insert(item.id)
                    await pause(5)
                    try await inspectWindowSurfaces(stage: "after-\(item.slug)")
                    if expanded && item.slug == "ublock-origin-lite" {
                        try await verifyFiltering(stage: "after")
                    }
                }
                catch {
                    failures.append("\(item.name): \(error.localizedDescription)")
                    record("item_failed", ["name": item.name, "error": error.localizedDescription])
                    try? capture("\(item.slug)-failure")
                }
            }
            if installed.contains(items[1].id) { try await verifyDarkReader(stage: "before-restart") }
            if ProcessInfo.processInfo.environment["KESTREL_REQUIRE_EXTENSION_WINDOW_FIXTURE"] == "1" {
                try await verifyFixtureOptions()
            }
            if !installed.isEmpty { try await restartStoreWindow() }
            for item in items where installed.contains(item.id) {
                guard let manifest = try installedManifest(id: item.id) else {
                    throw StoreProbeError(message: "Installed extension disappeared after restart: \(item.name)")
                }
                record("persisted", ["name": item.name, "manifest": manifest.path])
            }
            if installed.contains(items[1].id) { try await verifyDarkReader(stage: "after-restart") }
            try await inspectWindowSurfaces(stage: "after-restart")
            if expanded {
                try await verifyEnabled(installed)
                try await verifyFiltering(stage: "restart")
            }
            if !failures.isEmpty { throw StoreProbeError(message: failures.joined(separator: "; ")) }
            if auditStoreLifecycle {
                try await checkAccessEditor()
                try await checkDarkReaderAccess()
                try await checkDarkReaderLifecycle()
                try await checkPlatformPolicy()
            }
            await pause(15)
            guard !collectCrashReports() else { throw StoreProbeError(message: "A tested Kestrel process crashed during quit/restart") }
            collectLifecycleLog()
            try save("result.json", ["passed": true, "runtimeUserAgentProbe": uaProbe,
                                     "installedIDs": items.map(\.id), "restartRuntimePassed": true])
            print("Chrome Web Store native install and restart acceptance passed. User-agent probe: \(uaProbe)")
        } catch {
            try? capture("failure")
            try? dumpAX("failure-ax.json")
            collectLifecycleLog()
            collectCrashReports()
            try? save("result.json", ["passed": false, "runtimeUserAgentProbe": uaProbe,
                                     "error": error.localizedDescription])
            fputs("Chrome Web Store acceptance failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    // Open the real extension surface through the app menu. Only the two
    // bundled test extensions may operate on this disposable loopback page.
    static func toggleLocalSite(consent: Bool, exempt: Bool) async throws {
        guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
              let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"],
              let pid = testedPID else { throw StoreProbeError(message: "Hosted popup audit required") }
        let name = consent ? "Consent-O-Matic" : "uBlock Origin Lite"
        let slug = (consent ? "consent" : "blocker") + (exempt ? "-exclude" : "-restore")
        let host = consent ? "127.0.0.1" : "localhost"
        let address = "http://" + host + ":18743/index.html?popup=" + slug
        _ = try await open(address)
        await pause(2)
        let existing = Set(try await targets().compactMap { $0["id"] as? String })
        try command(driver, [String(pid), "menu_select", "Extensions|" + name])
        let selector = consent ? ".siteselector span" : ".filteringModeSlider span[data-level='\(exempt ? 0 : 2)']"
        let expression = """
        (async () => {
          if (location.protocol !== 'chrome-extension:' ||
              !(await chrome.runtime.getContexts({contextTypes:['POPUP']})).some(c => c.documentUrl === location.href) ||
              (await chrome.tabs.query({active:true,currentWindow:true}))[0]?.url !== '\(address)') return null;
          const target = document.querySelector("\(selector)");
          if (!target) return null;
          if (\(consent)) {
            if (document.querySelector('#site')?.textContent !== '127.0.0.1:18743' ||
                document.querySelector('.siteselector input')?.checked !== \(exempt)) return null;
          } else if (document.querySelector('.filteringModeSlider')?.dataset.level !== '\(exempt ? 2 : 0)') return null;
          const rect = target.getBoundingClientRect();
          const x = rect.x + rect.width/2, y = rect.y + rect.height/2;
          return target.contains(document.elementFromPoint(x,y)) ? {x,y} : null;
        })()
        """
        for _ in 0..<20 {
            await pause(0.4)
            guard let popup = try await targets().first(where: {
                !existing.contains($0["id"] as? String ?? "") &&
                ($0["url"] as? String)?.hasSuffix("/popup.html") == true
            }), let state = try? await cdp(popup, "Runtime.evaluate", [
                "expression":expression, "awaitPromise":true, "returnByValue":true]),
                let result = state["result"] as? [String:Any], let point = result["value"] as? [String:Any],
                let x = point["x"] as? Double, let y = point["y"] as? Double else { continue }
            try capture(slug + "-before")
            for event in ["mousePressed","mouseReleased"] {
                _ = try await cdp(popup,"Input.dispatchMouseEvent",
                    ["type":event,"x":x,"y":y,"button":"left","clickCount":1])
            }
            await pause(2)
            try capture(slug + "-after")
            if try await targets().contains(where: { $0["id"] as? String == popup["id"] as? String }) {
                try command(driver, [String(pid),"native-keycode","53"])
                await pause(0.5)
            }
            record("popup_site_click", ["stage":slug])
            return
        }
        throw StoreProbeError(message: "No verified popup control for " + slug)
    }

    // Use ordinary script elements against the same local server. All paths
    // contain identical inert JavaScript. No ad network or account is involved.
    static func verifyFiltering(stage: String) async throws {
        let page = try await open("http://localhost:18743/index.html?stage=" + stage)
        // A newly exposed target can still point at its provisional document.
        // Wait for our own page before inserting the local control scripts.
        let ready = "location.origin === 'http://localhost:18743' && document.readyState === 'complete' && document.title === 'Local extension network test'"
        var loaded = false
        for _ in 0..<40 {
            if (try? await evaluate(page, ready)) as? Bool == true { loaded = true; break }
            await pause(0.25)
        }
        guard loaded else { throw StoreProbeError(message: "Local control document did not finish loading") }
        let expression = """
        Promise.all(['control.js','ads.js','ads/ads.js','pagead/show_ads.js','adserver/ad.js','ads/banner.js','pogoadkit.js','anymanagerrecover.js','adframe.js','advertising.js','ads/advertisement.js','adserver/banner.js']
          .map(path => new Promise(resolve => {
            const s = document.createElement('script');
            s.src = 'http://127.0.0.1:18743/' + path + '?stage=\(stage)';
            s.onload = () => resolve(s.dataset.ran === 'yes' ? 'ran' : 'empty');
            s.onerror = () => resolve('blocked');
            document.head.appendChild(s);
          })))
        """
        let response = try await cdp(page, "Runtime.evaluate",
            ["expression": expression, "awaitPromise": true, "returnByValue": true])
        guard let result = response["result"] as? [String: Any], let states = result["value"] as? [String],
              states.count == 12 else { throw StoreProbeError(message: "Missing network test results") }
        record("filtering", ["stage": stage, "scripts": states])
        let expected = states.indices.map { !["before", "exempt"].contains(stage) && [6,7].contains($0) ? "blocked" : "ran" }
        guard states == expected else {
            throw StoreProbeError(message: "Unexpected uBlock Origin Lite script filtering at " + stage)
        }
    }

    // Restrict destructive UI checks to the disposable four-item Store run.
    static var auditStoreLifecycle: Bool {
        expanded && ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted"
    }

    static func darkReaderPrompt(cancelInstall: Bool) async throws {
        let label = cancelInstall ? "cancel" : "remove"
        for attempt in 0..<8 {
            await pause(1)
            let lines = try capture("dark-reader-" + label + "-prompt-" + String(attempt))
            let titles = lines.map { $0.text.lowercased().trimmingCharacters(in: .whitespaces) }
            guard titles.contains(where: { $0.contains("dark reader") }),
                  titles.contains("cancel"), titles.contains(cancelInstall ? "add extension" : "remove") else { continue }
            // Behind the confirmation sheet, every extension card has a Remove button.
            let anchors = titles.indices.filter { titles[$0] == (cancelInstall ? "add extension" : "cancel") }
            guard anchors.count == 1, let anchor = anchors.first else { continue }
            let box = lines[anchor].box
            let matches = titles.indices.filter {
                titles[$0] == label && abs(lines[$0].box.midY - box.midY) < box.height &&
                abs(lines[$0].box.midX - box.midX) < 0.18
            }
            if matches.count == 1, let index = matches.first {
                clickScreen(lines[index].box)
                return
            }
        }
        throw StoreProbeError(message: "No unique Dark Reader prompt action for " + label)
    }

    // Change site access through Chromium's actual select. Read back both the
    // effective mode and existing document separately from fresh navigations.
    static func checkAccessEditor() async throws {
        guard auditStoreLifecycle, let pid = testedPID,
              let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"] else {
            throw StoreProbeError(message:"Missing Store editor driver")
        }
        let id = items[1].id
        let url = "http://localhost:18743/index.html?editor=existing"
        let existing = try await open(url)
        let snapshot = """
        (() => ({ready:location.href==='\(url)' && document.readyState==='complete' &&
          document.title==='Local extension network test', documentID:performance.timeOrigin,
          injected:!!document.querySelector('style.darkreader,meta[name=darkreader]'),
          visibility:document.visibilityState}))()
        """
        func observe(_ stage: String, expected: Bool, foreground: Bool = true) async throws -> Double {
            await pause(4)
            guard var state = try await evaluate(existing,snapshot) as? [String:Any],
                  state["ready"] as? Bool == true, let stamp = state["documentID"] as? Double,
                  let injected = state["injected"] as? Bool else {
                throw StoreProbeError(message:"Lost the original site access tab at " + stage)
            }
            state["stage"] = stage
            record("editor_document",state)
            if foreground {
                try capture("editor-tab-" + stage)
                guard state["visibility"] as? String == "visible" else {
                    throw StoreProbeError(message:"Original tab was not visible at " + stage)
                }
            }
            if expected != injected {
                throw StoreProbeError(message:"Unexpected injection after " + stage)
            }
            return stamp
        }
        var stamp = try await observe("initial",expected:true)
        for (mode, arrow) in [("ON_CLICK",CGKeyCode(126)), ("ON_ALL_SITES",CGKeyCode(125))] {
            let manager = try await open("http://localhost:18743/index.html?editor=" + mode)
            _ = try await cdp(manager,"Page.navigate",["url":"chrome://extensions/?id=" + id])
            let control = """
            (() => {
              const view = document.querySelector('extensions-manager')?.shadowRoot
                ?.querySelector('extensions-detail-view')?.shadowRoot;
              const editor = view?.querySelector('extensions-runtime-host-permissions');
              if (editor?.itemId !== '\(id)') return null;
              const select = editor.shadowRoot.querySelector('#hostAccess,#newHostAccess');
              if (!select || select.disabled || Array.from(select.options,o=>o.value).join() !==
                   'ON_CLICK,ON_SPECIFIC_SITES,ON_ALL_SITES') return null;
              select.scrollIntoView({block:'center',behavior:'instant'});
              const r = select.getBoundingClientRect();
              const x=r.x+r.width/2,y=r.y+r.height/2;
              return editor.shadowRoot.elementFromPoint(x,y)===select ? {x,y,value:select.value} : null;
            })()
            """
            var point: [String:Any]?
            for _ in 0..<30 {
                await pause(0.3)
                if let found = try? await evaluate(manager,control) as? [String:Any] {
                    point = found
                    break
                }
            }
            let prior = mode == "ON_CLICK" ? "ON_ALL_SITES" : "ON_CLICK"
            guard point?["value"] as? String == prior, let x = point?["x"] as? Double,
                  let y = point?["y"] as? Double else {
                throw StoreProbeError(message:"Missing Dark Reader site access control at " + mode)
            }
            try capture("editor-before-" + mode)
            try await nativePageClick(manager,x:x,y:y)
            await pause(0.6)
            for key in [arrow,arrow,CGKeyCode(36)] {
                for down in [true,false] {
                    let event = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:down)
                    event?.flags = []
                    event?.post(tap:.cghidEventTap)
                }
                await pause(0.25)
            }
            await pause(1)
            try capture("editor-after-" + mode)
            let status = try await cdp(manager,"Runtime.evaluate",[
                "expression":"chrome.developerPrivate.getExtensionInfo('\(id)').then(i=>i.permissions.runtimeHostPermissions.hostAccess)",
                "returnByValue":true,"awaitPromise":true])
            guard (status["result"] as? [String:Any])?["value"] as? String == mode,
                  (try await evaluate(manager,control) as? [String:Any])?["value"] as? String == mode else {
                throw StoreProbeError(message:"Site access editor did not commit " + mode)
            }
            let wasInjected = prior == "ON_ALL_SITES"
            guard try await observe(mode + "-existing",expected:wasInjected,foreground:false) == stamp else {
                throw StoreProbeError(message:"Changing site access reloaded the existing tab")
            }
            // Closing just the manager returns to the original tab without navigating.
            guard try await evaluate(manager, "document.visibilityState === 'visible' && location.protocol === 'chrome:' && location.hostname === 'extensions'") as? Bool == true else {
                throw StoreProbeError(message:"Lost focus on the extensions editor")
            }
            try command(driver,[String(pid),"native-key","w","command"])
            guard try await observe(mode + "-returned",expected:wasInjected) == stamp else {
                throw StoreProbeError(message:"Returning to the existing tab replaced its document")
            }
            _ = try await cdp(existing,"Page.reload",["ignoreCache":true])
            let next = try await observe(mode + "-reload",expected:mode == "ON_ALL_SITES")
            guard next != stamp else { throw StoreProbeError(message:"Site access reload did not navigate") }
            stamp = next
        }
    }

    static func siteDialog(_ manager: [String:Any], stage: String) async throws {
        guard let pid = testedPID, let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"]
        else { throw StoreProbeError(message:"Site editor requires the native driver") }
        let controls = try String(contentsOfFile:"scripts/fixtures/extension-site-controls.js",encoding:.utf8)
        func read(_ action: String) async throws -> Any {
            try await evaluate(manager,"(" + controls + ")('" + action + "')")
        }
        func click(_ action: String) async throws {
            for _ in 0..<20 {
                await pause(0.25)
                guard let point = try await read(action) as? [String:Any],
                      let x = point["x"] as? Double, let y = point["y"] as? Double else { continue }
                if action == "select" && point["mode"] as? String != "ON_CLICK" {
                    throw StoreProbeError(message:"Unexpected initial site mode")
                }
                try await nativePageClick(manager,x:x,y:y)
                await pause(0.5)
                return
            }
            throw StoreProbeError(message:"No visible site control " + action + " at " + stage)
        }
        if stage == "cancel" || stage == "grant" {
            try await click("select")
            for key in ["125","36"] {
                try command(driver,[String(pid),"native-keycode",key])
                await pause(0.3)
            }
        } else {
            await pause(1)
            let removing = stage == "revoke"
            if try await read("usesMenu") as? Bool == true {
                try await click("more")
                try await click(removing ? "menuRemove" : "menuEdit")
            } else {
                try await click(removing ? "remove" : "edit")
            }
        }
        if stage != "revoke" {
            try await click("input")
            func fill(_ text: String) async throws {
                try command(driver,[String(pid),"native-key","a","command"])
                _ = try await cdp(manager,"Input.insertText",["text":text])
                await pause(0.5)
            }
            if stage == "cancel" {
                try await fill("bad host")
                guard try await read("invalid") as? Bool == true else {
                    throw StoreProbeError(message:"Malformed host was not rejected")
                }
                try capture("site-invalid")
            }
            try await fill(stage == "edit" || stage == "cancelEdit" ? "http://127.0.0.1" : "http://localhost")
            try capture("site-dialog-" + stage)
            try await click(stage == "cancel" || stage == "cancelEdit" ? "cancel" : "submit")
        }
        await pause(1)
        guard try await read("closed") as? Bool == true else {
            throw StoreProbeError(message:"Site dialog remained open at " + stage)
        }
        try capture("site-result-" + stage)
        record("site_dialog",["stage":stage])
    }

    static func checkDarkReaderAccess() async throws {
        guard auditStoreLifecycle else { return }
        let probe = try String(contentsOfFile:"scripts/fixtures/extension-site-access.js",encoding:.utf8)
        for (stage, expected) in [("withhold","ON_CLICK"), ("cancel","ON_CLICK"), ("grant","ON_SPECIFIC_SITES"),
                                  ("restart","ON_SPECIFIC_SITES"), ("cancelEdit","ON_SPECIFIC_SITES"),
                                  ("edit","ON_SPECIFIC_SITES"), ("revoke","ON_CLICK"),
                                  ("restore","ON_ALL_SITES")] {
            if stage == "restart" { try await restartStoreWindow() }
            let manager = try await open("http://localhost:18743/index.html?permissions=" + stage)
            _ = try await cdp(manager,"Page.navigate",["url":"chrome://extensions/?id=" + items[1].id])
            for _ in 0..<30 {
                if (try? await evaluate(manager,"location.protocol==='chrome:' && !!chrome.developerPrivate")) as? Bool == true { break }
                await pause(0.25)
            }
            if ["cancel","grant","cancelEdit","edit","revoke"].contains(stage) {
                try await siteDialog(manager,stage:stage)
            }
            let result = try await cdp(manager,"Runtime.evaluate",[
                "expression":"(" + probe + ")('" + stage + "')", "userGesture":true,
                "awaitPromise":true, "returnByValue":true])
            let state = (result["result"] as? [String:Any])?["value"] as? String
            guard state == expected else {
                record("access_error",["stage":stage, "details":result])
                throw StoreProbeError(message:"Unexpected host permission at " + stage)
            }
            for host in ["localhost","127.0.0.1"] {
                let url = "http://" + host + ":18743/index.html?scope=" + stage
                let page = try await open(url)
                await pause(4)
                let check = """
                location.href === '\(url)' && document.readyState === 'complete' &&
                document.title === 'Local extension network test' &&
                !!document.querySelector('style.darkreader,meta[name=darkreader]')
                """
                let selectedHost = stage == "edit" ? "127.0.0.1" : "localhost"
                let allowed = stage == "restore" || (expected == "ON_SPECIFIC_SITES" && host == selectedHost)
                let loaded = try await evaluate(page, "location.href === '\(url)' && document.readyState === 'complete' && document.title === 'Local extension network test'")
                let injected = try await evaluate(page,check) as? Bool
                record("dark_reader_access",["host":host,"stage":stage,"mode":expected,"injected":injected ?? false])
                try capture("access-" + stage + "-" + host)
                guard loaded as? Bool == true, injected == allowed else {
                    throw StoreProbeError(message:"Dark Reader access mismatch on " + host + " at " + stage)
                }
            }
        }
    }

    static func checkDarkReaderLifecycle() async throws {
        let id = items[1].id
        for stage in ["disable", "remove", "removed"] {
            let manager = try await open("http://localhost:18743/index.html?manager=" + stage)
            _ = try await cdp(manager, "Page.navigate", ["url":"chrome://extensions/"])
            let expected = stage == "disable" ? "ENABLED" : stage == "remove" ? "DISABLED" : "ABSENT"
            let selector = stage == "disable" ? "#enableToggle" : "#removeButton"
            let expression = """
            (() => {
              const list = document.querySelector('extensions-manager')?.shadowRoot
                ?.querySelector('extensions-item-list')?.shadowRoot;
              const item = list?.getElementById('\(id)');
              const control = item?.shadowRoot?.querySelector('\(selector)');
              if (!control || control.disabled || item.data?.state !== '\(expected)') return null;
              control.scrollIntoView({block:'center',behavior:'instant'});
              const rect = control.getBoundingClientRect();
              const x = rect.x + rect.width/2, y = rect.y + rect.height/2;
              return control.contains(item.shadowRoot.elementFromPoint(x,y)) ? {x,y} : null;
            })()
            """
            var verified = false
            for _ in 0..<15 {
                await pause(1)
                let inventory = """
                new Promise(resolve => chrome.developerPrivate.getExtensionsInfo(
                  {includeDisabled:true,includeTerminated:true}, items => resolve(
                    items.filter(i=>i.state==='ENABLED' && i.id==='\(items[0].id)').length === 1
                      ? (items.find(i=>i.id==='\(id)')?.state ?? 'ABSENT') : 'NOT_READY')))
                """
                guard let response = try? await cdp(manager,"Runtime.evaluate",[
                    "expression":inventory, "awaitPromise":true, "returnByValue":true]),
                    (response["result"] as? [String:Any])?["value"] as? String == expected else { continue }
                if stage != "removed" {
                    guard let point = try await evaluate(manager,expression) as? [String:Any],
                          let x = point["x"] as? Double, let y = point["y"] as? Double else { continue }
                    try capture("dark-reader-" + stage)
                    for event in ["mousePressed","mouseReleased"] {
                        _ = try await cdp(manager,"Input.dispatchMouseEvent",
                            ["type":event,"x":x,"y":y,"button":"left","clickCount":1])
                    }
                    if stage == "remove" { try await darkReaderPrompt(cancelInstall:false) }
                }
                verified = true
                break
            }
            guard verified else { throw StoreProbeError(message:"Dark Reader manager failed at " + stage) }
            record("dark_reader_inventory", ["state":expected])
            if stage == "removed" { break }
            await pause(3)
            try await restartStoreWindow()
            let page = try await open("http://localhost:18743/index.html?after=" + stage)
            await pause(6)
            guard try await evaluate(page, """
                location.origin==='http://localhost:18743' && document.readyState==='complete' &&
                document.title==='Local extension network test' &&
                !document.querySelector('style.darkreader,meta[name=darkreader]')
                """) as? Bool == true else { throw StoreProbeError(message:"Check page after " + stage) }
            record("dark_reader_inactive_after_restart", ["stage":stage])
            try capture("dark-reader-after-" + stage + "-restart")
        }
        try await verifyFiltering(stage:"after-removal")
    }

    // Ordinary defaults exercise recommended policy only. Mandatory policy needs MDM.
    static func checkPlatformPolicy() async throws {
        guard expanded, ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted" else { return }
        let domain = "com.shayprasad.Kestrel.policy"
        let defaults = "/usr/bin/defaults"
        let id = items[0].id
        guard !FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/Preferences/" + domain + ".plist") else {
            throw StoreProbeError(message: "Policy fixture requires a fresh preferences domain")
        }
        var keys: [String] = []
        defer { for key in keys { try? command(defaults, ["delete", domain, key]) } }
        for (key, type, value) in [("ShowHomeButton", "-bool", "true"), ("ExtensionInstallBlocklist", "-array", id)] {
            try command(defaults, ["write", domain, key, type, value])
            keys.append(key)
        }
        for stage in ["seeded", "cleared"] {
            if stage == "cleared" {
                for key in keys { try command(defaults, ["delete", domain, key]) }
                keys.removeAll()
            }
            try await restartStoreWindow()
            let page = try await open("http://localhost:18743/index.html?policy=" + stage)
            // CEF can reject chrome://policy. Inspect the actual Chrome preference
            // in Settings, where recommended values are separate from user values.
            _ = try await cdp(page, "Page.navigate", ["url":"chrome://settings/appearance"])
            let expression = """
            new Promise(resolve => chrome.settingsPrivate.getPref('browser.show_home_button', pref =>
              resolve(pref ? {key:pref.key, value:pref.value, recommended:pref.recommendedValue,
                enforcement:pref.enforcement, source:pref.controlledBy} : null)))
            """
            var control: [String: Any]?
            for _ in 0..<12 {
                await pause(1)
                let response = try? await cdp(page, "Runtime.evaluate",
                    ["expression": expression, "awaitPromise": true, "returnByValue": true])
                control = (response?["result"] as? [String: Any])?["value"] as? [String: Any]
                if let control, stage == "cleared" || control["recommended"] as? Bool == true { break }
            }
            record("platform_policy", ["stage": stage, "control": control ?? [:]])
            try capture("policy-" + stage)
            guard let control, control["key"] as? String == "browser.show_home_button",
                  stage == "cleared" ? control["recommended"] == nil :
                    (control["recommended"] as? Bool == true && control["enforcement"] as? String == "RECOMMENDED") else {
                throw StoreProbeError(message: "Platform policy control failed when " + stage)
            }
            _ = try await cdp(page, "Page.navigate", ["url":"chrome://extensions/"])
            let query = """
            new Promise(resolve => chrome.developerPrivate.getExtensionsInfo(
              {includeDisabled:true, includeTerminated:true},
              items => resolve(items.find(i => i.id === '\(id)')?.state || 'ABSENT')))
            """
            var state: String?
            for _ in 0..<12 {
                await pause(1)
                let response = try? await cdp(page, "Runtime.evaluate",
                    ["expression": query, "awaitPromise": true, "returnByValue": true])
                state = (response?["result"] as? [String: Any])?["value"] as? String
                if state == (stage == "seeded" ? "DISABLED" : "ENABLED") { break }
            }
            record("policy_target", ["stage": stage, "state": state ?? "unknown"])
            guard state == (stage == "seeded" ? "DISABLED" : "ENABLED") else {
                throw StoreProbeError(message: "Could not verify extension state when " + stage)
            }
        }
    }

    static func verifyEnabled(_ ids: Set<String>) async throws {
        let page = try await open("http://localhost:18743/index.html?kestrel-extension-status")
        _ = try await cdp(page, "Page.navigate", ["url": "chrome://extensions/"])
        let expression = """
        new Promise(resolve => chrome.developerPrivate.getExtensionsInfo(
          {includeDisabled:true, includeTerminated:true},
          items => resolve(items.map(({id,name,state,version}) => ({id,name,state,version})))))
        """
        for _ in 0..<15 {
            await pause(1)
            guard let response = try? await cdp(page, "Runtime.evaluate",
                ["expression": expression, "awaitPromise": true, "returnByValue": true]),
                let result = response["result"] as? [String: Any],
                let rows = result["value"] as? [[String: Any]] else { continue }
            let tested = rows.filter { ids.contains($0["id"] as? String ?? "") }
            try save("enabled.json", tested)
            record("runtime_status", ["extensions": tested])
            if tested.count == ids.count && tested.allSatisfy({ $0["state"] as? String == "ENABLED" }) {
                try await verifyActions(tested)
                return
            }
        }
        throw StoreProbeError(message: "Could not confirm every installed extension is enabled after restart")
    }

    static func verifyActions(_ rows: [[String: Any]]) async throws {
        guard let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"], let testedPID else {
            throw StoreProbeError(message: "Missing native menu driver")
        }
        var failures: [String] = []
        for item in items {
            guard let row = rows.first(where: { $0["id"] as? String == item.id }),
                  let name = row["name"] as? String else { continue }
            do {
                _ = try await open("http://localhost:18743/index.html?action=" + item.slug)
                await pause(2)
                let existing = Set(try await targets().compactMap { $0["id"] as? String })
                try command(driver, [String(testedPID), "menu_select", "Extensions|" + name])
                var popupID: String?
                for _ in 0..<30 {
                    await pause(0.4)
                    guard let popup = try await targets().first(where: {
                        $0["type"] as? String == "page" &&
                        !existing.contains($0["id"] as? String ?? "") &&
                        ($0["url"] as? String)?.hasPrefix("chrome-extension://\(item.id)/") == true
                    }) else { continue }
                    let expression = """
                    (async () => chrome.runtime.id === '\(item.id)' &&
                      (await chrome.runtime.getContexts({contextTypes:['POPUP']}))
                        .some(c => c.documentUrl === location.href) &&
                      document.body?.innerText.trim().length > 0)()
                    """
                    guard let state = try? await cdp(popup, "Runtime.evaluate",
                        ["expression": expression, "awaitPromise": true, "returnByValue": true]),
                        (state["result"] as? [String: Any])?["value"] as? Bool == true else { continue }
                    if item.slug == "ublock-origin-lite" {
                        let rules = try await cdp(popup, "Runtime.evaluate", [
                            "expression": "chrome.declarativeNetRequest.getEnabledRulesets()",
                            "awaitPromise": true, "returnByValue": true])
                        guard let enabled = (rules["result"] as? [String: Any])?["value"] as? [String],
                              enabled.contains("easylist") else {
                            throw StoreProbeError(message: "EasyList is not active")
                        }
                        record("active_rulesets", ["ids": enabled])
                    }
                    popupID = popup["id"] as? String
                    break
                }
                await pause(2)
                try capture("action-" + item.slug)
                guard let popupID else { throw StoreProbeError(message: "No rendered native popup for " + name) }
                for down in [true, false] {
                    CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap)
                }
                await pause(1)
                if try await targets().contains(where: { $0["id"] as? String == popupID }) {
                    throw StoreProbeError(message: "Escape did not dismiss " + name)
                }
                record("popup_rendered_and_dismissed", ["name": name])
            } catch {
                failures.append(name)
                record("action_failed", ["name": name, "error": error.localizedDescription])
                try? capture("failed-" + item.slug)
            }
        }
        try await inspectWindowSurfaces(stage: "after-actions")
        if !failures.isEmpty { throw StoreProbeError(message: "Popup checks failed for " + failures.joined(separator: ", ")) }
    }

    static func restartStoreWindow() async throws {
        if auditStoreLifecycle, let pid = testedPID,
           let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"] {
            try command(driver,[String(pid),"exit-document-fullscreen","off"])
            await pause(2)
        }
        try await launch()
        try await prepareStoreWindow()
    }

    static func prepareStoreWindow() async throws {
        await widenRunnerWindow()
        guard auditStoreLifecycle, let pid = testedPID,
              let driver = ProcessInfo.processInfo.environment["KESTREL_STORE_MENU_DRIVER"] else { return }
        // A restored document can appear on the second hosted display.
        // Anchor it to the display used by the menu driver and screenshot tool.
        try command(driver,[String(pid),"resize","1440,900"])
        await pause(1)
        try command(driver,[String(pid),"set-document-fullscreen","on"])
        await pause(2)
        try command(driver,[String(pid),"document-fullscreen-state"])
        let root = AXUIElementCreateApplication(pid)
        let windows = ax(root, "AXWindows") as? [AXUIElement] ?? []
        let display = CGDisplayBounds(CGMainDisplayID())
        guard windows.contains(where: { window in
            guard (ax(window,"AXFullScreen") as? NSNumber)?.boolValue == true,
                  let raw = ax(window,"AXPosition"), CFGetTypeID(raw) == AXValueGetTypeID() else { return false }
            var origin = CGPoint.zero
            return AXValueGetValue(unsafeBitCast(raw, to: AXValue.self), .cgPoint, &origin) &&
                display.contains(origin)
        }) else {
            throw StoreProbeError(message:"Store audit requires native full screen")
        }
        record("store_fullscreen", ["pid":pid])
    }

    static func widenRunnerWindow() async {
        let display = CGMainDisplayID()
        if CGDisplayBounds(display).width < 1600,
           let modes = CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode],
           let mode = modes.filter({ $0.width >= 1600 && $0.width <= 2560 && $0.height >= 900 && $0.height <= 1600 })
                .sorted(by: { $0.width * $0.height < $1.width * $1.height }).first {
            let status = CGDisplaySetDisplayMode(display, mode, nil)
            record("display_mode", ["width": mode.width, "height": mode.height, "status": status.rawValue])
            await pause(2)
        }
        guard let pid = testedPID else { return }
        let root = AXUIElementCreateApplication(pid)
        let windows = ax(root, "AXWindows") as? [AXUIElement] ?? []
        guard let window = windows.first(where: { String(describing: ax($0, "AXTitle") ?? "" as CFString) == "Kestrel" }) else {
            record("window_resize", ["availableTitles": windows.map { String(describing: ax($0, "AXTitle") ?? "" as CFString) }]); return
        }
        let bounds = CGDisplayBounds(display)
        var size = CGSize(width: min(1680, bounds.width - 40), height: min(980, bounds.height - 80))
        var point = CGPoint(x: bounds.minX + 20, y: bounds.minY + 40)
        if let value = AXValueCreate(.cgSize, &size) { _ = AXUIElementSetAttributeValue(window, "AXSize" as CFString, value) }
        if let value = AXValueCreate(.cgPoint, &point) { _ = AXUIElementSetAttributeValue(window, "AXPosition" as CFString, value) }
        record("window_resize", ["width": size.width, "height": size.height]); await pause(2)
    }

    @discardableResult static func collectCrashReports() -> Bool {
        let reports = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
        guard let files = try? FileManager.default.contentsOfDirectory(at: reports, includingPropertiesForKeys: [.contentModificationDateKey]) else { return false }
        var found = false
        let destination = output.appendingPathComponent("crash-reports")
        try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for file in files where file.lastPathComponent.hasPrefix("Kestrel") {
            guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  Date().timeIntervalSince(modified) < 3600 else { continue }
            try? FileManager.default.copyItem(at: file, to: destination.appendingPathComponent(file.lastPathComponent))
            if let text = try? String(contentsOf: file, encoding: .utf8) {
                let body = text.split(separator: "\n", maxSplits: 1).last.map(String.init) ?? text
                if let data = body.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let pid = object["pid"] as? Int, testedPIDs.contains(pid) { found = true }
                record("crash_report", ["file": file.lastPathComponent, "text": String(text.prefix(20000))])
            }
        }
        return found
    }

    static func record(_ event: String, _ details: [String: Any] = [:]) {
        let value = ["event": event, "details": details, "time": ISO8601DateFormatter().string(from: Date())] as [String: Any]
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return }
        print(text)
        fflush(stdout)
        let url = output.appendingPathComponent("events.jsonl")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        if let file = try? FileHandle(forWritingTo: url) {
            _ = try? file.seekToEnd(); try? file.write(contentsOf: data + Data([10])); try? file.close()
        }
    }

    static func save(_ name: String, _ value: Any) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent(name))
    }

    static func command(_ executable: String, _ arguments: [String]) throws {
        let child = Process(); child.executableURL = URL(fileURLWithPath: executable); child.arguments = arguments
        try child.run(); child.waitUntilExit()
        guard child.terminationStatus == 0 else { throw StoreProbeError(message: "Failed command: \(executable)") }
    }

    static func pause(_ seconds: Double = 1) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    static func collectLifecycleLog() {
        let destination = output.appendingPathComponent("native-lifecycle.log")
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let file = try? FileHandle(forWritingTo: destination) else { return }
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        process.arguments = ["show", "--last", "15m", "--style", "compact", "--predicate", "eventMessage BEGINSWITH 'KESTREL_LIFECYCLE'"]
        process.standardOutput = file; process.standardError = file
        try? process.run(); process.waitUntilExit(); try? file.close()
        if let value = try? String(contentsOf: destination, encoding: .utf8) { print(String(value.suffix(24000))) }
    }

    static func launch(reuse: Bool = false) async throws {
        if reuse, let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.shayprasad.Kestrel").first(where: { $0.bundleURL?.standardizedFileURL.path == app.path }),
           (try? await targets()) != nil {
            testedPID = running.processIdentifier; testedPIDs.insert(Int(running.processIdentifier))
            running.activate(options: [.activateIgnoringOtherApps])
            record("reused_running_app", ["pid": running.processIdentifier, "bundle": app.path])
            return
        }
        for socket in sockets.values { socket.cancel(with: .normalClosure, reason: nil) }
        sockets = [:]
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: "com.shayprasad.Kestrel")
            where running.bundleURL?.standardizedFileURL.path == app.path { running.terminate() }
        for _ in 0..<15 {
            if NSRunningApplication.runningApplications(withBundleIdentifier: "com.shayprasad.Kestrel")
                .allSatisfy({ $0.bundleURL?.standardizedFileURL.path != app.path }) { break }
            await pause()
        }
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.shayprasad.Kestrel")
            .allSatisfy({ $0.bundleURL?.standardizedFileURL.path != app.path }) else {
            throw StoreProbeError(message: "Kestrel did not finish quitting before restart")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--remote-debugging-port=\(port)"]
            + (forcesRendererAccessibility ? ["--force-renderer-accessibility"] : [])
            + additionalLaunchArguments
        let running: NSRunningApplication
        if capturesNativeOutput {
            try command("/usr/bin/open", ["-n", "-a", app.path, "--stdout", output.appendingPathComponent("native-app.stdout.log").path,
                                         "--stderr", output.appendingPathComponent("native-app.stderr.log").path, "--args"] + configuration.arguments)
            var found: NSRunningApplication?
            for _ in 0..<20 {
                found = NSRunningApplication.runningApplications(withBundleIdentifier:"com.shayprasad.Kestrel").first { $0.bundleURL?.standardizedFileURL.path == app.path }
                if found != nil { break }
                await pause(0.1)
            }
            guard let application=found else { throw StoreProbeError(message:"Kestrel did not launch through LaunchServices") }
            running=application
        } else {
        running = try await withCheckedThrowingContinuation { continuation in
            NSWorkspace.shared.openApplication(at: app, configuration: configuration) { application, error in
                if let application { continuation.resume(returning: application) }
                else { continuation.resume(throwing: error ?? StoreProbeError(message: "LaunchServices could not relaunch Kestrel")) }
            }
        }
        }
        testedPID = running.processIdentifier; testedPIDs.insert(Int(running.processIdentifier))
        for _ in 0..<30 {
            if !running.isTerminated {
                running.activate(options: [.activateIgnoringOtherApps])
                if (try? await targets()) != nil {
                    record("launched", ["pid": running.processIdentifier, "bundle": running.bundleURL?.path ?? "unknown"])
                    return
                }
            }
            await pause()
        }
        throw StoreProbeError(message: "Kestrel did not expose its loopback test endpoint or remain running.")
    }

    static func targets() async throws -> [[String: Any]] {
        let url = URL(string: "http://127.0.0.1:\(port)/json/list")!
        var request = URLRequest(url: url); request.timeoutInterval = 3
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
    }

    static func target(matching url: String) async throws -> [String: Any] {
        for _ in 0..<40 {
            if let page = try await targets().first(where: { ($0["type"] as? String) == "page" && ($0["url"] as? String)?.hasPrefix(url) == true }) { return page }
            await pause()
        }
        throw StoreProbeError(message: "No Kestrel page target for \(url)")
    }

    static func cdp(_ page: [String: Any], _ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        guard let rawURL = page["webSocketDebuggerUrl"] as? String, let url = URL(string: rawURL),
              url.host == "127.0.0.1" || url.host == "localhost" else { throw StoreProbeError(message: "No loopback page endpoint") }
        let socket: URLSessionWebSocketTask
        if let existing = sockets[rawURL] { socket = existing }
        else { socket = URLSession.shared.webSocketTask(with: url); socket.resume(); sockets[rawURL] = socket }
        let timeout = Task {
            do { try await Task.sleep(nanoseconds: 12_000_000_000); socket.cancel(with: .goingAway, reason: nil) }
            catch { }
        }
        defer { timeout.cancel() }
        nextCommandID += 1
        let commandID = nextCommandID
        let data = try JSONSerialization.data(withJSONObject: ["id": commandID, "method": method, "params": params])
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
        while true {
            let message = try await socket.receive()
            let bytes: Data
            switch message { case .data(let value): bytes = value; case .string(let value): bytes = Data(value.utf8); @unknown default: continue }
            guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { continue }
            if object["method"] != nil { observeNetwork?(object) }
            guard object["id"] as? Int == commandID else { continue }
            if let error = object["error"] { throw StoreProbeError(message: "CDP \(method): \(error)") }
            return object["result"] as? [String: Any] ?? [:]
        }
    }

    static func evaluate(_ page: [String: Any], _ expression: String) async throws -> Any {
        let result = try await cdp(page, "Runtime.evaluate", ["expression": expression, "returnByValue": true])
        if result["exceptionDetails"] != nil { throw StoreProbeError(message: "Page diagnostic expression failed") }
        return (result["result"] as? [String: Any])?["value"] ?? NSNull()
    }

    static func open(_ url: String) async throws -> [String: Any] {
        try command("/usr/bin/open", ["-a", app.path, url])
        return try await target(matching: url)
    }

    static let storeState = """
    (() => ({url:location.href, title:document.title, userAgent:navigator.userAgent,
      privateAPI:typeof window.chrome?.webstorePrivate,
      beginInstall:typeof window.chrome?.webstorePrivate?.beginInstallWithManifest3,
      completeInstall:typeof window.chrome?.webstorePrivate?.completeInstall,
      text:(document.body?.innerText||'').slice(0,14000),
      viewport:{width:innerWidth,height:innerHeight,devicePixelRatio,scrollX,scrollY},
      buttons:Array.from(document.querySelectorAll('button')).map(e=>{const r=e.getBoundingClientRect(),s=getComputedStyle(e);return {text:(e.innerText||e.getAttribute('aria-label')||'').trim(),disabled:e.disabled,display:s.display,visibility:s.visibility,rect:{x:r.x,y:r.y,width:r.width,height:r.height}}}).slice(0,100)}))()
    """

    static func install(id: String, slug: String, name: String) async throws {
        let url = "https://chromewebstore.google.com/detail/\(slug)/\(id)"
        let page = try await open(url); await pause(12)
        let baseline = try await evaluate(page, storeState)
        try save("\(slug)-baseline.json", baseline); record("store_baseline", ["name": name, "state": baseline])
        try capture("\(slug)-baseline")
        var state = baseline as? [String: Any] ?? [:]
        await clearRunnerDialogues()
        if try await clickPageButton(page, label: "No thanks") { await pause(2) }
        try await dismissStorePromotion(slug: slug)
        if try await buttonLocation(page, label: "Add to Chrome") == nil,
           (state["text"] as? String)?.localizedCaseInsensitiveContains("Switch to Chrome") == true,
           (state["userAgent"] as? String)?.contains("KestrelChromium/1.0") == true {
            let version = try await cdp(page, "Browser.getVersion")
            let product = version["product"] as? String ?? ""
            let original = state["userAgent"] as? String ?? ""
            guard product.range(of: #"^(?:Chrome|Chromium)/[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
                  original.contains("KestrelChromium/1.0") else {
                throw StoreProbeError(message: "The native install button is unavailable; a measured engine identity was not available for the diagnostic UA probe. \(version)")
            }
            let engineUA = original.replacingOccurrences(of: "KestrelChromium/1.0", with: product)
            _ = try await cdp(page, "Emulation.setUserAgentOverride", ["userAgent": engineUA])
            _ = try await cdp(page, "Page.reload", ["ignoreCache": true]); await pause(10)
            uaProbe = true
            state = try await evaluate(page, storeState) as? [String: Any] ?? [:]
            try save("\(slug)-engine-ua.json", state)
            record("engine_ua_probe", ["name": name, "product": product, "state": state])
            try capture("\(slug)-engine-ua")
            if try await clickPageButton(page, label: "No thanks") { await pause(2) }
        }
        try capture("\(slug)-before-install")
        guard try await clickPageButton(page, label: "Add to Chrome") else {
            throw StoreProbeError(message: "No unique enabled visible Add to Chrome button for \(name)")
        }
        record("clicked_store_install", ["name": name])
        if auditStoreLifecycle && id == items[1].id {
            try await darkReaderPrompt(cancelInstall:true)
            await pause(3)
            guard try installedManifest(id:id) == nil,
                  try await clickPageButton(page, label:"Add to Chrome") else {
                throw StoreProbeError(message:"Dark Reader cancellation left a package or prevented retry")
            }
            record("cancelled_install_and_retried", ["id":id])
        }
        try await confirmNativeInstall(name: name, slug: slug)
        for _ in 0..<40 {
            if let manifest = try installedManifest(id: id) {
                try save("\(slug)-installed.json", ["id": id, "manifestPath": manifest.path,
                        "manifest": try JSONSerialization.jsonObject(with: Data(contentsOf: manifest))])
                if auditStoreLifecycle, let directory = ProcessInfo.processInfo.environment["KESTREL_STORE_REFERENCE"] {
                    // Retain the Store files only in runner temp, never in the uploaded artifact.
                    let copy = URL(fileURLWithPath:directory).appendingPathComponent(id)
                    try FileManager.default.copyItem(at:manifest.deletingLastPathComponent(), to:copy)
                }
                record("installed", ["name": name, "id": id, "manifest": manifest.path])
                try capture("\(slug)-installed"); return
            }
            await pause()
        }
        throw StoreProbeError(message: "Native approval did not create the installed extension: \(name)")
    }

    static func buttonLocation(_ page: [String: Any], label: String) async throws -> [String: Any]? {
        let text = String(decoding: try JSONEncoder().encode(label), as: UTF8.self)
        _ = try await evaluate(page, """
        (()=>{const a=Array.from(document.querySelectorAll('button')).filter(e=>e.innerText.trim()===\(text)&&!e.disabled);if(a.length===1)a[0].scrollIntoView({block:'center',inline:'center',behavior:'instant'});return true;})()
        """)
        await pause(0.2)
        return try await evaluate(page, """
        (()=>{const a=Array.from(document.querySelectorAll('button')).filter(e=>e.innerText.trim()===\(text)&&!e.disabled).map(e=>({e,r:e.getBoundingClientRect()})).filter(({e,r})=>r.width>0&&r.height>0&&r.left>=0&&r.right<=innerWidth&&r.top>=0&&r.bottom<=innerHeight&&e.contains(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2)));return a.length===1?{x:a[0].r.x+a[0].r.width/2,y:a[0].r.y+a[0].r.height/2}:null;})()
        """) as? [String: Any]
    }
    static func clickPageButton(_ page: [String: Any], label: String) async throws -> Bool {
        guard let point = try await buttonLocation(page, label: label), let x = point["x"] as? Double, let y = point["y"] as? Double else { return false }
        if ProcessInfo.processInfo.environment["KESTREL_NATIVE_MOUSE_INPUT"] == "1" {
            try await nativePageClick(page, x: x, y: y)
            record("native_page_button", ["label": label, "x": x, "y": y]); return true
        }
        _ = try await cdp(page, "Input.dispatchMouseEvent", ["type": "mousePressed", "x": x, "y": y, "button": "left", "clickCount": 1])
        _ = try await cdp(page, "Input.dispatchMouseEvent", ["type": "mouseReleased", "x": x, "y": y, "button": "left", "clickCount": 1])
        record("page_button", ["label": label, "x": x, "y": y]); return true
    }

    static func nativePageBounds(_ page: [String: Any]) async throws -> CGRect {
        let viewport = try await evaluate(page, "({width:innerWidth,height:innerHeight})") as? [String: Any] ?? [:]
        guard let width = viewport["width"] as? Double, let height = viewport["height"] as? Double, let pid = testedPID else { throw StoreProbeError(message: "No native page dimensions") }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for row in windows where (row[kCGWindowOwnerPID as String] as? Int) == Int(pid) {
            if let values = row[kCGWindowBounds as String] as? [String: Any],
               let bounds = CGRect(dictionaryRepresentation: values as CFDictionary),
               abs(bounds.width - width) < 2 {
                let header = bounds.height - height
                if abs(header - 40) < 2 {
                    return CGRect(x: bounds.minX, y: bounds.minY + header, width: bounds.width, height: height)
                }
                if abs(header) < 2 { return bounds }
            }
        }
        throw StoreProbeError(message: "No visible native page window matching \(width) × \(height)")
    }

    static func nativePageClick(_ page: [String: Any], x: Double, y: Double) async throws {
        let bounds = try await nativePageBounds(page)
        let point = CGPoint(x: bounds.minX + x, y: bounds.minY + y)
        guard CGDisplayBounds(CGMainDisplayID()).contains(point) else { throw StoreProbeError(message: "Page click is outside the runner display") }
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = []; event?.post(tap: .cghidEventTap)
        }
    }

    static func clearRunnerDialogues() async {
        guard let lines = try? capture("runner-dialogues") else { return }
        let text = lines.map(\.text).joined(separator: " ").lowercased()
        let label: String?
        if text.contains("find") && text.contains("devices on local networks") && text.contains("hosted-compute") { label = "Allow" }
        else if text.contains("python") && text.contains("find devices") && text.contains("local networks") { label = "Allow" }
        else if text.contains("kestrel chromium quit unexpectedly") { label = "Ignore" }
        else { label = nil }
        if let label, let target = lines.first(where: { $0.text == label }) {
            clickScreen(target.box)
            record("runner_dialogue", ["choice": label, "mainProcessAlive": testedPID.flatMap(NSRunningApplication.init(processIdentifier:))?.isTerminated == false])
            await pause(2)
            if let pid = testedPID { NSRunningApplication(processIdentifier: pid)?.activate(options: []) }
            await pause(0.2)
        }
    }
    static func clickScreen(_ box: CGRect) {
        let display = CGDisplayBounds(CGMainDisplayID())
        let point = CGPoint(x: display.minX + box.midX * display.width, y: display.minY + (1 - box.midY) * display.height)
        for kind in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = []; event?.post(tap: .cghidEventTap)
        }
    }

    static func installedManifest(id: String) throws -> URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = support.appendingPathComponent("com.shayprasad.Kestrel/CefSwift/Default/Extensions/\(id)")
        guard FileManager.default.fileExists(atPath: root.path) else { return nil }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .map { $0.appendingPathComponent("manifest.json") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func axNodes() -> [AXUIElement] {
        guard let pid = testedPID else { return [] }
        let root = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(root, 1)
        var nodes: [AXUIElement] = []
        func visit(_ node: AXUIElement, _ depth: Int) {
            guard nodes.count < 5000, depth < 40 else { return }; nodes.append(node)
            for child in ax(node, "AXChildren") as? [AXUIElement] ?? [] { visit(child, depth + 1) }
        }
        for window in ax(root, "AXWindows") as? [AXUIElement] ?? [] { visit(window, 0) }
        return nodes
    }
    static func ax(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?; return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    static func inspectWindowSurfaces(stage: String) async throws {
        guard let pid = testedPID else { throw StoreProbeError(message: "No tested process for window census") }
        let root = AXUIElementCreateApplication(pid)
        var windows: [[String: Any]] = []
        var chromeToolbars = 0
        var embeddedChromeToolbars = 0
        for window in ax(root, "AXWindows") as? [AXUIElement] ?? [] {
            var controls: [[String: String]] = []
            var visited = 0
            var nativeToolbars = 0
            var hasKestrelHeader = false
            func visit(_ node: AXUIElement, _ depth: Int) {
                guard depth < 35, visited < 5000 else { return }; visited += 1
                let role = String(describing: ax(node, "AXRole") ?? "" as CFString)
                let description = String(describing: ax(node, "AXDescription") ?? "" as CFString)
                let title = String(describing: ax(node, "AXTitle") ?? "" as CFString)
                if role == "AXToolbar" || role == "AXTabGroup" || role == "AXTextField" ||
                    description.localizedCaseInsensitiveContains("address and search bar") {
                    controls.append(["role": role, "description": description, "title": title])
                }
                if description == "Kestrel browser controls" || description == "Browser toolbar" { hasKestrelHeader = true }
                if description.localizedCaseInsensitiveContains("address and search bar") { nativeToolbars += 1 }
                for child in ax(node, "AXChildren") as? [AXUIElement] ?? [] { visit(child, depth + 1) }
            }
            visit(window, 0)
            if hasKestrelHeader { embeddedChromeToolbars += nativeToolbars }
            else { chromeToolbars += nativeToolbars }
            windows.append(["title": String(describing: ax(window, "AXTitle") ?? "" as CFString),
                            "subrole": String(describing: ax(window, "AXSubrole") ?? "" as CFString), "controls": controls])
        }
        let visible = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
            .filter { ($0[kCGWindowOwnerPID as String] as? Int) == Int(pid) }
        let pages = try await targets().map { target in
            Dictionary(uniqueKeysWithValues: ["id", "type", "url", "title"].map { ($0, target[$0] ?? "") })
        }
        let value: [String: Any] = ["stage": stage, "windows": windows, "visible": visible,
                                  "targets": pages, "chromeToolbarCount": chromeToolbars,
                                  "embeddedChromeToolbarCount": embeddedChromeToolbars]
        record("window_census", value)
        try save("window-census-\(stage).json", value)
        try capture("window-census-\(stage)")
        if chromeToolbars > 0 {
            throw StoreProbeError(message: "A separate Chromium toolbar/window escaped Kestrel after \(stage)")
        }
        if stage == "after-dark-reader", !pages.contains(where: { ($0["url"] as? String)?.hasPrefix("https://darkreader.org/help/") == true }) {
            throw StoreProbeError(message: "Dark Reader's welcome page was lost instead of opening as a Kestrel tab")
        }
    }

    static func verifyFixtureOptions() async throws {
        var worker: [String: Any]?
        for _ in 0..<10 {
            for target in try await targets() where target["type"] as? String == "service_worker" {
                guard let text = target["url"] as? String, URL(string: text)?.path == "/background.js" else { continue }
                if try await evaluate(target, "chrome.runtime.getManifest().name") as? String == "Kestrel Chromium Extension Smoke" {
                    worker = target; break
                }
            }
            if worker != nil { break }; await pause()
        }
        guard let worker, let text = worker["url"] as? String, let host = URL(string: text)?.host else {
            throw StoreProbeError(message: "No disposable extension worker for native options-page acceptance")
        }
        let result = try await cdp(worker, "Runtime.evaluate", ["expression": "chrome.runtime.openOptionsPage().then(()=>true)", "awaitPromise": true, "returnByValue": true])
        guard result["exceptionDetails"] == nil, (result["result"] as? [String: Any])?["value"] as? Bool == true else {
            throw StoreProbeError(message: "The actual extension options API failed: \(result)")
        }
        let address = "chrome-extension://\(host)/options.html"
        var loaded = false
        await pause(0.3)
        for _ in 0..<30 {
            // The native provisional target is deliberately retired. Resolve
            // the final Kestrel target afresh instead of keeping that socket.
            let candidates = try await targets().filter { ($0["type"] as? String) == "page" && ($0["url"] as? String) == address }
            for page in candidates {
                do {
                    let state = try await evaluate(page, "({url:location.href,ready:document.readyState,text:(document.body?.innerText||'').slice(0,500)})") as? [String: Any] ?? [:]
                    record("options_target_probe", ["id": page["id"] ?? "", "state": state])
                    if state["url"] as? String == address, state["ready"] as? String == "complete",
                       (state["text"] as? String)?.contains("Kestrel extension options fixture") == true {
                        loaded = true; break
                    }
                } catch { record("retired_options_target", ["id": page["id"] ?? "", "error": error.localizedDescription]) }
            }
            if loaded { break }
            await pause(0.2)
        }
        guard loaded else {
            throw StoreProbeError(message: "The extension options document did not load in Kestrel")
        }
        await pause(0.5) // Allow the host's title/loading observations to settle.
        try await inspectWindowSurfaces(stage: "extension-options")
        record("extension_options_hosted", ["extensionID": host, "apiSucceeded": true])
    }
    static func dumpAX(_ name: String) throws {
        try save(name, axNodes().map { node in Dictionary(uniqueKeysWithValues: ["AXRole", "AXTitle", "AXDescription", "AXValue"].map { ($0, String(describing: ax(node, $0) ?? "" as CFString).prefix(400).description) }) })
    }

    static func dismissStorePromotion(slug: String) async throws {
        let screenshot = try capture("\(slug)-store-discovery")
        let text = screenshot.map(\.text).joined(separator: " ").lowercased()
        // On narrow windows the promotion clips the right-hand Get Chrome
        // button. Match its heading and the fully visible dismissal instead.
        guard text.contains("assistance in chrome"), text.contains("gemini in chrome") else { return }
        let matches = screenshot.filter {
            $0.text.lowercased().replacingOccurrences(of: "’", with: "'") == "don't use chrome"
        }
        guard matches.count == 1, let match = matches.first,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == testedPID else {
            throw StoreProbeError(message: "The visible Chrome promotion has no unambiguous dismissal button")
        }
        let display = CGDisplayBounds(CGMainDisplayID())
        let point = CGPoint(x: display.minX + match.box.midX * display.width,
                            y: display.minY + (1 - match.box.midY) * display.height)
        for kind in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            await pause(0.05)
        }
        record("dismissed_chrome_promotion", ["slug": slug])
        await pause(1)
    }

    static func confirmNativeInstall(name: String, slug: String) async throws {
        for attempt in 0..<12 {
            await pause()
            let screenshot = try capture("\(slug)-prompt-\(attempt)")
            let nodes = axNodes().filter { node in
                String(describing: ax(node, "AXRole") ?? "" as CFString) == "AXButton" &&
                ["AXTitle", "AXDescription"].contains { String(describing: ax(node, $0) ?? "" as CFString).lowercased() == "add extension" }
            }
            let text = screenshot.map(\.text).joined(separator: " ").lowercased()
            guard text.contains(name.lowercased()) else { continue }
            try dumpAX("\(slug)-prompt-ax.json")
            if nodes.count == 1, let button = nodes.first,
               let raw = ax(button, "AXPosition"), CFGetTypeID(raw) == AXValueGetTypeID() {
                var point = CGPoint.zero
                if AXValueGetValue(unsafeBitCast(raw, to: AXValue.self), .cgPoint, &point),
                   CGDisplayBounds(CGMainDisplayID()).contains(point), AXUIElementPerformAction(button, "AXPress" as CFString) == .success {
                    record("confirmed_native_install", ["name": name, "method": "AXPress"]); return
                }
            }
            let matches = screenshot.filter { $0.text.lowercased().trimmingCharacters(in: .whitespaces) == "add extension" }
            if matches.count == 1, let match = matches.first {
                let display = CGDisplayBounds(CGMainDisplayID())
                let point = CGPoint(x: display.minX + match.box.midX * display.width,
                                    y: display.minY + (1 - match.box.midY) * display.height)
                for kind in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
                    CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
                }
                record("confirmed_native_install", ["name": name, "method": "visible Quartz target", "x": point.x, "y": point.y]); return
            }
        }
        throw StoreProbeError(message: "No visible native Add extension confirmation for \(name)")
    }

    struct Recognised { let text: String; let box: CGRect }
    @discardableResult static func capture(_ name: String) throws -> [Recognised] {
        let url = output.appendingPathComponent(name + ".png")
        // A hosted display can briefly have no capture surface during a native
        // window transition. Require a real capture, with a bounded retry.
        for attempt in 0..<3 {
            do { try command("/usr/sbin/screencapture", ["-x", url.path]); break }
            catch {
                if attempt == 2 { throw error }
                record("capture_retry", ["name": name, "attempt": attempt + 1])
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate
        try VNImageRequestHandler(url: url).perform([request])
        let lines = (request.results ?? []).compactMap { observation -> Recognised? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return Recognised(text: text, box: observation.boundingBox)
        }
        try lines.map(\.text).joined(separator: "\n").write(to: output.appendingPathComponent(name + ".ocr.txt"), atomically: true, encoding: .utf8)
        record("capture", ["name": name, "text": String(lines.map(\.text).joined(separator: "\n").prefix(8000))])
        if name == "google-translate-before-install" || name == "google-translate-prompt-0" || name == "dark-reader-after-restart" || name.hasPrefix("window-census-") || name == "failure",
           let source = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let width = min(source.width, 1280), height = source.height * width / source.width
            if let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
                if let preview = context.makeImage(), let jpeg = NSBitmapImageRep(cgImage: preview).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) {
                    print("KESTREL_CWS_IMAGE \(name) \(jpeg.base64EncodedString())")
                    fflush(stdout)
                }
            }
        }
        return lines
    }

    static func verifyDarkReader(stage: String) async throws {
        let page = try await open(expanded ? "http://localhost:18743/index.html?dark=" + stage : "https://example.com/")
        for _ in 0..<30 {
            let value = try await evaluate(page, "({styles:document.querySelectorAll('style.darkreader').length,meta:!!document.querySelector('meta[name=darkreader]'),background:document.documentElement ? getComputedStyle(document.documentElement).backgroundColor : null,url:location.href})") as? [String: Any] ?? [:]
            if (value["styles"] as? Int ?? 0) > 0 || value["meta"] as? Bool == true {
                record("dark_reader_runtime", ["stage": stage, "state": value]); try capture("dark-reader-\(stage)"); return
            }
            await pause()
        }
        throw StoreProbeError(message: "Dark Reader did not inject its page styles \(stage)")
    }
}
