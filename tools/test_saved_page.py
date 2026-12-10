#!/usr/bin/env python3
"""用你保存的真实作业页面，验证「网页提取 → 解析」能不能认出作业。

为什么需要：App 里的提取器是通用的（不针对某一所学校），
最好的验证方式就是把你平时看到的作业页拿下来跑一遍。

怎么拿到页面：
  1. 在电脑浏览器打开（并登录好）作业列表页；
  2. 按 F12 → Console → 粘贴执行：
         copy(document.documentElement.outerHTML)
  3. 打开记事本，Ctrl+V，另存为 page.html（编码 UTF-8）；
  4. 运行：python tools/test_saved_page.py page.html

也可以直接「网页另存为」，但如果页面是 JS 渲染的，另存可能只有空壳，
这时请用上面的 F12 方式。

用法：
  python tools/test_saved_page.py page.html
  python tools/test_saved_page.py *.html --json result.json
"""
from __future__ import annotations

import argparse
import html
import json
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
EXTRACTOR = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Resources" / "extractor.js"
PARSER = ROOT / "tools" / "parse_items.mjs"
EDGE_CANDIDATES = [
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]


def find_edge() -> str:
    for candidate in EDGE_CANDIDATES:
        if pathlib.Path(candidate).exists():
            return candidate
    raise SystemExit("找不到 Edge。可以手动把 extractor.js 放到页面里跑，或换一台有浏览器的机器。")


def render(page_html: str, workdir: pathlib.Path) -> str:
    script = EXTRACTOR.read_text(encoding="utf-8")
    harness = (
        '<pre id="hw-out" style="display:none"></pre>\n'
        "<script>\n var __out = " + script + ";\n"
        ' document.getElementById("hw-out").textContent = __out;\n'
        "</script>\n"
    )
    page = page_html.replace("</body>", harness + "</body>")
    if harness not in page:
        page = page_html + harness
    page_path = workdir / "saved.html"
    page_path.write_text(page, encoding="utf-8")
    dom_path = workdir / "saved.dom.html"
    url = "file:///" + str(page_path).replace("\\", "/")
    edge = find_edge()
    with dom_path.open("wb") as handle:
        subprocess.run(
            [edge, "--headless=new", "--disable-gpu", "--hide-scrollbars",
             "--virtual-time-budget=5000", "--dump-dom", url],
            stdout=handle, stderr=subprocess.DEVNULL, timeout=120, check=False,
        )
    return dom_path.read_text(encoding="utf-8", errors="replace")


def extract(dom: str) -> dict:
    match = re.search(r'<pre id="hw-out"[^>]*>(.*?)</pre>', dom, re.S)
    if not match:
        raise SystemExit("页面里没有找到提取结果（JS 可能没执行）")
    return json.loads(html.unescape(match.group(1)))


def main() -> None:
    parser = argparse.ArgumentParser(description="用真实页面验证提取器")
    parser.add_argument("pages", nargs="+", help="保存下来的 HTML 文件")
    parser.add_argument("--platform", default="微助教", help="这批页面对应的平台名（微助教 / 企业微信）")
    parser.add_argument("--json", dest="json_out", default="", help="把结果另存为 JSON")
    args = parser.parse_args()

    sources = []
    total_items = 0
    for raw_path in args.pages:
        path = pathlib.Path(raw_path)
        if not path.exists():
            print(f"跳过不存在的文件：{path}")
            continue
        print(f"\n=== {path.name} ===")
        with tempfile.TemporaryDirectory() as temp_dir:
            dom = render(path.read_text(encoding="utf-8", errors="replace"), pathlib.Path(temp_dir))
        payload = extract(dom)
        items = payload.get("items", [])
        total_items += len(items)
        print(f"页面标题：{payload.get('title', '')}")
        if not items:
            print("✗ 没提取到条目。多半是「保存下来的是 JS 空壳」，请按文件顶部说明的 F12 方式重新保存。")
            continue
        for item in items[:20]:
            text = str(item.get("text", "")).replace("\n", " / ")
            print(f"  · {text[:100]}")
        if len(items) > 20:
            print(f"  … 共 {len(items)} 条")
        sources.append({"platform": args.platform, "name": path.name, "items": items})

    if not sources:
        raise SystemExit("没有可解析的页面。")

    with tempfile.TemporaryDirectory() as temp_dir:
        raw_file = pathlib.Path(temp_dir) / "items.json"
        out_file = pathlib.Path(temp_dir) / "assignments.json"
        raw_file.write_text(json.dumps({"sources": sources}, ensure_ascii=False), encoding="utf-8")
        result = subprocess.run(
            ["node", str(PARSER), str(raw_file), str(out_file)],
            cwd=str(ROOT), capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        print("\n=== 解析结果 ===")
        print(result.stdout.strip())
        if result.returncode != 0:
            print(result.stderr, file=sys.stderr)
            raise SystemExit(1)
        assignments = json.loads(out_file.read_text(encoding="utf-8")).get("items", [])

    print(f"\n提取候选 {total_items} 条，识别成作业 {len(assignments)} 项：")
    for item in assignments:
        print(f"  → [{item['platform']}] 《{item['title']}》 课程={item['course'] or '-'} 截止={item['deadline']}")

    if args.json_out:
        pathlib.Path(args.json_out).write_text(
            json.dumps({"items": assignments}, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        print(f"\n已写入 {args.json_out}（可直接放到 bridge/assignments.json 用）")

    print("\n判定：")
    if total_items == 0:
        print("  ✗ 页面没抓到内容 → 换 F12 保存的方式，或把页面发我，我写专用适配器")
    elif len(assignments) == 0:
        print("  ✗ 抓到了内容但解析不出截止时间 → 把上面「页面标题」和提取文本发我，我调规则")
    elif len(assignments) < total_items:
        print("  △ 部分条目没识别出截止时间，看上面输出，把缺的那几条文本发我")
    else:
        print("  ✓ 全部识别成功，可以进 App 里配置这个地址了")


if __name__ == "__main__":
    sys.exit(main())
