import XCTest
import SwiftUI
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
            let model = AppModel(repository: repo, bank: .empty, startTimer: false)
            XCTAssertNil(model.session)
            XCTAssertNil(model.activeSave)
            XCTAssertNotNil(model.recoveryNotice)
            XCTAssertEqual(store.data(forKey: StoreKeys.save + ".damaged"), bytes)
            XCTAssertEqual(model.recentPuzzleIds, ["test"])
            model.resetRuntimeState()
            XCTAssertNil(store.data(forKey: StoreKeys.save + ".damaged"))
        }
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
