#!/usr/bin/env python3
"""在没有 Xcode 的机器上做一轮结构与语法体检。

检查项：
  1. Config/Info.plist 能否被 plistlib 解析
  2. project.pbxproj 的括号是否平衡、关键 id 是否成对出现
  3. 所有 .swift 文件的括号是否平衡（能抓出被截断的文件）
  4. 工程里 pbxproj 引用的路径是否真实存在
  5. 所有 JSON 是否合法
"""
from __future__ import annotations

import json
import pathlib
import plistlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
IOS = ROOT / "ios" / "HomeworkReminder"
SRC = IOS / "HomeworkReminder"

failures: list[str] = []
checks = 0


def check(condition: bool, message: str) -> None:
    global checks
    checks += 1
    if not condition:
        failures.append(message)


# 1. Info.plist
plist_path = IOS / "Config" / "Info.plist"
try:
    with plist_path.open("rb") as handle:
        plist = plistlib.load(handle)
    check(True, "Info.plist")
    check("CFBundleDisplayName" in plist, "Info.plist 缺少 CFBundleDisplayName")
    check("CFBundleURLTypes" in plist, "Info.plist 缺少 CFBundleURLTypes")
    check("BGTaskSchedulerPermittedIdentifiers" in plist, "Info.plist 缺少后台任务标识")
    check("com.example.HomeworkReminder.refresh" in plist.get("BGTaskSchedulerPermittedIdentifiers", []),
          "Info.plist 后台任务标识不一致")
    check("UIBackgroundModes" in plist, "Info.plist 缺少 UIBackgroundModes")
    check("fetch" in plist.get("UIBackgroundModes", []), "Info.plist 没有 fetch 后台模式")
    check("NSAppTransportSecurity" in plist, "Info.plist 缺少 ATS 配置（校园网 http 页面可能打不开）")
    schemes = plist["CFBundleURLTypes"][0]["CFBundleURLSchemes"]
    check("homeworkreminder" in schemes, "URL scheme 不是 homeworkreminder")
except Exception as error:  # noqa: BLE001
    failures.append(f"Info.plist 解析失败: {error}")

# 2. pbxproj
pbx_path = IOS / "HomeworkReminder.xcodeproj" / "project.pbxproj"
pbx = pbx_path.read_text(encoding="utf-8")
check(pbx.count("{") == pbx.count("}"), f"pbxproj 花括号不平衡 {pbx.count('{')} vs {pbx.count('}')}")
check(pbx.count("(") == pbx.count(")"), f"pbxproj 圆括号不平衡 {pbx.count('(')} vs {pbx.count(')')}")
ids = set(re.findall(r"\bAA[0-9A-F]{22}\b", pbx))
check(len(ids) >= 15, f"pbxproj 里的对象 id 太少（{len(ids)}）")
check("rootObject = AA000000000000000000000A" in pbx, "pbxproj 缺少 rootObject")
check("PBXFileSystemSynchronizedRootGroup" in pbx, "pbxproj 未使用文件系统同步分组")
target_id = "AA0000000000000000000006"
check(pbx.count(target_id) >= 3, "target id 引用次数异常")
check("INFOPLIST_FILE = Config/Info.plist;" in pbx, "INFOPLIST_FILE 配置不对")
check("PRODUCT_BUNDLE_IDENTIFIER = com.example.HomeworkReminder;" in pbx, "bundle id 配置不对")
check("IPHONEOS_DEPLOYMENT_TARGET = 16.0;" in pbx, "部署目标不是 16.0")
check(pbx_path.parent.joinpath("xcshareddata/xcschemes/HomeworkReminder.xcscheme").exists(), "缺少共享 scheme")

# 3/4/5. Swift 与资源
swift_files = sorted(SRC.rglob("*.swift"))
check(len(swift_files) >= 20, f"Swift 文件数量偏少（{len(swift_files)}）")

RAW_STRING_RE = re.compile(r'#"(?:[^"]|"(?!#))*"#')
MULTILINE_RAW_RE = re.compile(r'#"""[\s\S]*?"""#')
STRING_RE = re.compile(r'"(?:[^"\\\n]|\\.)*"')


