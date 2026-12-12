import Foundation

/// 界面与通知里共用的文案格式化。
enum Formatting {

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    /// `23:59`
    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    /// `今天 23:59` / `明天 12:00` / `昨天 23:59` / `12月15日 20:00` / `无截止日期`
    static func deadlineText(_ date: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return "无截止日期" }
        if calendar.isDate(date, inSameDayAs: now) {
            return "今天 \(time(date))"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "明天 \(time(date))"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 \(time(date))"
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        if sameYear {
            return "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日 \(time(date))"
        }
        return "\(calendar.component(.year, from: date))年\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日 \(time(date))"
    }

    /// `还剩 12 小时` / `逾期 2 天` / `无截止日期`
    static func countdown(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "无截止日期" }
        let diff = date.timeIntervalSince(now)
        if diff < 0 {
            return "逾期 \(duration(abs(diff)))"
        }
        return "还剩 \(duration(diff))"
    }

    /// `剩 12 小时` / `逾期 2 天`（列表 pill 用）；无截止日期返回空串
    static func countdownShort(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let diff = date.timeIntervalSince(now)
        if diff < 0 {
            return "逾期 \(duration(abs(diff)))"
        }
        return "剩 \(duration(diff))"
    }

    private static func duration(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        if minutes < 60 {
            return "\(max(minutes, 1)) 分钟"
        }
        let hours = minutes / 60
        if hours < 24 {
            return "\(hours) 小时"
        }
        let days = hours / 24
        if days < 30 {
            return "\(days) 天"
        }
        return "\(days / 30) 个月"
    }

    /// `截止前 2 天、12 小时、2 小时`
    static func reminderSummary(_ offsets: [ReminderOffset]) -> String {
        guard !offsets.isEmpty else { return "未设置提醒" }
        return "截止前 " + offsets.map(\.plainName).joined(separator: "、")
    }

    /// `2 天、12 小时、2 小时`
    static func reminderList(_ offsets: [ReminderOffset]) -> String {
        guard !offsets.isEmpty else { return "未设置" }
        return offsets.map(\.plainName).joined(separator: "、")
    }

    /// `今天 20:31 完成`
    static func completedText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        "\(deadlineText(date, now: now, calendar: calendar)) 完成"
    }

    /// `12月10日 周三`
    static func todayHeader(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let weekday = calendar.component(.weekday, from: date)
        let index = max(0, min(weekdays.count - 1, weekday - 1))
        return "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日 \(weekdays[index])"
    }
}
