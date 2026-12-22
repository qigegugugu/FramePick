// Gate 3B format-matrix C runner (test-only). Missing formats are reported by the
// shell wrapper as SKIP; this binary only receives available fixture paths.
#include "birdcull_raw.h"
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    int fails = 0;
    for (int i = 1; i + 1 < argc; i += 2) {
        const char *name = argv[i], *path = argv[i + 1];
        CBRawInspectInfo a = cb_inspect_raw(path);
        CBRawInspectInfo b = cb_inspect_raw_preview(path);
        CBRawPreview pv = cb_extract_preview(path);
        CBRawBayer bb = cb_unpack_raw(path);
        CBRawImage im = cb_decode_raw(path, 1, 0);
        printf("FMT %-24s ok=%d gpu=%d flip=%d dims=%dx%d preview=%d/%dx%d/%dB err=%d | previewData=%s flipP=%d | bayer=%s | decode=%s\n",
               name, a.ok, a.supportsGPU, a.flip, a.width, a.height, b.hasPreview, b.previewWidth, b.previewHeight, (int)b.previewBytes, a.errorCode,
               pv.data && pv.length ? "yes" : "no", pv.flip, bb.handle ? "yes" : "no", im.data ? "yes" : "no");
        // Valid raw must at least inspect; some formats legitimately have no JPEG preview.
        if (!a.ok) { printf("  FAIL inspect: %s (code %d)\n", a.error, a.errorCode); fails++; }
        if (pv.data && pv.length > 0 && pv.flip != a.flip) { printf("  FAIL preview flip mismatch\n"); fails++; }
        if (bb.handle) cb_free_bayer(&bb);
        if (im.data) cb_free_image(&im);
        if (pv.data) cb_free_preview(&pv);
    }
    printf("format_matrix %s\n", fails ? "FAILED" : "PASSED (available fixtures)");
    return fails ? 1 : 0;
}
