import Combine
import XCTest
@testable import SudokuGame

final class GameTimerTests: StateTestCase {
    @MainActor
    private func timedModel(_ clock: ManualClock, store: KeyValueStore = MemoryStore(), puzzle: Puzzle? = nil) -> AppModel {
        let model = AppModel(repository: LocalRepository(store: store),
                             bank: PuzzleBank(puzzles: [puzzle ?? samplePuzzle()]), monotonicNow: { clock.now })
        isolateBackgroundWork(in: model)
        model.scheduleTicks = { tick in
            XCTAssertNil(clock.tick, "重复调度，原 tick 尚未取消")
            clock.tick = tick
            return AnyCancellable { clock.tick = nil }
        }
        return model
    }

    @MainActor
    func testRealTimerPublishesElapsedSeconds() async {
        let model = makeModel(startTimer: true)
        let advanced = expectation(description: "真实 Timer 发布首个非零秒数")
        let observation = model.liveSession.$value.first { ($0?.elapsedSeconds ?? 0) >= 1 }
            .sink { _ in advanced.fulfill() }
        defer { observation.cancel(); model.pause() }
        model.startNewGame(difficulty: .easy)
        XCTAssertEqual(model.session?.status, .playing)
        XCTAssertTrue(model.isTimerRunning)
        XCTAssertEqual(model.session?.elapsedSeconds, 0)
        await fulfillment(of: [advanced], timeout: 10)
        XCTAssertGreaterThanOrEqual(model.session?.elapsedSeconds ?? 0, 1)
    }

    @MainActor
    func testIdleTicksAndAutosaveOnlyNotifyTimerView() throws {
        let clock = ManualClock()
        let store = SaveSpy()
        let model = timedModel(clock, store: store)
        model.startNewGame(difficulty: .easy)
        var globalChanges = 0
        var times: [Int] = []
        let global = model.objectWillChange.sink { globalChanges += 1 }
        let local = model.liveSession.$value.compactMap { $0?.elapsedSeconds }.sink { times.append($0) }
        defer { global.cancel(); local.cancel() }

        for time in [0.9, 1, 1.1, 2, 5, 5.05, 10] { clock.fire(at: time) }
        XCTAssertEqual(times, [0, 1, 2, 5, 10])
        XCTAssertEqual(try store.savedSeconds(), [0, 5, 10])
        XCTAssertEqual(globalChanges, 0)
        model.session?.mistakes += 1
        XCTAssertGreaterThan(globalChanges, 0, "真实对局变化必须继续刷新界面")
        XCTAssertEqual(model.session?.elapsedSeconds, 10)
    }

    @MainActor
    func testTimerStopsOnPauseAndResumesWithoutLosingSeconds() throws {
        let clock = ManualClock()
        let model = timedModel(clock)
        model.startNewGame(difficulty: .easy)
        XCTAssertTrue(model.isTimerRunning)
        let staleTick = try XCTUnwrap(clock.tick)
        clock.fire(at: 0.99)
        XCTAssertEqual(model.session?.elapsedSeconds, 0)
        clock.fire(at: 1)
        XCTAssertEqual(model.session?.elapsedSeconds, 1)
        clock.now = 3.75 // 两个 tick 之间暂停也要结算整秒。
        model.pause()
        XCTAssertEqual(model.session?.status, .paused)
        XCTAssertEqual(model.session?.elapsedSeconds, 3)
        XCTAssertEqual(model.repository.loadSave()?.elapsedSeconds, 3)
        XCTAssertFalse(model.isTimerRunning)
        XCTAssertNil(clock.tick)
        clock.now = 100
        staleTick()
        XCTAssertEqual(model.session?.elapsedSeconds, 3)
        model.resume()
        XCTAssertTrue(model.isTimerRunning)
        clock.fire(at: 101)
        XCTAssertEqual(model.session?.elapsedSeconds, 4)
    }

    @MainActor
    func testLeavingPlayingGameSavesSettledTimeOnlyOnce() throws {
        for returningHome in [true, false] {
            let clock = ManualClock()
            let store = SaveSpy()
            let model = timedModel(clock, store: store)
            model.startNewGame(difficulty: .easy)
            clock.fire(at: 1)
            clock.now = 2.2
            if returningHome { model.returnHome() } else { model.handleBackground() }
            XCTAssertNil(clock.tick)
            XCTAssertEqual(try store.savedSeconds(), [0, 2])
            XCTAssertEqual(model.repository.loadSave()?.status, GameSession.GameStatus.paused.rawValue)
            XCTAssertEqual(model.route, returningHome ? .home : .game)
        }
    }

