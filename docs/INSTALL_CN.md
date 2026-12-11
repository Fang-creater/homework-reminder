# 怎么装、怎么用（Windows 用户版）

> 这个 App **没有上架 App Store**（个人项目），需要「侧载」到自己手机上。
> 文件已经在你电脑的 `D:\辅助\作业提醒\` 里；`作业提醒-v2.zip` 是打包好的完整项目。

---

## 0. 先花 30 秒看效果（不用装任何东西）

双击 `prototype\index.html`，浏览器里就能点：主页 / 详情 / 新建 / 导入 / 设置 / 数据源 / 连接 / 通知弹窗。
这是交互原型，不是真 App，但视觉和交互就是最终样子。

---

## 1. 三条安装路线，选一条

| 你的情况 | 走哪条 | 大概耗时 | 代价 |
|---|---|---|---|
| **没有 Mac**（最常见） | **路线 A：GitHub 云编译出 ipa → Windows 上 Sideloadly 签名安装** | 30~60 分钟 | 免费 Apple ID，**每 7 天要重装一次** |
| 有 Mac（或能借到） | 路线 B：Xcode 直接跑真机 | 10 分钟 | 免费账号 7 天，付费开发者 1 年 |
| 只想看看 | 路线 C：只看原型 / 先放着 | 30 秒 | — |

iPhone 需要 **iOS 16 或更高**。

---

## 2. 路线 A：没有 Mac 也能装（推荐）

> **已经替你做好了**：GitHub 私有仓库已创建并上传（`https://github.com/Fang-creater/homework-reminder`），
> CI 已经真实编译成功，`.ipa` 也下载并校验过：`D:\辅助\作业提醒\dist\HomeworkReminder-unsigned.ipa`。
> 你只需要从「2.3 Windows 上装 Sideloadly」开始做。
>
> 以后改了代码要重新上传：这台电脑连不上 `github.com:443`（`git push` 会超时），
> 用 `powershell -ExecutionPolicy Bypass -File tools\push_via_api.ps1` 走 GitHub API 上传，推完 CI 会自动重新编译。

原理：GitHub 免费提供 macOS 机器，用它把源码编译成 `.ipa`；Windows 上再用 Sideloadly 用你自己的 Apple ID 签名并装进 iPhone。

### 2.1 把代码推到 GitHub

