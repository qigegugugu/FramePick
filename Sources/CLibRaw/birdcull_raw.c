#include "birdcull_raw.h"

#include <libraw/libraw.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <ctype.h>

/* Homebrew's LibRaw is built with OpenMP and is NOT safe when several
   LibRaw instances decode simultaneously (crashes inside __kmpc_critical /
   LibRaw::copy_bayer). Serialize all LibRaw entry points with one mutex;
   ImageIO JPEG decodes and the UI remain parallel. */
static pthread_mutex_t g_libraw_mutex = PTHREAD_MUTEX_INITIALIZER;

static int contains_ci(const char *text, const char *needle) {
    if (text == NULL || needle == NULL) return 0;
    size_t nl = strlen(needle);
    if (nl == 0) return 1;
    for (const char *p = text; *p; ++p) {
        size_t i = 0;
        while (i < nl && p[i] && tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) i++;
        if (i == nl) return 1;
    }
    return 0;
}

int cb_exposure_profile_is_sony(const char *make, const char *model) {
    return contains_ci(make, "sony") || contains_ci(model, "sony");
}

static CBRawPreview extract_preview_locked(const char *path) {
    CBRawPreview out;
    memset(&out, 0, sizeof(out));

    libraw_data_t *raw = libraw_init(0);
    if (raw == NULL) {
        out.errorCode = 1;
        snprintf(out.error, sizeof(out.error), "libraw_init failed");
        return out;
    }

    int rc = libraw_open_file(raw, path);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 2;
        snprintf(out.error, sizeof(out.error), "open: %s", libraw_strerror(rc));
        libraw_close(raw);
        return out;
    }
    out.flip = raw->sizes.flip;

    rc = libraw_unpack_thumb(raw);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 3;
        snprintf(out.error, sizeof(out.error), "unpack_thumb: %s", libraw_strerror(rc));
        libraw_close(raw);
        return out;
    }

    if (raw->thumbnail.tformat != LIBRAW_THUMBNAIL_JPEG) {
        out.errorCode = 5;
        snprintf(out.error, sizeof(out.error), "embedded preview is not JPEG (format %d)",
                 (int)raw->thumbnail.tformat);
        libraw_close(raw);
        return out;
    }
    if (raw->thumbnail.thumb == NULL || raw->thumbnail.tlength == 0) {
        out.errorCode = 7;
        snprintf(out.error, sizeof(out.error), "empty embedded preview");
        libraw_close(raw);
        return out;
    }

    uint8_t *buf = (uint8_t *)malloc(raw->thumbnail.tlength);
    if (buf == NULL) {
        out.errorCode = 6;
        snprintf(out.error, sizeof(out.error), "out of memory (%u bytes)", raw->thumbnail.tlength);
        libraw_close(raw);
        return out;
    }
    memcpy(buf, raw->thumbnail.thumb, raw->thumbnail.tlength);

    out.data = buf;
    out.length = raw->thumbnail.tlength;
    out.width = raw->thumbnail.twidth;
    out.height = raw->thumbnail.theight;
    out.format = (int)raw->thumbnail.tformat;

    libraw_close(raw);
    return out;
}

CBRawPreview cb_extract_preview(const char *path) {
    pthread_mutex_lock(&g_libraw_mutex);
    CBRawPreview out = extract_preview_locked(path);
    pthread_mutex_unlock(&g_libraw_mutex);
    return out;
}

void cb_free_preview(CBRawPreview *preview) {
    if (preview == NULL) return;
    free(preview->data);
    preview->data = NULL;
    preview->length = 0;
}

