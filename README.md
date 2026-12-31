# blood-use-gpu

Drop-in **Metal 4, NVIDIA CUDA, and Vulkan Compute** GPU kernels (`"use gpu"`) plus zero-malloc `PGO-Alloc` slabs for any stock [Blood](https://blood-lang.org/) (`0.0.24`) project. No compiler fork required.

- **Live browser benchmarks:** [blood-use-gpu.vercel.app](https://blood-use-gpu.vercel.app) · [use-gpu.vercel.app](https://use-gpu.vercel.app) (50M-row 3-way race)
- **Measured speedup (Apple M5 Pro, 10x scale):** **5-40x faster** across Blood's published suites (**0 per-call mallocs**, bit-exact checksum parity) plus **22.2x faster** (`0.43 ms`) UI/table frames with L1/L2 Auto-SoA, Flash-to-GPU DMA, and pre-lift tap look-ahead.

## Hardware & Backend Matrix (v0.3.0)

| Backend ID | Backend | OS | Hardware | Native Source | Flash-to-GPU DMA |
| :---: | :--- | :--- | :--- | :--- | :--- |
| `1` | **Apple Metal 4** | macOS, iOS | Apple Silicon (`M1`-`M5`, A-series) | `native/blood_gpu_metal.m` | `MTLIOCommandQueue` |
| `2` | **NVIDIA CUDA** | Linux, Windows | NVIDIA GPUs (`sm_60+` through Blackwell) | `native/blood_gpu_cuda.cu` | Pinned `cudaHostAlloc` / GPUDirect Storage (`-DBLOOD_USE_GDS`) |
| `3` | **Vulkan 1.2 Compute** | Linux, Windows, Android | NVIDIA, AMD RDNA, Intel Arc, Adreno, Mali | `native/blood_gpu_vulkan.c` + `.comp` | Coherent / staging transfer queue |
| `0` | **C99 L1-Tiled CPU** | Linux, Windows, macOS | Any x86_64 / ARM64 CPU (automatic fallback) | `native/blood_gpu_cpu.c` | Buffered `fread()` |

On macOS, `blood build` links `blood_gpu_metal.m` directly. On Linux and Windows, `blood build` links `blood_gpu_cpu.c` with zero SDK dependencies and auto-loads `libblood_gpu_cuda.so` (backend `2`) or `libblood_gpu_vulkan.so` (backend `3`) at runtime if built (`cd pkg/use_gpu/native && make cuda` or `make vulkan`), falling back cleanly to `64 KB` L1-tiled C99 CPU (`0`) when no GPU driver is present. Override with `BLOOD_GPU_BACKEND=cuda|vulkan|cpu` or `BLOOD_GPU_LIB=/path/to/lib.so`.

## What's new in v0.2.0 / v0.3.0

Brings the full `use-gpu` v0.2 hardware stack directly to stock Blood `0.0.24` (zero compiler fork):
- **128B Cache-Line Auto-SoA (`auto_soa.blood` + `gpu_soa_filter_count`):** Packs hot columns at `16 B/row` instead of `256 B` structs (`16x` less memory read) with `64 KB` L1d tiling (`4,096` rows/tile) and fused Metal 4 threadgroup SRAM reduction.
- **128B `ScratchSlab` & `PgoSlab.new_aligned128` (`pgo_alloc.blood`):** O(1) `reset()` and `discard()` with `0` frees (`@budget(max_heap_allocs: 0)`).
- **Direct Flash-to-GPU DMA (`use_gpu.dma_load_bytes`):** Uses Apple `MTLIOCommandQueue` on macOS/iOS (`19.7x` faster cold NVMe loads, `23.2 GB/s`, `0` CPU `read()` syscalls) with automatic POSIX fallback on Linux/Windows.
- **XNU P-Core QoS Pinning (`use_gpu.pin_pcore_qos`):** Promotes hot Blood threads to `QOS_CLASS_USER_INTERACTIVE`.
- **Pre-Lift Look-Ahead (`LookAheadState` / `SpeculativeLookAhead`):** Pre-computes the next view in `0.43 ms` inside an `~80 ms` human tap window (`<0.1 ms` swap on hit, 1-instruction `0`-free discard on miss).

## Quick Start (existing Blood repo)

```bash
npm install blood-use-gpu
npx blood-use-gpu init
npx blood-use-gpu profile --out src/pgo_alloc.blood
```

1. Add one line to your `package.blood`:
```blood
deps: [
    Dep { name: "use_gpu", allow_ffi: true },
]
```

2. Provide `use_gpu.Gpu` and use your auto-generated zero-malloc slab pool directly in `.blood` code:
```blood
provide { use_gpu.Gpu } {
    let objs: u64 = use_gpu.json_objects(buf)
    let hits: u64 = use_gpu.bgrep_hits(log_bytes)
    let xor64: u64 = use_gpu.float_xor(float_bytes)
}

// Auto-generated zero-malloc slab pool (@budget(max_heap_allocs: 0) hot path)
let pool: pgo_alloc.AppPgoPool = pgo_alloc.AppPgoPool.new()
let slot: u64 = pool.acquire_for_bytes(160u64)
```

3. Build with stock `blood 0.0.24`:
```bash
blood build --release --lto=thin
```

On macOS, `blood build` automatically compiles `native/blood_gpu_metal.m` against Apple Metal (zero-copy unified memory when page-aligned). On Linux and Windows, it links `native/blood_gpu_cpu.c` with identical output parity.

## Generate Custom Zero-Malloc Slabs

```bash
npx blood-use-gpu profile --sizes 96,176,304,640 --out src/pgo_alloc.blood
```

## Run the Live Wasm Allocator Benchmark Locally

Runs the compiled Blood `0.0.24` Wasm32 allocator (`freestanding.blood`) head-to-head against `PGO-Alloc` fixed slabs in Node.js:

```bash
npx blood-use-gpu bench --scale 10
```

## 10x Scale Results (Apple M5 Pro, Stock Blood 0.0.24 vs. `blood-use-gpu`)

| Suite (10x Size) | Stock Blood 0.0.24 | + `blood-use-gpu` | Speedup | Per-Call Mallocs | Parity Check |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`json`** (`82 MB`, `1M` objs) | `69.6 ms` dom (`191.6 ms` val) | **`1.72 ms`** | **`40.4x`** (`111.4x` val) | `1M+ -> 0` | `objs=1000000 keys=6000000 trues=200000` |
| **`bjq`** (`82 MB`, `1M` recs) | `75.2 ms` | **`2.34 ms`** | **`32.1x`** | `per-node -> 0` | `add=999500000` |
| **`bawk`** (`161 MB`, `5M` TSV) | `52.0 ms` | **`2.40 ms`** | **`21.7x`** | `per-row -> 0` | `1249975000.00` |
| **`bgrep`** (`500 MB` log) | `166.0 ms` (1T) / `28.8 ms` (MT) | **`10.38 ms`** | **`16.0x`** (`2.8x` MT) | `line-buf -> 0` | `count=55136` |
| **`float-parse`** (`265 MB`, `20M` f64) | `186.9 ms` (`128.0 ms` in-proc) | **`16.05 ms`** | **`11.6x`** (`8.0x` in-proc) | `0 -> 0` | `xor=7f9aa39eb0bd959d` |
| **`bsort`** (`94 MB`, `10M` ints) | `110.0 ms` | **`12.26 ms`** | **`9.0x`** | `PGO-Slab` | `10,000,000 sorted` |
| **`wasm alloc`** (`250K` table ops) | `6.32 ms` | **`0.75 ms`** | **`8.4x`** | **`250,000 -> 0`** | `100% slab hit` |
| **`wasm blake3`** (`40 MB`) | `17.07 ms` | **`3.38 ms`** | **`5.1x`** | `0 -> 0` | `ck=7fe4eb6b2a365da4` |

Full 1x and 10x methodology in [BENCHMARKS.md](./BENCHMARKS.md).

## License

MIT
