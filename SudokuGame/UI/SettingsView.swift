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
                .accessibilityIdentifier("settings_note_behavior")
                Toggle("错误次数限制（\(AppModel.baseMistakeLimit) 次）", isOn: $model.settings.mistakeLimitEnabled)
                    .accessibilityIdentifier("settings_mistake_limit")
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
                Picker("继续游戏卡片", selection: $model.settings.continueCardStyle) {
                    Text("经典样式").tag(ContinueCardStyle.classic)
                    Text("统一样式").tag(ContinueCardStyle.unified)
                }
                .accessibilityIdentifier("settings_continue_card")
                Toggle("显示题目来源", isOn: $model.settings.showPuzzleSource)
                    .accessibilityIdentifier("settings_puzzle_source")
                LabeledContent("配色", value: ThemePalette.ocean.displayName)
                    .accessibilityIdentifier("settings_palette")
            }

            Section("数据") {
                Text("进度和统计仅保存在本机，不会跨设备同步。")
                Text("本版无广告。每局可用 \(HintPolicy.releaseLimit) 次提示。")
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
        model.flashToast("已重置，正在重新载入…")
        model.resetRuntimeState()
    }
}
