# P1 测试覆盖迁移与失败对照

范围：`16c6b0e` 之后的 P1 检查点。以下均为源码合同，不是运行结果。方法按名称定位，不依赖 P2 拆分前的类名。P1 从 Quick 跳过项移除已并入全库检查的元数据方法，以及已取消等待的旧提示卡方法；Regression 仍包含全量。

## 技巧样例和三级提示（5b379b7）

`technique-examples.json` 的 ID 为 `entries` 从 0 开始的索引，以下是本次资源的静态索引；不是把 159 条写死成验收门槛。`TechniqueFixture` 只解码一次，类型或版本、格值、候选索引/数字非法、技巧未知、finder 未命中都报错，不跳过坏记录。使用独立的值类型网格副本验证动作。`techniques-patterns.json` 是另一份资源，格式检查不兼任行为门槛。

| 技巧 | ID（含端点） | 除统一矩阵外的语义 |
| --- | --- | --- |
| NAKED_SINGLE / HIDDEN_SINGLE | 0、114–117 / 1–3、148–150 | 单格落子、候选与坐标；旧初始化器另取隐性唯一 |
| POINTING / CLAIMING | 4–17 / 18–31 | 模式格、单元和删除目标 |
| NAKED_PAIR / HIDDEN_PAIR | 32–45 / 46–51 | 候选并集、名额用尽或锁定 |
| NAKED_TRIPLE / HIDDEN_TRIPLE | 52–60 / 61–67 | 三格与三数、锁定关系 |
| X_WING / SWORDFISH / JELLYFISH | 68–76 / 84–89 / 99–104 | 基准线、覆盖线与阶数 |
| XY_WING / XYZ_WING | 77–83 / 90–92、130–133 | 枢纽、翼和实际候选 |
| W_WING / X_CHAIN / AIC | 93–95、118–121 / 105–107、134–137 / 108–110、122–125 | 逐节点检查路径、候选和强弱链 |
| SIMPLE_COLORING | 96–98、138–141 | 两色分组、同色冲突或夹击 |
| ALS_XZ / BUG_PLUS_ONE | 111–113、126–129 / 142–147 | 两组和锁扣、三值格和额外数字 |
| SKYSCRAPER | 151–158 | 两塔尖、基准线、链顺序 |

- `testEveryTechniqueHasAtLeastFiveKnownExamples` 与误称 PatternVectors 的行为测试 → `testTechniqueExamplesEachProgressAndCoverEveryTechniqueAtLeastFiveTimes`。落子和每个删除必须实际可应用，空动作不计。至少 20 类、每类至少 5 条，涵盖原总数 ≥100、每类 ≥1 和 X_WING、SWORDFISH、AIC、ALS_XZ 各 ≥5；不重复计数。
- 原展示的结构、字数、坐标、动作真实性和三级差异五个矩阵 → `testTechniqueExamplesPreserveEvidenceAndRevealOnlyAtTheRightLevel`。检查非空分段与全文、等级、step 与候选快照不变、模式坐标及高亮、L1 不泄露答案、L2 结论不列结果、L2/L3 有序推理一致、L3 精确列全填数和删除。动作必须来自现有候选的检查由上一项负责。字数 >60 不能证明推理正确，改看具体角色；独立角色、无盘面、旧接口和不一致盘面回退仍在。

## 题库和走盘（b626351）

| 原检查 / 夹具 | 去向与判据 |
| --- | --- |
| `testBundledPuzzleMetadataMatchesHumanSolver`、全库健全性 | `testBundledBankEveryMoveIsSound`：175 题，ID 和初盘分别去重，81 位、合法、完整答案、唯一解匹配。每题只求一次 fast，必须无超时且全解，对照 difficulty、maxTechnique、score 和非空缺的 techniques 集合；之前 fast ≥173 的较弱条件被全解包含。progressive 独立求解，仍须 ≥173 题完成；最多两题停步，不能超时且无可用 finder。两种轨迹都逐步验证真解、给定、动作、候选和重放终盘。 |
| `testWalkingBundledPuzzleProducesReadableHintsAtEachStep` | 同一 fast 重放在每步动作前用完整候选生成三级正文和推理，覆盖至少 4 类技巧；不再从 values 重建候选。≥100 题由 175 题覆盖，>30 字和累计 >20 步不能证明有效进展，改查每步及终局。`testExtremeGameUsingOnlyHints` 的 `ext_001_001` 还要求实际发生纯删除、values 不变、masks 改变，会话与参照盘同步且 AIC 通关。两条路径遇到重复 `(values, masks)` 即失败。`testBoardEntryPointUsesAutoCandidatesAndNilIsHonest` 保留空盘、冲突、满盘和 `000801000…` 的 Board 入口。 |
| `testKnownFormerBadSkyscraperBankBoardIsSound` | 当前 `000080001` 前缀无题库匹配，不能把任意 SKYSCRAPER 最高技巧题叫作历史原题。原筛选的 `hard_001_{005,006,010,017,021,025}`、`hard_002_{001,002,003,005,006,007,010,012,015,017}` 均由全库双轨迹检查，不再重复求解。截图 `000080001009700040…` 的固定答案和禁用坏步保留在 `testScreenshotPuzzleStepsNeverContradictUniqueSolution`；固定候选 `428915067…` 的 9 链 `[53,49,58,60]` 强弱强、仅删 80 的 9，保留在 `testSkyscraperRegressionOnlyEliminatesCellsSeeingBothPincers`。种子 fuzz 是不同证据。 |
| `testDeadlockedBankPuzzlesStopHonestlyWithNoAvailableFinder` 和 `testSolverNeverGuessesOnUnsupportedBoard` | 原先选不到退回首题、解完跳过核心断言或允许两种结果，不能证明停步。`testSinglesStopAtSkyscraperOnHard002005` 固定 `hard_002_005`，验证唯一解、仅 NAKED_SINGLE / HIDDEN_SINGLE 有进展但没解完、无超时、给定和真解候选保留、两种 finder 均耗尽，SKYSCRAPER 仍有动作。`534678102…` 合法但无解的 fast 不得声称完成，归 `testInvalidBoards`。 |

