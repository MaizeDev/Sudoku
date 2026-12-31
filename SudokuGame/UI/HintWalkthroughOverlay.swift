//
//  HintWalkthroughOverlay.swift
//  SudokuGame / UI
//
//  棋盘上的提示动画层。
//

import SwiftUI

struct HintWalkthroughOverlay: View {
    @Environment(\.palette) private var palette
    let walk: HintWalkthrough
    let frame: HintWalkthrough.Frame
    let cellSize: CGFloat
    let side: CGFloat
    let animate: Bool

    var body: some View {
        let markedCells = frame.marks.keys.sorted()
        ZStack {
            ForEach(markedCells, id: \.self) { cell in
                Rectangle().fill(palette.surface)
                    .frame(width: cellSize - 2, height: cellSize - 2)
                    .position(BoardGeometry.center(cell, cellSize))
            }
            ForEach(frame.links, id: \.self) { link in
                HintLinkLine(from: point(link.from, link.fromDigit), to: point(link.to, link.toDigit),
                             inset: cellSize * 0.14, strong: link.strong,
                             subdued: frame.currentLink != nil && frame.currentLink != link, animate: animate)
            }
            ForEach(markedCells, id: \.self) { cell in
                HintCandidateCell(mask: walk.candidateMask(cell), marks: frame.marks[cell] ?? [:],
                                  size: cellSize, animate: animate)
                    .position(BoardGeometry.center(cell, cellSize))
            }
            ForEach(Array(frame.blocks.enumerated()), id: \.element.target) { i, block in
                HintBlockMark(from: BoardGeometry.center(block.source, cellSize),
                              to: BoardGeometry.center(block.target, cellSize),
                              size: cellSize, delay: delay(i, total: frame.blocks.count), animate: animate)
            }
            ForEach(Array(frame.evidence.enumerated()), id: \.element) { i, cell in
                HintEvidenceDot(digit: Int(walk.grid.values[cell]), size: cellSize,
                                delay: walk.isNakedSingle ? delay(i, total: frame.evidence.count) : 0,
                                animate: animate)
                    .position(BoardGeometry.center(cell, cellSize))
            }
            if let t = walk.target, let d = walk.digit {
                target(d, marked: frame.marks[t] != nil).position(BoardGeometry.center(t, cellSize))
            }
        }
        .frame(width: side, height: side)
        .allowsHitTesting(false)
    }

    /// 只给本帧新增的项错开出现时间。
    private func delay(_ i: Int, total: Int) -> Double {
        Double(max(0, i - (total - frame.newCount))) * 0.18
    }

    /// 某个候选数在棋盘上的位置。
    private func point(_ cell: Int, _ digit: Int) -> CGPoint {
        let c = BoardGeometry.center(cell, cellSize)
        return CGPoint(x: c.x + CGFloat((digit - 1) % 3 - 1) * cellSize * 0.29,
                       y: c.y + CGFloat((digit - 1) / 3 - 1) * cellSize * 0.29)
    }

    private func target(_ d: Int, marked: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return ZStack {
            if frame.reveals {
                shape.fill(palette.accent)
                Text("\(d)")
                    .font(.system(size: cellSize * 0.66, weight: .black, design: .rounded))
                    .foregroundStyle(palette.onAccent)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            } else {
                shape.stroke(palette.accent, lineWidth: 3)
            }
        }
        .frame(width: cellSize - 3, height: cellSize - 3)
    }
}
