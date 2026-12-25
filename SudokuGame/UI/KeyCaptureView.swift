//
//  KeyCaptureView.swift
//  SudokuGame / UI
//
//  跨平台键盘事件桥：macOS 通过 AppKit 本地事件监听；iOS/iPadOS 通过 UIKeyCommand。
//

import SwiftUI
#if os(macOS)
import AppKit

public struct KeyEvent {
    public var key: String
    public var isCommand: Bool
    public var isShift: Bool
    public var isOption: Bool
    public var isControl: Bool
}

/// macOS 键盘监听（本地事件，不干扰其它应用）。
public struct KeyCaptureView: NSViewRepresentable {
    let handler: (KeyEvent) -> Void

    public init(handler: @escaping (KeyEvent) -> Void) {
        self.handler = handler
    }

    public func makeCoordinator() -> Coordinator { Coordinator(handler: handler) }
    public func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.attach()
        return view
    }
    public func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.handler = handler
    }
    public static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    public final class Coordinator {
        var handler: (KeyEvent) -> Void
        private var monitor: Any?
        init(handler: @escaping (KeyEvent) -> Void) { self.handler = handler }

        func attach() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                guard let self else { return event }
                // 弹窗打开或焦点在文本控件时不拦截。
                if let window = event.window {
                    if window.sheetParent != nil || window.attachedSheet != nil { return event }
                    if window.firstResponder is NSTextView || window.firstResponder is NSTextField { return event }
                }
                guard let key = Self.keyName(event) else { return event }
                let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                // 只吞掉游戏用到的按键；⌘Q / ⌘W / Esc 等交给系统。
                let handled: Bool
                if modifiers.contains(.command) {
                    handled = key == "z"
                } else if modifiers.contains(.control) || modifiers.contains(.option) {
                    handled = false
                } else {
                    handled = Self.gameKeys.contains(key)
                }
                guard handled else { return event }
                self.handler(KeyEvent(key: key, isCommand: modifiers.contains(.command),
                                      isShift: modifiers.contains(.shift),
                                      isOption: modifiers.contains(.option),
                                      isControl: modifiers.contains(.control)))
                return nil
            }
        }

        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        static let gameKeys: Set<String> = ["up", "down", "left", "right", "space", "delete", "w", "a", "s", "d", "n",
                                            "1", "2", "3", "4", "5", "6", "7", "8", "9"]

        static func keyName(_ event: NSEvent) -> String? {
            switch event.keyCode {
            case 123: return "left"
            case 124: return "right"
            case 125: return "down"
            case 126: return "up"
            case 49: return "space"
            case 36, 76: return "return"
            case 51: return "delete"
            case 53: return "escape"
            case 48: return "tab"
            default:
                // 去掉 Shift 影响，否则 ⇧1 读到的是 "!"。
                guard let chars = event.characters(byApplyingModifiers: [])?.lowercased(), !chars.isEmpty else { return nil }
                return String(chars.prefix(1))
            }
        }
    }
}
#else
import UIKit

public struct KeyEvent {
    public var key: String
    public var isCommand: Bool
    public var isShift: Bool
    public var isOption: Bool
    public var isControl: Bool
}

/// iOS/iPadOS 键盘：使用隐藏的 UIKeyInput 容器接收硬件键盘事件（外接键盘）。
public struct KeyCaptureView: UIViewRepresentable {
    let handler: (KeyEvent) -> Void

    public init(handler: @escaping (KeyEvent) -> Void) {
        self.handler = handler
    }

    public func makeUIView(context: Context) -> KeyView {
        let v = KeyView()
        v.handler = handler
        v.backgroundColor = .clear
        return v
    }
    public func updateUIView(_ uiView: KeyView, context: Context) {
        uiView.handler = handler
    }

    public final class KeyView: UIView {
        var handler: ((KeyEvent) -> Void)?

        public override var canBecomeFirstResponder: Bool { true }

        public override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            // 不成为第一响应者就收不到外接键盘事件。
            DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
        }
        public override var keyCommands: [UIKeyCommand]? {
            var commands: [UIKeyCommand] = []
            let digits = (0...9).map(String.init) + ["w", "a", "s", "d", "n"]
            for key in digits {
                commands.append(UIKeyCommand(input: key, modifierFlags: [], action: #selector(handleKey(_:))))
                commands.append(UIKeyCommand(input: key, modifierFlags: .shift, action: #selector(handleKey(_:))))
            }
            for key in ["z"] {
                commands.append(UIKeyCommand(input: key, modifierFlags: .command, action: #selector(handleKey(_:))))
                commands.append(UIKeyCommand(input: key, modifierFlags: [.command, .shift], action: #selector(handleKey(_:))))
            }
            commands.append(UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(handleKey(_:))))
            commands.append(UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(handleKey(_:))))
            commands.append(UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(handleKey(_:))))
            commands.append(UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(handleKey(_:))))
            commands.append(UIKeyCommand(input: UIKeyCommand.inputDelete, modifierFlags: [], action: #selector(handleKey(_:))))
            commands.append(UIKeyCommand(input: " ", modifierFlags: [], action: #selector(handleKey(_:))))
            return commands
        }

        @objc private func handleKey(_ command: UIKeyCommand) {
            let input = command.input ?? ""
            let key: String
            switch input {
            case UIKeyCommand.inputUpArrow: key = "up"
            case UIKeyCommand.inputDownArrow: key = "down"
            case UIKeyCommand.inputLeftArrow: key = "left"
            case UIKeyCommand.inputRightArrow: key = "right"
            case " ": key = "space"
            case UIKeyCommand.inputDelete: key = "delete"
            default: key = input.lowercased()
            }
            handler?(KeyEvent(key: key, isCommand: command.modifierFlags.contains(.command),
                              isShift: command.modifierFlags.contains(.shift),
                              isOption: command.modifierFlags.contains(.alternate),
                              isControl: command.modifierFlags.contains(.control)))
        }
    }
}
#endif
