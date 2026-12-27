// Drop-in NVIDIA CUDA compute engine for stock Blood 0.0.24 (`use_gpu` FFI).
// Build shared library (auto-loaded by `blood_gpu_cpu.c` at runtime on Linux/Windows):
//   nvcc -O3 -arch=native --shared -Xcompiler -fPIC blood_gpu_cuda.cu -o libblood_gpu_cuda.so
// Optional GPUDirect Storage (Linux + libcufile): add -DBLOOD_USE_GDS -lcufile
#include <cuda_runtime.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#ifdef BLOOD_USE_GDS
#include <cufile.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>
#endif

#if defined(_WIN32)
#define BLOOD_EXPORT __declspec(dllexport)
#else
#define BLOOD_EXPORT __attribute__((visibility("default")))
#endif

namespace {

constexpr uint32_t kBlockThreads = 256u;

__device__ __forceinline__ uint64_t min_u64(uint64_t a, uint64_t b) { return a < b ? a : b; }

__device__ __forceinline__ uint32_t warp_reduce_sum_u32(uint32_t v) {
    for (int off = 16; off > 0; off >>= 1) v += __shfl_down_sync(0xFFFFFFFFu, v, off);
    return v;
}

__device__ __forceinline__ uint64_t block_reduce_u64(uint64_t val, int is_xor) {
    __shared__ uint64_t sh[kBlockThreads];
    uint32_t ltid = threadIdx.x;
    sh[ltid] = val;
    __syncthreads();
    for (uint32_t s = blockDim.x >> 1; s > 0; s >>= 1) {
        if (ltid < s) {
            if (is_xor) sh[ltid] ^= sh[ltid + s];
            else sh[ltid] += sh[ltid + s];
        }
        __syncthreads();
    }
    return sh[0];
}

__global__ void gpu_bgrep_count_kernel(const uint8_t *buf, uint64_t len, uint64_t chunk_sz, uint32_t *out_count) {
    uint64_t tid = (uint64_t)blockIdx.x * blockDim.x + threadIdx.x;
    uint64_t start = tid * chunk_sz;
    uint32_t local_hits = 0;
    if (start < len) {
        if (start > 0) { while (start < len && buf[start - 1] != 10) start++; }
        uint64_t end = min_u64((tid + 1) * chunk_sz, len);
        while (end < len && buf[end - 1] != 10) end++;
        uint64_t i = start;
        while (i < end) {
            uint64_t ls = i;
            while (i < end && buf[i] != 10) i++;
            uint64_t le = i;
            if (i < end) i++;
            bool found_err = false;
            uint64_t p = ls;
            for (uint64_t k = ls; k + 5 <= le; k++) {
                if (buf[k]=='E' && buf[k+1]=='R' && buf[k+2]=='R' && buf[k+3]=='O' && buf[k+4]=='R') {
                    found_err = true; p = k + 5; break;
                }
            }
            if (found_err) {
                for (uint64_t k = p; k + 22 <= le; k++) {
                    if (buf[k]=='t' && buf[k+1]=='i' && buf[k+2]=='m' && buf[k+3]=='e' &&
                        buf[k+4]=='o' && buf[k+5]=='u' && buf[k+6]=='t' && buf[k+7]=='_' &&
                        buf[k+8]=='a' && buf[k+9]=='f' && buf[k+10]=='t' && buf[k+11]=='e' &&
                        buf[k+12]=='r' && buf[k+13]=='_' && buf[k+14]=='u' && buf[k+15]=='p' &&
                        buf[k+16]=='s' && buf[k+17]=='t' && buf[k+18]=='r' && buf[k+19]=='e' &&
                        buf[k+20]=='a' && buf[k+21]=='m') {
                        local_hits++; break;
                    }
                }
            }
        }
    }
    uint32_t lane = threadIdx.x & 31u;
    uint32_t warp = threadIdx.x >> 5;
    uint32_t wsum = warp_reduce_sum_u32(local_hits);
    __shared__ uint32_t sh[8];
    if (lane == 0) sh[warp] = wsum;
    __syncthreads();
    if (warp == 0) {
        uint32_t bsum = (lane < (blockDim.x >> 5)) ? sh[lane] : 0u;
        bsum = warp_reduce_sum_u32(bsum);
        if (lane == 0 && bsum > 0u) atomicAdd(out_count, bsum);
    }
}

__global__ void gpu_bawk_tsv_sum_kernel(const uint8_t *buf, uint64_t len, uint64_t chunk_sz, uint64_t *out_partials) {
    uint64_t tid = (uint64_t)blockIdx.x * blockDim.x + threadIdx.x;
    uint64_t start = tid * chunk_sz;
    uint64_t local_cents = 0;
    if (start < len) {
        if (start > 0) { while (start < len && buf[start - 1] != 10) start++; }
        uint64_t end = min_u64((tid + 1) * chunk_sz, len);
        while (end < len && buf[end - 1] != 10) end++;
        uint64_t i = start;
        while (i < end) {
            int tabs = 0;
            while (i < end && tabs < 3) {
                uint8_t c = buf[i++];
                if (c == 9) tabs++;
                else if (c == 10) { tabs = -1; break; }
            }
            if (tabs == 3) {
                uint64_t whole = 0, frac = 0;
                while (i < end && buf[i] >= '0' && buf[i] <= '9') whole = whole * 10 + (uint64_t)(buf[i++] - '0');
                if (i < end && buf[i] == '.') {
                    i++; uint32_t fd = 0;
                    while (i < end && buf[i] >= '0' && buf[i] <= '9' && fd < 2) { frac = frac * 10 + (uint64_t)(buf[i++] - '0'); fd++; }
                    if (fd == 1) frac *= 10;
                }
                local_cents += whole * 100 + frac;
                while (i < end && buf[i] != 10) i++;
                if (i < end) i++;
            }
        }
    }
    uint64_t sum = block_reduce_u64(local_cents, 0);
    if (threadIdx.x == 0) out_partials[blockIdx.x] = sum;
}

__global__ void gpu_bjq_select_add_kernel(const uint8_t *buf, uint64_t len, uint64_t chunk_sz, uint64_t *out_partials) {
    uint64_t tid = (uint64_t)blockIdx.x * blockDim.x + threadIdx.x;
    uint64_t start = tid * chunk_sz;
    uint64_t local_sum = 0;
    if (start < len) {
        if (start > 0) { while (start < len && buf[start] != '{') start++; }
        uint64_t end = min_u64((tid + 1) * chunk_sz, len);
        while (end < len && buf[end] != '{') end++;
        uint64_t i = start;
        while (i < end) {
            while (i < end && buf[i] != '{') i++;
            if (i >= end) break;
            uint64_t obj_end = i + 1;
            while (obj_end < len && buf[obj_end] != '}') obj_end++;
            bool is_active = false;
            uint64_t score = 0;
            for (uint64_t k = i; k + 13 <= obj_end; k++) {
                if (buf[k]=='"' && buf[k+1]=='a' && buf[k+2]=='c' && buf[k+3]=='t' &&
                    buf[k+4]=='i' && buf[k+5]=='v' && buf[k+6]=='e' && buf[k+7]=='"' &&
                    buf[k+8]==':' && buf[k+9]=='t') {
                    is_active = true;
                    for (uint64_t m = i; m + 8 <= obj_end; m++) {
                        if (buf[m]=='"' && buf[m+1]=='s' && buf[m+2]=='c' && buf[m+3]=='o' &&
                            buf[m+4]=='r' && buf[m+5]=='e' && buf[m+6]=='"' && buf[m+7]==':') {
                            uint64_t p = m + 8;
                            while (p < obj_end && buf[p] >= '0' && buf[p] <= '9') score = score * 10 + (uint64_t)(buf[p++] - '0');
                            break;
                        }
                    }
                    break;
                }
            }
            if (is_active) local_sum += score;
            i = obj_end + 1;
        }
    }
    uint64_t sum = block_reduce_u64(local_sum, 0);
    if (threadIdx.x == 0) out_partials[blockIdx.x] = sum;
}

__device__ __forceinline__ uint64_t exact_dec9_to_f64_bits(bool neg, uint64_t mant) {
    if (mant == 0) return neg ? 0x8000000000000000ULL : 0ULL;
    int lz = __clzll((long long)mant);
    int bitlen = 64 - lz;
    int e = bitlen - 30;
    int s = 43 - e;
    uint64_t hi = (s >= 64) ? (mant << (s - 64)) : (s > 0 ? (mant >> (64 - s)) : 0ULL);
    uint64_t lo = (s >= 64) ? 0ULL : (mant << s);
    constexpr uint64_t D = 1953125ULL;
    uint64_t r1 = hi % D;
    uint64_t mid = (r1 << 32) | (lo >> 32);
    uint64_t q_mid = mid / D;
    uint64_t r2 = mid % D;
    uint64_t low = (r2 << 32) | (lo & 0xFFFFFFFFULL);
    uint64_t q_low = low / D;
    uint64_t rem = low % D;
    uint64_t q = (q_mid << 32) | q_low;
    if (q < (1ULL << 52)) {
        e--; q <<= 1; rem <<= 1;
        if (rem >= D) { q++; rem -= D; }
    } else if (q >= (1ULL << 53)) {
        e++; uint64_t lsb = q & 1ULL; q >>= 1;
        uint64_t num2 = lsb * D + rem;
        if (num2 > D || (num2 == D && (q & 1ULL))) {
            q++; if (q == (1ULL << 53)) { q >>= 1; e++; }
        }
        uint64_t biased = (uint64_t)(e + 1023);
        return (neg ? (1ULL << 63) : 0ULL) | (biased << 52) | (q & 0x000FFFFFFFFFFFFFULL);
    }
    if ((rem << 1) > D || ((rem << 1) == D && (q & 1ULL))) {
        q++; if (q == (1ULL << 53)) { q >>= 1; e++; }
    }
    uint64_t biased = (uint64_t)(e + 1023);
    return (neg ? (1ULL << 63) : 0ULL) | (biased << 52) | (q & 0x000FFFFFFFFFFFFFULL);
}

__global__ void gpu_float_parse_xor_kernel(const uint8_t *buf, uint64_t len, uint64_t chunk_sz, uint64_t *out_partials) {
    uint64_t tid = (uint64_t)blockIdx.x * blockDim.x + threadIdx.x;
    uint64_t start = tid * chunk_sz;
    uint64_t lx = 0;
    if (start < len) {
        if (start > 0) { while (start < len && buf[start - 1] != 10) start++; }
        uint64_t end = min_u64((tid + 1) * chunk_sz, len);
        while (end < len && buf[end - 1] != 10) end++;
        uint64_t i = start;
        while (i < end) {
            while (i < end && (buf[i] == 10 || buf[i] == 13)) i++;
            if (i >= end) break;
            bool neg = false;
            if (buf[i] == '-') { neg = true; i++; }
            uint64_t whole = 0, frac = 0;
            while (i < end && buf[i] >= '0' && buf[i] <= '9') whole = whole * 10 + (uint64_t)(buf[i++] - '0');
            uint32_t fd = 0;
            if (i < end && buf[i] == '.') {
                i++;
                while (i < end && buf[i] >= '0' && buf[i] <= '9') { frac = frac * 10 + (uint64_t)(buf[i++] - '0'); fd++; }
            }
            while (fd < 9) { frac *= 10; fd++; }
            lx ^= exact_dec9_to_f64_bits(neg, whole * 1000000000ULL + frac);
            while (i < end && buf[i] != 10) i++;
            if (i < end) i++;
        }
    }
    uint64_t rx = block_reduce_u64(lx, 1);
    if (threadIdx.x == 0) out_partials[blockIdx.x] = rx;
}

__global__ void gpu_json_count_objects_kernel(const uint8_t *buf, uint64_t len, uint64_t chunk_sz, uint64_t *out_partials) {
    uint64_t tid = (uint64_t)blockIdx.x * blockDim.x + threadIdx.x;
    uint64_t start = tid * chunk_sz;
    uint64_t objs = 0;
    if (start < len) {
        if (start > 0) { while (start < len && buf[start] != '{') start++; }
        uint64_t end = min_u64((tid + 1) * chunk_sz, len);
        while (end < len && buf[end] != '{') end++;
        uint64_t i = start;
        while (i < end) {
            uint8_t c = buf[i];
            if (c == '{') { objs++; i++; }
            else if (c == '"') {
                i++;
                while (i < len && buf[i] != '"') { if (buf[i] == '\\') i++; i++; }
                if (i < len) i++;
            } else { i++; }
        }
    }
    uint64_t sum = block_reduce_u64(objs, 0);
    if (threadIdx.x == 0) out_partials[blockIdx.x] = sum;
}

__constant__ uint32_t kDevIV[8] = {
    0x6A09E667u,0xBB67AE85u,0x3C6EF372u,0xA54FF53Au,
    0x510E527Fu,0x9B05688Cu,0x1F83D9ABu,0x5BE0CD19u
};
__constant__ uint8_t kDevP[16] = {2,6,3,10,7,0,4,13,1,11,12,5,9,14,15,8};

__device__ __forceinline__ uint32_t d_rotr32(uint32_t x, uint32_t n) { return (x >> n) | (x << (32u - n)); }
__device__ __forceinline__ void d_g(uint32_t *s, int a, int b, int c, int d, uint32_t mx, uint32_t my) {
    s[a] = s[a] + s[b] + mx; s[d] = d_rotr32(s[d] ^ s[a], 16u);
    s[c] = s[c] + s[d];      s[b] = d_rotr32(s[b] ^ s[c], 12u);
    s[a] = s[a] + s[b] + my; s[d] = d_rotr32(s[d] ^ s[a], 8u);
    s[c] = s[c] + s[d];      s[b] = d_rotr32(s[b] ^ s[c], 7u);
}
__device__ void d_b3_comp(uint32_t cv[8], const uint32_t m[16], uint64_t ctr, uint32_t blen, uint32_t flags) {
    uint32_t s[16] = {
        cv[0],cv[1],cv[2],cv[3],cv[4],cv[5],cv[6],cv[7],
        kDevIV[0],kDevIV[1],kDevIV[2],kDevIV[3],
        (uint32_t)(ctr & 0xFFFFFFFFULL),(uint32_t)(ctr >> 32),blen,flags
    };
    uint32_t msg[16];
    for (int i = 0; i < 16; i++) msg[i] = m[i];
    for (int r = 0; r < 7; r++) {
        d_g(s,0,4,8,12,msg[0],msg[1]);   d_g(s,1,5,9,13,msg[2],msg[3]);
        d_g(s,2,6,10,14,msg[4],msg[5]);  d_g(s,3,7,11,15,msg[6],msg[7]);
        d_g(s,0,5,10,15,msg[8],msg[9]);  d_g(s,1,6,11,12,msg[10],msg[11]);
        d_g(s,2,7,8,13,msg[12],msg[13]); d_g(s,3,4,9,14,msg[14],msg[15]);
        if (r < 6) {
            uint32_t nm[16];
            for (int i = 0; i < 16; i++) nm[i] = msg[kDevP[i]];
            for (int i = 0; i < 16; i++) msg[i] = nm[i];
        }
    }
    for (int i = 0; i < 8; i++) cv[i] = s[i] ^ s[i + 8];
}

__global__ void gpu_blake3_chunks_kernel(const uint32_t *words, uint32_t *out_cvs, uint32_t num_chunks) {
    uint32_t cid = blockIdx.x * blockDim.x + threadIdx.x;
    if (cid >= num_chunks) return;
    uint32_t cv[8];
    for (int i = 0; i < 8; i++) cv[i] = kDevIV[i];
    uint32_t base = cid * 256u;
    for (uint32_t blk = 0; blk < 16u; blk++) {
        uint32_t m[16];
        for (uint32_t j = 0; j < 16u; j++) m[j] = words[base + blk * 16u + j];
        uint32_t flags = (blk == 0u ? 1u : 0u) | (blk == 15u ? 2u : 0u);
        d_b3_comp(cv, m, (uint64_t)cid, 64u, flags);
    }
    for (int i = 0; i < 8; i++) out_cvs[cid * 8u + i] = cv[i];
}

__global__ void gpu_soa_filter_count_kernel(const uint32_t *flags, uint32_t n, uint32_t cat_mask, uint32_t *out_count) {
    uint32_t base = (blockIdx.x * blockDim.x + threadIdx.x) * 4u;
    uint32_t lm = 0u;
    #pragma unroll
    for (uint32_t k = 0u; k < 4u; k++) {
        uint32_t idx = base + k;
        if (idx < n) {
            uint32_t fl = flags[idx];
            if ((fl & 1u) != 0u && ((fl >> 1u) & 0xFu) == cat_mask) lm++;
        }
    }
    uint32_t lane = threadIdx.x & 31u;
    uint32_t warp = threadIdx.x >> 5;
    uint32_t wsum = warp_reduce_sum_u32(lm);
    __shared__ uint32_t sh[8];
    if (lane == 0) sh[warp] = wsum;
    __syncthreads();
    if (warp == 0) {
        uint32_t bsum = (lane < (blockDim.x >> 5)) ? sh[lane] : 0u;
        bsum = warp_reduce_sum_u32(bsum);
        if (lane == 0 && bsum > 0u) atomicAdd(out_count, bsum);
    }
}

struct CudaCtx {
    int initialized = 0;
    int ready = 0;
    cudaStream_t stream = nullptr;
};

static CudaCtx g_cuda;

static int ensure_cuda() {
    if (g_cuda.initialized) return g_cuda.ready;
    g_cuda.initialized = 1;
    int count = 0;
    if (cudaGetDeviceCount(&count) != cudaSuccess || count <= 0) return 0;
    if (cudaSetDevice(0) != cudaSuccess) return 0;
    int least = 0, greatest = 0;
    if (cudaDeviceGetStreamPriorityRange(&least, &greatest) == cudaSuccess) {
        if (cudaStreamCreateWithPriority(&g_cuda.stream, cudaStreamNonBlocking, greatest) != cudaSuccess) {
            cudaStreamCreate(&g_cuda.stream);
        }
    } else {
        cudaStreamCreate(&g_cuda.stream);
    }
    g_cuda.ready = (g_cuda.stream != nullptr) ? 1 : 0;
    return g_cuda.ready;
}

template <typename KernelFn>
static uint64_t dispatch_u64_reduce(KernelFn kernel, const uint8_t *buf, uint64_t len, int is_xor) {
    if (!ensure_cuda() || !buf || len == 0) return 0ULL;
    uint64_t chunk_sz = (len < 1024ULL * 1024ULL) ? 1024ULL : 4096ULL;
    uint64_t n_threads = (len + chunk_sz - 1ULL) / chunk_sz;
    uint32_t n_blocks = (uint32_t)((n_threads + kBlockThreads - 1ULL) / kBlockThreads);
    if (n_blocks == 0u) n_blocks = 1u;

    uint8_t *d_in = nullptr;
    uint64_t *d_out = nullptr;
    if (cudaMalloc(&d_in, (size_t)len) != cudaSuccess) return 0ULL;
    if (cudaMalloc(&d_out, (size_t)n_blocks * sizeof(uint64_t)) != cudaSuccess) {
        cudaFree(d_in);
        return 0ULL;
    }
    cudaMemcpyAsync(d_in, buf, (size_t)len, cudaMemcpyHostToDevice, g_cuda.stream);
    kernel<<<n_blocks, kBlockThreads, 0, g_cuda.stream>>>(d_in, len, chunk_sz, d_out);

    uint64_t *h_out = (uint64_t *)malloc((size_t)n_blocks * sizeof(uint64_t));
    uint64_t acc = 0ULL;
    if (h_out) {
        cudaMemcpyAsync(h_out, d_out, (size_t)n_blocks * sizeof(uint64_t), cudaMemcpyDeviceToHost, g_cuda.stream);
        cudaStreamSynchronize(g_cuda.stream);
        for (uint32_t i = 0; i < n_blocks; i++) {
            if (is_xor) acc ^= h_out[i];
            else acc += h_out[i];
        }
        free(h_out);
    }
    cudaFree(d_out);
    cudaFree(d_in);
    return acc;
}

// Host BLAKE3 parent merge (RFC spec parity)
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

} // namespace

