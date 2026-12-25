//
//  ChristmasGameView.swift
//  SudokuGame / UI / Christmas3D
//
//  v2 圣诞主题对局页（独立视图，不改 GameView / BoardGridView / BoardEffects）：
//  - 夜空深蓝条 + 冰蓝 clay 圆钮（game_back / game_pause）+ 奶油信息胶囊
//  - 3D 棋盘：姜饼奶油底座（10pt 侧壁）+ 81 个凸起奶油方块（r9、2pt 缝、宫间 3pt 缝）
//    给定海军蓝压印、玩家蓝色浮雕、错误红浮雕、选中糖果红下陷白字、同行列宫香草、同数字布丁
//  - 笔记 3×3、提示链线（Canvas）、提示落点高亮
//  - 六工具按钮 + 九 Clay 数字键（长按锁定，复用 PressEventBridge）
//  - 暂停遮罩（静态雪景 + 三个 clay 按钮）与圣诞结算 sheet（3D 礼物徽章 + 彩带雪花）
//  动效只用 CubicKeyframe / withAnimation spring；不使用 SpringKeyframe。
//

import SwiftUI

// MARK: - 圣诞对局页

public struct ChristmasGameView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var completionReady = false
    @FocusState private var focused: Bool

    public init() {}

    private var animate: Bool { model.animationsActive && !reduceMotion }

    public var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 900 && geo.size.height >= 700
            ZStack {
                nightBackground
                if let s = model.session {
                    if wide {
                        wideContent(s)
                    } else if geo.size.width > geo.size.height {
                        landscapeContent(s, size: geo.size)
                    } else {
                        portraitContent(s, size: geo.size)
                    }
                    if s.status == .paused && !s.isCompleted { pausedOverlay(s) }
                } else {
                    VStack(spacing: 12) {
                        Text("没有进行中的对局").font(.system(.headline, design: .rounded).weight(.heavy)).foregroundStyle(.white)
                        ClayActionButton(title: "回到首页", systemImage: "house.fill", prominent: true, height: 50) { model.route = .home }
                            .frame(maxWidth: 220)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(KeyCaptureView { event in handleKey(event) })
        .onAppear { focused = true }
        .sheet(isPresented: Binding(
            get: { model.showCompletionSheet && completionReady },
            set: { if !$0 { model.showCompletionSheet = false } }
        )) {
            if let summary = model.completionSummary { ChristmasCompletionView(summary: summary) }
        }
        .task(id: model.showCompletionSheet) {
            completionReady = false
            guard model.showCompletionSheet else { return }
            try? await Task.sleep(for: .seconds(animate ? 1.2 : 0.1))
            completionReady = true
        }
        .onChange(of: model.inputMode) { _, newValue in
            if var s = model.session { s.inputMode = newValue; model.session = s }
        }
    }

    // MARK: 背景

    private var nightBackground: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1E2A86), Color(hex: 0x2B3AA8), Color(hex: 0x4458C4)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            // 极少量星点（专注解题，不加飘雪/吉祥物）
            Canvas { context, size in
                let pts: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 0.05, 1.6), (0.2, 0.09, 1.2), (0.33, 0.04, 1.4), (0.47, 0.085, 1.1), (0.6, 0.05, 1.5), (0.74, 0.09, 1.2), (0.88, 0.04, 1.6), (0.95, 0.1, 1.1)]
                for p in pts {
                    context.fill(Path(ellipseIn: CGRect(x: p.0 * size.width, y: p.1 * size.height, width: p.2, height: p.2)), with: .color(.white.opacity(0.6)))
                }
            }
            .frame(height: 120).frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            RadialGradient(colors: [Color(hex: 0x8FD8FF).opacity(0.18), .clear], center: UnitPoint(x: 0.1, y: 0.05), startRadius: 2, endRadius: 200)
                .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    // MARK: 布局（与 GameView 相同的高度预算）

    private func portraitContent(_ s: GameSession, size: CGSize) -> some View {
        let keypadVisible = model.settings.showBottomKeypad
        let hasHint = model.activeHint != nil
        let fixed: CGFloat = 48 + 24 + 62 + (keypadVisible ? 76 : 0) + 112
        let reserved = hasHint ? 48 + 300 : fixed
        let side = min(max(0, size.width - 16), max(160, size.height - reserved))
        return VStack(spacing: hasHint ? 8 : 10) {
            topBar(s)
                .padding(.horizontal, 12)
            if !hasHint { Spacer(minLength: 0) }
            clayBoard(s)
                .frame(width: side, height: side)
            if hasHint {
                hintArea
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                lockSlot
                    .padding(.horizontal, 12)
                if !hasHint { Spacer(minLength: 2) }
                toolRow(s)
                    .padding(.horizontal, 8)
                if keypadVisible {
                    numPad(s, compact: true)
                        .padding(.horizontal, 8)
                        .padding(.top, hasHint ? 4 : 8)
                }
                if !hasHint { Spacer(minLength: 0).frame(maxHeight: 12) }
            }
            AdBannerSlot()
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func landscapeContent(_ s: GameSession, size: CGSize) -> some View {
        let side = min(max(160, size.height - (8 + 48 + 6 + 8)), max(160, size.width * 0.48))
        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 6) {
                topBar(s)
                clayBoard(s).frame(width: side, height: side)
                Spacer(minLength: 0)
            }
            .frame(width: side)
            VStack(spacing: 8) {
                toolRow(s)
                lockSlot
                if model.settings.showBottomKeypad { numPad(s, compact: true) }
                hintArea
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func wideContent(_ s: GameSession) -> some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 14) {
                topBar(s)
                clayBoard(s)
            }
            .frame(maxWidth: 600)
            VStack(spacing: 14) {
                if model.activeHint == nil { sidePanel(s) }
                if let hint = model.activeHint {
                    ChristmasHintPanel(hint: hint, onClose: { model.dismissHint() })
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

    private func sidePanel(_ s: GameSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("逻辑提示").font(.headline.weight(.heavy)).foregroundStyle(ClayInk.text)
            Text("题目难度值：\(s.puzzle.score) · 最高技巧：\(techniqueName(s.puzzle.maxTechnique))")
                .font(.caption).foregroundStyle(ClayInk.textSecondary)
            ProgressView(value: Double(81 - s.board.values.filter { $0 == 0 }.count), total: 81)
                .tint(ClayInk.accent)
            Text("已填 \(s.board.values.filter { $0 != 0 }.count) / 81 格")
                .font(.caption2).foregroundStyle(ClayInk.textSecondary)
            Text("键盘：方向键/WASD 选格 · 1-9 填数 · N 笔记 · 空格擦除 · ⌘Z 撤销 · ⇧⌘Z 重做")
                .font(.caption2).foregroundStyle(ClayInk.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .claySurface(radius: 24)
    }

    private func techniqueName(_ raw: String) -> String {
        Technique(rawValue: raw)?.displayName ?? raw
    }

    @ViewBuilder
    private var hintArea: some View {
        if let hint = model.activeHint {
            ChristmasHintPanel(hint: hint, onClose: { model.dismissHint() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
        } else {
            Spacer(minLength: 0)
        }
    }

    // MARK: 顶栏

    private var activeLockedDigit: Int? {
        guard let s = model.session, let d = model.lockedDigit, (1...9).contains(d),
              s.status == .playing, !s.isCompleted, !s.completedDigits.contains(d) else { return nil }
        return d
    }

    private func liveScore(_ s: GameSession) -> Int {
        ScoreRules.total(ScoreRules.breakdown(difficulty: s.puzzle.difficulty, initial: s.initialBoard,
                                              current: s.board, solution: s.solution,
                                              mistakes: s.mistakes, hints: s.hintsUsed,
                                              seconds: s.elapsedSeconds, finished: false))
    }

    private func topBar(_ s: GameSession) -> some View {
        HStack(spacing: 10) {
            ClayCircleButton(systemName: "chevron.left", id: "game_back", label: "返回") { model.returnHome() }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Image(systemName: s.puzzle.difficulty.symbolName).font(.caption.weight(.bold))
                    Text(s.mode == .daily ? "每日挑战 · \(s.dailyDate ?? "")" : s.puzzle.difficulty.displayName)
                        .font(.system(.subheadline, design: .rounded).weight(.heavy))
                }
                .foregroundStyle(ClayInk.text)
                HStack(spacing: 8) {
                    Text("⏱ \(TimeText.format(s.elapsedSeconds))")
                        .accessibilityIdentifier("game_timer")
                    Text(model.settings.errorCheck == .realtime ? "错误 \(s.mistakes)" : "错误 --")
                        .accessibilityIdentifier("game_mistakes")
                    if model.settings.errorCheck == .realtime {
                        Text("得分 \(liveScore(s))")
                    }
                }
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(ClayInk.textSecondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ClayInk.creamWall).offset(y: 3)
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [ClayInk.creamLight, ClayInk.cream, ClayInk.creamDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
                }
                .shadow(color: ClayInk.shadow.opacity(0.28), radius: 8, y: 5)
            }
            ClayCircleButton(systemName: "pause.fill", id: "game_pause", label: "暂停") { model.pause() }
        }
    }

    // MARK: 3D 棋盘

    private func clayBoard(_ s: GameSession) -> some View {
        ChristmasClayBoard(session: s,
                           selectedCell: model.selectedCell,
                           selectedDigit: model.selectedDigit,
                           lockedDigit: model.lockedDigit,
                           hint: model.activeHint,
                           hintStage: model.hintStage,
                           conflicts: s.conflictCells,
                           errorCheck: model.settings.errorCheck)
            .environmentObject(model)
    }

    // MARK: 工具行

    private var lockSlot: some View {
        ZStack {
            if let d = activeLockedDigit {
                Text("连续填 \(d) · 再点一次解除")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(ClayInk.red.opacity(0.85)))
                    .accessibilityIdentifier("lock_status")
                    .accessibilityLabel("已锁定数字 \(d)，点棋盘空格连续填写，再点一次解锁")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 24)
    }

    private func toolRow(_ s: GameSession) -> some View {
        HStack(spacing: 6) {
            toolButton("撤回", "arrow.uturn.backward", enabled: s.canUndo, id: "tool_undo") { model.undo() }
            toolButton("重做", "arrow.uturn.forward", enabled: s.canRedo, id: "tool_redo") { model.redo() }
            toolButton("擦除", "eraser.fill", enabled: true, id: "tool_erase") { model.eraseSelected() }
            toolButton(model.inputMode == .notes ? "笔记·开" : "笔记", "pencil.tip.crop.circle.fill",
                       enabled: true, active: model.inputMode == .notes, id: "tool_notes") { model.toggleNotesMode() }
            toolButton("提示", "lightbulb.fill", enabled: s.canRequestHint, id: "tool_hint") { model.requestHint(.technique) }
            toolButton("一键笔记", "square.grid.3x3.fill", enabled: true, id: "tool_autonotes") {
                AdGate.run(.oneTapNotes) { model.requestAutoNotes() }
            }
        }
    }

    private func toolButton(_ title: String, _ symbol: String, enabled: Bool, active: Bool = false,
                            id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18, weight: .heavy)).frame(height: 21)
                Text(title).font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .foregroundStyle(active ? Color.white : (enabled ? ClayInk.accent : ClayInk.textSecondary.opacity(0.45)))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .claySurface(radius: 20, prominent: active)
            .opacity(enabled || active ? 1 : 0.62)
        }
        .buttonStyle(ClayPressStyle(scale: 0.955, enabled: enabled))
        .disabled(!enabled)
        .accessibilityIdentifier(id)
        .accessibilityLabel(title)
    }

    // MARK: 数字键盘

    private func numPad(_ s: GameSession, compact: Bool) -> some View {
        let completed = s.completedDigits
        let locked = activeLockedDigit
        return Group {
            if completed.count == 9 {
                Text("1–9 已全部填完")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(ClayInk.text)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .claySurface(radius: 18)
                    .accessibilityIdentifier("digit_pad_done")
            } else if compact {
                HStack(spacing: 4) {
                    ForEach(1...9, id: \.self) { d in
                        if completed.contains(d) {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 68)
                        } else {
                            ChristmasDigitKey(title: "\(d)",
                                              isSelected: locked == d || (locked == nil && model.selectedDigit == d),
                                              isLocked: locked == d, compact: true,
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
                            ChristmasDigitKey(title: "\(d)",
                                              isSelected: locked == d || (locked == nil && model.selectedDigit == d),
                                              isLocked: locked == d, compact: false,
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
            Color(hex: 0x1B2A6B).opacity(0.62).ignoresSafeArea()
            LinearGradient(colors: [Color(hex: 0x2B3AA8).opacity(0.85), Color(hex: 0x4F62D8).opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                // 静态雪人打瞌睡小景（纯 SwiftUI 矢量）
                ZStack {
                    Circle().fill(.white.opacity(0.16)).frame(width: 96, height: 96)
                    VStack(spacing: -6) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 4).fill(ClayInk.navy).frame(width: 34, height: 22).offset(y: 2)
                            Capsule().fill(ClayInk.navy).frame(width: 46, height: 6).offset(y: 12)
                        }
                        Circle().fill(.white).frame(width: 30, height: 30)
                            .overlay(alignment: .center) {
                                HStack(spacing: 8) {
                                    Capsule().fill(ClayInk.navy).frame(width: 6, height: 2)
                                    Capsule().fill(ClayInk.navy).frame(width: 6, height: 2)
                                }
                                .offset(y: 2)
                            }
                        Circle().fill(.white).frame(width: 44, height: 44)
                            .overlay(alignment: .top) {
                                Capsule().fill(ClayInk.red).frame(width: 40, height: 7).offset(y: 6)
                            }
                    }
                }
                .accessibilityHidden(true)
                Text("已暂停").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(ClayInk.text)
                Text("用时 \(TimeText.format(s.elapsedSeconds)) · 计时已停止")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
                VStack(spacing: 10) {
                    ClayActionButton(title: "继续游戏", systemImage: "play.fill", prominent: true, height: 50, id: "paused_resume") { model.resume() }
                    ClayActionButton(title: "重开本题", systemImage: "arrow.counterclockwise", prominent: false, height: 50, id: "paused_restart") { model.restartCurrentGame() }
                    ClayActionButton(title: "放弃本局", systemImage: "xmark", prominent: false, tint: ClayInk.strawberry, height: 50, id: "paused_abandon") { model.abandonCurrentGame() }
                }
                .frame(maxWidth: 290)
                Text("切到后台会自动暂停，盘面已被遮挡以防偷看。")
                    .font(.caption.weight(.medium)).foregroundStyle(ClayInk.textSecondary)
            }
            .padding(24)
            .padding(.bottom, 6)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 32, style: .continuous).fill(ClayInk.creamWall).offset(y: 8)
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(LinearGradient(colors: [ClayInk.creamLight, ClayInk.cream, ClayInk.creamDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                }
                .shadow(color: ClayInk.shadow.opacity(0.4), radius: 24, y: 14)
            }
            .padding(.horizontal, 22)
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

    private func moveSelection(_ s: GameSession, dr: Int, dc: Int) {
        let current = model.selectedCell ?? 0
        let r = max(0, min(8, current / 9 + dr))
        let c = max(0, min(8, current % 9 + dc))
        model.selectedCell = r * 9 + c
    }
}

// MARK: - Clay 数字键

struct ChristmasDigitKey: View {
    let title: String
    let isSelected: Bool
    let isLocked: Bool
    let compact: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void

    enum Phase: Equatable { case idle, pressing, longPressed }
    static var longPressDelay: TimeInterval { 0.35 }

    @State private var phase: Phase = .idle
    @State private var pressTask: Task<Void, Never>?

    var body: some View {
        Visual
            .contentShape(RoundedRectangle(cornerRadius: compact ? 18 : 16, style: .continuous))
            .overlay(PressEventBridge(onPressDown: pressDown, onPressUp: pressUp, onPressCancel: pressCancel))
            .opacity(phase == .pressing ? 0.86 : 1)
            .scaleEffect(phase == .pressing ? 0.90 : 1)
            .animation(.easeOut(duration: 0.09), value: phase)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isLocked ? "已锁定" : (isSelected ? "已选中" : ""))
            .accessibilityAction { onTap() }
            .onDisappear { cancelPending() }
    }

    private func pressDown() {
        cancelPending()
        phase = .pressing
        let delay = Self.longPressDelay
        pressTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            guard phase == .pressing else { return }
            phase = .longPressed
            onLongPress()
        }
    }
    private func pressUp() {
        pressTask?.cancel(); pressTask = nil
        let current = phase
        phase = .idle
        if current == .pressing { onTap() }
    }
    private func pressCancel() { cancelPending(); phase = .idle }
    private func cancelPending() { pressTask?.cancel(); pressTask = nil }

    private var filled: Bool { isSelected && !isLocked }

    @ViewBuilder
    private var Visual: some View {
        let ink: Color = filled ? .white : (isLocked ? ClayInk.red : ClayInk.text)
        let radius: CGFloat = compact ? 18 : 16
        ZStack(alignment: .bottom) {
            // 侧壁
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(filled ? ClayInk.redWall : ClayInk.creamWall)
                .frame(height: (compact ? 68 : 58) - 5)
                .offset(y: 5)
            // 顶面
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: filled
                            ? [Color(hex: 0xF05471), ClayInk.red, ClayInk.redDeep]
                            : [ClayInk.creamLight, ClayInk.cream, ClayInk.creamDeep],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .frame(height: (compact ? 68 : 58) - 5)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(filled ? 0.5 : 0.9), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1.4)
                .frame(height: (compact ? 68 : 58) - 5)
            Text(title)
                .font(.system(size: compact ? 32 : 29, weight: isLocked ? .black : .heavy, design: .rounded))
                .foregroundStyle(ink)
                .shadow(color: filled ? ClayInk.redWall.opacity(0.6) : Color(hex: 0xC9B48F).opacity(0.55), radius: 0, y: 1)
                .frame(height: (compact ? 68 : 58) - 5)
                .overlay(alignment: .bottom) {
                    if isLocked {
                        Circle().fill(ClayInk.red).frame(width: 6, height: 6).offset(y: -3)
                    }
                }
        }
        .frame(height: compact ? 68 : 58)
        .shadow(color: filled ? ClayInk.redWall.opacity(0.35) : ClayInk.shadow.opacity(0.18), radius: filled ? 8 : 5, y: filled ? 5 : 4)
        .animation(.easeOut(duration: 0.12), value: filled)
        .animation(.spring(duration: 0.28, bounce: 0.35), value: isLocked)
    }
}

// MARK: - 圣诞结算页

public struct ChristmasCompletionView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let summary: AppModel.CompletionSummary

    @State private var appeared = false
    @State private var shownScore = 0
    @State private var shownLines = 0
    @State private var confettiOn = true

    private var animate: Bool { model.animationsActive && !reduceMotion }

    public init(summary: AppModel.CompletionSummary) { self.summary = summary }

    public var body: some View {
        ZStack {
            // 暗蓝遮罩 + 夜空
            LinearGradient(colors: [Color(hex: 0x1B2A6B).opacity(0.96), Color(hex: 0x2B3AA8).opacity(0.96), Color(hex: 0x4F62D8).opacity(0.96)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    badge
                    Text(summary.mode == .daily ? "每日挑战完成！" : "完成啦！")
                        .font(.system(size: 31, weight: .heavy, design: .rounded))
                        .foregroundStyle(ClayInk.text)
                    scoreCard
                    if summary.isNewBest {
                        HStack(spacing: 5) {
                            ClayStarGlyph(color: Color(hex: 0xFFB84D)).font(.footnote)
                            Text("刷新最佳时间")
                                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                                .foregroundStyle(ClayInk.text)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background {
                            ZStack {
                                Capsule().fill(Color(hex: 0xD88A1C).opacity(0.85)).offset(y: 2.5)
                                Capsule().fill(LinearGradient(colors: [Color(hex: 0xFFE9BE), ClayInk.apricot], startPoint: .top, endPoint: .bottom))
                                Capsule().strokeBorder(.white.opacity(0.8), lineWidth: 1)
                            }
                        }
                        .accessibilityIdentifier("completion_new_best")
                    }
                    Text("\(summary.difficulty.displayName) · 用时 \(TimeText.format(summary.seconds)) · 失误 \(summary.mistakes) · 提示 \(summary.hintsUsed)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ClayInk.textSecondary)
                    buttons
                }
                .padding(22)
                .padding(.top, 14)
                .background {
                    ZStack {
                        RoundedRectangle(cornerRadius: 32, style: .continuous).fill(ClayInk.creamWall).offset(y: 8)
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .fill(LinearGradient(colors: [ClayInk.creamLight, ClayInk.cream, ClayInk.creamDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                    }
                    .shadow(color: ClayInk.shadow.opacity(0.35), radius: 22, y: 14)
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 26)
            }
            if animate && confettiOn {
                ChristmasConfetti(count: ProcessInfo.processInfo.isLowPowerModeEnabled ? 56 : 90)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .interactiveDismissDisabled(true)
        .task { await reveal() }
    }

    private var badge: some View {
        ZStack {
            // 奶油+冰蓝圆台
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0xEAF4FF), Color(hex: 0xC7E0FF)], startPoint: .top, endPoint: .bottom))
                .frame(width: 124, height: 124)
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
                .shadow(color: ClayInk.shadow.opacity(0.22), radius: 12, y: 8)
            ChristmasBadgeScene(animates: animate, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
                .frame(width: 128, height: 128)
                .clipShape(Circle())
                .offset(y: 6)
        }
        .frame(width: 124, height: 124)
        .scaleEffect(appeared ? 1 : 0.2)
        .opacity(appeared ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("圣诞礼物徽章")
    }

    private var scoreCard: some View {
        VStack(spacing: 8) {
            Text("\(shownScore)")
                .font(.system(size: 52, weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(ClayInk.accent)
                .contentTransition(.numericText(value: Double(shownScore)))
                .accessibilityIdentifier("completion_score")
            ForEach(Array(summary.scoreLines.enumerated()), id: \.element.id) { index, line in
                HStack {
                    Text(line.title).font(.subheadline.weight(.semibold)).foregroundStyle(ClayInk.textSecondary)
                    Spacer()
                    Text(line.points >= 0 ? "+\(line.points)" : "\(line.points)")
                        .font(.body.weight(.heavy).monospacedDigit())
                        .foregroundStyle(line.points < 0 ? ClayInk.wrong : ClayInk.text)
                }
                .opacity(index < shownLines ? 1 : 0)
                .offset(y: index < shownLines ? 0 : 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(ClayInk.iceWall.opacity(0.7)).offset(y: 4)
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(LinearGradient(colors: [ClayInk.iceLight, ClayInk.ice, ClayInk.iceDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if summary.mode != .daily {
                ClayActionButton(title: "再来一局", systemImage: "arrow.clockwise", prominent: true, height: 52, id: "completion_again") { model.playAgain() }
            }
            ClayActionButton(title: "返回首页", systemImage: "house.fill", prominent: false, height: 52, id: "completion_home") { model.dismissCompletion() }
        }
    }

    private func reveal() async {
        guard animate else {
            appeared = true
            shownLines = summary.scoreLines.count
            shownScore = summary.score
            confettiOn = false
            return
        }
        withAnimation(.spring(duration: 0.6, bounce: 0.55)) { appeared = true }
        var running = 0
        for (index, line) in summary.scoreLines.enumerated() {
            try? await Task.sleep(for: .seconds(0.3))
            running += line.points
            withAnimation(.spring(duration: 0.3, bounce: 0.2)) {
                shownLines = index + 1
                shownScore = max(0, running)
            }
        }
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) { shownScore = summary.score }
        // 彩带 3.2s 后自停并移除（不再渲染 Canvas）。
        try? await Task.sleep(for: .seconds(3.3))
        confettiOn = false
    }
}

/// 圣诞彩带 + 雪花（Canvas + TimelineView，3.2s 截止，自停移除；full 90 / ambient 56）。
struct ChristmasConfetti: View {
    let count: Int
    @State private var finished = false
    private static let palette: [Color] = [ClayInk.red, Color(hex: 0xFFC83D), ClayInk.mint, ClayInk.skyPastel, Color(hex: 0xFF8FC7), Color.white]

    private struct Piece {
        let x: CGFloat, delay: Double, speed: Double, spin: Double, size: CGFloat, drift: CGFloat, isFlake: Bool, colorIndex: Int
    }
    private let pieces: [Piece]

    init(count: Int) {
        self.count = count
        self.pieces = (0..<count).map { i in
            let r = { (k: Int) -> CGFloat in
                let v = sin(Double(i * 31 + k * 17) * 12.9898) * 43758.5453
                return CGFloat(v - floor(v))
            }
            return Piece(x: r(1), delay: Double(r(2)) * 0.5, speed: 0.55 + Double(r(3)) * 0.55, spin: 2 + Double(r(4)) * 6,
                         size: 5 + r(5) * 5, drift: (r(6) - 0.5) * 80, isFlake: i % 3 == 0, colorIndex: i % Self.palette.count)
        }
    }

    var body: some View {
        ZStack {
            if !finished {
                TimelineView(.animation(paused: finished)) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(startDate)
                    Canvas { context, size in
                        draw(context: &context, size: size, elapsed: elapsed)
                    }
                }
                .task {
                    try? await Task.sleep(for: .seconds(3.3))
                    finished = true
                }
            }
        }
    }

    private func draw(context: inout GraphicsContext, size: CGSize, elapsed: TimeInterval) {
        guard elapsed >= 0, elapsed < 3.2 else { return }
        for p in pieces {
            let t = elapsed - p.delay
            guard t > 0 else { continue }
            let y = -20 + CGFloat(t * p.speed * 360)
            guard y < size.height + 30 else { continue }
            let x = p.x * size.width + p.drift * CGFloat(sin(t * 1.7 + Double(p.x) * 6))
            let fade = max(0.0, min(1.0, (3.2 - elapsed) / 0.5))
            let color = Self.palette[p.colorIndex]
            if p.isFlake {
                let r = p.size * 0.9
                var path = Path()
                for k in 0..<3 {
                    let a = Double(k) * .pi / 3 + t * 0.9
                    path.move(to: CGPoint(x: x - CGFloat(cos(a)) * r, y: y - CGFloat(sin(a)) * r))
                    path.addLine(to: CGPoint(x: x + CGFloat(cos(a)) * r, y: y + CGFloat(sin(a)) * r))
                }
                context.stroke(path, with: .color(.white.opacity(0.9 * fade)), lineWidth: 1.5)
            } else {
                let w = p.size, h = p.size * 0.55
                let rot = CGFloat(t * p.spin)
                let rect = CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
                let transform = CGAffineTransform(rotationAngle: rot)
                let rotated = rect.applying(transform)
                context.fill(Path(roundedRect: rotated, cornerRadius: 1.2), with: .color(color.opacity(0.95 * fade)))
            }
        }
    }

    @State private var startDate = Date()
}
