# 作业提醒 · DueSoon

把散落在 **微助教、企业微信课程平台** 里的作业集中成一张按截止时间排好序的清单；
到期前用 **iOS 原生通知**按 `2 天前 / 12 小时前 / 2 小时前` 多级提醒，通知上直接「标记完成 / 稍后 1 小时」。
自己想到的事也能加，来源标「个人」；平台读到的作业自动标平台名。

**v2 的重点：登录一次，之后每 12 小时自动读取**（不再靠复制粘贴）。
手机端内置「网页数据源」；电脑上还有可选的采集器做更稳的定时抓取。详见 [docs/AUTO_FETCH.md](docs/AUTO_FETCH.md)。

---

## 这个仓库里有什么

| 目录 | 内容 | 状态 |
|---|---|---|
| `prototype/` | 可交互 HTML 原型（单文件，双击即开），10 个状态可截图。注意：原型停留在 v3 设计，当前 App 以 `ios/` 代码为准 | ✅ |
| `ios/` | 真正的 iOS App（SwiftUI，单 target，无第三方依赖） | ✅ 源码完整，需 Xcode 编译 |
| `bridge/` | PC 采集器（Playwright 长会话登录 + 12 小时抓取）与参考 HTTP 服务 | ✅ |
| `docs/DESIGN.md` | 视觉与交互规范 | ✅ |
| `docs/ARCHITECTURE.md` | 数据流、提醒引擎、通知、验证现状 | ✅ |
| `docs/AUTO_FETCH.md` | **主动获取**：调研、方案对比、平台限制、逐版本实现记录 | ✅ |
| `docs/PRIOR_ART.md` | **前人智慧**：GitHub 同类项目调研，借鉴了什么/为什么没照搬 | ✅ |
| `tools/` | 提取脚本测试、解析规则测试、工程体检 | ✅ 全部通过 |

---

## 核心功能

1. **自动读取（v3.2）**
   主页右上角「数据源」 → 「添加数据源」→ 选类型（微助教 / 企业微信课程平台 / 自定义网页）→ 填链接 → 保存。
   - **微助教**：粘贴带 `openid` 的微信链接（我的作业 / 天天快答都行，也可以只贴 32 位 openid），直接调学生端接口读取，不依赖网页渲染；
   - **企业微信课程平台**：网页渲染抓取，先 DOM 再接口 JSON；Cookie（含会话 Cookie）快照进 Keychain，重启 App 后自动恢复登录态；
   - 每 12 小时（`BGAppRefreshTask`）自动读取，打开 App 时补一次；读取失败会给可复制的诊断信息，登录过期会发本地通知。
2. **同步对账（v3.3）**
   每次读取都会和平台状态比较：平台上已提交/已评分的作业，App 里自动标记完成（备注写明「平台状态…自动标记完成」）；
   还没交又过了截止的，自动落到「已逾期」分组；同一条作业按「平台 id / 标题 + 截止时间」匹配，不会重复，也不会把你手动完成的改回去。
3. **按 DDL 排序的清单**
   已逾期 / 今天 / 明天 / 本周 / 以后 / **无截止日期** 分组；剩余时间 pill（`逾期 2 天` / `剩 12 小时` / `无截止`），颜色随时效变化。
   顶部有**课程索引**：读取到的课程自动成为可点标签，点一下就只看该课程的作业，再点「全部」恢复。
4. **提醒更灵活**
   - App 提醒支持 2 个月 / 1 个月 / 7 天 / 2 天 … / 10 分钟，还可以**自定义**提前小时数（适合长期作业）；
   - 可选同步到系统「提醒事项」：**每条作业单独开关**，提前时间默认 24 小时、可自定义，并且严格校验「未来 + 截止前」；
   - 设置里可开「只用提醒事项」，关掉 App 自己的多级本地通知。
4. **多级提醒**
   每个作业可选 8 档提醒（2 天 / 1 天 / 12 小时 / 3 小时 / 2 小时 / 1 小时 / 30 分钟 / 10 分钟），到点弹 iOS 横幅。
5. **通知可直接操作**
   `标记完成`（不进 App）、`稍后 1 小时`、`查看`。
6. **来源标注**
   `微助教`（绿）/ `企业微信`（蓝）/ `个人`（灰）三种 chip。
7. **导入与补录**
   - 主页右下角 ＋ 菜单：**手动新建** 或 **粘贴老师消息识别**（微信/QQ 群里的作业消息整段粘贴，自动识别标题/课程/截止）；
   - 微助教链接一键粘贴/自动读取；企业微信课程平台登录一次后自动读取；
   - 导入过的作业都可以在列表里手动修改、补录、标记完成。
8. **个性化**
   设置 → 外观：从相册选一张背景图（只存本机）；小组件需付费开发者账号，见 `docs/WIDGET.md`。
8. **手动添加**
   来源默认「个人」，带课程、截止、提醒档位、备注。
9. **安静**
   免打扰（23:00–07:00）、角标、声音都可关；数据只存本机。

## 提醒规则（`Core/ReminderEngine.swift`）

- 触发时刻 = `截止时间 - 档位`；已经过去的档位自动跳过。
- 落在免打扰时段的提醒顺延到免打扰结束。
- iOS 单 App 最多 64 条待触发通知 → 只保留最近 58 条，下次打开时重排。
- 数据一变（新增/完成/删除/改时间）就整体重排；通知上「标记完成」也会即时重排。

---

## 关于「主动读取」——为什么不是直接登录微信/企业微信

