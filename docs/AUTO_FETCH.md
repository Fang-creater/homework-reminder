# 主动获取：方案调研与实现

> 目标：新用户不用再「复制 → 粘贴」，而是**登录一次，之后每 12 小时自动读到作业**。
> 这篇文档记录：为什么不能像 hustoday 那样在手机上直接登录、别人怎么做的、我们最终怎么做的。

## 1. 结论先说

iOS 上**没有任何办法**让一个第三方 App 在后台去读微信 / 企业微信 / 微助教 App 里的内容（沙盒隔离，越狱除外），
这两个平台也没有公开的学生端 API。所以「主动获取」只能落在**平台自己的网页**上，有两条现实可行路线：

| 路线 | 谁去登录 | 一次配置 | 之后 | 稳定性 |
|---|---|---|---|---|
| **A. 手机内网页数据源** | App 内 WKWebView 登录，Cookie 保存在 App | 粘贴一次作业页链接 + 登录 | 每 12 小时自动打开该页读取 | 取决于平台网页会话时长 |
| **B. 电脑采集器**（推荐搭配） | 电脑浏览器登录一次（长期会话） | 跑一条命令 | 每 12 小时抓一次，App 来拉 | 最稳，但电脑要开着 |
| C. 纯云服务器 | 服务器保存账号 | 部署 | 定时抓 + 推送 | 最稳，但要服务器和账号密码托管 |
| D. 快捷指令 | 每次点一下 | 配一次 | 手动触发 | 兜底 |
| E. 分享扩展 | 从微信/企微分享 | 点两次 | — | 仍需人工 |

本项目实现了 **A + B + 兜底粘贴/快捷指令**。iOS 侧的后台刷新用 `BGAppRefreshTask`：
系统决定确切时刻（通常一天几次），**不保证正好 12 小时**；所以 App 每次打开也会补一次，
电脑采集器则严格 12 小时一次，两边配合就够用了。

## 2. 调研：别人怎么做的

