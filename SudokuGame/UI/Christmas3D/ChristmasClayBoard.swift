//
//  ChristmasClayBoard.swift
//  SudokuGame / UI / Christmas3D
//
//  圣诞主题的 3D 棋盘（独立实现，不改 BoardGridView / BoardEffects）：
//  - 姜饼奶油底座：顶面渐变 + 10pt 侧壁 + 接触影 + 顶部高光；宫间 3pt 物理缝露底座
//  - 81 个凸起奶油方块：圆角 9、格间隙 2pt、3pt 侧壁、接触影
//  - 给定海军蓝压印 / 玩家蓝浮雕 / 错误红浮雕 / 选中糖果红下陷白字 / 同行列宫香草 / 同数字布丁
//  - 笔记 3×3 海军蓝；提示链线 Canvas；落子弹跳（纯 CubicKeyframe）；完成迸发（Canvas 自停）
//  所有热区/标识与 BoardGridView 一致：cell_0..80、accessibilityLabel「第r行第c列，…」
//

import SwiftUI

struct ChristmasClayBoard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let session: GameSession
    let selectedCell: Int?
    let selectedDigit: Int?
    let lockedDigit: Int?
    let hint: HintResult?
    let hintStage: Int
    let conflicts: Set<Int>
    let errorCheck: ErrorCheckMode

    @State private var popCell: Int? = nil
    @State private var popDigit: Int = 0
    @State private var popID: Int = 0
    @State private var popTrigger = 0

    // MARK: 计算属性

    private var selectedValue: Int? {
        guard let c = selectedCell else { return nil }
        let v = Int(session.board.values[c])
        return v == 0 ? nil : v
    }
    private var highlightDigit: Int? { lockedDigit ?? selectedValue ?? selectedDigit }
    private var isBoardFull: Bool { !session.board.values.contains(0) }

    private var hintUnitCells: Set<Int> {
        var result = Set<Int>()
        guard let h = hint else { return result }
        for u in h.highlightUnits where u >= 0 && u < SudokuConstants.units.count { result.formUnion(SudokuConstants.units[u]) }
        for label in h.step.pattern.units {
            guard let first = label.first, let n = Int(label.dropFirst()), (1...9).contains(n) else { continue }
            switch first {
            case "R": result.formUnion(SudokuConstants.units[n - 1])
            case "C": result.formUnion(SudokuConstants.units[9 + n - 1])
            case "B": result.formUnion(SudokuConstants.units[18 + n - 1])
            default: break
            }
        }
        if result.isEmpty { result.formUnion(h.step.pattern.cells) }
        return result
    }
    private var hintElimCells: [Int: [Int]] {
        var result: [Int: [Int]] = [:]
        guard let h = hint, hintStage >= 2 else { return result }
        for e in h.step.eliminations { result[e.cell] = e.digits }
        return result
    }
    private var hintPlacementCells: Set<Int> {
        guard let h = hint, hintStage >= 2 else { return [] }
        return Set(h.step.placements.map(\.cell))
    }
    private func isPeer(_ cell: Int) -> Bool {
        guard let sel = selectedCell, sel != cell else { return false }
        return sel / 9 == cell / 9 || sel % 9 == cell % 9 || SudokuConstants.boxIndex(sel) == SudokuConstants.boxIndex(cell)
    }

    private var animatePop: Bool { model.animationsActive && !reduceMotion }

    // MARK: body

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let metrics = BoardMetrics(side: side)
            ZStack(alignment: .topLeading) {
                base(side: side)
                ForEach(0..<81, id: \.self) { cell in
                    tile(cell, metrics: metrics)
                        .frame(width: metrics.cell, height: metrics.cell)
                        .position(x: metrics.origin(cell).x + metrics.cell / 2, y: metrics.origin(cell).y + metrics.cell / 2)
                }
                if let h = hint {
                    hintLayer(h, metrics: metrics)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if let c = model.celebration, model.animationsActive, !reduceMotion {
                    ChristmasCelebrationBurst(celebration: c, metrics: metrics)
                        .frame(width: side, height: side)
                        .id(c.id)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: side, height: side)
            .onAppear { metricsCache = metrics }
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: session) { old, new in
            detectPlacement(old: old, new: new)
        }
    }

    @State private var metricsCache: BoardMetrics? = nil

    // MARK: 底座

    private func base(side: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(ClayInk.boardWall)
                .offset(y: 9)
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xFFF8EC), ClayInk.boardTop, ClayInk.boardMid, ClayInk.boardDeep],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1.6)
            // 宫间物理缝（3pt 深色槽）——先画槽，再由格子覆盖其余区域；槽只露在宫与宫之间。
            slotMarks(side: side)
        }
        .frame(width: side, height: side - 6)
        .shadow(color: ClayInk.shadow.opacity(0.34), radius: 14, y: 11)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func slotMarks(side: CGFloat) -> some View {
        let m = BoardMetrics(side: side)
        return Canvas { context, _ in
            // 在宫边界处画 3pt 宽深槽（略深于顶面），营造「底座被切开」的物理缝感。
            let color = ClayInk.boardGap.opacity(0.9)
            for k in 1...2 {
                let cIndex = k * 3
                let x = m.offset(cIndex) - (m.boxGap + m.gap) / 2
                let rectV = CGRect(x: x - m.boxGap / 2, y: m.pad - 2, width: m.boxGap, height: m.inner + 4)
                context.fill(Path(roundedRect: rectV, cornerRadius: 1.5), with: .color(color))
                let y = m.offset(k * 3) - (m.boxGap + m.gap) / 2
                let rectH = CGRect(x: m.pad - 2, y: y - m.boxGap / 2, width: m.inner + 4, height: m.boxGap)
                context.fill(Path(roundedRect: rectH, cornerRadius: 1.5), with: .color(color))
            }
        }
    }

    // MARK: 单格

    @ViewBuilder
    private func tile(_ cell: Int, metrics m: BoardMetrics) -> some View {
        let value = Int(session.board.values[cell])
        let given = session.initialBoard.values[cell] != 0
        let focused = hint == nil
        let peer = focused && isPeer(cell)
        let sameDigit = focused && highlightDigit != nil && value == highlightDigit
        let isSelected = focused && selectedCell == cell
        let wrongValue = value != 0 && !given && session.isWrong(cell)
        let isError = (errorCheck == .realtime && (conflicts.contains(cell) || wrongValue))
            || (errorCheck == .onComplete && isBoardFull && wrongValue)
        let notesMask = session.notes[cell]
        let hintUnit = hintUnitCells.contains(cell)
        let isPlacement = hintPlacementCells.contains(cell)
        let elims = hintElimCells[cell] ?? []
        let size = m.cell

        ZStack {
            tileFace(value: value, given: given, peer: peer, sameDigit: sameDigit, hintUnit: hintUnit, isError: isError, isSelected: isSelected, selectedIsError: isError)
            if value != 0 {
                digit(value, cell: cell, given: given, isError: isError, isSelected: isSelected, size: size, wrongValue: wrongValue)
            } else if notesMask != 0 || !elims.isEmpty {
                notesView(mask: notesMask, elims: elims, size: size, inverted: isSelected, highlight: highlightDigit)
            }
            if isPlacement, let p = hint?.step.placements.first(where: { $0.cell == cell }) {
                // 提示结论：直接展示应填数字（与 BoardGridView 的 HintOverlay 语义一致）
                Text("\(p.digit)")
                    .font(.system(size: size * 0.62, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size - 6, height: size - 6)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ClayInk.red))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.8), lineWidth: 2))
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture { model.selectCell(cell) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(cell: cell, value: value, given: given, mask: notesMask, placement: isPlacement, eliminations: elims))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("cell_\(cell)")
        .accessibilityAction { model.selectCell(cell) }
    }

    private func tileFace(value: Int, given: Bool, peer: Bool, sameDigit: Bool, hintUnit: Bool, isError: Bool, isSelected: Bool, selectedIsError: Bool) -> some View {
        let radius: CGFloat = 9
        let top: Color = {
            if isSelected { return Color(hex: 0xF05471) }
            if isError { return ClayInk.wrongTop }
            if sameDigit { return ClayInk.sameTop }
            if peer { return ClayInk.peerTop }
            if hintUnit { return Color(hex: 0xFFEFC9) }
            return ClayInk.tileTop
        }()
        let mid: Color = {
            if isSelected { return ClayInk.red }
            if isError { return ClayInk.wrongMid }
            if sameDigit { return ClayInk.sameMid }
            if peer { return ClayInk.peerMid }
            if hintUnit { return Color(hex: 0xFFE3B0) }
            return ClayInk.tileMid
        }()
        let deep: Color = {
            if isSelected { return ClayInk.redDeep }
            if isError { return ClayInk.wrongDeep }
            if sameDigit { return ClayInk.sameDeep }
            if peer { return ClayInk.peerDeep }
            if hintUnit { return Color(hex: 0xFFD69A) }
            return ClayInk.tileDeep
        }()
        let wall: Color = isSelected ? (selectedIsError ? ClayInk.redWall : ClayInk.redWallDeep) : (isError ? Color(hex: 0xE0A7B6) : ClayInk.tileWall)
        return ZStack {
            // 侧壁（3pt）
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(wall)
                .offset(y: isSelected ? 1.5 : 3)
            // 顶面
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [top, mid, deep], startPoint: .topLeading, endPoint: .bottomTrailing))
                .offset(y: isSelected ? 1.5 : 0)
            // 顶部高光
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(isSelected ? 0.55 : 0.95), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1.1)
                .offset(y: isSelected ? 1.5 : 0)
        }
        .padding(1)
        .shadow(color: isSelected ? ClayInk.redWall.opacity(0.45) : ClayInk.shadow.opacity(0.16), radius: isSelected ? 3 : 2, y: isSelected ? 2 : 2)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }

    @ViewBuilder
    private func digit(_ value: Int, cell: Int, given: Bool, isError: Bool, isSelected: Bool, size: CGFloat, wrongValue: Bool) -> some View {
        let ink: Color = isSelected ? .white : (isError && !given ? ClayInk.wrong : (given ? ClayInk.given : ClayInk.user))
        let popped = popCell == cell
        let baseFont = Font.system(size: size * (isSelected ? 0.66 : 0.62), weight: given ? .bold : .heavy, design: .rounded)
        Text("\(value)")
            .font(baseFont)
            .foregroundStyle(ink)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .shadow(color: digitShadow(isSelected: isSelected, given: given, isError: isError), radius: 0, x: 0, y: given ? 0.6 : 1)
            .offset(y: isSelected ? 1.5 : 0)
            .keyframeAnimator(initialValue: PopState(), trigger: popped ? popTrigger : -1) { content, state in
                content
                    .scaleEffect(state.scale)
                    .rotationEffect(.degrees(state.rot))
                    .offset(y: state.y)
            } keyframes: { _ in
                // 只用 LinearKeyframe 首帧锚定 + CubicKeyframe 固定轨道（禁止 SpringKeyframe）。
                KeyframeTrack(\.scale) {
                    LinearKeyframe(1.0, duration: 0.001)
                    CubicKeyframe(1.22, duration: 0.09)
                    CubicKeyframe(0.96, duration: 0.12)
                    CubicKeyframe(1.0, duration: 0.15)
                }
                KeyframeTrack(\.rot) {
                    LinearKeyframe(0.0, duration: 0.001)
                    CubicKeyframe(-7.0, duration: 0.09)
                    CubicKeyframe(2.5, duration: 0.12)
                    CubicKeyframe(0.0, duration: 0.15)
                }
                KeyframeTrack(\.y) {
                    LinearKeyframe(0.0, duration: 0.001)
                    CubicKeyframe(-3.0, duration: 0.09)
                    CubicKeyframe(1.2, duration: 0.12)
                    CubicKeyframe(0.0, duration: 0.15)
                }
            }
    }

    private func digitShadow(isSelected: Bool, given: Bool, isError: Bool) -> Color {
        if isSelected { return ClayInk.redWallDeep.opacity(0.55) }
        if isError { return Color(hex: 0x8E1229).opacity(0.5) }
        if given { return Color.white.opacity(0.65) }
        return Color(hex: 0x0B3D80).opacity(0.55)
    }

    @ViewBuilder
    private func notesView(mask: CellMask, elims: [Int], size: CGFloat, inverted: Bool, highlight: Int?) -> some View {
        let digits = SudokuConstants.digits(mask)
        let cellSide = size / 3
        let elimSet = Set(elims)
        ZStack {
            ForEach(0..<9, id: \.self) { idx in
                let d = idx + 1
                let present = digits.contains(d)
                if present {
                    Text("\(d)")
                        .font(.system(size: cellSide * 0.62, weight: .heavy, design: .rounded))
                        .foregroundStyle(elimSet.contains(d) ? ClayInk.wrong : (inverted ? Color.white : (highlight == d ? ClayInk.accent : ClayInk.noteInk)))
                        .strikethrough(elimSet.contains(d), color: ClayInk.wrong)
                        .frame(width: cellSide, height: cellSide)
                        .position(x: cellSide * (CGFloat(idx % 3) + 0.5), y: cellSide * (CGFloat(idx / 3) + 0.5))
                }
            }
        }
        .frame(width: size, height: size)
        .offset(y: inverted ? 1.5 : 0)
    }

    // MARK: 提示层（链线 / 关键格环）

    @ViewBuilder
    private func hintLayer(_ h: HintResult, metrics m: BoardMetrics) -> some View {
        ZStack {
            if hintStage >= 1 {
                if let chain = h.step.chain, chain.count >= 2 {
                    Canvas { context, _ in
                        for (a, b) in zip(chain, chain.dropFirst()) where a.cell != b.cell || a.digit != b.digit {
                            var seg = Path()
                            let oa = m.origin(a.cell), ob = m.origin(b.cell)
                            seg.move(to: CGPoint(x: oa.x + m.cell / 2, y: oa.y + m.cell / 2))
                            seg.addLine(to: CGPoint(x: ob.x + m.cell / 2, y: ob.y + m.cell / 2))
                            let strong = a.linkToNext == .strong
                            context.stroke(seg, with: .color(strong ? ClayInk.user.opacity(0.9) : ClayInk.hint.opacity(0.85)),
                                           style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: strong ? [] : [6, 5]))
                        }
                    }
                    .frame(width: m.side, height: m.side)
                }
                ForEach(Array(Set(h.step.pattern.cells)).sorted(), id: \.self) { cell in
                    let o = m.origin(cell)
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(ClayInk.user, lineWidth: 3)
                        .frame(width: m.cell - 2, height: m.cell - 2)
                        .position(x: o.x + m.cell / 2, y: o.y + m.cell / 2)
                }
            }
            if hintStage >= 2 {
                ForEach(Array(h.step.eliminations.enumerated()), id: \.offset) { _, e in
                    let o = m.origin(e.cell)
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(ClayInk.wrong, style: StrokeStyle(lineWidth: 2.5, dash: [5, 3]))
                        .frame(width: m.cell - 4, height: m.cell - 4)
                        .position(x: o.x + m.cell / 2, y: o.y + m.cell / 2)
                }
            }
        }
    }

    // MARK: 落子检测（仅用户 0→正确解 的单一新填格触发；提示/撤销/重做/重开不触发）

    private func detectPlacement(old: GameSession, new: GameSession) {
        guard animatePop else { return }
        guard old.puzzle.puzzleId == new.puzzle.puzzleId else { return }
        guard old.status == .playing, new.status == .playing, !new.isCompleted else { return }
        guard new.undoStack.count == old.undoStack.count + 1 else { return }
        guard old.redoStack.isEmpty, new.redoStack.isEmpty else { return }
        guard new.hintsUsed == old.hintsUsed, new.usedRevealHint == old.usedRevealHint else { return }
        var changed: [Int] = []
        for c in 0..<81 where old.board.values[c] != new.board.values[c] {
            changed.append(c)
        }
        guard changed.count == 1 else { return }
        let cell = changed[0]
        let nv = new.board.values[cell]
        guard old.board.values[cell] == 0, nv != 0, Int(nv) == Int(new.solution.values[cell]) else { return }
        guard new.initialBoard.values[cell] == 0 else { return }
        // 只对「刚填进去的那个数字」弹跳；视图在下一帧提交，避免与本次 body 求值冲突。
        DispatchQueue.main.async {
            popCell = cell
            popDigit = Int(nv)
            popID += 1
            popTrigger = popID
        }
    }

    // MARK: 无障碍

    private func accessibilityLabel(cell: Int, value: Int, given: Bool, mask: CellMask, placement: Bool, eliminations: [Int]) -> String {
        let r = cell / 9 + 1, c = cell % 9 + 1
        let suffix: String
        if value != 0 {
            suffix = "\(value)" + (given ? "，给定" : "")
        } else if mask != 0 {
            suffix = "笔记 " + SudokuConstants.digits(mask).map(String.init).joined(separator: " ")
        } else {
            suffix = "空"
        }
        var hintSuffix = ""
        if placement, let p = hint?.step.placements.first(where: { $0.cell == cell }) {
            hintSuffix = "，提示填 \(p.digit)"
        } else if !eliminations.isEmpty {
            hintSuffix = "，提示删除候选 " + eliminations.map(String.init).joined(separator: " ")
        }
        return "第\(r)行第\(c)列，\(suffix)\(hintSuffix)"
    }
}

