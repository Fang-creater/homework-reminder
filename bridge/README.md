# PC 桥接（可选）

让电脑替你去「读」平台，再把作业清单推给 iPhone。

## 两种用法

| 你想要 | 用这个 |
|---|---|
| 只把作业清单喂给手机（自己写脚本） | `bridge/serve.py` |
| 全自动：电脑登录一次，每 12 小时抓一次 | `bridge/collector.py` + `serve.py` |

## A. 采集器（推荐，配合「每 12 小时」）

```bash
pip install playwright
playwright install chromium

# 第一次：开有头浏览器，登录两个平台，回车保存「作业列表页」地址
python bridge/collector.py --login

# 抓一次：无头打开两个页面 → 提取 → 解析 → bridge/assignments.json
python bridge/collector.py

# 常驻：每 12 小时抓一次
python bridge/collector.py --watch --interval 12
```

再开一个终端把结果暴露给手机：

```bash
python bridge/serve.py          # http://<电脑IP>:8787/duesoon
```

手机：**作业提醒 → 设置 → 数据源 → 电脑采集器**，填地址，打开开关。App 会按 12 小时节奏拉一次。

采集器和 App 用的是**同一份提取脚本** `ios/HomeworkReminder/HomeworkReminder/Resources/extractor.js`
和**同一套解析规则**（`tools/parser_check.mjs` → `tools/parse_items.mjs`），所以两边识别结果一致。

登录态存在 `~/.hw-reminder-profile`（Playwright 持久化 profile），过期就再跑一次 `--login`。

## B. 只跑参考服务

```bash
python bridge/serve.py            # 默认 0.0.0.0:8787
```

启动后会打印形如：

```
作业提醒桥接服务已启动： http://192.168.1.23:8787/duesoon
```

在 iPhone 上：**作业提醒 → 设置 → 数据源 → 电脑采集器** 打开开关，填这个地址，点「立即同步」。

要求：

- iPhone 和电脑连同一个 Wi-Fi；
- Windows 首次运行时允许防火墙放行 Python；
- 手机浏览器能打开 `http://<IP>:8787/health` 即说明通。

## 数据从哪来

`bridge/assignments.json` 是唯一的数据源，格式见 `docs/ARCHITECTURE.md` 的「桥接 JSON 协议」。

- 手动：直接编辑这个文件，App 点「立即同步」就能看到。
- 自动：`collector.py` 覆盖它；也可以自己写脚本定时覆盖。
- 也可以放任何能返回同样 JSON 的 HTTP 服务；App 只认这个格式。

`serve.py` 只是参考实现，方便你把手写的 `assignments.json` 通过 HTTP 给手机。

