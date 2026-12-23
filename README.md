<p align="center">
  <img src="docs/logo.png" width="132" alt="FramePick 帧择 logo">
</p>

<h1 align="center">帧择 FramePick</h1>

<p align="center">
  <strong>为摄影人做的本地 RAW 快速看图与选片工具</strong><br>
  更少等待，更快找到那张好片。只在本机工作，不写 RAW。
</p>

<p align="center">
  <a href="https://github.com/qigegugugu/FramePick/releases/latest"><img alt="最新版本" src="https://img.shields.io/github/v/release/qigegugugu/FramePick?label=release&style=flat-square"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple">
  <img alt="Apple Silicon arm64" src="https://img.shields.io/badge/Apple%20Silicon-arm64-6b7280?style=flat-square">
  <a href="LICENSE"><img alt="License MIT" src="https://img.shields.io/badge/license-MIT-22c55e?style=flat-square"></a>
</p>

<p align="center">
  <img src="docs/screenshot-fit.png" alt="FramePick 主界面：本地 RAW 看图" width="900">
</p>

## 为什么做 FramePick

拍完一组照片，真正费时间的往往不是修图，而是**等预览加载、来回切换、比较连拍、决定留下哪几张**。

FramePick 把这件事做轻：

- 本地打开 RAW 文件夹，快速翻看、缩放、检查对焦点；
- 用星级、保留/拒绝、颜色标签把喜欢的照片筛出来；
- 需要降噪时，把选中的 RAW 交给 DxO PureRAW，再回来继续选；
- 需要整理时，在应用内复制、移动、重命名、移入废纸篓，并支持撤销；
- 所有标记都写进同名 XMP sidecar，**不修改 RAW 像素，不上传云端**。

## 版本策略与当前版本

- **GitHub Releases 只保留大版本**：`v1.0.0`（首个公开版，原 v0.40.0 构建）与 `v1.0.1`（已发布，内部构建 65）。中间的 v0.41–v0.42 迭代版本已合并清理，不再单独发布。
- **当前发布准备：`v1.0.4`，内部 `CFBundleVersion` 68**（P2-2 结构/本地化/无障碍/10k；尚未 push/上传）。DMG `dist/FramePick-1.0.4-arm64.dmg`，SHA256 `e95311c07f8a7105e3814b3e4c8de3540a208d7cf816c23fd701520223285fb3`。
- **上一发布版本：`v1.0.3`，内部 `CFBundleVersion` 67**（LibRaw GPU 默认、品牌/机型标定、缩放切图/跟焦修复、硬切；2026-12-23）。DMG SHA256 `6f111291089ae0d41b76f099e3b2799436d2a1d70f2da2942ec1affbbfba7648`；其 tag 与 GitHub 资产保持不变。
- **v1.0.2，内部 `CFBundleVersion` 66**（P1 泛用性与 P2-1 性能/内存优化）DMG SHA256 `7f91da815e8029af016f03cb1a720361367825d480a2705e64a2085a70deb8`。
- **开发记录（2026-12-23）**：见 [开发历史-2026-12-23](docs/开发历史-2026-12-23.md)。
- **v1.0.1 是已发布完整版**，包含自 v1.0.0 以来的全部改进：DxO PureRAW 原文件/副本交接、默认关闭的可选可信连拍分组（500 张/相似度 0.75）、界面设置持久化与恢复默认、GitHub 更新检查、RAF 高质量优先直出与相邻预取、Bayer 稳定 zoom 直出 full 与空闲 full 预取、放大切图跟随对焦点且不延迟跳动、对比模式按原图比例缩放/鼠标与双指平移修复、EV/对比按钮命中区与边界反馈、自动聚焦新建文件夹、常用快捷键与应用内快捷键说明（⌘/）。
- 有明确用户价值的一组改动可以发 **1.0.x** 小版本；上传发布时默认在上次外部版本末位 +0.0.1（本次按用户指定为 v1.0.2，不递增外部版本），内部构建号随每次构建递增。
## 历史更新（v0.42.0，已并入 v1.0.1）



