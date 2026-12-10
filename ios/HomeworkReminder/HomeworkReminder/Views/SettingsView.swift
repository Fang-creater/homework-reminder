import Foundation
import SwiftUI

/// 设置（底部 sheet）：提醒、读取、数据、关于。
struct SettingsView: View {
    @EnvironmentObject private var store: AssignmentStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var toastCenter: ToastCenter
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var webSources = WebSourceStore.shared

    @State private var showClearConfirm = false
    @State private var showWebSources = false
    @State private var isSyncing = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    reminderCard
                    readingCard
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
        // 数据源管理从设置的「读取」卡进入，自己再弹一层 sheet。
        .sheet(isPresented: $showWebSources) {
            WebSourceListView()
                .environmentObject(toastCenter)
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
                        hourPicker(title: "开始", value: $settings.quietHours.startHour)
                        Text("–")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(Theme.ink2)
                        hourPicker(title: "结束", value: $settings.quietHours.endHour)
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
        "\(settings.quietHours.description) 的提醒会顺延到 \(String(format: "%02d:00", settings.quietHours.endHour))"
    }

    private func hourPicker(title: String, value: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(Theme.ink2)

            Picker(title, selection: value) {
                ForEach(0...23, id: \.self) { hour in
                    Text(String(format: "%02d:00", hour)).tag(hour)
                }
            }
            .pickerStyle(MenuPickerStyle())
            .labelsHidden()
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

    // MARK: - 读取

    private var readingCard: some View {
        sectionCard("读取") {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    showWebSources = true
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("数据源（自动读取）")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundColor(Theme.ink)
                            Text("登录一次，按间隔自动读取")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundColor(Theme.ink2)
                        }

                        Spacer(minLength: 8)

                        Text(connectedSourcesText)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(Theme.ink2)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.ink3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Text("自动同步")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(Theme.ink2)

                    Spacer(minLength: 8)

                    Text(autoSyncStatusText)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundColor(Theme.ink2)
                        .lineLimit(1)
                }

                HairlineDivider()

                VStack(alignment: .leading, spacing: 5) {
                    Text("粘贴导入")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.ink)
                    Text("备用方式：从微信、企业微信复制作业消息，到「导入」里粘贴识别。")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HairlineDivider()

                Toggle(isOn: $settings.bridgeEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("桥接同步")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundColor(Theme.ink)
                        Text("电脑上跑的采集器（可选）")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)

                if settings.bridgeEnabled {
                    TextField("http://192.168.1.10:8765/assignments", text: $settings.bridgeURL)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(Theme.ink)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Theme.bg)
                        )

                    Button(action: syncNow) {
                        HStack(spacing: 6) {
                            if isSyncing {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(isSyncing ? "同步中…" : "立即同步")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(canSync ? Theme.accent : Theme.ink3)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSync)

                    Text(lastSyncText)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink3)
                } else {
                    Text("填采集器地址后，可定时把两个平台的作业推送到这里。")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(Theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var connectedSourcesText: String {
        "已连接 \(webSources.sources.count) 个"
    }

    private var autoSyncStatusText: String {
        guard settings.autoSyncEnabled else { return "已关闭" }
        var text = "每 \(settings.autoSyncIntervalHours) 小时"
        if let last = settings.lastAutoSync {
            text += " · 上次 \(Formatting.deadlineText(last))"
        }
        return text
    }

    private var canSync: Bool {
        !isSyncing && !settings.bridgeURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var lastSyncText: String {
        guard let date = settings.lastBridgeSync else {
            return "尚未同步过"
        }
        return "上次同步：\(Formatting.dateTimeFormatter.string(from: date))"
    }

    private func syncNow() {
        guard canSync else { return }
        isSyncing = true
        BridgeSync.fetch(from: settings.bridgeURL) { result in
            isSyncing = false
            switch result {
            case .success(let items):
                let imported = store.importAssignments(items)
                settings.lastBridgeSync = Date()
                toastCenter.show(imported > 0 ? "已同步 \(imported) 项" : "同步完成，没有新作业")
            case .failure(let error):
                toastCenter.show("同步失败：\(error.localizedDescription)")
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
