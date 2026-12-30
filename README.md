# moonbit-aiger (`3070815051/aiger`)

Clean-room, zero-dependency, pure MoonBit (`moonc >= 1.0.0-rc3`) full-standard implementation of **AIGER 1.0 & 1.9** (And-Inverter Graph format and logic verification toolkit, clean-room MoonBit port of Armin Biere and contributors' MIT-licensed `arminbiere/aiger` specification).

Compiles and runs identically across **JavaScript (`js`)**, **WebAssembly GC (`wasm-gc`)**, and **Native (`native`)** with zero C FFI, zero third-party runtime dependencies (`moonbitlang/core` only, Apache-2.0), and zero `unwrap()` / `panic()` / `abort()` / silent error-swallowing across all non-test `.mbt` files.

- **Package Registry**: [3070815051/aiger on mooncakes.io](https://mooncakes.io/docs/3070815051/aiger) (`v0.2.2` live — install via `moon add 3070815051/aiger@0.2.2`; verified green on GitHub Actions CI Run `52773395011`)
- **Source Repository**: [https://github.com/3070815051/moonbit-aiger](https://github.com/3070815051/moonbit-aiger)
- **Executable API Guide**: [`README.mbt.md`](README.mbt.md) (all 4 code snippets compiled & executed by `moon test`)

## Feature Matrix

| Category | Capabilities |
| :--- | :--- |
| **AIGER 1.0 & 1.9 Codec** | Strict fail-closed ASCII (`.aag`) and Binary (`.aig`) bidirectional lossless codec covering `M I L O A` and all AIGER 1.9 extensions (`B` bad states, `C` invariant constraints, `J` justice properties incl. empty sets, `F` fairness constraints, latch resets `0`/`1`/`lhs`), unsigned LEB128 varint deltas (`lhs > rhs0 >= rhs1`), canonical topological sorting of sparse `.aag`, symbol tables (`i/l/o/b/c/j/f`), and verbatim comments (`c\n`). |
| **Encoding Invariance** | Identical 0-byte canonical output across UTF-8 LF, UTF-8 CRLF, UTF-8 BOM, **UTF-16 LE BOM**, and **UTF-16 BE BOM**; fail-closed rejection of overlong UTF-8, odd-byte UTF-16, unpaired surrogates, truncated/overflowing varints, and combinational cycles (iterative 3-color DFS) with 1-based line or byte-offset diagnostics. |
| **AIG Optimization & Construction** | `AigBuilder` with algebraic constant propagation, idempotence, complementarity, canonical operand ordering, 2-input structural hashing (`strash`), $O(N+S)$ symbol mapping, and Cone-of-Influence (`prune_coi`, with optional `include_outputs=false`) compaction. |
| **64-Bit Simulation & HWMCC Witness** | 64-bit `UInt64` bit-parallel combinational simulator (`simulate_comb_words`), exhaustive `truth_table` ($I \le 12$), multi-cycle sequential simulator (`simulate_seq`, `init_latches_with_undef`), and official HWMCC AIGER witness export/parsing/replay (`format_aiger_witness`, `parse_aiger_witness`, `replay_witness`, `replay_witness_bytes`) resolving `'x'` on fixed resets per FMV `aigsim` and enforcing strict property-tag verification. |
| **Tseitin CNF & DPLL SAT Verification** | Bijective Tseitin 3-clause DIMACS CNF export (`to_dimacs_cnf`, `format_dimacs`, ready for `moonbit-sat` / `pomegranate` / `quiescent` / `lrat-check`), built-in 2-watched-literals DPLL SAT solver (`solve_cnf`), combinational miter equivalence (`build_miter`, `check_combinational_equiv`), and COI-pruned sequential Bounded Model Checking (`unroll_bmc`, `check_bmc`) with fail-closed counterexample replay. |
| **6-Gate Audit & Semantic Diff** | Pure-MoonBit FIPS 180-4 SHA-256 (`sha256_hex`), 6-gate fail-closed independent audit certificate (`audit_aig`: structure, binary idempotence, ASCII parity, `strash` & COI equivalence across all 5 `O/B/C/J/F` observables and dual `ResetUndef` polarities, and 100% AND-gate $O(A)$ Tseitin tightness), and structural/semantic `diff_aigs`. |
| **Offline Visualization & CLI** | Zero-external-link pure-MoonBit layered SVG DAG renderer (`render_dag_svg`, covering `PI`, `Latch [0/1/?]`, `AND`, `O`, `B`, `C`, `J`, `F`, `D(L)` with hardware inversion bubbles), standalone HTML5 audit report (`render_html_report`), and 14-subcommand Node.js CLI (`tools/aiger.cjs`) with `"schema": "moonbit.aiger.v1"` and atomic `--out --exclusive` writes. |
| **Multi-Target & Verification** | Verified identically across `js`, `wasm-gc`, and `native` in both debug and `--release` modes (`42/42` tests, `34/34` CLI contracts, `10/10` package mutant rejections, `6/6` independent Python 3 oracle gates with `0` errors). |

## Repository Layout

- Core library: `types.mbt`, `validate.mbt`, `codec_ascii.mbt`, `codec_binary.mbt`, `builder.mbt`, `circuits.mbt`, `simulate.mbt`, `cnf.mbt`, `audit.mbt`, `svg.mbt`
- Frozen public interface: [`pkg.generated.mbti`](pkg.generated.mbti)
- Executable documentation tests: [`README.mbt.md`](README.mbt.md)
- Test suite: `codec_test.mbt`, `boundaries_test.mbt`, `algorithms_test.mbt`, `audit_svg_test.mbt`, `invariants_wbtest.mbt`
- Runnable examples: `cmd/main`, `cmd/bmc_demo`, `cmd/cnf_export`, `cmd/render_svg`, and standalone external consumer `examples/public_consumer/`
- Node.js CJS binding & CLI: `js/api.mbt`, `tools/aiger.cjs`, `tools/ci-consumers.py`
- Packaging, benchmark & oracle verification: `tools/verify-package.py`, `tools/ci-package.py`, `tools/ci-public-consumer.py`, `tools/bench_perf.py`, [`verification/verify_oracle.py`](verification/verify_oracle.py)
- Compliance & docs: [`LICENSE`](LICENSE), [`NOTICE`](NOTICE), [`.moonignore`](.moonignore), [`SOURCES.md`](SOURCES.md), [`VALIDATION.md`](VALIDATION.md), [`PROPOSAL.md`](PROPOSAL.md)

## Library Quick Example

See [`README.mbt.md`](README.mbt.md) for 4 complete executable `mbt check` examples (AIGER 1.9 round-trip, formal 4-bit RCA vs Kogge-Stone CLA miter equivalence, sequential BMC + HWMCC witness export/replay, and Tseitin CNF + 6-gate audit + SVG/HTML rendering):

```moonbit
let rca = @aiger.make_ripple_carry_adder(4)
let cla = @aiger.make_carry_lookahead_adder(4)
// Formal SAT miter proves functional equivalence (EQUIVALENT_SAT_UNSAT)
// and detects single-bit carry faults with independently verified counterexamples.
```

## Local Development & Full Verification (`moonc >= 1.0.0-rc3`)

```bash
# Enforce compiler floor (>= 1.0.0-rc3), format, interface snapshot, and strict typecheck
python3 tools/check-moonc-version.py
moon fmt --check
moon info --target wasm-gc
moon check --target all --deny-warn

# Run full debug & release test suites (42 tests incl. README.mbt.md doc-tests) on all 3 targets
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target native --deny-warn
moon test --target js --release --deny-warn
moon test --target wasm-gc --release --deny-warn
moon test --target native --release --deny-warn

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

All JSON responses carry `"schema": "moonbit.aiger.v1"` with deterministic exit codes (`0` = pass/equivalent/safe/certified, `2` = usage/IO/format/validation error, `3` = audit failed / miter non-equivalent / BMC counterexample found / replay invalid / diff mismatch):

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
- Clean-room implementation of Armin Biere and contributors' **FMV AIGER 1.0 & 1.9** format specification (`MIT License`); complete verbatim upstream 6-author copyright (2006–2025) and MIT permission notice are preserved in [`NOTICE`](NOTICE) and [`SOURCES.md`](SOURCES.md).
