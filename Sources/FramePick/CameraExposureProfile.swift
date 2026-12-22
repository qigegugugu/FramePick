import Foundation

/// Camera exposure routing (Gate 4A). Only explicitly calibrated camera families
/// may use the custom GPU gain / CPU LibRaw brightness baseline. Uncalibrated Bayer
/// cameras must take the safe fallback (Apple RAW high-quality path, or embedded
/// preview/ImageIO) and must not silently inherit Sony's 2.1/no-auto-bright values.
struct GPUToneProfile: Equatable {
    let gain: Float
    let toneGain: Float
    let contrastK: Float
    let tonePivot: Float
    let saturation: Float

    /// Gate 3 / Sony-calibrated GPU tone curve — values unchanged from v1.0.1.
    static let sony = GPUToneProfile(gain: 2.15, toneGain: 0.99, contrastK: 0.90,
                                     tonePivot: 0.42, saturation: 1.08)
    /// Neutral fallback for uncalibrated Bayer: use LibRaw black/white/preMul/rgbCam
    /// plus plain sRGB gamma; no Sony gain/S-curve/saturation. Not a calibrated look.
    static let neutral = GPUToneProfile(gain: 1.0, toneGain: 1.0, contrastK: 0.0,
                                        tonePivot: 0.5, saturation: 1.0)
}

struct CameraExposureProfile: Equatable {
    let name: String
    let bright: Float
    let noAutoBright: Bool
    let gamma0: Float?
    let gamma1: Float?
    let gpuTone: GPUToneProfile?

    /// Gate 3 / v1.0.1 calibrated baseline. Keep values byte-for-byte identical.
    static let sonyBaseline = CameraExposureProfile(
        name: "Sony baseline", bright: 2.1, noAutoBright: true,
        gamma0: 1.0 / 2.4, gamma1: 12.92, gpuTone: .sony
    )

    /// Safe fallback: LibRaw default auto-brightness, default gamma; NOT Sony values.
    static let safeFallback = CameraExposureProfile(
        name: "Safe fallback", bright: 1.0, noAutoBright: false, gamma0: nil, gamma1: nil, gpuTone: nil
    )

    /// Canon EOS R: neutral GPU tone only, NOT a Sony curve and NOT broadly calibrated.
    /// Keeps LibRaw black/white/preMul/rgbCam; exposure tuning still pending JPEG comparison.
    static let canonEOSRNeutral = CameraExposureProfile(
        name: "Canon EOS R neutral GPU (not exposure-calibrated)", bright: 1.0,
        noAutoBright: false, gamma0: nil, gamma1: nil, gpuTone: .neutral
    )
    static let gpuProfileTable: [String: CameraExposureProfile] = ["canon|eos r": canonEOSRNeutral]

    /// Extensible calibration table: add per-Make/Model entries here (and an explicit
    /// model match in calibrated(forMake:model:)) after evidence/regression samples exist.
    static let calibratedTable: [CameraExposureProfile] = [sonyBaseline]

    static func isSony(make: String, model: String) -> Bool {
        make.localizedCaseInsensitiveContains("sony") || model.localizedCaseInsensitiveContains("sony")
    }

    static func calibrated(forMake make: String, model: String) -> CameraExposureProfile? {
        isSony(make: make, model: model) ? sonyBaseline : nil
    }

    static func usesSafeFallback(make: String, model: String) -> Bool {
        calibrated(forMake: make, model: model) == nil
    }

    /// GPU tone selection: calibrated profile (Sony) keeps the old curve; all other
    /// Bayer cameras use the neutral profile instead of being banned from GPU.
    static func gpuProfile(forMake make: String, model: String) -> CameraExposureProfile? {
        if let calibrated = calibrated(forMake: make, model: model) { return calibrated }
        let key = "\(make.lowercased())|\(model.lowercased())"
        return gpuProfileTable[key]
    }

    static func gpuTone(forMake make: String, model: String) -> GPUToneProfile {
        gpuProfile(forMake: make, model: model)?.gpuTone ?? .neutral
    }

    private static let noticeLock = NSLock()
    private static var noticed: Set<String> = []
    static func noteUncalibratedOnce(make: String, model: String) {
        let key = "\(make)|\(model)"
        noticeLock.lock(); let isNew = noticed.insert(key).inserted; noticeLock.unlock()
        guard isNew else { return }
        FileHandle.standardError.write("FramePick: uncalibrated Bayer exposure profile (\(key)) -> Apple RAW / embedded-preview safe fallback\n".data(using: .utf8)!)
    }
}
