# 架构说明

## 1. 总览

```
┌──────────────────────────── iPhone ────────────────────────────┐
│                                                                │
│  来源（微助教 / 企业微信 / 个人）                                │
│      │ ① 复制消息 → 导入页 PasteButton                          │
│      │ ② 快捷指令 homeworkreminder://import?text=...            │
│      │ ③ PC 桥接：GET /duesoon  →  JSON                          │
│      ▼                                                          │
│  AssignmentParser  →  ParsedAssignment[]                        │
│      ▼                                                          │
│  AssignmentStore（唯一数据源，JSON 存 Application Support）      │
│      │  onChange                                                │
│      ▼                                                          │
│  ReminderEngine → ReminderPlan[]（每条 = 一次通知）              │
│      ▼                                                          │
│  NotificationManager → UNUserNotificationCenter（本地通知）      │
│                                                                │
└────────────────────────────────────────────────────────────────┘
```

全部本地：无账号、无服务器、无网络请求（除非启用桥接同步）。

---

## 2. 代码分层

| 层 | 文件 | 职责 |
|---|---|---|
| 模型 | `Models/Model.swift` | `Assignment`、`TaskSource`、`ReminderOffset`、`DeadlineGroup`、`Urgency`、`QuietHours` |
| 文案 | `Models/Formatting.swift` | `明天 23:59`、`还剩 12 小时`、`截止前 2 天、12 小时` 等统一格式，界面与通知共用 |
| 存储 | `Core/AssignmentStore.swift` | CRUD、去重导入、分组、持久化、变更回调 |
| 设置 | `Core/AppSettings.swift` | 默认提醒组合、免打扰、角标/声音、桥接地址，存 `UserDefaults` |
| 提醒 | `Core/ReminderEngine.swift` | 纯函数：作业 + 免打扰 → 通知计划 |
| 通知 | `Core/NotificationManager.swift` | 权限、分类、排期、通知动作回调、角标 |
| 解析 | `Core/AssignmentParser.swift` | 消息 → 作业（标题/课程/来源/截止/备注） |
| 桥接 | `Core/BridgeSync.swift` | 拉取 PC 端 JSON 并转成 `Assignment` |
| 深链 | `Core/DeepLinkRouter.swift` | `homeworkreminder://` 入口（import / add / sync） |
| 数据源 | `Core/WebSource.swift` | 网页数据源模型与列表（登录一次、定时读取） |
| 网页抓取 | `Core/WebCaptureService.swift` + `Resources/extractor.js` | 隐藏 WKWebView 打开页面、注入通用提取脚本、取回卡片文本 |
| 自动同步 | `Core/AutoSync.swift` | `SyncCoordinator`（网页数据源 + 桥接）、`BackgroundSync`（BGAppRefreshTask，12h） |
| 提取器 | `Core/WebExtractor.swift` | 由 `tools/generate_extractor_swift.py` 从 `Resources/extractor.js` 生成字符串常量（避免依赖 .js 是否进了 App 包） |
| 界面 | `Views/*.swift` | 主页 / 详情 / 新建 / 导入 / 设置 / 数据源 / 登录读取 |
| 编排 | `App/HomeworkReminderApp.swift` | 启动装配、`NotificationCoordinator.reschedule()` |

---

## 3. 数据模型

```swift
Assignment {
  id, title, course, source, deadline, notes,
  reminders: [ReminderOffset],   // 多档提醒
  createdAt, completedAt, externalID   // externalID 留给桥接去重/更新
}
```

- **去重键**：`source | 标题 | 截止时间(分钟)`。重复导入会被跳过，不会产生重复条目。
- **分组**：`deadline < now → 已逾期`，当天 → 今天，次日 → 明天，7 天内 → 本周，其余 → 以后。空组不展示。
- **紧急度**：逾期（红）/ 24h 内（橙）/ 3 天内（黄）/ 其余（灰）。
- **持久化**：`Application Support/HomeworkReminder/assignments.json`，`.atomic` 写入；崩溃不丢数据。

---

## 4. 提醒引擎

对每个未完成作业、每个勾选的档位：

```
fireDate = deadline - offset.minutes
fireDate <= now + 30s        → 跳过（过去的档位不再补弹）
落入免打扰时段               → 顺延到 quietHours.endHour:00
所有 fireDate 排序后取前 58 条（iOS 64 条上限留余量）
```

通知文案（`ReminderPlan`）：