    @MainActor
    func testTimerPersistsEveryFiveSecondsAndNotEveryTick() throws {
        let disabled = makeModel()
        disabled.startNewGame(difficulty: .easy)
        XCTAssertFalse(disabled.isTimerRunning)

        let store = SaveSpy()
        let clock = ManualClock()
        let model = timedModel(clock, store: store)
        model.startNewGame(difficulty: .easy)
        XCTAssertEqual(try store.savedSeconds(), [0])
        for second in 1...4 { clock.fire(at: Double(second)) }
        clock.fire(at: 4.99)
        XCTAssertEqual(model.session?.elapsedSeconds, 4)
        XCTAssertEqual(model.activeSave?.elapsedSeconds, 0)
        XCTAssertEqual(try store.savedSeconds(), [0])
        clock.fire(at: 5)
        XCTAssertEqual(model.activeSave?.elapsedSeconds, 5)
        XCTAssertEqual(try store.savedSeconds(), [0, 5])
        clock.fire(at: 5.25)
        clock.fire(at: 9.99)
        XCTAssertEqual(try store.savedSeconds(), [0, 5])
        clock.fire(at: 12) // 跳过第 10 秒，只补写一次当前值；下次从 12 开始算。
        clock.fire(at: 16.99)
        XCTAssertEqual(try store.savedSeconds(), [0, 5, 12])
        clock.fire(at: 17)
        XCTAssertEqual(try store.savedSeconds(), [0, 5, 12, 17])
        XCTAssertEqual(model.repository.loadSave()?.elapsedSeconds, 17)
    }

    @MainActor
    func testRecentManualSaveDebouncesAutomaticWrites() throws {
        let store = SaveSpy()
        let clock = ManualClock()
        let model = timedModel(clock, store: store)
        model.startNewGame(difficulty: .easy)
        clock.fire(at: 4.5)
        model.persistActiveSave()
        clock.fire(at: 5)
        clock.fire(at: 8.99)
        XCTAssertEqual(try store.savedSeconds(), [0, 4])
        clock.fire(at: 9) // 整秒阈值已过，且距手动写入恰好 5 - 0.5 秒。
        XCTAssertEqual(try store.savedSeconds(), [0, 4, 9])
    }

    @MainActor
    func testTimerResetsOnRestartAndStopsAtCompletion() throws {
        let clock = ManualClock()
        let model = timedModel(clock)
        model.startNewGame(difficulty: .easy)
        clock.fire(at: 8)
        XCTAssertEqual(model.session?.elapsedSeconds, 8)
        model.restartCurrentGame()
        XCTAssertEqual(model.session?.elapsedSeconds, 0)
        XCTAssertTrue(model.isTimerRunning)
        clock.fire(at: 10)
        let game = try XCTUnwrap(model.session)
        XCTAssertEqual(game.elapsedSeconds, 2)
        let staleTick = try XCTUnwrap(clock.tick)
        for cell in 0..<81 where game.initialBoard.values[cell] == 0 {
            model.selectCell(cell)
            model.selectDigit(Int(game.solution.values[cell]))
        }
        XCTAssertEqual(model.session?.isCompleted, true)
        XCTAssertFalse(model.isTimerRunning)
        XCTAssertNil(clock.tick)
        XCTAssertEqual(model.completionSummary?.seconds, 2)
        clock.now = 80
        staleTick()
        XCTAssertEqual(model.session?.elapsedSeconds, 2)
    }

    @MainActor
    func testFinalSecondBetweenTicksIsSharedByAllCompletionRecords() {
        for reveal in [false, true] {
            let clock = ManualClock()
            var puzzle = samplePuzzle()
            puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
            let model = timedModel(clock, puzzle: puzzle)
            model.startDailyGame(dateKey: model.todayKey, difficulty: .easy)
            clock.now = 7.05
            if reveal { model.requestHint(.result) }
            else { model.selectCell(0); model.selectDigit(4) }
            XCTAssertEqual(model.session?.elapsedSeconds, 7)
            XCTAssertEqual(model.completionSummary?.seconds, 7)
            XCTAssertEqual(model.completionSummary?.hintsUsed, reveal ? 1 : 0)
            XCTAssertEqual(model.completionSummary?.isNewBest, !reveal)
            XCTAssertEqual(model.dailyRecords[model.todayKey]?.seconds, 7)
            XCTAssertEqual(model.stats.all.totalSeconds, 7)
            XCTAssertEqual(model.stats.all.bestSeconds, reveal ? nil : 7)
            XCTAssertEqual(model.activeSave?.elapsedSeconds, 7)
        }
    }
}

@MainActor
private final class ManualClock {
    var now: TimeInterval = 0
    var tick: (@MainActor @Sendable () -> Void)?

    func fire(at time: TimeInterval, file: StaticString = #filePath, line: UInt = #line) {
        now = time
        guard let tick else { return XCTFail("没有已调度的 tick", file: file, line: line) }
        tick()
    }
}

final class SaveSpy: KeyValueStore {
    private let store = MemoryStore()
    private var writes: [Data] = []
    private(set) var saveReads = 0

    func data(forKey key: String) -> Data? {
        if key == StoreKeys.save { saveReads += 1 }
        return store.data(forKey: key)
    }
    func removeObject(forKey key: String) { store.removeObject(forKey: key) }
    func set(_ data: Data?, forKey key: String) {
        if key == StoreKeys.save, let data { writes.append(data) }
        store.set(data, forKey: key)
    }

    func savedSeconds() throws -> [Int] {
        try writes.map { try JSONDecoder().decode(SaveData.self, from: $0).elapsedSeconds }
    }
}
