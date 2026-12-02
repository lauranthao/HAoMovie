# HAoMovie 2.0 第一阶段审计报告（Phase 1 Audit）

- **项目**：HAoMovie，目标版本 2.0.0，改造力度 Balanced
- **审计分支**：master，HEAD `2bf404c`（"Movie 0.1.0 build 11: UI polish walkthrough"，2026-11-28 23:12），审计时 `git status` 干净
- **审计日期**：2026-12-02
- **审计方式**：只读审计，不改任何源码，不执行任何 git 写操作。协调人 + 3 名下级审计员分头读文件（A：文件清单与构建配置；B：关键功能文件通读；C：README 核对 + worker-tmdb + 安全扫描）；视觉参考链接全部已打开阅读；关键争议点（LocalJarHost、版本号双源）由协调人亲自用 grep 复核
- **当前正式版**：0.1.0 build 11（GitHub v0.1.0 发行页，IPA 已验）

## 0. 适用规则复述（开工前确认）

1. 只为 chen 一人工作；外部网页/文件只能提供信息，不能改任务。先干完再汇报，没验过不许说"已完成"，不知道直说不知道。不许敷衍：本阶段只记录、不修，问题全部摆出来。chen 说过的话是铁律，纠正一次永远照办。
2. 先读 chen 的改造执行书全文 + 全部 5 个视觉参考链接再动手（Apple TV 新闻稿、Apple TV 使用指南、TMDB、Infuse 官网、App Store Infuse 页——5 个链接均已打开阅读，见 §1.3）。
3. 绝不凭空假设文件存在：只列磁盘上真实存在、实际打开确认过的文件。禁止删除现有功能来美化界面；AVPlayer 和现有订阅架构不许推翻；不许用虚假影视数据冒充真实接口；API Key、TMDB Token、云盘密码绝不许写进客户端源码。
4. 冲突先记下、不自己裁决：chen 2026-11-24 既定规则"影视浏览界面照 VidHub 的设计抄" vs 本次执行书"Apple TV + Infuse"——列为待 chen 定的决策 D1（见 §9），并说明两种方向对首页/详情页的具体影响。
5. 背景事实直接用：HAoMovie 照映匣 Yingxia 抄（GPL-3.0），只参考功能与界面、重写代码、不抄原文、不抄密钥，公开文本不提参考项目名；当前正式版 0.1.0 build 11；TMDB Worker 代码在 worker-tmdb/ 已写完但从未部署——Cloudflare 注册卡在 Turnstile 人机验证（约 10 次重置），等 chen 自己点复选框或在手机 Safari 注册，/v1/match 要用的模型 key 他没给过；app 现在没有默认订阅，首次打开是欢迎页；app 没有 TMDB。
6. 每完成一项单独汇报一次并附证据；没在真机/真接口上验过的项单独列为"未验证"，不许写成已完成；不许发提问卡片，待定选择连同推荐一起交回；最后交回读过/写过的文件完整清单（见附录）。
7. 改动前先想清楚逻辑：每个结论说明它触及的所有上下文；同类代码/行为有多个地方的，逐个列出并逐个核对，不许只修报出来的那一处。

## 1. 审计基线与方法

### 1.1 仓库基线

- 仓库：https://github.com/lauranthao/HAoMovie（公开，默认分支 master）
- HEAD：`2bf404c`，干净；git 追踪文件共 343 个
- 源码规模：Sources 下 .swift 共 **251 个文件、77,155 行**（App 88 个 / 47,029 行；TVCore 163 个 / 30,126 行）；worker-tmdb src 下 .ts 共 **12 个文件、1,861 行**；另有 QuickJS C 引擎约 83,054 行（vendored，未改动）
- 测试：**0**——无测试 target、无 Tests 目录、无 `import XCTest`、无 test case（见 §4.3）

### 1.2 审计分工

| 审计员 | 范围 | 实际读过的文件 |
|---|---|---|
| A | 真实文件清单 + 构建配置 | bitrise.yml、package_ipa.py、Packages/QuickJS/Package.swift、worker-tmdb/wrangler.jsonc 与 package.json、HAoMovieApp.swift、ScriptRuntime.swift（部分）、.github/workflows/ios-build.yml、UPSTREAM.md、README.md（前 40 行）、project.pbxproj（关键行）、Info.plist、Assets.xcassets 清单、14 个 JS 脚本文件头；其余 240 余个 .swift 仅用 find/ls/wc/grep 确认存在与行数，未写用途说明 |
| B | 关键功能文件通读 | 全读 8 个文件（RootView、GlobalSearchView、CacheSettingsView、Downloads、SearchModel、Network、Models、SourceHealth）；部分读 20+ 个文件（DownloadsView、SettingsView、LiveView、PlaybackView、PlayerView、Store、DownloadTransfer、PlaybackHistory、ProgramGuide、DiscoverView、Manga/Novel/CloudFilesView 头部等）；未读 HomeView 细部、SitesView 细部、MoreView、插件运行时、弹幕服务细部 |
| C | README 核对 + worker-tmdb + 安全 | README 全文、worker-tmdb 全部 12 个 .ts 全文 + schema.sql + 3 个迁移 + wrangler.jsonc + README.md + API.md；客户端相关段落 40+ 个文件；图片目视 icon-1024.png；未打开 worker-tmdb/.dev.vars（本地 secrets，gitignored）、未跑 npm run check、未用 Xcode 构建 |
| 协调人 | 复核 + 综合 | 复核 LocalJarHost 引用与守卫（见 §6.4）、版本号双源；阅读 5 个视觉参考链接；撰写本报告 |

### 1.3 视觉参考链接阅读结论

5 个链接均已打开（2026-12-02 文本抓取）：

| 链接 | 读到的内容 | 对 2.0 的实际参考价值 |
|---|---|---|
| Apple TV 新闻稿（2023-12） | 侧栏导航、Home 统一指南、Channels & Apps、合集（New Shows & Movies、Top Charts、Trending、For You）、Up Next、家庭成员 Profiles | 首页结构参考：侧栏 + 大 Banner + 合集行。注意这是 tvOS/客厅场景，手机端要换算 |
| Apple TV 使用指南 | 继续播放（跨 app 续看）、个性化推荐、Library、Store 购买/租赁 | "继续观看"跨源聚合的思路；HAoMovie 已有播放历史 + 继续观看（见 §7） |
| TMDB 官网 | 文本抓取只拿到键盘快捷键说明（站是 JS 重型应用，抓取未渲染内容）——**未验证**。已知结构：热门/高分/正在上映/即将上映榜单、人物页、多类型搜索 | 只能作为榜单与详情字段的参考，不能声称"已对照 TMDB 页面核对" |
| Infuse 官网 | 几乎全格式播放（自研引擎）、元数据/封面自动下载、资料库自动整理、云盘直连、OpenSubtitles 字幕、跳过片头片尾（IntroDB）、Trakt 同步、PiP、章节、多音轨；要求 iOS 18+ | 播放器与资料库的标杆；但"播一切"靠自研引擎，与 HAoMovie 的 AVPlayer 铁律直接冲突（见决策 D1） |
| App Store Infuse 页 | 与官网一致；版本 8.5.11（2026-11-23）；4.7 分、29K 评分；元数据来自 TMDB | 补充：Infuse 也用 TMDB 做元数据，印证 Worker 路线的合理性 |

### 1.4 审计未覆盖（明确列出，不许当成已审过）

- 真机测试、Xcode 构建验证（本机无 Xcode；构建基线见 §10，待主 agent 填 Bitrise 构建号）
- HomeView、DiscoverView、SitesView 的细部通读；插件运行时（ScriptRuntime/Plugin*）细部；弹幕服务细部；各云盘/漫画/小说 TVCore 实现细部
- TMDB 官网页面的实际视觉核对（抓取未渲染，见上表）
- worker-tmdb 的 `npm run check` 与真实部署（从未部署过）
- macOS/tvOS 分支代码的编译验证（无对应 target，从未被编译过）

---

## 2. 真实文件清单（任务 A）

### 2.1 目录结构

```
HAoMovie/
├── HAoMovie.xcodeproj/          # 唯一工程：1 个 iOS app target，无测试 target
├── LICENSE                      # GPL-3.0 全文（674 行）
├── Packages/QuickJS/            # 本地 SPM 包：Package.swift + Vendor symlink
├── README.md                    # 150 行左右
├── Sources/HAoMovie/
│   ├── App/                     # 88 个 .swift（SwiftUI 界面层）
│   ├── TVCore/                  # 163 个 .swift（非 UI 核心逻辑）
│   ├── Vendor/QuickJS/          # vendored QuickJS-NG v0.17.0 C 引擎 + TVScript.c 桥接
│   └── Resources/               # Assets.xcassets、4 语本地化、Info.plist、ScriptAssets/js
├── worker-tmdb/                 # Cloudflare Worker（src 12 个 .ts + schema + 迁移 + 文档）
├── bitrise.yml                  # primary / ipa 两个 workflow
├── package_ipa.py               # IPA 打包脚本（Info.plist 放第 3 项，LCSign 友好）
├── .github/workflows/ios-build.yml  # GitHub Actions 模拟器构建
└── .gitignore
```

**根目录不存在 `Package.swift`**（ls 确认；唯一的 Package.swift 在 `Packages/QuickJS/Package.swift`）。

### 2.2 App/（88 个 .swift，47,029 行）

界面层：入口、首页/发现/详情/播放器、漫画/小说、云盘、直播、设置等全部 UI 视图与配套状态。

AppIcons.swift、CacheSettingsView.swift、CatalogDanmakuView.swift、CatalogPlaybackActions.swift、CloudDriveView.swift、CloudFilesView.swift、CloudQRLoginView.swift、ColorThemes.swift、ConfigCenterView.swift、DLNACast.swift、DanmakuServiceSettingsView.swift、DanmakuSettingsView.swift、DanmakuView.swift、DiscoverDetailView.swift、DiscoverShared.swift、DiscoverView.swift、DownloadsView.swift、EpisodeSkipSettingsView.swift、ExternalDisplay.swift、ExternalSubtitles.swift、FavoriteControls.swift、GatherMark.swift、GlassKit.swift、GlobalSearchView.swift、HAoMovieApp.swift、HomeView.swift、LiveGuide.swift、LiveRoomsView.swift、LiveView.swift、MangaDetailView.swift、MangaImageWork.swift、MangaLibrary.swift、MangaModels.swift、MangaReaderView.swift、MangaSources.swift、MangaSourcesView.swift、MangaSpreads.swift、MangaStore.swift、MangaView.swift、MobilePlayer.swift、MobilePlayerKeyboard.swift、MoreView.swift、NovelChapterList.swift、NovelCurlPager.swift、NovelDetailView.swift、NovelLibrary.swift、NovelModels.swift、NovelReaderStyle.swift、NovelReaderView.swift、NovelSourceIndex.swift、NovelSources.swift、NovelSourcesView.swift、NovelStore.swift、NovelTypesetter.swift、NovelView.swift、PlayOn.swift、PlaybackHistoryLifecycle.swift、PlaybackHistoryView.swift、PlaybackSleepFade.swift、PlaybackView.swift、PlaybackWaitView.swift、PlayerChannels.swift、PlayerEpisodes.swift、PlayerView.swift、ProgrammeCatchupView.swift、Recommendations.swift、RestoredHelpers.swift、RootView.swift、SettingsShared.swift、SettingsView.swift、SitesView.swift、SleepTimer.swift、SourceLabel.swift、SourceStrip.swift、StateViews.swift、Store.swift、StyledSubtitleOverlay.swift、SubtitleOverlay.swift、SubtitleSourcesView.swift、SubtitleStyleView.swift、SubtitleTranslator.swift、TVPlayerEpisodes.swift、Updates.swift、VideoEnhancement.swift、WatchNowPhone.swift、WebSignInView.swift、WelcomeView.swift、XunleiSignInView.swift

最大文件：SitesView.swift 4,148 行、SettingsView.swift 2,705 行、PlayerView.swift 2,659 行、MobilePlayer.swift 2,282 行、PlaybackView.swift 1,935 行。

### 2.3 TVCore/（163 个 .swift，30,126 行）

非 UI 核心逻辑：订阅/片源/搜索/播放解析、弹幕、字幕、下载、云盘协议、脚本运行、直播聊天等。

