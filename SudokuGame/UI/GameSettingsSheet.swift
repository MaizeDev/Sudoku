//
//  GameSettingsSheet.swift
//  SudokuGame / UI
//
//  对局内设置：底部面板，所有选项直接摊开，不再套子菜单。
//

import SwiftUI

struct GameSettingsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("本局设置").font(.title3.bold()).foregroundStyle(palette.textPrimary)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
                .accessibilityIdentifier("game_settings_close")
            }
            ScrollView {
                VStack(spacing: 12) {
                    group("一键笔记") {
                        Picker("一键笔记", selection: setting(\.oneClickNoteBehavior)) {
                            ForEach(NoteBehavior.allCases, id: \.self) { behavior in
                                Text(behavior.displayName).tag(behavior)
                            }
                        }
                    }
                    group("错误提示") {
                        Picker("错误提示", selection: setting(\.errorCheck)) {
                            Text("立即标红").tag(ErrorCheckMode.realtime)
                            Text("填满再查").tag(ErrorCheckMode.onComplete)
                            Text("关闭").tag(ErrorCheckMode.off)
                        }
                    }
                    toggles
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .presentationDetents([.height(430), .large])
        .presentationDragIndicator(.visible)
        #if os(macOS)
        .frame(width: 380, height: 420)
        #endif
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textSecondary)
            content()
                .pickerStyle(.segmented)
                .labelsHidden()
        }
        .padding(14)
        .background(card)
    }

    private var toggles: some View {
        VStack(spacing: 0) {
            row("错误上限 3 次", mistakeLimit)
            Divider()
            row("触觉反馈", setting(\.hapticsEnabled))
            Divider()
            row("动画", setting(\.animationsEnabled))
        }
        .padding(.horizontal, 14)
        .background(card)
    }

    private func row(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(title, isOn: value)
            .foregroundStyle(palette.textPrimary)
            .tint(palette.accent)
            .frame(minHeight: 48)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.surface)
    }

    /// 关闭上限需要先过广告门禁。
    private var mistakeLimit: Binding<Bool> {
        Binding(
            get: { model.settings.mistakeLimitEnabled },
            set: { on in
                let apply = { @MainActor in
                    model.settings.mistakeLimitEnabled = on
                    model.persistSettings()
                }
                if on { apply() } else { AdGate.run(.disableMistakeLimit, reward: apply) }
            })
    }

    private func setting<T>(_ key: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { model.settings[keyPath: key] },
                set: { model.settings[keyPath: key] = $0; model.persistSettings() })
    }
}
