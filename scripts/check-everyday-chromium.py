"""Optional upstream Chromium control. Run with Playwright and a local Chromium."""
import shutil
from playwright.sync_api import sync_playwright, expect
from everyday_fixture import journal, DRAFT

with journal() as (base, visits), sync_playwright() as p:
    browser = p.chromium.launch(executable_path=shutil.which("chromium"))
    try:
        page = browser.new_page()
        page.goto(base + "/start")
        field = page.get_by_label("Journal note")
        field.focus()
        page.keyboard.insert_text(DRAFT)
        expect(page.get_by_text("Draft saved")).to_be_visible()
        field.press("Enter")
        expect(page.get_by_text("Review the journal")).to_be_visible()
        page.go_back()
        expect(field).to_have_value(DRAFT)
        page.go_forward()
        page.get_by_role("button").click()
        end = page.get_by_text("End of field notes")
        end.scroll_into_view_if_needed()
        expect(end).to_be_in_viewport()
        assert visits.count("POST") == visits.count("/start") == visits.count("/via") == 1, visits
        print(browser.version, visits)
    finally:
        browser.close()
