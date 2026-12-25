//
//  Services.swift
//  SudokuGame / Services
//
//  音效、触觉、广告位等跨平台服务的集中管理。音效由运行时合成（无外部音频资源）。
//

import Foundation
import AVFoundation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - 音效

public enum SoundCue: String, CaseIterable {
    case tap, place, erase, error, hint, lineClear, complete
}

/// 简单合成音效播放器：每个提示音由一组正弦波短音组成，经 AVAudioPlayer 播放（macOS/iOS 通用）。
@MainActor
public final class SoundEffect {
    private var sessionConfigured = false
    public static let shared = SoundEffect()

    private var players: [SoundCue: AVAudioPlayer] = [:]
    private var cache: [SoundCue: Data] = [:]
    private var lastPlayed: [SoundCue: Date] = [:]

    private init() {}

    public func play(_ cue: SoundCue, settings: AppSettings) {
        guard settings.soundEnabled, settings.soundVolume > 0.001 else { return }
        // 防止每秒重复音效叠放
        if let last = lastPlayed[cue], Date().timeIntervalSince(last) < 0.03 { return }
        lastPlayed[cue] = Date()
        #if os(iOS)
        // 只配置一次，并放到后台线程：setActive 在主线程会卡界面。
        if !sessionConfigured {
            sessionConfigured = true
            DispatchQueue.global(qos: .userInitiated).async {
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
            }
        }
        #endif
        guard let data = wavData(for: cue) else { return }
        if let player = players[cue] {
            player.volume = Float(settings.soundVolume)
            player.currentTime = 0
            player.play()
            return
        }
        if let player = try? AVAudioPlayer(data: data) {
            player.volume = Float(settings.soundVolume)
            player.prepareToPlay()
            players[cue] = player
            player.play()
        }
    }

    /// 生成单声道 16-bit WAV 数据。不同 cue 对应不同的音高/节奏。
    private func wavData(for cue: SoundCue) -> Data? {
        if let cached = cache[cue] { return cached }
        struct Tone { let freq: Double; let start: Double; let duration: Double; let gain: Double }
        let tones: [Tone]
        switch cue {
        case .tap: tones = [Tone(freq: 880, start: 0, duration: 0.045, gain: 0.25)]
        case .place: tones = [Tone(freq: 660, start: 0, duration: 0.075, gain: 0.5)]
        case .erase: tones = [Tone(freq: 330, start: 0, duration: 0.07, gain: 0.4)]
        case .error: tones = [Tone(freq: 180, start: 0, duration: 0.13, gain: 0.55), Tone(freq: 140, start: 0.09, duration: 0.14, gain: 0.45)]
        case .hint: tones = [Tone(freq: 523.25, start: 0, duration: 0.09, gain: 0.45), Tone(freq: 659.25, start: 0.08, duration: 0.10, gain: 0.45)]
        case .lineClear: tones = [Tone(freq: 783.99, start: 0, duration: 0.08, gain: 0.45), Tone(freq: 1046.5, start: 0.07, duration: 0.12, gain: 0.4)]
        case .complete: tones = [
            Tone(freq: 523.25, start: 0.0, duration: 0.14, gain: 0.5),
            Tone(freq: 659.25, start: 0.12, duration: 0.14, gain: 0.5),
            Tone(freq: 783.99, start: 0.24, duration: 0.16, gain: 0.5),
            Tone(freq: 1046.5, start: 0.38, duration: 0.30, gain: 0.55),
        ]
        }
        let sampleRate = 44100.0
        let total = tones.map { $0.start + $0.duration }.max() ?? 0.1
        let count = Int(total * sampleRate)
        var samples = [Double](repeating: 0, count: count)
        for t in tones {
            let startIdx = Int(t.start * sampleRate)
            let n = Int(t.duration * sampleRate)
            for i in 0..<n where startIdx + i < count {
                let x = Double(i) / Double(n)
                // 快速起音 + 指数衰减
                let env = min(1, x * 60) * exp(-x * 2.2) * (1 - x * x * x)
                samples[startIdx + i] += sin(2 * Double.pi * t.freq * Double(i) / sampleRate) * env * t.gain
            }
        }
        var pcm = [Int16]()
        pcm.reserveCapacity(count)
        for s in samples {
            let v = max(-1.0, min(1.0, s))
            pcm.append(Int16(v * 32767.0 * 0.6))
        }
        let byteRate = Int(sampleRate) * 2
        let dataSize = pcm.count * 2
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        appendUInt32(&data, UInt32(36 + dataSize))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendUInt32(&data, 16)
        appendUInt16(&data, 1) // PCM
        appendUInt16(&data, 1) // mono
        appendUInt32(&data, UInt32(sampleRate))
        appendUInt32(&data, UInt32(byteRate))
        appendUInt16(&data, 2) // block align
        appendUInt16(&data, 16) // bits
        data.append(contentsOf: Array("data".utf8))
        appendUInt32(&data, UInt32(dataSize))
        for v in pcm {
            let u = UInt16(bitPattern: v)
            data.append(UInt8(u & 0xFF))
            data.append(UInt8((u >> 8) & 0xFF))
        }
        cache[cue] = data
        return data
    }

