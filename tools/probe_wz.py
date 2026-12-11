#!/usr/bin/env python3
"""抓取微助教学生端页面：记录 XHR/fetch 返回的 JSON，便于写专用适配器。

用法：
  python tools/probe_wz.py "https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=xxx"
  python tools/probe_wz.py "<url>" --click "操作系统原理"

输出：
  · 页面可见文本
  · 所有 JSON 响应（URL + 前 4000 字），并保存到 dist/_probe/*.json
"""
from __future__ import annotations

import argparse
import json
import pathlib
import re

from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "dist" / "_probe"
UA = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Mobile/15E148 MicroMessenger/8.0.50(0x1800322c) NetType/WIFI Language/zh_CN"
)


def safe_name(url: str, index: int) -> str:
    tail = re.sub(r"[^a-zA-Z0-9]+", "_", url.split("?")[0])[-80:]
    return f"{index:02d}_{tail.strip('_')}.json"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("url")
    parser.add_argument("--click", default="")
    args = parser.parse_args()

    OUT.mkdir(parents=True, exist_ok=True)
    records: list[tuple[str, int, str]] = []

    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge", headless=True)
        context = browser.new_context(user_agent=UA, viewport={"width": 390, "height": 844}, locale="zh-CN")
        page = context.new_page()

        def on_response(response) -> None:
            try:
                content_type = (response.headers or {}).get("content-type", "")
                if "json" not in content_type.lower():
                    return
                body = response.text()
                if not body or len(body) > 300000:
                    return
                records.append((response.url, response.status, body))
            except Exception:
                pass

        page.on("response", on_response)
        print("打开：", args.url)
        page.goto(args.url, wait_until="domcontentloaded", timeout=60000)
        page.wait_for_timeout(8000)

        def dump_text(label: str) -> None:
            text = page.inner_text("body")
            print(f"\n===== {label} 可见文本（{len(text)} 字）=====")
            print(text[:1500])

        dump_text("首页")

        if args.click:
            try:
                page.get_by_text(args.click, exact=False).first.click(timeout=8000)
                page.wait_for_timeout(6000)
                print("\n点击后 URL：", page.url)
                dump_text(f"点击「{args.click}」后")
            except Exception as error:  # noqa: BLE001
                print("点击失败：", error)

        print(f"\n===== JSON 响应 {len(records)} 个 =====")
        for index, (url, status, body) in enumerate(records):
            preview = body[:300].replace("\n", " ")
            print(f"[{index:02d}] {status} {url}\n     {preview}")
            (OUT / safe_name(url, index)).write_text(body, encoding="utf-8")

        browser.close()

    print(f"\nJSON 已保存到 {OUT}")


if __name__ == "__main__":
    main()
