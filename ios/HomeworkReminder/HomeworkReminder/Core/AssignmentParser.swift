import Foundation

/// 从一条作业消息里识别出来的一项作业（尚未入库）。
struct ParsedAssignment: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var course: String
    var source: TaskSource
    var deadline: Date
    var notes: String
    var rawText: String

    func makeAssignment(reminders: [ReminderOffset]) -> Assignment {
        Assignment(
            title: title,
            course: course,
            source: source,
            deadline: deadline,
            notes: notes,
            reminders: reminders
        )
    }
}

/// 作业消息解析器。
///
/// 支持从微助教、企业微信（以及任意复制来的文字）里识别：
/// 标题、课程、来源平台、截止时间、原文备注。
///
/// 截止时间支持：`2026-12-12 23:59`、`12月12日 23:59`、`12/12 23:59`、
/// `明天 23:59`、`今晚 9 点`、`周五 18:00`、`3 天后`、`还剩 2 天`，缺省时间为 23:59，
/// `00:00` / `24:00` 按平台习惯视为当天 23:59。
enum AssignmentParser {

    // MARK: - 对外

    static func parse(
        _ text: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        defaultSource: TaskSource? = nil
    ) -> [ParsedAssignment] {
        let normalized = normalize(text)
        let trimmed = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        let globalSource = defaultSource ?? TaskSource.detect(in: trimmed)
        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let datedLines = lines.filter { deadline(in: $0, now: now, calendar: calendar) != nil }

        // 多行里出现多个带日期的条目 → 当作清单，一行一项。
        if datedLines.count >= 2 && lines.count >= 2 {
            let results = datedLines.compactMap {
                makeParsed(from: $0, now: now, calendar: calendar, fallbackSource: globalSource)
            }
            return dedupe(results)
        }

        if let parsed = makeParsed(from: trimmed, now: now, calendar: calendar, fallbackSource: globalSource) {
            return [parsed]
        }
        return []
    }

    static func source(in text: String) -> TaskSource {
        TaskSource.detect(in: text)
    }

    /// 只取标题和课程（用于「平台已提交」的行：不需要截止时间也能匹配本地作业）。
    static func identity(from text: String) -> (title: String, course: String) {
        let course = extractCourse(from: text)
        var title = extractTitle(from: text)
        if !course.isEmpty {
            title = title.replacingOccurrences(of: "《\(course)》", with: course)
        }
        return (title, course)
    }

    /// 平台上的行没有截止日期时：补一个占位截止时间交给解析器拆标题/课程，再丢弃日期。
    /// 例如「第四章课后作业 未提交 《计算机通信与网络》」→ title=第四章课后作业, course=计算机通信与网络。
    static func identityWithoutDeadline(from text: String) -> (title: String, course: String)? {
        let probe = text + "\n截止时间：2099-12-31 23:59"
        guard let first = parse(probe).first else { return nil }
        let title = first.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title != "未命名作业", (2...40).contains(title.count) else { return nil }
        return (title, first.course)
    }

    /// 这行文本看起来像作业吗？（用于平台上没有截止日期的条目兜底）
    static func looksLikeHomework(_ text: String) -> Bool {
        let keywords = ["作业", "实验", "报告", "习题", "练习", "测验", "任务", "论文", "训练"]
        guard text.count >= 4, text.count <= 300 else { return false }
        guard keywords.contains(where: { text.contains($0) }) else { return false }
        guard !isStatusOnly(text) else { return false }
        return identityWithoutDeadline(from: text) != nil
    }

    // MARK: - 组装单项

    private static func makeParsed(
        from text: String,
        now: Date,
        calendar: Calendar,
        fallbackSource: TaskSource
    ) -> ParsedAssignment? {
        guard let due = deadline(in: text, now: now, calendar: calendar) else { return nil }
        let detected = TaskSource.detect(in: text)
        let source: TaskSource = detected == .personal ? fallbackSource : detected
        let course = extractCourse(from: text)
        var title = extractTitle(from: text)
        if !course.isEmpty {
            title = title.replacingOccurrences(of: "《\(course)》", with: course)
        }
        return ParsedAssignment(
            title: title,
            course: course,
            source: source,
            deadline: due,
            notes: truncate(text, to: 600),
            rawText: text
        )
    }

