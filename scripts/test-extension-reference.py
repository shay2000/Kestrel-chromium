"""Reference behavior on stock Chromium, using only disposable profiles and local pages."""
import json
import os
import runpy
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import traceback
import zipfile
from contextlib import contextmanager
from http.server import ThreadingHTTPServer
from pathlib import Path
from time import monotonic

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent
AUDIT = runpy.run_path(str(ROOT / "macos-interaction-audit.py"))
Fixture = AUDIT["Fixture"]
SCRIPTS = ("control.js ads.js ads/ads.js pagead/show_ads.js adserver/ad.js ads/banner.js "
           "pogoadkit.js anymanagerrecover.js adframe.js advertising.js ads/advertisement.js adserver/banner.js").split()


class Handler(Fixture):
    def do_GET(self):
        path = self.path.split("?")[0].lstrip("/")
        if path == "index.html":
            data = (ROOT / "fixtures/extension-page.html").read_bytes()
            mime = "text/html"
        elif path in SCRIPTS:
            data = b'document.currentScript.dataset.ran = "yes";'
            mime = "application/javascript"
        elif path in ("consent-banner.html", "unsupported-consent.html"):
            data = (ROOT / "fixtures" / path).read_bytes()
            mime = "text/html"
        else:
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


@contextmanager
def browser(engine, profile, extension=None, *, headless=True):
    flags = []
    if extension:
        flags = [f"--disable-extensions-except={extension}", f"--load-extension={extension}"]
    context = engine.launch_persistent_context(profile, channel="chromium", args=flags, headless=headless)
    try:
        context.set_default_timeout(15000)
        print("Browser", context.new_cdp_session(context.pages[0]).send("Browser.getVersion")["product"])
        if extension:
            worker = (context.service_workers or [context.wait_for_event("serviceworker")])[0]
            # The serviceworker event can precede extension API initialization.
            deadline = monotonic() + 10
            while not worker.evaluate("globalThis.chrome?.runtime?.id"):
                if monotonic() >= deadline:
                    raise RuntimeError(f"Extension runtime unavailable in {worker.url}")
                context.pages[0].wait_for_timeout(100)
            version = worker.evaluate("chrome.runtime.getManifest().version")
            assert version == json.loads((extension / "manifest.json").read_text())["version"]
            print(extension.name, version)
        else:
            worker = None
        yield context, worker
    finally:
        context.close()


def filtering(context, blocked):
    page = context.new_page()
    page.goto("http://localhost:18743/index.html")
    results = page.evaluate("""paths => Promise.all(paths.map(path => new Promise(resolve => {
        const s = document.createElement('script');
        s.src = 'http://127.0.0.1:18743/' + path;
        s.onload = () => resolve(s.dataset.ran === 'yes' ? 'ran' : 'empty');
        s.onerror = () => resolve('blocked');
        document.head.appendChild(s);
    })))""", SCRIPTS)
    print("scripts", results)
    assert results == ["blocked" if blocked and i in (6, 7) else "ran" for i in range(12)]
    page.close()


def blocker(engine, root, temp):
    with browser(engine, temp / "ubol", root / "uBOLite") as (context, worker):
        dashboard = context.new_page()
        dashboard.goto(worker.url.split("/js/")[0] + "/dashboard.html")
        dashboard.wait_for_timeout(2000)
        for level in (None, 0, 2):
            actual = dashboard.evaluate("""level => chrome.runtime.sendMessage({
                hostname:'localhost', what:level === null ? 'getFilteringMode' : 'setFilteringMode', level
            })""", level)
            print("localhost filtering level", actual)
            assert actual == (2 if level is None else level)
            filtering(context, actual > 0)


def banner(context, host, active, unknown=False):
    page = context.new_page()
    name = "unsupported-consent" if unknown else "consent-banner"
    page.goto(f"http://{host}:18743/{name}.html")
    if active and not unknown:
        page.wait_for_function("document.querySelector('#result').textContent !== 'Awaiting choices'")
    else:
        page.wait_for_timeout(6000)
    result = page.locator("#result").inner_text()
    print(name, host, result)
    if unknown:
        assert result == "Waiting for a choice" and page.locator("aside button:visible").count() == 2
    else:
        assert result == ("Necessary only" if active else "Awaiting choices")
        assert page.evaluate("document.cookie") == "test_essential=1"
    page.close()


def baseline(engine, root, temp):
    with browser(engine, temp / "baseline") as (context, _):
        print("Browser", context.pages[0].evaluate("navigator.userAgent"))
        filtering(context, False)
        banner(context, "localhost", False)


def consent(engine, root, temp):
    with browser(engine, temp / "consent", root / "Consent-O-Matic") as (context, worker):
        banner(context, "localhost", True, unknown=True)
        banner(context, "127.0.0.1", True)
        for exempt in (True, False):
            worker.evaluate("""exempt => chrome.storage.sync.set({
                disabledPages: exempt ? {'127.0.0.1:18743':true} : {}
            })""", exempt)
            banner(context, "127.0.0.1", not exempt)
            banner(context, "localhost", True)


