#!/usr/bin/env python3
"""把 Resources/*.js 生成到 Swift 常量里。

为什么：Xcode 的「文件系统同步分组」并不保证 `.js` 一定进 App 包；
而提取脚本是「自动读取」的核心，不能依赖资源拷贝。生成成 Swift 字符串后
App 一定拿得到；`Resources/*.js` 继续给 PC 采集器和测试脚本使用。

用法：python tools/generate_extractor_swift.py
（改完 js 后必须重新跑；check_project.py 会检查两边是否一致）
"""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Resources"
SWIFT_PATH = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Core" / "WebExtractor.swift"

TEMPLATE = '''import Foundation

/// 网页提取 / 接口抓取脚本。
///
/// ⚠️ 本文件由 `tools/generate_extractor_swift.py` 从
/// `Resources/extractor.js`、`Resources/netcapture.js` 生成，请改 js 后重新生成，不要手改这里。
///
/// 为什么要嵌进 Swift：js 同时给 PC 采集器和测试脚本用，但 App 侧不能
/// 依赖「.js 是否被拷进 App 包」，所以生成字符串常量，保证一定可用。
enum WebExtractor {
    /// 在页面加载完成后执行：DOM 卡片 → 接口 JSON → 兜底整页文本。
    static let script: String = #"""
{extractor}"""#

    /// 在页面脚本执行之前注入：记录 XHR / fetch 返回的作业相关 JSON。
    static let netCapture: String = #"""
{netcapture}"""#
}
'''


def read_js(name: str) -> str:
    path = RESOURCES / name
    text = path.read_text(encoding="utf-8")
    if '"""' in text:
        raise SystemExit(f"{name} 里出现了三引号，无法安全嵌入 Swift 原始字符串")
    if '"#' in text:
        raise SystemExit(f'{name} 里出现了 "#，会提前结束 Swift 原始字符串')
    if not text.endswith("\n"):
        text += "\n"
    return text


def main() -> None:
    extractor = read_js("extractor.js")
    netcapture = read_js("netcapture.js")
    swift = TEMPLATE.replace("{extractor}", extractor).replace("{netcapture}", netcapture)
    SWIFT_PATH.write_text(swift, encoding="utf-8")
    print(f"已生成 {SWIFT_PATH.relative_to(ROOT)}"
          f"（extractor {len(extractor.splitlines())} 行，netcapture {len(netcapture.splitlines())} 行）")


if __name__ == "__main__":
    sys.exit(main())
