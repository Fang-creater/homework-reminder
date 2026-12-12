import Foundation
import WebKit

/// 一次抓取的诊断信息：App 里「没找到作业」时，把它复制出来就能定位原因。
struct CaptureDebug: Codable, Equatable {
    var readyState: String?
    var textLength: Int?
    var textSnippet: String?
    var domCount: Int?
    var jsonCount: Int?
    var chosen: String?
    var netCount: Int?
    var netUrls: [String]?
    var error: String?

    var summary: String {
        var parts: [String] = []
        if let readyState { parts.append("页面状态：\(readyState)") }
        if let textLength { parts.append("页面文字：\(textLength) 字") }
        if let domCount { parts.append("页面卡片：\(domCount) 条") }
        if let jsonCount { parts.append("接口作业：\(jsonCount) 条") }
        if let netCount { parts.append("抓到的接口：\(netCount) 个") }
        if let chosen { parts.append("采用：\(chosen == "json" ? "接口数据" : "页面内容")") }
        if let error, !error.isEmpty { parts.append("错误：\(error)") }
        let urls = Array((netUrls ?? []).prefix(3))
        if !urls.isEmpty { parts.append("接口地址：\n" + urls.joined(separator: "\n")) }
        let snippet = (textSnippet ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !snippet.isEmpty { parts.append("页面开头：" + String(snippet.prefix(160))) }
        return parts.joined(separator: "\n")
    }

    /// 弹窗里显示的简短版（完整版复制到剪贴板）
    var compactSummary: String {
        var parts: [String] = []
        if let textLength { parts.append("页面文字 \(textLength) 字") }
        if let domCount { parts.append("卡片 \(domCount) 条") }
        if let jsonCount { parts.append("接口作业 \(jsonCount) 条") }
        if let netCount { parts.append("接口 \(netCount) 个") }
        return parts.joined(separator: " · ")
    }
}

struct CapturedItem: Decodable, Equatable {
    let text: String
    let href: String?
    let titleHint: String?
    /// "dom" 还是 "json"
    let source: String?
    /// 页面上的状态提示："pending" / "overdue" / "submitted" / "unknown"
    let status: String?

    init(text: String, href: String? = nil, titleHint: String? = nil, source: String? = nil, status: String? = nil) {
        self.text = text
        self.href = href
        self.titleHint = titleHint
        self.source = source
        self.status = status
    }

    var remoteStatus: RemoteStatus {
        switch (status ?? "").lowercased() {
        case "submitted": return .submitted
        case "overdue": return .overdue
        case "pending": return .pending
        default: return .unknown
        }
    }
}

struct WebPageSnapshot {
    let url: String
    let title: String
    let items: [CapturedItem]
    let debug: CaptureDebug?
}

/// 用隐藏的 WKWebView 打开网页、注入提取脚本，把作业列表取回来。
///
/// 两条数据源同时用：
/// 1. 页面脚本执行前注入 `netcapture.js`，记录 XHR / fetch 里的作业 JSON；
/// 2. 等页面真正渲染完（轮询 + 自动滚动），再跑 `extractor.js`。
///
/// 登录态存在 `WKWebsiteDataStore.default()` 里：用户在「数据源登录页」登录一次之后，
/// 之后每次自动读取都复用它（Cookie 有效期由平台决定，失效时会把数据源标成「需要登录」）。
final class WebCaptureService: NSObject, WKNavigationDelegate {
    static let shared = WebCaptureService()

