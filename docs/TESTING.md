# 怎么测试

分四层，从「现在就能跑」到「装到手机上验」。全部命令都在项目根目录 `D:\辅助\作业提醒\` 执行。

---

## 第 0 层：一键自测（30 秒，不需要 Mac / 手机）

```powershell
powershell -ExecutionPolicy Bypass -File tools\run_all_checks.ps1
```

会依次跑 5 项，最后打印 `PASS / FAIL` 汇总：

| 步骤 | 测什么 | 预期 |
|---|---|---|
| 1/5 | 15 条作业消息 → 识别标题/课程/截止/来源 | `样例数: 15 全部识别成功` |
| 2/5 | 两种网页（卡片列表 / 表格）→ 提取 → 解析 | `提取条目 6 条，识别成功 6，失败 0` |
| 3/5 | 网页文本 → 桥接 JSON（ISO8601 带时区） | `解析出 1 项作业` |
| 4/5 | 桥接协议字段/时区/提醒档位 | `桥接协议检查通过 OK` |
| 5/5 | 工程结构、Info.plist、后台任务、Swift 括号、CI 配置 | `检查完成：2xx 项 全部通过 OK` |

---

## 第 1 层：用**你真实的作业页面**测（最值钱，5 分钟）

通用提取器到底能不能认出你学校的页面，这一步说了算。

**拿页面：**
1. 电脑浏览器打开（并登录好）作业列表页；
2. 按 `F12` → Console → 粘贴执行：
   ```js
   copy(document.documentElement.outerHTML)
   ```
3. 打开记事本 → `Ctrl+V` → 另存为 `page.html`（UTF-8）；
4. 跑：
   ```powershell
   python tools\test_saved_page.py page.html --platform 微助教
   ```

**看输出判定：**
- `✓ 全部识别成功` → 这个地址可以直接进 App 当数据源；
- `△ 部分条目没识别出截止时间` → 把缺的那几条文本发我，我补规则；
- `✗ 页面没抓到内容` → 多半是保存到了 JS 空壳（改用上面的 F12 方式）；还不行就把 `page.html` 发我，我写专用适配器。

> 页面里有隐私信息（姓名、学号）的话，可以先把这些字段删掉再发我，只留课程/作业/截止时间就行。

---

## 第 2 层：桥接 / 电脑采集器

```powershell
python tools\bridge_check.py          # 协议自测
python bridge\serve.py                # 另开窗口：起服务，记下打印的 http://IP:8787/duesoon
```
浏览器打开那个地址应看到 JSON（`{"items":[...]}`），把里面的作业改成你自己的再刷新，即可验证「电脑 → 手机」这条线。

采集器（需要 Python + Playwright）：
```powershell
python bridge\collector.py --login     # 打开浏览器登录一次，回车保存地址
python bridge\collector.py             # 抓一次，生成 bridge/assignments.json
```
看 `bridge/assignments.json` 里是否出现你平台上真实的作业。

---

## 第 3 层：装到手机后的真机清单

按顺序做，每项都有明确预期：

| # | 测什么 | 怎么测 | 预期 |
|---|---|---|---|
| 1 | 通知权限 | 首次打开 App 时 | 弹系统授权，点「允许」；设置里可见通知权限 |
| 2 | 测试通知 | 设置 → 提醒 → 「发一条测试通知」 | 3 秒后弹横幅，带「标记完成 / 稍后 1 小时 / 查看」三个按钮 |
| 3 | 多级提醒 | 新建作业：截止时间设为**当前时间 + 15 分钟**，提醒只勾「10 分钟前」 | 约 5 分钟后弹一次；文案是 `「标题」还剩 10 分钟` |
| 4 | 通知动作·完成 | 横幅下拉 → 点「标记完成」，再回 App | 该作业进「已完成」，不再有它的提醒 |
| 5 | 通知动作·稍后 | 再弹一次，点「稍后 1 小时」 | 1 小时后同一条再次弹出（不进 App） |
| 6 | 数据源登录 | 主页右上角「数据源」 → 添加 → 填链接 → 进页面登录 | 能正常登录、页面能点、能翻页 |
| 7 | 读取这一页 | 登录后切到「我的作业」页 → 「读取这一页」 | 弹出识别预览：标题/chip/截止正确 → 「导入 N 项」后列表出现作业，来源标对平台 |
| 8 | 重复读取去重 | 立刻再「读取这一页」一次 | 提示「没有新作业」或条目数不增加 |
| 9 | 手动同步（含桥接） | Safari 地址栏输入 `homeworkreminder://sync` 回车 | 跳到 App 并同步，完成后 toast「已同步 N 项 / 没有新作业」 |
| 10 | 自动读取（前台补拉） | 杀 App → 改系统时间往后 13 小时 → 打开 App | 打开时会自动同步一次（数据源 lastSync 更新） |
| 11 | 后台刷新（可选） | 真机调试时用 Xcode 模拟：暂停后 lldb 执行<br>`e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.example.HomeworkReminder.refresh"]` | 后台任务被唤起，同步完成后数据更新（私有 API，仅 Debug 用） |
| 12 | 数据持久化 | 完全杀掉 App 再打开 | 作业、数据源、设置都还在 |
| 13 | 免打扰 | 新建截止 `明天 06:30` 的作业，勾「30 分钟前」 | 提醒被顺延到 07:00（不是 06:00） |
| 14 | 角标 | 有 3 项待办时回桌面 | App 图标角标 = 3；全部完成后归零 |
| 15 | 逾期分组 | 新建一个「今天 00:01」截止的作业 | 出现在「已逾期」组，pill 变红 |

