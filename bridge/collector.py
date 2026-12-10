#!/usr/bin/env python3
"""作业提醒 · PC 采集器（可选，给「每 12 小时自动读取」加一层保险）。

为什么需要它：
  · iOS 的后台刷新由系统调度，不保证正好 12 小时；
  · 微助教的学生端在微信 H5 里（链接里的 openid 1~2 小时就过期），手机的
    WKWebView 打不开；企业微信的 OAuth 页面也只在企业微信客户端内有效。
  · 所以在电脑上用 Playwright 保留一份长期登录态，定时抓一次，App 再定时来拉，
    这是目前最稳的「全自动」路线。

用法：
    pip install playwright && playwright install chromium
    python bridge/collector.py --login          # 第一次：打开浏览器，登录两个平台
    python bridge/collector.py                  # 抓一次，写入 bridge/assignments.json
    python bridge/collector.py --watch          # 常驻，每 12 小时抓一次

App 侧：设置 → 数据源 →「电脑采集器」，填 http://<电脑IP>:8787/duesoon（配合 bridge/serve.py）。
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import pathlib
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
BRIDGE = ROOT / "bridge"
EXTRACTOR = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Resources" / "extractor.js"
SOURCES_FILE = BRIDGE / "sources.json"
RAW_FILE = BRIDGE / "items-raw.json"
OUTPUT_FILE = BRIDGE / "assignments.json"
PROFILE_DIR = pathlib.Path.home() / ".hw-reminder-profile"
PARSER = ROOT / "tools" / "parse_items.mjs"


def load_sources() -> list[dict]:
    if not SOURCES_FILE.exists():
        raise SystemExit(f"缺少 {SOURCES_FILE}")
    sources = json.loads(SOURCES_FILE.read_text(encoding="utf-8"))
    return [item for item in sources if item.get("url")]


def save_sources(sources: list[dict]) -> None:
    SOURCES_FILE.write_text(json.dumps(sources, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def require_playwright():
    try:
        from playwright.sync_api import sync_playwright  # noqa: F401
    except ImportError:
        raise SystemExit(
            "没有安装 Playwright。先运行：\n"
            "  pip install playwright\n"
            "  playwright install chromium\n"
        )
    from playwright.sync_api import sync_playwright

    return sync_playwright


def launch(pw, headless: bool):
    return pw.chromium.launch_persistent_context(
        user_data_dir=str(PROFILE_DIR),
        headless=headless,
        viewport={"width": 430, "height": 900},
        device_scale_factor=2,
        locale="zh-CN",
        args=["--disable-blink-features=AutomationControlled"],
    )


def cmd_login() -> None:
    """第一次登录：开一个有头浏览器，用户手动登录/打开作业页，回车保存当前地址。"""
    sync_playwright = require_playwright()
    sources = load_sources()
    if not sources:
        raise SystemExit("bridge/sources.json 里还没有可用地址，先把作业页链接填进去")

    with sync_playwright() as pw:
        context = launch(pw, headless=False)
        page = context.new_page()
        for index, source in enumerate(sources):
            print(f"\n[{index + 1}/{len(sources)}] {source['name']}")
            page.goto(source["url"], wait_until="domcontentloaded")
            print("  1) 在打开的浏览器里完成登录")
            print("  2) 手动点到「我的作业 / 作业列表」页面")
            print("  3) 回到这里按回车，会保存当前地址，之后就能自动读取")
            input("  完成后按回车继续…")
            current = page.url
            if current and current.startswith("http"):
                source["url"] = current
            print(f"  已保存：{source['url']}")
        save_sources(sources)
        print("\n登录态已保存在：" + str(PROFILE_DIR))
        context.close()


def collect_once(sources: list[dict]) -> dict:
    sync_playwright = require_playwright()
    script = EXTRACTOR.read_text(encoding="utf-8")
    if not script.strip():
        raise SystemExit("extractor.js 是空的")

    payload: dict = {"sources": []}
    with sync_playwright() as pw:
        context = launch(pw, headless=True)
        page = context.new_page()
        for source in sources:
            print(f"读取 {source['name']} … {source['url']}")
            try:
                page.goto(source["url"], wait_until="domcontentloaded", timeout=45000)
                page.wait_for_timeout(3000)
                raw = page.evaluate(script)
                data = json.loads(raw)
                items = data.get("items", [])
                print(f"  提取到 {len(items)} 条候选")
                payload["sources"].append(
                    {"name": source.get("name", ""), "platform": source.get("platform", "个人"), "items": items}
                )
            except Exception as error:  # noqa: BLE001
                print(f"  失败：{error}（可能需要重新登录：python bridge/collector.py --login）")
        context.close()
    return payload


def build_assignments(payload: dict) -> int:
    RAW_FILE.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    result = subprocess.run(
        ["node", str(PARSER), str(RAW_FILE), str(OUTPUT_FILE)],
        cwd=str(ROOT), capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    if result.returncode != 0:
        print(result.stdout)
        print(result.stderr, file=sys.stderr)
        raise SystemExit("解析失败")
    print(result.stdout.strip())
    items = json.loads(OUTPUT_FILE.read_text(encoding="utf-8")).get("items", [])
    print(f"已写入 {OUTPUT_FILE}（{len(items)} 项）")
    return len(items)


def main() -> None:
    parser = argparse.ArgumentParser(description="作业提醒 PC 采集器")
    parser.add_argument("--login", action="store_true", help="打开浏览器完成一次登录")
    parser.add_argument("--watch", action="store_true", help="常驻，定时抓取")
    parser.add_argument("--interval", type=float, default=12, help="抓取间隔（小时），默认 12")
    args = parser.parse_args()

    if args.login:
        cmd_login()
        return

    sources = load_sources()
    if not sources:
        raise SystemExit("bridge/sources.json 里还没有可用地址")

    if args.watch:
        while True:
            try:
                build_assignments(collect_once(sources))
                print(f"[{dt.datetime.now().strftime('%Y-%m-%d %H:%M')}] 下一轮 {args.interval} 小时后")
            except SystemExit:
                pass
            except Exception as error:  # noqa: BLE001
                print("采集失败：", error)
            time.sleep(max(60, args.interval * 3600))
    else:
        build_assignments(collect_once(sources))


if __name__ == "__main__":
    main()
