import Foundation
import SwiftUI

/// 粘贴老师发在微信/QQ 群里的消息 → 自动识别作业 → 导入。
struct PasteImportView: View {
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
                VStack(alignment: .leading, spacing: 12) {
                    Text("把老师发在微信 / QQ 群里的作业消息整段粘贴进来，自动识别标题、课程、截止时间；也可以识别后手动改。")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(Theme.ink2)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    TextEditor(text: $text)
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundColor(Theme.ink)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .frame(minHeight: 150)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.card)
                        )

                    HStack(spacing: 10) {
                        Button {
                            text = ""
                            candidates = []
                            errorMessage = nil
                        } label: {
                            Text("清空")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Theme.ink2)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Theme.card)
                                )
                        }
                        .buttonStyle(.plain)

                        Button(action: recognize) {
                            Text("识别")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Theme.accent)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundColor(Theme.warn)
                    }

                    if !candidates.isEmpty {
                        Text("识别到 \(candidates.count) 项")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.ink2)
                            .padding(.top, 2)

                        ForEach(candidates) { candidate in
                            Card(padding: 12) {
                                HStack {
                                    Button {
                                        toggle(candidate.id)
                                    } label: {
                                        Image(systemName: candidate.isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 20, weight: .regular))
                                            .foregroundColor(candidate.isSelected ? Theme.ok : Theme.ink3)
                                    }
                                    .buttonStyle(.plain)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(candidate.parsed.title)
                                            .font(.system(size: 14.5, weight: .medium))
                                            .foregroundColor(Theme.ink)
                                            .lineLimit(2)
                                        HStack(spacing: 6) {
                                            if !candidate.parsed.course.isEmpty {
                                                Text(candidate.parsed.course)
                                                    .font(.system(size: 11.5, weight: .regular))
                                                    .foregroundColor(Theme.ink3)
                                            }
                                            Text(Formatting.deadlineText(candidate.parsed.deadline))
                                                .font(.system(size: 11.5, weight: .regular))
                                                .foregroundColor(Theme.ink2)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }

            bottomBar
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var headerBar: some View {
        HStack {
            Text("粘贴识别")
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

    private var selectedCount: Int {
        candidates.filter(\.isSelected).count
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.4)

            HStack(spacing: 10) {
                Button {
                    importSelected()
                } label: {
                    Text(selectedCount > 0 ? "导入 \(selectedCount) 项" : "先识别")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(selectedCount > 0 ? .white : Theme.ink3)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(selectedCount > 0 ? Theme.accent : Theme.ink3.opacity(0.25))
                        )
                }
                .buttonStyle(.plain)
                .disabled(selectedCount == 0)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(Theme.bg)
    }

    private func recognize() {
        let parsed = AssignmentParser.parse(text, defaultSource: .personal)
        candidates = parsed.map { Candidate(parsed: $0, isSelected: true) }
        errorMessage = parsed.isEmpty ? "没识别出作业：确认消息里包含截止时间（例如「截止时间：12月12日 23:59」）" : nil
    }

    private func toggle(_ id: UUID) {
        guard let index = candidates.firstIndex(where: { $0.id == id }) else { return }
        candidates[index].isSelected.toggle()
    }

    private func importSelected() {
        let picked = candidates.filter(\.isSelected).map { $0.parsed }
        guard !picked.isEmpty else { return }
        let imported = store.importAssignments(picked.map { $0.makeAssignment(reminders: settings.defaultReminders) })
        toastCenter.show(imported > 0 ? "已导入 \(imported) 项" : "这些作业之前已经导入过")
        dismiss()
    }
}
