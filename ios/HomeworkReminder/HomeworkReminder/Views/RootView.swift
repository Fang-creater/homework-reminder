import Foundation
import SwiftUI

/// 根视图：持有当前弹出的页面，处理外部链接、回到前台时重排通知、全局 toast。
struct RootView: View {
    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var toastCenter = ToastCenter()
    @State private var sheet: RootSheet?

    var body: some View {
        ZStack {
            AssignmentListView(
                onSources: { sheet = .sources },
                onSettings: { sheet = .settings },
                onAdd: { sheet = .editor(nil) },
                onSelect: { id in sheet = .detail(id) }
            )

            ToastOverlay()
        }
        .environmentObject(toastCenter)
        .preferredColorScheme(.light)
        .sheet(item: $sheet) { current in
            sheetContent(for: current)
                .environmentObject(toastCenter)
        }
        .onOpenURL(perform: handleDeepLink)
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                NotificationCoordinator.reschedule()
                SyncCoordinator.shared.syncIfDue()
                BackgroundSync.scheduleNext()
            } else if phase == .background {
                // 退到后台时把网页登录 Cookie 存下来，下次启动继续用
                CookieVault.shared.snapshot()
            }
        }
        .onAppear {
            NotificationCoordinator.reschedule()
            SyncCoordinator.shared.syncIfDue()
        }
    }

    // MARK: - Sheet 内容

    @ViewBuilder
    private func sheetContent(for sheet: RootSheet) -> some View {
        switch sheet {
        case .detail(let id):
            AssignmentDetailView(assignmentID: id)
        case .editor(let id):
            AssignmentEditorView(
                mode: editorMode(for: id),
                defaultReminders: settings.defaultReminders
            )
        case .sources:
            WebSourceListView()
        case .settings:
            SettingsView()
        }
    }

    private func editorMode(for id: UUID?) -> AssignmentEditorView.Mode {
        guard let id, let assignment = store.assignment(id: id) else { return .create }
        return .edit(assignment)
    }

    // MARK: - 外部链接

    private func handleDeepLink(_ url: URL) {
        guard let route = DeepLinkRouter.handle(url, store: store, settings: settings) else { return }
        switch route {
        case .imported(let count):
            sheet = nil
            toastCenter.show(count > 0 ? "已导入 \(count) 项" : "没有新的作业可导入")
        case .add:
            sheet = .editor(nil)
        case .home:
            sheet = nil
        case .sync:
            sheet = nil
            SyncCoordinator.shared.syncNow { summary in
                toastCenter.show(syncMessage(summary))
            }
        }
    }

    private func syncMessage(_ summary: SyncSummary) -> String {
        if !summary.failed.isEmpty {
            return "部分数据源没读成功，点右上角「数据源」看看是否需要重新登录"
        }
        if summary.totalImported > 0 && summary.completed > 0 {
            return "新增 \(summary.totalImported) 项，标记完成 \(summary.completed) 项"
        }
        if summary.totalImported > 0 {
            return "已同步 \(summary.totalImported) 项作业"
        }
        if summary.completed > 0 {
            return "平台已交的 \(summary.completed) 项已自动标记完成"
        }
        return "同步完成，没有新作业"
    }
}

// MARK: - 当前弹出的页面

private enum RootSheet: Identifiable {
    case detail(UUID)
    case editor(UUID?)
    case sources
    case settings

    var id: String {
        switch self {
        case .detail(let id): return "detail.\(id.uuidString)"
        case .editor(let id): return "editor.\(id?.uuidString ?? "new")"
        case .sources: return "sources"
        case .settings: return "settings"
        }
    }
}
