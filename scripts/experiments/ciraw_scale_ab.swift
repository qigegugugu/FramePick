import Foundation
import CoreImage
import CoreGraphics
import CryptoKit
setbuf(stdout, nil)
let maxPx: CGFloat = 2048
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
for path in CommandLine.arguments.dropFirst() {
  let url = URL(fileURLWithPath: path)
  print("== \(url.lastPathComponent) ==")
  for mode in ["baseline", "draft", "scale", "draft+scale"] {
    let t0 = CFAbsoluteTimeGetCurrent()
    guard let filter = CIRAWFilter(imageURL: url) else { print("\(mode): no filter"); continue }
    let native = filter.nativeSize
    let scale = min(1, maxPx / max(native.width, native.height))
    if mode.contains("draft") { filter.isDraftModeEnabled = true }
    if mode.contains("scale") { filter.scaleFactor = Float(scale) }
    guard let out = filter.outputImage else { print("\(mode): no output"); continue }
    let t1 = CFAbsoluteTimeGetCurrent()
    let ext = out.extent
    let scaled = (mode.contains("scale") ? out : out.transformed(by: CGAffineTransform(scaleX: scale, y: scale))).transformed(by: CGAffineTransform(translationX: -out.extent.minX * (mode.contains("scale") ? 1 : scale), y: -out.extent.minY * (mode.contains("scale") ? 1 : scale)))
    let w = Int(ext.width.rounded(.down)), h = Int(ext.height.rounded(.down))
    let rect = CGRect(x: 0, y: 0, width: w, height: h)
    let ctx = CIContext(options: [.cacheIntermediates: false])
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes { raw in ctx.render(scaled.cropped(to: rect), toBitmap: raw.baseAddress!, rowBytes: w * 4, bounds: rect, format: .RGBA8, colorSpace: sRGB) }
    let t2 = CFAbsoluteTimeGetCurrent()
    var sum = 0
    for i in stride(from: 0, to: bytes.count, by: 1009) { sum &+= Int(bytes[i]) }
    print(String(format: "%@ native=%.0fx%.0f out=%.0fx%.0f setup=%.0fms render=%.0fms total=%.0fms checksum=%d", mode, native.width, native.height, ext.width, ext.height, (t1-t0)*1000, (t2-t1)*1000, (t2-t0)*1000, sum))
  }
}
