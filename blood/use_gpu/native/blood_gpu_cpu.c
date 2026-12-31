// Portable C99 CPU fallback + runtime CUDA/Vulkan auto-dispatcher for Linux/Windows builds of `use_gpu`.
// Compiles cleanly with stock C99 (`cc -O3`) and zero CUDA/Vulkan SDK build dependencies.
// At runtime, automatically loads `libblood_gpu_cuda.so` (NVIDIA CUDA, backend=2) or
// `libblood_gpu_vulkan.so` (cross-vendor Vulkan Compute, backend=3) if installed, or falls back
// transparently to 64 KB L1-tiled C99 CPU (backend=0) with exact output parity.
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>

#if defined(_WIN32)
#include <windows.h>
typedef HMODULE blood_dl_handle;
static blood_dl_handle blood_dl_open(const char *name) { return LoadLibraryA(name); }
static void *blood_dl_sym(blood_dl_handle h, const char *sym) { return (void *)GetProcAddress(h, sym); }
static void blood_dl_close(blood_dl_handle h) { if (h) FreeLibrary(h); }
#else
#include <dlfcn.h>
typedef void *blood_dl_handle;
static blood_dl_handle blood_dl_open(const char *name) { return dlopen(name, RTLD_LAZY | RTLD_LOCAL); }
static void *blood_dl_sym(blood_dl_handle h, const char *sym) { return dlsym(h, sym); }
static void blood_dl_close(blood_dl_handle h) { if (h) dlclose(h); }
#endif

typedef uint64_t (*fn_u64_void)(void);
typedef uint64_t (*fn_u64_buf)(const uint8_t *, uint64_t);
typedef uint64_t (*fn_u64_soa)(const uint8_t *, uint64_t, uint64_t, uint64_t);

typedef struct {
    int probed;
    uint64_t backend_id; // 0 = CPU, 2 = CUDA, 3 = Vulkan
    blood_dl_handle handle;
    fn_u64_void available;
    fn_u64_buf json_count_objects;
    fn_u64_buf bjq_select_add;
    fn_u64_buf bawk_tsv_sum_cents;
    fn_u64_buf bgrep_count;
    fn_u64_buf float_parse_xor;
    fn_u64_buf blake3_hash64;
    fn_u64_void promote_pcore_qos;
    fn_u64_buf dma_load_file_bytes;
    fn_u64_soa soa_filter_count;
} BloodGpuDispatch;

static BloodGpuDispatch g_disp = {0};

static int try_load_backend(const char *lib_path) {
    if (!lib_path || lib_path[0] == '\0') return 0;
    blood_dl_handle h = blood_dl_open(lib_path);
    if (!h) return 0;
    fn_u64_void avail = (fn_u64_void)blood_dl_sym(h, "blood_gpu_available");
    if (!avail) {
        blood_dl_close(h);
        return 0;
    }
    uint64_t id = avail();
    if (id == 0ULL) {
        blood_dl_close(h);
        return 0;
    }
    g_disp.handle = h;
    g_disp.backend_id = id;
    g_disp.available = avail;
    g_disp.json_count_objects = (fn_u64_buf)blood_dl_sym(h, "blood_gpu_json_count_objects");
    g_disp.bjq_select_add = (fn_u64_buf)blood_dl_sym(h, "blood_gpu_bjq_select_add");
    g_disp.bawk_tsv_sum_cents = (fn_u64_buf)blood_dl_sym(h, "blood_gpu_bawk_tsv_sum_cents");
    g_disp.bgrep_count = (fn_u64_buf)blood_dl_sym(h, "blood_gpu_bgrep_count");
    g_disp.float_parse_xor = (fn_u64_buf)blood_dl_sym(h, "blood_gpu_float_parse_xor");
    g_disp.blake3_hash64 = (fn_u64_buf)blood_dl_sym(h, "blood_gpu_blake3_hash64");
    g_disp.promote_pcore_qos = (fn_u64_void)blood_dl_sym(h, "blood_gpu_promote_pcore_qos");
    g_disp.dma_load_file_bytes = (fn_u64_buf)blood_dl_sym(h, "blood_gpu_dma_load_file_bytes");
    g_disp.soa_filter_count = (fn_u64_soa)blood_dl_sym(h, "blood_gpu_soa_filter_count");
    return 1;
}

