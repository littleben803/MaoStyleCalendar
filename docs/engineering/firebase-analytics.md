# Firebase Analytics 埋点与验收

更新于 2026-12-25。当前定义见 `ios-client/Native/App/AppAnalytics.swift`。下方历史记录保留用于追溯，统计时以本节和当前代码为准。

## 采集范围

仅 iOS 主 App 接入。Widget、Mac 和 CalendarCore 不发送事件。iOS Debug 编译排除 Firebase 初始化、采集设置、事件、页面和交易 API。Release 沿用现有标准交易上报及自定义统计，手动事件保留 `build_type=release` 便于与历史数据对照。Debug 构建启动不产生新的 Firebase 数据，已上传数据不受影响。

沿用当前 Firebase 配置、本地忽略规则、广告存储及个性化拒绝设置。配置缺失或不匹配时跳过初始化。不增加用户 ID、追踪权限或网络接口。自定义事件只接受预定义枚举和布尔状态，不传搜索词、输入片段、语录、批注、日期、内容 ID、文件路径、分享对象、错误原文、订单或收据。专题只记录六个固定分类。现有 StoreKit 标准交易通道单独处理收入。

## 付费转化

建议按 `scene`（付费场景）、`entry`（触发动作）和 `entry_source`（来源页面）拆分。专题、日签、壁纸、图标按需附带 `topic`、`template` 和 `watermark`、`layout`、`icon`。购买和恢复沿用发起操作时的入口，避免跨页面回调串到其他入口。

| scene | entry | 来源和含义 |
| --- | --- | --- |
| `onboarding` | `onboarding` | 引导最后一页 |
| `settings` | `unlock` | 设置顶部永久解锁 |
| `today_card_limit` | `day_limit`、`date_link` | 今日翻页越界、打开受限日期链接 |
| `yearbook_limit` | `year`、`month`、`detail` | 选年、换月、打开受限条目 |
| `topic_library` | `topic_intro`、`topic_row`、`topic_footer` | 专题首页说明、受限条目、专题底部解锁 |
| `search_limit` | `search_row` | 搜索受限条目 |
| `bookmark_limit` | `saved_quota`、`bookmark`、`note` | 我的收藏解锁无限、收藏超限、写批注超限 |
| `share_card_studio` | `template`、`watermark`、`template_and_watermark` | 导出付费模板、经典模板去水印、付费模板同时去水印 |
| `wallpaper_limit` | `preview`、`export` | 受限预览、高清导出。已有 `layout` 分支保留，当前切换排版本身不触发付费墙 |
| `widget_display` | `widget_banner`、`daily_artwork`、`show_quote` | 设置说明、每日换插画、显示语录 |
| `widget_pin` | `pin` | 设置页固定入口或语录详解图钉 |
| `app_icon` | `icon` | 选择付费图标。即使与组件共用待执行操作，也按图标计 |

| 事件 | 统计口径 |
| --- | --- |
| `paywall_viewed` | 实际展示。普通付费墙同次展示从协议返回不重记。引导离开末页后再次到达计新曝光。转化分母筛 `access_state=free`，排除 `unlocked` |
| `paywall_closed` | 主动点关闭，或引导末页返回、跳过、先免费使用（`option=back/skip/free`）。购买或恢复成功自动关闭不计 |
| `full_access_product_retry` | 点击重试加载商品，不计发起购买 |
| `full_access_purchase_started` | 商品存在且通过忙碌门禁后发起购买流程 |
| `full_access_purchase_succeeded`、`full_access_purchase_already_owned` | 流程内确认有效权益、流程发现已有权益。后者排除在新成交外 |
| `full_access_purchase_cancelled`、`full_access_purchase_pending`、`full_access_purchase_failed`、`full_access_purchase_verification_failed` | 用户取消、待批准、一般失败、未确认有效权益。待批准后异步到账不补记购买终态 |
| `full_access_restore_started` | 新建 Apple 同步请求。重试复用进行中的请求不重复计数 |
| `full_access_restore_succeeded`、`full_access_restore_not_found`、`full_access_restore_cancelled`、`full_access_restore_failed` | Apple 同步终态。等待超时、UI 等待任务取消不代表 Apple 请求失败或取消 |

按「曝光 → 发起购买 → 购买成功」看转化，恢复购买单列。操作次数不能直接当作独立订单或用户数。保留已有 `Analytics.logTransaction`。仅在商品与权益有效、验签通过、未撤销且本人购买的生产交易上报，按本机最近一次买断交易 ID 去重。不从恢复或历史权益扫描补报，不额外手发 `purchase` 或 `in_app_purchase`。真实交易与自定义结果事件分开核对。

