import Foundation
import SwiftUI

/// 作业的唯一数据源。数据以 JSON 存在 App 的 Application Support 目录，纯本地。
final class AssignmentStore: ObservableObject {
    static let shared = AssignmentStore()

    @Published private(set) var assignments: [Assignment] = []
    /// 数据变化后的回调（用来重排通知、更新角标）。
    var onChange: (() -> Void)?

    private let fileURL: URL
    private var isLoading = false

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = base.appendingPathComponent("HomeworkReminder", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("assignments.json")
        load()
    }

    // MARK: - 读

    var activeAssignments: [Assignment] {
        assignments
            .filter { !$0.isCompleted }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
    }

    var completedAssignments: [Assignment] {
        assignments
            .filter { $0.isCompleted }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    var pendingCount: Int {
        assignments.reduce(0) { $0 + ($1.isCompleted ? 0 : 1) }
    }

    var overdueCount: Int {
        assignments.reduce(0) { partial, item in
            guard !item.isCompleted, let deadline = item.deadline else { return partial }
            return partial + (deadline < Date() ? 1 : 0)
        }
    }

    var nextDeadlineAssignment: Assignment? {
        activeAssignments.first
    }

    func assignment(id: UUID) -> Assignment? {
        assignments.first { $0.id == id }
    }

    /// 主页分组：已逾期 / 今天 / 明天 / 本周 / 以后 / 无截止日期（空组不返回）。
    /// course 传入课程名时只返回该课程；nil 表示全部。
    func groupedActive(now: Date = Date(), calendar: Calendar = .current, course: String? = nil) -> [AssignmentGroup] {
        let active = assignments
            .filter { !$0.isCompleted && (course == nil || $0.course == course) }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
        var buckets: [DeadlineGroup: [Assignment]] = [:]
        for item in active {
            let group = item.deadlineGroup(now: now, calendar: calendar)
            buckets[group, default: []].append(item)
        }
        return DeadlineGroup.allCases.compactMap { group in
            guard let items = buckets[group], !items.isEmpty else { return nil }
            return AssignmentGroup(group: group, items: items)
        }
    }

    /// 课程索引：出现过的课程名 + 各自待办数量，待办多的排前面。
    func courseIndex() -> [(course: String, pending: Int)] {
        var pendingMap: [String: Int] = [:]
        for item in assignments where !item.isCompleted && !item.course.isEmpty {
            pendingMap[item.course, default: 0] += 1
        }
        let names = Set(assignments.map(\.course).filter { !$0.isEmpty })
        return names
            .map { (course: $0, pending: pendingMap[$0] ?? 0) }
            .sorted { left, right in
                if left.pending != right.pending { return left.pending > right.pending }
                return left.course < right.course
            }
    }

    // MARK: - 写

    func add(_ assignment: Assignment) {
        assignments.append(assignment)
        commit()
    }

    /// 批量导入，按「来源 + 标题 + 截止分钟」去重；返回真正新增的条数。
    /// 同来源 + 同标题、截止时间相差 3 小时以内的，视为同一条作业（倒计时换算/抓取时刻会有几分钟漂移），
    /// 只更新截止时间与课程/备注，避免每次同步都多出一条。
    @discardableResult
    func importAssignments(_ newItems: [Assignment]) -> Int {
        var existingKeys = Set(assignments.map(\.dedupeKey))
        var imported = 0
        var changed = false

        for item in newItems {
            if let index = assignments.firstIndex(where: { candidate in
                guard !candidate.isCompleted,
                      candidate.source == item.source,
                      candidate.title == item.title else { return false }
                switch (candidate.deadline, item.deadline) {
                case let (left?, right?):
                    return abs(left.timeIntervalSince(right)) <= 3 * 3600
                default:
                    // 任一方没有截止日期（或后来补上/去掉了），同来源同标题就视为同一条
                    return true
                }
            }) {
                if assignments[index].deadline != item.deadline
                    || (!item.course.isEmpty && assignments[index].course != item.course)
                    || (!item.notes.isEmpty && assignments[index].notes != item.notes)
                    || assignments[index].reminders != item.reminders {
                    assignments[index].deadline = item.deadline
                    if !item.course.isEmpty { assignments[index].course = item.course }
                    if !item.notes.isEmpty { assignments[index].notes = item.notes }
                    assignments[index].reminders = item.reminders
                    changed = true
                }
                continue
            }

            let key = item.dedupeKey
            if existingKeys.contains(key) { continue }
            assignments.append(item)
            existingKeys.insert(key)
            imported += 1
            changed = true
        }

        if changed { commit() }
        return imported
    }

    func update(_ assignment: Assignment) {
        guard let index = assignments.firstIndex(where: { $0.id == assignment.id }) else {
            add(assignment)
            return
        }
        assignments[index] = assignment
        commit()
    }

    func delete(id: UUID) {
        assignments.removeAll { $0.id == id }
        commit()
    }

    func delete(ids: Set<UUID>) {
        assignments.removeAll { ids.contains($0.id) }
        commit()
    }

    func setCompleted(_ id: UUID, completed: Bool) {
        guard let index = assignments.firstIndex(where: { $0.id == id }) else { return }
        assignments[index].completedAt = completed ? Date() : nil
        commit()
    }

    func toggleCompletion(_ id: UUID) {
        guard let index = assignments.firstIndex(where: { $0.id == id }) else { return }
        assignments[index].completedAt = assignments[index].isCompleted ? nil : Date()
        commit()
    }

    func clearCompleted() {
        assignments.removeAll { $0.isCompleted }
        commit()
    }

    // MARK: - 持久化

    private func commit() {
        guard !isLoading else { return }
        save()
        onChange?()
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(assignments)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            #if DEBUG
            print("保存作业失败: \(error)")
            #endif
        }
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode([Assignment].self, from: data) {
            assignments = decoded
        }
    }
}

