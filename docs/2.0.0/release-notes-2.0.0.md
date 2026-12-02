# HAo Movie 2.0.0 — 发行说明（草稿，未发布）

> 状态：代码已完成，本地 191 个测试（Bitrise primary #62 在 32a2e0f 跑过 186/186；Phase 5 的 5 个新测试尚未上 Bitrise，发版前须再跑一次 primary）。真机验证全部待 chen 手机确认，确认前不发版。

## 中文

### 新功能

- **影视资料中心**：详情页现在有演员、简介、海报、剧照、预告片和相关推荐，全部来自自建的资料服务；打开详情页自动匹配，匹配不准可以手动选一部、也可以重新链接。
- **发现页**：多了类型浏览（电影 19 类、电视剧 16 类），可按年份、地区、语言、评分、排序筛选。
- **搜索页**：热门搜索（点一下直接搜全源）；结果多了分类筛选。
- **首页**：没有继续观看时显示精选 Banner；新增本周热门横轨；欢迎页海报墙改接热门封面。
- **直播**：压缩的节目单（gzip / ZIP）能打开了；节目单可以搜（iOS）；频道列表离线也有上次的缓存，打开直接显示、后台再刷新。
- **播放器**：播失败时的提示改成白话——链接过期、没网、格式不支持分得清，技术细节仍记在诊断日志里。
- **下载中心**：队列顶部显示总进度（百分比 + 已下/总量）；失败的任务可以一键重试。
- **订阅测速**：设置 → 订阅管理，每行一个测速按钮，另有全部测速；行内显示延迟、速度和上次测速时间；列表按测出的速度排（只改显示顺序，不改搜索顺序）。测速是只读探测：超时不记失败，只有 HTTP 错误才记一次失败。
- **设计**：详情页大播放按钮跟主题走；全 app 圆角与间距统一进设计 token。

### 修掉的 bug

- 节目单续期：分片地址变了也会重下变了的那几段，不变的保留，不再整段重下。
- 取消测速不再把订阅记成"无法连接"。
- 详情页窄栏的元数据行不再显示来源标记 "folder"。
- 搜索结果的分类筛选：换关键词时自动清除。
- 详情富化失败时回落到源站详情，不白屏。
- 订阅测速里一次失败不再记成两次。
- 人物页不再永远打不开：之前调了一个不存在的接口，改走资料搜索的人物模式。
- 详情页换片（电影/电视剧同编号）会刷新，不再留着上一部的详情。
- 详情重载失败不再留着旧标题，失败就显示重试。
- 推荐里的片不再带走原片的纠错链接，点\"这不是这部片？\"不会把原视频链到错标题。
- 自动匹配到的片现在会记下来，资料页能看到它有哪些源站视频。
- 类型筛选最多选 8 个（服务只接受 8 个以内），第 9 个不再让整页变重试屏。
- 搜索结果可以翻页了，底部有\"加载更多\"。

### 未完成 / 待真机确认（只能等 chen 手机）

- 以上全部新界面在真机上的实际样子（Banner、横轨、海报墙、类型浏览、筛选页、热门搜索、测速行内结果、下载总进度），浅色与深色两套模式。
- 压缩节目单接真订阅；节目单搜索点一行是否正常播频道；频道列表缓存（秒开、离线显示上次列表）。
- MKV / AVI / WMV / WebM 与裸 DASH 在真机上到底能不能播（目前无播放路径，见 `docs/2.0.0/format-compatibility.md`）。
- 订阅测速的真实延迟/速度数字是否合理；tvOS 上的测速入口未做。
- 节目单搜索未做 tvOS；已结束的节目（回看）搜索未做。
- Dandanplay 凭证未注册：弹幕官方源显示不可用（需 chen 注册开发者应用）。
- macOS / tvOS target 未建：条件编译分支从未真编译过（`LocalJarHost` 未定义）。
- 29 个旧本地化键缺失（四份 strings 里都没有，界面回退显示英文原文，不影响使用，另开一腿补）。
- 应用内第三方声明清单未补（决策 D8，等 chen 定）。

---

## English

### What's new

- **Title enrichment**: detail pages now show cast, synopsis, posters, backdrops, trailers and recommendations from our own metadata service. Pages match automatically in the background; if the match is wrong, pick the right title or re-link it by hand.
- **Browse**: genre browsing (19 movie genres, 16 TV genres) with year, region, language, rating and sort filters.
- **Search**: trending searches (tap one to search all sources) and category filter chips on results.
- **Home**: a featured banner when there is nothing to continue, a Trending This Week rail, and the welcome-page poster wall now shows trending covers.
- **Live**: compressed programme guides (gzip / ZIP) open now; programmes are searchable (iOS); the channel list is cached on disk, so it opens instantly and stays visible offline while it refreshes in the background.
- **Player**: failure messages are plain language now — expired link, no connection, and unsupported format are told apart; technical detail stays in the diagnostics log.
- **Downloads**: the queue header shows overall progress (percent + downloaded / total); failed items can be retried in one tap.
- **Subscription speed test**: Settings → Manage Subscriptions, one test button per row plus Test All; each row shows latency, speed and last-tested time; the list shows fastest first (display order only, search order untouched). Probing is read-only: a timeout records no failure, only an HTTP error counts as one failure.
- **Design**: the detail page's big play button follows the theme; corner radii and spacing are unified through design tokens.

### Fixed

- Guide renewal: when segment addresses change, only the changed segments are re-downloaded; unchanged ones are kept instead of starting over.
- Cancelling a speed test no longer marks the subscription as unreachable.
- The detail page's narrow header no longer shows the source marker "folder" in its facts line.
- The search category filter clears itself when the keyword changes.
- Enrichment failures fall back to the source's own detail page instead of a blank screen.
- A single failed speed probe no longer counts as two failures.
- Person pages open again: they used to call an endpoint that does not exist; they now go through the catalog search's profile mode.
- Switching titles (movie/TV sharing one numeric id) refreshes the detail page instead of keeping the previous title.
- A failed detail reload no longer leaves the old title on screen; it shows the retry screen.
- Recommendations no longer carry the original video's correction link, so "Not This Title?" can't link the original video to the wrong title.
- Auto-matched titles are now recorded, so a title's page can list its source videos.
- Genre filters cap at 8 (the service accepts at most 8); picking a 9th no longer turns the whole page into a retry screen.
- Search results paginate now, with a Load More button at the bottom.

### Not done / needs a real device (only chen's phone can confirm)

- How all the new screens actually look on a real phone (banner, rails, poster wall, browse filters, trending searches, speed-test rows, download progress), in light and dark mode.
- Compressed guides against a real subscription; tapping a programme-search row plays its channel; channel-list cache (instant open, offline shows the last list).
- Whether MKV / AVI / WMV / WebM and bare DASH play on a real device (no playback path today — see `docs/2.0.0/format-compatibility.md`).
- Whether real speed-test latency/throughput numbers look sane; the tvOS speed-test entry is not built.
- Programme search is not built for tvOS; searching ended programmes (catch-up) is not built.
- Dandanplay credentials are not registered, so the official danmaku source shows as unavailable (needs chen to register a developer app).
- macOS / tvOS targets are not built: the conditional-compilation branches have never really compiled (`LocalJarHost` is undefined).
- 29 older localization keys are missing from all four strings files (the UI falls back to the English key text; a cleanup leg will add them).
- The in-app third-party notices list is not filled in yet (decision D8, awaiting chen).
