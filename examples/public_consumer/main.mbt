///|
fn run_consumer() -> Result[String, @aiger.AigerError] {
  let rca = match @aiger.make_ripple_carry_adder(4) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cla = match @aiger.make_carry_lookahead_adder(4) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let fsm = @aiger.make_traffic_light_fsm()
  let cnt = match @aiger.make_mod_counter_safety(3, 5) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  // 1. ASCII <-> Binary round-trip on AIGER 1.9 FSM
  let aag_txt = match @aiger.encode_ascii(fsm) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let fsm_from_aag = match @aiger.parse_ascii(aag_txt) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let aig_bin = match @aiger.encode_binary(fsm_from_aag) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let fsm_from_aig = match @aiger.parse_binary(aig_bin) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let roundtrip_exact = fsm_from_aig == fsm

  // 2. Strash & COI
  let strashed = match @aiger.strash(cla) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let coi = match @aiger.prune_coi(strashed) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  // 3. Combinational miter SAT equivalence & diff
  let eq = match @aiger.check_combinational_equiv(rca, cla) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let diff = match @aiger.diff_aigs(rca, cla) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  // 4. Sequential BMC counterexample + safe check
  let bmc_cnt = match @aiger.check_bmc(cnt, 6) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let bmc_fsm = match @aiger.check_bmc(fsm, 8) {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  // 5. Tseitin CNF + Audit certificate + SVG & HTML
  let cnf = match @aiger.to_dimacs_cnf(fsm) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cert = match @aiger.audit_aig(fsm, sim_samples=32) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let svg = match @aiger.render_dag_svg(fsm, title="Public Consumer FSM") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let html = match
    @aiger.render_html_report(fsm, cert, title="Public Consumer Report") {
    Ok(v) => v
    Err(e) => return Err(e)
  }

  let payload : Json = {
    "ok": ToJson::to_json(true),
    "roundtrip_exact": ToJson::to_json(roundtrip_exact),
    "fsm_aig_bytes": ToJson::to_json(aig_bin.length()),
    "fsm_sha256_hex": ToJson::to_json(cert.stats.sha256_canonical_aig),
    "cla_coi_ands": ToJson::to_json(coi.aig.ands.length()),
    "rca_cla_equivalent": ToJson::to_json(eq.equivalent),
    "diff_equivalent": ToJson::to_json(diff.semantically_equivalent),
    "bmc_counter_step": ToJson::to_json(bmc_cnt.failing_step),
    "bmc_fsm_safe_up_to": ToJson::to_json(bmc_fsm.safe_up_to),
    "cnf_clauses": ToJson::to_json(cnf.clauses.length()),
    "certified": ToJson::to_json(cert.certified),
    "svg_bytes": ToJson::to_json(svg.length()),
    "html_bytes": ToJson::to_json(html.length()),
  }
  Ok(payload.stringify())
}

///|
fn main {
  match run_consumer() {
    Ok(out) => println(out)
    Err(e) => println(ToJson::to_json(e).stringify())
  }
}
