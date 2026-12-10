#!/usr/bin/env python3
"""验证「通用作业提取脚本」在真实 DOM 结构上的效果。

链路：fixture HTML → 注入 extractor.js → 无头 Edge 渲染 → 取回 JSON →
      交给 parser_check.mjs（与 Swift 同规则）识别 → 打印结果。

用法：python tools/extractor_check.py
依赖：本机 Edge、node。
"""
from __future__ import annotations

import html
import json
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
EXTRACTOR = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Resources" / "extractor.js"
FIXTURES = [
    ("微助教 · 作业列表", ROOT / "tools" / "fixtures" / "weizhujiao.html"),
    ("课程平台 · 作业列表", ROOT / "tools" / "fixtures" / "course-platform.html"),
]
EDGE_CANDIDATES = [
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]


def find_edge() -> str:
    for candidate in EDGE_CANDIDATES:
        if pathlib.Path(candidate).exists():
            return candidate
    raise SystemExit("找不到 Edge，无法运行提取测试")


def build_page(fixture: pathlib.Path) -> str:
    source = fixture.read_text(encoding="utf-8")
    script = EXTRACTOR.read_text(encoding="utf-8")
    harness = (
        '<pre id="hw-out" style="display:none"></pre>\n'
        "<script>\n var __out = " + script + ";\n"
        ' document.getElementById("hw-out").textContent = __out;\n'
        "</script>\n"
    )
    return source.replace("</body>", harness + "</body>")


def run_headless(edge: str, page_path: pathlib.Path) -> str:
    out_file = page_path.with_suffix(".dom.html")
    url = "file:///" + str(page_path).replace("\\", "/")
    with out_file.open("wb") as handle:
        subprocess.run(
            [edge, "--headless=new", "--disable-gpu", "--hide-scrollbars",
             "--virtual-time-budget=4000", "--dump-dom", url],
            stdout=handle, stderr=subprocess.DEVNULL, timeout=90, check=False,
        )
    return out_file.read_text(encoding="utf-8", errors="replace")


def extract_payload(dom: str) -> dict:
    match = re.search(r'<pre id="hw-out"[^>]*>(.*?)</pre>', dom, re.S)
    if not match:
        raise SystemExit("页面里没有找到提取结果，JS 可能没有执行")
    return json.loads(html.unescape(match.group(1)))


def main() -> None:
    edge = find_edge()
    failures = 0
    all_items: list[dict] = []

    for name, fixture in FIXTURES:
        page = build_page(fixture)
        with tempfile.TemporaryDirectory() as temp_dir:
            page_path = pathlib.Path(temp_dir) / "fixture.html"
            page_path.write_text(page, encoding="utf-8")
            dom = run_headless(edge, page_path)
        payload = extract_payload(dom)
        items = payload.get("items", [])
        print(f"\n=== {name} ===  ({len(items)} 条)")
        if not items:
            print("  ✗ 没有提取到任何条目")
            failures += 1
            continue
        for item in items:
            text = item.get("text", "").replace("\n", " / ")
            print(f"  · {text[:110]}")
            all_items.append(item)

    items_file = ROOT / "tools" / "_extracted_items.json"
    items_file.write_text(json.dumps({"items": all_items}, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"\n提取结果已写入 {items_file.name}，交给解析器：\n")
    result = subprocess.run(
        ["node", str(ROOT / "tools" / "parser_check.mjs"), "--items", str(items_file)],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    print(result.stdout)
    if result.stderr.strip():
        print(result.stderr, file=sys.stderr)
    if result.returncode != 0:
        failures += 1
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
