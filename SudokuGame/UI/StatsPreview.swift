#if DEBUG
import SwiftUI

extension StatsData {
    /// 预览与 UI 测试共用的内存样本，含同日多局、部分完成和跨小时总用时。
    static var previewRecords: StatsData {
        var stats = StatsData(byDifficulty: [
            "EASY": DifficultyStats(started: 25, completed: 24, bestSeconds: 112, totalSeconds: 4968, lastSeconds: 166),
            "MEDIUM": DifficultyStats(started: 49, completed: 45, bestSeconds: 232, totalSeconds: 16380, lastSeconds: 284),
            "HARD": DifficultyStats(started: 39, completed: 32, bestSeconds: 399, totalSeconds: 19616, lastSeconds: 507),
            "EXPERT": DifficultyStats(started: 25, completed: 19, bestSeconds: 785, totalSeconds: 21318, lastSeconds: 898),
            "EXTREME": DifficultyStats(started: 15, completed: 8, bestSeconds: 1212, totalSeconds: 14112, lastSeconds: 2199)
        ])
        let games: [(Difficulty, Int)] = [
            (.medium, 454), (.medium, 405), (.medium, 423), (.medium, 338), (.medium, 371),
            (.extreme, 2199), (.medium, 311), (.medium, 360), (.medium, 318), (.expert, 898),
            (.easy, 166), (.medium, 327), (.hard, 507), (.medium, 284)
        ]
        stats.recentCompleted = games.enumerated().map { i, game in
            LatestResult(difficulty: game.0, seconds: game.1, date: "2026-12-\(24 + i / 2)")
        }
        return stats
    }
}

@MainActor private func statsPreview(_ theme: ThemeMode, empty: Bool = false) -> some View {
    let repository = LocalRepository(store: MemoryStore())
    if !empty { repository.saveStats(.previewRecords) }
    let model = AppModel(repository: repository)
    model.settings.themeMode = theme
    return ThemeContainer { NavigationStack { StatsView() } }.environmentObject(model)
}

#Preview("九宫战绩 · 浅色") { statsPreview(.light) }
#Preview("九宫战绩 · 深色") { statsPreview(.dark) }
#Preview("九宫战绩 · 尚未开局") { statsPreview(.system, empty: true) }
#endif
