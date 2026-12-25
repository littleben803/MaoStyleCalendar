# 应用内评分引导策略（App Store Review Prompt）

更新日期：2026-12-24  
适用范围：`MaoStyleCalendar`（iOS 主 App，可作为兄弟日历产品线统一复用基线）

本文件记录《毛选日历》应用内评分弹窗的合规红线、频控参数、高满足触发点、全页面承接方式及后续迭代维护规则，确保在**严守 App Store 审核规范**的前提下最大化真实好评率。

---

## 1. 合规红线（不可突破）

依据 Apple App Store 审核指南 **5.6.1（App Store Reviews）** 与 Human Interface Guidelines：

1. **只使用系统原生 API**：统一通过 SwiftUI `@Environment(\.requestReview)` 发起评分请求，禁止自制「喜欢 / 不喜欢」二选一分流弹窗（Review Gating）。
2. **禁止任何形式诱导**：不得以解锁功能、延长试用、赠送模板或积分换取评分。
3. **禁止在核心任务途中打断**：不得在首次启动、开屏/新手引导、阅读正文途中、付费墙弹出期间或系统分享面板展开期间触发评分。
4. **始终保留主动入口**：设置页「信息」分区首位保留直达 App Store 写评论页的手动入口（`action=write-review`），不受原生弹窗频控限制。
5. **尊重系统配额**：Apple 系统层对同一 App 在任意 365 天内最多展示 3 次原生弹窗，且会对已提交过评分的用户自动静默抑制；本地策略不尝试绕过系统机制。

---

## 2. 本地频控与持久化规则

实现位于 `ios-client/Native/App/TodayView.swift` 中的 `CalendarReviewPolicy`（`@MainActor`，`#if os(iOS)`）。

### 2.1 核心参数

| 参数 | 当前值 | 设计原因 |
| --- | --- | --- |
| 本地冷却期 `cooldownSeconds` | **14 天**（`14 * 86400`） | 避免 90 天过长错过高热情窗口；首次未点时两周后可在下一个高满足时刻再承接，充分利用苹果每年 3 次额度 |
| 单版本请求上限 `maxRequestsPerVersion` | **2 次**（按 `CFBundleShortVersionString`） | 同一大版本内最多请求 2 次，升级新版本后自动重置计数 |
| 首日深读阈值 | **当日深读 ≥ 2 篇不同语录**（单篇停留 ≥ 5 秒） | 抓住安装首日内容认同度最高的用户，不必强制拖到次日导致流失 |
| 留存回访阈值 | **安装 ≥ 24 小时 + 访问 ≥ 2 个自然日 + 深读 ≥ 1 个自然日** | 承接每天看一眼、未触发功能型满足点的稳定回访读者 |
| 触发延迟 | **1.2–1.4 秒** | 给用户留出完成动作后的呼吸感（看完 Toast / 关闭详情页后自然弹出），不生硬突兀 |

### 2.2 `UserDefaults.standard` 键清单

| Key | 类型 | 用途 |
| --- | --- | --- |
| `review.firstVisit` | `Date` | 首次打开今日页时间 |
| `review.visitDays` | `[String]`（上限 3） | 去重后的访问日期（`YYYY-M-D`） |
| `review.readingDays` | `[String]`（上限 2） | 去重后的深读日期（单篇停留 ≥ 5 秒） |
| `review.readPackIDs` | `[String]`（上限 5） | 去重后的已深读语录 `contentID` 列表，用于判断首日深读 ≥ 2 篇 |
| `review.delightPending` | `Bool` | 是否存在待承接的高满足时刻标记（由 `markDelightMoment()` 写入） |
| `review.lastRequest` | `Date` | 上一次成功调用 `requestReview()` 的时间 |
| `review.lastVersion` | `String` | 上一次请求对应的 `CFBundleShortVersionString` |
| `review.versionRequestCount` | `Int` | 当前版本已发起请求的次数 |

### 2.3 统一判定入口

- `CalendarReviewPolicy.claimDelightRequest(now:)`：仅消费 `delightPending` 标记并校验冷却期与单版本上限（适用于明确完成某项高满足动作的页面，如设置页、壁纸工坊）。
- `CalendarReviewPolicy.claimRequest(now:)`：校验「首日深读 ≥ 2 篇」或「留存回访读者」任一满足，再校验冷却期与单版本上限。
- `CalendarReviewPolicy.claimIfEligible(now:)`：优先 `claimDelightRequest`，否则回退 `claimRequest`（适用于包含语录阅读的主页面：今日、年度册、锦囊）。

---

## 3. 全链路 8 大高满足触发点

按「用户明确感受到产品价值 / 获得正向反馈」原则梳理，全部触发点如下：

