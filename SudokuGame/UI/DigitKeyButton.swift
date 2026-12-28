//
//  DigitKeyButton.swift
//  SudokuGame / UI
//
//  数字键与平台按压事件桥。
//

import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - 数字键（单点 / 长按）

/// 数字键按钮的按压状态机。
///
/// 为什么不用 SwiftUI `onLongPressGesture` / `simultaneousGesture`：
/// 这些手势和 `Button` 的 tap 在同一事件流里会互相抢优先级，长按抬手后仍可能触发 tap，
/// 导致「长按锁定」的同时又执行一次 `selectDigit`（先写数或立刻解锁）。
///
/// 这里直接读取平台原生的按下 / 抬起 / 取消事件，只产生两种互斥结果：
/// - 从按下到抬起不足 `longPressDelay`（且未滑出按钮）→ `onTap`（只触发一次）；
/// - 按住达到 `longPressDelay` → 立即 `onLongPress`，并标记本次按压为长按，
///   之后抬手、系统取消拖拽都不会再触发 `onTap`。
///
/// 长按计时由 `Task.sleep` 完成，不使用任何已弃用 API，也不依赖 SwiftUI 手势仲裁。
struct DigitKeyButton: View {
    enum Phase: Equatable { case idle, pressing, longPressed }

    let title: String
    let isSelected: Bool
    let isLocked: Bool
    let compact: Bool
    let palette: Palette
    let onTap: () -> Void
    let onLongPress: () -> Void

    /// 长按判定阈值。
    static var longPressDelay: TimeInterval { 0.35 }

    @EnvironmentObject private var model: AppModel
    @State private var phase: Phase = .idle
    @State private var pressTask: Task<Void, Never>? = nil

    var body: some View {
        let animate = model.animationsActive
        let previewing = phase == .longPressed && isLocked
        Visual
            .opacity(phase == .pressing ? 0.82 : 1)
            .scaleEffect(animate && phase == .pressing ? 0.95 : 1)
            .animation(animate ? .easeOut(duration: 0.1) : nil, value: phase == .pressing)
            .contentShape(RoundedRectangle(cornerRadius: compact ? 14 : 16, style: .continuous))
            // overlay（而非 background）：事件桥位于最上层，直接收到真实触摸，不依赖 SwiftUI 命中穿透。
            .overlay(
                PressEventBridge(onPressDown: pressDown, onPressUp: pressUp, onPressCancel: pressCancel)
            )
            // 预览不参与键盘布局和触摸判定，抬手后即使仍锁定也收起。
            .overlay(alignment: .top) {
                if previewing {
                    keyPreview
                        .transition(.scale(scale: 0.55, anchor: .bottom).combined(with: .opacity))
                        .offset(y: -78)
                }
            }
            .animation(animate ? (previewing ? .spring(duration: 0.18, bounce: 0.12)
                                             : .easeOut(duration: 0.11)) : nil, value: previewing)
            .zIndex(previewing ? 1 : 0)
            // 辅助功能元素：VoiceOver 激活 / XCUI `tap()` 都等价于一次单点。
            // 真实触摸由下面的 UIKit/AppKit 事件桥读取；长按是视觉用户的加速手势。
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isLocked ? "已锁定" : (isSelected ? "已选中" : ""))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAction { onTap() }
            .accessibilityAction(named: Text(isLocked ? "解除锁定" : "锁定数字")) {
                if isLocked { onTap() } else { onLongPress() }
            }
            .onDisappear { pressCancel() }
    }

    private var keyPreview: some View {
        // 两端略向内收，避免圆角贴到屏幕边缘。
        let inset: CGFloat = compact ? 10 : 0
        return Text(title)
            .font(.system(size: 46, weight: .semibold, design: .rounded))
            .foregroundStyle(palette.accent)
            .frame(width: 64, height: 72)
            .glassSurface(radius: 20)
            .offset(x: title == "1" ? inset : (title == "9" ? -inset : 0))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func pressDown() {
        cancelPending()
        phase = .pressing
        let delay = Self.longPressDelay
        pressTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            guard phase == .pressing else { return }
            phase = .longPressed
            onLongPress()
        }
    }

    private func pressUp() {
        pressTask?.cancel()
        pressTask = nil
        let current = phase
        phase = .idle
        if current == .pressing {
            onTap()
        }
        // current == .longPressed：长按已生效，抬手不再触发单点；.idle：已取消，忽略。
    }

    private func pressCancel() {
        cancelPending()
        phase = .idle
    }

    private func cancelPending() {
        pressTask?.cancel()
        pressTask = nil
    }

    @ViewBuilder
    private var Visual: some View {
        // 锁定：玻璃底不变，数字变主题色，下方一个圆点。普通选中：整键着色。
        let filled = isSelected && !isLocked
        Text(title)
            .font(.system(size: compact ? 28 : 30, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 60 : 58)
            .foregroundStyle(filled ? palette.onAccent : (isLocked ? palette.accent : palette.textPrimary))
            .overlay(alignment: .bottom) {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 7, height: 7)
                    .padding(.bottom, 6)
                    .scaleEffect(isLocked ? 1 : 0.01)
                    .opacity(isLocked ? 1 : 0)
                    .animation(model.animationsActive ? .spring(duration: 0.18, bounce: 0.12) : nil, value: isLocked)
                    .accessibilityHidden(true)
            }
            .glassSurface(radius: compact ? 14 : 16, tint: filled ? palette.accent : nil)
    }
}

