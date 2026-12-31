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

    private var walkthrough: HintWalkthrough? {
        hint.flatMap { HintWalkthrough(hint: $0, notes: session.notes) }
    }

    public var body: some View {
        let walk = walkthrough
        // 需要保持明亮的格子：相关区域 + 已点亮的证据
        let lit = walk.map { $0.lit(model.hintLinks) }
        let highlights = BoardHighlights(session: session, selectedCell: selectedCell, selectedDigit: selectedDigit,
                                         lockedDigit: model.lockedDigit, style: model.settings.digitHighlight,
                                         hint: hint, stage: model.hintStage, lit: lit)
        let notesMode = model.inputMode == .notes
        let animate = model.animationsActive
        let actions = model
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
                                let state = highlights.cell(cell, in: session, conflict: conflicts.contains(cell),
                                                            interactive: interactive, notesMode: notesMode)
                                BoardCellView(state: state, size: cellSize, animate: animate, actions: actions)
                                    .equatable()
                                    .frame(width: cellSize, height: cellSize)
                            }
                        }
                    }
                }
                // 网格线
                gridLines(side: side, cellSize: cellSize)
                if let walk {
                    HintWalkthroughOverlay(walk: walk, frame: walk.frame(model.hintLinks),
                                       cellSize: cellSize, side: side, animate: animate)
                        .id(hint?.step.pattern.cells)
                        .accessibilityHidden(true)
                } else if let h = hint {
                    HintOverlay(hint: h, stage: model.hintStage, cellSize: cellSize, side: side,
                                animate: animate, links: model.hintLinks)
                        .accessibilityHidden(true)
                }
                if session.isCompleted, let wave = model.celebration {
                    FinalWaveLayer(wave: wave) { model.finishBoardAnimation(id: wave.id) }
                        .id(wave.id)
                        .frame(width: side, height: side)
                        .accessibilityHidden(true)
                } else if animate && !session.isCompleted {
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
}

/// 主题由环境独立驱动；模型仅用于转发点击，不能在格内订阅整局变化。
private struct BoardCellView: View, Equatable {
    @Environment(\.palette) private var palette
    let state: BoardCellState
    let size: CGFloat
    let animate: Bool
    let actions: AppModel

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.state == rhs.state && lhs.size == rhs.size && lhs.animate == rhs.animate && lhs.actions === rhs.actions
    }

    var body: some View {
        let digitColor: Color = if state.selected {
            state.error ? palette.onAccent : palette.onSelected
        } else if state.error && !state.given {
            palette.wrong
        } else if state.match != .off {
            palette.onSameDigit
        } else {
            state.given ? palette.given : palette.entry
        }

        ZStack {
            Rectangle()
                .fill(background)
            if state.match == .disc {
                Circle().fill(palette.sameDigitFill).padding(2)
            }
            // 选中格使用独立于按钮强调色的底色，另加内框区分。
            if state.selected {
                Rectangle()
                    .fill(state.error ? palette.wrong : palette.selectedFill)
            }
            if state.value != 0 {
                Text("\(state.value)")
                    .font(.system(size: size * 0.62, weight: state.given ? .bold : .medium, design: .rounded))
                    .foregroundStyle(digitColor)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else if state.mask != 0 || !state.eliminations.isEmpty {
                NoteGridView(mask: state.mask, size: size, highlight: state.noteMatch, eliminations: state.eliminations,
                             palette: palette, selected: state.selected)
            }
        }
        .overlay {
            if state.selected {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(state.error ? palette.onAccent : palette.selectedBorder, lineWidth: 1.5)
                    .padding(2)
            } else if state.placement != nil || !state.eliminations.isEmpty {
                Rectangle().strokeBorder(palette.textPrimary, style: StrokeStyle(lineWidth: 2, dash: [4, 2])).padding(2)
            } else if state.match == .outline {
                Circle().strokeBorder(palette.sameDigitStroke, lineWidth: 1.5).padding(3)
            }
        }
        .overlay(alignment: .topTrailing) {
            if state.error {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: size * 0.28, weight: .bold))
                    .foregroundStyle(state.selected ? palette.onAccent : palette.wrong)
                    .padding(2)
            }
        }
        // 选中不做过渡，点到哪亮到哪；只有填数 / 擦除有极短的缩放
        .animation(animate ? .easeOut(duration: 0.1) : nil, value: state.value)
        // 提示时压暗无关格
        .overlay {
            Rectangle().fill(palette.background)
                .opacity(state.showingHint && !state.hintUnit && state.placement == nil && state.eliminations.isEmpty ? 0.68 : 0)
                .allowsHitTesting(false)
        }
        .animation(animate ? .easeInOut(duration: 0.35) : nil, value: state.showingHint)
        .contentShape(Rectangle())
        .onTapGesture {
            guard state.interactive else { return }
            actions.tapCell(state.index)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.accessibilityLabel)
        .accessibilityAddTraits(state.interactive ? .isButton : [])
        .accessibilityAddTraits(state.selected ? .isSelected : [])
        .accessibilityValue(state.accessibilityValue)
        .accessibilityAction { if state.interactive { actions.tapCell(state.index) } }
        .accessibilityIdentifier("cell_\(state.index)")
    }

    private var background: Color {
        if state.error { return palette.wrongFill }
        if state.match == .fill { return palette.sameDigitFill }
        if state.hintUnit { return state.soft ? palette.hint.opacity(0.10) : palette.hintUnitFill }
        if state.peer { return palette.peerFill }
        return .clear
    }
}
