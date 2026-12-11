#!/usr/bin/env python3
"""查明微助教 wechat-api 的鉴权方式（cookie？header？query？）。

用法：python tools/probe_wz_auth.py "<student homework url>"
"""
from __future__ import annotations

import json
import sys

from playwright.sync_api import sync_playwright

UA = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Mobile/15E148 MicroMessenger/8.0.50(0x1800322c) NetType/WIFI Language/zh_CN"
)


def main() -> None:
    url = sys.argv[1]
    requests: list[dict] = []

    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(user_agent=UA, viewport={"width": 390, "height": 844}, locale="zh-CN")
        page = context.new_page()

        def on_request(request) -> None:
            if "wechat-api" in request.url:
                requests.append(
                    {
                        "url": request.url,
                        "method": request.method,
                        "headers": request.headers,
                        "postData": request.post_data,
                    }
                )

        page.on("request", on_request)
        page.goto(url, wait_until="domcontentloaded", timeout=60000)
        page.wait_for_timeout(7000)
        try:
            page.get_by_text("操作系统原理", exact=False).first.click(timeout=8000)
            page.wait_for_timeout(5000)
        except Exception as error:  # noqa: BLE001
            print("点击课程失败：", error)

        print("===== API 请求 =====")
        for item in requests:
            print(json.dumps(item, ensure_ascii=False, indent=1)[:1200])

        print("\n===== cookies =====")
        for cookie in context.cookies():
            print(json.dumps({k: cookie.get(k) for k in ("name", "value", "domain", "path", "expires", "httpOnly", "secure")}, ensure_ascii=False))

        print("\n===== localStorage =====")
        print(page.evaluate("JSON.stringify(Object.fromEntries(Object.entries(localStorage)))")[:800])
        print("\n===== sessionStorage =====")
        print(page.evaluate("JSON.stringify(Object.fromEntries(Object.entries(sessionStorage)))")[:800])

        print("\n===== 页面内直接 fetch 测试 =====")
        print(page.evaluate("fetch('/wechat-api/v1/homework/courses', {credentials:'include'}).then(r => r.text().then(t => r.status + ' ' + t.slice(0,200)))"))

        browser.close()


if __name__ == "__main__":
    main()
