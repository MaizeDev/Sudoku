# iPhone 14 Pro 性能优化交接

**当前：P1、P2、P3 已完成，下一会话只接手 P4。** 只在被要求继续本次性能任务时接手。先读 `AGENTS.md`；每个阶段用一个全新会话，严格串行。

## 范围和约束

- 原请求：全面排查并直接优化启动、开局、静置、一键笔记、连续选格及提示时的内存与 CPU，分窗口完成，保留玩法、视觉、无障碍及存档兼容性。2026-12-31 开始（本机 UTC+08:00），无指定截止时间，无定时任务。不要启动应用、运行测试或自行真机验证。
- 工作目录 `/Users/wheat/Desktop/Github 项目/Sudoku/SudokuGame`，Codex 项目 `Sudoku` 的内层 Git 仓库；`main` 跟踪 `origin/main`，起点 `a15c252`。外层同名远端无本地提交，仅放本地导航 `AGENTS.md`，不要在那里做 Git 写操作。
- 起点已有用户改动：`SudokuGame.xcodeproj/xcshareddata/xcschemes/SudokuGame.xcscheme`（修改）、`docs/test-redundancy-audit-2026-12-30.md`（未跟踪）。不改、不暂存、不还原。只按文件暂存自己的成果；逐项复核差异与本地提交。遵守用户全局废纸篓及删除日志规则，不清理生成文件。
- 每阶段：读交接 → 核对 `git status -sb`、`git log --oneline a15c252..HEAD` → 聚焦审查、实施有证据的优化、补回归用例 → 只做 `xcodebuild -project SudokuGame.xcodeproj -scheme SudokuGame -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build-for-testing` → 复核提交 → 更新本文件并提交 → 新建下一会话并停止。交接记录写代码提交、核验结果、未提交项、阻塞和下一动作；交接文档自身提交以 git log 为准。若无法安全续接则停止并告知用户。
- 完成条件：各阶段均有审查结论、可行修复和编译记录；最后复核 `git diff --check a15c252..HEAD`、总差异和提交历史，全部完成后才推送 `origin/main`，交用户在 Xcode 测试及真机复测。推送失败报告真实状态；末阶段不再新建会话。

## 真机原始数据（用户报告；构建配置、静置 CPU、退出后走势未知）

首页 26.6 MB → 难度 31.6 → 开局瞬间 59 → 静置 46–51.8 → 一键笔记 73 → 稳定 63–69 → 随意点击 74 → 静置 67.7–72.5 → 提示 71–74.6。操作 CPU 最高 66%。不能据此认定泄漏，也不能假定是哪一条调用路径导致峰值。

## 串行计划

|阶段|范围与验收|状态|
|---|---|---|
|P1|静置计时、自动存档、暂停/退出重复工作。验证秒数、发布范围及写入次数，保留完成结算。|已完成|
|P2|棋盘与一键笔记：审查 `BoardGridView`、`NoteGridView`、高亮/冲突和候选数显示；减少视图与更新开销，保留提示标记、主题与无障碍。|已完成|
|P3|交互热路径：连续选格、数字锁滑动、输入、撤回重做、计分和操作存档。排查重复计算、无效发布、队列/历史增长；不牺牲操作正确性或恢复能力。|已完成|
|P4|启动/开局、题库、后台出题、提示预热与讲解，排查并发重算、常驻对象、动画及离场取消。核对退出和再入的生命周期，保留继续游戏。|待接手|
|P5|跨阶段审查残余热点及回归，汇总证据与未验证项，最终编译、核对并推送。给用户同题同配置复测清单（含静置 CPU、退出 30 秒及多轮进出、浅深色）。|待接手|

## 交接记录

- P1 开始：基线和规则已记录，未推送。入口 `SudokuGame/State/AppModel.swift`、`SudokuGame/UI/GameView.swift`、`SudokuGameTests/GameTimerTests.swift`。

### P1 → P2（2026-12-31，UTC+08:00）

- 规则和基线 `e0d6825`；计时隔离 `5db137c`；离开对局写盘去重 `ccb339c`。原先 0.25 秒调度、每整秒发布整个 AppModel，每 5 秒存档还会发布非 UI 快照和重复开局标记。现为 1 秒调度，整秒只通知 `GameTimerStat` 订阅的 `LiveSession`，`model.session` 仍是读写对局的入口。重开时重新对齐首个 tick，保留单调时钟、暂停/完成补秒和 5 秒自动存档。返回首页、切后台由两次写盘合为一次。`ScoreRules` 未完赛时不使用时间奖励。
- 新增 `GameTimerTests` 的 `testIdleTicksAndAutosaveOnlyNotifyTimerView`、`testLeavingPlayingGameSavesSettledTimeOnlyOnce`，真实计时订阅移至 `liveSession.$value`。iPhone 18 Pro 两次 build-for-testing 均成功，仅见无 AppIntents 依赖的元数据跳过警告。未启动应用、未运行测试、未在真机测量；不能据此量化收益。
- 初始两项用户改动仍在，阶段代码均已本地提交，无阻塞、无推送、无定时任务。P1 交接后不再改动。P2 先看 `SudokuGame/UI/BoardGridView.swift`、`NoteGridView.swift` 与 `HintMarks.swift` 的逐格渲染及候选数标注，确认真实路径再改，保留主题、提示和无障碍；用单独会话交接 P3。
- 留给 P3：`GameSession.toSave` 每次创建 ISO8601DateFormatter，检查编码和无效写盘；留给 P4：开局同时触发后台预生成和 `prepareHintsIfNeeded()`，检查取消、缓存发布与生命周期。以上均为静态线索，不是已证实的真机瓶颈。

