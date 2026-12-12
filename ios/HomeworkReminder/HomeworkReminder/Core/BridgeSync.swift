import Foundation

/// 可选的「桥接同步」：从你自己跑的脚本/服务拉取作业清单。
///
/// 返回格式（JSON）：
/// ```json
/// {
///   "items": [
///     {
///       "id": "wzj-20261212-01",
///       "title": "高等数学 第 3 章习题",
///       "course": "高等数学",
///       "platform": "微助教",
///       "deadline": "2026-12-12T23:59:00+08:00",
///       "notes": "见附件",
///       "reminders": [2880, 720, 120]
///     }
///   ]
/// }
/// ```
enum BridgeSync {

    struct Payload: Decodable {
        let items: [Item]
    }

    struct Item: Decodable {
        let id: String?
        let title: String
        let course: String?
        let platform: String?
        let deadline: String?
        let notes: String?
        let reminders: [Int]?
    }

    enum SyncError: LocalizedError {
        case invalidURL
        case emptyBody
        case decoding

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "同步地址无效"
            case .emptyBody: return "没有收到数据"
            case .decoding: return "返回的数据格式不对"
            }
        }
    }

    static func fetch(from urlString: String, completion: @escaping (Result<[Assignment], Error>) -> Void) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            DispatchQueue.main.async { completion(.failure(SyncError.invalidURL)) }
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                    return
                }
                guard let data, !data.isEmpty else {
                    completion(.failure(SyncError.emptyBody))
                    return
                }
                guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
                    completion(.failure(SyncError.decoding))
                    return
                }
                let assignments = payload.items.compactMap { $0.toAssignment() }
                completion(.success(assignments))
            }
        }.resume()
    }

    // MARK: - 转换

    private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso8601Plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let fallbackFormatters: [DateFormatter] = {
        let formats = ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm", "yyyy-MM-dd"]
        return formats.map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            return formatter
        }
    }()

    static func parseDate(_ string: String) -> Date? {
        if let date = iso8601.date(from: string) { return date }
        if let date = iso8601Plain.date(from: string) { return date }
        for formatter in fallbackFormatters {
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }
}

extension BridgeSync.Item {
    func toAssignment() -> Assignment? {
        // 采集器没给截止时间时，照样收：归到「无截止日期」分组。
        let date = deadline.flatMap { BridgeSync.parseDate($0) }

        let source: TaskSource
        if let platform {
            if platform.contains("微助教") {
                source = .weizhujiao
            } else if platform.contains("企业微信") || platform.contains("企微") {
                source = .wecom
            } else {
                source = .personal
            }
        } else {
            source = .personal
        }

        let offsets = (reminders ?? []).compactMap { ReminderOffset(rawValue: $0) }
        return Assignment(
            title: title,
            course: course ?? "",
            source: source,
            deadline: date,
            notes: notes ?? "",
            reminders: offsets.isEmpty ? ReminderOffset.defaults : offsets,
            externalID: id
        )
    }
}