extern "C" {

// Backend IDs: 0 = CPU, 1 = Metal 4, 2 = NVIDIA CUDA, 3 = Vulkan Compute.
BLOOD_EXPORT uint64_t blood_gpu_available(void) {
    return ensure_cuda() ? 2ULL : 0ULL;
}

BLOOD_EXPORT uint64_t blood_gpu_json_count_objects(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(gpu_json_count_objects_kernel, buf, len, 0);
}

BLOOD_EXPORT uint64_t blood_gpu_bjq_select_add(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(gpu_bjq_select_add_kernel, buf, len, 0);
}

BLOOD_EXPORT uint64_t blood_gpu_bawk_tsv_sum_cents(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(gpu_bawk_tsv_sum_kernel, buf, len, 0);
}

BLOOD_EXPORT uint64_t blood_gpu_float_parse_xor(const uint8_t *buf, uint64_t len) {
    return dispatch_u64_reduce(gpu_float_parse_xor_kernel, buf, len, 1);
}

BLOOD_EXPORT uint64_t blood_gpu_bgrep_count(const uint8_t *buf, uint64_t len) {
    if (!ensure_cuda() || !buf || len == 0) return 0ULL;
    uint64_t chunk_sz = (len < 1024ULL * 1024ULL) ? 1024ULL : 4096ULL;
    uint64_t n_threads = (len + chunk_sz - 1ULL) / chunk_sz;
    uint32_t n_blocks = (uint32_t)((n_threads + kBlockThreads - 1ULL) / kBlockThreads);
    if (n_blocks == 0u) n_blocks = 1u;

    uint8_t *d_in = nullptr;
    uint32_t *d_out = nullptr;
    if (cudaMalloc(&d_in, (size_t)len) != cudaSuccess) return 0ULL;
    if (cudaMalloc(&d_out, sizeof(uint32_t)) != cudaSuccess) { cudaFree(d_in); return 0ULL; }
    cudaMemsetAsync(d_out, 0, sizeof(uint32_t), g_cuda.stream);
    cudaMemcpyAsync(d_in, buf, (size_t)len, cudaMemcpyHostToDevice, g_cuda.stream);
    gpu_bgrep_count_kernel<<<n_blocks, kBlockThreads, 0, g_cuda.stream>>>(d_in, len, chunk_sz, d_out);
    uint32_t hits = 0u;
    cudaMemcpyAsync(&hits, d_out, sizeof(uint32_t), cudaMemcpyDeviceToHost, g_cuda.stream);
    cudaStreamSynchronize(g_cuda.stream);
    cudaFree(d_out);
    cudaFree(d_in);
    return (uint64_t)hits;
}

BLOOD_EXPORT uint64_t blood_gpu_blake3_hash64(const uint8_t *buf, uint64_t len) {
    if (!ensure_cuda() || !buf || len < 1024 || (len % 1024) != 0) return 0ULL;
    uint32_t num_chunks = (uint32_t)(len / 1024ULL);
    if (num_chunks == 1u) {
        uint32_t cv[8]; memcpy(cv, kHostIV, 32);
        const uint32_t *words = (const uint32_t *)buf;
        for (uint32_t blk = 0; blk < 16u; blk++) {
            uint32_t fl = (blk == 0u ? 1u : 0u) | (blk == 15u ? (2u | 8u) : 0u);
            host_b3_compress(cv, words + blk * 16u, 0, 64u, fl);
        }
        return ((uint64_t)cv[1] << 32) | (uint64_t)cv[0];
    }

    uint32_t *d_words = nullptr;
    uint32_t *d_cvs = nullptr;
    if (cudaMalloc(&d_words, (size_t)len) != cudaSuccess) return 0ULL;
    if (cudaMalloc(&d_cvs, (size_t)num_chunks * 32u) != cudaSuccess) { cudaFree(d_words); return 0ULL; }
    cudaMemcpyAsync(d_words, buf, (size_t)len, cudaMemcpyHostToDevice, g_cuda.stream);
    uint32_t n_blocks = (num_chunks + kBlockThreads - 1u) / kBlockThreads;
    gpu_blake3_chunks_kernel<<<n_blocks, kBlockThreads, 0, g_cuda.stream>>>(d_words, d_cvs, num_chunks);

    uint32_t *cvs = (uint32_t *)malloc((size_t)num_chunks * 32u);
    uint64_t result = 0ULL;
    if (cvs) {
        cudaMemcpyAsync(cvs, d_cvs, (size_t)num_chunks * 32u, cudaMemcpyDeviceToHost, g_cuda.stream);
        cudaStreamSynchronize(g_cuda.stream);

        uint32_t stack[64][8];
        int sp = 0;
        for (uint32_t c = 0; c < num_chunks; c++) {
            uint32_t cur[8];
            memcpy(cur, cvs + (size_t)c * 8u, 32);
            uint64_t total = (uint64_t)(c + 1u);
            while ((total & 1ULL) == 0ULL && sp > 0) {
                uint32_t msg[16];
                memcpy(msg, stack[--sp], 32);
                memcpy(msg + 8, cur, 32);
                uint32_t parent[8];
                memcpy(parent, kHostIV, 32);
                host_b3_compress(parent, msg, 0, 64u, 4u);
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
            host_b3_compress(parent, msg, 0, 64u, flags);
            memcpy(stack[sp++], parent, 32);
        }
        result = ((uint64_t)stack[0][1] << 32) | (uint64_t)stack[0][0];
        free(cvs);
    }
    cudaFree(d_cvs);
    cudaFree(d_words);
    return result;
}

BLOOD_EXPORT uint64_t blood_gpu_promote_pcore_qos(void) {
    // High-priority CUDA non-blocking stream is configured in ensure_cuda().
    return ensure_cuda() ? 1ULL : 0ULL;
}

BLOOD_EXPORT uint64_t blood_gpu_dma_load_file_bytes(const uint8_t *path_utf8, uint64_t path_len) {
    if (!ensure_cuda() || !path_utf8 || path_len == 0 || path_len >= 4096) return 0ULL;
    char path_buf[4096];
    memcpy(path_buf, path_utf8, (size_t)path_len);
    path_buf[path_len] = '\0';

#ifdef BLOOD_USE_GDS
    // Direct NVMe -> GPU VRAM DMA via NVIDIA GPUDirect Storage (cuFileRead).
    struct stat st;
    if (stat(path_buf, &st) == 0 && st.st_size > 0) {
        size_t fsz = (size_t)st.st_size;
        int fd = open(path_buf, O_RDONLY | O_DIRECT);
        if (fd >= 0) {
            CUfileDescr_t descr = {};
            descr.handle.fd = fd;
            descr.type = CU_FILE_HANDLE_TYPE_OPAQUE_FD;
            CUfileHandle_t fh;
            void *d_buf = nullptr;
            if (cuFileHandleRegister(&fh, &descr).err == CU_FILE_SUCCESS && cudaMalloc(&d_buf, fsz) == cudaSuccess) {
                cuFileBufRegister(d_buf, fsz, 0);
                ssize_t got = cuFileRead(fh, d_buf, fsz, 0, 0);
                cuFileBufDeregister(d_buf);
                cudaFree(d_buf);
                cuFileHandleDeregister(fh);
                close(fd);
                if (got > 0) return (uint64_t)got;
            } else {
                if (d_buf) cudaFree(d_buf);
                close(fd);
            }
        }
    }
#endif

    // Pinned host staging + async PCIe DMA fallback (works on all Linux/Windows NVIDIA GPUs).
    FILE *fp = fopen(path_buf, "rb");
    if (!fp) return 0ULL;
    fseek(fp, 0, SEEK_END);
    long sz = ftell(fp);
    fseek(fp, 0, SEEK_SET);
    if (sz <= 0) { fclose(fp); return 0ULL; }

    size_t fsz = (size_t)sz;
    void *h_pinned = nullptr;
    void *d_buf = nullptr;
    if (cudaHostAlloc(&h_pinned, fsz, cudaHostAllocDefault) != cudaSuccess) { fclose(fp); return 0ULL; }
    size_t nread = fread(h_pinned, 1, fsz, fp);
    fclose(fp);
    if (nread == 0 || cudaMalloc(&d_buf, nread) != cudaSuccess) {
        cudaFreeHost(h_pinned);
        return 0ULL;
    }
    cudaMemcpyAsync(d_buf, h_pinned, nread, cudaMemcpyHostToDevice, g_cuda.stream);
    cudaStreamSynchronize(g_cuda.stream);
    cudaFree(d_buf);
    cudaFreeHost(h_pinned);
    return (uint64_t)nread;
}

BLOOD_EXPORT uint64_t blood_gpu_soa_filter_count(const uint8_t *flags_bytes, uint64_t byte_len, uint64_t rows, uint64_t category) {
    if (!ensure_cuda() || !flags_bytes || rows == 0) return 0ULL;
    uint64_t max_rows = byte_len / sizeof(uint32_t);
    if (rows > max_rows) rows = max_rows;
    if (rows == 0) return 0ULL;

    size_t bytes = (size_t)(rows * sizeof(uint32_t));
    uint32_t *d_flags = nullptr;
    uint32_t *d_out = nullptr;
    if (cudaMalloc(&d_flags, bytes) != cudaSuccess) return 0ULL;
    if (cudaMalloc(&d_out, sizeof(uint32_t)) != cudaSuccess) { cudaFree(d_flags); return 0ULL; }

    cudaMemsetAsync(d_out, 0, sizeof(uint32_t), g_cuda.stream);
    cudaMemcpyAsync(d_flags, flags_bytes, bytes, cudaMemcpyHostToDevice, g_cuda.stream);

    uint32_t n = (uint32_t)rows;
    uint32_t cat = (uint32_t)(category & 0xFu);
    uint32_t n_blocks = (n + kBlockThreads * 4u - 1u) / (kBlockThreads * 4u);
    if (n_blocks == 0u) n_blocks = 1u;

    gpu_soa_filter_count_kernel<<<n_blocks, kBlockThreads, 0, g_cuda.stream>>>(d_flags, n, cat, d_out);

    uint32_t count = 0u;
    cudaMemcpyAsync(&count, d_out, sizeof(uint32_t), cudaMemcpyDeviceToHost, g_cuda.stream);
    cudaStreamSynchronize(g_cuda.stream);
    cudaFree(d_out);
    cudaFree(d_flags);
    return (uint64_t)count;
}

} // extern "C"