    private static func dedupe(_ items: [ParsedAssignment]) -> [ParsedAssignment] {
        var seen = Set<String>()
        var result: [ParsedAssignment] = []
        for item in items {
            let key = "\(item.title)|\(Int(item.deadline.timeIntervalSince1970 / 60))"
            if seen.insert(key).inserted {
                result.append(item)
            }
        }
        return result
    }

    // MARK: - 截止时间

    static func deadline(in text: String, now: Date, calendar: Calendar) -> Date? {
        let markers = [
            "截止时间", "截止日期", "提交截止", "提交时间", "结束时间", "截止", "截至",
            "ddl", "deadline", "到期", "due", "请于", "请在"
        ]

        for marker in markers {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let range = text.range(of: marker, options: [.caseInsensitive], range: searchStart..<text.endIndex) {
                let tail = String(text[range.upperBound...].prefix(48))
                if let date = parseDate(from: tail, now: now, calendar: calendar) {
                    return date
                }
                searchStart = range.upperBound
            }
        }

        // 没有标记词时，先看整段文字里的相对时间，再取最靠后的日期（截止日通常写在后面）。
        if let date = parseDate(from: text, now: now, calendar: calendar) {
            return date
        }
        if let date = lastDate(in: text, now: now, calendar: calendar) {
            return date
        }
        return nil
    }

