// Gate 3A C API checks (test-only): error codes, struct-copied error strings,
// cb_inspect_raw, no-JPEG/invalid path failure and preview flip propagation.
#include "birdcull_raw.h"
#include <stdio.h>
#include <string.h>
static int fails = 0;
#define CHECK(c, msg) do { if (!(c)) { printf("FAIL: %s\n", msg); fails++; } else printf("PASS: %s\n", msg); } while (0)
int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s RAW\n", argv[0]); return 2; }
    const char *raw = argv[1];
    CHECK(cb_exposure_profile_is_sony("SONY", "ILCE-7S") == 1, "SONY make selects Sony baseline in C");
    CHECK(cb_exposure_profile_is_sony("Canon", "EOS R5") == 0, "Canon does not select Sony baseline in C");
    CHECK(cb_exposure_profile_is_sony("NIKON CORPORATION", "D850") == 0, "Nikon does not select Sony baseline in C");
    CBRawInspectInfo info = cb_inspect_raw(raw);
    CHECK(info.ok == 1, "cb_inspect_raw opens a valid sample");
    CHECK(info.width > 0 && info.height > 0, "cb_inspect_raw copies dimensions");
    CHECK(info.flip >= 0 && info.flip <= 7, "cb_inspect_raw copies flip");
    CHECK(info.errorCode == 0, "valid inspect has errorCode 0");
    CHECK(strlen(info.make) > 0 || strlen(info.model) > 0, "inspect returns camera make/model for routing");
    CHECK(cb_exposure_profile_is_sony(info.make, info.model) == 1, "CC0 Sony sample selects calibrated Sony exposure profile");
    CHECK(info.hasPreview == 0, "lightweight cb_inspect_raw does not unpack thumbnail");
    CBRawInspectInfo previewInfo = cb_inspect_raw_preview(raw);
    CHECK(previewInfo.ok == 1 && previewInfo.hasPreview == 1 && previewInfo.previewWidth > 0,
          "cb_inspect_raw_preview returns on-demand preview info");
    CBRawInspectInfo bad = cb_inspect_raw("/definitely/not/a/raw/file.ARW");
    CHECK(bad.ok == 0 && bad.errorCode == 2 && bad.error[0] != '\0', "invalid path gets copied error + errorCode 2");
    CBRawPreview pv = cb_extract_preview(raw);
    CHECK(pv.data != NULL && pv.length > 0 && pv.width > 0 && pv.height > 0, "valid preview extraction");
    CHECK(pv.flip == info.flip, "preview flip matches cb_inspect_raw flip");
    if (pv.flip != 5 && pv.flip != 6) { printf("INFO: sample flip=%d (not portrait; no rotation path exercised)\n", pv.flip); }
    cb_free_preview(&pv);
    CBRawPreview badpv = cb_extract_preview("/definitely/not/a/raw/file.ARW");
    CHECK(badpv.data == NULL && badpv.errorCode == 2 && badpv.error[0] != '\0', "invalid preview path returns errorCode + copied message");
    CBRawBayer bb = cb_unpack_raw("/definitely/not/a/raw/file.ARW");
    CHECK(bb.handle == NULL && bb.errorCode == 2 && bb.error[0] != '\0', "invalid unpack path returns errorCode + copied message");
    CBRawImage bi = cb_decode_raw("/definitely/not/a/raw/file.ARW", 1, 0);
    CHECK(bi.data == NULL && bi.errorCode == 2 && bi.error[0] != '\0', "invalid decode path returns errorCode + copied message");
    printf("libraw_c_checks %s\n", fails ? "FAILED" : "PASSED");
    return fails ? 1 : 0;
}
