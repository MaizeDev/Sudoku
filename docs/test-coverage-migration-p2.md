# P2 测试分层与定位

基线 `2058524`，截至 `2497d59`。以下是源码与计划的静态说明，不是运行、耗时或真机结论。

## 从 StateAndPolicyTests 迁移

`c04ecf4` 按领域拆分，原文件只留下 `StateTestCase` 共享夹具。输入、提示、设置、存档、结算和每日分别在 `GameInputTests`、`GameHintTests`、`GameSettingsTests`、`GameSaveTests`、`GameCompletionAndDailyTests`。除下表外，按原方法名搜索。普通模型使用独立仓库，关闭实际后台出题、提示预热和短消息调度；需要跨模型恢复时由用例显式传入同一仓库。

| 旧方法或场景 | 现位置和证据 |
| --- | --- |
| `testTimerActuallyCountsUpWhilePlaying` | `GameTimerTests.testRealTimerPublishesElapsedSeconds`（Regression）保留真实时钟、主循环 Timer 和发布订阅；等非零秒事件，不限制忙时最多走几秒。 |
| 暂停、恢复、重开、完成、最后一秒 | `GameTimerTests` 原方法改用手动时钟和模型实际注册的回调。暂停结算并保存 3 秒，暂停期间迟到回调无效，恢复后到 4 秒；重开从 8 秒归零，再过 2 秒完成。两种最后一格输入仍核对 7 秒结算、每日记录、统计和存档。 |
| `testTimerPersistsEveryFiveSecondsAndNotEveryTick` | `0a8df35` 的 `SaveSpy` 逐次解码 `StoreKeys.save` 实际写入，检查 4→5 和跳过 10 后写入 `[0, 5, 12, 17]`。`testRecentManualSaveDebouncesAutomaticWrites` 另查手动写入后的 4.5 秒防抖，防抖和计时共用单调时钟。 |
| `testGenerationDeadlineAndResetDiscardLateResults` | `4002a13` 的 `GameGenerationTests`：`testExpiredGenerationFinishesOnceWithRealScheduler`（Regression）接真实非有限预算请求；`testWorkerMustFinishStrictlyBeforeBudgetAndCannotFinishTwice` 查默认 2 秒截止的前、正、后 1 毫秒及重复交付；`testResetDiscardsPendingOpenerAndPrefetchResults` 在重置后主动交付旧回调，不能开局、填缓存、记样本或写存档。 |
| `testGenerationTimeoutOpensMatchingInventoryAndBackgroundCancelsReplacement` | 原名移至 `GameGenerationTests`。零预算回退到 `fallback_hard`，主线程先输入 4，再等待真实预热任务写回；旧回调不能完成新请求，切后台后迟到的替换结果不能覆盖原题和进度。 |

## 计划与用户验收

- Quick 只选单元。保留 `20261230` 单题 12 空格生成、唯一解和三级提示重放，截图坏步、固定摩天楼链、`hard_002_005` 限定停步、`ext_001_001` 全提示及每日题 ID 金样。没有固定 sleep、轮询或 `Task.yield()`。
- Regression 包含 Quick、常规 UI 和 Quick 跳过的 10 项：真实 Timer 和过期调度、175 题双轨迹和全轮转、两组 fuzz（`0x5EED_2026`、摩天楼 `0x51C7_2026`）、多样本挖洞、两组变体及固定 `20261222` 的 medium 工厂 8 秒预算。真实调度的 XCTest 等待上限用于防事件丢失，不替代业务截止。63 步 UI 专项仍需独立编译条件。
- 在 Xcode 对照两份 `.xcresult` 的实际发现与筛选、重试、冷启动和耗时。可按 P1 文档方式逐个做失败对照：自动保存改成仅整 5 的倍数触发，应丢失 12 秒补写；去掉手动保存防抖，应在第 5 秒多写；生成截止从 `<` 改为 `<=`，应错收正好抵达的结果；去掉请求 ID 校验，应让迟到结果污染已取消或新请求。每次还原后重跑，不提交变异。
