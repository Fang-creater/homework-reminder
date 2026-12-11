import Foundation

/// 处理外部打开链接，给「快捷指令 / 分享」做入口。
///
/// - `homeworkreminder://import?text=<URL 编码的作业消息或微助教链接>`：
///   文本 → 解析导入；微助教链接 / openid → 直接调微助教接口读取
/// - `homeworkreminder://weizhujiao?openid=<32 位>`：直接读微助教
/// - `homeworkreminder://add`：打开 App 并进入新建页
/// - `homeworkreminder://today`：回到主页
/// - `homeworkreminder://sync`：立即同步
enum DeepLinkRouter {
    enum Route: Equatable {
        case imported(Int)
        case add
        case home
        case sync
        case weizhujiao(openid: String)
    }

    static func handle(_ url: URL, store: AssignmentStore, settings: AppSettings) -> Route? {
        guard url.scheme?.lowercased() == "homeworkreminder" else { return nil }

        let host = url.host?.lowercased() ?? ""
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let text = components?.queryItems?.first(where: { $0.name == "text" })?.value ?? ""

        if host == "import" {
            guard !text.isEmpty else { return .add }
            // 微助教链接 / 裸 openid：走接口直接读，不必手动粘贴
            if let openid = WeizhujiaoAPI.openid(fromText: text) {
                return .weizhujiao(openid: openid)
            }
            let parsed = AssignmentParser.parse(text)
            let imported = store.importAssignments(parsed.map { $0.makeAssignment(reminders: settings.defaultReminders) })
            return .imported(imported)
        }

        if host == "weizhujiao" {
            let openid = components?.queryItems?.first(where: { $0.name.lowercased() == "openid" })?.value ?? text
            if let id = WeizhujiaoAPI.openid(fromText: openid) {
                return .weizhujiao(openid: id)
            }
            return .home
        }

        if host == "add" { return .add }
        if host == "sync" { return .sync }
        return .home
    }
}
