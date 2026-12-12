import Foundation
import SwiftUI

// MARK: - 颜色

extension Color {
    /// `Color(hex: 0x4F5BD5)`
    init(hex: UInt32, alpha: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

/// 全 App 的视觉 token，取值见 docs/DESIGN.md。
enum Theme {
    static let bg = Color(hex: 0xF2F2F7)
    static let card = Color.white
    static let ink = Color(hex: 0x1C1C1E)
    static let ink2 = Color(hex: 0x8E8E93)
    static let ink3 = Color(hex: 0xC7C7CC)
    static let separator = Color(hex: 0xE5E5EA)
    static let accent = Color(hex: 0x4F5BD5)
    static let danger = Color(hex: 0xFF3B30)
    static let warn = Color(hex: 0xFF9500)
    static let soon = Color(hex: 0xFFB020)
    static let ok = Color(hex: 0x34C759)
    /// 分段控件底槽
    static let segmentTrack = Color(hex: 0xE9E9EB)

    static let pagePadding: CGFloat = 16
    static let cardRadius: CGFloat = 16
    static let groupSpacing: CGFloat = 22
}

// MARK: - 来源 chip 配色

extension TaskSource {
    var chipForeground: Color {
        switch self {
        case .weizhujiao: return Color(hex: 0x0A8F63)
        case .wecom: return Color(hex: 0x1B6BFF)
        case .personal: return Color(hex: 0x6E6E73)
        }
    }

    var chipBackground: Color {
        switch self {
        case .weizhujiao: return Color(hex: 0x0A8F63, alpha: 0.10)
        case .wecom: return Color(hex: 0x1B6BFF, alpha: 0.10)
        case .personal: return Color(hex: 0x6E6E73, alpha: 0.08)
        }
    }
}

// MARK: - 紧急度配色

extension Urgency {
    /// 倒计时文字色（充裕时用绿色）
    var color: Color {
        switch self {
        case .overdue: return Theme.danger
        case .urgent: return Theme.warn
        case .soon: return Theme.soon
        case .relaxed: return Theme.ok
        }
    }

    var pillForeground: Color {
        switch self {
        case .overdue: return Theme.danger
        case .urgent: return Theme.warn
        case .soon: return Theme.soon
        case .relaxed: return Theme.ink2
        }
    }

    var pillBackground: Color {
        switch self {
        case .overdue: return Theme.danger.opacity(0.10)
        case .urgent: return Theme.warn.opacity(0.10)
        case .soon: return Theme.soon.opacity(0.12)
        case .relaxed: return Theme.bg
        }
    }

    /// 详情页截止卡的 6% 淡色底
    var cardBackground: Color {
        color.opacity(0.06)
    }
}

// MARK: - 来源 chip

struct SourceChip: View {
    let source: TaskSource

    var body: some View {
        Text(source.displayName)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(source.chipForeground)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(source.chipBackground)
            )
    }
}

// MARK: - 课程 chip（自动配色，便于一眼区分课程）

enum CoursePalette {
    /// 背景 / 前景成对配色，避开和来源 chip 完全一样的颜色。
    static let palettes: [(background: Color, foreground: Color)] = [
        (Color(red: 0.90, green: 0.94, blue: 1.00), Color(red: 0.16, green: 0.36, blue: 0.75)),
        (Color(red: 0.90, green: 0.97, blue: 0.92), Color(red: 0.10, green: 0.45, blue: 0.25)),
        (Color(red: 1.00, green: 0.95, blue: 0.88), Color(red: 0.60, green: 0.34, blue: 0.04)),
        (Color(red: 0.95, green: 0.91, blue: 1.00), Color(red: 0.40, green: 0.22, blue: 0.68)),
        (Color(red: 0.88, green: 0.97, blue: 0.97), Color(red: 0.05, green: 0.42, blue: 0.45)),
        (Color(red: 1.00, green: 0.92, blue: 0.94), Color(red: 0.66, green: 0.16, blue: 0.30)),
        (Color(red: 0.93, green: 0.93, blue: 1.00), Color(red: 0.25, green: 0.25, blue: 0.65)),
        (Color(red: 0.94, green: 0.93, blue: 0.91), Color(red: 0.38, green: 0.28, blue: 0.18))
    ]

