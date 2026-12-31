//
//  BoardEffects.swift
//  SudokuGame / UI
//
//  棋盘叠加层：完成动画、填错闪烁、提示分步高亮。都不拦截触摸。
//

import SwiftUI

/// 81 格共用一个动画时钟；最后一个色块褪去后才通知结算。
struct FinalWaveLayer: View {
    let wave: Celebration
    let finished: () -> Void
    @State private var elapsed = 0.0

    var body: some View {
        WaveCanvas(delays: wave.wave, elapsed: elapsed)
            .allowsHitTesting(false)
            .onAppear {
                let duration = (wave.wave.values.max() ?? 0) + WaveCanvas.pulse
                withAnimation(.linear(duration: duration), completionCriteria: .removed) {
                    elapsed = duration
                } completion: {
                    finished()
                }
            }
    }
}

private struct WaveCanvas: View, Animatable {
    static let pulse = 0.46
    @Environment(\.palette) private var palette
    let delays: [Int: Double]
    var elapsed: Double
    var animatableData: Double {
        get { elapsed }
        set { elapsed = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let side = size.width / 9
            for (cell, delay) in delays {
                let phase = (elapsed - delay) / Self.pulse
                guard phase > 0, phase < 1 else { continue }
                let intensity = sin(phase * .pi)
                let inset = 1 + (1 - intensity) * side * 0.18
                let rect = CGRect(x: CGFloat(cell % 9) * side, y: CGFloat(cell / 9) * side,
                                  width: side, height: side).insetBy(dx: inset, dy: inset)
                let tile = Path(roundedRect: rect, cornerRadius: side * 0.17)
                context.fill(tile, with: .color(palette.accent.opacity(0.40 * intensity)))
                context.stroke(tile, with: .color(palette.accent.opacity(0.65 * intensity)), lineWidth: 1)
            }
        }
    }
}

/// 色块扫过 + 数字跳动：从落子处依次铺色、放大回弹，再褪去。
private struct SweepCell: View {
    private struct Phase {
        var fill = 0.0
        var scale = 1.0
    }

    @Environment(\.palette) private var palette
    let digit: Int
    let delay: Double
    let size: CGFloat
    @State private var play = false

    var body: some View {
        let wait = max(delay, 0.001)
        let accent = palette.accent, onAccent = palette.onAccent
        Color.clear
            .frame(width: size, height: size)
            .keyframeAnimator(initialValue: Phase(), trigger: play) { base, phase in
                base.overlay {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(accent)
                            .padding(1)
                        Text("\(digit)")
                            .font(.system(size: size * 0.62, weight: .bold, design: .rounded))
                            .foregroundStyle(onAccent)
                            .scaleEffect(phase.scale)
                    }
                    .opacity(phase.fill)
                }
            } keyframes: { _ in
                KeyframeTrack(\.fill) {
                    LinearKeyframe(0, duration: wait)
                    CubicKeyframe(1, duration: 0.12)
                    CubicKeyframe(1, duration: 0.2)
                    CubicKeyframe(0, duration: 0.3)
                }
                KeyframeTrack(\.scale) {
                    LinearKeyframe(1, duration: wait)
                    SpringKeyframe(1.22, duration: 0.18)
                    SpringKeyframe(1, duration: 0.34)
                }
            }
            .onAppear { play = true }
    }
}

/// 保留进行中的动画：新完成的单元叠加播放，不打断上一组。
struct CelebrationLayer: View {
    @Environment(\.palette) private var palette
    let latest: Celebration?
    let values: [UInt8]
    let cellSize: CGFloat
    @State private var active: [Celebration] = []

    var body: some View {
        ZStack {
            Color.clear
            ForEach(active, id: \.id) { item in
                ZStack {
                    ForEach(item.wave.keys.sorted(), id: \.self) { cell in
                        SweepCell(digit: Int(values[cell]), delay: (item.wave[cell] ?? 0) * 1.3,
                                  size: cellSize)
                            .position(BoardGeometry.center(cell, cellSize))
                    }
                    if let wrong = item.wrongCell {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.wrong, lineWidth: 3)
                            .frame(width: cellSize - 3, height: cellSize - 3)
                            .phaseAnimator([1.0, 0.2]) { view, o in view.opacity(o) }
                            .position(BoardGeometry.center(wrong, cellSize))
                    }
                }
                // 每组单独计时；只有该组退场时才取消，不影响后续叠加的波纹。
                .task {
                    do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
                    active.removeAll { $0.id == item.id }
                }
            }
        }
        .allowsHitTesting(false)
        .onChange(of: latest?.id) {
            guard let item = latest else { return }
            active.append(item)
        }
    }
}

