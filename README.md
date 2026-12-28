# moonbit-aiger (`3070815051/aiger`)

Clean-room, zero-dependency, pure MoonBit (`moonc >= 1.0.0-rc1`, verified on `moonc v1.0.0-rc3`) full-standard implementation of **AIGER 1.0 & 1.9** (And-Inverter Graph format and logic verification toolkit, ported from Armin Biere's MIT-licensed `fmv/aiger` specification).

Compiles and runs identically across **JavaScript (`js`)**, **WebAssembly GC (`wasm-gc`)**, and **Native (`native`)** with zero C FFI and zero third-party runtime dependencies (`moonbitlang/core` only).

## Highlights

- **Full Normative AIGER 1.0 & 1.9 Codec (`.aag` ASCII & `.aig` Binary)**:
  - Strict fail-closed parser and canonical lossless serializer supporting `M I L O A` plus all AIGER 1.9 extensions (`B` bad states, `C` invariant constraints, `J` justice liveness properties, `F` fairness constraints, and latch resets `0`, `1`, and uninitialized `lhs`).
  - Unsigned LEB128 varint delta encoding/decoding for topologically ordered binary AND gates (`lhs > rhs0 >= rhs1`), symbol tables (`i`/`l`/`o`/`b`/`c`/`j`/`f`), verbatim comment sections (`c\n`), **UTF-8 / UTF-8 BOM / UTF-16 LE & BE BOM & LF/CRLF encoding invariance** (with strict surrogate validation), and 1-based line / byte-offset diagnostics.
  - Lossless `.aag` ↔ `.aig` transcoding including automatic topological sorting & canonical re-indexing of sparse/unordered `.aag` circuits.
- **AIG Builder, Structural Hashing (`strash`), COI, Miter & BMC**:
  - `AigBuilder` with algebraic constant propagation, idempotence, complementarity, canonical operand ordering, and 2-input structural hashing deduplication.
  - Cone-of-Influence (`prune_coi`) compaction eliminating unreachable inputs, latches, and AND gates while remapping symbols.
  - Combinational equivalence miter (`build_miter`) and sequential Bounded Model Checking unrolling (`unroll_bmc`) respecting AIGER 1.9 latch resets and cumulative invariant constraints.
- **64-Bit Bit-Parallel Simulation, Tseitin DIMACS CNF & Self-Contained DPLL SAT Verifier**:
  - 64-bit `UInt64` word-parallel combinational evaluation (`simulate_comb_words`, exhaustive `truth_table`), multi-cycle sequential simulation (`simulate_seq`, `init_latches_with_undef`), and official HWMCC AIGER witness export, parsing & fail-closed property-verified replay (`format_aiger_witness`, `parse_aiger_witness`, `replay_witness`, `replay_witness_bytes`, resolving `'x'` on fixed-reset latches per FMV `aigsim`).
  - Bijective Tseitin DIMACS CNF export (`to_dimacs_cnf`, `format_dimacs`) directly consumable by MoonBit SAT solvers (`moonbit-sat`, `pomegranate`, `quiescent`, `lrat-check`), plus a built-in 2-watched-literals DPLL SAT solver (`solve_cnf`) powering self-contained `check_combinational_equiv` and `check_bmc`.
- **Independent 6-Gate Audit Certificate, Diff & Offline Visualization**:
  - `audit_aig` independently checks structure/acyclicity, binary `.aig` idempotence, ASCII `.aag` parity, `strash` & `prune_coi` equivalence across all 5 AIGER 1.9 observables (`O/B/C/J/F`) and both `ResetUndef` polarities, and 100% single-gate Tseitin CNF tightness with FIPS 180-4 SHA-256 canonical fingerprints.
  - Pure-MoonBit layered SVG DAG renderer (`render_dag_svg`, covering `PI`, `Latch [0/1/?]`, `AND`, `O`, `B`, `C`, `J`, `F`, `D(L)` with standard hardware inversion bubbles) and zero-external-link offline HTML5 report generator (`render_html_report`).

## Repository Layout

- Core library: `types.mbt`, `validate.mbt`, `codec_ascii.mbt`, `codec_binary.mbt`, `builder.mbt`, `circuits.mbt`, `simulate.mbt`, `cnf.mbt`, `audit.mbt`, `svg.mbt`
- Frozen public interface: [`pkg.generated.mbti`](pkg.generated.mbti)
- Executable documentation tests: [`README.mbt.md`](README.mbt.md)
- Test suite: `codec_test.mbt`, `boundaries_test.mbt`, `algorithms_test.mbt`, `audit_svg_test.mbt`, `invariants_wbtest.mbt`
- Runnable examples: `cmd/main`, `cmd/bmc_demo`, `cmd/cnf_export`, `cmd/render_svg`, and standalone external consumer `examples/public_consumer/`
- Node.js CJS binding & CLI: `js/api.mbt`, `tools/aiger.cjs`, `tools/ci-consumers.py`
- Packaging, benchmark & oracle verification: `tools/verify-package.py`, `tools/ci-package.py`, `tools/ci-public-consumer.py`, `tools/bench_perf.py`, [`verification/verify_oracle.py`](verification/verify_oracle.py)
- Compliance & docs: [`LICENSE`](LICENSE), [`NOTICE`](NOTICE), [`SOURCES.md`](SOURCES.md), [`VALIDATION.md`](VALIDATION.md), [`PROPOSAL.md`](PROPOSAL.md)

## Quick Start (Local Development & Verification)

> **Install from `mooncakes.io`**: Published live at [`https://mooncakes.io/docs/3070815051/aiger`](https://mooncakes.io/docs/3070815051/aiger) — install with `moon add 3070815051/aiger@0.2.0` (verified green on GitHub Actions CI Run `52329838678`).

```bash
# Format, interface snapshot, and strict typecheck across all targets
moon fmt --check
moon info --target wasm-gc
moon check --target all --deny-warn

# Run full test suite (42 tests incl. README.mbt.md doc-tests) on JS, Wasm-GC, and Native
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target native --deny-warn

# Build release bundles (required before running Node.js CLI)
moon build --target js --release --deny-warn
moon build --target wasm-gc --release --deny-warn
moon build --target native --release --deny-warn

# Run built-in MoonBit examples
moon run cmd/main --target js
moon run cmd/bmc_demo --target wasm-gc
moon run cmd/cnf_export --target js
moon run cmd/render_svg --target native
```

## Node.js CLI (`tools/aiger.cjs`)

All JSON responses carry `"schema": "moonbit.aiger.v1"` with deterministic exit codes (`0` = pass/equivalent/safe/certified, `2` = usage/IO/format/validation error, `3` = audit failed / miter non-equivalent / BMC counterexample found / diff mismatch):

```bash
# Inspect an AIGER 1.9 binary or ASCII circuit (file or --stdin)
node tools/aiger.cjs inspect examples/traffic_light_19.aig

# Lossless transcoding with atomic exclusive write
node tools/aiger.cjs convert --format aig --out out.aig --exclusive examples/traffic_light_19.aag

# Formal combinational equivalence checking (4-bit ripple-carry vs Kogge-Stone CLA)
node tools/aiger.cjs miter examples/adder4_ripple.aig examples/adder4_cla.aig     # exit 0 (EQUIVALENT)
node tools/aiger.cjs miter examples/adder4_ripple.aig examples/adder4_buggy.aig   # exit 3 (NOT EQUIVALENT + 9-bit CEX)

# Sequential Bounded Model Checking (AIGER 1.9 safety + constraints) & HWMCC witness replay
node tools/aiger.cjs bmc --steps 8 examples/traffic_light_19.aig                  # exit 0 (SAFE)
node tools/aiger.cjs bmc --steps 6 examples/counter3_bad5.aag                     # exit 3 (CEX at step 5 + witness_text)
node tools/aiger.cjs replay examples/counter3_bad5.aag witness.txt                # exit 0 (valid HWMCC witness)

# Export Tseitin DIMACS CNF for downstream SAT solvers
node tools/aiger.cjs cnf --assert output0 --out ha.cnf examples/half_adder.aig

# Run 6-gate audit certificate and render offline SVG/HTML visual reports
node tools/aiger.cjs audit examples/traffic_light_19.aig
node tools/aiger.cjs render-svg --out dag.svg examples/traffic_light_19.aig
node tools/aiger.cjs render-html --out report.html examples/traffic_light_19.aig
```

## Full Verification Suite

```bash
python3 tools/check-moonc-version.py
moon package --list && python3 tools/ci-package.py
python3 tools/ci-consumers.py
python3 tools/ci-public-consumer.py
python3 tools/bench_perf.py
python3 verification/verify_oracle.py
```

See [`VALIDATION.md`](VALIDATION.md) for full measured error bounds and verification evidence.

## License & Attribution

- Licensed under the **Apache License, Version 2.0** ([`LICENSE`](LICENSE), verbatim OSI text).
- Clean-room implementation of Armin Biere's **FMV AIGER 1.0 & 1.9** format specification (`MIT License`); full upstream attribution and verbatim MIT permission notice are preserved in [`NOTICE`](NOTICE) and [`SOURCES.md`](SOURCES.md).
