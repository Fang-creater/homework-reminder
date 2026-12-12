# 代码架构（给要读代码的人）

> 目标：一个 iOS 16+ 的 SwiftUI App，零第三方依赖。所有作业数据只存本机，提醒全部是 iOS 本地通知。
> 平台读取分两种：**微助教直连接口**、**企业微信课程平台网页抓取**。

## 1. 目录结构

```
ios/HomeworkReminder/HomeworkReminder/
├── App/
│   └── HomeworkReminderApp.swift        # @main、启动装配、后台任务注册
├── Models/
│   ├── Model.swift                      # Assignment / TaskSource / ReminderOffset / DeadlineGroup / RemoteStatus
│   └── Formatting.swift                 # 日期、剩余时间、pill 文案
├── Core/
│   ├── AssignmentParser.swift           # 文本 → 作业（标题/课程/来源/截止/备注）
│   ├── AssignmentStore.swift            # 唯一数据源：CRUD、去重合并、分组、持久化、与平台状态对账 reconcile
│   ├── AppSettings.swift                # 偏好设置（UserDefaults）
│   ├── ReminderEngine.swift             # 纯函数：作业 + 免打扰 → 通知计划
│   ├── NotificationManager.swift        # 权限、排期、通知动作、登录失效提醒（12h 去重）
│   ├── BridgeSync.swift                 # 电脑采集器 HTTP JSON → Assignment
│   ├── AutoSync.swift                   # SyncCoordinator（网页源 + 桥接）、BackgroundSync（BGAppRefreshTask 12h）
│   ├── WebSource.swift                  # 数据源模型/列表、预设、同步状态记录
│   ├── WebCaptureService.swift          # 隐藏 WKWebView 打开页面、注入提取脚本、等渲染、读回
│   ├── WebExtractor.swift               # 由 extractor.js/netcapture.js 生成的 JS 常量（不要手改）
│   ├── WeizhujiaoAPI.swift              # 微助教学生端接口：从链接取 openid → courses → homework → RemoteAssignment
│   ├── CookieVault.swift                # WKWebView Cookie 快照进 Keychain（含会话 Cookie），启动恢复
│   ├── CredentialVault.swift            # 课程平台账号密码（Keychain，仅自动填表用）
│   ├── CASLogin.swift                   # HUSTPass 登录页自动填表 / 验证码取图 / 提交
│   ├── RemindersSync.swift              # 同步到系统「提醒事项」：按作业开关/提前量，自动增删
│   ├── BackgroundImageStore.swift       # 自定义主页背景图（存本机）
│   └── DeepLinkRouter.swift             # homeworkreminder://import|weizhujiao|add|sync
├── Views/
│   ├── RootView.swift                   # 主容器：主页 + 各种 sheet + 剪贴板检测/自动读取
│   ├── AssignmentListView.swift         # 首页列表（分组、排序、空状态）
│   ├── AssignmentRowView.swift          # 单行
│   ├── AssignmentDetailView.swift       # 详情、完成、删除
│   ├── AssignmentEditorView.swift       # 新建/编辑作业
│   ├── SettingsView.swift               # 设置（提醒/数据/关于）
│   ├── WebSourceListView.swift          # 数据源页：微助教粘贴/自动读取、自动同步、数据源列表、电脑采集器
│   ├── WebSourceEditorView.swift        # 数据源编辑（类型固定、URL、课程平台账号密码）
│   ├── PasteImportView.swift            # 粘贴老师消息 → 识别 → 导入
│   ├── WebLoginView.swift               # App 内网页 + 「读取这一页」 + 预览导入
│   └── Theme.swift                      # 颜色、字体、Card、Toast
├── Resources/
│   ├── extractor.js                     # 通用 DOM 提取 + 接口 JSON 提取（注入网页）
│   └── netcapture.js                    # 拦截 fetch/XHR，缓存 JSON（注入网页）
├── Assets.xcassets                      # 图标
└── Info.plist

prototype/index.html                     # 交互原型（单文件，浏览器打开）
bridge/                                  # 电脑采集器（Python + Playwright + 本地 HTTP）
tools/                                   # 检查/探针/生成脚本（见 §7）
docs/                                    # 安装、测试、自动获取调研、前人方案调研
.github/workflows/ios-unsigned-ipa.yml   # GitHub Actions：编译未签名 ipa
```

