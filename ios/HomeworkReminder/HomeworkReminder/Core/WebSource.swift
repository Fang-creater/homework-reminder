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
        case .weizhujiao: return "https://www.teachermate.com.cn/user-login"
        case .wecom: return ""
        case .custom: return ""
        }
    }

    var loginHint: String {
        switch self {
        case .weizhujiao:
            return "用微助教账号登录（邮箱 + 密码，或微信扫码）。登录后进入「我的作业」页面，再点「读取这一页」。"
        case .wecom:
            return "把学校课程平台的作业列表页链接填进来（在企业微信里点右上角「···」复制链接，或从工作台在浏览器打开后复制）。需要登录时在这里登录，之后会记住。"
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
    var needsLogin: Bool
    var createdAt: Date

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
        self.needsLogin = false
        self.createdAt = Date()
    }

    var statusText: String {
        if needsLogin { return "需要登录" }
        if let error = lastError, !error.isEmpty { return "上次读取失败" }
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

    func recordSync(_ id: UUID, imported: Int, error: String?, needsLogin: Bool) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[index].lastSync = Date()
        sources[index].lastImported = imported
        sources[index].lastError = error
        sources[index].needsLogin = needsLogin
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
        sources = decoded
    }
}
