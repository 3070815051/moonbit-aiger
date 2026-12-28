# Verification & Independent Oracle Validation Report (`VALIDATION.md`)

This document records the exact, reproducible verification metrics measured on **`3070815051/aiger@0.1.0`** (`moonc v1.0.0-rc3+59b6157b9`, `moon 0.1.20261218`) across all engineering, safety hardening (zero `unwrap()` calls in library modules), packaging, CLI, cross-backend, Release performance, and independent oracle gates.

## 1. Toolchain, Static Quality & 3-Backend Test Suite

| Gate | Command | Result |
| --- | --- | --- |
| Minimum Compiler Floor | `python tools/check-moonc-version.py` | **PASS** (`moonc 1.0.0-rc3 >= 1.0.0-rc1`) |
| Formatting | `moon fmt --check` | **PASS** (0 diffs) |
| Frozen Interface Snapshot | `moon info --target wasm-gc` + `git diff -- '*.mbti'` | **PASS** (0 diffs) |
| All-Target Typecheck | `moon check --target all --deny-warn` | **PASS** (0 warnings, 0 errors) |
| JS Test Suite (incl. `README.mbt.md`) | `moon test --target js --deny-warn` | **PASS** (`34 / 34`) |
| Wasm-GC Test Suite (incl. `README.mbt.md`) | `moon test --target wasm-gc --deny-warn` | **PASS** (`34 / 34`) |
| Native Test Suite (incl. `README.mbt.md`) | `moon test --target native --deny-warn` | **PASS** (`34 / 34`) |
| 3-Backend Release Builds | `moon build --target js/wasm-gc/native --release --deny-warn` | **PASS** (all 3 targets) |

## 2. Independent Python 3 Oracle Results (`verification/verify_oracle.py`)

An independent Python 3 implementation of Armin Biere's AIGER 1.0 & 1.9 binary/ASCII codecs, gate-level circuit evaluator, and DIMACS CNF verifier cross-checked MoonBit outputs without sharing any source code:

| Oracle Gate | Scope Verified | Measured Discrepancy | Status |
| --- | --- | --- | --- |
| **1. OSI License & Attribution** | Root `LICENSE` (`11,358 B`, LF) SHA-256 `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30` + `NOTICE` FMV AIGER MIT text | `0` bytes | **PASS** |
| **2. Binary `.aig` & `.aag` Codec** | 10 built-in benchmarks + 20 randomized AIGER 1.0/1.9 circuits (incl. sparse non-topological `.aag` & wide multi-byte LEB128 deltas `>= 128`) | **`0`-byte diff** across 30 circuits | **PASS** |
| **3. Gate-Level Simulation** | Exhaustive $2^I$ truth tables (`half_adder`, `full_adder`, `adder4_ripple`, `adder4_cla`, `adder4_buggy`, `comparator4`, randomized combinational circuits) + sequential traces | **`0` bit errors** across **2,168** evaluated vectors | **PASS** |
| **4. Tseitin DIMACS CNF Soundness & Tightness** | Every emitted clause checked on gate-evaluated assignments + single-variable perturbation of constant var `1` and every internal AND gate variable | **`0` clause / flip errors** across **118** full-circuit checks | **PASS** |
| **5. 3-Backend Execution Parity** | `cmd/main`, `cmd/bmc_demo`, `cmd/cnf_export`, `cmd/render_svg` executed on `js`, `wasm-gc`, and `native` | **`0`-byte stdout diff** across all 3 backends | **PASS** |

## 3. Packaging, CLI Subprocess Contracts & External Consumer Gates

