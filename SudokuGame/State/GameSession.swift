//
//  GameSession.swift
//  SudokuGame / State
//
//  一局游戏的状态机：填数 / 笔记 / 擦除 / 撤回 / 重做 / 一键笔记 / 提示 / 暂停 / 完成。
//  纯逻辑值类型，便于单测与跨端移植。
//

import Foundation

public struct GameSession: Equatable, Sendable {
    public var puzzle: Puzzle
    public var mode: GameMode
    public var dailyDate: String?
    public var board: Board
    public var initialBoard: Board
    public var solution: Board
    public var notes: [CellMask]
    public var elapsedSeconds: Int
    public var mistakes: Int
    public var hintsUsed: Int
    public var usedRevealHint: Bool
    public var status: GameStatus
    public var inputMode: InputMode
    public var undoStack: [Operation]
    public var redoStack: [Operation]
    public var isCompleted: Bool
    public var completedAt: Date?
    public var lastHint: HintResult?
    public var flashCells: [Int] = []
    public var pendingNoteOverwritePrompt: Bool = false
    /// 逻辑求解得到的完整步骤序列（用于「指技巧 / 给结果」提示；变体题生成后填充）。
    public var solutionSteps: [SolveStep]? = nil
    /// 当前提示游标：指向 solutionSteps 中下一条「尚未在盘面体现」的步骤。
    public var hintCursor: Int = 0

    public enum GameStatus: String, Codable, Sendable {
        case playing = "PLAYING"
        case paused = "PAUSED"
        case completed = "COMPLETED"
    }

    public enum InputMode: String, Codable, Sendable {
        case cellFirst = "cellFirst"   // 先选格再点数字
        case digitFirst = "digitFirst" // 先选数字再点格连续填数
        case notes = "notes"           // 笔记模式
    }

    public init(puzzle: Puzzle, mode: GameMode = .normal, dailyDate: String? = nil,
                savedBoard: String? = nil, savedNotes: [CellMask]? = nil, savedElapsed: Int = 0) {
        self.puzzle = puzzle
        self.mode = mode
        self.dailyDate = dailyDate
        self.initialBoard = Board(string: puzzle.initialBoard)
        self.solution = Board(string: puzzle.solutionBoard)
        self.board = savedBoard.map { Board(string: $0) } ?? self.initialBoard
        self.notes = savedNotes.flatMap { $0.count == 81 ? $0 : nil } ?? Array(repeating: 0, count: 81)
        self.elapsedSeconds = savedElapsed
        self.mistakes = 0
        self.hintsUsed = 0
        self.usedRevealHint = false
        self.status = .playing
        self.inputMode = .cellFirst
        self.undoStack = []
        self.redoStack = []
        self.isCompleted = false
        self.completedAt = nil
        self.lastHint = nil
    }

    /// 从存档恢复。
    public init(puzzle: Puzzle, save: SaveData) {
        guard let validated = ValidatedSave(save, for: puzzle) else {
            self.init(puzzle: puzzle)
            return
        }
        self.init(restoring: validated)
    }

    init(restoring validated: ValidatedSave) {
        let save = validated.save
        self.init(puzzle: validated.puzzle,
                  mode: GameMode(rawValue: save.mode) ?? .normal,
                  dailyDate: save.dailyDate,
                  savedBoard: save.filled,
                  savedNotes: save.noteMasks,
                  savedElapsed: save.elapsedSeconds)
        self.mistakes = save.mistakes
        self.hintsUsed = save.hintsUsed
        self.usedRevealHint = save.usedRevealHint
        self.undoStack = save.operationStack
        self.redoStack = save.redoStack
        self.isCompleted = save.status == GameStatus.completed.rawValue
        self.status = isCompleted ? .completed : (save.status == GameStatus.paused.rawValue ? .paused : .playing)
        if self.status == .paused { self.status = .playing } // 恢复后不自动锁定
        self.inputMode = InputMode(rawValue: save.inputMode) ?? .cellFirst
        // 提示脚本从「步骤 0」重新匹配当前棋盘，已使用次数仍从存档恢复。
        self.hintCursor = 0
    }