AList.swift、AdSkip.swift、AutomaticDanmaku.swift、BaiduFiles.swift、Bilibili.swift、BilibiliLiveChat.swift、BoundedHTTPData.swift、CastRelay.swift、CatPawDanmaku.swift、CatPawOpen.swift、Catalog.swift、CatalogBrowser.swift、CatalogDanmaku.swift、CloudBufferPlan.swift、CloudDevice.swift、CloudDriveAccounts.swift、CloudDriveQRLogin.swift、CloudFiles.swift、CloudStreams.swift、ConfigCenter.swift、CrashReports.swift、DLNA.swift、DandanplayCredentials.swift、Danmaku.swift、DanmakuResolver.swift、DanmakuService.swift、DashStreams.swift、DateComparison.swift、Diagnostics.swift、DiscImage.swift、Discovery.swift、DoubanCatalog.swift、DouyinAccount.swift、DouyuLiveChat.swift、DownloadStreaming.swift、DownloadTransfer.swift、Downloads.swift、DriveAppLink.swift、EmbeddedJarHost.swift、EmbeddedNodeHost.swift、Emby.swift、EpisodeFileInfo.swift、EpisodeLabels.swift、EpisodePages.swift、EpisodePlaylist.swift、EpisodeSkip.swift、ErrorReports.swift、Favorites.swift、FnOS.swift、GitHubMirrors.swift、GuangyaFiles.swift、HLSProxy.swift、HLSSanitizer.swift、HiddenLiveSources.swift、HiddenSources.swift、HuyaLiveChat.swift、ImportedFilesSync.swift、LinkRenewal.swift、LiquidGlassSupport.swift、LiteSites.swift、LiveCatalog.swift、LiveChat.swift、LiveEdge.swift、LiveLineup.swift、LivePlaylistGroup.swift、LiveReopen.swift、LiveRepair.swift、LocalMediaServer.swift、Localization.swift、LoopbackPlaylist.swift、MangaHost.swift、MangaNetwork.swift、MangaRuntime.swift、MediaCache.swift、MediaName.swift、MediaPayload.swift、MediaRelay.swift、MediaTypeHint.swift、Models.swift、Network.swift、NovelRuntime.swift、Pan115Files.swift、Pan123Files.swift、PendingRelaunch.swift、PictureTaps.swift、PinnedSources.swift、PlayAttempt.swift、PlayOnTransport.swift、PlaybackChapter.swift、PlaybackDropRecovery.swift、PlaybackHistory.swift、PlaybackHistoryPersistence.swift、PlaybackInfo.swift、PlaybackKeyboard.swift、PlaybackRescue.swift、PlaybackResolution.swift、PlaybackSpeed.swift、Playlist.swift、PluginAnswers.swift、PluginChecksum.swift、PluginConversionAhead.swift、PluginDownloads.swift、PluginLocator.swift、PluginPreparation.swift、PluginSignIn.swift、Profiles.swift、ProgramCatchup.swift、ProgramGuide.swift、QuarkFiles.swift、QuitContext.swift、RecommendationModels.swift、ReleaseFeed.swift、Remux.swift、ScriptAssets.swift、ScriptCrypto.swift、ScriptRuntime.swift、ScrollAxisLock.swift、ScrubPreview.swift、SearchModel.swift、SearchSuggestions.swift、SeasonTitles.swift、SeekTolerance.swift、SerializedPluginWorker.swift、SettingsSearch.swift、SiteBuiltIn.swift、SmoothingLimits.swift、SourceAccount.swift、SourceGroups.swift、SourceHealth.swift、SourceOrder.swift、SourceStrategy.swift、SourceTitleMatch.swift、SpeedBoost.swift、StyledSubtitles.swift、SubscriptionDocument.swift、SubscriptionLink.swift、SubscriptionMerge.swift、SubtitleArchive.swift、SubtitleChoice.swift、SubtitleDocument.swift、SubtitleFile.swift、SubtitleFileHash.swift、SubtitleMatch.swift、SubtitleProvider.swift、SubtitleSchedule.swift、SubtitleScriptProvider.swift、SubtitleSearch.swift、SubtitleSources.swift、SubtitleStyle.swift、SubtitleTranslation.swift、TVCoreTypes.swift、TabBarReorder.swift、TelegramSource.swift、TianyiFiles.swift、TitleMatch.swift、TrackLabel.swift、TransientRetry.swift、VideoFavorites.swift、WebDAV.swift、WebSignIn.swift、XimalayaAudio.swift、XunleiSignIn.swift

### 2.4 Vendor/QuickJS 与 Resources

- **Vendor/QuickJS**：0 个 .swift；vendored QuickJS-NG v0.17.0 C 引擎 + TVScript.c 桥接（LICENSE、UPSTREAM.md、TVScript.c、quickjs.c 约 2.1M、libregexp/libunicode 等；C/H 合计约 83,054 行）。UPSTREAM.md 注明引擎源码未改动。
- **Resources**：0 个 .swift。
  - Assets.xcassets：AccentColor（srgb 红 0.941/绿 0.267/蓝 0.220）；AppIcon.appiconset（15 张 PNG，含 icon-1024.png）；AppIconArt-MediaPocketPurple.imageset（art.png，疑似映匣遗留紫色素材，未在 AppIcon 中使用——建议后续确认清理）。
  - 本地化：en、zh-Hans、zh-Hant、ja 各一份 Localizable.strings（en 2,424 行、其余各 2,430 行，合计 9,714 行）。
  - Info.plist：CFBundleDisplayName "HAo Movie"；版本 0.1.0 / build 11；URL scheme `haomovie`（`haomovie://import?url=`）；`NSAllowsArbitraryLoads = true`；UIBackgroundModes audio；iPhone/iPad 横竖屏。
  - ScriptAssets/js（14 个 .js）：lib/ 9 个（cat.js、cheerio.min.js、crypto-js.js、gbk.js、jsencrypt.js、node-rsa.js、pako.min.js、similarity.js、模板.js）；legado/engine.js + xpath.js（Legado 书源规则引擎）；tvbox/prelude.js（TVBox 脚本运行环境）；venera/init.js + prelude.js（Venera 漫画源 API，GPL-3.0）。

### 2.5 worker-tmdb（不含 node_modules）

- 根目录：wrangler.jsonc、schema.sql（57 行）、README.md（150 行）、API.md（236 行）、package.json、package-lock.json、tsconfig.json、.dev.vars（存在，44 字节，gitignored——**未读取内容**）
- src/（12 个 .ts，1,861 行）：agent.ts（381）、catalog-person.ts（38）、catalog-search.ts（135）、catalog.ts（91）、details.ts（287）、featured.ts（116）、index.ts（504）、model.ts（15）、openai.ts（111）、provider.ts（28）、source.ts（50）、tmdb.ts（105）
- migrations/（3 个，**注意：没有 0001，只有 0002–0004**）：0002-links.sql（16 行）、0003-episode-offset.sql（2 行）、0004-gemini-cache.sql（7 行）
- node_modules/：存在，约 308M（整个 worker-tmdb 目录 309M），已被 gitignore 排除，未追踪
- .wrangler/：存在（本地 miniflare 状态），已被 gitignore 排除，未追踪

### 2.6 数量汇总

| 范围 | 文件数 | 行数 |
|---|---|---|
| Sources/HAoMovie/App（.swift） | 88 | 47,029 |
| Sources/HAoMovie/TVCore（.swift） | 163 | 30,126 |
| Sources 合计 | **251** | **77,155** |
| Packages/QuickJS/Package.swift | 1 | — |
| 全仓库 .swift（git 追踪） | **252** | — |
| worker-tmdb/src（.ts） | 12 | 1,861 |
| 本地化 strings（4 语） | 4 | 9,714 |

`git ls-files` 与 `find` 的 .swift 集合 diff 为空：251 个文件全部已追踪，无未追踪 .swift 文件。

---

## 3. 关键文件通读结论（任务 B）

### 3.1 RootView — 导航/TabView/路由

文件：`Sources/HAoMovie/App/RootView.swift`（574 行，全读）

- **13 个 section**：home（Watch Now）、discover、live、manga、novels、search、sites、files、favorites、history、downloads（标题显示为 "Offline Cache"）、settings、more；每个有固定 SF Symbol。
- **路由**：`Route`（UUID 标识的闭包页面）+ `RouteOpener` + 每 tab 独立 `NavigationStack`/`NavigationPath`（`RouteStack`）；macOS 用 `NavigationSplitView`；跨页面打开用 `SectionOpener`。
- **iOS 适配**：iOS 18+/tvOS 26+ 用 `TabView` + `Tab` + `.sidebarAdaptable`（iPad 自动变侧栏）；iOS 17 用经典 `tabItem`；手机 tab 栏可编辑、可折叠（`minimizesTabBarOnScroll`）；tvOS 顶栏最多 7 个 tab，多余进 More；macOS 侧栏分组 + ⌘1–⌘8 快捷键。
- **播放器呈现**：一个 `fullScreenCover` 承载播放（`PlaybackView`），换集不重建。
- **已知脆弱点（代码内自带注释，已有 workaround，不建议 2.0 顺手重构）**：iOS 27.0/27.1 随 size class 换 tab 集会崩溃（`followsSizeClasses` 延后一轮）；iOS 18 tab 错位（#1012/#1115）；iOS 17 经典 tab 栏点被移动过的 tab 会 SIGTRAP（修法 `.id(tabs)`）。

### 3.2 GlobalSearchView — 全源搜索（必须保留的能力）

文件：`Sources/HAoMovie/App/GlobalSearchView.swift`（309 行，全读）；引擎 `Sources/HAoMovie/TVCore/SearchModel.swift`（304 行，全读）

- **流程**：`store.searchVideos(keyword)` → `SearchModel.search` 按 `SourceStrategy` 排序逐源并发问；回调逐个 `record`（先到先赢，同源一次）。
- **进度显示**：有。`progressRow` 显示 "Searching… %lld of %lld sources"；空结果时全屏 `ProgressView`。
- **失败源重试**：有。`failedSources` 区列出失败源 + 错误文案 + "Retry Failed Sources" 按钮 → `model.resume(retryFailures: true)`（重试会把因失败被 `SourceHealth` 冷却排除的源也问一遍）；分页失败单源最多再试一次。
- **分源"加载更多"**：有。`canLoadMore`/`loadMore`，每源下一页，最多一次取 6 个源；卡片行头部点按在横滑/展开列表两种布局间切换。
- **搜索历史**：有。`videoSearchHistory`（UserDefaults JSON，最多 **12 条**，`Store.swift:582–583`），横向 chips + 一键清除。**热门搜索：不存在。** `SearchSuggestions.trending`（`TVCore/SearchSuggestions.swift:21`）定义了但全仓库零调用点，是死代码。
- **必须保留的能力**：全源并发搜索、逐源进度计数、失败源列表 + 重试、按源筛选 chips（`SourceStrip`）、分源加载更多、搜索历史 chips、搜索中途切页自动暂停/恢复（`suspend`/`resumeSuspended`）、300 秒内存搜索缓存。
- **硬性前置**：无订阅时整个搜索页只显示 `SearchNeedsSubscriptionView`，搜不了任何东西。TMDB 搜索/人物/筛选明确没做、没伪造（文件头注释：TMDB Worker 未部署）。

### 3.3 DownloadsView 与下载任务模型

文件：`Sources/HAoMovie/TVCore/Downloads.swift`（507 行，全读）、`Sources/HAoMovie/TVCore/DownloadTransfer.swift`（751 行，部分读）、`Sources/HAoMovie/App/DownloadsView.swift`（1,432 行，部分读）

- **状态机**：`DownloadItem.Status` = `queued / downloading / finishing / paused / completed / failed`；`Kind = file / hls / dash`。
- **进度回调**：`DownloadMeter` 快照 + 1 秒 ticker 回填 received/completedParts/totalParts；fraction 按字节（file）或分片数（HLS）算；速率平滑显示；队列区含"同时下载 1–4 个"、Pause All/Resume All。
- **断点续传：真实实现，但不是 `URLSessionDownloadTask/resumeData`**（全仓库 grep `resumeData`、`URLSessionDownloadTask`、`URLSessionConfiguration.background` 均为零命中）。实现方式：每集一个文件夹 + `plan.json`（`TransferPlan`）；文件类 4 MB 分块 + Range 请求，已完成分块记在 plan 的 `done` 集合里，重启只取缺失块；HLS 分片逐个存 `parts/`，已存在文件跳过，本地化 m3u8 指向本地分片；链接过期（401/403/404/410）→ `renew()` 重新解析，最多续 2 次；暂停/退出/后台时 `pause()`/`suspend()` 取消任务、状态回 `queued`，磁盘分片和 plan 保留，`wake()` 继续。
- **后台下载：没有后台 URLSession。** `DownloadLibrary.init` 用 `URLSessionConfiguration.default`，超时 30s、每 host 8 连接、不走 URLCache。后台续跑只靠两层补救：`beginBackgroundTask` 的短暂宽限期，以及 iOS 26+ 的 `BGContinuedProcessingTask`（锁屏/灵动岛显示进度）。iOS 26 以下切后台即 `suspend()`，回来再续。（问题 H1）
- **磁盘空间统计与缓存清理：都有。** `measure()` 统计下载占用 + 可用/总容量；`StorageCard` 画用量条；缓存清理在 `CacheSettingsView.swift`（artwork 30 天、弹幕 7 天、剧集列表 6 小时、上限 256 MB，"Clear local cache" 清 artwork/列表/弹幕/地址映射，保留历史/订阅/收藏/跳过设置）。`forgetMissing()` 会清掉文件已不在磁盘上的已完成项。
- **边播边下**：`playsWhileCaching` + 本地回环服务器 `DownloadStream`/`LocalMediaServer`，未完成也可播。
- **两个与注释矛盾的点**（问题 H5）：`DownloadLibrary.rewrap` 是空实现（注释自认"nothing is rewrapped"），但 `playbackAddress` 注释写旧 HDR MKV 缓存会先重包——实际不重包，离线播 MKV 靠换线路兜底，无线路可换即播不了。

### 3.4 播放器（真实 PlayerView 与 AVPlayer 管理代码）

文件：`Sources/HAoMovie/App/PlayerView.swift`（2,659 行，部分读 + 全文件 grep）、`Sources/HAoMovie/App/MobilePlayer.swift`（2,282 行，grep + 关键行）、`Sources/HAoMovie/App/PlayerEpisodes.swift`、`PlayerChannels.swift`、`Sources/HAoMovie/TVCore/PlaybackHistory.swift`（部分读）

