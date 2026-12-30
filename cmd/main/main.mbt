///|
fn run_demo() -> Result[String, @aiger.AigerError] {
  let rca = match @aiger.make_ripple_carry_adder(4) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cla = match @aiger.make_carry_lookahead_adder(4) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let buggy = match @aiger.make_buggy_adder(4) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rca_bin = match @aiger.encode_binary(rca) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cla_bin = match @aiger.encode_binary(cla) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let eq = match @aiger.check_combinational_equiv(rca, cla) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let neq = match @aiger.check_combinational_equiv(rca, buggy) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cert = match @aiger.audit_aig(cla, sim_samples=64) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rca_depth = match @aiger.compute_logic_depth(rca) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cla_depth = match @aiger.compute_logic_depth(cla) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  let summary : Json = {
    "demo": ToJson::to_json("adder4_equivalence_and_audit"),
    "rca_ands": ToJson::to_json(rca.ands.length()),
    "rca_depth": ToJson::to_json(rca_depth),
    "rca_aig_bytes": ToJson::to_json(rca_bin.length()),
    "rca_sha256": ToJson::to_json(@aiger.sha256_hex(rca_bin)),
    "cla_ands": ToJson::to_json(cla.ands.length()),
    "cla_depth": ToJson::to_json(cla_depth),
    "cla_aig_bytes": ToJson::to_json(cla_bin.length()),
    "cla_sha256": ToJson::to_json(@aiger.sha256_hex(cla_bin)),
    "rca_vs_cla_equivalent": ToJson::to_json(eq.equivalent),
    "rca_vs_cla_status": ToJson::to_json(eq.status),
    "rca_vs_buggy_equivalent": ToJson::to_json(neq.equivalent),
    "buggy_cex_len": ToJson::to_json(neq.counterexample_inputs.length()),
    "cla_audit_certified": ToJson::to_json(cert.certified),
  }
  Ok(summary.stringify())
}

///|
fn main {
  match run_demo() {
    Ok(out) => println(out)
    Err(e) => println(ToJson::to_json(e).stringify())
  }
}
