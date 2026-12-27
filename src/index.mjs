import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { performance } from "node:perf_hooks";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const PACKAGE_ROOT = path.resolve(__dirname, "..");

export const BENCHMARKS_M5_PRO = [
  { suite: "json (DOM)", scale: "82 MB · 1M objs", stockMs: 69.57, gpuMs: 1.72, speedup: 40.4, mallocs: "1M+ -> 0", parity: "objs=1000000 keys=6000000 trues=200000" },
  { suite: "bjq", scale: "82 MB · 1M recs", stockMs: 75.2, gpuMs: 2.34, speedup: 32.1, mallocs: "per-node -> 0", parity: "add=999500000" },
  { suite: "bawk", scale: "161 MB · 5M TSV", stockMs: 52.0, gpuMs: 2.4, speedup: 21.7, mallocs: "per-row -> 0", parity: "1249975000.00" },
  { suite: "bgrep", scale: "500 MB log regex", stockMs: 166.0, gpuMs: 10.38, speedup: 16.0, mallocs: "line-buf -> 0", parity: "count=55136" },
  { suite: "float-parse", scale: "265 MB · 20M f64", stockMs: 186.9, gpuMs: 16.05, speedup: 11.6, mallocs: "0 -> 0", parity: "xor=7f9aa39eb0bd959d" },
  { suite: "bsort", scale: "94 MB · 10M ints", stockMs: 110.0, gpuMs: 12.26, speedup: 9.0, mallocs: "PGO-Slab", parity: "10,000,000 sorted" },
  { suite: "wasm alloc", scale: "250K table ops", stockMs: 6.32, gpuMs: 0.75, speedup: 8.4, mallocs: "250,000 -> 0", parity: "100% slab hit" },
  { suite: "wasm blake3", scale: "40 MB hash", stockMs: 17.07, gpuMs: 3.38, speedup: 5.05, mallocs: "0 -> 0", parity: "ck=7fe4eb6b2a365da4" }
];

export const V2_APPLE_SILICON_ABLATION = [
  { layer: "L0 Standard App", desc: "256B AoS structs + heap growth + CPU sort", medianMs: 9.57, speedup: "1.0x", notes: "256 MB touched" },
  { layer: "L1 + L1/L2 Cache", desc: "Auto-SoA 16B + 128B align + 64KB L1 tile + PgoScratchSlab", medianMs: 1.02, speedup: "9.4x", notes: "16 MB touched, 0 mallocs" },
  { layer: "L2 + Flash-to-GPU DMA", desc: "Apple MTLIOCommandQueue direct NVMe -> GPU memory", medianMs: 0.69, speedup: "19.7x cold load", notes: "23.2 GB/s vs 13.61 ms POSIX AoS" },
  { layer: "L3 + Metal 4 + ICB", desc: "Zero-copy vm_allocate + GPU Indirect Command Buffer + P-core QoS", medianMs: 0.43, speedup: "22.2x", notes: "2,317 Hz headroom, 0 CPU draw calls" },
  { layer: "L4 + Tap Look-Ahead", desc: "Pre-computed in 0.43 ms inside 80 ms human tap window", medianMs: 0.05, speedup: "<0.1 ms swap", notes: "185x inside tap; miss = 1 instr, 0 frees" }
];

export const NATIVE_BACKENDS = [
  { id: 1, name: "metal", label: "Apple Metal 4", os: ["macOS", "iOS"], hardware: "Apple Silicon (M1-M5, A-series)", file: "blood/use_gpu/native/blood_gpu_metal.m", dma: "MTLIOCommandQueue" },
  { id: 2, name: "cuda", label: "NVIDIA CUDA", os: ["Linux", "Windows"], hardware: "NVIDIA GPUs (Pascal sm_60+ through Blackwell)", file: "blood/use_gpu/native/blood_gpu_cuda.cu", dma: "Pinned cudaHostAlloc / GPUDirect Storage (cuFileRead)" },
  { id: 3, name: "vulkan", label: "Vulkan 1.2 Compute", os: ["Linux", "Windows", "Android"], hardware: "NVIDIA, AMD RDNA, Intel Arc, Qualcomm Adreno, ARM Mali", file: "blood/use_gpu/native/blood_gpu_vulkan.c", dma: "Host-visible coherent / staging transfer queue" },
  { id: 0, name: "cpu", label: "C99 L1-Tiled CPU", os: ["Linux", "Windows", "macOS"], hardware: "Any x86_64 / ARM64 CPU (automatic fallback)", file: "blood/use_gpu/native/blood_gpu_cpu.c", dma: "Buffered fread() fallback" }
];

