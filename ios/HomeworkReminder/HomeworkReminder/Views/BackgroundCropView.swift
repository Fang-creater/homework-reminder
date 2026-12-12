import SwiftUI

/// 选背景图后的裁剪界面：拖动 + 双指缩放，框出想要的那一块（按手机屏幕比例）。
struct BackgroundCropView: View {
    let image: UIImage
    /// 宽 / 高（主页背景按屏幕比例裁，例如 390 / 844）
    let aspect: CGFloat
    let onConfirm: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let frameHeight = min(proxy.size.height * 0.60, 560)
            let frameWidth = min(frameHeight * aspect, proxy.size.width - 40)
            let actualHeight = frameWidth / aspect

            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    Text("选择背景区域")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                    Text("拖动移动，双指缩放；框内就是主页最终显示的部分")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(.white.opacity(0.65))
                }
                .padding(.top, 12)

                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .frame(
                            width: image.size.width * baseScale(frameWidth: frameWidth, frameHeight: actualHeight) * scale,
                            height: image.size.height * baseScale(frameWidth: frameWidth, frameHeight: actualHeight) * scale
                        )
                        .offset(offset)
                        .position(x: frameWidth / 2, y: actualHeight / 2)
                }
                .frame(width: frameWidth, height: actualHeight)
                .clipped()
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white, lineWidth: 2)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            offset = clampedOffset(
                                CGSize(width: lastOffset.width + value.translation.width,
                                       height: lastOffset.height + value.translation.height),
                                frameWidth: frameWidth,
                                frameHeight: actualHeight
                            )
                        }
                        .onEnded { _ in lastOffset = offset }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            scale = min(4, max(1, lastScale * value))
                            offset = clampedOffset(offset, frameWidth: frameWidth, frameHeight: actualHeight)
                        }
                        .onEnded { _ in
                            lastScale = scale
                            lastOffset = offset
                        }
                )

                Text("\(Int(scale * 100))%")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))

                Spacer(minLength: 0)

                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Text("取消")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.white.opacity(0.12))
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        guard let cropped = makeCroppedImage(frameWidth: frameWidth, frameHeight: actualHeight) else {
                            dismiss()
                            return
                        }
                        onConfirm(cropped)
                        dismiss()
                    } label: {
                        Text("使用这个区域")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Theme.accent)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
    }

    // MARK: - 计算

    private func baseScale(frameWidth: CGFloat, frameHeight: CGFloat) -> CGFloat {
        max(frameWidth / image.size.width, frameHeight / image.size.height)
    }

    private func clampedOffset(_ proposed: CGSize, frameWidth: CGFloat, frameHeight: CGFloat) -> CGSize {
        let drawScale = baseScale(frameWidth: frameWidth, frameHeight: frameHeight) * scale
        let maxX = max(0, (image.size.width * drawScale - frameWidth) / 2)
        let maxY = max(0, (image.size.height * drawScale - frameHeight) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, proposed.width)),
            height: min(maxY, max(-maxY, proposed.height))
        )
    }

    private func makeCroppedImage(frameWidth: CGFloat, frameHeight: CGFloat) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let drawScale = baseScale(frameWidth: frameWidth, frameHeight: frameHeight) * scale

        // 框相对图片左上角的像素坐标
        let cropWidth = frameWidth / drawScale
        let cropHeight = frameHeight / drawScale
        let originX = (image.size.width - cropWidth) / 2 - offset.width / drawScale
        let originY = (image.size.height - cropHeight) / 2 - offset.height / drawScale

        let pixelScale = CGFloat(cgImage.width) / image.size.width
        var rect = CGRect(
            x: originX * pixelScale,
            y: originY * pixelScale,
            width: cropWidth * pixelScale,
            height: cropHeight * pixelScale
        )
        rect = rect.intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        guard rect.width > 10, rect.height > 10 else { return nil }

        guard let cropped = cgImage.cropping(to: rect) else { return nil }

        // 输出尺寸：宽 1170（3x 390），保持手机屏幕比例
        let targetWidth: CGFloat = 1170
        let targetHeight = targetWidth / aspect
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetWidth, height: targetHeight))
        let output = UIImage(cgImage: cropped, scale: pixelScale, orientation: image.imageOrientation)
        return renderer.image { _ in
            output.draw(in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        }
    }
}
