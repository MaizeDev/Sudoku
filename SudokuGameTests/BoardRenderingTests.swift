import XCTest
@testable import SudokuGame

final class BoardRenderingTests: StateTestCase {
    func testNoteLayoutKeepsFixedSlotsAndShowsEliminationsEvenWithoutNotes() {
        let mask = SudokuConstants.bit(2) | SudokuConstants.bit(9)
        let layout = NoteLayout(mask: mask, highlight: 9, eliminations: [0, 3, 9, 10])
        XCTAssertEqual(SudokuConstants.digits(layout.visible), [2, 3, 9])
        XCTAssertEqual(SudokuConstants.digits(layout.eliminated), [3, 9])
        XCTAssertNil(layout.highlight)
        XCTAssertEqual(NoteLayout(mask: mask, highlight: 2, eliminations: []).highlight, 2)
        XCTAssertEqual(NoteLayout(mask: 0, highlight: nil, eliminations: [5]).visible, SudokuConstants.bit(5))
        XCTAssertEqual(NoteLayout.center(1, side: 42, step: 13, rightToLeft: false), CGPoint(x: 8, y: 8))
        XCTAssertEqual(NoteLayout.center(5, side: 42, step: 13, rightToLeft: false), CGPoint(x: 21, y: 21))
        XCTAssertEqual(NoteLayout.center(9, side: 42, step: 13, rightToLeft: false), CGPoint(x: 34, y: 34))
        XCTAssertEqual(NoteLayout.center(9, side: 42, step: 13, rightToLeft: true), CGPoint(x: 8, y: 34))
    }

    func testAutoNotesSelectionOnlyChangesAffectedCells() {
        var session = GameSession(puzzle: samplePuzzle())
        session.autoNotes(behavior: .overwrite)
        func states(selecting selection: Int?) -> [BoardCellState] {
            let highlights = BoardHighlights(session: session, selectedCell: selection, selectedDigit: nil,
                                             lockedDigit: nil, style: .fill, hint: nil, stage: 0, lit: nil)
            return (0..<81).map { highlights.cell($0, in: session, conflict: false, interactive: true, notesMode: false) }
        }
        let before = states(selecting: nil)
        let after = states(selecting: 0)
        XCTAssertTrue(after[0].selected)
        XCTAssertTrue(after[0].accessibilityLabel.hasPrefix("第1行第1列，笔记 "))
        XCTAssertEqual(Set(after.indices.filter { before[$0] != after[$0] }), Set(SudokuConstants.peers[0] + [0]))
        XCTAssertEqual(after.indices.filter { after[$0].peer }, SudokuConstants.peers[0])
    }

    func testHighlightPriorityAndAccessibility() {
        var session = GameSession(puzzle: samplePuzzle())
        session.notes[0] = SudokuConstants.bit(4) | SudokuConstants.bit(9)
        func cell(_ index: Int, selection: Int = 1, lock: Int? = nil, style: DigitHighlight = .outline,
                  conflict: Bool = false) -> BoardCellState {
            let highlights = BoardHighlights(session: session, selectedCell: selection, selectedDigit: 4,
                                             lockedDigit: lock, style: style, hint: nil, stage: 0, lit: nil)
            return highlights.cell(index, in: session, conflict: conflict, interactive: true, notesMode: true)
        }
        XCTAssertEqual(cell(0).notes.highlight, 9)
        XCTAssertEqual(cell(0, selection: 2).notes.highlight, 4)
        XCTAssertEqual(cell(0, lock: 4).notes.highlight, 4)
        XCTAssertNil(cell(0, lock: 6).notes.highlight)
        XCTAssertNil(cell(0, style: .off).notes.highlight)
        XCTAssertFalse(cell(0, lock: 4).peer)
        XCTAssertFalse(cell(1, lock: 4).selected)
        XCTAssertEqual(cell(0, lock: 4).accessibilityLabel, "第1行第1列，笔记 4 9")
        XCTAssertEqual(cell(0, lock: 4).accessibilityValue, "已锁定数字 4，笔记模式")
        XCTAssertEqual(cell(1).match, .off)
        XCTAssertEqual(cell(1, lock: 9).match, .outline)
        XCTAssertEqual(cell(1, lock: 9, conflict: true).match, .off)
        XCTAssertEqual(cell(1, conflict: true).accessibilityValue, "数字冲突，笔记模式")
        session.isCompleted = true
        XCTAssertNil(cell(0).notes.highlight)
        XCTAssertFalse(cell(1).selected)
    }

    func testHintFrameOverridesUnitsAndOnlyFinalStageAnnouncesActions() {
        let session = GameSession(puzzle: samplePuzzle())
        let step = SolveStep(technique: .hiddenSingle, digit: 4, pattern: SolvePattern(cells: [0], units: ["C3", "B9"]),
                             eliminations: [Elimination(cell: 2, digits: [1, 5])], placements: [Placement(cell: 0, digit: 4)],
                             chain: nil, chainClosed: nil, chainType: nil, score: 0)
        var hint = HintResult(level: .result, step: step, text: "", highlightUnits: [-1, 0, 27], highlightCells: [])
        func cell(_ index: Int, stage: Int, lit: Set<Int>? = nil) -> BoardCellState {
            let highlights = BoardHighlights(session: session, selectedCell: 0, selectedDigit: 9, lockedDigit: nil,
                                             style: .fill, hint: hint, stage: stage, lit: lit)
            return highlights.cell(index, in: session, conflict: false, interactive: true, notesMode: false)
        }
        XCTAssertTrue(cell(1, stage: 0).hintUnit)
        XCTAssertTrue(cell(11, stage: 0).hintUnit)
        XCTAssertTrue(cell(80, stage: 0).hintUnit)
        XCTAssertFalse(cell(0, stage: 0).selected)
        XCTAssertEqual(cell(1, stage: 0).match, .off)
        XCTAssertEqual(cell(0, stage: 1).accessibilityLabel, "第1行第1列，空")
        XCTAssertTrue(cell(2, stage: 1).eliminations.isEmpty)
        XCTAssertEqual(cell(0, stage: 2).accessibilityLabel, "第1行第1列，空，提示填 4")
        XCTAssertEqual(cell(2, stage: 2).accessibilityLabel, "第1行第3列，空，提示删除候选 1 5")
        XCTAssertFalse(cell(1, stage: 2, lit: [40]).hintUnit)
        XCTAssertEqual(cell(40, stage: 2, lit: [40]).accessibilityValue, "提示区域")
        hint.highlightUnits = []
        hint.step.pattern.units = []
        XCTAssertTrue(cell(0, stage: 0).hintUnit)
        XCTAssertFalse(cell(1, stage: 0).hintUnit)
    }
}
