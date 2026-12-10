import Foundation
import SwiftUI

/// 粘贴作业消息 → 自动识别 → 批量导入。
struct ImportView: View {
    private struct Candidate: Identifiable {
        var parsed: ParsedAssignment
        var isSelected: Bool

        var id: UUID { parsed.id }
    }

    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var toastCenter: ToastCenter
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var candidates: [Candidate] = []
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    descriptionText
                    editorCard
                    actionRow

                    if let errorMessage {
                        errorRow(errorMessage)
                    }

                    if !candidates.isEmpty {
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
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        HStack {
            Text("导入作业")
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

    // MARK: - 说明

    private var descriptionText: some View {
        Text("把微助教、企业微信里的作业消息复制过来，自动识别标题、课程、截止时间。来源会标注为对应平台。")
            .font(.system(size: 13, weight: .regular))
            .foregroundColor(Theme.ink2)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 输入框

    private var editorCard: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholderText)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .lineSpacing(3)
                    .padding(.horizontal, 17)
                    .padding(.vertical, 14)
                    .allowsHitTesting(false)
            }

            TextEditor(text: $text)
                .font(.system(size: 14.5, weight: .regular))
                .foregroundColor(Theme.ink)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 150)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 1)
        )
    }

    private var placeholderText: String {
        "【微助教】李老师 在《高等数学》中发布了新作业\n作业标题：第 3 章习题\n截止时间：2026-12-12 23:59"
    }

    // MARK: - 粘贴 / 识别

    private var actionRow: some View {
        HStack(spacing: 10) {
            PasteButton(payloadType: String.self) { strings in
                guard let pasted = strings.first, !pasted.isEmpty else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    text = pasted
                    candidates = []
                    errorMessage = nil
                }
            }
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .controlSize(.large)
            .frame(maxWidth: .infinity)

            Button {
                recognize()
            } label: {
                Text("识别")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(canRecognize ? Theme.accent : Theme.ink3)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canRecognize)
            .frame(maxWidth: .infinity)
        }
    }

    private var canRecognize: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func recognize() {
        let parsed = AssignmentParser.parse(text)
        guard !parsed.isEmpty else {
            withAnimation(.easeInOut(duration: 0.2)) {
                candidates = []
                errorMessage = "没找到截止时间，请检查文案，或手动添加"
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            candidates = parsed.map { Candidate(parsed: $0, isSelected: true) }
            errorMessage = nil
        }
    }

    // MARK: - 识别失败

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.danger)

            Text(message)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Theme.danger)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 识别结果

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "识别结果")

            Card {
                VStack(spacing: 0) {
                    ForEach(candidates) { candidate in
                        candidateRow(candidate)
                        if candidate.id != candidates.last?.id {
                            HairlineDivider().padding(.horizontal, 16)
                        }
                    }
                }
            }
        }
    }

    private func candidateRow(_ candidate: Candidate) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                toggleCandidate(candidate.id)
            }
        } label: {
            HStack(spacing: 12) {
                selectionCircle(isOn: candidate.isSelected)

                VStack(alignment: .leading, spacing: 5) {
                    Text(candidate.parsed.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Theme.ink)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        SourceChip(source: candidate.parsed.source)

                        Text(metaText(candidate.parsed))
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func selectionCircle(isOn: Bool) -> some View {
        ZStack {
            Circle()
                .strokeBorder(isOn ? Theme.accent : Theme.ink3, lineWidth: 1.6)
                .frame(width: 22, height: 22)
                .opacity(isOn ? 0 : 1)

            Circle()
                .fill(Theme.accent)
                .frame(width: 22, height: 22)
                .opacity(isOn ? 1 : 0)

            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .opacity(isOn ? 1 : 0)
        }
        .frame(width: 24, height: 24)
    }

    private func metaText(_ parsed: ParsedAssignment) -> String {
        var parts: [String] = []
        if !parsed.course.isEmpty {
            parts.append(parsed.course)
        }
        parts.append(Formatting.deadlineText(parsed.deadline))
        return parts.joined(separator: " · ")
    }

    private func toggleCandidate(_ id: UUID) {
        guard let index = candidates.firstIndex(where: { $0.id == id }) else { return }
        candidates[index].isSelected.toggle()
    }

    // MARK: - 底部

    private var selectedCount: Int {
        candidates.reduce(0) { $0 + ($1.isSelected ? 1 : 0) }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Button(action: performImport) {
                Text("导入 \(selectedCount) 项")
            }
            .buttonStyle(PrimaryButtonStyle(fill: selectedCount > 0 ? Theme.accent : Theme.ink3))
            .disabled(selectedCount == 0)
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .background(Theme.bg)
        .overlay(alignment: .top) {
            HairlineDivider()
        }
    }

    private func performImport() {
        let selected = candidates.filter { $0.isSelected }
        guard !selected.isEmpty else { return }

        let assignments = selected.map { $0.parsed.makeAssignment(reminders: settings.defaultReminders) }
        let imported = store.importAssignments(assignments)

        text = ""
        candidates = []
        errorMessage = nil
        dismiss()
        toastCenter.show(imported > 0 ? "已导入 \(imported) 项" : "这些作业已经在列表里了")
    }
}