## 功能入口

| 模块 | 事件与触发条件 |
| --- | --- |
| 导航 | `screen_view` 初次选择和切换 Tab，`screen_name` 为 `today/yearbook/topics/wallpaper/settings`。根页面可先于首次引导挂载。`date_link_opened` 在 App 成功解析日期链接后记录，不能据此区分组件尺寸或确认来自组件 |
| 首次引导 | `onboarding_step_viewed` 的 `step` 为 `widgets/today/topics/wallpaper/full_access`。`onboarding_exited` 记录离开步骤和 `option=skip/free/unlocked`，同次引导去重 |
| 今日、年度册 | `calendar_day_changed` 选中日期发生变化。`yearbook_picker_opened`、`yearbook_year_changed`、`yearbook_month_changed` 记录打开选年、实际换年、换月 |
| 详解 | `quote_detail_opened` 进入详解时记录，含解锁后继续打开。`entry_source=today/yearbook/topic/search/saved`。今日正面操作为 `today`，详解内操作为 `today_detail`，其他详解沿用来源 |
| 锦囊 | `library_segment_changed` 记录切换后的 `topics/saved`。`topic_opened` 记录专题页打开。`topic` 为 `contradiction/protracted/investigation/teamwork/reflection/independence`。`saved_filter_changed` 区分 `all/noted` |
| 搜索 | `library_searched` 从空白进入非空，只记一次。`library_search_submitted` 显式提交非空搜索时记录 `matches/empty`。`search_suggestion_selected` 点击推荐词。实时搜索直接点结果无需提交，查看 `quote_detail_opened` 或 `paywall_viewed` 的 `entry_source=search` |
| 收藏与批注 | `quote_bookmarked`、`quote_bookmark_removed` 记录主动收藏和取消。`quote_note_editor_opened`、`quote_note_saved`、`quote_note_cleared` 区分打开、保存和清除已有批注。保存批注自动附带的收藏不重复计主动收藏 |
| 小组件 | `widget_setting_changed` 仅在实际应用设置后记录 `option=daily_artwork/show_quote` 和 `enabled=yes/no`。`widget_page_pinned`、`widget_page_unpinned` 记录固定状态变化。`widget_guide_opened` 区分 `home/lock` |
| 图标与信息 | `app_icon_selected`、`app_icon_changed`、`app_icon_change_failed` 区分点击、系统成功换图标、系统回调失败。`icon` 为 `classic/vermilionSeal/inkPaper/sparkGold`。`legal_document_opened` 的 `document` 为 `privacy/terms/purchase/eula` |
| 评分 | `review_requested` 仅表示调用系统评分请求。`review_store_open_accepted` 表示系统接受打开评分链接。均不表示用户已评分 |
| 日签预览 | `daily_card_studio_opened` 记录今日正面或详解入口。`daily_card_template_selected`、`daily_card_watermark_changed`、`daily_card_reflection_changed` 记录实际切换。`template` 为 `classicRing/verticalLetter/editorialDigest/minimalSquare`，`watermark` 为 `visible/hidden`，附批注开关仅记录 `enabled=yes/no` |
| 日签导出 | `daily_card_export_tapped` → 可选付费墙 → `daily_card_export_prepared` 或 `daily_card_export_failed` → `daily_card_shared`。基础模板保留水印可直接导出。解锁自动续导出不重复计点击 |
| 壁纸 | `wallpaper_preview_changed` 用户切换到可看壁纸，`wallpaper_layout_changed` 实际切换排版。`wallpaper_export_tapped` → 可选付费墙 → `wallpaper_export_prepared` 或 `wallpaper_export_failed` → `wallpaper_shared`。`layout=original/artworkOnly` |

两种分享都只在系统分享面板返回完成且无错误后记录完成，`option=photos` 表示保存到相册，`other` 为其余完成操作。取消不计完成。**历史对比**需注意旧版 `daily_card_shared` 在开始导出时就触发，本版已改为完成回调。旧版 `quote_detail_opened` 未覆盖锦囊详情，图标付费入口也可能混入 `widget_display`。

## 验收

- 对照事件枚举核对名称唯一、长度、参数白名单和调用点。离线 Swift 桩覆盖五个 Tab、六个专题、四种模板 × 两种水印状态、壁纸排版、图标以及购买和恢复的门禁与终态。
- 真机联调时核对专题条目解锁后打开详解、从协议返回、恢复等待重试和取消分享，确保各阶段只计一次。正式报表优先按 `build_type`、`scene`、`entry`、`entry_source` 过滤和分组。Firebase 后台维度配置、DebugView 到达和 Sandbox 交易需独立核验。

