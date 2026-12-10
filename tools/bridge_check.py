#!/usr/bin/env python3
"""桥接协议自测：检查 bridge/serve.py 的输出是否满足 App 的解码要求。

用法：python tools/bridge_check.py
"""
from __future__ import annotations

import datetime as dt
import importlib.util
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SERVE = ROOT / "bridge" / "serve.py"


def load_module():
    spec = importlib.util.spec_from_file_location("bridge_serve", SERVE)
    if spec is None or spec.loader is None:
        raise SystemExit("无法加载 bridge/serve.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main() -> None:
    if not SERVE.exists():
        raise SystemExit("缺少 bridge/serve.py")
    serve = load_module()

    payload = serve.normalized_payload()
    items = payload.get("items", [])
    failures: list[str] = []

    if not items:
        failures.append("assignments.json 里没有有效条目")

    required = {"id", "title", "course", "platform", "deadline", "notes", "reminders"}
    for index, item in enumerate(items):
        missing = required - set(item)
        if missing:
            failures.append(f"第 {index + 1} 项缺字段：{sorted(missing)}")
            continue
        try:
            parsed = dt.datetime.fromisoformat(item["deadline"])
        except ValueError as error:
            failures.append(f"第 {index + 1} 项 deadline 不是 ISO8601：{item['deadline']}（{error}）")
            continue
        if parsed.tzinfo is None:
            failures.append(f"第 {index + 1} 项 deadline 没有时区：{item['deadline']}")
        if not isinstance(item["reminders"], list) or not all(isinstance(value, int) for value in item["reminders"]):
            failures.append(f"第 {index + 1} 项 reminders 不是整数数组")

    # 顺便验证几种时间格式都能解析
    for text in ["2026-12-12T23:59:00+08:00", "2026-12-12 23:59", "2026-12-12T23:59:00Z"]:
        if serve.parse_datetime(text) is None:
            failures.append(f"parse_datetime 不能解析：{text}")

    print(f"桥接数据：{len(items)} 项")
    for item in items:
        print(f"  · [{item['platform']}] {item['title']} → {item['deadline']} reminders={item['reminders']}")
    print(f"生成时间：{payload.get('generatedAt', '-')}")

    if failures:
        print("\n失败：")
        for failure in failures:
            print(" -", failure)
        raise SystemExit(1)
    print("\n桥接协议检查通过 OK")


if __name__ == "__main__":
    main()