iOS 沙盒不允许 App 读别的 App 的数据，这两个平台也没有公开学生端 API；
企业微信的网页授权链接**只能在企业微信客户端内打开**；微助教学生端的 H5 链接里 `openid` **1~2 小时就过期**。
所以「自动读取」必须落在**平台自己的网页 + 长期会话**上：

| 路线 | 一次配置 | 之后 | 实现 |
|---|---|---|---|
| **A. App 内网页数据源** | 填作业页链接 + App 内登录一次 | 每 12 小时自动读取 | ✅ `Core/WebSource.swift`、`WebCaptureService`、`AutoSync` |
| **B. 电脑采集器（最稳）** | 电脑上 `--login` 扫码/登录一次 | 严格 12 小时抓，App 来拉 | ✅ `bridge/collector.py` + `bridge/serve.py` |
| C. 纯服务器 + 推送 | 部署 + 托管凭据 | 最稳，但成本高 | ⬜ 可选 |
| D. 快捷指令 / 粘贴 | 配一次 / 复制一次 | 手动 | ✅ 兜底 |

调研细节（hustoday、hust-cli、Xposed 模块、课程表类 App 的做法）与平台限制见 **[docs/AUTO_FETCH.md](docs/AUTO_FETCH.md)**。
一句话：hustoday 的核心是「统一认证 + 会话复用」，我们的核心是「登录一次 + 12 小时自动复用」。

---

## 怎么装到 iPhone

**详细图文步骤见 [docs/INSTALL_CN.md](docs/INSTALL_CN.md)**（含「没有 Mac 怎么办」）。

- 没有 Mac：把项目推到 GitHub → Actions 跑 `Build unsigned IPA`（`.github/workflows/ios-unsigned-ipa.yml`）→ 下载未签名 ipa → Windows 用 Sideloadly 用自己的 Apple ID 签名安装（免费账号 7 天续签一次）。
- 有 Mac：`open ios/HomeworkReminder/HomeworkReminder.xcodeproj` → 选自己的 Team → 改 Bundle Identifier → 选真机运行。
- 先看效果：直接双击 `prototype/index.html`，不用装任何东西。

装好后：允许通知 → 打开「后台 App 刷新」→ 主页右上角「数据源」 → 添加并登录一次 → 「读取这一页」→ 之后每 12 小时自动读。

## 怎么测试

- 一条命令跑完本地全部自测：`powershell -ExecutionPolicy Bypass -File tools\run_all_checks.ps1`
- 用你真实的作业页面验证提取：`python tools\test_saved_page.py page.html --platform 微助教`
- 真机检查清单（通知、多级提醒、数据源、后台刷新）：[docs/TESTING.md](docs/TESTING.md)

> 工程用 Xcode 16 的「文件系统同步分组」，新增 Swift 文件不用手动加进工程；也附了 `ios/project.yml`（XcodeGen）。

---

## 文件结构

```
作业提醒/
├── prototype/
│   ├── index.html               # 交互原型（hash 直达 10 个状态）
│   └── screens/                 # 状态截图
├── ios/
│   ├── project.yml
│   └── HomeworkReminder/
│       ├── HomeworkReminder.xcodeproj/
│       ├── Config/Info.plist    # URL scheme、后台刷新、ATS
│       └── HomeworkReminder/
│           ├── App/             # 入口 + 通知编排 + 后台任务注册
│           ├── Models/          # Assignment / TaskSource / ReminderOffset / 文案
│           ├── Core/            # 存储、提醒引擎、通知、解析器、数据源、网页抓取、自动同步
│           ├── Views/           # 主页 / 详情 / 新建 / 导入 / 设置 / 数据源 / 登录读取
│           ├── Resources/       # extractor.js（提取脚本源文件，App 与 PC 共用）
│           └── Assets.xcassets
├── bridge/
│   ├── collector.py             # PC 采集器（Playwright 长会话 + 12h 抓取）
│   ├── serve.py                 # 参考 HTTP 服务（http://IP:8787/duesoon）
│   ├── sources.json             # 采集器要读的作业页地址
│   └── assignments.json         # 采集结果（JSON 协议）
├── docs/  DESIGN.md · ARCHITECTURE.md · AUTO_FETCH.md
└── tools/
    ├── extractor_check.py       # 网页 → 提取 → 解析 端到端测试
    ├── parser_check.mjs         # 15 条作业消息解析自测（+ 供 PC 端复用）
    ├── parse_items.mjs          # 网页文本 → 桥接 JSON
    ├── generate_extractor_swift.py  # 把 extractor.js 生成成 Swift 常量（改 js 后要重跑）
    ├── check_project.py         # 工程结构 / plist / Swift 括号 / API 交叉检查
    └── make_icon.py
```

---

## 已知边界

- 真机编译需要 Mac + Xcode；当前开发环境（Windows）无法编译，源码按 iOS 16 保守 API 编写。已通过 GitHub Actions（macOS 15 + Xcode 16）真实编译。
- iOS 后台刷新由系统调度，**不保证正好 12 小时**；打开 App 会补一次，PC 采集器是严格 12 小时。
- **微助教**：学生端是微信 H5，链接里的 `openid` 1~2 小时过期 → 自动刷新大概率需要重新粘链接；长期免维护走电脑采集器。
- **企业微信课程平台（学在华科大）**：需要统一身份认证登录一次，CAS 会话能维持数天。
- 通用提取对「内容只在 Canvas/图片里」的页面仍无效，此时退回粘贴导入。
- 数据仅存本机 JSON；不保存任何账号密码（只保留 WebKit Cookie）。