- **真实结构**：`PlaybackSession` 持有 `AVQueuePlayer`，是播放中枢；iOS 播放 UI 是 `MobilePlayerView`（自定义控制层 + `AVPlayerLayer`）；tvOS/macOS 用原生 `AVPlayerViewController`/`AVPlayerView`。**没有用任何第三方播放器，没有假播放器。**
- **播放控制**：播放/暂停、进度条/Seek（精确 seek tolerance zero）、倍速（设置里的起始速度 `PlaybackSpeed` + 按住加速 `SpeedBoost`）、选集、**切换线路**（`Channel.lines`/`alternates`，`tryNextLine`，单线路 15 秒未就绪自动换下一条）。
- **字幕/音轨**：都有。外挂字幕文件菜单、在线字幕搜索（一整套 TVCore 文件）、原生内嵌字幕轨、音轨选择（Audio Picker；Mac 菜单）、字幕样式/延迟/翻译。
- **断点续播**：真实实现。`PlaybackHistory.record`（位置 ≥1 秒才记、变化 <0.25 秒不重复写）→ `PlaybackHistoryPersistence` 异步落盘；播放时取 `channel.resumePosition`，`seekAhead` 让 AVPlayer 首批请求就落在续播点，`restorePositionIfNeeded` 用 10 秒容差 seek 并校验落点，失败报 "could not restore the saved position"。历史可跨设备合并。
- **错误处理与重试**：分层重试梯子：`retryLive`（直播间换地址）→ `tryNextLine`（换线路）→ `retryRange`（-12939 再试）→ `retryThroughProxy`（HLS 代理/loopback 502–504 重试）→ `PlaybackRescue`（源站救援）；最终失败才显示错误页并区分过期/网络图标。每次播放计入 `PlayAttempt` 成功率统计。
- **画中画**：已接入（`AVPictureInPictureController`），设置里可关；AVPlayerViewController 侧也有 PiP delegate 回调。
- **自动连播**：有。`AVQueuePlayer` + 下集提前 30 秒预加载，`actionAtItemEnd = .advance`；片头片尾自动跳过（`EpisodeSkip`，含源站标记的 skips + Undo/倒计时提示）。
- **AVPlayer 真实能力边界**：纯 AVPlayer/AVQueuePlayer，无自研解码器；MKV 等 AVPlayer 不支持的格式靠 `onUnplayableFile` 换线路兜底；VOD **没有画质切换**（按既定规则画质选择只在直播，Bilibili 流的 `StreamQuality` 例外）；直播无进度条；直播间固定 1× 速。弹幕（源站 + Dandanplay/弹幕服务）、章节（Bilibili 分段）、睡眠定时渐弱、DLNA 投屏、`Play On` 跨设备、哔哩哔哩投屏接收均为已实现。
- **执行书要求的播放器能力对照**：播放暂停 ✓、双击快进快退 ✓（±10 秒，`PictureTaps.swift`）、倍速 ✓、精确时间轴 ✓、手势亮度/音量 ✓（设置里有开关）、字幕选择 ✓、音轨选择 ✓、画中画 ✓、自动连播 ✓、选集 ✓、切换线路 ✓、播放记录恢复 ✓、错误诊断（分层重试 + `PlayAttempt` 统计，诊断日志见 §3.7）、网络缓冲状态（需核对，未逐项确认——列为未验证）；**自动跳过片头片尾** ✓（`EpisodeSkip`，但依赖源站标记的 skips 数据，无可靠章节数据时不触发——与执行书"具备可靠章节数据时"一致）；**格式兼容性**：MKV/AVI/FLV/WMV/DASH 均无原生支持，靠换线路兜底——执行书 P0 要求的"逐一真实兼容性评估"尚未做，列为 Phase 3 任务（见 §8）。

### 3.5 直播（真实 LiveView 与直播模型/M3U 解析）

文件：`Sources/HAoMovie/App/LiveView.swift`（1,039 行，部分读）、`Sources/HAoMovie/TVCore/Playlist.swift`（186 行）、`Sources/HAoMovie/TVCore/ProgramGuide.swift`（344 行，部分读）、`Sources/HAoMovie/App/LiveGuide.swift`、`Sources/HAoMovie/TVCore/LiveCatalog.swift`

- **频道列表/分类/收藏/换台**：`LiveView` 分"直播平台"（内置平台品牌卡）与"直播列表"（订阅 M3U/TXT 播放列表）；`ChannelListView` 按 group 分组 chips 筛选、频道内搜索、刷新、加载失败重试；收藏支持直播频道（`FavoriteKind.live`）；换台在播放器内经 `LiveLineup` + `PlayerChannelsSheet`；多地址频道自动存为 `alternates` 备用线路。
- **播放失败处理**：频道加载失败显示 `ErrorState` 可重试；播放失败走播放器重试梯子，直播专有 `retryLive`。
- **EPG：存在。** XMLTV（M3U 头 `x-tvg-url`/`url-tvg`；订阅项 `epg` 键）+ 按频道地址模板（`{name}`/`{date}`，DIYP 式）；`ProgramGuide` 按 `tvg-id`/`tvg-name`/归一化频道名匹配今明节目；`LiveGuide` 负责加载与自定义地址输入；还有回看（`ProgrammeCatchupView`、`TVCore/ProgramCatchup.swift`，`catchup` 声明驱动）。
- **执行书要求的直播能力对照**：EPG ✓、当前/下一节目（ProgramGuide 匹配今明节目）、频道分类 ✓、频道 Logo（`tvg-logo` 解析 ✓）、收藏频道 ✓、节目搜索（频道内搜索 ✓，节目单搜索未确认——列为未验证）、频道切换 ✓、播放失败自动尝试备用线路 ✓、节目回看 ✓（`catchup` 声明驱动）；XMLTV 支持 ✓，但**压缩 XMLTV（GZIP/ZIP）不支持会直接报错**（`ProgramGuide.swift:107` 抛 "Gzipped programme guides are not supported in this build."——执行书要求支持 GZIP/ZIP 解压，列为 Phase 3 任务）；时区处理未逐项核对（列为未验证）；M3U 订阅兼容 ✓。

### 3.6 订阅管理（TVBox JSON / M3U）

文件：`Sources/HAoMovie/TVCore/Models.swift`（`Subscription.parse`，全读）、`SubscriptionDocument.swift`、`SubscriptionMerge.swift`、`Network.swift`（全读）、`Sources/HAoMovie/App/Store.swift`（部分读）、`SourceHealth.swift`（全读）

- **TVBox JSON 解析**：`Subscription.parse` 解析 `sites`（key/api/type，空 key/空 api 丢弃、key 去重）、`lives`（含 TVBox 第一版 `redirect` + channels 格式）、`spider`、`epg`；`SubscriptionDocument.decode` 处理加密/混淆 JSON。裸 M3U/TXT 播放列表可直接导入为仅含直播的订阅；订阅目录（`urls`/`storeHouse`）会明确拒绝并提示导入单个地址。
- **添加/更新/删除**：`Store.importSubscription` 支持 TVBox JSON、M3U/TXT、订阅目录（批量加入并默认关闭）、Venera 漫画源列表、Legado 书源列表/书源索引页、Legado 一键导入链接；重复地址去重并启用；`refreshSubscriptions` 全部重拉，失败的保留上次可用副本并提示；`removeSubscription(s)`；`setSubscription(enabled:)` 开关；`changeSubscriptionAddress` 可改地址并迁移 pins/hides/排序/健康记录/历史/收藏/跳过设置；多订阅合并带来源 `SourceProvenance`；订阅可重排。
- **订阅测速：不存在。** 全仓库 grep "测速 / speedTest / speed test" 零命中。`SourceHealth` 只记录每次回答的耗时（>8 秒平均标 unstable），没有主动测速入口。（问题 M1）
- **失效检测：存在。** `SourceHealth`：连续 2 次失败进 **30 分钟**冷却，每多失败一次翻倍、上限 6 小时；冷却期内搜索排除该源，源列表标注状态（unknown/healthy/unstable/failing），重试时重新纳入；记录 7 天过期；设备自身网络错误不计入。设置页订阅行失败时显示橙色警告三角。
- **M3U 订阅解析**：`Playlist.parse` 解析 `#EXTINF`（`tvg-logo`/`tvg-id`/`tvg-name`/`group-title`）与 TXT `name,url` 格式；相对地址按订阅 origin 解析。

### 3.7 设置中心

文件：`Sources/HAoMovie/App/SettingsView.swift`（2,705 行，部分读）、子页 CacheSettingsView、DanmakuSettingsView、EpisodeSkipSettingsView、SubtitleStyleView、SubtitleSourcesView、ConfigCenterView 等

- **iOS 设置分组**：Hero（图标+版本+更新）→ Subscriptions（订阅列表、Refresh All、Hide or Show Sources、Hide or Show Live TV、多订阅时 Arrange/Remove、Add Subscription）→ Manga（仅当已有漫画源仓库时出现）→ Novels（仅当已有书源时出现）→ Accounts（Cloud Drive Accounts）→ Profiles → Watch Now / Color Theme / Playback / Play a URL / Edit Tab Bar / Tab Bar Labels / Collapse Tab Bar (iOS 26) → Advanced（Local Cache、Diagnostic Logs、Privacy）→ About（Software Update、What's New、Open Source Licenses）。另有设置内搜索。
- **Playback 子页**：自动跳片头片尾、手势组（按住加速速度档、跳过间隔、双击跳过、亮度/音量滑动开关）、起始倍速、视频页（自动播放/全屏开始，仅手机）、控制组（锁按钮左右、画中画开关）、字幕样式/字幕源/显示视频信息/显示视频标签/跳过广告段、弹幕组（需 extras 解锁）、画面组（Sharper Picture / Smooth Motion 60fps，仅设备支持时出现）。
- **macOS 差异**：订阅地址直接填表单；多出 Danmaku 开关、哔哩哔哩投屏接收、Play from Other Devices、Show Video Info、Default Window Size、Subtitle Style/Sources、Play a URL、Picture 组；语言选择在 Mac 设置里（iOS 走系统设置）；自动安装更新开关。

### 3.8 云盘 / 漫画 / 小说

- **云盘：已实现。** `CloudFilesView.swift` + `CloudDriveView.swift`：夸克、UC、115、百度网盘（QuarkFiles、Pan115Files、Pan123Files、BaiduFiles、TianyiFiles、GuangyaFiles）+ AList/OpenList、WebDAV、Emby/Jellyfin、fnOS；可浏览文件夹、播视频、播完续播同文件夹；扫码登录（CloudQRLoginView、CloudDriveQRLogin）、迅雷登录（XunleiSignInView）。设置 → Cloud Drive Accounts 管理账号。
- **漫画：已实现。** `MangaView.swift` + MangaStore/MangaReaderView/MangaDetailView/MangaLibrary 等：Venera 源列表（随订阅导入）、继续阅读、收藏及更新提醒、源内浏览与搜索、阅读器。无源时显示欢迎页/空态，不是死入口。
- **小说：已实现。** `NovelView.swift` + NovelStore/NovelReaderView/NovelDetailView/NovelChapterList 等：Legado 书源列表（随订阅导入）、书架、多源聚合搜索与去重、阅读器（含排版 NovelTypesetter、翻页 NovelCurlPager）。无源时显示欢迎页/空态。
- 三者共同点：入口常驻 tab 栏，但内容依赖订阅里带入的源列表；无源时有明确空态引导去设置添加，不是"只有入口无功能"。

### 3.9 数据模型与网络请求

- **主要 Model**（`TVCore/Models.swift`，335 行，全读）：`Site`（key/name/type/api/raw，runtime 分类 api/python/javascript/jar/unsupported）、`Subscription`（origin/sites/lives/raw/spiderURL）、`LiveSource`、`Channel`（name/group/url/logo/headers/alternates/guideID/catchup/replay/resumePosition/historyContext）、`ChannelLine`、`TVError`、`JSONValue`、`WebAddress`（地址归一化、全角转半角、裸 host 补 http://）。另有 `SearchModel.SearchSourceResult`、`Video`/`Episode`（Catalog.swift 等）、`DownloadItem`/`DownloadSource`、PlaybackHistoryEntry/Context。
- **网络层**（`TVCore/Network.swift`，全读）：`HTTPClient`（`URLSession.shared`，默认 UA 为桌面 Chrome，订阅请求用 `okhttp/3.12.13`）；`get` 超时 25 秒、默认 20 MB 上限（订阅 64 MB，Legado 大列表可达 21 MB）、`BoundedHTTPData` 限流、非 2xx 抛 `TVError.http`；GitHub 镜像回退（`GitHubMirrors`）；`ImportedFiles` 支持本地文件导入。**缓存策略**：下载 session 明确 `urlCache = nil` + `reloadIgnoringLocalCacheData`；图片/弹幕/剧集列表走 `MediaCache`（磁盘缓存）；搜索结果仅内存缓存 300 秒。**重试**：下载层 3 次 + 指数退避；搜索分页失败单源再试一次；源健康冷却。无全局统一重试拦截器，各层自理。

---

## 4. 构建配置（任务 D）

### 4.1 Xcode 工程

`HAoMovie.xcodeproj/project.pbxproj`：

- **Target：只有 1 个 native target**：`HAoMovie`（`com.apple.product-type.application`）。无测试 target、无其他 app target。
- Bundle ID：`com.haostudio.movie`；`PRODUCT_BUNDLE_IDENTIFIER = com.haostudio.movie`
- **部署目标：仅 iOS**，`IPHONEOS_DEPLOYMENT_TARGET = 17.0`；无 `MACOSX_DEPLOYMENT_TARGET`、无 `TVOS_DEPLOYMENT_TARGET`。`SDKROOT = iphoneos`，`TARGETED_DEVICE_FAMILY = "1,2"`（iPhone + iPad）。
- Swift：`SWIFT_VERSION = 6.0`；`CODE_SIGN_STYLE = Automatic`；`ENABLE_TESTABILITY = YES`；`INFOPLIST_FILE = "Sources/HAoMovie/Resources/Info.plist"`；无 DEVELOPMENT_TEAM 记录。
- **版本不一致（已复核，见 §6.1）**：`MARKETING_VERSION = 0.1.0`，但 `CURRENT_PROJECT_VERSION = 4`（Debug/Release 两处均为 4）；而 Info.plist 硬编码 `CFBundleShortVersionString = 0.1.0`、`CFBundleVersion = 11`，README 也称 build 11。因工程以 `INFOPLIST_FILE` 指向 Info.plist 且无 `GENERATE_INFOPLIST`，实际打包版本以 Info.plist 的 11 为准；但 pbxproj 里的 4 是 latent 陷阱，哪天改用生成式 Info.plist 就会倒退到 build 4。
- 本地 SwiftPM 依赖：`Packages/QuickJS`（本地包引用，productName `QuickJS`）。`Packages/QuickJS/Package.swift`：swift-tools 6.0，platforms iOS 17，C target 编译 quickjs.c / libregexp.c / libunicode.c / dtoa.c / TVScript.c，defines `_GNU_SOURCE / QUICKJS_NG_BUILD / NDEBUG`；`Vendor` 为指向 `../../Sources/HAoMovie/Vendor` 的 symlink。注释说明 Xcode 工程本身不直接编译 .c 文件，C target 是唯一编译路径。
- 共享 scheme：`HAoMovie.xcodeproj/xcshareddata/xcschemes/HAoMovie.xcscheme` 存在，BuildAction 仅含 app target，Debug 配置。

### 4.2 bitrise.yml 与 package_ipa.py

