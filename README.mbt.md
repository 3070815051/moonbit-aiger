# MoonBit AIGER Executable Public API Guide (`README.mbt.md`)

- **Package Registry**: [3070815051/aiger on mooncakes.io](https://mooncakes.io/docs/3070815051/aiger)
- **Repository & Feature Matrix**: [https://github.com/3070815051/moonbit-aiger](https://github.com/3070815051/moonbit-aiger) (see [`README.md`](README.md))

All code examples below are executable MoonBit documentation tests (`mbt check`) compiled and executed automatically by `moon test` (debug and `--release`) across JavaScript (`js`), WebAssembly GC (`wasm-gc`), and Native (`native`) on `moonc >= 1.0.0-rc3`.

## 1. AIGER 1.0 & 1.9 ASCII (`.aag`) ↔ Binary (`.aig`) Lossless Codec

```mbt check
///|
test "readme aiger 1.9 ascii and binary roundtrip" {
  let fsm = @aiger.make_traffic_light_fsm()
  assert_true(fsm.uses_aiger_1_9())
  assert_eq(fsm.bad.length(), 1)
  assert_eq(fsm.constraints.length(), 1)
  assert_eq(fsm.justice.length(), 1)
  assert_eq(fsm.fairness.length(), 1)

  let aag_text = @aiger.encode_ascii(fsm).unwrap()
  let from_aag = @aiger.parse_ascii(aag_text).unwrap()
  let aig_bin = @aiger.encode_binary(from_aag).unwrap()
  let (fmt, from_aig) = @aiger.parse_aiger(aig_bin).unwrap()
  assert_eq(fmt, @aiger.Binary)
  assert_eq(from_aig, fsm)
}
```

## 2. Structural Hashing Builder, COI Compaction & Formal SAT Miter Equivalence

```mbt check
///|
test "readme builder strash coi and combinational miter equivalence" {
  let rca = @aiger.make_ripple_carry_adder(4).unwrap()
  let cla = @aiger.make_carry_lookahead_adder(4).unwrap()
  let buggy = @aiger.make_buggy_adder(4).unwrap()

  // CLA has strictly shallower logic depth than ripple-carry adder
  assert_true(
    @aiger.compute_logic_depth(cla).unwrap() <
    @aiger.compute_logic_depth(rca).unwrap(),
  )

  // Formal SAT miter proves functional equivalence of RCA and CLA
  let eq = @aiger.check_combinational_equiv(rca, cla).unwrap()
  assert_true(eq.equivalent)

  // Formal SAT miter detects single-bit carry fault and verifies counterexample
  let neq = @aiger.check_combinational_equiv(rca, buggy).unwrap()
  assert_true(!neq.equivalent)
  assert_eq(neq.counterexample_inputs.length(), 9)
}
```

## 3. Sequential Bounded Model Checking (BMC) & HWMCC Witness Replay

```mbt check
///|
test "readme sequential bmc and witness replay" {
  let cnt = @aiger.make_mod_counter_safety(3, 5).unwrap()
  let bmc = @aiger.check_bmc(cnt, 6).unwrap()
  assert_true(bmc.counterexample_found)
  assert_eq(bmc.failing_step, Some(5))
  assert_true(bmc.witness_replayed_ok)

  // Format and replay official HWMCC AIGER witness directly
  let exported = @aiger.format_aiger_witness(bmc).unwrap()
  let trace = @aiger.replay_witness(cnt, exported).unwrap()
  assert_true(trace.valid_witness)
  assert_eq(trace.first_bad_cycle, Some(5))
}
```

## 4. Tseitin DIMACS CNF Export, 6-Gate Audit Certificate & SVG/HTML Reports

```mbt check
///|
test "readme tseitin cnf audit certificate and svg html reports" {
  let ha = @aiger.make_half_adder()
  let cnf = @aiger.to_dimacs_cnf(ha, assert_outputs=[0, 1]).unwrap()
  let dimacs = @aiger.format_dimacs(cnf)
  assert_true(dimacs.contains("p cnf 6 "))
  // Half adder cannot simultaneously assert sum=1 and cout=1
  assert_eq(@aiger.solve_cnf(cnf), @aiger.Unsat)

  let cert = @aiger.audit_aig(ha, sim_samples=16).unwrap()
  assert_true(cert.certified)
  assert_true(cert.tseitin_cnf_verified)

  let svg = @aiger.render_dag_svg(ha, title="Half Adder AIG").unwrap()
  let html = @aiger.render_html_report(ha, cert, title="Half Adder Audit").unwrap()
  assert_true(svg.has_prefix("<svg "))
  assert_true(html.has_prefix("<!DOCTYPE html>"))
  assert_true(html.contains("CERTIFIED PASS"))
}
```