    static func colors(for course: String) -> (background: Color, foreground: Color) {
        var hash = 5381
        for scalar in course.unicodeScalars {
            hash = ((hash << 5) &+ hash) &+ Int(scalar.value)
        }
        let index = Int(UInt(bitPattern: hash) % UInt(palettes.count))
        return palettes[index]
    }
}

struct CourseChip: View {
    let course: String
    var compact: Bool = false

    var body: some View {
        let colors = CoursePalette.colors(for: course)
        Text(course)
            .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
            .foregroundColor(colors.foreground)
            .lineLimit(1)
            .padding(.horizontal, compact ? 6 : 7)
            .frame(height: compact ? 18 : 20)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(colors.background)
            )
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - 倒计时 pill

struct CountdownPill: View {
    let deadline: Date?
    var now: Date = Date()

    var body: some View {
        if let deadline {
            let urgency = Urgency.of(deadline, now: now)
            Text(Formatting.countdownShort(deadline, now: now))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(urgency.pillForeground)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    Capsule(style: .continuous)
                        .fill(urgency.pillBackground)
                )
        } else {
            Text("无截止")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.ink3)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    Capsule(style: .continuous)
                        .fill(Theme.bg)
                )
        }
    }
}

// MARK: - 卡片容器

/// 白底、16 圆角的卡片容器。内容自己负责内边距。
struct Card<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    init(padding: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.card)
            )
    }
}

// MARK: - 1px 分隔线

struct HairlineDivider: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(height: 1 / max(displayScale, 1))
    }
}

// MARK: - 主按钮样式

struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(fill)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

// MARK: - 分组标题

struct SectionHeader: View {
    let title: String
    var color: Color = Theme.ink2

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .kerning(0.5)
            .foregroundColor(color)
    }
}

// MARK: - 提醒档位 chip

struct ReminderChip: View {
    let offset: ReminderOffset
    let isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(offset.displayName)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isSelected ? Theme.accent : Theme.ink2)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Theme.accent.opacity(0.10) : Theme.bg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSelected ? Theme.accent : Color.clear, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 自动换行布局

/// iOS 16 的 Layout 实现：chip 一行放不下就换行。
struct WrapLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var result: [Row] = []
        var current = Row()

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let width = current.indices.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if width > maxWidth && !current.indices.isEmpty {
                result.append(current)
                current = Row(indices: [index], width: size.width, height: size.height)
            } else {
                current.indices.append(index)
                current.width = width
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty {
            result.append(current)
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height }
            + CGFloat(max(0, rows.count - 1)) * verticalSpacing
        let width = proposal.width ?? (rows.map { $0.width }.max() ?? 0)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in computeRows(maxWidth: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                x += size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }
}

// MARK: - 轻提示

struct Toast: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(Capsule(style: .continuous).fill(Color.black.opacity(0.82)))
            .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 6)
            .padding(.horizontal, 40)
    }
}

/// 全局轻提示状态：显示 2 秒后自动淡出。
final class ToastCenter: ObservableObject {
    @Published private(set) var message: String?
    private var token = 0

    func show(_ message: String) {
        token += 1
        let current = token
        self.message = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, self.token == current else { return }
            self.message = nil
        }
    }
}

struct ToastOverlay: View {
    @EnvironmentObject private var center: ToastCenter

    var body: some View {
        ZStack(alignment: .bottom) {
            if let message = center.message {
                Toast(message: message)
                    .padding(.bottom, 96)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.22), value: center.message)
        .allowsHitTesting(false)
    }
}