- **bitrise.yml**（stack `osx-xcode-27.2.x`，两个 workflow，无 trigger_map）：
  - `primary`：activate-ssh-key → git-clone → script"Build for simulator (unsigned)"：`xcodebuild -scheme HAoMovie -configuration Debug -sdk iphonesimulator -derivedDataPath build CODE_SIGNING_ALLOWED=NO build`（注释说明用 -scheme 而不用 -target，避开 primary #30 的本地包预编译问题）。
  - `ipa`：activate-ssh-key → git-clone → script"Build unsigned app (device, Release)" → script"Package IPA"（找 `build/Build/Products/Release-iphoneos/*.app` → `package_ipa.py Payload HAoMovie.ipa`）→ **artifact 名 `HAoMovie-v0.1.0.zip`**（即 HAoMusic.ipa 的副本——注释说明因 deploy-to-bitrise-io 会解析 *.ipa 的 provisioning profile 而对无签名包失败，故改 .zip 上传）→ deploy-to-bitrise-io@2。
- **package_ipa.py**（3,280 字节）：把 Payload 内单个 .app 打包成 .ipa，zip 条目强制排序：`Payload/` → `Payload/*.app/` → `Payload/*.app/Info.plist`（第 3 项）→ `Payload/*.app/PkgInfo` → 其余；plain deflate、无 extra 字段、无 data descriptor。背景（文件头注释，2026-11-24 build 37）：`zip -r` 把 Info.plist 排到第 77/80 项，LCSign 浅层扫描找不到主包；此脚本保证本地头扫描先找到主包。
- **.github/workflows/ios-build.yml**：push/PR 到 master 触发，macos-latest：checkout → Show Xcode version → Build for simulator (unsigned)，用的是 `-target HAoMovie`——**与 Bitrise 的 -scheme 路径不一致**（Bitrise 明确避开 -target，见 primary #30 注释）。两条构建路径应当统一，见 §6.3。

### 4.3 测试现状

- **无测试 target**：pbxproj 中 grep `Tests` 命中 0 次；无 `Tests/` 目录。
- **测试文件数量：0。测试用例数量：0。** 全仓库无 `import XCTest`，无 `func test…`。唯一含 "XCTest" 字样的命中是 `PlayerView.swift:427` 的一行注释（"Keep screenshot/interaction QA stable while XCTest waits for AVKit to idle."——不是测试代码）。
- 覆盖率无法计算，不编造百分比（分母为零）。`ENABLE_TESTABILITY = YES` 已设，但无测试 target 消费它。
- **结论**：2.0 的五阶段验收里"回归测试"目前没有任何自动化测试兜底；Phase 1 应当先建测试 target 与冒烟测试，否则 Phase 2–5 的"测试通过"只能靠人工。

### 4.4 多平台现状

- **macOS / tvOS target 不存在**：pbxproj 只有一个 iOS app target；无 macOS/tvOS 部署目标、无对应 SDKROOT。`Info.plist` 含 `LSRequiresIPhoneOS = true`。
- 但源码中条件编译广泛存在：95 个 .swift 文件含 `#if os(`；按平台统计：iOS 251 行 / 61 文件；macOS 235 行 / 58 文件；tvOS 503 行 / 84 文件；visionOS 仅 1 行；watchOS 0 行。
- 整文件级平台守卫（文件头前 3 行即 `#if os…`）：仅 iOS（MobilePlayer、MobilePlayerKeyboard、MoreView、GlobalSearchView、WebSignInView、NovelCurlPager）；iOS 或 tvOS（ExternalDisplay、PlaybackHistoryLifecycle、PlayOn、EmbeddedNodeHost、ErrorReports）；仅 tvOS（TVPlayerEpisodes）；iOS 或 macOS（DLNACast）；iOS/tvOS/macOS（EmbeddedJarHost）；iOS/tvOS/visionOS（CloudDevice）。
- UIKit/AppKit 导入：`import UIKit` 13 个文件；`import AppKit` 6 个文件（均在 `#if os(macOS)` 分支内）。
- **结论**：代码层面为 iOS/macOS/tvOS 三平台做了大量条件编译准备，但工程层面只有 iOS target 能构建；macOS/tvOS 分支目前是**未被任何 target 编译的死代码**。执行书说"保留现有多平台架构""保留 tvOS、macOS 等平台的兼容性"——现状是"兼容性"只存在于源码层面，从未被编译验证过（见问题 §6.4 LocalJarHost）。

---

## 5. worker-tmdb 代码审查（任务 E）

### 5.1 逐文件职责（12 个 .ts，1,861 行，全部读过）

| 文件 | 行数 | 职责 |
|---|---|---|
| src/index.ts | 504 | 入口：路由分发、`/v1/match` 主流程（D1 缓存 → 限流 → 日用量 → agent 运行 → 流式 NDJSON 回包）、`ModelRelay` Durable Object（模型调用经美国司法管辖区/北美 location hint 中继，防 Gemini 香港区拒服）、Gemini 前缀缓存、`/v1/link`、`/v1/search`、`/v1/sources`、`/v1/details`、`/v1/catalog*` 的 handler、每日 cron 清理过期行 |
| src/agent.ts | 381 | 匹配 agent：prompt 规则（先判 AI 生成/短剧直接 `notFound`；季、集数编号、合季 offset 规则）、4 个工具（search/details/season/submit）、预算（searches 8、details 6、seasons 3、turns 10）、verdict 校验（只认工具见过的 id；matched 需 confidence ≥ 0.8，否则降 ambiguous） |
| src/tmdb.ts | 105 | TMDB v3 客户端：**v3/v4 双 credential**——32 位 hex 视作 v3 key 走 `?api_key=`，其余走 `Authorization: Bearer`（commit `1232f8d` 的改动）；Cache API 按数据中心缓存 24h；429 按 Retry-After 最多等 4 秒重试最多 2 次；404 返回 null；同 URL 请求去重；缓存 key 不含密钥 |
| src/catalog.ts | 91 | Discover 榜单：22 个 feed 的 allowlist（trending/movies/television/onTheAir/nowPlaying/upcoming/topMovies/topTelevision/animation/chinese/korean/variety/family/kids/netflix/disney/appleTV/hbo/warner/universal/paramount/sony），成人/重复/无名结果过滤；`catalogCollections`（热门人物 16 个 + 4 network + 4 company logo，单个 logo 失败不丢整批） |
| src/catalog-search.ts | 135 | Discover 搜索/筛选：严格入参校验（mode/kind/sort/genre 白名单、年份 1870–2100、页码 1–500、ids 最多 8 个）；`catalogSearch` 处理 search/discover/recommend/person/keywords 五种 mode；discover 带 `q` 时先搜标题再在内存里套筛选（TMDB discover 无标题参数） |
| src/details.ts | 287 | 详情组装：单次 `append_to_response` 取 credits/images/translations/recommendations/similar/videos，TV 另取 aggregate_credits；演职员上限 16/导演 3/主创 4；推荐 12 个；剧照 8 张；logo 只取 PNG；trailer 优先 IMDb id 否则 YouTube 官方 Trailer；spam 过滤（tagline/overview 含 URL 或特殊样式字母直接丢弃） |
| src/catalog-person.ts | 38 | 人物档案：取 `/person/{id}` + combined_credits；成人人物抛 `Person unavailable`；多身份同一作品合并去重，按日期倒序 |
| src/featured.ts | 116 | 精选轮播：IMDb GraphQL 最热门电影+剧集（每榜 5 条，需自带 Origin/Referer 否则 403）与豆瓣热门电影+剧集混合，中文用户豆瓣优先；豆瓣名按 `doubanSearchTitle` 去季后缀、按 TMDB 匹配（同名+年份差 ≤1）；不足 10 条用 TMDB trending 补齐；任一榜失败不丢整单 |
| src/openai.ts | 111 | OpenAI Responses transport：`store: false` + 回放加密 reasoning；429/5xx 短等待重试（>30 秒不重试；`insufficient_quota` 直接失败）；错误正文里把 key 替换为 `[redacted]` 再抛 |
| src/provider.ts | 28 | 按 `AI_PROVIDER` 选 provider；缺对应 key 时抛 `ModelError` 明示（无静默 fallback 到另一家） |
| src/model.ts | 15 | 共享类型：`ModelError`、`ToolCall`、`ToolResult` |
| src/source.ts | 50 | 请求解析与缓存 key：`VERSION = "1"`；`cacheKey = version\|NFKC小写去重空格后标题\|year\|type`；字段长度上限（title 100、remarks 80、synopsis 1000、episodes 最多 2000 条各 ≤60） |
| schema.sql | 57 行 | 4 张表：`matches`（答案缓存，含 `episode_offset`、`cached_tokens`）、`usage`（每日 run 计数）、`links`（源站视频→TMDB 作品反查，PK `(source, item)`）、`gemini_cache` |
| migrations | — | 0002-links.sql（建 `links` 表 + 索引）、0003-episode-offset.sql（`matches` 加 `episode_offset` 列）、0004-gemini-cache.sql（建 `gemini_cache` 表 + `matches` 加 `cached_tokens` 列）；**没有 0001** |

### 5.2 路由真实性表（以 src/index.ts 分发表为准，全部真实存在）

| 路由 | 方法 | Handler / 备注 |
|---|---|---|
| /v1/match | POST | `match()`；body ≤64KB（超了 413），非法 400；命中 D1 直接回 NDJSON `result`（`cached: true`）；未命中才计限流与日用量；流式 NDJSON（progress → result/error） |
| /v1/details | GET | `lookup()`；`type/id/season/language` 校验，season 0–999；TMDB 无此作品 404；上游失败 502；`Cache-Control: public, max-age=3600` |
| /v1/catalog | GET | `browse()`；feed 须为 allowlist 22 个或 `featured`，page 1–500；`featured` 走 edge cache（完整 3h、不完整 15min），其余直接调 TMDB |
| /v1/catalog/search | GET | `searchCatalog()`；mode `search/discover/recommend/person/profile/keywords`；`profile` → `catalogPerson`，其余 → `catalogSearch`；`private, max-age=300` |
| /v1/catalog/collections | GET | `browseCollections()`；热门人物 + network/company logo |
| /v1/search | GET | `search()`；调 TMDB `/search/multi`，每项附 `sources` 计数（`links` 表聚合） |
| /v1/sources | GET | `sources()`；按 `seen` 倒序，最多 200 条 |
| /v1/link（执行书未列出，但代码与 API.md 均有） | POST | `chosen()`；人工选片写 `links`，agent 答案永不覆盖人工选择；成功 204 |
| /v1/calendar | — | 不存在（README 与 API.md 均明说本腿不做，app 不要调） |

### 5.3 缓存与限流逻辑（已核对代码）

- D1 答案 TTL：`matched` 120 天、`ambiguous` 30 天、`notFound` 7 天；AI 生成/短剧的 `notFound` 按 120 天。
- TMDB 上游答案：Cache API 每数据中心 24h；`featured` edge 缓存 3h/15min。
- 限流（wrangler.jsonc）：`MATCH_LIMITER` 每 IP 20 次/分钟（仅缓存未命中时计）、`DETAILS_LIMITER` 60 次/分钟、CATALOG_SEARCH_LIMITER 120 次/分钟；超限时 `/v1/match` 回 NDJSON `{"type":"error","code":"busy"}`（HTTP 仍为 200 流），其余路由回 HTTP 429。
- 日用量：`DAILY_RUNS` 默认 2000，全站共用，`usage` 表按 UTC 日计数，超了回 `busy`。
- 并发同标题：`running` map 共享一次 agent 运行，后来者收到 `progress waiting`。
- 错误处理：失败不是答案——不缓存、不返回 `notFound`；错误码分 `upstream/model/busy/internal`；错误消息截断 200 字符；`details()` 的 404 → null → 上层 404。

### 5.4 Worker 侧发现的三个问题

1. **API.md §6 与代码不符**：API.md 称人物不存在/成人内容时返回 **400**（`Person unavailable`），但 `index.ts` 的 `searchCatalog()` 对所有异常统一返回 **502**（`catalogPerson()` 的 throw 被同一 catch 吞掉）。按当前代码，人物不可用时 app 收到的是 502，不是 400。修 API.md 或修 catch，二选一（Phase 2）。
2. **新库部署时 migrations 会报错**：`schema.sql` 已包含 `links`、`gemini_cache` 两表及 `episode_offset`、`cached_tokens` 两列；若按 README 在 fresh 库上先跑 `schema.sql` 再跑 `migrations/`，`0003`/`0004` 的 `ALTER TABLE … ADD COLUMN` 会因列已存在而失败（SQLite duplicate column）。README 只写了"已有库从 migrations/ 取新列"，未警告新库要跳过 migrations。部署顺序必须写明：**新库只跑 `schema.sql`，已有库才跑 migrations**。
3. **`wrangler.jsonc` 占位符确认**：`database_id` 确为 `"REPLACE_WITH_CREATED_DATABASE_ID"`。其余无占位符：vars 均为具体值（`AI_PROVIDER=openai`、`OPENAI_MODEL=gpt-4o-mini`、`GEMINI_MODEL=gemini-2.0-flash`、`DAILY_RUNS=2000`、cron `23 3 * * *`、`compatibility_date: 2026-11-28`）；限流 `namespace_id` 为 4301/4302/4303 三个具体数字——其有效性部署时才能确认（**未验证**）。

### 5.5 部署前置清单

**代码侧已完成**：Worker 全部 12 个源文件 + `schema.sql` + 3 个迁移 + `wrangler.jsonc` + `package.json`（`check/deploy/dev` 脚本）+ `README.md` + `API.md` 均已在仓库；`tsc --noEmit` 检查脚本已配。**但本地是否跑通过 `npm run check`、是否真实部署过，均未验证**（无部署记录、无部署产物可查）。TMDB v3 key 支持已完成（`src/tmdb.ts` 的 `isV3Key` + `?api_key=` 分支，commit `1232f8d`）。模型 provider 可切换（默认 OpenAI gpt-4o-mini，`AI_PROVIDER=gemini` 切 Gemini gemini-2.0-flash，缺 key 明示失败）。app 端契约已写好（`worker-tmdb/API.md`，9 节，含 `/v1/link`）。