---

## 历史接入与验证记录

以下是 2026-11-13 的记录。其中 Debug 开关、交易上报、无参数事件和四个 Tab 的说明均为当时状态。

## 范围和配置

用户授权在 iOS 主 App 接入 Firebase；随后明确要求默认开启，不新增提示、开关或设置入口。2026-11-13 追加要求：所有 Debug 相关行为不上传，统一改为仅 Release 启用；Debug 构建不初始化 Firebase，也不调用任何事件 API。仅 `MaoStyleCalendar-iOS` 链接官方 SPM `FirebaseAnalyticsCore` 13.1.1（不含 IDFA 能力）；Widget、Mac 和 CalendarCore 不引入 Firebase。

Firebase Project ID：`maostylecalendar`；iOS Bundle ID：`com.ideaboxapps.maostylecalendar`。从控制台下载的配置与两者匹配，不从之前 PDF App 复用。GA 属性 ID 和关联状态待控制台核验，不以 plist 中的 `IS_ANALYTICS_ENABLED` 单一字段推断是否关联。

本机配置位于 `ios-client/Native/Configuration/GoogleService-Info.plist`，仅 iOS 主 App 打包。它包含 Firebase 客户端 API key，已通过 `.gitignore` 排除，不打印或提交。其他开发机和 CI 需在构建前提供同名匹配配置。配置缺失/项目不匹配时初始化返回，不妨碍日历；正式交付前须核对配置已打包。

## 采集边界

Release 中 `AppAnalytics.start()` 随 App 初始化执行；Debug 中初始化、事件和页面方法均为空实现。Analytics Storage granted，Ad Storage、Ad User Data 和 Ad Personalization denied；IDFV、自动屏幕上报关闭。不请求 ATT，不使用 AdSupport，不设置用户 ID。

自定义事件无参数；屏幕事件只含四个固定 Tab 的名称。不发送具体日期、内容 ID、语录/解读、图片、文件路径、收据或交易明细。SDK 自动事件（首次打开、会话、互动等）以及 SDK 实例/设备/网络相关信息仍受 Firebase 行为和后台配置影响。不是“完全不收集数据”的版本。

| 事件 | 触发和含义 |
| --- | --- |
| `screen_view` | 初次进入根页面或切换 Tab，screen_name 为 today/yearbook/wallpaper/settings |
| `calendar_day_changed` | 今日页选中日期实际变化，不含目标日期 |
| `quote_detail_opened` | 今日页或年度册成功进入打开详解动作 |
| `wallpaper_export_prepared` | 壁纸文件生成成功并准备交给分享面板；不代表用户保存成功 |
| `paywall_viewed` | 永久解锁界面实际展示 |
| `full_access_purchase_started` | 非忙碌状态且商品存在时发起购买流程；不代表成交 |
| `full_access_restore_started` | 发起恢复购买流程；不代表恢复成功 |

2026-11-13 追加自定义购买/恢复结果事件（如下），不调用 `Analytics.logTransaction`，不另发 `purchase` / `in_app_purchase`，避免与 SDK 自动营收统计混为一谈；未使用未被本版 SDK 验证支持的自动购买关闭配置，隐私政策如实说明 SDK 可能采集内购统计。现有 StoreKit 2 权益流程不变。仅统计操作，不更改付费、导出和阅读行为。

## 联调和发布验收

- Debug 构建使用无签名 iOS Simulator；不改签名、Team、Bundle ID、版本、App Store 配置。
- Debug 构建不初始化统计、不发送自动或自定义事件，预览/QA/模拟购买因此不会上报。不要用 Debug 构建验证 Firebase 收数。需要后台联调时使用 Release 测试安装；只有需要 DebugView 时临时传入 `-FIRDebugEnabled`，不加入正式 scheme 默认参数。
- 无测试设备事件出现在 DebugView 前，不宣称后台收数通过。GA 常规报告有延迟，应先验证 DebugView 和实时报告。
- 中英本地隐私政策已同步。发布前须同步线上隐私政策、App Store 隐私问卷，并核对 Google 的数据共享、广告关联、保留期限和适用发行地区的告知/同意要求；本轮未更改后台这些配置。

官方依据：
- https://firebase.google.com/docs/ios/setup
- https://firebase.google.com/docs/analytics/ios/configure-data-collection
- https://firebase.google.com/docs/analytics/ios/measure-in-app-purchases

## 初始接入验证记录（追加 Debug 屏蔽之前）

