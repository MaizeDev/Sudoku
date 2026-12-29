# Sudoku 分阶段代码审查报告（2026-12-29）

## 本轮结论

本轮静态审查未确认需要立即修复的代码缺陷。应用及测试目标通过 iPhone 18 Pro 模拟器目的地的 `build-for-testing` 编译。按仓库验收约束，没有启动应用或执行任何测试；iPhone 14 Pro 真机验收仍由用户完成。

本报告记录的是本次实际完成的审查和构建，不代表已连续投入或完成 12 小时。后续阶段可继续基于此报告追加审查。

## 仓库与约束

- 有效 Git 仓库位于 `SudokuGame/`，当前分支为 `main`，远端跟踪分支为 `origin/main`；外层目录不是项目 Git 仓库。
- 项目要求只编译应用与测试目标，不启动应用、不运行测试；用户在 Xcode 运行测试并在 iPhone 14 Pro 真机验收。
- 模拟器构建目的地固定为 iPhone 18 Pro。

## 审查范围

- `State/SaveValidation.swift`：存档 schema、棋盘格式、每日日期、计数范围、状态与完成盘面一致性、给定格约束、笔记掩码和撤销/重做操作字段范围。
- `State/GameSession.swift`：存档恢复、暂停恢复、完成状态、提示请求门禁、提示安全性、脚本游标推进及提示应用。
- `State/AppModel.swift`：恢复会话、输入模式同步、计时锚点与周期性持久化路径（按关键调用点审阅）。
- `State/StatsEngine.swift`：完成与放弃计数、最近结果窗口、主力难度、每日挑战连胜日期边界。
- `UI/GameView.swift`：按关键调用点检查输入模式和数字锁状态的绑定；没有进行画面运行验收。
- 现有状态/策略测试及 UI 测试源码：确认相关回归覆盖存在；没有执行测试。

## 审查记录

1. **存档校验**：已检查存档版本、题目 ID、棋盘与掩码长度、计数范围、状态枚举、每日日期格式和完成状态与解盘匹配；操作记录只允许操作空白初始格，且数字和掩码限定在有效范围。未发现本轮可确认缺陷。
2. **恢复与计时**：暂停存档恢复后会切回 playing，由首页继续路径进入对局；计时使用单调时间锚点，显示值不回退，并按间隔持久化。未发现可确认缺陷。
3. **提示与操作历史**：提示只在 playing 且无错填时请求；缓存步骤会在当前候选网格复核安全性；应用提示会生成操作记录，撤销/重做历史参与存档。提示游标在存档恢复时从头重置，代码注释说明这是为重新播放提示脚本；已应用步骤会按盘面跳过。未发现与既有意图冲突的行为。
4. **统计与日期**：每日连胜只对今天完成的挑战计数，展示时允许把昨天的连胜延续显示到今天；重复计入同一天会被忽略。普通完成统计和每日连胜分开处理。未发现可确认缺陷。
5. **界面**：只做源代码级状态绑定审阅。没有截图、启动应用或交互验收，因此本轮不对布局、截断或真实触控反馈作结论。

## 构建证据

命令：

```sh
xcodebuild build-for-testing -project SudokuGame.xcodeproj -scheme SudokuGame \
  -destination 'platform=iOS Simulator,id=725F4E92-009C-4BEA-B3B8-0A35F159FBAA' \
  CODE_SIGNING_ALLOWED=NO
```

结果：`TEST BUILD SUCCEEDED`。构建依赖图包含 `SudokuGame`、`SudokuGameTests` 和 `SudokuGameUITests`。本命令只编译测试包，没有运行测试。

## 未完成项与验收边界

- 未运行单元测试或 UI 测试，符合项目约束；由用户在 Xcode 执行。
- 未启动应用，未做模拟器截图或视觉验收。
- 未做 iPhone 14 Pro 真机验收，由用户完成。
- 任务提出 12 小时分阶段工作；本报告只记录当前已完成阶段，不声称已经历满 12 小时。

## 后续阶段补充（2026-12-29）

### 阶段：棋盘输入域与求解器边界

