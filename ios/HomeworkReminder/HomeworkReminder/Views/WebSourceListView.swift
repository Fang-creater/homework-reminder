import Foundation
import SwiftUI

/// 网页数据源列表（sheet）：自动读取开关、数据源管理、立即读取。
struct WebSourceListView: View {
    private enum SourceSheet: Identifiable {
        case login(WebSource)
        case editor(WebSource?)

        var id: String {
            switch self {
            case .login(let source): return "login.\(source.id.uuidString)"
            case .editor(let source): return "editor.\(source?.id.uuidString ?? "new")"
            }
        }
    }

    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var toastCenter: ToastCenter
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var sourceStore = WebSourceStore.shared
    @ObservedObject private var sync = SyncCoordinator.shared

    @State private var sheet: SourceSheet?
    @State private var showPasteImport = false
    @State private var showLinkHelp = false
    @State private var showScreenshotImport = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    introBar
                    pasteWeizhujiaoCard
                    autoSyncCard
                    sourcesSection
                    bridgeCard
                    screenshotCard
                    pasteFallback
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }

            bottomBar
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .overlay {
            ToastOverlay()
        }
        .sheet(item: $sheet) { item in
            sheetContent(for: item)
                .environmentObject(toastCenter)
        }
        .onChange(of: settings.autoSyncIntervalHours) { _ in
            BackgroundSync.scheduleNext()
        }
        .onChange(of: settings.autoSyncEnabled) { isOn in
            if isOn {
                SyncCoordinator.shared.syncIfDue()
                BackgroundSync.scheduleNext()
            }
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        HStack {
            Text("数据源")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(Theme.ink)

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("完成")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    // MARK: - 顶部说明

    private var introBar: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(Theme.accent)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("登录一次，之后每 \(settings.autoSyncIntervalHours) 小时自动读取")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Text("登录状态只保存在本机的网页数据里，不会上传账号密码。")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.accent.opacity(0.08))
        )
    }

    // MARK: - 自动读取

    private var autoSyncCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $settings.autoSyncEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("自动读取")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(Theme.ink)
                        Text("打开 App 时检查，到期就在后台读取一次")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)

                if settings.autoSyncEnabled {
                    HStack(spacing: 8) {
                        intervalOption(6)
                        intervalOption(12)
                        intervalOption(24)
                    }
                }

                Text(autoSyncStatusText)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func intervalOption(_ hours: Int) -> some View {
        let selected = settings.autoSyncIntervalHours == hours
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                settings.autoSyncIntervalHours = hours
            }
        } label: {
            Text("\(hours) 小时")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(selected ? Theme.accent : Theme.ink2)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(selected ? Theme.accent.opacity(0.10) : Theme.bg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var autoSyncStatusText: String {
        if let last = settings.lastAutoSync {
            return "上次读取：\(Formatting.deadlineText(last))"
        }
        return "还没自动读取过，登录数据源后到点会自动读取"
    }

    // MARK: - 数据源列表

    @ViewBuilder
    private var sourcesSection: some View {
        if sourceStore.sources.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionHeader(title: "数据源")
                    Spacer()
                    Text("\(sourceStore.sources.count) 个")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink3)
                }
                .padding(.horizontal, 2)

                ForEach(sourceStore.sources) { source in
                    sourceRow(source)
                }
            }
        }
    }

    private func sourceRow(_ source: WebSource) -> some View {
        Card {
            HStack(spacing: 10) {
                Button {
                    openLogin(source)
                } label: {
                    HStack(spacing: 10) {
                        iconTile(source.kind)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(source.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Theme.ink)
                                .lineLimit(1)

                            Text(source.statusText)
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundColor(statusColor(source))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Theme.ink3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    sheet = .editor(source)
                } label: {
                    Text("编辑")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.ink2)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule(style: .continuous).fill(Theme.bg))
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑数据源")

                Toggle(isOn: enabledBinding(source)) {
                    EmptyView()
                }
                .labelsHidden()
                .tint(Theme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    private func iconTile(_ kind: WebSourceKind) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(kind.taskSource.chipBackground)
            .frame(width: 38, height: 38)
            .overlay(
                Image(systemName: kind.symbolName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(kind.taskSource.chipForeground)
            )
    }

    private func statusColor(_ source: WebSource) -> Color {
        if source.needsLogin { return Theme.warn }
        if let error = source.lastError, !error.isEmpty { return Theme.danger }
        return source.enabled ? Theme.ink2 : Theme.ink3
    }

    private func enabledBinding(_ source: WebSource) -> Binding<Bool> {
        Binding(
            get: {
                sourceStore.sources.first(where: { $0.id == source.id })?.enabled ?? source.enabled
            },
            set: { newValue in
                sourceStore.setEnabled(source.id, enabled: newValue)
            }
        )
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "globe")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(Theme.ink3)
                .padding(.bottom, 2)

            Text("还没有数据源")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.ink)

            Text("加上微助教、企业微信课程平台或任意作业网页，登录一次后就能定时自动读取。")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Theme.ink2)
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            Button {
                sheet = .editor(nil)
            } label: {
                Text("添加数据源")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
    }

    // MARK: - 微助教：粘贴链接直接读

    private var pasteWeizhujiaoCard: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.accent)

                    Text("微助教：复制链接后点这里")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.ink)

                    Spacer()

                    Button {
                        showLinkHelp = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.ink3)
                    }
                    .buttonStyle(.plain)
                }

                Text("微信里打开微助教（「我的作业」或「天天快答」等任意页面）→ 右上角 ··· → 复制链接；回来点下面的按钮，App 会直接调接口读取（不用打开网页）。")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    handlePastedWeizhujiao(text)
                }
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .controlSize(.large)

                Toggle(isOn: Binding(
                    get: { settings.autoReadClipboardLink },
                    set: { settings.autoReadClipboardLink = $0 }
                )) {
                    Text("复制链接后打开 App 自动读取")
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }
                .tint(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func handlePastedWeizhujiao(_ text: String) {
        guard let openid = WeizhujiaoAPI.openid(fromText: text) else {
            toastCenter.show("没找到微助教链接或 openid")
            return
        }
        let url = firstWeizhujiaoURL(in: text)
            ?? "https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=\(openid)"
        if let existing = sourceStore.sources.first(where: { $0.kind == .weizhujiao }) {
            var updated = existing
            updated.url = url
            updated.needsLogin = false
            sourceStore.update(updated)
            readWeizhujiao(updated)
        } else {
            let created = WebSource(kind: .weizhujiao, url: url)
            sourceStore.add(created)
            readWeizhujiao(created)
        }
    }

    private func firstWeizhujiaoURL(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"https?://[^\s，,。；;、）)】]+"#) else { return nil }
        let nsText = text as NSString
        for match in regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length)) {
            let candidate = nsText.substring(with: match.range)
            if candidate.contains("teachermate") && candidate.contains("openid=") {
                return candidate
            }
        }
        return nil
    }

    // MARK: - 微助教：截图识别（手机免链接）

    private var screenshotCard: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.accent)

                    Text("备用：截图识别（手动）")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.ink)
                }

                Text("不想登录网页版时再用：在微助教里截图作业页（可多张），选图后 App 用系统 OCR 识别标题和截止时间。")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    showScreenshotImport = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus")
                        Text("选择截图识别")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.accent)
                    )
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 电脑采集器

    private var bridgeCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $settings.bridgeEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("电脑采集器（可选，需要电脑）")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(Theme.ink)
                        Text("作用：电脑开着时，由电脑每 12 小时去读平台，App 只负责同步和提醒。企业微信 / 微助教在手机上打不开时用它。")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)

                if settings.bridgeEnabled {
                    Text("用法：① 电脑装 Python + Playwright；② 跑 collector.py --login 登录一次；③ 跑 collector.py --watch 和 serve.py；④ 把打印的地址填在上面。")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(Theme.ink3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)

                    TextField("http://192.168.1.10:8787/duesoon", text: $settings.bridgeURL)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(Theme.ink)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Theme.bg)
                        )

                    Text(bridgeStatusText)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var bridgeStatusText: String {
        guard let last = settings.lastBridgeSync else {
            return "尚未同步过；点下面「立即读取」会一起同步"
        }
        return "上次同步：\(Formatting.deadlineText(last))"
    }

    // MARK: - 备用：粘贴导入

    private var pasteFallback: some View {
        Button {
            showPasteImport = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.ink2)

                Text("备用：粘贴作业消息导入")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(Theme.ink2)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.ink3)
            }
            .padding(.horizontal, 4)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPasteImport) {
            ImportView()
                .environmentObject(toastCenter)
        }
        .sheet(isPresented: $showScreenshotImport) {
            ScreenshotImportView()
                .environmentObject(store)
                .environmentObject(settings)
                .environmentObject(toastCenter)
        }
        .alert("怎么拿到微助教链接？", isPresented: $showLinkHelp) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("""
            ① 微信里打开微助教（我的作业 / 天天快答 / 任意页面），右上角 ··· → 复制链接
            ② 或 ··· → 在浏览器打开，再从 Safari 地址栏复制 / 分享到「作业提醒」
            ③ 小程序里没有链接：改用公众号入口，或在电脑微信里复制
            ④ 只拿到 32 位 openid 也行，直接粘贴即可
            """)
        }
    }

    // MARK: - 底部

    private var canSyncNow: Bool {
        !sync.isSyncing && !sourceStore.enabledSources.isEmpty
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Button(action: startSync) {
                HStack(spacing: 8) {
                    if sync.isSyncing {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.white)
                    }
                    Text(sync.isSyncing ? "读取中…" : "立即读取")
                }
            }
            .buttonStyle(PrimaryButtonStyle(fill: canSyncNow ? Theme.accent : Theme.ink3))
            .disabled(!canSyncNow)

            Button {
                sheet = .editor(nil)
            } label: {
                Text("添加数据源")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(Theme.bg)
        .overlay(alignment: .top) {
            HairlineDivider()
        }
    }

    // MARK: - 动作

    private func openLogin(_ source: WebSource) {
        // 微助教走接口，不需要打开网页登录
        if source.kind == .weizhujiao {
            readWeizhujiao(source)
            return
        }
        let hasURL = !source.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSuggested = !source.kind.suggestedURL.isEmpty
        if hasURL || hasSuggested {
            sheet = .login(source)
        } else {
            // 还没有地址，先去编辑。
            sheet = .editor(source)
        }
    }

    private func readWeizhujiao(_ source: WebSource) {
        guard let openid = WeizhujiaoAPI.openid(from: source.url) else {
            toastCenter.show("先粘贴带 openid 的微助教学生端链接")
            sheet = .editor(source)
            return
        }
        toastCenter.show("正在读取微助教…")
        WeizhujiaoAPI.fetch(openid: openid) { result in
            switch result {
            case .success(let remotes):
                let outcome = AssignmentStore.shared.reconcile(remotes, source: .weizhujiao)
                sourceStore.recordSync(
                    source.id,
                    imported: outcome.imported,
                    error: nil,
                    needsLogin: false,
                    debug: "微助教接口：\(remotes.count) 项（新增 \(outcome.imported)，更新 \(outcome.updated)，标记完成 \(outcome.completed)）"
                )
                settings.lastAutoSync = Date()
                NotificationCoordinator.reschedule()
                toastCenter.show(syncMessage(imported: outcome.imported, completed: outcome.completed))
            case .failure(let error):
                let expired: Bool
                if case .expired = error { expired = true } else { expired = false }
                sourceStore.recordSync(
                    source.id,
                    imported: 0,
                    error: error.localizedDescription,
                    needsLogin: expired
                )
                toastCenter.show(expired ? "微助教链接已过期，请重新复制学生端链接" : error.localizedDescription)
            }
        }
    }

    private func syncMessage(imported: Int, completed: Int) -> String {
        if imported > 0 && completed > 0 { return "新增 \(imported) 项，标记完成 \(completed) 项" }
        if imported > 0 { return "已导入 \(imported) 项" }
        if completed > 0 { return "平台已交的 \(completed) 项已自动标记完成" }
        return "没有新作业"
    }

    private func startSync() {
        guard !sync.isSyncing else { return }
        SyncCoordinator.shared.syncNow { summary in
            toastCenter.show(syncMessage(summary))
        }
    }

    private func syncMessage(_ summary: SyncSummary) -> String {
        if !summary.failed.isEmpty {
            return "部分数据源需要重新登录"
        }
        if summary.totalImported > 0 && summary.completed > 0 {
            return "新增 \(summary.totalImported) 项，标记完成 \(summary.completed) 项"
        }
        if summary.totalImported > 0 {
            return "已同步 \(summary.totalImported) 项"
        }
        if summary.completed > 0 {
            return "平台已交的 \(summary.completed) 项已自动标记完成"
        }
        return "没有新作业"
    }

    @ViewBuilder
    private func sheetContent(for item: SourceSheet) -> some View {
        switch item {
        case .login(let source):
            WebLoginView(source: source)
        case .editor(let source):
            WebSourceEditorView(mode: editorMode(for: source))
        }
    }

    private func editorMode(for source: WebSource?) -> WebSourceEditorView.Mode {
        guard let source else { return .create }
        return .edit(source)
    }
}
