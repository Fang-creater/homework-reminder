#!/usr/bin/env python3
"""探查微助教 v18 上是否有「扫码登录 / PC 登录」入口（学生端手机免导链接方案）。

用法：python tools/probe_wz_login.py
"""
from __future__ import annotations

import json

from playwright.sync_api import sync_playwright

UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

TARGETS = [
    "https://v18.teachermate.cn/wechat-pro-ssr/student/homework",
    "https://v18.teachermate.cn/pc-ssr/student/homework",
    "https://v18.teachermate.cn/pc-ssr/login",
    "https://v18.teachermate.cn/wechat-pro-ssr/login",
    "https://v18.teachermate.cn/",
]


def main() -> None:
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(user_agent=UA, viewport={"width": 1280, "height": 900}, locale="zh-CN")
        page = context.new_page()
        collected: list[str] = []
        page.on("request", lambda r: collected.append(r.url))

        for target in TARGETS:
            print("\n=====", target)
            try:
                page.goto(target, wait_until="domcontentloaded", timeout=30000)
                page.wait_for_timeout(5000)
            except Exception as error:  # noqa: BLE001
                print("打开失败：", str(error)[:160])
                continue
            print("最终 URL：", page.url)
            print("标题：", page.title())
            text = page.inner_text("body")[:600]
            print("页面文字：", text.replace("\n", " | "))
            links = page.evaluate(
                "Array.from(document.querySelectorAll('a')).map(a => ({t: (a.innerText||'').trim().slice(0, 24), h: a.getAttribute('href')})).slice(0, 20)"
            )
            print("链接：", json.dumps(links, ensure_ascii=False)[:800])
            canvases = page.evaluate("document.querySelectorAll('canvas').length")
            imgs = page.evaluate(
                "Array.from(document.images).map(i => i.src.slice(0, 100)).slice(0, 8)"
            )
            print("canvas:", canvases, "imgs:", json.dumps(imgs, ensure_ascii=False)[:500])
            for kw in ["扫码", "二维码", "微信", "登录", "学生", "验证码", "请输入"]:
                if kw in text:
                    print("  命中：", kw)

        print("\n===== 请求里的关键词 =====")
        for url in collected:
            low = url.lower()
            if any(k in low for k in ["login", "qr", "scan", "oauth", "wechat"]):
                print(" ", url[:170])

        browser.close()


if __name__ == "__main__":
    main()
