import Foundation
import Security
import WebKit

/// 把 WKWebView 的 Cookie 持久化到 Keychain，App 重启后恢复。
///
/// 为什么需要：`WKWebsiteDataStore.default()` 只可靠地持久化「带过期时间」的 Cookie；
/// CAS / 课程平台常用「会话 Cookie」，App 被杀掉后可能丢失 → 表现为「下午还能读，晚上就要重新登录」。
/// 这里在每次抓取后快照全部 Cookie（含 HttpOnly），启动时写回，登录态能多撑很久。
final class CookieVault {
    static let shared = CookieVault()

    private let service = "com.example.HomeworkReminder.cookies"
    private let account = "webview-v1"

    private var restored = false
    private var restoring = false
    private var waiters: [() -> Void] = []

    // MARK: - 恢复

    /// 启动时调用一次；之后每次抓取前也会调用（保证 Cookie 已写回）。
    func ensureRestored(completion: (() -> Void)? = nil) {
        if restored {
            completion?()
            return
        }
        if let completion {
            waiters.append(completion)
        }
        guard !restoring else { return }
        restoring = true

        guard let data = loadData(),
              let items = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
              !items.isEmpty else {
            finishRestore()
            return
        }

        let store = WKWebsiteDataStore.default().httpCookieStore
        let group = DispatchGroup()
        for item in items {
            guard let cookie = makeCookie(item) else { continue }
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) { [weak self] in
            self?.finishRestore()
        }
    }

    private func finishRestore() {
        restored = true
        restoring = false
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0() }
    }

    // MARK: - 快照

    /// 抓取完成 / App 退到后台时调用。
    func snapshot(completion: ((Int) -> Void)? = nil) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }
            let items: [[String: Any]] = cookies.compactMap { cookie in
                guard !cookie.name.isEmpty, !cookie.domain.isEmpty else { return nil }
                var item: [String: Any] = [
                    "name": cookie.name,
                    "value": cookie.value,
                    "domain": cookie.domain,
                    "path": cookie.path,
                    "secure": cookie.isSecure,
                    "httpOnly": cookie.isHTTPOnly
                ]
                if let expires = cookie.expiresDate {
                    item["expires"] = expires.timeIntervalSince1970
                }
                return item
            }
            guard !items.isEmpty, let data = try? JSONSerialization.data(withJSONObject: items) else {
                DispatchQueue.main.async { completion?(0) }
                return
            }
            self.saveData(data)
            DispatchQueue.main.async { completion?(items.count) }
        }
    }

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// 清掉指定域名（子串匹配）的 Cookie：切换账号 / 退出登录时用。
    ///
    /// 只清 Cookie 不够：WKWebView 恢复登录态靠 Cookie，但 Keychain 里还有旧快照，
    /// 所以清完要把快照一起过滤掉，否则下次启动又把旧账号 Cookie 写回来。
    func clearCookies(containing domainParts: [String], completion: (() -> Void)? = nil) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else {
                completion?()
                return
            }
            let store = WKWebsiteDataStore.default().httpCookieStore
            let normalized = domainParts.map { $0.lowercased() }
            let targets = cookies.filter { cookie in
                let domain = cookie.domain.lowercased()
                return normalized.contains { domain.contains($0) }
            }

            let group = DispatchGroup()
            for cookie in targets {
                group.enter()
                store.delete(cookie) { group.leave() }
            }

            if let data = self.loadData(),
               var items = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
                items.removeAll { item in
                    let domain = (item["domain"] as? String ?? "").lowercased()
                    return normalized.contains { domain.contains($0) }
                }
                if let newData = try? JSONSerialization.data(withJSONObject: items) {
                    self.saveData(newData)
                }
            }

            group.notify(queue: .main) { completion?() }
        }
    }

    // MARK: - 转换

    private func makeCookie(_ item: [String: Any]) -> HTTPCookie? {
        guard let name = item["name"] as? String,
              let value = item["value"] as? String,
              let domain = item["domain"] as? String,
              let path = item["path"] as? String else {
            return nil
        }
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path
        ]
        if let expires = item["expires"] as? Double, expires > 0 {
            properties[.expires] = Date(timeIntervalSince1970: expires)
        }
        if (item["secure"] as? Bool) == true {
            properties[.secure] = "TRUE"
        }
        if (item["httpOnly"] as? Bool) == true {
            properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
        }
        return HTTPCookie(properties: properties)
    }

    // MARK: - Keychain

    private func saveData(_ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    private func loadData() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