1. 注册/登录 [github.com](https://github.com)，新建一个 **Private** 仓库（比如 `homework-reminder`）。
2. 解压 `作业提醒-v2.zip`，把里面所有内容上传到仓库根目录（网页拖拽上传即可；也可以用 GitHub Desktop）。
   注意要包含隐藏目录 `.github`（里面有编译配置）——用 GitHub Desktop 或命令行 `git` 上传最稳。
3. 确认仓库里能看到 `.github/workflows/ios-unsigned-ipa.yml`。

### 2.2 在 GitHub 上编译

1. 打开仓库 → **Actions** 标签 → 左侧 **Build unsigned IPA** → 右侧 **Run workflow** → 绿色按钮。
2. 等 5~10 分钟（第一次会久一点），出现绿勾。
3. 点进这次运行，页面最下面 **Artifacts** → 下载 `HomeworkReminder-unsigned-ipa`，解压得到 `HomeworkReminder-unsigned.ipa`。

> 如果 Actions 报错，把红色日志贴给我，我改工程配置。

### 2.3 Windows 上装 Sideloadly

1. 下载 [Sideloadly](https://sideloadly.io/)（Windows 版）。
2. 电脑装 **Apple 设备驱动**：装 iTunes（微软商店版）或 Apple Devices 应用，确保电脑能识别 iPhone。
3. 数据线连 iPhone，手机上点「信任」。

### 2.4 签名安装

1. 打开 Sideloadly：把 `HomeworkReminder-unsigned.ipa` 拖进窗口。
2. `Apple ID` 填你的 Apple ID（**免费账号就行**），点 **Start**，输入密码（有双重认证会弹验证码）。
3. Sideloadly 会改一个唯一的 Bundle ID 再签名安装（免费账号不能和别人的重复）。
4. 装完如果打不开，去 iPhone **设置 → 通用 → VPN 与设备管理 → 开发者 App**，选你的 Apple ID → **信任**。

### 2.5 每 7 天的续签

免费 Apple ID 签的 App **7 天后会失效**，重新打开会闪退。到期时：
- 最简单：iPhone 上先删掉 App（数据也会丢），用 Sideloadly 重新装一次；或
- 装 [AltStore](https://altstore.io/)/SideStore，用 AltServer 在电脑（同一 Wi-Fi）上自动续签，不用删 App。

> 介意 7 天续签的话，可以借一台 Mac 用付费开发者账号（99 美元/年，有效期 1 年），或者只把它当「一个学期的工具」。

---

## 3. 路线 B：有 Mac 的话（最快）

```bash
open ios/HomeworkReminder/HomeworkReminder.xcodeproj
```

1. 选中 **HomeworkReminder** target → **Signing & Capabilities** → Team 选你的 Apple ID。
2. **Bundle Identifier** 改成 `com.你的名字.HomeworkReminder`（必须唯一）。
3. 顶部选你的 iPhone → 点运行（▶）。
4. 手机若提示「不受信任的开发者」，去 设置 → 通用 → VPN 与设备管理 → 信任。

---

## 4. 装好后的第一次使用（5 步）

1. **允许通知**：第一次打开会弹「作业提醒想给你发送通知」→ 允许。
2. **打开后台刷新**：设置 → 作业提醒 → **后台 App 刷新** 打开（这是「每 12 小时自动读取」的前提）。
3. **配数据源**：点主页右上角「数据源」按钮。
   - **微助教**：需要拿到带 `openid` 的学生端链接（或只拿 32 位 openid 也行），点数据源页顶部「微助教：复制链接后点这里」。
     怎么拿：微信里打开微助教（**「我的作业」或「天天快答」等任意页面**）→ 右上角 `···` → **复制链接**；
     （实测 `ttkd-wechat-ssr/courseKd?openid=…` 这种天天快答链接也能用，App 会从任意带 openid 的 v18 链接里取 openid。）
     如果只有小程序（小程序没有复制链接），用：`···` → 在浏览器打开 → Safari 地址栏复制 / 分享到「作业提醒」；
     或者电脑微信复制链接发到手机。openid 几小时到一天会过期，过期重新复制一次。
     ⚠️ 别在微信里反复点链接：重新点会让旧 openid 立即失效，复制一次给 App 用即可。
     **手机上实在拿不到链接？** 用「微助教：截图识别」：在微助教里把作业页截图（可多张）→ 数据源页点「选择截图识别」→ 选图 → 确认导入。不需要链接、不需要电脑。
   - **企业微信课程平台**：选这个类型 → 填 `https://smartcourse.hust.edu.cn/mooc-smartcourse/mooc-ans/mooc2/work/all-task` → 保存 → 点进这一行登录一次。
     想要**自动登录**：点这一行的「编辑」→ 填学号、密码（只存本机 Keychain）→ 打开「自动识别验证码并登录」→ 保存。之后过期时 App 会自动填账号密码、识别验证码并提交；识别失败会通知你手动输一次验证码。
   - **其他平台**：任何网页版作业列表都行，登录一次后点「读取这一页」。
4. **之后自动**：数据源页打开「自动同步」，间隔选 6 / 12 / 24 小时（默认 12）。之后到点（或打开 App 时）自动读取：
   - 新作业进列表，自动排 2 天前 / 12 小时前 / 2 小时前 的提醒；
   - 和平台状态对账：平台已提交的自动标完成，未交又过期的自动进「已逾期」。
5. **手动补**：随时可以「立即读取」；偶尔抓不到时，数据源页底部有「备用：粘贴作业消息导入」。

---

## 5. 电脑采集器是什么？（可选，但最稳）

### 它是什么、什么时候用

- 本质：在**电脑上**跑一个小脚本 `bridge/collector.py`，用 Playwright 打开平台网页、复用你在电脑上的登录态，
  每隔 12 小时把作业抓下来写成 `assignments.json`；再起一个很小的本地服务 `bridge/serve.py`，让手机来拉。
- App 只负责：定时来拉这份 JSON → 去重入库 → 排提醒。**提醒本身仍是 iPhone 本地通知**，电脑关机也不影响已同步的提醒。
- 什么时候需要：
  1. 平台页面在**手机里打不开**（企业微信 OAuth 只允许在企业微信内打开；微助教学生端链接里的 `openid` 1~2 小时过期）；
  2. 你想要**严格**每 12 小时刷新（iOS 的后台刷新由系统调度，不保证准点）；
  3. 你想要一次登录长期有效（电脑浏览器的登录态比手机 H5 稳）。
- 什么时候不需要：平台网页在 App 里能正常登录、会话能维持 → 直接用 App 里的「数据源」就够了。

### 怎么用（5 步，电脑装 Python 3.10+）

1. 装依赖（只需一次）：
   ```bat
   pip install playwright
   playwright install chromium
   ```
2. 登录一次（会弹出真实浏览器窗口）：
   ```bat
   python bridge\collector.py --login
   ```
   按提示分别打开微助教 / 课程平台，登录好、点到「作业列表」页面，回车保存当前地址。
3. 开始定时抓取（常驻，默认每 12 小时）：
   ```bat
   python bridge\collector.py --watch
   ```
4. 另开一个窗口，把结果暴露给手机：
   ```bat
   python bridge\serve.py
   ```
   记下打印的地址，例如 `http://192.168.1.23:8787/duesoon`。
5. 手机：主页右上角「数据源」→ 打开「电脑采集器（可选，需要电脑）」→ 填这个地址 → 点「立即读取」。

要求：手机和电脑连同一个 Wi-Fi；Windows 防火墙首次弹窗点「允许」；电脑睡眠时不会更新（已同步的作业和提醒照常）。

> 采集器和 App 用的是**同一份提取脚本**（`Resources/extractor.js`）和**同一套解析规则**，两边结果一致。
> 登录态存在 `~/.hw-reminder-profile`（Playwright 持久化 profile），不会上传。

---

## 6. 常见问题

| 现象 | 原因 / 解决 |
|---|---|
| 点开 App 闪退 | 7 天签名到期，重新用 Sideloadly 装；或先删 App 再装 |
| 通知不弹出 | 检查 设置 → 通知 → 作业提醒 → 允许通知；关掉「专注模式」；设置 → 作业提醒 → 后台 App 刷新 |
| 「读取这一页」说没找到作业 | 没登录 / 页面还没加载完 / 不在作业列表页；确认页面里能看到作业再点 |
| 数据源显示「需要重新登录」 | 平台登录态过期，点进去重新登录一次即可 |
| 企业微信课程平台页面在 App 里打不开 | 企业微信 OAuth 只允许在企业微信内打开 → 用电脑采集器 |
| 自动读取时间不准 | iOS 后台刷新由系统调度，不保证整点；打开 App 会补一次 |
| 换手机 / 重装 | 数据只存本机，换机不会同步（设计如此） |

---

## 7. 这个 App 会拿我的账号做什么？

- 登录完全发生在系统自带的 WebView 里，**App 不接触也不保存你的密码**，只保留登录 Cookie（存在 App 沙箱里）。
- 作业和设置只存本机 JSON，没有服务器、没有账号体系。
- 电脑采集器的登录态存在 `~/.hw-reminder-profile`，不上传。
- 抓取间隔默认 12 小时，不会频繁请求学校服务器。