## 会话、每日、设置和调度（61b08f7、be79ea9、5047b75）

| 原检查 / 夹具 | 去向与判据 |
| --- | --- |
| 手填 `test_001` 第 0 格后非空及 `toJSONString` | 能编码不代表可推进。`variant_base` 的 `testHintCursorSkipsAlreadyAppliedStepsOnManualPlay` 要求手填第一步正确、游标为 1、下一步等于脚本第二步且可应用，原手填保留。`testHintCursorWalksSolutionSteps` 另查自动应用。 |
| `testRevealHintMarksCheatAndDoesNotSetBest` | 旧测试没有读取成绩。`test_001` 在 `testHintLevelsCountAndOnlyResultMarksRevealBeforeApplication` 验证前两级不标记、结果级在应用前即标记、第四次仍可用、落子生效；`testRevealHintDoesNotRefreshBest` 保留 200 秒最佳、记录揭示后 60 秒；两模式重载、第四次提示与结算联动仍由 `testHintsContinueAfterRelaunchAndCountTowardCompletionInBothModes` 验证。UI 的「提示，不限次数」只在 `testAccessibleBoardNotesHistoryAndHint` 断言（P0）。 |
| 同表达式比较、同一题库重复查、索引范围 | `testDailySelectionDeterministicAndSameForEveryone` 使用正反序输入分别创建两个题库，`e00…e09`，2026-12-21、22、27、28 分别固定 `e04/e07/e06/e05`，兼顾 v1 与 v2，缺 hard 为 nil。`testDailyCycleUsesEveryPuzzleBeforeRepeating` 保留各难度完整轮转。 |
| `testSettingsCodable`、`testAppearancePreferencesDefaultAndPersist` 和旧设置重复默认值 | `testSettingsDefaultsAndNonDefaultCodableRoundTrip` 唯一负责 `{}` 的 classic、3、开启及 unified、7、关闭、深色往返。旧 JSON 的 9、退役键不回写、仓库保存、陌生枚举按字段降级、未来版本不覆盖及高提示次数旧存档仍单独验证。 |
| `.ocean` 写回 `.ocean`、18 色逐字快照 | `testAppearanceChangesPersistAndResetRestoresDefaults` 从默认改成深色与 unified，经新仓库读取，重置后检查内存与原始存储解码。唯一色板和选项仍由 `testAppearanceOptionsAndDefaults` 负责。无独立锁色要求，色值串与生产常量重复，改由 `testBoardFocusAndTextContrast` 检查浅色文字和原深色层次、对比度；不替代浅深全屏截图。 |
| 生成截止和重置末尾重复的 `timeout: 0` | 统一在 `testGenerationBudgetBoundsAndExpiredWorker` 覆盖 0、负数、非有限、绝对截止。异步过期、取消、重置和库存回退仍独立。 |
| `testHintCardStaysVisibleWithoutAutoClear` 的 0.6 秒 | `test_policy_001` 的 `testHintCardNeverSchedulesAutoDismissal` 观察实际共用的横幅调度入口；先证明 1.8 秒短消息可调度并执行回调，再要求三级提示没有任何自动关闭任务，X 可关闭。`testHintCardReplacedByNewRequestAndClearedByBoardInput` 验证同一步换级、仅选格不消失、正确填数后关闭。 |

## 用户在 Xcode 操作的变异对照（未执行）

先在原代码单跑相关用例取得绿色基线。一次只临时改一处，确认**指定断言**变红，撤销该处后重跑恢复绿色；不提交变异。全库或 UI 用 Regression，其余可在 Quick 单点。若基线已红或修改后仍绿，记录方法、夹具 ID 和 `.xcresult`，不要放宽门槛。

| 临时变异 | 应当失败的证据 |
| --- | --- |
| `GameSession.canRequestHint` 加 `&& hintsUsed < 3` | 第四次请求被拒；两模式不限次、分级计数和恢复后结算检查失败。 |
| `StatsData.latestResults` 去掉 `reversed()` | `testHistoryFiltersBeforeLimitingAndKeepsDuplicateResults` 的全局前三项不再是 `[700,600,120]`。 |
| 在 `CandidateGrid.place` 成功返回前，若有空格，把首个空格的 `cand` 置零（必移除真解） | 全库 `replay` 在首步后报告该题、步号、技巧和丢失候选的格；不能仅靠最终解判断。 |
| 在 `GameSession.applyHintResult` 的删除分支跳过 `notes[e.cell] = m` | `ext_001_001` 第一个删候选步骤的实际笔记与参照掩码不符。 |
| 将 `showHintBanner` 的 `dismissAfter: nil` 改为 `.seconds(12)` | `testHintCardNeverSchedulesAutoDismissal` 立即检测到调度，无须等待 12 秒。 |
| `solveFast` 忽略 `allowed`，直接用完整 `techniqueOrder` | `hard_002_005` 越过单数技巧边界，限定停步测试失败。 |
| 将 `hard_002_005` 的 `score` 临时加 1；另一次将 L1 结论临时改为 `facts.resultText()` | 分别触发全库 fast 评分不一致、三级矩阵提前泄露动作。 |
