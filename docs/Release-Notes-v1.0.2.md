# FramePick v1.0.2 (build 66)

- 类型：本地/待上传发布收尾（Gate 5D/5E）；**尚未上传、未 push**。
- 资产：`FramePick-1.0.2-arm64.dmg`；SHA256 `063a655883bbd0cd31880c45fd6a65b1221f749015518376823783802e25192b`。
- 签名：**ad-hoc，未公证**；无 Developer ID identity。其他 Mac 首次可能需要右键打开 / 在隐私与安全性中允许。`spctl` 本机 accepted 不能作为公证证据（override=security disabled）。
- 版本：`CFBundleShortVersionString=1.0.2`，`CFBundleVersion=66`；不覆盖已发布 v1.0.1 build 65。

## 本轮改动概要

- Gate 5A：Release 零 YUZE_* 测试 hook；白名单为空；InternalTest trace 路径脱敏。
- Gate 5B：XMP BOM/多命名空间/多值未知字段兼容；只读目录/ENOSPC 写失败不毁原 sidecar、无 .part；路径脱敏覆盖空格/中文/Unicode。
- Gate 5C/5D：DMG 自包含检查（arm64-only、无 Homebrew 硬路径）、InternalTest 打包拒绝、发布流程与手工 checklist 记录；移除 ExifTool 的可选 LZMA/Brotli XS codec 以去除 Homebrew 依赖。
- Gate 5E：最终资产 hash/scan 验证、sandbox deny-read（无 /opt/homebrew 读取）冷启动替代验证、发布合并/tag/上传步骤记录（未执行）。

## 验证与已知限制

- `swift test`（无 env）：48 tests, 5 skipped, 0 failures；`check_libraw_locks` PASS；Release hook scan=0；InternalTest 截图回归 14 PASS。
- DMG 内 ExifTool 13.55 已读取 Sony ILCE-7S、Canon EOS R/R6、Nikon D70s、Fujifilm S5000、Olympus E-10、Panasonic DMC-LX7 的 EXIF/镜头/对焦字段；XMP Rating 读写/未知字段保留经临时样本验证。
- 支持矩阵仅为具体型号、单张公开样本的**平均亮度 gain 校准**（Canon EOS R/R6、Nikon D70s、Olympus E-10（预览 160×120，证据弱）、Panasonic DMC-LX7），不是完整色彩科学/逐 ISO/全品牌。Sony 基线保持；Fujifilm S5000 是旧 SuperCCD 非标准 CFA，仅嵌入预览/CPU 回退，不是 X-Trans 验证；CPU fallback 未校准。
- 未验证：真正 X-Trans、portrait flip=5/6 RAW、线性 DNG、非 JPEG/缺失预览、非标准 pitch；真实 Lightroom/Bridge/Capture One XMP 导出样本未测；ENOSPC 仅 XMP 自动测试。
- GUI 手工项（只读 XMP 提示、冲突二次确认、退出未落盘提示、对比/对焦抽检）未在 Release app 手工全部验证；不能宣称全部手工通过。
- 无真正干净 macOS 14 新用户/无 Homebrew 机器验证；sandbox deny-read 是替代检查。
- ExifTool 可选 LZMA/Brotli codec 已移除（常规 RAW/EXIF/XMP Rating 正常；这些压缩 codec 路径未回归）。
- 全锁性能：Gate3-0 无锁 256.8 iter/s → 全锁约 75.7 iter/s（约 29%）；真实单窗口快速翻页约 25.4 vs 27.3 fps（约 7% 下降），全锁可接受，详见 Gate4-0 报告。

## 待上传前人工确认

- 需要明确确认后才可 `git push` / 创建 GitHub Release；不得覆盖 v1.0.1 已发布资产。tag 建议 `v1.0.2`。
- 发布前请手工确认上述未完成 GUI 项目和真正干净机验证，或明确接受其限制。
