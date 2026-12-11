import Foundation

/// 微助教「学生端」接口客户端。
///
/// 从学生端 H5 的请求里确认的接口（openid 放在请求头里，不需要 Cookie）：
///   GET https://v18.teachermate.cn/wechat-api/v1/homework/courses
///   GET https://v18.teachermate.cn/wechat-api/v1/homework?courseId=<id>
/// 返回：
///   courses: [{ id, name, code, teacherName, count, homeworkCount }]
///   homeworkList: [{ id, name, type, deadline(ISO), status }]
///   status: 1 未完成 / 3 已超时 / 6 已评分（其余视为已结束）
///
/// openid 有效期约 1~2 小时，过期后接口返回 401「登录信息失效」，需要重新从微信复制学生端链接。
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
              !title.isEmpty,
              let deadlineText = item["deadline"] as? String,
              let deadline = parseDate(deadlineText) else {
            return nil
        }
        let rawStatus = item["status"] as? Int ?? 0
        let status = remoteStatus(from: rawStatus)
        let course = courseName.isEmpty ? "未分类" : courseName
        var notes = "微助教 · \(course) · \(status.displayName)"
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
        case 3: return .overdue
        case 4, 5: return .submitted
        case 6: return .graded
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
        completion: @escaping (Result<[String: Any], APIError>) -> Void
    ) {
        guard let url = URL(string: urlString) else {
            DispatchQueue.main.async { completion(.failure(.invalidData)) }
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue(openid, forHTTPHeaderField: "openid")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        request.setValue("https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=\(openid)", forHTTPHeaderField: "Referer")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(.http((error as NSError).code)))
                    return
                }
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                if statusCode == 401 || statusCode == 403 {
                    completion(.failure(.expired))
                    return
                }
                guard let data, !data.isEmpty else {
                    completion(.failure(.invalidData))
                    return
                }
                // 「登录信息失效，请退出后重试」也视为过期
                if let text = String(data: data, encoding: .utf8),
                   text.contains("登录信息失效") || text.contains("请退出后重试") {
                    completion(.failure(.expired))
                    return
                }
                guard statusCode == 200,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(.failure(.http(statusCode)))
                    return
                }
                completion(.success(json))
            }
        }.resume()
    }
}
