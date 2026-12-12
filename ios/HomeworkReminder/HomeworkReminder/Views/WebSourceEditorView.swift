import Foundation
import SwiftUI

/// 添加 / 编辑网页数据源（sheet）。
struct WebSourceEditorView: View {
    enum Mode {
        case create
        case edit(WebSource)
    }

    let mode: Mode

    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var sourceStore = WebSourceStore.shared

    @State private var kind: WebSourceKind
    @State private var url: String
    @State private var username = ""
    @State private var password = ""
    @State private var autoLogin = false
    @State private var showDeleteConfirm = false

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .create:
            _kind = State(initialValue: .weizhujiao)
            _url = State(initialValue: "")
        case .edit(let source):
            _kind = State(initialValue: source.kind)
            _url = State(initialValue: source.url)
            let credential = CredentialVault.shared.credential(for: source.id)
            _username = State(initialValue: credential?.username ?? "")
            _password = State(initialValue: credential?.password ?? "")
            _autoLogin = State(initialValue: source.autoLogin)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    kindCard
                    urlCard
                    hintCard
                    if kind == .wecom {
                        credentialCard
                    }

                    if case .edit = mode {
                        deleteButton
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }

            bottomBar
        }
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .alert("删除这个数据源？", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                deleteSource()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不会再自动读取它，已经导入的作业不受影响。")
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.ink)

            HStack {
                Button {
                    dismiss()
                } label: {
                    Text("取消")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var title: String {
        if case .edit = mode {
            return "编辑数据源"
        }
        return "添加数据源"
    }

    // MARK: - 类型

    private var kindCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("类型")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink2)

                if case .edit = mode {
                    // 编辑时类型固定：点哪个数据源，就只显示它的类型，不能在这里切换
                    HStack(spacing: 8) {
                        Text(kind.displayName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(kind.taskSource.chipForeground)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(kind.taskSource.chipBackground)
                            )

                        Spacer()

                        Text("创建后不可更改")
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundColor(Theme.ink3)
                    }
                } else {
                    HStack(spacing: 8) {
                        ForEach(createKinds) { item in
                            kindChip(item)
                        }
                    }

                    Text("微助教：粘贴带 openid 的链接（或直接粘贴 32 位 openid），保存后点这一行就会直接读作业。")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(Theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 新建时三种类型都放在这里，统一入口。
    private var createKinds: [WebSourceKind] {
        WebSourceKind.allCases
    }

    private func kindChip(_ item: WebSourceKind) -> some View {
        let selected = kind == item
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectKind(item)
            }
        } label: {
            Text(shortName(item))
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(selected ? .white : item.taskSource.chipForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? item.taskSource.chipForeground : item.taskSource.chipBackground)
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func shortName(_ kind: WebSourceKind) -> String {
        switch kind {
        case .weizhujiao: return "微助教"
        case .wecom: return "企业微信"
        case .custom: return "自定义"
        }
    }

    private func selectKind(_ newKind: WebSourceKind) {
        let previous = kind
        kind = newKind
        let current = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty || current == previous.suggestedURL {
            url = newKind == .weizhujiao ? "" : newKind.suggestedURL
        }
    }

    // MARK: - 地址

    private var urlCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("网页地址")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink2)

                HStack(spacing: 10) {
                    TextField("https://", text: $url)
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

                    PasteButton(payloadType: String.self) { strings in
                        guard let pasted = strings.first else { return }
                        let cleaned = normalizedInput(pasted)
                        guard !cleaned.isEmpty else { return }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            url = cleaned
                        }
                    }
                    .buttonBorderShape(.roundedRectangle(radius: 10))
                    .controlSize(.large)
                }

                if !trimmedURL.isEmpty && !isURLValid {
                    Text("请输入以 http:// 或 https:// 开头的完整链接")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.danger)
                } else if kind == .weizhujiao && WeizhujiaoAPI.openid(fromText: trimmedURL) == nil {
                    Text("微助教：粘贴带 openid 的链接，或直接粘贴 32 位 openid（在微信「我的作业 / 天天快答」里复制）")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.warn)
                        .fixedSize(horizontal: false, vertical: true)
                } else if trimmedURL.isEmpty {
                    Text(kind == .weizhujiao
                         ? "把微信里复制的微助教链接粘贴到这里"
                         : "可以填登录页，也可以直接填作业列表页")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var trimmedURL: String {
        url.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isURLValid: Bool {
        guard let candidate = URL(string: trimmedURL),
              let scheme = candidate.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = candidate.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    /// 微助教：把「链接 / 夹带文字的链接 / 裸 openid」统一成学生端链接。
    private func normalizedInput(_ raw: String) -> String {
        if kind == .weizhujiao, let openid = WeizhujiaoAPI.openid(fromText: raw) {
            return "https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=\(openid)"
        }
        return sanitizedURL(raw)
    }

    /// 微助教必须有 openid 才能保存；其他类型是普通 URL 校验。
    private var canSave: Bool {
        if kind == .weizhujiao {
            return WeizhujiaoAPI.openid(fromText: trimmedURL) != nil
        }
        return isURLValid
    }

    /// 分享过来的文本可能带说明文字，尽量截出里面的链接。
    private func sanitizedURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.range(of: "http") else { return trimmed }
        let tail = trimmed[start.lowerBound...]
        let end = tail.firstIndex(where: { $0.isWhitespace }) ?? tail.endIndex
        return String(tail[..<end])
    }

    // MARK: - 说明

    private var hintCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.ink2)
                .padding(.top, 1)

            Text(kind.loginHint)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundColor(Theme.ink2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.ink3.opacity(0.14))
        )
    }

    // MARK: - 自动登录（课程平台）

    private var credentialCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("自动登录（可选）")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink2)

                TextField("学号 / 人员编号", text: $username)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.bg)
                    )

                SecureField("密码", text: $password)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.bg)
                    )

                Toggle(isOn: $autoLogin) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("自动识别验证码并登录")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(Theme.ink)
                        Text("失败时会停在登录页，你只需要手动输入验证码。")
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)

                Text("账号密码只保存在本机 Keychain，不上传；不填则只自动填写、不自动提交。")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 删除

    private var deleteButton: some View {
        Button {
            showDeleteConfirm = true
        } label: {
            HStack {
                Spacer()
                Text("删除数据源")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Theme.danger)
                Spacer()
            }
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 底部

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Button(action: save) {
                Text("保存")
            }
            .buttonStyle(PrimaryButtonStyle(fill: canSave ? Theme.accent : Theme.ink3))
            .disabled(!canSave)
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 10)
            .padding(.bottom, 10)
        }
        .background(Theme.bg)
        .overlay(alignment: .top) {
            HairlineDivider()
        }
    }

    // MARK: - 动作

    private func save() {
        guard canSave else { return }
        let finalURL = normalizedInput(trimmedURL)
        let sourceID: UUID

        switch mode {
        case .create:
            let stored = sourceStore.upsert(WebSource(kind: kind, url: finalURL))
            sourceID = stored.id
        case .edit(let source):
            var updated = source
            updated.url = finalURL
            updated.autoLoginEnabled = source.kind == .wecom ? autoLogin : nil
            if updated.name == source.kind.displayName {
                updated.name = source.kind.displayName
            }
            sourceStore.update(updated)
            sourceID = source.id
        }

        let newUsername = username.trimmingCharacters(in: .whitespaces)
        let previous = CredentialVault.shared.credential(for: sourceID)

        if kind == .wecom, !newUsername.isEmpty, !password.isEmpty {
            CredentialVault.shared.save(
                CredentialVault.Credential(username: newUsername, password: password),
                for: sourceID
            )

            // 账号密码变了：必须把旧账号的登录态清掉，否则 CAS 会直接复用旧会话，
            // 抓到的还是上一个账号的作业。
            let changed = previous?.username != newUsername || previous?.password != password
            if changed {
                CookieVault.shared.clearCookies(containing: Self.platformDomains)
                markNeedsLogin(sourceID)
            }
        } else {
            CredentialVault.shared.delete(for: sourceID)
            if previous != nil {
                CookieVault.shared.clearCookies(containing: Self.platformDomains)
                markNeedsLogin(sourceID)
            }
        }

        dismiss()
    }

    private static let platformDomains = ["pass.hust.edu.cn", "smartcourse.hust.edu.cn"]

    private func markNeedsLogin(_ id: UUID) {
        guard var updated = sourceStore.sources.first(where: { $0.id == id }) else { return }
        updated.needsLogin = true
        updated.lastError = nil
        updated.lastDebugText = nil
        sourceStore.update(updated)
    }

    private func deleteSource() {
        guard case .edit(let source) = mode else { return }
        CredentialVault.shared.delete(for: source.id)
        sourceStore.delete(id: source.id)
        dismiss()
    }
}
