import PhotosUI
import SwiftUI

/// 微助教手机端兜底方案：**截图 → 系统 OCR → 识别作业**，完全不需要导出链接。
///
/// 为什么需要：微助教学生身份只能从微信内 H5 链接里的 openid 拿到，而小程序不暴露网址；
/// iOS 第三方 App 也读不到微信内的 URL。用户在手机上能稳定做到的，是「截图」。
struct ScreenshotImportView: View {
    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var toastCenter: ToastCenter
    @Environment(\.dismiss) private var dismiss

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var sourceKind: TaskSource = .weizhujiao
    @State private var course = ""
    @State private var parsed: [ParsedAssignment] = []
    @State private var isProcessing = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    descriptionText
                    optionsCard
                    pickerCard

                    if isProcessing {
                        processingRow
                    }

                    if let errorMessage {
                        errorRow(errorMessage)
                    }

                    if !parsed.isEmpty {
                        resultSection
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }

            bottomBar
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: pickerItems) { items in
            process(items)
        }
    }

    // MARK: - 顶部

    private var headerBar: some View {
        HStack {
            Text("从截图识别作业")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(Theme.ink)

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("关闭")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink2)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private var descriptionText: some View {
        Text("在微助教里打开「我的作业」或课程作业页，截图（可以多张），选图后 App 会用系统 OCR 识别标题和截止时间。不需要导出链接、不需要电脑。")
            .font(.system(size: 13, weight: .regular))
            .foregroundColor(Theme.ink2)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 选项

    private var optionsCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("来源")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(Theme.ink2)

                Picker("来源", selection: $sourceKind) {
                    ForEach([TaskSource.weizhujiao, .wecom, .personal], id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                TextField("课程（可选，填了会标到每条作业上）", text: $course)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.bg)
                    )

                Text("识别依赖截图里出现「截止于 2026-12-12 23:59」这类文字；没有截止时间的作业识别不到。")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var pickerCard: some View {
        PhotosPicker(selection: $pickerItems, maxSelectionCount: 9, matching: .images) {
            HStack(spacing: 8) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 15, weight: .semibold))
                Text(pickerItems.isEmpty ? "选择截图（最多 9 张）" : "重新选择截图")
                    .font(.system(size: 15, weight: .semibold))
            }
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

    private var processingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在识别截图…")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Theme.ink2)
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private func errorRow(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12.5, weight: .regular))
            .foregroundColor(Theme.warn)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    // MARK: - 结果

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("识别到 \(parsed.count) 项")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.ink2)

            ForEach(parsed) { item in
                Card(padding: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(Theme.ink)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            if !item.course.isEmpty {
                                Text(item.course)
                                    .font(.system(size: 11.5, weight: .regular))
                                    .foregroundColor(Theme.ink3)
                            }
                            Text(Self.formatter.string(from: item.deadline))
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundColor(Theme.ink2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - 底部

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
                .opacity(0.4)

            Button {
                importAll()
            } label: {
                Text(parsed.isEmpty ? "选择截图后导入" : "导入 \(parsed.count) 项")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(parsed.isEmpty ? Theme.ink3 : .white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(parsed.isEmpty ? Theme.ink3.opacity(0.25) : Theme.accent)
                    )
            }
            .buttonStyle(.plain)
            .disabled(parsed.isEmpty)
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(Theme.bg)
    }

    // MARK: - 逻辑

    private func process(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else {
            parsed = []
            return
        }
        isProcessing = true
        errorMessage = nil
        parsed = []

        let courseValue = course
        let source = sourceKind

        Task {
            var collected: [ParsedAssignment] = []
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    continue
                }
                let lines = ImageTextOCR.lines(in: image)
                collected.append(contentsOf: ScreenshotParser.parse(
                    lines: lines,
                    course: courseValue,
                    source: source,
                    now: Date(),
                    calendar: .current
                ))
            }

            await MainActor.run {
                parsed = merge(collected)
                isProcessing = false
                if parsed.isEmpty {
                    errorMessage = "没识别出作业：确认截图里有「提交截止于 …」这样的截止时间，字别太小。"
                }
            }
        }
    }

    private func importAll() {
        guard !parsed.isEmpty else { return }
        let assignments = parsed.map { $0.makeAssignment(reminders: settings.defaultReminders) }
        let imported = store.importAssignments(assignments)
        toastCenter.show(imported > 0 ? "已从截图导入 \(imported) 项" : "这些作业之前已经导入过")
        dismiss()
    }

    private func merge(_ list: [ParsedAssignment]) -> [ParsedAssignment] {
        var seen = Set<String>()
        var output: [ParsedAssignment] = []
        for item in list {
            let key = "\(item.title)|\(Int(item.deadline.timeIntervalSince1970 / 60))"
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            output.append(item)
        }
        return output
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm 截止"
        return formatter
    }()
}