extension ClayInk {
    static let noteInk = Color(hex: 0x586691)
}

/// 落子弹跳状态（CubicKeyframe 固定轨道，全有限值）。
struct PopState {
    var scale: CGFloat = 1.0
    var rot: Double = 0.0
    var y: CGFloat = 0.0
}

/// 棋盘几何：底座内边距 pad；格间隙 gap=2；宫间缝 boxGap=3。
struct BoardMetrics {
    let side: CGFloat
    let pad: CGFloat
    let gap: CGFloat = 2
    let boxGap: CGFloat = 3
    let cell: CGFloat
    let inner: CGFloat

    init(side: CGFloat) {
        let safeSide = side.isFinite ? max(0, side) : 0
        self.side = safeSide
        self.pad = safeSide * 0.024
        self.inner = max(0, safeSide - 2 * pad)
        let gapsTotal = 6 * gap + 2 * boxGap
        self.cell = max(0, (inner - gapsTotal) / 9)
    }

    /// 第 i 列/行块的起始偏移（相对底座内左上）。
    func offset(_ i: Int) -> CGFloat {
        guard i > 0 else { return 0 }
        return CGFloat(i) * cell + CGFloat(i) * gap + CGFloat(i / 3) * (boxGap - gap)
    }

    func origin(_ cell: Int) -> CGPoint {
        let r = cell / 9, c = cell % 9
        return CGPoint(x: pad + offset(c), y: pad + offset(r))
    }
}

