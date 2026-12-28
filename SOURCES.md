# References, Upstream Port Attribution & Fixture Provenance (`SOURCES.md`)

`3070815051/aiger` (`moonbit-aiger`) is a clean-room, pure MoonBit (`moonc >= 1.0.0-rc1`) full-standard implementation and port of the **AIGER 1.0 & 1.9** And-Inverter Graph format and logic verification toolkit originally created in C by Armin Biere (`fmv/aiger`), licensed under the **Apache License, Version 2.0** ([`LICENSE`](LICENSE)), accompanied by [`NOTICE`](NOTICE), with **zero third-party runtime dependencies** (`moonbitlang/core` only) and zero C FFI.

## License Integrity

- Root [`LICENSE`](LICENSE) is the **verbatim, unmodified official OSI Apache License 2.0 text** (`https://www.apache.org/licenses/LICENSE-2.0.txt`, 11,358 bytes, 202 lines, LF line endings pinned in `.gitattributes`, SHA-256 `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`), continuously verified on every CI run by [`tools/verify-package.py`](tools/verify-package.py) and [`verification/verify_oracle.py`](verification/verify_oracle.py).
- Upstream `fmv/aiger` MIT copyright (`Copyright (c) 2006 - 2011 Armin Biere, Johannes Kepler University`) and full permission notice are preserved verbatim in [`NOTICE`](NOTICE) per Apache-2.0 Section 4(d) and the MIT License conditions.

## Normative Specifications & Upstream Reference

1. **FMV AIGER 1.0 & 1.9 Format and Toolkit (`fmv/aiger`)**
   - Author: Armin Biere (Institute for Formal Models and Verification, Johannes Kepler University Linz)
   - Upstream Repository & Specification:
     - `https://github.com/arminbiere/aiger`
     - `https://fmv.jku.at/aiger/FORMAT`
     - `https://fmv.jku.at/aiger/FORMAT-20071012.pdf` (AIGER 1.0)
     - `https://fmv.jku.at/aiger/FORMAT-1.9.9.pdf` (AIGER 1.9: `B C J F`, latch reset values `0`/`1`/`lhs`, HWMCC witness format)
   - Upstream License: **MIT License** (preserved verbatim in [`NOTICE`](NOTICE))
   - Normative Implemented Scope:
     - ASCII (`.aag`) and Binary (`.aig`) headers (`M I L O A [B [C [J [F]]]]`)
     - Latch definitions with AIGER 1.0 implicit reset `0` and AIGER 1.9 explicit reset `0`/`1`/`lhs`
     - Unsigned LEB128 delta encoding of topologically ordered binary AND gates (`lhs > rhs0 >= rhs1`)
     - Symbol tables (`i`, `l`, `o`, `b`, `c`, `j`, `f`) and verbatim comment sections (`c\n...`)
     - HWMCC safety witness trace format (`1\nb0\n<init>\n<inputs>...\n.\n`)

2. **Tseitin Transformation & DIMACS CNF Interchange Format**
   - G. S. Tseitin (1968), *"On the complexity of derivation in propositional calculus"*; DIMACS Second Implementation Challenge CNF format (`p cnf <vars> <clauses>`, `0`-terminated integer clauses). Standard public mathematical/algorithmic convention implemented from scratch in `cnf.mbt`.

3. **SHA-256 Digest (NIST FIPS PUB 180-4, Secure Hash Standard)**
   - Public-domain U.S. Federal specification (17 U.S.C. § 105) implemented from scratch in pure MoonBit in `audit.mbt` for deterministic canonical bitstream fingerprinting across JS, Wasm-GC, and Native targets.

## Three-Tier Benchmark & Fixture Provenance Table

All benchmark circuits in `circuits.mbt` and all `.aag`/`.aig` sample fixtures under `examples/` are **Tier 1: 100% Original Synthetic** hardware circuits constructed programmatically by `3070815051/aiger`'s own `AigBuilder` and licensed under Apache-2.0. **No third-party copyrighted HWMCC benchmark files, proprietary netlists, or external C source files are copied or redistributed.**

| Asset / Benchmark | File / Function | Provenance Tier | License | Description |
| --- | --- | --- | --- | --- |
| `half_adder` | `circuits.mbt` / `examples/half_adder.aag`, `examples/half_adder.aig` | Tier 1: Original Synthetic | Apache-2.0 | 1-bit Half Adder (`I=2, O=2, A=3`) |
| `full_adder` | `circuits.mbt` (`make_full_adder`) | Tier 1: Original Synthetic | Apache-2.0 | 1-bit Full Adder (`I=3, O=2, A=7`) |
| `adder4_ripple` | `circuits.mbt` / `examples/adder4_ripple.aig` | Tier 1: Original Synthetic | Apache-2.0 | 4-bit Ripple-Carry Adder (`I=9, O=5, A=28, depth=10`) |
| `adder4_cla` | `circuits.mbt` / `examples/adder4_cla.aig` | Tier 1: Original Synthetic | Apache-2.0 | 4-bit Kogge-Stone Carry-Lookahead Adder (`I=9, O=5, A=46, depth=8`) |
| `adder4_buggy` | `circuits.mbt` / `examples/adder4_buggy.aig` | Tier 1: Original Synthetic | Apache-2.0 | 4-bit Adder with injected MSB carry fault (`I=9, O=5, A=33`) |
| `adder8_ripple` / `adder8_cla` | `circuits.mbt` (`make_ripple_carry_adder(8)`, `make_carry_lookahead_adder(8)`) | Tier 1: Original Synthetic | Apache-2.0 | 8-bit RCA vs Kogge-Stone CLA equivalence benchmarks |
| `comparator4` | `circuits.mbt` (`make_comparator_circuit(4)`) | Tier 1: Original Synthetic | Apache-2.0 | 4-bit unsigned magnitude comparator (`lt`, `eq`, `gt`) |
| `counter3_bad5` | `circuits.mbt` / `examples/counter3_bad5.aag` | Tier 1: Original Synthetic | Apache-2.0 | 3-bit sequential counter reaching AIGER 1.9 `bad` at exact step 5 |
| `traffic_light_19` | `circuits.mbt` / `examples/traffic_light_19.aag`, `examples/traffic_light_19.aig` | Tier 1: Original Synthetic | Apache-2.0 | Full AIGER 1.9 FSM (`M I L O A B C J F` + `ResetZero`/`ResetOne`/`ResetUndef`) |
| NIST SHA-256 test vectors | `audit_svg_test.mbt` | Tier 2: Public Domain (17 U.S.C. § 105) | Public Domain | Standard FIPS 180-4 empty/`"abc"`/448-bit digest vectors |
| FMV AIGER 1.0 half-AND vector | `codec_test.mbt` | Tier 3: Factual Format Specification Example | MIT (`fmv/aiger`, see `NOTICE`) | Normative 1-gate binary LEB128 delta `0x02 0x02` encoding check |

## Offline Independent Reference Verification

- [`verification/verify_oracle.py`](verification/verify_oracle.py) is a standalone Python 3 reference oracle (standard library only, zero pip dependencies, strictly offline in `verification/` and CI — never bundled, linked, or redistributed as part of the MoonBit runtime package).