- 标题：`「高等数学 第 3 章习题」还剩 12 小时`
- 正文：`明天 23:59 截止 · 微助教 · 高等数学`
- `userInfo["assignmentID"]` 用于通知动作回写数据
- 分类 `ASSIGNMENT_DUE`，动作：
  - `标记完成` → `store.setCompleted(id, true)`（不打开 App）
  - `稍后 1 小时` → 以 `snooze.<id>` 标识再排一条
  - `查看` → 打开 App

重排时机：App 启动、回到前台、数据变更（新增/删除/完成/改时间）、通知动作回写。
「稍后 1 小时」用独立前缀 `snooze.`，重排时只清理 `due.` 前缀的通知，不会误删。

---

## 5. 「主动读取」的真实可行性

这是本项目最关键的产品判断，先说结论：

> **iOS 上没有合法、稳定的办法让 App 在后台直接读取微信 / 微助教 / 企业微信里的内容。**
> 跨 App 读取需要越狱或无障碍级权限（iOS 不开放），这两个平台也没有公开的学生端 API。
> 所以「主动读取」只能在**它们之外**做：复制、快捷指令、或电脑端桥接。

| 方案 | 原理 | 是否需要人工 | 已实现 |
|---|---|---|---|
| A. 粘贴识别 | 用户复制消息 → App 内 `PasteButton` 读取剪贴板 → 解析 | 复制一次 | ✅ |
| B. 快捷指令 | `homeworkreminder://import?text=<URL 编码文本>`，可在「快捷指令」里做成分享菜单动作或桌面小组件 | 点一次 | ✅ |
| C. PC 桥接 | 电脑上脚本保持登录态，定时抓取两个平台的作业列表 → 本地 HTTP 输出 JSON → App 拉取 | 全自动 | ✅ 客户端 + 采集器 |
| D. App 内网页数据源（v2） | WKWebView 登录一次，每 12 小时复用 Cookie 抓页面 | 配置一次 | ✅ |
| E. 分享扩展（Share Extension） | 从微信/企业微信的长按菜单直接「分享到作业提醒」 | 点两次 | ⬜ 可选，需付费账号开 App Group |
| F. 无障碍/自动化 | iOS 不支持 | — | ❌ |

### C 方案怎么落地（推荐）

1. 电脑上运行 `bridge/serve.py`（零依赖），它把 `bridge/assignments.json` 暴露成 `http://<电脑IP>:8787/duesoon`。
2. 在电脑上写一个小脚本，定时把两个平台的作业清单写进 `assignments.json`：
   - **微助教**：手机端在微信小程序里，电脑上若用「微信 PC 端小程序」则无法被脚本读取；若学校有网页端入口，可用 Playwright/Puppeteer 打开、扫码登录一次（复用持久化 profile），再按 DOM 抽取。
   - **企业微信课程平台**：若在浏览器里可打开（企业微信工作台 → 应用 → 在浏览器打开），同样用 Playwright 复用登录态抽取。
   - 抽取只需拿到「标题 / 课程 / 截止时间」，其余交给 App 的解析器。
3. iPhone 与电脑连同一个 Wi-Fi，App「设置 → 桥接同步」填地址，点「立即同步」。
   每次同步按 `externalID` 合并：已存在的更新、新的插入，已完成的不会被复活。

### 桥接 JSON 协议

```json
{
  "items": [
    {
      "id": "wzj-20261212-gaoshu",
      "title": "高等数学 第 3 章习题",
      "course": "高等数学",
      "platform": "微助教",
      "deadline": "2026-12-12T23:59:00+08:00",
      "notes": "原文可选",
      "reminders": [2880, 720, 120]
    }
  ]
}
```

- `platform`：包含「微助教」→ 微助教；包含「企业微信/企微」→ 企业微信；其它 → 个人。
- `deadline`：ISO8601（带时区最佳）。
- `reminders`：截止前分钟数，缺省 `[2880, 720, 120]`。
- 多余字段会被忽略，方便你扩展。

---

## 6. 解析器规则

`AssignmentParser.parse(text)` 的处理顺序：

