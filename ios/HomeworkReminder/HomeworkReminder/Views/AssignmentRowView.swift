import Foundation
import SwiftUI

/// 列表行：勾选圈 + 标题 + 来源/课程/截止 + 倒计时 pill。
struct AssignmentRowView: View {
    let assignment: Assignment
    var onTap: () -> Void
    var onToggle: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            checkButton
            rowButton
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
    }

    // MARK: - 勾选圈

    private var checkButton: some View {
        Button(action: onToggle) {
            ZStack {
                Circle()
                    .strokeBorder(Theme.ink3, lineWidth: 1.6)
                    .frame(width: 22, height: 22)
                    .opacity(assignment.isCompleted ? 0 : 1)

                Circle()
                    .fill(Theme.ok)
                    .frame(width: 22, height: 22)
                    .opacity(assignment.isCompleted ? 1 : 0)

                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .opacity(assignment.isCompleted ? 1 : 0)
            }
            .frame(width: 30, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(assignment.isCompleted ? "标记为未完成" : "标记为已完成")
    }

    // MARK: - 标题与元信息

    private var rowButton: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 4) {
                Text(assignment.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(assignment.isCompleted ? Theme.ink2 : Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                metaLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var metaLine: some View {
        HStack(spacing: 6) {
            SourceChip(source: assignment.source)

            Text(metaText)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundColor(Theme.ink2)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private var metaText: String {
        var parts: [String] = []
        if !assignment.course.isEmpty {
            parts.append(assignment.course)
        }
        parts.append(Formatting.deadlineText(assignment.deadline))
        return parts.joined(separator: " · ")
    }

    // MARK: - 右侧

    @ViewBuilder
    private var trailing: some View {
        if assignment.isCompleted {
            if let completedAt = assignment.completedAt {
                Text(Formatting.completedText(completedAt))
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .lineLimit(1)
            }
        } else {
            CountdownPill(deadline: assignment.deadline)
        }
    }
}
