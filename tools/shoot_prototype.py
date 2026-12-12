#!/usr/bin/env python3
"""重新生成 prototype/screens 下的截图。

用法：python tools/shoot_prototype.py
"""
from __future__ import annotations

import pathlib
import sys

from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parent.parent
PROTO = ROOT / "prototype" / "index.html"
SCREENS = ROOT / "prototype" / "screens"

DESKTOP = [
    ("home", "#home"),
    ("detail", "#detail"),
    ("add", "#add"),
    ("settings", "#settings"),
    ("sources", "#sources"),
    ("connect", "#connect"),
    ("notify", "#notify"),
    ("done", "#done"),
    ("empty", "#empty"),
]


def main() -> None:
    SCREENS.mkdir(parents=True, exist_ok=True)
    errors: list[str] = []
    url = PROTO.as_uri()

    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(viewport={"width": 1180, "height": 1000}, device_scale_factor=1)
        page = context.new_page()
        page.on("pageerror", lambda error: errors.append(f"pageerror: {error}"))
        page.on("console", lambda message: errors.append(f"console {message.type}: {message.text}") if message.type == "error" else None)

        for name, hash_value in DESKTOP:
            page.goto(url + hash_value)
            page.wait_for_timeout(700)
            page.screenshot(path=str(SCREENS / f"{name}.png"))
            print(f"  ✓ {name}.png")

        # 数据源 → 添加数据源（新版编辑器）
        page.goto(url + "#sources")
        page.wait_for_timeout(500)
        page.locator('[data-act="add-source"]').click()
        page.wait_for_timeout(1200)
        page.screenshot(path=str(SCREENS / "source-editor.png"))
        print("  ✓ source-editor.png")

        page.set_viewport_size({"width": 390, "height": 844})
        for name, hash_value in [("mobile-home", "#home"), ("mobile-sources", "#sources")]:
            page.goto(url + hash_value)
            page.wait_for_timeout(700)
            page.screenshot(path=str(SCREENS / f"{name}.png"))
            print(f"  ✓ {name}.png")

        browser.close()

    if errors:
        print("\n控制台错误：")
        for item in errors[:20]:
            print(" ", item)
        sys.exit(1)
    print("\n全部截图完成，无 JS 错误。")


if __name__ == "__main__":
    main()