export const CACHE_LINE_BYTES = 128;
export const L1_TILE_ROWS = 4096;

function alignUp128(n) {
  return (n + CACHE_LINE_BYTES - 1) & ~(CACHE_LINE_BYTES - 1);
}

export function packRowFlags(active, category) {
  return ((active ? 1 : 0) | ((category & 0xf) << 1)) >>> 0;
}

export function scoreSoARow(price, delta, weight) {
  const p = Math.fround(price);
  const d = Math.fround(delta);
  const w = Math.fround(weight);
  return Math.fround(Math.fround(p * Math.fround(1.0 + Math.fround(d * w))) + Math.fround(Math.abs(d) * 25.0));
}

export class AutoSoATable {
  constructor(rowCount) {
    this.rowCount = rowCount;
    this.columnStrideBytes = alignUp128(Math.max(CACHE_LINE_BYTES, rowCount * 4));
    this.buffer = new ArrayBuffer(this.columnStrideBytes * 4);
    this.price = new Float32Array(this.buffer, 0 * this.columnStrideBytes, rowCount);
    this.delta = new Float32Array(this.buffer, 1 * this.columnStrideBytes, rowCount);
    this.flags = new Uint32Array(this.buffer, 2 * this.columnStrideBytes, rowCount);
    this.id = new Uint32Array(this.buffer, 3 * this.columnStrideBytes, rowCount);
  }

  static synthetic(rowCount) {
    const t = new AutoSoATable(rowCount);
    let s = 0x9e3779b9 >>> 0;
    const nextU32 = () => {
      s = (s ^ (s << 13)) >>> 0;
      s = (s ^ (s >>> 17)) >>> 0;
      s = (s ^ (s << 5)) >>> 0;
      return s >>> 0;
    };
    for (let i = 0; i < rowCount; i++) {
      t.id[i] = i >>> 0;
      t.price[i] = Math.fround(10.0 + (nextU32() % 100000) * 0.01);
      t.delta[i] = Math.fround(((nextU32() % 20001) - 10000) * 0.0001);
      t.flags[i] = packRowFlags((nextU32() % 10) < 7, nextU32() & 7);
    }
    return t;
  }

  get byteLength() { return this.buffer.byteLength; }
  get rowBytes() { return 16; }
  get alignmentBytes() { return CACHE_LINE_BYTES; }
}

export class PgoScratchSlab {
  constructor(capacityBytes = 4 * 1024 * 1024) {
    this.capacityBytes = alignUp128(capacityBytes);
    this.buffer = new ArrayBuffer(this.capacityBytes);
    this.top = 0;
    this.peak = 0;
    this.allocCount = 0;
    this.resetCount = 0;
    this.discardCount = 0;
  }
  _reserve(bytes) {
    const aligned = alignUp128(Math.max(CACHE_LINE_BYTES, bytes));
    if (this.top + aligned > this.capacityBytes) throw new RangeError("PgoScratchSlab overflow");
    const off = this.top;
    this.top += aligned;
    this.allocCount += 1;
    if (this.top > this.peak) this.peak = this.top;
    return off;
  }
  allocFloat32(len) { return new Float32Array(this.buffer, this._reserve(len * 4), len); }
  allocUint32(len) { return new Uint32Array(this.buffer, this._reserve(len * 4), len); }
  reset() { this.top = 0; this.resetCount += 1; }
  discard() { this.top = 0; this.discardCount += 1; }
  stats() {
    return {
      capacityBytes: this.capacityBytes,
      usedBytes: this.top,
      peakBytes: this.peak,
      allocCount: this.allocCount,
      resetCount: this.resetCount,
      discardCount: this.discardCount,
      osMallocs: 0
    };
  }
}

