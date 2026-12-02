# HAo Movie 2.0.0 — 发版交付清单（Phase 5 整理，未发版）

> 分支 `hao-movie-2.0`，对照基线 master（`2bf404c`）。版本 **2.0.0 build 1**。测试 **191 个**（Bitrise primary #62 在 32a2e0f 跑过 186/186；Phase 5 补 5 个测试到 191——回归修 2 个、TMDB 评审修 3 个，**发版前须再跑一次 primary**）。IPA 尚未打包（ipa 产物名已改 `HAoMovie-v2.0.0.zip`，待发版时跑）。

## 全部改动文件（58 个，对 master）

### 工程与构建

| 文件 | 一句话 |
|---|---|
| `HAoMovie.xcodeproj/project.pbxproj` | 再生（259 个 Swift 文件、13 个测试文件、595 objects）；版本 2.0.0 build 1 |
| `HAoMovie.xcodeproj/xcshareddata/xcschemes/HAoMovie.xcscheme` | TestAction 接 HAoMovieTests testable |
| `bitrise.yml` | primary 加跑测试步骤（iPhone 17 真机目标）；ipa 产物改 `HAoMovie-v2.0.0.zip` |
| `Sources/HAoMovie/Resources/Info.plist` | 2.0.0 build 1 |

### App 界面

| 文件 | 一句话 |
|---|---|
| `App/DiscoverView.swift` | 7 个 TMDB 榜单轨 + 类型浏览入口 + collections 栏 |
| `App/DiscoverDetailView.swift` | TMDB 富化、演员行、推荐、Trailer 胶囊、元数据行、换季、"Not This Title?" 重链；Phase 5 TMDB 评审：自动匹配源站确定后重发 match（写 links 行） |
| `App/TMDBDetailView.swift`（新） | TMDB 详情页（演员、剧照、分季、源站视频、推荐）+ 人物页；Phase 5 TMDB 评审：换片刷新（task key 加 type）、失败清旧详情、推荐轨去 linkContext |
| `App/TMDBSearchView.swift`（新） | TMDB 资料搜索（三段 + 热门词 + 源站徽标）；Phase 5 TMDB 评审：分页 + 加载更多 |
| `App/TMDBBrowseView.swift`（新） | 类型浏览 + 年份/地区/语言/评分/排序筛选 + 加载更多；Phase 5 TMDB 评审：类型上限 8 个 |
| `App/HomeView.swift` | 欢迎页海报墙改接 TMDB trending 前 12 张 |
| `App/WatchNowPhone.swift` | 精选 Banner（无继续观看时）+ Trending 横轨；Phase 5 修横轨加载任务挂错位置 |
| `App/GlobalSearchView.swift` | "Search TMDB" 入口行、热门搜索、分类筛选芯片 |
| `App/SitesView.swift` | 详情窄栏元数据行（"folder" 标记过滤）；播放按钮跟主题走 |
| `App/PlaybackView.swift` | 播放失败提示改白话（`userErrorMessage`，6 处调用点）；重试阶梯未动 |
| `App/DownloadsView.swift` | 队列总进度 + Retry Failed；Phase 5 修超 100% 显示 |
| `App/SettingsView.swift` | TMDB Worker 地址页、订阅测速入口（每行 + 全部测速）、圆角 token |
| `App/SettingsShared.swift` | FormLink 加可选 subtitle（测速结果行） |
| `App/LiveView.swift` | 节目单搜索区 + 频道列表磁盘缓存接入 |
| `App/LiveGuide.swift` | 节目单搜索 + ProgrammeSearchRow |
| `App/GlassKit.swift` | 设计 token：`cardRadius` 16、`bannerRadius` 22、`controlRadius` 14 |
| `App/Recommendations.swift`、`RestoredHelpers.swift`、`LiveRoomsView.swift`、`MangaDetailView.swift`、`NovelChapterList.swift`、`NovelReaderView.swift` | 圆角 12 → token（视觉统一，未动功能） |

### TVCore

| 文件 | 一句话 |
|---|---|
| `TVCore/TMDBClient.swift`（新） | Worker 客户端（details/catalog/search/match/link/sources/profile）；Phase 5 TMDB 评审：profile 改走 `/v1/catalog/search?mode=profile`、link 无源站先拦、错误体保留、match 网络错归一 |
| `TVCore/TMDBModels.swift`（新） | TMDB 数据模型 |
| `TVCore/TMDBGenres.swift`（新） | 电影 19 / 电视剧 16 类型表（已钉死 Worker 校验集合） |
| `TVCore/SourceSpeedTest.swift`（新） | D6：两段真实探测 + SpeedTestStore + 显示按速度排 + flush |
| `TVCore/ProgramGuide.swift` | gzip/ZIP 节目单解压 + 节目单搜索 |
| `TVCore/LivePlaylistCache.swift`（新） | 频道列表磁盘缓存（stale-while-revalidate） |
| `TVCore/DownloadTransfer.swift` | HLS 续期：分片表比对 + 只删变了的分片 |
| `TVCore/Downloads.swift` | D10 选项 A 决定写进注释（保留现有行为） |

