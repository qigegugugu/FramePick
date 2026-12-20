import Foundation

/// Camera RAW formats LibRaw can unpack on macOS. Bayer formats use the Metal GPU
/// path; non-Bayer sensors (Fujifilm X-Trans, Sigma Foveon, etc.) automatically take
/// the CPU/embedded-preview fallback instead.
enum RAWFormats {
    static let rawExtensions: Set<String> = [
        "arw", "arq", "srf", "sr2", "srw",
        "cr2", "cr3", "crw", "ciff",
        "nef", "nrw",
        "dng", "orf", "rw2", "rwl", "raw",
        "raf", "pef", "3fr", "erf", "iiq", "mos", "mrw", "mef",
        "dcr", "kdc", "x3f", "rwz"
    ]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif"]
    static let allExtensions: Set<String> = rawExtensions.union(imageExtensions)

    static func isRAW(_ url: URL) -> Bool {
        rawExtensions.contains(url.pathExtension.lowercased())
    }
}
