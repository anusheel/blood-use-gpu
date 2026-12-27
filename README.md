# blood-use-gpu

Drop-in Metal 4 GPU kernels (`"use gpu"`) and zero-malloc `PGO-Alloc` slabs for any stock [Blood](https://blood-lang.org/) (`0.0.24`) project. No compiler fork required.

- **Live browser benchmark:** [blood-use-gpu.vercel.app](https://blood-use-gpu.vercel.app)
- **Measured speedup (Apple M5 Pro, 10x scale):** **5-40x faster** across Blood's published suites (up to **111x** vs JSON value mode), **0 per-call mallocs**, bit-exact checksum parity.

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
