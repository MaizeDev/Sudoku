//
//  HintPanelView.swift
//  SudokuGame / UI
//
//  分步讲解卡：看区域 → 看关键格 → 看结论 → 应用。棋盘高亮随步骤同步变化。
//

import SwiftUI

public struct HintPanelView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var focused: Bool
    private let hint: HintResult
    private let onClose: () -> Void

    public init(hint: HintResult, onClose: @escaping () -> Void) {
        self.hint = hint
        self.onClose = onClose
    }

    @State private var index = 0
    @State private var autoPlay = true
    @State private var showDetail = false

    private struct Playback: Equatable {
        let hint: HintResult
        let index: Int
    }

    private func show(_ i: Int, in all: [HintPlaybackPlan.Beat]) {
        index = min(max(i, 0), all.count - 1)
        withAnimation(model.animationsActive ? .easeInOut(duration: 0.4) : nil) {
            if model.hintStage != all[index].stage { model.hintStage = all[index].stage }
            if model.hintLinks != all[index].links { model.hintLinks = all[index].links }
        }
    }

    public var body: some View {
        let presentation = model.presentation(for: hint, notes: model.session?.notes)
        let all = presentation.beats
        let i = min(index, all.count - 1)
        let walk = presentation.walk
        let canPlay = !voiceOver && autoPlay && !showDetail && model.animationsActive
            && model.session?.status == .playing && i < all.count - 1
        let playback = canPlay ? Playback(hint: hint, index: i) : nil
        VStack(alignment: .leading, spacing: 6) {
            header(hasWalk: walk != nil)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            HStack(spacing: 5) {
                ForEach(all.indices, id: \.self) { n in
                    Capsule()
                        .fill(n <= i ? palette.hint : palette.textSecondary.opacity(0.22))
                        .frame(height: 4)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(all[i].caption)
                        .font(.title3.weight(.semibold))
                        .accessibilityFocused($focused)
                    if let walk, walk.isNakedSingle {
                        HintDigitBar(walk: walk, frame: walk.frame(i), animate: model.animationsActive)
                    }
                    if all[i].stage == 2 && (walk == nil || !hint.step.eliminations.isEmpty) {
                        ForEach(actionLines, id: \.self) { line in
                            Label(line, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.bold))
                        }
                    }
                    if (walk == nil ? i > 0 : i == all.count - 1) && !hint.reasoning.isEmpty {
                        DisclosureGroup("文字详解", isExpanded: $showDetail) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(hint.reasoning.enumerated()), id: \.offset) { _, line in
                                    Text(line).font(.footnote)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote)
                    }
                }
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("hint_body")
            .id(i)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                if i > 0 {
                    Button("上一步") { autoPlay = false; show(i - 1, in: all) }.buttonStyle(.glass)
                }
                Spacer()
                if i < all.count - 1 {
                    Button { autoPlay = false; show(i + 1, in: all) } label: {
                        Text("下一步").foregroundStyle(palette.onAccent)
                    }
                    .buttonStyle(.glassProminent).accessibilityIdentifier("hint_next")
                } else if hint.level == .result {
                    Button("知道了", action: onClose).buttonStyle(.glassProminent)
                } else {
                    Button("应用这一步") { model.applyActiveHint() }.buttonStyle(.glassProminent).accessibilityIdentifier("hint_apply")
                }
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassSurface(radius: 26)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hint_panel")
        .onAppear { show(0, in: all); focused = true }
        .onChange(of: index) { focused = true }
        .onChange(of: hint) { autoPlay = true; showDetail = false; show(0, in: all) }
        // 自动播放；手动翻页或展开详解后停止。
        .task(id: playback) {
            guard let playback else { return }
            #if DEBUG && HINT_PLAYTHROUGH
            if HintPlaythrough.isEnabled {
                guard hint.step.technique != .aic else { return }
                try? await Task.sleep(for: .milliseconds(85))
            } else {
                try? await Task.sleep(for: .seconds(3))
            }
            #else
            try? await Task.sleep(for: .seconds(3))
            #endif
            guard !Task.isCancelled, index == playback.index, autoPlay, !showDetail,
                  model.session?.status == .playing, model.activeHint == hint else { return }
            show(index + 1, in: all)
        }
    }

    private func header(hasWalk: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lightbulb.max.fill")
                .foregroundStyle(palette.hint)
                .symbolEffect(.bounce, value: index)
            // 拆解模式标题只写技巧名，避免提前说出答案
            Text(hasWalk ? hint.step.technique.displayName
                 : index == 0 ? "观察一下" : (hint.title.isEmpty ? hint.level.title : hint.title))
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .accessibilityIdentifier("hint_title")
            Spacer(minLength: 4)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提示").accessibilityIdentifier("hint_close")
        }
    }

    private var actionLines: [String] {
        func name(_ cell: Int) -> String { "第 \(cell / 9 + 1) 行第 \(cell % 9 + 1) 列" }
        let fills = hint.step.placements.map { "\(name($0.cell))填 \($0.digit)" }
        let removals = hint.step.eliminations.map { e in
            "\(name(e.cell))删去候选 \(e.digits.map(String.init).joined(separator: "、"))"
        }
        return fills + removals
    }
}
