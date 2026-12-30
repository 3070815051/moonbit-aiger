# Verification & Independent Oracle Validation Report (`VALIDATION.md`)

This document records the exact, reproducible verification metrics measured on **`3070815051/aiger@0.2.2`** (`moonc v1.0.0-rc3+59b6157b9`, `moon 0.1.20261218`) across all engineering, safety hardening (zero `unwrap()` / `panic()` / `abort()` / silent-swallow calls across all non-test `.mbt` files), encoding invariance (UTF-8 / UTF-8 BOM / UTF-16 LE & BE BOM / CRLF), packaging, CLI, cross-backend debug & `--release` tests, Release performance, and 6-gate independent Python 3 oracle checks.

## 1. Toolchain, Static Quality & 3-Backend Debug + Release Test Suite

| Gate | Command | Result |
| --- | --- | --- |
| Minimum Compiler Floor | `python tools/check-moonc-version.py` | **PASS** (`moonc 1.0.0-rc3 >= 1.0.0-rc3`) |
| Formatting | `moon fmt --check` | **PASS** (0 diffs) |
| Frozen Interface Snapshot | `moon info --target wasm-gc` + `git diff -- '*.mbti'` | **PASS** (0 diffs, `rc3` header) |
| All-Target Typecheck | `moon check --target all --deny-warn` | **PASS** (0 warnings, 0 errors) |
| JS Test Suite (debug & `--release`, incl. `README.mbt.md`) | `moon test --target js [--release] --deny-warn` | **PASS** (`42 / 42` debug & `42 / 42` release) |
| Wasm-GC Test Suite (debug & `--release`, incl. `README.mbt.md`) | `moon test --target wasm-gc [--release] --deny-warn` | **PASS** (`42 / 42` debug & `42 / 42` release) |
| Native Test Suite (debug & `--release`, incl. `README.mbt.md`) | `moon test --target native [--release] --deny-warn` | **PASS** (`42 / 42` debug & `42 / 42` release) |
| 3-Backend Release Builds | `moon build --target js/wasm-gc/native --release --deny-warn` | **PASS** (all 3 targets) |

## 2. Independent 6-Gate Python 3 Oracle Results (`verification/verify_oracle.py`)

An independent Python 3 implementation of Armin Biere's AIGER 1.0 & 1.9 binary/ASCII codecs, combinational & sequential gate-level simulator, and DIMACS Tseitin CNF verifier cross-checked MoonBit outputs without sharing any source code:

| Oracle Gate | Scope Verified | Measured Discrepancy | Status |
| --- | --- | --- | --- |
| **1. OSI License, Attribution & Zero Unsafe Calls** | Root `LICENSE` (`11,358 B`, LF) SHA-256 `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30` + `NOTICE` verbatim 6-author upstream MIT text + `0` `unwrap()`/`panic()`/`abort()`/`Err(_) => ()`/`_ => ()`/`TODO` across all non-test `.mbt` | `0` bytes / `0` hits | **PASS** |
| **2. Binary `.aig`, ASCII `.aag` & Encoding Invariance** | 10 built-in benchmarks + 20 randomized AIGER 1.0/1.9 circuits (incl. sparse non-topological `.aag`, `B/C/J/F` with multi-literal & empty justice sets, wide multi-byte LEB128 deltas `>= 128`) + 6 UTF-8 BOM/CRLF & UTF-16 LE/BE BOM variants | **`0`-byte diff** across 30 circuits + 6 encodings | **PASS** |
| **3. Combinational & Sequential Gate-Level Simulation** | Exhaustive $2^I$ truth tables (`half_adder`, `full_adder`, `adder4_ripple`, `adder4_cla`, `adder4_buggy`, `comparator4`, randomized combinational circuits) + multi-cycle sequential traces (`counter3_bad5`, `traffic_light_19` with BOTH `ResetUndef=0/1`, and all 10 randomized sequential AIGER 1.9 circuits verifying `O/B/C/J/F` and `next_latches`) | **`0` bit errors** across **2,116** vectors (`2,012` comb + `104` seq cycles) | **PASS** |
| **4. Tseitin DIMACS CNF Soundness & 100% Tightness** | Every emitted clause checked on gate-evaluated assignments (incl. both `ResetUndef` polarities) + single-variable perturbation of constant var `1` and 100% of internal AND gate variables | **`0` clause / flip errors** across **118** full-circuit checks | **PASS** |
| **5. Independent Transform, Miter & BMC Witness Check** | Independent Python simulation verifying `strash` & `prune_coi` across all 5 AIGER 1.9 observables (`O/B/C/J/F`) under both `ResetUndef=0/1`, `miter` counterexample (`adder4_ripple` vs `adder4_buggy`), and `bmc` + HWMCC `witness_text` `replay` (`counter3_bad5`) | **`0` discrepancies** | **PASS** |
| **6. 3-Backend Execution Parity** | `cmd/main`, `cmd/bmc_demo`, `cmd/cnf_export`, `cmd/render_svg` executed on `js`, `wasm-gc`, and `native` | **`0`-byte stdout diff** across all 3 backends | **PASS** |