## 2. 启动与数据流

```
HomeworkReminderApp
  ├─ AppSettings / AssignmentStore / WebSourceStore / NotificationManager 初始化
  ├─ BackgroundSync.register() + scheduleNext()          # 12h 后台刷新
  └─ CookieVault.ensureRestored()                        # 恢复网页登录态

RootView.onAppear / scenePhase == .active
  ├─ NotificationCoordinator.reschedule()                # 按当前作业重排通知
  ├─ SyncCoordinator.syncIfDue()                         # 到期才同步
  └─ detectClipboard()                                   # 检测剪贴板是否有网址（不读内容）
```

### 2.1 一条作业的完整生命周期

1. **获取**（三选一）：
   - 微助教：`WeizhujiaoAPI` 直连；
   - 企业微信课程平台：`WebCaptureService` 隐藏 WebView → `extractor.js`；
   - 电脑采集器：`BridgeSync` 拉 `http://PC:8787/duesoon`。
2. **入账**：`AssignmentStore.reconcile(...)` 或 `importAssignments(...)`（去重、按平台 id/标题+时间匹配、平台已交自动完成）。
3. **提醒**：`ReminderEngine.plan(...)` → `NotificationManager.schedule(...)`（≤58 条本地通知）。
4. **展示**：`AssignmentListView` 按 `DeadlineGroup` 分组；行内 pill 由 `Formatting` 算。
5. **操作**：详情页/通知动作/编辑 → `AssignmentStore` 更新 → `onChange` 触发重排。

### 2.2 微助教读取（当前主路径）

```
微信里复制链接（我的作业 / 天天快答 / 任意 H5）
  │
  ├─ 手动：数据源页 PasteButton → handlePastedWeizhujiao(text)
  └─ 自动：打开 App → detectPatterns 检测到网址 → autoReadClipboard()
        │  （只对微助教链接自动读；其他链接只提示）
        ▼
WeizhujiaoAPI.openid(fromText:)          # URL 查询参数 或 32 位 hex
  ▼
GET /wechat-api/v1/homework/courses       header: openid
  ▼
GET /wechat-api/v1/homework?courseId=…   每个课堂（≤12）
  ▼
RemoteAssignment[]（含状态：1 未完成 / 2 被打回 / 3 已超时 / 4-5 已提交 / 6,8 已评分 / 7 补交中）
  ▼
AssignmentStore.reconcile(remotes, source: .weizhujiao)
```

### 2.3 企业微信课程平台抓取

```
WebCaptureService.capture(url, sourceID, autoLogin)
  ├─ CookieVault.ensureRestored()               # 先恢复登录态
  ├─ 隐藏 WKWebView 打开目标页
  ├─ 注入 extractor.js / netcapture.js          # documentStart
  ├─ 轮询等待渲染（自动滚动）+ 40s 超时
  ├─ 登录页检测 → 若有账号密码：CASLogin 自动填 + Vision 识别验证码 + 提交，成功后重载
  └─ 页面空 → 自动重载一次（对口平台「第二次进才正常」）
  ▼
extractor.js：DOM 卡片 → 文本 + status；失败则解析接口 JSON
  ▼
AssignmentStore.reconcile(remotes, source: kind.taskSource)   # 平台已交→完成；未交→新增/更新
```

## 3. 关键类型

```swift
Assignment {
  id, title, course, source, deadline, notes,
  reminders: [ReminderOffset], createdAt, completedAt,
  externalID,            // 平台作业 id（去重）
  remoteStatus: RemoteStatus?   // 平台状态
}

RemoteStatus { pending, returned, makeup, overdue, submitted, graded, unknown }
WebSource { id, kind(.weizhujiao/.wecom/.custom), name, url, enabled,
             lastSyncAt, lastImported, lastError, needsLogin, lastDebugText,
             autoLoginEnabled }
```

## 4. 通知与提醒

- 每条作业的提醒档位默认 `[2天, 12小时, 2小时]`，可在编辑页改。
- `ReminderEngine` 纯函数：跳过已过档位，落在免打扰（精确到分钟）的顺延到结束时间。
- 单 App 最多 64 条待触发通知，只保留最近 58 条，打开 App 时重排。
- 通知动作：标记完成 / 稍后 1 小时 / 查看。
- 可选同步到系统「提醒事项」：每条作业一条，截止前 24 小时弹一次；作业完成/删除后自动删除。
  设置里有「只用提醒事项」开关，打开后 App 自己的多级本地通知会清空，只剩提醒事项的 24 小时提醒。