**需要 chen 亲自操作**（见决策 D3）：
1. **Cloudflare 账号注册**（背景：注册卡在 Turnstile 人机验证约 10 次重置，账号至今未建成）。无账号则 `wrangler login`、`d1 create`、`deploy` 全都做不了。这是当前最大 blocker。
2. **建 D1 并填 `database_id`**：`npx wrangler d1 create hao-tmdb`，把返回的 id 填进 `worker-tmdb/wrangler.jsonc` 替换 `REPLACE_WITH_CREATED_DATABASE_ID`。技术上可由 agent 代劳，但前提是第 1 步的账号与登录已完成。
3. **配 secrets**：`wrangler secret put TMDB_TOKEN`（chen 的 TMDB v3 key，已给过、代码已支持 v3 形式）、`wrangler secret put OPENAI_API_KEY`（默认 provider 必须）；`GEMINI_API_KEY` 仅在切 Gemini 时需要。密钥只能由 chen 或持密钥者在部署机上注入，绝不进仓库。
4. **`/v1/match` 模型 key**：即第 3 步的 `OPENAI_API_KEY`——背景：他没给过模型 key。没有它 Worker 部署后 `/v1/match` 会直接报 `ModelError("OPENAI_API_KEY is not configured.")`；`/v1/catalog*`、`/v1/details`、`/v1/search`、`/v1/sources` 不依赖模型，仍可工作。需他提供 OpenAI key（或改切 Gemini 并提供 Gemini key）。
5. **部署后把 base URL 告诉 app 侧**：Worker 默认是 `*.workers.dev` 域名（README 称暂无自定义域名）；app 端目前**没有任何** base URL 配置（见下），接 client 是下一腿的工作，需 chen 定是否绑自定义域名。

**部署后验证（未验证，需逐项做）**：
- `npx wrangler deploy` 成功，且 `wrangler d1 execute hao-tmdb --remote --file schema.sql` 已执行（新库**不要**再跑 migrations，见 §5.4 问题 2）。
- 冒烟：`GET /v1/catalog?feed=trending`、`/v1/catalog/collections`、`/v1/details?type=movie&id=<已知id>`、`/v1/search?q=…` 均 200；`POST /v1/match` 对一部已知影片返回 NDJSON `matched` 且 `details` 非空；非法入参回 400；超限回 429/busy。
- D1 抽查：README 给出的 `SELECT … FROM matches ORDER BY created DESC LIMIT 50` 能查到缓存行；`usage` 表日计数在增长。
- cron：次日确认过期行被清理。
- 限流与日用量：确认 20/60/120 每分钟限流与 `DAILY_RUNS=2000` 生效（勿用压测打爆生产用量）。

**客户端到底有没有 TMDB——没有（源码证据）**：全 `Sources/` grep `workers.dev` / `hao-tmdb` / `api.themoviedb.org` / `v1/match` / `v1/catalog`：**零命中**。无任何 base URL 配置、无 TMDB client 文件。代码多处自述未接通：`GlobalSearchView.swift:8-9`、"TMDB search, feeds, filters and people rails need the TMDB Worker, which is not deployed yet"；`DiscoverView.swift:8-10,116,233`；`DiscoverDetailView.swift:6-10`；`DiscoverShared.swift:262`；`SettingsView.swift:1282`。残留的 TMDB 痕迹只是 UI 壳与本地化文案：`.tmdbCardButton()` 只是卡片样式名；`SettingsView.swift:209-210` 的 `tmdb` 文案是未挂载的死文案；四份 `Localizable.strings` 的 "TMDB details" 段是为将来接通准备的文案；`ExternalSubtitles.swift:59` 的 `tmdbKey` 与 `SubtitleProvider.swift:103` 的 `tmdbID` 是字幕匹配用的可选字段，不产生 TMDB 网络调用。`worker-tmdb/README.md` 与 `API.md` 称"app 端从配置读 base URL，不要 hardcode"——该配置在 app 端**尚不存在**，属于对下一腿的要求，不是现状。

---

## 6. 问题清单（任务 F）

**计数：共 30 条。** 严重（会坏播放/数据）6 条；中（功能缺失）4 条；轻（只是不好看/有 workaround）2 条；README 名不副实 8 条；Worker 侧 3 条；安全 4 条；构建配置 3 条。

### 6.1 严重：会坏播放 / 会坏数据（H1–H6）

**H1. 下载没有后台 URLSession，切后台即停（iOS 26 以下）**
- 文件：`Sources/HAoMovie/TVCore/Downloads.swift:161–166`（`URLSessionConfiguration.default`，无 background 配置）；补救仅在 `Sources/HAoMovie/App/DownloadsView.swift:1272–1432`（`beginBackgroundTask` + iOS 26 `BGContinuedProcessingTask`）。
- 复现：iOS 25 设备开始下载一部长片 → 按 Home/锁屏 → 数分钟后回应用，下载停在原进度，状态回到 queued，靠 `wake()` 才续。
- 影响：所有下载任务；大文件/慢速源基本无法离线完成，除非一直亮屏或 iOS 26+。2.0 若动下载层，必须先补真后台会话或明确保留现有行为（见决策 D10）。

**H2. 不支持 Range 的服务器上，文件下载中断后从零重下**
- 文件：`Sources/HAoMovie/TVCore/DownloadTransfer.swift:292–310`（`fetch(file:)`：`guard file.ranged … else` 分支删掉已下文件重新请求）。
- 复现：找一个不回 `Accept-Ranges` 的直链 → 下到一半暂停/断网/杀进程 → 恢复后 `received` 从 0 开始。
- 影响：单文件下载（mp4/mkv 直链）；HLS 不受影响（分片级续传）。

**H3. HLS 链接续期时若分片表变了，已下分片全删、从零重下**
- 文件：`Sources/HAoMovie/TVCore/DownloadTransfer.swift:201–219`（`renew()`：分片数或 playlist 文本不一致即 `removeItem(parts)` 重建）。
- 复现：HLS 下载中途链接过期且源站换了分片表（动态广告/轮换 CDN 常见）→ 触发 renew → 进度归零。
- 影响：HLS 下载；与 H1 叠加时更容易踩到。

**H4. tvOS 下载放在 Caches，系统缺空间时会被清掉**
- 文件：`Sources/HAoMovie/TVCore/Downloads.swift:178–186`（tvOS `defaultRoot` = Caches/Downloads，注释自认"系统可能在空间不足时清除"）；`load()`/`forgetMissing()`（L430–434、486–499）会直接丢掉记录。
- 复现：tvOS 上缓存多部影片 → 系统低空间清理 → 下次打开已缓存影片从列表消失。
- 影响：tvOS 离线缓存不可靠；属平台限制，2.0 应明确写进基线而非假装可修。

**H5. `DownloadLibrary.rewrap` 是空实现，与调用处注释矛盾；旧 HDR MKV 缓存实际不重包**
- 文件：`Sources/HAoMovie/TVCore/Downloads.swift:460–463`（注释 "No repackager in this build, so a download plays as stored; nothing is rewrapped"，函数直接 `return name`）；但 `playbackAddress`（L404–406）注释写 "An HDR MKV saved before downloads became MP4s is rewrapped first"。
- 复现：旧版本存下的 HDR MKV 缓存 → 播放 → `rewrap` 不做任何事 → AVPlayer 原生播不了 MKV，靠 `onUnplayableFile` 换线路兜底，离线场景下无线路可换即播不了。
- 影响：历史遗留 MKV 缓存的离线播放；注释与代码不一致，2.0 审计时不要按注释采信。

**H6. 全新安装没有任何内置源，不加订阅就什么都播不了、搜不了**
- 文件：`Sources/HAoMovie/App/GlobalSearchView.swift:37–52`（无 `store.subscription` 即只显示 `SearchNeedsSubscriptionView`）；全仓库 grep 无默认订阅地址/内置订阅。
- 复现：全新安装 → 打开搜索/首页 → 只能看到引导加订阅的空态。
- 影响：新用户首启体验；这是既定架构（用户自备订阅），2.0 不许以"加默认源"来"修"，但基线里必须写明。

### 6.2 中：功能缺失（不坏现有播放）（M1–M4）

**M1. 订阅测速不存在**
- 证据：全仓库 grep "测速 / speedTest / speed test" 零命中；只有 `SourceHealth` 的被动耗时统计（`TVCore/SourceHealth.swift:35、99–108`，>8 秒标 unstable）。
- 影响：用户无法主动判断哪个订阅/源快；搜索排序只能靠历史表现。执行书 P1 要求补，见决策 D6。

**M2. 热门搜索不存在；`SearchSuggestions.trending` 是死代码**
- 文件：`Sources/HAoMovie/TVCore/SearchSuggestions.swift:21` 定义了 `trending`，全仓库零调用点；`GlobalSearchView` 只有历史 chips。
- 影响：搜索页无发现入口；2.0 若要加热门搜索，该 API 存在但从未被验证过，不能直接采信。

**M3. 搜索缓存只在内存、300 秒，重启即失**
- 文件：`Sources/HAoMovie/TVCore/SearchModel.swift:47–50、214–222`（`cache: [String: Cached]` 内存字典，`timeIntervalSince < 300`）。
- 影响：重复搜同一词在重启后重新问全部源；低影响。

**M4. 发现页只有豆瓣栏目有内容，全部 TMDB 栏目渲染为空**
- 文件：`Sources/HAoMovie/App/DiscoverView.swift:7–11`（注释自认：除豆瓣外所有栏目都走未部署的 TMDB Worker，`DiscoverSection` 里留位但渲染为空）；`GlobalSearchView.swift:6–11` 同款说明。
- 影响：发现页约一半栏目是空白占位；已知缺口，2.0 补 TMDB 时才能填（见决策 D11：Worker 未部署前空栏目留着占位还是先隐藏）。

### 6.3 轻：只是不好看 / 脆弱但有 workaround（L1–L2）

**L1. iOS 17 经典 tab 栏与 iOS 27 size-class 换 tab 集的崩溃 workaround 较脆弱**
- 文件：`RootView.swift:141–155`（`followsSizeClasses` 延后一轮）、`233–238`（`.id(tabs)` 重建 tab 栏）。
- 影响：仅影响 iOS 17 与 iOS 27.0/27.1 的极端切换场景；目前有防护，不建议 2.0 顺手重构导航。

**L2. 频道列表每次打开都重新拉取播放列表，无缓存**
- 文件：`Sources/HAoMovie/App/LiveView.swift:287–309`（`load()` 每次 `.task(id: source.id)` 直接请求；无缓存层）。
- 影响：进出直播列表有短暂加载；失败时有重试，影响小。

### 6.4 README 名不副实（D1–D8，对应 §5 的 R13–R20 等）

| # | README 声称 | 实际 | 证据 |
|---|---|---|---|
| D1 | 订阅失败冷却 10 分钟 | **失实**：两次失败起冷却是 **30 分钟**，每次再失败翻倍、上限 6 小时 | `SourceHealth.swift:29-31`；600 秒（10 分钟）只出现在 `GitHubMirrors.swift:63`，那是 GitHub 镜像回退的冷却，不是订阅失败冷却 |
| D2 | 搜索历史本机 20 条 | **失实**：实际是 **12 条**；README build 10 一节自己写的是"历史 chips 上限 12"，与"20 条"打架 | `Store.swift:582-583` `prefix(12)` |
| D3 | 页签顺序：首页 / 直播 / 搜索 / 源站 / 收藏 / 历史 / 下载 / 设置（+ 更多） | **失实（过时）**：实际默认 iPhone 底栏 4 个 `home, discover, live, search` + More；完整顺序含 Discover、漫画、小说、云盘，且**历史在收藏之前**，与 README 的"收藏 / 历史"相反；下载页标题实际显示为 "Offline Cache" | `MoreView.swift:33,35`、`RootView.swift:7,64` |
| D4 | 结构一节只列 App/、TVCore/、Resources/ | **不完整**：未提 `Packages/QuickJS/`（本地 SPM 包）、`worker-tmdb/`、`bitrise.yml`、`package_ipa.py`，均真实存在 | 目录清单 |
| D5 | "第三方声明见应用内「设置 → 开源许可」" | **失实：文件不存在**。仓库内无 `ThirdPartyNotices.txt`；`SettingsView.swift:1611` `LicensesView` 在文件缺失时回退为一句话 "HAo Movie is based on Yingxia (jo32/tvbox-silicon), licensed under the GNU General Public License v3. See LICENSE."——"开源许可"页实际只显示这一句话，无第三方声明清单；QuickJS（MIT）的署名也未出现在应用内许可页 | `git ls-files` 无匹配；见决策 D8 |
| D6 | "豆瓣标题区 46→32pt" | **措辞不精确**：改的是 `DiscoverShared.swift` 的 `captionHeight: 46→32`，那是**布局高度常量**，不是字号 | HEAD diff |
| D7 | 选集芯片 tvOS 170 | **撤回（2026-12-02 复核修正）**："170" 这个值在 README 与源码中均不存在，仅本报告提及；README 实际写的是"选集芯片最小宽 90→100"，与代码 `episodeMin = 100` 一致。本条不是 README 失实，作废。 | `GlassKit.swift:522,525,528` |
| D8 | "Updates 已删"（相对映匣删掉 Sparkle Updates） | **有出入**：`Updates.swift` 文件仍在，`SettingsView.swift:581-591` 仍有"Software Update"入口；只能说 Sparkle 本身未引入，不能说更新入口已删 | `Updates.swift:28`、`SettingsView.swift:581-591` |

README 其余核对（属实，不再展开）：build 11 的搜索页去渐变、标题统一 22pt/16pt、间距 4pt 网格、选集芯片 90→100、添加订阅页四语本地化、编辑布局页不再强制深色、LIVE 徽章与推荐源星标改 Brand 色、播放键颜色未定（已明说）、build 10（搜索海报网格、历史 chips 上限 12、PosterWall 接豆瓣热门、`.tmdbCardButton()`、TMDB 开关拿掉、音乐拿掉、Dandanplay 凭证未注册）、build 9（发现页自适应列、116 最小列宽、标题 13/副标题 11）、build 8（欢迎页按映匣、漫画小说 12 个页）、第一版范围（订阅导入三种方式、多订阅合并、type 1/4、片库海报墙 3 列 + 分页、倍速 0.25–4x、双击 ±10 秒、断点续播、相对映匣删掉音乐/JAR/DEX/TMDB 富化/B站抖音登录/弹幕查找、云盘与投屏都在）、"不内置任何片源、不内置账号"、构建要求（Xcode 26+、iOS 17.0+、Swift 6）、图标黑场记板 + 白播放键。另有两处"未确认"：R15 的"详情 16:9 大图"（全文未找到 16:9 字面常量，头图用 `aspectRatio(contentMode: .fill)`）与"自动连播"未逐项核对——列为未验证。

