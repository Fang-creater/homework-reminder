#!/usr/bin/env python3
"""检查编译出来的 .ipa 是否完整（不依赖 Mac）。

用法：
  python tools/verify_ipa.py dist/HomeworkReminder-unsigned.ipa
  python tools/verify_ipa.py dist/ipa-artifact.zip     # GitHub Actions 的 artifact 压缩包也能直接喂
"""
from __future__ import annotations

import io
import pathlib
import plistlib
import sys
import zipfile

MACHO_MAGIC = {
    b"\xcf\xfa\xed\xfe": "单架构 Mach-O（arm64 常见）",
    b"\xce\xfa\xed\xfe": "i386（32 位）",
    b"\xca\xfe\xba\xbe": "fat/universal（多架构）",
    b"\xbf\xba\xfe\xca": "fat/universal（小端）",
}


def open_ipa(path: pathlib.Path) -> tuple[zipfile.ZipFile, pathlib.Path]:
    """GitHub artifact 是 zip 套 ipa，这里自动拆一层。"""
    archive = zipfile.ZipFile(path)
    names = archive.namelist()
    if any(name.startswith("Payload/") for name in names):
        return archive, path

    nested = [name for name in names if name.lower().endswith(".ipa")]
    if not nested:
        archive.close()
        raise SystemExit("里面既没有 Payload，也没有 .ipa")
    data = archive.read(nested[0])
    archive.close()
    target = path.parent / pathlib.Path(nested[0]).name
    if not target.exists():
        target.write_bytes(data)
        print(f"已从 artifact 里取出：{target.name}")
    return zipfile.ZipFile(io.BytesIO(data)), target


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("用法：python tools/verify_ipa.py <ipa 或 zip>")
    given = pathlib.Path(sys.argv[1])
    if not given.exists():
        raise SystemExit(f"找不到文件：{given}")

    archive, ipa_path = open_ipa(given)
    problems: list[str] = []
    names = archive.namelist()

    apps = sorted({name.split("/")[1] for name in names if name.startswith("Payload/") and name.count("/") >= 1})
    apps = [name for name in apps if name.endswith(".app")]
    print(f"文件：{ipa_path.name}（{ipa_path.stat().st_size / 1024 / 1024:.2f} MB）")
    print(f"Payload 里的 App：{apps or '无'}")
    if not apps:
        problems.append("Payload 里没有 .app")
        apps = []

    if apps:
        app = apps[0]
        info_name = f"Payload/{app}/Info.plist"
        if info_name not in names:
            problems.append("缺少 Info.plist")
        else:
            info = plistlib.loads(archive.read(info_name))
            url_types = info.get("CFBundleURLTypes") or [{}]
            print(f"  Bundle ID        : {info.get('CFBundleIdentifier')}")
            print(f"  显示名称          : {info.get('CFBundleDisplayName') or info.get('CFBundleName')}")
            print(f"  版本              : {info.get('CFBundleShortVersionString')} ({info.get('CFBundleVersion')})")
            print(f"  最低系统          : {info.get('MinimumOSVersion')}")
            print(f"  URL Scheme        : {url_types[0].get('CFBundleURLSchemes')}")
            print(f"  后台模式          : {info.get('UIBackgroundModes')}")
            print(f"  后台任务标识      : {info.get('BGTaskSchedulerPermittedIdentifiers')}")
            print(f"  允许明文 HTTP     : {info.get('NSAppTransportSecurity', {}).get('NSAllowsArbitraryLoads')}")
            if info.get("CFBundleIdentifier") != "com.example.HomeworkReminder":
                problems.append(f"Bundle ID 是 {info.get('CFBundleIdentifier')!r}，期望 'com.example.HomeworkReminder'")
            if "homeworkreminder" not in (url_types[0].get("CFBundleURLSchemes") or []):
                problems.append("缺少 homeworkreminder URL scheme")
            if "fetch" not in (info.get("UIBackgroundModes") or []):
                problems.append("缺少 fetch 后台模式")
            if "com.example.HomeworkReminder.refresh" not in (info.get("BGTaskSchedulerPermittedIdentifiers") or []):
                problems.append("缺少后台刷新任务标识")

        binary = f"Payload/{app}/{app[:-4]}"
        if binary not in names:
            problems.append(f"缺少可执行文件 {binary}")
        else:
            data = archive.read(binary)
            magic = data[:4]
            print(f"  可执行文件        : {len(data) / 1024 / 1024:.2f} MB, magic={magic.hex()} → {MACHO_MAGIC.get(magic, '未知')}")
            if magic not in MACHO_MAGIC:
                problems.append("可执行文件不是 Mach-O")

        if f"Payload/{app}/Assets.car" in names:
            print("  资源              : Assets.car 存在")
        else:
            problems.append("缺少 Assets.car（图标可能没编进去）")

        frameworks = {name.split("/")[2] for name in names if name.startswith(f"Payload/{app}/Frameworks/")}
        if frameworks:
            print(f"  内嵌框架          : {sorted(frameworks)}")

    archive.close()
    print("\n判定：")
    if problems:
        for item in problems:
            print("  ✗", item)
        raise SystemExit(1)
    print("  ✓ 结构完整，可以拿去 Sideloadly 签名安装了")


if __name__ == "__main__":
    main()
