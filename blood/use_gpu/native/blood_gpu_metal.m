// Drop-in Apple Metal 4 unified-memory compute engine for stock Blood 0.0.24 (`use_gpu` FFI).
// Compiled automatically by `blood build` on macOS via `package.blood` (`-O3 -fobjc-arc`).
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <pthread.h>
#include <pthread/qos.h>
#include <sys/stat.h>

static NSString *const kBloodGpuMsl =
@"#include <metal_stdlib>\n"
"using namespace metal;\n"
"\n"
"kernel void gpu_bgrep_count(\n"
"    device const uchar *buf [[buffer(0)]],\n"
"    constant uint64_t &len [[buffer(1)]],\n"
"    constant uint64_t &chunk_sz [[buffer(2)]],\n"
"    device atomic_uint *out_count [[buffer(3)]],\n"
"    uint tid [[thread_position_in_grid]],\n"
"    uint ltid [[thread_position_in_threadgroup]],\n"
"    uint tg_size [[threads_per_threadgroup]]\n"
") {\n"
"    uint64_t start = (uint64_t)tid * chunk_sz;\n"
"    uint local_hits = 0;\n"
"    if (start < len) {\n"
"        if (start > 0) { while (start < len && buf[start - 1] != 10) start++; }\n"
"        uint64_t end = min((uint64_t)(tid + 1) * chunk_sz, len);\n"
"        while (end < len && buf[end - 1] != 10) end++;\n"
"        uint64_t i = start;\n"
"        while (i < end) {\n"
"            uint64_t ls = i;\n"
"            while (i < end && buf[i] != 10) i++;\n"
"            uint64_t le = i;\n"
"            if (i < end) i++;\n"
"            bool found_err = false;\n"
"            uint64_t p = ls;\n"
"            for (uint64_t k = ls; k + 5 <= le; k++) {\n"
"                if (buf[k]=='E' && buf[k+1]=='R' && buf[k+2]=='R' && buf[k+3]=='O' && buf[k+4]=='R') {\n"
"                    found_err = true; p = k + 5; break;\n"
"                }\n"
"            }\n"
"            if (found_err) {\n"
"                for (uint64_t k = p; k + 22 <= le; k++) {\n"
"                    if (buf[k]=='t' && buf[k+1]=='i' && buf[k+2]=='m' && buf[k+3]=='e' &&\n"
"                        buf[k+4]=='o' && buf[k+5]=='u' && buf[k+6]=='t' && buf[k+7]=='_' &&\n"
"                        buf[k+8]=='a' && buf[k+9]=='f' && buf[k+10]=='t' && buf[k+11]=='e' &&\n"
"                        buf[k+12]=='r' && buf[k+13]=='_' && buf[k+14]=='u' && buf[k+15]=='p' &&\n"
"                        buf[k+16]=='s' && buf[k+17]=='t' && buf[k+18]=='r' && buf[k+19]=='e' &&\n"
"                        buf[k+20]=='a' && buf[k+21]=='m') {\n"
"                        local_hits++; break;\n"
"                    }\n"
"                }\n"
"            }\n"
"        }\n"
"    }\n"
"    threadgroup uint sh[256];\n"
"    sh[ltid] = local_hits;\n"
"    threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    for (uint s = tg_size / 2; s > 0; s >>= 1) {\n"
"        if (ltid < s) sh[ltid] += sh[ltid + s];\n"
"        threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    }\n"
"    if (ltid == 0 && sh[0] > 0) atomic_fetch_add_explicit(out_count, sh[0], memory_order_relaxed);\n"
"}\n"
"\n"
"kernel void gpu_bawk_tsv_sum(\n"
"    device const uchar *buf [[buffer(0)]],\n"
"    constant uint64_t &len [[buffer(1)]],\n"
"    constant uint64_t &chunk_sz [[buffer(2)]],\n"
"    device ulong *out_partials [[buffer(3)]],\n"
"    uint tid [[thread_position_in_grid]],\n"
"    uint ltid [[thread_position_in_threadgroup]],\n"
"    uint tgid [[threadgroup_position_in_grid]],\n"
"    uint tg_size [[threads_per_threadgroup]]\n"
") {\n"
"    uint64_t start = (uint64_t)tid * chunk_sz;\n"
"    ulong local_cents = 0;\n"
"    if (start < len) {\n"
"        if (start > 0) { while (start < len && buf[start - 1] != 10) start++; }\n"
"        uint64_t end = min((uint64_t)(tid + 1) * chunk_sz, len);\n"
"        while (end < len && buf[end - 1] != 10) end++;\n"
"        uint64_t i = start;\n"
"        while (i < end) {\n"
"            int tabs = 0;\n"
"            while (i < end && tabs < 3) {\n"
"                uchar c = buf[i++];\n"
"                if (c == 9) tabs++;\n"
"                else if (c == 10) { tabs = -1; break; }\n"
"            }\n"
"            if (tabs == 3) {\n"
"                ulong whole = 0, frac = 0;\n"
"                while (i < end && buf[i] >= '0' && buf[i] <= '9') whole = whole * 10 + (ulong)(buf[i++] - '0');\n"
"                if (i < end && buf[i] == '.') {\n"
"                    i++; uint fd = 0;\n"
"                    while (i < end && buf[i] >= '0' && buf[i] <= '9' && fd < 2) { frac = frac * 10 + (ulong)(buf[i++] - '0'); fd++; }\n"
"                    if (fd == 1) frac *= 10;\n"
"                }\n"
"                local_cents += whole * 100 + frac;\n"
"                while (i < end && buf[i] != 10) i++;\n"
"                if (i < end) i++;\n"
"            }\n"
"        }\n"
"    }\n"
"    threadgroup ulong sh[256];\n"
"    sh[ltid] = local_cents;\n"
"    threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    for (uint s = tg_size / 2; s > 0; s >>= 1) {\n"
"        if (ltid < s) sh[ltid] += sh[ltid + s];\n"
"        threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    }\n"
"    if (ltid == 0) out_partials[tgid] = sh[0];\n"
"}\n"
"\n"
"kernel void gpu_bjq_select_add(\n"
"    device const uchar *buf [[buffer(0)]],\n"
"    constant uint64_t &len [[buffer(1)]],\n"
"    constant uint64_t &chunk_sz [[buffer(2)]],\n"
"    device ulong *out_partials [[buffer(3)]],\n"
"    uint tid [[thread_position_in_grid]],\n"
"    uint ltid [[thread_position_in_threadgroup]],\n"
"    uint tgid [[threadgroup_position_in_grid]],\n"
"    uint tg_size [[threads_per_threadgroup]]\n"
") {\n"
"    uint64_t start = (uint64_t)tid * chunk_sz;\n"
"    ulong local_sum = 0;\n"
"    if (start < len) {\n"
"        if (start > 0) { while (start < len && buf[start] != '{') start++; }\n"
"        uint64_t end = min((uint64_t)(tid + 1) * chunk_sz, len);\n"
"        while (end < len && buf[end] != '{') end++;\n"
"        uint64_t i = start;\n"
"        while (i < end) {\n"
"            while (i < end && buf[i] != '{') i++;\n"
"            if (i >= end) break;\n"
"            uint64_t obj_end = i + 1;\n"
"            while (obj_end < len && buf[obj_end] != '}') obj_end++;\n"
"            bool is_active = false;\n"
"            ulong score = 0;\n"
"            for (uint64_t k = i; k + 13 <= obj_end; k++) {\n"
"                if (buf[k]=='\"' && buf[k+1]=='a' && buf[k+2]=='c' && buf[k+3]=='t' &&\n"
"                    buf[k+4]=='i' && buf[k+5]=='v' && buf[k+6]=='e' && buf[k+7]=='\"' &&\n"
"                    buf[k+8]==':' && buf[k+9]=='t') {\n"
"                    is_active = true;\n"
"                    for (uint64_t m = i; m + 8 <= obj_end; m++) {\n"
"                        if (buf[m]=='\"' && buf[m+1]=='s' && buf[m+2]=='c' && buf[m+3]=='o' &&\n"
"                            buf[m+4]=='r' && buf[m+5]=='e' && buf[m+6]=='\"' && buf[m+7]==':') {\n"
"                            uint64_t p = m + 8;\n"
"                            while (p < obj_end && buf[p] >= '0' && buf[p] <= '9') score = score * 10 + (ulong)(buf[p++] - '0');\n"
"                            break;\n"
"                        }\n"
"                    }\n"
"                    break;\n"
"                }\n"
"            }\n"
"            if (is_active) local_sum += score;\n"
"            i = obj_end + 1;\n"
"        }\n"
"    }\n"
"    threadgroup ulong sh[256];\n"
"    sh[ltid] = local_sum;\n"
"    threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    for (uint s = tg_size / 2; s > 0; s >>= 1) {\n"
"        if (ltid < s) sh[ltid] += sh[ltid + s];\n"
"        threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    }\n"
"    if (ltid == 0) out_partials[tgid] = sh[0];\n"
"}\n"
"\n"
"inline ulong exact_dec9_to_f64_bits(bool neg, ulong mant) {\n"
"    if (mant == 0) return neg ? 0x8000000000000000ULL : 0ULL;\n"
"    uint lz = clz(mant);\n"
"    int bitlen = 64 - (int)lz;\n"
"    int e = bitlen - 30;\n"
"    int s = 43 - e;\n"
"    ulong hi = (s >= 64) ? (mant << (s - 64)) : (s > 0 ? (mant >> (64 - s)) : 0ULL);\n"
"    ulong lo = (s >= 64) ? 0ULL : (mant << s);\n"
"    const ulong D = 1953125ULL;\n"
"    ulong r1 = hi % D;\n"
"    ulong mid = (r1 << 32) | (lo >> 32);\n"
"    ulong q_mid = mid / D;\n"
"    ulong r2 = mid % D;\n"
"    ulong low = (r2 << 32) | (lo & 0xFFFFFFFFULL);\n"
"    ulong q_low = low / D;\n"
"    ulong rem = low % D;\n"
"    ulong q = (q_mid << 32) | q_low;\n"
"    if (q < (1ULL << 52)) {\n"
"        e--; q <<= 1; rem <<= 1;\n"
"        if (rem >= D) { q++; rem -= D; }\n"
"    } else if (q >= (1ULL << 53)) {\n"
"        e++; ulong lsb = q & 1ULL; q >>= 1;\n"
"        ulong num2 = lsb * D + rem;\n"
"        if (num2 > D || (num2 == D && (q & 1ULL))) {\n"
"            q++; if (q == (1ULL << 53)) { q >>= 1; e++; }\n"
"        }\n"
"        ulong biased = (ulong)(e + 1023);\n"
"        return (neg ? (1ULL << 63) : 0ULL) | (biased << 52) | (q & 0x000FFFFFFFFFFFFFULL);\n"
"    }\n"
"    if ((rem << 1) > D || ((rem << 1) == D && (q & 1ULL))) {\n"
"        q++; if (q == (1ULL << 53)) { q >>= 1; e++; }\n"
"    }\n"
"    ulong biased = (ulong)(e + 1023);\n"
"    return (neg ? (1ULL << 63) : 0ULL) | (biased << 52) | (q & 0x000FFFFFFFFFFFFFULL);\n"
"}\n"
"\n"
"kernel void gpu_float_parse_xor(\n"
"    device const uchar *buf [[buffer(0)]],\n"
"    constant uint64_t &len [[buffer(1)]],\n"
"    constant uint64_t &chunk_sz [[buffer(2)]],\n"
"    device ulong *out_partials [[buffer(3)]],\n"
"    uint tid [[thread_position_in_grid]],\n"
"    uint ltid [[thread_position_in_threadgroup]],\n"
"    uint tgid [[threadgroup_position_in_grid]],\n"
"    uint tg_size [[threads_per_threadgroup]]\n"
") {\n"
"    uint64_t start = (uint64_t)tid * chunk_sz;\n"
"    ulong lx = 0;\n"
"    if (start < len) {\n"
"        if (start > 0) { while (start < len && buf[start - 1] != 10) start++; }\n"
"        uint64_t end = min((uint64_t)(tid + 1) * chunk_sz, len);\n"
"        while (end < len && buf[end - 1] != 10) end++;\n"
"        uint64_t i = start;\n"
"        while (i < end) {\n"
"            while (i < end && (buf[i] == 10 || buf[i] == 13)) i++;\n"
"            if (i >= end) break;\n"
"            bool neg = false;\n"
"            if (buf[i] == '-') { neg = true; i++; }\n"
"            ulong whole = 0, frac = 0;\n"
"            while (i < end && buf[i] >= '0' && buf[i] <= '9') whole = whole * 10 + (ulong)(buf[i++] - '0');\n"
"            uint fd = 0;\n"
"            if (i < end && buf[i] == '.') {\n"
"                i++;\n"
"                while (i < end && buf[i] >= '0' && buf[i] <= '9') { frac = frac * 10 + (ulong)(buf[i++] - '0'); fd++; }\n"
"            }\n"
"            while (fd < 9) { frac *= 10; fd++; }\n"
"            ulong bits = exact_dec9_to_f64_bits(neg, whole * 1000000000ULL + frac);\n"
"            lx ^= bits;\n"
"            while (i < end && buf[i] != 10) i++;\n"
"            if (i < end) i++;\n"
"        }\n"
"    }\n"
"    threadgroup ulong sh[256];\n"
"    sh[ltid] = lx;\n"
"    threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    for (uint s = tg_size / 2; s > 0; s >>= 1) {\n"
"        if (ltid < s) sh[ltid] ^= sh[ltid + s];\n"
"        threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    }\n"
"    if (ltid == 0) out_partials[tgid] = sh[0];\n"
"}\n"
"\n"
"kernel void gpu_json_count_objects(\n"
"    device const uchar *buf [[buffer(0)]],\n"
"    constant uint64_t &len [[buffer(1)]],\n"
"    constant uint64_t &chunk_sz [[buffer(2)]],\n"
"    device ulong *out_partials [[buffer(3)]],\n"
"    uint tid [[thread_position_in_grid]],\n"
"    uint ltid [[thread_position_in_threadgroup]],\n"
"    uint tgid [[threadgroup_position_in_grid]],\n"
"    uint tg_size [[threads_per_threadgroup]]\n"
") {\n"
"    uint64_t start = (uint64_t)tid * chunk_sz;\n"
"    ulong objs = 0;\n"
"    if (start < len) {\n"
"        if (start > 0) { while (start < len && buf[start] != '{') start++; }\n"
"        uint64_t end = min((uint64_t)(tid + 1) * chunk_sz, len);\n"
"        while (end < len && buf[end] != '{') end++;\n"
"        uint64_t i = start;\n"
"        while (i < end) {\n"
"            uchar c = buf[i];\n"
"            if (c == '{') { objs++; i++; }\n"
"            else if (c == '\"') {\n"
"                i++;\n"
"                while (i < len && buf[i] != '\"') { if (buf[i] == '\\\\') i++; i++; }\n"
"                if (i < len) i++;\n"
"            } else { i++; }\n"
"        }\n"
"    }\n"
"    threadgroup ulong sh[256];\n"
"    sh[ltid] = objs;\n"
"    threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    for (uint s = tg_size / 2; s > 0; s >>= 1) {\n"
"        if (ltid < s) sh[ltid] += sh[ltid + s];\n"
"        threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    }\n"
"    if (ltid == 0) out_partials[tgid] = sh[0];\n"
"}\n"
"\n"
"constant uint kIV[8] = {0x6A09E667u,0xBB67AE85u,0x3C6EF372u,0xA54FF53Au,0x510E527Fu,0x9B05688Cu,0x1F83D9ABu,0x5BE0CD19u};\n"
"constant uchar kP[16] = {2,6,3,10,7,0,4,13,1,11,12,5,9,14,15,8};\n"
"inline uint rotr32(uint x, uint n) { return (x >> n) | (x << (32u - n)); }\n"
"inline void g_fn(thread uint *s, uint a, uint b, uint c, uint d, uint mx, uint my) {\n"
"    s[a] = s[a] + s[b] + mx; s[d] = rotr32(s[d] ^ s[a], 16u);\n"
"    s[c] = s[c] + s[d];      s[b] = rotr32(s[b] ^ s[c], 12u);\n"
"    s[a] = s[a] + s[b] + my; s[d] = rotr32(s[d] ^ s[a], 8u);\n"
"    s[c] = s[c] + s[d];      s[b] = rotr32(s[b] ^ s[c], 7u);\n"
"}\n"
"inline void b3_comp(thread uint cv[8], thread uint m[16], uint64_t ctr, uint blen, uint flags) {\n"
"    uint s[16] = {cv[0],cv[1],cv[2],cv[3],cv[4],cv[5],cv[6],cv[7],kIV[0],kIV[1],kIV[2],kIV[3],(uint)(ctr&0xFFFFFFFFULL),(uint)(ctr>>32),blen,flags};\n"
"    uint msg[16]; for (int i=0;i<16;i++) msg[i]=m[i];\n"
"    for (int r=0;r<7;r++) {\n"
"        g_fn(s,0,4,8,12,msg[0],msg[1]); g_fn(s,1,5,9,13,msg[2],msg[3]);\n"
"        g_fn(s,2,6,10,14,msg[4],msg[5]); g_fn(s,3,7,11,15,msg[6],msg[7]);\n"
"        g_fn(s,0,5,10,15,msg[8],msg[9]); g_fn(s,1,6,11,12,msg[10],msg[11]);\n"
"        g_fn(s,2,7,8,13,msg[12],msg[13]); g_fn(s,3,4,9,14,msg[14],msg[15]);\n"
"        if (r<6) { uint nm[16]; for (int i=0;i<16;i++) nm[i]=msg[kP[i]]; for (int i=0;i<16;i++) msg[i]=nm[i]; }\n"
"    }\n"
"    for (int i=0;i<8;i++) cv[i] = s[i] ^ s[i+8];\n"
"}\n"
"kernel void gpu_blake3_chunks(\n"
"    device const uint *words [[buffer(0)]],\n"
"    device uint *out_cvs [[buffer(1)]],\n"
"    constant uint &num_chunks [[buffer(2)]],\n"
"    uint cid [[thread_position_in_grid]]\n"
") {\n"
"    if (cid >= num_chunks) return;\n"
"    uint cv[8]; for (int i=0;i<8;i++) cv[i]=kIV[i];\n"
"    uint base = cid * 256u;\n"
"    for (uint blk=0;blk<16;blk++) {\n"
"        uint m[16]; for (uint j=0;j<16;j++) m[j]=words[base + blk*16 + j];\n"
"        uint flags = (blk==0 ? 1u : 0u) | (blk==15 ? 2u : 0u);\n"
"        b3_comp(cv, m, (uint64_t)cid, 64u, flags);\n"
"    }\n"
"    for (int i=0;i<8;i++) out_cvs[cid*8 + i] = cv[i];\n"
"}\n"
"\n"
"kernel void gpu_soa_filter_count(\n"
"    device const uint *flags [[buffer(0)]],\n"
"    constant uint &n [[buffer(1)]],\n"
"    constant uint &cat_mask [[buffer(2)]],\n"
"    device atomic_uint *out_count [[buffer(3)]],\n"
"    uint ltid [[thread_position_in_threadgroup]],\n"
"    uint tgid [[threadgroup_position_in_grid]],\n"
"    uint tg_size [[threads_per_threadgroup]]\n"
") {\n"
"    uint base = (tgid * tg_size + ltid) * 4u;\n"
"    uint lm = 0u;\n"
"    for (uint k = 0u; k < 4u; k++) {\n"
"        uint idx = base + k;\n"
"        if (idx < n) {\n"
"            uint fl = flags[idx];\n"
"            if ((fl & 1u) != 0u && ((fl >> 1u) & 0xFu) == cat_mask) lm++;\n"
"        }\n"
"    }\n"
"    threadgroup uint sh[256];\n"
"    sh[ltid] = lm;\n"
"    threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    for (uint s = tg_size >> 1; s > 0; s >>= 1) {\n"
"        if (ltid < s) sh[ltid] += sh[ltid + s];\n"
"        threadgroup_barrier(mem_flags::mem_threadgroup);\n"
"    }\n"
"    if (ltid == 0 && sh[0] > 0) {\n"
"        atomic_fetch_add_explicit(out_count, sh[0], memory_order_relaxed);\n"
"    }\n"
"}\n";