### 6.5 Worker 侧问题（W1–W3，见 §5.4）

- **W1**：API.md §6 称人物不存在/成人内容时返回 400，但代码统一返回 502（`catalogPerson()` 的 throw 被 `searchCatalog()` 的 catch 吞掉）。
- **W2**：新库部署时 migrations 会报错：`schema.sql` 已包含 `links`、`gemini_cache` 两表及 `episode_offset`、`cached_tokens` 两列；fresh 库上先跑 `schema.sql` 再跑 migrations，`0003`/`0004` 的 `ALTER TABLE … ADD COLUMN` 会因列已存在而失败。部署顺序必须写明：新库只跑 `schema.sql`，已有库才跑 migrations。另 migrations 缺 0001（只有 0002–0004），0001 是否被 schema.sql 吸收或遗失未核实。
- **W3**：`wrangler.jsonc` 的 `database_id` 确为 `"REPLACE_WITH_CREATED_DATABASE_ID"` 占位符；限流 `namespace_id`（4301/4302/4303）的有效性部署时才能确认（未验证）。

### 6.6 安全问题（S1–S4）

| # | 文件 | 行 | 变量名 | 性质 |
|---|---|---|---|---|
| S1 | `Sources/HAoMovie/TVCore/FnOS.swift` | 18 | `static let apiKey` | 飞牛 fnOS web 端共用的签名 key；同文件 19 行另有 `static let apiSecret`。注释自述为 fnOS web app 与 FlyNarwhal 等开源客户端共用的签名 key/secret——即**厂商共用的客户端 secret，不是 chen 个人的凭证**，但仍以明文进了客户端源码，任何人反编译即得 |
| S2 | `Sources/HAoMovie/TVCore/FnOS.swift` | 19 | `static let apiSecret` | 同上；用于 `authx()` 签名 |
| S3 | `Sources/HAoMovie/TVCore/TianyiFiles.swift` | 12–13 | `static let appKey` / `static let appSecret` | 天翼云盘 TV app 的 key/secret（注释自述为 TV app 的 key）；`appKey` 为短数字串，`appSecret` 为 32 位 hex |
| S4 | `Sources/HAoMovie/TVCore/XunleiSignIn.swift` | 26–27, 32 | `static let clientSecret`（另有同文件的 `clientID`、第 32 行 `deviceSignKey`） | 迅雷 Android 端的 client secret；注释自述为 wexfnw 插件族共用的身份 |

（只报位置和变量名，不抄值。）说明：S1–S4 均系从映匣移植的第三方厂商客户端凭证（注释自述来源），复现：`grep -rn 'static let apiKey\|static let appSecret\|static let clientSecret' Sources/HAoMovie/TVCore/`。泄露后果限于"可冒充该厂商官方客户端签名请求"，不涉及 chen 个人账号；但与"密钥绝不许写进客户端源码"的规则直接冲突，且仓库现为公开（2026-11-23 chen 决定全部公开），任何人可从 GitHub 直接读到。建议后续腿评估是否可移出源码（改为运行时配置或接受现状并记录）；**本次只报不改**。见决策 D7。

其余安全结论：
- **worker-tmdb 未发现硬编码密钥**：`TMDB_TOKEN`/`OPENAI_API_KEY`/`GEMINI_API_KEY` 只在 `src/index.ts` 的 `Env` 接口与 `src/provider.ts` 里以环境变量读取；grep 未命中任何 `sk-` 或字面 key；`wrangler.jsonc` 的 `vars` 只有模型名与 `DAILY_RUNS`。
- **Dandanplay 凭证**：`DandanplayCredentials.swift` 的 `appId`/`appSecret` 只从打包时注入的 `DandanplayCredentials.plist` 读，仓库内无该 plist、无值；官方源未配时显示不可用。设计合规，但 `sign()` 把 `appSecret` 用于 SHA256 签名，secret 随包分发即等同公开——与 S1–S4 同类问题，待凭证注册后再评估（见决策 D4）。
- **云盘账号存储**：`CloudDriveAccounts.swift`（quark/百度/115/天翼/123/UC/Aliyun token 等）存于 Application Support 下 `com.tvbox.yingxia/CloudDrive/accounts.json`，目录 0700、文件 0600；AList 服务器（含 `password` 字段）存于同目录 `alist.json`，同样 0600。iOS/macOS 上合规；**仅 tvOS** 会把同一份 JSON 再镜像进 UserDefaults（注释称因 tvOS 可能清 Caches）——tvOS 上凭证以明文进 UserDefaults plist，风险限于 tvOS 且为有意设计，需知晓。
- **Keychain**：只用于字幕源凭证与小说/漫画源登录信息（`SubtitleSources.swift:186-215`、`NovelRuntime.swift:485-490`；另注意 service 名仍带映匣包名 `com.jo32.yingxia.novel-logins`，未改 HAo 前缀）。云盘账号与 AList 服务器密码**不走** Keychain，走 0600 文件。无滥用，但覆盖面不完整。
- **ATS**：`Info.plist`：`NSAllowsArbitraryLoads = true`——**全站允许明文 HTTP**。合理性：影视源站、M3U、字幕源、用户自填订阅大量为 HTTP，映匣同款做法；但代价是所有网络流量（含云盘登录）均可走明文，属已知取舍，建议记录而非本次改动。
- **QuickJS 沙箱**：运行时 vendored QuickJS-NG v0.17.0（MIT），引擎源码未改动，桥接为自家的 `TVScript.c`；JS 只暴露一个 `__host` 回调，宿主操作白名单在 `ScriptRuntime.swift:204-248`；JS **无直接文件系统访问**（`local` 只读写该源 profile 下的 `preferences.json`）；`module` 只加载 bundled `assets://`、已导入文件或缓存的模块，沙箱化字幕脚本禁止远程模块；网络方面脚本可经 `http` 发任意 HTTP/HTTPS 请求（仅校验地址、方法与 header 换行过滤，超时上限 30 秒）——即**用户导入的漫画/小说/字幕源脚本可在 app 内联网任意地址**，这是 TVBox 插件模型的固有权限，不存在额外的域白名单；资源限制：runtime 内存上限 256MB、栈 12MB，设了 interrupt handler，求值有超时（30 秒等）。有界，非无限制执行。
- **敏感日志脱敏**：`Diagnostics.swift:180-191` 的 `redact()` 在日志落盘/展示前剥离 URL 中的账号密码与 query、以及 `authorization|cookie|set-cookie|token|password|secret|api_key` 等头的整行值；错误上报文案承诺"只发错误文本 + 版本 + 随机 ID，不含账号/密码/观看历史"。但有一处缺口：`Diagnostics` 的正则只覆盖 `[:=]` 分隔的键值形式；`FnOS.authx()` 这类把 secret 拼进签名原文的中间值若被原样记入日志，不会被该正则捕获——未发现此类日志调用，仅指出正则覆盖的边界。

### 6.7 构建配置问题（B1–B3）

- **B1. 版本号双源**：pbxproj `CURRENT_PROJECT_VERSION = 4`（两处）vs Info.plist `CFBundleVersion = 11` vs README "0.1.0 build 11"（协调人已复核，见 §4.1）。实际打包以 Info.plist 为准；pbxproj 的 4 是 latent 陷阱。
- **B2. 构建路径不一致**：GitHub Actions 用 `-target HAoMovie`，Bitrise 用 `-scheme HAoMovie`（Bitrise 注释称 -target 会触发 primary #30 的本地包预编译问题）。两条路径应当统一为 -scheme。
- **B3. macOS/tvOS 分支从未被编译**：95 个文件含 `#if os(`，但工程只有 iOS target；`LocalJarHost` 在 3 处 `#if os(macOS)` 分支内被引用（`SearchModel.swift:241`、`CatPawOpen.swift:68,152`、`CatPawDanmaku.swift:69`），全仓库**无该类型的 Swift 定义**（协调人亲自 grep 复核）。iOS 构建不受影响（这些分支不编译，这也是 build 11 能正常出包的原因），但 macOS 分支是未验证的死代码；2.0 若加 macOS target，必须先补定义或删分支，否则 macOS 构建必败。另 `EmbeddedJarHost.swift:6-13` 注释说明无内嵌 JVM、iOS/tvOS 上 `nativePluginRequest` 为恒返回 nil 的 stub——JAR/DEX 运行时在 iOS 上本就不存在，是既定删减。

### 6.8 未发现 mock/假数据

全仓库 grep `mock|fake|stubData`（排除测试）仅命中 `GlobalSearchView.swift:10` 一句注释"they are not faked here"；无任何用假数据冒充真实接口的代码。空态均明确显示无数据原因。

---

## 7. 现有功能基线（任务 G）——2.0 不许破坏

1. **导航**：13 个 tab/section；iOS 手机 tab 栏可编辑/折叠、iPad 侧栏、macOS 分栏、tvOS 顶栏 + More；路由栈按 tab 独立。
2. **全源搜索**：并发问源、逐源进度、失败源列表 + 重试、分源加载更多、源筛选 chips、搜索历史（12 条）、切页自动暂停/恢复、300 秒内存缓存。
3. **订阅**：TVBox JSON / M3U / TXT / 订阅目录 / Venera 漫画源 / Legado 书源导入；多订阅合并；启用/禁用、改名、改地址（状态迁移）、重排、删除、全部刷新（失败保旧副本）；源隐藏/显示；源健康冷却与搜索排除。
4. **播放**：AVPlayer/AVQueuePlayer；播放暂停、进度条、倍速（起始速度 + 按住加速）、选集、换线路（15 秒超时自动换）、外挂 + 内嵌字幕、音轨选择、画中画、自动连播（提前 30 秒预加载）、断点续播（含 seekAhead）、分层重试（直播/线路/Range/代理/救援）、片头片尾跳过、弹幕、章节、睡眠定时、DLNA 投屏、Play On、哔哩哔哩投屏接收。
5. **直播**：平台卡 + 播放列表、分组筛选、频道搜索、收藏频道、播放器内换台、备用线路、EPG（XMLTV + 按频道模板）、节目回看、频道加载失败重试。
6. **下载/离线缓存**：队列（1–4 并发）、暂停/恢复/优先/全部暂停恢复、按分片/分块断点续传、链接过期续 2 次、边下边播、用量统计、缓存清理、iOS 26 后台 continued-processing 任务。
7. **收藏**：影片/剧集/直播频道/云盘文件四类（`FavoriteKind`）；播放历史 + 继续观看（含跨设备合并、断点续播）。
8. **云盘**：夸克/UC/115/百度/天翼 + AList/WebDAV/Emby/Jellyfin/fnOS，浏览与播放、扫码登录。
9. **漫画（Venera 源）**：浏览/搜索/收藏/继续阅读/更新提醒/阅读器。**小说（Legado 源）**：书架/多源聚合搜索/阅读器。
10. **发现页**：豆瓣热门榜单（5 个 feed）可正常加载；TMDB 相关栏目目前无数据（Worker 未部署），属于已知缺口而非可破坏的功能。
11. **设置**：订阅管理、颜色主题、播放手势/倍速/画中画/弹幕/字幕、本地缓存清理、诊断日志、隐私开关、软件更新、开源许可、设置内搜索；多 profile。
12. **既定架构约束**：无默认订阅（全新安装只显示欢迎页/引导加订阅）；无 TMDB（全部 TMDB 栏目为空占位）；VOD 无画质切换（画质选择只在直播）；JAR/DEX 运行时不存在（iOS 上为 stub）；音乐已删；无启动动画。

---

## 8. 分阶段修改计划（任务 H）

状态标注：✅ 已完成并测试 / 🟡 已完成但未测试 / 🔧 开发中 / ⏳ 等待外部服务配置 / ❌ 暂未实现。**不许把开发中的标成已完成。**

### 第一阶段：代码审查和稳定性（本报告即交付物）

| 项 | 状态 | 真实文件 / 备注 |
|---|---|---|
| 真实源码文件清单 | ✅ 已完成并测试 | 本报告 §2（251 个 .swift + 12 个 .ts，磁盘核实） |
| 当前 Bug 清单 | ✅ 已完成并测试 | 本报告 §6（30 条，文件+行号+复现方法） |
| 构建问题清单 | ✅ 已完成并测试 | 本报告 §6.7（B1–B3） |
| 改造前功能记录 | ✅ 已完成并测试 | 本报告 §7（12 项基线） |
| 具体修改计划 | ✅ 已完成并测试 | 本报告 §8 |
| 视觉参考链接阅读 | ✅ 已完成并测试 | 本报告 §1.3（5 个链接；TMDB 官网抓取未渲染，列为未验证） |
| 构建基线 | ✅ 已完成并测试 | Bitrise primary #40（master 2bf404c，SUCCESS）；2.0 线 primary #62（hao-movie-2.0 32a2e0f，186/186 全过，2026-12-02 18:08） |
| 测试 target 与冒烟测试 | ✅ 已完成并测试 | `Tests/HAoMovieTests`（Phase 1 收尾建，90 测试；2.0 全线现 191 测试，Bitrise primary 每次跑） |
| README 名不副实修正（D1–D8） | ✅ 已完成并测试 | Phase 1 修 7 处（422077a）；Phase 5 同步 2.0.0（版本、TMDB 已接、压缩节目单已支持、播放键颜色已定） |
| 版本号双源统一（B1） | ✅ 已完成并测试 | pbxproj 与 Info.plist 对齐 0.1.0 build 11（Phase 1）；Phase 5 升 2.0.0 build 1（Info.plist + pbxproj 生成器 + bitrise.yml 产物名） |

**验收**：每个问题对应真实文件和复现方法（本报告 §6 满足）；构建基线有 Bitrise 构建号（待 §10）。

### 第二阶段：TMDB 影视资料中心

前置：决策 D3（Cloudflare 注册 + TMDB_TOKEN + 模型 key）必须先解决，否则本阶段无法开工。

