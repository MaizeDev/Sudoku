//
//  SettingsView.swift
//  SudokuGame / UI
//
//  设置：一键笔记行为、自动清笔记、错误检查、提示上限、音效/震动/动画、配色、数据管理。
//

import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var showResetConfirm = false

    public init() {}

    public var body: some View {
        Form {
            Section("笔记") {
                Picker("一键笔记行为", selection: Binding(
                    get: { model.settings.oneClickNoteBehavior },
                    set: { model.settings.oneClickNoteBehavior = $0 }
                )) {
                    ForEach(NoteBehavior.allCases, id: \.self) { b in
                        Text(b.displayName).tag(b)
                    }
                }
                .accessibilityIdentifier("settings_note_behavior")
                Toggle("填数后自动清除同行/列/宫笔记", isOn: Binding(
                    get: { model.settings.autoClearNotes },
                    set: { model.settings.autoClearNotes = $0 }
                ))
                .accessibilityIdentifier("settings_auto_clear")
            }

            Section {
                Picker("错误检查", selection: Binding(
                    get: { model.settings.errorCheck },
                    set: { model.settings.errorCheck = $0 }
                )) {
                    ForEach(ErrorCheckMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .accessibilityIdentifier("settings_error_check")
                // 提示次数策略为只读：由编译期发布阶段 HintPolicy 决定，不在界面里调整。
                LabeledContent("每局提示次数") {
                    Text(HintPolicy.displayText)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("settings_hint_limit")
                }
            } header: {
                Text("校验与提示")
            } footer: {
                if HintPolicy.stage == .testing {
                    Text("当前为测试阶段：每局提示不限次数，方便完整体验三级提示。正式发布将改为每局 \(HintPolicy.releaseLimit) 次；3 级提示（给结果）视为作弊类操作，使用后本局不刷新最佳时间。")
                } else {
                    Text("正式发布：每局最多 \(HintPolicy.releaseLimit) 次提示。3 级提示（给结果）视为作弊类操作，使用后本局不刷新最佳时间。")
                }
            }

            Section("音效与触觉") {
                Toggle("音效", isOn: Binding(
                    get: { model.settings.soundEnabled },
                    set: { model.settings.soundEnabled = $0 }
                ))
                .accessibilityIdentifier("settings_sound")
                if model.settings.soundEnabled {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("音量")
                            Spacer()
                            Text("\(Int((model.settings.soundVolume * 100).rounded()))%")
                                .foregroundStyle(palette.textSecondary).monospacedDigit()
                        }
                        Slider(value: Binding(
                            get: { model.settings.soundVolume },
                            set: { model.settings.soundVolume = $0 }
                        ), in: 0...1, step: 0.05)
                        .accessibilityIdentifier("settings_volume")
                    }
                }
                #if os(iOS)
                Toggle("震动反馈", isOn: Binding(
                    get: { model.settings.hapticsEnabled },
                    set: { model.settings.hapticsEnabled = $0 }
                ))
                .accessibilityIdentifier("settings_haptics")
                #endif
                Button {
                    SoundEffect.shared.play(.complete, settings: model.settings)
                } label: {
                    Label("试听通关音效", systemImage: "speaker.wave.2.fill")
                }
                .disabled(!model.settings.soundEnabled)
                .accessibilityIdentifier("settings_test_sound")
            }

            Section("动画") {
                Toggle("动画", isOn: Binding(
                    get: { model.settings.animationsEnabled },
                    set: { model.settings.animationsEnabled = $0 }
                ))
                .accessibilityIdentifier("settings_animation")
                Toggle("跟随系统「减少动态效果」", isOn: Binding(
                    get: { model.settings.reduceMotionFollowsSystem },
                    set: { model.settings.reduceMotionFollowsSystem = $0 }
                ))
                .accessibilityIdentifier("settings_reduce_motion")
                Text("动画当前状态：\(effectiveAnimation ? "开启" : "已关闭")")
                    .font(.caption).foregroundStyle(palette.textSecondary)
                #if os(iOS)
                Toggle("底部数字键盘", isOn: Binding(
                    get: { model.settings.showBottomKeypad },
                    set: { model.settings.showBottomKeypad = $0 }
                ))
                #endif
            }

            Section("外观") {
                Picker("配色", selection: $model.settings.palette) {
                    ForEach(ThemePalette.allCases, id: \.self) {
                        Text($0.displayName).tag($0)
                    }
                }
                .accessibilityIdentifier("settings_palette")
            }

            Section("数据") {
                LabeledContent("题库", value: "\(model.bank.puzzles.count) 题")
                LabeledContent("每日完成", value: "\(model.dailyRecords.values.filter { $0.status == .completed }.count) 天")
                LabeledContent("同步", value: "仅本地（预留 CloudKit）")
                if let s = model.session {
                    LabeledContent("当前对局", value: s.mode == .daily ? "每日 \(s.dailyDate ?? "")" : s.puzzle.difficulty.displayName)
                }
                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("重置全部数据", systemImage: "trash")
                }
                .accessibilityIdentifier("settings_reset")
            }

            Section("关于") {
                LabeledContent("版本", value: "1.0.0")
                LabeledContent("面向系统", value: "iOS 27.2 · macOS 27.2")
                Text("广告位已在界面底部预留（AdProvider 协议），当前版本未接入任何广告 SDK。")
                    .font(.caption).foregroundStyle(palette.textSecondary)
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
            Button("重置设置、统计、每日记录与当前对局", role: .destructive) {
                resetAll()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作不可撤销，题库本身不受影响。")
        }
    }

    private var effectiveAnimation: Bool { model.animationsActive }

    private func resetAll() {
        let store = model.repository.store
        StoreKeys.all.forEach { store.removeObject(forKey: $0) }
        model.flashToast("已重置，正在重新载入…")
        // 延迟后重启到首页（界面状态清空）
        model.resetRuntimeState()
    }
}

private extension StoreKeys {
    static let all = [settings, save, stats, dailyRecords, recentPuzzleIds, seenVariantKeys, syncUpdatedAt]
}