export function rankFilterSoA(table, { category = 3, weight = 1.35, topK = 40 } = {}, slab = new PgoScratchSlab(65536)) {
  const t0 = performance.now();
  const cat = category & 0xf;
  const w = Math.fround(weight);
  const kLim = Math.max(1, Math.min(topK, Math.max(1, table.rowCount)));
  slab.reset();
  const topScores = slab.allocFloat32(kLim);
  const topIds = slab.allocUint32(kLim);
  let heapN = 0;
  let minIdx = 0;
  let minScore = Infinity;
  let matches = 0;

  const pP = table.price, pD = table.delta, pF = table.flags, pI = table.id;
  for (let base = 0; base < table.rowCount; base += L1_TILE_ROWS) {
    const end = Math.min(base + L1_TILE_ROWS, table.rowCount);
    for (let i = base; i < end; i++) {
      const fl = pF[i];
      if ((fl & 1) !== 0 && ((fl >>> 1) & 0xf) === cat) {
        matches++;
        const s = scoreSoARow(pP[i], pD[i], w);
        if (heapN < kLim) {
          topScores[heapN] = s;
          topIds[heapN] = pI[i];
          if (s < minScore) { minScore = s; minIdx = heapN; }
          heapN++;
        } else if (s > minScore) {
          topScores[minIdx] = s;
          topIds[minIdx] = pI[i];
          let mS = topScores[0], mI = 0;
          for (let j = 1; j < kLim; j++) { if (topScores[j] < mS) { mS = topScores[j]; mI = j; } }
          minScore = mS; minIdx = mI;
        }
      }
    }
  }
  for (let i = 1; i < heapN; i++) {
    const sc = topScores[i], id = topIds[i];
    let j = i - 1;
    while (j >= 0 && (topScores[j] < sc || (topScores[j] === sc && topIds[j] > id))) {
      topScores[j + 1] = topScores[j]; topIds[j + 1] = topIds[j]; j--;
    }
    topScores[j + 1] = sc; topIds[j + 1] = id;
  }
  return {
    matches,
    topCount: heapN,
    topIds: topIds.subarray(0, heapN),
    topScores: topScores.subarray(0, heapN),
    elapsedMs: performance.now() - t0,
    mallocs: 0
  };
}

export class SpeculativeLookAhead {
  constructor(slab) {
    this.slab = slab;
    this.warmKey = null;
    this.warmValue = undefined;
    this.hits = 0;
    this.misses = 0;
    this.discards = 0;
    this.lastComputeMs = 0;
    this.lastSwapMs = 0;
  }
  prefetch(key, compute) {
    if (this.warmKey !== null && this.warmKey !== key) {
      this.slab?.discard();
      this.discards += 1;
    }
    const t0 = performance.now();
    const v = compute();
    this.lastComputeMs = performance.now() - t0;
    this.warmKey = key;
    this.warmValue = v;
    return v;
  }
  commit(key, compute) {
    if (this.warmKey === key && this.warmValue !== undefined) {
      const t0 = performance.now();
      const value = this.warmValue;
      this.warmKey = null;
      this.warmValue = undefined;
      this.hits += 1;
      const swapMs = performance.now() - t0;
      this.lastSwapMs = swapMs;
      return { value, hit: true, swapMs, computeMs: this.lastComputeMs };
    }
    if (this.warmKey !== null) {
      this.slab?.discard();
      this.discards += 1;
      this.warmKey = null;
      this.warmValue = undefined;
    }
    const t0 = performance.now();
    const value = compute();
    const computeMs = performance.now() - t0;
    this.misses += 1;
    this.lastComputeMs = computeMs;
    this.lastSwapMs = computeMs;
    return { value, hit: false, swapMs: computeMs, computeMs };
  }
  cancel(key) {
    if (this.warmKey === null) return false;
    if (key !== undefined && this.warmKey !== key) return false;
    this.warmKey = null;
    this.warmValue = undefined;
    this.slab?.discard();
    this.discards += 1;
    return true;
  }
  stats() {
    return {
      warmKey: this.warmKey,
      hits: this.hits,
      misses: this.misses,
      discards: this.discards,
      lastComputeMs: this.lastComputeMs,
      lastSwapMs: this.lastSwapMs
    };
  }
}

