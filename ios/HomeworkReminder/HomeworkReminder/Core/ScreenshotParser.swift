import Foundation

/// 从「截图 OCR 出来的文本行」里找作业：标题 + 截止时间。
///
/// 截图布局通常长这样：
/// ```
/// 操作系统原理
/// 操作系统课程实验
/// 提交截止于 2026-12-31 23:59:00
/// 未提交
/// ```
/// 所以规则是：找到带「截止」的行 → 往上找最近一行不是状态/日期/噪声的文字当标题。
enum ScreenshotParser {

    private static let statusWords = [
        "未提交", "已提交", "已完成", "待批阅", "已批阅", "已超时", "已公布成绩", "补交", "已评分", "待提交"
    ]

    private static let noiseWords = [
        "微助教", "我的作业", "作业列表", "全部作业", "全部", "返回", "查看", "详情", "提交",
        "作业", "课程", "课堂", "首页", "添加", "排序", "筛选"
    ]

    private static let deadlineMarkers = [
        "提交截止", "截止时间", "截止日期", "截止", "截至", "ddl", "DDL", "deadline", "到期"
    ]

    static func parse(
        lines: [String],
        course: String,
        source: TaskSource,
        now: Date,
        calendar: Calendar
    ) -> [ParsedAssignment] {
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var results: [ParsedAssignment] = []
        var seen = Set<String>()

        for (index, line) in cleaned.enumerated() {
            guard let deadline = AssignmentParser.deadline(in: line, now: now, calendar: calendar) else {
                continue
            }

            var title = title(from: line)
            if title.isEmpty {
                title = titleBefore(index: index, lines: cleaned, now: now, calendar: calendar)
            }
            if title.isEmpty { continue }
            if isNoise(title) { continue }

            let normalizedCourse = course.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = "\(title)|\(Int(deadline.timeIntervalSince1970 / 60))"
            guard !seen.contains(key) else { continue }
            seen.insert(key)

            results.append(ParsedAssignment(
                title: title,
                course: normalizedCourse,
                source: source,
                deadline: deadline,
                notes: "来自截图识别",
                rawText: line
            ))
        }

        return results
    }

    /// 同一行里日期前面通常就是标题：「第7章作业 提交截止于 2026-12-12 23:59」
    private static func title(from line: String) -> String {
        var cut = line
        for marker in deadlineMarkers {
            if let range = cut.range(of: marker, options: [.caseInsensitive]) {
                cut = String(cut[..<range.lowerBound])
                break
            }
        }
        cut = cut.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。;；:：")))
        cut = removeStatusWords(cut)
        guard cut.count >= 2, cut.count <= 40 else { return "" }
        return cut
    }

    /// 往上找标题：跳过状态行和日期行，最多看 3 行
    private static func titleBefore(index: Int, lines: [String], now: Date, calendar: Calendar) -> String {
        var candidateIndex = index - 1
        var scanned = 0
        while candidateIndex >= 0 && scanned < 3 {
            let candidate = lines[candidateIndex]
            candidateIndex -= 1
            scanned += 1

            if AssignmentParser.deadline(in: candidate, now: now, calendar: calendar) != nil { continue }
            if statusWords.contains(where: { candidate.contains($0) }) { continue }
            if isNoise(candidate) { continue }

            let value = removeStatusWords(candidate)
            if value.count >= 2 && value.count <= 40 {
                return value
            }
            continue
        }
        return ""
    }

    private static func removeStatusWords(_ text: String) -> String {
        var value = text
        for word in statusWords {
            value = value.replacingOccurrences(of: word, with: "")
        }
        return value.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。;；:：")))
    }

    private static func isNoise(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count <= 1 { return true }
        return noiseWords.contains(value)
    }
}
