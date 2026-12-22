import SwiftUI
import CoreGraphics
import Foundation

/// 256-bin RGB histogram. GPU RAW textures carry one computed on the GPU; CGImage
/// fallback paths sample a small downscaled bitmap on the CPU.
struct HistogramData: Equatable, Sendable {
    let r: [UInt32]
    let g: [UInt32]
    let b: [UInt32]

    private var sampleCount: Double {
        max(1, Double(r.reduce(0) { $0 + UInt64($1) }))
    }

    private func highClipped(_ bins: [UInt32]) -> Bool {
        guard bins.count >= 256 else { return false }
        let high = Double(bins[253] + bins[254] + bins[255])
        return high / sampleCount > 0.0015
    }

    private func lowClipped(_ bins: [UInt32]) -> Bool {
        guard bins.count >= 256 else { return false }
        let low = Double(bins[0] + bins[1] + bins[2])
        return low / sampleCount > 0.0015
    }

    /// Per-channel clipping indicators for the trust UI (threshold ≈0.15% of pixels in
    /// the top/bottom 3 bins). Empty means no notable channel clipping.
    var highClippedChannels: [String] {
        var out: [String] = []
        if highClipped(r) { out.append("R") }
        if highClipped(g) { out.append("G") }
        if highClipped(b) { out.append("B") }
        return out
    }

    var lowClippedChannels: [String] {
        var out: [String] = []
        if lowClipped(r) { out.append("R") }
        if lowClipped(g) { out.append("G") }
        if lowClipped(b) { out.append("B") }
        return out
    }
}

extension HistogramData {
    static func from(cgImage: CGImage, maxDim: Int = 192) -> HistogramData? {
        let aspect = Double(cgImage.width) / Double(max(1, cgImage.height))
        let w = aspect >= 1 ? maxDim : max(1, Int((Double(maxDim) * aspect).rounded()))
        let h = aspect >= 1 ? max(1, Int((Double(maxDim) / aspect).rounded())) : maxDim
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        var drawn = false
        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            drawn = true
        }
        guard drawn else { return nil }
        var r = [UInt32](repeating: 0, count: 256)
        var g = [UInt32](repeating: 0, count: 256)
        var b = [UInt32](repeating: 0, count: 256)
        pixels.withUnsafeBufferPointer { p in
            var i = 0
            while i + 3 < p.count {
                r[Int(p[i])] += 1; g[Int(p[i + 1])] += 1; b[Int(p[i + 2])] += 1
                i += 4
            }
        }
        return HistogramData(r: r, g: g, b: b)
    }
}

