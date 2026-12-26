//
//  DifficultyPickerView.swift
//  SudokuGame / UI
//
//  按设置分发到对应样式，并放置三种样式共用的小组件。
//

import SwiftUI

struct DifficultyPickerView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        switch model.settings.homeDifficultyStyle {
        case .card: DifficultyCardView()
        case .grid: DifficultyGridView()
        case .sheet: DifficultySheetButton()
        }
    }
}

extension Difficulty {
    var tint: Color {
        switch self {
        case .easy: return .green
        case .medium: return .blue
        case .hard: return .orange
        case .expert: return .red
        case .extreme: return .purple
        }
    }
}

/// 五点难度刻度。
struct DifficultyDots: View {
    let difficulty: Difficulty

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<Difficulty.allCases.count, id: \.self) { i in
                Circle()
                    .fill(i <= difficulty.order ? difficulty.tint : difficulty.tint.opacity(0.2))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("难度 \(difficulty.order + 1) 级，共 \(Difficulty.allCases.count) 级")
    }
}

extension AppModel {
    /// 某难度的战绩摘要。
    func recordSummary(for difficulty: Difficulty) -> String {
        let s = stats.stats(for: difficulty)
        guard s.completed > 0 else { return "还没有完成记录" }
        let best = s.bestSeconds.map { "最佳 \(TimeText.format($0)) · " } ?? ""
        return "\(best)已完成 \(s.completed) 局"
    }
}
