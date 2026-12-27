#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import {
  initBloodProject,
  generatePgoAllocBlood,
  runWasmAllocatorBench,
  runV2SoaBench,
  BENCHMARKS_M5_PRO,
  V2_APPLE_SILICON_ABLATION
} from "../src/index.mjs";

const args = process.argv.slice(2);
const cmd = args[0] || "help";

function getFlag(name, fallback) {
  const idx = args.indexOf(name);
  return idx >= 0 && args[idx + 1] ? args[idx + 1] : fallback;
}

async function main() {
  if (cmd === "init") {
    const targetDir = args[1] && !args[1].startsWith("--") ? args[1] : process.cwd();
    const subdir = getFlag("--dir", "pkg/use_gpu");
    const res = initBloodProject(targetDir, { pkgSubdir: subdir });
    console.log(`Installed drop-in Blood package to: ${res.installedDir}`);
    console.log("");
    console.log("1. Add to your existing package.blood deps (no Blood fork needed):");
    console.log(`   ${res.depSnippet}`);
    console.log("");
    console.log("2. Auto-generate a tuned zero-malloc slab module for your app:");
    console.log("   npx blood-use-gpu profile --out src/pgo_alloc.blood");
    console.log("");
    console.log("3. Call GPU kernels or your generated pool in .blood:");
    console.log("   provide { use_gpu.Gpu } { let objs: u64 = use_gpu.json_objects(buf) }");
    console.log("   let pool: pgo_alloc.AppPgoPool = pgo_alloc.AppPgoPool.new()");
    console.log("");
    console.log("4. Build with stock Blood 0.0.24:");
    console.log("   blood build --release --lto=thin");
    return;
  }

  if (cmd === "profile") {
    const rawSizes = getFlag("--sizes", "96,176,304,640");
    const sizes = rawSizes.split(",").map((s) => parseInt(s.trim(), 10)).filter((n) => Number.isFinite(n) && n > 0);
    const cap = parseInt(getFlag("--cap", "256"), 10);
    const ns = getFlag("--namespace", "pgo_alloc");
    const outPath = getFlag("--out", "");
    const code = generatePgoAllocBlood({ sizes, capacityPerClass: cap, namespaceName: ns });
    if (outPath) {
      fs.mkdirSync(path.dirname(path.resolve(outPath)), { recursive: true });
      fs.writeFileSync(path.resolve(outPath), code, "utf8");
      console.log(`Wrote tuned PGO-Alloc slab module (${sizes.join(", ")}B) -> ${path.resolve(outPath)}`);
    } else {
      process.stdout.write(code);
    }
    return;
  }

  if (cmd === "bench") {
    const scale = parseInt(getFlag("--scale", "10"), 10);
    console.log(`Blood 0.0.24 Wasm32 Allocator vs. PGO-Alloc (${scale}x scale)`);
    console.log("Real compiled blood_alloc_bench.wasm (freestanding.blood) vs. fixed PGO slabs\n");
    const rows = await runWasmAllocatorBench({ scale });
    console.log("Workload        | Ops       | Blood 0.0.24 | PGO-Alloc | Speedup | Mallocs");
    console.log("----------------|-----------|--------------|-----------|---------|----------------");
    for (const r of rows) {
      console.log(
        `${r.workload.padEnd(15)} | ${String(r.ops).padEnd(9)} | ${(r.stockMs.toFixed(2) + " ms").padEnd(12)} | ${(r.pgoMs.toFixed(2) + " ms").padEnd(9)} | ${(r.speedup.toFixed(2) + "x").padEnd(7)} | ${r.stockMallocs.toLocaleString()} -> 0`
      );
    }
    console.log("\nApple M5 Pro 10x Native Metal 4 Reference (blood-use-gpu.vercel.app):");
    for (const m of BENCHMARKS_M5_PRO.slice(0, 6)) {
      console.log(`  ${m.suite.padEnd(12)} ${m.scale.padEnd(18)} ${m.stockMs} ms -> ${m.gpuMs} ms (${m.speedup}x)  [${m.parity}]`);
    }
    return;
  }

  if (cmd === "v2") {
    const rows = parseInt(getFlag("--rows", "1000000"), 10);
    const res = runV2SoaBench({ rows });
    console.log(`blood-use-gpu v0.3.0: L1/L2 Auto-SoA + PgoScratchSlab + Look-Ahead (${rows.toLocaleString()} rows)\n`);
    console.log(`  Live JS/SoA median:   ${res.medianMs} ms (0 mallocs, matches=${res.matches.toLocaleString()}, top=#${res.topId} score=${res.topScore})`);
    console.log(`  Look-Ahead hit swap:  ${res.lookAheadSwapMs} ms (hit=${res.lookAheadHit}, miss discards=${res.slabDiscards}, 0 frees)\n`);
    console.log("Apple M5 Pro 5-Layer Native Ablation (1M rows, 256 MB AoS -> 16 MB Auto-SoA):");
    for (const row of V2_APPLE_SILICON_ABLATION) {
      console.log(`  ${row.layer.padEnd(24)} ${String(row.medianMs + " ms").padEnd(10)} ${row.speedup.padEnd(16)} [${row.notes}]`);
    }
    return;
  }

  console.log("blood-use-gpu v0.3.0 - Drop-in Metal 4 / CUDA / Vulkan + L1/L2 Auto-SoA + Flash DMA + PGO-Alloc for stock Blood 0.0.24\n");
  console.log("Usage:");
  console.log("  npx blood-use-gpu init [repo-dir] [--dir pkg/use_gpu]   Drop use_gpu package (Metal/CUDA/Vulkan/CPU) into your Blood repo");
  console.log("  npx blood-use-gpu profile [--sizes 128,256,384,640]     Emit 128B-aligned zero-malloc pgo_alloc.blood");
  console.log("  npx blood-use-gpu bench [--scale 10]                    Run live Blood 0.0.24 vs PGO-Alloc Wasm bench");
  console.log("  npx blood-use-gpu v2 [--rows 1000000]                   Run L1/L2 Auto-SoA + Look-Ahead bench");
  console.log("\nLinux/Windows native GPU plugins (auto-loaded at runtime by blood_gpu_cpu.c):");
  console.log("  cd pkg/use_gpu/native && make cuda      # Build libblood_gpu_cuda.so (NVIDIA CUDA, backend=2)");
  console.log("  cd pkg/use_gpu/native && make vulkan    # Build libblood_gpu_vulkan.so (AMD/Intel/NVIDIA/Mobile Vulkan, backend=3)");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
