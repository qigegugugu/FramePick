// Gate 3-0 independent LibRaw concurrency stress harness (test-only).
// Build with scripts/libraw_stress.sh. Requires a CC0/distributable RAW path.
#include "birdcull_raw.h"
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/resource.h>

static const char *g_path;
static int g_threads = 4, g_iterations = 1000, g_decode_every = 100, g_serialized = 0;
static pthread_mutex_t g_serial = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t g_stats_mu = PTHREAD_MUTEX_INITIALIZER;
static long preview_ok, preview_fail, unpack_ok, unpack_fail, decode_ok, decode_fail, supports_ok, flips_ok;
static char first_err[256];

static void note_fail(const char *kind, const char *err) {
    pthread_mutex_lock(&g_stats_mu);
    if (first_err[0] == '\0') snprintf(first_err, sizeof(first_err), "%s: %s", kind, err ? err : "unknown");
    pthread_mutex_unlock(&g_stats_mu);
}

static double now_sec(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}

static CBRawPreview preview_call(const char *p) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    CBRawPreview r = cb_extract_preview(p);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
    return r;
}
static void preview_free(CBRawPreview *p) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    cb_free_preview(p);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
}
static CBRawBayer unpack_call(const char *p) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    CBRawBayer r = cb_unpack_raw(p);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
    return r;
}
static void bayer_free(CBRawBayer *b) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    cb_free_bayer(b);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
}
static CBRawImage decode_call(const char *p) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    CBRawImage r = cb_decode_raw(p, 1, 0);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
    return r;
}
static void image_free(CBRawImage *i) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    cb_free_image(i);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
}
static int supports_call(const char *p) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    int r = cb_raw_supports_gpu(p);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
    return r;
}
static int flip_call(const char *p) {
    if (g_serialized) pthread_mutex_lock(&g_serial);
    int r = cb_raw_flip(p);
    if (g_serialized) pthread_mutex_unlock(&g_serial);
    return r;
}

static void *worker(void *arg) {
    (void)arg;
    for (int i = 0; i < g_iterations; i++) {
        CBRawPreview pv = preview_call(g_path);
        if (pv.data && pv.length > 0 && pv.width > 0 && pv.height > 0) {
            pthread_mutex_lock(&g_stats_mu); preview_ok++; pthread_mutex_unlock(&g_stats_mu);
        } else {
            pthread_mutex_lock(&g_stats_mu); preview_fail++; pthread_mutex_unlock(&g_stats_mu);
            note_fail("preview", pv.error);
        }
        preview_free(&pv);
        if (g_path[0] == '\0') break;

        CBRawBayer b = unpack_call(g_path);
        if (b.handle && b.data && b.width > 0 && b.height > 0) {
            pthread_mutex_lock(&g_stats_mu); unpack_ok++; pthread_mutex_unlock(&g_stats_mu);
        } else {
            pthread_mutex_lock(&g_stats_mu); unpack_fail++; pthread_mutex_unlock(&g_stats_mu);
            note_fail("unpack", b.error);
        }
        bayer_free(&b);

        int sup = supports_call(g_path), flip = flip_call(g_path);
        pthread_mutex_lock(&g_stats_mu);
        if (sup >= 0) supports_ok++;
        if (flip >= 0) flips_ok++;
        pthread_mutex_unlock(&g_stats_mu);

        if (g_decode_every > 0 && (i % g_decode_every) == 0) {
            CBRawImage im = decode_call(g_path);
            if (im.data && im.length > 0 && im.width > 0 && im.height > 0) {
                pthread_mutex_lock(&g_stats_mu); decode_ok++; pthread_mutex_unlock(&g_stats_mu);
            } else {
                pthread_mutex_lock(&g_stats_mu); decode_fail++; pthread_mutex_unlock(&g_stats_mu);
                note_fail("decode", im.error);
            }
            image_free(&im);
        }
    }
    return NULL;
}

int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--raw") && i + 1 < argc) g_path = argv[++i];
        else if (!strcmp(argv[i], "--threads") && i + 1 < argc) g_threads = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--iterations") && i + 1 < argc) g_iterations = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--decode-every") && i + 1 < argc) g_decode_every = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--serialized")) g_serialized = 1;
    }
    if (!g_path || !*g_path) { fprintf(stderr, "usage: %s --raw FILE [--threads N] [--iterations N] [--decode-every N] [--serialized]\n", argv[0]); return 2; }
    if (g_threads < 1 || g_iterations < 1) return 2;
    pthread_t *ths = calloc((size_t)g_threads, sizeof(pthread_t));
    double t0 = now_sec();
    for (int i = 0; i < g_threads; i++) pthread_create(&ths[i], NULL, worker, NULL);
    for (int i = 0; i < g_threads; i++) pthread_join(ths[i], NULL);
    double dt = now_sec() - t0;
    struct rusage ru; getrusage(RUSAGE_SELF, &ru);
    long total = (long)g_threads * g_iterations;
    printf("STRESS mode=%s threads=%d iterations_per_thread=%d total_iterations=%ld decode_every=%d elapsed_sec=%.2f iters_per_sec=%.1f preview_ok=%ld preview_fail=%ld unpack_ok=%ld unpack_fail=%ld decode_ok=%ld decode_fail=%ld supports_ok=%ld flips_ok=%ld maxrss_kb=%ld first_error=%s\n",
           g_serialized ? "all-serialized" : "current-all-entry-locked", g_threads, g_iterations, total, g_decode_every, dt, total / (dt > 0 ? dt : 1), preview_ok, preview_fail, unpack_ok, unpack_fail, decode_ok, decode_fail, supports_ok, flips_ok, ru.ru_maxrss, first_err[0] ? first_err : "none");
    free(ths);
    return (preview_fail || unpack_fail || decode_fail) ? 1 : 0;
}