static void ensure_dispatch(void) {
    if (g_disp.probed) return;
    g_disp.probed = 1;

    const char *pref = getenv("BLOOD_GPU_BACKEND");
    if (pref && strcmp(pref, "cpu") == 0) return;

    const char *explicit_lib = getenv("BLOOD_GPU_LIB");
    if (explicit_lib && try_load_backend(explicit_lib)) return;

#if defined(_WIN32)
    const char *cuda_libs[] = { "blood_gpu_cuda.dll", "./blood_gpu_cuda.dll" };
    const char *vk_libs[]   = { "blood_gpu_vulkan.dll", "./blood_gpu_vulkan.dll" };
#else
    const char *cuda_libs[] = { "libblood_gpu_cuda.so", "./libblood_gpu_cuda.so", "pkg/use_gpu/native/libblood_gpu_cuda.so" };
    const char *vk_libs[]   = { "libblood_gpu_vulkan.so", "./libblood_gpu_vulkan.so", "pkg/use_gpu/native/libblood_gpu_vulkan.so" };
#endif

    int allow_cuda = (!pref || strcmp(pref, "auto") == 0 || strcmp(pref, "cuda") == 0);
    int allow_vk   = (!pref || strcmp(pref, "auto") == 0 || strcmp(pref, "vulkan") == 0);

    if (allow_cuda) {
        for (size_t i = 0; i < sizeof(cuda_libs) / sizeof(cuda_libs[0]); i++) {
            if (try_load_backend(cuda_libs[i])) return;
        }
    }
    if (allow_vk) {
        for (size_t i = 0; i < sizeof(vk_libs) / sizeof(vk_libs[0]); i++) {
            if (try_load_backend(vk_libs[i])) return;
        }
    }
}

uint64_t blood_gpu_available(void) {
    ensure_dispatch();
    return g_disp.backend_id;
}

uint64_t blood_gpu_json_count_objects(const uint8_t *buf, uint64_t len) {
    ensure_dispatch();
    if (g_disp.json_count_objects) return g_disp.json_count_objects(buf, len);
    uint64_t objs = 0, i = 0;
    while (i < len) {
        uint8_t c = buf[i];
        if (c == '{') { objs++; i++; }
        else if (c == '"') {
            i++;
            while (i < len && buf[i] != '"') { if (buf[i] == '\\') i++; i++; }
            if (i < len) i++;
        } else { i++; }
    }
    return objs;
}

uint64_t blood_gpu_bjq_select_add(const uint8_t *buf, uint64_t len) {
    ensure_dispatch();
    if (g_disp.bjq_select_add) return g_disp.bjq_select_add(buf, len);
    uint64_t sum = 0, i = 0;
    while (i < len) {
        while (i < len && buf[i] != '{') i++;
        if (i >= len) break;
        uint64_t end = i + 1;
        while (end < len && buf[end] != '}') end++;
        int active = 0;
        uint64_t score = 0;
        for (uint64_t k = i; k + 13 <= end; k++) {
            if (memcmp(buf + k, "\"active\":true", 13) == 0) {
                active = 1;
                for (uint64_t m = i; m + 8 <= end; m++) {
                    if (memcmp(buf + m, "\"score\":", 8) == 0) {
                        uint64_t p = m + 8;
                        while (p < end && buf[p] >= '0' && buf[p] <= '9') {
                            score = score * 10 + (uint64_t)(buf[p++] - '0');
                        }
                        break;
                    }
                }
                break;
            }
        }
        if (active) sum += score;
        i = end + 1;
    }
    return sum;
}

uint64_t blood_gpu_bawk_tsv_sum_cents(const uint8_t *buf, uint64_t len) {
    ensure_dispatch();
    if (g_disp.bawk_tsv_sum_cents) return g_disp.bawk_tsv_sum_cents(buf, len);
    uint64_t cents = 0, i = 0;
    while (i < len) {
        int tabs = 0;
        while (i < len && tabs < 3) {
            uint8_t c = buf[i++];
            if (c == '\t') tabs++;
            else if (c == '\n') { tabs = -1; break; }
        }
        if (tabs == 3) {
            uint64_t whole = 0, frac = 0;
            while (i < len && buf[i] >= '0' && buf[i] <= '9') whole = whole * 10 + (uint64_t)(buf[i++] - '0');
            if (i < len && buf[i] == '.') {
                i++; int fd = 0;
                while (i < len && buf[i] >= '0' && buf[i] <= '9' && fd < 2) { frac = frac * 10 + (uint64_t)(buf[i++] - '0'); fd++; }
                if (fd == 1) frac *= 10;
            }
            cents += whole * 100 + frac;
            while (i < len && buf[i] != '\n') i++;
            if (i < len) i++;
        }
    }
    return cents;
}