    public var isGiven: (Int) -> Bool {
        { cell in self.initialBoard.values[cell] != 0 }
    }

    public var isComplete: Bool {
        board.values == solution.values
    }

    /// 第一个填错的格子。提示的推理依赖盘面，带着错数推理会给出错误答案。
    public var firstWrongCell: Int? {
        (0..<81).first { isWrong($0) }
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// 进行中的对局可以不限次请求提示。
    public var canRequestHint: Bool { status == .playing && !isCompleted }

    // MARK: - 已完成数字

    /// 已“填完”的数字集合：对 1...9 中每个数字，核对解盘上该数字的全部 9 个正确位置是否都已填入该数字。
    /// 错填、重复、擦除、撤销或重开都会自动反映（纯计算属性，无需维护状态）。
    public var completedDigits: Set<Int> {
        var result = Set<Int>()
        guard solution.values.count == 81 else { return result }
        // 按解盘位置一次计数，错填到别处不影响该数字。异常解盘也必须恰有九个位置。
        var counts = SIMD16<UInt8>(repeating: 0)
        var missing: CellMask = 0
        for cell in 0..<81 {
            let digit = Int(solution.values[cell])
            guard (1...9).contains(digit) else { continue }
            counts[digit] += 1
            if board.values[cell] != solution.values[cell] { missing |= SudokuConstants.bit(digit) }
        }
        for digit in 1...9 where counts[digit] == 9 && missing & SudokuConstants.bit(digit) == 0 {
            result.insert(digit)
        }
        return result
    }

    /// 某个数字是否已经在盘面上填完（9 个正确位置全部填入）。
    public func isDigitCompleted(_ digit: Int) -> Bool {
        completedDigits.contains(digit)
    }

    // MARK: - 校验

    /// 某格若填入某数，是否与同区域已填数字冲突。
    public func conflicts(cell: Int, digit: Int) -> Bool {
        for p in SudokuConstants.peers[cell] where board.values[p] == UInt8(digit) {
            return true
        }
        return false
    }

    /// 当前需要标红的冲突格子。
    public var conflictCells: Set<Int> {
        var result = Set<Int>()
        for unit in SudokuConstants.units {
            // 常见的无冲突单元只扫一次，不为每个数字分配分组数组。
            var seen: CellMask = 0
            var duplicates: CellMask = 0
            for cell in unit {
                let digit = Int(board.values[cell])
                if digit == 0 { continue }
                guard digit <= 9 else {
                    // Board.values 允许直接写入，越界字节不能用候选掩码表示。
                    if conflicts(cell: cell, digit: digit) { result.insert(cell) }
                    continue
                }
                let bit = SudokuConstants.bit(digit)
                duplicates |= seen & bit
                seen |= bit
            }
            guard duplicates != 0 else { continue }
            for cell in unit {
                let digit = Int(board.values[cell])
                if digit != 0 && duplicates & SudokuConstants.bit(digit) != 0 {
                    result.insert(cell)
                }
            }
        }
        return result
    }

    /// 某格中的数字是否偏离了正确解（提示 / 标红用）。
    public func isWrong(_ cell: Int) -> Bool {
        let v = board.values[cell]
        return v != 0 && v != solution.values[cell]
    }

    // MARK: - 操作

    private mutating func push(_ op: Operation) {
        guard !op.changes.isEmpty else { return }
        undoStack.append(op)
        redoStack.removeAll()
        lastHint = nil
    }

    /// 棋盘状态是否已偏离初始盘面（含已填数 / 笔记 / 操作栈）。
    public var hasBoardProgress: Bool {
        board != initialBoard || notes.contains { $0 != 0 } || !undoStack.isEmpty
            || !redoStack.isEmpty || hintsUsed > 0 || mistakes > 0
    }

    /// 选格填入数字（cellFirst 模式 / 键盘输入共用）。
    /// 返回实际操作结果。
    @discardableResult
    public mutating func input(digit: Int, at cell: Int, settings: AppSettings) -> InputOutcome {
        guard status == .playing, !isCompleted, (1...9).contains(digit), (0..<81).contains(cell) else { return .ignored }
        guard initialBoard.values[cell] == 0 else { return .ignored }
        switch inputMode {
        case .notes:
            return toggleNote(digit: digit, at: cell)
        case .cellFirst, .digitFirst:
            if board.values[cell] == UInt8(digit) { return .ignored } // 重复点同一数字不闪错
            var changes: [CellChange] = []
            place(digit: digit, at: cell, changes: &changes)
            push(Operation(changes: changes, placedDigit: digit))
            let wrong = UInt8(digit) != solution.values[cell]
            if wrong {
                mistakes += 1
                flashCells = [cell]
            } else {
                flashCells = []
            }
            checkCompletion()
            return wrong ? .placedWrong : .placedCorrect
        }
    }

    /// 填数与清除同行、列、宫的同数字笔记记为同一次操作。
    private mutating func place(digit: Int, at cell: Int, changes: inout [CellChange]) {
        changes.append(CellChange(kind: .setValue, cell: cell, previousValue: board.values[cell], newValue: UInt8(digit),
                                  previousNotes: notes[cell], newNotes: 0))
        board.values[cell] = UInt8(digit)
        if notes[cell] != 0 { notes[cell] = 0 }

        let bit = SudokuConstants.bit(digit)
        for peer in SudokuConstants.peers[cell] where board.values[peer] == 0 && notes[peer] & bit != 0 {
            let previous = notes[peer]
            notes[peer] &= ~bit
            changes.append(CellChange(kind: .toggleNote, cell: peer, previousValue: 0, newValue: 0,
                                      previousNotes: previous, newNotes: notes[peer]))
        }
    }

    /// 擦除所选格（填入数或笔记）；给定数字不可擦。
    @discardableResult
    public mutating func erase(at cell: Int) -> Bool {
        guard status == .playing, !isCompleted, (0..<81).contains(cell), initialBoard.values[cell] == 0 else { return false }
        let prevValue = board.values[cell]
        let prevNotes = notes[cell]
        guard prevValue != 0 || prevNotes != 0 else { return false }
        let change = CellChange(kind: prevValue != 0 ? .eraseValue : .setNotes, cell: cell,
                                previousValue: prevValue, newValue: 0, previousNotes: prevNotes, newNotes: 0)
        if prevValue != 0 { board.values[cell] = 0 }
        if prevNotes != 0 { notes[cell] = 0 }
        push(Operation(changes: [change], placedDigit: nil))
        flashCells = []
        return true
    }

    /// 切换某个候选笔记。
    @discardableResult
    public mutating func toggleNote(digit: Int, at cell: Int) -> InputOutcome {
        guard status == .playing, !isCompleted, (1...9).contains(digit), (0..<81).contains(cell) else { return .ignored }
        guard initialBoard.values[cell] == 0, board.values[cell] == 0 else { return .ignored }
        let bit = SudokuConstants.bit(digit)
        let prev = notes[cell]
        let next = prev ^ bit
        notes[cell] = next
        let change = CellChange(kind: .toggleNote, cell: cell, previousValue: 0, newValue: 0, previousNotes: prev, newNotes: next)
        push(Operation(changes: [change], placedDigit: nil))
        return .noteToggled
    }

    /// 已填格是否可被笔记操作（不可）。已在 toggleNote 中处理。

    /// 一键笔记：按当前盘面填入全部合法候选数。
    /// - 返回是否需要询问（已有笔记且策略要求询问）；`forceBehavior` 非空时直接执行。
    @discardableResult
    public mutating func autoNotes(behavior: NoteBehavior?, force: Bool = false) -> Bool {
        guard status == .playing, !isCompleted else { return false }
        let hasExisting = notes.contains { $0 != 0 }
        if hasExisting && behavior == nil && !force {
            pendingNoteOverwritePrompt = true
            return true // 需要询问
        }
        let resolved = behavior ?? .fillMissing
        var changes: [CellChange] = []
        let cands = board.candidates(addGivenDigit: false)
        for cell in 0..<81 where initialBoard.values[cell] == 0 && board.values[cell] == 0 {
            let prev = notes[cell]
            let next: CellMask = resolved == .overwrite ? cands[cell] : (prev | cands[cell])
            if prev != next {
                changes.append(CellChange(kind: .setNotes, cell: cell, previousValue: 0, newValue: 0, previousNotes: prev, newNotes: next))
                notes[cell] = next
            }
        }
        pendingNoteOverwritePrompt = false
        if !changes.isEmpty { push(Operation(changes: changes, placedDigit: nil)) }
        return false
    }

    /// 撤回一步。
    @discardableResult
    public mutating func undo() -> Bool {
        guard status == .playing, !isCompleted, let op = undoStack.popLast() else { return false }
        apply(op, reverse: true)
        redoStack.append(op)
        return true
    }

    /// 重做一步。
    @discardableResult
    public mutating func redo() -> Bool {
        guard status == .playing, !isCompleted, let op = redoStack.popLast() else { return false }
        apply(op, reverse: false)
        undoStack.append(op)
        return true
    }

    private mutating func apply(_ op: Operation, reverse: Bool) {
        // 同一步可能多次修改同一格，撤销逆序、重做正序。
        for index in op.changes.indices {
            let c = op.changes[reverse ? op.changes.count - 1 - index : index]
            let changesValue = c.kind == .setValue || c.kind == .eraseValue
            let value = changesValue && !reverse ? c.newValue : c.previousValue
            let mask = reverse ? c.previousNotes : (changesValue && c.newValue != 0 ? 0 : c.newNotes)
            // 仅改笔记不复制共享的棋盘数组；无笔记的填数也不必拆分笔记数组。
            if board.values[c.cell] != value { board.values[c.cell] = value }
            if notes[c.cell] != mask { notes[c.cell] = mask }
        }
        flashCells = []
    }

    /// 重开同一题。
    public mutating func restart() {
        board = initialBoard
        notes = Array(repeating: 0, count: 81)
        elapsedSeconds = 0
        mistakes = 0
        hintsUsed = 0
        usedRevealHint = false
        undoStack = []
        redoStack = []
        isCompleted = false
        completedAt = nil
        lastHint = nil
        flashCells = []
        pendingNoteOverwritePrompt = false
        hintCursor = 0
        inputMode = .cellFirst
        status = .playing
    }

    /// 暂停 / 继续。
    public mutating func pause() { if status == .playing { status = .paused } }
    public mutating func resume() { if status == .paused { status = .playing } }

    /// 计时滴答（仅进行中且未完赛时累计）。
    public mutating func tick() {
        guard status == .playing, !isCompleted else { return }
        elapsedSeconds = max(0, elapsedSeconds) + 1
        if elapsedSeconds == 3600 * 3 { /* 长局提示可扩展 */ }
    }

    /// 用绝对秒数覆盖已累计用时（计时由界面层单调时钟驱动时使用）。非 playing 或已完成不改写。
    public mutating func setElapsed(_ seconds: Int) {
        guard status == .playing, !isCompleted else { return }
        elapsedSeconds = max(0, seconds)
    }

    /// 切到后台：自动暂停。
    public mutating func enterBackground() {
        if status == .playing && !isCompleted { status = .paused }
    }

    // MARK: - 预求解（逻辑步骤）

    /// 用当前人类求解器离线求解并缓存步骤（供提示定位到「当前可用技巧」）。
    @discardableResult
    public mutating func prepareSolutionSteps(timeout: TimeInterval = 2.0) -> Bool {
        let startBoard = Board(string: puzzle.initialBoard)
        let fromStart = HumanSolver.solveFast(startBoard, timeout: timeout)
        if fromStart.solved {
            solutionSteps = fromStart.steps
            hintCursor = 0
            return true
        }
        solutionSteps = nil
        return false
    }

    // MARK: - 提示

    /// 请求提示（1/2/3 级）。只有实际生成提示时才增加使用次数。
    /// 返回的提示不会自动应用到盘面；3 级提示需要界面调用 `applyHintResult`。
    /// 若已缓存逻辑步骤（solutionSteps），按步骤定位到当前可用技巧，避免对已有笔记/空盘给出与盘面不符的结果；
    /// 仅当缓存步骤与当前盘面无法对应时，回退到对当前候选网格现场检测。
    public mutating func requestHint(level: HintLevel) -> HintResult? {
        guard canRequestHint, firstWrongCell == nil else { return nil }
        let grid = notedGrid
        // 缓存只作线索。手动填数、撤回或删候选后，必须能在当前网格重现整步证据。
        var cached: SolveStep?
        if !notes.contains(where: { $0 != 0 }), let steps = solutionSteps {
            while hintCursor < steps.count, isStepApplied(steps[hintCursor], in: grid) { hintCursor += 1 }
            if hintCursor < steps.count { cached = steps[hintCursor] }
        }
        guard let step = nextHintStep(cached: cached, find: { TechniqueFinder.find($0, in: grid)?.toStep() }) else { return nil }
        let result = HintEngine.present(step: step, level: level, grid: grid)
        // 仅统计实际展示给用户的次数（返回 nil 不计数）。
        hintsUsed += 1
        if level == .result { usedRevealHint = true }
        lastHint = result
        return result
    }

    /// 用户在提示卡里确认「应用这一步」：视为使用了结果级提示。
    @discardableResult
    public mutating func applyRevealedHint(_ hint: HintResult) -> Bool {
        guard applyHintResult(hint) else { return false }
        usedRevealHint = true
        return true
    }

    /// 自动候选再按玩家笔记收窄；漏记了正确数字的笔记不采用。
    private var notedGrid: CandidateGrid {
        var g = CandidateGrid(board: board)
        for c in 0..<81 where board.values[c] == 0 && notes[c] != 0
            && notes[c] & SudokuConstants.bit(Int(solution.values[c])) != 0 {
            g.cand[c] &= notes[c]
        }
        return g
    }

    /// 同一次请求的候选盘不变。缓存失配时按原顺序回退，复用刚才的识别结果（包括未找到）。
    func nextHintStep(cached: SolveStep?, find: (Technique) -> SolveStep?) -> SolveStep? {
        let probe = cached.flatMap { find($0.technique) }
        if let probe, probe == cached, isSafe(probe) { return probe }
        for technique in HumanSolver.techniqueOrder {
            let candidate = technique == cached?.technique ? probe : find(technique)
            if let candidate, isSafe(candidate) { return candidate }
        }
        return nil
    }

    private func isSafe(_ step: SolveStep) -> Bool {
        step.placements.allSatisfy { Int(solution.values[$0.cell]) == $0.digit }
            && step.eliminations.allSatisfy { !$0.digits.contains(Int(solution.values[$0.cell])) }
    }

    private func isStepApplied(_ step: SolveStep, in grid: CandidateGrid) -> Bool {
        if !step.placements.isEmpty {
            return step.placements.allSatisfy { Int(grid.values[$0.cell]) == $0.digit }
        }
        return step.eliminations.allSatisfy { e in
            let m = grid.cand[e.cell]
            return e.digits.allSatisfy { m & SudokuConstants.bit($0) == 0 }
        }
    }

    /// 应用 3 级提示给出的结果（填入数字或删除候选）。
    @discardableResult
    public mutating func applyHintResult(_ result: HintResult) -> Bool {
        guard status == .playing, !isCompleted else { return false }
        let step = result.step
        let grid = notedGrid
        guard isApplicableHintStep(step, in: grid) else { return false }
        if let evidence = result.evidenceGrid, evidence != grid { return false }
        var changes: [CellChange] = []
        var progressed = false
        for p in step.placements where board.values[p.cell] == 0 && initialBoard.values[p.cell] == 0 {
            place(digit: p.digit, at: p.cell, changes: &changes)
            progressed = true
        }
        // 证据来自填数前；混合步骤还要排除本次填数刚刚清掉的同伴候选。
        let legalAfterPlacement = step.placements.isEmpty || step.eliminations.isEmpty ? nil : board.candidates()
        for e in step.eliminations where board.values[e.cell] == 0 {
            let prev = notes[e.cell]
            // 该格还没记笔记时，先按合法候选补全再删除，让结果在盘面上可见。
            var m = grid.cand[e.cell]
            if let legalAfterPlacement { m &= legalAfterPlacement[e.cell] }
            for d in e.digits { m &= ~SudokuConstants.bit(d) }
            if m != prev {
                changes.append(CellChange(kind: .setNotes, cell: e.cell, previousValue: 0, newValue: 0, previousNotes: prev, newNotes: m))
                notes[e.cell] = m
                progressed = true
            }
        }
        if !changes.isEmpty {
            push(Operation(changes: changes, placedDigit: step.placements.first?.digit))
        }
        // 只在应用的正是脚本当前步时前进游标（即使笔记无变化也前进，避免同一提示反复出现）。
        if let steps = solutionSteps, hintCursor < steps.count,
           steps[hintCursor].placements == step.placements,
           steps[hintCursor].eliminations == step.eliminations {
            hintCursor += 1
        }
        checkCompletion()
        return progressed
    }

    /// HintResult 和 SolveStep 有公开初始化器；在改动状态前重新校验外部传入的步骤。
    private func isApplicableHintStep(_ step: SolveStep, in grid: CandidateGrid) -> Bool {
        let placementCells = step.placements.map(\.cell)
        let eliminationCells = step.eliminations.map(\.cell)
        guard !step.placements.isEmpty || !step.eliminations.isEmpty,
              step.pattern.cells.allSatisfy({ (0..<SudokuConstants.cells).contains($0) }),
              Set(placementCells).count == placementCells.count,
              Set(eliminationCells).count == eliminationCells.count,
              Set(placementCells).isDisjoint(with: Set(eliminationCells)),
              step.placements.allSatisfy({ placement in
                  (0..<SudokuConstants.cells).contains(placement.cell)
                      && (1...9).contains(placement.digit)
                      && grid.values[placement.cell] == 0
                      && initialBoard.values[placement.cell] == 0
                      && grid.cand[placement.cell] & SudokuConstants.bit(placement.digit) != 0
                      && Int(solution.values[placement.cell]) == placement.digit
              }),
              step.eliminations.allSatisfy({ elimination in
                  (0..<SudokuConstants.cells).contains(elimination.cell)
                      && !elimination.digits.isEmpty
                      && elimination.digits.allSatisfy { digit in
                          (1...9).contains(digit)
                              && grid.values[elimination.cell] == 0
                              && grid.cand[elimination.cell] & SudokuConstants.bit(digit) != 0
                              && Int(solution.values[elimination.cell]) != digit
                      }
              }) else { return false }
        return true
    }

    // MARK: - 完成

    private mutating func checkCompletion() {
        if board.values == solution.values {
            isCompleted = true
            status = .completed
            completedAt = DailyChallenge.now
            redoStack.removeAll()
        }
    }

    /// 放弃本局（用于统计 started/completed）。
    public mutating func abandon() {
        guard !isCompleted else { return }
        status = .paused
        lastHint = nil
    }

    /// 导出存档。
    public func toSave(now: Date = Date()) -> SaveData {
        SaveData(puzzleId: puzzle.puzzleId,
                 filled: board.string,
                 notes: notes.map { Int($0) },
                 elapsedSeconds: elapsedSeconds,
                 mistakes: mistakes,
                 hintsUsed: hintsUsed,
                 operationStack: undoStack,
                 redoStack: redoStack,
                 status: isCompleted ? "COMPLETED" : status.rawValue,
                 mode: mode.rawValue,
                 dailyDate: dailyDate,
                 inputMode: inputMode.rawValue,
                 updatedAt: now.ISO8601Format(),
                 usedRevealHint: usedRevealHint,
                 puzzle: puzzle)
    }
}

/// 填数结果。
public enum InputOutcome: Equatable, Sendable {
    case placedCorrect
    case placedWrong
    case noteToggled
    case ignored
}
