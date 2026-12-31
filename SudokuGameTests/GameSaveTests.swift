import XCTest
@testable import SudokuGame

final class GameSaveTests: StateTestCase {
    @MainActor
    func testInvalidSavesAreQuarantinedWithoutLosingOtherData() throws {
        var session = GameSession(puzzle: samplePuzzle())
        session.toggleNote(digit: 4, at: 0)
        let mutations: [(inout SaveData) -> Void] = [
            { $0.notes = [] }, { $0.notes[0] = 512 }, { $0.filled.removeLast() },
            { $0.operationStack[0].changes[0].cell = -1 },
            { $0.redoStack = $0.operationStack; $0.redoStack[0].changes[0].cell = 81 },
            { $0.operationStack[0].changes[0].newValue = 10 },
            { $0.status = "INVALID" }, { $0.status = "COMPLETED" }, { $0.mode = "DAILY" },
            { $0.mode = "DAILY"; $0.dailyDate = "2026-02-30" }, { $0.dailyDate = "2026-12-26" },
            { $0.elapsedSeconds = -1 }, { $0.hintsUsed = -1 }, { $0.mistakes = Int.max },
            { $0.puzzle?.solutionBoard = $0.filled }, { $0.schemaVersion = 0 }
        ]
        for mutate in mutations {
            let store = MemoryStore()
            let repo = LocalRepository(store: store)
            var data = session.toSave()
            mutate(&data)
            let bytes = try JSONEncoder().encode(data)
            store.set(bytes, forKey: StoreKeys.save)
            repo.saveRecentPuzzleIds(["test"])
            let model = makeModel(repository: repo, bank: .empty)
            XCTAssertNil(model.session)
            XCTAssertNil(model.activeSave)
            XCTAssertNotNil(model.recoveryNotice)
            XCTAssertEqual(store.data(forKey: StoreKeys.save + ".damaged"), bytes)
            XCTAssertEqual(model.recentPuzzleIds, ["test"])
            model.resetRuntimeState()
            XCTAssertNil(store.data(forKey: StoreKeys.save + ".damaged"))
        }
    }

