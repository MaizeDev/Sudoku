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
    public var hintsLimit: Int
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

    public init(puzzle: Puzzle, mode: GameMode = .normal, dailyDate: String? = nil, hintLimit: Int = 3,
                savedBoard: String? = nil, savedNotes: [CellMask]? = nil, savedElapsed: Int = 0) {
        self.puzzle = puzzle
        self.mode = mode
        self.dailyDate = dailyDate
        self.initialBoard = Board(string: puzzle.initialBoard)
        self.solution = Board(string: puzzle.solutionBoard)
        self.board = savedBoard.map { Board(string: $0) } ?? self.initialBoard
        self.notes = savedNotes ?? Array(repeating: 0, count: 81)
        self.elapsedSeconds = savedElapsed
        self.mistakes = 0
        self.hintsUsed = 0
        self.hintsLimit = hintLimit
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
    public init(puzzle: Puzzle, save: SaveData, hintLimit: Int = 3) {
        self.init(puzzle: puzzle,
                  mode: GameMode(rawValue: save.mode) ?? .normal,
                  dailyDate: save.dailyDate,
                  hintLimit: hintLimit,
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
        // 重开提示脚本：从「步骤 0」重新开始，但读取存档里已展示过的提示次数（用于正式版 3 次门禁）。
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

    // MARK: - 提示次数策略（HintPolicy 为唯一事实来源）

    /// 当前阶段是否还允许请求提示（暂停 / 已完成时为 false）。
    /// `hintsLimit` 仅为旧存档/旧测试保留的编译兼容字段，不再作为门禁依据。
    public var canRequestHint: Bool {
        canRequestHint(for: HintPolicy.stage)
    }

    /// 纯函数变体：按给定发布阶段判定是否还能请求提示（供单测注入 `.release` 验证 3 次门禁，
    /// 不依赖环境变量，也不需要在正式版里偷偷切换策略）。
    public func canRequestHint(for stage: ReleaseStage) -> Bool {
        status == .playing && !isCompleted && HintPolicy.allowsRequest(used: hintsUsed, for: stage)
    }

    /// 剩余提示次数。测试阶段不限次数返回 `Int.max`，正式发布为 `max(0, 3 - hintsUsed)`。
    /// 仅为旧界面兼容保留；新界面请使用 `canRequestHint`（不要把 `Int.max` 显示给用户）。
    public var remainingHints: Int {
        remainingHints(for: HintPolicy.stage) ?? Int.max
    }

    /// 按给定阶段返回剩余次数；不限次数返回 nil。
    public func remainingHints(for stage: ReleaseStage) -> Int? {
        HintPolicy.remaining(used: hintsUsed, for: stage)
    }

    // MARK: - 已完成数字

    /// 已“填完”的数字集合：对 1...9 中每个数字，核对解盘上该数字的全部 9 个正确位置是否都已填入该数字。
    /// 错填、重复、擦除、撤销或重开都会自动反映（纯计算属性，无需维护状态）。
    public var completedDigits: Set<Int> {
        var result = Set<Int>()
        guard solution.values.count == 81 else { return result }
        for digit in 1...9 {
            var count = 0
            var allFilled = true
            for cell in 0..<81 where Int(solution.values[cell]) == digit {
                count += 1
                if Int(board.values[cell]) != digit {
                    allFilled = false
                    break
                }
            }
            // 标准 9x9 数独解盘每个数字恰有 9 个位置；少于 9 个说明解盘数据异常，不判定为填完。
            if count == 9 && allFilled { result.insert(digit) }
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

    /// 当前实时冲突的格子集合（错误检查 = 实时 时用于标红）。
    public var conflictCells: Set<Int> {
        var result = Set<Int>()
        for u in SudokuConstants.units {
            var groups: [Int: [Int]] = [:]
            for cell in u {
                let d = Int(board.values[cell])
                if d != 0 { groups[d, default: []].append(cell) }
            }
            for (_, cells) in groups where cells.count > 1 {
                for c in cells { result.insert(c) }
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
            let prevValue = board.values[cell]
            let prevNotes = notes[cell]
            var newNotes = prevNotes
            if prevValue == 0 {
                // 清除该格自己的笔记（填入数字后）
                newNotes = 0
            }
            changes.append(CellChange(kind: .setValue, cell: cell, previousValue: prevValue, newValue: UInt8(digit),
                                      previousNotes: prevNotes, newNotes: newNotes))
            board.values[cell] = UInt8(digit)
            notes[cell] = 0
            // 自动清除同行/列/宫的对应笔记
            if settings.autoClearNotes {
                let bit = SudokuConstants.bit(digit)
                for p in SudokuConstants.peers[cell] where board.values[p] == 0 && notes[p] & bit != 0 {
                    changes.append(CellChange(kind: .toggleNote, cell: p, previousValue: 0, newValue: 0,
                                              previousNotes: notes[p], newNotes: notes[p] & ~bit))
                    notes[p] &= ~bit
                }
            }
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

    /// 擦除所选格（填入数或笔记）；给定数字不可擦。
    @discardableResult
    public mutating func erase(at cell: Int) -> Bool {
        guard status == .playing, !isCompleted, (0..<81).contains(cell), initialBoard.values[cell] == 0 else { return false }
        let prevValue = board.values[cell]
        let prevNotes = notes[cell]
        guard prevValue != 0 || prevNotes != 0 else { return false }
        let change = CellChange(kind: prevValue != 0 ? .eraseValue : .setNotes, cell: cell,
                                previousValue: prevValue, newValue: 0, previousNotes: prevNotes, newNotes: 0)
        board.values[cell] = 0
        notes[cell] = 0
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
        for c in op.changes.reversed() {
            board.values[c.cell] = c.kind == .setValue || c.kind == .eraseValue
                ? (reverse ? c.previousValue : c.newValue)
                : c.previousValue
            if c.kind == .setValue || c.kind == .eraseValue {
                notes[c.cell] = reverse ? c.previousNotes : (c.newValue != 0 ? 0 : c.newNotes)
            } else {
                notes[c.cell] = reverse ? c.previousNotes : c.newNotes
            }
        }
        if !op.changes.isEmpty {
            // 若前端记录的操作带有原值为 0 的填数，redo 时确保值与笔记一致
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

    /// 请求提示（1/2/3 级）。达到上限返回 nil。
    /// 返回的提示不会自动应用到盘面；3 级提示需要界面调用 `applyHintResult`。
    /// 若已缓存逻辑步骤（solutionSteps），按步骤定位到当前可用技巧，避免对已有笔记/空盘给出与盘面不符的结果；
    /// 仅当缓存步骤与当前盘面无法对应时，回退到对当前候选网格现场检测。
    public mutating func requestHint(level: HintLevel) -> HintResult? {
        requestHint(level: level, stage: HintPolicy.stage)
    }

    /// 按给定发布阶段请求提示：测试阶段不限次；正式阶段 `hintsUsed >= 3` 时返回 nil（不增加计数）。
    /// 仅实际展示（返回非 nil）的提示才计入 `hintsUsed`。
    public mutating func requestHint(level: HintLevel, stage: ReleaseStage) -> HintResult? {
        guard canRequestHint(for: stage), firstWrongCell == nil else { return nil }
        var h: HintResult?
        // 先按玩家现有笔记推理。
        if let step = stepFromNotes() {
            h = HintEngine.present(step: step, level: level, grid: notedGrid)
        }
        if h == nil, let steps = solutionSteps {
            let grid = CandidateGrid(board: board)
            while hintCursor < steps.count {
                let step = steps[hintCursor]
                // 已经应用过的步骤跳过
                if isStepApplied(step, in: grid) { hintCursor += 1; continue }
                if isStepReachable(step, in: grid) {
                    // 统一由 HintEngine 构建（三级提示均带推理说明）；传入当前盘面让推理说明能引用盘面候选证据。
                    h = HintEngine.present(step: step, level: level, board: board)
                }
                break
            }
        }
        if h == nil {
            h = HintEngine.hint(board: board, level: level)
        }
        guard let result = h else { return nil }
        // 仅统计实际展示给用户的次数（返回 nil 不计数）。
        hintsUsed += 1
        if level == .result { usedRevealHint = true }
        lastHint = result
        return result
    }

    /// 用户在提示卡里确认「应用这一步」：视为使用了结果级提示。
    @discardableResult
    public mutating func applyRevealedHint(_ hint: HintResult, clearPeerNotes: Bool = true) -> Bool {
        usedRevealHint = true
        return applyHintResult(hint, clearPeerNotes: clearPeerNotes)
    }

    /// 步骤是否已经在盘面上体现（填数已等于目标值 / 待删候选均已不存在）。
    /// 自动候选再按玩家笔记收窄；漏记了正确数字的笔记不采用。
    private var notedGrid: CandidateGrid {
        var g = CandidateGrid(board: board)
        for c in 0..<81 where board.values[c] == 0 && notes[c] != 0
            && notes[c] & SudokuConstants.bit(Int(solution.values[c])) != 0 {
            g.cand[c] &= notes[c]
        }
        return g
    }

    private func stepFromNotes() -> SolveStep? {
        guard notes.contains(where: { $0 != 0 }) else { return nil }
        let g = notedGrid
        for t in HumanSolver.techniqueOrder {
            guard let m = TechniqueFinder.find(t, in: g) else { continue }
            let safe = m.placements.allSatisfy { Int(solution.values[$0.cell]) == $0.digit }
                && m.eliminations.allSatisfy { $0.mask & SudokuConstants.bit(Int(solution.values[$0.cell])) == 0 }
            guard safe else { continue }
            return SolveStep(technique: t, digit: m.digit,
                             pattern: SolvePattern(cells: m.patternCells, units: m.patternUnits.map { UnitLabel.label($0) }),
                             eliminations: m.eliminations.map { Elimination(cell: $0.cell, digits: SudokuConstants.digits($0.mask)) },
                             placements: m.placements, chain: m.chain, chainClosed: m.chainClosed,
                             chainType: m.chainType, score: t.weight)
        }
        return nil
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

    /// 步骤在逻辑上是否与前序推进一致：填入目标格候选包含目标数字 / 删除数字确实作为候选存在。
    private func isStepReachable(_ step: SolveStep, in grid: CandidateGrid) -> Bool {
        if let p = step.placements.first {
            if grid.values[p.cell] != 0 { return isStepApplied(step, in: grid) }
            return grid.cand[p.cell] & SudokuConstants.bit(p.digit) != 0
        }
        var any = false
        for e in step.eliminations {
            let m = grid.cand[e.cell]
            for d in e.digits where m & SudokuConstants.bit(d) != 0 { any = true }
        }
        return any
    }

    /// 应用 3 级提示给出的结果（填入数字或删除候选）。
    @discardableResult
    public mutating func applyHintResult(_ result: HintResult, clearPeerNotes: Bool = true) -> Bool {
        guard status == .playing, !isCompleted else { return false }
        let step = result.step
        var changes: [CellChange] = []
        var progressed = false
        if !step.placements.isEmpty {
            for p in step.placements {
                if board.values[p.cell] == 0 && initialBoard.values[p.cell] == 0 {
                    let prevN = notes[p.cell]
                    changes.append(CellChange(kind: .setValue, cell: p.cell, previousValue: 0, newValue: UInt8(p.digit),
                                              previousNotes: prevN, newNotes: 0))
                    board.values[p.cell] = UInt8(p.digit)
                    notes[p.cell] = 0
                    progressed = true
                    // 和手动填数一致：清掉同行、列、宫里的同数字笔记
                    let bit = SudokuConstants.bit(p.digit)
                    for q in SudokuConstants.peers[p.cell] where clearPeerNotes && board.values[q] == 0 && notes[q] & bit != 0 {
                        changes.append(CellChange(kind: .toggleNote, cell: q, previousValue: 0, newValue: 0,
                                                  previousNotes: notes[q], newNotes: notes[q] & ~bit))
                        notes[q] &= ~bit
                    }
                }
            }
        }
        let candidates = board.candidates(addGivenDigit: false)
        for e in step.eliminations where board.values[e.cell] == 0 {
            let prev = notes[e.cell]
            // 该格还没记笔记时，先按合法候选补全再删除，让结果在盘面上可见。
            var m = prev != 0 ? prev : candidates[e.cell]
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

    // MARK: - 完成

    private mutating func checkCompletion() {
        if board.values == solution.values {
            isCompleted = true
            status = .completed
            completedAt = Date()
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
                 updatedAt: ISO8601DateFormatter().string(from: now),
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