def strip_strings(text: str) -> str:
    text = MULTILINE_RAW_RE.sub('""', text)
    text = RAW_STRING_RE.sub('""', text)
    return STRING_RE.sub('""', text)


for path in swift_files:
    text = path.read_text(encoding="utf-8")
    code = strip_strings(text)
    check(code.count("{") == code.count("}"), f"{path.name}: 花括号不平衡 {code.count('{')} vs {code.count('}')}")
    check(code.count("(") == code.count(")"), f"{path.name}: 圆括号不平衡 {code.count('(')} vs {code.count(')')}")
    check(text.strip().endswith("}"), f"{path.name}: 文件结尾不像是完整的类型定义")
    check("\ufffd" not in text, f"{path.name}: 含替换字符（编码损坏）")

for relative in [
    "HomeworkReminder/App/HomeworkReminderApp.swift",
    "HomeworkReminder/Models/Model.swift",
    "HomeworkReminder/Models/Formatting.swift",
    "HomeworkReminder/Core/AssignmentStore.swift",
    "HomeworkReminder/Core/AppSettings.swift",
    "HomeworkReminder/Core/ReminderEngine.swift",
    "HomeworkReminder/Core/NotificationManager.swift",
    "HomeworkReminder/Core/AssignmentParser.swift",
    "HomeworkReminder/Core/BridgeSync.swift",
    "HomeworkReminder/Core/DeepLinkRouter.swift",
    "HomeworkReminder/Core/WebSource.swift",
    "HomeworkReminder/Core/WebCaptureService.swift",
    "HomeworkReminder/Core/AutoSync.swift",
    "HomeworkReminder/Core/WebExtractor.swift",
    "HomeworkReminder/Core/WeizhujiaoAPI.swift",
    "HomeworkReminder/Core/CookieVault.swift",
    "HomeworkReminder/Core/CredentialVault.swift",
    "HomeworkReminder/Core/CaptchaOCR.swift",
    "HomeworkReminder/Views/BackgroundCropView.swift",
    "HomeworkReminder/Core/CASLogin.swift",
    "HomeworkReminder/Resources/extractor.js",
    "HomeworkReminder/Resources/netcapture.js",
    "HomeworkReminder/Views/Theme.swift",
    "HomeworkReminder/Views/RootView.swift",
    "HomeworkReminder/Views/AssignmentListView.swift",
    "HomeworkReminder/Views/AssignmentRowView.swift",
    "HomeworkReminder/Views/AssignmentDetailView.swift",
    "HomeworkReminder/Views/AssignmentEditorView.swift",
    "HomeworkReminder/Views/SettingsView.swift",
    "HomeworkReminder/Views/PasteImportView.swift",
    "HomeworkReminder/Core/BackgroundImageStore.swift",
    "HomeworkReminder/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png",
    "HomeworkReminder/Assets.xcassets/AppIcon.appiconset/Contents.json",
    "HomeworkReminder/Assets.xcassets/AccentColor.colorset/Contents.json",
]:
    check((IOS / relative).exists(), f"缺少文件 {relative}")

for json_path in list(SRC.rglob("*.json")) + [ROOT / "bridge" / "assignments.json", ROOT / "bridge" / "sources.json"]:
    try:
        json.loads(json_path.read_text(encoding="utf-8"))
    except Exception as error:  # noqa: BLE001
        failures.append(f"{json_path.name}: JSON 非法 {error}")

for relative in ["bridge/collector.py", "bridge/serve.py", "tools/parse_items.mjs", "tools/extractor_check.py",
                 "tools/test_saved_page.py", "tools/bridge_check.py", "tools/run_all_checks.ps1",
                 "tools/weizhujiao_api_check.py", "tools/probe_wz.py", "tools/github_research.py",
                 "tools/shoot_prototype.py", "tools/captcha_collect.py",
                 "docs/CAPTCHA.md", "docs/WIDGET.md",
                 "docs/INSTALL_CN.md", "docs/TESTING.md", "docs/AUTO_FETCH.md", "docs/PRIOR_ART.md",
                 ".github/workflows/ios-unsigned-ipa.yml"]:
    check((ROOT / relative).exists(), f"缺少文件 {relative}")

