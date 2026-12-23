# Apple RAW 全部上下颠倒修复：direct-to-MTLTexture 的 Y 方向翻转

- 日期：2026-12-23；分支 `raw-faithful-transition`；未 push。
- 症状：截图 Sony-DSC-F828.SRF 状态 `3264 × 2448 · Apple RAW`，但照片上下颠倒；用户报告纵拍也无法正常显示。
- 根因：`AppleRawRenderer` 改用 `CIContext.render(translated, to: MTLTexture, ...)`（42c2a71）后，Metal texture 采样原点与 CIContext bitmap 行序相反。此前 `CIContext.render(toBitmap:[UInt8])` + `MTLTexture.replace` 是 top-down 行；direct texture 需要额外的 Core Image Y 翻转。不是 EXIF/方向元数据，也不是 CIImage orientation（F828 CIRAWFilter orientation=1, native 3264x2448, LibRaw flip=0）。

## 修复

在 `AppleRawRenderer.renderTexture` 渲染到 texture 前：

```swift
let flipped = translated
  .transformed(by: CGAffineTransform(scaleX: 1, y: -1))
  .transformed(by: CGAffineTransform(translationX: 0, y: CGFloat(outH)))
context.render(flipped, to: tex, ...)
```

- 只影响 Apple direct Metal texture 的行方向；不改变 pixelSize/方向元数据、裁剪/缩放几何、histogram 数据或 Apple RAW 色彩。
- 修复后 F828 1024px Apple 输出肉眼正向：`/tmp/srf-fixed.png`（1024×768，1024x768 PNG，已读图确认）；Sony F828 的元数据仍 3264×2448。
- 可选 Apple orientation 测试通过（X-T4 / iPhone flip=6，2.034s）。

## 验证

```text
swift test → 58 tests, 8 skipped, 0 failures
FRAMEPICK_GATE6A_APPLE_DIR=/tmp/gate6-revelraw swift test --filter testAppleRawOrientationForXTransAndIPhoneOptional → passed
check_libraw_locks → PASS
build_app → pass; Release hook scan → 0
```

- UI 截图回归/视觉 crossfade 验收仍未完成（见 Phase1-3 Final文档）；本修复是明确 bug fix，不改变 UI/布局/基线。
- 回滚：`git revert <this commit>`。
