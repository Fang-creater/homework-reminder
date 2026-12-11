#!/usr/bin/env python3
"""探查微助教 PC 端登录：是否存在「微信扫码登录」，登录后能否进入学生作业页。

用法：python tools/probe_wz_qr.py
"""
from __future__ import annotations

import json

from playwright.sync_api import sync_playwright

DESKTOP_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

TARGETS = [
    "https://www.teachermate.com.cn/user-login",
    "https://v18.teachermate.cn/pc-ssr/student/homework",
    "https://www.teachermate.com.cn/",
]


def main() -> None:
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(user_agent=DESKTOP_UA, viewport={"width": 1280, "height": 900}, locale="zh-CN")
        page = context.new_page()
        requests: list[str] = []
        page.on("request", lambda r: requests.append(r.url) if "api" in r.url or "login" in r.url or "qr" in r.url.lower() else None)

        for target in TARGETS:
            print("\n=====", target)
            try:
                page.goto(target, wait_until="domcontentloaded", timeout=45000)
                page.wait_for_timeout(6000)
            except Exception as error:  # noqa: BLE001
                print("打开失败：", error)
                continue
            print("最终 URL：", page.url)
            print("标题：", page.title())
            text = page.inner_text("body")[:900]
            print("页面文字：", text.replace("\n", " | "))
            for keyword in ["扫码", "微信", "二维码", "登录", "学生", "作业", "验证码"]:
                if keyword in text:
                    print("  命中关键字：", keyword)
            images = page.evaluate(
                "Array.from(document.images).map(i => ({src: i.src.slice(0, 120), w: i.naturalWidth, h: i.naturalHeight}))"
            )
            print("图片：", json.dumps(images[:6], ensure_ascii=False))
            canvases = page.evaluate("document.querySelectorAll('canvas').length")
            print("canvas 数量：", canvases)

        print("\n===== 相关请求 =====")
        for url in requests[:25]:
            print(" ", url[:160])

        browser.close()


if __name__ == "__main__":
    main()
