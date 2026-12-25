//
//  Scene3D.swift
//  SudokuGame / UI / Christmas3D
//
//  v2「捏出来的糖果圣诞」真实 3D 场景：纯代码 SceneKit，低多边形但圆润可爱，无外部模型/贴图/网络。
//  - ChristmasHeroScene : 首页主视觉（树 / 彩球 / 树顶星 / 礼盒 / 雪人 / 姜饼人 / 驯鹿 / 精灵 / 雪地 / 飘雪 / 相机轨道）
//  - Christmas3DScene(variant:) : .hero / .badge / .dailyBell / .thumbnail
//  门控：animates（关闭动画 / Reduce Motion → 完整静态单帧）、lowPower（ambient：粒子减量、30fps、停环绕/弹跳）
//  性能：灯光 ≤3、节点 ≤120、活跃粒子 ≤120（birthRate 24 × lifetime 4.8）、共享几何与材质
//

import SwiftUI
@preconcurrency import SceneKit
#if os(iOS)
import UIKit
typealias SCNColor = UIColor
#elseif os(macOS)
import AppKit
typealias SCNColor = NSColor
#endif

// MARK: - 公共接口

/// 场景变体：首页主视觉 / 结算礼物徽章 / 每日页铃铛 / 设置页静态缩略图。
public enum Christmas3DSceneVariant: Sendable {
    case hero
    case badge
    case dailyBell
    case thumbnail
}

/// 统一入口：`Christmas3DScene(variant: .hero, animates: ..., lowPower: ...)`。
public struct Christmas3DScene: View {
    private let variant: Christmas3DSceneVariant
    private let animates: Bool
    private let lowPower: Bool
    private let showsSnow: Bool

    public init(variant: Christmas3DSceneVariant, animates: Bool = true, lowPower: Bool = false, showsSnow: Bool = true) {
        self.variant = variant
        self.animates = animates
        self.lowPower = lowPower
        self.showsSnow = showsSnow
    }

    public var body: some View {
        switch variant {
        case .hero:
            ChristmasHeroScene(animates: animates, lowPower: lowPower, scale: 1, showsSnow: showsSnow)
        case .badge:
            ChristmasBadgeScene(animates: animates, lowPower: lowPower, scale: 1)
        case .dailyBell:
            ChristmasDailyBellScene(animates: animates, lowPower: lowPower, scale: 1)
        case .thumbnail:
            Christmas3DThumbnail(palette: .christmas, isSelected: false, scale: 1)
        }
    }
}

/// 首页主视觉：可爱 3D 圣诞大场景（约 160–170pt 高，满宽，透明背景）。
public struct ChristmasHeroScene: View {
    private let animates: Bool
    private let lowPower: Bool
    private let scale: CGFloat
    private let showsSnow: Bool

    public init(animates: Bool = true, lowPower: Bool = false, scale: CGFloat = 1, showsSnow: Bool = true) {
        self.animates = animates
        self.lowPower = lowPower
        self.scale = scale
        self.showsSnow = showsSnow
    }

