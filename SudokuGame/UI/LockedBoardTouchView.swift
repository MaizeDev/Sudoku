import CoreGraphics

/// 棋盘坐标使用半开区间 [0, side)，边界线归右侧或下方的格子。
enum BoardStrokePath {
    static func cell(at point: CGPoint, side: CGFloat) -> Int? {
        guard side > 0, point.x >= 0, point.x < side, point.y >= 0, point.y < side else { return nil }
        let column = min(8, Int(point.x * 9 / side))
        let row = min(8, Int(point.y * 9 / side))
        return row * 9 + column
    }

    static func cells(from start: CGPoint, to end: CGPoint, side: CGFloat) -> [Int] {
        guard side > 0 else { return [] }
        let dx = end.x - start.x, dy = end.y - start.y
        var times: [CGFloat] = [0, 1]
        for i in 0...9 {
            let edge = CGFloat(i) * side / 9
            if dx != 0 {
                let t = (edge - start.x) / dx
                if t > 0 && t < 1 { times.append(t) }
            }
            if dy != 0 {
                let t = (edge - start.y) / dy
                if t > 0 && t < 1 { times.append(t) }
            }
        }
        times.sort()

        var result: [Int] = []
        func append(_ point: CGPoint) {
            if let cell = cell(at: point, side: side), result.last != cell { result.append(cell) }
        }
        append(start)
        // 两条交线之间始终在同一格，取中点；只擦过角点不算扫入相邻格。
        for (lower, upper) in zip(times, times.dropFirst()) where upper - lower > 1e-10 {
            let t = (lower + upper) / 2
            append(CGPoint(x: start.x + dx * t, y: start.y + dy * t))
        }
        append(end)
        return result
    }
}

/// 未达到拖动阈值时只记首次经过的格子，不随按住时间累积触点。
struct BoardStrokeTrace {
    let origin: CGPoint
    private var previous: CGPoint
    private(set) var pending: [Int] = []
    private(set) var dragging = false

    init(origin: CGPoint, side: CGFloat) {
        self.origin = origin
        previous = origin
        if let first = BoardStrokePath.cell(at: origin, side: side) { pending.append(first) }
    }

    mutating func advance(through points: [CGPoint], side: CGFloat) -> [Int] {
        var cells: [Int] = []
        for point in points where point != previous {
            let start = BoardStrokePath.cell(at: previous, side: side)
            // 同格内的线段无需计算交点。两端都在界外时仍可能横穿棋盘。
            if start == nil || start != BoardStrokePath.cell(at: point, side: side) {
                for cell in BoardStrokePath.cells(from: previous, to: point, side: side) where cell != start {
                    if dragging { cells.append(cell) }
                    else if !pending.contains(cell) { pending.append(cell) }
                }
            }
            previous = point
            if !dragging && hypot(point.x - origin.x, point.y - origin.y) >= 8 {
                dragging = true
                cells = pending
                pending = []
            }
        }
        return cells
    }
}

#if os(iOS)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 未锁号时让触摸穿透，保留 SwiftUI 格子的点按和外层滚动。VoiceOver 始终使用格子的独立操作。
struct LockedBoardTouchView: UIViewRepresentable {
    let model: AppModel
    let acceptsNewTouches: Bool

    func makeUIView(context: Context) -> Surface {
        Surface(model: model)
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.acceptsNewTouches = acceptsNewTouches
        if !acceptsNewTouches { view.cancelStroke() }
    }

    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        view.cancelStroke()
    }

    final class Surface: UIView {
        private struct Stroke {
            let id: UUID
            var trace: BoardStrokeTrace
        }

        private let model: AppModel
        private var stroke: Stroke?
        var acceptsNewTouches = false

        init(model: AppModel) {
            self.model = model
            super.init(frame: .zero)
            accessibilityElementsHidden = true
            addGestureRecognizer(BoardTouchRecognizer(target: self, action: #selector(handleTouch)))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            acceptsNewTouches && model.canStartLockedStroke && super.point(inside: point, with: event)
        }

        func cancelStroke() {
            if let stroke { model.endLockedStroke(stroke.id) }
            stroke = nil
        }

        @objc private func handleTouch(_ recognizer: BoardTouchRecognizer) {
            let points = recognizer.takePoints()
            switch recognizer.state {
            case .began:
                guard let start = points.first, let id = model.beginLockedStroke() else { return }
                stroke = Stroke(id: id, trace: BoardStrokeTrace(origin: start, side: bounds.width))
            case .changed, .ended:
                guard var current = stroke else { return }
                let cells = current.trace.advance(through: points, side: bounds.width)
                stroke = current
                if !cells.isEmpty { model.continueLockedStroke(current.id, through: cells) }
                if recognizer.state == .ended {
                    // 即使中途已经自动解锁或因首错停笔，拖动抬手也不走点按路径。
                    let originCell = BoardStrokePath.cell(at: current.trace.origin, side: bounds.width)
                    let endCell = points.last.flatMap { BoardStrokePath.cell(at: $0, side: bounds.width) }
                    model.endLockedStroke(current.id, tapping: !current.trace.dragging && originCell == endCell ? originCell : nil)
                    stroke = nil
                }
            case .cancelled, .failed:
                cancelStroke()
            default:
                break
            }
        }
    }
}

/// 只会收到锁号时命中棋盘的触摸。先占住本次触摸，跨过移动阈值才认为是笔划。
private final class BoardTouchRecognizer: UIGestureRecognizer {
    private var finger: UITouch?
    private var points: [CGPoint] = []

    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
        // 如果这次触摸从锁号棋盘起步，外层 ScrollView 不抢同一笔；从其他区域仍可滚动。
        if let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer,
           view?.isDescendant(of: scroll) == true { return true }
        return super.shouldBeRequiredToFail(by: other)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, let touch = touches.first else { return }
        finger = touch
        points = [touch.location(in: view)]
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        appendSamples(for: finger, event: event)
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        appendSamples(for: finger, event: event)
        state = .ended
    }

    private func appendSamples(for touch: UITouch, event: UIEvent) {
        points += event.coalescedTouches(for: touch)?.map { $0.location(in: view) } ?? []
        let point = touch.location(in: view)
        if points.last != point { points.append(point) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if let finger, touches.contains(finger) { state = .cancelled }
    }

    override func reset() {
        super.reset()
        finger = nil
        points.removeAll(keepingCapacity: true)
    }

    func takePoints() -> [CGPoint] {
        defer { points.removeAll(keepingCapacity: true) }
        return points
    }
}
#endif
