# 小组件（WidgetKit）方案与当前限制

## 想要的形态

- 主屏小组件，可选 **小 / 中 / 大** 三种尺寸；
- 尺寸不同显示内容不同：
  - 小：最近 1 条作业 + 剩余时间；
  - 中：最近 2~3 条 + 课程名；
  - 大：按「今天 / 明天 / 已逾期」分组，最多 6 条；
- 点击小组件里的某条 → 深链 `homeworkreminder://detail/<id>` 直接打开那条作业；
- 自带小组件的 App 图标样式（类似扇贝单词 / 酷狗音乐）。

## 技术前提

iOS 小组件必须是一个独立的 **Widget Extension** target，并且和主 App 通过 **App Group** 共享数据
（`UserDefaults(suiteName: "group.xxx")` 或共享容器里的文件）。WidgetKit 的时间线刷新由系统调度。

## 当前为什么没做

这个 App 目前用**免费 Apple ID + Sideloadly** 签名安装：

- 免费开发者账号**不支持 App Groups 能力**，也无法给 Widget Extension 申请独立的 Provisioning Profile；
- 没有 App Group，小组件读不到主 App 的作业数据（只能用写死的占位内容）；
- 强行加 target 会导致 Sideloadly 签名/安装失败，反而让主 App 装不上。

## 可选路线

1. **升级 Apple Developer Program（付费账号，约 ¥688/年）**
   之后我可以一次性加好：Widget Extension target、App Group、TimelineProvider、深链、CI 构建；
   这条路能真正做到你要的小/中/大尺寸和点击跳转。
2. **Xcode 本地免费调试**：同样受免费账号的 App Groups 限制，Widget 仍拿不到数据，只能看静态样式。
3. **折中（不推荐但可做）**：在 App 设置里加一个「小组件样式预览」卡片，用截图展示小/中/大效果，
   但不能真的放到桌面。

## 付费后的实现清单（已经想好）

```
HomeworkReminderWidget/
├── HomeworkReminderWidget.swift        # @main WidgetBundle + 3 个 Widget 配置
├── TimelineProvider.swift              # 读取 App Group 的 snapshot，15 分钟刷新
├── Views/SmallWidgetView.swift
├── Views/MediumWidgetView.swift
└── Views/LargeWidgetView.swift
共享层：App Group `group.com.example.HomeworkReminder`
  · 写入：AssignmentStore 每次变化 → 写 snapshot.json（最近 8 条 + 课程索引 + 角标数）
  · 读取：Widget 解码 snapshot.json；点击深链解析 → 打开对应作业
```

需要你先确认是否有付费开发者账号；没有的话，小组件这块只能先搁置。
