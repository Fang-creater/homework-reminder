# 电脑采集器（可选，但最稳）

让电脑替你去读作业，再把清单推给 iPhone。没有服务器、没有账号体系，只在本机局域网里跑。

## 什么时候用

| 场景 | 方案 |
|---|---|
| 手机能拿到微助教链接、只是想省事 | 直接 App 里加数据源，不必用电脑 |
| 微助教是微信小程序、手机上拿不到链接 | 电脑采集器（电脑微信里打开微助教复制链接给它） |
| 课程平台登录态老掉、想在电脑上长期挂着 | 电脑采集器 + `--watch` |

## 安装

```bash
pip install playwright
playwright install chromium
```

## 用法

```bash
# 1) 首次：打开有头浏览器，登录平台 / 贴微助教链接，回车保存「作业列表页」地址
python bridge/collector.py --login

# 2) 手动抓一次：无头打开页面 → 提取 → 解析 → 写 bridge/assignments.json
python bridge/collector.py

# 3) 常驻：每 12 小时抓一次
python bridge/collector.py --watch --interval 12

# 4) 另一个终端：把清单暴露给手机
python bridge/serve.py            # http://<电脑IP>:8787/duesoon
```

然后在手机 App：**数据源 → 电脑采集器**，填 `http://<电脑IP>:8787/duesoon`，打开开关，点「立即读取」。
App 会按设置的间隔（默认 12 小时）拉取；电脑和手机要在**同一个 Wi-Fi**，Windows 首次运行要允许 Python 通过防火墙。

## 数据从哪来

`bridge/assignments.json` 是唯一数据源，格式见 `docs/ARCHITECTURE.md` 的「桥接 JSON」一节。
- 手动：直接编辑这个文件，App 点「立即读取」就能看到；
- 自动：`collector.py` 覆盖它；你也可以自己写脚本定时覆盖；
- 也可以放任何返回同样 JSON 的 HTTP 服务，App 只认这个格式。

`serve.py` 只是参考实现，方便你把手写的 `assignments.json` 通过 HTTP 给手机。

## 注意

- 微助教：链接里的 `openid` 会过期（几小时到一天），过期后重新在电脑微信里复制一次链接、再跑 `collector.py --login` 更新；**别在微信里反复点链接**，重新点会让旧 openid 立即失效。
- 课程平台：登录态存在 `~/.hw-reminder-profile`（Playwright 持久化 profile），过期就跑一次 `--login`。
- 采集器和 App 用的是**同一份提取脚本** `ios/HomeworkReminder/HomeworkReminder/Resources/extractor.js` 和**同一套解析规则**，两边识别结果一致。
- 采集器只是「把平台上的作业搬出来」，不代交、不签到。