static CBRawImage decode_raw_locked(const char *path, int halfSize, int quality) {
    CBRawImage out;
    memset(&out, 0, sizeof(out));

    libraw_data_t *raw = libraw_init(0);
    if (raw == NULL) {
        out.errorCode = 1;
        snprintf(out.error, sizeof(out.error), "libraw_init failed");
        return out;
    }

    int rc = libraw_open_file(raw, path);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 2;
        snprintf(out.error, sizeof(out.error), "open: %s", libraw_strerror(rc));
        libraw_close(raw);
        return out;
    }

    raw->params.half_size = halfSize ? 1 : 0;
    raw->params.user_qual = quality;
    raw->params.output_bps = 8;
    raw->params.output_color = 1; /* sRGB */
    raw->params.use_camera_wb = 1;
    /* Fixed exposure baseline: do not auto-brighten per image (that made the
       displayed exposure jump between photos). sRGB gamma + a fixed gain
       approximates the camera JPEG's mid-tone brightness for these Sony ARW
       samples. The embedded JPEG remains the default culling view. */
    if (cb_exposure_profile_is_sony(raw->idata.make, raw->idata.model)) {
        // Gate 3 / v1.0.1 Sony baseline — do not change these values.
        raw->params.no_auto_bright = 1;
        raw->params.bright = 2.1f;
        raw->params.gamm[0] = 1.0 / 2.4;
        raw->params.gamm[1] = 12.92;
    } else {
        // Gate 4A safe fallback for uncalibrated cameras: LibRaw defaults, not Sony 2.1.
        raw->params.no_auto_bright = 0;
        raw->params.bright = 1.0f;
    }

    rc = libraw_unpack(raw);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 3;
        snprintf(out.error, sizeof(out.error), "unpack: %s", libraw_strerror(rc));
        libraw_close(raw);
        return out;
    }
    rc = libraw_dcraw_process(raw);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 3;
        snprintf(out.error, sizeof(out.error), "process: %s", libraw_strerror(rc));
        libraw_close(raw);
        return out;
    }

    int errcode = 0;
    libraw_processed_image_t *img = libraw_dcraw_make_mem_image(raw, &errcode);
    if (img == NULL) {
        out.errorCode = 4;
        snprintf(out.error, sizeof(out.error), "make_mem_image failed (%d)", errcode);
        libraw_close(raw);
        return out;
    }
    if (img->type != LIBRAW_IMAGE_BITMAP || img->bits != 8) {
        out.errorCode = 4;
        snprintf(out.error, sizeof(out.error), "unexpected output type=%d bits=%u",
                 (int)img->type, (unsigned)img->bits);
        libraw_dcraw_clear_mem(img);
        libraw_close(raw);
        return out;
    }

    if (img->width <= 0 || img->height <= 0 ||
        (size_t)img->width > SIZE_MAX / (size_t)img->height ||
        (size_t)img->width * (size_t)img->height > SIZE_MAX / 4) {
        out.errorCode = 6;
        snprintf(out.error, sizeof(out.error), "invalid/overflow image dimensions");
        libraw_dcraw_clear_mem(img);
        libraw_close(raw);
        return out;
    }
    size_t pixels = (size_t)img->width * (size_t)img->height;
    uint8_t *rgba = (uint8_t *)malloc(pixels * 4);
    if (rgba == NULL) {
        out.errorCode = 6;
        snprintf(out.error, sizeof(out.error), "out of memory (%zu pixels)", pixels);
        libraw_dcraw_clear_mem(img);
        libraw_close(raw);
        return out;
    }

    if (img->colors == 3) {
        const uint8_t *src = img->data;
        for (size_t i = 0; i < pixels; ++i) {
            rgba[i * 4 + 0] = src[i * 3 + 0];
            rgba[i * 4 + 1] = src[i * 3 + 1];
            rgba[i * 4 + 2] = src[i * 3 + 2];
            rgba[i * 4 + 3] = 255;
        }
    } else if (img->colors == 4) {
        memcpy(rgba, img->data, pixels * 4);
    } else if (img->colors == 1) {
        for (size_t i = 0; i < pixels; ++i) {
            rgba[i * 4 + 0] = rgba[i * 4 + 1] = rgba[i * 4 + 2] = img->data[i];
            rgba[i * 4 + 3] = 255;
        }
    } else {
        out.errorCode = 4;
        snprintf(out.error, sizeof(out.error), "unsupported channel count %u", (unsigned)img->colors);
        free(rgba);
        libraw_dcraw_clear_mem(img);
        libraw_close(raw);
        return out;
    }

    out.data = rgba;
    out.length = pixels * 4;
    out.width = (int)img->width;
    out.height = (int)img->height;
    libraw_dcraw_clear_mem(img);
    libraw_close(raw);
    return out;
}

CBRawImage cb_decode_raw(const char *path, int halfSize, int quality) {
    pthread_mutex_lock(&g_libraw_mutex);
    CBRawImage out = decode_raw_locked(path, halfSize, quality);
    pthread_mutex_unlock(&g_libraw_mutex);
    return out;
}

