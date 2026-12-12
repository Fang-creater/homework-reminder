import Foundation
import SwiftUI

/// 新建 / 编辑作业（底部 sheet）。
struct AssignmentEditorView: View {
    enum Mode {
        case create
        case edit(Assignment)
    }

    let mode: Mode

    @EnvironmentObject private var store: AssignmentStore
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var course: String
    @State private var source: TaskSource
    @State private var deadline: Date
    @State private var hasDeadline: Bool
    @State private var reminders: [ReminderOffset]
    @State private var notes: String

    init(mode: Mode, defaultReminders: [ReminderOffset]) {
        self.mode = mode
        switch mode {
        case .create:
            _title = State(initialValue: "")
            _course = State(initialValue: "")
            _source = State(initialValue: .personal)
            _deadline = State(initialValue: Self.defaultDeadline())
            _hasDeadline = State(initialValue: true)
            _reminders = State(initialValue: defaultReminders)
            _notes = State(initialValue: "")
        case .edit(let assignment):
            _title = State(initialValue: assignment.title)
            _course = State(initialValue: assignment.course)
            _source = State(initialValue: assignment.source)
            _deadline = State(initialValue: assignment.deadline ?? Self.defaultDeadline())
            _hasDeadline = State(initialValue: assignment.deadline != nil)
            _reminders = State(initialValue: assignment.reminders)
            _notes = State(initialValue: assignment.notes)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    basicCard
                    sourceCard
                    deadlineCard
                    reminderCard
                    notesCard
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        ZStack {
            Text(modeTitle)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.ink)

            HStack {
                Button {
                    dismiss()
                } label: {
                    Text("取消")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: save) {
                    Text("保存")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(canSave ? Theme.accent : Theme.ink3)
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    private var modeTitle: String {
        if case .edit = mode {
            return "编辑作业"
        }
        return "新建作业"
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - 标题 / 课程

    private var basicCard: some View {
        Card(padding: 16) {
            VStack(spacing: 12) {
                fieldRow(label: "标题") {
                    TextField("如：高等数学 第 3 章习题", text: $title)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(Theme.ink)
                }

                HairlineDivider()

                fieldRow(label: "课程") {
                    TextField("可不填", text: $course)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(Theme.ink)
                }
            }
        }
    }

    private func fieldRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(Theme.ink2)
                .frame(width: 40, alignment: .leading)
            content()
        }
    }

    // MARK: - 来源

    private var sourceCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("来源")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink2)

                HStack(spacing: 8) {
                    ForEach(TaskSource.allCases) { item in
                        sourceChip(item)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sourceChip(_ item: TaskSource) -> some View {
        let selected = source == item
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                source = item
            }
        } label: {
            Text(item.displayName)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(selected ? .white : item.chipForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? item.chipForeground : item.chipBackground)
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 截止时间

    private var deadlineCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("截止时间")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink2)

                    Spacer()

                    Text(Formatting.deadlineText(hasDeadline ? deadline : nil))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(hasDeadline ? Theme.ink : Theme.ink3)
                }

                Toggle(isOn: $hasDeadline) {
                    Text("没有截止日期（平台上就是长期作业）")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }
                .tint(Theme.accent)

                if hasDeadline {
                    HStack(spacing: 10) {
                        DatePicker("日期", selection: $deadline, displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(CompactDatePickerStyle())

                        DatePicker("时间", selection: $deadline, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .datePickerStyle(CompactDatePickerStyle())

                        Spacer(minLength: 0)
                    }
                } else {
                    Text("无截止日期的作业会归到「无截止日期」分组，不排提醒。")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(Theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 提醒

    private var reminderCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("提醒")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink2)

                WrapLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(ReminderOffset.allCases) { offset in
                        ReminderChip(
                            offset: offset,
                            isSelected: reminders.contains(offset),
                            action: { toggleReminder(offset) }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 备注

    private var notesCard: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("备注")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Theme.ink2)

                ZStack(alignment: .topLeading) {
                    if notes.isEmpty {
                        Text("补充说明（可选）")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(Theme.ink3)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $notes)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 96)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 动作

    private func toggleReminder(_ offset: ReminderOffset) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if let index = reminders.firstIndex(of: offset) {
                reminders.remove(at: index)
            } else {
                reminders.append(offset)
                reminders.sort { $0.minutes > $1.minutes }
            }
        }
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let trimmedCourse = course.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let sortedReminders = reminders.sorted { $0.minutes > $1.minutes }
        let finalDeadline: Date? = hasDeadline ? deadline : nil

        switch mode {
        case .create:
            store.add(
                Assignment(
                    title: trimmedTitle,
                    course: trimmedCourse,
                    source: source,
                    deadline: finalDeadline,
                    notes: trimmedNotes,
                    reminders: sortedReminders
                )
            )
        case .edit(let original):
            var updated = original
            updated.title = trimmedTitle
            updated.course = trimmedCourse
            updated.source = source
            updated.deadline = finalDeadline
            updated.notes = trimmedNotes
            updated.reminders = sortedReminders
            store.update(updated)
        }

        dismiss()
    }

    // MARK: - 默认截止时间

    private static func defaultDeadline() -> Date {
        let calendar = Calendar.current
        let base = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        var components = calendar.dateComponents([.year, .month, .day], from: base)
        components.hour = 23
        components.minute = 59
        return calendar.date(from: components) ?? base
    }
}