#if os(iOS)
/// UIKit 触摸桥：直接收到 touchesBegan / touchesEnded / touchesCancelled，
/// 对 XCUI `press(forDuration:)` 与真实触摸同样可靠；不参与 SwiftUI 手势仲裁。
struct PressEventBridge: UIViewRepresentable {
    let onPressDown: () -> Void
    let onPressUp: () -> Void
    let onPressCancel: () -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.isUserInteractionEnabled = true
        view.handlers = handlers
        return view
    }

    func updateUIView(_ uiView: TouchView, context: Context) {
        uiView.handlers = handlers
    }

    private var handlers: TouchView.Handlers {
        TouchView.Handlers(onPressDown: onPressDown, onPressUp: onPressUp, onPressCancel: onPressCancel)
    }

    final class TouchView: UIView {
        struct Handlers {
            var onPressDown: () -> Void
            var onPressUp: () -> Void
            var onPressCancel: () -> Void
        }
        var handlers: Handlers?

        /// 让背后的 SwiftUI 容器（含辅助功能元素）仍可接收未被子视图处理的触摸。
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            guard isUserInteractionEnabled, !isHidden, alpha > 0.01, self.point(inside: point, with: event) else { return nil }
            return super.hitTest(point, with: event)
        }

        /// 多个触点时只跟踪第一个。
        private var tracking: UITouch?
        private var startPoint: CGPoint = .zero
        private var movedOut = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesBegan(touches, with: event)
            guard tracking == nil, let touch = touches.first else { return }
            tracking = touch
            startPoint = touch.location(in: self)
            movedOut = false
            handlers?.onPressDown()
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesMoved(touches, with: event)
            guard let touch = touches.first, touch === tracking else { return }
            let point = touch.location(in: self)
            let moved = hypot(point.x - startPoint.x, point.y - startPoint.y)
            // 手指明显滑出按钮：取消本次按压（长按若已触发，不会再补发单点）。
            if moved > 24 && !bounds.insetBy(dx: -6, dy: -6).contains(point) && !movedOut {
                movedOut = true
                handlers?.onPressCancel()
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesEnded(touches, with: event)
            guard let touch = touches.first, touch === tracking else { return }
            tracking = nil
            if movedOut {
                handlers?.onPressCancel()
            } else {
                handlers?.onPressUp()
            }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesCancelled(touches, with: event)
            guard tracking != nil else { return }
            tracking = nil
            handlers?.onPressCancel()
        }
    }
}
#else
/// macOS 指针事件桥：mouseDown 后由状态机计时，不依赖 mouseUp 才能锁定；mouseUp 只在未长按时触发单点。
struct PressEventBridge: NSViewRepresentable {
    let onPressDown: () -> Void
    let onPressUp: () -> Void
    let onPressCancel: () -> Void

    func makeNSView(context: Context) -> PointerView {
        let view = PointerView()
        view.handlers = handlers
        return view
    }

    func updateNSView(_ nsView: PointerView, context: Context) {
        nsView.handlers = handlers
    }

    private var handlers: PointerView.Handlers {
        PointerView.Handlers(onPressDown: onPressDown, onPressUp: onPressUp, onPressCancel: onPressCancel)
    }

    final class PointerView: NSView {
        struct Handlers {
            var onPressDown: () -> Void
            var onPressUp: () -> Void
            var onPressCancel: () -> Void
        }
        var handlers: Handlers?
        private var pressing = false
        private var draggedOut = false

        override var acceptsFirstResponder: Bool { false }

        override func mouseDown(with event: NSEvent) {
            guard !pressing else { return }
            pressing = true
            draggedOut = false
            handlers?.onPressDown()
        }

        override func mouseDragged(with event: NSEvent) {
            guard pressing else { return }
            let point = convert(event.locationInWindow, from: nil)
            if !bounds.insetBy(dx: -6, dy: -6).contains(point), !draggedOut {
                draggedOut = true
                handlers?.onPressCancel()
            }
        }

        override func mouseUp(with event: NSEvent) {
            guard pressing else { return }
            pressing = false
            if draggedOut {
                handlers?.onPressCancel()
            } else {
                handlers?.onPressUp()
            }
        }
    }
}
#endif
