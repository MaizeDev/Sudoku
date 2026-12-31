//
//  AppModel.swift
//  SudokuGame / State
//
//  应用级状态与动作：设置、存档、统计、每日记录、对局生命周期。
//  界面只与本模型交互，持久化统一走 LocalRepository。
//

import Foundation
import SwiftUI
import Observation
import Combine

public enum AppRoute: Equatable {
    case home
    case game
    case stats
    case settings
}

/// 唯一的对局存储。只有用时视图需要订阅每秒的更新；其他界面观察 AppModel 的游戏操作。
@MainActor
final class LiveSession: ObservableObject {
    @Published fileprivate(set) var value: GameSession? {
        didSet { refreshBoardState(from: oldValue) }
    }

    // 只保留当前盘面的派生值。与对局一起更新，不另行发布，也不保留旧的操作栈。
    private(set) var conflicts: Set<Int> = []
    private(set) var completedDigits: Set<Int> = []
    private(set) var score = 0

    private func refreshBoardState(from previous: GameSession?) {
        guard let game = value else {
            conflicts = []
            completedDigits = []
            score = 0
            return
        }
        let boardChanged = previous?.board != game.board
        let answersChanged = boardChanged || previous?.solution != game.solution
        if boardChanged { conflicts = game.conflictCells }
        if answersChanged { completedDigits = game.completedDigits }
        // 进行中不计时间奖励；计时、选格、笔记和模式切换不影响分数。
        if answersChanged || previous?.initialBoard != game.initialBoard || previous?.puzzle.difficulty != game.puzzle.difficulty
            || previous?.mistakes != game.mistakes || previous?.hintsUsed != game.hintsUsed {
            score = ScoreRules.total(ScoreRules.breakdown(difficulty: game.puzzle.difficulty, initial: game.initialBoard,
                                                         current: game.board, solution: game.solution,
                                                         mistakes: game.mistakes, hints: game.hintsUsed,
                                                         seconds: game.elapsedSeconds, finished: false))
        }
    }
}

@MainActor
public final class AppModel: ObservableObject {
    public static let shared = AppModel()

    // MARK: 依赖
    public let repository: LocalRepository
    /// 只有取题或恢复缺少内嵌题目的旧存档时才需要解码、排序和分桶。
    public private(set) lazy var bank = PuzzleBank.load()
    var hapticHandler: (HapticEvent) -> Void = { $0.play() }

    // MARK: 持久化状态
    @Published public var settings: AppSettings { didSet { persistSettings() } }
    @Published public private(set) var stats: StatsData
    @Published public private(set) var dailyRecords: [String: DailyRecord]
    public private(set) var recentPuzzleIds: [String]
    /// 存档快照供恢复和校验，界面读取 session；自动落盘不应通知整棵视图树。
    public private(set) var activeSave: SaveData?
    @Published public private(set) var hasEverStarted: Bool = false

    // MARK: 运行时
    @Published public var route: AppRoute = .home
    let liveSession = LiveSession()
    public var session: GameSession? {
        get { liveSession.value }
        set {
            let oldValue = liveSession.value
            objectWillChange.send()
            liveSession.value = newValue
            if session?.status != .playing || session?.isCompleted == true || session?.initialBoard != oldValue?.initialBoard {
                cancelHintPreparation()
                // 暂停时保留未完成的补货请求；离开本局则丢弃，不让旧结果写回。
                if session?.status == .paused {
                    if !generation.opensGame { generation.cancel() }
                } else {
                    cancelGeneration()
                }
            }
            if session?.status != .playing || session?.isCompleted == true || isOutOfMistakes
                || session?.inputMode != oldValue?.inputMode || session?.puzzle.puzzleId != oldValue?.puzzle.puzzleId {
                lockedStroke = nil
            }
            scheduleTimer()
        }
    }
    @Published public var selectedCell: Int? = nil
    @Published public var selectedDigit: Int? = nil
    @Published public var inputMode: GameSession.InputMode = .cellFirst
    @Published public var isTimerRunning: Bool = false
    @Published public var showCompletionSheet: Bool = false
    @Published public var completionSummary: CompletionSummary? = nil
    @Published public var showResetConfirm: Bool = false
    @Published public var showAbandonConfirm: Bool = false
    @Published public var pendingNewGameDifficulty: Difficulty? = nil
    @Published var recoveryNotice: String?
    @Published public var toastMessage: String? = nil
    @Published public var dailyCalendarMonth: Date = DailyChallenge.now
    public var seenVariantKeys: [String] = []
    public var generatedPuzzles: [Difficulty: [Puzzle]] = [:]
    @Published public var isGeneratingPuzzle: Bool = false
    let generation = PuzzleGeneration()
    private var pendingGenerationDifficulties: [Difficulty] = []

    /// 开每日题会覆盖未完成对局时，先暂存请求等用户确认。
    @Published public var pendingDaily: (dateKey: String, difficulty: Difficulty)? = nil

    public var dismissOnNextBackground: Bool = false
    /// 数字锁：选中的待填数字（仅 playing 时有效，1...9）。用户可长按/再点解锁。
    @Published public var lockedDigit: Int? = nil {
        didSet { if lockedDigit != oldValue { lockedStroke = nil } }
    }
    private struct LockedStroke {
        let id = UUID()
        let digit: Int
        let mode: GameSession.InputMode
        var visited: Set<Int> = []
        var addingNotes: Bool?
    }
    private var lockedStroke: LockedStroke?
    /// 只记住用户主动选择的输入方式，不保存数字锁临时启用的 digitFirst。
    private var modeBeforeNotes: GameSession.InputMode? = nil

