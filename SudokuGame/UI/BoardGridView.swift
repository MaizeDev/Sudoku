//
//  BoardGridView.swift
//  SudokuGame / UI
//
//  棋盘视图：9×9 格、选中 / 同行列宫 / 相同数字高亮、错误标红、提示与链式高亮。
//

import SwiftUI

public struct BoardGridView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.colorSchemeContrast) private var contrast
    #if os(iOS)
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    #endif
    let session: GameSession
    let selectedCell: Int?
    let selectedDigit: Int?
    let hint: HintResult?
    let conflicts: Set<Int>
    var interactive: Bool = true

    public init(session: GameSession, selectedCell: Int?, selectedDigit: Int?, hint: HintResult?,
                conflicts: Set<Int>, interactive: Bool = true) {
        self.session = session
        self.selectedCell = selectedCell
        self.selectedDigit = selectedDigit
        self.hint = hint
        self.conflicts = conflicts
        self.interactive = interactive
    }

    private var selectedValue: Int? {
        guard let c = selectedCell else { return nil }
        let v = Int(session.board.values[c])
        return v == 0 ? nil : v
    }

    /// 高亮数字优先级：锁定数字 > 选中格里的数字 > 键盘上点选的数字。
    private var highlightDigit: Int? {
        guard hint == nil, !session.isCompleted, model.settings.digitHighlight != .off else { return nil }
        return model.lockedDigit ?? selectedValue ?? selectedDigit
    }

    private var hintStage: Int { model.hintStage }

    /// 第 3 步才展示要删掉的候选。
    private var hintElimCells: [Int: [Int]] {
        var result: [Int: [Int]] = [:]
        guard let h = hint, hintStage >= 2 else { return result }
        for e in h.step.eliminations { result[e.cell] = e.digits }
        return result
    }

    /// 提示「落子」目标格，仅第 3 步展示结论。
    private var hintPlacementCells: Set<Int> {
        guard let h = hint, hintStage >= 2 else { return [] }
        return Set(h.step.placements.map(\.cell))
    }

    /// 提示高亮的行 / 列 / 宫。
    private var hintUnitCells: Set<Int> {
        var result = Set<Int>()
        guard let h = hint else { return result }
        for u in h.highlightUnits where u >= 0 && u < SudokuConstants.units.count {
            result.formUnion(SudokuConstants.units[u])
        }
        for label in h.step.pattern.units {
            guard let first = label.first, let n = Int(label.dropFirst()), (1...9).contains(n) else { continue }
            switch first {
            case "R": result.formUnion(SudokuConstants.units[n - 1])
            case "C": result.formUnion(SudokuConstants.units[9 + n - 1])
            case "B": result.formUnion(SudokuConstants.units[18 + n - 1])
            default: break
            }
        }
        // 没有区域信息的技巧，第 1 步退回到关键格。
        if result.isEmpty { result.formUnion(h.step.pattern.cells) }
        return result
    }

    private var walkthrough: HintWalkthrough? {
        hint.flatMap { HintWalkthrough(hint: $0, notes: session.notes) }
    }

    public var body: some View {
        let walk = walkthrough
        // 需要保持明亮的格子：相关区域 + 已点亮的证据
        let lit = walk.map { $0.lit(model.hintLinks) }
        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let gap: CGFloat = 0
            let cellSize = (side - gap * 8) / 9
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.surface)
                VStack(spacing: 0) {
                    ForEach(0..<9, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<9, id: \.self) { c in
                                let cell = r * 9 + c
                                cellView(cell, size: cellSize, lit: lit)
                                    .frame(width: cellSize, height: cellSize)
                            }
                        }
                    }
                }
                // 网格线
                gridLines(side: side, cellSize: cellSize)
                if let walk {
                    HintWalkthroughOverlay(walk: walk, frame: walk.frame(model.hintLinks),
                                       cellSize: cellSize, side: side, animate: model.animationsActive)
                        .id(hint?.step.pattern.cells)
                        .accessibilityHidden(true)
                } else if let h = hint {
                    HintOverlay(hint: h, stage: hintStage, cellSize: cellSize, side: side,
                                animate: model.animationsActive, links: model.hintLinks)
                        .accessibilityHidden(true)
                }
                if session.isCompleted, let wave = model.celebration {
                    FinalWaveLayer(wave: wave) { model.finishBoardAnimation(id: wave.id) }
                        .id(wave.id)
                        .frame(width: side, height: side)
                        .accessibilityHidden(true)
                } else if model.animationsActive && !session.isCompleted {
                    CelebrationLayer(latest: model.celebration, values: session.board.values, cellSize: cellSize)
                        .frame(width: side, height: side)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: side, height: side)
            #if os(iOS)
            .overlay {
                LockedBoardTouchView(model: model, acceptsNewTouches: interactive && hint == nil && !voiceOverEnabled)
                    .accessibilityHidden(true)
            }
            #endif
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(strongLine, lineWidth: 1.6)
                    .allowsHitTesting(false)
            )
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func cellView(_ cell: Int, size: CGFloat, lit: Set<Int>?) -> some View {
        let value = Int(session.board.values[cell])
        let given = session.initialBoard.values[cell] != 0
        // 提示和锁号各有独立高亮，不叠加选中格或同行列宫底色。
        let focused = hint == nil && !session.isCompleted && model.lockedDigit == nil
        let peer = focused && isPeer(cell)
        let isSelected = focused && interactive && selectedCell == cell
        let isError = conflicts.contains(cell) || session.isWrong(cell)
        let style = model.settings.digitHighlight
        let sameDigit = !isError && !isSelected && value == highlightDigit
        let notesMask = session.notes[cell]
        let hintUnit = lit?.contains(cell) ?? hintUnitCells.contains(cell)
        let isPlacement = hintPlacementCells.contains(cell)
        let elims = hintElimCells[cell] ?? []
        let digitColor: Color = if isSelected {
            isError ? palette.onAccent : palette.onSelected
        } else if isError && !given {
            palette.wrong
        } else if sameDigit {
            palette.onSameDigit
        } else {
            given ? palette.given : palette.entry
        }

        ZStack {
            Rectangle()
                .fill(background(peer: peer, sameDigit: sameDigit && style == .fill, unit: hintUnit, error: isError,
                                 soft: lit != nil))
            if sameDigit && style == .disc {
                Circle().fill(palette.sameDigitFill).padding(2)
            }
            // 选中格使用独立于按钮强调色的底色，另加内框区分。
            if isSelected {
                Rectangle()
                    .fill(isError ? palette.wrong : palette.selectedFill)
            }
            if value != 0 {
                Text("\(value)")
                    .font(.system(size: size * 0.62, weight: given ? .bold : .medium, design: .rounded))
                    .foregroundStyle(digitColor)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else if notesMask != 0 || !elims.isEmpty {
                NoteGridView(mask: notesMask, size: size, highlight: highlightDigit, eliminations: elims,
                             palette: palette, selected: isSelected)
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isError ? palette.onAccent : palette.selectedBorder, lineWidth: 1.5)
                    .padding(2)
            } else if isPlacement || !elims.isEmpty {
                Rectangle().strokeBorder(palette.textPrimary, style: StrokeStyle(lineWidth: 2, dash: [4, 2])).padding(2)
            } else if sameDigit && style == .outline {
                Circle().strokeBorder(palette.sameDigitStroke, lineWidth: 1.5).padding(3)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isError {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: size * 0.28, weight: .bold))
                    .foregroundStyle(isSelected ? palette.onAccent : palette.wrong)
                    .padding(2)
            }
        }
        // 选中不做过渡，点到哪亮到哪；只有填数 / 擦除有极短的缩放
        .animation(model.animationsActive ? .easeOut(duration: 0.1) : nil, value: value)
        // 提示时压暗无关格
        .overlay {
            Rectangle().fill(palette.background)
                .opacity(hint != nil && !hintUnit && !isPlacement && elims.isEmpty ? 0.68 : 0)
                .allowsHitTesting(false)
        }
        .animation(model.animationsActive ? .easeInOut(duration: 0.35) : nil, value: hint != nil)
        .contentShape(Rectangle())
        .onTapGesture {
            guard interactive else { return }
            model.tapCell(cell)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(cell: cell, value: value, given: given, mask: notesMask,
                                                placement: isPlacement, eliminations: elims))
        .accessibilityAddTraits(interactive ? .isButton : [])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(cellState(error: isError, conflict: conflicts.contains(cell), hintUnit: hintUnit))
        .accessibilityAction { if interactive { model.tapCell(cell) } }
        .accessibilityIdentifier("cell_\(cell)")
    }

    private func cellState(error: Bool, conflict: Bool, hintUnit: Bool) -> String {
        var states: [String] = []
        if error { states.append(conflict ? "数字冲突" : "填错") }
        if hintUnit { states.append("提示区域") }
        if let locked = model.lockedDigit { states.append("已锁定数字 \(locked)") }
        if model.inputMode == .notes { states.append("笔记模式") }
        return states.joined(separator: "，")
    }

    private func background(peer: Bool, sameDigit: Bool, unit: Bool, error: Bool, soft: Bool) -> Color {
        if error { return palette.wrongFill }
        if sameDigit { return palette.sameDigitFill }
        if unit { return soft ? palette.hint.opacity(0.10) : palette.hintUnitFill }
        if peer { return palette.peerFill }
        return .clear
    }

    private func isPeer(_ cell: Int) -> Bool {
        guard let sel = selectedCell else { return false }
        if sel == cell { return false }
        return sel / 9 == cell / 9 || sel % 9 == cell % 9 || SudokuConstants.boxIndex(sel) == SudokuConstants.boxIndex(cell)
    }

    private var strongLine: Color {
        contrast == .increased ? palette.gridStrong : palette.boardGridStrong
    }

    private func gridLines(side: CGFloat, cellSize: CGFloat) -> some View {
        Canvas { context, _ in
            for i in 0...9 {
                let strong = i % 3 == 0
                let color = strong || contrast == .increased ? strongLine : palette.boardGridLine
                let pos = CGFloat(i) * cellSize
                var path = Path()
                path.move(to: CGPoint(x: pos, y: 0))
                path.addLine(to: CGPoint(x: pos, y: side))
                context.stroke(path, with: .color(color), lineWidth: strong ? 1.6 : 0.6)
                path = Path()
                path.move(to: CGPoint(x: 0, y: pos))
                path.addLine(to: CGPoint(x: side, y: pos))
                context.stroke(path, with: .color(color), lineWidth: strong ? 1.6 : 0.6)
            }
        }
        .frame(width: side, height: side)
        .allowsHitTesting(false)
    }

    private func accessibilityLabel(cell: Int, value: Int, given: Bool, mask: CellMask,
                                    placement: Bool, eliminations: [Int]) -> String {
        let r = cell / 9 + 1, c = cell % 9 + 1
        let suffix: String
        if value != 0 {
            suffix = given ? "给定数字 \(value)" : "已填数字 \(value)"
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
