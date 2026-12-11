import Foundation
import UIKit
import Vision

/// 识别统一身份认证的图片验证码（4 位左右的字母数字）。
///
/// 只做「尽力而为」：识别不出或置信度不够就返回 nil，让用户手输；不会因为识别错而反复尝试。
enum CaptchaOCR {

    static func recognize(_ image: UIImage) -> String? {
        guard let cgImage = image.cgImage else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        let pieces: [String] = (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first?.string
        }
        var text = pieces.joined()
        text = text.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        text = text.uppercased()

        // HUSTPass 的验证码是 4 位；保险起见接受 3~6 位纯字母数字
        guard (3...6).contains(text.count) else { return nil }
        return text
    }
}