    // MARK: 计时内部状态（单调时钟 anchor + 已累计秒数，Timer 只负责刷新）
    private let monotonicNow: () -> TimeInterval
    private var timer: AnyCancellable?
    var scheduleTicks: (@escaping @MainActor @Sendable () -> Void) -> AnyCancellable = { tick in
        let timer = Timer(fire: Date(timeIntervalSinceNow: 1), interval: 1, repeats: true) { _ in
            Task { @MainActor in tick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        return AnyCancellable { timer.invalidate() }
    }
    /// 当前计时锚点（单调时钟，不受系统时间调整影响）；nil = 计时器未在走。
    private var timerAnchor: TimeInterval? = nil
    /// 锚点时 session.elapsedSeconds 中已确认的整秒。
    private var timerBaseElapsed: Int = 0
    /// 最近一次写入 session.elapsedSeconds 的值（避免无变化的重复发布）。
    private var timerLastPublished: Int = -1
    /// 是否已真正 startTimer 调度循环（startTimer:false 的测试模型不创建 Timer）。
    private var timerLoopAllowed: Bool = false
    /// 持久化节流：至少间隔 5 秒才写一次盘。
    private let timerPersistInterval: TimeInterval = 5
    /// 最近一次计时自动落盘时的整秒（用于每 5 秒写一次，避免每 tick 重复写）。
    private var lastTimerPersistedElapsed: Int = -1
    private var toastTask: Task<Void, Never>?
    private var lastPersistAt: TimeInterval = -.infinity

    // 依赖注入初始化（单测 / 预览）
    public init(repository: LocalRepository? = nil, bank: PuzzleBank? = nil, startTimer: Bool = true,
                monotonicNow: @escaping () -> TimeInterval = { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }) {
        self.monotonicNow = monotonicNow
        self.repository = repository ?? LocalRepository(store: UserDefaultsStore())
        // 恢复存档时保持暂停，初始化完成后再统一检查计时条件。
        self.timerLoopAllowed = startTimer
        self.settings = self.repository.loadSettings()
        self.stats = self.repository.loadStats()
        self.dailyRecords = self.repository.loadDailyRecords()
        self.recentPuzzleIds = self.repository.loadRecentPuzzleIds()
        if let bank { self.bank = bank }
        let validated = self.repository.loadValidatedSave { self.bank.puzzle(id: $0) }
        self.activeSave = validated?.save
        self.hasEverStarted = validated != nil
        if let validated, validated.save.status != "COMPLETED" {
            var restored = GameSession(restoring: validated)
            // 旧版今日挑战也改按完成日打卡；已绑定过去日期的存档仍按补卡处理。
            if restored.dailyDate == DateKey.key(for: DailyChallenge.now) {
                restored.mode = .normal
                restored.dailyDate = nil
            }
            // 数字锁不持久化；笔记模式要和界面状态一致。
            if restored.inputMode != .notes { restored.inputMode = .cellFirst }
            // 停在首页时不应计时，点「继续游戏」再恢复。
            restored.pause()
            self.liveSession.value = restored
            self.inputMode = restored.inputMode
        }
        self.seenVariantKeys = self.repository.loadSeenVariantKeys()
        if !self.repository.recoveryMessages.isEmpty {
            self.recoveryNotice = self.repository.recoveryMessages.joined(separator: "\n")
        }
        if startTimer { scheduleTimer() }
    }

    // MARK: - 日期

    public var todayKey: String { DateKey.key(for: DailyChallenge.now) }

    // MARK: - 设置持久化

    func persistSettings() {
        repository.saveSettings(settings)
    }

    // MARK: - 计时

    /// 计时是否应当运行：有会话、进行中、未完成，且构造时允许调度定时器（startTimer）。
    private var timerShouldBeRunning: Bool {
        timerLoopAllowed && session != nil && session?.status == .playing && !(session?.isCompleted ?? true)
    }

    /// 幂等调度：
    /// - 应运行且没有计时器/锚点 → 以当前 session.elapsedSeconds 为基线启动；
    /// - 已在运行 → 不重启、不重置锚点（避免每个 tick 丢秒）；
    /// - 不应运行 → 停表并把已走过时间结算进 session。
    private func scheduleTimer() {
        if timerShouldBeRunning {
            if timer == nil || timerAnchor == nil {
                startTimerEngine()
            } else if !isTimerRunning {
                isTimerRunning = true
            }
        } else if timer != nil || timerAnchor != nil || isTimerRunning {
            stopTimerEngine()
        }
    }

    private func startTimerEngine() {
        timer?.cancel()
        let base = session?.elapsedSeconds ?? 0
        timerBaseElapsed = base
        timerLastPublished = base
        lastTimerPersistedElapsed = -1
        timerAnchor = monotonicNow()
        if !isTimerRunning { isTimerRunning = true }
        timer = scheduleTicks { [weak self] in self?.timerTick() }
    }

    /// 停止计时：先把「基线 + 锚点至今的整秒」结算进仍绑定着的 session（暂停/切后台/返回首页都不丢秒），
    /// 再作废 Timer 与锚点。若 session 已被外部替换（新局/重开/放弃），不会把旧局时间写到新会话上。
    private func stopTimerEngine() {
        let anchor = timerAnchor
        let base = timerBaseElapsed
        timerAnchor = nil
        timer?.cancel()
        timer = nil
        isTimerRunning = false
        guard let anchor, var s = session, s.elapsedSeconds == timerLastPublished else { return }
        // 完赛赋值也会触发调度；在销毁锚点的同一轮结算最后一次 tick 之后的整秒。
        let elapsed = base + max(0, Int(monotonicNow() - anchor))
        if s.elapsedSeconds != elapsed {
            s.elapsedSeconds = max(s.elapsedSeconds, elapsed)
            timerLastPublished = s.elapsedSeconds
            session = s // setter → scheduleTimer()：此时 shouldRun == false 且已无 timer/anchor → 安全空转
        }
    }

    /// 把「基线 + 锚点至今的整秒」写入 session.elapsedSeconds（只更新显示值，不推进锚点）。
    /// 返回本次是否真的改了秒数。
    @discardableResult
    private func flushElapsed() -> Bool {
        guard let anchor = timerAnchor, var s = session else { return false }
        if s.elapsedSeconds != timerLastPublished {
            // 会话被外部替换或改动（新局 / 重开 / 读档）：以当前会话自己的 elapsed 为基线重新锚定。
            startTimerEngine()
            return false
        }
        let elapsed = timerBaseElapsed + max(0, Int(monotonicNow() - anchor))
        // 单调不回退：即使系统时钟异常，显示值也不减少。
        let clamped = max(s.elapsedSeconds, elapsed)
        guard clamped != s.elapsedSeconds else { return false }
        s.elapsedSeconds = clamped
        timerLastPublished = clamped
        // 只改时间，不涉及棋盘、输入模式或计时器生命周期，绕开全局发布。
        liveSession.value = s
        return true
    }

    /// Timer 回调：只负责把单调时钟算出的整秒刷新到 session，并每 5 秒持久化一次（不每次都写盘）。
    private func timerTick() {
        guard timerShouldBeRunning, timerAnchor != nil else {
            scheduleTimer()
            return
        }
        guard flushElapsed() else { return }
        let elapsed = session?.elapsedSeconds ?? 0
        let interval = Int(timerPersistInterval)
        let lastSaved = lastTimerPersistedElapsed >= 0 ? lastTimerPersistedElapsed : timerBaseElapsed
        // 每累计满 5 秒落盘一次；即使某次 tick 被主线程延迟跳过整点，也会在下一 tick 补上。
        guard interval > 0, elapsed - lastSaved >= interval,
              monotonicNow() - lastPersistAt >= timerPersistInterval - 0.5 else { return }
        lastTimerPersistedElapsed = elapsed
        persistActiveSave()
    }

    // MARK: - 首页动作

    public func continueGame() {
        if generation.opensGame { cancelGeneration() }
        celebration = nil
        guard session != nil else { return }
        route = .game
        if session?.status == .paused { resume() }
    }

    /// 开始新局（普通模式）。
    /// 取题策略：优先使用后台缓存，否则从同难度题库中尽量避开近期题目。
    /// 若存在未完成对局，会被放弃（统计规则：放弃局不计平均、不计完成）。
    public func startNewGame(difficulty: Difficulty) {
        startPuzzle(difficulty: difficulty, makeupDate: nil)
    }

    private func startPuzzle(difficulty: Difficulty, makeupDate: String?) {
        // 库存耗尽时允许复用题库；不在主线程循环生成、重评同构变体。
        guard let puzzle = generatedPuzzles[difficulty]?.popLast()
                ?? bank.randomPuzzle(difficulty: difficulty, excluding: Set(recentPuzzleIds)) else {
            beginGeneratedGame(difficulty: difficulty, makeupDate: makeupDate)
            return
        }
        loadGame(puzzle: puzzle, makeupDate: makeupDate)
        route = .game
        queueFreshPuzzle(difficulty: difficulty)
    }

    /// 确认「放弃当前对局并开始新局」。
    public func confirmReplaceAndStart() {
        guard let d = pendingNewGameDifficulty else { return }
        pendingNewGameDifficulty = nil
        showAbandonConfirm = false
        startNewGame(difficulty: d)
    }

    public func cancelReplace() {
        pendingNewGameDifficulty = nil
        showAbandonConfirm = false
    }

    /// 仅比较最近 300 个原始题面；不把同构但布局不同的题面视为相同。
    private func rememberBoard(_ puzzle: Puzzle) {
        seenVariantKeys.removeAll { $0 == puzzle.initialBoard }
        seenVariantKeys.append(puzzle.initialBoard)
        seenVariantKeys = Array(seenVariantKeys.suffix(300))
        repository.saveSeenVariantKeys(seenVariantKeys)
    }

    public func queueFreshPuzzle(difficulty: Difficulty) {
        guard generatedPuzzles[difficulty]?.isEmpty != false,
              !pendingGenerationDifficulties.contains(difficulty) else { return }
        pendingGenerationDifficulties.append(difficulty)
        startNextPrefetch()
    }

    /// 队首在完成前不出队，暂停后只需恢复同一请求。当前局的求解优先于下一题。
    private func startNextPrefetch() {
        guard hintPreparation == nil, !generation.isRunning, session?.status == .playing,
              let difficulty = pendingGenerationDifficulties.first else { return }
        generate(difficulty, opensGame: false)
    }

    public func beginGeneratedGame(difficulty: Difficulty, makeupDate: String? = nil) {
        flashToast("正在生成「\(difficulty.displayName)」题目…")
        generate(difficulty, opensGame: true, makeupDate: makeupDate)
    }

    func generate(_ difficulty: Difficulty, opensGame: Bool, makeupDate: String? = nil, budget: TimeInterval = PuzzleFactory.generationBudget) {
        if opensGame {
            cancelHintPreparation()
            pendingGenerationDifficulties = []
            isGeneratingPuzzle = true
        }
        generation.start(difficulty, opensGame: opensGame, budget: budget) { [weak self] result in
            guard let self else { return }
            let fresh = result.flatMap { self.seenVariantKeys.contains($0.initialBoard) ? nil : $0 }
            if opensGame {
                self.isGeneratingPuzzle = false
                if let puzzle = fresh ?? self.bank.randomPuzzle(difficulty: difficulty, excluding: Set(self.recentPuzzleIds)) {
                    self.loadGame(puzzle: puzzle, makeupDate: makeupDate)
                    self.route = .game
                } else {
                    self.flashToast("该难度暂无库存，生成超时，请重试")
                    self.prepareHintsIfNeeded()
                }
            } else {
                self.pendingGenerationDifficulties.removeAll { $0 == difficulty }
                if let fresh { self.generatedPuzzles[difficulty] = [fresh] }
                self.startNextPrefetch()
            }
        }
    }

    private func cancelGeneration() {
        generation.cancel()
        pendingGenerationDifficulties = []
        if isGeneratingPuzzle { isGeneratingPuzzle = false }
    }

    private func loadGame(puzzle: Puzzle, makeupDate: String?) {
        // 确实取得新题后，才把被替换的旧局记为放弃。
        if let old = session, !old.isCompleted, old.status != .completed {
            StatsEngine.recordAbandoned(difficulty: old.puzzle.difficulty, stats: &stats)
        }
        cancelGeneration()
        cancelHintPreparation()
        rememberBoard(puzzle)
        celebration = nil
        var s = GameSession(puzzle: puzzle, mode: makeupDate == nil ? .normal : .daily, dailyDate: makeupDate)
        s.inputMode = .cellFirst
        replaceRunningGame(with: s)
        prepareHintsIfNeeded()
        lockedDigit = nil
        modeBeforeNotes = nil
        activeHint = nil
        selectedCell = nil
        selectedDigit = nil
        inputMode = s.inputMode
        showCompletionSheet = false
        completionSummary = nil
        // 记录开始
        StatsEngine.recordStarted(difficulty: puzzle.difficulty, stats: &stats)
        repository.saveStats(stats)
        recentPuzzleIds.append(puzzle.puzzleId)
        recentPuzzleIds = Array(recentPuzzleIds.suffix(40))
        repository.saveRecentPuzzleIds(recentPuzzleIds)
        hasEverStarted = true
        persistActiveSave()
        scheduleTimer()
    }

    public func resume() {
        guard session?.status == .paused else { return }
        session?.resume()
        prepareHintsIfNeeded()
        scheduleTimer()
    }

    public func pause() {
        guard session?.status == .playing, session?.isCompleted == false else { return }
        pauseAndPersist()
    }

    /// 返回首页、切后台也要保存已暂停或已完成的对局。进行中的对局先由 session
    /// 的 setter 结算最后一个整秒，之后只对这一份快照编码和写盘一次。
    private func pauseAndPersist() {
        if session?.status == .playing, session?.isCompleted == false { session?.pause() }
        persistActiveSave()
    }

    /// 切后台 / 退出时调用。
    public func handleBackground() {
        if generation.opensGame { cancelGeneration() }
        pauseAndPersist()
    }

    /// 应用恢复到前台：不自动继续，用户点「继续游戏」。
    public func handleActive() {}


    public func handleForeground() {}

    public func persistActiveSave() {
        guard let s = session else { return }
        let save = s.toSave()
        activeSave = save
        repository.saveGame(save)
        if !hasEverStarted { hasEverStarted = true }
        lastPersistAt = monotonicNow()
    }

    public func abandonCurrentGame() {
        guard let s = session, !s.isCompleted else { return }
        StatsEngine.recordAbandoned(difficulty: s.puzzle.difficulty, stats: &stats)
        repository.saveStats(stats)
        session?.abandon()
        // 放弃后清空当前存档（下次“继续”不再出现）
        session = nil
        activeSave = nil
        repository.saveGame(nil)
        lockedDigit = nil
        modeBeforeNotes = nil
        activeHint = nil
        selectedCell = nil
        selectedDigit = nil
        inputMode = .cellFirst
        scheduleTimer()
        route = .home
    }

    /// 从暂停或首页进入时 session 的 setter 会启动计时器；对局中直接替换则需
    /// 重新对齐首个 tick 和新锚点，避免刚重开时沿用旧局不足一秒的周期。
    private func replaceRunningGame(with game: GameSession) {
        let wasRunning = timerAnchor != nil
        session = game
        if wasRunning && timerShouldBeRunning { startTimerEngine() }
    }

    public func restartCurrentGame() {
        guard var game = session else { return }
        game.restart()
        replaceRunningGame(with: game)
        prepareHintsIfNeeded()
        lockedDigit = nil
        modeBeforeNotes = nil
        selectedDigit = nil
        inputMode = .cellFirst
        selectedCell = nil
        showCompletionSheet = false
        activeHint = nil
        scheduleTimer()
        persistActiveSave()
    }

    public func returnHome() {
        if generation.opensGame { cancelGeneration() }
        celebration = nil
        pauseAndPersist()
        preparedHint = nil
        route = .home
    }

    // MARK: - 游戏输入（界面调用）

    private func feedback(_ event: HapticEvent) {
        if settings.hapticsEnabled { hapticHandler(event) }
    }

    /// 只有点格触发选格反馈。锁定填错时，输入逻辑已经触发错误反馈。
    func tapCell(_ cell: Int) {
        guard let s = session, s.status == .playing, !s.isCompleted,
              !isOutOfMistakes, (0..<81).contains(cell) else { return }
        selectCell(cell)
        if session?.mistakes == s.mistakes { feedback(.cellTap) }
    }

    public func selectCell(_ cell: Int) {
        guard let s = session, s.status == .playing, !s.isCompleted, (0..<81).contains(cell) else { return }
        if let d = lockedDigit {
            if selectedCell != cell { selectedCell = cell }
            // 同格再点仍可切换笔记或改错，不能因选框未移动而跳过输入。
            if canFill(cell, in: s) { applyInput(digit: d, at: cell) }
            return
        }
        // 非「先选数字」模式下点到有数字的格子：清掉键盘上残留的选中数字，高亮跟随该格。
        if inputMode != .digitFirst, s.board.values[cell] != 0, selectedDigit != nil { selectedDigit = nil }
        if inputMode == .digitFirst, let d = selectedDigit, canFill(cell, in: s) {
            applyInput(digit: d, at: cell)
        }
        if selectedCell != cell { selectedCell = cell }
    }

    var canStartLockedStroke: Bool {
        guard let s = session, let digit = lockedDigit, (1...9).contains(digit) else { return false }
        return s.status == .playing && !s.isCompleted && !isOutOfMistakes && activeHint == nil
            && !liveSession.completedDigits.contains(digit)
    }

    /// 指尖落下时固定数字和模式；直到确认拖动或抬手前不写盘。
    func beginLockedStroke() -> UUID? {
        guard canStartLockedStroke, let digit = lockedDigit, let s = session else { return nil }
        let stroke = LockedStroke(digit: digit, mode: s.inputMode)
        lockedStroke = stroke
        return stroke.id
    }

    func continueLockedStroke(_ id: UUID, through cells: [Int]) {
        guard lockedStroke?.id == id, let digit = lockedStroke?.digit else { return }
        guard !isOutOfMistakes else { lockedStroke = nil; return }
        if lockedStroke?.mode == .notes {
            applyNoteStroke(digit: digit, through: cells)
            return
        }

        // 一次同步触摸回调最多写一份存档，不等抬手；完赛由 handleCompletion 自行保存。
        var changed = false
        for cell in cells {
            guard lockedStroke?.id == id, let s = session else { break }
            guard (0..<81).contains(cell), lockedStroke?.visited.insert(cell).inserted == true,
                  s.initialBoard.values[cell] == 0, s.board.values[cell] == 0 else { continue }
            if selectedCell != cell { selectedCell = cell }
            let outcome = applyInput(digit: digit, at: cell, saveImmediately: false)
            if outcome != .ignored { changed = true }
            if outcome == .placedWrong {
                lockedStroke = nil
                break
            }
        }
        if changed, session?.isCompleted == false { persistActiveSave() }
    }

    /// 笔记不会触发完赛、失误或填满数字；同批次就地逐格入栈，只发布最终盘面和选框。
    private func applyNoteStroke(digit: Int, through cells: [Int]) {
        guard var game = session else { return }
        let bit = SudokuConstants.bit(digit)
        var lastChanged: Int?
        for cell in cells {
            guard (0..<81).contains(cell), lockedStroke?.visited.insert(cell).inserted == true,
                  game.initialBoard.values[cell] == 0, game.board.values[cell] == 0 else { continue }
            let hasNote = game.notes[cell] & bit != 0
            if lockedStroke?.addingNotes == nil { lockedStroke?.addingNotes = !hasNote }
            guard lockedStroke?.addingNotes != hasNote,
                  game.toggleNote(digit: digit, at: cell) == .noteToggled else { continue }
            lastChanged = cell
        }
        guard let lastChanged else { return }
        if selectedCell != lastChanged { selectedCell = lastChanged }
        session = game
        sessionDidMutate(clearHint: true)
        persistActiveSave()
    }

    func endLockedStroke(_ id: UUID, tapping cell: Int? = nil) {
        guard lockedStroke?.id == id else { return }
        lockedStroke = nil
        if let cell { tapCell(cell) }
    }

    private func canFill(_ cell: Int, in s: GameSession) -> Bool {
        guard s.initialBoard.values[cell] == 0 else { return false }
        return s.board.values[cell] == 0 || s.isWrong(cell)
    }

    public func selectDigit(_ digit: Int) {
        guard let s = session, s.status == .playing, !s.isCompleted, (1...9).contains(digit) else { return }
        if lockedDigit != nil {
            // 已锁定：同键解锁，异键切换锁定（不直接写盘）。
            if lockedDigit == digit { unlockDigit() } else { lockDigit(digit) }
            return
        }
        if inputMode == .digitFirst {
            if selectedDigit != digit { selectedDigit = digit }
            if let cell = selectedCell, session?.board.values[cell] == 0, s.initialBoard.values[cell] == 0 {
                applyInput(digit: digit, at: cell)
            }
            normalizeLockedDigit()
            return
        }
        guard let cell = selectedCell else { return }
        applyInput(digit: digit, at: cell)
    }

    // MARK: - 数字锁（digitFirst 连续填数）
    //
    // 状态机：
    //   unlocked --lockDigit(d)--> locked(d)            （笔记模式下保留 notes）
    //   locked(d) --selectDigit(d)--> unlocked          （unlockDigit，退回 cellFirst）
    //   locked(d) --selectDigit(e != d)--> locked(e)
    //   locked(d) --selectCell(空格)--> locked(d) + applyInput(d)（连续填多格）
    //   locked(d) --输入后 d ∈ completedDigits--> 自动 unlockDigit()
    //   locked(d) --toggleDigitFirst/重开/放弃/新局/结算--> cleared
    //   locked(d) --切换笔记/暂停/继续--> 保持
    //   locked(d) --撤销/重做/擦除/提示--> 保留，但若 d 不在盘面进展中则归一化（完成后自动解锁）

    /// 锁定一个数字进入 digitFirst 连续填数模式。仅进行中且未完成、digit ∈ 1...9 时有效。
    public func lockDigit(_ digit: Int) {
        guard var s = session, s.status == .playing, !s.isCompleted, (1...9).contains(digit) else { return }
        if lockedDigit == digit { return } // 长按已锁定的同一数字：保持锁定（无操作）
        if s.inputMode != .notes {
            s.inputMode = .digitFirst
            modeBeforeNotes = nil
            if s.inputMode != session?.inputMode { session = s }
            inputMode = .digitFirst
        }
        lockedDigit = digit
        selectedDigit = digit
        selectedCell = nil
        normalizeLockedDigit() // 已完成数字（9 个正确位置均已填）立刻自动解锁
        if lockedDigit == digit { feedback(.digitLock) }
    }

    /// 解除数字锁：回到 cellFirst，清 selectedDigit，保留 selectedCell。
    public func unlockDigit() {
        lockedDigit = nil
        if selectedDigit != nil { selectedDigit = nil }
        if let s = session, s.inputMode == .digitFirst, s.status == .playing, !s.isCompleted {
            inputMode = .cellFirst
            var updated = s
            updated.inputMode = .cellFirst
            session = updated
        } else if inputMode == .digitFirst {
            inputMode = .cellFirst
        }
    }

    /// 统一归一化：若锁定数字已填完（completedDigits）/会话不在 playing/已完成，自动解除锁定，避免键隐藏后卡死。
    private func normalizeLockedDigit() {
        guard let d = lockedDigit else { return }
        let valid = session != nil && session?.status == .playing && !(session?.isCompleted ?? true)
            && (1...9).contains(d) && !liveSession.completedDigits.contains(d)
        if !valid {
            lockedDigit = nil
            if selectedDigit == d { selectedDigit = nil }
            if inputMode == .digitFirst {
                inputMode = .cellFirst
            }
            if var s = session, s.inputMode == .digitFirst {
                s.inputMode = .cellFirst
                session = s
            }
        }
    }

    /// 棋盘状态发生改变（输入/擦除/撤销/重做/笔记/提示应用）后调用：处理提示卡与数字锁。
    private func sessionDidMutate(clearHint: Bool) {
        if clearHint { dismissHint() }
        normalizeLockedDigit()
    }

    /// Shift + 数字只切换当前格的一条笔记，不重选格子或改变数字锁。
    func inputKeyboardDigit(_ digit: Int, asNote: Bool) {
        guard asNote else { return selectDigit(digit) }
        guard let cell = selectedCell, (1...9).contains(digit) else { return }
        applyInput(digit: digit, at: cell, asNote: true)
    }

    @discardableResult
    private func applyInput(digit: Int, at cell: Int, asNote: Bool = false, saveImmediately: Bool = true) -> InputOutcome {
        guard var s = session, s.status == .playing, !s.isCompleted, (0..<81).contains(cell), !isOutOfMistakes else { return .ignored }
        let takingNotes = asNote || s.inputMode == .notes
        let outcome = takingNotes ? s.toggleNote(digit: digit, at: cell) : s.input(digit: digit, at: cell, settings: settings)
        guard outcome != .ignored else {
            if !takingNotes { SoundEffect.shared.play(.tap, settings: settings) }
            return outcome
        }
        session = s
        sessionDidMutate(clearHint: true)
        if outcome == .placedCorrect {
            SoundEffect.shared.play(.place, settings: settings)
            if s.isCompleted {
                handleCompletion(from: cell)
                return outcome
            }
            let wave = Celebration.completion(at: cell, board: s.board, solution: s.solution,
                                              completedDigits: liveSession.completedDigits)
            if wave != nil || celebration != nil { celebration = wave }
        } else if outcome == .placedWrong {
            celebration = Celebration(wrongCell: cell)
            SoundEffect.shared.play(.error, settings: settings)
            feedback(.mistake)
        }
        if saveImmediately { persistActiveSave() }
        return outcome
    }

    public func eraseSelected() {
        guard let cell = selectedCell, var s = session, s.status == .playing, !s.isCompleted else { return }
        let changed = s.erase(at: cell)
        if changed {
            session = s
            sessionDidMutate(clearHint: true)
            SoundEffect.shared.play(.erase, settings: settings)
            persistActiveSave()
        } else if s.initialBoard.values[cell] != 0 {
            flashToast("给定数字不可擦除")
        }
    }

    public func undo() {
        guard var s = session, s.undo() else { flashToast("没有可撤回的操作"); return }
        session = s
        sessionDidMutate(clearHint: true)
        SoundEffect.shared.play(.erase, settings: settings)
        persistActiveSave()
    }

    public func redo() {
        guard var s = session, s.redo() else { return }
        session = s
        sessionDidMutate(clearHint: true)
        SoundEffect.shared.play(.place, settings: settings)
        persistActiveSave()
    }

    public func requestAutoNotes() {
        guard var s = session, s.status == .playing, !s.isCompleted, !isOutOfMistakes else { return }
        s.autoNotes(behavior: settings.oneClickNoteBehavior)
        guard s.notes != session?.notes else { return }
        session = s
        sessionDidMutate(clearHint: true)
        SoundEffect.shared.play(.place, settings: settings)
        persistActiveSave()
    }

    public func toggleNotesMode() {
        guard var s = session, s.status == .playing, !s.isCompleted else { return }
        // 切换笔记模式时保留数字锁。
        selectedDigit = lockedDigit
        if s.inputMode == .notes {
            s.inputMode = lockedDigit != nil ? .digitFirst : (modeBeforeNotes ?? .cellFirst)
            modeBeforeNotes = nil
        } else {
            modeBeforeNotes = lockedDigit == nil ? s.inputMode : .cellFirst
            s.inputMode = .notes
        }
        session = s
        inputMode = s.inputMode
        normalizeLockedDigit()
    }

    public func toggleDigitFirstMode() {
        guard var s = session, s.status == .playing, !s.isCompleted else { return }
        guard s.inputMode != .notes else { return }
        // 切换输入方式会退出数字锁。
        lockedDigit = nil
        modeBeforeNotes = nil
        if s.inputMode == .digitFirst {
            s.inputMode = .cellFirst
            selectedDigit = nil
        } else {
            s.inputMode = .digitFirst
        }
        session = s
        inputMode = s.inputMode
        normalizeLockedDigit()
    }

    // MARK: - 提示

    public func requestHint(_ level: HintLevel) {
        guard var s = session, s.canRequestHint else { return }
        // 有错数时先指出来，不扣提示次数。
        if let wrong = s.firstWrongCell {
            dismissHint()
            selectedCell = wrong
            flashToast("第 \(wrong / 9 + 1) 行第 \(wrong % 9 + 1) 列填错了，改正后再用提示")
            return
        }
        guard let result = s.requestHint(level: level) else {
            flashToast("当前盘面没有可用的逻辑提示步骤")
            return
        }
        if level == .result {
            _ = s.applyHintResult(result)
        }
        session = s
        SoundEffect.shared.play(.hint, settings: settings)
        normalizeLockedDigit()
        if s.isCompleted {
            handleCompletion(from: result.step.placements.last?.cell ?? 40)
            return
        }
        persistActiveSave()
        // 提示卡常驻，直到用户关闭或进行棋盘操作；3 级提示自动应用后仍保留卡片供阅读推理。
        showHintBanner(result)
    }

    @Published public var activeHint: HintResult? = nil {
        didSet {
            preparedHint = nil
            if activeHint != nil { lockedStroke = nil }
        }
    }

    // 只缓存当前展示的一条，不持有 GameSession 或历史；退出过渡的旧视图不能把它写回来。
    private var preparedHint: HintPlaybackPlan?
    func presentation(for hint: HintResult, notes: [CellMask]?) -> HintPlaybackPlan {
        if let preparedHint, preparedHint.hint == hint, preparedHint.notes == notes { return preparedHint }
        let presentation = HintPlaybackPlan(hint: hint, notes: notes)
        if route == .game, activeHint == hint { preparedHint = presentation }
        return presentation
    }
    /// 提示讲解进度：0 看区域，1 看关键格，2 看结论。
    @Published public var hintStage: Int = 0
    /// 分步讲解里当前画出几条链线。
    @Published var hintLinks: Int = 0
    @Published public var celebration: Celebration? = nil

    // MARK: 错误次数上限
    static let baseMistakeLimit = 3
    var mistakeLimit: Int? {
        settings.mistakeLimitEnabled ? Self.baseMistakeLimit : nil
    }
    var isOutOfMistakes: Bool {
        guard let limit = mistakeLimit, let s = session, !s.isCompleted else { return false }
        return s.mistakes >= limit
    }
    private var hintPreparation: (id: UUID, task: Task<Void, Never>)?
    typealias HintDelivery = @MainActor @Sendable ([SolveStep]?) -> Void
    // 非空任务在调度返回后交付结果，求解失败也须通知队列继续。
    var scheduleHintPreparation: (Board, @escaping HintDelivery) -> Task<Void, Never>? = { initial, deliver in
        Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            let result = HumanSolver.solveFast(initial)
            guard !Task.isCancelled else { return }
            await deliver(result.solved ? result.steps : nil)
        }
    }

    private func cancelHintPreparation() {
        hintPreparation?.task.cancel()
        hintPreparation = nil
    }

    /// 当前盘面仍可随时现场求提示。同题重开复用进行中的求解，暂停再入则以新 ID 隔离迟到回调。
    private func prepareHintsIfNeeded() {
        guard let game = session, game.status == .playing, hintPreparation == nil, !generation.isRunning else { return }
        if game.solutionSteps == nil {
            let id = UUID()
            let task = scheduleHintPreparation(game.initialBoard) { [weak self] steps in
                guard let self, self.hintPreparation?.id == id else { return }
                self.hintPreparation = nil
                // 只向最新会话写入脚本。它不参与渲染，不通知整个 AppModel 或覆盖期间的操作。
                if let steps { self.liveSession.value?.solutionSteps = steps }
                self.startNextPrefetch()
            }
            if let task { hintPreparation = (id, task) }
        }
        startNextPrefetch()
    }

    /// 展示/替换提示卡：不设自动消失计时器（旧 12 秒自动清空逻辑已移除）。
    private func showHintBanner(_ result: HintResult) {
        hintStage = result.level == .result ? 2 : 0
        showBanner(result, at: \.activeHint, dismissAfter: nil)
    }

    /// 提示卡「应用这一步」。
    public func applyActiveHint() {
        guard let hint = activeHint, var s = session, s.status == .playing, !s.isCompleted else { return }
        guard s.applyRevealedHint(hint) else {
            dismissHint()
            return
        }
        session = s
        sessionDidMutate(clearHint: true)
        if s.isCompleted {
            handleCompletion(from: hint.step.placements.last?.cell ?? 40)
            return
        }
        if let p = hint.step.placements.first {
            selectedCell = p.cell
            celebration = Celebration.completion(at: p.cell, board: s.board, solution: s.solution,
                                                 completedDigits: liveSession.completedDigits)
        }
        persistActiveSave()
    }

    /// 用户关闭提示卡（X 按钮 / dismissHint）。也可直接写 activeHint = nil。
    public func dismissHint() {
        if activeHint != nil { activeHint = nil }
    }

    // MARK: - 完成结算

    public struct CompletionSummary: Equatable, Identifiable {
        public var id: UUID = UUID()
        public var difficulty: Difficulty
        public var seconds: Int
        public var mistakes: Int
        public var hintsUsed: Int
        public var isNewBest: Bool
        public var mode: GameMode
        public var dailyDate: String?
        public var usedRevealHint: Bool
        public var score: Int
        public var scoreLines: [ScoreLine] = []
    }

    private func handleCompletion(from cell: Int) {
        guard let s = session, s.isCompleted else { return }
        let finishedDay = DateKey.key(for: s.completedAt ?? DailyChallenge.now)
        let credit = challengeDate(for: s, on: finishedDay)
        let beforeBest = stats.stats(for: s.puzzle.difficulty).bestSeconds
        var summary = CompletionSummary(difficulty: s.puzzle.difficulty, seconds: s.elapsedSeconds,
                                        mistakes: s.mistakes, hintsUsed: s.hintsUsed,
                                        isNewBest: false, mode: s.mode, dailyDate: credit,
                                        usedRevealHint: s.usedRevealHint, score: 0)
        summary.scoreLines = ScoreRules.breakdown(difficulty: s.puzzle.difficulty, initial: s.initialBoard,
                                                  current: s.board, solution: s.solution,
                                                  mistakes: s.mistakes, hints: s.hintsUsed,
                                                  seconds: s.elapsedSeconds, finished: true)
        summary.score = ScoreRules.total(summary.scoreLines)
        if let date = credit {
            let rec = DailyRecord(status: .completed, difficulty: s.puzzle.difficulty,
                                  seconds: s.elapsedSeconds, mistakes: s.mistakes)
            dailyRecords[date] = rec
            repository.saveDailyRecords(dailyRecords)
            // 连胜（仅当天）
            var streak = stats.dailyStreak
            StatsEngine.recordDailyCompletion(dateKey: date, todayKey: finishedDay, streak: &streak)
            stats.dailyStreak = streak
        }
        let canRecordBest = !s.usedRevealHint && (beforeBest == nil || s.elapsedSeconds < (beforeBest ?? Int.max))
        StatsEngine.recordCompleted(difficulty: s.puzzle.difficulty, seconds: s.elapsedSeconds,
                                    usedRevealHint: s.usedRevealHint, date: finishedDay, stats: &stats,
                                    canRecordBest: canRecordBest)
        summary.isNewBest = canRecordBest
        completionSummary = summary
        lockedDigit = nil
        repository.saveStats(stats)
        persistActiveSave()
        // 成绩立即落盘，结算页等最后一格的整盘波纹结束再显示。
        dismissHint()
        celebration = animationsActive ? .fullBoard(from: cell) : nil
        showCompletionSheet = celebration == nil
        SoundEffect.shared.play(.complete, settings: settings)
        scheduleTimer()
    }

    func finishBoardAnimation(id: UUID) {
        guard session?.isCompleted == true, celebration?.id == id else { return }
        celebration = nil
        showCompletionSheet = true
    }

    public func dismissCompletion() {
        showCompletionSheet = false
        if let key = completionSummary?.dailyDate, let date = DateKey.date(from: key) {
            dailyCalendarMonth = date
        }
        session = nil
        activeSave = nil
        repository.saveGame(nil)
        selectedCell = nil
        selectedDigit = nil
        lockedDigit = nil
        modeBeforeNotes = nil
        inputMode = .cellFirst
        activeHint = nil
        scheduleTimer()
        route = .home
    }

    public func playAgain() {
        guard let summary = completionSummary else { return }
        // 补卡结束后返回对应月份。
        if summary.mode == .daily { dismissCompletion(); return }
        showCompletionSheet = false
        lockedDigit = nil
        modeBeforeNotes = nil
        selectedDigit = nil
        inputMode = .cellFirst
        activeHint = nil
        session = nil
        activeSave = nil
        repository.saveGame(nil)
        startNewGame(difficulty: summary.difficulty)
    }

    // MARK: - 每日挑战

    /// 只有主动补卡才绑定日期。常规对局按最后一格填对的本地日期记一次。
    func challengeDate(for game: GameSession, on day: String) -> String? {
        let key = game.dailyDate ?? day
        return dailyRecords[key]?.status == .completed ? nil : key
    }

    private func unfinishedDaily(_ date: String) -> GameSession? {
        guard let s = session, !s.isCompleted, challengeDate(for: s, on: todayKey) == date else { return nil }
        return s
    }

    public func dailyLockedDifficulty(dateKey: String) -> Difficulty? {
        if let record = dailyRecords[dateKey], record.status == .completed { return record.difficulty }
        guard let s = unfinishedDaily(dateKey), s.hasBoardProgress else { return nil }
        return s.puzzle.difficulty
    }

    public func startDailyGame(dateKey: String, difficulty: Difficulty) {
        startDailyGame(dateKey: dateKey, difficulty: difficulty, replacing: false)
    }

    private func startDailyGame(dateKey: String, difficulty: Difficulty, replacing: Bool) {
        guard DateKey.isValid(dateKey), dateKey <= todayKey else { return }
        if let existing = dailyRecords[dateKey], existing.status == .completed {
            flashToast("这一天的每日挑战已完成")
            return
        }
        if let s = unfinishedDaily(dateKey), s.hasBoardProgress || s.puzzle.difficulty == difficulty {
            continueGame()
            return
        }
        // 覆盖有进度的对局前先确认。
        if let s = session, !s.isCompleted, s.hasBoardProgress {
            guard replacing else {
                pendingDaily = (dateKey, difficulty)
                return
            }
        }
        startPuzzle(difficulty: difficulty, makeupDate: dateKey == todayKey ? nil : dateKey)
        if let date = DateKey.date(from: dateKey) { dailyCalendarMonth = date }
    }

    public func confirmDailyReplace() {
        guard let request = pendingDaily else { return }
        pendingDaily = nil
        startDailyGame(dateKey: request.dateKey, difficulty: request.difficulty, replacing: true)
    }

    public func dailyStatus(for dateKey: String) -> DailyStatus {
        if dailyRecords[dateKey]?.status == .completed { return .completed }
        return unfinishedDaily(dateKey)?.hasBoardProgress == true ? .inProgress : .notStarted
    }

    public func daysInMonth(of date: Date) -> [Date] {
        let cal = Calendar(identifier: .gregorian)
        guard let range = cal.range(of: .day, in: .month, for: date) else { return [] }
        var comps = cal.dateComponents([.year, .month], from: date)
        comps.day = 1
        guard let first = cal.date(from: comps) else { return [] }
        return range.map { cal.date(byAdding: .day, value: $0 - 1, to: first) ?? first }
    }

    public func completionCountInMonth(_ date: Date, records: [String: DailyRecord]) -> Int {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month], from: date)
        var n = 0
        for (key, rec) in records where rec.status == .completed {
            guard let d = DateKey.date(from: key) else { continue }
            let c = cal.dateComponents([.year, .month], from: d)
            if c.year == comps.year && c.month == comps.month { n += 1 }
        }
        return n
    }

    // MARK: - 统计查询

    public func statsFor(_ difficulty: Difficulty?) -> DifficultyStats {
        if let d = difficulty { return stats.stats(for: d) }
        return stats.all
    }

    public var mainDifficulty: Difficulty { StatsEngine.mainDifficulty(stats: stats) }
    public var suggestedDifficulty: Difficulty? { StatsEngine.suggestedHigherDifficulty(stats: stats) }
    public var currentStreak: Int { StatsEngine.displayedStreak(stats: stats, todayKey: todayKey) }

    // MARK: - 提示卡与短消息

    /// 所有横幅共用关闭调度入口；常驻内容不创建延时任务。
    var scheduleBannerDismissal: (Duration, @escaping @MainActor () -> Void) -> Task<Void, Never>? = { delay, dismiss in
        Task { @MainActor in
            do { try await Task.sleep(for: delay) } catch { return }
            if !Task.isCancelled { dismiss() }
        }
    }

    @discardableResult
    private func showBanner<Value>(_ value: Value, at key: ReferenceWritableKeyPath<AppModel, Value?>,
                                   dismissAfter delay: Duration?) -> Task<Void, Never>? {
        self[keyPath: key] = value
        guard let delay else { return nil }
        return scheduleBannerDismissal(delay) { [weak self] in self?[keyPath: key] = nil }
    }

    public func flashToast(_ text: String) {
        toastTask?.cancel()
        toastTask = showBanner(text, at: \.toastMessage, dismissAfter: .milliseconds(1800))
    }

    // MARK: - 本地数据兼容

    /// 保留给旧调用方的本地合并辅助；当前产品不读取或写入远端数据。
    public func mergeLocalCompatibility(stats remoteStats: StatsData, dailyRecords remoteDaily: [String: DailyRecord],
                                        settings remoteSettings: AppSettings? = nil) {
        stats = StatsData.merge(stats, remoteStats)
        for (k, v) in remoteDaily {
            if let local = dailyRecords[k], local.status == .completed { continue }
            dailyRecords[k] = v
        }
        if let remoteSettings { settings = remoteSettings }
        repository.saveStats(stats)
        repository.saveDailyRecords(dailyRecords)
    }
}

extension AppModel {
    /// 清空运行时状态（设置页重置数据后调用）。
    public func resetRuntimeState() {
        repository.reset()
        recoveryNotice = nil
        settings = AppSettings()
        stats = StatsData()
        dailyRecords = [:]
        dailyCalendarMonth = DailyChallenge.now
        recentPuzzleIds = []
        seenVariantKeys = []
        generatedPuzzles = [:]
        cancelGeneration()
        pendingDaily = nil
        activeSave = nil
        session = nil
        selectedCell = nil
        selectedDigit = nil
        lockedDigit = nil
        modeBeforeNotes = nil
        inputMode = .cellFirst
        activeHint = nil
        completionSummary = nil
        showCompletionSheet = false
        hasEverStarted = false
        route = .home
        scheduleTimer()
        persistSettings()
        repository.saveStats(stats)
        repository.saveDailyRecords(dailyRecords)
        repository.saveRecentPuzzleIds(recentPuzzleIds)
        repository.saveGame(nil)
    }
}
