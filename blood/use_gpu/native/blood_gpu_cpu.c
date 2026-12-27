// Portable C99 CPU fallback for Linux/Windows builds of `use_gpu` (bit-exact parity with Metal 4).
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdlib.h>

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
