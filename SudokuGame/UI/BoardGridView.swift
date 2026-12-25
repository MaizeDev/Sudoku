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
    let session: GameSession
    let selectedCell: Int?
    let selectedDigit: Int?
    let hint: HintResult?
    let conflicts: Set<Int>
    let errorCheck: ErrorCheckMode
    var interactive: Bool = true

    public init(session: GameSession, selectedCell: Int?, selectedDigit: Int?, hint: HintResult?,
                conflicts: Set<Int>, errorCheck: ErrorCheckMode, interactive: Bool = true) {
        self.session = session
        self.selectedCell = selectedCell
        self.selectedDigit = selectedDigit
        self.hint = hint
        self.conflicts = conflicts
        self.errorCheck = errorCheck
        self.interactive = interactive
    }

    private var selectedValue: Int? {
        guard let c = selectedCell else { return nil }
        let v = Int(session.board.values[c])
        return v == 0 ? nil : v
    }

    /// 高亮数字优先级：锁定数字 > 选中格里的数字 > 键盘上点选的数字。
    private var highlightDigit: Int? {
        model.lockedDigit ?? selectedValue ?? selectedDigit
    }

    private var isBoardFull: Bool { !session.board.values.contains(0) }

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

    public var body: some View {
        GeometryReader { geo in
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
                                cellView(cell, size: cellSize)
                                    .frame(width: cellSize, height: cellSize)
                            }
                        }
                    }
                }
                // 网格线
                gridLines(side: side, cellSize: cellSize)
                if let h = hint {
                    HintOverlay(hint: h, stage: hintStage, cellSize: cellSize, side: side,
                                animate: model.animationsActive, links: model.hintLinks)
                }
                if model.animationsActive {
                    CelebrationLayer(latest: model.celebration, values: session.board.values, cellSize: cellSize)
                        .frame(width: side, height: side)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.gridStrong, lineWidth: 1.6)
            )
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func cellView(_ cell: Int, size: CGFloat) -> some View {
        let value = Int(session.board.values[cell])
        let given = session.initialBoard.values[cell] != 0
        // 看提示时关掉选中相关高亮，避免和提示颜色混在一起。
        let focused = hint == nil
        let peer = focused && isPeer(cell)
        let sameDigit = focused && highlightDigit != nil && value == highlightDigit
        // 锁定数字时，别的数字格不再显示实心选区
        let isSelected = focused && interactive && selectedCell == cell
            && (model.lockedDigit == nil || value == 0 || value == model.lockedDigit)
        // 实时模式：冲突与错值立即标红；仅完成时检查：盘面填满后才标出错值。
        let wrongValue = value != 0 && !given && session.isWrong(cell)
        let isError = (errorCheck == .realtime && (conflicts.contains(cell) || wrongValue))
            || (errorCheck == .onComplete && isBoardFull && wrongValue)
        let notesMask = session.notes[cell]
        let hintUnit = hintUnitCells.contains(cell)
        let isPlacement = hintPlacementCells.contains(cell)
        let elims = hintElimCells[cell] ?? []
        let digitColor: Color = isSelected ? (isError ? .white : palette.onAccent)
            : (isError && !given ? palette.wrong : (given || sameDigit ? palette.given : palette.user))

        ZStack {
            Rectangle()
                .fill(background(peer: peer, sameDigit: sameDigit, unit: hintUnit, error: isError))
            // 选中格：实心色块抬起，不画边框。
            if isSelected {
                Rectangle()
                    .fill(isError ? palette.wrong : palette.accent)
                    .transition(.opacity)
            }
            if value != 0 {
                Text("\(value)")
                    .font(.system(size: size * (isSelected ? 0.68 : 0.62), weight: given ? .bold : .medium, design: .rounded))
                    .foregroundStyle(digitColor)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            } else if notesMask != 0 || !elims.isEmpty {
                NoteGridView(mask: notesMask, size: size, highlight: highlightDigit, eliminations: elims,
                             palette: palette, inverted: isSelected)
            }
        }
        .animation(model.animationsActive ? .spring(duration: 0.22, bounce: 0.35) : nil, value: isSelected)
        // 填数 / 擦除时数字弹入弹出
        .animation(model.animationsActive ? .spring(duration: 0.26, bounce: 0.4) : nil, value: value)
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
            model.selectCell(cell)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(cell: cell, value: value, given: given, mask: notesMask,
                                                placement: isPlacement, eliminations: elims))
        .accessibilityIdentifier("cell_\(cell)")
    }

    private func background(peer: Bool, sameDigit: Bool, unit: Bool, error: Bool) -> Color {
        if error { return palette.wrongFill }
        if sameDigit { return palette.sameDigitFill }
        if unit { return palette.hint.opacity(0.30) }
        if peer { return palette.peerFill }
        return .clear
    }

    private func isPeer(_ cell: Int) -> Bool {
        guard let sel = selectedCell else { return false }
        if sel == cell { return false }
        return sel / 9 == cell / 9 || sel % 9 == cell % 9 || SudokuConstants.boxIndex(sel) == SudokuConstants.boxIndex(cell)
    }

    private func gridLines(side: CGFloat, cellSize: CGFloat) -> some View {
        Canvas { context, _ in
            for i in 0...9 {
                let strong = i % 3 == 0
                let pos = CGFloat(i) * cellSize
                var path = Path()
                path.move(to: CGPoint(x: pos, y: 0))
                path.addLine(to: CGPoint(x: pos, y: side))
                context.stroke(path, with: .color(strong ? palette.gridStrong : palette.gridLine),
                               lineWidth: strong ? 1.6 : 0.6)
                path = Path()
                path.move(to: CGPoint(x: 0, y: pos))
                path.addLine(to: CGPoint(x: side, y: pos))
                context.stroke(path, with: .color(strong ? palette.gridStrong : palette.gridLine),
                               lineWidth: strong ? 1.6 : 0.6)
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
