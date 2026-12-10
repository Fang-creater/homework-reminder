import Foundation
import WebKit

struct CapturedItem: Decodable, Equatable {
    let text: String
    let href: String?
    let titleHint: String?

    init(text: String, href: String? = nil, titleHint: String? = nil) {
        self.text = text
        self.href = href
        self.titleHint = titleHint
    }
}

struct WebPageSnapshot {
    let url: String
    let items: [CapturedItem]
}

/// 用隐藏的 WKWebView 打开网页、注入提取脚本，把作业列表取回来。
///
/// 登录态存在 `WKWebsiteDataStore.default()` 里：用户在「数据源登录页」登录一次之后，
/// 之后每次自动读取都复用它（Cookie 有效期由平台决定，失效时会把数据源标成「需要登录」）。
final class WebCaptureService: NSObject, WKNavigationDelegate {
    static let shared = WebCaptureService()

    enum CaptureError: LocalizedError {
        case invalidURL
        case timeout
        case scriptFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "网页地址不对"
            case .timeout: return "打开网页超时"
            case .scriptFailed(let reason): return "读取失败：\(reason)"
            }
        }
    }

    private var webView: WKWebView?
    private var container: UIView?
    private var handler: ((Result<WebPageSnapshot, Error>) -> Void)?
    private var timeoutItem: DispatchWorkItem?
    private var waitAfterLoad: TimeInterval = 2.5
    private var didHandleFinish = false

    // MARK: - 后台/自动读取：加载 URL 再提取

    func capture(
        urlString: String,
        waitAfterLoad: TimeInterval = 2.5,
        timeout: TimeInterval = 30,
        completion: @escaping (Result<WebPageSnapshot, Error>) -> Void
    ) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.capture(urlString: urlString, waitAfterLoad: waitAfterLoad, timeout: timeout, completion: completion)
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
        self.waitAfterLoad = waitAfterLoad
        self.didHandleFinish = false

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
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

        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: max(10, timeout - 2))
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
                completion(.success(WebPageSnapshot(url: currentURL, items: payload.items)))
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !didHandleFinish else { return }
        didHandleFinish = true
        let delay = waitAfterLoad
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.runExtraction()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    // MARK: - 内部

    private struct Payload: Decodable {
        let title: String?
        let url: String?
        let items: [CapturedItem]
        let error: String?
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
            let snapshot = WebPageSnapshot(url: payload.url ?? webView.url?.absoluteString ?? "", items: payload.items)
            self.finish(.success(snapshot))
        }
    }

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