def actions(engine, root, temp):
    package = AUDIT["Audit"](None, temp / "audit", None, None, None, None).package()
    with zipfile.ZipFile(package) as archive:
        archive.extractall(temp)
    for restart in (False, True):
        with browser(engine, temp / "actions", temp / "Audit") as (context, worker):
            pages = []
            for path, badge in (("/", "A"), ("/second", "B")):
                page = context.new_page()
                page.goto("http://127.0.0.1:18743" + path)
                assert page.locator("main h2").inner_text() == "Origin active"
                report = Fixture.actions[-1]
                assert report["badge"] == badge and report["previous"] == (restart or badge == "B")
                pages.append((page, report))
            assert pages[0][1]["tabId"] != pages[1][1]["tabId"]
            for page, report in pages + pages[:1]:
                page.bring_to_front()
                active = worker.evaluate("""async () => {
                    const [tab] = await chrome.tabs.query({active:true,currentWindow:true});
                    return [tab.id,tab.windowId,await chrome.action.getBadgeText({tabId:tab.id})]
                }""")
                print("active tab, window, badge", active)
                assert active == [report[k] for k in ("tabId", "windowId", "badge")]
            pages[1][0].close()
            deadline = monotonic() + 5
            while not worker.evaluate("""async id => (await chrome.storage.session.get('events')).events
                .some(e => e[0] === 'removed' && e[1] === id)""", pages[1][1]["tabId"]):
                assert monotonic() < deadline, "No tab removal event"
                page.wait_for_timeout(100)
            page.goto("http://localhost:18743/outside")
            page.get_by_text("Page unchanged", exact=False).wait_for()
            assert not page.locator("[data-audit-injected]").count()
    assert Fixture.control_requests == 4 and Fixture.blocked_requests == 0


def access_editor(context, extension_id):
    page = context.new_page()
    page.goto("http://localhost:18743/index.html?editor=existing")

    def observe(stage, expected, foreground=True):
        page.wait_for_timeout(4000)
        assert page.title() == "Local extension network test"
        state = page.evaluate("""() => ({documentID:performance.timeOrigin, visibility:document.visibilityState,
            injected:!!document.querySelector('style.darkreader,meta[name=darkreader]')})""")
        print("Editor document", stage, state)
        if foreground:
            assert state["visibility"] == "visible"
        assert state["injected"] == expected
        return state["documentID"]

    stamp = observe("initial", True)
    for mode in ("ON_CLICK", "ON_ALL_SITES"):
        manager = context.new_page()
        manager.goto("chrome://extensions/?id=" + extension_id)
        control = manager.locator("extensions-runtime-host-permissions select:visible")
        control.select_option(mode)
        manager.wait_for_function("""async ([id,mode]) => (await chrome.developerPrivate
            .getExtensionInfo(id)).permissions.runtimeHostPermissions.hostAccess === mode""",
            arg=[extension_id, mode])
        assert observe(mode + "-existing", mode == "ON_CLICK", foreground=False) == stamp
        manager.close()
        page.bring_to_front()
        assert observe(mode + "-returned", mode == "ON_CLICK") == stamp
        page.reload()
        updated = observe(mode + "-reload", mode == "ON_ALL_SITES")
        assert updated != stamp
        stamp = updated
    page.close()


def edit_site(manager, stage):
    editor = manager.locator("extensions-runtime-host-permissions")
    if stage in ("cancel", "grant"):
        editor.locator("select:visible").select_option("ON_SPECIFIC_SITES")
    else:
        editor.locator("#hosts .site").first.wait_for()
        action = "remove" if stage == "revoke" else "edit"
        if editor.locator(".open-edit-host").is_visible():
            editor.locator(".open-edit-host").click()
            editor.locator("#action-menu-" + action).click()
        else:
            editor.locator("." + action + "-host").click()
    if stage == "revoke":
        return
    dialog = editor.locator("extensions-runtime-hosts-dialog")
    field = dialog.locator("input")
    if stage == "cancel":
        field.fill("bad host")
        assert dialog.locator("#submit").is_disabled()
    field.fill("http://127.0.0.1" if stage in ("edit", "cancelEdit") else "http://localhost")
    dialog.locator(".cancel-button" if stage in ("cancel", "cancelEdit") else "#submit").click()
    dialog.wait_for(state="detached")