- 复核 `Board`、`BruteSolver`、`LogicSolver`、题目生成/变体和 `PuzzleBank` 的核心调用路径。
- 确认并修复：`Board(values:)` 是公开入口，而 `Board.isValid` 原先会直接把任意非零字节转成候选位。大于 9 的输入不属于 Sudoku 数字域，却可能被误判为有效。现在先拒绝所有大于 9 的值；`BruteSolver.countSolutions` 等基于 `isValid` 的入口也因此安全拒绝该盘面。
- 在 `SolverSoundnessTests.swift` 增加回归测试源码，覆盖 `isValid`、`isComplete` 与解计数结果。遵循仓库约束，仅编译，不执行测试。
- focused diff 通过 `git diff --check`，提交：`c00daac fix: reject out-of-range sudoku values`。

### 针对性构建

```sh
xcodebuild -project SudokuGame.xcodeproj -scheme SudokuGame \
  -destination 'platform=iOS Simulator,id=725F4E92-009C-4BEA-B3B8-0A35F159FBAA' \
  build-for-testing
```

结果：`TEST BUILD SUCCEEDED`。目标依赖图包含应用、单元测试与 UI 测试 target；命令没有运行测试或启动应用。该次命令未设置 `CODE_SIGNING_ALLOWED=NO`，模拟器构建使用本地 ad-hoc 签名。

### 当前阶段结论

第二阶段继续审阅了题目变体/生成预算、每日选题、存档验证及统计计数路径，暂未确认其他需修改的缺陷。UI 目前仍以源代码级审查为限；尚未做屏幕运行、视觉或触控验收。12 小时任务仍须按阶段继续，当前累计时间不能表述为完成 12 小时。

### 阶段：统计日期边界、持久化与 UI 源码复核

- 统计展示边界复核发现：`displayedStreak` 原先只检查日期差 `<= 1`，未来日期得到负差值时也会错误展示当前连胜。现已限定为 `0...1`，并在 `SudokuGameTests.swift` 添加未来日期回归测试源码。
- 固定 iPhone 18 Pro 模拟器目的地再次执行 `xcodebuild build-for-testing`，结果 `TEST BUILD SUCCEEDED`；构建依赖包含应用、单元测试与 UI 测试目标。没有启动应用，也没有执行测试。
- focused diff 与 `git diff --check` 通过；独立提交 `733b4f1 fix: hide streaks from future dates`。
- 复核 `Persistence.swift` 的损坏数据备份/隔离与较新 schema 只读保护；复核 `AppModel` 的暂停、后台、恢复、放弃、重开及返回首页路径；复核 UI 测试源码对核心入口、暂停恢复、每日挑战和统计/设置导航的覆盖。未确认新的需修复缺陷。
- UI 审查仍限于源代码。未启动模拟器应用或收集截图，因此不对排版、截断和真实操作反馈作结论。

### 当前阶段结论

当前已发现并修复两项输入/日期边界缺陷，分别有针对性回归测试源码和 build-for-testing 证据。其余已审阅范围未发现可确认缺陷。本任务提出持续 12 小时分阶段工作；当前记录只反映已完成阶段，不能视为满 12 小时。最终真机验收仍需用户在 iPhone 14 Pro 上完成。

### 阶段：Board 可变存储边界

- `Board.values` 是公开可变数组，虽然初始化器要求 81 格，调用方仍可在之后缩短或扩长数组。`isValid` 之前只检查数字范围，短数组可能在行遍历时越界；`candidates()` 及 `CandidateGrid(board:)` 也会按 81 格访问。现在 `Board` 共用 `hasValidCells` 检查长度恰为 81 且每个值都在 0...9，非法盘面被判无效、候选统一为零；`CandidateGrid` 防止数组长度异常时越界，基础逻辑求解器也会拒绝无效盘面。
- `Board.string` 对大于 9 的字节现在按格位写出 `?`，不再将任意值加到 ASCII 起点形成非预期 Unicode 字符；加入扩长/缩短数组与大字节回归测试源码。
- 固定 iPhone 18 Pro 目的地执行 `xcodebuild build-for-testing` 两次，第二次覆盖全部边界防护，`SudokuGame`、`SudokuGameTests`、`SudokuGameUITests` 均进入构建，结果 `TEST BUILD SUCCEEDED`。仅编译，未运行测试或启动应用。出现 App Intents metadata skipped 提示（项目无 AppIntents.framework 依赖），未影响构建。
- `git diff --check` 通过；本阶段 focused diff 已复核，修复提交为 `60cdeab fix: guard malformed board storage`。


### 阶段：对局交互与 UI 测试源码复核

