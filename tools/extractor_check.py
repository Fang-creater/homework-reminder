#!/usr/bin/env python3
"""端到端验证「网页提取」：DOM 卡片、表格、以及只有接口 JSON 的 SPA。

链路：fixture 页面（含 netcapture.js 注入）→ 无头 Edge 渲染 → extractor.js 提取 →
      交给 parser_check.mjs（与 Swift 同规则）识别 → 打印结果。

用法：python tools/extractor_check.py
依赖：本机 Edge、node。
"""
from __future__ import annotations

import datetime as dt
import html
import json
import pathlib
import re
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Resources"
EXTRACTOR = RESOURCES / "extractor.js"
NETCAPTURE = RESOURCES / "netcapture.js"
FIXTURES = [
    ("微助教 · 作业列表（DOM 卡片）", ROOT / "tools" / "fixtures" / "weizhujiao.html"),
    ("课程平台 · 作业列表（表格）", ROOT / "tools" / "fixtures" / "course-platform.html"),
    ("课程平台 · 倒计时格式（剩余X小时）", ROOT / "tools" / "fixtures" / "hust-countdown.html"),
    ("SPA · 只有接口 JSON（当前失败场景）", ROOT / "tools" / "fixtures" / "spa-homework.html"),
    ("课程平台 · 无截止日期的列表", ROOT / "tools" / "fixtures" / "course-platform-nodeadline.html"),
]
EDGE_CANDIDATES = [
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]
TZ = dt.timezone(dt.timedelta(hours=8))


def ts(year: int, month: int, day: int, hour: int, minute: int) -> int:
    return int(dt.datetime(year, month, day, hour, minute, tzinfo=TZ).timestamp() * 1000)


WEIZHUJIAO_JSON = {
    "code": 0,
    "data": {
        "courses": [
            {
                "courseId": 1731,
                "courseName": "高等数学",
                "homeworkList": [
                    {"hId": 101, "homeworkName": "第 3 章习题", "endTime": "2026-12-12 23:59:59", "submitStatus": 0},
                    {"hId": 102, "homeworkName": "期中自测", "endTime": ts(2026, 12, 18, 12, 0), "submitStatus": 0},
                ],
            }
        ]
    },
}
HUST_JSON = {
    "code": 0,
    "data": {
        "total": 2,
        "taskList": [
            {"workId": 36733, "workName": "工程训练报告", "courseName": "工程训练", "endTime": "2026-12-13 12:00:00"},
            {"workId": 36734, "workTitle": "线性代数第三章", "className": "线性代数", "deadline": "2026-12-15 23:59"},
        ],
    },
}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self) -> None:  # noqa: N802
        payload = None
        if self.path.startswith("/api/weizhujiao-homework.json"):
            payload = WEIZHUJIAO_JSON
        elif self.path.startswith("/api/hust-work.json"):
            payload = HUST_JSON
        if payload is None:
            self.send_response(404)
            self.end_headers()
            return
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt: str, *params) -> None:  # noqa: A003
        pass


def find_edge() -> str:
    for candidate in EDGE_CANDIDATES:
        if pathlib.Path(candidate).exists():
            return candidate
    raise SystemExit("找不到 Edge，无法运行提取测试")


def build_page(fixture: pathlib.Path, api_base: str) -> str:
    source = fixture.read_text(encoding="utf-8").replace("__API_BASE__", api_base)
    netcapture = NETCAPTURE.read_text(encoding="utf-8")
    extractor = EXTRACTOR.read_text(encoding="utf-8")
    source = source.replace("<head>", "<head>\n<script>\n" + netcapture + "\n</script>", 1)
    harness = (
        '<pre id="hw-out" style="display:none"></pre>\n'
        "<script>\n"
        "setTimeout(function () {\n"
        "  var out = " + extractor + ";\n"
        '  document.getElementById("hw-out").textContent = out;\n'
        "}, 2500);\n"
        "</script>\n"
    )
    if "</body>" in source:
        return source.replace("</body>", harness + "</body>")
    return source + harness


def run_headless(edge: str, page_path: pathlib.Path) -> str:
    out_file = page_path.with_suffix(".dom.html")
    url = "file:///" + str(page_path).replace("\\", "/")
    with out_file.open("wb") as handle:
        subprocess.run(
            [edge, "--headless=new", "--disable-gpu", "--hide-scrollbars",
             "--virtual-time-budget=15000", "--dump-dom", url],
            stdout=handle, stderr=subprocess.DEVNULL, timeout=120, check=False,
        )
    return out_file.read_text(encoding="utf-8", errors="replace")


def extract_payload(dom: str) -> dict:
    match = re.search(r'<pre id="hw-out"[^>]*>(.*?)</pre>', dom, re.S)
    if not match:
        raise SystemExit("页面里没有找到提取结果，JS 可能没有执行")
    return json.loads(html.unescape(match.group(1)))


def main() -> None:
    edge = find_edge()
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    api_base = f"http://127.0.0.1:{port}"

    failures = 0
    all_items: list[dict] = []
    try:
        for name, fixture in FIXTURES:
            page = build_page(fixture, api_base)
            with tempfile.TemporaryDirectory() as temp_dir:
                page_path = pathlib.Path(temp_dir) / "fixture.html"
                page_path.write_text(page, encoding="utf-8")
                dom = run_headless(edge, page_path)
            payload = extract_payload(dom)
            items = payload.get("items", [])
            debug = payload.get("debug", {})
            print(f"\n=== {name} ===")
            print(f"  DOM 条目={debug.get('domCount')}  接口条目={debug.get('jsonCount')}  "
                  f"选用={debug.get('chosen')}  已记录接口={debug.get('netCount')}  文本长度={debug.get('textLength')}")
            if not items:
                print("  ✗ 没有提取到任何条目")
                failures += 1
                continue
            for item in items:
                text = str(item.get("text", "")).replace("\n", " / ")
                print(f"  · {text[:110]}")
                all_items.append(item)
            if fixture.name == "spa-homework.html":
                if debug.get("chosen") != "json" or debug.get("jsonCount", 0) < 4:
                    print("  ✗ SPA 场景没有走接口 JSON 提取")
                    failures += 1
            if fixture.name == "hust-countdown.html":
                # 5 行都要提取（含已提交/已完成，交给 App 对账自动标记完成）
                if len(items) != 5:
                    print(f"  ✗ 倒计时页面应提取 5 条，实际 {len(items)} 条")
                    failures += 1
                statuses = {str(item.get("status", "")) for item in items}
                if "submitted" not in statuses:
                    print("  ✗ 没有识别出「已提交/已完成」状态")
                    failures += 1
                print(f"  状态集合：{sorted(statuses)}")

            if fixture.name == "course-platform-nodeadline.html":
                # 没有任何截止日期的表格行也要提取出来，交给 App 归到「无截止日期」分组
                if len(items) < 5:
                    print(f"  ✗ 无截止日期页面应提取 5 条，实际 {len(items)} 条")
                    failures += 1
                statuses = {str(item.get("status", "")) for item in items}
                if "pending" not in statuses or "submitted" not in statuses:
                    print(f"  ✗ 状态识别不完整：{sorted(statuses)}")
                    failures += 1
                print(f"  状态集合：{sorted(statuses)}")
    finally:
        server.shutdown()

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