## 3. Packaging, CLI Subprocess Contracts & External Consumer Gates

| Gate | Command | Result |
| --- | --- | --- |
| Mooncakes Package Integrity + Mutants | `moon package --list` + `python tools/ci-package.py` | **PASS** — clean archive (`3070815051-aiger-0.2.2.zip`, `verification/` excluded via `.moonignore`) verified, all **10 / 10** adversarial mutants rejected (missing `README.md`, altered `LICENSE`, missing `NOTICE`, leaked `credentials.json`, leaked `_build/`, leaked `verification/`, unsafe `../` path, missing `codec_binary.mbt`, stale `cnf.mbt`, unexpected `legacy.mbt`) |
| Node.js CLI Subprocess Contracts | `python tools/ci-consumers.py` | **PASS** — **34 / 34** real subprocess contracts (`inspect`, `convert`, `strash`, `coi`, `simulate`, `cnf`, `miter`, `bmc`, `replay`, `audit`, `diff`, `gen`, `render-svg`, `render-html`, `--stdin`/`-`, `--out --exclusive` atomic publish + collision guard, UTF-8 BOM/CRLF & UTF-16 LE/BE BOM invariance, invalid UTF-8/UTF-16/cycle/varint/witness fail-closed exit `2`, miter/BMC/replay/diff gate exit `3`, non-ASCII & space paths from external CWD) |
| Standalone External Public Consumer | `python tools/ci-public-consumer.py` | **PASS** — `examples/public_consumer/` compiled & executed in isolated `moon work` workspace with **0-byte JSON parity** across `js`, `wasm-gc`, and `native` (`fsm=379B`, `svg=6544B`, `html=11122B`) |

## 4. Built-In Clean-Room Benchmark Suite Metrics

All 10 original Apache-2.0 benchmarks pass all 6 independent gates of `audit_aig` (100% AND-gate Tseitin tightness + dual `ResetUndef` polarity + `O/B/C/J/F` verification):

| Benchmark | AIGER Ver | `M / I / L / O / A` | `B / C / J / F` | Logic Depth | Canonical `.aig` Size | Canonical SHA-256 (prefix) | Formal Verification Result |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `half_adder` | 1.0 | `5 / 2 / 0 / 2 / 3` | `0 / 0 / 0 / 0` | 2 | 101 B | `d7f500ff2d878d59` | Exhaustive $2^2 = 4$ rows exact; `sum & cout` UNSAT |
| `adder4_ripple` | 1.0 | `37 / 9 / 0 / 5 / 28` | `0 / 0 / 0 / 0` | 10 | 243 B | `5e5c5d81205316b6` | Exhaustive $2^9 = 512$ rows exact (`a + b + cin`) |
| `adder4_cla` | 1.0 | `55 / 9 / 0 / 5 / 46` | `0 / 0 / 0 / 0` | 8 | 296 B | `79e9a386f65c04f6` | **Proven equivalent** to `adder4_ripple` (`EQUIVALENT_SAT_UNSAT`, depth `-2`) |
| `adder4_buggy` | 1.0 | `42 / 9 / 0 / 5 / 33` | `0 / 0 / 0 / 0` | 12 | 259 B | `6c2704fcc5369857` | **Counterexample found** (`NOT_EQUIVALENT_SAT`, 9-bit CEX independently re-simulated) |
| `counter3_bad5` | 1.9 | `15 / 1 / 3 / 3 / 11` | `1 / 0 / 0 / 0` | 4 | 185 B | `78fcdef595706591` | BMC safe $k \le 5$, **bad state reached at exact cycle `t = 5`**, HWMCC witness exported & replayed OK |
| `traffic_light_19` | 1.9 | `11 / 3 / 3 / 2 / 5` | `1 / 1 / 1 / 1` | 3 | 379 B | `12556e5c50294d5b` | All `B/C/J/F` + `0`/`1`/`lhs` resets; **safe for $k = 8$** under constraint, fails at `t = 1` if constraint removed |

## 5. Release End-to-End Performance Benchmark (`tools/bench_perf.py`)

Measured on `3070815051/aiger@0.2.2` under `moonc v1.0.0-rc3+59b6157b9` (Windows x64, 1 warmup run followed by 5 timed Release runs per target, wall-clock including process startup):

| Workload | `js` (Node.js v24) Median / Min | `wasm-gc` (`moonrun`) Median / Min | `native` (Release binary) Median / Min |
| --- | --- | --- | --- |
| `cmd/main` (4-bit RCA vs CLA formal SAT miter + buggy CEX + full 100%-gate 6-gate audit) | `341.23 ms` / `283.63 ms` | `127.49 ms` / `117.40 ms` | `61.22 ms` / `47.87 ms` |
| `cmd/bmc_demo` (3-bit counter BMC step-5 CEX + HWMCC replay + AIGER 1.9 8-step safety + dual-ResetUndef audit) | `263.02 ms` / `260.44 ms` | `124.10 ms` / `107.08 ms` | `47.94 ms` / `40.25 ms` |
