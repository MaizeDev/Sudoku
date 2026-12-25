//
//  GameView.swift
//  SudokuGame / UI
//
//  对局页面：顶栏（难度/计时/错误/提示）、棋盘、暂停遮罩、底部操作区与数字键盘。
//  iOS 用底部数字键盘；macOS 用键盘快捷键（方向/WASD、1-9、N 笔记、空格擦除、⌘Z 撤销）。
//

import SwiftUI

public struct GameView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// 结算页稍后弹出，让最后一步的棋盘动画先播完。
    @State private var completionReady = false
    @FocusState private var focused: Bool

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            let wide = isWideLayout(size: geo.size)
            ZStack {
                if let s = model.session {
                    content(s, size: geo.size, wide: wide)
                    if model.isOutOfMistakes {
                        mistakeOverlay
                    } else if s.status == .paused && !s.isCompleted {
                        pausedOverlay(s)
                    }
                } else {
                    Text("没有进行中的对局").foregroundStyle(palette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AmbientBackground())
        .navigationTitle("")
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .background(KeyCaptureView { event in handleKey(event) })
        .onAppear { focused = true }
        .sheet(isPresented: Binding(
            get: { model.showCompletionSheet && completionReady },
            set: { if !$0 { model.showCompletionSheet = false } }
        )) {
            if let summary = model.completionSummary { CompletionSheet(summary: summary) }
        }
        .task(id: model.showCompletionSheet) {
            completionReady = false
            guard model.showCompletionSheet else { return }
            try? await Task.sleep(for: .seconds(model.animationsActive ? 1.2 : 0.1))
            completionReady = true
        }
        .onChange(of: model.inputMode) { _, newValue in
            if var s = model.session { s.inputMode = newValue; model.session = s }
        }
    }

    // MARK: 布局

    /// 宽屏（macOS 窗口 / iPad 横屏）用左右双栏；其余按宽高比走竖屏或横屏紧凑布局。
    private func isWideLayout(size: CGSize) -> Bool {
        #if os(macOS)
        return size.width >= 920 && size.height >= 620
        #else
        return size.width >= 900 && size.height >= 700 && size.width / max(size.height, 1) < 1.25
        #endif
    }

    @ViewBuilder
    private func content(_ s: GameSession, size: CGSize, wide: Bool) -> some View {
        if wide {
            wideContent(s)
        } else if size.width > size.height {
            landscapeContent(s, size: size)
        } else {
            portraitContent(s, size: size)
        }
    }

    /// 手机竖屏：信息栏 → 棋盘（尽量占满宽度）→ 底部拇指区（工具 + 数字键）。
    private func portraitContent(_ s: GameSession, size: CGSize) -> some View {
        let keypadVisible = model.settings.showBottomKeypad
        let hasHint = model.activeHint != nil
        // 底部预留约一个 TabView 的高度（另有系统安全区），其余高度均分给各区间距。
        let bottomReserve: CGFloat = 56
        let blocks: CGFloat = 6 + 44 + 42 + 58 + (keypadVisible ? 60 : 0) + bottomReserve
        let reserved = hasHint ? 96 + min(390, size.height * 0.48) : blocks + 44
        let side = min(max(0, size.width - 16), max(160, size.height - reserved))
        // 份数：标题-统计 1，统计-棋盘 0.6，棋盘-工具 1，工具-数字 1。
        let gap = min(36, max(10, (size.height - blocks - side) / 3.6))
        return VStack(spacing: 0) {
            topBar(s, spacing: hasHint ? 8 : gap)
                .padding(.horizontal, 14)
            board(s)
                .frame(width: side, height: side)
                .padding(.top, hasHint ? 8 : gap * 0.6)
            if hasHint {
                hintArea
                    .padding(.top, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                lockSlot
                    .frame(height: gap)
                    .padding(.horizontal, 12)
                toolRow(s)
                    .padding(.horizontal, 10)
                if keypadVisible {
                    numPad(s, compact: true)
                        .padding(.horizontal, 8)
                        .padding(.top, gap)
                }
                Spacer(minLength: 0)
            }
            AdBannerSlot()
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.35, bounce: 0.15), value: hasHint)
    }

    /// 手机横屏 / 矮窗口：左侧棋盘，右侧工具、键盘与提示面板，避免棋盘按宽度撑出屏幕。
    private func landscapeContent(_ s: GameSession, size: CGSize) -> some View {
        let side = min(max(160, size.height - (8 + 96 + 6 + 8)),
                       max(160, size.width * 0.48))
        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 6) {
                topBar(s)
                board(s)
                    .frame(width: side, height: side)
                Spacer(minLength: 0)
            }
            .frame(width: side)
            VStack(spacing: 8) {
                toolRow(s)
                lockSlot
                if model.settings.showBottomKeypad {
                    numPad(s, compact: true)
                }
                hintArea
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// macOS / iPad 宽屏：左侧棋盘，右侧侧栏（逻辑信息 + 提示面板 + 工具 + 数字网格）。
    private func wideContent(_ s: GameSession) -> some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 14) {
                topBar(s)
                board(s)
            }
            .frame(maxWidth: 620)
            VStack(spacing: 14) {
                if model.activeHint == nil { sidePanel(s) }
                if let hint = model.activeHint {
                    HintPanelView(hint: hint, onClose: { model.dismissHint() })
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                toolRow(s)
                lockSlot
                numPad(s, compact: false)
            }
            .frame(maxWidth: 360)
            .padding(.top, 46)
        }
        .padding(.horizontal, 26).padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// 提示面板：只在有 activeHint 时出现，并占满下方剩余空间（面板内部 ScrollView 负责滚动）。
    @ViewBuilder
    private var hintArea: some View {
        if let hint = model.activeHint {
            HintPanelView(hint: hint, onClose: { model.dismissHint() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
        } else {
            Spacer(minLength: 0)
        }
    }

    /// 当前有效的锁定数字（自动排除已填完 / 非进行中的陈旧状态）。
    private var activeLockedDigit: Int? {
        guard let s = model.session, let d = model.lockedDigit, (1...9).contains(d),
              s.status == .playing, !s.isCompleted, !s.completedDigits.contains(d) else { return nil }
        return d
    }

    private func board(_ s: GameSession) -> some View {
        BoardGridView(session: s, selectedCell: model.selectedCell, selectedDigit: model.selectedDigit,
                      hint: model.activeHint, conflicts: s.conflictCells,
                      errorCheck: model.settings.errorCheck)
    }

    // MARK: 顶栏

    private func topBar(_ s: GameSession, spacing: CGFloat = 8) -> some View {
        VStack(spacing: spacing) {
        HStack(spacing: 10) {
            Button { model.returnHome() } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("game_back")

            HStack(spacing: 6) {
                Image(systemName: s.puzzle.difficulty.symbolName).foregroundStyle(palette.accent)
                Text(s.mode == .daily ? "每日挑战 · \(s.dailyDate ?? "")" : s.puzzle.difficulty.displayName)
                    .foregroundStyle(palette.textPrimary)
            }
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Button { model.pause() } label: {
                Image(systemName: "pause.fill")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("game_pause")
            .accessibilityLabel("暂停")
            moreMenu
        }
        statsBar(s)
        }
    }

    /// 用时 / 错误 / 得分三栏等宽，文字变长也不会换行挤乱顶栏。
    private func statsBar(_ s: GameSession) -> some View {
        let realtime = model.settings.errorCheck == .realtime
        return HStack(spacing: 0) {
            stat("用时", TimeText.format(s.elapsedSeconds), id: "game_timer")
            stat("错误", !realtime ? "--" : model.mistakeLimit.map { "\(s.mistakes)/\($0)" } ?? "\(s.mistakes)",
                 color: realtime && s.mistakes > 0 ? palette.wrong : palette.textPrimary, id: "game_mistakes")
            stat("得分", realtime ? "\(liveScore(s))" : "--", color: palette.accent, id: "game_score")
        }
        .padding(.vertical, 4)
    }

    private func stat(_ title: String, _ value: String, color: Color? = nil, id: String) -> some View {
        VStack(spacing: 1) {
            Text(title).font(.caption).foregroundStyle(palette.textSecondary)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(color ?? palette.textPrimary)
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    // MARK: 侧面板 / 工具行

    /// macOS 侧栏：技巧信息与当前状态。
    private func setting<T>(_ key: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { model.settings[keyPath: key] },
                set: { model.settings[keyPath: key] = $0; model.persistSettings() })
    }

    /// 次数用完：看广告续一次、重开或放弃。
    private var mistakeOverlay: some View {
        ZStack {
            palette.background.opacity(0.92).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "heart.slash.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(palette.wrong)
                Text("错误次数用完了").font(.title2.weight(.bold)).foregroundStyle(palette.textPrimary)
                Button {
                    AdGate.run(.extraMistake) {
                        model.bonusMistakes += 1
                        model.resume()
                    }
                } label: {
                    Text(AdGate.isTesting ? "再给 1 次机会" : "看广告，再给 1 次").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                Button { model.restartCurrentGame(); model.resume() } label: {
                    Text("重新开始").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                Button("放弃本局", role: .destructive) { model.abandonCurrentGame() }
            }
            .controlSize(.large)
            .padding(28)
            .frame(maxWidth: 360)
        }
        .onAppear { model.pause() }
    }

    private var moreMenu: some View {
        Menu {
            Picker("错误提示", selection: setting(\.errorCheck)) {
                Text("填错立即标红").tag(ErrorCheckMode.realtime)
                Text("填满后再检查").tag(ErrorCheckMode.onComplete)
                Text("关闭").tag(ErrorCheckMode.off)
            }
            .pickerStyle(.menu)
            Toggle("错误次数上限（3 次）", isOn: Binding(
                get: { model.settings.mistakeLimitEnabled },
                set: { on in
                    let apply = { @MainActor in
                        model.settings.mistakeLimitEnabled = on
                        model.persistSettings()
                    }
                    if on { apply() } else { AdGate.run(.disableMistakeLimit, reward: apply) }
                }))
            Toggle("自动清除笔记", isOn: setting(\.autoClearNotes))
            Toggle("音效", isOn: setting(\.soundEnabled))
            Toggle("触觉反馈", isOn: setting(\.hapticsEnabled))
            Toggle("动画", isOn: setting(\.animationsEnabled))
        } label: {
            Image(systemName: "ellipsis")
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .accessibilityLabel("更多")
        .accessibilityIdentifier("game_more")
    }

    private func sidePanel(_ s: GameSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("逻辑提示").font(.headline).foregroundStyle(palette.textPrimary)
            Text("题目难度值：\(s.puzzle.score) · 最高技巧：\(techniqueName(s.puzzle.maxTechnique))")
                .font(.caption).foregroundStyle(palette.textSecondary)
            if s.puzzle.puzzleId.hasPrefix("var_") || s.puzzle.puzzleId.hasPrefix("gen_") {
                Label("本题为动态生成 / 同构变体，不限库存", systemImage: "sparkles")
                    .font(.caption2).foregroundStyle(palette.accent)
            }
            ProgressView(value: Double(81 - s.board.values.filter { $0 == 0 }.count), total: 81)
                .tint(palette.accent)
            Text("已填 \(81 - s.board.values.filter { $0 == 0 }.count - (81 - s.initialBoard.values.filter { $0 == 0 }.count)) / \(81 - s.initialBoard.values.filter { $0 == 0 }.count) 格")
                .font(.caption2).foregroundStyle(palette.textSecondary)
            Divider()
            Text("键盘：方向键/WASD 选格 · 1-9 填数 · N 笔记 · 空格擦除 · ⌘Z 撤销 · ⇧⌘Z 重做")
                .font(.caption2).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func liveScore(_ s: GameSession) -> Int {
        ScoreRules.total(ScoreRules.breakdown(difficulty: s.puzzle.difficulty, initial: s.initialBoard,
                                              current: s.board, solution: s.solution,
                                              mistakes: s.mistakes, hints: s.hintsUsed,
                                              seconds: s.elapsedSeconds, finished: false))
    }

    private func techniqueName(_ raw: String) -> String {
        Technique(rawValue: raw)?.displayName ?? raw
    }

    private func toolRow(_ s: GameSession) -> some View {
        GlassEffectContainer(spacing: 4) {
        HStack(spacing: 8) {
            toolButton("撤回", "arrow.uturn.backward", enabled: s.canUndo, id: "tool_undo") { model.undo() }
            toolButton("重做", "arrow.uturn.forward", enabled: s.canRedo, id: "tool_redo") { model.redo() }
            toolButton("擦除", "eraser", enabled: true, id: "tool_erase") { model.eraseSelected() }
            toolButton(model.inputMode == .notes ? "笔记·开" : "笔记", "pencil.tip.crop.circle",
                       enabled: true, active: model.inputMode == .notes, id: "tool_notes") { model.toggleNotesMode() }
            toolButton("提示", "lightbulb", enabled: s.canRequestHint, id: "tool_hint") { model.requestHint(.technique) }
            toolButton("一键笔记", "square.grid.3x3", enabled: true, id: "tool_autonotes") {
                AdGate.run(.oneTapNotes) { model.requestAutoNotes() }
            }
        }
        }
    }

    private func toolButton(_ title: String, _ symbol: String, enabled: Bool, active: Bool = false,
                            id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                    .frame(height: 22)
                Text(title).font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .foregroundStyle(active ? palette.onAccent : (enabled ? palette.accent : palette.textSecondary.opacity(0.5)))
            .contentShape(Rectangle())
            .background(active ? palette.accent : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
        .accessibilityLabel(title)
    }

    // MARK: 数字键盘

    /// 锁定提示条的固定占位：锁定 / 解锁时下方按键不跳动。
    private var lockSlot: some View {
        ZStack {
            if let d = activeLockedDigit { lockStatusRow(d) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 24)
    }

    /// 锁定状态行：非视觉提示 + 再次点按解锁说明（不抢键盘高度，仅在锁定期间出现）。
    private func lockStatusRow(_ d: Int) -> some View {
        Text("连续填 \(d) · 再点一次解除")
            .font(.caption.weight(.medium))
            .foregroundStyle(palette.textSecondary)
            .accessibilityIdentifier("lock_status")
            .accessibilityLabel("已锁定数字 \(d)，点棋盘空格连续填写，再点一次解锁")
    }

    private func numPad(_ s: GameSession, compact: Bool) -> some View {
        // 已填满的数字隐藏但保留原位，其他按键不挪动、不变宽；撤销/擦除后自然重新出现。
        let completed = s.completedDigits
        let locked = activeLockedDigit
        return Group {
            if completed.count == 9 {
                Text("1–9 已全部填完")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: compact ? 60 : 58)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.surface))
                    .accessibilityIdentifier("digit_pad_done")
            } else if compact {
                HStack(spacing: 4) {
                    ForEach(1...9, id: \.self) { d in
                        if completed.contains(d) {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 60)
                        } else {
                        DigitKeyButton(title: "\(d)", isSelected: locked == d || (locked == nil && model.selectedDigit == d),
                                       isLocked: locked == d, compact: true, palette: palette,
                                       onTap: { model.selectDigit(d) },
                                       onLongPress: { model.lockDigit(d) })
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("digit_\(d)")
                            .accessibilityLabel("数字 \(d)")
                        }
                    }
                }
            } else {
                let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(1...9, id: \.self) { d in
                        if completed.contains(d) {
                            Color.clear.frame(height: 58)
                        } else {
                        DigitKeyButton(title: "\(d)", isSelected: locked == d || (locked == nil && model.selectedDigit == d),
                                       isLocked: locked == d, compact: false, palette: palette,
                                       onTap: { model.selectDigit(d) },
                                       onLongPress: { model.lockDigit(d) })
                            .accessibilityIdentifier("digit_\(d)")
                            .accessibilityLabel("数字 \(d)")
                        }
                    }
                }
            }
        }
    }

    // MARK: 暂停遮罩

    private func pausedOverlay(_ s: GameSession) -> some View {
        ZStack {
            palette.background.opacity(0.97).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 64)).foregroundStyle(palette.accent)
                Text("已暂停").font(.title.weight(.bold)).foregroundStyle(palette.textPrimary)
                Text("用时 \(TimeText.format(s.elapsedSeconds)) · 计时已停止")
                    .font(.subheadline).foregroundStyle(palette.textSecondary)
                VStack(spacing: 10) {
                    Button {
                        model.resume()
                    } label: {
                        Label("继续游戏", systemImage: "play.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .glassSurface(radius: 20, tint: palette.accent, interactive: true)
                            .foregroundStyle(palette.onAccent)
                    }
                    .accessibilityIdentifier("paused_resume")
                    Button {
                        model.restartCurrentGame()
                    } label: {
                        Label("重开本题", systemImage: "arrow.counterclockwise")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .glassSurface(radius: 20, interactive: true)
                            .foregroundStyle(palette.textPrimary)
                    }
                    .accessibilityIdentifier("paused_restart")
                    Button {
                        model.abandonCurrentGame()
                    } label: {
                        Label("放弃本局", systemImage: "xmark")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .glassSurface(radius: 20, tint: palette.wrong.opacity(0.18), interactive: true)
                            .foregroundStyle(palette.wrong)
                    }
                    .accessibilityIdentifier("paused_abandon")
                }
                .frame(maxWidth: 280)
                Text("切到后台会自动暂停，盘面已被遮挡以防偷看。")
                    .font(.caption).foregroundStyle(palette.textSecondary)
            }
            .padding(28)
        }
        .transition(.opacity)
    }

    // MARK: macOS 键盘

    private func handleKey(_ event: KeyEvent) {
        guard let s = model.session, s.status == .playing, !s.isCompleted else { return }
        if event.isCommand {
            if event.key == "z" && event.isShift { model.redo() }
            else if event.key == "z" { model.undo() }
            return
        }
        switch event.key {
        case "up", "w": moveSelection(s, dr: -1, dc: 0)
        case "down", "s": moveSelection(s, dr: 1, dc: 0)
        case "left", "a": moveSelection(s, dr: 0, dc: -1)
        case "right", "d": moveSelection(s, dr: 0, dc: 1)
        case "space":
            if event.isShift { model.toggleDigitFirstMode() } else { model.eraseSelected() }
        case "delete": model.eraseSelected()
        case "n": model.toggleNotesMode()
        default:
            if let n = Int(event.key), (1...9).contains(n), let cell = model.selectedCell {
                if event.isShift {
                    let wasNotes = model.session?.inputMode == .notes
                    if !wasNotes { model.toggleNotesMode() }
                    model.selectCell(cell)
                    model.selectDigit(n)
                    if !wasNotes { model.toggleNotesMode() }
                } else {
                    model.selectDigit(n)
                }
            }
        }
    }

    /// 方向键只移动选框，不填数（锁定数字时移动不应批量写入）。
    private func moveSelection(_ s: GameSession, dr: Int, dc: Int) {
        let current = model.selectedCell ?? 0
        let r = max(0, min(8, current / 9 + dr))
        let c = max(0, min(8, current % 9 + dc))
        model.selectedCell = r * 9 + c
    }
}