- **可信连拍分组（可开可关）**：「照片 → 连拍分组审阅…」基于 EXIF 拍摄时间 + 同相机 + 画面相似度检测；先审阅每组张数/最大间隔/相似度，**默认不预选**；人工点选保留张并二次确认后，仅把其余照片标为 XMP Reject（不改星级/颜色、不删除/不移动文件），支持撤销上次连拍打组；「配置 → 启用连拍分组」可开启/关闭（默认关闭，拍鸟连拍用户可开启）；缺拍摄时间不猜分组。手工合并/拆分与真实连拍样片阈值校准尚未做。
- **界面设置持久化**：侧栏、胶片条、直方图、EXIF、焦点、USM、峰值等开关自动保存，下次启动恢复；「配置 → 恢复默认界面与设置…」可二次确认重置（不删照片、XMP 或缓存文件）。
- **检查更新**：「配置 → 检查更新…」会查询 GitHub Releases，提示新版本并打开下载页；「启动时检查更新」可选（默认关）。当前**不自动下载/不静默替换 app**。
- **Canon RAW 打开文件夹慢的缓解**：缩略图并发降低并加入 LibRaw 预览字节 LRU 缓存，减少与首张主图解码争用全局 LibRaw 锁；尚未用 Canon CR3 实拍样本实测，不代表彻底解决。
- 详细说明与限制见 [开发情况说明 §18](docs/FramePick-开发情况说明.md)。

## 下载安装

