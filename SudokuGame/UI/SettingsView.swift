//
//  SettingsView.swift
//  SudokuGame / UI
//
//  精简的棋盘、反馈与外观设置。
//

import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var showResetConfirm = false

    public init() {}

    public var body: some View {
        Form {
            Section("棋盘") {
                Picker("一键笔记", selection: $model.settings.oneClickNoteBehavior) {
                    ForEach(NoteBehavior.allCases, id: \.self) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }
                Picker("错误检查", selection: $model.settings.errorCheck) {
                    ForEach(ErrorCheckMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            Section("反馈") {
                Toggle("音效", isOn: $model.settings.soundEnabled)
                    .accessibilityIdentifier("settings_sound")
                #if os(iOS)
                Toggle("触觉反馈", isOn: $model.settings.hapticsEnabled)
                    .accessibilityIdentifier("settings_haptics")
                #endif
            }

            Section("外观") {
                Picker("显示模式", selection: $model.settings.themeMode) {
                    ForEach(ThemeMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Picker("首页难度样式", selection: $model.settings.homeDifficultyStyle) {
                    ForEach(HomeDifficultyStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .accessibilityIdentifier("settings_difficulty_style")
                LabeledContent("配色", value: ThemePalette.ocean.displayName)
                    .accessibilityIdentifier("settings_palette")
            }

            Section("数据") {
                Button(role: .destructive) { showResetConfirm = true } label: {
                    Label("重置全部数据", systemImage: "trash")
                }
                .accessibilityIdentifier("settings_reset")
            }
        }
        .scrollContentBackground(.hidden)
        .background(AmbientBackground())
        .environment(\.defaultMinListRowHeight, 44)
        #if os(iOS)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .confirmationDialog("重置全部数据？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("重置设置、统计、每日记录与当前对局", role: .destructive) { resetAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作不可撤销，题库本身不受影响。")
        }
    }

    private func resetAll() {
        let store = model.repository.store
        StoreKeys.all.forEach { store.removeObject(forKey: $0) }
        model.flashToast("已重置，正在重新载入…")
        model.resetRuntimeState()
    }
}

private extension StoreKeys {
    static let all = [settings, save, stats, dailyRecords, recentPuzzleIds, seenVariantKeys, syncUpdatedAt]
}
