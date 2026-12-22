#ifndef BIRDCULL_RAW_H
#define BIRDCULL_RAW_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// The largest embedded preview found by LibRaw::unpack_thumb().
/// For the Sony ARW samples this is a full-resolution JPEG.
typedef struct CBRawPreview {
    uint8_t *data;     ///< owned by this struct, free with cb_free_preview()
    size_t length;
    int width;
    int height;
    int format;        ///< 1 = JPEG (LibRaw libraw_thumbnail_formats)
    int flip;          ///< LibRaw sizes.flip: 0 none, 3 180°, 5 90° CCW, 6 90° CW
    int errorCode;     ///< 0 ok; 1 init, 2 open, 3 unpack/process, 4 output, 5 unsupported, 6 allocation, 7 invalid args
    char error[256];   ///< copied, human-readable (never a static LibRaw pointer)
} CBRawPreview;

/// Extract the embedded preview from a RAW file. Returns a zeroed struct on failure
/// with `error` filled in. Safe to call from any thread.
CBRawPreview cb_extract_preview(const char *path);

/// Free the memory owned by a preview (the struct itself can be stack allocated).
void cb_free_preview(CBRawPreview *preview);

/// A full RAW-rendered image, always 8-bit RGBA (R, G, B, A in memory order).
typedef struct CBRawImage {
    uint8_t *data;     ///< owned by this struct, free with cb_free_image()
    size_t length;     ///< width * height * 4
    int width;
    int height;
    int errorCode;
    char error[256];
} CBRawImage;

/// Demosaic / develop a RAW file with LibRaw.
///   halfSize: 1 = half dimensions, 0 = full size
///   quality : LibRaw user_qual (0 = linear, 3 = AHD)
/// Camera white balance, sRGB, 8-bit output. Safe to call from any thread.
CBRawImage cb_decode_raw(const char *path, int halfSize, int quality);

/// Free the memory owned by a RAW image.
void cb_free_image(CBRawImage *image);

/// Bayer sensor plane extracted by LibRaw::unpack only (no CPU demosaic). The pointer
/// stays valid until cb_free_bayer(); the Swift/Metal renderer uploads it to the GPU
/// and then frees the handle. Only Bayer sensors are supported; check data != NULL.
typedef struct CBRawBayer {
    void *handle;             ///< opaque libraw_data_t*, free with cb_free_bayer()
    const uint16_t *data;     ///< alias into handle, valid until cb_free_bayer()
    int rawWidth;
    int rawHeight;
    int width;                ///< visible image width (iwidth)
    int height;               ///< visible image height (iheight)
    int left;
    int top;
    uint32_t filters;
    float preMul[3];          ///< camera white balance (R,G,B)
    float rgbCam[9];          ///< camera RGB -> linear sRGB (row-major)
    float black;
    float white;
    int flip;                 ///< LibRaw sizes.flip: 0 none, 3 180°, 5 90° CCW, 6 90° CW
    int errorCode;
    char error[256];
} CBRawBayer;

CBRawBayer cb_unpack_raw(const char *path);
void cb_free_bayer(CBRawBayer *bayer);

/// One-open inspection: GPU Bayer support, orientation, dimensions and embedded
/// preview metadata. All fields are copied into the struct; no LibRaw pointers escape.
typedef struct CBRawInspectInfo {
    int ok;              ///< 1 if open_file succeeded
    int supportsGPU;     ///< 1 for classic 2×2 Bayer
    int flip;            ///< LibRaw sizes.flip
    int width;
    int height;
    int hasPreview;      ///< 1 if a non-empty JPEG thumbnail was unpacked
    int previewWidth;
    int previewHeight;
    int previewFormat;
    long previewBytes;
    char make[64];       ///< copied camera Make (not a LibRaw pointer)
    char model[64];      ///< copied camera Model
    int errorCode;
    char error[256];     ///< copied message, never a static pointer
} CBRawInspectInfo;

/// Lightweight single-open inspection used by GPU support/flip callers. Does NOT
/// call libraw_unpack_thumb (preview fields stay 0/hasPreview=0). Holds the global
/// LibRaw mutex for the whole open/inspect/close scope.
CBRawInspectInfo cb_inspect_raw(const char *path);

/// On-demand inspection that additionally unpacks the embedded thumbnail to fill
/// hasPreview/previewWidth/previewHeight/previewFormat/previewBytes. Use only when
/// preview metadata is actually needed, not for every support/flip check.
CBRawInspectInfo cb_inspect_raw_preview(const char *path);

/// Exposure routing helper for Gate 4A: only Sony currently has a calibrated
/// profile; all other makes must use the safe fallback (LibRaw defaults/Apple RAW).
int cb_exposure_profile_is_sony(const char *make, const char *model);

/// Back-compat wrappers. Prefer cb_inspect_raw when more than one field is needed.
int cb_raw_supports_gpu(const char *path);
int cb_raw_flip(const char *path);

/// LibRaw version string, for diagnostics.
const char *cb_libraw_version(void);

#ifdef __cplusplus
}
#endif

#endif
