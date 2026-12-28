"""Confirm a regional absence of an opt-in banner against a clean stock browser."""
import json
from pathlib import Path
import sys


def check_implied(states, reference):
    expected = dict(loaded=True, banner=False, decision=True, explicit=False,
                    implied=True, gdpr=False, optional=True)
    if [row["mode"] for row in states] != ["initial", "exempt", "enabled", "disabled"]:
        raise ValueError("Missing or reordered public consent checks")
    for state in [reference, *(row["state"] for row in states)]:
        if state.keys() != expected.keys() or any(state[k] is not v for k, v in expected.items()):
            raise ValueError("Public consent differs from the unmodified regional default")


def compare(directory):
    from playwright.sync_api import sync_playwright

    result = directory / "result.json"
    report = json.loads(result.read_text())
    if report.get("passed") is True:
        print("Public banner exercised in the native test")
        return
    if report != {"local": True, "public": "pending-reference"}:
        raise ValueError("Native consent replay did not finish")
    records = [json.loads(line) for line in (directory / "events.jsonl").read_text().splitlines()]
    states = [row["details"] for row in records if row["event"] == "public_banner"]
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(headless=False)
        page = browser.new_page()
        page.goto("https://www.cookiebot.com/en/", wait_until="domcontentloaded")
        page.wait_for_timeout(8000)
        reference = page.evaluate("""() => ({
            loaded: location.hostname === 'www.cookiebot.com' && document.links.length > 5,
            banner: !!document.querySelector('#CybotCookiebotDialog')?.getClientRects().length,
            decision: window.Cookiebot?.hasResponse === true,
            explicit: window.Cookiebot?.consent?.method === 'explicit',
            implied: window.Cookiebot?.consent?.method === 'implied',
            gdpr: window.Cookiebot?.regulations?.gdprApplies === true,
            optional: ['marketing','preferences','statistics'].some(k=>window.Cookiebot?.consent?.[k] === true)
        })""")
        print("Stock Chromium", browser.version, reference)
        browser.close()
    check_implied(states, reference)
    print("::warning::Cookiebot served implied consent to both browsers. Public banner handling is inconclusive.")
    report.update(public="inconclusive-no-banner", stock=reference, parity=True)
    result.write_text(json.dumps(report, indent=2))


if __name__ == "__main__":
    compare(Path(sys.argv[1]))
