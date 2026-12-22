import Foundation

/// Pure status text mapping for RAW fallback paths (Gate6C). No UI/AppState state.
enum RawFallbackStatus {
    static func cpuLabel(calibrated: Bool, gpuBlocked: Bool, appleSupported: Bool) -> String {
        if gpuBlocked && !appleSupported { return "CPU 回退 · 非标准 RAW" }
        if !calibrated { return "CPU 回退 · 未校准" }
        return "RAW 色彩"
    }

    static func previewOnlyLabel(width: Int, height: Int, appleSupported: Bool) -> String {
        let reason = appleSupported ? "Apple RAW 不可用" : "高质量 RAW 不可用"
        return "\(width) × \(height) · 仅嵌入预览 · \(reason)"
    }
}