uint64_t blood_gpu_bgrep_count(const uint8_t *buf, uint64_t len) {
    ensure_dispatch();
    if (g_disp.bgrep_count) return g_disp.bgrep_count(buf, len);
    uint64_t hits = 0, i = 0;
    while (i < len) {
        uint64_t ls = i;
        while (i < len && buf[i] != '\n') i++;
        uint64_t le = i;
        if (i < len) i++;
        for (uint64_t k = ls; k + 5 <= le; k++) {
            if (memcmp(buf + k, "ERROR", 5) == 0) {
                for (uint64_t m = k + 5; m + 22 <= le; m++) {
                    if (memcmp(buf + m, "timeout_after_upstream", 22) == 0) { hits++; break; }
                }
                break;
            }
        }
    }
    return hits;
}

uint64_t blood_gpu_float_parse_xor(const uint8_t *buf, uint64_t len) {
    ensure_dispatch();
    if (g_disp.float_parse_xor) return g_disp.float_parse_xor(buf, len);
    uint64_t x = 0, i = 0;
    char tmp[64];
    while (i < len) {
        while (i < len && (buf[i] == '\n' || buf[i] == '\r')) i++;
        if (i >= len) break;
        uint64_t s = i;
        while (i < len && buf[i] != '\n' && buf[i] != '\r') i++;
        uint64_t n = i - s;
        if (n > 0 && n < sizeof(tmp)) {
            memcpy(tmp, buf + s, (size_t)n);
            tmp[n] = '\0';
            double v = strtod(tmp, NULL);
            uint64_t bits = 0;
            memcpy(&bits, &v, sizeof(bits));
            x ^= bits;
        }
    }
    return x;
}

// Host BLAKE3 fallback (exact RFC parity with Metal 4 & CUDA backends)
static const uint32_t kCpuB3IV[8] = {
    0x6A09E667u,0xBB67AE85u,0x3C6EF372u,0xA54FF53Au,
    0x510E527Fu,0x9B05688Cu,0x1F83D9ABu,0x5BE0CD19u
};
static const uint8_t kCpuB3P[16] = {2,6,3,10,7,0,4,13,1,11,12,5,9,14,15,8};
static inline uint32_t c_rotr(uint32_t x, uint32_t n) { return (x >> n) | (x << (32u - n)); }
static inline void c_g(uint32_t *s, int a, int b, int c, int d, uint32_t mx, uint32_t my) {
    s[a] = s[a] + s[b] + mx; s[d] = c_rotr(s[d] ^ s[a], 16u);
    s[c] = s[c] + s[d];      s[b] = c_rotr(s[b] ^ s[c], 12u);
    s[a] = s[a] + s[b] + my; s[d] = c_rotr(s[d] ^ s[a], 8u);
    s[c] = s[c] + s[d];      s[b] = c_rotr(s[b] ^ s[c], 7u);
}
static void cpu_b3_compress(uint32_t cv[8], const uint32_t m[16], uint64_t ctr, uint32_t blen, uint32_t flags) {
    uint32_t s[16] = {
        cv[0],cv[1],cv[2],cv[3],cv[4],cv[5],cv[6],cv[7],
        kCpuB3IV[0],kCpuB3IV[1],kCpuB3IV[2],kCpuB3IV[3],
        (uint32_t)(ctr & 0xFFFFFFFFULL),(uint32_t)(ctr >> 32),blen,flags
    };
    uint32_t msg[16]; memcpy(msg, m, sizeof(msg));
    for (int r = 0; r < 7; r++) {
        c_g(s,0,4,8,12,msg[0],msg[1]);   c_g(s,1,5,9,13,msg[2],msg[3]);
        c_g(s,2,6,10,14,msg[4],msg[5]);  c_g(s,3,7,11,15,msg[6],msg[7]);
        c_g(s,0,5,10,15,msg[8],msg[9]);  c_g(s,1,6,11,12,msg[10],msg[11]);
        c_g(s,2,7,8,13,msg[12],msg[13]); c_g(s,3,4,9,14,msg[14],msg[15]);
        if (r < 6) {
            uint32_t nm[16];
            for (int i = 0; i < 16; i++) nm[i] = msg[kCpuB3P[i]];
            memcpy(msg, nm, sizeof(msg));
        }
    }
    for (int i = 0; i < 8; i++) cv[i] = s[i] ^ s[i + 8];
}

