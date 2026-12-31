import Combine
import XCTest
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

    // 保留一次真实看门狗和后台 worker 接线；等待上限只防止回调丢失，预算由下面的时钟边界锁定。
    @MainActor
    func testExpiredGenerationFinishesOnceWithRealScheduler() async {
        let generation = PuzzleGeneration()
        let expired = expectation(description: "非有限预算立即回退")
        generation.start(.expert, opensGame: true, budget: .nan) { puzzle in
            XCTAssertNil(puzzle)
            expired.fulfill()
        }
        await fulfillment(of: [expired], timeout: 10)
        XCTAssertFalse(generation.isRunning)
        XCTAssertEqual(generation.samples.map(\.usedFallback), [true])
    }

    @MainActor
    func testWorkerMustFinishStrictlyBeforeBudgetAndCannotFinishTwice() throws {
        for offset in [-1, 0, 1] {
            let generation = PuzzleGeneration()
            let jobs = ControlledGeneration(generation)
            let start = jobs.now
            var results: [Puzzle?] = []
            generation.start(.easy, opensGame: true) { results.append($0) }
            let job = try XCTUnwrap(jobs.pending.first)
            XCTAssertEqual(job.deadline, start + .seconds(2))
            jobs.now = job.deadline + .milliseconds(offset)
            job.finish(samplePuzzle())
            job.finish(nil) // 另一条完成路径晚到。
            XCTAssertEqual(results, [offset < 0 ? samplePuzzle() : nil])
            XCTAssertEqual(generation.samples.map(\.usedFallback), [offset >= 0])
            XCTAssertEqual(jobs.cancelCount, 1)
            XCTAssertFalse(generation.isRunning)
        }
    }

    @MainActor
    func testWarmupSerializesPrefetchAndIgnoresStaleSameBoardDeliveries() throws {
        let model = makeModel()
        let jobs = ControlledGeneration(model.generation)
        var deliveries: [AppModel.HintDelivery] = []
        var tasks: [Task<Void, Never>] = []
        model.scheduleHintPreparation = { _, deliver in
            deliveries.append(deliver)
            let task = Task<Void, Never> {}
            tasks.append(task)
            return task
        }
        model.startNewGame(difficulty: .easy)
        model.restartCurrentGame()
        model.resume()
        model.queueFreshPuzzle(difficulty: .easy)
        XCTAssertEqual(deliveries.count, 1)
        XCTAssertTrue(jobs.pending.isEmpty)
        let stale = try XCTUnwrap(deliveries.first)
        model.returnHome()
        XCTAssertTrue(try XCTUnwrap(tasks.first).isCancelled)
        model.continueGame()
        XCTAssertEqual(deliveries.count, 2)
        stale([])
        XCTAssertNil(model.session?.solutionSteps)
        XCTAssertTrue(jobs.pending.isEmpty)
        model.selectCell(0)
        model.selectDigit(4)
        var changes = 0
        let token = model.objectWillChange.sink { changes += 1 }
        defer { token.cancel() }
        let deliver = try XCTUnwrap(deliveries.last)
        deliver([])
        XCTAssertEqual(model.session?.solutionSteps, [])
        XCTAssertEqual(model.session?.board[0], 4)
        XCTAssertEqual(jobs.pending.count, 1)
        var fresh = samplePuzzle()
        fresh.initialBoard = String(fresh.initialBoard.reversed())
        fresh.solutionBoard = String(fresh.solutionBoard.reversed())
        try XCTUnwrap(jobs.pending.first).finish(fresh)
        XCTAssertEqual(model.generatedPuzzles[.easy], [fresh])
        XCTAssertEqual(changes, 0, "后台缓存不应通知整棵界面")
        model.returnHome()
        model.continueGame()
        XCTAssertEqual(deliveries.count, 2)
        XCTAssertEqual(jobs.pending.count, 1)
    }

    @MainActor
    func testFailedWarmupUnblocksPrefetchAndLeavingCancelsIt() throws {
        let model = makeModel()
        let jobs = ControlledGeneration(model.generation)
        var delivery: AppModel.HintDelivery?
        model.scheduleHintPreparation = { _, deliver in
            delivery = deliver
            return Task {}
        }
        model.startNewGame(difficulty: .easy)
        try XCTUnwrap(delivery)(nil)
        let first = try XCTUnwrap(jobs.pending.first)
        model.queueFreshPuzzle(difficulty: .easy)
        model.handleBackground()
        XCTAssertFalse(model.generation.isRunning)
        model.continueGame()
        XCTAssertEqual(jobs.pending.count, 1)
        try XCTUnwrap(delivery)(nil)
        XCTAssertEqual(jobs.pending.count, 2)
        first.finish(nil)
        XCTAssertTrue(model.generation.isRunning)
        model.returnHome()
        XCTAssertFalse(model.generation.isRunning)
        XCTAssertEqual(jobs.cancelCount, 2)
        model.continueGame()
        try XCTUnwrap(delivery)(nil)
        XCTAssertEqual(jobs.pending.count, 3)
        model.abandonCurrentGame()
        XCTAssertFalse(model.generation.isRunning)
        XCTAssertNil(model.session)
        XCTAssertEqual(jobs.cancelCount, 3)
    }

    @MainActor
    func testResetDiscardsPendingOpenerAndPrefetchResults() throws {
        let model = makeModel()
        let jobs = ControlledGeneration(model.generation)
        model.startNewGame(difficulty: .easy)
        let prefetch = try XCTUnwrap(jobs.pending.first)
        XCTAssertFalse(prefetch.opensGame)
        model.beginGeneratedGame(difficulty: .easy)
        XCTAssertEqual(jobs.pending.count, 2)
        let opener = try XCTUnwrap(jobs.pending.last)
        XCTAssertTrue(opener.opensGame)
        XCTAssertTrue(model.isGeneratingPuzzle)
        model.resetRuntimeState()
        XCTAssertEqual(jobs.cancelCount, 2)
        prefetch.finish(samplePuzzle())
        opener.finish(samplePuzzle())
        XCTAssertFalse(model.generation.isRunning)
        XCTAssertTrue(model.generation.samples.isEmpty)
        XCTAssertFalse(model.isGeneratingPuzzle)
        XCTAssertNil(model.session)
        XCTAssertTrue(model.generatedPuzzles.isEmpty)
        XCTAssertNil(model.repository.loadSave())
    }

    @MainActor
    func testGenerationTimeoutOpensMatchingInventoryAndBackgroundCancelsReplacement() async throws {
        var hard = samplePuzzle()
        hard.puzzleId = "fallback_hard"
        hard.difficulty = .hard
        let model = AppModel(repository: LocalRepository(store: MemoryStore()),
                             bank: PuzzleBank(puzzles: [samplePuzzle(), hard]), startTimer: false)
        let jobs = ControlledGeneration(model.generation)
        let schedule = model.scheduleHintPreparation
        var preparation: Task<Void, Never>?
        model.scheduleHintPreparation = { board, deliver in
            preparation = schedule(board, deliver)
            return preparation
        }
        model.generate(.hard, opensGame: true, budget: 0)
        let expired = try XCTUnwrap(jobs.pending.first)
        XCTAssertEqual(expired.difficulty, .hard)
        XCTAssertEqual(expired.deadline, jobs.now)
        expired.finish(nil)
        XCTAssertFalse(model.isGeneratingPuzzle)
        XCTAssertEqual(model.route, .game)
        XCTAssertEqual(model.session?.puzzle, hard)
        XCTAssertEqual(model.stats.stats(for: .hard).started, 1)
        // 同一轮 MainActor 内先输入，再等待真实后台求解和主线程写回。
        let task = try XCTUnwrap(preparation)
        XCTAssertNil(model.session?.solutionSteps)
        model.selectCell(0)
        model.selectDigit(4)
        await task.value
        XCTAssertFalse(try XCTUnwrap(model.session?.solutionSteps).isEmpty)
        XCTAssertEqual(model.session?.board[0], 4)

        model.beginGeneratedGame(difficulty: .easy)
        let replacement = try XCTUnwrap(jobs.pending.last)
        XCTAssertEqual(replacement.difficulty, .easy)
        expired.finish(hard)
        XCTAssertTrue(model.isGeneratingPuzzle, "旧请求不能完成替代请求")
        model.handleBackground()
        XCTAssertEqual(jobs.cancelCount, 2)
        replacement.finish(samplePuzzle())
        XCTAssertFalse(model.generation.isRunning)
        XCTAssertFalse(model.isGeneratingPuzzle)
        XCTAssertEqual(model.generation.samples.map(\.usedFallback), [true])
        XCTAssertEqual(model.session?.status, .paused)
        XCTAssertEqual(model.session?.puzzle, hard)
        XCTAssertEqual(model.repository.loadSave()?.board[0], 4)
    }
}

/// 取消后仍可手动交付回调，验证请求 ID 防线，而不是假定取消已生效。
@MainActor
private final class ControlledGeneration {
    struct Job {
        let difficulty: Difficulty
        let opensGame: Bool
        let deadline: ContinuousClock.Instant
        let finish: PuzzleGeneration.Finish
    }

    var now = ContinuousClock.now
    private(set) var pending: [Job] = []
    private(set) var cancelCount = 0

    init(_ generation: PuzzleGeneration) {
        generation.now = { self.now }
        generation.schedule = { difficulty, opensGame, deadline, finish in
            self.pending.append(Job(difficulty: difficulty, opensGame: opensGame, deadline: deadline, finish: finish))
            return { self.cancelCount += 1 }
        }
    }
}