| 平台 | 架构 | 下载 |
|---|---|---|
| macOS 14 及以上 | Apple Silicon (arm64) | [**下载最新版 DMG**](https://github.com/qigegugugu/FramePick/releases/latest) |

1. 从 Release 下载 `FramePick-<版本>-arm64.dmg`；
2. 打开 DMG，将 **FramePick.app** 拖进「应用程序」；
3. 启动后按 `⌘O` 选择照片文件夹。

> **签名状态**：当前公开发布包是自包含的 **ad-hoc 签名** 开发构建，尚未用 Developer ID 公证。其他 Mac 首次打开可能被 Gatekeeper 阻止：打开「系统设置 → 隐私与安全性」，选择「仍要打开」，或右键 app → 打开即可。若需要无提示安装，请自行用 Developer ID 签名并公证（构建脚本已提供支持）。

应用包内置 LibRaw、libomp、libjpeg-turbo、lcms2 与 ExifTool 资源，**不需要提前安装 Homebrew**。内置 ExifTool 使用 macOS 自带的 `/usr/bin/perl`（找不到时回退系统 `exiftool`）。

## 核心功能

### ⚡ 快速看图

- **Bayer RAW 走 Metal GPU 管线**，减少传统 CPU → CGImage 的等待；
- **非 Bayer RAW（RAF / 线性 DNG）预览先行**：先显示内嵌预览，后台升级为 Apple RAW 最终纹理；
- **快速切图**：过期渲染任务自动跳过，不阻塞当前照片；
- **100% 检查**：双击画面或 `Z` 在适应与 100% 之间切换，滚轮/捏合缩放，放大拖动画布平移；
- **显示辅助**：EV、对比度、USM、对焦点、焦点峰值（E/D）、RGB 直方图与高光/暗部剪切提示。

参考性能（本机 Apple Silicon，具体随文件/系统负载波动）：

| 路径 | 占位/首帧 | 最终纹理 | 备注 |
|---|---:|---:|---|
| Fujifilm RAF（非 Bayer） | 约 51–67 ms | 约 0.7–1.1 s | Apple RAW；再次切回缓存命中约 70–80 ms |
| 线性 DNG（大图） | 约 110–150 ms | 约 4.5–5.2 s | 已知 Apple 线性 DNG 较慢路径，不是卡死，等待期间可继续操作 |
| Sony / OM Bayer RAW | 约 0.2–0.3 s | GPU 直接呈现 | 取决于文件大小与存储速度 |

### 🎯 对焦点回显

- 支持 Sony、Canon、Nikon、Fujifilm、OM System、Panasonic 横拍实拍样片验证；
- 读取相机记录的对焦点位置/区域，在照片上叠加框；
- **Nikon AFPointsUsed 网格为近似映射**：界面明确显示「近似网格 · 未实拍校准」与 `焦点≈`，首次会弹出说明，可在「配置」菜单关闭；
- 内置 ExifTool 13.55 + 系统 `exiftool` 回退，不要求用户手动配置 Perl 库。

> 目前缺少 Nikon AFPointsUsed 自动区域/3D 追踪、Fuji 真实面部框、非 Sony 竖拍的实拍样本，这三类对焦点逻辑尚未实机校准，不会假装通过。

### ⭐ 选片工作流

- 星级：`0`–`5` 打星与筛选（`0` 清除）；
- 旗标：`P` 保留、`X` 拒绝、`U` 清除；
- 颜色：`R` 红、`Y` 黄、`G` 绿、`B` 蓝、`V` 紫（再按同色取消）；
- 星级 + 旗标 + 颜色组合筛选，只影响列表，不删除文件；
- 连拍对比：自动选最多 6 张，也可手动多选对比，同步缩放/平移；
- 轻量连拍分组：按修改时间相邻分组，可「保留当前，其余标为拒绝」，也可确认后移入废纸篓；
- `⌘A` 全选当前胶片条（遵循筛选），`⇧`/`⌘` 点击进行连续/切换多选。

### 🗂 文件管理

- 应用内文件夹选择器（`⌘O`）与侧边目录树；
- 文件管理面板可独立切换工作目录，不影响看图窗口当前文件夹；
- 拖拽到文件夹行支持**复制/移动确认**，传输显示进度、可取消，保留筛选状态；
- 最近一次移动 / 重命名 / 移入废纸篓支持 `⌘Z` 撤销，原路径被占用或废纸篓不可达时明确提示，不覆盖文件；
- **XMP 同步助手**：从 XMP 读回 / 把应用标记写入 XMP 两个方向，均先扫描再确认；字段冲突必须二次确认。

### ↔️ 对接 DxO PureRAW

在缩略图右键菜单或「照片」菜单选择 **发送到 DxO PureRAW**：

- **原文件**：直接把选中 RAW 路径交给本机 DxO PureRAW；
- **副本（原片不动）**：先把 RAW 复制到 `~/Pictures/FramePick Handoff/handoff-<时间>-<ID>/`，再把副本交给 PureRAW；原目录完全不动，也不复制 XMP；可用配置自定义副本根目录；
- 支持当前照片，或所有保留（Pick）的照片；
- 自动查找已安装的 PureRAW 6+（可用 `FRAMEPICK_PURERAW_APP` 指定），自动过滤 PureRAW 支持的 RAW 格式并跳过 XMP/不支持文件。

> FramePick 只负责把文件列表交给 PureRAW。DxO 没有公开的自动开始处理接口，请在 PureRAW 窗口中确认参数并开始处理。副本不会自动删除，请按需清理。

### 💾 XMP 与数据安全

- 评分：`xmp:Rating`；颜色：`xmp:Label`；旗标：`xmpDM:pick`；
- 只写**照片同目录同名 `.xmp` sidecar**，不改 RAW / JPEG / HEIC 原文件；
- 修改已有 XMP 时只更新 FramePick 管理的字段，**保留未知字段**（如 `crs:Exposure2012`、关键词等）；
- 移动/删除/移入废纸篓（到系统废纸篓）均需确认，不自动删除；
- XMP 写入使用串行合并队列（同一路径 250ms debounce），退出前 flush，失败会 toast 提示，照片文件不受影响。

### ⚙️ 配置与缓存

- 「配置」菜单支持导出 / 导入 JSON 配置；
- 默认内存缓存（`memoryOnly`），不在照片目录写任何文件；
- 可选全局缓存（`~/Library/Caches/local.yuze.culler/FramePick`）或显式项目缓存（照片目录 `.framepick-cache`）；
- 磁盘缩略图缓存按路径 / 修改时间 / 大小区分，移动硬盘后自动重新生成；
- XMP 元数据始终以照片同目录 sidecar 为准，不存进应用配置。

## 界面预览

| 对比模式 | 直方图与细节检查 |
|---|---|
| ![对比模式](docs/screenshot-compare.png) | ![RAW 看图](docs/screenshot-raw.png) |

<details>
<summary>更多截图（100% 细节、目录树、窄窗口布局）</summary>

![100% 细节](docs/screenshot-100.png)

![目录树](docs/screenshot-tree.png)

![窄窗口布局](docs/screenshot-snap.png)

</details>

## 快捷键速查

| 按键 | 作用 |
|---|---|
| `←` / `↑` / `→` / `↓` | 上一张 / 下一张 |
| `Z` 或双击画面 | 适应窗口 ↔ 100% |
| `+` / `−` | 放大 / 缩小 |
| `0`–`5` | 打 0–5 星（0 清除） |
| `P` / `X` / `U` | 保留 / 拒绝 / 清除旗标 |
| `R` / `Y` / `G` / `B` / `V` | 红 / 黄 / 绿 / 蓝 / 紫颜色标签 |
| `⌘A` | 全选当前胶片条（遵循筛选） |
| `⌘Z` | 撤销最近一次移动 / 重命名 / 移入废纸篓 |
| `⌘O` | 打开应用内文件夹选择器 |
| `Esc` | 退出对比 |
| `Space` / `Shift+Space` | 下一张 / 上一张 |
| `[` / `]` | EV −0.33 / +0.33（仅显示） |
| `,` / `.` | 对比度 −1 / +1（仅显示） |
| `M` / `I` / `H` / `F` | USM / EXIF / 直方图 / 对焦点开关 |
| `L` / `T` / `C` | 侧栏 / 胶片条 / 对比模式开关 |
| `⌘/` | 打开应用内完整快捷键说明 |

完整操作说明见 [用户使用说明](docs/FramePick-使用说明.md)。

## 从源码构建

**要求**：macOS 14+、Apple Silicon、Xcode Command Line Tools、Homebrew（LibRaw 等 native 库）。

```bash
brew install libraw libomp jpeg-turbo little-cms2

swift build -c release
swift test
./scripts/build_app.sh
```

`build_app.sh` 会自动把 LibRaw、libomp、libjpeg-turbo、lcms2 复制进 app 并改写为 `@rpath`，默认用 ad-hoc 签名；设置 `FRAMEPICK_CODESIGN_IDENTITY` 可用 Developer ID 签名。构建完成后得到 `build/FramePick.app`。

### 生成 DMG / 签名公证

```bash
# 本地自包含测试包（ad-hoc）：dist/FramePick-<版本>-arm64.dmg + .sha256
./scripts/package_release.sh

# 有 Developer ID 证书并已保存 notarytool 钥匙串 profile 时：
FRAMEPICK_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
FRAMEPICK_NOTARY_PROFILE="framepick-notary" ./scripts/package_release.sh
```

可用 `LIBRAW_PREFIX` / `LIBOMP_PREFIX` / `JPEGTURBO_PREFIX` / `LCMS2_PREFIX` 覆盖 Homebrew 路径。目前只验证 arm64；`build_universal.sh` 尚未验证，Intel / x86_64 不在当前支持范围。

### 测试样片

- `swift test` 自带临时目录，不依赖本机照片；
- `scripts/ci_regression.sh`、`ui_regression.sh`、`perf_nonbayer.sh` 使用的真实 RAW 样片因版权/隐私**不随仓库分发**，缺失时会跳过并记录；
- 如需运行完整回归，请按脚本中路径准备自己的 `/tmp` 测试样片，或使用自己的照片副本（不要提交私人照片）。

## 技术栈与结构

- **语言 / 框架**：Swift、SwiftUI、Metal、CoreImage、AppKit、ImageIO、CryptoKit
- **RAW 解码**：LibRaw（C wrapper `CLibRaw`）、Apple ImageIO/CoreImage RAW 管线
- **元数据**：内置 ExifTool 13.55（Perl）+ 系统回退
- **构建**：Swift Package Manager，macOS 14+，arm64
- **测试**：XCTest 23 项 + 可脚本化 selftest + UI 外观截图基线（4 项）

```text
Sources/FramePick/       SwiftUI 界面与应用状态
  MarksStore.swift       XMP 评分/旗标/颜色子 store
  TransferCoordinator.swift  复制/移动/撤销子 store
  XMPCoordinator.swift  XMP 同步助手与 sidecar 读写
  XMPWriteCoordinator.swift  串行合并写队列
  DecodeService.swift   RAW 解码调度与 Apple RAW
  AppleRawRenderer.swift CoreImage RAW 回退管线
  DxOPureRawHandoff.swift DxO PureRAW 文件交接
Sources/CLibRaw/         LibRaw C 封装
Resources/               App icon、Info.plist、内置 ExifTool
Tests/FramePickTests/    XCTest
scripts/                 构建、回归、DMG 打包、性能检查
docs/                    使用说明、开发说明、截图与历史记录
LICENSES/                第三方许可
```

## Gate 6A-3 Apple RAW 几何/性能/旧 profile 收尾

- X-T4 fit/full pixelSize 统一为 Apple `CIRAWFilter.nativeSize` 的 6240×4160（修复 fit 6240×4168 的 8px 反推偏差；inspect 6246×4170 与 Apple 输出边界事实不改），iPhone flip=6 仍 3024×4032；对焦 transform 自动断言通过。
- 所有非 Sony 单样本 mean-gain GPU profile 已停用（`gpuProfileTable` 清空），非 Sony Bayer 都走 Apple RAW 最终路径（旧 EOS R 新样本 -18.7，不再强制 GPU 已校准；Sony 基线保留）。
- Apple RAW 512px 色调：OM-1 +4.2、Z6 +1.5、G9 -4.8、5D4 -13.7、GR3 -12.1、DJI -13.2、EOS R -2.0。Gate6B 更正：之前 M200/R6 Mark III “renderTexture nil”是测试 env 目录指错；正确目录 27/27 全部成功，补测色调见 Gate6B。
- Apple RAW 性能：OM-1 zoom 370ms/full 633ms；S1M2 96MP (12000×8000) zoom 1617ms/full 9244ms；9 图对比/多窗口/全锁多窗口未测，记录后续建议不做本轮大改。
- CPU fallback 仍是安全默认（非 Sony `no_auto_bright=0, bright=1.0`），与 Apple RAW 未统一；仅定位为不支持 Apple RAW 时的安全回退。
- 详见 `docs/Gate6A-3-几何修复-Apple性能与旧profile决策.md`。

## Gate 6A-2 未校准现代 Bayer 路由

现代未校准 Bayer（如 OM-1、Canon M200/R6 Mark III、Nikon Z6、Panasonic G9/S1M2 等没有 GPU profile key 的型号）不再用偏暗的 neutral GPU 做最终图：`GPURawRenderer.supports=false`，沿用现有 preview-first → Apple RAW 高质量路径（Apple supports 已对这些样本 PASS；首屏预览仍快，最终/zoom 变慢，待 Gate6A-3 量化）。已校准 Sony/旧表型号继续 GPU；未新增单样本 gain，不宣称现代非 Sony 已校准。X-Trans 与 iPhone ProRAW 线性 DNG 走 Apple RAW；通用线性 DNG/portrait flip=5/非 JPEG 预览等仍 SKIP。详见 Gate6A-2 报告。

## P2-1c 多窗口/预取收口

- 非前台应用不做相邻 fit/zoom 预取（`startPrefetch` 的 active guard）；双窗口/三窗口总 RSS 实测从 920MB/1.21GB 降到约 **418MB/635MB**（单次 8s 采样），9 图 9/9 preview 完成 2.73s，RSS 约 573MB。内存峰归因首项为 IOSurface（vmmap 峰值 physical 710.8MB，IOSurface 602MB virtual）；精确分类/内存压力响应/96MP full 进度降级/LRU 引用计数测试仍未做，不能宣称全内存安全。96MP full 仍 ~9.24s、两窗口 full 公平性未测。详见 `docs/P2-1c-多窗口内存归因与active预取收口.md`。

## Gate 6C P1 泛用性收官

- 所有非 Sony Bayer 的旧单样本 GPU profile 已停用，现代/旧非 Sony Bayer 统一走 Apple RAW 最终路径（未逐型号校色；与相机 JPEG 亮度可能差约 -8~-17，5D4/GR3/DJI 已量化；首屏预览快、zoom/full 较慢）。Sony 原 GPU 基线保持。
- X-Trans（X-T4/X-E5/X-T30 III）和 iPhone 12 Pro flip=6 ProRAW 线性 DNG 已量化 Apple RAW 方向/尺寸/512px 色调；通用线性 DNG、flip=5、非 JPEG/缺失预览、非标准 pitch、Canon 双像素仍 SKIP。
- Apple RAW 失败+CPU失败时状态 `仅嵌入预览 · Apple RAW 不可用/高质量 RAW 不可用`；非 Sony CPU 回退状态 `CPU 回退 · 未校准`（仅纯映射单测，无 GUI 手工）；状态映射纯函数测试通过。
- 性能：**9 图对比走嵌入 JPEG 预览，不每格 Apple RAW/full**；P2-1 在 6s 截图确认 9 格全部显示（此前“20s 只完成 3 张”是误把 3 条主图/预取 AppleRender 当日志进度）。RSS 峰约 734MB。96MP S1M2 full 9.24s、两窗口 RSS ~838MB 仍是限制；P2 建议：代理图/预取上限/纹理预算/按需 decode/helper 或 vendored（未做）。
- 详见 `docs/Gate6C-P1泛用性收官-护栏-状态与性能.md`。

## v1.0.4（build 68）发布准备要点

- P2-2：SettingsStore 单源 + 200–300ms debounce；Marks/Settings 观察迁移；AppState 仍保留 facade。
- 最小本地化（zh-Hans/en 首批菜单/快捷键/关键弹窗/部分状态）与最小无障碍标签；未做全量翻译、VO 真机、键盘焦点/Increase Contrast/Reduce Motion 实机。
- 10k 合成 JPEG：首屏 1.06→0.93s，峰值 RSS 316,080→304,080KB；胶片条稳定 index ForEach；10k 滚动帧率/目录树/文件管理大列表未测。
- 已知限制：其他错误未统一、Transfer/XMP/Burst 仍 AppState 转发、folder tree 仍观察 AppState、96MP 慢、Apple RAW 偏暗未逐型号校色、ad-hoc 未公证。
- 详见 [Release Notes v1.0.4](docs/Release-Notes-v1.0.4.md)。

## v1.0.3（build 67）发布要点

- 默认回到 **LibRaw GPU**（Sony 原基线；其他品牌新增品牌默认 + 机型覆盖的亮度/gain 标定），Apple RAW 继续作为 Fuji X-Trans / iPhone DNG / GPU 不支持等机型的 fallback。
- 修复放大后切图回 fit、followFocus 被空白 loading 帧提前消费、缩放状态切图要等 Apple RAW 导致“读取中”等问题。
- 预览优先切图：先显示嵌入预览，停稳后硬切最终 RAW；**无 crossfade**（按用户偏好移除渐变）。
- Apple RAW fallback 路径去掉固定 saturation 1.08；direct Metal 渲染优化与上下颠倒修复。
- cache key 补 mtime/size/nativeSize/orientation/maxPixel/colorSpace；新增 focus anchor 几何与 cache key 单测。
- 详见 [Release Notes v1.0.3](docs/Release-Notes-v1.0.3.md)。

## v1.0.2（build 66）发布要点

- P1：旧非 Sony 单样本 mean-gain GPU profile 全部停用，非 Sony Bayer 统一 Apple RAW 最终（未逐型号校色；5D4/GR3/DJI 等可能比相机 JPEG 暗约 -8~-17）；Sony GPU 基线保持。X-Trans（X-T4/X-E5/X-T30 III）与 iPhone 12 Pro flip=6 ProRAW 线性 DNG 已量化 Apple RAW 方向/尺寸/512px 色调；通用线性 DNG/flip=5/非 JPEG/缺失预览/非标准 pitch/Canon 双像素仍 SKIP。
- P2-1：9 图对比走嵌入 JPEG 预览（非 Apple RAW 最终色，最终色以主图/100% 为准）；按格 `COMPARE_PANE_READY` 观测；Apple RAW full 单并发 gate（`AppleFullDecodeGate`）；取消 stale epoch 释放 gate；GPU 预算 cap 与 active-app idle full 预取 guard；P2-1f 只统计 titled 主窗口并 >50MP full 状态 `正在生成 full`。
- 已知限制：96MP S1M2 full ~9.24s；同进程双窗口 RSS/peak 未实测（独立进程预取 guard 后 ~418MB/双窗口、~635MB/三窗口，但同进程多窗口时保守禁用所有主窗口预取）；内存压力源未实现；command buffer 级 LRU 未验证（仅 ARC 保活测试/同步完成路径）；9 图/多窗口 UI 阻塞未精确测量；无真正干净 macOS 14 验证；无 Developer ID、ad-hoc 未公证；ExifTool 可选 LZMA/Brotli codec 已移除。
- 详见 [Release Notes v1.0.2](docs/Release-Notes-v1.0.2.md) 与 P2-1 系列报告。

## Gate 5C 发布状态、隐私与日志

- **当前发布为 ad-hoc 签名、未公证**（本机无 Developer ID identity；`codesign -dv` Signature=adhoc, TeamIdentifier=not set）。右侧「仍要打开」/右键打开说明继续有效；`spctl` 在本机 accepted 只因 `override=security disabled`，不等于公证。
- **Gate5E 最终记录**：[Gate5E-最终验收与发布步骤](docs/Gate5E-最终验收与发布步骤.md)；Gate5E 当时 v1.0.2 产物/哈希已被本轮含 P1/P2 的 v1.0.2 build 66 重建取代（新 SHA 见上）。真正干净 macOS 14 未做；`/opt/homebrew` 移动因权限失败，改用 sandbox deny-read `/opt/homebrew` 验证 DMG app（ExifTool 13.55 读 canon.cr3 成功、文件夹打开/正常退出 rc=0），属于替代证据；GUI 核心手工项未做。
- 发布说明：[Release Notes v1.0.2](docs/Release-Notes-v1.0.2.md)。未完成项和手工风险如实列出。
- **Gate5D 发布收尾版本为 v1.0.2 build 66**（本次未上传/push）：`dist/FramePick-1.0.2-arm64.dmg` SHA256 `063a655883bbd0cd31880c45fd6a65b1221f749015518376823783802e25192b`；已发布的 v1.0.1 build 65 本地旧资产未覆盖。DMG 含 Applications 链接，无 InternalTest 水印；InternalTest 打包拒绝；app 全部 Mach-O 为 arm64，`otool -L` 无 `/opt/homebrew`/`/usr/local` 硬路径（移除了 ExifTool 的两个可选 LZMA/Brotli XS codec 以自包含）。最终 DMG 内 ExifTool 13.55 已实测读取 Sony/Canon R/R6/Nikon/Fuji S5000/OM/Panasonic EXIF/镜头/对焦字段。GUI 手工项对比/对焦、只读 XMP 提示、冲突二次确认、退出未落盘、ENOSPC GUI 未做；无真正干净 macOS 14 机器验证。详见 [Gate5D 发布收尾记录](docs/Gate5D-发布收尾记录.md)。
- **隐私**：不上传照片/不收集路径、无自动遥测；更新检查不自动上传照片；诊断日志仅 InternalTest/Debug opt-in，Release 不读取/不输出 TRACE，Release 零 YUZE_* 字符串；InternalTest trace 把绝对路径 token 脱敏为 basename（空格/中文/Unicode 路径测试通过）。`failureDetails`/XMP stderr 敏感路径走 `PathRedactor`。
- **已知边界（如实）**：未做真实 Lightroom/Bridge/Capture One XMP 导出样本（SKIP）；ENOSPC 仅 XMP 写测试（hdiutil 4MB 映像）；GUI 退出未落盘/GUI 冲突提示/GUI ENOSPC 未实测；Fujifilm S5000 仅嵌入预览/CPU 回退，不是 X-Trans；CPU fallback 未校准；全锁性能 75.7 iter/s（约无锁 29%，单窗口约 7% 下降）；其他品牌/portrait/线性 DNG/非 JPEG 预览 SKIP。
- **无真正干净 macOS 14 机器验证**；仅有 stripped-env 启动/退出（PATH=/usr/bin:/bin）及依赖/架构检查。未签名/公证（无证书/账号）。详见 [Gate5C 发布与验收记录](docs/Gate5C-发布与验收记录.md)。

## Gate 4.6 跨品牌 RAW（本地公开样本诊断与样本级校准）

用 raw.pixls.us 的 CC0 样本补测 Canon EOS R/R6、Nikon D70s、Fujifilm S5000（非 X-Trans）、Olympus E-10、Panasonic DMC-LX7（均只放 `/tmp`，不入库）：C inspect/preview/unpack/decode 全部通过，但 neutral GPU 相比嵌入 JPEG 整体偏暗。现为**具体型号+单张样本的平均亮度 gain 校准**：Canon EOS R（2.02）、Canon EOS R6（2.31）、Nikon D70s（1.28）、Olympus E-10（1.15，预览仅 160×120，证据弱）、Panasonic DMC-LX7（1.67）。512px mean 差从 -7…-34 降到约 ±3/255 内，但仍有残余 RGB 通道差；**这不是完整色彩科学，不是逐 ISO/全型号校准**；D70s/LX7 是旧机型，不代表现代机型；Canon 仅 EOS R/R6 单样本。Sony 基线未变；其他未校准 Bayer 走 neutral GPU；Fujifilm S5000 是旧 SuperCCD 非标准 CFA，已 block GPU，实测 Apple RAW 不支持；实际走嵌入 JPEG 预览（1280×960），随后 CPU half fallback 状态标注为 `CPU 回退 · 非标准 RAW`（2012×1520）；**不是 X-Trans/Fujifilm RAF 已验证**。真正 X-Trans RAF、portrait flip、线性 DNG、非 JPEG/缺失预览、非标准 pitch 仍无样本 SKIP。CPU fallback 尚未按型号校准，可能和 GPU 跳色。详见 [Gate4.6 报告](docs/Gate4.6-跨品牌RAW诊断与校准.md) 与 [Gate4C 技术债/发布清单](docs/Gate4C-技术债收口与Gate5发布清单.md)。

## Gate 4.5 Canon CR3 专项（本地公开样本诊断）

已用公网 Photoprism 示例 Canon EOS R CR3（仅 `/tmp` 本地测试，不入库、不提交）验证：`cb_inspect_raw` gpu=1、flip=0、Bayer unpack/decode yes；Gate4A 原先禁用未校准 Canon GPU，改走 Apple RAW（zoom 417ms / full 835ms、首屏 6720×4482 与最终 4480 不一致）。修复后未校准 Bayer 走 **neutral GPU tone**（LibRaw black/white/preMul/rgbCam，不含 Sony 专用 gain/S 曲线/饱和度）：首屏 111ms、zoom 15ms、full 101ms、首屏/最终一致 6742×4498。详细诊断/测试见 [Gate4.5 Canon CR3 报告](docs/Gate4.5-Canon-CR3专项诊断与修复.md)。
**未做 Canon 曝光/色调数值校准**；neutral 是安全高质量 GPU 路径。Canon R6/其他 CR3/CRAW/双像素、非 Sony 其他品牌仍缺样本/未验证。

## Gate 4A 跨相机曝光策略

- **Sony 基线保留**（GPU gain `2.15` / `toneGain 0.99` / `contrastK 0.90` / `tonePivot 0.42` / `saturation 1.08`；CPU `no_auto_bright=1, bright=2.1, gamm 1/2.4, 12.92`）。
- **非 Sony 未校准 Bayer 不再套用 Sony 基线**：`CameraExposureProfile` 目前只有 `sonyBaseline`；未校准机型 `GPURawRenderer.supports=false`，走 Apple RAW 高质量路径（若 `CIRAWFilter` 支持）或嵌入预览/ImageIO 路径；CPU LibRaw fallback 使用安全默认（`no_auto_bright=0`, `bright=1.0`，LibRaw 默认 gamma）。stderr 记一条未校准路由提示，不弹窗。详见 [Gate4A 跨相机曝光与安全降级](docs/Gate4A-跨相机曝光与安全降级.md)。
- 目前只有 CC0 Sony ILCE-7S 样本做了自动回归；Canon/Nikon/Fuji X-Trans/OM/Panasonic 的公开样本缺失时显式 SKIP，**不宣称这些相机曝光已校准**。未改已验收 UI 视觉/几何。Gate4B 已新增 Apple RAW/ImageIO Swift 层 fallback 集成测试（ImageIO 合成 JPEG 通过；Apple RAW 用 CC0 Sony 样本 opt-in 通过）；公开多品牌样本下载超时，CR3/NEF/RAF/ORF/RW2 等仍未验证。详见 [Gate4B 报告](docs/Gate4B-公开样本与AppleRAW回退矩阵.md)。

## Gate 3B 支持状态（实测边界）

Gate 3B 的格式矩阵只使用公开/可分发 CC0 CC0 Sony ILCE-7S ARW 已验证 `cb_inspect_raw/cb_extract_preview/cb_unpack_raw/cb_decode_raw` 与 Bayer GPU=1；X-Trans、线性 DNG、非 JPEG/缺失预览、非标准 pitch、portrait flip=5/6、Canon CR3/Nikon NEF/Panasonic RW2 等缺少公开样本时**显式跳过，未验证**；不得将历史相机支持说明理解为这些格式已通过 Gate 3B。详见 [Gate3B 格式矩阵与支持矩阵](docs/Gate3B-格式矩阵与支持矩阵.md)。

## 已知限制（诚实说明）

- **签名/公证**：当前 GitHub Release DMG 为 ad-hoc 签名、未公证；首次启动需要 Gatekeeper 手动允许。需要 Developer ID 证书才能做到无提示安装。
- **平台范围**：macOS 14+、Apple Silicon arm64；不支持 Intel / 通用二进制（尚未验证）。
- **线性 DNG 较慢**：最终纹理约 4.5–5.2 秒，属于 Apple 线性 DNG 引擎限制；首帧占位约 110–150ms，期间可继续浏览。RAF full 在实测中有较大波动（约 0.9–5.3 秒）。
- **未实机校准的对焦点**：Nikon AFPointsUsed 为近似网格（UI 已标注且可关闭）、Fuji 面框、非 Sony 竖拍仍缺样本验证。
- **UI 点击自动化**：物理鼠标点击（拖拽、取消按钮、Undo、XMP 冲突确认、⌘O 导航）需要人工清单；已有动作级 selftest 与外观截图基线，但不宣称 XCUITest 覆盖。
- **P2 未做**：去 Perl / 纯 Swift MakerNote、真实 Universal、Developer ID 公证、CI 服务、FRAMEPICK_* 全量别名、10k 真实缩略图吞吐基准不在当前范围。
- **PureRAW 对接**：只负责传文件，不自动触发 PureRAW 加工；不同版本 app 的识别可能需要更新；副本目录不会自动清理。

## 文档

- [用户使用说明](docs/FramePick-使用说明.md)
- [软件开发情况说明 / 技术交接](docs/FramePick-开发情况说明.md)
- [分发与签名检查单](docs/分发工程化.md)
- [UI 人工点击回归清单](scripts/ui_click_manual_checklist.md)
- [开发历史与版本记录（至 v0.41）](docs/开发历史与版本记录-至v0.41.md)
- [第三方组件声明](THIRD_PARTY_NOTICES.md)
- [MIT License](LICENSE)

## English

**FramePick** is a local macOS RAW viewer and culling tool for photographers. It uses a Metal GPU path for Bayer RAW, shows preview-first placeholders for non-Bayer RAW, supports ratings/flags/colour labels via XMP sidecars, focus-point overlay, compare/burst grouping, in-app file management, undo, config export, and optional handoff to DxO PureRAW (original files or copies). It never edits RAW pixels and does not upload photos.

Download the latest Apple Silicon macOS 14+ DMG from [Releases](https://github.com/qigegugugu/FramePick/releases/latest). Build from source with `swift build -c release` after installing Homebrew `libraw`, `libomp`, `jpeg-turbo`, `little-cms2`. Released DMGs are ad-hoc signed and not notarized; see the Chinese sections above for details and known limitations.

## License

FramePick's own code is MIT licensed. Bundled third-party components (LibRaw, libomp, jpeg-turbo, lcms2, ExifTool) keep their own licenses — see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and `LICENSES/`.