    private func appendUInt32(_ data: inout Data, _ value: UInt32) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    private func appendUInt16(_ data: inout Data, _ value: UInt16) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}

// MARK: - 触觉反馈

@MainActor
public final class Haptics {
    public static let shared = Haptics()
    private init() {}

    public func tap(settings: AppSettings) {
        guard settings.hapticsEnabled else { return }
        #if os(iOS)
        let g = UIImpactFeedbackGenerator(style: .light)
        g.impactOccurred()
        #endif
    }

    public func error(settings: AppSettings) {
        guard settings.hapticsEnabled else { return }
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        #endif
    }

    public func success(settings: AppSettings) {
        guard settings.hapticsEnabled else { return }
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    public func select(settings: AppSettings) {
        guard settings.hapticsEnabled else { return }
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
}

// MARK: - 广告预留

/// 广告位预留（目前不接入任何广告 SDK）。
public protocol AdProvider {
    var bannerHeight: CGFloat { get }
    var isAvailable: Bool { get }
    @MainActor func bannerView() -> AnyView
}

public struct NoopAdProvider: AdProvider {
    public let bannerHeight: CGFloat = 0
    public let isAvailable: Bool = false
    public init() {}
    @MainActor public func bannerView() -> AnyView { AnyView(EmptyView()) }
}

// 占位类型，供协议返回 AnyView 而不强制全局 SwiftUI 依赖到该命名空间。
import SwiftUI

public struct AdBannerSlot: View {
    public init() {}
    public var body: some View {
        // 未接入 SDK：不占用视觉空间；预留在底部控制区之外。
        EmptyView()
    }
}

// MARK: - 激励广告接口

/// 需要看广告才能换取的功能点。
enum RewardPlacement { case extraMistake, disableMistakeLimit, oneTapNotes }

/// 接入广告联盟时实现它：广告完整看完返回 true。
@MainActor protocol RewardedAdProvider {
    func show(_ placement: RewardPlacement) async -> Bool
}

/// 尚未接入广告时的占位实现，直接放行。
struct StubRewardedAdProvider: RewardedAdProvider {
    func show(_ placement: RewardPlacement) async -> Bool { true }
}

@MainActor enum AdGate {
    /// 测试阶段（Debug 构建）直接执行，不出现任何广告提示。
    #if DEBUG
    static let isTesting = true
    #else
    static let isTesting = false
    #endif
    static var provider: any RewardedAdProvider = StubRewardedAdProvider()

    static func run(_ placement: RewardPlacement, reward: @escaping @MainActor () -> Void) {
        guard !isTesting else { reward(); return }
        Task { @MainActor in
            if await provider.show(placement) { reward() }
        }
    }
}
