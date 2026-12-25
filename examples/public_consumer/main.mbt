///|
fn main {
  let rca = @aiger.make_ripple_carry_adder(4).unwrap()
  let cla = @aiger.make_carry_lookahead_adder(4).unwrap()
  let fsm = @aiger.make_traffic_light_fsm()
  let cnt = @aiger.make_mod_counter_safety(3, 5).unwrap()

  // 1. ASCII <-> Binary round-trip on AIGER 1.9 FSM
  let aag_txt = @aiger.encode_ascii(fsm).unwrap()
  let fsm_from_aag = @aiger.parse_ascii(aag_txt).unwrap()
  let aig_bin = @aiger.encode_binary(fsm_from_aag).unwrap()
  let fsm_from_aig = @aiger.parse_binary(aig_bin).unwrap()
  let roundtrip_exact = fsm_from_aig == fsm

  // 2. Strash & COI
  let strashed = @aiger.strash(cla).unwrap()
  let coi = @aiger.prune_coi(strashed).unwrap()

  // 3. Combinational miter SAT equivalence & diff
  let eq = @aiger.check_combinational_equiv(rca, cla).unwrap()
  let diff = @aiger.diff_aigs(rca, cla).unwrap()

  // 4. Sequential BMC counterexample + safe check
  let bmc_cnt = @aiger.check_bmc(cnt, 6).unwrap()
  let bmc_fsm = @aiger.check_bmc(fsm, 8).unwrap()

  // 5. Tseitin CNF + Audit certificate + SVG & HTML
  let cnf = @aiger.to_dimacs_cnf(fsm).unwrap()
  let cert = @aiger.audit_aig(fsm, sim_samples=32).unwrap()
  let svg = @aiger.render_dag_svg(fsm, title="Public Consumer FSM").unwrap()
  let html = @aiger.render_html_report(fsm, cert, title="Public Consumer Report").unwrap()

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
  println(payload.stringify())
}
