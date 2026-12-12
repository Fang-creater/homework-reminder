import CoreImage
import Foundation
import UIKit
import Vision

/// 识别统一身份认证的图片验证码（4 位左右的字母/数字）。
///
/// 做法：先把图片放大、灰度化、增强对比度，再做二值化/反色，
/// 每个变体都跑一遍 Vision OCR，取「长度符合 + 置信度最高」的结果。
/// 仍然识别不出就返回 nil，交给用户手输，不会瞎猜。
enum CaptchaOCR {

    private static let context = CIContext(options: [:])

    /// HUSTPass 的验证码是 4 位；expectedLength 用于在多候选中优选。
    static func recognize(_ image: UIImage, expectedLength: Int = 4) -> String? {
        var candidates: [(text: String, score: Float)] = []
        for variant in variants(of: image) {
            candidates.append(contentsOf: recognizeAll(in: variant))
        }

        let valid = candidates.filter { (3...6).contains($0.text.count) }
        let exact = valid.filter { $0.text.count == expectedLength }
        let pool = exact.isEmpty ? valid : exact
        return pool.max(by: { $0.score < $1.score })?.text
    }

    // MARK: - 图片预处理

    private static func variants(of image: UIImage) -> [CGImage] {
        var results: [CGImage] = []
        if let cgImage = image.cgImage {
            results.append(cgImage)
        }

        guard let input = CIImage(image: image) else { return results }

        // 放大 4 倍：小验证码直接 OCR 很容易把 1/l、0/O 认错
        let scaled = input.transformed(by: CGAffineTransform(scaleX: 4, y: 4))

        // 灰度 + 提高对比度
        let enhanced = scaled.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 0,
            kCIInputContrastKey: 2.2,
            kCIInputBrightnessKey: 0.02
        ])
        if let cgImage = context.createCGImage(enhanced, from: enhanced.extent) {
            results.append(cgImage)
        }

        // 二值化（有些验证码背景噪声用阈值切掉后更清楚）
        if let thresholdFilter = CIFilter(name: "CIColorThreshold") {
            thresholdFilter.setValue(enhanced, forKey: kCIInputImageKey)
            thresholdFilter.setValue(0.5, forKey: "inputThreshold")
            if let output = thresholdFilter.outputImage,
               let cgImage = context.createCGImage(output, from: output.extent) {
                results.append(cgImage)
            }
        }

        // 反色（深底亮字时有效）
        let inverted = enhanced.applyingFilter("CIColorInvert")
        if let cgImage = context.createCGImage(inverted, from: inverted.extent) {
            results.append(cgImage)
        }

        return results
    }

    // MARK: - OCR

    private static func recognizeAll(in cgImage: CGImage) -> [(text: String, score: Float)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.08

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        var results: [(text: String, score: Float)] = []
        for observation in request.results ?? [] {
            for candidate in observation.topCandidates(3) {
                let normalized = normalize(candidate.string)
                guard !normalized.isEmpty else { continue }
                results.append((normalized, candidate.confidence))
            }
        }
        return results
    }

    private static func normalize(_ raw: String) -> String {
        let kept = raw.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(kept.map { Character($0) }).uppercased()
    }
}
