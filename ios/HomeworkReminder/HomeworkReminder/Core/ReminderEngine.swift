import Foundation

/// 一条待排期的本地通知。
struct ReminderPlan: Identifiable, Equatable {
    let id: String
    let assignmentID: UUID
    let fireDate: Date
    let offset: ReminderOffset
    let title: String
    let body: String
}

/// 把「作业 + 提醒档位」算成具体的通知时刻。
enum ReminderEngine {
    /// iOS 对单个 App 的待触发通知有 64 条上限，留出余量。
    static let maxScheduled = 58

    static func plan(
        for assignments: [Assignment],
        quietHours: QuietHours,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ReminderPlan] {
        var plans: [ReminderPlan] = []

        for assignment in assignments where !assignment.isCompleted {
            // 无截止日期的作业不排提醒，只在列表里显示
            guard let deadline = assignment.deadline else { continue }

            for offset in assignment.reminders.sorted(by: { $0.minutes > $1.minutes }) {
                let rawFireDate = deadline.addingTimeInterval(-Double(offset.minutes) * 60)
                // 已经过去的档位直接跳过（比如只剩 3 小时时才导入的作业）。
                guard rawFireDate > now.addingTimeInterval(30) else { continue }

                let fireDate = quietHours.adjusted(rawFireDate, calendar: calendar)
                guard fireDate > now else { continue }

                let subtitle = assignment.course.isEmpty
                    ? assignment.source.displayName
                    : "\(assignment.source.displayName) · \(assignment.course)"

                let plan = ReminderPlan(
                    id: "due.\(assignment.id.uuidString).\(offset.minutes)",
                    assignmentID: assignment.id,
                    fireDate: fireDate,
                    offset: offset,
                    title: "「\(assignment.title)」\(Formatting.countdownShort(deadline, now: fireDate))",
                    body: "\(Formatting.deadlineText(deadline, now: fireDate, calendar: calendar)) 截止 · \(subtitle)"
                )
                plans.append(plan)
            }
        }

        plans.sort { $0.fireDate < $1.fireDate }
        if plans.count > maxScheduled {
            plans = Array(plans.prefix(maxScheduled))
        }
        return plans
    }
}