/// Compact RGB histogram card (FRV Raw Histogram style but small enough to sit inside
/// the image's top-right corner without dominating the photo).
struct HistogramCard: View {
    let data: HistogramData
    var source: String = "RAW"

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                let inset: CGFloat = 10
                let plot = CGRect(x: inset, y: inset, width: max(1, size.width - inset * 2),
                                  height: max(1, size.height - inset * 2))
                let buckets = 64
                func bucketize(_ bins: [UInt32]) -> [Double] {
                    var out = [Double](repeating: 0, count: buckets)
                    for i in 0..<256 { out[i * buckets / 256] += Double(bins[i]) }
                    return out
                }
                let rs = bucketize(data.r), gs = bucketize(data.g), bs = bucketize(data.b)
                // Normalise on the 2nd..99th-percentile body so an extreme pure-black or
                // pure-white spike doesn't flatten the rest of the curve.
                let all = (rs + gs + bs).sorted()
                let refIdx = min(all.count - 1, Int(Double(all.count - 1) * 0.985))
                let maxVal = max(1.0, all[refIdx])
                func draw(_ vals: [Double], _ color: Color) {
                    var line = Path()
                    var area = Path()
                    area.move(to: CGPoint(x: plot.minX, y: plot.maxY))
                    for (i, v) in vals.enumerated() {
                        let x = plot.minX + plot.width * CGFloat(i) / CGFloat(buckets - 1)
                        let n = min(1.0, sqrt(v / maxVal))
                        let y = plot.maxY - plot.height * CGFloat(n)
                        if i == 0 { line.move(to: CGPoint(x: x, y: y)) } else { line.addLine(to: CGPoint(x: x, y: y)) }
                        area.addLine(to: CGPoint(x: x, y: y))
                    }
                    area.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
                    area.closeSubpath()
                    ctx.fill(area, with: .color(color.opacity(0.20)))
                    ctx.stroke(line, with: .color(color.opacity(0.82)), lineWidth: 1)
                }
                draw(rs, Color(red: 1.0, green: 0.25, blue: 0.25))
                draw(gs, Color(red: 0.25, green: 0.95, blue: 0.35))
                draw(bs, Color(red: 0.25, green: 0.50, blue: 1.0))
            }
            Text("RGB")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.78))
                .padding(.leading, 2)
                .padding(.top, 0)
            Text(source)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(AppTheme.Colors.textSecondary)
                .padding(.trailing, 2)
                .padding(.top, 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            HStack(spacing: 4) {
                if !data.highClippedChannels.isEmpty {
                    Text("高光剪切 \(data.highClippedChannels.joined(separator: "/"))")
                        .foregroundStyle(Color(red: 1.0, green: 0.48, blue: 0.40))
                }
                if !data.lowClippedChannels.isEmpty {
                    Text("暗部剪切 \(data.lowClippedChannels.joined(separator: "/"))")
                        .foregroundStyle(Color(red: 0.48, green: 0.72, blue: 1.0))
                }
            }
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .padding(.leading, 2)
            .padding(.bottom, 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .lineLimit(1)
            .truncationMode(.middle)
            .help([data.highClippedChannels.isEmpty ? nil : "高光剪切 " + data.highClippedChannels.joined(separator: "/"),
                   data.lowClippedChannels.isEmpty ? nil : "暗部剪切 " + data.lowClippedChannels.joined(separator: "/")].compactMap { $0 }.joined(separator: " · "))
        }
        .overlayCard()
    }
}

/// Small informational popover explaining where the displayed histogram/clipping data
/// comes from and what colour management FramePick does (and deliberately does not) do.
struct ColorPolicyView: View {
    let isRaw: Bool
    let histogram: HistogramData?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("色彩与数据可信说明", systemImage: "eyedropper.halffull")
                .font(.system(size: 13, weight: .semibold))
            Text("直方图/溢出数据来源：\(isRaw ? "RAW 分析视图（相机 WB + RAW 解码后的显示像素）" : "相机 JPEG / 预览（非 RAW 分析）")")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.82))
            Text("显示色彩空间：sRGB 8-bit 预览。应用不管理/嵌入 ICC 配置文件，不做广色域显示器到 P3 的 HDR 映射，也不导出成片；这些数据只反映当前显示层，不等同于外部 RAW 编辑器的 16-bit 渲染结果。")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
            Text("逐通道剪切：高光= R/G/B 各自 253–255 分箱占比 >0.15%；暗部= 0–2 分箱占比 >0.15%。可分别看出哪个通道先过曝/欠曝。")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
            if let h = histogram {
                Text("当前：\(h.highClippedChannels.isEmpty ? "无明显高光剪切" : "高光剪切 \(h.highClippedChannels.joined(separator: "/"))") · \(h.lowClippedChannels.isEmpty ? "无明显暗部剪切" : "暗部剪切 \(h.lowClippedChannels.joined(separator: "/"))")")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(0.9))
            }
            Text("非 Bayer（Apple RAW）的 EV/对比/USM 是 Core Image 近似；Bayer GPU 路径才是自研 FRV 风格管线。")
                .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5))
        }
        .frame(width: 380, alignment: .leading)
        .overlayCard(padding: 12)
        .preferredColorScheme(.dark)
    }
}