    @MainActor
    func testRestoreReadsOneSnapshotAndNextWriteRechecksVersion() throws {
        let store = SaveSpy()
        var game = GameSession(puzzle: samplePuzzle())
        game.autoNotes(behavior: .overwrite)
        game.toggleNote(digit: 4, at: 0)
        XCTAssertTrue(game.undo())
        let save = game.toSave()
        store.set(try JSONEncoder().encode(save), forKey: StoreKeys.save)

        let model = makeModel(repository: LocalRepository(store: store), bank: .empty)
        XCTAssertEqual(store.saveReads, 1)
        XCTAssertEqual(model.activeSave, save)
        XCTAssertEqual(model.session?.redoStack, game.redoStack)
        let future = Data(#"{"schemaVersion":1,"puzzle":{"schemaVersion":2}}"#.utf8)
        store.set(future, forKey: StoreKeys.save)
        model.continueGame()
        model.returnHome()
        XCTAssertEqual(store.saveReads, 2)
        XCTAssertEqual(store.data(forKey: StoreKeys.save), future)
        XCTAssertEqual(model.repository.recoveryMessages.count, 1)
    }

    @MainActor
    func testOnlyLegacyRestoreLooksUpPuzzleAndPreservesHistory() throws {
        let repo = LocalRepository(store: MemoryStore())
        let puzzle = samplePuzzle()
        var lookups: [String] = []
        func restore() -> ValidatedSave? {
            repo.loadValidatedSave { lookups.append($0); return puzzle }
        }
        XCTAssertNil(restore())
        var game = GameSession(puzzle: puzzle)
        game.toggleNote(digit: 4, at: 0)
        game.toggleNote(digit: 5, at: 0)
        XCTAssertTrue(game.undo())
        var save = game.toSave()
        repo.saveGame(save)
        XCTAssertEqual(restore()?.save, save)
        XCTAssertTrue(lookups.isEmpty)
        save.puzzle = nil
        repo.saveGame(save)
        XCTAssertEqual(restore()?.puzzle, puzzle)
        XCTAssertEqual(lookups, [puzzle.puzzleId])
        let model = makeModel(repository: repo, bank: PuzzleBank(puzzles: [puzzle]))
        XCTAssertEqual(model.session?.status, .paused)
        model.continueGame()
        XCTAssertEqual(model.session?.undoStack, game.undoStack)
        XCTAssertEqual(model.session?.redoStack, game.redoStack)
        XCTAssertEqual(model.session?.notes, game.notes)
    }

    func testLegacyBankRestoreFutureSchemaProtectionAndMalformedJSON() throws {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        let puzzle = samplePuzzle()
        let old = Data("{\"puzzleId\":\"\(puzzle.puzzleId)\",\"filled\":\"\(puzzle.initialBoard)\"}".utf8)
        store.set(old, forKey: StoreKeys.save)
        XCTAssertEqual(repo.loadSave(bank: PuzzleBank(puzzles: [puzzle]))?.notes.count, 81)
        let future = Data(#"{"schemaVersion":99,"puzzle":"new-format"}"#.utf8)
        for key in [StoreKeys.save, StoreKeys.dailyRecords, StoreKeys.settings, StoreKeys.recentPuzzleIds] {
            store.set(future, forKey: key)
        }
        XCTAssertNil(repo.loadSave())
        repo.saveGame(nil)
        repo.saveGame(GameSession(puzzle: puzzle).toSave())
        repo.saveSettings(AppSettings())
        repo.saveDailyRecords([:])
        repo.saveRecentPuzzleIds([])
        for key in [StoreKeys.save, StoreKeys.dailyRecords, StoreKeys.settings, StoreKeys.recentPuzzleIds] {
            XCTAssertEqual(store.data(forKey: key), future)
        }
        store.set(Data("{".utf8), forKey: StoreKeys.seenVariantKeys)
        XCTAssertEqual(repo.loadSeenVariantKeys(), [])
        XCTAssertEqual(repo.recoveryMessages.count, 5)
    }

    func testSaveRetainsTimestampAndBothStacksAndProtectsNewerPuzzleOnNextWrite() throws {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        var game = GameSession(puzzle: samplePuzzle())
        game.autoNotes(behavior: .overwrite)
        for _ in 0..<200 { game.toggleNote(digit: 4, at: 0) }
        for _ in 0..<75 { XCTAssertTrue(game.undo()) }
        let save = game.toSave(now: Date(timeIntervalSince1970: 0.25))
        XCTAssertEqual(save.updatedAt, "1970-01-01T00:00:00Z")
        repo.saveGame(save)
        XCTAssertEqual(try XCTUnwrap(repo.loadSave()), save)
        XCTAssertEqual(save.operationStack.count, 126)
        XCTAssertEqual(save.redoStack.count, 75)

        // 外部替换之后必须重新探测，不能因为上次写的是 v1 就跳过保护。
        let future = Data(#"{"schemaVersion":"changed","puzzle":{"schemaVersion":2}}"#.utf8)
        store.set(future, forKey: StoreKeys.save)
        repo.saveGame(save)
        repo.saveGame(nil)
        XCTAssertEqual(store.data(forKey: StoreKeys.save), future)
        XCTAssertEqual(repo.recoveryMessages.count, 1)
    }

    func testUnversionedDailyFileAndInconsistentStatistics() throws {
        let store = MemoryStore()
        let repo = LocalRepository(store: store)
        let legacy = #"{"dailyRecords":{"2026-12-25":{"status":"COMPLETED","difficulty":"EASY","seconds":45,"mistakes":0}}}"#
        store.set(Data(legacy.utf8), forKey: StoreKeys.dailyRecords)
        XCTAssertEqual(repo.loadDailyRecords()["2026-12-25"]?.seconds, 45)
        XCTAssertTrue(repo.recoveryMessages.isEmpty)
        let invalid = StatsData(byDifficulty: ["EASY": DifficultyStats(started: 1, completed: Int.max / 16)])
        repo.saveStats(invalid)
        var stats = repo.loadStats()
        XCTAssertEqual(stats, StatsData())
        XCTAssertNotNil(store.data(forKey: StoreKeys.stats + ".damaged"))
        StatsEngine.recordCompleted(difficulty: .easy, seconds: 50, usedRevealHint: false, date: "2026-12-26", stats: &stats)
        repo.saveStats(stats)
        XCTAssertEqual(repo.loadStats().all.completionRate, 1)
    }
}
