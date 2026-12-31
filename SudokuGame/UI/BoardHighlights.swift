//
//  BoardHighlights.swift
//  SudokuGame / UI
//

/// 整盘共享的高亮依据。提示区域和结论只整理一次，不在每格重建集合。
struct BoardHighlights {
    private let focus: Int?
    private let digit: Int?
    private let style: DigitHighlight
    private let lockedDigit: Int?
    private let showingHint: Bool
    private let soft: Bool
    private var units: Set<Int> = []
    private var placements: [Int: Int] = [:]
    private var eliminations: [Int: [Int]] = [:]

    init(session: GameSession, selectedCell: Int?, selectedDigit: Int?, lockedDigit: Int?,
         style: DigitHighlight, hint: HintResult?, stage: Int, lit: Set<Int>?) {
        self.style = style
        self.lockedDigit = lockedDigit
        showingHint = hint != nil
        soft = lit != nil
        let playing = hint == nil && !session.isCompleted
        focus = playing && lockedDigit == nil ? selectedCell : nil
        // 锁号优先，其次为选中格内的数字，最后才使用键盘数字。
        let value = selectedCell.map { Int(session.board.values[$0]) } ?? 0
        digit = playing && style != .off ? lockedDigit ?? (value == 0 ? selectedDigit : value) : nil

        guard let hint else { return }
        if let lit {
            units = lit
        } else {
            for u in hint.highlightUnits where SudokuConstants.units.indices.contains(u) {
                units.formUnion(SudokuConstants.units[u])
            }
            for label in hint.step.pattern.units {
                if let u = HintFacts.unitIndex(label) { units.formUnion(SudokuConstants.units[u]) }
            }
            if units.isEmpty { units.formUnion(hint.step.pattern.cells) }
        }
        guard stage >= 2 else { return }
        for p in hint.step.placements where placements[p.cell] == nil { placements[p.cell] = p.digit }
        for e in hint.step.eliminations { eliminations[e.cell] = e.digits }
    }

    func cell(_ index: Int, in session: GameSession, conflict: Bool, interactive: Bool,
              notesMode: Bool) -> BoardCellState {
        let value = Int(session.board.values[index])
        let selected = interactive && index == focus
        let error = conflict || session.isWrong(index)
        let mask = session.notes[index]
        let matches = !selected && !error && value == digit
        let noteMatch = digit.flatMap { d in
            value == 0 && (1...9).contains(d) && mask & SudokuConstants.bit(d) != 0 ? d : nil
        }
        return BoardCellState(index: index, value: value, given: session.initialBoard.values[index] != 0,
                              mask: mask, selected: selected, peer: isPeer(index), error: error,
                              conflict: conflict, match: matches ? style : .off, noteMatch: noteMatch,
                              showingHint: showingHint, hintUnit: units.contains(index), soft: soft,
                              placement: placements[index], eliminations: eliminations[index] ?? [],
                              lockedDigit: lockedDigit, notesMode: notesMode, interactive: interactive)
    }

    private func isPeer(_ cell: Int) -> Bool {
        guard let focus, focus != cell else { return false }
        return focus / 9 == cell / 9 || focus % 9 == cell % 9 || SudokuConstants.boxIndex(focus) == SudokuConstants.boxIndex(cell)
    }
}

/// 只保留本格可见或需要朗读的状态，不携带整局、操作栈或提示快照。
struct BoardCellState: Equatable {
    let index: Int
    let value: Int
    let given: Bool
    let mask: CellMask
    let selected: Bool
    let peer: Bool
    let error: Bool
    let conflict: Bool
    let match: DigitHighlight
    let noteMatch: Int?
    let showingHint: Bool
    let hintUnit: Bool
    let soft: Bool
    let placement: Int?
    let eliminations: [Int]
    let lockedDigit: Int?
    let notesMode: Bool
    let interactive: Bool

    var accessibilityLabel: String {
        let r = index / 9 + 1, c = index % 9 + 1
        let suffix: String
        if value != 0 {
            suffix = given ? "给定数字 \(value)" : "已填数字 \(value)"
        } else if mask != 0 {
            suffix = "笔记 " + SudokuConstants.digits(mask).map(String.init).joined(separator: " ")
        } else {
            suffix = "空"
        }
        var hintSuffix = ""
        if let placement {
            hintSuffix = "，提示填 \(placement)"
        } else if !eliminations.isEmpty {
            hintSuffix = "，提示删除候选 " + eliminations.map(String.init).joined(separator: " ")
        }
        return "第\(r)行第\(c)列，\(suffix)\(hintSuffix)"
    }

    var accessibilityValue: String {
        var states: [String] = []
        if error { states.append(conflict ? "数字冲突" : "填错") }
        if hintUnit { states.append("提示区域") }
        if let lockedDigit { states.append("已锁定数字 \(lockedDigit)") }
        if notesMode { states.append("笔记模式") }
        return states.joined(separator: "，")
    }
}
