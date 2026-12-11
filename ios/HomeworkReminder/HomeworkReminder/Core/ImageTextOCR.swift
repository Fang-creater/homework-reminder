import Foundation
import UIKit
import Vision

/// 用系统 Vision 识别截图里的文字（中文 + 英文），按行返回。
///
/// 用途：微助教在小程序里拿不到网址、手机上也没法导出链接时，
/// 用户直接截图作业页面，App 识别截图里的「作业标题 / 提交截止」。
enum ImageTextOCR {

    static func lines(in image: UIImage) -> [String] {
        guard let cgImage = image.cgImage else { return [] }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["zh-Hans", "en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        let observations = (request.results ?? []).sorted { left, right in
            let leftY = left.boundingBox.midY
            let rightY = right.boundingBox.midY
            if abs(leftY - rightY) > 0.012 {
                return leftY > rightY
            }
            return left.boundingBox.minX < right.boundingBox.minX
        }

        return observations.compactMap { observation in
            observation.topCandidates(1).first?.string
        }
    }
}
