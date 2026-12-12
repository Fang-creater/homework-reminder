import UIKit

/// 自定义主页背景图：用户从相册选一张，缩小后存本机；不联网、不上传。
final class BackgroundImageStore: ObservableObject {
    static let shared = BackgroundImageStore()

    @Published private(set) var image: UIImage?

    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = base.appendingPathComponent("HomeworkReminder", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("background.jpg")
        image = UIImage(contentsOfFile: fileURL.path)
    }

    /// 存图：长边缩到 2200 以内，避免原图太大占空间。
    func save(_ source: UIImage) {
        let resized = Self.downscaled(source, maxDimension: 2200)
        guard let data = resized.jpegData(compressionQuality: 0.85) else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
            image = UIImage(data: data)
        } catch {
            // 写失败就保持原样
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        image = nil
    }

    private static func downscaled(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return image }

        let scale = maxDimension / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
