#!/usr/bin/env python3
"""Measure 5-run median Release wall-clock timings of cmd/main and cmd/bmc_demo across JS, Wasm-GC, and Native."""

from __future__ import annotations

import os
import statistics
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

BENCHMARKS = [
    (
        "cmd/main",
        "4-bit RCA vs Kogge-Stone CLA formal SAT miter + buggy CEX + 6-gate audit",
    ),
    (
        "cmd/bmc_demo",
        "3-bit counter BMC (step 5 CEX + HWMCC replay) + AIGER 1.9 traffic-light 8-step safety + audit",
    ),
]


def artifact_cmd(demo: str, target: str) -> list[str]:
    name = demo.split("/")[-1]
    base = ROOT / "_build" / target / "release" / "build" / "cmd" / name
    if target == "js":
        return ["node", str(base / f"{name}.js")]
    if target == "wasm-gc":
        return ["moonrun", str(base / f"{name}.wasm")]
    if target == "native":
        exe = base / (f"{name}.exe" if os.name == "nt" else name)
        if not exe.exists():
            alt = base / f"{name}.exe"
            if alt.exists():
                exe = alt
        return [str(exe)]
    raise ValueError(f"Unsupported target: {target}")


def main() -> int:
    for demo, desc in BENCHMARKS:
        print(f"Release end-to-end benchmark: {demo} ({desc}, median of 5 runs)")
        for target in ("js", "wasm-gc", "native"):
            cmd = artifact_cmd(demo, target)
            # Warmup run
            subprocess.run(cmd, cwd=str(ROOT), check=True, capture_output=True)
            times_ms = []
            for _ in range(5):
                t0 = time.perf_counter()
                subprocess.run(cmd, cwd=str(ROOT), check=True, capture_output=True)
                times_ms.append((time.perf_counter() - t0) * 1000.0)
            med = statistics.median(times_ms)
            mn = min(times_ms)
            print(f"  {target:7s}: median = {med:7.2f} ms (min = {mn:7.2f} ms)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
