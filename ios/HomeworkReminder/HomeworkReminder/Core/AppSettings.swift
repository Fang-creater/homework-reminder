import Foundation
import SwiftUI

/// 用户偏好设置，存在 UserDefaults。
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var defaultReminders: [ReminderOffset] {
        didSet { save() }
    }
    @Published var quietHours: QuietHours {
        didSet { save() }
    }
    @Published var badgeEnabled: Bool {
        didSet { save() }
    }
    @Published var soundEnabled: Bool {
        didSet { save() }
    }
    @Published var bridgeEnabled: Bool {
        didSet { save() }
    }
    @Published var bridgeURL: String {
        didSet { save() }
    }
    @Published var lastBridgeSync: Date? {
        didSet { save() }
    }
    @Published var autoSyncEnabled: Bool {
        didSet { save() }
    }
    @Published var autoSyncIntervalHours: Int {
        didSet { save() }
    }
    @Published var lastAutoSync: Date? {
        didSet { save() }
    }
    /// 复制微助教链接后，打开 App 是否自动读取剪贴板里的链接（iOS 会弹一次「允许粘贴」）。
    @Published var autoReadClipboardLink: Bool {
        didSet { save() }
    }
    /// 是否把作业同步到系统「提醒事项」（截止前 24 小时弹一次）
    @Published var remindersSyncEnabled: Bool {
        didSet { save() }
    }
    /// 只用「提醒事项」：关闭 App 自己的多级本地通知
    @Published var remindersOnlyMode: Bool {
        didSet { save() }
    }

    private static let storageKey = "homeworkReminder.settings.v1"

    init() {
        defaultReminders = ReminderOffset.defaults
        quietHours = QuietHours()
        badgeEnabled = true
        soundEnabled = true
        bridgeEnabled = false
        bridgeURL = ""
        lastBridgeSync = nil
        autoSyncEnabled = true
        autoSyncIntervalHours = 12
        lastAutoSync = nil
        autoReadClipboardLink = true
        remindersSyncEnabled = true
        remindersOnlyMode = false
        load()
    }

    private struct Snapshot: Codable {
        var defaultReminders: [ReminderOffset]
        var quietHours: QuietHours
        var badgeEnabled: Bool
        var soundEnabled: Bool
        var bridgeEnabled: Bool
        var bridgeURL: String
        var lastBridgeSync: Date?
        var autoSyncEnabled: Bool?
        var autoSyncIntervalHours: Int?
        var lastAutoSync: Date?
        var autoReadClipboardLink: Bool?
        var remindersSyncEnabled: Bool?
        var remindersOnlyMode: Bool?
    }

    private func save() {
        let snapshot = Snapshot(
            defaultReminders: defaultReminders,
            quietHours: quietHours,
            badgeEnabled: badgeEnabled,
            soundEnabled: soundEnabled,
            bridgeEnabled: bridgeEnabled,
            bridgeURL: bridgeURL,
            lastBridgeSync: lastBridgeSync,
            autoSyncEnabled: autoSyncEnabled,
            autoSyncIntervalHours: autoSyncIntervalHours,
            lastAutoSync: lastAutoSync,
            autoReadClipboardLink: autoReadClipboardLink,
            remindersSyncEnabled: remindersSyncEnabled,
            remindersOnlyMode: remindersOnlyMode
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        defaultReminders = snapshot.defaultReminders
        quietHours = snapshot.quietHours
        badgeEnabled = snapshot.badgeEnabled
        soundEnabled = snapshot.soundEnabled
        bridgeEnabled = snapshot.bridgeEnabled
        bridgeURL = snapshot.bridgeURL
        lastBridgeSync = snapshot.lastBridgeSync
        autoSyncEnabled = snapshot.autoSyncEnabled ?? true
        autoSyncIntervalHours = snapshot.autoSyncIntervalHours ?? 12
        lastAutoSync = snapshot.lastAutoSync
        autoReadClipboardLink = snapshot.autoReadClipboardLink ?? true
        remindersSyncEnabled = snapshot.remindersSyncEnabled ?? true
        remindersOnlyMode = snapshot.remindersOnlyMode ?? false
        // load() 里的赋值会触发 didSet → save()，写回同样的值，无副作用。
    }
}