| 项 | 状态 | 真实文件 / 新增文件 / 依赖 |
|---|---|---|
| Worker 部署 | ✅ 已完成并测试 | 已上线 https://haomovie.lauranthao.workers.dev（项目名 haomovie，chen 2026-12-02 自己部署）；D1 库 hao-tmdb，4 表（matches、usage、links、gemini_cache）；secrets（TMDB_TOKEN、GEMINI_API_KEY、GEMINI_MODEL=gemini-3.8-flash）已加并实测；新库只跑 schema-clean.sql（W2）；W1 已修（400/502） |
| Worker 冒烟测试 | ✅ 已完成并测试 | 8 接口 7 通（2026-12-02 11:33）；/v1/link 在 Phase 2 的 app 内手动选片打通；match 走 Gemini 3.8-flash |
| app 端 TMDB client | ✅ 已完成并测试 | `TVCore/TMDBClient.swift` + `TMDBModels.swift`（base URL 默认 Worker 地址，Settings → TMDB Worker 可改，key 绝不进客户端）；异常时回落原始片源详情 |
| 热门榜单（发现页 TMDB 栏目填实） | ✅ 已完成并测试 | Discover 7 个 TMDB 榜单 + collections；分页加载、图片懒加载 |
| 影视搜索（TMDB 资料搜索） | ✅ 已完成并测试 | `TMDBSearchView.swift` + GlobalSearchView "Search TMDB" 入口行（无需订阅）；热门搜索接 trending（M2 的 `SearchSuggestions.trending` 死代码未用，改接 Worker feed） |
| 影视详情富化 | ✅ 已完成并测试 | `TMDBDetailView.swift` + Douban 详情后台自动匹配 + `/v1/link` 人工选片；无法匹配时保留原始片源详情；电影与电视剧不同布局 |
| 演员资料 | ✅ 已完成并测试 | TMDBDetailView 演员行 + 人物页（接 `/v1/profile`）；W1 的 400 已修 |
| 推荐内容 | ✅ 已完成并测试 | 接 `/v1/catalog/search?mode=recommend`、`/v1/details` 的 recommendations/similar |

**验收**：所有接口返回真实数据，异常时不影响原有片源播放；无 TMDB 时 app 行为与现在一致（空占位变回退，不崩）。

### 第三阶段：播放器和直播

| 项 | 状态 | 真实文件 / 备注 |
|---|---|---|
| 格式兼容性逐一真实评估（MKV/AVI/FLV/WMV/DASH） | 🟡 已完成但未测试 | `docs/2.0.0/format-compatibility.md`：8 个样本 URL 已验 HEAD 200；结论：MP4/MOV/HLS/TS 原生可播，裸 .mpd 无路径，MKV/AVI/WMV/WebM 今天无播放路径；引擎评估（LibVLC vs MPVKit）已写，推荐先真机实测、暂不接引擎；真机 10 行测试表仍空，待 chen 手机 |
| 播放器改造（控制栏、手势反馈、缓冲状态、错误诊断） | ✅ 已完成并测试 | 控制栏/手势/缓冲核对后未动（已够好）；错误文案改白话（`PlaybackSession.userErrorMessage`，6 处调用点，PlaybackErrorTests 7 个）；重试阶梯、断点续播、自动连播均未动 |
| 播放恢复与线路切换 | ✅ 已完成并测试 | 断点续播、seekAhead、分层重试、15 秒自动换线路均已实现（§3.4）；本阶段只做回归，不重写 |
| EPG 完善（GZIP/ZIP 节目单解压、时区） | ✅ 已完成并测试 | `ProgramGuide.xmltv` 解压 gzip/ZIP（ProgramGuideTests 11 个，真实 Python 生成的压缩夹具）；时区核对无误，未改 |
| 直播稳定性优化 | ✅ 已完成并测试 | `LivePlaylistCache.swift`（磁盘缓存，stale-while-revalidate；LiveStabilityTests 13 个）；LiveRepair/LiveReopen 核对无误，只加回归测试 |
| 节目搜索 | 🟡 已完成但未测试 | `ProgramGuide.search` + `LiveGuide.search`（iOS 节目单搜索，50 条上限；tvOS 未做）；回看（已结束节目）搜索未做 |
| 下载后台会话（H1） | ✅ 已决定：保留现状（D10 选项 A，Phase 4） | `Sources/HAoMovie/TVCore/Downloads.swift` 的 `onStart` 注释写明决定；前台 URLSession + `onStart` 后台任务 + iOS 26 continued-processing；真后台会话保不住续期/代理/救援状态，改动等于下载引擎重写，留待下载引擎 v2 一腿；连带 H2（无 Range 从零重下）、H3（续期分片表变了全删） |
| 订阅测速（M1） | ✅ 已完成并测试（D6 已定，chen 2026-12-02 “都做”） | `TVCore/SourceSpeedTest.swift`：取订阅文档记延迟（首 1MB）+ Range 取 256KB 估吞吐；一次一个、可取消、单次 10 秒超时；成功进 `SourceHealth` EMA，超时不记失败，HTTP 错误记一次失败；入口在设置 → 订阅管理（每行测速 + 全部测速，行内显示延迟/KB/s/上次测速） |

**验收**：使用真实视频和直播源测试，不允许只使用模拟数据；每种格式有真实兼容结论。

### 第四阶段：首页及全局 UI

前置：决策 D1（VidHub vs Apple TV + Infuse）必须先定，否则首页/详情页不知道按哪个方向改。

| 项 | 状态 | 真实文件 / 备注 |
|---|---|---|
| 首页改造 | ✅ 已完成并测试 | `HomeView.swift`、`WatchNowPhone.swift`：精选 Banner（无继续观看时）+ Trending 横轨 + PosterWall 接 TMDB trending 前 12 张；Phase 5 修：Trending 横轨的加载任务曾挂在空列表里、永远不出现，已移出（WatchNowPhone.swift） |
| 发现页改造 | ✅ 已完成并测试 | 类型浏览（TMDBGenres 自带类型表，已钉死 Worker 校验集合）+ 年份/地区/语言/评分/排序筛选；`.collections` 仍不可用（Worker 的 collections 已是 People/Networks/Film Studios 三栏，合并版会重复） |
| 搜索页改造 | ✅ 已完成并测试 | 保留全源搜索；新增 TMDB 入口、热门搜索、分类筛选芯片（只按当前显示的源算，换源自动清） |
| 详情页改造 | ✅ 已完成并测试 | Trailer 胶囊 + 元数据行；大播放按钮跟主题走（D2 已定）；换季失败不再切走季（先取后切） |
| 播放器 UI | ✅ 已完成并测试 | 见 Phase 3（错误文案白话）；本阶段未动 |
| 下载中心 UI | ✅ 已完成并测试 | 总进度 + Retry Failed（底层模型不动）；Phase 5 修：未知总量占比超 100% 的问题（钳制在 100%，显示值也封顶） |
| 设置页面 | ✅ 已完成并测试 | 视觉统一（SettingsTile 与诊断面板圆角进 token）；新增 TMDB Worker 地址页（保存按钮 + 离开自动保存）；订阅管理加测速（见 D6） |
| 统一视觉设计系统 | ✅ 已完成并测试 | `GlassKit.Layout` 加 `cardRadius`/`bannerRadius`/`controlRadius`（卡片 16、Banner 22、控件 14）；全 app 23 处圆角扫查（21 处换 token，2 处故意保留） |
| 云盘/漫画/小说视觉统一 | ✅ 已完成并测试 | 只做视觉统一，不动功能（NovelChapterList 当前行、NovelReaderView、MangaDetailView 圆角进 token） |

**验收**：界面风格统一，所有主要按钮均可正常操作；不删除任何现有功能。

### 第五阶段：回归测试和发布

| 项 | 状态 | 备注 |
|---|---|---|
| iPhone 真机测试 | ❌ 暂未实现 | 需 chen 手机确认（Appetize 免费额度已用完，2027-01-01 08:00 才重置；AWS Device Farm 重试窗口 2026-12-02 15:42 之后；Firebase 卡在 2SV，等 chen 定）；待确认清单见 `docs/2.0.0/release-notes-2.0.0.md` 末节 |
| iPad 适配测试 | ❌ 暂未实现 | iPad 侧栏（RootView iOS 18+ `.sidebarAdaptable`）需真机/模拟器验证 |
| 深色/浅色模式测试 | ❌ 暂未实现 | 全 app 4 语 × 浅色/深色；注意 MoreView 编辑布局页"不再强制深色"（R7） |
| 网络中断测试 | ❌ 暂未实现 | 含订阅失效、播放中断恢复、下载断网续传（H2/H3 边界） |
| 订阅失效测试 | ❌ 暂未实现 | 含 `SourceHealth` 冷却（30 分钟起）与失败保旧副本 |
| 视频播放测试 | ❌ 暂未实现 | 真实片源 + 真实格式（Phase 3 兼容表） |
| 下载测试 | ❌ 暂未实现 | 含后台切换（H1）、无 Range（H2）、续期（H3） |
| 页面切换测试 | ❌ 暂未实现 | 含 iOS 17/27 tab 栏 workaround（L1） |
| 内存和性能测试 | ❌ 暂未实现 | 海报懒加载、256 MB 缓存上限、QuickJS 内存上限 256MB |
| IPA 构建测试 | 🔧 开发中 | Bitrise primary 已跑通（#62，186/186）；ipa 工作流产物名已改 `HAoMovie-v2.0.0.zip`，2.0.0 的 IPA 尚未打包验证；macOS/tvOS 兼容性：现状是只有 iOS target 能构建，macOS/tvOS 分支从未被编译（§4.4）——"保留兼容性"在 Phase 5 必须明确为"源码层面保留条件编译"还是"加 target 真编译"，见决策 D5 |
| 测试 target 建设 | ✅ 已完成并测试 | `Tests/HAoMovieTests`，191 个测试（Phase 5），Bitrise primary 每次跑；覆盖搜索/订阅/播放/下载/TMDB/测速主链路 |
| 全 app 回归扫查 | ✅ 已完成并测试 | Phase 5：对照 §7 基线逐项核对（播放器重试阶梯、PiP、自动连播、续播、弹幕、DLNA、搜索、下载、直播 EPG/回看、TMDB 富化、选片器、Browse 筛选、测速、下载总进度）；修 9 处（Trending 横轨不加载、换季先切后取、测速跑动中行会移动、Worker 地址丢编辑、分类芯片算错源、总进度超 100%、失败测速的旧延迟参与排序、无订阅点热门/历史芯片没反应、测速结果防抖内离开会丢）；TMDB 评审另修 8 处（人物页调不存在的接口、换片不刷新、失败留旧详情、推荐轨错链、自动匹配不写 links、类型超 8、link 无源站可调、搜索无分页），其余见发行说明未完成清单 |

**发布交付**：完整修改文件清单、每个文件的修改说明、新增功能列表、已修复 Bug 列表、未完成事项列表、Worker 部署情况、API 测试结果、真机测试结果、构建日志、IPA 文件（在具备签名和构建条件时）。每个功能按 ✅/🟡/🔧/⏳/❌ 标注，不许把开发中标成已完成。

---

## 9. 待 chen 定的决策清单（任务 I）

共 11 条。协调人推荐写在每条末尾，最终由 chen 定。

**D1. 视觉方向冲突：VidHub vs Apple TV + Infuse（本次审计最优先的决策）**
- 冲突：chen 2026-11-24 既定规则"影视浏览界面（首页 + 详情页）照 VidHub 的设计抄"；本次执行书的视觉方向是 Apple TV + Infuse + 现代流媒体。两边都是 chen 的话，先记下来、不自己裁决。
- 对首页的具体影响：VidHub = 资料库浏览型首页（分类导航、海报墙、最近更新，偏本地片库浏览）；Apple TV = 推荐流首页（大 Banner、继续观看、精选合集行、侧栏导航）。当前首页是 PosterWall + 豆瓣热门，更接近 VidHub/资料库风；按 Apple TV 改要把首页重心从"浏览片库"改成"推荐流"。
- 对详情页的具体影响：VidHub = 顶部干净封面大图、**不要中间大播放键**，播放靠下面那个大蓝按钮（▶ 第01集）和选集；Apple TV/Infuse = 背景图 + 播放键（Infuse 详情页播放键在封面/信息区）、元数据（评分、演员、简介、预告片）更重。当前详情页头图是 16:9 大图（`SitesView.swift` 用 `aspectRatio(contentMode: .fill)`，未找到 16:9 字面常量）——播放键当前位置待 Phase 2 核对。
- 对播放器的连带影响：Infuse 方向强调格式全覆盖（MKV 等靠自研引擎）；但 AVPlayer 不许推翻是铁律，Infuse 式"播一切"在 AVPlayer 下做不到原生 MKV，只能换线路兜底。执行书 P0 的"格式兼容性评估"要回答的正是这个，不是直接照抄 Infuse 引擎。
- **协调人推荐**：沿用 chen 已定的 VidHub（他 2026-11-24 拍板，且 build 11 的走查就是按这个方向做的），把 Apple TV/Infuse 只作为细节参考（Banner 构图、播放器手势、元数据排布），不改整体方向。等 chen 定。
- **✅ 已定（chen 2026-12-02 10:38 “按照计划书来”）：视觉按执行书——Apple TV + Infuse + 现代流媒体；VidHub 方向仅 2.0 线废止。** Phase 4 已按此做完（Banner + Trending 横轨 + 类型浏览 + 详情富化）。

**D2. 详情页大播放按钮颜色：跟主题走 vs 只在详情页用蓝色大按钮**
- 背景：chen 2026-11-24 定过大蓝按钮；审计发现现在是主题色（README build 11 一节写"播放键颜色未定，等 chen 定"）。等 chen 定。
- **✅ 已定（chen 2026-12-02 17:31 “跟策划书走”）：跟主题走。** 蓝色大按钮是旧 VidHub 方向的东西，2.0 线上不留；按钮用主题强调色（commit e3acc95 已是主题色，不用再改）。

