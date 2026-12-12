import CoreImage
import Foundation
import UIKit
import Vision

/// 识别统一身份认证的图片验证码。
///
/// 做法：放大 4 倍 → 灰度/对比度/saturation/二值化/反色多个变体，
/// 每个变体跑一遍 Vision OCR，多候选按置信度排序；
/// HUSTPass 是纯数字验证码，额外做 O→0、I/L→1、S→5… 的字母纠错，长度 4 优先。
enum CaptchaOCR {

    private static let context = CIContext(options: [:])

    /// HUSTPass 是 4 位；expectedLength 用于在多候选中优选。
    static func recognize(_ image: UIImage, expectedLength: Int = 4) -> String? {
        var candidates: [(text: String, score: Float)] = []
        for variant in variants(of: image) {
            candidates.append(contentsOf: recognizeAll(in: variant))
        }

        let valid = candidates.filter { (3...6).contains($0.text.count) }
        guard !valid.isEmpty else { return nil }

        // 纯数字纠错：验证码是数字时，OCR 常把 0/1/5/8 认成 O/I/S/B
        let digitCandidates: [(text: String, score: Float)] = valid.compactMap { candidate in
            let mapped = mapLettersToDigits(candidate.text)
            guard mapped.count == candidate.text.count,
                  mapped.allSatisfy({ $0.isNumber }) else { return nil }
            return (mapped, candidate.score + 0.05)
        }

        let digitExact = digitCandidates.filter { $0.text.count == expectedLength }
        if let best = digitExact.max(by: { $0.score < $1.score }) {
            return best.text
        }
        if expectedLength == 4, let best = digitCandidates.max(by: { $0.score < $1.score }) {
            return best.text
        }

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

        // 提高饱和度：HUSTPass 是「白底 + 彩色数字」，饱和度能突出数字
        let saturated = scaled.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 2.6,
            kCIInputContrastKey: 1.6,
            kCIInputBrightnessKey: -0.04
        ])
        if let cgImage = context.createCGImage(saturated, from: saturated.extent) {
            results.append(cgImage)
        }

        // 不同阈值二值化（有些背景噪声用阈值切掉后更清楚）
        for threshold in [0.35, 0.5, 0.65] {
            if let thresholdFilter = CIFilter(name: "CIColorThreshold") {
                thresholdFilter.setValue(enhanced, forKey: kCIInputImageKey)
                thresholdFilter.setValue(threshold, forKey: "inputThreshold")
                if let output = thresholdFilter.outputImage,
                   let cgImage = context.createCGImage(output, from: output.extent) {
                    results.append(cgImage)
                }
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

    private static func mapLettersToDigits(_ text: String) -> String {
        let mapping: [Character: Character] = [
            "O": "0", "Q": "0", "D": "0",
            "I": "1", "L": "1", "T": "7",
            "Z": "2", "S": "5", "B": "8",
            "G": "6", "A": "4", "E": "8", "P": "9"
        ]
        return String(text.map { mapping[$0] ?? $0 })
    }
}
