#!/usr/bin/env python3
"""探查「天天快答」(ttkd) 页面：是否需要登录、是否有不需要 openid 的公开接口。"""
from __future__ import annotations

import json

from playwright.sync_api import sync_playwright

UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)
TARGETS = [
    "https://www.teachermate.com.cn/ttkd-pc-ssr/home",
    "https://www.teachermate.com.cn/ttkd-pc-ssr/courses/",
    "https://v18.teachermate.cn/ttkd-pc-ssr/courses/",
]


def main() -> None:
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(user_agent=UA, viewport={"width": 1280, "height": 900}, locale="zh-CN")
        page = context.new_page()
        requests: list[str] = []
        page.on("response", lambda r: requests.append(f"{r.status} {r.url}") if "/api/" in r.url or "ttkd" in r.url else None)

        for target in TARGETS:
            print("\n=====", target)
            try:
                page.goto(target, wait_until="domcontentloaded", timeout=40000)
                page.wait_for_timeout(6000)
            except Exception as error:  # noqa: BLE001
                print("打开失败：", str(error)[:160])
                continue
            print("最终 URL：", page.url)
            text = page.inner_text("body")[:500]
            print("页面文字：", text.replace("\n", " | "))
            print("标题：", page.title())

        print("\n--- api/ttkd 响应 ---")
        for item in requests[:30]:
            print(" ", item[:170])
        browser.close()


if __name__ == "__main__":
    main()
