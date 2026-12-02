# 格式兼容评估（Phase 3 item 6）

日期：2026-12-02。结论先写在前面：**先不接任何备用引擎**。HLS / MP4 / TS
走 AVPlayer 原生；DASH、直播 FLV 已有代码路径（未在真机验证）；MKV / AVI / WMV /
WebM 在 app 内今天没有播放路径——播不了时走“换另一条线路”（`onUnplayableFile`），
而不是静默失败。真机实测结果全部待 chen 手机确认，本文件不写任何模拟结论。

## 1. 现状总表

| 格式 | AVPlayer 原生 | app 内今天的路径（证据） | 预期结果 | 实测 |
| --- | --- | --- | --- | --- |
| MP4 / M4V / MOV（H.264/H.265 + AAC） | 能 | 直接播；主路径 | 播 | 待确认 |
| HLS（.m3u8，TS / fMP4 分片） | 能 | 直接播；`LiveRepair` 修 playlist | 播 | 待确认 |
| TS / M2TS | 能 | 直接播；HLS 分片、连续流经 `MediaRelay` 转 HLS | 播 | 待确认 |
| DASH（源站 `dash` 结果） | 不能（无 DASH 客户端） | `TVCore/DashStreams.swift`：把源站给的 video/audio 分片表转成 HLS，经 `tvbox-dash://` 回环播 | 播（Bilibili 源） | 待确认 |
| DASH（裸 .mpd 地址） | 不能 | **无路径**：`DashStreams.stream` 只接源站解析好的 `dash` JSON，不接 manifest 地址；`mpd` 只出现在格式遥测表（`PlayAttempt.formats`）、MIME 映射（`MediaTypeHint`）里 | 播不了 | 待确认 |
| FLV（直播） | 不能 | `LiveCatalog.playable`：FLV 地址问平台中继（`play` + `flag: relay`）拿 HLS 地址；连续 FLV 流经 `MediaRelay` 当 HLS 播（`PlaybackRescue`） | 播（虎牙等中继） | 待确认 |
| FLV（文件） | 不能 | 无路径（`HLSProxy` 只认流的前缀，不拆文件） | 播不了 | 待确认 |
| MKV | 不能 | **无路径**：`PlaybackRescue` 明文“an MKV and the like is not playable in this build”；下载的 `Downloads.rewrap` 是空实现（“No repackager in this build, so a download plays as stored; nothing is rewrapped”），`rewrappedName = "media.mp4"` 只是个没人用的名字 | 播不了，走换线路 | 待确认 |
| AVI | 不能 | 无路径（只出现在扩展名表里：`ExternalSubtitles`、`EpisodeLabels`、`DownloadTransfer` 的扩展名嗅探） | 播不了，走换线路 | 待确认 |
| WMV | 不能 | 无路径（同 AVI，只在扩展名表里） | 播不了，走换线路 | 待确认 |
| WebM（VP8/VP9 + Opus） | 不能 | 无路径 | 播不了，走换线路 | 待确认 |
| RMVB | 不能 | 无路径（只在扩展名表里） | 播不了，走换线路 | 待确认 |

播不了时的用户侧行为（已实现，不用改）：`PlaybackSession` 认出不支持的格式
（CoreMedia `fmt?` 1718449215、AVFoundation -11828/-11829）后，`onUnplayableFile`
播同一集的另一条线路；没有另一条线路时错误屏显示 Phase 3 item 5 的白话文案
（“此设备无法播放该文件格式。试试其他线路。”），技术细节只进 Diagnostics。

## 2. 真实测试片单

片源：filesamples.com 的 ocean 样片（同一段素材、不同容器）+ Akamai 的 DASH
官方样片。2026-12-02 在本机用 curl 验过：下面每个地址都返回 HTTP 200
（Content-Type 见表），不是凭记忆写的。Google 的 BigBuckBunny 桶当日返回 403、
test-videos.co.uk 猜的路径全是 404、sample-videos.com 当日无响应——这三个来源
**没有列入**，不要用。