// MARK: - 完成迸发（Canvas 一次性，≤36 粒，1.2s 自停；不改动原 CelebrationOverlay）

struct ChristmasCelebrationBurst: View {
    let celebration: Celebration
    let metrics: BoardMetrics
    @State private var start = Date()
    @State private var finished = false

    private static let colors: [Color] = [Color(hex: 0xFFC83D), Color(hex: 0xFF6B85), Color.white, Color(hex: 0x7FE3A8), Color(hex: 0x8FD8FF)]

    var body: some View {
        Group {
            if finished {
                EmptyView()
            } else {
                TimelineView(.animation(paused: finished)) { timeline in
                    let t = timeline.date.timeIntervalSince(start)
                    Canvas { context, size in
                        guard t >= 0, t < 1.2 else { return }
                        let progress = t / 1.2
                        // 1) 完成格金色圆角环扩散（按 wave 延迟）
                        for (cell, delay) in celebration.wave {
                            let local = t - delay
                            guard local > 0, local < 0.7 else { continue }
                            let k = local / 0.7
                            let o = metrics.origin(cell)
                            let center = CGPoint(x: o.x + metrics.cell / 2, y: o.y + metrics.cell / 2)
                            let r = metrics.cell * (0.35 + 0.55 * k)
                            let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                            context.stroke(Path(roundedRect: rect, cornerRadius: r * 0.3), with: .color(Color(hex: 0xFFC83D).opacity((1 - k) * 0.9)), lineWidth: 2.2)
                        }
                        // 2) 雪粒迸发：从完成区域中心向外（36 粒，确定性角度）
                        let keys = celebration.wave.keys.sorted()
                        guard !keys.isEmpty else { return }
                        var cx: CGFloat = 0, cy: CGFloat = 0
                        for c in keys { let o = metrics.origin(c); cx += o.x + metrics.cell / 2; cy += o.y + metrics.cell / 2 }
                        cx /= CGFloat(keys.count); cy /= CGFloat(keys.count)
                        let maxR = metrics.side * 0.42
                        let count = keys.count > 3 ? 36 : 24
                        for i in 0..<count {
                            let a = Double(i) / Double(count) * 2 * .pi + Double(i % 5) * 0.21
                            let speed = 0.55 + Double(i % 4) * 0.15
                            let ease = 1 - pow(1 - Double(progress), 2.2)
                            let dist = maxR * CGFloat(speed * ease)
                            let x = cx + cos(a) * dist
                            let y = cy + sin(a) * dist + CGFloat(progress * progress) * 16
                            let r = (i % 3 == 0 ? 3.4 : 2.2) * (1 - CGFloat(progress) * 0.55)
                            let alpha = max(0, 1 - progress * 1.05)
                            let color = i % 3 == 0 ? Color.white : Self.colors[i % Self.colors.count]
                            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color.opacity(alpha)))
                        }
                    }
                }
                .task {
                    try? await Task.sleep(for: .seconds(1.25))
                    finished = true
                }
            }
        }
    }
}