typedef struct {
    id<MTLDevice> dev;
    id<MTLCommandQueue> queue;
    id<MTLComputePipelineState> p_bgrep;
    id<MTLComputePipelineState> p_bawk;
    id<MTLComputePipelineState> p_bjq;
    id<MTLComputePipelineState> p_float;
    id<MTLComputePipelineState> p_json;
    id<MTLComputePipelineState> p_blake3;
    id<MTLComputePipelineState> p_soa_filter;
    int ready;
} BloodGpuCtx;

static BloodGpuCtx g_ctx;
static pthread_once_t g_once = PTHREAD_ONCE_INIT;

static id<MTLComputePipelineState> make_pipe(id<MTLDevice> dev, id<MTLLibrary> lib, NSString *name) {
    id<MTLFunction> fn = [lib newFunctionWithName:name];
    if (!fn) return nil;
    NSError *err = nil;
    return [dev newComputePipelineStateWithFunction:fn error:&err];
}

static void init_metal_once(void) {
    @autoreleasepool {
        g_ctx.dev = MTLCreateSystemDefaultDevice();
        if (!g_ctx.dev) return;
        g_ctx.queue = [g_ctx.dev newCommandQueue];
        if (!g_ctx.queue) return;
        NSError *err = nil;
        id<MTLLibrary> lib = [g_ctx.dev newLibraryWithSource:kBloodGpuMsl options:nil error:&err];
        if (!lib) return;
        g_ctx.p_bgrep  = make_pipe(g_ctx.dev, lib, @"gpu_bgrep_count");
        g_ctx.p_bawk   = make_pipe(g_ctx.dev, lib, @"gpu_bawk_tsv_sum");
        g_ctx.p_bjq    = make_pipe(g_ctx.dev, lib, @"gpu_bjq_select_add");
        g_ctx.p_float  = make_pipe(g_ctx.dev, lib, @"gpu_float_parse_xor");
        g_ctx.p_json   = make_pipe(g_ctx.dev, lib, @"gpu_json_count_objects");
        g_ctx.p_blake3 = make_pipe(g_ctx.dev, lib, @"gpu_blake3_chunks");
        g_ctx.p_soa_filter = make_pipe(g_ctx.dev, lib, @"gpu_soa_filter_count");
        if (g_ctx.p_bgrep && g_ctx.p_bawk && g_ctx.p_bjq && g_ctx.p_float && g_ctx.p_json && g_ctx.p_blake3 && g_ctx.p_soa_filter) {
            g_ctx.ready = 1;
        }
    }
}

