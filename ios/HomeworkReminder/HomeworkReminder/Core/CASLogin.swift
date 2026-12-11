import Foundation
import UIKit
import WebKit

/// 统一身份认证（HUSTPass CAS）登录页自动化：
/// 自动填账号密码 → 取验证码图片 → Vision 识别 → 填验证码 → 点登录。
///
/// 页面结构（2026-12 实测 pass.hust.edu.cn）：
///   用户名 #un、密码 #pd（页面自己的 jsencrypt 会在提交时加密，所以我们只填值不碰提交逻辑）、
///   验证码 #code、记住我 #rememberName、登录按钮 #index_login_btn、验证码图片 img[src*="/cas/code"]。
enum CASLoginService {

    static func isLoginPage(url: String) -> Bool {
        let lower = url.lowercased()
        return lower.contains("pass.hust.edu.cn/cas/login")
            || lower.contains("/cas/login")
            || lower.contains("统一身份认证")
    }

    struct Fields {
        var hasUsername = false
        var hasPassword = false
        var hasCaptcha = false
    }

    /// 自动填写账号密码并勾选「记住我」，返回页面是否识别到输入框。
    static func fill(webView: WKWebView, username: String, password: String, completion: @escaping (Bool) -> Void) {
        let script = """
        const un = document.querySelector('#un');
        const pd = document.querySelector('#pd');
        if (un) {
            un.value = username;
            un.dispatchEvent(new Event('input', { bubbles: true }));
            un.dispatchEvent(new Event('change', { bubbles: true }));
        }
        if (pd) {
            pd.value = password;
            pd.dispatchEvent(new Event('input', { bubbles: true }));
            pd.dispatchEvent(new Event('change', { bubbles: true }));
        }
        const remember = document.querySelector('#rememberName');
        if (remember && !remember.checked) { remember.click(); }
        return Boolean(un && pd);
        """
        webView.callAsyncJavaScript(
            script,
            arguments: ["username": username, "password": password],
            in: nil,
            in: .page
        ) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let value):
                    completion((value as? Bool) ?? false)
                case .failure:
                    completion(false)
                }
            }
        }
    }

    /// 取验证码图片（用页面同源 fetch，自动带 Cookie）。
    static func fetchCaptchaImage(webView: WKWebView, completion: @escaping (UIImage?) -> Void) {
        let script = """
        const image = document.querySelector('img[src*="/cas/code"]');
        if (!image) { return null; }
        const response = await fetch(image.src, { credentials: 'include' });
        const blob = await response.blob();
        const dataUrl = await new Promise((resolve, reject) => {
            const reader = new FileReader();
            reader.onload = () => resolve(reader.result);
            reader.onerror = () => reject(new Error('read failed'));
            reader.readAsDataURL(blob);
        });
        return dataUrl;
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            DispatchQueue.main.async {
                guard case .success(let value) = result,
                      let dataURL = value as? String,
                      let comma = dataURL.firstIndex(of: ",") else {
                    completion(nil)
                    return
                }
                let base64 = String(dataURL[dataURL.index(after: comma)...])
                guard let data = Data(base64Encoded: base64) else {
                    completion(nil)
                    return
                }
                completion(UIImage(data: data))
            }
        }
    }

    /// 填验证码并点登录。
    static func submit(webView: WKWebView, captcha: String, completion: @escaping (Bool) -> Void) {
        let script = """
        const input = document.querySelector('#code');
        if (input) {
            input.value = captcha;
            input.dispatchEvent(new Event('input', { bubbles: true }));
            input.dispatchEvent(new Event('change', { bubbles: true }));
        }
        const button = document.querySelector('#index_login_btn')
            || document.querySelector('.login-btn')
            || document.querySelector('button[type="submit"]')
            || document.querySelector('input[type="submit"]');
        if (!button) { return false; }
        button.click();
        return true;
        """
        webView.callAsyncJavaScript(
            script,
            arguments: ["captcha": captcha],
            in: nil,
            in: .page
        ) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let value):
                    completion((value as? Bool) ?? false)
                case .failure:
                    completion(false)
                }
            }
        }
    }

    /// 完整自动登录：填账号密码 → 识别验证码 → 提交。
    static func attemptAutoLogin(
        webView: WKWebView,
        credential: CredentialVault.Credential,
        completion: @escaping (Bool) -> Void
    ) {
        fill(webView: webView, username: credential.username, password: credential.password) { filled in
            guard filled else {
                completion(false)
                return
            }
            fetchCaptchaImage(webView: webView) { image in
                guard let image, let code = CaptchaOCR.recognize(image) else {
                    completion(false)
                    return
                }
                submit(webView: webView, captcha: code, completion: completion)
            }
        }
    }
}
