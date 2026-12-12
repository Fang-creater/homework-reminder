import Foundation
import SwiftUI

/// 主页：按截止时间分组的待办清单。
struct AssignmentListView: View {
    enum Tab: Equatable {
        case active
        case completed
    }

    @EnvironmentObject private var store: AssignmentStore
    @ObservedObject private var background = BackgroundImageStore.shared

    var onSources: () -> Void
    var onSettings: () -> Void
    var onAdd: () -> Void
    var onPasteImport: () -> Void
    var onSelect: (UUID) -> Void

    @State private var tab: Tab = .active
    @State private var selectedCourse: String?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                header
                segmentedControl
                courseIndex
                content
            }

            floatingAddButton
        }
        .background {
            backgroundView
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var backgroundView: some View {
        if let image = background.image {
            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                Color.white.opacity(0.55)
            }
        } else {
            Theme.bg
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("作业提醒")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(Theme.ink)
                summaryText
            }

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                headerButton(symbol: "antenna.radiowaves.left.and.right", action: onSources)
                headerButton(symbol: "gearshape", action: onSettings)
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    private var summaryText: some View {
        Group {
            if let course = selectedCourse {
                let count = store.assignments.filter { !$0.isCompleted && $0.course == course }.count
                if count == 0 {
                    Text("\(course)：暂无待办")
                } else if let next = store.activeAssignments.first(where: { $0.course == course && ($0.deadline ?? .distantFuture) > Date() }) {
                    Text("\(course)：\(count) 项 · 最近：\(next.title) \(Formatting.countdownShort(next.deadline))")
                } else {
                    Text("\(course)：\(count) 项待完成")
                }
            } else if store.pendingCount == 0 {
                Text("全部完成，休息一下")
            } else if let next = store.activeAssignments.first(where: { ($0.deadline ?? .distantFuture) > Date() }) {
                Text("\(store.pendingCount) 项待完成 · 最近：\(next.title) \(Formatting.countdownShort(next.deadline))")
            } else {
                Text("\(store.pendingCount) 项待完成 · 都已经到期了")
            }
        }
        .font(.system(size: 13, weight: .regular))
        .foregroundColor(Theme.ink2)
        .lineLimit(1)
    }

    private func headerButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(Theme.ink)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 分段控件

    private var segmentedControl: some View {
        HStack(spacing: 4) {
            segment(title: "待办", isSelected: tab == .active) {
                switchTab(.active)
            }
            segment(title: "已完成", isSelected: tab == .completed) {
                switchTab(.completed)
            }
        }
        .padding(3)
        .background(Capsule(style: .continuous).fill(Theme.segmentTrack))
        .padding(.horizontal, Theme.pagePadding)
        .padding(.bottom, 16)
    }

    private func segment(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(isSelected ? Theme.ink : Theme.ink2)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? Theme.card : Color.clear)
                        .shadow(
                            color: Color.black.opacity(isSelected ? 0.08 : 0),
                            radius: 3,
                            x: 0,
                            y: 1
                        )
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func switchTab(_ newTab: Tab) {
        withAnimation(.easeInOut(duration: 0.2)) {
            tab = newTab
        }
    }

    // MARK: - 课程索引

    @ViewBuilder
    private var courseIndex: some View {
        let courses = store.courseIndex()
        if !courses.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    courseChip(title: "全部", count: store.pendingCount, isSelected: selectedCourse == nil) {
                        selectedCourse = nil
                    }
                    ForEach(courses, id: \.course) { item in
                        courseChip(title: item.course, count: item.pending, isSelected: selectedCourse == item.course) {
                            selectedCourse = selectedCourse == item.course ? nil : item.course
                        }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
            }
            .padding(.bottom, 12)
        }
    }

    private func courseChip(title: String, count: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let palette = CoursePalette.colors(for: title)
        let background = isSelected ? Theme.accent.opacity(0.10) : (title == "全部" ? Theme.card : palette.background)
        let foreground = isSelected ? Theme.accent : (title == "全部" ? Theme.ink : palette.foreground)
        return Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .lineLimit(1)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isSelected ? Theme.accent : (title == "全部" ? Theme.ink2 : palette.foreground))
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? Theme.card : Theme.segmentTrack)
                        )
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(foreground)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(background)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent.opacity(0.55) : Color.clear, lineWidth: 1)
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 列表

    private var content: some View {
        ScrollView(showsIndicators: false) {
            if tab == .active {
                activeContent
            } else {
                completedContent
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.assignments)
        .animation(.easeInOut(duration: 0.2), value: tab)
    }

    @ViewBuilder
    private var activeContent: some View {
        let groups = store.groupedActive(course: selectedCourse)
        let visible = store.activeAssignments.filter { selectedCourse == nil || $0.course == selectedCourse }
        LazyVStack(alignment: .leading, spacing: Theme.groupSpacing) {
            if visible.isEmpty {
                if let course = selectedCourse {
                    VStack(spacing: 10) {
                        Image(systemName: "books.vertical")
                            .font(.system(size: 40, weight: .light))
                            .foregroundColor(Theme.ink3)
                        Text("「\(course)」没有待办")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Theme.ink)
                        Button("查看全部课程") {
                            selectedCourse = nil
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.accent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else {
                    emptyState
                }
            } else {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: group.group.title, color: groupColor(group.group))

                        Card {
                            VStack(spacing: 0) {
                                ForEach(group.items) { item in
                                    AssignmentRowView(
                                        assignment: item,
                                        onTap: { onSelect(item.id) },
                                        onToggle: { toggle(item) }
                                    )
                                    if item.id != group.items.last?.id {
                                        HairlineDivider().padding(.horizontal, 16)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 2)
        .padding(.bottom, 110)
    }

    @ViewBuilder
    private var completedContent: some View {
        let titles = selectedCourse == nil ? store.completedAssignments : store.completedAssignments.filter { $0.course == selectedCourse }
        LazyVStack(alignment: .leading, spacing: 0) {
            if titles.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 44, weight: .light))
                        .foregroundColor(Theme.ink3)
                        .padding(.bottom, 2)
                    Text("还没有完成的作业")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Theme.ink)
                    Text("点一下勾选圈，作业就会移动到这里")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(Theme.ink2)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 32)
                .padding(.top, 72)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "已完成")
                    Card {
                        VStack(spacing: 0) {
                            ForEach(titles) { item in
                                AssignmentRowView(
                                    assignment: item,
                                    onTap: { onSelect(item.id) },
                                    onToggle: { toggle(item) }
                                )
                                if item.id != titles.last?.id {
                                    HairlineDivider().padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 2)
        .padding(.bottom, 110)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 44, weight: .light))
                .foregroundColor(Theme.ink3)
                .padding(.bottom, 2)
            Text("没有待办")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.ink)
            Text("点右下角 ＋ 添加，或点右上角连接微助教、企业微信课程平台，之后会自动读取")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Theme.ink2)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            Button(action: onSources) {
                Text("连接数据源")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 72)
    }

    // MARK: - 悬浮 ＋

    private var floatingAddButton: some View {
        Menu {
            Button {
                onAdd()
            } label: {
                Label("手动新建", systemImage: "square.and.pencil")
            }
            Button {
                onPasteImport()
            } label: {
                Label("粘贴老师消息识别", systemImage: "doc.on.clipboard")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .medium))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Theme.accent))
                .shadow(color: Color.black.opacity(0.16), radius: 15, x: 0, y: 10)
                .contentShape(Circle())
        }
        .padding(.trailing, 20)
        .padding(.bottom, 28)
        .accessibilityLabel("新建作业")
    }

    // MARK: - 辅助

    private func groupColor(_ group: DeadlineGroup) -> Color {
        switch group {
        case .overdue: return Theme.danger
        case .today: return Theme.warn
        case .tomorrow, .thisWeek, .later: return Theme.ink2
        case .noDeadline: return Theme.ink3
        }
    }

    private func toggle(_ assignment: Assignment) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            store.toggleCompletion(assignment.id)
        }
    }
}