| 项目 / 平台 | 做法 | 对我们有用的点 |
|---|---|---|
| **hustoday / [hust-cli](https://github.com/BingyanStudio/hust-cli)** | 用华科统一身份认证（HUSTPass CAS）登录，**一次登录访问所有子系统**；也支持用企业微信扫码登录 | 「统一认证 + 会话复用」是校园数据集成的主流；说明真问题不是「读作业」，而是「登录一次」 |
| **华中科技大学课程平台（学生手册）** | 课程平台已迁到企业微信工作台（[PDF](http://gs.hust.edu.cn/system/_content/download.jsp?urltype=news.DownloadAttachUrl&owner=1862336120&wbfileid=14916524)），学生从「企业微信 → 工作台 → 课程平台」进入 | 课程平台本体是网页（H5），只要拿到长期会话就能抓 |
| **企业微信 OAuth2（官方文档/社区）** | 网页授权链接**只能在企业微信客户端内打开**，外部浏览器/第三方 App 打不开（[开发者社区](https://developer.work.weixin.qq.com/community/question/detail?content_id=16676282345629390866)） | 手机上走企业微信 OAuth 走不通；必须在电脑浏览器（扫码登录）或企业微信内 |
| **微助教（teachermate）** | 学生端是**微信 H5**，链接里的 `openid` **1~2 小时失效**（[同类项目](https://git.recolic.cc/root/micro-teaching-assistant-fucker)；[自动签到项目](https://pkg.go.dev/github.com/yun-mu/wzj-sign-in-weixin) 靠 openid 轮询）；PC 端支持**邮箱 + 密码**登录（[帮助文档](https://www1.bwgl.cn/nnlgxy_images/uploads/2021/10/11/990c33532de5157abc9dc7cdb2b45dd6.docx)） | 手机 H5 不能做 12 小时自动刷新 → 微助教更适合 **PC 端登录 + 电脑采集器**；手机侧用「PC 端网页 + 邮箱密码」也有一线可能 |
| **学习通截止提醒（[Xposed 模块](https://github.com/Xposed-Modules-Repo/dev.chaoxingdeadline)）** | Android 用 Xposed hook 学习通进程，直接抓作业/考试截止时间 | iOS 没有这种能力，只能走「官方网页 + 登录态」 |
| **课程表类 App（如 [Dawn-Course](https://gitee.com/YeMiao_cats/Dawn-Course) 的同步模型）** | 教务系统账号登录 / 「课程表口令」导入 / 定时同步，按学校做适配器 | 印证了「单校适配 + 定时同步」的工程模式，也是我们做「自定义数据源 + 适配器」的依据 |
| **聚合签到（[Aggregate_check_in](https://relatedrepos.com/gh/cwywjg/Aggregate_check_in)）** | 逆向 微助教/雨课堂/学习通 的接口，部署在服务器上定时执行 | 说明接口可逆向，但需要账号托管和持续维护；对个人项目成本过高 |

**一句话总结**：hustoday 的核心是「统一的登录与会话」，不是在手机上扒微信；
作业提醒的核心也是「登录一次之后，把网页会话长期复用起来」。

> 你提到的 hustoday「每学期导入一次」：课表一学期基本不变，所以它只需要学期初同步一次；
> **作业是每天都在变的**，所以同样的登录逻辑必须配一个「定时重新读取」（我们取 12 小时），
> 并且每次读到要按「平台 + 标题 + 截止分钟」去重，避免重复条目。这也是本项目和 hustoday 最大的差别。

## 3. 我们实现的方案

### A. 手机内「网页数据源」（App 自带，无需电脑）

```
主页右上角「数据源」 → 添加数据源（微助教 / 企业微信课程平台 / 自定义网页）
        ↓ 填作业列表页 URL
App 内打开 WKWebView（可登录、可扫码、可输入）
        ↓ 用户点到「我的作业」页
点「读取这一页」
        ↓ 注入通用提取脚本（Resources/extractor.js，App 与 PC 共用）
把每张卡片/每行表格的文本交给解析器
        ↓
作业进列表（来源自动标 微助教 / 企业微信）+ 多级提醒
        ↓
之后每 12 小时：BGAppRefreshTask 打开同一 URL、同一份登录态再读一次
```

关键点：

- **通用提取**，不写死某校 DOM：先找「文本里含截止/日期」的叶子节点 → 按父节点结构聚类 →
  收敛到「一张卡片」→ 取卡片文本（多行，交给解析器区分标题/截止/状态）。表格、卡片流都能吃。
  提取脚本已在两种典型结构（微助教卡片列表、课程平台表格）上跑通，见 `tools/extractor_check.py`。
- **登录态**存在 `WKWebsiteDataStore.default()`，用户不用重复登录；失效时数据源会标「需要登录」。
- **解析规则**和粘贴导入完全一致（15 条真实消息样例全通过）。
- **兜底**：如果页面是 SPA 或抓不到，仍可粘贴/快捷指令导入。

### B. 电脑采集器（可选，最稳）

`bridge/collector.py`：Playwright 持久化 profile，电脑上登录一次（企业微信扫码、微助教邮箱密码都行），
之后每 12 小时无头打开作业页、跑同一份 `extractor.js`、交给 `tools/parse_items.mjs` 生成
`bridge/assignments.json`；`bridge/serve.py` 把它暴露成 `http://电脑IP:8787/duesoon`，
App「主页右上角「数据源」 → 电脑采集器」填地址即可（App 也会按 12 小时节奏拉）。

> 企业微信课程平台：手机上第三方 App 打不开企业微信 OAuth 页面，所以它基本只能走 B；
> 微助教：手机 H5 的 openid 2 小时过期，也建议 B（或 A 里用微助教 PC 端的邮箱密码登录）。

## 4. iOS 后台刷新的真实行为

- `BGAppRefreshTask`：注册 `com.example.HomeworkReminder.refresh`，
  `earliestBeginDate = now + 12h`，系统在合适时机叫醒（电量、使用习惯、网络都会影响），
  **不保证 12 小时整**，也可能一天多次；每次执行完会重新排下一次。
- App 回到前台时如果距上次同步超过 12 小时，会补一次（`SyncCoordinator.syncIfDue`）。
- 如果所有数据源都是「需要登录」或系统长期不给后台时间，App 会退回到「打开时同步」，提醒本身不受影响
  （提醒是本地通知，不依赖网络）。
- 小技巧：把 App 从后台划掉会显著降低后台刷新频率；iOS 设置里「后台 App 刷新」要保持开启。

## 5. 隐私与安全

- 网页密码/扫码都在系统 `WKWebView` 里完成，**App 不接触、不保存密码**，只保存 Cookie（WebKit 沙箱内）。
- 电脑采集器的登录态在 `~/.hw-reminder-profile`（Playwright profile），不上传。
- 作业数据、数据源配置都只在本机：`Application Support/HomeworkReminder/*.json`。
- 随时可在「数据源」里删除数据源（Cookie 会随 App 删除一起清掉）。
- 抓取节奏刻意保持在 12 小时，避免对学校服务器造成压力。

## 6. 各平台怎么填

**微助教**
1. 数据源类型选「微助教」，默认地址 `https://www.teachermate.com.cn/user-login`。
2. 在 App 内登录（邮箱 + 密码，或微信扫码）。
3. 点到「我的作业」列表页 → 「读取这一页」→ 地址会自动保存成作业页 URL。

**企业微信课程平台**
1. 在企业微信里打开课程平台 → 作业列表页 → 右上角「···」→ 复制链接（或把工作台应用在浏览器打开后复制地址）。
2. 数据源类型选「企业微信课程平台」，粘贴地址。
3. 如果页面需要企业微信 OAuth，手机端打不开 → 用电脑采集器（`python bridge/collector.py --login`，企业微信扫码登录一次）。

**自定义网页**：任何能显示作业列表的网页都行（教务系统、其他平台）。

## 8. 真实平台适配记录（v3，2026-12）

拿到你给的两个真实入口后，我抓了它们的页面和前端代码，结论如下。

### 8.1 学在华科大课程平台（企业微信课程平台）

- 入口：`https://smartcourse.hust.edu.cn/mooc-smartcourse/mooc-ans/mooc2/work/all-task`
- 未登录会 302 到统一身份认证：`https://pass.hust.edu.cn/cas/login?service=http://smartcourse.hust.edu.cn/fyportal-smartcourse/sso/hust`
  → 所以在 App 的 WebView 里**登录一次**（CAS 会话有效期通常好几天），之后复用 Cookie 即可。
- 作业详情页形态：`.../mooc-ans/mooc2/work/dowork?courseId=...&classId=...&workId=...&answerId=...`
- 页面是前端渲染的，作业数据来自它的 XHR/fetch JSON，**不在首屏 HTML 里**。

### 8.2 微助教学生端

- 学生端 H5：`https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=...`
- 前端资源/接口域名：`https://app.teachermate.com.cn/wechat-pro-ssr`
- 从它的前端代码里能确认学生作业接口：
  - `GET /v1/homework/courses`（我的作业课程列表）
  - `GET /v1/homework/{hId}`（作业详情）
  - 字段名：`homeworkName`、`endTime`、`courseName`、`submitStatus` 等
- **教师端没有作业列表**（你遇到的「登录成教师端」问题就在这里）；必须用学生端链接。
- 学生端链接里的 `openid` **1~2 小时就过期**，所以：
  - App 里用「粘带 openid 的学生端链接」能读到一次；
  - 12 小时自动刷新大概率会失效 → 需要重新粘一次，或者用电脑采集器长期挂着。

### 8.3 为什么之前「有作业却提示没找到」

两个平台都是 SPA（首屏只有「加载中」），而 v2 的抓取是「页面加载完 2.5 秒后抓 DOM」：
懒加载/虚拟列表还没渲染出来 → DOM 里没有作业 → 返回空。这就是你看到的现象。

### 8.4 v3 的修法

1. **页面脚本前注入 `netcapture.js`**：记录 `fetch` / `XMLHttpRequest` 返回的作业 JSON（微助教的 `/v1/homework/courses`、课程平台的任务列表都会被抓到）。
2. **等真正渲染完再抓**：轮询页面（最长约 20 秒），中途自动滚到底部触发懒加载；不再固定等 2.5 秒。
3. **两条提取路径**：先按 DOM 卡片抽；抽不到就用接口 JSON 里 `homeworkName/workName + endTime/deadline + courseName` 这类字段组合成「标题 / 课程 / 截止」，同一套中文解析器。
4. **诊断信息**：读取失败时会弹「没找到作业」，里面写清「页面文字多少字 / 页面卡片几条 / 接口作业几条 / 抓到几个接口 / 页面开头」，并支持一键复制。
   把这些复制给我，或者把页面 HTML 发我，就能精准定位。
5. 顺带支持同源 iframe、时间戳（秒/毫秒）、ISO 时间、`title/workTitle` 等不同字段名。

### 8.5 你现在的正确配置

| 数据源 | 填什么 | 说明 |
|---|---|---|
| 企业微信课程平台 | `https://smartcourse.hust.edu.cn/mooc-smartcourse/mooc-ans/mooc2/work/all-task` | 登录一次 CAS，进「全部作业」页点「读取这一页」 |
| 微助教 | 微信里复制的学生端链接（含 `openid`） | 必须学生端；openid 过期就重新粘；长期建议电脑采集器 |

## 9. 下一步（需要你提供的）

- 如果你把**学校课程平台的作业页链接**和（可选）一份页面 HTML 发我，我可以写专用适配器：
  直接调它的 JSON 接口，比通用 DOM 提取更稳、更快（微助教/课程平台各写一个）。
- 如果愿意托管，我可以把采集器改成「云函数 + 定时任务 + APNs 推送」，那样连电脑都不用开；
  代价是需要一台服务器（或 Cloudflare Worker）并托管账号凭据。
