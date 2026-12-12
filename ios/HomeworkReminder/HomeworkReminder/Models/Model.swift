import Foundation

// MARK: - 作业来源

/// 作业来源平台。读取到的作业会带上平台名，手动添加的标记为「个人」。
enum TaskSource: String, Codable, CaseIterable, Identifiable {
    case weizhujiao
    case wecom
    case personal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .weizhujiao: return "微助教"
        case .wecom: return "企业微信"
        case .personal: return "个人"
        }
    }

    var symbolName: String {
        switch self {
        case .weizhujiao: return "graduationcap.fill"
        case .wecom: return "building.2.fill"
        case .personal: return "person.fill"
        }
    }

    /// 从一段作业消息里识别平台。识别不到时视为个人。
    static func detect(in text: String) -> TaskSource {
        let lower = text.lowercased()
        if lower.contains("微助教") || lower.contains("weizhujiao") || lower.contains("wezhujiao") {
            return .weizhujiao
        }
        if lower.contains("企业微信") || lower.contains("企微") || lower.contains("wecom")
            || lower.contains("wxwork") || lower.contains("课程平台") || lower.contains("作业通知") {
            return .wecom
        }
        return .personal
    }
}

// MARK: - 提醒档位

/// 截止前多少分钟提醒。一个作业可以同时选多个档位。
enum ReminderOffset: Int, Codable, CaseIterable, Identifiable {
    case twoDays = 2880
    case oneDay = 1440
    case twelveHours = 720
    case threeHours = 180
    case twoHours = 120
    case oneHour = 60
    case thirtyMinutes = 30
    case tenMinutes = 10

    var id: Int { rawValue }
    var minutes: Int { rawValue }

    /// 「2 天前」
    var displayName: String {
        switch self {
        case .twoDays: return "2 天前"
        case .oneDay: return "1 天前"
        case .twelveHours: return "12 小时前"
        case .threeHours: return "3 小时前"
        case .twoHours: return "2 小时前"
        case .oneHour: return "1 小时前"
        case .thirtyMinutes: return "30 分钟前"
        case .tenMinutes: return "10 分钟前"
        }
    }

    /// 「2 天」「12 小时」
    var plainName: String {
        switch self {
        case .twoDays: return "2 天"
        case .oneDay: return "1 天"
        case .twelveHours: return "12 小时"
        case .threeHours: return "3 小时"
        case .twoHours: return "2 小时"
        case .oneHour: return "1 小时"
        case .thirtyMinutes: return "30 分钟"
        case .tenMinutes: return "10 分钟"
        }
    }

    /// 新建作业时的默认提醒组合：2 天前 + 12 小时前 + 2 小时前。
    static let defaults: [ReminderOffset] = [.twoDays, .twelveHours, .twoHours]
}

// MARK: - 分组

enum DeadlineGroup: Int, CaseIterable, Identifiable {
    case overdue
    case today
    case tomorrow
    case thisWeek
    case later
    case noDeadline

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .overdue: return "已逾期"
        case .today: return "今天"
        case .tomorrow: return "明天"
        case .thisWeek: return "本周"
        case .later: return "以后"
        case .noDeadline: return "无截止日期"
        }
    }
}

enum Urgency {
    case overdue
    case urgent
    case soon
    case relaxed

    static func of(_ deadline: Date, now: Date = Date()) -> Urgency {
        let diff = deadline.timeIntervalSince(now)
        if diff < 0 { return .overdue }
        if diff <= 24 * 3600 { return .urgent }
        if diff <= 3 * 24 * 3600 { return .soon }
        return .relaxed
    }
}

// MARK: - 免打扰

struct QuietHours: Codable, Equatable {
    var enabled: Bool = true
    var startHour: Int = 23
    var endHour: Int = 7
    /// 分钟部分（0–59）。旧数据没有这两个字段时按 0 处理。
    var startMinute: Int? = nil
    var endMinute: Int? = nil

    /// 从 0 点开始的分钟数
    var startMinutes: Int { startHour * 60 + (startMinute ?? 0) }
    var endMinutes: Int { endHour * 60 + (endMinute ?? 0) }