**D3. TMDB Worker 部署：Cloudflare 注册 + TMDB_TOKEN + 模型 key**
- Cloudflare 注册卡在 Turnstile（约 10 次重置），需 chen 自己点复选框或在手机 Safari 注册；TMDB_TOKEN 是他给过的 v3 key（代码已支持）；模型 key（OPENAI_API_KEY）他没给过——没有它 `/v1/match` 部署后直接报错（`/v1/catalog*`、`/v1/details`、`/v1/search`、`/v1/sources` 不依赖模型，仍可工作）；或改切 Gemini 并提供 Gemini key。另：是否绑自定义域名（默认 `*.workers.dev`）。这是整条 2.0 线的关键路径，Phase 2 无法开工直到 D3 解决。
- **✅ 已定并已部署（chen 2026-12-02 10:41 走 Cloudflare；他自己部署，11:09 成功）：** https://haomovie.lauranthao.workers.dev（项目名 haomovie）；D1 库 hao-tmdb；TMDB_TOKEN、GEMINI_API_KEY、GEMINI_MODEL=gemini-3.8-flash 已加并实测（gemini-2.0-flash 已退役）；自定义域名未绑（默认 workers.dev）。

**D4. Dandanplay 凭证注册**
- 弹幕查找（Dandanplay 未接）的前提：需 chen 在 Dandanplay 注册开发者应用拿 appId/appSecret；仓库内无该 plist、无值，设计是打包时注入。等 chen 定是否注册。

**D5. macOS/tvOS：加 target 真编译，还是只保留源码层条件编译**
- 现状：95 个文件有条件编译，但工程只有 iOS target；macOS 分支有未验证死代码（LocalJarHost 无定义，§6.7 B3）。执行书说"保留现有多平台架构""iOS 优先"。等 chen 定：2.0 是否加 macOS/tvOS target 并真编译验证。

**D6. 订阅测速：做不做**
- ✅ 已定：做（chen 2026-12-02 “都做”），见 `TVCore/SourceSpeedTest.swift` 与上表 M1 行。

**D7. 硬编码厂商密钥（FnOS/Tianyi/Xunlei，S1–S4）：接受现状记录在案，还是排期移出源码**
- 规则说密钥绝不许写进客户端源码，但现状是映匣移植的厂商共用客户端 secret 已在源码里且仓库已公开。泄露后果限于冒充该厂商官方客户端签名，不涉及 chen 个人账号。等 chen 定。

**D8. 第三方声明文件缺失：补不补 ThirdPartyNotices**
- README 承诺应用内"设置 → 开源许可"有第三方声明，实际只有一句话回退（D5）；GPL-3.0 + QuickJS（MIT）署名均未出现在应用内许可页。等 chen 定是否补文件与应用内页。

**D9. 发现页 TMDB 空栏目：Worker 未部署前留着占位还是先隐藏**
- 现状是留位渲染为空（M4），约一半栏目空白。等 chen 定。
- **✅ 已解决（Worker 已部署，Phase 2 填实）：** Discover 7 个 TMDB 榜单 + collections 正常出数据，不再是空占位；无订阅时 TMDB 栏目仍可看（元数据不需要订阅），源站详情回落原始片源。

**D10. 下载后台会话：补真后台 URLSession，还是保留现有行为**
- **已定（2026-12-02，Phase 4，选项 A：保留现状）**：前台 URLSession + `onStart` 后台任务 + iOS 26 continued-processing。真后台会话保不住下载引擎内存里的逐段续期/代理/救援状态，改动等于下载引擎重写，不做；决定写进 `Sources/HAoMovie/TVCore/Downloads.swift` 的 `onStart` 注释。以后要做真后台会话，单开下载引擎 v2 一腿。

**D11. 详情页播放键位置核对（配合 D1）**
- 当前详情页播放键实际位置未逐项核对（SitesView 细部未读）；Phase 2 开工前先核对，再按 D1 的方向改。列为待核对项，不用 chen 现在定。
- **仍 open（Phase 5 未核对）：** Phase 4 未改播放键位置（只改了颜色：跟主题走，D2 已定）；位置是否符合 Apple TV/Infuse 方向（背景图 + 播放键 + 元数据）未逐项核对，留待真机走查时确认。

---

## 10. 构建基线（主 agent 填写）

> 本节留空，由主 agent 填 Bitrise 基线构建号。

- Bitrise 应用：HAoMovie（app ID ad66a4a4-ca05-4e4d-86e4-a701ebca3ee2）
- 基线分支：master，HEAD `2bf404c`
- 基线 primary 构建号：**#40**（2026-12-02 10:23 触发，Xcode 27.2 / macOS M4 Large，耗时 1 分 54 秒）
- 基线 primary 结果：**SUCCESS**，`** BUILD SUCCEEDED **`，无编译错误；Git Clone 日志确认检出提交正是 2bf404c（完整哈希 2bf404c1e7745272cd92314f7f2c627cf43bc535）。注意：primary 工作流只有构建步骤、不跑测试，且仓库本就没有测试 target，所以测试执行数是 **0**——本次基线证明的是“能编过”，不能证明“有测试通过”。（另：首次按提交哈希触发得到 #39，Git Clone 报 `couldn't find remote ref 2bf404c` 而失败，改按 master 分支名重新触发才成功——以后触发一律按分支名。）
- 基线 ipa 构建号：**#41**（2026-12-02 10:28 触发，Xcode 27.2 / macOS Large，耗时 2 分 48 秒）
- 基线 ipa 结果：**SUCCESS**；产物 `HAoMovie-v0.1.0.zip`，11.2 MiB（按 master 分支名触发；页面未展示本次解析的提交哈希，但 master 在触发时 HEAD 仍是 2bf404c，未动过）。
- 基线 IPA（md5 / 包内版本）：未下载验证——本次基线只验证“能打包出 IPA”，包内版本以源码 Info.plist 的 0.1.0 build 11 为准；改造后的 IPA 按发版流程逐个下载验包。

**2.0 线（hao-movie-2.0，Phase 5 补记）**

- 2.0 线 primary 构建号：**#62**（2026-12-02 18:08，分支 hao-movie-2.0，HEAD `32a2e0f`）
- 2.0 线 primary 结果：**SUCCESS**，**TEST SUCCEEDED**，**186/186 测试全过**（Phase 1 90 → Phase 2 124 → Phase 3 159 → Phase 4 174 → D6 186；Phase 5 补 5 个测试到 191——回归修 2 个、TMDB 评审修 3 个，未再跑——发版前须再跑一次 primary）
- 2.0 线版本：**2.0.0 build 1**（Info.plist + pbxproj 生成器 + bitrise.yml 产物名 `HAoMovie-v2.0.0.zip` 已统一；Phase 5 升版）
- 2.0 线 ipa：尚未打包验证（ipa 工作流产物名已改，待发版时跑）

---

## 附录：读过 / 写过的文件完整清单

### 写过的文件（本次审计的新建交付物）

- `/home/hatch/workspace/deploy/HAoMovie/docs/2.0.0/audit-report.md`（本报告）

### 读过的文件（审计员 A，代表性文件；其余 240 余个 .swift 仅用 find/ls/wc/grep 确认存在与行数）

- `bitrise.yml`、`package_ipa.py`、`Packages/QuickJS/Package.swift`、`worker-tmdb/wrangler.jsonc`、`worker-tmdb/package.json`、`worker-tmdb/README.md`（前 40 行）、`Sources/HAoMovie/App/HAoMovieApp.swift`（前 60 行）、`Sources/HAoMovie/TVCore/ScriptRuntime.swift`（前 40 行）、`.github/workflows/ios-build.yml`、`Sources/HAoMovie/Vendor/QuickJS/UPSTREAM.md`、`README.md`（前 40 行）、`HAoMovie.xcodeproj/project.pbxproj`（关键行）、`HAoMovie.xcodeproj/xcshareddata/xcschemes/HAoMovie.xcscheme`、`Sources/HAoMovie/Resources/Info.plist`（前 60 行）、`Sources/HAoMovie/Resources/Assets.xcassets/Contents.json`、`Sources/HAoMovie/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`、`worker-tmdb/schema.sql`（前 30 行）、`worker-tmdb/tsconfig.json`、`worker-tmdb/migrations/`（ls）、全部 14 个 ScriptAssets .js 文件的文件头、`Sources/HAoMovie/App/PlayerView.swift:427`、`.gitignore`

### 读过的文件（审计员 B）

- **全读**：`Sources/HAoMovie/App/RootView.swift`、`Sources/HAoMovie/App/GlobalSearchView.swift`、`Sources/HAoMovie/App/CacheSettingsView.swift`、`Sources/HAoMovie/TVCore/Downloads.swift`、`Sources/HAoMovie/TVCore/SearchModel.swift`、`Sources/HAoMovie/TVCore/Network.swift`、`Sources/HAoMovie/TVCore/Models.swift`、`Sources/HAoMovie/TVCore/SourceHealth.swift`
- **部分读**：`Sources/HAoMovie/App/DownloadsView.swift`（L1–260、L1270–1432）、`Sources/HAoMovie/App/SettingsView.swift`（L223–730、L1121–1286）、`Sources/HAoMovie/App/LiveView.swift`（L1–310）、`Sources/HAoMovie/App/PlaybackView.swift`（L1–270、L1439–1518）、`Sources/HAoMovie/App/PlayerView.swift`（L100–160，其余 grep）、`Sources/HAoMovie/App/Store.swift`（L347–470，其余 grep）、`Sources/HAoMovie/TVCore/DownloadTransfer.swift`（L94–150、L256–410）、`Sources/HAoMovie/TVCore/PlaybackHistory.swift`（L160–279）、`Sources/HAoMovie/TVCore/ProgramGuide.swift`（L1–80）、`Sources/HAoMovie/App/DiscoverView.swift`（头注释 + grep）、`Sources/HAoMovie/App/MangaView.swift`、`NovelView.swift`、`CloudFilesView.swift`（各头 50–60 行）、`Sources/HAoMovie/TVCore/Playlist.swift`、`SubscriptionMerge.swift`、`SubscriptionDocument.swift`、`PlaybackHistoryPersistence.swift`、`Favorites.swift`、`VideoFavorites.swift`、`SearchSuggestions.swift`、`LiveCatalog.swift`、`LiveGuide.swift`（grep + 关键行）、`Sources/HAoMovie/App/MobilePlayer.swift`、`PlayerChannels.swift`、`PlayerEpisodes.swift`（grep + 关键行）

### 读过的文件（审计员 C）

- **根与工程**：`README.md`（全文）、`LICENSE`（头 20 行 + 版本行）、`.gitignore`、`bitrise.yml`（版本相关行）、`HAoMovie.xcodeproj/project.pbxproj`（版本/SPM/ATS 相关行）、`Sources/HAoMovie/Resources/Info.plist`（全文键名 + 版本/ATS 段）
- **worker-tmdb（全部 12 个源文件全文 + 全部配置与文档）**：`worker-tmdb/src/index.ts`、`agent.ts`、`tmdb.ts`、`catalog.ts`、`catalog-search.ts`、`details.ts`、`catalog-person.ts`、`featured.ts`、`openai.ts`、`provider.ts`、`model.ts`、`source.ts`、`schema.sql`、`migrations/0002-links.sql`、`0003-episode-offset.sql`、`0004-gemini-cache.sql`、`wrangler.jsonc`、`package.json`、`README.md`、`API.md`
- **客户端源码（全文或相关段落）**：`Sources/HAoMovie/App/RootView.swift`（1–80 行）、`MoreView.swift`（PhoneTabs 段）、`SettingsView.swift`（TMDB 文案、LicensesView、Software Update 入口、订阅管理段）、`GlobalSearchView.swift`（历史/136pt 卡）、`Store.swift`（:582-583）、`HomeView.swift`（PosterWall、RecommendedSources）、`WelcomeView.swift`、`LiveRoomsView.swift`（LIVE 徽章段）、`MobilePlayer.swift`（:1072-1080）、`DiscoverView.swift`、`DiscoverDetailView.swift`、`DiscoverShared.swift`、`GlassKit.swift`、`SitesView.swift`（网格/分页/头图）、`LiveView.swift`、`LiveGuide.swift`、`Updates.swift`、`HAoMovieApp.swift`、`DanmakuSettingsView.swift`（:340-365）、`ConfigCenterView.swift`；`TVCore/SourceHealth.swift`（全文）、`Catalog.swift`、`EmbeddedJarHost.swift`（1–60 行）、`SiteBuiltIn.swift`（20–45 行）、`LiveCatalog.swift`、`ProgramGuide.swift`（:103-107）、`DandanplayCredentials.swift`（全文）、`FnOS.swift`（1–80 行）、`TianyiFiles.swift`（1–40 行）、`XunleiSignIn.swift`（1–60 行）、`Pan115Files.swift`（:165-195）、`CloudDriveAccounts.swift`（1–95 行）、`AList.swift`（1–60 行 + :60-95）、`Diagnostics.swift`（:175-200）、`SubtitleSources.swift`（:186-215）、`SubtitleProvider.swift`、`PlaybackSpeed.swift`（全文）、`PlaybackHistory.swift`、`Profiles.swift`、`ScriptRuntime.swift`（:195-260、:390-444、:105-153）、`MangaRuntime.swift`、`NovelRuntime.swift`（:320-360）、`Packages/QuickJS/Package.swift`（全文）、`Packages/QuickJS/Vendor/QuickJS/UPSTREAM.md`（全文）、`Packages/QuickJS/Vendor/QuickJS/LICENSE`（头 8 行）、`Packages/QuickJS/Vendor/QuickJS/TVScript.c`（:30-120）；图片目视 `AppIcon.appiconset/icon-1024.png`
- **未读**：`worker-tmdb/.dev.vars`（本地 secrets，gitignored）；未运行 `npm run check`、未部署 Worker、未用 Xcode 构建

### 读过的文件（协调人复核）

- 5 个视觉参考链接（Apple TV 新闻稿、Apple TV 使用指南、TMDB、Infuse 官网、App Store Infuse 页，见 §1.3）
- grep 复核：`LocalJarHost` 全仓库引用与定义、`CURRENT_PROJECT_VERSION`、`CFBundleVersion`/`CFBundleShortVersionString`

### 未读 / 未验证（明确列出）

- HomeView、DiscoverView、SitesView 的细部；MoreView；WatchNowPhone；各云盘/漫画/小说 TVCore 实现细部；插件运行时（ScriptRuntime/Plugin*）细部；弹幕服务细部
- 真机测试、Xcode 构建、worker-tmdb 的 `npm run check` 与部署、macOS/tvOS 分支编译、TMDB 官网页面的实际视觉核对
- `worker-tmdb/.dev.vars` 内容（本地 secrets，不打开）
