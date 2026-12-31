# Blood 0.0.24 + `"use gpu"` (Metal 4 Unified Memory) + `PGO-Alloc` Benchmarks (1x & 10x)

Measured on **Apple M5 Pro** (18 CPU cores, 20-core Metal 4 GPU, 64 GB Unified Memory, macOS) against **stock Blood 0.0.24** (`blood build --release --lto=thin`) across all published `blood-lang.org` benchmark suites at **1x** and **10x** data sizes. Every row verified exact checksum/output parity.

## 10x Data-Size Scoreboard (Stock Blood 0.0.24 vs. Blood + `"use gpu"` + `PGO-Alloc`)

| Suite (10x Size) | Stock Blood 0.0.24 | + `"use gpu"` / `PGO-Alloc` | Speedup | Exact Parity Check |
| :--- | :---: | :---: | :---: | :--- |
| **`bgrep`** (`500 MB` log regex) | `166.0 ms` (1T) / `28.8 ms` (MT) | **`10.38 ms`** (Metal 4) | **`16.0x`** vs 1T / **`2.8x`** vs MT | `count=55136` |
| **`bawk`** (`5M` TSV rows, `161 MB`) | `52.0 ms` | **`2.40 ms`** (Metal 4) | **`21.7x`** | `1249975000.00` |
| **`bjq`** (`1M` JSON select+sum, `82 MB`) | `75.2 ms` | **`2.34 ms`** (Metal 4) | **`32.1x`** | `999500000` |
| **`bsort`** (`10M` ints, `94 MB`) | `110.0 ms` | **`12.26 ms`** (`PGO-Slab` + Radix) | **`9.0x`** | `10,000,000` sorted |
| **`float-parse`** (`20M` IEEE-754 `f64`, `265 MB`) | `186.9 ms` (`128.0 ms` in-proc) | **`16.05 ms`** (Metal 4 128-bit) | **`11.6x`** e2e / **`8.0x`** in-proc | `xor=7f9aa39eb0bd959d` `sum=64b7d01b3d073575` |
| **`json`** (`1M` objs, `82 MB`) | `86.2 ms` dom (`69.6` in-proc) / `260.6 ms` val (`191.6` in-proc) | **`1.72 ms`** (Metal 4 scan) | **`40.4x`** vs dom / **`111.4x`** vs val | `objs=1000000 keys=6000000 trues=200000` |
| **`image` 4K** (`10x` 4K frames, `83M` px) | `87.4 ms` JPG dec / `110.9 ms` enc / `204.6 ms` PNG dec | **`20.6 ms`** / **`31.8 ms`** / **`64.6 ms`** (e2e); **`1.44 ms`** Metal DCT | **`3.2x-4.2x`** e2e (`72x` DCT stage) | `3840x2160` exact |
| **`zlib`** (`50 MB`, L1 / L6) | `47.8 ms` (`34.2` in-proc) / `140.5 ms` (`128.5` in-proc) | **`9.89 ms`** / **`30.98 ms`** (Parallel RFC 1950) | **`3.5x-4.8x`** L1 / **`4.1x-4.5x`** L6 | `zlib uncompress` bit-exact |
| **`wasm blake3`** (`40 MB`, Node V8) | `17.07 ms` (`blood_bench.wasm`) | **`3.38 ms`** (Metal 4) | **`5.05x`** | `ck=7fe4eb6b2a365da4` |
| **`wasm alloc`** (`freestanding.blood` vs `PGO-Alloc`, 10x) | `9.61` / `6.32` / `2.31 ms` | **`1.56`** / **`0.75`** / **`0.44 ms`** | **`5.2x-8.4x`** | `100%` slab hits |

## 1x Published-Size Reference

| Suite (1x Size) | Stock Blood 0.0.24 | + `"use gpu"` / `PGO-Alloc` | Speedup |
| :--- | :---: | :---: | :---: |
| `bgrep` (`50 MB` 1T) | `19.1 ms` | **`4.15 ms`** | **`4.6x`** |
| `bawk` (`500K` TSV) | `8.2 ms` | **`1.45 ms`** | **`5.7x`** |
| `bjq` (`100K` JSON) | `13.9 ms` | **`1.92 ms`** | **`7.2x`** |
| `bsort` (`1M` ints) | `17.2 ms` | **`2.21 ms`** | **`7.8x`** |
| `float-parse` (`2M` floats) | `20.6 ms` (`12.6 ms` in-proc) | **`4.04 ms`** | **`5.1x`** e2e / **`3.1x`** in-proc |
| `json` (`8.1 MB` dom / value) | `9.7 ms` / `23.9 ms` | **`1.32 ms`** | **`7.3x`** / **`18.1x`** |
| `zlib` (`5 MB` L1 / L6) | `9.6 ms` / `19.4 ms` | **`1.29 ms`** / **`4.08 ms`** | **`7.4x`** / **`4.8x`** |
| `wasm blake3` (`4 MB`) | `1.78 ms` | **`0.38 ms`** | **`4.7x`** |
| `wasm alloc` (`40K/25K/12K` ops) | `1.00` / `0.66` / `0.22 ms` | **`0.16`** / **`0.08`** / **`0.12 ms`** | **`1.8x-7.8x`** |