void cb_free_image(CBRawImage *image) {
    if (image == NULL) return;
    free(image->data);
    image->data = NULL;
    image->length = 0;
}

/* ------------------------------------------------------------------------- */
/* GPU pipeline support: unpack Bayer data only; Metal does demosaic/colour.  */

static int bayer_filters_ok(uint32_t filters) {
    if (filters == 0 || filters == 9) return 0; /* no CFA / Fuji X-Trans */
    int r = 0, g = 0, b = 0;
    for (int row = 0; row < 2; ++row) {
        for (int col = 0; col < 2; ++col) {
            uint32_t shift = (uint32_t)((((row << 1) & 14) | (col & 1)) << 1);
            uint32_t c = (filters >> shift) & 3u;
            if (c == 0) r++;
            else if (c == 2) b++;
            else if (c == 1 || c == 3) g++;
            else return 0;
        }
    }
    return r == 1 && b == 1 && g == 2;
}

static CBRawInspectInfo inspect_raw_locked(const char *path, int includePreview) {
    CBRawInspectInfo out;
    memset(&out, 0, sizeof(out));
    libraw_data_t *raw = libraw_init(0);
    if (raw == NULL) { out.errorCode = 1; snprintf(out.error, sizeof(out.error), "libraw_init failed"); return out; }
    int rc = libraw_open_file(raw, path);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 2;
        snprintf(out.error, sizeof(out.error), "open: %s", libraw_strerror(rc));
        libraw_close(raw); return out;
    }
    out.ok = 1;
    out.supportsGPU = (raw->idata.colors == 3 && bayer_filters_ok(raw->idata.filters)) ? 1 : 0;
    out.flip = raw->sizes.flip;
    out.width = raw->sizes.width;
    out.height = raw->sizes.height;
    snprintf(out.make, sizeof(out.make), "%s", raw->idata.make ? raw->idata.make : "");
    snprintf(out.model, sizeof(out.model), "%s", raw->idata.model ? raw->idata.model : "");
    if (includePreview && libraw_unpack_thumb(raw) == LIBRAW_SUCCESS && raw->thumbnail.thumb != NULL &&
        raw->thumbnail.tlength > 0) {
        out.hasPreview = (raw->thumbnail.tformat == LIBRAW_THUMBNAIL_JPEG) ? 1 : 0;
        out.previewWidth = raw->thumbnail.twidth;
        out.previewHeight = raw->thumbnail.theight;
        out.previewFormat = (int)raw->thumbnail.tformat;
        out.previewBytes = (long)raw->thumbnail.tlength;
    }
    libraw_close(raw);
    return out;
}

