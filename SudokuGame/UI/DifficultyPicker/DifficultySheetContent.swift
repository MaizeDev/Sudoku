//
//  DifficultySheetContent.swift
//  SudokuGame / UI
//
//  难度弹层内容：五个难度一屏放下。
//

import SwiftUI

struct DifficultySheetContent: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    let onPick: (Difficulty) -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("选择难度").font(.title3.bold()).foregroundStyle(palette.textPrimary)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("取消")
                .accessibilityIdentifier("difficulty_cancel")
            }
            // 横屏等矮窗口下可滚动
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Difficulty.allCases, id: \.self) { row($0) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .presentationDetents([.height(440), .large])
        .presentationDragIndicator(.visible)
        #if os(macOS)
        .frame(width: 380, height: 420)
        #endif
    }

    private func row(_ d: Difficulty) -> some View {
        Button { onPick(d) } label: {
            HStack(spacing: 12) {
                Image(systemName: d.symbolName).font(.title3).foregroundStyle(d.tint).frame(width: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.displayName).font(.headline).foregroundStyle(palette.textPrimary)
                    Text(model.recordSummary(for: d))
                        .font(.caption).foregroundStyle(palette.textSecondary)
                }
                Spacer()
                if !typeSize.isAccessibilitySize { DifficultyDots(difficulty: d) }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 58)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(d.tint.opacity(0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("start_\(d.rawValue)")
    }
}
