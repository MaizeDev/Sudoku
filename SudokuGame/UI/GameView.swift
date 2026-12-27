//
//  GameView.swift
//  SudokuGame / UI
//
//  对局页面：导航、记分板（难度/计时/错误/得分）、棋盘、暂停遮罩、底部操作区与数字键盘。
//  iOS 用底部数字键盘；macOS 用键盘快捷键（方向/WASD、1-9、N 笔记、空格擦除、⌘Z 撤销）。
//

import SwiftUI

public struct GameView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    private var largeText: Bool { typeSize.isAccessibilitySize }
    /// 结算页稍后弹出，让最后一步的棋盘动画先播完。
    @State private var completionReady = false
    @State private var showSettings = false
    @FocusState private var focused: Bool

    public init() {}

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                if let s = model.session {
                    content(s, size: geo.size)
                        .accessibilityHidden(s.status == .paused || model.isOutOfMistakes)
                        .allowsHitTesting(s.status == .playing && !model.isOutOfMistakes)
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

    @ViewBuilder
    private func content(_ s: GameSession, size: CGSize) -> some View {
        if size.width >= (largeText ? 860 : 580), size.width > size.height || size.width >= 900 {
            let wide = size.width >= 900 && size.height >= 580
            let side = min(620, size.width * 0.53, max(268, size.height - 144))
            HStack(alignment: .top, spacing: wide ? 26 : 12) {
                ScrollView {
                    VStack(spacing: 10) {
                        topBar(s)
                        board(s).frame(width: side, height: side)
                    }
                    .padding(.vertical, 10)
                }
                .frame(width: side)
                ScrollView {
                    VStack(spacing: 12) {
                        if wide && model.activeHint == nil { sidePanel(s) }
                        controls(s, compact: false)
                    }
                    .padding(.vertical, 12)
                }
                .frame(maxWidth: 400)
            }
            .padding(.horizontal, 12)
            .scrollBounceBehavior(.basedOnSize)
        } else {
            // 留白在滚动视口之外，内容变高也不能把按键推入标签栏位置。
            #if os(iOS)
            let bottomSpace: CGFloat = 72
            #else
            let bottomSpace: CGFloat = 8
            #endif
            let short = size.height < 660
            ScrollView {
                PortraitGameLayout(availableHeight: max(0, size.height - bottomSpace - 8)) {
                    topBar(s, spacing: short ? 4 : 12)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .padding(.horizontal, 4)
                    board(s)
                    controls(s, compact: true, iconsOnly: short)
                }
                .frame(maxWidth: 660)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.bottom, bottomSpace)
        }
    }

    @ViewBuilder
    private func controls(_ s: GameSession, compact: Bool, iconsOnly: Bool = false) -> some View {
        if let hint = model.activeHint {
            HintPanelView(hint: hint, onClose: model.dismissHint)
                .padding(.horizontal, 4)
        } else {
            VStack(spacing: iconsOnly ? 6 : 12) {
                toolRow(s, iconsOnly: iconsOnly)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                numPad(s, compact: compact)
            }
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
                      hint: model.activeHint, conflicts: s.conflictCells)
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
                .accessibilityLabel("返回首页")

                statusTitle(s)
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

    @ViewBuilder
    private func statusTitle(_ s: GameSession) -> some View {
        if let d = activeLockedDigit {
            lockStatusRow(d)
        } else if s.mode == .daily, let date = s.dailyDate {
            Text("每日挑战 · \(date.suffix(5))")
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityLabel("每日挑战，\(date)")
        }
    }

    private func statsBar(_ s: GameSession) -> some View {
        HStack(spacing: 0) {
            stat("难度", s.puzzle.difficulty.displayName, color: palette.textSecondary, id: "game_difficulty")
            stat("用时", TimeText.format(s.elapsedSeconds), id: "game_timer")
            stat("错误", model.mistakeLimit.map { "\(s.mistakes)/\($0)" } ?? "\(s.mistakes)", color: s.mistakes > 0 ? palette.wrong : nil, id: "game_mistakes")
            stat("得分", "\(liveScore(s))", color: palette.accent, id: "game_score")
        }
    }

    private func stat(_ title: String, _ value: String, color: Color? = nil, id: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.caption).foregroundStyle(palette.textSecondary)
            Text(value)
                .contentTransition(.numericText())
                .foregroundStyle(color ?? palette.textPrimary)
                .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    // MARK: 侧面板 / 工具行

    /// 次数用完：重开或放弃。
    private var mistakeOverlay: some View {
        ZStack {
            palette.background.opacity(0.92).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Image(systemName: "heart.slash.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(palette.wrong)
                    Text("错误次数用完了").font(.title2.weight(.bold)).foregroundStyle(palette.textPrimary)
                    Button { model.restartCurrentGame(); model.resume() } label: {
                        Text("重新开始").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    Button("放弃本局", role: .destructive) { model.abandonCurrentGame() }
                }
                .controlSize(.large)
                .padding(28)
                .frame(maxWidth: 360)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear { model.pause() }
    }

    private var moreMenu: some View {
        Button { showSettings = true } label: {
            Image(systemName: "ellipsis")
                .font(.headline)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("更多")
        .accessibilityIdentifier("game_more")
        .sheet(isPresented: $showSettings) {
            GameSettingsSheet()
                .environmentObject(model)
                .environment(\.palette, palette)
        }
    }

    /// macOS 侧栏：技巧信息与当前状态。
    private func sidePanel(_ s: GameSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("逻辑提示").font(.headline).foregroundStyle(palette.textPrimary)
            Text("题目难度值：\(s.puzzle.score) · 最高技巧：\(techniqueName(s.puzzle.maxTechnique))")
                .font(.caption).foregroundStyle(palette.textSecondary)
            if s.puzzle.puzzleId.hasPrefix("var_") || s.puzzle.puzzleId.hasPrefix("gen_") {
                Label("本题为动态生成 / 同构变体，不限库存", systemImage: "sparkles")
                    .font(.caption2).foregroundStyle(palette.accent)
            }
            let total = s.initialBoard.values.filter { $0 == 0 }.count
            let filled = total - s.board.values.filter { $0 == 0 }.count
            ProgressView(value: Double(filled), total: Double(max(1, total)))
                .tint(palette.accent)
            Text("已填 \(filled) / \(total) 格")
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

    private func toolRow(_ s: GameSession, iconsOnly: Bool) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: iconsOnly ? 2 : 6),
                            count: !iconsOnly && typeSize >= .xxLarge ? 3 : 6)
        return LazyVGrid(columns: columns, spacing: 4) {
            toolButton(iconsOnly, "撤回", "arrow.uturn.backward", enabled: s.canUndo, id: "tool_undo") { model.undo() }
            toolButton(iconsOnly, "重做", "arrow.uturn.forward", enabled: s.canRedo, id: "tool_redo") { model.redo() }
            toolButton(iconsOnly, "擦除", "eraser", enabled: true, id: "tool_erase") { model.eraseSelected() }
            toolButton(iconsOnly, model.inputMode == .notes ? "笔记·开" : "笔记", "pencil.tip.crop.circle",
                       enabled: true, active: model.inputMode == .notes, id: "tool_notes") { model.toggleNotesMode() }
            toolButton(iconsOnly, "一键笔记", "square.grid.3x3", enabled: true, id: "tool_autonotes") { model.requestAutoNotes() }
            toolButton(iconsOnly, "提示", "lightbulb", enabled: s.canRequestHint, badge: s.remainingHints, id: "tool_hint") {
                model.requestHint(.technique)
            }
                .accessibilityLabel("提示，剩余 \(s.remainingHints) 次")
        }
    }

    private func toolButton(_ iconsOnly: Bool, _ title: String, _ symbol: String, enabled: Bool, active: Bool = false,
                            badge: Int? = nil, id: String, action: @escaping () -> Void) -> some View {
        let inline = typeSize >= .xxLarge
        let layout = inline ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 4))
        return Button(action: action) {
            layout {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                    .frame(width: 24, height: 22)
                    .overlay(alignment: .topTrailing) {
                        if let badge, badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.onAccent)
                                .frame(width: 16, height: 16)
                                .background(palette.accent, in: Circle())
                                .offset(x: inline ? 5 : 7, y: -6)
                                .accessibilityHidden(true)
                        }
                    }
                if !iconsOnly {
                    Text(title).font(.caption.weight(.medium))
                        .padding(.leading, inline && badge != nil ? 5 : 0)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: iconsOnly || inline ? 44 : 52)
            .foregroundStyle(active ? palette.onAccent : (enabled ? palette.accent : palette.textSecondary.opacity(0.5)))
            .contentShape(Rectangle())
            .background(active ? palette.accent : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: 数字键盘

    private func lockStatusRow(_ d: Int) -> some View {
        Text("已锁定 \(d) · 再点解锁")
            .lineLimit(1)
            .minimumScaleFactor(0.75)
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
            ScrollView {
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
                            model.returnHome()
                        } label: {
                            Label("返回首页", systemImage: "house.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                                .glassSurface(radius: 20, interactive: true)
                                .foregroundStyle(palette.textPrimary)
                        }
                        .accessibilityIdentifier("paused_home")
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
                    Text("返回首页会保存进度，随时可以继续。")
                        .font(.caption).foregroundStyle(palette.textSecondary)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            .accessibilityAddTraits(.isModal)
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

/// 先测量顶栏和操作区，再把剩余空间交给正方形棋盘。小屏或辅助字体下
/// 不把棋盘挤到无法操作的尺寸，超出的内容由外层 ScrollView 承接。
private struct PortraitGameLayout: Layout {
    let availableHeight: CGFloat

    private func metrics(width: CGFloat, subviews: Subviews) -> (top: CGFloat, side: CGFloat, gap: CGFloat, height: CGFloat) {
        let proposal = ProposedViewSize(width: width, height: nil)
        let top = subviews[0].sizeThatFits(proposal).height
        let controls = subviews[2].sizeThatFits(proposal).height
        let remaining = availableHeight - top - controls
        let minGap: CGFloat = availableHeight < 580 ? 8 : 14
        let side = min(width, max(252, remaining - 2 * minGap))
        let gap = min(32, max(minGap, (remaining - side) / 2))
        return (top, side, gap, top + side + 2 * gap + controls)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 660
        return CGSize(width: width, height: metrics(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let m = metrics(width: bounds.width, subviews: subviews)
        let row = ProposedViewSize(width: bounds.width, height: nil)
        let boardY = bounds.minY + m.top + m.gap
        subviews[0].place(at: bounds.origin, proposal: row)
        subviews[1].place(at: CGPoint(x: bounds.midX, y: boardY), anchor: .top,
                          proposal: ProposedViewSize(width: m.side, height: m.side))
        subviews[2].place(at: CGPoint(x: bounds.minX, y: boardY + m.side + m.gap), proposal: row)
    }
}