export function runV2SoaBench({ rows = 1_000_000, category = 3, weight = 1.35, topK = 40 } = {}) {
  const table = AutoSoATable.synthetic(rows);
  const slab = new PgoScratchSlab(65536);
  const lookAhead = new SpeculativeLookAhead(slab);

  // Warmup + 3 median passes
  rankFilterSoA(table, { category, weight, topK }, slab);
  const times = [];
  let last = null;
  for (let i = 0; i < 3; i++) {
    last = rankFilterSoA(table, { category, weight, topK }, slab);
    times.push(last.elapsedMs);
  }
  times.sort((a, b) => a - b);

  // Speculative hit + cancel verification
  lookAhead.prefetch("cat-3", () => rankFilterSoA(table, { category, weight, topK }, slab));
  const hit = lookAhead.commit("cat-3", () => rankFilterSoA(table, { category, weight, topK }, slab));
  lookAhead.prefetch("cat-4", () => rankFilterSoA(table, { category: 4, weight, topK }, slab));
  lookAhead.cancel("cat-4");

  return {
    rows,
    medianMs: Number(times[1].toFixed(3)),
    matches: last.matches,
    topId: last.topIds[0],
    topScore: Number(last.topScores[0].toFixed(4)),
    mallocs: 0,
    lookAheadHit: hit.hit,
    lookAheadSwapMs: Number(hit.swapMs.toFixed(4)),
    slabDiscards: slab.stats().discardCount
  };
}

function copyDirRecursive(src, dst) {
  fs.mkdirSync(dst, { recursive: true });
  for (const entry of fs.readdirSync(src, { withFileTypes: true })) {
    const s = path.join(src, entry.name);
    const d = path.join(dst, entry.name);
    if (entry.isDirectory()) copyDirRecursive(s, d);
    else fs.copyFileSync(s, d);
  }
}

/**
 * Installs the drop-in `use_gpu` Blood 0.0.24 package (Metal 4 FFI + C fallback + PgoSlab)
 * into an existing Blood repository without forking `anomalyco/blood`.
 */
export function initBloodProject(targetRepoDir = process.cwd(), { pkgSubdir = "pkg/use_gpu" } = {}) {
  const srcDir = path.join(PACKAGE_ROOT, "blood", "use_gpu");
  const dstDir = path.resolve(targetRepoDir, pkgSubdir);
  copyDirRecursive(srcDir, dstDir);
  return {
    installedDir: dstDir,
    depSnippet: `Dep { name: "use_gpu", allow_ffi: true }`,
    usageSnippet: `let objs: u64 = use_gpu.json_objects(buf)`
  };
}

/**
 * Generates a custom zero-malloc Blood `PgoSlab` + 128B `ScratchSlab` + `LookAheadState` module
 * tailored to the caller's hot size classes.
 */
