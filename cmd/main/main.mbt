///|
fn main {
  let rca = @aiger.make_ripple_carry_adder(4).unwrap()
  let cla = @aiger.make_carry_lookahead_adder(4).unwrap()
  let buggy = @aiger.make_buggy_adder(4).unwrap()

  let rca_bin = @aiger.encode_binary(rca).unwrap()
  let cla_bin = @aiger.encode_binary(cla).unwrap()
  let eq = @aiger.check_combinational_equiv(rca, cla).unwrap()
  let neq = @aiger.check_combinational_equiv(rca, buggy).unwrap()
  let cert = @aiger.audit_aig(cla, sim_samples=64).unwrap()

  let summary : Json = {
    "demo": ToJson::to_json("adder4_equivalence_and_audit"),
    "rca_ands": ToJson::to_json(rca.ands.length()),
    "rca_depth": ToJson::to_json(@aiger.compute_logic_depth(rca).unwrap()),
    "rca_aig_bytes": ToJson::to_json(rca_bin.length()),
    "rca_sha256": ToJson::to_json(@aiger.sha256_hex(rca_bin)),
    "cla_ands": ToJson::to_json(cla.ands.length()),
    "cla_depth": ToJson::to_json(@aiger.compute_logic_depth(cla).unwrap()),
    "cla_aig_bytes": ToJson::to_json(cla_bin.length()),
    "cla_sha256": ToJson::to_json(@aiger.sha256_hex(cla_bin)),
    "rca_vs_cla_equivalent": ToJson::to_json(eq.equivalent),
    "rca_vs_cla_status": ToJson::to_json(eq.status),
    "rca_vs_buggy_equivalent": ToJson::to_json(neq.equivalent),
    "buggy_cex_len": ToJson::to_json(neq.counterexample_inputs.length()),
    "cla_audit_certified": ToJson::to_json(cert.certified),
  }
  println(summary.stringify())
}
