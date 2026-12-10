#!/usr/bin/env python3
"""作业提醒 · PC 桥接参考服务（零依赖，只用 Python 标准库）。

作用：把电脑上的作业清单以固定 JSON 格式暴露给 iPhone 上的「作业提醒」App，
App 设置里填 `http://<这台电脑的局域网 IP>:8787/duesoon` 即可定时同步。

用法：
    python bridge/serve.py                # 监听 0.0.0.0:8787
    python bridge/serve.py --port 9000

数据来源：bridge/assignments.json（可手动编辑，也可由你自己的爬虫/脚本定时覆盖）。
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import pathlib
import socket

ROOT = pathlib.Path(__file__).resolve().parent
DATA_FILE = ROOT / "assignments.json"


def load_items() -> list[dict]:
    if not DATA_FILE.exists():
        return []
    payload = json.loads(DATA_FILE.read_text(encoding="utf-8"))
    items = payload.get("items", [])
    if not isinstance(items, list):
        raise ValueError("assignments.json 里的 items 必须是数组")
    return items


def normalized_payload() -> dict:
    """补齐字段、把 deadline 统一成带时区的 ISO8601。"""
    result = []
    for raw in load_items():
        title = (raw.get("title") or "").strip()
        deadline = raw.get("deadline")
        if not title or not deadline:
            continue
        parsed = parse_datetime(str(deadline))
        if parsed is None:
            continue
        result.append(
            {
                "id": str(raw.get("id") or f"bridge-{len(result)}"),
                "title": title,
                "course": (raw.get("course") or "").strip(),
                "platform": (raw.get("platform") or "个人").strip(),
                "deadline": parsed.isoformat(),
                "notes": (raw.get("notes") or "").strip(),
                "reminders": [int(x) for x in (raw.get("reminders") or [2880, 720, 120])],
            }
        )
    return {"items": result, "generatedAt": dt.datetime.now().astimezone().isoformat()}


def parse_datetime(value: str) -> dt.datetime | None:
    value = value.strip()
    if value.endswith("Z"):
        value = value[:-1] + "+00:00"
    for fmt in ("%Y-%m-%dT%H:%M:%S%z", "%Y-%m-%dT%H:%M%z", "%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M"):
        try:
            parsed = dt.datetime.strptime(value, fmt)
        except ValueError:
            continue
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=dt.datetime.now().astimezone().tzinfo)
        return parsed
    return None


def lan_ip() -> str:
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect(("8.8.8.8", 80))
            return sock.getsockname()[0]
    except OSError:
        return "127.0.0.1"


def main() -> None:
    parser = argparse.ArgumentParser(description="作业提醒 PC 桥接服务")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--host", default="0.0.0.0")
    args = parser.parse_args()

    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:  # noqa: N802
            path = self.path.split("?")[0].rstrip("/")
            if path in ("", "/duesoon", "/api/duesoon", "/health"):
                try:
                    body = json.dumps(normalized_payload(), ensure_ascii=False).encode("utf-8")
                except Exception as error:  # noqa: BLE001
                    self.send_response(500)
                    self.end_headers()
                    self.wfile.write(str(error).encode("utf-8"))
                    return
                self.send_response(200)
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Access-Control-Allow-Origin", "*")
                self.end_headers()
                self.wfile.write(body)
                return
            self.send_response(404)
            self.end_headers()

        def log_message(self, fmt: str, *params) -> None:  # noqa: A003
            print("[bridge]", fmt % params)

    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"作业提醒桥接服务已启动： http://{lan_ip()}:{args.port}/duesoon")
    print(f"数据文件：{DATA_FILE}")
    print("在 iPhone 的「作业提醒 → 设置 → 桥接同步」里填上面的地址（手机和电脑要连同一个 Wi-Fi）。")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止")


if __name__ == "__main__":
    main()