/// 提示高亮。第 1 步只亮区域（由格子底色完成），第 2 步标关键格与链，第 3 步标结论。
struct HintOverlay: View {
    @Environment(\.palette) private var palette
    let hint: HintResult
    let stage: Int
    let cellSize: CGFloat
    let side: CGFloat
    /// 关闭动画（设置或系统「减少动态效果」）时高亮保持静止。
    var animate: Bool = true
    var links: Int = .max

    var body: some View {
        ZStack {
            ForEach(hint.highlightUnits.filter { $0 >= 0 && $0 < 27 }, id: \.self) { unit in
                UnitFrame(unit: unit, cellSize: cellSize, animate: animate)
            }
            if stage >= 1 {
                if let chain = hint.step.chain, chain.count >= 2 { chainLines(chain) }
                ForEach(Array(Set(hint.step.pattern.cells)).sorted(), id: \.self) { cell in
                    pulse(cell, color: palette.hint, width: 3)
                }
            }
            if stage >= 2 {
                ForEach(Array(hint.step.eliminations.enumerated()), id: \.offset) { _, e in
                    pulse(e.cell, color: palette.wrong, width: 2.5)
                }
                ForEach(Array(hint.step.placements.enumerated()), id: \.offset) { _, p in
                    Text("\(p.digit)")
                        .font(.system(size: cellSize * 0.66, weight: .black, design: .rounded))
                        .foregroundStyle(palette.onAccent)
                        .frame(width: cellSize - 2, height: cellSize - 2)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.accent))
                        .phaseAnimator(animate ? [1.0, 1.14] : [1.0]) { view, scale in
                            view.scaleEffect(scale)
                        } animation: { _ in .easeInOut(duration: 0.6) }
                        .position(BoardGeometry.center(p.cell, cellSize))
                }
            }
        }
        .frame(width: side, height: side)
        .allowsHitTesting(false)
    }

    private func pulse(_ cell: Int, color: Color, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(color, lineWidth: width)
            .frame(width: cellSize - 4, height: cellSize - 4)
            .phaseAnimator(animate ? [1.0, 0.35] : [1.0]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.7) }
            .position(BoardGeometry.center(cell, cellSize))
    }

    private func chainLines(_ chain: [ChainNode]) -> some View {
        let pairs = Array(zip(chain, chain.dropFirst()))
        return ForEach(0..<min(max(links, 0), pairs.count), id: \.self) { i in
            let (a, b) = pairs[i]
            if a.cell != b.cell {
                LinkLine(from: BoardGeometry.center(a.cell, cellSize), to: BoardGeometry.center(b.cell, cellSize),
                         inset: cellSize * 0.34, strong: a.linkToNext == .strong, animate: animate)
            }
        }
    }
}

private struct LinkLine: View {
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
                style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: strong ? [] : [6, 5]))
        .onAppear { withAnimation(.easeInOut(duration: 0.8)) { drawn = true } }
    }
}

/// 行 / 列 / 宫的描边框，沿边画出来引导视线。
private struct UnitFrame: View {
    @Environment(\.palette) private var palette
    let unit: Int
    let cellSize: CGFloat
    let animate: Bool
    var fades = false
    @State private var drawn = false
    @State private var faded = false

    var body: some View {
        let cells = SudokuConstants.units[unit]
        let a = BoardGeometry.center(cells[0], cellSize), b = BoardGeometry.center(cells[8], cellSize)
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .trim(from: 0, to: drawn || !animate ? 1 : 0)
            .stroke(fades ? palette.accent : palette.hint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: b.x - a.x + cellSize - 2, height: b.y - a.y + cellSize - 2)
            .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            .opacity(faded ? 0 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: fades ? 1.0 : 0.6)) { drawn = true }
                if fades { withAnimation(.easeOut(duration: 0.5).delay(1.4)) { faded = true } }
            }
    }
}

enum BoardGeometry {
    static func center(_ cell: Int, _ size: CGFloat) -> CGPoint {
        CGPoint(x: (CGFloat(cell % 9) + 0.5) * size, y: (CGFloat(cell / 9) + 0.5) * size)
    }
}