### P2 → P3（2026-12-31，UTC+08:00）

- 从 `9a9dd14` 接手。`68fb954` 将 27 个单元的逐数字字典和数组分组改为位掩码扫描，只有重复单元再扫一次标出全部冲突格。`c79831c` 将高亮、动画开关、提示区域和结论整理移出逐格路径，按格比较显示、交互及朗读状态；主题仍由环境驱动。棋盘仍会派生 81 个轻量状态，非整盘免更新。
- `11efe97` 普通笔记每个有候选的格子使用一个 Canvas，遍历实际显示的候选位，不再为每格布置九个子视图。保留圆底、删候选、选中反色、格级 VoiceOver 和点击。`7eaede2` 讲解层每帧只排序一次标注格，直接读证据掩码，按需放置候选，保留逐数字动画和链端点。未改一键笔记的填充和撤回语义。
- 新增 `BoardRenderingTests`（选格影响范围、显示优先级、提示阶段、朗读、笔记位置与删除线），补 `GameInputTests` 冲突消退及 `SolverSoundnessTests` 讲解掩码断言。P2 五次指定 iPhone 18 Pro build-for-testing 均成功，仅见无 AppIntents 依赖的元数据跳过警告；`git diff --check 9a9dd14..HEAD` 通过。未启动应用、运行测试或真机测量。P5 提醒用户对比一键笔记前后内存/CPU 和浅深色全屏截图，检查候选居中、选中与锁定反色、提示删线和链端点、逐帧讲解、VoiceOver 及撤回；Canvas 实际开销与视觉仍待验证。
- 两项原有用户改动未触碰。无阻塞、无推送、无定时任务。P2 完成交接后停写。P3 只接手交互热路径，先看 `AppModel.swift` 的 `tapCell` / 锁号手势、`GameSession` 的输入/历史/存档、`GameView` 数字键及计分派生，确认重复计算再改。留给 P4：`BoardGridView.walkthrough` 和 `HintPanelView.walk` 都在构造 `HintWalkthrough`，且面板 `beats` 反复读取，审查如何按提示与笔记生命周期复用；未实测其占比。

### P3 → P4（2026-12-31，UTC+08:00）

- 从 `079e163` 接手。`65ba81f` 去除同格同号、无效输入和重复模式同步的无效发布，保留触感、声音和同格切换笔记。`8e485ed` 在 `LiveSession` 只按相关输入变化刷新冲突、已填完数字、实时得分，选格不再重算；一次扫描解盘统计数字，波纹只检查所属三个单元并复用已完成数字。完赛仍独立计算时间与零失误奖励。
- `a13a185` 锁号未过拖动阈值时按首次经过顺序暂存格号（最多 81 个），同格移动跳过交点排序。`2a5716f` 每批同步触摸回调有改动才存一次，不等抬手；数字逐格检查首错、自动解锁和完赛，笔记一次发布、逐格留历史。`1330647` 避免擦除及撤回重做时改写无变化的棋盘或笔记数组。`1f59aa3` 存档改用 ISO8601Format、取消对局 JSON 键排序、两层版本保护合为一次探测，仍检查外部覆盖，保留 v1 格式。
- P3 新增 `GameInputTests`、`GameSaveTests` 用例，复用 `GameTimerTests` 的 SaveSpy。六次指定 iPhone 18 Pro build-for-testing 均成功，仅见无 AppIntents 依赖的元数据跳过警告；`git diff --check 079e163..HEAD` 通过。未启动应用、未运行测试、未测真机。没有新增异步存档队列；为保留完整恢复与撤回能力，未截断历史，写入仍同步编码整份存档，长局成本随操作量增长。P5 请提醒用户比较连续选格和长局输入的 CPU、内存及响应，复测锁号长按轻移、快速跨格、首错停笔、填满自动解锁、笔记增删、继续游戏后逐格撤回重做、分数与波纹。
- 原有两项用户改动仍在，阶段代码均已本地提交。无阻塞、无推送、无定时任务。P3 交接后停写。下一会话仅 P4：从 `AppModel` 初始化、`loadGame`、`PuzzleBank`、`PuzzleGeneration`、提示预热与讲解开始，检查后台生成与求解的并发/取消、缓存和进出对局生命周期，参考 P1/P2 留下的线索；保留继续游戏和 P3 `LiveSession` 派生值更新。完成后另开同项目 local 新会话交接 P5，最终复核完成才推送。
