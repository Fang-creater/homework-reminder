#!/usr/bin/env python3
"""把 Resources/extractor.js 生成到 Swift 常量里。

为什么：Xcode 的「文件系统同步分组」并不保证 `.js` 一定进 App 包；
而提取脚本是「自动读取」的核心，不能依赖资源拷贝。生成成 Swift 字符串后
App 一定拿得到；`Resources/extractor.js` 继续给 PC 采集器使用。

用法：python tools/generate_extractor_swift.py
（改完 extractor.js 后必须重新跑一次；check_project.py 会检查两边是否一致）
"""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
JS_PATH = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Resources" / "extractor.js"
SWIFT_PATH = ROOT / "ios" / "HomeworkReminder" / "HomeworkReminder" / "Core" / "WebExtractor.swift"

TEMPLATE = '''import Foundation

/// 网页提取脚本。
///
/// ⚠️ 本文件由 `tools/generate_extractor_swift.py` 从
/// `Resources/extractor.js` 生成，请改 js 后重新生成，不要手改这里。
///
/// 为什么要嵌进 Swift：`extractor.js` 同时给 PC 采集器用，但 App 侧不能
/// 依赖「.js 是否被拷进 App 包」，所以生成一份字符串常量，保证一定可用。
enum WebExtractor {
    static let script: String = #"""
{js}"""#
}
'''


def main() -> None:
    js = JS_PATH.read_text(encoding="utf-8")
    if '"""' in js:
        raise SystemExit("extractor.js 里出现了三引号，无法安全嵌入 Swift 原始字符串")
    if js and not js.endswith("\n"):
        js += "\n"
    swift = TEMPLATE.replace("{js}", js)
    SWIFT_PATH.write_text(swift, encoding="utf-8")
    print(f"已生成 {SWIFT_PATH.relative_to(ROOT)}（{len(js.splitlines())} 行 js）")


if __name__ == "__main__":
    sys.exit(main())