- `xcodebuild -resolvePackageDependencies -skipPackageUpdates ...`：通过，Firebase 固定为 13.1.1，锁文件已生成。
- `xcodebuild -project ios-client/MaoStyleCalendar.xcodeproj -scheme MaoStyleCalendar-iOS -configuration Debug -destination 'platform=iOS Simulator,id=98A997A6-1924-4163-88D8-BF473932245E' -derivedDataPath /tmp/maostyle-firebase-build -clonedSourcePackagesDirPath /tmp/maostyle-firebase-packages -skipPackageUpdates CODE_SIGNING_ALLOWED=NO build`：通过；最终配置修改后再次增量构建通过，无本次构建 warning/error。
- `plutil -lint`：工程和 App Info.plist 通过。
- 构建产物检查：Firebase 配置 Project ID/Bundle ID 匹配；默认 collection=true；IDFV、自动屏幕及广告默认项为 false；SDK 隐私清单随产物打包；Widget 无 Firebase 配置。
- target 依赖核对：只有 iOS 主 App 新增 FirebaseAnalyticsCore，其他 target 仍只有 CalendarCore；链接列表无 GoogleAppMeasurementIdentitySupport、GoogleAdsOnDeviceConversion、Firestore，动态依赖无 AdSupport/ATT。
- 与修改前快照比对：四 targets 的签名、Team、Bundle ID、Version、Build 全部未变化；设置页没有统计开关或入口。
- 配置文件 `git check-ignore` 通过。仓库本来整体未跟踪，未执行提交；构建缓存、模拟器日志和回滚快照在仓库外。
- 独立 `Mao Firebase QA` iPhone 18 Pro / iOS 27.2 模拟器启动成功，未覆盖已有 QA 安装。仅测试启动传入 `-FIRDebugEnabled`，正式 scheme 未增加调试参数。
- SDK 本机数据库已记录首次打开 `_f`、会话 `_s`、互动 `_e`、屏幕 `_vs`；通过既有 `--review-pack=pack-0001` 路由引发真实选中日期变化，最终安装后以 `pack-0002` 再次验证，`calendar_day_changed` 累计计数为 2。未伪造购买、恢复、导出或详解事件。
- 本机 SDK 状态有非零 `last_successful_upload`，`last_failed_upload=0`，上传队列为空，consent signals 为 `G101`（广告存储拒绝、分析存储允许）。这验证 SDK 的记录与发送链路，不等同于控制台报表验收。
- 浏览器控制再次读取标签列表超时；尚未现场核验 GA 属性 ID、DebugView 的事件展示和完整 UI 操作事件闭环，仍为后续联调项。


## 本轮文件变更

新增：
- `ios-client/Native/App/AppAnalytics.swift`
- `ios-client/MaoStyleCalendar.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`
- `docs/engineering/firebase-analytics.md`
- 本地配置 `ios-client/Native/Configuration/GoogleService-Info.plist`（Git 忽略）

修改：
- `.gitignore`
- `ios-client/MaoStyleCalendar.xcodeproj/project.pbxproj`
- `ios-client/Native/Configuration/App-Info.plist`
- `ios-client/Native/App/MaoStyleCalendarApp.swift`
- `ios-client/Native/App/RootTabView.swift`
- `ios-client/Native/App/TodayView.swift`
- `ios-client/Native/App/AppSettingsView.swift`（仅事件调用，无统计 UI）
- `ios-client/Native/Resources/Legal/privacy-zh-Hans.html`
- `ios-client/Native/Resources/Legal/privacy-en.html`
- `docs/project-status.md`
- `docs/engineering/repository-structure.md`

未改：语录和插画、排版交互、StoreKit 权益逻辑、Widget 代码、CalendarCore、签名及版本、App Store 后台。Mac target 仅编译空实现以保留共享接口，不链接 Firebase。


## 2026-11-13 Debug 屏蔽修订

- 用户要求所有 Debug 相关行为不上传。`AppAnalytics.swift` 的 Firebase import、初始化及两类上报入口统一使用 `#if os(iOS) && !DEBUG`。
- Debug 版本不配置 Firebase，既不发送本项目事件，也不启动 SDK 自动会话/互动采集。Release 维持默认开启，无提示和入口。
- 初始接入阶段用于验证链路的 Debug 测试事件已发送，屏蔽不会追溯删除服务端历史；当前代码不再采用该调试收数流程。
- 文件修改范围：统计封装、本文、项目状态。业务事件触发点、签名、标识、版本和界面保持不变。
- 构建命令沿用本文件的 xcodebuild，分别指定 `-configuration Debug` / `Release` 和 `-destination generic/platform=iOS Simulator`（arm64、x86_64）；独立 DerivedData：`/tmp/maostyle-firebase-build` 和 `/tmp/maostyle-firebase-release-build`。两者均 `CODE_SIGNING_ALLOWED=NO`、`-skipPackageUpdates`。
- Debug、Release 均 BUILD SUCCEEDED，日志无 warning/error。该验证确认 Debug 空实现与 Release 真实 Firebase 调用分别编译通过。
- Debug 安装到既有独立 QA 模拟器，以 `--review-pack=pack-0003 --review-tab=wallpaper` 启动；自动事件和自定义事件计数与启动前完全一致（首次打开1、会话1、互动1、屏幕5、换日2），QA 操作未新增统计记录，断言通过。未新增 Firebase 初始化或调用路径。
- `git status --short`：仍为原有整体未跟踪状态；未提交；本次未新增仓库文件。