| # | 格式 | 地址 | 当日 HEAD |
| --- | --- | --- | --- |
| 1 | MP4（对照组） | https://filesamples.com/samples/video/mp4/sample_960x400_ocean_with_audio.mp4 | 200，video/mp4 |
| 2 | MOV（对照组） | https://filesamples.com/samples/video/mov/sample_960x400_ocean_with_audio.mov | 200，video/quicktime |
| 3 | MKV | https://filesamples.com/samples/video/mkv/sample_960x400_ocean_with_audio.mkv | 200，application/octet-stream |
| 4 | AVI | https://filesamples.com/samples/video/avi/sample_960x400_ocean_with_audio.avi | 200，video/x-msvideo |
| 5 | FLV（文件） | https://filesamples.com/samples/video/flv/sample_960x400_ocean_with_audio.flv | 200，video/x-flv |
| 6 | WMV | https://filesamples.com/samples/video/wmv/sample_960x400_ocean_with_audio.wmv | 200，video/x-ms-wmv |
| 7 | WebM | https://filesamples.com/samples/video/webm/sample_960x400_ocean_with_audio.webm | 200，video/webm |
| 8 | DASH（裸 .mpd） | https://dash.akamaized.net/akamai/bbb_30fps/bbb_30fps.mpd | 200，application/dash+xml（已取回文件头确认是真的 MPD：Big Buck Bunny，634 秒，static） |

### 手机上怎么测

把下面这段存成 `formats.m3u`，按“添加订阅 → 导入播放列表”的方式加进直播（或
用订阅里已有的 M3U 导入口；不要直接往浏览器地址栏贴，app 不接浏览器的地址）；
每行就是一个频道，点开即播。8 号（DASH .mpd）预期播不了——测的是“播不了时
是不是走到换线路/白话错误”，不是“能不能播”。

```
#EXTM3U
#EXTINF:-1,MP4 对照
https://filesamples.com/samples/video/mp4/sample_960x400_ocean_with_audio.mp4
#EXTINF:-1,MOV 对照
https://filesamples.com/samples/video/mov/sample_960x400_ocean_with_audio.mov
#EXTINF:-1,MKV
https://filesamples.com/samples/video/mkv/sample_960x400_ocean_with_audio.mkv
#EXTINF:-1,AVI
https://filesamples.com/samples/video/avi/sample_960x400_ocean_with_audio.avi
#EXTINF:-1,FLV 文件
https://filesamples.com/samples/video/flv/sample_960x400_ocean_with_audio.flv
#EXTINF:-1,WMV
https://filesamples.com/samples/video/wmv/sample_960x400_ocean_with_audio.wmv
#EXTINF:-1,WebM
https://filesamples.com/samples/video/webm/sample_960x400_ocean_with_audio.webm
#EXTINF:-1,DASH mpd
https://dash.akamaized.net/akamai/bbb_30fps/bbb_30fps.mpd
```

另外两条不在片单里的实测，用 app 里现成的源走，不用另找片：

- DASH（源站 `dash` 结果）：Bilibili 源播一个视频，看是否正常出画面——验
  `DashStreams` 的 HLS 转换链。
- FLV（直播）：虎牙房间（走 FLV 中继的）看是否正常播——验 `LiveCatalog.playable`
  的中继链。

### 待 chen 手机确认（结果栏空着，等真机填）

| # | 格式 | 真机结果 | 备注 |
| --- | --- | --- | --- |
| 1 | MP4 对照 | | |
| 2 | MOV 对照 | | |
| 3 | MKV | | 预期：播不了，走换线路/白话错误 |
| 4 | AVI | | 同上 |
| 5 | FLV 文件 | | 同上（直播 FLV 不走这条） |
| 6 | WMV | | 同上 |
| 7 | WebM | | 同上 |
| 8 | DASH 裸 .mpd | | 预期：播不了（无路径）；确认错误文案是否合理 |
| 9 | DASH（Bilibili 源） | | 预期：播 |
| 10 | FLV（虎牙直播） | | 预期：播 |

## 3. 备用引擎评估（只评估，不引入）

### LibVLC / MobileVLCKit

- **许可证：LGPL-2.1-or-later**（VideoLAN 官方仓库与发布说明，2026-12-02 查）。
  与 Movie 的 GPL-3.0 不冲突；要履行的义务：动态链接、附许可证文本、提供对应
  源码获取方式（app 内“开源许可与致谢”页已有这套机制，VLCKit 加进去即可）。
  注意 VideoLAN 官方构建里个别组件是 GPL 的——Vexla 的做法是改构建脚本关掉
  GPL 部分（zvbi 等），直接拿官方二进制要先核对所含组件清单。
