export interface BenchmarkRow {
  suite: string;
  scale: string;
  stockMs: number;
  gpuMs: number;
  speedup: number;
  mallocs: string;
  parity: string;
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

export declare const PACKAGE_ROOT: string;
export declare const BENCHMARKS_M5_PRO: BenchmarkRow[];

export declare function initBloodProject(
  targetRepoDir?: string,
  options?: { pkgSubdir?: string }
): InitResult;

export declare function generatePgoAllocBlood(options?: {
  sizes?: number[];
  capacityPerClass?: number;
  namespaceName?: string;
}): string;

export declare function runWasmAllocatorBench(options?: {
  scale?: number;
  warmup?: number;
  iters?: number;
}): Promise<WasmBenchResult[]>;
