//
//  ContentView.swift
//  SudokuGame
//
//  根视图：路由切换、全局提示条、横竖屏/多窗口适配。
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var didSetup = false

    var body: some View {
        ThemeContainer {
            ZStack(alignment: .bottom) {
                routedView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(model.pendingDaily != nil || model.showAbandonConfirm)
                if let toast = model.toastMessage {
                    ToastView(text: toast)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.bottom, 96)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.toastMessage)
            .overlay { ReplaceGameCard() }
            .alert("本机数据恢复提醒", isPresented: Binding(
                get: { model.recoveryNotice != nil },
                set: { if !$0 { model.recoveryNotice = nil } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: { Text(model.recoveryNotice ?? "") }
            .onAppear { setupLifecycle() }
        }
    }

    @ViewBuilder
    private var routedView: some View {
        if model.route == .game {
            GameView()
        } else {
            RootTabView()
        }
    }

    private func setupLifecycle() {
        guard !didSetup else { return }
        didSetup = true
        let model = self.model
        #if os(iOS)
        // 只在进入后台时暂停：截图、下拉控制中心只是短暂失活。
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in model.handleBackground() }
        }
        #endif
        #if os(macOS)
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in model.handleBackground() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in model.handleBackground() }
        }
        #endif
    }
}

/// 独立成视图，才能读到 ThemeContainer 注入的色板。
private struct ToastView: View {
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(palette.surface)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Capsule().fill(palette.textPrimary.opacity(0.94)))
            .shadow(radius: 8, y: 3)
            .accessibilityIdentifier("toast")
    }
}

#Preview {
    ContentView()
        .environmentObject(AppModel.shared)
}