- **集成**：Objective-C API（`VLCMediaPlayer` 等），Swift 侧要一层桥；
  CocoaPods（`MobileVLCKit ~> 3.3.0`，新版 3.7.x）或 SwiftPM 封装（Showbie 的
  封装被其他 app 在用）；另有 tvOS 版 TVVLCKit。源码构建要跑
  `compileAndBuildVLCKit.sh`（Python 3.7、耗时很长），一般直接用预编译包。
- **性能**：FFmpeg 解码，VideoToolbox 硬解（H.264/H.265）；软解兜底。
  画质/功耗与 AVPlayer 同档硬件时接近，软解格式（VP9、AV1、WMV3）费电。
- **代价**：除引擎本身，还要重做一遍播放器外围——进度/断点续播、画中画、
  Now Playing、倍速、弹幕时间轴、自动连播现在全假设 AVPlayer
  （`PlaybackSession`、`MobilePlayer`、`PlaybackHistory`）。只在
  AVPlayer 拒绝时才走 VLCKit 的“兜底播放器”仍要接同一套外围，工作量约一整腿，
  且 IPA 体积明显变大（完整 VLC + FFmpeg；增量以集成后实测为准，这里不编数字）。
- **能解的**：MKV / AVI / WMV / FLV / WebM / RMVB 全能播。

### libmpv / MPVKit

- **许可证**：mpv 本体 GPL-2.0-or-later；FFmpeg 可以按严格 LGPL 配置编
  （Neverlag 的做法：mpv 0.41.0 + FFmpeg 8.0.3 LGPL、无 GPL 件、无 mpv
  播放器本体）。MPVKit（edde746）是 SPM 包，提供 `MPVKit`（LGPL v3.0，无 SMB）
  与 `MPVKit-GPL`（GPL v3.0，含 SMB）两个产品。与 Movie 的 GPL-3.0 不冲突
  （GPL-2.0-or-later 可按 GPL-3.0 条款使用；LGPL 产品亦可）。
- **集成**：Swift 友好 API；渲染要自己接 Metal（`CAMetalLayer`，`vo=gpu-next`）
  或走软件纹理桥（已知有性能与 HDR 限制，已有 app 踩过坑后改回原生 GPU 路径）；
  iOS 13+，arm64 + 模拟器 x86_64；预编译 XCFramework 走 SwiftPM。
- **性能**：VideoToolbox 硬解，软解兜底；libplacebo 做 GPU 处理与色调映射，
  HDR 表现比 VLCKit 好。已有真机 app 在用（Kinrox、Neverlag、Plezy 同作者）。
- **代价**：与 VLCKit 相同的一套外围重做，另加渲染层；工作量比 VLCKit 大
  （约两腿：桥 + 渲染 + 兜底接线）。同样只建议做“兜底播放器”，不做主播放器。
- **能解的**：MKV / AVI / WMV / FLV / WebM 全能播。

### 不考虑的

- **IJKPlayer**：bilibili 的项目多年未维护（基于老 FFmpeg），不接。
- **ffmpeg-kit**：只给命令行式 API，没有现成播放器，等于自己从零写播放器，
  工作量比上面两个都大。

### 还有一条更便宜的路（不用备用引擎）

下载的 MKV：`Downloads.rewrap` 已经是个空实现占位（`rewrappedName =
"media.mp4"`）。如果 MKV 只在“下载后看”这个场景出现，**重封装
（remux，把 MKV 里的 H.264 + AAC 原样装进 MP4，不转码）**比接引擎便宜得多：
不转码所以快、不丢画质，播还走 AVPlayer，外围一个不用动。需要一个
Matroska 解复用器（ffmpeg 或手写 EBML 解析）+ MP4 封装器。这是 Phase 4
可以单独评估的一腿；流式 MKV（边下边播、源站直出）不在这条路的覆盖内。

### 推荐

1. **现在不接 VLCKit / mpv。** app 实际播的绝大多数是 HLS / MP4 / DASH /
   直播 FLV，都有路径；MKV/AVI/WMV/WebM 是少数，且播不了时已有换线路兜底。
2. **先做真机实测**（§2 的表），确认 MKV 在 chen 自己的源里到底多常见——
   如果他的片源很少出 MKV，接引擎就是白背体积和维护成本。
3. 如果实测证明 MKV 常见：**先做下载重封装**（`rewrap` 占位已经留好了），
   再视情况把 **MobileVLCKit 做成兜底播放器**（AVPlayer 先行，
   -11828/-11829/`unsupportedFormat` 时才切过去，默认关闭、可设置开启）。
   mpv 备选，理由是 HDR 更好，但集成成本更高、渲染层要自己养。