    static func parseDate(from text: String, now: Date, calendar: Calendar) -> Date? {
        // 1. 2026-12-12 / 2026/12/12 / 2026年12月12日 23:59
        if let groups = match(#"(\d{4})\s*[-/.年]\s*(\d{1,2})\s*[-/.月]\s*(\d{1,2})\s*日?(?:\s*(\d{1,2})\s*[:：]\s*(\d{2}))?"#, in: text),
           let year = Int(groups[1]), let month = Int(groups[2]), let day = Int(groups[3]) {
            let time = clock(from: groups, hourIndex: 4, minuteIndex: 5)
            return makeDate(year: year, month: month, day: day, hour: time.hour, minute: time.minute, now: now, calendar: calendar, rollYear: false)
        }

        // 2. 今天 / 明天 / 后天 23:59（也支持「今晚 9 点」）
        if let groups = match(#"(今天|明天|后天|大后天|今晚|明晚|今早|明早)[^\d]{0,6}(\d{1,2})\s*[:：]\s*(\d{2})"#, in: text),
           let hour = Int(groups[2]), let minute = Int(groups[3]) {
            var adjustedHour = hour
            if (groups[1] == "今晚" || groups[1] == "明晚") && hour < 12 { adjustedHour += 12 }
            return dayOffset(groups[1], hour: adjustedHour, minute: minute, now: now, calendar: calendar)
        }
        if let groups = match(#"(今天|明天|后天|大后天|今晚|明晚)[^\d]{0,4}(\d{1,2})\s*点(?:(\d{1,2})\s*分)?"#, in: text),
           let hour = Int(groups[2]) {
            var adjustedHour = hour
            if (groups[1] == "今晚" || groups[1] == "明晚") && hour < 12 { adjustedHour += 12 }
            let minute = Int(groups[3]) ?? 0
            return dayOffset(groups[1], hour: adjustedHour, minute: minute, now: now, calendar: calendar)
        }

        // 3. 12月12日 23:59
        if let groups = match(#"(\d{1,2})\s*月\s*(\d{1,2})\s*日?(?:\s*(\d{1,2})\s*[:：]\s*(\d{2}))?"#, in: text),
           let month = Int(groups[1]), let day = Int(groups[2]) {
            let time = clock(from: groups, hourIndex: 3, minuteIndex: 4)
            let year = calendar.component(.year, from: now)
            return makeDate(year: year, month: month, day: day, hour: time.hour, minute: time.minute, now: now, calendar: calendar, rollYear: true)
        }

        // 4. 周五 18:00
        if let groups = match(#"(?:周|星期|礼拜)([一二三四五六日天])\s*[^\d]{0,4}(\d{1,2})\s*[:：]\s*(\d{2})"#, in: text),
           let hour = Int(groups[2]), let minute = Int(groups[3]) {
            return nextWeekday(groups[1], hour: hour, minute: minute, now: now, calendar: calendar)
        }

        // 5. 3 天后
        if let groups = match(#"(\d{1,2})\s*天(?:后|以后|之后)"#, in: text), let days = Int(groups[1]) {
            return daysLater(days, now: now, calendar: calendar)
        }

        // 5b. 倒计时（课程平台常见）：剩余 682 小时 31 分钟 / 还剩 3 天 2 小时 / 剩余 45 分钟
        if let g = match(#"(?:剩余|还剩|还有|尚有|剩余时间|倒计时)\s*(\d{1,3})\s*天(?:\s*(\d{1,2})\s*小时)?(?:\s*(\d{1,2})\s*分(?:钟)?)?"#, in: text) {
            return countdownDate(days: Int(g[1]) ?? 0, hours: Int(g[2]) ?? 0, minutes: Int(g[3]) ?? 0, now: now)
        }
        if let g = match(#"(?:剩余|还剩|还有|尚有|剩余时间|倒计时)\s*(\d{1,3})\s*小时(?:\s*(\d{1,2})\s*分(?:钟)?)?"#, in: text) {
            return countdownDate(days: 0, hours: Int(g[1]) ?? 0, minutes: Int(g[2]) ?? 0, now: now)
        }
        if let g = match(#"(?:剩余|还剩|还有|尚有|剩余时间|倒计时)\s*(\d{1,3})\s*分(?:钟)?"#, in: text) {
            return countdownDate(days: 0, hours: 0, minutes: Int(g[1]) ?? 0, now: now)
        }

        // 6. 12/12 23:59
        if let groups = match(#"(\d{1,2})\s*[-/]\s*(\d{1,2})(?!\d)(?:\s*日)?(?:\s*(\d{1,2})\s*[:：]\s*(\d{2}))?"#, in: text),
           let month = Int(groups[1]), let day = Int(groups[2]) {
            let time = clock(from: groups, hourIndex: 3, minuteIndex: 4)
            let year = calendar.component(.year, from: now)
            return makeDate(year: year, month: month, day: day, hour: time.hour, minute: time.minute, now: now, calendar: calendar, rollYear: true)
        }

        // 7. 只有「今天 / 明天 / 后天」，用 23:59
        if let groups = match(#"(今天|明天|后天|大后天|今晚|明晚)"#, in: text), groups.count > 1 {
            return dayOffset(groups[1], hour: 23, minute: 59, now: now, calendar: calendar)
        }

        return nil
    }

    private static func lastDate(in text: String, now: Date, calendar: Calendar) -> Date? {
        let pattern = #"(?:\d{4}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}|\d{1,2}\s*月\s*\d{1,2}\s*日?|\d{1,2}\s*[-/]\s*\d{1,2}|\d{1,2}\s*天(?:后|以后|之后))(?:[^\d]{0,4}\d{1,2}\s*[:：]\s*\d{2})?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        let limit = now.addingTimeInterval(400 * 24 * 3600)
        var best: Date?
        for result in matches {
            let piece = nsText.substring(with: result.range)
            guard let date = parseDate(from: piece, now: now, calendar: calendar),
                  date <= limit,
                  date > (best ?? .distantPast) else { continue }
            best = date
        }
        return best
    }

    // MARK: - 标题 / 课程

    private static func extractTitle(from text: String) -> String {
        // 1. 带标签的标题：作业标题：xxx / 作业：xxx
        if let groups = match(#"(?:^|\n)\s*(?:作业名称|作业标题|作业题目|标题|任务名称|任务标题|任务|作业)\s*[:：]\s*([^\n]{1,60})"#, in: text) {
            return cleanTitle(groups[1])
        }

        // 2. 「还有 2 天截止：物理实验报告」→ 冒号后面才是标题（排除时间里的冒号）
        if let colonRange = firstColon(in: text), colonRange.lowerBound > text.startIndex {
            let pre = String(text[text.startIndex..<colonRange.lowerBound])
                .components(separatedBy: .newlines).last?
                .trimmingCharacters(in: .whitespaces) ?? ""
            let post = String(text[colonRange.upperBound...])
                .components(separatedBy: .newlines).first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            let endsWithDigit = pre.last.map { $0.isNumber } ?? false
            let startsWithDigit = post.first.map { $0.isNumber } ?? false
            let postIsCountdown = matchesAny(post, ["剩余", "还剩", "还有", "尚有", "倒计时"])
            let mentionsDeadline = matchesAny(pre, ["截止", "还剩", "还有", "剩余", "提交", "ddl", "时间", "提醒", "通知", "作业"])
            if pre.count <= 14, !endsWithDigit, post.count >= 2, !startsWithDigit, !postIsCountdown,
               mentionsDeadline, !isDateOnly(post) {
                return cleanTitle(post)
            }
        }

        // 3. 从正文里挑一行最像作业名的
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let candidates = lines.filter { line in
            line.count >= 2
                && !isDateOnly(line)
                && !isPlatformOnly(line)
                && !isStatusOnly(line)
                && !matchesAny(line, ["课程群", "群聊"])
        }
        let preferred = candidates.first(where: {
            matchesAny($0, ["作业", "任务", "习题", "报告", "实验", "练习", "论文", "期末", "自测", "测验", "课后题"])
        }) ?? candidates.first(where: {
            matchesAny($0, ["提交", "请"])
        }) ?? candidates.first ?? ""
        return cleanTitle(preferred)
    }

    private static func cleanTitle(_ raw: String) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // 列表序号：1. / 1、/ （1）
        title = removingMatches(#"^(?:\d{1,2}[.、)）]|（\d{1,2}）|\(\d{1,2}\))\s*"#, in: title)

        // 开头的【…】/[…]
        while let first = title.first, first == "【" || first == "[" {
            guard let end = title.firstIndex(where: { $0 == "】" || $0 == "]" }) else { break }
            title = String(title[title.index(after: end)...]).trimmingCharacters(in: .whitespaces)
        }

        // 说话人：王老师：/ 班主任：
        title = removingMatches(#"^[^\s，,。:：]{1,10}(?:老师|班主任|助教|班长)\s*[:：]?\s*"#, in: title)

        let prefixes = [
            "@所有人", "@全体成员", "微助教作业提醒", "微助教", "企业微信", "企微", "智慧课程平台",
            "课程平台", "作业通知", "作业提醒", "通知", "注意", "提醒", "本周", "这周", "今日", "本次", "作业", "任务"
        ]
        var changed = true
        while changed {
            changed = false
            for prefix in prefixes where title.hasPrefix(prefix) {
                title = String(title.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                for mark in ["：", ":", "-", "—", "，", ",", " "] where title.hasPrefix(mark) {
                    title = String(title.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
                }
                changed = true
            }
        }

        // 截止/状态/说明性信息不放进标题
        let cutMarkers = [
            "截止时间", "截止日期", "提交截止", "提交时间", "结束时间", "截止", "ddl", "DDL",
            "请于", "请在", "前提交", "前完成", "前上传", "发布", "更新", "，", "；", "。", "|",
            "未提交", "待批阅", "已批阅", "已提交", "已完成", "未完成", "进行中", "已结束",
            "剩余", "还剩", "倒计时"
        ]
        for marker in cutMarkers {
            if let range = title.range(of: marker, options: [.caseInsensitive]) {
                title = String(title[title.startIndex..<range.lowerBound])
            }
        }

        // 去掉尾部的日期时间碎片
        for _ in 0..<3 {
            title = stripTrailingDateTime(title)
        }
        // 去掉尾部状态字（表格/列表页常见）与多余的「作业」后缀
        title = removingMatches(#"\s*(?:未提交|已提交|已完成|未完成|进行中|已结束|未开始|待提交|已过期|已批阅)\s*$"#, in: title)
        title = removingMatches(#"\s+(?:作业|任务|考试)\s*$"#, in: title)

        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n：:，,。;；-—|｜"))
        if title.isEmpty { return "未命名作业" }
        if title.allSatisfy({ $0.isNumber || $0.isWhitespace || "：:.-".contains($0) }) { return "未命名作业" }
        if title.count <= 6, ["老师", "班主任", "助教"].contains(where: { title.hasSuffix($0) }) {
            return "未命名作业"
        }
        return truncate(title, to: 40)
    }

    private static func stripTrailingDateTime(_ text: String) -> String {
        let patterns = [
            #"[\s，,]*(?:(?:今天|明天|后天|今晚|明晚|本周|这周|周[一二三四五六日天]|星期[一二三四五六日天]|礼拜[一二三四五六日天])\s*)?\d{1,2}\s*[:：]\s*\d{2}\s*$"#,
            #"[\s，,]*\d{4}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*日?\s*$"#,
            #"[\s，,]*(?:(?:今天|明天|后天|今晚|明晚|周[一二三四五六日天])\s*)?\d{1,2}\s*月\s*\d{1,2}\s*日?\s*$"#,
            #"[\s，,]*\d{1,2}\s*[-/]\s*\d{1,2}\s*$"#,
            #"[\s，,]*\d{1,2}\s*天\s*$"#,
            #"[\s，,]*(?:今晚|明晚|今天|明天)\s*\d{1,2}\s*点(?:半|\d{1,2}\s*分)?\s*$"#,
            #"[\s，,]*(?:于|在|从)\s*$"#,
            #"[\s，,]*(?:还有|还剩|剩余|仅剩|剩余时间)\s*$"#,
            #"[\s，,]*(?:前|之前)\s*$"#
        ]
        var result = text
        for pattern in patterns {
            result = removingMatches(pattern, in: result)
        }
        return result
    }

    private static func extractCourse(from text: String) -> String {
        if let groups = match("《([^》]{1,30})》", in: text) {
            return groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let groups = match(#"(?:课程名称|课程名|课程)\s*[:：]\s*([^\n，,。;；|｜]{1,30})"#, in: text) {
            let course = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !course.isEmpty { return truncate(course, to: 20) }
        }
        return ""
    }

    private static func isDateOnly(_ line: String) -> Bool {
        guard parseDate(from: line, now: Date(), calendar: .current) != nil else { return false }
        let cleaned = removingMatches(dateTimePattern, in: line)
        let residue = cleaned.filter { !" \t\n：:，,。;；.-—|｜()（）「」【】".contains($0) }
        return residue.count < 2
    }

    private static func isPlatformOnly(_ line: String) -> Bool {
        let platforms = [
            "微助教", "企业微信", "企微", "课程平台", "作业通知", "作业提醒", "通知",
            "作业", "任务", "考试", "作业列表", "我的作业", "返回", "全部", "待提交", "已提交"
        ]
        return platforms.contains(line.trimmingCharacters(in: .whitespaces))
    }

    private static func isStatusOnly(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count <= 12 else { return false }
        let statuses = [
            "未提交", "已提交", "已完成", "未完成", "进行中", "已结束", "未开始",
            "待提交", "已过期", "已批阅", "待批阅", "补交", "查看详情"
        ]
        return statuses.contains { trimmed.contains($0) }
    }

    private static let dateTimePattern = #"(?:\d{4}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*日?|(?:今天|明天|后天|大后天|今晚|明晚|周[一二三四五六日天]|星期[一二三四五六日天])?[\s，,]*\d{1,2}\s*月\s*\d{1,2}\s*日?|(?:今天|明天|后天|大后天|今晚|明晚)[\s，,]*\d{1,2}\s*[:：]\s*\d{1,2}|(?:周[一二三四五六日天]|星期[一二三四五六日天])?[\s，,]*\d{1,2}\s*[:：]\s*\d{2}|\d{1,2}\s*[-/]\s*\d{1,2}(?!\d)|\d{1,2}\s*点(?:半|\d{1,2}\s*分)?)"#

    private static func firstColon(in text: String) -> Range<String.Index>? {
        let full = text.range(of: "：")
        let half = text.range(of: ":")
        switch (full, half) {
        case let (full?, half?):
            return full.lowerBound <= half.lowerBound ? full : half
        case let (full?, nil):
            return full
        case let (nil, half?):
            return half
        default:
            return nil
        }
    }

    private static func matchesAny(_ text: String, _ keywords: [String]) -> Bool {
        let lower = text.lowercased()
        return keywords.contains { lower.contains($0.lowercased()) }
    }

    // MARK: - 日期工具

    private static func clock(from groups: [String], hourIndex: Int, minuteIndex: Int) -> (hour: Int?, minute: Int?) {
        guard groups.count > max(hourIndex, minuteIndex) else { return (nil, nil) }
        return (Int(groups[hourIndex]), Int(groups[minuteIndex]))
    }

    private static func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int?,
        minute: Int?,
        now: Date,
        calendar: Calendar,
        rollYear: Bool
    ) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }

        var hourValue = hour ?? 23
        var minuteValue = minute ?? 59
        // 平台习惯：00:00 / 24:00 视为当天 23:59 截止
        if hourValue >= 24 { hourValue = 23; minuteValue = 59 }
        if hourValue == 0 && minuteValue == 0 { hourValue = 23; minuteValue = 59 }
        guard (0...23).contains(hourValue), (0...59).contains(minuteValue) else { return nil }

        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hourValue
        components.minute = minuteValue

        guard var date = calendar.date(from: components) else { return nil }
        // 防止 2 月 30 日这类日期被自动进位
        guard calendar.component(.month, from: date) == month,
              calendar.component(.day, from: date) == day else { return nil }

        if rollYear, date < now.addingTimeInterval(-30 * 24 * 3600) {
            components.year = year + 1
            if let rolled = calendar.date(from: components) { date = rolled }
        }
        return date
    }

    private static func dayOffset(_ token: String, hour: Int, minute: Int, now: Date, calendar: Calendar) -> Date? {
        let offset: Int
        switch token {
        case "今天", "今晚", "今早": offset = 0
        case "明天", "明晚", "明早": offset = 1
        case "后天": offset = 2
        case "大后天": offset = 3
        default: offset = 0
        }
        guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { return nil }
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        return makeDate(
            year: components.year ?? 0,
            month: components.month ?? 0,
            day: components.day ?? 0,
            hour: hour,
            minute: minute,
            now: now,
            calendar: calendar,
            rollYear: false
        )
    }

    private static func daysLater(_ days: Int, now: Date, calendar: Calendar) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: max(0, days), to: now) else { return nil }
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        return makeDate(
            year: components.year ?? 0,
            month: components.month ?? 0,
            day: components.day ?? 0,
            hour: 23,
            minute: 59,
            now: now,
            calendar: calendar,
            rollYear: false
        )
    }

    /// 「剩余 X 天 Y 小时 Z 分钟」→ 截止时间（按抓取时刻推算，误差 ≤ 1 分钟）。
    private static func countdownDate(days: Int, hours: Int, minutes: Int, now: Date) -> Date {
        let interval = TimeInterval(days * 86400 + hours * 3600 + minutes * 60)
        return now.addingTimeInterval(interval)
    }

    private static func nextWeekday(_ token: String, hour: Int, minute: Int, now: Date, calendar: Calendar) -> Date? {
        let map: [String: Int] = ["日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7]
        guard let target = map[token] else { return nil }
        let current = calendar.component(.weekday, from: now)
        var delta = target - current
        if delta <= 0 { delta += 7 }
        guard let day = calendar.date(byAdding: .day, value: delta, to: now) else { return nil }
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        return makeDate(
            year: components.year ?? 0,
            month: components.month ?? 0,
            day: components.day ?? 0,
            hour: hour,
            minute: minute,
            now: now,
            calendar: calendar,
            rollYear: false
        )
    }

    // MARK: - 文本工具

    private static func match(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let nsText = text as NSString
        guard let result = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: nsText.length)) else {
            return nil
        }
        var groups: [String] = []
        for index in 0..<result.numberOfRanges {
            let range = result.range(at: index)
            groups.append(range.location == NSNotFound ? "" : nsText.substring(with: range))
        }
        return groups
    }

    private static func removingMatches(_ pattern: String, in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
    }

    /// 全角数字/标点转半角，并去掉零宽字符。
    static func normalize(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF10...0xFF19:
                scalars.append(UnicodeScalar(scalar.value - 0xFEE0) ?? scalar)
            case 0xFF0F:
                scalars.append("/")
            case 0xFF0D, 0x2013, 0x2014, 0x2212:
                scalars.append("-")
            case 0xFF0E:
                scalars.append(".")
            case 0x3000:
                scalars.append(" ")
            case 0x200B...0x200F, 0xFEFF:
                continue
            default:
                scalars.append(scalar)
            }
        }
        return String(scalars)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func truncate(_ text: String, to limit: Int) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit))
    }
}