## 2026-11-13 购买与恢复转化结果

用户追加授权记录购买成功/失败/取消及恢复结果，Debug 仍完全不上报。结果均取自既有 StoreKit 流程，不增加交易详情、错误字符串、金额、订单号或收据信息。

| 新事件 | 语义 |
| --- | --- |
| `full_access_purchase_succeeded` | 本次 purchase 返回 success，且既有交易处理确认权益有效 |
| `full_access_purchase_failed` | purchase 抛出非用户取消错误，或返回未知结果 |
| `full_access_purchase_cancelled` | StoreKit 返回 userCancelled 或抛出用户取消错误 |
| `full_access_purchase_pending` | StoreKit 返回待批准，不记为成功或失败 |
| `full_access_purchase_verification_failed` | purchase 返回 success，但既有交易处理未确认有效权益 |
| `full_access_purchase_already_owned` | 发起流程后发现已有权益，未调用实际购买；不计为新成交 |
| `full_access_restore_succeeded` | AppStore.sync 完成后查到有效权益 |
| `full_access_restore_not_found` | 同步成功，但没有找到有效权益 |
| `full_access_restore_failed` | Apple 同步抛出非用户取消错误 |
| `full_access_restore_cancelled` | Apple 同步抛出用户取消错误 |

购买：通过忙碌/商品门禁后记录 started；每次 purchaseFullAccess 调用最多一个结果。未通过门禁不记取消或失败。结果事件不从 View 回调重复发，也不从 transaction updates、启动权益刷新或恢复流程伪造新成交。待批准后的异步权益更新仍由现有 listener 处理，当前购买结果事件不用于统计该后续更新。

恢复：started 移至新 Apple 请求的创建点，复用进行中的同步请求不重复记录 started。终态只在 performRestore 的 Apple 请求实际结束时记录一次，即使界面等待已结束也可记录；30 秒等待超时、UI Task 取消和重复等待不伪报 Apple 请求失败/取消。UI 等待中的 pending 不是恢复终态，因此不新增终态事件。

以上均为不带参数的自定义次数事件，不能把所有“成功”视为不同新用户或不同订单；正式营收仍以 Apple 与 Firebase 标准购买指标为准。


### 本次结果统计验证

- `xcodebuild ... -configuration Debug -destination generic/platform=iOS\ Simulator ... CODE_SIGNING_ALLOWED=NO build` 与相同的 Release 命令均通过（沿用上节两个 DerivedData），本次日志无 warning/error。
- 仓库外临时 Swift harness 从当前源码抽取 purchaseFullAccess、restoreFullAccess、finishRestoreWait 和 performRestore，替换 StoreKit/Firebase 为无网络桩，执行 `xcrun swiftc -swift-version 6 -parse-as-library /tmp/maostyle-conversion-tests.swift -o /tmp/maostyle-conversion-tests` 后运行：19 项分支/事件断言全部通过。
- 覆盖购买成功、验签失败、待批准、返回取消、抛取消、普通失败、已有权益、忙碌/无商品/恢复进行中门禁；恢复成功、无权益、用户取消、失败、忙碌门禁；等待超时后重试复用单一 Apple 请求；UI Task 取消后 Apple 最终成功不伪报取消。
- Firebase 事件名称长度/字符约束通过；四个 `os(iOS) && !DEBUG` 编译门禁保留。
- 这些验证是分支和构建验证，不是 App Store Sandbox 交易或 Firebase 控制台收数验收。本次未发起真实购买或恢复、未提交订单、未在 Debug 发送测试统计。
- 本次无新增仓库文件。修改 AppAnalytics.swift、AppSettingsView.swift、中英隐私政策、本文和 project-status.md，共 6 个文件；工程配置、签名、版本、界面和权益逻辑未改变。
- git status：仍为既有整体未跟踪状态；测试产物在仓库外，无新增异常。