## 5. 后台

- `BackgroundSync` 用 `BGAppRefreshTask`（id `com.example.HomeworkReminder.refresh`），间隔来自设置，默认 12h。
- 后台同步同样走 `SyncCoordinator`；登录过期时才发通知（同一数据源 12h 内只发一次）。

## 6. 数据存储

- 作业：`AssignmentStore` → JSON 写 `Application Support`。
- 设置：`AppSettings` → `UserDefaults`（key `homeworkReminder.settings.v1`）。
- 数据源：`WebSourceStore` → JSON（同目录）。
- 网页 Cookie：`CookieVault` → Keychain（service `com.example.HomeworkReminder.cookies`）。
- 课程平台账号密码（可选）：`CredentialVault` → Keychain（service `...login`）。
- 不上传任何数据；没有账号体系；没有服务端。

## 7. 构建 / 检查 / 发布

```powershell
# 本地检查（全部离线）
powershell -ExecutionPolicy Bypass -File tools\run_all_checks.ps1   # 5 项
python tools\check_project.py        # 工程结构/一致性 300+ 项
node tools\parser_check.mjs          # 消息解析样例 15 条
python tools\extractor_check.py      # 网页提取 4 个 fixture

# 生成 JS 常量（改了 Resources/*.js 后必须跑）
python tools\generate_extractor_swift.py

# 微助教链接自测（需要有效 openid）
python tools\weizhujiao_api_check.py "https://v18.teachermate.cn/ttkd-wechat-ssr/courseKd?openid=…"

# 发布（GitHub Actions 编译未签名 ipa）
powershell -ExecutionPolicy Bypass -File tools\push_via_api.ps1 -Message "..."   # 推送
# CI 产物：actions/artifacts 的 HomeworkReminder-unsigned-ipa
python tools\verify_ipa.py dist\ipa.zip                                         # 校验结构
```

> 打包/安装：Sideloadly + 免费 Apple ID，7 天有效。详见 `docs/INSTALL_CN.md`。

## 8. 常见改动点

| 想改什么 | 看哪里 |
|---|---|
| 首页界面 / 分组顺序 | `Views/AssignmentListView.swift`、`Models/Model.swift`（DeadlineGroup） |
| 提醒档位、免打扰、通知文案 | `Models/Model.swift`、`Core/ReminderEngine.swift`、`Core/NotificationManager.swift` |
| 数据源页布局（粘贴卡片、数据源列表） | `Views/WebSourceListView.swift` |
| 数据源编辑（类型/URL/账号密码） | `Views/WebSourceEditorView.swift` |
| 微助教接口、状态映射 | `Core/WeizhujiaoAPI.swift`、`Models/Model.swift`（RemoteStatus） |
| 平台已交→自动完成、逾期处理 | `Core/AssignmentStore.swift`（`reconcile`） |
| 网页提取规则 | `Resources/extractor.js` → 跑生成脚本 → `Core/WebExtractor.swift` |
| 课程平台登录/验证码 | `Core/CASLogin.swift`、`Core/CaptchaOCR.swift`、`Core/CredentialVault.swift` |
| 快捷指令/分享入口 | `Core/DeepLinkRouter.swift`、`Views/RootView.swift` |
| 电脑采集器协议 | `bridge/collector.py`、`bridge/serve.py`、`Core/BridgeSync.swift` |

## 9. 设计约束（为什么有些事做不到）

- iOS 第三方 App **不能**做微信公众号 OAuth、**读不到微信内的 URL**；微助教学生身份只有 H5 链接里的 `openid`，且会过期。
  → 手机端只能「复制链接（或小程序里拿不到链接）」；详见 `docs/PRIOR_ART.md`、`docs/AUTO_FETCH.md`。
- 企业微信课程平台需要登录（含图片验证码），所以走「Cookie 持久化 + 自动填表/验证码 OCR + 失败回退手输」。
- 所有提醒都是本地通知，不依赖推送服务；iOS 不保证后台精确时刻，打开 App 会补一次。