> 第 10 项改系统时间可能影响其他 App 的提醒，测完记得改回来。

---

## 第 4 层：编译 / 安装阶段怎么验证

| 场景 | 怎么验证 |
|---|---|
| 有 Mac | Xcode 里 `Cmd+B` 编译通过、`Cmd+R` 真机运行；有报错贴给我 |
| 没有 Mac（GitHub Actions 出 ipa） | 点 Run workflow → 等绿勾 → 下载 artifact；失败时把红色日志贴给我 |
| 装好却打不开 | iPhone 设置 → 通用 → VPN 与设备管理 → 信任证书；7 天过期就重装 |

---

## 微助教接口自测（不用装 App）

```powershell
python tools\weizhujiao_api_check.py "https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=…"
```

能打印出「课堂 / 作业 / 截止时间」说明接口和 openid 都正常；报「登录信息失效」就是 openid 过期了，重新从微信复制链接。

---

## 读取失败怎么排查（v3 新增）

数据源读取失败时，App 会弹「没找到作业」，正文就是诊断信息，例如：

```
页面状态：complete
页面文字：1268 字
页面卡片：0 条
接口作业：4 条
抓到的接口：3 个
采用：接口数据
接口地址：
https://app.teachermate.com.cn/wechat-pro-ssr/v1/homework/courses
页面开头：我的作业 加载中…
```

- 点「**复制诊断信息**」发我，弹窗里只显示摘要（页面文字/卡片/接口数），复制出来的是完整版
  （含页面开头、接口地址），我就能判断是「没登录 / 页面没渲染 / 接口没抓到 / 字段名不认识 / 只剩倒计时格式没解析」。
- 也可以把页面 HTML 存下来发我：作业页 → `F12` → Console 执行
  `copy(document.documentElement.outerHTML)` → 存成 `page.html`，再跑
  `python tools\test_saved_page.py page.html --platform 企业微信`。

---

## 哪些东西没法在这台 Windows 上自动测

- **Swift 编译**、真机通知、`BGAppRefreshTask` 实际调度时刻 —— 需要 Mac / 真机；
- 企业微信 OAuth 页面在手机 App 内的行为 —— 需要真机 + 你学校的环境。
其余（解析规则、网页提取、桥接协议、工程结构、CI 配置）都已经覆盖。

---

## 出问题了把什么发我

| 问题 | 需要的信息 |
|---|---|
| 解析不对 | 那条作业的**原文**（或 `page.html`） |
| 网页抓不到 | `python tools\test_saved_page.py page.html` 的完整输出 |
| 编译/打包失败 | GitHub Actions 失败日志，或 Xcode 报错文本 |
| 安装失败 | Sideloadly 的报错截图 |
| 通知不弹 | 设置→通知→作业提醒的截图；是否开了专注模式 |