    enum CaptureError: LocalizedError {
        case invalidURL
        case timeout
        case needsLogin
        case scriptFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "网页地址不对"
            case .timeout: return "打开网页超时"
            case .needsLogin: return "登录已过期，点进数据源重新登录一次"
            case .scriptFailed(let reason): return "读取失败：\(reason)"
            }
        }
    }

    private var webView: WKWebView?
    private var container: UIView?
    private var handler: ((Result<WebPageSnapshot, Error>) -> Void)?
    private var timeoutItem: DispatchWorkItem?
    private var didHandleFinish = false
    private var pollCount = 0
    private var didAutoRetry = false
    private var targetURL: URL?
    private var currentSourceID: UUID?
    private var autoLoginEnabled = false
    private var didAttemptAutoLogin = false

    // MARK: - 后台/自动读取：加载 URL 再提取

    func capture(
        urlString: String,
        sourceID: UUID? = nil,
        autoLogin: Bool = false,
        timeout: TimeInterval = 60,
        completion: @escaping (Result<WebPageSnapshot, Error>) -> Void
    ) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.capture(urlString: urlString, sourceID: sourceID, autoLogin: autoLogin, timeout: timeout, completion: completion)
            }
            return
        }

        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            completion(.failure(CaptureError.invalidURL))
            return
        }

        cancelCurrent()
        self.handler = completion
        self.didHandleFinish = false
        self.pollCount = 0
        self.didAutoRetry = false
        self.targetURL = url
        self.currentSourceID = sourceID
        self.autoLoginEnabled = autoLogin
        self.didAttemptAutoLogin = false

        // 先恢复上次持久化的 Cookie（会话 Cookie 也能恢复），再加载页面
        CookieVault.shared.ensureRestored { [weak self] in
            self?.startLoad(url: url, timeout: timeout)
        }
    }

    private func startLoad(url: URL, timeout: TimeInterval) {
        guard handler != nil else { return }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.userContentController.addUserScript(
            WKUserScript(source: WebExtractor.netCapture, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.alpha = 0.02
        self.webView = webView
        attach(webView)

        let timeoutItem = DispatchWorkItem { [weak self] in
            self?.finish(.failure(CaptureError.timeout))
        }
        self.timeoutItem = timeoutItem
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timeoutItem)

        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: max(15, timeout - 5))
        webView.load(request)
    }

    // MARK: - 登录页里：提取「当前这一页」

    static func extract(from webView: WKWebView, completion: @escaping (Result<WebPageSnapshot, Error>) -> Void) {
        webView.evaluateJavaScript(WebExtractor.script) { result, error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(CaptureError.scriptFailed(error.localizedDescription)))
                    return
                }
                guard let json = result as? String,
                      let data = json.data(using: .utf8),
                      let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
                    completion(.failure(CaptureError.scriptFailed("页面返回的格式不对")))
                    return
                }
                let currentURL = webView.url?.absoluteString ?? payload.url ?? ""
                completion(.success(WebPageSnapshot(
                    url: currentURL,
                    title: payload.title ?? webView.title ?? "",
                    items: payload.items,
                    debug: payload.debug
                )))
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !didHandleFinish else { return }
        didHandleFinish = true
        pollCount = 0
        beginWaitingForRender()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    // MARK: - 等页面渲染完成

    private struct ProbeState {
        var length = 0
        var hasDate = false
        var netCount = 0
        var readyState = ""
    }

    private func beginWaitingForRender() {
        pollCount = 1
        poll()
    }

    private func poll() {
        guard let webView, handler != nil else { return }
        webView.evaluateJavaScript(Self.readyProbe) { [weak self] result, _ in
            guard let self else { return }
            let state = Self.parseProbe(result)
            let ready = (state.netCount > 0 && state.length > 40)
                || (state.length > 350 && state.hasDate)
                || state.length > 1500
            if ready || self.pollCount >= 32 {
                self.runExtraction()
                return
            }
            // 中途滚一下，触发懒加载 / 虚拟列表
            if self.pollCount == 6 || self.pollCount == 14 || self.pollCount == 22 {
                webView.evaluateJavaScript(Self.scrollToBottom, completionHandler: nil)
            }
            self.pollCount += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.poll()
            }
        }
    }

    private func runExtraction() {
        guard let webView else {
            finish(.failure(CaptureError.scriptFailed("网页已被释放")))
            return
        }
        webView.evaluateJavaScript(WebExtractor.script) { [weak self] result, error in
            guard let self else { return }
            if let error {
                self.finish(.failure(CaptureError.scriptFailed(error.localizedDescription)))
                return
            }
            guard let json = result as? String,
                  let data = json.data(using: .utf8),
                  let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
                self.finish(.failure(CaptureError.scriptFailed("页面返回的格式不对")))
                return
            }
            let snapshot = WebPageSnapshot(
                url: payload.url ?? webView.url?.absoluteString ?? "",
                title: payload.title ?? webView.title ?? "",
                items: payload.items.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
                debug: payload.debug
            )

            if self.isLoginPage(snapshot) {
                // 有保存的账号密码并且开了自动登录 → 试着自动填表 + 识别验证码登录一次
                if !self.didAttemptAutoLogin,
                   self.autoLoginEnabled,
                   let sourceID = self.currentSourceID,
                   let credential = CredentialVault.shared.credential(for: sourceID) {
                    self.didAttemptAutoLogin = true
                    CASLoginService.attemptAutoLogin(webView: webView, credential: credential) { ok in
                        guard ok else {
                            self.finish(.failure(CaptureError.needsLogin))
                            return
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                            let current = webView.url?.absoluteString ?? ""
                            if CASLoginService.isLoginPage(url: current) {
                                self.finish(.failure(CaptureError.needsLogin))
                                return
                            }
                            // 登录成功：回到目标页继续读
                            self.didHandleFinish = false
                            self.pollCount = 0
                            if let target = self.targetURL {
                                webView.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
                            } else {
                                self.beginWaitingForRender()
                            }
                        }
                    }
                    return
                }
                self.finish(.failure(CaptureError.needsLogin))
                return
            }

            // 课程平台有个现象：第一次进入落到空白页/错页，退出再进第二次才正常。
            // 这里自动重载一次目标页再读，等效于用户手动「退出再进」。
            if snapshot.items.isEmpty, !self.didAutoRetry, let target = self.targetURL {
                self.didAutoRetry = true
                self.didHandleFinish = false
                self.pollCount = 0
                webView.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
                return
            }

            self.finish(.success(snapshot))
        }
    }

    /// 是否停在统一身份认证/登录页
    private func isLoginPage(_ snapshot: WebPageSnapshot) -> Bool {
        let url = snapshot.url.lowercased()
        if url.contains("cas/login") || url.contains("pass.hust.edu.cn") {
            return true
        }
        if snapshot.title.contains("统一身份认证") || snapshot.title.hasSuffix("登录") {
            return true
        }
        let snippet = snapshot.debug?.textSnippet ?? ""
        if snippet.contains("统一身份认证") || snippet.contains("请输入账号") || snippet.contains("账号密码登录") {
            return true
        }
        return false
    }

    private static func parseProbe(_ result: Any?) -> ProbeState {
        var state = ProbeState()
        guard let json = result as? String,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return state
        }
        state.length = object["len"] as? Int ?? 0
        state.hasDate = object["has"] as? Bool ?? false
        state.netCount = object["net"] as? Int ?? 0
        state.readyState = object["ready"] as? String ?? ""
        return state
    }

    // MARK: - 内部

    private struct Payload: Decodable {
        let title: String?
        let url: String?
        let items: [CapturedItem]
        let debug: CaptureDebug?
        let error: String?
    }

    private static let readyProbe = """
    (function () {
      try {
        var text = document.body ? document.body.innerText : "";
        var hasDate = /(截止|ddl|deadline|月\\s*\\d{1,2}\\s*日|\\d{1,2}[:：]\\s*\\d{2})/i.test(text);
        return JSON.stringify({
          len: text.length,
          has: hasDate,
          net: (window.__hwNet || []).length,
          ready: document.readyState
        });
      } catch (error) {
        return JSON.stringify({ len: 0, has: false, net: 0, ready: "error" });
      }
    })();
    """

    private static let scrollToBottom = """
    (function () {
      try {
        window.scrollTo(0, document.body ? document.body.scrollHeight : 0);
      } catch (error) {}
    })();
    """

    private func attach(_ webView: WKWebView) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
        let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first
        guard let root = window?.rootViewController?.view else { return }

        let container = UIView(frame: CGRect(x: -1400, y: -1400, width: 390, height: 844))
        container.clipsToBounds = true
        container.alpha = 0.02
        webView.frame = container.bounds
        container.addSubview(webView)
        root.addSubview(container)
        self.container = container
    }

    private func finish(_ result: Result<WebPageSnapshot, Error>) {
        guard let handler else { return }
        self.handler = nil
        timeoutItem?.cancel()
        timeoutItem = nil
        // 把这次拿到的 Cookie（含会话 Cookie）存进 Keychain，下次启动/下次同步继续用
        CookieVault.shared.snapshot()
        cleanup()
        DispatchQueue.main.async {
            handler(result)
        }
    }

    private func cancelCurrent() {
        handler = nil
        timeoutItem?.cancel()
        timeoutItem = nil
        cleanup()
    }

    private func cleanup() {
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
        container?.removeFromSuperview()
        container = nil
    }
}
