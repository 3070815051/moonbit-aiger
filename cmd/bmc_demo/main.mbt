///|
fn main {
  let cnt = @aiger.make_mod_counter_safety(3, 5).unwrap()
  let cnt_bmc = @aiger.check_bmc(cnt, 6).unwrap()

  let fsm = @aiger.make_traffic_light_fsm()
  let fsm_bmc = @aiger.check_bmc(fsm, 8).unwrap()
  let fsm_cert = @aiger.audit_aig(fsm, sim_samples=32).unwrap()

  let summary : Json = {
    "demo": ToJson::to_json("sequential_bmc_aiger19"),
    "counter3_bad5_cex_found": ToJson::to_json(cnt_bmc.counterexample_found),
    "counter3_bad5_failing_step": ToJson::to_json(cnt_bmc.failing_step),
    "counter3_bad5_witness_ok": ToJson::to_json(cnt_bmc.witness_replayed_ok),
    "traffic_light_19_safe_up_to": ToJson::to_json(fsm_bmc.safe_up_to),
    "traffic_light_19_cex_found": ToJson::to_json(fsm_bmc.counterexample_found),
    "traffic_light_19_certified": ToJson::to_json(fsm_cert.certified),
    "traffic_light_19_sha256": ToJson::to_json(
      fsm_cert.stats.sha256_canonical_aig,
    ),
  }
  println(summary.stringify())
}