    var startText: String { Self.format(startMinutes) }
    var endText: String { Self.format(endMinutes) }

    /// 落在免打扰时段里的提醒会顺延到免打扰结束。
    func adjusted(_ date: Date, calendar: Calendar = .current) -> Date {
        guard enabled else { return date }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        let inQuiet: Bool
        if startMinutes > endMinutes {
            inQuiet = minuteOfDay >= startMinutes || minuteOfDay < endMinutes
        } else {
            inQuiet = minuteOfDay >= startMinutes && minuteOfDay < endMinutes
        }
        guard inQuiet else { return date }

        var target = calendar.startOfDay(for: date)
        target = calendar.date(byAdding: .minute, value: endMinutes, to: target) ?? date
        if target <= date {
            target = calendar.date(byAdding: .day, value: 1, to: target) ?? date
        }
        return target
    }

    var description: String {
        "\(startText) – \(endText)"
    }

    static func format(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// 把任意 Date 的「时:分」转成从 0 点开始的分钟数（用于设置页的时间选择器）。
    static func minutes(from date: Date, calendar: Calendar = .current) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    static func date(fromMinutes minutes: Int, calendar: Calendar = .current) -> Date {
        let base = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: minutes, to: base) ?? base
    }
}

/// 平台侧的作业状态（每次同步后更新，用于「平台已提交 → App 自动标记完成」）。
enum RemoteStatus: String, Codable {
    case pending
    case returned
    case makeup
    case overdue
    case submitted
    case graded
    case unknown

    var displayName: String {
        switch self {
        case .pending: return "未提交"
        case .returned: return "被打回，需要重交"
        case .makeup: return "补交中"
        case .overdue: return "已超时"
        case .submitted: return "已提交"
        case .graded: return "已评分"
        case .unknown: return "未知"
        }
    }

    /// 平台上已经交过/批改过 → App 里应该算完成
    var isDoneOnPlatform: Bool {
        self == .submitted || self == .graded
    }
}

// MARK: - 作业

struct Assignment: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var title: String
    var course: String
    var source: TaskSource
    /// nil = 平台上没有截止日期（例如「长期作业」），会归到「无截止日期」分组，不排提醒。
    var deadline: Date?
    var notes: String
    var reminders: [ReminderOffset]
    var createdAt: Date
    var completedAt: Date?
    /// 桥接同步时平台侧的作业 id，用于去重与更新。
    var externalID: String?
    /// 最近一次从平台读到的状态（未完成/已超时/已提交/已评分）。
    var remoteStatus: RemoteStatus?

    init(
        id: UUID = UUID(),
        title: String,
        course: String = "",
        source: TaskSource = .personal,
        deadline: Date?,
        notes: String = "",
        reminders: [ReminderOffset] = ReminderOffset.defaults,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        externalID: String? = nil,
        remoteStatus: RemoteStatus? = nil
    ) {
        self.id = id
        self.title = title
        self.course = course
        self.source = source
        self.deadline = deadline
        self.notes = notes
        self.reminders = reminders
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.externalID = externalID
        self.remoteStatus = remoteStatus
    }

    var isCompleted: Bool { completedAt != nil }

    var isOverdue: Bool {
        guard completedAt == nil, let deadline else { return false }
        return deadline < Date()
    }

    /// 导入去重键：来源 + 标题 + 截止时间（精确到分钟）；无截止日期用 -1。
    var dedupeKey: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let minute = deadline.map { Int($0.timeIntervalSince1970 / 60) } ?? -1
        return "\(source.rawValue)|\(trimmed)|\(minute)"
    }

    func deadlineGroup(now: Date = Date(), calendar: Calendar = .current) -> DeadlineGroup {
        guard let deadline else { return .noDeadline }
        if deadline < now { return .overdue }
        if calendar.isDate(deadline, inSameDayAs: now) { return .today }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(deadline, inSameDayAs: tomorrow) {
            return .tomorrow
        }
        if deadline.timeIntervalSince(now) <= 7 * 24 * 3600 { return .thisWeek }
        return .later
    }
}
