//
//  HintPresentationTests.swift
//  SudokuGameTests
//
//  三级提示（指区域 / 指技巧 / 给结果）的结构化推理测试（XCTest）。
//  纯逻辑：不启动模拟器，不依赖 AppModel。用 technique-examples.json 的构造候选网格
//  驱动全部 20 种技巧，逐条核验「有推理、有本步坐标/数字、与 step 的落子/删除一致」。
//

import XCTest
@testable import SudokuGame

final class HintPresentationTests: XCTestCase {

    // MARK: - 资源与夹具

    private func loadResource(_ name: String) throws -> [String: Any] {
        let bundle = Bundle(for: HintPresentationTests.self)
        let url = bundle.url(forResource: name, withExtension: "json")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "Resources")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "SudokuGame")
        let found = try XCTUnwrap(url, "测试资源 \(name).json 未打包进测试 Bundle")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: found)) as! [String: Any]
    }

    private func coord(_ cell: Int) -> String { "R\(cell / 9 + 1)C\(cell % 9 + 1)" }

    private func present(_ f: TechniqueFixture, level: HintLevel) -> HintResult {
        HintEngine.present(step: f.step, level: level, grid: f.grid)
    }

    private func allText(_ h: HintResult) -> String {
        ([h.title, h.lead, h.conclusion] + h.reasoning + [h.text]).joined(separator: "\n")
    }

    // MARK: - 全 20 种技巧：三级均有非空、贴合本步的结构化推理

    func testTechniqueExamplesPreserveEvidenceAndRevealOnlyAtTheRightLevel() throws {
        for f in try TechniqueFixture.all() {
            let area = present(f, level: .area)
            let tech = present(f, level: .technique)
            let result = present(f, level: .result)
            for (level, h) in [(HintLevel.area, area), (.technique, tech), (.result, result)] {
                let label = "\(f.id) L\(level.rawValue)"
                XCTAssertEqual(h.level, level, label)
                XCTAssertEqual(h.step, f.step, "\(label) 不得改写本步证据")
                XCTAssertEqual(h.evidenceGrid, f.grid, "\(label) 候选快照不一致")
                XCTAssertGreaterThanOrEqual(h.reasoning.count, 2, "\(label) 缺前提或推理")
                for part in [h.title, h.lead, h.conclusion] + h.reasoning {
                    XCTAssertFalse(part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(label) 存在空段")
                }
                for part in [h.lead, h.conclusion] + h.reasoning {
                    XCTAssertTrue(h.text.contains(part), "\(label) 全文缺段：\(part.prefix(20))")
                }
                let joined = allText(h)
                for cell in f.step.pattern.cells {
                    XCTAssertTrue(joined.contains(coord(cell)), "\(label) 未引用模式格 \(coord(cell))")
                }
                XCTAssertTrue(h.highlightCells.allSatisfy { (0..<81).contains($0) }, label)
                XCTAssertTrue(h.highlightUnits.allSatisfy { (0..<27).contains($0) }, label)
                let units = h.highlightUnits.filter { (0..<27).contains($0) }.map { UnitLabel.label($0) }
                XCTAssertTrue(Set(f.step.pattern.units).isSubset(of: units), "\(label) 缺少高亮单元")
            }
            let label = f.id
            let placements = f.step.placements.map { "\(coord($0.cell)) 填 \($0.digit)" }
            let deletions = f.step.eliminations.map {
                "\(coord($0.cell)) 删除候选 \($0.digits.map(String.init).joined(separator: "、"))"
            }
            let actions = placements + deletions
            XCTAssertEqual(result.conclusion, actions.joined(separator: "；") + "。", "\(label) L3 动作不符")
            for action in actions {
                XCTAssertFalse(allText(area).contains(action), "\(label) L1 提前给出 \(action)")
                XCTAssertFalse(tech.conclusion.contains(action), "\(label) L2 提前列出 \(action)")
            }
            for p in f.step.placements {
                XCTAssertFalse(area.lead.contains("填 \(p.digit)") || area.conclusion.contains("填 \(p.digit)"), label)
            }
            XCTAssertFalse(area.conclusion.contains("删除候选"), label)
            XCTAssertTrue(area.conclusion.contains("下一步"), label)
            XCTAssertTrue(area.title.hasPrefix("观察线索"), label)
            XCTAssertFalse(area.title.contains(f.technique.displayName), label)
            XCTAssertTrue(tech.title.contains(f.technique.displayName), label)
            XCTAssertTrue(result.title.contains(f.technique.displayName), label)
            XCTAssertNotEqual(area.text, tech.text, label)
            XCTAssertNotEqual(tech.text, result.text, label)
            XCTAssertNotEqual(area.lead, result.lead, label)
            XCTAssertNotEqual(area.conclusion, result.conclusion, label)
            XCTAssertEqual(tech.reasoning, result.reasoning, "\(label) L2/L3 应共享有序推理链")
        }
    }

    // MARK: - 各技巧专属角色与链路径

    func testChainTechniquesGiveActualNodePathWithStrongAndWeakLinks() throws {
        let chains = try TechniqueFixture.all().filter { [.xChain, .aic, .skyscraper, .wWing].contains($0.technique) }
        XCTAssertGreaterThan(chains.count, 10)
        for f in chains {
            let chain = try XCTUnwrap(f.step.chain, "\(f.technique.rawValue) 缺少 chain")
            XCTAssertGreaterThanOrEqual(chain.count, 4)
            for level in [HintLevel.technique, .result] {
                let h = present(f, level: level)
                let joined = h.reasoning.joined(separator: "\n")
                // 每个链节点以 R行C列(数字) 出现，且按真实顺序串联。
                var cursor = joined.startIndex
                for node in chain {
                    let token = "\(coord(node.cell))(\(node.digit))"
                    guard let r = joined.range(of: token, range: cursor..<joined.endIndex) else {
                        XCTFail("\(f.technique.rawValue)#\(f.index) L\(level.rawValue) 未按顺序给出链节点 \(token)")
                        break
                    }
                    cursor = r.upperBound
                }
                // 链上真实存在的强/弱链接类型必须被说明，不能只报技巧名。
                if chain.contains(where: { $0.linkToNext == .strong }) { XCTAssertTrue(joined.contains("强链"), "\(f.technique.rawValue) 未说明强链") }
                if chain.contains(where: { $0.linkToNext == .weak }) { XCTAssertTrue(joined.contains("弱链"), "\(f.technique.rawValue) 未说明弱链") }
                if f.technique == .wWing {
                    // W-Wing：step.digit 是两翼共有目标 Z；桥接数字来自 chain 节点数字。
                    let bridge = chain[0].digit
                    let z = try XCTUnwrap(f.step.digit)
                    XCTAssertNotEqual(bridge, z)
                    XCTAssertTrue(joined.contains("翼"), "W-Wing 未说明翼格角色")
                    XCTAssertTrue(joined.contains("共轭对"), "W-Wing 未说明桥接共轭")
                    XCTAssertTrue(joined.contains("\(bridge)"), "W-Wing 未引用桥接数字")
                    XCTAssertTrue(h.lead.contains("\(z)"), "W-Wing lead 应指向目标候选 \(z)")
                }
            }
        }
    }

    private func cell(fromCoord token: String) -> Int? {
        guard token.hasPrefix("R"), let cRange = token.range(of: "C") else { return nil }
        guard let r = Int(token[token.index(after: token.startIndex)..<cRange.lowerBound]),
              let c = Int(token[cRange.upperBound...]), (1...9).contains(r), (1...9).contains(c) else { return nil }
        return (r - 1) * 9 + (c - 1)
    }

    func testXYAndXYZWingUseActualPivotAndWings() throws {
        for f in try TechniqueFixture.all().filter({ $0.technique == .xyWing || $0.technique == .xyzWing }) {
            let h = present(f, level: .result)
            let joined = h.reasoning.joined(separator: "\n")
            let text = h.lead + "\n" + joined
            let g = f.grid
            let cells = f.step.pattern.cells
            let wantPivotCount = f.technique == .xyWing ? 2 : 3

            // 从提示文本中取出它实际点名的枢纽，而不是由测试替它挑一个。
            var named: [Int] = []
            for c in cells where text.contains("\(coord(c)) 作枢纽") || text.contains("枢纽 \(coord(c))") || text.contains("枢纽候选") && text.contains("在 \(coord(c))") || text.contains("枢纽 \(coord(c)) 的候选") {
                named.append(c)
            }
            // 兼容 “枢纽候选 1、5、8 在 R2C9” 这种旧词序。
            if named.isEmpty {
                for c in cells where text.contains("在 \(coord(c))") && text.contains("枢纽") { named.append(c) }
            }
            let pivot = try XCTUnwrap(named.first, "\(f.technique.rawValue)#\(f.index) 未点名任何枢纽；lead=\(h.lead)")
            XCTAssertTrue(cells.contains(pivot), "\(f.technique.rawValue)#\(f.index) 点名的枢纽 \(coord(pivot)) 不在本步模式格中")
            XCTAssertEqual(g.cand[pivot].nonzeroBitCount, wantPivotCount, "\(f.technique.rawValue)#\(f.index) 点名的枢纽 \(coord(pivot)) 候选数不符")

            // 枢纽须确实与另外两格形成闭包：XY 为各共享一个不同候选且两翼剩下同一个候选；
            // XYZ 为两翼并集覆盖枢纽三候选且两翼共享一个候选。
            let others = cells.filter { $0 != pivot }
            XCTAssertEqual(others.count, 2)
            let pm = g.cand[pivot], a = g.cand[others[0]], b = g.cand[others[1]]
            if f.technique == .xyWing {
                XCTAssertEqual((a & pm).nonzeroBitCount, 1)
                XCTAssertEqual((b & pm).nonzeroBitCount, 1)
                XCTAssertNotEqual(a & pm, b & pm)
                XCTAssertEqual(a & ~pm, b & ~pm)
                XCTAssertEqual((a & ~pm).nonzeroBitCount, 1)
            } else {
                XCTAssertEqual((a | b), pm)
                XCTAssertEqual((a & b).nonzeroBitCount, 1)
            }

            XCTAssertTrue(joined.contains("两翼"), "\(f.technique.rawValue)#\(f.index) 未说明两翼角色")
            for o in others { XCTAssertTrue(joined.contains(coord(o)), "\(f.technique.rawValue)#\(f.index) 未点名翼格 \(coord(o))") }
            // 推理必须列出每个取值分支（XY 两种 / XYZ 三种）对应的被迫候选。
            XCTAssertTrue(joined.contains("推理"), "\(f.technique.rawValue)#\(f.index) wing 推理缺少取值分支说明")
            XCTAssertGreaterThanOrEqual(joined.components(separatedBy: "取 ").count - 1, wantPivotCount, "\(f.technique.rawValue)#\(f.index) 未逐值枚举枢纽的候选")
        }
    }

    func testFishAndSkyscraperCiteBaseCoverAndPincers() throws {
        for f in try TechniqueFixture.all().filter({ [.xWing, .swordfish, .jellyfish, .skyscraper].contains($0.technique) }) {
            let h = present(f, level: .technique)
            let joined = h.reasoning.joined(separator: "\n")
            let d = try XCTUnwrap(f.step.digit)
            XCTAssertTrue(joined.contains("\(d)"), "\(f.technique.rawValue) 未引用数字 \(d)")
            if f.technique == .skyscraper {
                XCTAssertTrue(joined.contains("楼身") && joined.contains("塔尖"), "摩天楼未说明楼身/塔尖")
                XCTAssertTrue(joined.contains("同时看见两个塔尖"), "摩天楼未说明删除条件")
                let chain = try XCTUnwrap(f.step.chain)
                XCTAssertTrue(joined.contains("\(coord(chain[0].cell))") && joined.contains("\(coord(chain[3].cell))"), "摩天楼未引用塔尖端点")
            } else {
                XCTAssertTrue(joined.contains("基准") || joined.contains("鱼形"), "\(f.technique.rawValue) 未说明鱼形基准")
                XCTAssertTrue(joined.contains("结论"), "鱼形推理缺少结论")
            }
        }
    }

    func testSubsetAndWingTechniquesExplainRolesNotGenericNames() throws {
        let all = try TechniqueFixture.all()
        for f in all where [.nakedPair, .nakedTriple, .hiddenPair, .hiddenTriple].contains(f.technique) {
            let h = present(f, level: .technique)
            let joined = h.reasoning.joined(separator: "\n")
            let k = [.nakedPair, .hiddenPair].contains(f.technique) ? 2 : 3
            XCTAssertTrue(joined.contains("并集"), "\(f.technique.rawValue) 未说明候选并集")
            XCTAssertTrue(joined.contains("\(k) 格") || joined.contains("\(k) 个"), "\(f.technique.rawValue) 未说明格数/数字数对等")
            for c in f.step.pattern.cells { XCTAssertTrue(joined.contains(coord(c)), "\(f.technique.rawValue) 未列出角色格 \(coord(c))") }
            if f.technique == .hiddenPair || f.technique == .hiddenTriple {
                XCTAssertTrue(joined.contains("锁定") || joined.contains("独占"), "隐性子集未说明锁定关系")
            } else {
                XCTAssertTrue(joined.contains("用完") || joined.contains("占满"), "显性子集未说明名额耗尽")
            }
        }
    }

    func testColoringExplainsColorClassesAndConflictOrBothColorTrap() throws {
        for f in try TechniqueFixture.all().filter({ $0.technique == .simpleColoring }) {
            let h = present(f, level: .result)
            let joined = h.reasoning.joined(separator: "\n")
            XCTAssertTrue(joined.contains("色 A") && joined.contains("色 B"), "染色未列出两色节点")
            XCTAssertTrue(joined.contains("共轭"), "染色未说明共轭链")
            let isSameColorRule = f.step.eliminations.contains { e in f.step.pattern.cells.contains(e.cell) }
            if isSameColorRule {
                XCTAssertTrue(joined.contains("冲突"), "同色相冲规则未说明冲突")
                XCTAssertTrue(joined.contains("全部删除") || joined.contains("全假"), "同色相冲未说明该色全假")
            } else {
                XCTAssertTrue(joined.contains("未染色格"), "两色夹击规则未说明未染色格")
                XCTAssertTrue(joined.contains("不能取") || joined.contains("必删"), "两色夹击未说明为何删除")
            }
            for c in f.step.pattern.cells { XCTAssertTrue(joined.contains(coord(c)), "染色未列出节点 \(coord(c))") }
        }
    }

    func testALSExplainsTwoGroupsPortalAndTarget() throws {
        for f in try TechniqueFixture.all().filter({ $0.technique == .alsXZ }) {
            let h = present(f, level: .result)
            let joined = h.reasoning.joined(separator: "\n")
            XCTAssertTrue(joined.contains("组 A") && joined.contains("组 B"), "ALS 未拆分两组")
            XCTAssertTrue(joined.contains("n+1"), "ALS 未说明 n 格 n+1 数特征")
            XCTAssertTrue(joined.contains("锁扣"), "ALS 未说明锁扣")
            XCTAssertTrue(joined.contains("共享"), "ALS 未说明公共数字")
            for c in f.step.pattern.cells { XCTAssertTrue(joined.contains(coord(c)), "ALS 未列出角色格 \(coord(c))") }
            let e = try XCTUnwrap(f.step.eliminations.first)
            XCTAssertTrue(joined.contains("\(coord(e.cell))") || h.conclusion.contains("\(coord(e.cell))"), "ALS 未指向被删格")
        }
    }

    func testBUGExplainsPairSymmetryAndExtraDigit() throws {
        for f in try TechniqueFixture.all().filter({ $0.technique == .bugPlusOne }) {
            let h = present(f, level: .result)
            let joined = h.reasoning.joined(separator: "\n")
            let p = try XCTUnwrap(f.step.placements.first)
            XCTAssertTrue(joined.contains("三值格"), "BUG+1 未说明唯一三值格")
            XCTAssertTrue(joined.contains("成对") || joined.contains("双解"), "BUG+1 未说明成对双解结构")
            XCTAssertTrue(h.lead.contains("\(p.digit)"), "BUG+1 结果 lead 未指向额外数字")
            XCTAssertTrue(h.conclusion.contains("\(coord(p.cell)) 填 \(p.digit)"))
        }
    }

    // MARK: - 兼容与回退

    func testLegacyFiveArgumentInitializerStillWorksAndStructuredInitComposesText() throws {
        let f = try XCTUnwrap(try TechniqueFixture.all().first { $0.technique == .hiddenSingle })
        let legacy = HintResult(level: .area, step: f.step, text: "旧文案", highlightUnits: [0], highlightCells: [0])
        XCTAssertEqual(legacy.text, "旧文案")
        XCTAssertEqual(legacy.highlightUnits, [0])
        XCTAssertEqual(legacy.highlightCells, [0])
        XCTAssertTrue(legacy.title.isEmpty && legacy.lead.isEmpty && legacy.reasoning.isEmpty && legacy.conclusion.isEmpty)

        let structured = HintResult(level: .technique, step: f.step, title: "T", lead: "L", reasoning: ["A", "B"], conclusion: "C", highlightUnits: [], highlightCells: [])
        XCTAssertEqual(structured.text, "L\n1. A\n2. B\n结论：C")
        XCTAssertEqual(structured.title, "T")
    }

    func testPresentWithoutBoardStillExplainsFromStepEvidenceOnly() throws {
        // 不传 board：只用 step 自带证据，不杜撰候选数字；仍需非空、坐标/数字正确。
        let all = try TechniqueFixture.all()
        for f in all {
            for level in HintLevel.allCases {
                let h = HintEngine.present(step: f.step, level: level)
                XCTAssertFalse(h.reasoning.isEmpty, "\(f.technique.rawValue) L\(level.rawValue) step-only 推理为空")
                let joined = allText(h)
                for c in f.step.pattern.cells { XCTAssertTrue(joined.contains(coord(c)), "\(f.technique.rawValue) step-only 缺坐标 \(coord(c))") }
                if let d = f.step.digit, level != .area { XCTAssertTrue(joined.contains("\(d)"), "\(f.technique.rawValue) step-only 缺数字 \(d)") }
                if level == .result {
                    XCTAssertEqual(h.conclusion, HintEngine.present(step: f.step, level: level, grid: f.grid).conclusion, "step-only 与 grid 结果级结论应一致")
                }
                // 不声称玩家已有任何笔记。
                XCTAssertFalse(joined.contains("你的笔记") || joined.contains("你记的"), "\(f.technique.rawValue) 不应假设玩家记了笔记")
            }
        }
    }

    func testBoardEntryPointUsesAutoCandidatesAndNilIsHonest() throws {
        // 空盘没有可用的单格/隐性唯一；nextStep 必须返回 nil，hint 不得编造提示。
        XCTAssertNil(HintEngine.nextStep(board: .empty))
        XCTAssertNil(HintEngine.hint(board: .empty, level: .area))
        XCTAssertNil(HintEngine.hint(board: .empty, level: .result))
        XCTAssertTrue(HintEngine.noStepReason(board: .empty).contains("未找到"))

        // 冲突盘面：明确说明冲突，不给提示。
        let invalid = Board(string: "110000000" + String(repeating: "0", count: 72))
        XCTAssertNil(HintEngine.hint(board: invalid, level: .technique))
        XCTAssertTrue(HintEngine.noStepReason(board: invalid).contains("冲突"))

        // 完整盘面：无可提示步骤，说明已填满。
        let solved = Board(string: "534678912672195348198342567859761423426853791713924856961537284287419635345286179")
        XCTAssertTrue(solved.isComplete)
        XCTAssertNil(HintEngine.hint(board: solved, level: .result))
        XCTAssertTrue(HintEngine.noStepReason(board: solved).contains("填满"))

        // 真实盘面：三级输出同格式；结果级与实际 nextStep 动作一致。
        let board = Board(string: "000801000000000043500000000000070800000000100020030000600000075003400000000200600")
        let step = try XCTUnwrap(HintEngine.nextStep(board: board))
        for level in HintLevel.allCases {
            let h = try XCTUnwrap(HintEngine.hint(board: board, level: level))
            XCTAssertEqual(h.level, level)
            XCTAssertEqual(h.step, step, "hint(board:) 应使用与 nextStep 相同的步骤")
            XCTAssertFalse(h.reasoning.isEmpty)
            XCTAssertTrue(h.conclusion.contains("下一步") || level == .result)
            if level == .result {
                XCTAssertEqual(h.step.placements, step.placements)
                XCTAssertEqual(h.step.eliminations, step.eliminations)
                XCTAssertTrue(h.conclusion.contains("填 ") || h.conclusion.contains("删除候选"))
            }
        }
    }

    func testInconsistentBoardIsIgnoredInsteadOfFabricatingCandidates() throws {
        // 给 present 传一个与 step 不匹配的盘面（空盘）：不得采信其自动候选；仍能只凭 step 给出解释。
        let f = try XCTUnwrap(try TechniqueFixture.all().first { $0.technique == .xyWing })
        let h = HintEngine.present(step: f.step, level: .result, board: .empty)
        XCTAssertFalse(h.reasoning.isEmpty)
        XCTAssertEqual(h.conclusion, HintEngine.present(step: f.step, level: .result).conclusion)
        XCTAssertFalse(allText(h).contains("候选 {"), "不一致盘面下不应引用空盘的候选集合")
    }

    // MARK: - 真实题盘迭代验证

    func testWalkingBundledPuzzleProducesReadableHintsAtEachStep() throws {
        // 用资源里的题库挑一盘可被人类逻辑解出的题，逐步 nextStep 并用真实盘面 present，直到解完或无可推进。
        let obj = try loadResource("puzzles")
        let entries = try XCTUnwrap(obj["entries"] as? [[String: Any]], "puzzles.json 缺少 entries")
        // 确认加载的是打包的题库而非空/残缺资源。
        XCTAssertGreaterThanOrEqual(entries.count, 100, "puzzles.json 应加载到完整题库（至少 100 题），实际 \(entries.count)")
        XCTAssertTrue(entries.allSatisfy { ($0["initialBoard"] as? String)?.count == 81 }, "每条题库记录都应带 81 位初始盘面")
        var walkedSteps = 0
        var techniquesSeen: Set<Technique> = []
        for e in entries {
            guard let s = e["initialBoard"] as? String else { continue }
            var board = Board(string: s)
            var guardCount = 0
            while guardCount < 120, let step = HintEngine.nextStep(board: board) {
                guardCount += 1
                techniquesSeen.insert(step.technique)
                for level in HintLevel.allCases {
                    let h = HintEngine.present(step: step, level: level, board: board)
                    XCTAssertFalse(h.reasoning.isEmpty)
                    XCTAssertFalse(h.text.isEmpty)
                    XCTAssertGreaterThan(h.reasoning.joined().count, 30, "\(step.technique.rawValue) L\(level.rawValue) 盘面推理过短")
                }
                var g = CandidateGrid(board: board)
                var progressed = false
                for p in step.placements where g.place(p.digit, at: p.cell) { progressed = true }
                for el in step.eliminations {
                    for d in el.digits where g.eliminate(d, at: el.cell) { progressed = true }
                }
                XCTAssertTrue(progressed, "\(step.technique.rawValue) 的提示步骤必须能推进盘面")
                if !progressed { break }
                board = Board(values: g.values)
                walkedSteps += 1
            }
        }
        XCTAssertGreaterThan(walkedSteps, 20, "题库应能走出足够多真实提示步骤")
        XCTAssertGreaterThanOrEqual(techniquesSeen.count, 4, "真实题盘应覆盖多种技巧：\(techniquesSeen.map(\.rawValue))")
    }
}
