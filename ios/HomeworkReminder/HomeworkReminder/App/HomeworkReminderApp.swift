import SwiftUI
import UIKit

@main
struct HomeworkReminderApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AssignmentStore.shared
    @StateObject private var settings = AppSettings.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(settings)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        NotificationManager.shared.configure()
        NotificationManager.shared.requestAuthorization()

        // 第一次启动就请求「提醒事项」权限（设置里默认开启同步）
        if AppSettings.shared.remindersSyncEnabled {
            RemindersSync.shared.requestAuthorization()
        }

        NotificationManager.shared.onComplete = { id in
            AssignmentStore.shared.setCompleted(id, completed: true)
        }
        NotificationManager.shared.onSnooze = { id, minutes in
            if let assignment = AssignmentStore.shared.assignment(id: id) {
                NotificationManager.shared.snooze(assignment, afterMinutes: minutes)
            }
        }
        NotificationManager.shared.onOpen = { _ in }

        // 数据一变就重排通知
        AssignmentStore.shared.onChange = {
            NotificationCoordinator.reschedule()
        }
        NotificationCoordinator.reschedule()

        // 每 12 小时的后台读取（系统决定确切时刻，打开 App 时也会补一次）
        BackgroundSync.register()
        BackgroundSync.scheduleNext()

        // 恢复上次持久化的网页登录 Cookie（会话 Cookie 也能恢复）
        CookieVault.shared.ensureRestored()
        return true
    }
}

/// 统一负责「把作业换算成通知并重新排期」。
enum NotificationCoordinator {
    static func reschedule() {
        let store = AssignmentStore.shared
        let settings = AppSettings.shared
        let plan = settings.remindersOnlyMode
            ? []
            : ReminderEngine.plan(for: store.activeAssignments, quietHours: settings.quietHours)
        NotificationManager.shared.apply(plan: plan, pendingCount: store.pendingCount, settings: settings)

        // 同步到系统「提醒事项」：截止前 24 小时弹一次
        if settings.remindersSyncEnabled {
            RemindersSync.shared.sync(store.assignments)
        }
    }
}
