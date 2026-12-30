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

    private let stageTitles = ["看区域", "看关键格", "看结论"]
    private var stage: Int { min(max(model.hintStage, 0), 2) }

    /// 一步讲解：一句话配一个棋盘画面。
    private struct Beat {
        let stage: Int
        let links: Int
        let caption: String
    }

    @State private var index = 0
    @State private var autoPlay = true
    @State private var showDetail = false

    /// 逐步拆解；与盘面对不上时为 nil。
    private var walk: HintWalkthrough? {
        guard let s = model.session else { return nil }
        return HintWalkthrough(hint: hint, notes: s.notes)
    }

    private var beats: [Beat] {
        // 拆解模式下 hintLinks 复用为帧序号
        if let walk {
            return walk.frames.enumerated().map { n, f in
                Beat(stage: f.reveals ? 2 : 1, links: n, caption: f.caption)
            }
        }
        let step = hint.step
        let d = step.digit.map { "\($0)" }
        let chain = step.chain ?? []
        var list = [Beat(stage: 0, links: 0, caption: "先看框出的\(unitText)。")]
        list.append(Beat(stage: 1, links: 0, caption: chain.count >= 2 && d != nil
                         ? "盯住数字 \(d!)，关键是框出的这几格。" : "再看框出的关键格。"))
        let pairs = Array(zip(chain, chain.dropFirst()))
        if pairs.count > 6 {
            list.append(Beat(stage: 1, links: pairs.count, caption: "沿着连线看：实线表示至少一个成立，虚线表示不能同时成立。"))
        } else {
            for (i, (a, b)) in pairs.enumerated() {
                let rule = a.linkToNext == .strong ? "至少有一个成立" : "不能同时成立"
                list.append(Beat(stage: 1, links: i + 1,
                                 caption: "\(short(a.cell)) 的 \(a.digit) 和 \(short(b.cell)) 的 \(b.digit)：\(rule)。"))
            }
        }
        let end = step.placements.isEmpty
            ? "所以红框里的候选不可能成立，可以删掉。"
            : "所以" + step.placements.map { "\(short($0.cell)) 填 \($0.digit)" }.joined(separator: "，") + "。"
        list.append(Beat(stage: 2, links: pairs.count, caption: end))
        return list
    }

    private func short(_ cell: Int) -> String { "\(cell / 9 + 1)行\(cell % 9 + 1)列" }

    private func show(_ i: Int) {
        let all = beats
        index = min(max(i, 0), all.count - 1)
        withAnimation(model.animationsActive ? .easeInOut(duration: 0.4) : nil) {
            model.hintStage = all[index].stage
            model.hintLinks = all[index].links
        }
    }

    public var body: some View {
        let all = beats
        let i = min(index, all.count - 1)
        let walk = self.walk
        VStack(alignment: .leading, spacing: 6) {
            header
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
                    Button("上一步") { autoPlay = false; show(i - 1) }.buttonStyle(.glass)
                }
                Spacer()
                if i < all.count - 1 {
                    Button { autoPlay = false; show(i + 1) } label: {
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
        .onAppear { show(0); focused = true }
        .onChange(of: index) { focused = true }
        .onChange(of: hint) { autoPlay = true; showDetail = false; show(0) }
        // 自动播放；手动翻页或展开详解后停止。
        .task(id: index) {
            guard !voiceOver, autoPlay, !showDetail, model.animationsActive, index < beats.count - 1 else { return }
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
            if !Task.isCancelled && autoPlay && !showDetail { show(index + 1) }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "lightbulb.max.fill")
                .foregroundStyle(palette.hint)
                .symbolEffect(.bounce, value: index)
            // 拆解模式标题只写技巧名，避免提前说出答案
            Text(walk != nil ? hint.step.technique.displayName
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

    private var unitText: String {
        let names = hint.step.pattern.units.compactMap { label -> String? in
            guard let first = label.first, let n = Int(label.dropFirst()) else { return nil }
            switch first {
            case "R": return "第 \(n) 行"
            case "C": return "第 \(n) 列"
            case "B": return "第 \(n) 宫"
            default: return nil
            }
        }
        return names.isEmpty ? "区域" : names.joined(separator: "、")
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
