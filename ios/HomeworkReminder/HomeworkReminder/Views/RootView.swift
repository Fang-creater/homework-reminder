import Foundation
import SwiftUI
import UIKit

/// 根视图：持有当前弹出的页面，处理外部链接、回到前台时重排通知、全局 toast。
struct RootView: View {
    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var toastCenter = ToastCenter()
    @State private var sheet: RootSheet?
    @State private var clipboardHint = false
    @State private var lastClipboardRead = Date.distantPast

    var body: some View {
        ZStack {
            AssignmentListView(
                onSources: { sheet = .sources },
                onSettings: { sheet = .settings },
                onAdd: { sheet = .editor(nil) },
                onPasteImport: { sheet = .paste },
                onSelect: { id in sheet = .detail(id) }
            )

            if clipboardHint {
                VStack {
                    Button {
                        clipboardHint = false
                        sheet = .sources
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Theme.accent)

                            Text("检测到剪贴板里有链接，点这里导入")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(Theme.ink)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Theme.ink3)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.card)
                                .shadow(color: Color.black.opacity(0.10), radius: 10, x: 0, y: 4)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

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
            if phase == .active {
                detectClipboard()
            }
        }
        .onAppear {
            NotificationCoordinator.reschedule()
            SyncCoordinator.shared.syncIfDue()
            detectClipboard()
        }
    }

    /// 只做「是否存在网址」的检测，不读取内容，所以不会弹 iOS 粘贴授权。
    private func detectClipboard() {
        guard UIPasteboard.general.hasStrings else {
            clipboardHint = false
            return
        }
        UIPasteboard.general.detectPatterns(for: [UIPasteboard.DetectionPattern.probableWebURL]) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let patterns):
                    clipboardHint = !patterns.isEmpty
                    if !patterns.isEmpty,
                       settings.autoReadClipboardLink,
                       Date().timeIntervalSince(lastClipboardRead) > 300 {
                        autoReadClipboard()
                    }
                case .failure:
                    clipboardHint = false
                }
            }
        }
    }

    /// 剪贴板里是微助教链接时直接读；其他链接只提示，不默认当成微助教。
    /// 读取内容会触发 iOS 的「允许粘贴」确认，这是系统行为；用户拒绝则什么都不发生。
    private func autoReadClipboard() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        lastClipboardRead = Date()

        if let openid = WeizhujiaoAPI.openid(fromText: text) {
            clipboardHint = false
            readWeizhujiao(openid: openid)
            return
        }

        // 不是微助教链接：不自动读，只提示用户去哪里处理
        clipboardHint = true
        if text.lowercased().contains("smartcourse.hust.edu.cn") {
            toastCenter.show("检测到课程平台链接：到数据源里点「企业微信课程平台」登录后读取")
        } else {
            toastCenter.show("检测到链接，但只有微助教链接能自动读取")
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
        case .paste:
            PasteImportView()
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
        case .weizhujiao(let openid):
            sheet = nil
            readWeizhujiao(openid: openid)
        }
    }

    /// 外部链接（快捷指令/分享）里带的是微助教链接或 openid：直接建数据源 + 调接口读
    private func readWeizhujiao(openid: String) {
        let url = "https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=\(openid)"
        if let existing = WebSourceStore.shared.sources.first(where: {
            $0.kind == .weizhujiao && WeizhujiaoAPI.openid(fromText: $0.url) == openid
        }) {
            var updated = existing
            updated.url = url
            updated.needsLogin = false
            WebSourceStore.shared.update(updated)
        } else {
            WebSourceStore.shared.upsert(WebSource(kind: .weizhujiao, url: url))
        }

        toastCenter.show("正在读取微助教…")
        WeizhujiaoAPI.fetch(openid: openid) { result in
            switch result {
            case .success(let remotes):
                let outcome = store.reconcile(remotes, source: .weizhujiao)
                AppSettings.shared.lastAutoSync = Date()
                NotificationCoordinator.reschedule()
                toastCenter.show("微助教：新增 \(outcome.imported)，标记完成 \(outcome.completed)")
            case .failure(let error):
                toastCenter.show(error.localizedDescription)
            }
        }
    }

    private func syncMessage(_ summary: SyncSummary) -> String {
        if !summary.failed.isEmpty {
            let needsLogin = WebSourceStore.shared.sources.contains { $0.needsLogin }
            return needsLogin
                ? "部分数据源需要重新登录，点右上角「数据源」处理"
                : "有数据源没读成功，点右上角「数据源」看原因"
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
    case paste

    var id: String {
        switch self {
        case .detail(let id): return "detail.\(id.uuidString)"
        case .editor(let id): return "editor.\(id?.uuidString ?? "new")"
        case .sources: return "sources"
        case .settings: return "settings"
        case .paste: return "paste"
        }
    }
}
