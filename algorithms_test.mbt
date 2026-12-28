///|
test "AigBuilder structural hashing deduplicates gates and applies boolean laws" {
  let b = @aiger.AigBuilder::new()
  let x = b.add_input(name="x")
  let y = b.add_input(name="y")
  assert_eq(b.mk_and(@aiger.LIT_FALSE, x), @aiger.LIT_FALSE)
  assert_eq(b.mk_and(@aiger.LIT_TRUE, x), x)
  assert_eq(b.mk_and(x, x), x)
  assert_eq(b.mk_and(x, @aiger.lit_not(x)), @aiger.LIT_FALSE)

  // Commutativity and structural hashing reuse the exact same literal
  let g1 = b.mk_and(x, y)
  let g2 = b.mk_and(y, x)
  assert_eq(g1, g2)
  let _ = b.add_output(g1, name="xy")
  let aig = b.build().unwrap()
  assert_eq(aig.ands.length(), 1)
}

///|
test "strash collapses redundant duplicate gates and constant-folds dead subtrees" {
  // Unoptimized .aag computing identical (x & y) twice and ANDing with (z & !z) = 0
  let messy =
    #|aag 7 3 0 2 4
    #|2
    #|4
    #|6
    #|12
    #|14
    #|8 4 2
    #|10 2 4
    #|12 8 10
    #|14 6 7
    #|i0 x
    #|i1 y
    #|i2 z
    #|o0 xy
    #|o1 zero
    #|
  let orig = @aiger.parse_ascii(messy).unwrap()
  assert_eq(orig.ands.length(), 4)

  let opt = @aiger.strash(orig).unwrap()
  // Only 1 AND gate remains (x & y), output 1 folded to const 0!
  assert_eq(opt.ands.length(), 1)
  assert_eq(opt.outputs[1], @aiger.LIT_FALSE)
  assert_eq(@aiger.truth_table(orig).unwrap(), @aiger.truth_table(opt).unwrap())
}

///|
test "prune_coi removes dead inputs, dead latches, and dead gates while preserving semantics" {
  let b = @aiger.AigBuilder::new()
  let live_in = b.add_input(name="live_in")
  let dead_in = b.add_input(name="dead_in")
  let (l_live, q_live) = b.add_latch(reset=@aiger.ResetZero, name="q_live")
  let (l_dead, q_dead) = b.add_latch(reset=@aiger.ResetOne, name="q_dead")
  let _ = b.set_latch_next(l_live, b.mk_xor(q_live, live_in))
  let _ = b.set_latch_next(l_dead, b.mk_and(q_dead, dead_in))
  let _ = b.add_output(q_live, name="out_q")
  let full = b.build().unwrap()

  let coi = @aiger.prune_coi(full).unwrap()
  assert_eq(coi.kept_input_indices, [0])
  assert_eq(coi.kept_latch_indices, [0])
  assert_eq(coi.removed_inputs, 1)
  assert_eq(coi.removed_latches, 1)
  assert_eq(coi.aig.inputs.length(), 1)
  assert_eq(coi.aig.latches.length(), 1)
  assert_eq(coi.aig.symbol_for(@aiger.SymInput, 0), Some("live_in"))
  assert_eq(coi.aig.symbol_for(@aiger.SymLatch, 0), Some("q_live"))
  assert_eq(coi.aig.symbol_for(@aiger.SymOutput, 0), Some("out_q"))
}

///|
test "exhaustive 64-bit truth table and formal SAT miter: 4-bit ripple vs carry-lookahead adder" {
  let rca = @aiger.make_ripple_carry_adder(4).unwrap()
  let cla = @aiger.make_carry_lookahead_adder(4).unwrap()
  let buggy = @aiger.make_buggy_adder(4).unwrap()

  // CLA has strictly shallower logic depth than RCA for 4-bit addition
  let rca_depth = @aiger.compute_logic_depth(rca).unwrap()
  let cla_depth = @aiger.compute_logic_depth(cla).unwrap()
  assert_true(cla_depth < rca_depth)

  // Exhaustive 2^9 = 512 truth-table rows match arithmetic (a + b + cin)
  let tt_rca = @aiger.truth_table(rca).unwrap()
  let tt_cla = @aiger.truth_table(cla).unwrap()
  assert_eq(tt_rca.length(), 512)
  assert_eq(tt_rca, tt_cla)
  for row in 0..<512 {
    let a = row & 0xF
    let bv = (row >> 4) & 0xF
    let cin = (row >> 8) & 1
    let expected = a + bv + cin
    let mut got = 0
    for bit in 0..<5 {
      if tt_rca[row][bit] {
        got = got | (1 << bit)
      }
    }
    assert_eq(got, expected)
  }

  // Formal SAT miter proves RCA == CLA
  let eq_res = @aiger.check_combinational_equiv(rca, cla).unwrap()
  assert_true(eq_res.equivalent)

  // Formal SAT miter detects the injected carry fault in buggy adder and verifies counterexample
  let neq_res = @aiger.check_combinational_equiv(rca, buggy).unwrap()
  assert_true(!neq_res.equivalent)
  assert_eq(neq_res.counterexample_inputs.length(), 9)
  assert_true(neq_res.outputs_a != neq_res.outputs_b)
}

///|
test "8-bit ripple vs Kogge-Stone CLA formal SAT miter equivalence" {
  let rca8 = @aiger.make_ripple_carry_adder(8).unwrap()
  let cla8 = @aiger.make_carry_lookahead_adder(8).unwrap()
  let d_rca = @aiger.compute_logic_depth(rca8).unwrap()
  let d_cla = @aiger.compute_logic_depth(cla8).unwrap()
  assert_true(d_cla < d_rca)
  let eq8 = @aiger.check_combinational_equiv(rca8, cla8).unwrap()
  assert_true(eq8.equivalent)
}

