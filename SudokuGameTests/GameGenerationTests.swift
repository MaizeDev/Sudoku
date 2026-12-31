import XCTest
import SwiftUI
@testable import SudokuGame

final class GameGenerationTests: StateTestCase {
    func testGenerationBudgetBoundsAndExpiredWorker() {
        let start = ContinuousClock.now
        for timeout in [0, -1, Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: timeout), start)
            XCTAssertNil(PuzzleFactory.generate(difficulty: .easy, seed: 1, timeout: timeout))
        }
        XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: 0.25), start + .milliseconds(250))
        XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: 8), start + .seconds(8))
        XCTAssertEqual(PuzzleFactory.deadline(from: start, timeout: .greatestFiniteMagnitude),
                       start + .seconds(Int64.max / 1_000_000_000))
        XCTAssertNil(PuzzleFactory.generate(difficulty: .easy, seed: 1, deadline: start))
    }

    @MainActor
    func testGenerationDeadlineAndResetDiscardLateResults() async {
        let generation = PuzzleGeneration()
        let expired = expectation(description: "Deadline returns no puzzle")
        generation.start(.expert, opensGame: true, budget: .nan) { puzzle in
            XCTAssertNil(puzzle)
            expired.fulfill()
        }
        await fulfillment(of: [expired], timeout: 1)
        XCTAssertFalse(generation.isRunning)
        XCTAssertEqual(generation.samples.count, 1)
        XCTAssertTrue(generation.samples[0].usedFallback)
        let model = makeModel(startTimer: false)
        model.beginGeneratedGame(difficulty: .easy)
        model.resetRuntimeState()
        await Task.yield()
        XCTAssertFalse(model.isGeneratingPuzzle)
        XCTAssertNil(model.session)
        XCTAssertTrue(model.generatedPuzzles.isEmpty)
    }

    @MainActor
    func testGenerationTimeoutOpensMatchingInventoryAndBackgroundCancelsReplacement() async throws {
        var hard = samplePuzzle()
        hard.puzzleId = "fallback_hard"
        hard.difficulty = .hard
        let model = AppModel(repository: LocalRepository(store: MemoryStore()),
                             bank: PuzzleBank(puzzles: [samplePuzzle(), hard]), startTimer: false)
        model.generate(.hard, opensGame: true, budget: 0)
        for _ in 0..<100 where model.isGeneratingPuzzle { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.route, .game)
        XCTAssertEqual(model.session?.puzzle, hard)
        XCTAssertEqual(model.stats.stats(for: .hard).started, 1)
        model.selectCell(0)
        model.selectDigit(4)
        for _ in 0..<100 where model.session?.solutionSteps == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(model.session?.solutionSteps)
        XCTAssertEqual(model.session?.board[0], 4)
        model.beginGeneratedGame(difficulty: .easy)
        model.handleBackground()
        await Task.yield()
        XCTAssertFalse(model.generation.isRunning)
        XCTAssertEqual(model.session?.status, .paused)
        XCTAssertEqual(model.session?.puzzle, hard)
        XCTAssertEqual(model.repository.loadSave()?.board[0], 4)
    }
}