### 本地化（4 份 strings，各 +21 行）

Phase 2（TMDB 详情/搜索/选片器）、Phase 3（EPG/播放错误 3 键）、Phase 4（Browse/下载/设置 13 键）、D6（测速 8 键）。另：29 个旧键缺失（四份都没有，界面回退显示英文原文，另开一腿补）。

### 测试（13 个文件，191 个测试）

| 文件 | 测试数 | 覆盖 |
|---|---|---|
| `DownloadQueueProgressTests.swift` | 6 | 下载总进度（含 Phase 5 的钳制用例） |
| `DownloadTransferTests.swift` | 22 | 续期、分片、Range |
| `LiveStabilityTests.swift` | 13 | 频道缓存、换台、重开 |
| `PlaybackErrorTests.swift` | 7 | 白话错误文案 |
| `PlaybackHistoryTests.swift` | 14 | 续播、历史去重 |
| `ProgramGuideTests.swift` | 11 | gzip/ZIP 夹具、时区、搜索 |
| `RetryLadderTests.swift` | 20 | 重试阶梯 |
| `SearchCacheTests.swift` | 13 | 搜索缓存 |
| `SourceHealthTests.swift` | 11 | 冷却、EMA |
| `SourceSpeedTestTests.swift` | 13 | 探测四种结果、取消、显示排序、flush |
| `SubscriptionTests.swift` | 14 | 订阅合并、导入 |
| `TMDBBrowseTests.swift` | 11 | 类型表、筛选、换类清类型、类型上限 8 |
| `TMDBClientTests.swift` | 36 | Worker 客户端、桩、httpBodyStream、profile 走 catalog search、link 先拦 |

### Worker（`worker-tmdb/`）

| 文件 | 一句话 |
|---|---|
| `src/index.ts` | W1 修：人物不存在/成人内容返 400（不再 502） |
| `src/provider.ts` | 默认模型改 `gemini-3.8-flash`（2.0-flash 已退役） |
| `wrangler.jsonc` | 填真实 D1 database_id（hao-tmdb）；GEMINI_MODEL 改 3.8-flash |
| `README.md` | 模型默认名同步 |

### 文档

| 文件 | 一句话 |
|---|---|
| `README.md` | 同步 2.0.0（版本、TMDB 已接、压缩节目单已支持、播放键颜色已定、2.0.0 范围、待验证清单） |
| `docs/2.0.0/audit-report.md` | §8 各阶段标已完成、§9 决定更新（D1/D2/D3/D9 已定，D4/D5/D7/D8/D11 仍 open）、§10 补 2.0 线基线 |
| `docs/2.0.0/download-background-and-speedtest-plan.md`（新） | D10 方案 A 与 D6 方案（Phase 3 写的计划） |
| `docs/2.0.0/format-compatibility.md`（新） | 格式兼容评估（Phase 3） |
| `docs/2.0.0/release-notes-2.0.0.md`（新） | 发行说明草稿（中 + 英，含未完成/待真机确认清单） |

## 新功能列表

见 `docs/2.0.0/release-notes-2.0.0.md` 中文"新功能"一节（资料中心、发现筛选、搜索热门词、首页 Banner/横轨、压缩节目单、节目单搜索、频道缓存、白话错误、下载总进度+重试、订阅测速、设计统一）。

## 修掉的 bug 列表

