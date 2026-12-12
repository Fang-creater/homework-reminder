import EventKit
import Foundation

/// 把待完成作业同步到系统「提醒事项」：
/// - 每条作业在「作业提醒」列表里建一条提醒，**截止前 24 小时**弹一次；
/// - 作业完成 / 删除 / 没有截止日期 → 自动删除对应提醒；
/// - 用 assignment.id ↔ reminder 的映射做增删，不会动用户自己建的提醒。
final class RemindersSync: ObservableObject {
    static let shared = RemindersSync()

    @Published private(set) var statusText = "未启用"
    @Published private(set) var lastSyncedCount = 0
    @Published private(set) var permissionDenied = false

    private let store = EKEventStore()
    private let listName = "作业提醒"
    private let mappingKey = "homeworkReminder.reminderMapping"
    private let queue = DispatchQueue(label: "com.example.HomeworkReminder.reminders")

    private var pendingAssignments: [Assignment] = []
    private var debounceWorkItem: DispatchWorkItem?

    private var mapping: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: mappingKey) as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: mappingKey) }
    }

    // MARK: - 对外

    /// 启动时调用一次：第一次会立刻弹系统「提醒事项」权限（不等同步）。
    func requestAuthorization() {
        queue.async {
            self.ensureAccess { granted in
                DispatchQueue.main.async {
                    self.permissionDenied = !granted
                    self.statusText = granted ? "已授权「提醒事项」" : "没有「提醒事项」权限，去系统设置里允许"
                }
            }
        }
    }

    /// 带 1 秒防抖：数据频繁变化时只同步最后一次。
    func sync(_ assignments: [Assignment]) {
        pendingAssignments = assignments
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.run(self.pendingAssignments)
        }
        debounceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: workItem)
    }

    func clearAll() {
        queue.async {
            self.ensureAccess { granted in
                guard granted else { return }
                self.deleteTrackedReminders(mapping: self.mapping, completion: nil)
            }
        }
    }

    // MARK: - 内部

    private func run(_ assignments: [Assignment]) {
        queue.async {
            self.ensureAccess { granted in
                guard granted else {
                    DispatchQueue.main.async {
                        self.permissionDenied = true
                        self.statusText = "没有「提醒事项」权限，去系统设置里允许"
                    }
                    return
                }
                self.performSync(assignments)
            }
        }
    }

    private func ensureAccess(completion: @escaping (Bool) -> Void) {
        if #available(iOS 17.0, *) {
            switch EKEventStore.authorizationStatus(for: .reminder) {
            case .fullAccess:
                completion(true)
                return
            case .denied, .restricted:
                completion(false)
                return
            default:
                break
            }
            store.requestFullAccessToReminders { granted, _ in completion(granted) }
        } else {
            switch EKEventStore.authorizationStatus(for: .reminder) {
            case .authorized:
                completion(true)
                return
            case .denied, .restricted:
                completion(false)
                return
            default:
                break
            }
            store.requestAccess(to: .reminder) { granted, _ in completion(granted) }
        }
    }

    private func performSync(_ assignments: [Assignment]) {
        guard let calendar = reminderCalendar() else {
            DispatchQueue.main.async {
                self.statusText = "无法创建「作业提醒」列表"
            }
            return
        }

        let now = Date()
        let desired = assignments.filter { assignment in
            guard !assignment.isCompleted, assignment.syncsToReminders, let deadline = assignment.deadline else { return false }
            // 提前量必须是合理正数（1 分钟 ~ 1 年），避免出现「截止前 2000 年」这种脏数据
            let lead = assignment.remindersLead
            guard (1...(60 * 24 * 365)).contains(lead) else { return false }
            // 截止时间必须是未来，且闹钟时间还没过；否则不建/不保留提醒事项
            let alarmDate = deadline.addingTimeInterval(-Double(lead) * 60)
            return deadline > now && alarmDate > now
        }
        let desiredKeys = Set(desired.map { $0.id.uuidString })
        let tracked = mapping

        let predicate = store.predicateForReminders(in: [calendar])
        store.fetchReminders(matching: predicate) { [weak self] existing in
            guard let self else { return }
            let existingByID = Dictionary(
                uniqueKeysWithValues: (existing ?? []).map { ($0.calendarItemIdentifier, $0) }
            )

            // 1. 删掉不再需要的（已完成 / 已删除 / 没有截止日期）
            for (assignmentKey, reminderID) in tracked where !desiredKeys.contains(assignmentKey) {
                if let reminder = existingByID[reminderID] {
                    try? self.store.remove(reminder, commit: false)
                }
            }

            // 2. 新增或更新
            var newMapping: [String: String] = [:]
            for assignment in desired {
                let key = assignment.id.uuidString
                if let reminderID = tracked[key], let reminder = existingByID[reminderID] {
                    self.configure(reminder, assignment: assignment, calendar: calendar)
                    try? self.store.save(reminder, commit: false)
                    newMapping[key] = reminderID
                } else {
                    let reminder = EKReminder(eventStore: self.store)
                    reminder.calendar = calendar
                    self.configure(reminder, assignment: assignment, calendar: calendar)
                    do {
                        try self.store.save(reminder, commit: false)
                        newMapping[key] = reminder.calendarItemIdentifier
                    } catch {
                        // 单条失败不影响其他条
                    }
                }
            }

            try? self.store.commit()
            self.mapping = newMapping

            DispatchQueue.main.async {
                self.permissionDenied = false
                self.lastSyncedCount = desired.count
                self.statusText = desired.isEmpty
                    ? "暂无需要同步的作业"
                    : "已同步 \(desired.count) 条（截止前 24 小时提醒一次）"
            }
        }
    }

    private func deleteTrackedReminders(mapping: [String: String], completion: (() -> Void)?) {
        guard let calendar = reminderCalendar() else {
            completion?()
            return
        }
        let trackedIDs = Set(mapping.values)
        let predicate = store.predicateForReminders(in: [calendar])
        store.fetchReminders(matching: predicate) { [weak self] existing in
            guard let self else { return }
            for reminder in existing ?? [] where trackedIDs.contains(reminder.calendarItemIdentifier) {
                try? self.store.remove(reminder, commit: false)
            }
            try? self.store.commit()
            self.mapping = [:]
            DispatchQueue.main.async {
                self.lastSyncedCount = 0
                self.statusText = "已关闭"
            }
            completion?()
        }
    }

    private func configure(_ reminder: EKReminder, assignment: Assignment, calendar: EKCalendar) {
        reminder.calendar = calendar
        reminder.title = assignment.title
        reminder.priority = 0

        var noteParts: [String] = []
        noteParts.append("来源：\(assignment.source.displayName)")
        if !assignment.course.isEmpty {
            noteParts.append("课程：\(assignment.course)")
        }
        if let deadline = assignment.deadline {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "yyyy年M月d日 HH:mm"
            noteParts.append("截止：\(formatter.string(from: deadline))")
        }
        if !assignment.notes.isEmpty {
            noteParts.append(assignment.notes)
        }
        noteParts.append("提醒：截止前 \(ReminderOffset(minutes: assignment.remindersLead).plainName)")
        noteParts.append("由「作业提醒」自动同步，作业完成后会自动删除。")
        reminder.notes = noteParts.joined(separator: "\n")

        if let deadline = assignment.deadline {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: deadline
            )
        }

        // 只弹一次：截止前 N 分钟（默认 24 小时，可自定义）
        reminder.alarms = [EKAlarm(relativeOffset: -Double(assignment.remindersLead) * 60)]
    }

    private func reminderCalendar() -> EKCalendar? {
        if let existing = store.calendars(for: .reminder).first(where: { $0.title == listName }) {
            return existing
        }
        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = listName

        let source = store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first(where: { !$0.calendars(for: .reminder).isEmpty })
        guard let source else { return nil }
        calendar.source = source

        do {
            try store.saveCalendar(calendar, commit: true)
            return calendar
        } catch {
            return nil
        }
    }
}