| Gate | Command | Result |
| --- | --- | --- |
| Mooncakes Package Integrity + Mutants | `moon package --list` + `python tools/ci-package.py` | **PASS** — clean archive verified, all **9 / 9** adversarial mutants rejected (missing `README.md`, altered `LICENSE`, missing `NOTICE`, leaked `credentials.json`, leaked `_build/`, unsafe `../` path, missing `codec_binary.mbt`, stale `cnf.mbt`, unexpected `legacy.mbt`) |
| Node.js CLI Subprocess Contracts | `python tools/ci-consumers.py` | **PASS** — **28 / 28** real subprocess contracts (`inspect`, `convert`, `strash`, `coi`, `simulate`, `cnf`, `miter`, `bmc`, `audit`, `diff`, `gen`, `render-svg`, `render-html`, `--stdin`/`-`, `--out --exclusive` atomic publish + collision guard, UTF-8 BOM/CRLF invariance, invalid UTF-8/cycle/varint fail-closed exit `2`, miter/BMC/diff gate exit `3`, non-ASCII & space paths from external CWD) |
| Standalone External Public Consumer | `python tools/ci-public-consumer.py` | **PASS** — `examples/public_consumer/` compiled & executed in isolated `moon work` workspace with **0-byte JSON parity** across `js`, `wasm-gc`, and `native` |

## 4. Built-In Clean-Room Benchmark Suite Metrics

All 10 original Apache-2.0 benchmarks pass all 6 independent gates of `audit_aig`:

| Benchmark | AIGER Ver | `M / I / L / O / A` | `B / C / J / F` | Logic Depth | Canonical `.aig` Size | Canonical SHA-256 (prefix) | Formal Verification Result |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `half_adder` | 1.0 | `5 / 2 / 0 / 2 / 3` | `0 / 0 / 0 / 0` | 2 | 101 B | `d7f500ff2d878d59` | Exhaustive $2^2 = 4$ rows exact; `sum & cout` UNSAT |
| `adder4_ripple` | 1.0 | `37 / 9 / 0 / 5 / 28` | `0 / 0 / 0 / 0` | 10 | 243 B | `5e5c5d81205316b6` | Exhaustive $2^9 = 512$ rows exact (`a + b + cin`) |
| `adder4_cla` | 1.0 | `55 / 9 / 0 / 5 / 46` | `0 / 0 / 0 / 0` | 8 | 296 B | `79e9a386f65c04f6` | **Proven equivalent** to `adder4_ripple` (`EQUIVALENT_SAT_UNSAT`, depth `-2`) |
| `adder4_buggy` | 1.0 | `42 / 9 / 0 / 5 / 33` | `0 / 0 / 0 / 0` | 12 | 259 B | `6c2704fcc5369857` | **Counterexample found** (`NOT_EQUIVALENT_SAT`, 9-bit CEX independently re-simulated) |
| `counter3_bad5` | 1.9 | `15 / 1 / 3 / 3 / 11` | `1 / 0 / 0 / 0` | 4 | 185 B | `78fcdef595706591` | BMC safe $k \le 5$, **bad state reached at exact cycle `t = 5`**, HWMCC witness replayed OK |
| `traffic_light_19` | 1.9 | `11 / 3 / 3 / 2 / 5` | `1 / 1 / 1 / 1` | 3 | 379 B | `12556e5c50294d5b` | All `B/C/J/F` + `0`/`1`/`lhs` resets; **safe for $k = 8$** under constraint, fails at `t = 1` if constraint removed |

## 5. Release End-to-End Performance Benchmark (`tools/bench_perf.py`)

Measured under `moonc v1.0.0-rc3+59b6157b9` (Windows x64, 1 warmup run followed by 5 timed Release runs per target, wall-clock including process startup):

| Workload | `js` (Node.js v24) Median / Min | `wasm-gc` (`moonrun`) Median / Min | `native` (Release binary) Median / Min |
| --- | --- | --- | --- |
| `cmd/main` (4-bit RCA vs CLA formal SAT miter + buggy CEX + 6-gate audit) | `143.95 ms` / `128.53 ms` | `67.74 ms` / `65.24 ms` | `34.99 ms` / `29.31 ms` |
| `cmd/bmc_demo` (3-bit counter BMC step-5 CEX + HWMCC replay + AIGER 1.9 8-step safety + audit) | `146.17 ms` / `140.93 ms` | `69.84 ms` / `49.56 ms` | `27.31 ms` / `22.21 ms` |
