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

    /// Gate 4.6 sample-calibrated GPU tones. Only these make/model keys are calibrated;
    /// all other non-Sony Bayer models stay on `.neutral` GPU. Calibration used the
    /// local raw.pixls.us/CC0 samples compared with their embedded JPEG (512px mean).
    static let canonEOSR = CameraExposureProfile(
        name: "Canon EOS R GPU gain (Gate4.6)", bright: 1.0, noAutoBright: false,
        gamma0: nil, gamma1: nil,
        gpuTone: GPUToneProfile(gain: 2.02, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0)
    )
    static let canonEOSR6 = CameraExposureProfile(
        name: "Canon EOS R6 GPU gain (Gate4.6)", bright: 1.0, noAutoBright: false,
        gamma0: nil, gamma1: nil,
        gpuTone: GPUToneProfile(gain: 2.31, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0)
    )
    static let nikonD70s = CameraExposureProfile(
        name: "Nikon D70s GPU gain (Gate4.6)", bright: 1.0, noAutoBright: false,
        gamma0: nil, gamma1: nil,
        gpuTone: GPUToneProfile(gain: 1.28, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0)
    )
    static let olympusE10 = CameraExposureProfile(
        name: "Olympus E-10 GPU gain (Gate4.6)", bright: 1.0, noAutoBright: false,
        gamma0: nil, gamma1: nil,
        gpuTone: GPUToneProfile(gain: 1.15, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0)
    )
    static let panasonicLX7 = CameraExposureProfile(
        name: "Panasonic DMC-LX7 GPU gain (Gate4.6)", bright: 1.0, noAutoBright: false,
        gamma0: nil, gamma1: nil,
        gpuTone: GPUToneProfile(gain: 1.67, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0)
    )
    // MARK: Brand-default + model-override GPU tone calibration (2026-12-23)
    // Derived from neutral GPU vs embedded JPEG 512px mean measurements on local
    // samples (see /tmp/brand-neutral-diag2.txt). Adobe Standard is also model-based;
    // brand defaults are the coarse fallback, model entries override where a real
    // sample existed. Only brands represented here are allowed onto the GPU path.
    static let gpuBrandTones: [String: GPUToneProfile] = [
        "canon": GPUToneProfile(gain: 1.41, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "nikon": GPUToneProfile(gain: 1.41, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "panasonic": GPUToneProfile(gain: 1.24, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "om digital": GPUToneProfile(gain: 1.42, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "dji": GPUToneProfile(gain: 1.20, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "ricoh": GPUToneProfile(gain: 1.21, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
    ]

    static let gpuModelTones: [String: GPUToneProfile] = [
        "canon|eos 5d mark iv": GPUToneProfile(gain: 1.72, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "canon|eos d60": GPUToneProfile(gain: 1.10, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "canon|eos r": GPUToneProfile(gain: 1.56, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "canon|eos m200": GPUToneProfile(gain: 1.66, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "canon|eos r6 mark iii": GPUToneProfile(gain: 1.20, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "nikon|coolpix p1000": GPUToneProfile(gain: 1.05, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "nikon|z 6": GPUToneProfile(gain: 1.48, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "nikon|z fc": GPUToneProfile(gain: 1.41, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "panasonic|dc-g9": GPUToneProfile(gain: 1.62, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "panasonic|dc-gh7": GPUToneProfile(gain: 1.28, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "panasonic|dc-s1m2": GPUToneProfile(gain: 1.20, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "om digital|om-1": GPUToneProfile(gain: 1.42, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "dji|fc4382": GPUToneProfile(gain: 1.20, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
        "ricoh|gr iii": GPUToneProfile(gain: 1.21, toneGain: 1.0, contrastK: 0.0, tonePivot: 0.5, saturation: 1.0),
    ]

    private static func profile(name: String, tone: GPUToneProfile) -> CameraExposureProfile {
        CameraExposureProfile(name: name, bright: 1.0, noAutoBright: false, gamma0: nil, gamma1: nil, gpuTone: tone)
    }

    static let gpuProfileTable: [String: CameraExposureProfile] = {
        var t: [String: CameraExposureProfile] = [:]
        for (k, tone) in gpuModelTones { t[k] = profile(name: "GPU model calibration \(k)", tone: tone) }
        return t
    }()

    static let gpuBrandProfileTable: [String: CameraExposureProfile] = {
        var t: [String: CameraExposureProfile] = [:]
        for (k, tone) in gpuBrandTones { t[k] = profile(name: "GPU brand calibration \(k)", tone: tone) }
        return t
    }()

    /// Non-standard/unsupported CFA: do not let bayer_filters_ok alone force GPU.
    /// FinePix S5000 is an old SuperCCD RAF, not a verified X-Trans sample; observed
    /// magenta GPU output, so route to Apple RAW/embedded preview instead.
    static let gpuBlockedTable: Set<String> = ["fujifilm|s5000"]
    static func isGPUBlocked(make: String, model: String) -> Bool {
        gpuBlockedTable.contains("\(make.lowercased())|\(model.lowercased())")
    }

    /// Extensible calibration table: add per-Make/Model entries here (and an explicit
    /// model match in calibrated(forMake:model:)) after evidence/regression samples exist.
    /// Final renderer policy (2026-12-23, revised): use LibRaw GPU for cameras with
    /// a verified GPU profile (currently Sony); other Bayer models without a trusted
    /// profile still use Apple RAW as the safe fallback. Apple RAW is no longer the
    /// forced default for Sony.
    static let usesAppleRAWDefault = false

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
        if let exact = gpuProfileTable[key] { return exact }
        // Coarse brand fallback for other models of brands we measured.
        return gpuBrandProfileTable[make.lowercased()]
    }

    static func gpuTone(forMake make: String, model: String) -> GPUToneProfile {
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
        // Diagnostics-only comparison switch (never in Release): force neutral GPU.
        if TestHooks.env(.gpuNeutral) == "1" { return .neutral }
#endif
        return gpuProfile(forMake: make, model: model)?.gpuTone ?? .neutral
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
