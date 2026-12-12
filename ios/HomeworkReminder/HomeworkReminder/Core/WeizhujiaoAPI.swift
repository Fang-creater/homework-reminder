import Foundation

/// 微助教「学生端」接口客户端。
///
/// 从学生端 H5 的请求里确认的接口（openid 放在请求头里，不需要 Cookie）：
///   GET https://v18.teachermate.cn/wechat-api/v1/homework/courses
///   GET https://v18.teachermate.cn/wechat-api/v1/homework?courseId=<id>
/// 返回：
///   courses: [{ id, name, code, teacherName, count, homeworkCount }]
///   homeworkList: [{ id, name, type, deadline(ISO，可能为空), status }]
///   status: 1 未完成 / 2 被打回 / 3 已超时 / 4-5 已提交 / 6,8 已评分 / 7 补交中
///
/// 任意带 openid 的 v18 页面链接都行（我的作业 / 天天快答 / 签到页），从 URL 或裸 32 位里取。
/// openid 有效期几小时到一天，过期后接口返回 401「登录信息失效」，需要重新从微信复制链接。
enum WeizhujiaoAPI {

    enum APIError: LocalizedError {
        case missingOpenid
        case expired
        case http(Int)
        case invalidData

        var errorDescription: String? {
            switch self {
            case .missingOpenid:
                return "缺少 openid：请粘贴微助教学生端完整链接（带 openid=…）"
            case .expired:
                return "微助教链接已过期，请从微信重新复制学生端链接"
            case .http(let code):
                return "微助教接口返回 \(code)"
            case .invalidData:
                return "微助教接口返回的数据看不懂"
            }
        }
    }

    private static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 MicroMessenger/8.0.50(0x1800322c) NetType/WIFI Language/zh_CN"
    private static let coursesURL = "https://v18.teachermate.cn/wechat-api/v1/homework/courses"
    private static let homeworkURL = "https://v18.teachermate.cn/wechat-api/v1/homework"

