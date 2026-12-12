#!/usr/bin/env python3
"""批量采集 HUSTPass 验证码图片（仅图片，不含账号信息），供后续训练/评估用。

用法：
  python tools/captcha_collect.py --count 500
  python tools/captcha_collect.py --count 500 --out dist/captcha-samples

说明：
  - /cas/code 是公开接口，不需要登录；
  - 采到的图片没有标签，训练前需要人工/半自动标注；
  - 请只在遵守学校规定的前提下用于自己的登录辅助。
"""
from __future__ import annotations

import argparse
import pathlib
import time
import urllib.request
import uuid

URL = "https://pass.hust.edu.cn/cas/code"
UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--count", type=int, default=500)
    parser.add_argument("--out", default="dist/captcha-samples")
    parser.add_argument("--delay", type=float, default=0.4, help="每次请求间隔秒")
    args = parser.parse_args()

    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    saved = 0
    for index in range(args.count):
        request = urllib.request.Request(f"{URL}?r={uuid.uuid4()}", headers={"User-Agent": UA})
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                data = response.read()
        except Exception as error:  # noqa: BLE001
            print(f"  ! 第 {index + 1} 张失败：{error}")
            time.sleep(1.0)
            continue

        suffix = ".gif" if data[:6] in (b"GIF87a", b"GIF89a") else ".png"
        (out / f"captcha_{index:05d}{suffix}").write_bytes(data)
        saved += 1
        if saved % 50 == 0:
            print(f"  已采集 {saved} 张…")
        time.sleep(args.delay)

    print(f"\n完成：{saved} 张 → {out}")


if __name__ == "__main__":
    main()