- HLS 续期分片地址变了只重下变了的段（Phase 1 谓词 + Phase 3 逐段续期）
- 压缩节目单打不开（gzip/ZIP）
- 播放失败提示是系统错误码（改白话）
- 取消测速把订阅记成"无法连接"（#61）
- 测速里一次 HTTP 失败记两次（D6 协调人漏报，主 agent 核对抓到——见 MEMORY）
- 换季先切后取导致旧季详情残留（Phase 5）
- Trending 横轨加载任务挂在空列表里、永远不出现（Phase 5）
- 测速跑动中订阅行会移动（Phase 5：跑动中冻结顺序）
- Worker 地址编辑点返回就丢（Phase 5：加保存按钮 + 离开自动保存）
- 分类筛选按全部源算、与当前选的源对不上（Phase 5）
- 下载总进度超 100%（Phase 5：钳制）
- 无订阅时点热门搜索/历史芯片没反应（Phase 5：去加订阅）
- 测速结果 2 秒防抖内离开设置会丢（Phase 5：flush）
- 失败测速的旧延迟仍参与速度排序（Phase 5：失败的不参与排序，显示保留数字）
- 人物页调不存在的 `/v1/profile`、永远 404（Phase 5 TMDB 评审：改走 `/v1/catalog/search?mode=profile`）
- 换片（movie↔tv 同 id）不刷新详情（Phase 5 TMDB 评审：task key 加 type）
- 详情重载失败留旧标题（Phase 5 TMDB 评审：load 先清 details）
- 推荐轨把原片的 linkContext 带给别的片，"Not This Title?" 会把原视频链到错标题（Phase 5 TMDB 评审：推荐轨不传 linkContext）
- 自动匹配从不写 links 行，TMDB 页的源站视频数一直是 0（Phase 5 TMDB 评审：源站确定后重发 match 带 source+item，D1 缓存命中）
- 选第 9 个类型整页变重试屏（Phase 5 TMDB 评审：上限 8 个，Worker 只接受 ≤8）
- `/v1/link` 无 source/item 也能调、到 Worker 才 400（Phase 5 TMDB 评审：客户端先拦 + 测试改走 pick()）
- TMDB 搜索只显示第一页（Phase 5 TMDB 评审：加分页 + 加载更多）

## 未完成列表

- tvOS：节目单搜索、测速入口均未做（各需单独一腿）
- 回看（已结束节目）搜索未做
- `.collections` 合并栏未做（会与现有三栏重复）
- Following/日历（需 Worker `/v1/calendar`，不存在）
- 29 个旧本地化键缺失（另开一腿补）
- D4（Dandanplay 凭证）、D5（macOS/tvOS target）、D7（vendor keys）、D8（ThirdPartyNotices）、D11（详情播放键位置核对）仍 open，等 chen 定
- README 公开文本仍保留既有的上游署名节（Phase 1 时保留，GPL 署名）；若按"公开文本不提参考项目"全清，需 chen 定（见 Phase 5 交回）

## Worker 部署状态

- 地址：https://haomovie.lauranthao.workers.dev（项目名 haomovie，chen 2026-12-02 自己部署）
- D1 库 hao-tmdb：4 表（matches、usage、links、gemini_cache），schema-clean.sql 一次建好
- Secrets：TMDB_TOKEN、GEMINI_API_KEY、GEMINI_MODEL=gemini-3.8-flash（值从不记录）
- 烟测：8 接口 7 通（2026-12-02 11:33）；/v1/link 在 Phase 2 的 app 内手动选片打通；match 走 Gemini 3.8-flash
- 限流：MATCH 20/min、DETAILS 60/min、CATALOG_SEARCH 120/min；DAILY_RUNS=2000

## API 测试结果

- Worker 烟测（curl，2026-12-02 11:21–11:33）：/v1/details ✓、/v1/catalog?feed=trending ✓、/v1/catalog/collections ✓、/v1/catalog/search（参数 `q`）✓、/v1/search ✓、/v1/sources（`[]`，正确、无链接）✓、POST /v1/match ✓（158 秒，NDJSON → 结果）；根 `/` 404（预期）
- 客户端测试：TMDBClientTests 36 个（URLProtocol 桩，含 httpBodyStream 取 body）、TMDBBrowseTests 11 个
- D1 缓存 TTL：match 120 天、ambiguous 30 天、notFound 7 天

## 真机测试结果

**未测。全部待 chen 手机确认**，清单见 `docs/2.0.0/release-notes-2.0.0.md` 末节（新界面样子、压缩节目单真订阅、MKV 等格式、测速真数字、浅色/深色、节目单搜索点按、频道缓存、下载总进度）。

## 构建日志

- 基线 master：primary #40 SUCCESS、ipa #41 SUCCESS（`HAoMovie-v0.1.0.zip`，11.2 MiB）
- 2.0 线：primary #44（90/90）→ #50（124/124）→ #53（159/159）→ #56（174/174）→ #62（186/186，2026-12-02 18:08，HEAD 32a2e0f）；失败弧 #51/#52/#54/#55/#57/#58/#59/#60/#61 均已修
- Phase 5 补 5 个测试到 191（回归修 2 个、TMDB 评审修 3 个），**发版前须再跑一次 primary**；ipa（`HAoMovie-v2.0.0.zip`）尚未打包验证