    /// 从学生端链接里取 openid
    static func openid(from urlString: String) -> String? {
        guard let components = URLComponents(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        return components.queryItems?.first(where: { $0.name.lowercased() == "openid" })?.value
    }

    /// 从任意文本里取 openid：完整链接，或者直接粘过来的 32 位 openid。
    ///
    /// 用于「手机上拿不到完整网址」的情况：小程序没有复制链接，但服务号 H5 的
    /// 页面里有时只方便拿到 openid 串；两种都接受，省得用户自己拼链接。
    static func openid(fromText text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fromURL = openid(from: trimmed) {
            return fromURL
        }
        if let range = trimmed.range(of: "[0-9a-fA-F]{32}", options: .regularExpression) {
            return String(trimmed[range])
        }
        return nil
    }

    /// 读取所有课堂的作业（含已提交/已评分的，交给对账逻辑判断是否标记完成）。
    static func fetch(openid: String, completion: @escaping (Result<[RemoteAssignment], APIError>) -> Void) {
        guard !openid.isEmpty else {
            DispatchQueue.main.async { completion(.failure(.missingOpenid)) }
            return
        }

        request(urlString: coursesURL, openid: openid) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                guard let courses = (json["courses"] as? [[String: Any]]) else {
                    completion(.failure(.invalidData))
                    return
                }
                let limited = Array(courses.prefix(12))
                collectHomework(
                    courses: limited,
                    index: 0,
                    openid: openid,
                    collected: [],
                    completion: completion
                )
            }
        }
    }

    // MARK: - 内部

    private static func collectHomework(
        courses: [[String: Any]],
        index: Int,
        openid: String,
        collected: [RemoteAssignment],
        completion: @escaping (Result<[RemoteAssignment], APIError>) -> Void
    ) {
        guard index < courses.count else {
            DispatchQueue.main.async { completion(.success(collected)) }
            return
        }

        let course = courses[index]
        guard let courseID = course["id"] as? Int else {
            collectHomework(courses: courses, index: index + 1, openid: openid, collected: collected, completion: completion)
            return
        }
        let courseName = (course["name"] as? String) ?? ""

        request(urlString: "\(homeworkURL)?courseId=\(courseID)", openid: openid) { result in
            var next = collected
            switch result {
            case .failure(.expired):
                completion(.failure(.expired))
                return
            case .failure:
                break // 单个课堂失败先跳过
            case .success(let json):
                if let list = json["homeworkList"] as? [[String: Any]] {
                    for item in list {
                        if let remote = makeRemote(item, courseName: courseName) {
                            next.append(remote)
                        }
                    }
                }
            }
            collectHomework(courses: courses, index: index + 1, openid: openid, collected: next, completion: completion)
        }
    }

    private static func makeRemote(_ item: [String: Any], courseName: String) -> RemoteAssignment? {
        guard let title = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return nil
        }
        // 有的作业没有截止日期（长期作业）：照样收，交给「无截止日期」分组。
        let deadline = (item["deadline"] as? String).flatMap(parseDate)
        let rawStatus = item["status"] as? Int ?? 0
        let status = remoteStatus(from: rawStatus)
        let course = courseName.isEmpty ? "未分类" : courseName
        var notes = "微助教 · \(course) · \(status.displayName)"
        if deadline == nil { notes += "（无截止日期）" }
        if let submitTime = item["submitTime"] as? String {
            notes += "\n提交时间：\(submitTime)"
        }
        return RemoteAssignment(
            title: title,
            course: courseName,
            deadline: deadline,
            externalID: item["id"] as? String,
            status: status,
            notes: notes
        )
    }

    private static func remoteStatus(from raw: Int) -> RemoteStatus {
        switch raw {
        case 1: return .pending
        case 2: return .returned
        case 3: return .overdue
        case 4, 5: return .submitted
        case 6, 8: return .graded
        case 7: return .makeup
        default: return .unknown
        }
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fallback.date(from: text)
    }

    private static func request(
        urlString: String,
        openid: String,
        attempt: Int = 0,
        completion: @escaping (Result<[String: Any], APIError>) -> Void
    ) {
        guard let url = URL(string: urlString) else {
            DispatchQueue.main.async { completion(.failure(.invalidData)) }
            return
        }
        var urlRequest = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        urlRequest.setValue(openid, forHTTPHeaderField: "openid")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.setValue(ua, forHTTPHeaderField: "User-Agent")
        urlRequest.setValue("https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=\(openid)", forHTTPHeaderField: "Referer")

        func retryOrFail(_ error: APIError) {
            // 微助教网络偶发连接重置，前两次失败自动重试（0.4s / 1.2s）
            if attempt < 2 {
                let delay = attempt == 0 ? 0.4 : 1.2
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    request(urlString: urlString, openid: openid, attempt: attempt + 1, completion: completion)
                }
            } else {
                completion(.failure(error))
            }
        }

        URLSession.shared.dataTask(with: urlRequest) { data, response, error in
            DispatchQueue.main.async {
                if let error {
                    let code = (error as NSError).code
                    // 断网/连接重置类错误才重试
                    if code == NSURLErrorTimedOut || code == NSURLErrorNetworkConnectionLost
                        || code == NSURLErrorCannotConnectToHost || code == NSURLErrorNotConnectedToInternet {
                        retryOrFail(.http(code))
                    } else {
                        completion(.failure(.http(code)))
                    }
                    return
                }
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                if statusCode == 401 || statusCode == 403 {
                    completion(.failure(.expired))
                    return
                }
                guard let data, !data.isEmpty else {
                    if statusCode >= 500 { retryOrFail(.http(statusCode)) } else { completion(.failure(.invalidData)) }
                    return
                }
                if let text = String(data: data, encoding: .utf8),
                   text.contains("登录信息失效") || text.contains("请退出后重试") {
                    completion(.failure(.expired))
                    return
                }
                guard statusCode == 200,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    if statusCode >= 500 { retryOrFail(.http(statusCode)) } else { completion(.failure(.http(statusCode))) }
                    return
                }
                completion(.success(json))
            }
        }.resume()
    }
}
