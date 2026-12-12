import Foundation
import UIKit
import UserNotifications

/// 本地通知：负责申请权限、注册通知分类、重排全部提醒、处理通知上的操作。
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    /// 通知里点「标记完成」
    var onComplete: ((UUID) -> Void)?
    /// 通知里点「稍后 1 小时」
    var onSnooze: ((UUID, Int) -> Void)?
    /// 通知里点「查看」或点通知本体
    var onOpen: ((UUID) -> Void)?

    private let center = UNUserNotificationCenter.current()
    private var isConfigured = false

    // MARK: - 配置

    func configure() {
        guard !isConfigured else { return }
        isConfigured = true
        center.delegate = self

        let complete = UNNotificationAction(identifier: Action.complete, title: "标记完成", options: [])
        let snooze = UNNotificationAction(identifier: Action.snooze, title: "稍后 1 小时", options: [])
        let open = UNNotificationAction(identifier: Action.open, title: "查看", options: [.foreground])
        let category = UNNotificationCategory(
            identifier: NotificationManager.categoryIdentifier,
            actions: [complete, snooze, open],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    func requestAuthorization(completion: ((Bool) -> Void)? = nil) {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async {
                completion?(granted)
            }
        }
    }

    func authorizationStatus(completion: @escaping (UNAuthorizationStatus) -> Void) {
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                completion(settings.authorizationStatus)
            }
        }
    }

    // MARK: - 排期

    /// 清掉旧的排期，按最新计划重新排。会保留「稍后提醒」的通知。
    func apply(plan: [ReminderPlan], pendingCount: Int, settings: AppSettings) {
        center.getPendingNotificationRequests { [weak self] requests in
            guard let self else { return }
            let stale = requests.map(\.identifier).filter { $0.hasPrefix(Prefix.due) }
            if !stale.isEmpty {
                self.center.removePendingNotificationRequests(withIdentifiers: stale)
            }

            for item in plan {
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = item.body
                content.sound = settings.soundEnabled ? .default : nil
                content.categoryIdentifier = Self.categoryIdentifier
                content.threadIdentifier = item.assignmentID.uuidString
                content.userInfo = ["assignmentID": item.assignmentID.uuidString]
                content.interruptionLevel = .active

                var components = Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute],
                    from: item.fireDate
                )
                components.second = 0
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                let request = UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
                self.center.add(request, withCompletionHandler: nil)
            }

            DispatchQueue.main.async {
                self.updateBadge(pendingCount, enabled: settings.badgeEnabled)
            }
        }
    }

    /// 撤掉某个作业的全部排期（删除/完成时用）。
    func cancel(assignmentID: UUID) {
        center.getPendingNotificationRequests { [weak self] requests in
            guard let self else { return }
            let ids = requests.map(\.identifier).filter {
                $0.hasPrefix("\(Prefix.due)\(assignmentID.uuidString)")
            }
            if !ids.isEmpty {
                self.center.removePendingNotificationRequests(withIdentifiers: ids)
            }
        }
    }

    /// 通知里点「稍后 1 小时」：一小时后再弹一次，不进入 App。
    func snooze(_ assignment: Assignment, afterMinutes minutes: Int) {
        let content = UNMutableNotificationContent()
        if assignment.deadline != nil {
            content.title = "「\(assignment.title)」\(Formatting.countdownShort(assignment.deadline))"
            content.body = "\(Formatting.deadlineText(assignment.deadline)) 截止 · \(assignment.source.displayName)"
        } else {
            content.title = "「\(assignment.title)」稍后提醒"
            content.body = "无截止日期 · \(assignment.source.displayName)"
        }
        content.categoryIdentifier = Self.categoryIdentifier
        content.threadIdentifier = assignment.id.uuidString
        content.userInfo = ["assignmentID": assignment.id.uuidString]
        content.sound = .default
        content.interruptionLevel = .active

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(max(60, minutes * 60)),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: "\(Prefix.snooze)\(assignment.id.uuidString)",
            content: content,
            trigger: trigger
        )
        center.add(request, withCompletionHandler: nil)
    }

    /// 登录失效时立刻提醒一次（同一数据源 12 小时内只提醒一次，避免反复打扰）
    func notifyNeedsLogin(sourceID: UUID, sourceName: String) {
        let key = "loginNotify.\(sourceID.uuidString)"
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 12 * 3600 else { return }
        UserDefaults.standard.set(Date(), forKey: key)

        let content = UNMutableNotificationContent()
        content.title = "「\(sourceName)」需要重新登录"
        content.body = "点开 App → 右上角数据源 → 点进这个数据源登录一次，之后会继续自动读取。"
        content.sound = .default
        content.interruptionLevel = .active
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        center.add(UNNotificationRequest(identifier: "login.\(UUID().uuidString)", content: content, trigger: trigger))
    }

    /// 设置里的「发一条测试通知」。
    func sendTestNotification() {
        let content = UNMutableNotificationContent()
        content.title = "「高等数学 第 3 章习题」还剩 12 小时"
        content.body = "明天 23:59 截止 · 微助教 · 高等数学"
        content.categoryIdentifier = Self.categoryIdentifier
        content.sound = .default
        content.userInfo = ["isTest": true]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        center.add(UNNotificationRequest(identifier: "test.\(UUID().uuidString)", content: content, trigger: trigger))
    }

    private func updateBadge(_ count: Int, enabled: Bool) {
        center.setBadgeCount(enabled ? count : 0, withCompletionHandler: nil)
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let identifier = userInfo["assignmentID"] as? String
        let assignmentID = identifier.flatMap { UUID(uuidString: $0) }
        let action = response.actionIdentifier

        DispatchQueue.main.async {
            guard let assignmentID else {
                completionHandler()
                return
            }
            switch action {
            case Action.complete:
                self.onComplete?(assignmentID)
            case Action.snooze:
                self.onSnooze?(assignmentID, 60)
            case Action.open, UNNotificationDefaultActionIdentifier:
                self.onOpen?(assignmentID)
            default:
                break
            }
        }
        completionHandler()
    }

    // MARK: - 常量

    static let categoryIdentifier = "ASSIGNMENT_DUE"

    private enum Action {
        static let complete = "ASSIGNMENT_COMPLETE"
        static let snooze = "ASSIGNMENT_SNOOZE"
        static let open = "ASSIGNMENT_OPEN"
    }

    private enum Prefix {
        static let due = "due."
        static let snooze = "snooze."
    }
}