- 核对 `GameView.swift` 的暂停/错误次数遮罩、恢复入口、对局工具行、数字锁定有效性、键盘输入门禁和提示面板切换。
- 核对 `BoardGridView.swift` 的选格、同数/冲突/提示状态展示，以及无障碍标识的生成路径。
- 抽查 UI 测试源码覆盖的锁定数字在笔记模式下解除、数字键盘底部留白、提示面板滚动、暂停恢复和每日挑战完成流程。
- 以上均为源码审查，没有启动应用、运行 UI 测试或采集截图；因此不对视觉观感、实际触控反馈或设备适配下结论。未确认需修复的新缺陷。
- 更正前一阶段记录中的提交号：Board 可变存储边界修复实际提交为 `60cdeab`（此前误记为 `142a08a`）。

### 当前阶段结论

本阶段没有代码改动，focused diff 仅涉及审查报告；当前审阅结论限于上述静态源码范围。12 小时分阶段任务继续进行，最终仍需在全部请求范围完成后复核历史与工作树并推送，再由用户在 iPhone 14 Pro 真机验收。


### 阶段：首页、每日挑战与统计/设置导航复核

- 复核首页日历日期状态分流：已完成日期打开成绩摘要，有进度的当日挑战继续当前会话，尚未开始日期进入难度选择；未来日期禁用。
- 复核继续卡片的日期刷新（系统跨日通知与应用回前台）、普通/每日挑战标题和进度摘要；复核新局替换确认与每日挑战替换确认的状态清理。
- 复核每日挑战启动门禁：禁止未来/非法日期及重复完成日；存在进行中挑战时继续原局，替换有进度对局需经确认。统计页与设置页的展示/重置入口也已抽查。
- 未确认需修复的新缺陷。属于静态源码审阅，没有运行应用或测试，也没有做截图视觉验收。

### 当前阶段结论

导航与日期状态的主要源码路径相互一致。实际跨日刷新时机、日历触控与统计/设置布局仍需用户运行 UI 测试并在 iPhone 14 Pro 验收。分阶段任务继续进行。

### 阶段：公开提示步骤输入校验

- 复核 `GameSession.applyHintResult`：`HintResult` / `SolveStep` 可由外部公开构造，原应用路径依赖步骤有效且可能对无效格位索引候选数组。新增应用前校验：步骤必须包含动作；模式格位和动作格位需在棋盘范围内；placement 只能填当前空白非题目格、数字需在 1...9、数字必须仍为候选且与题目解答一致；elimination 只能删除当前候选且不能删除解答数字；拒绝重复 placement/elimination 以及 placement 与 elimination 共用格位；证据网格必须匹配当前候选状态。
- 在 `StateAndPolicyTests.swift` 加入回归测试源码，覆盖越界格位、数字 0、与解答不符的 placement、删除解答数字、重复 placement 和动作格位重叠；逐项断言操作失败且会话状态完全不变。既有成功路径 fixture 的填数与样例解答相符。
- `git diff --check` 通过。按固定 iPhone 18 Pro Simulator 目的地执行 `xcodebuild build-for-testing`，应用、单元测试和 UI 测试目标构建成功（`TEST BUILD SUCCEEDED`）。没有运行测试或启动应用。
- 本阶段 focused diff 包含 `GameSession.swift` 与 `StateAndPolicyTests.swift`，验证通过；独立提交：`340fd0a fix: validate externally supplied hint steps`。

### 当前阶段结论

提示步骤边界防护已加入，编译验证通过；回归测试尚未执行，需用户在 Xcode 执行。无模拟器视觉检查或 iPhone 14 Pro 真机验收结论。

### 阶段：CandidateGrid 公共输入边界

- 复核公开 `CandidateGrid(values:cand:)` 构造器及 `isUnsolved`、`unsolvedCells`、`positions`、`place`、`eliminate`、`singleCandidate`。发现数组长度不为 81 或 cell/digit/unit 参数越界时，部分公共方法会直接索引数组或调用位掩码函数，存在崩溃风险。
- 为这些方法添加存储长度、cell、digit 和 unit 范围检查；无效查询返回空/false/nil，避免非法输入导致越界。新增回归测试源码覆盖过短、过长数组及越界参数。
- 固定 iPhone 18 Pro 模拟器目的地运行 `xcodebuild build-for-testing`，应用、单元测试和 UI 测试目标编译通过（`TEST BUILD SUCCEEDED`）。首次编译发现测试变量需要声明为 `var`，已修正后重编成功。未运行测试、未启动应用。
- `git diff --check` 通过。修复和回归测试 focused diff 已审阅并提交：`38bbe80 fix: validate candidate grid inputs`。