    public var body: some View {
        SceneKitHost(kind: .hero, animates: animates, lowPower: lowPower, scale: scale, showsSnow: showsSnow)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// 结算页 3D 礼物徽章（约 120×120pt）：红礼盒 + 金丝带 + 蝴蝶结 + 金星 + 彩球 + 雪堆。
public struct ChristmasBadgeScene: View {
    private let animates: Bool
    private let lowPower: Bool
    private let scale: CGFloat

    public init(animates: Bool = true, lowPower: Bool = false, scale: CGFloat = 1) {
        self.animates = animates
        self.lowPower = lowPower
        self.scale = scale
    }

    public var body: some View {
        SceneKitHost(kind: .badge, animates: animates, lowPower: lowPower, scale: scale, showsSnow: false)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// 每日页 3D 小金铃（约 90×90pt）：金铃铛 + 红蝴蝶结 + 小礼物。
public struct ChristmasDailyBellScene: View {
    private let animates: Bool
    private let lowPower: Bool
    private let scale: CGFloat

    public init(animates: Bool = true, lowPower: Bool = false, scale: CGFloat = 1) {
        self.animates = animates
        self.lowPower = lowPower
        self.scale = scale
    }

    public var body: some View {
        SceneKitHost(kind: .dailyBell, animates: animates, lowPower: lowPower, scale: scale, showsSnow: false)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// 设置页主题卡缩略图（静态单帧，≤40 节点，无粒子）。
public struct Christmas3DThumbnail: View {
    private let scale: CGFloat

    public init(palette: ThemePalette = .christmas, isSelected: Bool = false, scale: CGFloat = 1) {
        self.scale = scale
    }

    public var body: some View {
        SceneKitHost(kind: .thumbnail, animates: false, lowPower: true, scale: scale, showsSnow: false)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

// MARK: - 跨平台 SCNView 包装

struct SceneKitHost: View {
    let kind: Christmas3DSceneVariant
    let animates: Bool
    let lowPower: Bool
    let scale: CGFloat
    let showsSnow: Bool

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SceneKitRepresentable(kind: kind, animates: animates && scenePhase == .active,
                              lowPower: lowPower, scale: scale, showsSnow: showsSnow)
    }
}

#if os(iOS)
struct SceneKitRepresentable: UIViewRepresentable {
    let kind: Christmas3DSceneVariant
    let animates: Bool
    let lowPower: Bool
    let scale: CGFloat
    let showsSnow: Bool

    func makeCoordinator() -> Scene3DCoordinator { Scene3DCoordinator(kind: kind, showsSnow: showsSnow) }

    func makeUIView(context: Context) -> SCNView {
        let view = makeConfiguredView()
        let coordinator = context.coordinator
        coordinator.attach(to: view)
        coordinator.apply(animates: animates, lowPower: lowPower, scale: scale, to: view)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.apply(animates: animates, lowPower: lowPower, scale: scale, to: uiView)
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Scene3DCoordinator) {
        coordinator.teardown(view: uiView)
    }

    private func makeConfiguredView() -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.showsStatistics = false
        view.antialiasingMode = .multisampling4X
        view.isUserInteractionEnabled = false
        return view
    }
}
#elseif os(macOS)
struct SceneKitRepresentable: NSViewRepresentable {
    let kind: Christmas3DSceneVariant
    let animates: Bool
    let lowPower: Bool
    let scale: CGFloat
    let showsSnow: Bool

    func makeCoordinator() -> Scene3DCoordinator { Scene3DCoordinator(kind: kind, showsSnow: showsSnow) }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.showsStatistics = false
        view.antialiasingMode = .multisampling4X
        let coordinator = context.coordinator
        coordinator.attach(to: view)
        coordinator.apply(animates: animates, lowPower: lowPower, scale: scale, to: view)
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        context.coordinator.apply(animates: animates, lowPower: lowPower, scale: scale, to: nsView)
    }

    static func dismantleNSView(_ nsView: SCNView, coordinator: Scene3DCoordinator) {
        coordinator.teardown(view: nsView)
    }
}
#endif

// MARK: - 协调器：只建一次场景，之后只改门控状态

@MainActor
final class Scene3DCoordinator {
    let kind: Christmas3DSceneVariant
    let showsSnow: Bool

    private var scene: SCNScene?
    private var cameraRig: SCNNode?          // 水平轨道容器
    private var cameraNode: SCNNode?
    private var cameraRest: SCNVector3 = SCNVector3(0, 2.1, 8.2)
    private var cameraRestEuler: SCNVector3 = SCNVector3Zero
    private var starNode: SCNNode?
    private var starMaterials: [SCNMaterial] = []
    private var omniLight: SCNLight?
    private var ballNodes: [SCNNode] = []
    private var ballMaterials: [SCNMaterial] = []
    private var giftNodes: [SCNNode] = []
    private var snow: SCNParticleSystem?

    private var didPlayIntro = false
    private var isAnimating = false
    private var appliedAnimates: Bool?
    private var appliedLowPower: Bool?
    private var appliedScale: CGFloat?
    private var didRenderStatic = false
    private var staticFallbackTask: Task<Void, Never>?

    private let fullBirthRate: CGFloat = 24
    private let ambientBirthRate: CGFloat = 9
    private let particleLife: CGFloat = 4.8

    init(kind: Christmas3DSceneVariant, showsSnow: Bool) {
        self.kind = kind
        self.showsSnow = showsSnow
    }

    // MARK: attach / teardown

    func attach(to view: SCNView) {
        guard scene == nil else { return }
        let built: SCNScene
        switch kind {
        case .hero: built = HeroSceneBuilder.make(showsSnow: showsSnow)
        case .badge: built = BadgeSceneBuilder.make()
        case .dailyBell: built = DailyBellSceneBuilder.make()
        case .thumbnail: built = ThumbSceneBuilder.make()
        }
        scene = built
        view.scene = built
        view.pointOfView = built.rootNode.childNode(withName: "camera", recursively: true)
        // 灯 / 粒子 / 节点引用由各 Builder 通过名称回填；这里统一取出。
        cameraRig = built.rootNode.childNode(withName: "cameraRig", recursively: true)
        cameraNode = built.rootNode.childNode(withName: "camera", recursively: true)
        starNode = built.rootNode.childNode(withName: "starRoot", recursively: true)
        omniLight = built.rootNode.childNode(withName: "omni", recursively: true)?.light
        ballNodes = built.rootNode.childNodes(passingTest: { node, _ in node.name == "ball" })
        // 彩球材质收集：递归遍历全部节点（子树被 flattenedClone 合并后仍能取到材质实例）。
        var seen = Set<ObjectIdentifier>()
        var collected: [SCNMaterial] = []
        func collect(_ node: SCNNode) {
            for m in node.geometry?.materials ?? [] {
                if m.name?.hasPrefix("ball") == true, seen.insert(ObjectIdentifier(m)).inserted {
                    collected.append(m)
                }
            }
            for c in node.childNodes { collect(c) }
        }
        collect(built.rootNode)
        ballMaterials = collected
        giftNodes = built.rootNode.childNodes(passingTest: { node, _ in node.name == "gift" })
        snow = built.rootNode.childNode(withName: "snow", recursively: true)?.particleSystems?.first
        if let star = starNode {
            starMaterials = star.childNodes.flatMap { $0.geometry?.materials ?? [] }.filter { $0.name == "starMat" }
        }
        if let cam = cameraNode {
            cameraRest = cam.position
            cameraRestEuler = cam.eulerAngles
        }
        if let s = snow {
            s.particleLifeSpan = particleLife
        }
        view.isPlaying = true
    }

    func teardown(view: SCNView) {
        staticFallbackTask?.cancel()
        staticFallbackTask = nil
        stopActions()
        view.isPlaying = false
        view.scene = nil
        scene = nil
    }

    // MARK: 门控

    func apply(animates: Bool, lowPower: Bool, scale: CGFloat, to view: SCNView) {
        let safeScale = scale.isFinite ? max(0.2, scale) : 1
        if appliedAnimates == animates && appliedLowPower == lowPower && appliedScale == safeScale { return }
        appliedAnimates = animates
        appliedLowPower = lowPower
        appliedScale = safeScale

        if animates {
            view.preferredFramesPerSecond = lowPower ? 30 : 60
            view.isPlaying = true
            startAnimations(lowPower: lowPower, on: view)
        } else {
            enterStaticMode(on: view)
        }
    }

    /// 完整静态 3D 单帧：停止一切动作与粒子；保持 isPlaying 以便首帧可见，帧率降到 1 后停帧。
    private func enterStaticMode(on view: SCNView) {
        isAnimating = false
        if let s = snow {
            s.birthRate = 0
            s.reset()
        }
        stopActions()
        // 相机回到基准机位（无轨道偏移）。
        cameraRig?.eulerAngles = SCNVector3(0, 0, 0)
        cameraNode?.eulerAngles = cameraRestEuler
        cameraNode?.position = cameraRest
        for m in starMaterials { m.emission.intensity = 1.0 }
        if let s = snow {
            s.birthRate = 0
            s.reset()
        }
        omniLight?.intensity = kind == .hero ? 600 : 700
        view.preferredFramesPerSecond = 1
        view.isPlaying = true
        didRenderStatic = false
        scheduleStaticStop(on: view)
    }

    /// 首帧渲染后停帧（1.6s 兜底，不依赖 SwiftUI 生命周期；幂等）。
    private func scheduleStaticStop(on view: SCNView) {
        staticFallbackTask?.cancel()
        staticFallbackTask = Task { @MainActor [weak self, weak view] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, let view else { return }
            if self.appliedAnimates == false {
                view.isPlaying = false
            }
        }
    }

    private func stopActions() {
        cameraRig?.removeAllActions()
        cameraNode?.removeAllActions()
        starNode?.removeAllActions()
        starNode?.childNodes.forEach { $0.removeAllActions() }
        ballNodes.forEach { $0.removeAllActions() }
        giftNodes.forEach { $0.removeAllActions() }
        if let root = scene?.rootNode { root.opacity = 1 }
    }

    // MARK: 动画启动

    private func startAnimations(lowPower: Bool, on view: SCNView) {
        guard !isAnimating else { return }
        isAnimating = true
        guard let scene else { return }
        let root = scene.rootNode
        root.opacity = 1

        // 机位复位，动作从确定的状态出发（防止暂停/恢复后累积漂移）。
        cameraRig?.eulerAngles = SCNVector3(0, 0, 0)
        cameraNode?.eulerAngles = cameraRestEuler
        cameraNode?.position = cameraRest

        switch kind {
        case .hero:
            configureHeroLights(lowPower: lowPower)
            configureSnow(lowPower: lowPower, on: root)
            runHeroIntroThenOrbit(lowPower: lowPower)
            runStarAndBalls(lowPower: lowPower)
            runGiftBounce(lowPower: lowPower)
        case .badge:
            runBadgeAnimations(lowPower: lowPower)
        case .dailyBell:
            runBellSwing(lowPower: lowPower)
        case .thumbnail:
            break
        }
    }

    // MARK: 英雄场景的动画

    private func configureHeroLights(lowPower: Bool) {
        if let dir = scene?.rootNode.childNode(withName: "key", recursively: true)?.light {
            dir.castsShadow = !lowPower
        }
        if let omni = omniLight {
            omni.intensity = lowPower ? 600 : 600
        }
    }

    private func configureSnow(lowPower: Bool, on root: SCNNode) {
        guard let s = snow else { return }
        s.particleLifeSpan = particleLife
        s.birthRate = lowPower ? ambientBirthRate : fullBirthRate
        s.reset()
    }

    private func runHeroIntroThenOrbit(lowPower: Bool) {
        guard kind == .hero, let cam = cameraNode, let rig = cameraRig else { return }

        if !lowPower {
            // 慢速环绕：±0.22rad，周期 9s（4.5 + 9 + 4.5）；俯仰 ±0.05rad，周期 11s（5.5 + 11 + 5.5）。
            let orbit = SCNAction.repeatForever(.sequence([
                .wait(duration: 0.6),
                .rotateBy(x: 0, y: 0.22, z: 0, duration: 4.5),
                .rotateBy(x: 0, y: -0.44, z: 0, duration: 9.0),
                .rotateBy(x: 0, y: 0.22, z: 0, duration: 4.5)
            ]))
            orbit.timingMode = .easeInEaseOut
            let pitch = SCNAction.repeatForever(.sequence([
                .wait(duration: 0.6),
                .rotateBy(x: 0.05, y: 0, z: 0, duration: 5.5),
                .rotateBy(x: -0.10, y: 0, z: 0, duration: 11.0),
                .rotateBy(x: 0.05, y: 0, z: 0, duration: 5.5)
            ]))
            rig.runAction(orbit, forKey: "heroOrbit")
            cam.runAction(pitch, forKey: "heroPitch")
            if !didPlayIntro {
                didPlayIntro = true
                // 入场：z 10.5 → 8.2、y 2.6 → 2.1，0.6s easeOut；随后相机淡入。
                cam.position = SCNVector3(0, 2.6, 10.5)
                let move = SCNAction.move(to: cameraRest, duration: 0.6)
                move.timingMode = .easeOut
                cam.runAction(move, forKey: "heroIntro")
                cameraRig?.opacity = 0
                cameraRig?.runAction(.fadeOpacity(to: 1, duration: 0.45), forKey: "heroFadeIn")
            } else {
                cam.position = cameraRest
                cameraRig?.opacity = 1
            }
        } else {
            // ambient（低电量）：无环绕、无俯仰，固定基准机位。
            cam.position = cameraRest
            cameraRig?.opacity = 1
            didPlayIntro = true
        }
    }

    /// 树顶星脉动 + omni 同步；彩球 emission 呼吸（错相）。
    private func runStarAndBalls(lowPower: Bool) {
        guard kind == .hero else { return }
        if let star = starNode {
            // 在 @MainActor 上先取出需要修改的对象，闭包只捕获它们本身（不捕获 self），避免并发警告。
            nonisolated(unsafe) let omni = omniLight
            nonisolated(unsafe) let mats = starMaterials
            let pulse = SCNAction.repeatForever(.customAction(duration: 3.2) { _, elapsed in
                let phase: CGFloat = CGFloat(elapsed / 3.2) * 2 * CGFloat.pi
                let wave: CGFloat = sin(phase)
                omni?.intensity = 690 + 90 * wave
                for m in mats {
                    m.emission.intensity = 1.15 + 0.25 * wave
                }
            })
            star.runAction(pulse, forKey: "starPulse")
        }
        // 彩球呼吸：按颜色分组、错相（0.37s 步进），幅度很小，不整棵树同步闪；挂在星节点上统一驱动。
        guard let driver = starNode ?? cameraNode else { return }
        let total: TimeInterval = 3.6
        nonisolated(unsafe) let mats = ballMaterials
        let breathe = SCNAction.repeatForever(.customAction(duration: total) { _, elapsed in
            let t = CGFloat(elapsed)
            let period = CGFloat(total)
            for (index, m) in mats.enumerated() {
                let offset = CGFloat(index) * 0.37
                let phase = ((t + offset) / period) * 2 * CGFloat.pi
                let wave = sin(phase)
                m.emission.intensity = 0.08 + 0.06 * (0.5 + 0.5 * wave)
            }
        })
        driver.runAction(breathe, forKey: "ballBreathe")
    }

    /// 礼盒轻微弹跳（仅 full）：每次 y ±0.035，前后停顿。
    private func runGiftBounce(lowPower: Bool) {
        guard kind == .hero, !lowPower else { return }
        for (index, gift) in giftNodes.enumerated() {
            let up = SCNAction.moveBy(x: 0, y: 0.035, z: 0, duration: 0.22)
            up.timingMode = .easeInEaseOut
            let down = SCNAction.moveBy(x: 0, y: -0.035, z: 0, duration: 0.22)
            down.timingMode = .easeInEaseOut
            let loop = SCNAction.repeatForever(.sequence([
                .wait(duration: 0.12 * Double(index)),
                up, .wait(duration: 0.15), down, .wait(duration: 0.15)
            ]))
            gift.runAction(loop, forKey: "giftBounce")
        }
    }

    private func runBadgeAnimations(lowPower: Bool) {
        guard let gift = giftNodes.first else { return }
        if !didPlayIntro {
            didPlayIntro = true
            gift.eulerAngles = SCNVector3(0, -Float.pi, 0)
            let spin = SCNAction.rotateBy(x: 0, y: CGFloat.pi, z: 0, duration: 0.6)
            spin.timingMode = .easeOut
            gift.runAction(spin, forKey: "badgeIntro")
        }
        if let star = starNode {
            let pulse = SCNAction.repeatForever(.sequence([
                .fadeOpacity(to: 0.78, duration: 1.3),
                .fadeOpacity(to: 1.0, duration: 1.3)
            ]))
            pulse.timingMode = .easeInEaseOut
            star.runAction(pulse, forKey: "badgeStar")
        }
        if !lowPower {
            let sway = SCNAction.repeatForever(.sequence([
                .rotateBy(x: 0, y: 0.1745, z: 0, duration: 1.6),   // +10°
                .rotateBy(x: 0, y: -0.1745, z: 0, duration: 1.6)    // 回到原位
            ]))
            sway.timingMode = .easeInEaseOut
            gift.runAction(.sequence([.wait(duration: 0.6), sway]), forKey: "badgeSway")
        }
    }

    private func runBellSwing(lowPower: Bool) {
        guard !lowPower, let gift = giftNodes.first else { return }
        let swing = SCNAction.repeatForever(.sequence([
            .rotateBy(x: 0, y: 0, z: 0.14, duration: 1.8),   // +8°
            .rotateBy(x: 0, y: 0, z: -0.14, duration: 1.8)
        ]))
        swing.timingMode = .easeInEaseOut
        gift.runAction(swing, forKey: "bellSwing")
    }
}

// MARK: - 场景构建工具（材质 / 几何复用 / 小零件）

/// 糖果黏土色板（SceneKit 用，全部线性化为 sRGB）。
enum SC3DColor {
    static func hex(_ v: UInt32, _ alpha: CGFloat = 1) -> SCNColor {
        let r: CGFloat = CGFloat((v >> 16) & 0xFF) / 255.0
        let g: CGFloat = CGFloat((v >> 8) & 0xFF) / 255.0
        let b: CGFloat = CGFloat(v & 0xFF) / 255.0
        #if os(iOS)
        return UIColor(red: r, green: g, blue: b, alpha: alpha)
        #else
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
        #endif
    }
    static let snowWhite = hex(0xFFFFFF)
    static let snowCream = hex(0xF4FAFF)
    static let frostBlue = hex(0xB8D4FF)
    static let pineTop = hex(0x54D68C)
    static let pineMid = hex(0x2FA865)
    static let pineDeep = hex(0x1E7A50)
    static let trunk = hex(0xB97745)
    static let candyRed = hex(0xFF4D6A)
    static let candyRedDeep = hex(0xE0325A)
    static let gold = hex(0xFFC83D)
    static let goldSoft = hex(0xFFE08A)
    static let goldStar = hex(0xFFD45A)
    static let skyBlue = hex(0x55C8FF)
    static let pink = hex(0xFF8FC7)
    static let mint = hex(0x7FE3A8)
    static let violet = hex(0xB79CFF)
    static let lavender = hex(0xC9B8FF)
    static let carrot = hex(0xFF8A3D)
    static let rudolphNose = hex(0xFF4D5E)
    static let rudolphGlow = hex(0xFF3B4E)
    static let reindeerCoat = hex(0xB97745)
    static let antler = hex(0x7E4A26)
    static let gingerbread = hex(0xC98552)
    static let skin = hex(0xFFE0C8)
    static let elfGreen = hex(0x3FBF7E)
    static let coal = hex(0x1B2140)
    static let navy = hex(0x27325E)
    static let blush = hex(0xFFB3C7)
    static let icing = hex(0xFFF4DC)
    static let brown = hex(0x7E4A26)
}

/// 共享材质工厂：同一场景最多 ~18 种材质实例，所有节点复用。
final class SC3DMaterials {
    private var cache: [String: SCNMaterial] = [:]

    func matte(_ key: String, _ color: SCNColor, roughness: CGFloat = 0.62, emission: SCNColor? = nil, emissionIntensity: CGFloat = 0.0) -> SCNMaterial {
        if let m = cache[key] { return m }
        let m = SCNMaterial()
        m.name = key
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = roughness
        m.metalness.contents = 0.0
        if let emission {
            m.emission.contents = emission
            m.emission.intensity = emissionIntensity
        }
        cache[key] = m
        return m
    }

    /// 光泽球（彩球 / 蝴蝶结 / 帽尖球）：metalness 0.15、roughness 0.18，轻微 emission。
    func glossy(_ key: String, _ color: SCNColor, roughness: CGFloat = 0.18, metalness: CGFloat = 0.15,
                emission: SCNColor? = nil, emissionIntensity: CGFloat = 0.0) -> SCNMaterial {
        if let m = cache[key] { return m }
        let m = SCNMaterial()
        m.name = key
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = roughness
        m.metalness.contents = metalness
        if let emission {
            m.emission.contents = emission
            m.emission.intensity = emissionIntensity
        }
        cache[key] = m
        return m
    }

    /// 自发光（星星 / 红鼻）：emission 为主要可见光，diffuse 保持本体色。
    func glow(_ key: String, _ color: SCNColor, emission: SCNColor, intensity: CGFloat) -> SCNMaterial {
        if let m = cache[key] { return m }
        let m = SCNMaterial()
        m.name = key
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = 0.35
        m.metalness.contents = 0.0
        m.emission.contents = emission
        m.emission.intensity = intensity
        cache[key] = m
        return m
    }
}

/// 共享几何缓存：球 / 圆柱 / 圆锥 / 盒 / 环 各只创建一次，节点用 scale 或按参数建少量特例。
final class SC3DGeometry {
    static let unitBall: SCNSphere = {
        let g = SCNSphere(radius: 1)
        g.segmentCount = 18
        g.isGeodesic = false
        return g
    }()
    static let softBall: SCNSphere = {
        let g = SCNSphere(radius: 1)
        g.segmentCount = 12
        return g
    }()
    static let unitCylinder: SCNCylinder = {
        let g = SCNCylinder(radius: 1, height: 1)
        g.radialSegmentCount = 18
        g.heightSegmentCount = 1
        return g
    }()
    static let unitCylinderLow: SCNCylinder = {
        let g = SCNCylinder(radius: 1, height: 1)
        g.radialSegmentCount = 10
        g.heightSegmentCount = 1
        return g
    }()
    static let unitBox: SCNBox = {
        let g = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)
        g.chamferSegmentCount = 2
        return g
    }()
    static let unitCone: SCNCone = {
        let g = SCNCone(topRadius: 0, bottomRadius: 1, height: 1)
        g.radialSegmentCount = 26
        g.heightSegmentCount = 1
        return g
    }()
    static let unitCapsule: SCNCapsule = {
        let g = SCNCapsule(capRadius: 0.5, height: 1.5)
        g.radialSegmentCount = 14
        g.heightSegmentCount = 4
        g.capSegmentCount = 4
        return g
    }()
}

/// 节点工厂：所有节点在这里一次性创建（make 阶段），update 阶段只做动画与门控。
@MainActor
final class SC3DBuilder {
    let root = SCNNode()
    let mats = SC3DMaterials()

    func matte(_ key: String, _ color: SCNColor, roughness: CGFloat = 0.62, emission: SCNColor? = nil, emissionIntensity: CGFloat = 0.0) -> SCNMaterial {
        mats.matte(key, color, roughness: roughness, emission: emission, emissionIntensity: emissionIntensity)
    }

    func glossy(_ key: String, _ color: SCNColor, roughness: CGFloat = 0.18, metalness: CGFloat = 0.15, emission: SCNColor? = nil, emissionIntensity: CGFloat = 0.0) -> SCNMaterial {
        mats.glossy(key, color, roughness: roughness, metalness: metalness, emission: emission, emissionIntensity: emissionIntensity)
    }

    func glow(_ key: String, _ color: SCNColor, emission: SCNColor, intensity: CGFloat) -> SCNMaterial {
        mats.glow(key, color, emission: emission, intensity: intensity)
    }

    func node(_ geometry: SCNGeometry?, _ material: SCNMaterial?, name: String? = nil, position: SCNVector3 = SCNVector3Zero) -> SCNNode {
        let n = SCNNode(geometry: geometry)
        if let geometry { geometry.materials = material.map { [$0] } ?? [] }
        n.name = name
        n.position = position
        return n
    }

    /// 共享顶点缓冲：为每个节点复制一份几何外壳并挂上自己的材质（SCNGeometry.copy 共享底层元素）。
    private func materialized(_ base: SCNGeometry, _ m: SCNMaterial) -> SCNGeometry {
        let g = (base.copy() as? SCNGeometry) ?? base
        g.materials = [m]
        return g
    }

    /// 共享单位球：position + 三轴半径 scale。
    func ball(_ m: SCNMaterial, at pos: SCNVector3, r: CGFloat, sy: CGFloat? = nil, name: String? = nil, share: Bool = true) -> SCNNode {
        let n = SCNNode(geometry: materialized(share ? SC3DGeometry.unitBall : SC3DGeometry.softBall, m))
        n.position = pos
        n.scale = SCNVector3(r, sy ?? r, r)
        n.name = name
        return n
    }

    /// 共享单位圆柱：radius / height，可旋转（默认竖直）。
    func cylinder(_ m: SCNMaterial, at pos: SCNVector3, radius: CGFloat, height: CGFloat, euler: SCNVector3 = SCNVector3Zero, low: Bool = false, name: String? = nil) -> SCNNode {
        let n = SCNNode(geometry: materialized(low ? SC3DGeometry.unitCylinderLow : SC3DGeometry.unitCylinder, m))
        n.position = pos
        n.scale = SCNVector3(radius, height, radius)
        n.eulerAngles = euler
        n.name = name
        return n
    }

    /// 共享单位圆锥（底半径 1、高 1、尖顶朝 +Y）。
    func cone(_ m: SCNMaterial, at pos: SCNVector3, bottomRadius: CGFloat, height: CGFloat, topRadius: CGFloat = 0, euler: SCNVector3 = SCNVector3Zero, name: String? = nil) -> SCNNode {
        let n = SCNNode(geometry: materialized(SC3DGeometry.unitCone, m))
        n.position = pos
        // unitCone 的 topRadius = 0；非零顶半径（铃铛）使用按比例的新几何。
        if topRadius > 0 {
            let g = SCNCone(topRadius: topRadius, bottomRadius: bottomRadius, height: height)
            g.radialSegmentCount = 26
            g.heightSegmentCount = 1
            g.materials = [m]
            n.geometry = g
            n.scale = SCNVector3(1, 1, 1)
        } else {
            n.scale = SCNVector3(bottomRadius, height, bottomRadius)
        }
        n.eulerAngles = euler
        n.name = name
        return n
    }

    /// 共享单位盒（无倒角）；用于丝带、糖霜细条、礼帽等小件。
    func box(_ m: SCNMaterial, at pos: SCNVector3, size: SCNVector3, euler: SCNVector3 = SCNVector3Zero, name: String? = nil) -> SCNNode {
        let n = SCNNode(geometry: materialized(SC3DGeometry.unitBox, m))
        n.position = pos
        n.scale = size
        n.eulerAngles = euler
        n.name = name
        return n
    }

    /// 独立倒角礼盒（chamferRadius ≈ 0.06 的圆润边角）。
    func chamferBox(_ m: SCNMaterial, at pos: SCNVector3, size: SCNVector3, chamfer: CGFloat = 0.06, euler: SCNVector3 = SCNVector3Zero, name: String? = nil) -> SCNNode {
        let g = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: chamfer)
        g.chamferSegmentCount = 4
        g.widthSegmentCount = 12
        g.heightSegmentCount = 8
        g.lengthSegmentCount = 12
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = pos
        n.eulerAngles = euler
        n.name = name
        return n
    }

    /// 压扁环（蝴蝶结 / 围巾 / 花环）：ringRadius / pipeRadius，默认 euler 为竖直面。
    func torus(_ m: SCNMaterial, at pos: SCNVector3, ring: CGFloat, pipe: CGFloat, euler: SCNVector3 = SCNVector3(1.5708, 0, 0), name: String? = nil) -> SCNNode {
        let g = SCNTorus(ringRadius: ring, pipeRadius: pipe)
        g.ringSegmentCount = 22
        g.pipeSegmentCount = 8
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = pos
        n.eulerAngles = euler
        n.name = name
        return n
    }

    /// 胶囊（手臂、姜饼人身体、围巾垂端）。缩放以单位胶囊为中心（单位高度 1.5、半径 0.5）。
    func capsule(_ m: SCNMaterial, at pos: SCNVector3, radius: CGFloat, height: CGFloat, euler: SCNVector3 = SCNVector3Zero, name: String? = nil) -> SCNNode {
        let g = SCNCapsule(capRadius: radius, height: height)
        g.radialSegmentCount = 12
        g.heightSegmentCount = 2
        g.capSegmentCount = 4
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = pos
        n.eulerAngles = euler
        n.name = name
        return n
    }

    /// 五角星挤出几何（金色树顶星 / 徽章星）。iOS 用 UIBezierPath，macOS 用 NSBezierPath。
    func starGeometry(outer: CGFloat, inner: CGFloat, depth: CGFloat) -> SCNGeometry? {
        let count = 10
        var points: [CGPoint] = []
        for i in 0..<count {
            let angle = CGFloat(i) * .pi / 5 - .pi / 2
            let r = i % 2 == 0 ? outer : inner
            points.append(CGPoint(x: cos(angle) * r, y: sin(angle) * r))
        }
        #if os(iOS)
        let path = UIBezierPath()
        #else
        let path = NSBezierPath()
        #endif
        path.move(to: points[0])
        for p in points.dropFirst() {
            #if os(iOS)
            path.addLine(to: p)
            #else
            path.line(to: p)
            #endif
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: depth)
        shape.chamferRadius = min(0.035, depth * 0.3)
        shape.chamferMode = .both
        shape.chamferProfile = nil
        return shape
    }

    /// 软边径向渐变圆点（粒子图）：64×64 CGImage；失败返回 nil（粒子仍可用）。
    static func makeSoftParticleImage(size: Int = 48) -> CGImage? {
        let w = size, h = size
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let center = Double(size - 1) / 2.0
        let radius = Double(size) / 2.0
        for y in 0..<h {
            for x in 0..<w {
                let dx = Double(x) - center
                let dy = Double(y) - center
                let d = sqrt(dx * dx + dy * dy) / radius
                let t = max(0.0, min(1.0, d))
                // 平滑软边：中心实、到边缘渐隐为 0。
                let a = pow(1.0 - t, 1.8)
                let i = (y * w + x) * 4
                pixels[i] = UInt8(max(0, min(255, 255 * a)))
                pixels[i + 1] = UInt8(max(0, min(255, 255 * a)))
                pixels[i + 2] = UInt8(max(0, min(255, 255 * a)))
                pixels[i + 3] = UInt8(max(0, min(255, 255 * a)))
            }
        }
        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    func cameraNode(name: String = "camera") -> SCNNode {
        let cam = SCNCamera()
        cam.fieldOfView = 34
        cam.zNear = 0.1
        cam.zFar = 50
        cam.wantsHDR = false
        let n = SCNNode()
        n.name = name
        n.camera = cam
        return n
    }

    /// 让相机看向目标（仅在构建时算一次欧拉角，后续不用约束）。
    static func lookAt(_ node: SCNNode, from position: SCNVector3, to target: SCNVector3) {
        node.position = position
        let dx = target.x - position.x
        let dy = target.y - position.y
        let dz = target.z - position.z
        let horizontal = sqrt(dx * dx + dz * dz)
        guard horizontal > 0.0001 else { return }
        // 相机朝 -Z：绕 X 的俯仰（负值向下看），绕 Y 的偏航。
        let pitch = atan2(dy, horizontal)
        let yaw = atan2(-dx, -dz)
        node.eulerAngles = SCNVector3(pitch, yaw, 0)
    }

    static func p(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNVector3 { SCNVector3(Float(x), Float(y), Float(z)) }
    static func v(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SCNVector3 { SCNVector3(Float(x), Float(y), Float(z)) }
    static func deg(_ d: CGFloat) -> Float { Float(d * .pi / 180) }
}

// MARK: - 首页主视觉 Hero 场景

@MainActor
enum HeroSceneBuilder {
    static func make(showsSnow: Bool) -> SCNScene {
        let scene = SCNScene()
        let sceneRoot = scene.rootNode
        sceneRoot.name = "heroSceneRoot"
        scene.background.contents = SCNColor.clear
        let b = SC3DBuilder()
        let root = b.root
        root.name = "heroRoot"
        sceneRoot.addChildNode(root)

        // 1) 相机轨道：rig（水平）→ camera（俯仰 + 机位）。
        let rig = SCNNode()
        rig.name = "cameraRig"
        let cam = b.cameraNode()
        cam.camera?.fieldOfView = 34
        SC3DBuilder.lookAt(cam, from: SC3DBuilder.p(0, 1.90, 6.9), to: SC3DBuilder.p(0, 1.42, 0))
        rig.addChildNode(cam)
        root.addChildNode(rig)

        // 2) 灯光（3 盏）：环境、方向主光、树顶 omni。
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = SC3DColor.hex(0xBFD4FF)
        ambient.intensity = 550
        let ambientNode = SCNNode()
        ambientNode.name = "ambient"
        ambientNode.light = ambient
        root.addChildNode(ambientNode)

        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.color = SC3DColor.hex(0xFFF2DC)
        keyLight.intensity = 900
        keyLight.castsShadow = true
        keyLight.shadowRadius = 6
        keyLight.shadowMapSize = CGSize(width: 1024, height: 1024)
        keyLight.shadowColor = SCNColor(white: 0.08, alpha: 0.42)
        keyLight.shadowSampleCount = 8
        keyLight.shadowBias = 2.0
        keyLight.orthographicScale = 4.2
        let keyNode = SCNNode()
        keyNode.name = "key"
        keyNode.light = keyLight
        keyNode.position = SC3DBuilder.p(0, 5.5, 5.0)
        // 让平行光从左上照向中央（方向向量 (-0.4,-1.0,-0.6)）。
        keyNode.eulerAngles = SCNVector3(SC3DBuilder.deg(-62), SC3DBuilder.deg(-32), 0)
        root.addChildNode(keyNode)

        let omni = SCNLight()
        omni.type = .omni
        omni.color = SC3DColor.hex(0xFFC45E)
        omni.intensity = 260
        omni.attenuationStartDistance = 0.4
        omni.attenuationEndDistance = 3.6
        omni.attenuationFalloffExponent = 2
        let omniNode = SCNNode()
        omniNode.name = "omni"
        omniNode.light = omni
        omniNode.position = SC3DBuilder.p(0.15, 3.45, 0.95)
        root.addChildNode(omniNode)

        // 3) 雪地：3 个压扁雪丘（前白、后淡蓝），加 2 个小雪堆。
        let snowMoundMat = b.matte("snowMound", SC3DColor.snowCream, roughness: 0.85)
        let snowBlueMat = b.matte("snowBlue", SC3DColor.frostBlue, roughness: 0.9)
        root.addChildNode(b.ball(snowBlueMat, at: SC3DBuilder.p(0.4, -0.60, -1.8), r: 4.4, sy: 0.28))
        root.addChildNode(b.ball(snowMoundMat, at: SC3DBuilder.p(0, -0.66, 0.2), r: 4.2, sy: 0.22))
        root.addChildNode(b.ball(snowMoundMat, at: SC3DBuilder.p(-0.2, -0.46, 1.6), r: 3.0, sy: 0.15))
        root.addChildNode(b.ball(snowBlueMat, at: SC3DBuilder.p(-2.6, -0.30, 1.2), r: 0.55, sy: 0.42))
        root.addChildNode(b.ball(snowMoundMat, at: SC3DBuilder.p(2.7, -0.36, 1.0), r: 0.45, sy: 0.36))

        // 4) 圣诞树：树干 + 4 层松针圆锥 + 雪帽 + 彩球 + 树顶星。
        let tree = SCNNode()
        tree.name = "tree"
        tree.position = SC3DBuilder.p(-0.35, 0.05, -0.35)
        root.addChildNode(tree)
        let trunkMat = b.matte("trunk", SC3DColor.trunk, roughness: 0.72)
        tree.addChildNode(b.cylinder(trunkMat, at: SC3DBuilder.p(0, 0.225, 0), radius: 0.16, height: 0.45))

        // 层：(底半径, 高, 中心 y, 材质, 旋转)
        let pineTop = b.matte("pineTop", SC3DColor.pineTop, roughness: 0.55)
        let pineMid = b.matte("pineMid", SC3DColor.pineMid, roughness: 0.55)
        let pineLow = b.matte("pineLow", SC3DColor.hex(0x27A064), roughness: 0.55)
        let pineDeep = b.matte("pineDeep", SC3DColor.pineDeep, roughness: 0.55)
        let tiers: [(CGFloat, CGFloat, CGFloat, SCNMaterial, CGFloat)] = [
            (1.15, 1.10, 1.05, pineDeep, 0),
            (0.92, 0.95, 1.55, pineLow, 15),
            (0.68, 0.82, 2.02, pineMid, 30),
            (0.42, 0.68, 2.45, pineTop, 45)
        ]
        let snowCapMat = b.matte("snowCap", SC3DColor.snowWhite, roughness: 0.8)
        for (i, t) in tiers.enumerated() {
            let (br, h, cy, mat, rot) = t
            let tier = b.cone(mat, at: SC3DBuilder.p(0, cy, 0), bottomRadius: br, height: h, euler: SCNVector3(0, SC3DBuilder.deg(rot), 0))
            tier.name = "pineTier\(i)"
            tree.addChildNode(tier)
            // 雪帽：每层顶端的压扁白球（略外溢，像积在松枝上的奶油雪）。
            let capY = cy + h * 0.5 - 0.02
            let cap = b.ball(snowCapMat, at: SC3DBuilder.p(0, capY - 0.01, 0), r: br * 0.21, sy: 0.10)
            cap.name = "snowCap\(i)"
            tree.addChildNode(cap)
            // 雪檐：层底外沿一圈更薄的雪边（小压扁球），让每层都有「落雪」。
            let brim = b.ball(snowCapMat, at: SC3DBuilder.p(0, cy - h * 0.5 + 0.085, 0), r: br * 0.62, sy: 0.038)
            brim.name = "snowBrim\(i)"
            tree.addChildNode(brim)
        }

        // 彩球：14 个，挂在各层锥面外沿（红 4 / 金 4 / 蓝 3 / 粉 3），每球按层级与角度定位。
        let ballColors: [(String, SCNColor, SCNColor, CGFloat)] = [
            ("ballRed", SC3DColor.candyRed, SC3DColor.hex(0xFF8A9E), 0.12),
            ("ballGold", SC3DColor.gold, SC3DColor.hex(0xFFE08A), 0.10),
            ("ballBlue", SC3DColor.skyBlue, SC3DColor.hex(0xBFE9FF), 0.12),
            ("ballPink", SC3DColor.pink, SC3DColor.hex(0xFFC2E0), 0.10)
        ]
        let ballMats = ballColors.map { b.glossy($0.0, $0.1, roughness: 0.18, metalness: 0.15, emission: $0.2, emissionIntensity: $0.3) }
        // (颜色索引, 层索引, 角度°, 半径系数)
        let ballSpecs: [(Int, Int, CGFloat, CGFloat)] = [
            (0, 0, 20, 0.92), (1, 0, 95, 0.92), (2, 0, 170, 0.92), (3, 0, 250, 0.92), (0, 0, 320, 0.92),
            (1, 1, 50, 0.90), (0, 1, 140, 0.90), (3, 1, 215, 0.90), (2, 1, 300, 0.90),
            (1, 2, 30, 0.88), (0, 2, 130, 0.88), (2, 2, 250, 0.88),
            (3, 3, 80, 0.86), (1, 3, 280, 0.86)
        ]
        for (i, spec) in ballSpecs.enumerated() {
            let (ci, tierIndex, angleDeg, rf) = spec
            let tier = tiers[tierIndex]
            let br = tier.0, h = tier.1, cy = tier.2
            // 在锥面 60% 高度处取半径。
            let y = cy - h * 0.5 + h * 0.36
            let radius = br * (1 - 0.36) * rf + 0.035
            let a = angleDeg * .pi / 180
            let size: CGFloat = [0.105, 0.09, 0.115, 0.085, 0.095][i % 5]
            let node = b.ball(ballMats[ci], at: SC3DBuilder.p(cos(a) * radius, y, sin(a) * radius), r: size, name: "ball")
            node.name = "ball"
            tree.addChildNode(node)
        }

        // 树顶星：SCNShape 五角星挤出 + 金色自发光 + 光晕球。
        let starRoot = SCNNode()
        starRoot.name = "starRoot"
        starRoot.position = SC3DBuilder.p(0, 3.06, 0)
        tree.addChildNode(starRoot)
        let starMat = b.glow("starMat", SC3DColor.hex(0xFFC23A), emission: SC3DColor.hex(0xFF9A1F), intensity: 0.22)
        if let starGeo = b.starGeometry(outer: 0.36, inner: 0.165, depth: 0.13) {
            starGeo.materials = [starMat]
            let star = SCNNode(geometry: starGeo)
            star.name = "star"
            star.position = SCNVector3(0, 0, -0.06)
            starRoot.addChildNode(star)
        }
        // 5) 礼物盒（5 个）：红、薄荷、金、粉、紫；十字丝带 + 蝴蝶结。
        addGifts(to: root, b: b)

        // 6) 雪人（树左）、驯鹿（左前）、姜饼人（右前）、小精灵（右后）。
        addSnowman(to: root, b: b, at: SC3DBuilder.p(-1.86, 0.0, 0.35))
        addReindeer(to: root, b: b, at: SC3DBuilder.p(-1.32, 0.02, 1.40))
        addGingerbread(to: root, b: b, at: SC3DBuilder.p(1.78, 0.02, 1.28))
        addElf(to: root, b: b, at: SC3DBuilder.p(1.42, 0.02, -0.95))

        // 7) 飘雪粒子：覆盖顶部视域的软圆粒子（birthRate 由协调器按门控设置）。
        if showsSnow {
            let emitter = SCNNode()
            emitter.name = "snow"
            emitter.position = SC3DBuilder.p(0, 3.6, 0.4)
            let ps = SCNParticleSystem()
            ps.birthRate = 24
            ps.particleLifeSpan = 4.8
            ps.particleLifeSpanVariation = 1.2
            ps.birthRateVariation = 4
            ps.emissionDuration = 1
            ps.idleDuration = 0
            ps.loops = true
            ps.warmupDuration = 1.2
            let box = SCNBox(width: 13, height: 0.25, length: 5, chamferRadius: 0)
            box.materials = []
            ps.emitterShape = box
            ps.birthLocation = .volume
            ps.birthDirection = .constant
            ps.emittingDirection = SCNVector3(0, -1, 0)
            ps.spreadingAngle = 20
            ps.particleVelocity = 1.0
            ps.particleVelocityVariation = 0.3
            ps.acceleration = SCNVector3(0.08, -0.45, 0)
            ps.particleSize = 0.06
            ps.particleSizeVariation = 0.03
            ps.particleColor = SCNColor.white
            ps.particleColorVariation = SCNVector4(0, 0, 0, 0.25)
            ps.blendMode = .alpha
            ps.orientationMode = .billboardScreenAligned
            ps.isAffectedByGravity = false
            ps.isLightingEnabled = false
            ps.particleImage = SC3DBuilder.makeSoftParticleImage(size: 48)
            ps.sortingMode = .none
            emitter.addParticleSystem(ps)
            root.addChildNode(emitter)
        }
        return scene
    }


    /// 把一个「小部件组合」压平成单个几何节点（flattenedClone 把子树里同材质的几何合并），
    /// 既保留造型又大幅降低 SCNNode 数量（v2 规范：Hero ≤120 节点）。
    static func flattened(_ group: SCNNode, name: String, at pos: SCNVector3, euler: SCNVector3 = SCNVector3Zero) -> SCNNode {
        let flat = group.flattenedClone()
        flat.name = name
        flat.position = pos
        flat.eulerAngles = euler
        return flat
    }

    // MARK: 礼物盒

    static func addGifts(to root: SCNNode, b: SC3DBuilder) {
        // (颜色材质 key/色, 位置, 尺寸(w,h,l), y 旋转, 丝带色)
        let specs: [(String, SCNColor, SCNVector3, SCNVector3, CGFloat, String)] = [
            ("giftRed", SC3DColor.candyRedDeep, SC3DBuilder.p(1.10, 0.27, 0.50), SC3DBuilder.v(0.62, 0.55, 0.62), 8, "ribbonGold"),
            ("giftMint", SC3DColor.mint, SC3DBuilder.p(-1.05, 0.21, 0.90), SC3DBuilder.v(0.50, 0.42, 0.50), -10, "ribbonWhite"),
            ("giftGold", SC3DColor.gold, SC3DBuilder.p(0.92, 0.18, -0.42), SC3DBuilder.v(0.42, 0.36, 0.42), 14, "ribbonRed"),
            ("giftPink", SC3DColor.pink, SC3DBuilder.p(-1.48, 0.16, 0.02), SC3DBuilder.v(0.34, 0.32, 0.34), -16, "ribbonWhite"),
            ("giftViolet", SC3DColor.lavender, SC3DBuilder.p(1.66, 0.14, 0.74), SC3DBuilder.v(0.30, 0.28, 0.30), 20, "ribbonGold")
        ]
        let ribbonMats: [String: SCNMaterial] = [
            "ribbonGold": b.glossy("ribbonGold", SC3DColor.goldSoft, roughness: 0.3, metalness: 0.3),
            "ribbonWhite": b.glossy("ribbonWhite", SC3DColor.icing, roughness: 0.4, metalness: 0.05),
            "ribbonRed": b.glossy("ribbonRed", SC3DColor.candyRedDeep, roughness: 0.3, metalness: 0.15)
        ]
        for (idx, spec) in specs.enumerated() {
            let (key, color, pos, size, rotDeg, ribbonKey) = spec
            let mat = b.matte(key, color, roughness: 0.42)
            let ribbon = ribbonMats[ribbonKey] ?? ribbonMats["ribbonGold"]!
            let gift = SCNNode()
            gift.name = "gift"
            gift.position = pos
            gift.eulerAngles = SCNVector3(0, SC3DBuilder.deg(rotDeg), 0)
            root.addChildNode(gift)
            let parts = SCNNode()
            parts.name = "giftParts\(idx)"

            let w = CGFloat(size.x), h = CGFloat(size.y), l = CGFloat(size.z)
            let body = b.chamferBox(mat, at: SCNVector3Zero, size: size, chamfer: 0.06)
            body.name = "giftBody\(idx)"
            parts.addChildNode(body)
            // 盒盖：略大于盒身（0.04 外扩），像真的可以掀开。
            let lid = b.chamferBox(mat, at: SCNVector3(0, Float(h * 0.5 - 0.035), 0), size: SCNVector3(Float(w + 0.04), 0.075, Float(l + 0.04)), chamfer: 0.03)
            lid.name = "giftLid\(idx)"
            parts.addChildNode(lid)
            // 十字丝带：两条薄板（竖直一圈 + 另一方向一圈，各由顶部/侧面可见的薄盒构成）。
            let t: CGFloat = 0.042
            let bandVSize: SCNVector3 = SC3DBuilder.v(w + 0.075, h + 0.075, t)
            let bandV = b.box(ribbon, at: SCNVector3Zero, size: bandVSize)
            parts.addChildNode(bandV)
            let bandHSize: SCNVector3 = SC3DBuilder.v(t, h + 0.075, l + 0.075)
            let bandH = b.box(ribbon, at: SCNVector3Zero, size: bandHSize)
            parts.addChildNode(bandH)
            // 蝴蝶结：两个压扁的环 + 中心结。
            let bowY = h * 0.5 + 0.06
            let loopL = b.torus(ribbon, at: SCNVector3(-0.085, bowY, 0), ring: 0.075, pipe: 0.032, euler: SCNVector3(0.5, 0, 0.45))
            let loopR = b.torus(ribbon, at: SCNVector3(0.085, bowY, 0), ring: 0.075, pipe: 0.032, euler: SCNVector3(0.5, 0, -0.45))
            parts.addChildNode(loopL)
            parts.addChildNode(loopR)
            let knot = b.ball(ribbon, at: SCNVector3(0, bowY + 0.015, 0), r: 0.042)
            parts.addChildNode(knot)
            gift.addChildNode(HeroSceneBuilder.flattened(parts, name: "giftMesh\(idx)", at: SCNVector3Zero))
        }
    }

    // MARK: 雪人

    static func addSnowman(to root: SCNNode, b: SC3DBuilder, at pos: SCNVector3) {
        let snow = b.matte("snowmanBody", SC3DColor.snowWhite, roughness: 0.8, emission: SC3DColor.hex(0xEAF4FF), emissionIntensity: 0.05)
        let coal = b.glossy("coal", SC3DColor.coal, roughness: 0.25, metalness: 0.1)
        let carrot = b.matte("carrot", SC3DColor.carrot, roughness: 0.45, emission: SC3DColor.hex(0xFF8A3D), emissionIntensity: 0.05)
        let scarf = b.matte("scarfRed", SC3DColor.candyRedDeep, roughness: 0.6)
        let hatMat = b.matte("hatNavy", SC3DColor.navy, roughness: 0.55)
        let branch = b.matte("branch", SC3DColor.brown, roughness: 0.75)
        let blush = b.matte("blushPink", SC3DColor.blush, roughness: 0.7)

        let man = SCNNode()
        man.name = "snowmanParts"

        // 三个白球（底 r0.34 y0.30、中 r0.24 y0.72、头 r0.17 y1.06）。
        man.addChildNode(b.ball(snow, at: SC3DBuilder.p(0, 0.30, 0), r: 0.34))
        man.addChildNode(b.ball(snow, at: SC3DBuilder.p(0, 0.70, 0), r: 0.245))
        man.addChildNode(b.ball(snow, at: SC3DBuilder.p(0, 1.05, 0), r: 0.175))

        // 眼睛（黑球 r0.024）与腮红。
        man.addChildNode(b.ball(coal, at: SC3DBuilder.p(-0.062, 1.095, 0.152), r: 0.026))
        man.addChildNode(b.ball(coal, at: SC3DBuilder.p(0.062, 1.095, 0.152), r: 0.026))
        man.addChildNode(b.ball(blush, at: SC3DBuilder.p(-0.105, 1.045, 0.125), r: 0.034, sy: 0.026))
        man.addChildNode(b.ball(blush, at: SC3DBuilder.p(0.105, 1.045, 0.125), r: 0.034, sy: 0.026))

        // 胡萝卜鼻：圆锥朝 +z 略偏右。
        let nose = b.cone(carrot, at: SC3DBuilder.p(0.01, 1.06, 0.235), bottomRadius: 0.042, height: 0.17, euler: SCNVector3(SC3DBuilder.deg(90), 0, SC3DBuilder.deg(-8)))
        man.addChildNode(nose)

        // 纽扣 3 颗（中球正面）。
        for (i, y) in [CGFloat(0.62), 0.72, 0.82].enumerated() {
            let z = sqrt(max(0.0, 0.245 * 0.245 - pow(abs(y - 0.70), 2)))
            man.addChildNode(b.ball(coal, at: SC3DBuilder.p(0, y, z + 0.006), r: 0.028))
            _ = i
        }

        // 红围巾：环 + 垂下的胶囊端。
        man.addChildNode(b.torus(scarf, at: SC3DBuilder.p(0, 0.90, 0), ring: 0.185, pipe: 0.048))
        man.addChildNode(b.capsule(scarf, at: SC3DBuilder.p(0.135, 0.74, 0.145), radius: 0.045, height: 0.30, euler: SCNVector3(SC3DBuilder.deg(12), 0, SC3DBuilder.deg(-18))))

        // 深蓝礼帽：帽檐 + 帽筒 + 红色帽带。
        man.addChildNode(b.cylinder(hatMat, at: SC3DBuilder.p(0, 1.20, 0), radius: 0.185, height: 0.03))
        man.addChildNode(b.cylinder(hatMat, at: SC3DBuilder.p(0, 1.30, 0), radius: 0.135, height: 0.19))
        man.addChildNode(b.torus(scarf, at: SC3DBuilder.p(0, 1.235, 0), ring: 0.137, pipe: 0.018, euler: SCNVector3Zero))

        // 树枝手臂 2 根（胶囊，向外上方）。
        man.addChildNode(b.capsule(branch, at: SC3DBuilder.p(-0.36, 0.80, 0), radius: 0.028, height: 0.40, euler: SCNVector3(0, 0, SC3DBuilder.deg(-58))))
        man.addChildNode(b.capsule(branch, at: SC3DBuilder.p(0.36, 0.80, 0), radius: 0.028, height: 0.40, euler: SCNVector3(0, 0, SC3DBuilder.deg(58))))
        // 小枝杈。
        man.addChildNode(b.capsule(branch, at: SC3DBuilder.p(-0.50, 0.93, 0), radius: 0.02, height: 0.18, euler: SCNVector3(0, 0, SC3DBuilder.deg(-20))))
        man.addChildNode(b.capsule(branch, at: SC3DBuilder.p(0.50, 0.93, 0), radius: 0.02, height: 0.18, euler: SCNVector3(0, 0, SC3DBuilder.deg(20))))
        root.addChildNode(flattened(man, name: "snowman", at: pos, euler: SCNVector3(0, SC3DBuilder.deg(18), 0)))
    }

    // MARK: 驯鹿（鲁道夫）

    static func addReindeer(to root: SCNNode, b: SC3DBuilder, at pos: SCNVector3) {
        let coat = b.matte("reindeerCoat", SC3DColor.reindeerCoat, roughness: 0.68)
        let cream = b.matte("reindeerCream", SC3DColor.icing, roughness: 0.7)
        let antler = b.matte("antler", SC3DColor.antler, roughness: 0.7)
        let noseMat = b.glow("rudolphNose", SC3DColor.rudolphNose, emission: SC3DColor.rudolphGlow, intensity: 0.6)
        let coal = b.glossy("coal", SC3DColor.coal, roughness: 0.25, metalness: 0.1)
        let mint = b.matte("mintScarf", SC3DColor.mint, roughness: 0.6)
        let blush = b.matte("blushPink", SC3DColor.blush, roughness: 0.7)

        let deer = SCNNode()
        deer.name = "reindeerParts"

        // 身体（坐姿圆团）+ 肚皮 + 前腿。
        deer.addChildNode(b.ball(coat, at: SC3DBuilder.p(0, 0.26, 0), r: 0.28, sy: 0.26))
        deer.addChildNode(b.ball(cream, at: SC3DBuilder.p(0, 0.24, 0.13), r: 0.17, sy: 0.16))
        deer.addChildNode(b.capsule(coat, at: SC3DBuilder.p(-0.12, 0.09, 0.24), radius: 0.075, height: 0.20, euler: SCNVector3(SC3DBuilder.deg(80), 0, 0)))
        deer.addChildNode(b.capsule(coat, at: SC3DBuilder.p(0.12, 0.09, 0.24), radius: 0.075, height: 0.20, euler: SCNVector3(SC3DBuilder.deg(80), 0, 0)))
        // 头 r0.17（y 0.62）。
        deer.addChildNode(b.ball(coat, at: SC3DBuilder.p(0, 0.63, 0.03), r: 0.17))
        // 耳朵 2 片压扁球。
        deer.addChildNode(b.ball(coat, at: SC3DBuilder.p(-0.155, 0.74, 0.0), r: 0.075, sy: 0.10))
        deer.addChildNode(b.ball(coat, at: SC3DBuilder.p(0.155, 0.74, 0.0), r: 0.075, sy: 0.10))
        // 眼睛 + 腮红。
        deer.addChildNode(b.ball(coal, at: SC3DBuilder.p(-0.068, 0.675, 0.155), r: 0.026))
        deer.addChildNode(b.ball(coal, at: SC3DBuilder.p(0.068, 0.675, 0.155), r: 0.026))
        deer.addChildNode(b.ball(blush, at: SC3DBuilder.p(-0.115, 0.605, 0.125), r: 0.036, sy: 0.028))
        deer.addChildNode(b.ball(blush, at: SC3DBuilder.p(0.115, 0.605, 0.125), r: 0.036, sy: 0.028))
        // 鲁道夫红鼻：r0.06 自发光 + 小光晕。
        deer.addChildNode(b.ball(noseMat, at: SC3DBuilder.p(0, 0.60, 0.195), r: 0.062))
        // 鹿角：每侧 2 段（主干 + 分叉）。
        for s in [CGFloat(-1), 1] {
            deer.addChildNode(b.cylinder(antler, at: SC3DBuilder.p(s * 0.085, 0.845, 0.0), radius: 0.022, height: 0.22, euler: SCNVector3(0, 0, SC3DBuilder.deg(-s * 16)), low: true))
            deer.addChildNode(b.cylinder(antler, at: SC3DBuilder.p(s * 0.135, 0.93, 0.0), radius: 0.018, height: 0.14, euler: SCNVector3(0, 0, SC3DBuilder.deg(-s * 52)), low: true))
            deer.addChildNode(b.cylinder(antler, at: SC3DBuilder.p(s * 0.085, 0.955, 0.0), radius: 0.016, height: 0.10, euler: SCNVector3(0, 0, SC3DBuilder.deg(s * 38)), low: true))
        }
        // 薄荷围巾。
        deer.addChildNode(b.torus(mint, at: SC3DBuilder.p(0, 0.48, 0.02), ring: 0.165, pipe: 0.04))
        deer.addChildNode(b.capsule(mint, at: SC3DBuilder.p(0.15, 0.38, 0.13), radius: 0.038, height: 0.20, euler: SCNVector3(SC3DBuilder.deg(10), 0, SC3DBuilder.deg(-22))))
        root.addChildNode(flattened(deer, name: "reindeer", at: pos, euler: SCNVector3(0, SC3DBuilder.deg(-14), 0)))
    }

    // MARK: 姜饼人

    static func addGingerbread(to root: SCNNode, b: SC3DBuilder, at pos: SCNVector3) {
        let dough = b.matte("gingerbread", SC3DColor.gingerbread, roughness: 0.72)
        let icing = b.matte("icing", SC3DColor.icing, roughness: 0.55)
        let bowRed = b.matte("bowRed", SC3DColor.candyRedDeep, roughness: 0.5)
        let coal = b.glossy("coal", SC3DColor.coal, roughness: 0.25, metalness: 0.1)
        let blush = b.matte("blushPink", SC3DColor.blush, roughness: 0.7)

        let man = SCNNode()
        man.name = "gingerbreadParts"

        // 身体（胶囊竖直）+ 头（球）+ 四肢（胶囊斜向）。
        man.addChildNode(b.capsule(dough, at: SC3DBuilder.p(0, 0.36, 0), radius: 0.155, height: 0.46))
        man.addChildNode(b.ball(dough, at: SC3DBuilder.p(0, 0.68, 0), r: 0.165))
        // 手臂：从肩向两侧斜下。
        man.addChildNode(b.capsule(dough, at: SC3DBuilder.p(-0.24, 0.44, 0), radius: 0.07, height: 0.34, euler: SCNVector3(0, 0, SC3DBuilder.deg(-62))))
        man.addChildNode(b.capsule(dough, at: SC3DBuilder.p(0.24, 0.44, 0), radius: 0.07, height: 0.34, euler: SCNVector3(0, 0, SC3DBuilder.deg(62))))
        // 腿。
        man.addChildNode(b.capsule(dough, at: SC3DBuilder.p(-0.11, 0.08, 0), radius: 0.075, height: 0.26, euler: SCNVector3(0, 0, SC3DBuilder.deg(14))))
        man.addChildNode(b.capsule(dough, at: SC3DBuilder.p(0.11, 0.08, 0), radius: 0.075, height: 0.26, euler: SCNVector3(0, 0, SC3DBuilder.deg(-14))))
        // 眼睛 + 腮红 + 微笑糖霜。
        man.addChildNode(b.ball(coal, at: SC3DBuilder.p(-0.06, 0.705, 0.15), r: 0.026))
        man.addChildNode(b.ball(coal, at: SC3DBuilder.p(0.06, 0.705, 0.15), r: 0.026))
        man.addChildNode(b.ball(blush, at: SC3DBuilder.p(-0.105, 0.655, 0.125), r: 0.036, sy: 0.026))
        man.addChildNode(b.ball(blush, at: SC3DBuilder.p(0.105, 0.655, 0.125), r: 0.036, sy: 0.026))
        // 微笑：三段细糖霜（中间水平、两侧上扬）。
        man.addChildNode(b.box(icing, at: SC3DBuilder.p(0, 0.635, 0.16), size: SC3DBuilder.v(0.065, 0.018, 0.022)))
        man.addChildNode(b.box(icing, at: SC3DBuilder.p(-0.05, 0.645, 0.157), size: SC3DBuilder.v(0.045, 0.018, 0.022), euler: SCNVector3(0, 0, SC3DBuilder.deg(28))))
        man.addChildNode(b.box(icing, at: SC3DBuilder.p(0.05, 0.645, 0.157), size: SC3DBuilder.v(0.045, 0.018, 0.022), euler: SCNVector3(0, 0, SC3DBuilder.deg(-28))))
        // 领结：两小环 + 中心球。
        man.addChildNode(b.torus(bowRed, at: SC3DBuilder.p(-0.05, 0.545, 0.15), ring: 0.045, pipe: 0.022, euler: SCNVector3(0, 0, SC3DBuilder.deg(20))))
        man.addChildNode(b.torus(bowRed, at: SC3DBuilder.p(0.05, 0.545, 0.15), ring: 0.045, pipe: 0.022, euler: SCNVector3(0, 0, SC3DBuilder.deg(-20))))
        man.addChildNode(b.ball(bowRed, at: SC3DBuilder.p(0, 0.545, 0.165), r: 0.035))
        // 纽扣 2 颗 + 袖口糖霜。
        man.addChildNode(b.ball(icing, at: SC3DBuilder.p(0, 0.47, 0.145), r: 0.03))
        man.addChildNode(b.ball(icing, at: SC3DBuilder.p(0, 0.40, 0.15), r: 0.03))
        man.addChildNode(b.box(icing, at: SC3DBuilder.p(-0.35, 0.37, 0.0), size: SC3DBuilder.v(0.03, 0.11, 0.11), euler: SCNVector3(0, 0, SC3DBuilder.deg(-62))))
        man.addChildNode(b.box(icing, at: SC3DBuilder.p(0.35, 0.37, 0.0), size: SC3DBuilder.v(0.03, 0.11, 0.11), euler: SCNVector3(0, 0, SC3DBuilder.deg(62))))
        root.addChildNode(flattened(man, name: "gingerbread", at: pos, euler: SCNVector3(0, SC3DBuilder.deg(-22), 0)))
    }

    // MARK: 小精灵（右后，只露上半身）

    static func addElf(to root: SCNNode, b: SC3DBuilder, at pos: SCNVector3) {
        let skin = b.matte("elfSkin", SC3DColor.skin, roughness: 0.6)
        let green = b.matte("elfGreen", SC3DColor.elfGreen, roughness: 0.55)
        let gold = b.glossy("elfGold", SC3DColor.gold, roughness: 0.25, metalness: 0.3)
        let coal = b.glossy("coal", SC3DColor.coal, roughness: 0.25, metalness: 0.1)
        let blush = b.matte("blushPink", SC3DColor.blush, roughness: 0.7)
        let icing = b.matte("icing", SC3DColor.icing, roughness: 0.55)

        let elf = SCNNode()
        elf.name = "elfParts"

        // 身体（绿色圆锥，被雪遮住下半）+ 头 r0.14 + 尖帽 + 帽尖金球 + 耳朵 + 腮红 + 围巾。
        elf.addChildNode(b.cone(green, at: SC3DBuilder.p(0, 0.20, 0), bottomRadius: 0.22, height: 0.42))
        elf.addChildNode(b.ball(skin, at: SC3DBuilder.p(0, 0.50, 0), r: 0.145))
        // 尖帽：底半径 0.17、高 0.40（尖端 y≈0.92），微微倾斜。
        elf.addChildNode(b.cone(green, at: SC3DBuilder.p(0.02, 0.735, 0), bottomRadius: 0.17, height: 0.40, euler: SCNVector3(0, 0, SC3DBuilder.deg(-12))))
        elf.addChildNode(b.ball(gold, at: SC3DBuilder.p(0.065, 0.935, 0), r: 0.048))
        // 耳朵 2 片尖扁球。
        elf.addChildNode(b.ball(skin, at: SC3DBuilder.p(-0.155, 0.52, 0.0), r: 0.055, sy: 0.085))
        elf.addChildNode(b.ball(skin, at: SC3DBuilder.p(0.155, 0.52, 0.0), r: 0.055, sy: 0.085))
        // 眼睛 + 腮红 + 小嘴。
        elf.addChildNode(b.ball(coal, at: SC3DBuilder.p(-0.055, 0.525, 0.132), r: 0.024))
        elf.addChildNode(b.ball(coal, at: SC3DBuilder.p(0.055, 0.525, 0.132), r: 0.024))
        elf.addChildNode(b.ball(blush, at: SC3DBuilder.p(-0.095, 0.475, 0.105), r: 0.034, sy: 0.026))
        elf.addChildNode(b.ball(blush, at: SC3DBuilder.p(0.095, 0.475, 0.105), r: 0.034, sy: 0.026))
        elf.addChildNode(b.ball(icing, at: SC3DBuilder.p(0, 0.455, 0.135), r: 0.03, sy: 0.02))
        // 帽檐白边。
        elf.addChildNode(b.torus(icing, at: SC3DBuilder.p(0, 0.615, 0), ring: 0.165, pipe: 0.028, euler: SCNVector3(1.5708 + SC3DBuilder.deg(-12), 0, 0)))
        root.addChildNode(flattened(elf, name: "elf", at: pos, euler: SCNVector3(0, SC3DBuilder.deg(20), 0)))
    }
}

// MARK: - 结算礼物徽章 Badge 场景（约 120×120pt，≤35 节点，2 灯，无粒子）

@MainActor
enum BadgeSceneBuilder {
    static func make() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = SCNColor.clear
        let b = SC3DBuilder()
        let root = b.root
        root.name = "badgeRoot"
        scene.rootNode.addChildNode(root)

        // 相机 fov 32，(0, 0.9, 3.4) 看向 (0, 0.45, 0)。
        let rig = SCNNode()
        rig.name = "cameraRig"
        let cam = b.cameraNode()
        cam.camera?.fieldOfView = 32
        cam.camera?.zFar = 30
        SC3DBuilder.lookAt(cam, from: SC3DBuilder.p(0, 1.05, 4.3), to: SC3DBuilder.p(0, 0.42, 0))
        rig.addChildNode(cam)
        root.addChildNode(rig)

        // 2 灯：暖环境 + 左上方向主光。
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = SC3DColor.hex(0xFFF0DC)
        ambient.intensity = 700
        let aNode = SCNNode()
        aNode.name = "ambient"
        aNode.light = ambient
        root.addChildNode(aNode)

        let key = SCNLight()
        key.type = .directional
        key.color = SC3DColor.hex(0xFFF6E8)
        key.intensity = 850
        let kNode = SCNNode()
        kNode.name = "key"
        kNode.light = key
        kNode.eulerAngles = SCNVector3(SC3DBuilder.deg(-40), SC3DBuilder.deg(-30), 0)
        root.addChildNode(kNode)

        // 雪堆底座（两团压扁雪球）。
        let snowMat = b.matte("snowMound", SC3DColor.snowCream, roughness: 0.85)
        let snowBlue = b.matte("snowBlue", SC3DColor.frostBlue, roughness: 0.9)
        root.addChildNode(b.ball(snowBlue, at: SC3DBuilder.p(0.0, -0.54, -0.55), r: 1.62, sy: 0.26))
        root.addChildNode(b.ball(snowMat, at: SC3DBuilder.p(-0.05, -0.42, 0.25), r: 1.20, sy: 0.26))

        // 礼物盒组（红盒 + 金丝带 + 蝴蝶结），以盒底为轴心旋转。
        let gift = SCNNode()
        gift.name = "gift"
        gift.position = SC3DBuilder.p(0, 0.0, 0.12)
        root.addChildNode(gift)
        let red = b.matte("badgeRed", SC3DColor.hex(0xE8365C), roughness: 0.36)
        let ribbon = b.glossy("ribbonGold", SC3DColor.goldSoft, roughness: 0.3, metalness: 0.3)
        let w: CGFloat = 0.70, h: CGFloat = 0.60, l: CGFloat = 0.70
        gift.addChildNode(b.chamferBox(red, at: SCNVector3Zero, size: SC3DBuilder.v(w, h, l), chamfer: 0.075))
        gift.addChildNode(b.chamferBox(red, at: SCNVector3(0, h * 0.5 - 0.045, 0), size: SC3DBuilder.v(w + 0.06, 0.10, l + 0.06), chamfer: 0.04))
        let t: CGFloat = 0.058
        gift.addChildNode(b.box(ribbon, at: SCNVector3Zero, size: SC3DBuilder.v(w + 0.095, h + 0.095, t)))
        gift.addChildNode(b.box(ribbon, at: SCNVector3Zero, size: SC3DBuilder.v(t, h + 0.095, l + 0.095)))
        // 蝴蝶结：四个环 + 中心结 + 两条飘带。
        let bowY = h * 0.5 + 0.09
        gift.addChildNode(b.torus(ribbon, at: SCNVector3(-0.115, bowY, 0), ring: 0.10, pipe: 0.042, euler: SCNVector3(0.55, 0, 0.42)))
        gift.addChildNode(b.torus(ribbon, at: SCNVector3(0.115, bowY, 0), ring: 0.10, pipe: 0.042, euler: SCNVector3(0.55, 0, -0.42)))
        gift.addChildNode(b.torus(ribbon, at: SCNVector3(-0.09, bowY + 0.01, 0.02), ring: 0.075, pipe: 0.034, euler: SCNVector3(0.75, 0, 0.55)))
        gift.addChildNode(b.torus(ribbon, at: SCNVector3(0.09, bowY + 0.01, 0.02), ring: 0.075, pipe: 0.034, euler: SCNVector3(0.75, 0, -0.55)))
        gift.addChildNode(b.ball(ribbon, at: SCNVector3(0, bowY + 0.02, 0), r: 0.065))
        gift.addChildNode(b.capsule(ribbon, at: SCNVector3(-0.10, bowY - 0.16, 0.30), radius: 0.034, height: 0.24, euler: SCNVector3(SC3DBuilder.deg(18), 0, SC3DBuilder.deg(24))))
        gift.addChildNode(b.capsule(ribbon, at: SCNVector3(0.10, bowY - 0.16, 0.30), radius: 0.034, height: 0.24, euler: SCNVector3(SC3DBuilder.deg(18), 0, SC3DBuilder.deg(-24))))

        // 金星：在礼物右上角，自发光 + 光晕，缓慢明暗。
        let starRoot = SCNNode()
        starRoot.name = "starRoot"
        starRoot.position = SC3DBuilder.p(0.52, 0.72, 0.30)
        root.addChildNode(starRoot)
        let starMat = b.glow("starMat", SC3DColor.hex(0xFFC23A), emission: SC3DColor.hex(0xFF9A1F), intensity: 0.30)
        if let starGeo = b.starGeometry(outer: 0.24, inner: 0.11, depth: 0.09) {
            starGeo.materials = [starMat]
            let star = SCNNode(geometry: starGeo)
            star.name = "star"
            star.position = SCNVector3(0, 0, -0.04)
            starRoot.addChildNode(star)
        }
        // 2 个彩球点缀（粉、天蓝），带高光。
        let pinkMat = b.glossy("ballPink", SC3DColor.pink, roughness: 0.18, metalness: 0.15, emission: SC3DColor.hex(0xFFC2E0), emissionIntensity: 0.1)
        let blueMat = b.glossy("ballBlue", SC3DColor.skyBlue, roughness: 0.18, metalness: 0.15, emission: SC3DColor.hex(0xBFE9FF), emissionIntensity: 0.1)
        root.addChildNode(b.ball(pinkMat, at: SC3DBuilder.p(-0.50, -0.22, 0.72), r: 0.115, name: "ball"))
        root.addChildNode(b.ball(blueMat, at: SC3DBuilder.p(0.56, -0.24, 0.74), r: 0.10, name: "ball"))
        return scene
    }
}

// MARK: - 每日页小金铃 DailyBell 场景（约 90×90pt，≤30 节点，2 灯，仅 full 摆动）

@MainActor
enum DailyBellSceneBuilder {
    static func make() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = SCNColor.clear
        let b = SC3DBuilder()
        let root = b.root
        root.name = "bellRoot"
        scene.rootNode.addChildNode(root)

        let rig = SCNNode()
        rig.name = "cameraRig"
        let cam = b.cameraNode()
        cam.camera?.fieldOfView = 34
        cam.camera?.zFar = 30
        SC3DBuilder.lookAt(cam, from: SC3DBuilder.p(0, 0.46, 3.35), to: SC3DBuilder.p(0, 0.28, 0))
        rig.addChildNode(cam)
        root.addChildNode(rig)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = SC3DColor.hex(0xFFF3E0)
        ambient.intensity = 720
        let aNode = SCNNode()
        aNode.name = "ambient"
        aNode.light = ambient
        root.addChildNode(aNode)

        let key = SCNLight()
        key.type = .directional
        key.color = SC3DColor.hex(0xFFF6E8)
        key.intensity = 820
        let kNode = SCNNode()
        kNode.name = "key"
        kNode.light = key
        kNode.eulerAngles = SCNVector3(SC3DBuilder.deg(-36), SC3DBuilder.deg(-28), 0)
        root.addChildNode(kNode)

        // 摆动枢轴：挂在顶部（红蝴蝶结中心），铃铛与礼物随之下垂摆动。
        let pivot = SCNNode()
        pivot.name = "gift"
        pivot.position = SC3DBuilder.p(0, 0.86, 0)
        root.addChildNode(pivot)

        let gold = b.glossy("bellGold", SC3DColor.gold, roughness: 0.22, metalness: 0.55, emission: SC3DColor.hex(0xFFB84D), emissionIntensity: 0.10)
        let goldDeep = b.glossy("bellGoldDeep", SC3DColor.hex(0xE8A62A), roughness: 0.26, metalness: 0.5)
        let redGlossy = b.glossy("bowRedGlossy", SC3DColor.candyRed, roughness: 0.3, metalness: 0.15)
        let mintMat = b.matte("giftMint", SC3DColor.mint, roughness: 0.42)
        let ribbonMat = b.glossy("ribbonWhite", SC3DColor.icing, roughness: 0.4, metalness: 0.05)

        // 铃铛：钟形（截顶圆锥：顶 r0.09、底 r0.26、高 0.36）+ 底部卷边（压扁环）+ 顶环 + 铃舌球。
        // 铃铛中心相对枢轴：y = -0.34（即世界 y≈0.52）。
        let bellY: CGFloat = -0.36
        let bell = b.cone(gold, at: SCNVector3(0, Float(bellY), 0), bottomRadius: 0.255, height: 0.38, topRadius: 0.085)
        bell.name = "bellBody"
        pivot.addChildNode(bell)
        // 卷边：底部一圈较粗的环（水平放置）。
        pivot.addChildNode(b.torus(goldDeep, at: SCNVector3(0, Float(bellY - 0.175), 0), ring: 0.255, pipe: 0.052, euler: SCNVector3Zero))
        // 顶环。
        pivot.addChildNode(b.torus(goldDeep, at: SCNVector3(0, Float(bellY + 0.225), 0), ring: 0.055, pipe: 0.026, euler: SCNVector3Zero))
        // 铃舌：金色小球（半露在底部之下）。
        pivot.addChildNode(b.ball(goldDeep, at: SCNVector3(0, Float(bellY - 0.20), 0), r: 0.078))
        // 铃身糖霜高光条（一条白色弧形带 → 用细长压扁球模拟）。
        pivot.addChildNode(b.ball(ribbonMat, at: SCNVector3(-0.13, Float(bellY + 0.02), 0.165), r: 0.035, sy: 0.13))

        // 红色蝴蝶结：挂在铃顶。
        let bowY = bellY + 0.29
        pivot.addChildNode(b.torus(redGlossy, at: SCNVector3(-0.11, Float(bowY), 0.03), ring: 0.10, pipe: 0.042, euler: SCNVector3(0.45, 0, 0.45)))
        pivot.addChildNode(b.torus(redGlossy, at: SCNVector3(0.11, Float(bowY), 0.03), ring: 0.10, pipe: 0.042, euler: SCNVector3(0.45, 0, -0.45)))
        pivot.addChildNode(b.ball(redGlossy, at: SCNVector3(0, Float(bowY + 0.01), 0.045), r: 0.058))

        // 小礼物：薄荷绿盒 + 白丝带 + 蝴蝶结，摆在铃铛右下（静止在雪堆上，不随铃摆）。
        let gift = SCNNode()
        gift.name = "miniGift"
        gift.position = SC3DBuilder.p(0.30, -0.44, 0.36)
        gift.eulerAngles = SCNVector3(0, SC3DBuilder.deg(-18), 0)
        root.addChildNode(gift)
        let gw: CGFloat = 0.40, gh: CGFloat = 0.34, gl: CGFloat = 0.40
        gift.addChildNode(b.chamferBox(mintMat, at: SCNVector3Zero, size: SC3DBuilder.v(gw, gh, gl), chamfer: 0.055))
        gift.addChildNode(b.box(ribbonMat, at: SCNVector3Zero, size: SC3DBuilder.v(gw + 0.05, gh + 0.05, 0.038)))
        gift.addChildNode(b.box(ribbonMat, at: SCNVector3Zero, size: SC3DBuilder.v(0.038, gh + 0.05, gl + 0.05)))
        gift.addChildNode(b.torus(ribbonMat, at: SCNVector3(-0.065, gh * 0.5 + 0.055, 0), ring: 0.06, pipe: 0.026, euler: SCNVector3(0.5, 0, 0.45)))
        gift.addChildNode(b.torus(ribbonMat, at: SCNVector3(0.065, gh * 0.5 + 0.055, 0), ring: 0.06, pipe: 0.026, euler: SCNVector3(0.5, 0, -0.45)))
        gift.addChildNode(b.ball(redGlossy, at: SCNVector3(0, gh * 0.5 + 0.065, 0), r: 0.036))

        // 小雪堆底座。
        let snowMat = b.matte("snowMound", SC3DColor.snowCream, roughness: 0.85)
        root.addChildNode(b.ball(snowMat, at: SC3DBuilder.p(0, -0.64, 0), r: 1.30, sy: 0.20))
        return scene
    }
}

// MARK: - 设置页缩略 Thumbnail 场景（静态单帧，≤40 节点，2 灯，无粒子）

@MainActor
enum ThumbSceneBuilder {
    static func make() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = SCNColor.clear
        let b = SC3DBuilder()
        let root = b.root
        root.name = "thumbRoot"
        scene.rootNode.addChildNode(root)

        let rig = SCNNode()
        rig.name = "cameraRig"
        let cam = b.cameraNode()
        cam.camera?.fieldOfView = 34
        cam.camera?.zFar = 30
        SC3DBuilder.lookAt(cam, from: SC3DBuilder.p(0.26, 1.60, 6.0), to: SC3DBuilder.p(0.10, 0.88, 0))
        rig.addChildNode(cam)
        root.addChildNode(rig)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = SC3DColor.hex(0xCFE0FF)
        ambient.intensity = 620
        let aNode = SCNNode()
        aNode.name = "ambient"
        aNode.light = ambient
        root.addChildNode(aNode)

        let key = SCNLight()
        key.type = .directional
        key.color = SC3DColor.hex(0xFFF2DC)
        key.intensity = 900
        let kNode = SCNNode()
        kNode.name = "key"
        kNode.light = key
        kNode.eulerAngles = SCNVector3(SC3DBuilder.deg(-55), SC3DBuilder.deg(-30), 0)
        root.addChildNode(kNode)

        // 雪地 2 团。
        let snowMat = b.matte("snowMound", SC3DColor.snowCream, roughness: 0.85)
        let snowBlue = b.matte("snowBlue", SC3DColor.frostBlue, roughness: 0.9)
        root.addChildNode(b.ball(snowBlue, at: SC3DBuilder.p(0.2, -0.46, -0.9), r: 2.5, sy: 0.22))
        root.addChildNode(b.ball(snowMat, at: SC3DBuilder.p(-0.1, -0.38, 0.2), r: 1.95, sy: 0.18))

        // 树（3 层）+ 雪帽 + 星 + 1 个彩球。
        let tree = SCNNode()
        tree.name = "tree"
        tree.position = SC3DBuilder.p(-0.32, 0.0, -0.15)
        root.addChildNode(tree)
        let trunkMat = b.matte("trunk", SC3DColor.trunk, roughness: 0.72)
        tree.addChildNode(b.cylinder(trunkMat, at: SC3DBuilder.p(0, 0.14, 0), radius: 0.11, height: 0.30))
        let pineDeep = b.matte("pineDeep", SC3DColor.pineDeep, roughness: 0.55)
        let pineMid = b.matte("pineMid", SC3DColor.pineMid, roughness: 0.55)
        let pineTop = b.matte("pineTop", SC3DColor.pineTop, roughness: 0.55)
        let tiers: [(CGFloat, CGFloat, CGFloat, SCNMaterial)] = [
            (0.78, 0.80, 0.62, pineDeep), (0.62, 0.72, 1.04, pineMid), (0.45, 0.62, 1.44, pineTop)
        ]
        let snowCap = b.matte("snowCap", SC3DColor.snowWhite, roughness: 0.8)
        for (i, t) in tiers.enumerated() {
            let (br, h, cy, mat) = t
            tree.addChildNode(b.cone(mat, at: SC3DBuilder.p(0, cy, 0), bottomRadius: br, height: h, euler: SCNVector3(0, SC3DBuilder.deg(CGFloat(i) * 20), 0)))
            tree.addChildNode(b.ball(snowCap, at: SC3DBuilder.p(0, cy + h * 0.5 - 0.02, 0), r: br * 0.32, sy: 0.15))
        }
        let redMat = b.glossy("ballRed", SC3DColor.candyRed, roughness: 0.18, metalness: 0.15, emission: SC3DColor.hex(0xFF8A9E), emissionIntensity: 0.12)
        let goldMat = b.glossy("ballGold", SC3DColor.gold, roughness: 0.18, metalness: 0.15, emission: SC3DColor.hex(0xFFE08A), emissionIntensity: 0.10)
        tree.addChildNode(b.ball(redMat, at: SC3DBuilder.p(0.42, 0.76, 0.30), r: 0.085, name: "ball"))
        tree.addChildNode(b.ball(goldMat, at: SC3DBuilder.p(-0.44, 1.08, 0.28), r: 0.075, name: "ball"))
        // 星。
        let starRoot = SCNNode()
        starRoot.name = "starRoot"
        starRoot.position = SC3DBuilder.p(0, 1.93, 0)
        tree.addChildNode(starRoot)
        let starMat = b.glow("starMat", SC3DColor.goldStar, emission: SC3DColor.hex(0xFFB84D), intensity: 1.1)
        if let starGeo = b.starGeometry(outer: 0.22, inner: 0.10, depth: 0.08) {
            starGeo.materials = [starMat]
            let star = SCNNode(geometry: starGeo)
            star.position = SCNVector3(0, 0, -0.04)
            starRoot.addChildNode(star)
        }

        // 2 个礼盒（红 + 薄荷）。
        let red = b.matte("giftRed", SC3DColor.candyRedDeep, roughness: 0.42)
        let mint = b.matte("giftMint", SC3DColor.mint, roughness: 0.42)
        let ribbon = b.glossy("ribbonGold", SC3DColor.goldSoft, roughness: 0.3, metalness: 0.3)
        let ribbonW = b.glossy("ribbonWhite", SC3DColor.icing, roughness: 0.4, metalness: 0.05)
        addThumbGift(to: root, b: b, mat: red, ribbon: ribbon, at: SC3DBuilder.p(0.58, 0.19, 0.36), size: SC3DBuilder.v(0.44, 0.38, 0.44), rot: 10)
        addThumbGift(to: root, b: b, mat: mint, ribbon: ribbonW, at: SC3DBuilder.p(0.98, 0.13, 0.55), size: SC3DBuilder.v(0.30, 0.26, 0.30), rot: -14)
        return scene
    }

    private static func addThumbGift(to root: SCNNode, b: SC3DBuilder, mat: SCNMaterial, ribbon: SCNMaterial, at pos: SCNVector3, size: SCNVector3, rot: CGFloat) {
        let g = SCNNode()
        g.name = "gift"
        g.position = pos
        g.eulerAngles = SCNVector3(0, SC3DBuilder.deg(rot), 0)
        root.addChildNode(g)
        let w = CGFloat(size.x), h = CGFloat(size.y), l = CGFloat(size.z)
        g.addChildNode(b.chamferBox(mat, at: SCNVector3Zero, size: size, chamfer: 0.05))
        g.addChildNode(b.box(ribbon, at: SCNVector3Zero, size: SC3DBuilder.v(w + 0.05, h + 0.05, 0.034)))
        g.addChildNode(b.box(ribbon, at: SCNVector3Zero, size: SC3DBuilder.v(0.034, h + 0.05, l + 0.05)))
        g.addChildNode(b.ball(ribbon, at: SCNVector3(0, h * 0.5 + 0.045, 0), r: 0.05))
    }
}
