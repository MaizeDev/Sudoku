import XCTest
@testable import SudokuGame

final class GameCompletionAndDailyTests: StateTestCase {
    @MainActor
    func testLastMoveSavesBeforeWaveAndWaitsForMatchingAnimation() throws {
        for input in ["manual", "hint", "result", "noMotion"] {
            var puzzle = samplePuzzle()
            puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
            let model = makeModel(bank: PuzzleBank(puzzles: [puzzle]))
            model.settings.reduceMotionFollowsSystem = false
            model.settings.animationsEnabled = input != "noMotion"
            model.hapticHandler = { _ in XCTFail("结算、正确填数和提示均不应振动") }
            model.startNewGame(difficulty: .easy)
            switch input {
            case "hint": model.requestHint(.technique); model.applyActiveHint()
            case "result": model.requestHint(.result)
            default: model.selectCell(0); model.selectDigit(4)
            }
            XCTAssertFalse(model.generation.isRunning, "结算动效期间不应继续出题")
            XCTAssertEqual(model.stats.all.completed, 1)
            XCTAssertNotNil(model.completionSummary)
            XCTAssertNil(model.activeHint)
            if input == "noMotion" {
                XCTAssertNil(model.celebration)
                XCTAssertTrue(model.showCompletionSheet)
                continue
            }
            let wave = try XCTUnwrap(model.celebration)
            XCTAssertEqual(Set(wave.wave.keys), Set(0..<81))
            XCTAssertEqual(wave.wave[0], 0)
            XCTAssertEqual(wave.wave[80], wave.wave.values.max())
            XCTAssertFalse(model.showCompletionSheet)
            model.finishBoardAnimation(id: UUID())
            XCTAssertFalse(model.showCompletionSheet)
            model.finishBoardAnimation(id: wave.id)
            XCTAssertTrue(model.showCompletionSheet)
            XCTAssertNil(model.celebration)
            model.dismissCompletion()
            model.finishBoardAnimation(id: wave.id)
            XCTAssertFalse(model.showCompletionSheet)
        }
    }

    @MainActor
    func testFirstWinCreditsFinishDateAndKeepsFirstResult() throws {
        var puzzle = samplePuzzle()
        puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
        let model = makeModel(bank: PuzzleBank(puzzles: [puzzle]))
        model.startNewGame(difficulty: .easy)
        let game = try XCTUnwrap(model.session)
        let today = model.todayKey
        let tomorrow = DateKey.adding(days: 1, to: today)
        XCTAssertEqual(model.challengeDate(for: game, on: tomorrow), tomorrow)
        XCTAssertTrue(model.dailyRecords.isEmpty)
        model.selectCell(0)
        model.selectDigit(4)
        let first = try XCTUnwrap(model.dailyRecords[today])
        XCTAssertEqual(model.completionSummary?.dailyDate, today)
        XCTAssertEqual(model.currentStreak, 1)
        model.playAgain()
        model.selectCell(0)
        model.selectDigit(4)
        XCTAssertNil(model.completionSummary?.dailyDate)
        XCTAssertEqual(model.dailyRecords, [today: first])
        XCTAssertEqual(model.stats.all.completed, 2)
        XCTAssertEqual(model.currentStreak, 1)
    }

    @MainActor
    func testDailyCompletionReturnsToItsMonthAndCannotBeReplayed() {
        var puzzle = samplePuzzle()
        puzzle.initialBoard = "0" + puzzle.solutionBoard.dropFirst()
        let model = makeModel(bank: PuzzleBank(puzzles: [puzzle]))
        let past = DateKey.adding(days: -32, to: model.todayKey)
        model.startDailyGame(dateKey: DateKey.adding(days: 1, to: model.todayKey), difficulty: .easy)
        XCTAssertNil(model.session)
        model.startDailyGame(dateKey: past, difficulty: .easy)
        model.selectCell(0)
        model.selectDigit(4)
        model.dismissCompletion()
        XCTAssertEqual(model.route, .home)
        XCTAssertEqual(DateKey.key(for: model.dailyCalendarMonth), past)
        XCTAssertEqual(model.dailyStatus(for: past), .completed)
        XCTAssertEqual(model.currentStreak, 0)
        XCTAssertNil(model.dailyRecords[model.todayKey])
        let restored = makeModel(repository: model.repository, bank: model.bank)
        XCTAssertEqual(restored.dailyStatus(for: past), .completed)
        restored.startDailyGame(dateKey: past, difficulty: .easy)
        XCTAssertNil(restored.session)
        XCTAssertEqual(restored.route, .home)
    }

    @MainActor
    func testDailyProgressSurvivesNotesHistoryRelaunchAndReplacement() throws {
        var hard = samplePuzzle()
        hard.difficulty = .hard
        hard.puzzleId = "daily_hard"
        let bank = PuzzleBank(puzzles: [samplePuzzle(), hard])
        let repo = LocalRepository(store: MemoryStore())
        let model = makeModel(repository: repo, bank: bank)
        let date = DateKey.adding(days: -1, to: model.todayKey)
        model.startDailyGame(dateKey: date, difficulty: .hard)
        XCTAssertNil(model.dailyLockedDifficulty(dateKey: date))
        model.toggleNotesMode()
        model.selectCell(0)
        model.selectDigit(4)
        model.handleBackground()
        XCTAssertEqual(model.dailyStatus(for: date), .inProgress)
        XCTAssertEqual(model.dailyLockedDifficulty(dateKey: date), .hard)
        let restored = makeModel(repository: repo, bank: bank)
        XCTAssertEqual(restored.dailyLockedDifficulty(dateKey: date), .hard)
        restored.startDailyGame(dateKey: date, difficulty: .easy)
        XCTAssertEqual(restored.session?.notes[0], SudokuConstants.bit(4))
        XCTAssertEqual(restored.session?.puzzle.difficulty, .hard)
        XCTAssertNil(restored.pendingDaily)
        restored.selectCell(0)
        restored.selectDigit(4)
        XCTAssertEqual(restored.session?.notes[0], 0)
        XCTAssertEqual(restored.dailyStatus(for: date), .inProgress)
        restored.undo()
        restored.undo()
        XCTAssertTrue(try XCTUnwrap(restored.session).undoStack.isEmpty)
        XCTAssertEqual(restored.dailyLockedDifficulty(dateKey: date), .hard)
        restored.returnHome()
        restored.startDailyGame(dateKey: restored.todayKey, difficulty: restored.mainDifficulty)
        XCTAssertNotNil(restored.pendingDaily)
        restored.pendingDaily = nil
        XCTAssertEqual(restored.session?.dailyDate, date)
        restored.startDailyGame(dateKey: restored.todayKey, difficulty: restored.mainDifficulty)
        restored.confirmDailyReplace()
        XCTAssertNil(restored.session?.dailyDate)
        XCTAssertEqual(restored.dailyStatus(for: date), .notStarted)
    }
}
