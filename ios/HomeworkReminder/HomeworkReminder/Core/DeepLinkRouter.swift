import Foundation

/// 处理外部打开链接，给「快捷指令 / 分享」做入口。
///
/// - `homeworkreminder://import?text=<URL 编码的作业消息>`：直接识别并导入
/// - `homeworkreminder://add`：打开 App 并进入新建页
/// - `homeworkreminder://today`：回到主页
enum DeepLinkRouter {
    enum Route: Equatable {
        case imported(Int)
        case add
        case home
        case sync
    }

    static func handle(_ url: URL, store: AssignmentStore, settings: AppSettings) -> Route? {
        guard url.scheme?.lowercased() == "homeworkreminder" else { return nil }

        let host = url.host?.lowercased() ?? ""
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let text = components?.queryItems?.first(where: { $0.name == "text" })?.value ?? ""

        if host == "import" {
            guard !text.isEmpty else { return .add }
            let parsed = AssignmentParser.parse(text)
            let imported = store.importAssignments(parsed.map { $0.makeAssignment(reminders: settings.defaultReminders) })
            return .imported(imported)
        }
        if host == "add" { return .add }
        if host == "sync" { return .sync }
        return .home
    }
}
