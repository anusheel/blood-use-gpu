export interface BenchmarkRow {
  suite: string;
  scale: string;
  stockMs: number;
  gpuMs: number;
  speedup: number;
  mallocs: string;
  parity: string;
}

export interface V2AblationRow {
  layer: string;
  desc: string;
  medianMs: number;
  speedup: string;
  notes: string;
}

export interface InitResult {
  installedDir: string;
  depSnippet: string;
  usageSnippet: string;
}

export interface WasmBenchResult {
  workload: string;
  ops: number;
  stockMs: number;
  pgoMs: number;
  speedup: number;
  stockMallocs: number;
  pgoMallocs: number;
  checksumStock: number;
  checksumPgo: number;
}

export interface V2SoaBenchResult {
  rows: number;
  medianMs: number;
  matches: number;
  topId: number;
  topScore: number;
  mallocs: 0;
  lookAheadHit: boolean;
  lookAheadSwapMs: number;
  slabDiscards: number;
}

export interface NativeBackendInfo {
  id: number;
  name: "metal" | "cuda" | "vulkan" | "cpu";
  label: string;
  os: string[];
  hardware: string;
  file: string;
  dma: string;
}

export declare const PACKAGE_ROOT: string;
export declare const BENCHMARKS_M5_PRO: BenchmarkRow[];
export declare const V2_APPLE_SILICON_ABLATION: V2AblationRow[];
export declare const NATIVE_BACKENDS: NativeBackendInfo[];
export declare const CACHE_LINE_BYTES: number;
export declare const L1_TILE_ROWS: number;

export declare function packRowFlags(active: boolean, category: number): number;
export declare function scoreSoARow(price: number, delta: number, weight: number): number;

export declare class AutoSoATable {
  readonly rowCount: number;
  readonly columnStrideBytes: number;
  readonly buffer: ArrayBuffer;
  readonly price: Float32Array;
  readonly delta: Float32Array;
  readonly flags: Uint32Array;
  readonly id: Uint32Array;
  constructor(rowCount: number);
  static synthetic(rowCount: number): AutoSoATable;
  readonly byteLength: number;
  readonly rowBytes: number;
  readonly alignmentBytes: number;
}

export declare class PgoScratchSlab {
  readonly capacityBytes: number;
  readonly buffer: ArrayBuffer;
  constructor(capacityBytes?: number);
  allocFloat32(len: number): Float32Array;
  allocUint32(len: number): Uint32Array;
  reset(): void;
  discard(): void;
  stats(): {
    capacityBytes: number;
    usedBytes: number;
    peakBytes: number;
    allocCount: number;
    resetCount: number;
    discardCount: number;
    osMallocs: 0;
  };
}

export declare function rankFilterSoA(
  table: AutoSoATable,
  options?: { category?: number; weight?: number; topK?: number },
  slab?: PgoScratchSlab
): {
  matches: number;
  topCount: number;
  topIds: Uint32Array;
  topScores: Float32Array;
  elapsedMs: number;
  mallocs: 0;
};

export declare class SpeculativeLookAhead<K = string, V = unknown> {
  constructor(slab?: PgoScratchSlab);
  prefetch(key: K, compute: () => V): V;
  commit(key: K, compute: () => V): { value: V; hit: boolean; swapMs: number; computeMs: number };
  cancel(key?: K): boolean;
  stats(): {
    warmKey: K | null;
    hits: number;
    misses: number;
    discards: number;
    lastComputeMs: number;
    lastSwapMs: number;
  };
}

export declare function initBloodProject(
  targetRepoDir?: string,
  options?: { pkgSubdir?: string }
): InitResult;

export declare function generatePgoAllocBlood(options?: {
  sizes?: number[];
  capacityPerClass?: number;
  namespaceName?: string;
  align128?: boolean;
}): string;

export declare function runWasmAllocatorBench(options?: {
  scale?: number;
  warmup?: number;
  iters?: number;
}): Promise<WasmBenchResult[]>;

export declare function runV2SoaBench(options?: {
  rows?: number;
  category?: number;
  weight?: number;
  topK?: number;
}): V2SoaBenchResult;
