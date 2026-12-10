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
            lastAutoSync: lastAutoSync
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
        // load() 里的赋值会触发 didSet → save()，写回同样的值，无副作用。
    }
}
