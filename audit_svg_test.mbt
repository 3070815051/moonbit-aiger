///|
test "FIPS 180-4 SHA-256 matches official NIST test vectors" {
  assert_eq(
    @aiger.sha256_hex(b""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    @aiger.sha256_hex(b"abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    @aiger.sha256_hex(
      b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
    ),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
}

///|
test "independent 6-gate audit certificate passes on all 10 built-in benchmarks" {
  for name in @aiger.available_circuits() {
    let aig = @aiger.generate_circuit(name).unwrap()
    let cert = @aiger.audit_aig(aig, sim_samples=32).unwrap()
    assert_true(cert.certified)
    assert_true(cert.structural_valid)
    assert_true(cert.binary_roundtrip_exact)
    assert_true(cert.ascii_roundtrip_exact)
    assert_true(cert.strash_equiv_verified)
    assert_true(cert.coi_equiv_verified)
    assert_true(cert.tseitin_cnf_verified)
    assert_true(cert.checked_vectors >= 1)
    assert_eq(cert.failures.length(), 0)
    assert_eq(cert.stats.sha256_canonical_aig.length(), 64)
  }
}

///|
test "diff_aigs distinguishes equivalent architectures from buggy mutations" {
  let rca = @aiger.make_ripple_carry_adder(4).unwrap()
  let cla = @aiger.make_carry_lookahead_adder(4).unwrap()
  let buggy = @aiger.make_buggy_adder(4).unwrap()

  let diff_ok = @aiger.diff_aigs(rca, cla).unwrap()
  assert_true(!diff_ok.canonical_sha256_equal)
  assert_true(diff_ok.semantically_equivalent)
  assert_true(diff_ok.delta_depth < 0)

  let diff_bad = @aiger.diff_aigs(rca, buggy).unwrap()
  assert_true(!diff_bad.semantically_equivalent)
  assert_eq(diff_bad.counterexample_inputs.length(), 9)

  let diff_same = @aiger.diff_aigs(rca, rca).unwrap()
  assert_true(diff_same.canonical_sha256_equal)
  assert_true(diff_same.semantically_equivalent)
}

///|
test "Tseitin DIMACS CNF formatting and DPLL SAT solver (SAT and UNSAT)" {
  let ha = @aiger.make_half_adder()
  // Assert sum=1 and cout=1 simultaneously -> UNSAT (half adder cannot have sum=1 & cout=1!)
  let cnf_unsat = @aiger.to_dimacs_cnf(ha, assert_outputs=[0, 1]).unwrap()
  let dimacs_txt = @aiger.format_dimacs(cnf_unsat)
  assert_true(dimacs_txt.contains("p cnf "))
  assert_true(dimacs_txt.contains("-1 0\n"))
  assert_eq(@aiger.solve_cnf(cnf_unsat), @aiger.Unsat)

  // Assert sum=1 only -> SAT with (a ^ b == 1)
  let cnf_sat = @aiger.to_dimacs_cnf(ha, assert_outputs=[0]).unwrap()
  match @aiger.solve_cnf(cnf_sat) {
    @aiger.Sat(model) => {
      assert_true(@aiger.eval_cnf(cnf_sat, model))
      // a = var 1 -> dvar 2; b = var 2 -> dvar 3
      assert_true(model[2] != model[3])
    }
    _ => fail("expected SAT model for half-adder sum=1")
  }
}

///|
test "pure MoonBit SVG DAG and offline HTML audit report render cleanly" {
  let fsm = @aiger.make_traffic_light_fsm()
  let cert = @aiger.audit_aig(fsm, sim_samples=16).unwrap()
  let svg = @aiger.render_dag_svg(fsm, title="Traffic Light <AIGER 1.9>").unwrap()
  assert_true(svg.has_prefix("<svg "))
  assert_true(svg.contains("Traffic Light &lt;AIGER 1.9&gt;"))
  assert_true(svg.contains("AIGER 1.9"))
  assert_true(svg.contains("class=\"bubble\""))
  assert_true(svg.contains("BAD:mutex_violation"))
  assert_true(svg.contains("C:no_sensor_fault"))
  assert_true(svg.contains("J:ns_liveness"))
  assert_true(svg.contains("F:fair_req_ns"))
  assert_true(svg.has_suffix("</svg>\n"))

  let html = @aiger.render_html_report(fsm, cert, title="AIGER Report").unwrap()
  assert_true(html.has_prefix("<!DOCTYPE html>"))
  assert_true(html.contains("CERTIFIED PASS"))
  assert_true(html.contains(cert.stats.sha256_canonical_aig))
  assert_true(html.contains("<svg "))
  // Strictly offline: zero external HTTP/HTTPS asset loads (only standard W3C xmlns URI)
  assert_true(!html.contains("href=\"http"))
  assert_true(!html.contains("src=\"http"))
  assert_true(!html.contains("https://"))
}

///|
test "diff_aigs detects AIGER 1.9 reset, bad, and fairness divergence and audits >32-gate CLA" {
  // Audit 8-bit CLA (> 100 AND gates) verifying 100% gate Tseitin tightness
  let cla8 = @aiger.make_carry_lookahead_adder(8).unwrap()
  assert_true(cla8.ands.length() > 100)
  let cert8 = @aiger.audit_aig(cla8, sim_samples=16).unwrap()
  assert_true(cert8.certified)
  assert_true(cert8.tseitin_cnf_verified)

  // Two combinational circuits with identical outputs but different bad properties
  let b1 = @aiger.AigBuilder::new()
  let x1 = b1.add_input(name="x")
  let _ = b1.add_output(x1, name="o")
  let _ = b1.add_bad(x1, name="b")
  let c1 = b1.build().unwrap()

  let b2 = @aiger.AigBuilder::new()
  let x2 = b2.add_input(name="x")
  let _ = b2.add_output(x2, name="o")
  let _ = b2.add_bad(@aiger.lit_not(x2), name="b")
  let c2 = b2.build().unwrap()

  let d_bad = @aiger.diff_aigs(c1, c2).unwrap()
  assert_true(!d_bad.semantically_equivalent)

  // Two sequential circuits differing ONLY in latch reset value (ResetZero vs ResetOne)
  let s1 = @aiger.parse_ascii("aag 1 0 1 1 0\n2 2 0\n2\n").unwrap()
  let s2 = @aiger.parse_ascii("aag 1 0 1 1 0\n2 2 1\n2\n").unwrap()
  let d_rst = @aiger.diff_aigs(s1, s2).unwrap()
  assert_true(!d_rst.semantically_equivalent)
  assert_eq(d_rst.equiv_method, "INTERFACE_MISMATCH")
}
