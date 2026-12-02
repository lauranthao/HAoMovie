# H1 下载后台会话（D10）与 M1 订阅测速（D6）：实现方案与推荐

日期：2026-12-02。**只给方案和推荐，不改代码。** `Downloads.swift`
的架构在决定下来之前不动。

## D10：下载后台会话——补真后台 URLSession，还是保留现有行为

### 现状（已核对代码）

- `DownloadLibrary`（`TVCore/Downloads.swift:151-164`）用的是
  `URLSessionConfiguration.default`——前台会话，不是后台会话。
- 切后台时的处理是应用层自己做的：`onStart` 回调（“The iOS app uses it to
  keep downloads going in the background”，即开始后台任务）、`suspend()`
 （切后台时停掉正在跑的下载，状态回 `queued`）、`wake()`（回来继续排队跑）。
- 审计的说法：iOS 26+ 有 continued-processing 补救，iOS 26 以下切后台即停。
- Phase 3 的 H3（本轮已做：逐段续期）降低了“中途停”的代价：回来后只重下
  变了的分片，不变的部分保留。

### 方案 A：保留现有行为（推荐）

不改 `Downloads.swift` 的会话架构。做两件小事：

1. 把决定写进代码注释（`DownloadLibrary` 头部）：前台会话 + `suspend` /
   `wake` + iOS 26 continued-processing 是有意保留的行为，不是漏做的，
   免得后人又来“补”一遍。
2. 审计 §8 的 H1 状态改为“保留现有行为（D10 已定）”，不再挂在待办里。

代价：iOS 26 以下的设备，大文件/慢速源切后台就停，只能回来续下（H3 让续下
便宜了，但还是要回来）。

### 方案 B：真后台 URLSession（架构改动）

改动面：

1. `URLSessionConfiguration.background(withIdentifier:)` 建会话；App 入口接
   `handleEventsForBackgroundURLSession`，存好系统给的 completion handler，
   传输结束时调它。
2. 后台会话只支持 upload/download task，不支持 data task，也不支持
   `URLSession.bytes(for:)` 那种流式读。`Transfer` 现在的整套逻辑——按
   Range 一段段取 HLS 分片、逐段组装 `parts/`、写 `index.m3u8`、中途续期
   （renew）、走代理、rescue——都要改成“每段一个 download task + 任务完成
   回调里组装”的第二套实现；app 被杀掉后系统还会自己拉起 app 来收尾，
   组装逻辑必须能在冷启动里跑。
3. `TransferPlan` 必须能持久化到磁盘（现在只在内存里），否则 relaunch 后
   不知道哪些段下完了。
4. 续期（renew）不能在后台跑：链接过期时，后台任务直接失败，只能等 `wake()`
   后再续期重下。代理（HLSProxy）和 rescue 路径同样不能在后台会话里跑。

风险：动的是下载引擎——全 app 最容易出回归的地方。H2（无 Range 从零重下）
和 H3（逐段续期）都要在新路径里重做一遍。工作量约一整腿以上，且测不了真
后台（模拟器后台行为与真机不同，要 chen 手机反复测）。

### 推荐：方案 A

1. **主要用户在 iOS 26 上**（chen 的 iPhone Air 是 iOS 26），continued-processing
   已经盖住了他自己的场景；方案 B 的受益者主要是 iOS 26 以下的设备。
2. 方案 B 保不住现有行为：renew、代理、rescue 在后台会话里都跑不了，等于
   用“后台能跑”换“后台跑到一半更容易失败”。
3. H3 已把“停了再续”的成本降下来了，方案 A 的短板比审计时小了。
4. 如果以后真要做，单独立一腿做“下载引擎 v2”，不要塞进 2.0 Phase 3 里，
   更不要和 H2 混在一起改。

## D6：订阅测速——做不做

### 现状（已核对代码）

- 只有 `SourceHealth`（`TVCore/SourceHealth.swift`）被动统计：每次真实请求
  记一次耗时（EMA，上限 2×`slowAnswer`），失败记数、触发冷却。没有主动
  测速，没有入口，没有“哪个源快”的排名。
- 影响（审计原话）：用户无法主动判断哪个订阅/源快；搜索排序只能靠历史表现。

### 方案：做，放在 Phase 4

设计：

1. 新建 `TVCore/SourceSpeedTest.swift`：对一个订阅源做一次小探测——
   取订阅文档（或一次搜索）记延迟；再用 Range 取一小段媒体（上限 256KB）
   估算吞吐。一次只测一个源，可取消，单次超时 10 秒。
2. 结果复用 `SourceHealth.record`：成功记延迟（进 EMA）；失败只记延迟
   为空，不记失败数、不触发冷却——探测超时不等于源坏了，不能因此把一个
   好源打入冷宫。HTTP 错误（4xx/5xx）才记一次失败。
3. 入口：设置 → 订阅管理，每行订阅一个“测速”按钮，另加一个“全部测速”；
   结果行内显示：延迟 ms、KB/s、上次测速时间；按速度排（最快的置顶只影响
   显示顺序，不改搜索逻辑——搜索排序用速度是另一项决定，不在这里定）。
4. 测试：URLProtocol 桩（延迟、吞吐、超时、HTTP 错误四种），不碰真源。

工作量约一腿。风险低：只读操作，不动下载与播放。

### 推荐：做

- 小、独立、复用现有 `SourceHealth`，不碰下载/播放引擎。
- 直接回答审计说的影响（“哪个源快”），执行书 P1 也要求补。
- 排期：Phase 4，不进 Phase 3（Phase 3 的七项已经满了）。

## 等 chen 定的两件事

1. **D10：选 A（保留现有行为）还是 B（真后台会话）？** 推荐 A。
2. **D6：订阅测速做不做？** 推荐做，Phase 4。