struct AssignmentGroup: Identifiable {
    let group: DeadlineGroup
    let items: [Assignment]

    var id: Int { group.rawValue }
}

// MARK: - 与平台状态对账

/// 从平台读到的一条作业（含平台状态）。
struct RemoteAssignment {
    var title: String
    var course: String = ""
    var deadline: Date?
    var externalID: String?
    var status: RemoteStatus
    var notes: String = ""
}

struct ReconcileOutcome {
    var imported = 0
    var updated = 0
    var completed = 0

    var total: Int { imported + updated + completed }
}

extension AssignmentStore {
    /// 拿「这次从平台读到的作业」和本地列表对账：
    /// - 平台已提交 / 已评分 → 本地自动标记完成（并写一条备注说明是平台状态）
    /// - 还没交的 → 新增或更新截止时间；过期未交的自然落到「已逾期」分组
    @discardableResult
    func reconcile(_ remotes: [RemoteAssignment], source: TaskSource) -> ReconcileOutcome {
        var outcome = ReconcileOutcome()
        var changed = false

        for remote in remotes {
            let title = remote.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            if let index = matchingIndex(for: remote, source: source) {
                var item = assignments[index]
                var itemChanged = false

                if item.remoteStatus != remote.status {
                    item.remoteStatus = remote.status
                    itemChanged = true
                }

                if remote.status.isDoneOnPlatform {
                    if item.completedAt == nil {
                        item.completedAt = Date()
                        let note = "平台状态：\(remote.status.displayName)（自动标记完成）"
                        if !item.notes.contains("自动标记完成") {
                            item.notes = item.notes.isEmpty ? note : item.notes + "\n" + note
                        }
                        outcome.completed += 1
                        itemChanged = true
                    }
                } else if let deadline = remote.deadline {
                    let changedDeadline = item.deadline.map { abs($0.timeIntervalSince(deadline)) > 60 } ?? true
                    if changedDeadline {
                        item.deadline = deadline
                        if !remote.course.isEmpty { item.course = remote.course }
                        outcome.updated += 1
                        itemChanged = true
                    }
                }

                if itemChanged {
                    assignments[index] = item
                    changed = true
                }
                continue
            }

            // 平台上已提交、但本地没有的，不新建（避免把历史作业翻出来）
            guard !remote.status.isDoneOnPlatform else { continue }

            var item = Assignment(
                title: title,
                course: remote.course,
                source: source,
                deadline: remote.deadline,
                notes: remote.notes,
                reminders: AppSettings.shared.defaultReminders,
                externalID: remote.externalID
            )
            item.remoteStatus = remote.status
            assignments.append(item)
            outcome.imported += 1
            changed = true
        }

        if changed { commit() }
        return outcome
    }

    private func matchingIndex(for remote: RemoteAssignment, source: TaskSource) -> Int? {
        if let externalID = remote.externalID, !externalID.isEmpty,
           let index = assignments.firstIndex(where: { $0.source == source && $0.externalID == externalID }) {
            return index
        }

        let title = remote.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let candidates = assignments.indices.filter {
            assignments[$0].source == source && assignments[$0].title == title
        }
        guard !candidates.isEmpty else { return nil }

        if let deadline = remote.deadline {
            if let index = candidates.first(where: {
                guard let localDeadline = assignments[$0].deadline else { return false }
                return abs(localDeadline.timeIntervalSince(deadline)) <= 3 * 3600
            }) {
                return index
            }
        } else if let index = candidates.first(where: { assignments[$0].deadline == nil }) {
            return index
        }
        return candidates.first(where: { !assignments[$0].isCompleted }) ?? candidates.first
    }
}
