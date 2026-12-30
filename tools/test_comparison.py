"""Check a generated comparison page with Playwright and headless Chromium."""
import shutil
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright


def check(path):
    with sync_playwright() as api:
        browser = api.chromium.launch(executable_path=shutil.which("chromium"), headless=True)
        page = browser.new_page(viewport={"width": 1100, "height": 850})
        page.set_content(path.read_text(encoding="utf-8"))
        page.wait_for_function("videos.length >= 2 && videos.every(v => v.readyState >= 2)")
        buttons = page.locator("nav button")
        count = buttons.count()
        assert count == page.locator("video").count()
        position = page.evaluate("Math.min(...videos.map(v => v.duration)) / 2")
        page.evaluate("time => videos[0].currentTime = time", position)
        for i in [*range(1, count), 0]:
            buttons.nth(i).click()
            page.wait_for_function("!videos[active].seeking")
            assert abs(page.evaluate("videos[active].currentTime") - position) < 0.05
            assert buttons.nth(i).get_attribute("aria-pressed") == "true"
            assert page.locator("video:visible").count() == 1
        page.locator("#loop").uncheck()
        assert page.evaluate("videos.every(v => !v.loop)")
        page.locator("#replay").click()
        page.wait_for_function("!videos[0].paused")
        buttons.nth(1).click()
        page.wait_for_function("!videos[1].paused && videos[0].paused")
        page.set_viewport_size({"width": 390, "height": 844})
        assert page.evaluate("document.body.scrollWidth <= 390")
        browser.close()


if __name__ == "__main__":
    check(Path(sys.argv[1]))
    print("Passed playback, switching, seeking, loop and phone width checks.")