1. **归一化**：全角数字/斜杠/破折号转半角、去零宽字符、统一换行。
2. **识别来源**：`微助教`（含 weizhujiao）优先；`企业微信 / 企微 / 课程平台 / 作业通知` → 企业微信；否则回退到调用方给的默认来源（手动导入时是「个人」）。
3. **拆条**：多行里 ≥2 行各含截止时间 → 按行拆成多项（支持「1. … 截止 …」清单）。
4. **截止时间**（按优先级）：
   - 先找 `截止时间 / 截止日期 / 提交截止 / 提交时间 / 结束时间 / 截止 / 截至 / ddl / deadline / 到期 / due / 请于 / 请在` 后面的 48 字内解析；
   - 再尝试整段文字里的相对时间（今天/明天/周五/3 天后/还剩 2 天）；
   - 最后取文中最靠后的日期（截止日通常写在后面）。
   - 日期语法：`2026-12-12 23:59`、`2026/12/12`、`12月12日`、`12/12 23:59`、`明天 23:59`、`今晚 9 点`、`周五 18:00`、`3 天后`、`还剩 2 天`。
   - 缺省时间 23:59；`00:00` / `24:00` 视为当天 23:59（平台常见「零点截止」写法）。
   - 没有年份且已过去 30 天以上 → 顺延到明年。
5. **标题**：优先 `作业标题：/作业：` 标签；其次 `还有 2 天截止：xxx` 的冒号后内容；再次从正文挑最像作业名的一行。清洗掉 `【微助教】`、`@所有人`、说话人、列表编号、截止信息、尾部日期碎片。
6. **课程**：`《…》`；或 `课程名称：/课程：`。
7. **备注**：保留原文（≤600 字），方便回看提交要求。

`tools/parser_check.mjs` 是与 Swift 版同一套正则/优先级逻辑的 JS 复刻，用于在没有 Xcode 的机器上回归验证；15 条样例覆盖微助教、企业微信、清单、相对时间、零点截止等。

---

## 7. 验证现状

| 项 | 方式 | 结果 |
|---|---|---|
| 原型视觉/交互 | headless Edge 截图 + 人工看图 | ✅ 10 状态 |
| 解析规则 | `node tools/parser_check.mjs` | ✅ 15/15 |
| 网页提取 → 解析 | `python tools/extractor_check.py`（卡片列表 + 表格两种页面，Edge 渲染后取回） | ✅ 6/6 |
| 网页文本 → 桥接 JSON | `node tools/parse_items.mjs`（ISO8601 带时区） | ✅ 3/3 |
| 桥接协议 | 本地启动 `bridge/serve.py` + 真实 HTTP 请求 | ✅ 200 + 合法 JSON |
| 工程结构 | `python tools/check_project.py` | ✅ 全部通过 |
| Swift 编译 | GitHub Actions（macOS 15 + Xcode 16）真实编译，产物 ipa 已校验 | ✅ 2026-12-10 run 48557393148 |
| ipa 结构 | `python tools/verify_ipa.py dist/HomeworkReminder-unsigned.ipa` | ✅ 0.7 MB / arm64 / bundle id、URL scheme、后台任务齐全 |
| 通知到点弹出 | 需真机 | ⬜ |
| 12 小时后台刷新 | 需真机（系统调度） | ⬜ |

---

## 9. v2：自动读取（网页数据源 + 12 小时同步）

完整调研与方案对比见 [AUTO_FETCH.md](AUTO_FETCH.md)，这里只写实现。

### 9.1 数据流

```
主页右上角「数据源」（WebSource）        ┌─ 打开 App（前台）
   │                              ├─ 回到前台且距上次 > 12h
   ▼                              └─ BGAppRefreshTask（系统择机）
WebCaptureService.capture(url)  ← 复用 WKWebsiteDataStore 里的登录 Cookie
   │  隐藏 WKWebView 加载页面
   ▼
extractor.js（通用提取）
   │  找「含截止/日期」的叶子节点 → 按父节点结构聚类 → 收敛成「一张卡片」→ 取文本
   ▼
AssignmentParser.parse(text, defaultSource: 平台)
   ▼
AssignmentStore.importAssignments（按 来源|标题|截止分钟 去重）
   ▼
NotificationCoordinator.reschedule()   →  本地通知
```

### 9.2 关键文件

