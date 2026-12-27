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
    @Environment(\.dynamicTypeSize) private var typeSize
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
                        Picker("一键笔记", selection: $model.settings.oneClickNoteBehavior) {
                            ForEach(NoteBehavior.allCases, id: \.self) { behavior in
                                Text(behavior.displayName).tag(behavior)
                            }
                        }
                    }
                    group("相同数字高亮") {
                        Picker("相同数字高亮", selection: $model.settings.digitHighlight) {
                            ForEach(DigitHighlight.allCases, id: \.self) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        .accessibilityIdentifier("game_digit_highlight")
                    }
                    toggles
                }
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .presentationDetents([.height(530), .large])
        .presentationDragIndicator(.visible)
        #if os(macOS)
        .frame(width: 380, height: 530)
        #endif
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.textSecondary)
            if typeSize.isAccessibilitySize {
                content().pickerStyle(.menu)
            } else {
                content().pickerStyle(.segmented).labelsHidden()
            }
        }
        .padding(14)
        .background(card)
    }

    private var toggles: some View {
        VStack(spacing: 0) {
            row("错误次数限制（\(AppModel.baseMistakeLimit) 次）", $model.settings.mistakeLimitEnabled)
                .accessibilityIdentifier("game_mistake_limit")
            Text("填错时立即标红。关闭限制后，错误仍会计数，但不会中断游戏。")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)
            Divider()
            row("触觉反馈", $model.settings.hapticsEnabled)
            Divider()
            row("动画", $model.settings.animationsEnabled)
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

}
