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
        assignments.filter { !$0.isCompleted }.sorted { $0.deadline < $1.deadline }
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
            partial + ((item.isCompleted || item.deadline >= Date()) ? 0 : 1)
        }
    }

    var nextDeadlineAssignment: Assignment? {
        activeAssignments.first
    }

    func assignment(id: UUID) -> Assignment? {
        assignments.first { $0.id == id }
    }

    /// 主页分组：已逾期 / 今天 / 明天 / 本周 / 以后（空组不返回）。
    func groupedActive(now: Date = Date(), calendar: Calendar = .current) -> [AssignmentGroup] {
        let active = assignments.filter { !$0.isCompleted }.sorted { $0.deadline < $1.deadline }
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

    // MARK: - 写

    func add(_ assignment: Assignment) {
        assignments.append(assignment)
        commit()
    }

    /// 批量导入，按「来源 + 标题 + 截止分钟」去重；返回真正导入的条数。
    @discardableResult
    func importAssignments(_ newItems: [Assignment]) -> Int {
        var existing = Set(assignments.map(\.dedupeKey))
        var imported = 0
        for item in newItems where !existing.contains(item.dedupeKey) {
            assignments.append(item)
            existing.insert(item.dedupeKey)
            imported += 1
        }
        if imported > 0 { commit() }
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