capture_service = (SRC / "Core" / "WebCaptureService.swift").read_text(encoding="utf-8")
check("didAutoRetry" in capture_service, "抓取服务缺少「自动重载一次」逻辑")
check("needsLogin" in capture_service, "抓取服务缺少登录页检测")
check("CookieVault.shared.ensureRestored" in capture_service, "抓取前没有恢复 Cookie")

runner = (ROOT / "tools" / "run_all_checks.ps1").read_text(encoding="utf-8", errors="replace")
for marker in ["parser_check.mjs", "extractor_check.py", "parse_items.mjs", "bridge_check.py", "check_project.py"]:
    check(marker in runner, f"一键测试脚本没有覆盖 {marker}")

workflow = (ROOT / ".github" / "workflows" / "ios-unsigned-ipa.yml").read_text(encoding="utf-8")
check("-scheme HomeworkReminder" in workflow, "CI 没有使用 HomeworkReminder scheme")
check("HomeworkReminder-unsigned.ipa" in workflow, "CI 没有打包 ipa")
check("CODE_SIGNING_ALLOWED=NO" in workflow, "CI 没有关闭代码签名")
install_doc = (ROOT / "docs" / "INSTALL_CN.md").read_text(encoding="utf-8")
check("Sideloadly" in install_doc, "安装文档缺少 Windows 侧载说明")
check("数据源" in install_doc and "读取这一页" in install_doc, "安装文档缺少首次使用说明")

extractor_js = (SRC / "Resources" / "extractor.js").read_text(encoding="utf-8")
check("DATE_RE" in extractor_js, "extractor.js 缺少日期识别")
check("JSON.stringify" in extractor_js, "extractor.js 没有返回 JSON")
check("cardOf" in extractor_js, "extractor.js 缺少卡片收敛逻辑")
check("jsonItemsFromNet" in extractor_js, "extractor.js 缺少接口 JSON 提取")
check("NET_TIME_KEYS" in extractor_js, "extractor.js 缺少时间字段映射")

netcapture_js = (SRC / "Resources" / "netcapture.js").read_text(encoding="utf-8")
check("__hwNet" in netcapture_js, "netcapture.js 没有记录到 __hwNet")
check("XMLHttpRequest" in netcapture_js, "netcapture.js 没有 hook XHR")
check("window.fetch" in netcapture_js, "netcapture.js 没有 hook fetch")

web_extractor_swift = (SRC / "Core" / "WebExtractor.swift").read_text(encoding="utf-8")
check("generate_extractor_swift.py" in web_extractor_swift, "WebExtractor.swift 不是由脚本生成的")
check('"#' not in extractor_js, 'extractor.js 含有 "#，会提前结束 Swift 原始字符串')
check('"""' not in extractor_js, "extractor.js 含有三引号，无法嵌入 Swift")
check('"#' not in netcapture_js, 'netcapture.js 含有 "#，会提前结束 Swift 原始字符串')
check('"""' not in netcapture_js, "netcapture.js 含有三引号，无法嵌入 Swift")
check(web_extractor_swift.count('#"""') == 2, "WebExtractor.swift 原始字符串起始定界符数量不对")
check(web_extractor_swift.count('"""#') == 2, "WebExtractor.swift 原始字符串结束定界符数量不对")
check("static let netCapture" in web_extractor_swift, "WebExtractor.swift 缺少 netCapture")
for source_name, source_text in (("extractor.js", extractor_js), ("netcapture.js", netcapture_js)):
    for line in [item.strip() for item in source_text.splitlines() if item.strip()][:3]:
        check(line in web_extractor_swift, f"WebExtractor.swift 与 {source_name} 不同步：{line[:24]}")
check((ROOT / "tools" / "fixtures" / "spa-homework.html").exists(), "缺少 SPA 测试页面")

# JS 语法检查（比数括号可靠）
import subprocess