def dark_reader_access(context, extension_id):
    probe = (ROOT / "fixtures/extension-site-access.js").read_text()
    for stage, expected in (("withhold", "ON_CLICK"), ("cancel", "ON_CLICK"),
                            ("grant", "ON_SPECIFIC_SITES"), ("cancelEdit", "ON_SPECIFIC_SITES"),
                            ("edit", "ON_SPECIFIC_SITES"),
                            ("revoke", "ON_CLICK"), ("restore", "ON_ALL_SITES")):
        manager = context.new_page()
        manager.goto("chrome://extensions/?id=" + extension_id)
        if stage not in ("withhold", "restore"):
            edit_site(manager, stage)
            manager.wait_for_function("""async ([id,mode]) => (await chrome.developerPrivate
                .getExtensionInfo(id)).permissions.runtimeHostPermissions.hostAccess === mode""",
                arg=[extension_id, expected])
        mode = manager.evaluate(probe, stage)
        print("Access", stage, mode)
        assert mode == expected
        manager.close()
        for host in ("localhost", "127.0.0.1"):
            page = context.new_page()
            page.goto(f"http://{host}:18743/index.html?scope={stage}")
            page.wait_for_timeout(4000)
            assert page.title() == "Local extension network test"
            injected = page.locator("style.darkreader,meta[name=darkreader]").count() > 0
            print("Injection", host, injected)
            selected_host = "127.0.0.1" if stage == "edit" else "localhost"
            assert injected == (stage == "restore" or (expected == "ON_SPECIFIC_SITES" and host == selected_host))
            page.close()


def store_item(engine, evidence, temp):
    if os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
        sys.exit("Store replay requires an isolated GitHub runner")
    # Only unpacked runtime behavior is comparable. Kestrel handles Store installation.
    name = evidence.name.removesuffix("-installed.json")
    entry = json.loads(evidence.read_text())
    source = evidence.parent.parent / "store-reference" / entry["id"]
    extension = temp / name
    shutil.copytree(source, extension, ignore=shutil.ignore_patterns("_metadata"))
    assert json.loads((extension / "manifest.json").read_text()) == entry["manifest"]
    with browser(engine, temp / (name + "-profile"), extension, headless=False) as (context, worker):
        assert worker.evaluate("chrome.runtime.id") == entry["id"], "Store ID mismatch"
        print("Matched Store ID", entry["id"])
        page = context.pages[0]
        print("Loading loopback page")
        page.goto("http://localhost:18743/index.html")
        page.bring_to_front()
        page.wait_for_timeout(2500)
        if name == "dark-reader":
            page.locator("style.darkreader,meta[name=darkreader]").first.wait_for(state="attached")
            print("PASS Dark Reader styles")
        if name == "ublock-origin-lite":
            filtering(context, True)
            page.bring_to_front()
        print("Opening popup", name)
        worker.evaluate("""Promise.race([chrome.action.openPopup(), new Promise((_, reject) =>
            setTimeout(() => reject(Error('popup did not open')), 8000))])""")
        page.wait_for_timeout(1500)
        assert worker.evaluate("""async () => (await chrome.runtime.getContexts({
            contextTypes:['POPUP']})).length === 1"""), "missing popup context"
        print("PASS popup context", name)
        if name == "dark-reader":
            access_editor(context, entry["id"])
            dark_reader_access(context, entry["id"])


def store(root):
    # A stalled vendor worker must leave time to exercise the other three profiles.
    installed = sorted(root.glob("*-installed.json"))
    if len(installed) != 4:
        sys.exit("Incomplete Store matrix")
    failed = []
    for evidence in installed:
        with tempfile.TemporaryDirectory() as directory:
            child = subprocess.Popen([sys.executable, "-u", __file__, "--item", str(evidence), directory],
                                     start_new_session=True)
            try:
                if child.wait(timeout=180 if evidence.name == "dark-reader-installed.json" else 65):
                    failed.append(evidence.name)
            except subprocess.TimeoutExpired:
                print("Timed out", evidence.name)
                os.killpg(child.pid, signal.SIGKILL)
                child.wait()
                failed.append(evidence.name)
    if failed:
        sys.exit("Store reference failed for " + ", ".join(failed))


def main():
    if sys.argv[1] == "--item":
        with sync_playwright() as playwright:
            store_item(playwright.chromium, Path(sys.argv[2]), Path(sys.argv[3]))
        return
    failed = []
    with ThreadingHTTPServer(("127.0.0.1", 18743), Handler) as server, sync_playwright() as playwright:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        if sys.argv[2:] == ["--store"]:
            store(Path(sys.argv[1]).resolve())
            server.shutdown()
            return
        for check in (baseline, blocker, consent, actions):
            try:
                with tempfile.TemporaryDirectory() as directory:
                    check(playwright.chromium, Path(sys.argv[1]).resolve(), Path(directory))
                print("PASS", check.__name__)
            except Exception:
                traceback.print_exc()
                failed.append(check.__name__)
        server.shutdown()
    if failed:
        sys.exit("Failed: " + ", ".join(failed))


if __name__ == "__main__":
    main()
