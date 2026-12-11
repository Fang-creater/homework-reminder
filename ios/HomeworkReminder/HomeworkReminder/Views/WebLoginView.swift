import Foundation
import SwiftUI
import WebKit

/// 数据源登录 + 手动采集当前页面（sheet）。
struct WebLoginView: View {
    let source: WebSource

    private struct CapturePreview: Identifiable {
        let id = UUID()
        let url: String
        let items: [ParsedAssignment]
    }

    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var toastCenter: ToastCenter
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var sourceStore = WebSourceStore.shared
    @StateObject private var model = WebViewModel()

    @State private var isCapturing = false
    @State private var errorMessage: String?
    @State private var preview: CapturePreview?
    @State private var didImport = false
    @State private var showDiagnostics = false
    @State private var diagnosticsText = ""
    @State private var diagnosticsSummary = ""

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            // WebView 保持结构稳定，提示条用 overlay，避免重建网页视图。
            WebViewContainer(webView: model.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.card)
                .overlay(alignment: .top) {
                    if let errorMessage {
                        errorBar(errorMessage)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .overlay {
            ToastOverlay()
        }
        .onAppear(perform: startIfNeeded)
        .alert("没找到作业", isPresented: $showDiagnostics) {
            Button("复制诊断信息") {
                UIPasteboard.general.string = diagnosticsText
                toastCenter.show("诊断信息已复制")
            }
            Button("好", role: .cancel) {}
        } message: {
            Text(diagnosticsSummary.isEmpty
                 ? "确认已经登录，并且停留在「我的作业 / 作业列表」页面，再点「读取这一页」。"
                 : diagnosticsSummary)
        }
        .sheet(item: $preview, onDismiss: handlePreviewDismiss) { item in
            CapturePreviewSheet(items: item.items) {
                importPreview(item)
            }
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        ZStack {
            Text(source.name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, 92)

            HStack {
                Button {
                    dismiss()
                } label: {
                    Text("关闭")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: captureCurrentPage) {
                    HStack(spacing: 6) {
                        if isCapturing {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(isCapturing ? "读取中…" : "读取这一页")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(isCapturing ? Theme.ink3 : Theme.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isCapturing)
            }
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private func errorBar(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.warn)

            Text(message)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundColor(Theme.warn)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warn.opacity(0.10))
    }

    // MARK: - 起始地址

    private var startURL: String {
        let trimmed = source.url.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? source.kind.suggestedURL : trimmed
    }

    private func startIfNeeded() {
        if startURL.isEmpty {
            errorMessage = "这个数据源还没有网址，先返回编辑一下"
            return
        }
        model.loadIfNeeded(startURL)
    }

    // MARK: - 读取当前页

    private func captureCurrentPage() {
        guard !isCapturing else { return }

        // 微助教有稳定的学生端接口：直接调接口，不依赖网页渲染
        let openid = WeizhujiaoAPI.openid(from: source.url)
            ?? WeizhujiaoAPI.openid(from: model.webView.url?.absoluteString ?? "")
        if source.kind == .weizhujiao, let openid {
            captureWeizhujiao(openid: openid)
            return
        }

        isCapturing = true
        errorMessage = nil

        WebCaptureService.extract(from: model.webView) { result in
            isCapturing = false
            switch result {
            case .success(let snapshot):
                handleCapture(snapshot)
            case .failure(let error):
                failCapture(nil, reason: error.localizedDescription)
            }
        }
    }

    /// 微助教学生端接口读取（openid 放在请求头，不经过网页）
    private func captureWeizhujiao(openid: String) {
        isCapturing = true
        errorMessage = nil
        WeizhujiaoAPI.fetch(openid: openid) { result in
            isCapturing = false
            switch result {
            case .success(let assignments):
                let imported = store.importAssignments(assignments)
                sourceStore.recordSync(
                    source.id,
                    imported: imported,
                    error: nil,
                    needsLogin: false,
                    debug: "微助教接口：读到 \(assignments.count) 项待办"
                )
                settings.lastAutoSync = Date()
                toastCenter.show(imported > 0
                                 ? "微助教：已导入 \(imported) 项"
                                 : "微助教：没有新的待办作业")
                dismiss()
            case .failure(let error):
                if case .expired = error {
                    sourceStore.recordSync(source.id, imported: 0, error: "微助教链接已过期", needsLogin: true)
                    failCapture(nil, reason: "微助教链接已过期：回到微信「微助教 → 我的作业」重新复制学生端链接（带 openid），粘贴到数据源里再读。")
                } else {
                    failCapture(nil, reason: error.localizedDescription)
                }
            }
        }
    }

    private func handleCapture(_ snapshot: WebPageSnapshot) {
        let parsed = parseItems(snapshot.items)
        guard !parsed.isEmpty else {
            let reason = snapshot.items.isEmpty
                ? nil
                : "页面里有 \(snapshot.items.count) 条候选，但没解析出截止时间"
            failCapture(snapshot, reason: reason)
            return
        }
        let currentURL = model.webView.url?.absoluteString ?? snapshot.url
        preview = CapturePreview(url: currentURL, items: parsed)
    }

    private func parseItems(_ items: [CapturedItem]) -> [ParsedAssignment] {
        var results: [ParsedAssignment] = []
        for item in items.prefix(80) {
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 4 else { continue }
            results.append(contentsOf: AssignmentParser.parse(text, defaultSource: source.kind.taskSource))
        }
        return results
    }

    private func failCapture(_ snapshot: WebPageSnapshot?, reason: String?) {
        let message = reason ?? "没找到作业，确认已经登录并打开「我的作业/作业列表」页面"
        errorMessage = message

        let full = snapshot?.debug?.summary ?? ""
        diagnosticsText = full.isEmpty ? message : full
        let compact = snapshot?.debug?.compactSummary ?? ""
        if !compact.isEmpty {
            diagnosticsSummary = "\(message)\n\(compact)\n（点「复制诊断信息」，把详细信息发我）"
        } else {
            diagnosticsSummary = message
        }

        if let snapshot, !snapshot.items.isEmpty {
            sourceStore.recordSync(source.id, imported: 0, error: message, needsLogin: false, debug: full)
        } else if !full.isEmpty {
            sourceStore.recordSync(source.id, imported: 0, error: "没找到作业", needsLogin: false, debug: full)
        } else {
            sourceStore.recordSync(source.id, imported: 0, error: message, needsLogin: false)
        }
        showDiagnostics = true
    }

    // MARK: - 导入

    private func importPreview(_ item: CapturePreview) {
        let assignments = item.items.map { $0.makeAssignment(reminders: settings.defaultReminders) }
        let imported = store.importAssignments(assignments)

        var updated = sourceStore.sources.first(where: { $0.id == source.id }) ?? source
        let currentURL = item.url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !currentURL.isEmpty {
            updated.url = currentURL
        }
        sourceStore.update(updated)
        sourceStore.recordSync(source.id, imported: imported, error: nil, needsLogin: false)
        settings.lastAutoSync = Date()

        didImport = true
        toastCenter.show(imported > 0 ? "已导入 \(imported) 项" : "没有新作业")
    }

    private func handlePreviewDismiss() {
        guard didImport else { return }
        didImport = false
        dismiss()
    }
}

// MARK: - WKWebView 承载

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// 持有登录用的 WKWebView，保证能拿到同一个实例执行提取脚本。
final class WebViewModel: NSObject, ObservableObject, WKUIDelegate {
    let webView: WKWebView

    private var didStart = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 390, height: 700),
            configuration: configuration
        )
        super.init()

        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
    }

    func loadIfNeeded(_ urlString: String) {
        guard !didStart else { return }
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return
        }
        didStart = true
        webView.load(URLRequest(url: url))
    }

    /// 页面里 `window.open` / 扫码弹窗时，把新窗口的内容加载在同一页里。
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

// MARK: - 采集预览

private struct CapturePreviewSheet: View {
    let items: [ParsedAssignment]
    let onImport: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("读取到 \(items.count) 项")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Theme.ink)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text("关闭")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 18)
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("确认后导入到作业列表，重复的会自动跳过。")
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundColor(Theme.ink2)

                    Card {
                        VStack(spacing: 0) {
                            ForEach(items) { item in
                                previewRow(item)
                                if item.id != items.last?.id {
                                    HairlineDivider().padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }

            Button {
                onImport()
                dismiss()
            } label: {
                Text("导入 \(items.count) 项")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .background(Theme.bg)
            .overlay(alignment: .top) {
                HairlineDivider()
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func previewRow(_ item: ParsedAssignment) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Theme.ink)
                .lineLimit(1)

            HStack(spacing: 6) {
                SourceChip(source: item.source)

                Text(Formatting.deadlineText(item.deadline))
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(Theme.ink2)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
