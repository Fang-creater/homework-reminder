import Foundation
import BackgroundTasks
import UIKit

struct SyncSummary {
    var webImported = 0
    var bridgeImported = 0
    /// 平台显示已提交 → App 自动标记完成的条数
    var completed = 0
    var failed: [String] = []
    var attempted = 0
    var date = Date()

    var totalImported: Int { webImported + bridgeImported }
    var isEmpty: Bool { totalImported == 0 && completed == 0 && failed.isEmpty }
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
                case .success(let remotes):
                    let outcome = AssignmentStore.shared.reconcile(remotes, source: .weizhujiao)
                    summary.webImported += outcome.imported
                    summary.completed += outcome.completed
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: outcome.imported,
                        error: nil,
                        needsLogin: false,
                        debug: "微助教接口：\(remotes.count) 项（新增 \(outcome.imported)，更新 \(outcome.updated)，标记完成 \(outcome.completed)）"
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
                        NotificationManager.shared.notifyNeedsLogin(sourceID: source.id, sourceName: source.name)
                    }
                }
                self.runWebSources(sources, index: index + 1, summary: summary, completion: completion)
            }
            return
        }

        WebCaptureService.shared.capture(
            urlString: source.url,
            sourceID: source.id,
            autoLogin: source.autoLogin
        ) { [weak self] result in
            guard let self else { return }
            var summary = summary
            switch result {
            case .success(let snapshot):
                let outcome = self.importItems(snapshot.items, source: source)
                summary.webImported += outcome.imported
                summary.completed += outcome.completed
                let debug = snapshot.debug?.summary ?? ""
                let title = snapshot.title.isEmpty ? "无标题页面" : snapshot.title
                let reconcileNote = "识别 \(outcome.recognized) 条；对账：新增 \(outcome.imported)，更新 \(outcome.updated)，标记完成 \(outcome.completed)"
                if snapshot.items.isEmpty {
                    summary.failed.append(source.name)
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: 0,
                        error: "没找到作业（\(title)）",
                        needsLogin: false,
                        debug: debug
                    )
                } else if outcome.recognized == 0 {
                    summary.failed.append(source.name)
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: 0,
                        error: "识别到 \(snapshot.items.count) 条候选，但没解析出标题/截止时间",
                        needsLogin: false,
                        debug: debug
                    )
                } else {
                    WebSourceStore.shared.recordSync(
                        source.id,
                        imported: outcome.imported,
                        error: nil,
                        needsLogin: false,
                        debug: debug + "\n" + reconcileNote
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
                    NotificationManager.shared.notifyNeedsLogin(sourceID: source.id, sourceName: source.name)
                }
            }
            self.runWebSources(sources, index: index + 1, summary: summary, completion: completion)
        }
    }

    /// 把网页抓到的条目分成「待办」和「平台上已提交」，分别入库 / 对账标记完成。
    private func importItems(
        _ items: [CapturedItem],
        source: WebSource
    ) -> (imported: Int, parsed: Int, updated: Int, completed: Int, recognized: Int) {
        var remotes: [RemoteAssignment] = []

        for item in items.prefix(80) {
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 4 else { continue }

            if item.remoteStatus.isDoneOnPlatform {
                guard let identity = AssignmentParser.identityWithoutDeadline(from: text) else { continue }
                remotes.append(RemoteAssignment(
                    title: identity.title,
                    course: identity.course,
                    deadline: nil,
                    status: item.remoteStatus,
                    notes: "平台状态：\(item.remoteStatus.displayName)"
                ))
                continue
            }

            let parsed = AssignmentParser.parse(text, defaultSource: source.kind.taskSource)
            if parsed.isEmpty {
                // 平台上没有截止时间的作业：解析器拿不到日期，但这一行明显是作业，照样收。
                if AssignmentParser.looksLikeHomework(text),
                   let identity = AssignmentParser.identityWithoutDeadline(from: text) {
                    remotes.append(RemoteAssignment(
                        title: identity.title,
                        course: identity.course,
                        deadline: nil,
                        status: .pending,
                        notes: "来自 \(source.name) · 无截止日期"
                    ))
                }
                continue
            }
            for assignment in parsed {
                remotes.append(RemoteAssignment(
                    title: assignment.title,
                    course: assignment.course,
                    deadline: assignment.deadline,
                    status: item.remoteStatus == .unknown ? .pending : item.remoteStatus,
                    notes: assignment.notes
                ))
            }
        }

        let outcome = AssignmentStore.shared.reconcile(remotes, source: source.kind.taskSource)
        let parsedCount = remotes.filter { $0.deadline != nil && !$0.status.isDoneOnPlatform }.count
        return (outcome.imported, parsedCount, outcome.updated, outcome.completed, remotes.count)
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