// MARK: - 圣诞版提示面板（clay；功能与 HintPanelView 相同：三步讲解 / 上一步 / 下一步 / 应用）

public struct ChristmasHintPanel: View {
    @EnvironmentObject private var model: AppModel
    private let hint: HintResult
    private let onClose: () -> Void

    public init(hint: HintResult, onClose: @escaping () -> Void) {
        self.hint = hint
        self.onClose = onClose
    }

    private let stageTitles = ["看区域", "看关键格", "看结论"]
    private var stage: Int { min(max(model.hintStage, 0), 2) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            stageBar
            ScrollView {
                stageContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(stage)
            }
            .accessibilityIdentifier("hint_scroll")
            actions
        }
        .padding(14)
        .claySurface(radius: 26)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hint_panel")
    }

    private var header: some View {
        HStack(spacing: 8) {
            ClayPastelBadge(systemName: "lightbulb.fill", fill: ClayInk.apricot, deep: ClayInk.apricotDeep, size: 30, iconColor: Color(hex: 0x9A5B00))
            Text(stage == 0 ? "观察一下" : (hint.title.isEmpty ? hint.level.title : hint.title))
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(ClayInk.text)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .accessibilityIdentifier("hint_title")
            Spacer(minLength: 4)
            Button(action: onClose) {
                ZStack {
                    Circle().fill(ClayInk.iceWall).frame(width: 32, height: 32).offset(y: 2.5)
                    Circle().fill(LinearGradient(colors: [ClayInk.skyLight, ClayInk.skyDeep], startPoint: .top, endPoint: .bottom)).frame(width: 32, height: 32)
                    Image(systemName: "xmark").font(.footnote.weight(.black)).foregroundStyle(ClayInk.text)
                }
                .frame(width: 34, height: 36)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提示")
            .accessibilityIdentifier("hint_close")
        }
    }

    private var stageBar: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { i in
                VStack(spacing: 4) {
                    Capsule()
                        .fill(i <= stage ? ClayInk.hint : ClayInk.iceWall)
                        .frame(height: 4)
                    Text(stageTitles[i])
                        .font(.system(.caption2, design: .rounded).weight(i == stage ? .heavy : .medium))
                        .foregroundStyle(i == stage ? ClayInk.text : ClayInk.textSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private var stageContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch stage {
            case 0:
                Text("先盯住亮起的\(unitText)，想想哪里能推进。")
                    .font(.subheadline.weight(.bold))
            case 1:
                if !hint.lead.isEmpty {
                    Text(hint.lead).font(.subheadline.weight(.bold))
                        .accessibilityIdentifier("hint_lead")
                }
                ForEach(Array(hint.reasoning.enumerated()), id: \.offset) { index, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1)")
                            .font(.caption2.weight(.black).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 19, height: 19)
                            .background(Circle().fill(ClayInk.red))
                        Text(line).font(.footnote.weight(.medium))
                    }
                    .accessibilityElement(children: .combine)
                }
            default:
                ForEach(actionLines, id: \.self) { line in
                    Label(line, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .accessibilityIdentifier("hint_conclusion")
                }
            }
        }
        .foregroundStyle(ClayInk.text)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if stage > 0 {
                Button("上一步") { go(stage - 1) }
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(ClayInk.text)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ClayInk.creamWall).offset(y: 4)
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ClayInk.creamLight)
                        }
                    }
                    .buttonStyle(ClayPressStyle(scale: 0.95))
            }
            Spacer()
            if stage < 2 {
                Button("下一步") { go(stage + 1) }
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ClayInk.redWall).offset(y: 4)
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0xF05471), ClayInk.red, ClayInk.redDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                    }
                    .buttonStyle(ClayPressStyle(scale: 0.95))
                    .accessibilityIdentifier("hint_next")
            } else if hint.level == .result {
                Button("知道了", action: onClose)
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ClayInk.redWall).offset(y: 4)
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0xF05471), ClayInk.red, ClayInk.redDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                    }
                    .buttonStyle(ClayPressStyle(scale: 0.95))
            } else {
                Button("应用这一步") { model.applyActiveHint() }
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ClayInk.redWall).offset(y: 4)
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0xF05471), ClayInk.red, ClayInk.redDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                    }
                    .buttonStyle(ClayPressStyle(scale: 0.95))
                    .accessibilityIdentifier("hint_apply")
            }
        }
    }

    private func go(_ next: Int) {
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) { model.hintStage = next }
    }

    private var unitText: String {
        let names = hint.step.pattern.units.compactMap { label -> String? in
            guard let first = label.first, let n = Int(label.dropFirst()) else { return nil }
            switch first {
            case "R": return "第 \(n) 行"
            case "C": return "第 \(n) 列"
            case "B": return "第 \(n) 宫"
            default: return nil
            }
        }
        return names.isEmpty ? "区域" : names.joined(separator: "、")
    }

    private var actionLines: [String] {
        func name(_ cell: Int) -> String { "第 \(cell / 9 + 1) 行第 \(cell % 9 + 1) 列" }
        let fills = hint.step.placements.map { "\(name($0.cell))填 \($0.digit)" }
        let removals = hint.step.eliminations.map { e in
            "\(name(e.cell))删去候选 \(e.digits.map(String.init).joined(separator: "、"))"
        }
        return fills + removals
    }
}
