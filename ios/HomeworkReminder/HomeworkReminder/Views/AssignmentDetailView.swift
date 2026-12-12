import Foundation
import SwiftUI

/// 作业详情（底部 sheet）：截止卡、提醒管理、备注、完成 / 删除。
struct AssignmentDetailView: View {
    let assignmentID: UUID

    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showEditor = false
    @State private var showDeleteConfirm = false

    var body: some View {
        ZStack {
            if let assignment = store.assignment(id: assignmentID) {
                content(assignment)
            } else {
                missingView
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showEditor) {
            if let assignment = store.assignment(id: assignmentID) {
                AssignmentEditorView(
                    mode: .edit(assignment),
                    defaultReminders: settings.defaultReminders
                )
            }
        }
        .alert("删除这项作业？", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                store.delete(id: assignmentID)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不可恢复，相关提醒也会一并取消。")
        }
    }

    // MARK: - 内容

    private func content(_ assignment: Assignment) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header(assignment)
                deadlineCard(assignment)
                reminderCard(assignment)
                remindersSyncCard(assignment)
                notesCard(assignment)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar(assignment)
        }
    }

    private func header(_ assignment: Assignment) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(assignment.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    SourceChip(source: assignment.source)

                    if !assignment.course.isEmpty {
                        Text(assignment.course)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            Button {
                showEditor = true
            } label: {
                Text("编辑")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func deadlineCard(_ assignment: Assignment) -> some View {
        let urgency = assignment.deadline.map { Urgency.of($0) }
        return VStack(alignment: .leading, spacing: 6) {
            Text(Formatting.deadlineText(assignment.deadline))
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.ink)

            if urgency != nil {
                Text(Formatting.countdown(assignment.deadline))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(urgency?.color ?? Theme.ink2)
            } else {
                Text("这个作业在平台上没有截止日期")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(Theme.ink2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(urgency?.cardBackground ?? Theme.card)
        )
    }

    private func reminderCard(_ assignment: Assignment) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("提醒")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.ink)

                Text(reminderDescription(assignment))
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(Theme.ink2)

                WrapLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(ReminderOffset.displayCases(for: assignment.reminders)) { offset in
                        ReminderChip(
                            offset: offset,
                            isSelected: assignment.reminders.contains(offset),
                            action: { toggleReminder(offset, on: assignment) }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func remindersSyncCard(_ assignment: Assignment) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("提醒事项")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.ink)

                if assignment.deadline == nil {
                    Text("无截止日期，不会创建提醒事项")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(Theme.ink2)
                } else {
                    Toggle(isOn: Binding(
                        get: { assignment.syncsToReminders },
                        set: { newValue in
                            var updated = assignment
                            updated.syncToReminders = newValue
                            store.update(updated)
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("同步到「提醒事项」")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundColor(Theme.ink)
                            Text("提前 \(ReminderOffset(minutes: assignment.remindersLead).plainName) 提醒一次（在编辑页可改）")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundColor(Theme.ink2)
                        }
                    }
                    .tint(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func reminderDescription(_ assignment: Assignment) -> String {
        guard assignment.deadline != nil else {
            return "无截止日期，不排提醒"
        }
        guard !assignment.reminders.isEmpty else {
            return "未设置提醒，点下方标签添加"
        }
        let sorted = assignment.reminders.sorted { $0.minutes > $1.minutes }
        return "共 \(sorted.count) 次 · \(Formatting.reminderSummary(sorted))"
    }

    private func notesCard(_ assignment: Assignment) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("备注")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.ink)

                Text(assignment.notes.isEmpty ? "无备注内容" : assignment.notes)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(assignment.notes.isEmpty ? Theme.ink3 : Theme.ink2)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func bottomBar(_ assignment: Assignment) -> some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    store.setCompleted(assignment.id, completed: !assignment.isCompleted)
                }
            } label: {
                Text(assignment.isCompleted ? "标记为未完成" : "标记为已完成")
            }
            .buttonStyle(PrimaryButtonStyle())

            Button {
                showDeleteConfirm = true
            } label: {
                Text("删除作业")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Theme.danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(Theme.bg)
        .overlay(alignment: .top) {
            HairlineDivider()
        }
    }

    private var missingView: some View {
        VStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.system(size: 34, weight: .light))
                .foregroundColor(Theme.ink3)
            Text("这项作业已被删除")
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(Theme.ink2)
            Button {
                dismiss()
            } label: {
                Text("关闭")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    // MARK: - 动作

    private func toggleReminder(_ offset: ReminderOffset, on assignment: Assignment) {
        var updated = assignment
        if let index = updated.reminders.firstIndex(of: offset) {
            updated.reminders.remove(at: index)
        } else {
            updated.reminders.append(offset)
            updated.reminders.sort { $0.minutes > $1.minutes }
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            store.update(updated)
        }
    }
}