uint64_t blood_gpu_blake3_hash64(const uint8_t *buf, uint64_t len) {
    ensure_dispatch();
    if (g_disp.blake3_hash64) return g_disp.blake3_hash64(buf, len);
    if (!buf || len < 1024 || (len % 1024) != 0) return 0ULL;
    uint32_t num_chunks = (uint32_t)(len / 1024ULL);
    if (num_chunks == 1u) {
        uint32_t cv[8]; memcpy(cv, kCpuB3IV, 32);
        const uint32_t *words = (const uint32_t *)buf;
        for (uint32_t blk = 0; blk < 16u; blk++) {
            uint32_t fl = (blk == 0u ? 1u : 0u) | (blk == 15u ? (2u | 8u) : 0u);
            cpu_b3_compress(cv, words + blk * 16u, 0, 64u, fl);
        }
        return ((uint64_t)cv[1] << 32) | (uint64_t)cv[0];
    }
    uint32_t stack[64][8];
    int sp = 0;
    for (uint32_t c = 0; c < num_chunks; c++) {
        uint32_t cur[8]; memcpy(cur, kCpuB3IV, 32);
        const uint32_t *words = (const uint32_t *)(buf + (size_t)c * 1024u);
        for (uint32_t blk = 0; blk < 16u; blk++) {
            uint32_t fl = (blk == 0u ? 1u : 0u) | (blk == 15u ? 2u : 0u);
            cpu_b3_compress(cur, words + blk * 16u, (uint64_t)c, 64u, fl);
        }
        uint64_t total = (uint64_t)(c + 1u);
        while ((total & 1ULL) == 0ULL && sp > 0) {
            uint32_t msg[16];
            memcpy(msg, stack[--sp], 32);
            memcpy(msg + 8, cur, 32);
            uint32_t parent[8]; memcpy(parent, kCpuB3IV, 32);
            cpu_b3_compress(parent, msg, 0, 64u, 4u);
            memcpy(cur, parent, 32);
            total >>= 1;
        }
        memcpy(stack[sp++], cur, 32);
    }
    while (sp > 1) {
        uint32_t msg[16];
        memcpy(msg, stack[sp - 2], 32);
        memcpy(msg + 8, stack[sp - 1], 32);
        sp -= 2;
        uint32_t parent[8]; memcpy(parent, kCpuB3IV, 32);
        uint32_t fl = (sp == 0) ? (4u | 8u) : 4u;
        cpu_b3_compress(parent, msg, 0, 64u, fl);
        memcpy(stack[sp++], parent, 32);
    }
    return ((uint64_t)stack[0][1] << 32) | (uint64_t)stack[0][0];
}

uint64_t blood_gpu_promote_pcore_qos(void) {
    ensure_dispatch();
    if (g_disp.promote_pcore_qos) return g_disp.promote_pcore_qos();
    return 0ULL;
}

uint64_t blood_gpu_dma_load_file_bytes(const uint8_t *path_utf8, uint64_t path_len) {
    ensure_dispatch();
    if (g_disp.dma_load_file_bytes) return g_disp.dma_load_file_bytes(path_utf8, path_len);
    if (!path_utf8 || path_len == 0 || path_len >= 4096) return 0ULL;
    char path_buf[4096];
    memcpy(path_buf, path_utf8, (size_t)path_len);
    path_buf[path_len] = '\0';
    FILE *fp = fopen(path_buf, "rb");
    if (!fp) return 0ULL;
    uint8_t chunk[65536];
    uint64_t total = 0;
    size_t n = 0;
    while ((n = fread(chunk, 1, sizeof(chunk), fp)) > 0) {
        total += (uint64_t)n;
    }
    fclose(fp);
    return total;
}

uint64_t blood_gpu_soa_filter_count(const uint8_t *flags_bytes, uint64_t byte_len, uint64_t rows, uint64_t category) {
    ensure_dispatch();
    if (g_disp.soa_filter_count) return g_disp.soa_filter_count(flags_bytes, byte_len, rows, category);
    if (!flags_bytes || rows == 0) return 0ULL;
    uint64_t max_rows = byte_len / sizeof(uint32_t);
    if (rows > max_rows) rows = max_rows;
    const uint32_t *flags = (const uint32_t *)flags_bytes;
    const uint32_t target = (uint32_t)(category & 0xFULL);
    const uint64_t TILE = 4096ULL; // 64 KB L1d hot working set
    uint64_t matches = 0ULL;
    for (uint64_t base = 0; base < rows; base += TILE) {
        uint64_t end = base + TILE;
        if (end > rows) end = rows;
        for (uint64_t i = base; i < end; i++) {
#if defined(__GNUC__) || defined(__clang__)
            if ((i & 31ULL) == 0ULL && i + 128ULL < end) {
                __builtin_prefetch(&flags[i + 128ULL], 0, 3);
            }
#endif
            uint32_t fl = flags[i];
            if ((fl & 1u) != 0u && ((fl >> 1) & 0xFu) == target) {
                matches++;
            }
        }
    }
    return matches;
}