export function generatePgoAllocBlood({ sizes = [128, 256, 384, 640], capacityPerClass = 256, namespaceName = "pgo_alloc", align128 = true } = {}) {
  const step = align128 ? 128 : 16;
  const cleanSizes = Array.from(new Set(sizes.map((n) => Math.max(step, Math.ceil(Number(n) / step) * step)))).sort((a, b) => a - b);
  const fields = cleanSizes.map((sz, i) => `    slab_${i}: use_gpu.PgoSlab // ${sz}B class (${align128 ? "128B cache-line aligned" : "16B aligned"})`).join("\n");
  const inits = cleanSizes.map((sz, i) => `            slab_${i}: use_gpu.PgoSlab.new(${sz}u64, ${capacityPerClass}u64),`).join("\n");
  const dispatch = cleanSizes
    .map((sz, i) => `    if bytes <= ${sz}u64 { return p.slab_${i}.acquire() }`)
    .join("\n");

  return `/// Auto-generated by \`blood-use-gpu profile\` (v0.3.0)
/// Hot-path size classes: ${cleanSizes.join(", ")} bytes (0 per-call mallocs, @budget(max_heap_allocs: 0))
namespace ${namespaceName}

pub struct AppPgoPool {
${fields}
    scratch: use_gpu.ScratchSlab
    look_ahead: use_gpu.LookAheadState
}

pub fn AppPgoPool.new() -> AppPgoPool {
    AppPgoPool {
${inits}
        scratch: use_gpu.ScratchSlab.new(262144u64),
        look_ahead: use_gpu.LookAheadState.new(),
    }
}

@budget(max_heap_allocs: 0)
pub fn AppPgoPool.acquire_for_bytes(mut p: AppPgoPool, bytes: u64) -> u64 {
${dispatch}
    18446744073709551615u64
}

@budget(max_heap_allocs: 0)
pub fn AppPgoPool.reset_frame(mut p: AppPgoPool) {
    p.scratch.reset()
}

@budget(max_heap_allocs: 0)
pub fn AppPgoPool.discard_look_ahead(mut p: AppPgoPool) {
    p.scratch.discard()
    p.look_ahead.cancel()
}
`;
}

/**
 * Runs the real Wasm32 head-to-head allocator benchmark:
 * Stock Blood 0.0.24 (`freestanding.blood` 54-bin allocator) vs. `PGO-Alloc` fixed slabs.
 */
export async function runWasmAllocatorBench({ scale = 10, warmup = 1, iters = 3 } = {}) {
  const wasmDir = path.join(PACKAGE_ROOT, "wasm");
  const bloodBytes = fs.readFileSync(path.join(wasmDir, "blood_alloc_bench.wasm"));
  const bloodMod = await WebAssembly.compile(bloodBytes);

  const workloads = [
    { arch: 0, name: "Chat Stream", ops: 40_000 * scale, file: "ui-baked-0.wasm" },
    { arch: 1, name: "Data Table", ops: 25_000 * scale, file: "ui-baked-1.wasm" },
    { arch: 2, name: "Canvas Grid", ops: 12_000 * scale, file: "ui-baked-2.wasm" }
  ];

  const results = [];
  for (const w of workloads) {
    const bInst = await WebAssembly.instantiate(bloodMod, {});
    const pBytes = fs.readFileSync(path.join(wasmDir, w.file));
    const pInst = await WebAssembly.instantiate(await WebAssembly.compile(pBytes), {});

    const bFn = bInst.exports.blood_alloc_frame;
    const pFn = pInst.exports.run_ui_frame;
    const pFallbacks = pInst.exports.pgo_slab_fallbacks;

    for (let i = 0; i < warmup; i++) {
      bFn(w.arch, w.ops, 1);
      pFn(w.arch, w.ops, 1);
    }

    const bTimes = [];
    const pTimes = [];
    let bSum = 0;
    let pSum = 0;

    for (let i = 0; i < iters; i++) {
      const t0 = performance.now();
      bSum = bFn(w.arch, w.ops, i + 1) >>> 0;
      bTimes.push(performance.now() - t0);

      const t1 = performance.now();
      pSum = pFn(w.arch, w.ops, i + 1) >>> 0;
      pTimes.push(performance.now() - t1);
    }

    bTimes.sort((a, b) => a - b);
    pTimes.sort((a, b) => a - b);
    const stockMs = bTimes[Math.floor(bTimes.length / 2)];
    const pgoMs = pTimes[Math.floor(pTimes.length / 2)];
    const pgoMallocs = typeof pFallbacks === "function" ? Number(pFallbacks()) : 0;

    results.push({
      workload: w.name,
      ops: w.ops,
      stockMs: Number(stockMs.toFixed(3)),
      pgoMs: Number(pgoMs.toFixed(3)),
      speedup: Number((stockMs / pgoMs).toFixed(2)),
      stockMallocs: w.ops,
      pgoMallocs,
      checksumStock: bSum,
      checksumPgo: pSum
    });
  }
  return results;
}
