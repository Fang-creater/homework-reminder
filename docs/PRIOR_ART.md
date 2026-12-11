# 前人智慧：GitHub 上的同类实现调研（2026-12）

结论先说：**没有找到「iOS 上免登录读取微助教 / 学在华科大课程平台」的开源实现**。
公开项目几乎都是「服务端/桌面脚本 + openid 或 CAS 登录」，这反过来印证了本项目的路线：
**能拿到的凭证只有 openid 和 CAS Cookie，App 侧要做的是把登录/凭证维护做到最少打扰。**

下面按「能借鉴什么 / 为什么没照搬」整理。

## 1. 微助教

| 项目 | 做了什么 | 我们借鉴了什么 |
|---|---|---|
| [windy664/Ru41](https://github.com/windy664/Ru41)（2026-10，`docs/teachermate-recon.md`） | 把微助教协议摸清了：`Openid` 请求头、`/wechat-api/v1/homework/courses` + `/v1/homework?courseId=`、状态机、openid 失效特征 | **状态机补全**：`1 未完成 / 2 被打回 / 3 已超时 / 4-5 已提交 / 6,8 已评分 / 7 补交中`；**GET 重试 3 次**（他们实测会偶发连接重置）；登录失效告警**每日去重**（我们改成 12 小时一次） |
| [ManiaciaChao/yatm](https://github.com/ManiaciaChao/yatm)（149★，2025） | 微助教协议最全的 TS 实现 | 只是印证「协议纯 HTTP、稳定」；签到/答题我们不碰（只提醒，不代做） |
| [recolic/micro-teaching-assistant-fucker](https://github.com/recolic/micro-teaching-assistant-fucker) | 老项目，说明 openid 约 1~2 小时失效 | 我们在 UI/文档里明确提示「过期重新复制链接」 |

**关键情报**：在微信里再点任何微助教链接会**让旧 openid 立即失效**（重新 OAuth）。
所以正确用法是「复制一次链接给 App，之后别在微信里反复点」——这条已经写进 App 的提示文案。

> 微助教**没有账号密码登录路径**（官方只有微信服务号 OAuth），所以「App 里直接拉微信登录」在 iOS 上无解；
> 我们用「粘贴链接 + 直连接口」把步骤压到两次点击。

## 2. 学在华科大课程平台 / HUST 统一身份认证

| 项目 | 做了什么 | 我们借鉴了什么 |
|---|---|---|
| [xcdoge/hust-smartcourse-cli](https://github.com/xcdoge/hust-smartcourse-cli)（2026-12，活跃） | 纯 HTTP 的课程平台 CLI：CAS 登录（企业微信扫码 / 账号密码 + 验证码识别）、保存 `cookies.json`、**会话失效自动重登一次**、可导入浏览器 cookie | 验证了「保存凭据 + 过期自动重登」这条路可行；我们实现了同样的**Cookie 持久化 + 自动重登一次 + 失败告警**，并保留电脑采集器作为兜底 |
| [ManiaciaChao/node-hustpass](https://github.com/ManiaciaChao/node-hustpass)、[xuxinhang/HUST-CAS-login-emulator](https://github.com/xuxinhang/HUST-CAS-login-emulator)（14★） | HUSTPass CAS **纯 HTTP 登录**：解析 `lt`/表单 action → 拉 `/cas/code` 验证码 → 自研 OCR → POST 表单，其中 `rsa` 字段是自定义的 `desEEE(username+password+lt)` 加密 | **没有照搬**：密码加密是自定义算法，且新版页面还加了 `ua`/`visitorId`/`phoneCode` 等隐藏字段，纯 HTTP 实现容易随改版失效。我们让**页面自己的 JS 完成加密与提交**（WebView 自动填 + Vision 识别验证码后点登录），反而更稳 |
| [Ozqi/HUST-Course-Helper](https://github.com/Ozqi/HUST-Course-Helper)、[R-JeffreyKing/HUSTmooc-smartcourse-Autoplay](https://github.com/R-JeffreyKing/HUSTmooc-smartcourse-Autoplay) | 课程平台视频任务点自动化（Tampermonkey） | 与作业提醒无关；说明平台接口是活的，但他们的脚本依赖页面 DOM，我们走接口/通用提取更通用 |

> 该平台作业接口没有公开文档，各项目都靠登录后的 Cookie 访问；所以我们采用「Cookie 可持久化 + 能重新登录」而不是硬编码接口。

## 3. 签到类项目（同一个 openid，不同的用途）

| 项目 | 做了什么 | 我们借鉴了什么 |
|---|---|---|
| [zn-cn/wzj-sign-in-weixin](https://github.com/zn-cn/wzj-sign-in-weixin)、[suiqiansui/-](https://github.com/suiqiansui/-)、[cwywjg/Aggregate_check_in](https://github.com/cwywjg/Aggregate_check_in)、[ManiaciaChao/yatm](https://github.com/ManiaciaChao/yatm) | 「输入一次 openid 或含 openid 的链接，两小时内自动签到」——从微助教 H5 页面源码里找 `course-id`/`sign-id`，拼签到页 URL，带 `Openid` 头轮询 `active_signs`，再 POST 签到 | **同一套方法论**：从微助教页面链接里提取 openid → 直连 `wechat-api`。我们用它读作业（`/v1/homework/courses` + `/v1/homework?courseId=`），并用「服务号 H5 任意页面链接」都能取到 openid；另外把「链接/裸 openid 通过快捷指令直接丢给 App」也打通了 |
| 关于「天天快答」 | 它是**微助教课堂内的快速问答功能**（教师端发起），不是一个独立 App/接口；学生点在微信里打开的仍是微助教 H5 页面，URL 上同样带 `openid` | 所以「从天天快答页面网址分析」和我们「从微助教任意页面链接分析」是同一件事；不需要单独适配天天快答 |

> **2026-12 实测补充（重要）**：
> - 教师端 `www.teachermate.com.cn/ttkd-pc-ssr/…` 是天天快答的**教师端 SPA**（GameSet/Grade/List 路由，未登录访问 404，无公开接口）；
> - **学生端天天快答是 H5**：`https://v18.teachermate.cn/ttkd-wechat-ssr/courseKd?openid=<32位>`，
>   链接里同样带 `openid`，**手机上可以「··· → 复制链接」**；
> - 实测用该链接里的 openid 调作业接口成功（读到 3 门课的 4 条待办）→ 所以「从天天快答链接拿 openid」是**可行**的，
>   它和「我的作业」页面一样，只是学生的一个 H5 入口。本项目 v3.9 起接受任意带 openid 的 v18 链接。

> 我们不实现自动签到/自动答题：本项目只做作业提醒，代签/代答既超出需求也有风险。
> 需要的是「读取作业」这一半，和签到项目共用的就是 openid + `wechat-api` 这套。

## 4. 作业提醒类产品（产品思路参考）

| 项目 | 特点 | 我们的取舍 |
|---|---|---|
| [zju-ddl-killer](https://github.com/Evelina-IS/zju-ddl-killer) | 把作业一键导入 iOS「提醒事项」 | 不采用：会依赖用户手动导入；我们直接做原生提醒。可作为「导出到系统提醒事项」的未来选项 |
| [buct-homework-assistant](https://github.com/hg1048596-pixel/buct-homework-assistant) | 抓未提交作业 + DDL，四渠道提醒 | 提醒渠道我们只做本地通知（隐私最好）；未来可加邮件/推送 |
| [CofbroTeam/Doraemon](https://github.com/CofbroTeam/Doraemon)（997★）、[StudyNext](https://github.com/xiaomai1011/StudyNext) | 学习通作业提醒 + push | 印证「作业提醒」是真实需求；我们的差异化是 iOS 原生弹窗 + 多平台来源标注 |
| [DDL-APP](https://github.com/niex26/DDL-APP) | 多平台（微信/企业微信/钉钉）任务聚合 | 与我们定位最接近，但它是 Web/服务端形态；iOS 上仍要解决「读取」问题 |

## 4. 借鉴后的具体改动（v3.5）

1. **微助教状态机补全**：状态 2（被打回）和 7（补交中）也进待办并标注；6/8 视为已评分 → 自动完成。
2. **微助教请求重试**：网络超时/连接重置时自动重试 3 次（0.4s / 1.2s）。
3. **登录失效通知去重**：同一个数据源 12 小时内只提醒一次，不会每次后台同步都弹。
4. 文档/AI 提示里加入「别在微信里反复点链接，会让旧 openid 失效」的提醒。

## 5. 没找到的

- iOS 上「免登录读微助教 / 课程平台」：没有。第三方只能靠 openid / CAS Cookie。
- 微助教账号密码登录：官方不存在。
- 课程平台作业接口文档：没有公开；只能登录后访问。
- 验证码识别：开源实现多是自训模型/tesseract；我们用系统 Vision，属于「尽力而为」，失败回退手输。