static CBRawBayer unpack_raw_locked(const char *path) {
    CBRawBayer out;
    memset(&out, 0, sizeof(out));
    libraw_data_t *raw = libraw_init(0);
    if (raw == NULL) {
        out.errorCode = 1;
        snprintf(out.error, sizeof(out.error), "libraw_init failed");
        return out;
    }
    int rc = libraw_open_file(raw, path);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 2;
        snprintf(out.error, sizeof(out.error), "open: %s", libraw_strerror(rc));
        libraw_close(raw);
        return out;
    }
    rc = libraw_unpack(raw);
    if (rc != LIBRAW_SUCCESS) {
        out.errorCode = 3;
        snprintf(out.error, sizeof(out.error), "unpack: %s", libraw_strerror(rc));
        libraw_close(raw);
        return out;
    }
    if (raw->rawdata.raw_image == NULL || raw->idata.colors != 3 || !bayer_filters_ok(raw->idata.filters)) {
        out.errorCode = 5;
        snprintf(out.error, sizeof(out.error), "not a supported Bayer raw (colors=%d filters=0x%x)",
                 raw->idata.colors, raw->idata.filters);
        libraw_close(raw);
        return out;
    }
    if (raw->sizes.raw_pitch != 0 && raw->sizes.raw_pitch != (unsigned)raw->sizes.raw_width * 2u) {
        snprintf(out.error, sizeof(out.error), "unsupported raw pitch %u", raw->sizes.raw_pitch);
        libraw_close(raw);
        return out;
    }
    out.handle = raw;
    out.data = raw->rawdata.raw_image;
    out.rawWidth = raw->sizes.raw_width;
    out.rawHeight = raw->sizes.raw_height;
    out.width = raw->sizes.iwidth;
    out.height = raw->sizes.iheight;
    out.left = raw->sizes.left_margin;
    out.top = raw->sizes.top_margin;
    out.filters = raw->idata.filters;
    for (int i = 0; i < 3; ++i) {
        for (int j = 0; j < 3; ++j) {
            out.rgbCam[i * 3 + j] = raw->color.rgb_cam[i][j];
        }
    }
    /* Match LibRaw dcraw_process(use_camera_wb=1): after open_file, pre_mul is a
       daylight/default profile; the actual camera WB is in cam_mul and only gets
       copied into pre_mul during dcraw_process. Use cam_mul normalized to G=1. */
    float gmul = raw->color.cam_mul[1];
    if (gmul > 0.0f && raw->color.cam_mul[0] > 0.0f && raw->color.cam_mul[2] > 0.0f) {
        out.preMul[0] = raw->color.cam_mul[0] / gmul;
        out.preMul[1] = 1.0f;
        out.preMul[2] = raw->color.cam_mul[2] / gmul;
    } else {
        float gpre = raw->color.pre_mul[1] > 0.0f ? raw->color.pre_mul[1] : 1.0f;
        out.preMul[0] = raw->color.pre_mul[0] / gpre;
        out.preMul[1] = 1.0f;
        out.preMul[2] = raw->color.pre_mul[2] / gpre;
    }
    out.black = (float)raw->color.black;
    out.flip = raw->sizes.flip;
    /* LibRaw adjust_maximum(): after black subtraction, if the real data maximum is
       within 75%..100% of the white level, that real maximum becomes the effective
       maximum (per-file auto exposure). Without this GPU images were up to 12–29%
       too dark and colour-shifted versus LibRaw's CPU RAW render. */
    {
        ushort rawMax = 0;
        size_t count = (size_t)raw->sizes.raw_width * (size_t)raw->sizes.raw_height;
        const ushort *rp = raw->rawdata.raw_image;
        for (size_t i = 0; i < count; ++i) {
            ushort v = rp[i];
            if (v > rawMax) rawMax = v;
        }
        float maxAfterBlack = (float)raw->color.maximum - (float)raw->color.black;
        float realMax = (float)rawMax - (float)raw->color.black;
        float effective = maxAfterBlack;
        if (realMax > 0.0f && realMax < maxAfterBlack && realMax > maxAfterBlack * 0.75f) {
            effective = realMax;
        }
        out.white = effective + out.black; // renderer divides by (white - black)
    }
    return out;
}

CBRawInspectInfo cb_inspect_raw(const char *path) {
    pthread_mutex_lock(&g_libraw_mutex);
    CBRawInspectInfo out = inspect_raw_locked(path, 0);
    pthread_mutex_unlock(&g_libraw_mutex);
    return out;
}

CBRawInspectInfo cb_inspect_raw_preview(const char *path) {
    pthread_mutex_lock(&g_libraw_mutex);
    CBRawInspectInfo out = inspect_raw_locked(path, 1);
    pthread_mutex_unlock(&g_libraw_mutex);
    return out;
}

CBRawBayer cb_unpack_raw(const char *path) {
    // Gate 3A: every LibRaw entry point, including unpack-only and close, holds the
    // single global mutex. Do not re-expand the unlocked unpack experiment.
    pthread_mutex_lock(&g_libraw_mutex);
    CBRawBayer out = unpack_raw_locked(path);
    pthread_mutex_unlock(&g_libraw_mutex);
    return out;
}

void cb_free_bayer(CBRawBayer *bayer) {
    if (bayer == NULL || bayer->handle == NULL) return;
    pthread_mutex_lock(&g_libraw_mutex);
    libraw_close((libraw_data_t *)bayer->handle);
    pthread_mutex_unlock(&g_libraw_mutex);
    bayer->handle = NULL;
    bayer->data = NULL;
}

int cb_raw_supports_gpu(const char *path) {
    CBRawInspectInfo info = cb_inspect_raw(path);
    return info.ok ? info.supportsGPU : 0;
}

int cb_raw_flip(const char *path) {
    CBRawInspectInfo info = cb_inspect_raw(path);
    return info.ok ? info.flip : 0;
}

const char *cb_libraw_version(void) {
    return libraw_version();
}
