# P3 资源归属与交付检查

基线 `24452f3`。本阶段只做静态审阅和两份计划的 `build-for-testing`，未运行测试、出题专项或归档。编译能确认资源复制任务，不能代替读取、解码、行为断言或 Release 包检查。

## 资源合同（`2c14a3a`）

`project.xcproj` 原先把 `SudokuGame/Resources` 额外分配给单元测试，App 又包含整个 `SudokuGame` 目录。现在两个目标各自只包含自己的源目录。两份技巧 JSON 原样迁入 `SudokuGameTests/Resources`，不靠宿主兜底。宿主式测试构建的 App 可以内嵌 `.xctest`，不要对这个 Debug 产物套用 Release 检查。

| 来源 | 用途与失败信号 |
| --- | --- |
| `SudokuGameTests.xctest` → `technique-examples.json` | 159 条、20 类。`TechniqueFixture.all()` 严格解码并缓存，`testTechniqueExamplesEachProgressAndCoverEveryTechniqueAtLeastFiveTimes` 和 `HintPresentationTests` 验证命中、进展及三级证据。 |
| `SudokuGameTests.xctest` → `techniques-patterns.json` | 72 条、17 类。保留 `testPatternVectorsFileIsWellFormed` 的至少 60 条门槛，检查技巧、81 格值及独有的 `emits` 落子或删候选结构。它不是第二套 finder 选步顺序金样。 |
| 宿主 `Bundle.main` → `puzzles.json` | 生产题库仅保留一份。Quick 通过 `hard_002_005` 和 `ext_001_001` 等具名用例读取，Regression 额外覆盖 175 题及每日轮转。 |
| Release App | `tools/verify-release.sh` 在本地归档后要求 `puzzles.json`、`PrivacyInfo.xcprivacy` 在平台资源目录存在且整包各一份，校验隐私清单格式，在整个 App 内拒绝两份测试 JSON。保留签名和团队校验（`unsigned` 明确跳过签名），不纳入 XCTest。 |

## 离线生成（`49e458d`）

`tools/check-generation.sh` 在编译前向标准错误打印独立临时目录，保留可执行文件与模块缓存，失败也不主动清理。`GenerationAudit.swift` 保持固定种子、每难度默认 200 次和生产预算；输出验证数、fallback、P95、P99、max。计时不包括唯一性及逻辑复验。此专项不替代 Quick 单题和 Regression 多样本。外层探索脚本未检查或改动，后续若要重新生成夹具，先另行确认其归属和输出路径。

## 用户验收

1. 在 Xcode 的 `SudokuGame` 方案，固定 iPhone 18 Pro 模拟器、默认字号与显示区域。分别运行默认 Quick、Regression。记录各自 `.xcresult` 的发现、跳过、实际执行、失败、重试、耗时；单元宿主启动和 UI 启动分开计。Quick 不应运行 UI。静态估算 Quick 111 个单元，Regression 121 个单元和 10 个常规 iPhone UI；不含 `DEBUG && HINT_PLAYTHROUGH` 专项。
2. 逐个核对 UI 启动活动：原估算 18 次，现估算 11 次（9 次单启动，后台终止恢复 2 次）。统计页应在同一进程经设置切换浅深色。分别看两种外观的全屏附件，核对统计、继续卡片、最后一格和完成页；检查游戏页棋盘、键盘、锁定、笔记滑动、提示下缘和正文滚动。再用 iPhone 14 Pro 真机验收。
3. 按 [P1](test-coverage-migration-p1.md) 和 [P2](test-coverage-migration-p2.md) 一次做一个失败对照，先绿、变异后指定断言红、还原后再绿。资源对照可临时将旧向量首个 `emits` 的 `cell` 改为 81，确认格式测试指出第 0 条；还原后重跑。不提交变异。发布前另行做签名归档检查，不以测试构建替代。
