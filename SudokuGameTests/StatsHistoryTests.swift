import XCTest
@testable import SudokuGame

final class StatsHistoryTests: XCTestCase {
    func testSummaryUsesLastCompletionInsteadOfSlowestDifficulty() {
        var stats = StatsData()
        for (difficulty, seconds) in [(Difficulty.hard, 750), (.easy, 120)] {
            StatsEngine.recordStarted(difficulty: difficulty, stats: &stats)
            StatsEngine.recordCompleted(difficulty: difficulty, seconds: seconds,
                                        usedRevealHint: false, date: "2026-12-30", stats: &stats)
        }
        XCTAssertEqual(stats.all.lastSeconds, 120)
        XCTAssertEqual(stats.all.averageSeconds, 435)
        XCTAssertEqual(stats.stats(for: .hard).lastSeconds, 750)
    }

    func testLegacySummaryDoesNotGuessCompletionOrder() {
        var stats = StatsData()
        XCTAssertNil(stats.all.lastSeconds)
        stats.byDifficulty["EASY"] = DifficultyStats(started: 1, completed: 1, lastSeconds: 110)
        XCTAssertEqual(stats.all.lastSeconds, 110)
        stats.byDifficulty["HARD"] = DifficultyStats(started: 1, completed: 1, lastSeconds: 400)
        XCTAssertNil(stats.all.lastSeconds)
    }

    func testHistoryFiltersBeforeLimitingAndKeepsDuplicateResults() {
        var stats = StatsData()
        stats.recentCompleted = [110, 120, 120, 600, 700].map {
            LatestResult(difficulty: $0 < 600 ? .easy : .hard, seconds: $0, date: "2026-12-30")
        }
        XCTAssertEqual(stats.latestResults(for: nil, limit: 3).map(\.seconds), [700, 600, 120])
        XCTAssertEqual(stats.latestResults(for: .easy, limit: 2).map(\.seconds), [120, 120])
        XCTAssertEqual(stats.latestResults(for: .easy, limit: 10).map(\.seconds), [120, 120, 110])
        XCTAssertTrue(stats.latestResults(for: .expert, limit: 10).isEmpty)
        XCTAssertTrue(stats.latestResults(for: nil, limit: 0).isEmpty)
    }
}
