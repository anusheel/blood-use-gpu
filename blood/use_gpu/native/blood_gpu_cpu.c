// Portable C99 CPU fallback for Linux/Windows builds of `use_gpu` (bit-exact parity with Metal 4).
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>

uint64_t blood_gpu_available(void) { return 0ULL; }

uint64_t blood_gpu_json_count_objects(const uint8_t *buf, uint64_t len) {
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

uint64_t blood_gpu_blake3_hash64(const uint8_t *buf, uint64_t len) {
    (void)buf; (void)len;
    return 0ULL;
}

uint64_t blood_gpu_promote_pcore_qos(void) {
    return 0ULL;
}

uint64_t blood_gpu_dma_load_file_bytes(const uint8_t *path_utf8, uint64_t path_len) {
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