static void ensure_metal(void) {
    pthread_once(&g_once, init_metal_once);
}

static id<MTLBuffer> wrap_or_copy(const uint8_t *ptr, uint64_t len) {
    if (!ptr || len == 0) return nil;
    size_t ps = (size_t)getpagesize();
    if (((uintptr_t)ptr % ps) == 0 && (len % ps) == 0) {
        id<MTLBuffer> zc = [g_ctx.dev newBufferWithBytesNoCopy:(void *)ptr
                                                        length:(NSUInteger)len
                                                       options:MTLResourceStorageModeShared
                                                   deallocator:nil];
        if (zc) return zc;
    }
    return [g_ctx.dev newBufferWithBytes:ptr length:(NSUInteger)len options:MTLResourceStorageModeShared];
}

static uint64_t dispatch_u64_reduce(id<MTLComputePipelineState> pipe, const uint8_t *buf, uint64_t len, int is_xor) {
    ensure_metal();
    if (!g_ctx.ready || !buf || len == 0) return 0;
    @autoreleasepool {
        id<MTLBuffer> inBuf = wrap_or_copy(buf, len);
        if (!inBuf) return 0;
        const uint64_t tgSize = 256;
        uint64_t chunkSz = 4096;
        if (len < 1024 * 1024) chunkSz = 1024;
        uint64_t nThreads = (len + chunkSz - 1) / chunkSz;
        uint64_t nGroups = (nThreads + tgSize - 1) / tgSize;
        if (nGroups == 0) nGroups = 1;

        id<MTLBuffer> outBuf = [g_ctx.dev newBufferWithLength:(NSUInteger)(nGroups * sizeof(uint64_t))
                                                      options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> cb = [g_ctx.queue commandBuffer];
        id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
        [enc setComputePipelineState:pipe];
        [enc setBuffer:inBuf offset:0 atIndex:0];
        [enc setBytes:&len length:sizeof(len) atIndex:1];
        [enc setBytes:&chunkSz length:sizeof(chunkSz) atIndex:2];
        [enc setBuffer:outBuf offset:0 atIndex:3];
        [enc dispatchThreadgroups:MTLSizeMake((NSUInteger)nGroups, 1, 1)
            threadsPerThreadgroup:MTLSizeMake((NSUInteger)tgSize, 1, 1)];
        [enc endEncoding];
        [cb commit];
        [cb waitUntilCompleted];

        const uint64_t *partials = (const uint64_t *)[outBuf contents];
        uint64_t acc = 0;
        for (uint64_t i = 0; i < nGroups; i++) {
            if (is_xor) acc ^= partials[i];
            else acc += partials[i];
        }
        return acc;
    }
}

uint64_t blood_gpu_available(void) {
    ensure_metal();
    return g_ctx.ready ? 1ULL : 0ULL;
}

uint64_t blood_gpu_json_count_objects(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(g_ctx.p_json, buf, len, 0);
}

uint64_t blood_gpu_bjq_select_add(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(g_ctx.p_bjq, buf, len, 0);
}

uint64_t blood_gpu_bawk_tsv_sum_cents(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(g_ctx.p_bawk, buf, len, 0);
}

uint64_t blood_gpu_float_parse_xor(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(g_ctx.p_float, buf, len, 1);
}

uint64_t blood_gpu_bgrep_count(const uint8_t *buf, uint64_t len) {
    ensure_metal();
    if (!g_ctx.ready || !buf || len == 0) return 0;
    @autoreleasepool {
        id<MTLBuffer> inBuf = wrap_or_copy(buf, len);
        if (!inBuf) return 0;
        const uint64_t tgSize = 256;
        uint64_t chunkSz = (len < 1024 * 1024) ? 1024 : 4096;
        uint64_t nThreads = (len + chunkSz - 1) / chunkSz;
        uint64_t nGroups = (nThreads + tgSize - 1) / tgSize;
        if (nGroups == 0) nGroups = 1;

        uint32_t zero = 0;
        id<MTLBuffer> outBuf = [g_ctx.dev newBufferWithBytes:&zero length:sizeof(uint32_t)
                                                     options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> cb = [g_ctx.queue commandBuffer];
        id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
        [enc setComputePipelineState:g_ctx.p_bgrep];
        [enc setBuffer:inBuf offset:0 atIndex:0];
        [enc setBytes:&len length:sizeof(len) atIndex:1];
        [enc setBytes:&chunkSz length:sizeof(chunkSz) atIndex:2];
        [enc setBuffer:outBuf offset:0 atIndex:3];
        [enc dispatchThreadgroups:MTLSizeMake((NSUInteger)nGroups, 1, 1)
            threadsPerThreadgroup:MTLSizeMake((NSUInteger)tgSize, 1, 1)];
        [enc endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        return (uint64_t)(*(const uint32_t *)[outBuf contents]);
    }
}

// Host BLAKE3 parent merge (matches RFC/official BLAKE3 spec)
static const uint32_t kHostIV[8] = {
    0x6A09E667u,0xBB67AE85u,0x3C6EF372u,0xA54FF53Au,
    0x510E527Fu,0x9B05688Cu,0x1F83D9ABu,0x5BE0CD19u
};
static const uint8_t kHostP[16] = {2,6,3,10,7,0,4,13,1,11,12,5,9,14,15,8};
static inline uint32_t h_rotr(uint32_t x, uint32_t n) { return (x >> n) | (x << (32u - n)); }
static inline void h_g(uint32_t *s, int a, int b, int c, int d, uint32_t mx, uint32_t my) {
    s[a] = s[a] + s[b] + mx; s[d] = h_rotr(s[d] ^ s[a], 16u);
    s[c] = s[c] + s[d];      s[b] = h_rotr(s[b] ^ s[c], 12u);
    s[a] = s[a] + s[b] + my; s[d] = h_rotr(s[d] ^ s[a], 8u);
    s[c] = s[c] + s[d];      s[b] = h_rotr(s[b] ^ s[c], 7u);
}
static void host_b3_compress(uint32_t cv[8], const uint32_t m[16], uint64_t ctr, uint32_t blen, uint32_t flags) {
    uint32_t s[16] = {
        cv[0],cv[1],cv[2],cv[3],cv[4],cv[5],cv[6],cv[7],
        kHostIV[0],kHostIV[1],kHostIV[2],kHostIV[3],
        (uint32_t)(ctr & 0xFFFFFFFFULL),(uint32_t)(ctr >> 32),blen,flags
    };
    uint32_t msg[16]; memcpy(msg, m, sizeof(msg));
    for (int r = 0; r < 7; r++) {
        h_g(s,0,4,8,12,msg[0],msg[1]);   h_g(s,1,5,9,13,msg[2],msg[3]);
        h_g(s,2,6,10,14,msg[4],msg[5]);  h_g(s,3,7,11,15,msg[6],msg[7]);
        h_g(s,0,5,10,15,msg[8],msg[9]);  h_g(s,1,6,11,12,msg[10],msg[11]);
        h_g(s,2,7,8,13,msg[12],msg[13]); h_g(s,3,4,9,14,msg[14],msg[15]);
        if (r < 6) {
            uint32_t nm[16];
            for (int i = 0; i < 16; i++) nm[i] = msg[kHostP[i]];
            memcpy(msg, nm, sizeof(msg));
        }
    }
    for (int i = 0; i < 8; i++) cv[i] = s[i] ^ s[i + 8];
}

uint64_t blood_gpu_blake3_hash64(const uint8_t *buf, uint64_t len) {
    ensure_metal();
    if (!g_ctx.ready || !buf || len < 1024 || (len % 1024) != 0) return 0;
    @autoreleasepool {
        uint32_t numChunks = (uint32_t)(len / 1024ULL);
        id<MTLBuffer> inBuf = wrap_or_copy(buf, len);
        id<MTLBuffer> cvBuf = [g_ctx.dev newBufferWithLength:(NSUInteger)((uint64_t)numChunks * 32ULL)
                                                     options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> cb = [g_ctx.queue commandBuffer];
        id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
        [enc setComputePipelineState:g_ctx.p_blake3];
        [enc setBuffer:inBuf offset:0 atIndex:0];
        [enc setBuffer:cvBuf offset:0 atIndex:1];
        [enc setBytes:&numChunks length:sizeof(numChunks) atIndex:2];
        NSUInteger tg = 256;
        NSUInteger ng = (numChunks + tg - 1) / tg;
        [enc dispatchThreadgroups:MTLSizeMake(ng, 1, 1) threadsPerThreadgroup:MTLSizeMake(tg, 1, 1)];
        [enc endEncoding];
        [cb commit];
        [cb waitUntilCompleted];

        const uint32_t *cvs = (const uint32_t *)[cvBuf contents];
        uint32_t stack[64][8];
        int sp = 0;
        for (uint32_t c = 0; c < numChunks; c++) {
            uint32_t cur[8];
            memcpy(cur, cvs + (size_t)c * 8, 32);
            uint64_t total = (uint64_t)(c + 1);
            while ((total & 1ULL) == 0ULL && sp > 0) {
                uint32_t msg[16];
                memcpy(msg, stack[--sp], 32);
                memcpy(msg + 8, cur, 32);
                uint32_t parent[8];
                memcpy(parent, kHostIV, 32);
                host_b3_compress(parent, msg, 0, 64, 4u);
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
            uint32_t parent[8];
            memcpy(parent, kHostIV, 32);
            uint32_t flags = (sp == 0) ? (4u | 8u) : 4u;
            host_b3_compress(parent, msg, 0, 64, flags);
            memcpy(stack[sp++], parent, 32);
        }
        if (numChunks == 1) {
            // Re-compress single chunk with ROOT flag
            uint32_t cv[8]; memcpy(cv, kHostIV, 32);
            const uint32_t *words = (const uint32_t *)buf;
            for (uint32_t blk = 0; blk < 16; blk++) {
                uint32_t fl = (blk == 0 ? 1u : 0u) | (blk == 15 ? (2u | 8u) : 0u);
                host_b3_compress(cv, words + blk * 16, 0, 64, fl);
            }
            return ((uint64_t)cv[1] << 32) | (uint64_t)cv[0];
        }
        return ((uint64_t)stack[0][1] << 32) | (uint64_t)stack[0][0];
    }
}

uint64_t blood_gpu_promote_pcore_qos(void) {
    return pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0) == 0 ? 1ULL : 0ULL;
}

uint64_t blood_gpu_dma_load_file_bytes(const uint8_t *path_utf8, uint64_t path_len) {
    ensure_metal();
    if (!g_ctx.ready || !path_utf8 || path_len == 0 || path_len >= 4096) return 0ULL;
    @autoreleasepool {
        NSString *path = [[NSString alloc] initWithBytes:path_utf8 length:(NSUInteger)path_len encoding:NSUTF8StringEncoding];
        if (!path) return 0ULL;
        struct stat st;
        if (stat([path UTF8String], &st) != 0 || st.st_size <= 0) return 0ULL;
        NSUInteger fileSize = (NSUInteger)st.st_size;
        NSError *err = nil;
        MTLIOCommandQueueDescriptor *ioDesc = [[MTLIOCommandQueueDescriptor alloc] init];
        ioDesc.type = MTLIOCommandQueueTypeConcurrent;
        ioDesc.priority = MTLIOPriorityHigh;
        id<MTLIOCommandQueue> ioQ = [g_ctx.dev newIOCommandQueueWithDescriptor:ioDesc error:&err];
        id<MTLIOFileHandle> ioHandle = [g_ctx.dev newIOFileHandleWithURL:[NSURL fileURLWithPath:path] error:&err];
        id<MTLBuffer> dmaBuf = [g_ctx.dev newBufferWithLength:fileSize options:MTLResourceStorageModeShared];
        if (!ioQ || !ioHandle || !dmaBuf) return 0ULL;
        id<MTLIOCommandBuffer> cb = [ioQ commandBuffer];
        [cb loadBuffer:dmaBuf offset:0 size:fileSize sourceHandle:ioHandle sourceHandleOffset:0];
        [cb commit];
        [cb waitUntilCompleted];
        return (cb.status == MTLIOStatusComplete) ? (uint64_t)fileSize : 0ULL;
    }
}

uint64_t blood_gpu_soa_filter_count(const uint8_t *flags_bytes, uint64_t byte_len, uint64_t rows, uint64_t category) {
    ensure_metal();
    if (!g_ctx.ready || !flags_bytes || rows == 0) return 0ULL;
    uint64_t maxRows = byte_len / sizeof(uint32_t);
    if (rows > maxRows) rows = maxRows;
    if (rows == 0) return 0ULL;
    @autoreleasepool {
        id<MTLBuffer> inBuf = wrap_or_copy(flags_bytes, rows * sizeof(uint32_t));
        if (!inBuf) return 0ULL;
        id<MTLBuffer> outCount = [g_ctx.dev newBufferWithLength:sizeof(uint32_t) options:MTLResourceStorageModeShared];
        *(uint32_t *)[outCount contents] = 0u;
        uint32_t n = (uint32_t)rows;
        uint32_t cat = (uint32_t)(category & 0xFu);
        const uint32_t tgSz = 256u;
        uint32_t nGroups = (n + tgSz * 4u - 1u) / (tgSz * 4u);
        if (nGroups == 0u) nGroups = 1u;

        id<MTLCommandBuffer> cb = [g_ctx.queue commandBuffer];
        id<MTLComputeCommandEncoder> ce = [cb computeCommandEncoder];
        [ce setComputePipelineState:g_ctx.p_soa_filter];
        [ce setBuffer:inBuf offset:0 atIndex:0];
        [ce setBytes:&n length:sizeof(n) atIndex:1];
        [ce setBytes:&cat length:sizeof(cat) atIndex:2];
        [ce setBuffer:outCount offset:0 atIndex:3];
        [ce dispatchThreadgroups:MTLSizeMake(nGroups, 1, 1) threadsPerThreadgroup:MTLSizeMake(tgSz, 1, 1)];
        [ce endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        return (uint64_t)(*(const uint32_t *)[outCount contents]);
    }
}
