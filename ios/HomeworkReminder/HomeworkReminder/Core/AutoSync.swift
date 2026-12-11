import Foundation
import BackgroundTasks
import UIKit

struct SyncSummary {
    var webImported = 0
    var bridgeImported = 0
    var failed: [String] = []
    var attempted = 0
    var date = Date()

    var totalImported: Int { webImported + bridgeImported }
    var isEmpty: Bool { totalImported == 0 && failed.isEmpty }
}

/// 统一调度「读取数据源 + 桥接 + 重排通知」。
final class SyncCoordinator: ObservableObject {
    static let shared = SyncCoordinator()

    @Published private(set) var isSyncing = false
    @Published private(set) var lastSummary: SyncSummary?

    private var isRunning = false

    var intervalHours: Int { max(1, AppSettings.shared.autoSyncIntervalHours) }
    var intervalSeconds: TimeInterval { TimeInterval(intervalHours) * 3600 }

    /// 到点才同步（默认 12 小时一次），打开 App 时调用。
    func syncIfDue(completion: ((SyncSummary) -> Void)? = nil) {
        guard AppSettings.shared.autoSyncEnabled else { return }
        if let last = AppSettings.shared.lastAutoSync,
           Date().timeIntervalSince(last) < intervalSeconds {
            return
        }
        syncNow(completion: completion)
    }

    func syncNow(completion: ((SyncSummary) -> Void)? = nil) {
        guard !isRunning else {
            completion?(SyncSummary())
            return
        }
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.syncNow(completion: completion)
            }
            return
        }
        isRunning = true
        isSyncing = true

        var summary = SyncSummary()
        let sources = WebSourceStore.shared.enabledSources
        summary.attempted = sources.count
        runWebSources(sources, index: 0, summary: summary, completion: completion)
    }

    // MARK: - 网页数据源

    private func runWebSources(
        _ sources: [WebSource],
        index: Int,
        summary: SyncSummary,
        completion: ((SyncSummary) -> Void)?
    ) {
        guard index < sources.count else {
            runBridge(summary: summary, completion: completion)
            return
        }

        let source = sources[index]

        // 微助教：直接用它的学生端接口（openid 在请求头里），不走网页渲染
        if source.kind == .weizhujiao, let openid = WeizhujiaoAPI.openid(from: source.url) {
            WeizhujiaoAPI.fetch(openid: openid) { [weak self] result in
                guard let self else { return }
                var summary = summary
                switch result {
                case .success(let assignments):
                    let imported = AssignmentStore.shared.importAssignments(assignments)
                    summary.webImported += imported
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: imported,
                        error: nil,
                        needsLogin: false,
                        debug: "微助教接口：读到 \(assignments.count) 项待办（未完成 / 已超时）"
                    )
                case .failure(let error):
                    summary.failed.append(source.name)
                    let needsLogin: Bool
                    if let apiError = error as? WeizhujiaoAPI.APIError, case .expired = apiError {
                        needsLogin = true
                    } else {
                        needsLogin = false
                    }
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: 0,
                        error: error.localizedDescription,
                        needsLogin: needsLogin
                    )
                    if needsLogin {
                        NotificationManager.shared.notifyNeedsLogin(sourceName: source.name)
                    }
                }
                self.runWebSources(sources, index: index + 1, summary: summary, completion: completion)
            }
            return
        }

        WebCaptureService.shared.capture(urlString: source.url) { [weak self] result in
            guard let self else { return }
            var summary = summary
            switch result {
            case .success(let snapshot):
                let outcome = self.importItems(snapshot.items, source: source)
                summary.webImported += outcome.imported
                let debug = snapshot.debug?.summary ?? ""
                let title = snapshot.title.isEmpty ? "无标题页面" : snapshot.title
                if snapshot.items.isEmpty {
                    summary.failed.append(source.name)
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: 0,
                        error: "没找到作业（\(title)）",
                        needsLogin: false,
                        debug: debug
                    )
                } else if outcome.parsed == 0 {
                    summary.failed.append(source.name)
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: 0,
                        error: "识别到 \(snapshot.items.count) 条候选，但没解析出截止时间",
                        needsLogin: false,
                        debug: debug
                    )
                } else {
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: outcome.imported,
                        error: nil,
                        needsLogin: false,
                        debug: debug
                    )
                }
            case .failure(let error):
                summary.failed.append(source.name)
                let needsLogin: Bool
                if let captureError = error as? WebCaptureService.CaptureError, case .needsLogin = captureError {
                    needsLogin = true
                } else {
                    needsLogin = false
                }
                WebSourceStore.shared.recordSync(
                    source.id,
                    imported: 0,
                    error: error.localizedDescription,
                    needsLogin: needsLogin
                )
                if needsLogin {
                    NotificationManager.shared.notifyNeedsLogin(sourceName: source.name)
                }
            }
            self.runWebSources(sources, index: index + 1, summary: summary, completion: completion)
        }
    }

    private func importItems(_ items: [CapturedItem], source: WebSource) -> (imported: Int, parsed: Int) {
        var assignments: [Assignment] = []
        for item in items.prefix(80) {
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 4 else { continue }
            let parsed = AssignmentParser.parse(text, defaultSource: source.kind.taskSource)
            assignments.append(contentsOf: parsed.map { $0.makeAssignment(reminders: AppSettings.shared.defaultReminders) })
        }
        return (AssignmentStore.shared.importAssignments(assignments), assignments.count)
    }

    // MARK: - 桥接

    private func runBridge(summary: SyncSummary, completion: ((SyncSummary) -> Void)?) {
        let settings = AppSettings.shared
        guard settings.bridgeEnabled,
              !settings.bridgeURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            finish(summary, completion: completion)
            return
        }
        BridgeSync.fetch(from: settings.bridgeURL) { [weak self] result in
            guard let self else { return }
            var summary = summary
            switch result {
            case .success(let assignments):
                summary.bridgeImported = AssignmentStore.shared.importAssignments(assignments)
            case .failure:
                summary.failed.append("桥接同步")
            }
            self.finish(summary, completion: completion)
        }
    }

    private func finish(_ summary: SyncSummary, completion: ((SyncSummary) -> Void)?) {
        AppSettings.shared.lastAutoSync = summary.date
        lastSummary = summary
        isSyncing = false
        isRunning = false
        NotificationCoordinator.reschedule()
        completion?(summary)
    }
}

/// iOS 后台刷新：系统决定确切时刻，但可以「至少 12 小时后再叫醒我」。
enum BackgroundSync {
    static let identifier = "com.example.HomeworkReminder.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refreshTask)
        }
    }

    static func scheduleNext() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: TimeInterval(max(1, AppSettings.shared.autoSyncIntervalHours)) * 3600)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            #if DEBUG
            print("后台刷新排期失败: \(error)")
            #endif
        }
    }

    private static func handle(_ task: BGAppRefreshTask) {
        scheduleNext()
        var finished = false
        task.expirationHandler = {
            if !finished {
                finished = true
                task.setTaskCompleted(success: false)
            }
        }
        SyncCoordinator.shared.syncNow { summary in
            guard !finished else { return }
            finished = true
            task.setTaskCompleted(success: summary.failed.isEmpty)
        }
    }
}
