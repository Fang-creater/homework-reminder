import Foundation

/// 网页数据源的类型。预置两种（微助教 / 企业微信课程平台），也允许自定义。
enum WebSourceKind: String, Codable, CaseIterable, Identifiable {
    case weizhujiao
    case wecom
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .weizhujiao: return "微助教"
        case .wecom: return "企业微信课程平台"
        case .custom: return "自定义网页"
        }
    }

    /// 抓到的作业算作哪个来源
    var taskSource: TaskSource {
        switch self {
        case .weizhujiao: return .weizhujiao
        case .wecom: return .wecom
        case .custom: return .personal
        }
    }

    var symbolName: String {
        switch self {
        case .weizhujiao: return "graduationcap.fill"
        case .wecom: return "building.2.fill"
        case .custom: return "globe"
        }
    }

    /// 建议的起始页面（登录页或作业列表页），用户可改。
    var suggestedURL: String {
        switch self {
        case .weizhujiao: return "https://v18.teachermate.cn/wechat-pro-ssr/student/homework"
        case .wecom: return "https://smartcourse.hust.edu.cn/mooc-smartcourse/mooc-ans/mooc2/work/all-task"
        case .custom: return ""
        }
    }

    var loginHint: String {
        switch self {
        case .weizhujiao:
            return "微助教任意微信页面都行（「我的作业」「天天快答」等）：右上角 ··· → 复制链接，回到数据源页点「添加数据源」→ 选微助教 → 粘贴。\nApp 直接从链接里取 openid 调接口读作业，不需要打开网页。\nopenid 会过期（几小时到一天），过期后重新复制一次；别在微信里反复点链接，重新点会让旧 openid 立即失效。\n（iOS 第三方 App 无法直接拿微信公众号的登录授权，复制链接是最省事、也是唯一稳定的方式；有电脑可用电脑采集器。）"
        case .wecom:
            return "学在华科大课程平台：先在这里用统一身份认证登录一次，再进入「作业 → 全部作业」列表页，然后点「读取这一页」。\n登录态会保存（含会话 Cookie），App 重启后自动恢复；万一过期，点进数据源重新登录一次。"
        case .custom:
            return "任何能显示作业列表的网页都可以。登录一次后，App 会按设定的间隔自动打开并读取。"
        }
    }
}

/// 一个「网页数据源」：登录一次，之后定时读取。
struct WebSource: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: WebSourceKind
    var name: String
    var url: String
    var enabled: Bool
    var lastSync: Date?
    var lastImported: Int
    var lastError: String?
    /// 最近一次抓取的诊断信息（页面文字数 / 抓到的接口数 / 页面开头），排查「没找到作业」用。
    var lastDebugText: String?
    var needsLogin: Bool
    var createdAt: Date
    /// 是否允许用保存的账号密码 + 验证码识别自动登录（仅课程平台这类需要登录的网页）
    var autoLoginEnabled: Bool?

    var autoLogin: Bool { autoLoginEnabled ?? false }

    init(
        id: UUID = UUID(),
        kind: WebSourceKind,
        name: String? = nil,
        url: String,
        enabled: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.displayName
        self.url = url
        self.enabled = enabled
        self.lastSync = nil
        self.lastImported = 0
        self.lastError = nil
        self.lastDebugText = nil
        self.needsLogin = false
        self.createdAt = Date()
        self.autoLoginEnabled = nil
    }

    var statusText: String {
        if needsLogin { return "需要登录" }
        if let error = lastError, !error.isEmpty { return error }
        guard let lastSync else { return "还没读取过" }
        return "上次读取：\(Formatting.deadlineText(lastSync, now: Date()))"
    }
}

/// 数据源列表，存本地 JSON。
final class WebSourceStore: ObservableObject {
    static let shared = WebSourceStore()

    @Published private(set) var sources: [WebSource] = []
    var onChange: (() -> Void)?

    private let fileURL: URL
    private var isLoading = false

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = base.appendingPathComponent("HomeworkReminder", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("web-sources.json")
        load()
    }

    var enabledSources: [WebSource] {
        sources.filter { $0.enabled }
    }

    func add(_ source: WebSource) {
        sources.append(source)
        commit()
    }

    /// 新增或合并：同一平台 + 同一链接/同一 openid 视为同一个数据源，避免重复条目。
    @discardableResult
    func upsert(_ source: WebSource) -> WebSource {
        if let index = sources.firstIndex(where: { sameIdentity($0, source) }) {
            var merged = sources[index]
            merged.url = source.url
            merged.name = source.name
            merged.enabled = true
            merged.needsLogin = false
            merged.lastError = nil
            sources[index] = merged
            commit()
            return merged
        }
        sources.append(source)
        commit()
        return source
    }

    /// 两个数据源是否指向同一个东西：微助教按 openid，其他按 URL。
    private func sameIdentity(_ left: WebSource, _ right: WebSource) -> Bool {
        guard left.kind == right.kind else { return false }
        if left.kind == .weizhujiao {
            let leftOpenid = WeizhujiaoAPI.openid(fromText: left.url)
            let rightOpenid = WeizhujiaoAPI.openid(fromText: right.url)
            if let leftOpenid, let rightOpenid {
                return leftOpenid == rightOpenid
            }
        }
        let leftURL = left.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let rightURL = right.url.trimmingCharacters(in: .whitespacesAndNewlines)
        return !leftURL.isEmpty && leftURL == rightURL
    }

    func update(_ source: WebSource) {
        guard let index = sources.firstIndex(where: { $0.id == source.id }) else { return }
        sources[index] = source
        commit()
    }

    func delete(id: UUID) {
        sources.removeAll { $0.id == id }
        commit()
    }

    func setEnabled(_ id: UUID, enabled: Bool) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[index].enabled = enabled
        commit()
    }

    func recordSync(_ id: UUID, imported: Int, error: String?, needsLogin: Bool, debug: String? = nil) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[index].lastSync = Date()
        sources[index].lastImported = imported
        sources[index].lastError = error
        sources[index].needsLogin = needsLogin
        if let debug, !debug.isEmpty {
            sources[index].lastDebugText = debug
        }
        commit()
    }

    private func commit() {
        guard !isLoading else { return }
        save()
        onChange?()
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(sources)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            #if DEBUG
            print("保存数据源失败: \(error)")
            #endif
        }
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([WebSource].self, from: data) else { return }

        // 迁移：历史数据里可能有重复的微助教数据源（同 openid），合并掉。
        var unique: [WebSource] = []
        for item in decoded {
            if let index = unique.firstIndex(where: { sameIdentity($0, item) }) {
                var merged = unique[index]
                merged.enabled = merged.enabled || item.enabled
                if let last = item.lastSync,
                   merged.lastSync == nil || last > (merged.lastSync ?? .distantPast) {
                    merged.lastSync = last
                }
                merged.lastImported = max(merged.lastImported, item.lastImported)
                unique[index] = merged
            } else {
                unique.append(item)
            }
        }
        sources = unique
        if unique.count != decoded.count {
            save()
        }
    }
}