### 阶段：求解器超时参数边界

- 检查 `HumanSolver.solve` 与 `solveFast` 的单调时钟截止时间创建。发现公开超时参数未经验证即转换为 `UInt64` 纳秒；负数、NaN、无穷大或过大值可能触发数值转换/加法陷阱。
- 两个求解入口现在共用安全截止时间计算：非正数和非有限输入立即到期，过大的有限超时饱和到时钟整数上限。新增回归测试源码覆盖负数、NaN 和正无穷两种求解路径。
- 固定 iPhone 18 Pro 模拟器目的地执行 `xcodebuild build-for-testing`，结果 `TEST BUILD SUCCEEDED`，应用、单元测试和 UI 测试目标均编译；未运行测试或启动应用。
- `git diff --check` 通过；focused diff 已复核并提交：`dada6d2 fix: clamp solver timeout deadlines`。

### 阶段：求解器技巧档位跳跃边界

- 继续复核 `solveFast` 参数边界时发现，`bandJump` 直接参与整数加法。外部传入极大值时，求解先推进到较高技巧档后再次跳级，可能发生 `Int` 溢出。
- 将有效跳幅限制在技巧表数量内，并扩展高阶技巧求解回归用例使用 `Int.max` 输入。
- 固定 iPhone 18 Pro 模拟器目的地执行 `xcodebuild build-for-testing`，结果 `TEST BUILD SUCCEEDED`；没有运行测试或启动应用。
- `git diff --check` 通过；focused diff 已复核并提交：`6201300 fix: bound solver band jumps`。

### 阶段：本地持久化与会话恢复复核

- 复核 `LocalRepository` 对设置、活动存档、统计、每日记录、近期题目及近期盘面变体的读写；核对旧字段缺省迁移、未知未来 schema 保护、单 key 损坏隔离、坏数据副本保留及用户重置路径。
- 复核 `SaveData.isValid(for:)` 与 `GameSession(puzzle:save:)`：覆盖棋盘/解盘对应关系、固定格、笔记范围、计时与计数边界、模式日期、撤销/重做操作坐标及完成状态；启动恢复会暂停会话并在“继续”时恢复计时，日切时每日局转普通局。
- 检查现有持久化回归测试源码，包含旧版存档恢复、未来 schema 不覆盖、无效存档隔离且不影响其他键、损坏副本重置、每日记录和统计一致性。
- 本阶段源码审查未发现足以确认的新缺陷，因此没有改动运行逻辑或新增测试。尚未运行应用或测试；也未执行构建，因为没有源码变更。实际恢复体验仍需按项目约束交由用户在 iPhone 14 Pro 验收。

### 阶段：对局 UI 交互与 UI 测试源码复核

- 复核 `GameView` 的暂停/错误上限遮罩输入门禁、完成提示 sheet、竖屏/横屏布局分流、键盘操作和提示面板切换；复核工具按钮对撤销/重做/提示状态的禁用条件及可访问性标识。
- 复核棋盘格点按与提示标记的触控层级，并检查 UI 测试源码现有覆盖：新局、填数、暂停/恢复/重开/放弃、设置、锁定数字键、笔记与撤销提示、后台恢复、每日挑战与日历摘要等。
- UI 源码审查未发现足以确认的新交互缺陷。项目要求实际全屏截图、固定 iPhone 18 Pro 模拟器并检查浅/深色外观；本阶段遵守不启动应用、不运行 UI 测试的约束，因此只记录源码审查，布局视觉仍待用户 iPhone 14 Pro 验收。

### 阶段：题目生成的时间预算

- `37d3b5a`：生成任务与超时任务现在共用请求开始时算出的截止时刻，任务排队不再额外延长预算。非正数和非有限值按立即到期处理，极大有限值限制到可表示的整秒范围。
- `StateAndPolicyTests` 增补预算边界与已过期请求的测试源码，覆盖零预算回退和非数值预算下的异步结束。已检查改动差异及空白字符，固定目的地 `build-for-testing` 成功，未运行测试。
- 待验收：在 Xcode 执行上述用例；真机连续换题时确认最终显示最近一次选择的难度，生成超时后仍能进入可玩的回退题。
