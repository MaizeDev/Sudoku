//
//  HintMarks.swift
//  SudokuGame / UI
//
//  提示动画用到的小图形。
//

import SwiftUI

/// 显示与推理完全一致的候选。连线在数字下方，避免把穿过的候选误认成链节点。
struct HintCandidateCell: View {
    @Environment(\.palette) private var palette
    let mask: CellMask
    let marks: [Int: HintWalkthrough.Tone]
    let size: CGFloat
    let animate: Bool

    var body: some View {
        let side = size - 2
        let step = size * 0.29
        ZStack {
            ForEach(1..<10, id: \.self) { n in
                let present = mask & SudokuConstants.bit(n) != 0
                let tone = marks[n]
                if present || tone == .endpoint {
                    Text(present ? "\(n)" : " ")
                        .font(.system(size: size * 0.23, weight: tone == nil ? .regular : .heavy, design: .rounded))
                        .foregroundStyle(tone == nil ? palette.textSecondary : tone == .endpoint ? Color.purple : .white)
                        .frame(width: step, height: step)
                        .background(Circle().fill(present ? color(tone) : .clear))
                        .overlay { if tone == .endpoint { Circle().strokeBorder(.purple, lineWidth: 1.4) } }
                        .animation(animate ? .spring(duration: 0.35, bounce: 0.4) : nil, value: tone)
                        .position(NoteLayout.center(n, side: side, step: step, rightToLeft: false))
                }
            }
        }
        .frame(width: side, height: side)
    }

    private func color(_ tone: HintWalkthrough.Tone?) -> Color {
        switch tone {
        case .key: return Color(red: 0.06, green: 0.48, blue: 0.28)
        case .alt: return Color(red: 0.75, green: 0.34, blue: 0.04)
        case .out: return Color(red: 0.82, green: 0.12, blue: 0.18)
        case .endpoint, nil: return palette.surface
        }
    }
}

struct HintLinkLine: View {
    @Environment(\.palette) private var palette
    let from: CGPoint, to: CGPoint
    let inset: CGFloat
    let strong: Bool
    let subdued: Bool
    let animate: Bool
    @State private var drawn = false

    var body: some View {
        let dx = to.x - from.x, dy = to.y - from.y
        let k = inset / max(1, hypot(dx, dy))
        let path = Path { p in
            p.move(to: CGPoint(x: from.x + dx * k, y: from.y + dy * k))
            p.addLine(to: CGPoint(x: to.x - dx * k, y: to.y - dy * k))
        }
        .trim(from: 0, to: drawn || !animate ? 1 : 0)
        ZStack {
            // 浅色隔离带让交叉线互不粘连；已讲过的链段退到背景。
            path.stroke(palette.surface, lineWidth: subdued ? 3 : 4.5)
            path.stroke(strong ? palette.chainStrong : palette.chainWeak,
                        style: StrokeStyle(lineWidth: subdued ? 1.4 : 2.2, lineCap: .round,
                                           dash: strong ? [] : [4, 4]))
                .opacity(subdued ? 0.42 : 0.95)
        }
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