for js_name, js_text in (("extractor.js", extractor_js), ("netcapture.js", netcapture_js)):
    js_path = SRC / "Resources" / js_name
    result = subprocess.run(["node", "--check", str(js_path)], capture_output=True, text=True, encoding="utf-8", errors="replace")
    check(result.returncode == 0, f"{js_name} 语法错误：{(result.stderr or '').strip()[:200]}")

# 视图里引用的核心 API 是否存在
core_api = {
    "AssignmentStore": ["func add(", "func update(", "func delete(id:", "func setCompleted(", "func toggleCompletion(",
                        "func importAssignments(", "func clearCompleted(", "func groupedActive(", "var activeAssignments",
                        "var completedAssignments", "var pendingCount", "func assignment(id:"],
    "AppSettings": ["var defaultReminders", "var quietHours", "var badgeEnabled", "var soundEnabled",
                    "var bridgeEnabled", "var bridgeURL", "var lastBridgeSync"],
    "AssignmentParser": ["static func parse("],
    "BridgeSync": ["static func fetch("],
    "DeepLinkRouter": ["static func handle("],
    "NotificationCoordinator": ["static func reschedule()"],
    "Formatting": ["static func deadlineText(", "static func countdown(", "static func countdownShort(",
                   "static func reminderSummary(", "static func reminderList(", "static func todayHeader(",
                   "static func completedText(", "static let dateTimeFormatter"],
    "WebSourceStore": ["func upsert(", "func update(", "func delete(id:", "func setEnabled(", "func recordSync(",
                       "var enabledSources"],
    "SyncCoordinator": ["static let shared", "func syncNow(", "func syncIfDue("],
    "BackgroundSync": ["static func register()", "static func scheduleNext()"],
    "WebCaptureService": ["static let shared", "static func extract(from", "func capture("],
    "CaptureDebug": ["var summary: String"],
    "WebExtractor": ["static let script", "static let netCapture"],
    "WeizhujiaoAPI": ["static func openid(", "static func fetch(openid:", "case expired", "wechat-api/v1/homework"],
    "CookieVault": ["func ensureRestored(", "func snapshot(", "SecItemAdd", "httpCookieStore"],
    "RemoteStatus": ["case pending", "case returned", "case makeup", "case overdue", "case submitted", "case graded"],
    "RemoteAssignment": ["var externalID", "var status"],
    "CredentialVault": ["func save(", "func credential(for sourceID:", "SecItemAdd"],
    "CaptchaOCR": ["VNRecognizeTextRequest", "func recognize("],
    "CASLoginService": ["#un", "#pd", "#code", "index_login_btn", "func attemptAutoLogin("],
}