| # | 满足场景 | 打标 / 记录方法 | 源码位置 | 说明 |
| --- | --- | --- | --- | --- |
| 1 | **深度阅读 ≥ 2 篇不同语录** | `recordReading(contentID:)` | `TodayView.swift` (`TodayDetailCard`) | 详情卡内置 ≥ 5 秒停留计时器，覆盖今日、年度册、锦囊三处阅读入口 |
| 2 | **留存回访读者** | `recordVisit()` + `recordReading()` | `TodayView.swift` | 安装 ≥ 24h、访问 ≥ 2 天、深读 ≥ 1 天 |
| 3 | **收藏语录达到第 2 篇** | `markDelightMoment()` | `TodayView.swift` (`TodayDetailCard`) | 用户主动收藏多篇说明认可内容质量（`quoteLibrary.bookmarkCount >= 2`） |
| 4 | **写下并保存个人感悟/批注** | `markDelightMoment()` | `TodayView.swift` (`TodayDetailCard`) | 仅在批注保存成功（`result == .saved`）时打标 |
| 5 | **固定到桌面小组件成功** | `markDelightMoment()` | `TodayView.swift` (`TodayDetailCard`) | 仅当 `WidgetCenter.getCurrentConfigurations` 确认桌面已存在小组件并固定成功时打标；未添加小组件时不打标，只提示添加教程 |
| 6 | **日签工坊分享/保存成功** | `markDelightMoment()` | `DailyShareCardStudioSheet.swift` | 系统分享/保存动作真实完成后打标，关闭工坊回到今日页承接 |
| 7 | **高清壁纸保存到相册** | `markDelightMoment()` | `RootTabView.swift` (`WallpaperWorkshopView`) | 导出分享面板成功回调后延迟 1.2 秒承接 |
| 8 | **永久解锁购买成功 / 切换复古 App 图标** | `markDelightMoment()` | `AppSettingsView.swift` | 完成 IAP 购买，或成功切换至非默认复古替换图标（`alternateIconName != nil`）后打标 |

---

## 4. 全 5 个主 Tab 承接规则与防打断守卫

原则：**满足感在哪里发生，就在当前 Tab 结束后就地承接**，不强求用户切回「今日」才弹窗。

| 主 Tab | 宿主视图 | 触发时机 | 防打断守卫条件 |
| --- | --- | --- | --- |
| **今日** | `TodayView`（`TodayView.swift`） | 关闭详情卡 / 关闭日签工坊 / 回到今日页待命 | `permitsReview && !showsDetail && !showsShareStudio && !showsBookmarkPaywall && scenePhase == .active`；延迟 1.2s |
| **年度册** | `YearbookView`（`RootTabView.swift`） | 关闭详情卡 / 付费墙购买完成且未立即打开详情 | `selectedItem == nil && !showsPaywall && phone`；延迟 1.2s |
| **锦囊** | `TopicsAndSavedView`（`TopicsAndSavedView.swift`） | 关闭详情卡（含刚收藏满 2 篇、刚保存批注） / 付费墙关闭且有待触发满足点 | `selectedDetailItem == nil && !showsPaywall && phone`；延迟 1.2s |
| **壁纸工坊** | `WallpaperWorkshopView`（`RootTabView.swift`） | 壁纸保存成功 / 付费墙解锁切排版或解锁预览后 | `shareRequest == nil && !showsPaywall && !isExporting && phone`；延迟 1.2–1.4s |
| **设置** | `AppSettingsView`（`AppSettingsView.swift`） | 切换复古 App 图标成功 / 从设置页完成永久解锁后 | `!showsPaywall && phone`；延迟 1.4s |

补充约束：
- **不与详情页 / 付费墙 / 分享弹窗抢焦点**：若付费墙购买后紧接着自动打开了详情页或导出面板（如年度册解锁某一天直接看详情、壁纸工坊解锁直接导出），不在付费墙关闭瞬间弹评分，而是顺延到**用户看完详情关闭**或**导出保存完成**后再弹。
- **不干扰 Debug 截图与自动化审查**：`RootTabView` 仍保留 `--review-tab` / widget review 抑制逻辑；设置页 Debug 区保留「调试触发评分」入口用于测试（真机 TestFlight 不会展示系统弹窗，属 Apple 平台限制，需在 Debug 本地模拟器或正式 App Store 包验证）。

---

## 5. 后续迭代与跨 App 复用维护清单

1. **新增高价值功能时**：若新功能会产生明确的「用户惊喜/完成感」（例如导出长图、生成年度总结、解锁新主题、完成打卡里程碑），在**动作真实成功后的回调**中调用 `CalendarReviewPolicy.markDelightMoment()`，并确认所在页面已有 `requestReview` 承接点。
2. **禁止在失败或取消路径打标**：取消分享、未添加桌面小组件、付费墙点击关闭未购买、批注为空取消编辑等场景，严禁调用 `markDelightMoment()`。
3. **禁止随意回调频控阈值**：不得将冷却期改短于 7 天，也不得在单版本内放开无限制调用，避免消耗完系统年度 3 次配额或引发用户反感。
4. **跨项目复用**：同源日历系列（如 `SunTzuDaily`、`AncientLinesToday`、`OrangeCatCalendar`、`ChildhoodVerse`）迁移评分策略时，直接复用本文件的频控参数、防打断守卫和 8 类触发点映射，仅按各 App 实际拥有的 Tab 与功能裁剪。