///|
test "4-bit magnitude comparator exhaustive truth table" {
  let cmp4 = @aiger.make_comparator_circuit(4).unwrap()
  let tt = @aiger.truth_table(cmp4).unwrap()
  assert_eq(tt.length(), 256)
  for row in 0..<256 {
    let a = row & 0xF
    let b = (row >> 4) & 0xF
    assert_eq(tt[row][0], a < b)
    assert_eq(tt[row][1], a == b)
    assert_eq(tt[row][2], a > b)
  }
}

///|
test "sequential BMC finds exact counterexample at step 5 and replays HWMCC witness" {
  let cnt = @aiger.make_mod_counter_safety(3, 5).unwrap()
  // Safe for steps 0..4 (k=5 timeframes: t=0,1,2,3,4)
  let safe5 = @aiger.check_bmc(cnt, 5).unwrap()
  assert_true(!safe5.counterexample_found)
  assert_eq(safe5.safe_up_to, 5)

  // Reaches count=5 at exact timeframe t=5 (6 timeframes: t=0..5)
  let fail6 = @aiger.check_bmc(cnt, 6).unwrap()
  assert_true(fail6.counterexample_found)
  assert_eq(fail6.failing_step, Some(5))
  assert_eq(fail6.failing_bad_index, Some(0))
  assert_true(fail6.witness_replayed_ok)
  assert_eq(fail6.input_cycles.length(), 6)

  // Replay exact HWMCC text witness format
  let witness_txt = "1\nb0\n000\n1\n1\n1\n1\n1\n0\n.\n"
  let replay = @aiger.replay_witness(cnt, witness_txt).unwrap()
  assert_true(replay.valid_witness)
  assert_eq(replay.first_bad_cycle, Some(5))
}

///|
test "AIGER 1.9 traffic light FSM mutex safety holds under invariant constraint" {
  let fsm = @aiger.make_traffic_light_fsm()
  let res = @aiger.check_bmc(fsm, 8).unwrap()
  assert_true(!res.counterexample_found)
  assert_eq(res.safe_up_to, 8)

  // Drop the environment invariant constraint -> sensor_fault allows mutex violation at t=1!
  let unconstrained : @aiger.Aig = {
    maxvar: fsm.maxvar,
    inputs: fsm.inputs,
    latches: fsm.latches,
    outputs: fsm.outputs,
    bad: fsm.bad,
    constraints: [],
    justice: fsm.justice,
    fairness: fsm.fairness,
    ands: fsm.ands,
    symbols: [],
    comments: [],
  }
  let fail = @aiger.check_bmc(unconstrained, 4).unwrap()
  assert_true(fail.counterexample_found)
  assert_eq(fail.failing_step, Some(1))
  assert_true(fail.witness_replayed_ok)
}

///|
test "check_bmc -> format_aiger_witness -> replay_witness round-trip and combinational BMC" {
  let cnt = @aiger.make_mod_counter_safety(3, 5).unwrap()
  let safe5 = @aiger.check_bmc(cnt, 5).unwrap()
  assert_true(
    @aiger.format_aiger_witness(safe5) is Err(@aiger.InvalidArgument(_)),
  )

  let bmc = @aiger.check_bmc(cnt, 6).unwrap()
  let witness_txt = @aiger.format_aiger_witness(bmc).unwrap()
  assert_true(witness_txt.has_prefix("1\nb0\n000\n"))
  assert_true(witness_txt.has_suffix(".\n"))
  let rep = @aiger.replay_witness(cnt, witness_txt).unwrap()
  assert_true(rep.valid_witness)
  assert_eq(rep.first_bad_cycle, Some(5))

  // UTF-16 LE BOM witness bytes also replay cleanly
  let le_arr : Array[Byte] = [b'\xFF', b'\xFE']
  for ch in witness_txt {
    let cp = ch.to_int()
    le_arr.push((cp & 0xFF).to_byte())
    le_arr.push(((cp >> 8) & 0xFF).to_byte())
  }
  let rep_u16 = @aiger.replay_witness_bytes(cnt, Bytes::from_array(le_arr)).unwrap()
  assert_true(rep_u16.valid_witness)
  assert_eq(rep_u16.first_bad_cycle, Some(5))

  // Combinational AIGER 1.9 circuit (L == 0, B == 1) with BMC
  let b = @aiger.AigBuilder::new()
  let a = b.add_input(name="a")
  let c = b.add_input(name="c")
  let _ = b.add_bad(b.mk_and(a, c), name="both_high")
  let comb_bad = b.build().unwrap()
  let comb_bmc = @aiger.check_bmc(comb_bad, 1).unwrap()
  assert_true(comb_bmc.counterexample_found)
  assert_eq(comb_bmc.failing_step, Some(0))
  assert_true(comb_bmc.witness_replayed_ok)
}

///|
test "prune_coi with include_outputs=false retains only AIGER 1.9 property cones" {
  let b = @aiger.AigBuilder::new()
  let x = b.add_input(name="x_prop")
  let y = b.add_input(name="y_out_only")
  let _ = b.add_output(y, name="out_only")
  let _ = b.add_bad(x, name="bad_x")
  let aig = b.build().unwrap()

  let coi = @aiger.prune_coi(aig, include_outputs=false).unwrap()
  assert_eq(coi.aig.outputs.length(), 0)
  assert_eq(coi.aig.bad.length(), 1)
  assert_eq(coi.aig.inputs.length(), 1)
  assert_eq(coi.removed_inputs, 1)
  assert_eq(coi.aig.symbol_for(@aiger.SymInput, 0), Some("x_prop"))
  assert_eq(coi.aig.symbol_for(@aiger.SymBad, 0), Some("bad_x"))
}