capture_source = (SRC / "Core" / "WebCaptureService.swift").read_text(encoding="utf-8")
check("didAttemptAutoLogin" in capture_source, "抓取服务没有自动登录尝试")
check("CASLoginService.attemptAutoLogin" in capture_source, "抓取服务没有调用 CAS 自动登录")
source_list_view = (SRC / "Views" / "WebSourceListView.swift").read_text(encoding="utf-8")
check("pasteWeizhujiaoCard" not in source_list_view, "数据源页还残留微助教粘贴卡片（应统一在添加数据源）")
check("screenshotCard" not in source_list_view, "数据源页还残留截图识别入口")
check("pasteFallback" not in source_list_view, "数据源页还残留备用粘贴入口")
editor_view = (SRC / "Views" / "WebSourceEditorView.swift").read_text(encoding="utf-8")
check("WebSourceKind.allCases" in editor_view, "添加数据源时类型不全")
check("创建后不可更改" in editor_view, "编辑页类型仍可切换")
check("normalizedInput" in editor_view, "编辑页没有把 openid 统一成链接")
check("canSave" in editor_view, "编辑页缺少保存校验")
check("CredentialVault.shared.save" in editor_view, "编辑页没有保存账号密码")
login_view = (SRC / "Views" / "WebLoginView.swift").read_text(encoding="utf-8")
check("handleNavigation" in login_view, "登录页没有自动填写逻辑")
check("loginHintBar" in login_view, "登录页没有自动登录提示条")
deep_link = (SRC / "Core" / "DeepLinkRouter.swift").read_text(encoding="utf-8")
check("case weizhujiao(openid: String)" in deep_link, "快捷指令入口不支持微助教链接")
check("WeizhujiaoAPI.openid(fromText:" in deep_link, "快捷指令没有识别微助教链接")
root_view = (SRC / "Views" / "RootView.swift").read_text(encoding="utf-8")
check("detectClipboard" in root_view, "主页没有剪贴板链接提示")
check("detectPatterns" in root_view, "剪贴板检测没有使用不读内容的 detectPatterns")
notification_manager = (SRC / "Core" / "NotificationManager.swift").read_text(encoding="utf-8")
check("loginNotify." in notification_manager, "登录失效通知没有 12 小时去重")
weizhujiao_api = (SRC / "Core" / "WeizhujiaoAPI.swift").read_text(encoding="utf-8")
check("attempt: Int" in weizhujiao_api, "微助教接口没有重试")
check("func openid(fromText" in weizhujiao_api, "微助教接口缺少裸 openid 解析")
captcha_ocr = (SRC / "Core" / "CaptchaOCR.swift").read_text(encoding="utf-8")
check("CIFilter" in captcha_ocr, "验证码识别没有图像预处理")
check("topCandidates(3)" in captcha_ocr, "验证码识别没有多候选排序")
check("mapLettersToDigits" in captcha_ocr, "验证码没有数字纠错（O→0/S→5 等）")
theme_swift = (SRC / "Views" / "Theme.swift").read_text(encoding="utf-8")
check("struct CourseChip" in theme_swift, "缺少课程彩色标签")
row_swift = (SRC / "Views" / "AssignmentRowView.swift").read_text(encoding="utf-8")
check("CourseChip(course:" in row_swift, "列表行没有显示课程彩色标签")
check("BackgroundCropView" in (SRC / "Views" / "SettingsView.swift").read_text(encoding="utf-8"), "换背景没有裁剪界面")
cas_login = (SRC / "Core" / "CASLogin.swift").read_text(encoding="utf-8")
check("maxAttempts" in cas_login, "自动登录没有重试验证码")
check("webView.reload()" in cas_login, "自动登录失败后没有换验证码重试")
model_swift = (SRC / "Models" / "Model.swift").read_text(encoding="utf-8")
check("startMinute" in model_swift, "免打扰没有精确到分钟")
check("startMinute" in model_swift, "免打扰没有精确到分钟")
reminders_sync = (SRC / "Core" / "RemindersSync.swift").read_text(encoding="utf-8")
check("EKEventStore" in reminders_sync, "没有接入系统「提醒事项」")
check("relativeOffset: -Double(assignment.remindersLead)" in reminders_sync, "提醒事项没有按作业自定义的提前量")
check("60 * 24 * 365" in reminders_sync, "提醒事项没有校验提前量范围（可能出现 2000 年这种脏数据）")
model_latest = (SRC / "Models" / "Model.swift").read_text(encoding="utf-8")
check("static let twoMonths" in model_latest and "static let oneMonth" in model_latest and "static let sevenDays" in model_latest, "缺少 2 个月 / 1 个月 / 7 天提醒档位")
check("static func displayCases" in model_latest, "自定义提醒档位没有参与展示")
check("syncToReminders" in model_latest, "作业没有单独的提醒事项开关")
store_latest = (SRC / "Core" / "AssignmentStore.swift").read_text(encoding="utf-8")
check("func courseIndex(" in store_latest, "缺少课程索引")
list_latest = (SRC / "Views" / "AssignmentListView.swift").read_text(encoding="utf-8")
check("courseIndex" in list_latest and "selectedCourse" in list_latest, "主页没有课程索引/筛选")
check("onPasteImport" in list_latest, "主页没有粘贴识别入口")
root_latest = (SRC / "Views" / "RootView.swift").read_text(encoding="utf-8")
check("PasteImportView()" in root_latest, "粘贴识别页面没有接上")
settings_latest = (SRC / "Views" / "SettingsView.swift").read_text(encoding="utf-8")
check("BackgroundImageStore" in settings_latest, "设置里没有自定义背景")
check("func clearAll(" in reminders_sync, "提醒事项没有清理入口")
check("remindersSyncEnabled" in (SRC / "Core" / "AppSettings.swift").read_text(encoding="utf-8"), "设置里没有提醒事项开关")
check("remindersSyncCard" in (SRC / "Views" / "SettingsView.swift").read_text(encoding="utf-8"), "设置页没有提醒事项卡片")
plist = (ROOT / "ios" / "HomeworkReminder" / "Config" / "Info.plist").read_text(encoding="utf-8")
check("NSRemindersFullAccessUsageDescription" in plist, "Info.plist 缺少提醒事项权限说明")
prior_art = (ROOT / "docs" / "PRIOR_ART.md").read_text(encoding="utf-8")
check("Ru41" in prior_art and "hust-smartcourse-cli" in prior_art, "前人调研文档内容缺失")
web_source = (SRC / "Core" / "WebSource.swift").read_text(encoding="utf-8")
check("func upsert(" in web_source, "数据源缺少去重 upsert")
check("sameIdentity" in web_source, "数据源没有按链接/openid 去重")
check("unique.count != decoded.count" in web_source, "历史重复数据源没有迁移合并")
cookie_vault = (SRC / "Core" / "CookieVault.swift").read_text(encoding="utf-8")
check("func clearCookies(" in cookie_vault, "CookieVault 缺少按域名清除登录态")
check("switchAccount" in login_view, "登录页没有切换账号入口")
check("CookieVault.shared.clearCookies" in editor_view, "编辑页换账号时没有清旧登录态")
model_swift = (SRC / "Models" / "Model.swift").read_text(encoding="utf-8")
check("var deadline: Date?" in model_swift, "作业截止时间没有做成可选（不支持无截止日期）")
check("case noDeadline" in model_swift, "缺少「无截止日期」分组")
formatting = (SRC / "Models" / "Formatting.swift").read_text(encoding="utf-8")
check("无截止日期" in formatting, "文案没有处理无截止日期")
reminder_engine = (SRC / "Core" / "ReminderEngine.swift").read_text(encoding="utf-8")
check("guard let deadline = assignment.deadline" in reminder_engine, "无截止日期仍会排提醒")
assignment_editor = (SRC / "Views" / "AssignmentEditorView.swift").read_text(encoding="utf-8")
check("hasDeadline" in assignment_editor, "编辑页没有「无截止日期」开关")
auto_sync = (SRC / "Core" / "AutoSync.swift").read_text(encoding="utf-8")
check("looksLikeHomework" in auto_sync, "网页抓取没有兜底识别无截止日期作业")
check("outcome.recognized == 0" in auto_sync, "后台同步仍会把「读到了但都是无截止日期」误判为失败")
parser_swift = (SRC / "Core" / "AssignmentParser.swift").read_text(encoding="utf-8")
check("identityWithoutDeadline" in parser_swift, "没有为无截止日期行拆标题/课程的兜底解析")

reconciler = (SRC / "Core" / "AssignmentStore.swift").read_text(encoding="utf-8")
check("func reconcile(" in reconciler, "AssignmentStore 缺少与平台状态对账的 reconcile")
check("isDoneOnPlatform" in reconciler, "对账没有使用「平台已提交」判断")
check("自动标记完成" in reconciler, "对账没有给自动完成写备注")
weizhujiao = (SRC / "Core" / "WeizhujiaoAPI.swift").read_text(encoding="utf-8")
check("RemoteAssignment(" in weizhujiao, "微助教接口没有返回 RemoteAssignment")
check("remoteStatus(from:" in weizhujiao, "微助教接口缺少状态映射")
check("statusOf" in extractor_js, "extractor.js 缺少状态识别")
check("status: statusOf(text)" in extractor_js, "extractor.js 没有把状态写进条目")
for model, needles in core_api.items():
    sources = [p.read_text(encoding="utf-8") for p in swift_files]
    haystack = "\n".join(sources)
    for needle in needles:
        check(needle in haystack, f"找不到核心 API: {model} {needle}")

print(f"检查完成：{checks} 项")
if failures:
    print("\n失败：")
    for item in failures:
        print(" -", item)
    sys.exit(1)
print("全部通过 OK")
