//
//  HintMarks.swift
//  SudokuGame / UI
//
//  提示动画用到的小图形。
//

import SwiftUI

/// 盖在格子上的实际候选（不依赖玩家笔记）。
struct HintCandidateCell: View {
    @Environment(\.palette) private var palette
    let candidates: [Int]
    let marks: [Int: HintWalkthrough.Tone]
    let size: CGFloat
    let animate: Bool

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { c in digit(r * 3 + c + 1) }
                }
            }
        }
        .frame(width: size - 2, height: size - 2)
        .background(palette.surface)
    }

    private func digit(_ n: Int) -> some View {
        let tone = marks[n]
        return Text(candidates.contains(n) ? "\(n)" : " ")
            .font(.system(size: size * 0.23, weight: tone == nil ? .regular : .heavy, design: .rounded))
            .foregroundStyle(tone == nil ? palette.textSecondary : .white)
            .frame(width: size * 0.29, height: size * 0.29)
            .background(Circle().fill(color(tone)).scaleEffect(tone == nil ? 0.2 : 1))
            .animation(animate ? .spring(duration: 0.35, bounce: 0.4) : nil, value: tone)
    }

    private func color(_ tone: HintWalkthrough.Tone?) -> Color {
        switch tone {
        case .key: return .green
        case .alt: return .orange
        case .out: return .red
        case nil: return .clear
        }
    }
}

struct HintLinkLine: View {
    @Environment(\.palette) private var palette
    let from: CGPoint, to: CGPoint
    let inset: CGFloat
    let strong: Bool
    let animate: Bool
    @State private var drawn = false

    var body: some View {
        let dx = to.x - from.x, dy = to.y - from.y
        let k = inset / max(1, hypot(dx, dy))
        Path { p in
            p.move(to: CGPoint(x: from.x + dx * k, y: from.y + dy * k))
            p.addLine(to: CGPoint(x: to.x - dx * k, y: to.y - dy * k))
        }
        .trim(from: 0, to: drawn || !animate ? 1 : 0)
        .stroke((strong ? palette.chainStrong : palette.chainWeak).opacity(0.75),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: strong ? [] : [6, 5]))
        .onAppear { withAnimation(.easeInOut(duration: 0.6)) { drawn = true } }
    }
}

struct HintEvidenceDot: View {
    let digit: Int
    let size: CGFloat
    let delay: Double
    let animate: Bool
    @State private var shown = false

    var body: some View {
        Text("\(digit)")
            .font(.system(size: size * 0.54, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size * 0.82, height: size * 0.82)
            .background(Circle().fill(Color.green))
            .scaleEffect(shown || !animate ? 1 : 0.2)
            .opacity(shown || !animate ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.3, bounce: 0.4).delay(delay)) { shown = true } }
    }
}

/// 从证据格射向空格的扫描线，末端打叉。
struct HintBlockMark: View {
    @Environment(\.palette) private var palette
    let from: CGPoint, to: CGPoint
    let size: CGFloat
    let delay: Double
    let animate: Bool
    @State private var drawn = false

    var body: some View {
        let on = drawn || !animate
        ZStack {
            Path { p in
                p.move(to: from)
                p.addLine(to: to)
            }
            .trim(from: 0, to: on ? 1 : 0)
            .stroke(Color.green.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            Image(systemName: "xmark")
                .font(.system(size: size * 0.34, weight: .bold))
                .foregroundStyle(palette.wrong)
                .opacity(on ? 1 : 0)
                .position(to)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.45).delay(delay)) { drawn = true } }
    }
}