- `Core/WebSource.swift`：`WebSourceKind`（微助教 / 企业微信课程平台 / 自定义）、`WebSource`（url、enabled、lastSync、lastError、needsLogin）、`WebSourceStore`（本地 JSON）。
- `Core/WebCaptureService.swift`：隐藏 WebView 抓取 + `extract(from:)` 供登录页使用；40s 超时；页面渲染轮询（最长 ~20s）+ 自动滚动；`WKWebsiteDataStore.default()` 持久化登录；返回 `CaptureDebug` 诊断。
- `Core/WebExtractor.swift`：由 `tools/generate_extractor_swift.py` 从 `Resources/extractor.js`、`Resources/netcapture.js` 生成两个字符串常量（避免依赖 .js 是否进了 App 包）。
- `Resources/extractor.js`：App 与 PC 采集器共用的提取脚本（DOM + 接口 JSON 两条路径）。
- `Resources/netcapture.js`：`.atDocumentStart` 注入，记录 fetch/XHR 返回的作业 JSON 到 `window.__hwNet`。
- `Core/AutoSync.swift`：`SyncCoordinator` 串行跑「所有网页数据源 → 桥接」；`BackgroundSync` 注册/排期 `BGAppRefreshTask`，`Info.plist` 里声明 `BGTaskSchedulerPermittedIdentifiers` 与 `UIBackgroundModes=fetch`。
- `Resources/extractor.js`：App 与 PC 采集器共用的提取脚本。

### 9.3 提取脚本的算法

1. 遍历 `body` 下常见容器（`li/tr/div/td/article/section/a/dd/dt/p/span`），筛出**可见**、文本 4~260 字、且命中日期关键词的节点；
2. 只保留「叶子级」候选（子元素里没有日期），避免把整页当成一条；
3. 按父节点结构聚类，取候选最多的那一类，视为同一张列表里的卡片/行；
4. 从候选向上收敛到「一张卡片」（父节点文本 ≤200 字、子节点 ≤6 个、且父节点本身不是列表）；
5. 卡片文本按直接子元素**换行拼接**，让解析器能区分「标题 / 截止 / 状态」；
6. 去重、最多 60 条；一页都没命中时退回整页文本（少于 120 字视为空页面，避免「加载中…」被当成作业）。
7. **接口 JSON 路径（v3）**：遍历 `window.__hwNet`（含同源 iframe）里的 JSON，找「标题字段 + 时间字段」共存的对象，
   组装成「标题 / 课程：… / 截止时间：…」文本；字段候选包括 `homeworkName/workName/workTitle/title/name` 与
   `endTime/end_time/deadline/dueTime/closeTime/expireTime/limitTime` 等，兼容 ISO、时间戳（秒/毫秒）、`12月15日`。
   DOM 抽不到、或接口条目明显更多时优先用接口数据。
8. **诊断**：`extractor.js` 回传 `debug`（页面字数、卡片数、接口条数、接口地址、页面开头），App 失败时展示并支持复制。

测试：`python tools/extractor_check.py` 用两种典型页面（卡片列表 / 表格）跑「Edge 渲染 → 提取 → 解析」，
`node tools/parser_check.mjs` 跑 15 条消息样例。

### 9.4 12 小时的真实含义

- `BackgroundSync.scheduleNext()` 用 `earliestBeginDate = now + intervalHours`，系统可以更晚；
- 前台回到 `active` 时 `syncIfDue()` 补一次（12h 节流）；
- 后台通知（本地通知）不依赖同步，同步失败不影响已排好的提醒；
- 数据源失败会标记 `needsLogin`，UI 上橙色提示「需要重新登录」。

### 9.5 PC 采集器

`bridge/collector.py`：Playwright `launch_persistent_context(~/.hw-reminder-profile)`，
`--login` 有头模式登录一次并把「作业列表页」地址写回 `bridge/sources.json`；
无头模式每 12 小时 `page.evaluate(extractor.js)` → `tools/parse_items.mjs` → `bridge/assignments.json` → `bridge/serve.py` 暴露给 App。
`source.platform` 决定作业来源标注；`parse_items.mjs` 输出与 `BridgeSync` 的解码格式一致。



## 10. 后续路线

1. **接真机编译**，修掉首轮编译错误（Windows 上无法验证）。
2. **专用适配器**：拿到学校作业页链接/DOM 后，为微助教、企业微信课程平台各写一个「直接调 JSON 接口」的适配器，比通用 DOM 提取更稳。
3. **服务器推送**（可选）：把采集器搬上云函数 + APNs，手机不用开 App 也能准点收到「有新作业」，并彻底摆脱后台刷新不确定性。
4. 小改进：桌面小组件（今日/本周还剩几项）、按课程筛选、数据导出、分享扩展。
