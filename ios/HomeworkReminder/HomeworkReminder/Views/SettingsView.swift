import Foundation
import PhotosUI
import SwiftUI

/// 设置（底部 sheet）：提醒、数据、关于。数据源入口在主页右上角。
struct SettingsView: View {
    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var toastCenter: ToastCenter
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var reminders = RemindersSync.shared
    @ObservedObject private var background = BackgroundImageStore.shared

    @State private var showClearConfirm = false
    @State private var backgroundItem: PhotosPickerItem?
    @State private var cropItem: CropItem?

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    reminderCard
                    remindersSyncCard
                    appearanceCard
                    dataCard
                    aboutCard
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .alert("清空已完成的作业？", isPresented: $showClearConfirm) {
            Button("清空", role: .destructive) {
                store.clearCompleted()
                toastCenter.show("已清空已完成的作业")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只删除已完成的作业，待办事项不受影响。")
        }
        .onChange(of: settings.quietHours) { _ in
            NotificationCoordinator.reschedule()
        }
        .onChange(of: settings.soundEnabled) { _ in
            NotificationCoordinator.reschedule()
        }
        .onChange(of: settings.badgeEnabled) { _ in
            NotificationCoordinator.reschedule()
        }
        .onChange(of: settings.remindersSyncEnabled) { isOn in
            if isOn {
                RemindersSync.shared.sync(store.assignments)
            } else {
                RemindersSync.shared.clearAll()
            }
        }
        .onChange(of: settings.remindersOnlyMode) { _ in
            NotificationCoordinator.reschedule()
        }
        .onChange(of: backgroundItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        cropItem = CropItem(image: image)
                        backgroundItem = nil
                    }
                }
            }
        }
        .sheet(item: $cropItem) { item in
            BackgroundCropView(image: item.image, aspect: 390.0 / 844.0) { cropped in
                background.save(cropped)
                toastCenter.show("背景已更换")
            }
        }
        // 设置页常驻在 sheet 里，自己也铺一层 toast，保证同步结果能看见。
        .overlay {
            ToastOverlay()
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        HStack {
            Text("设置")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(Theme.ink)

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("完成")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    // MARK: - 通用卡片

    private func sectionCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: title)
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 提醒

    private var reminderCard: some View {
        sectionCard("提醒") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("默认提醒")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink)

                    WrapLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(ReminderOffset.allCases) { offset in
                            ReminderChip(
                                offset: offset,
                                isSelected: settings.defaultReminders.contains(offset),
                                action: { toggleDefaultReminder(offset) }
                            )
                        }
                    }

                    Text("新建作业时默认使用的提醒组合")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink3)
                }

                HairlineDivider()

                Toggle(isOn: $settings.quietHours.enabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("免打扰")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(Theme.ink)
                        Text(quietHoursDescription)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)

                if settings.quietHours.enabled {
                    HStack(spacing: 8) {
                        timePicker(title: "开始", value: quietStartBinding)
                        Text("–")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(Theme.ink2)
                        timePicker(title: "结束", value: quietEndBinding)
                        Spacer(minLength: 0)
                    }
                }

                HairlineDivider()

                Toggle(isOn: $settings.badgeEnabled) {
                    Text("应用角标")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink)
                }
                .tint(Theme.accent)

                HairlineDivider()

                Toggle(isOn: $settings.soundEnabled) {
                    Text("通知声音")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink)
                }
                .tint(Theme.accent)

                HairlineDivider()

                Button(action: sendTestNotification) {
                    HStack {
                        Text("发一条测试通知")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(Theme.accent)
                        Spacer()
                        Image(systemName: "bell.badge")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(Theme.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var quietHoursDescription: String {
        "\(settings.quietHours.description) 的提醒会顺延到 \(settings.quietHours.endText)"
    }

    private var quietStartBinding: Binding<Date> {
        Binding(
            get: { QuietHours.date(fromMinutes: settings.quietHours.startMinutes) },
            set: { newValue in
                var updated = settings.quietHours
                let minutes = QuietHours.minutes(from: newValue)
                updated.startHour = minutes / 60
                updated.startMinute = minutes % 60
                settings.quietHours = updated
            }
        )
    }

    private var quietEndBinding: Binding<Date> {
        Binding(
            get: { QuietHours.date(fromMinutes: settings.quietHours.endMinutes) },
            set: { newValue in
                var updated = settings.quietHours
                let minutes = QuietHours.minutes(from: newValue)
                updated.endHour = minutes / 60
                updated.endMinute = minutes % 60
                settings.quietHours = updated
            }
        )
    }

    private func timePicker(title: String, value: Binding<Date>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Theme.ink2)

            DatePicker(title, selection: value, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(CompactDatePickerStyle())
        }
    }

    // MARK: - 提醒事项

    private var remindersSyncCard: some View {
        sectionCard("提醒事项") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $settings.remindersSyncEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("同步到系统「提醒事项」")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(Theme.ink)
                        Text("只在截止前 24 小时用提醒事项弹一次；作业完成/删除后自动移除。")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)

                Text(reminders.statusText)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(reminders.permissionDenied ? Theme.warn : Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)

                Text("每条作业可在详情里单独关闭「同步到提醒事项」，并自定义提前时间（默认 24 小时，且只在截止日期之前）。")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)

                if settings.remindersSyncEnabled {
                    Toggle(isOn: $settings.remindersOnlyMode) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("只用提醒事项")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundColor(Theme.ink)
                            Text("关闭 App 自己的多级本地通知，只保留提醒事项的 24 小时提醒。")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundColor(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Theme.accent)

                    Button {
                        RemindersSync.shared.sync(store.assignments)
                        toastCenter.show("正在同步到提醒事项…")
                    } label: {
                        HStack {
                            Text("重新同步")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(Theme.accent)
                            Spacer()
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .regular))
                                .foregroundColor(Theme.accent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Text("第一次会请求「提醒事项」权限。系统提醒事项的弹窗比普通通知更显眼，也更不容易被其他 App 盖掉。")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func toggleDefaultReminder(_ offset: ReminderOffset) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if let index = settings.defaultReminders.firstIndex(of: offset) {
                settings.defaultReminders.remove(at: index)
            } else {
                settings.defaultReminders.append(offset)
                settings.defaultReminders.sort { $0.minutes > $1.minutes }
            }
        }
    }

    private func sendTestNotification() {
        NotificationManager.shared.sendTestNotification()
        toastCenter.show("已发送测试通知，3 秒后弹出")
    }

    // MARK: - 外观

    private var appearanceCard: some View {
        sectionCard("外观") {
            VStack(alignment: .leading, spacing: 12) {
                if let image = background.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 120)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                HStack(spacing: 12) {
                    PhotosPicker(selection: $backgroundItem, matching: .images) {
                        HStack(spacing: 6) {
                            Image(systemName: "photo")
                            Text(background.image == nil ? "从相册选择背景" : "更换背景")
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.accent)
                    }

                    Spacer()

                    if background.image != nil {
                        Button {
                            background.clear()
                            toastCenter.show("已恢复默认背景")
                        } label: {
                            Text("恢复默认")
                                .font(.system(size: 13, weight: .regular))
                                .foregroundColor(Theme.ink2)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("背景只保存在本机，不会上传。选图后可以拖动/缩放，截取你想要的区域。")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundColor(Theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 数据

    private var dataCard: some View {
        sectionCard("数据") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("数据只存本地")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink)
                    Text("作业和设置都只保存在这台 iPhone 上，不会上传到任何服务器。")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HairlineDivider()

                Button {
                    showClearConfirm = true
                } label: {
                    HStack {
                        Text("清空已完成")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(store.completedAssignments.isEmpty ? Theme.ink3 : Theme.danger)
                        Spacer()
                        Text("\(store.completedAssignments.count) 项")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(Theme.ink3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.completedAssignments.isEmpty)
            }
        }
    }

    // MARK: - 关于

    private var aboutCard: some View {
        sectionCard("关于") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("版本")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink)
                    Spacer()
                    Text(appVersion)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }

                HairlineDivider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("作业来源")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(Theme.ink)
                    Text("微助教、企业微信、个人")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink2)
                    Text("识别与提醒都在本机完成，不需要登录任何账号。")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink2)
                }
            }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// 从相册选完、进入裁剪前的暂存。
struct CropItem: Identifiable {
    let id = UUID()
    let image: UIImage
}
