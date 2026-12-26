///|
fn empty_aig() -> Aig {
  {
    maxvar: 0,
    inputs: [],
    latches: [],
    outputs: [],
    bad: [],
    constraints: [],
    justice: [],
    fairness: [],
    ands: [],
    symbols: [],
    comments: [],
  }
}

///|
fn finalize_infallible(b : AigBuilder) -> Aig {
  match b.build() {
    Ok(aig) => aig
    Err(_) => empty_aig()
  }
}

///|
/// Build a clean-room 1-bit Half Adder (`sum = a ^ b`, `cout = a & b`).
pub fn make_half_adder() -> Aig {
  let b = AigBuilder::new()
  let a = b.add_input(name="a")
  let x = b.add_input(name="b")
  let sum = b.mk_xor(a, x)
  let cout = b.mk_and(a, x)
  let _ = b.add_output(sum, name="sum")
  let _ = b.add_output(cout, name="cout")
  b.add_comment("1-bit Half Adder (original Apache-2.0 benchmark)")
  finalize_infallible(b)
}

///|
/// Build a clean-room 1-bit Full Adder (`a, b, cin -> sum, cout`).
pub fn make_full_adder() -> Aig {
  let b = AigBuilder::new()
  let a = b.add_input(name="a")
  let x = b.add_input(name="b")
  let cin = b.add_input(name="cin")
  let ax = b.mk_xor(a, x)
  let sum = b.mk_xor(ax, cin)
  let cout = b.mk_or(b.mk_and(a, x), b.mk_and(cin, ax))
  let _ = b.add_output(sum, name="sum")
  let _ = b.add_output(cout, name="cout")
  b.add_comment("1-bit Full Adder (original Apache-2.0 benchmark)")
  finalize_infallible(b)
}

///|
/// Build an `n`-bit Ripple-Carry Adder (`a[0..n], b[0..n], cin -> sum[0..n], cout`).
pub fn make_ripple_carry_adder(bits : Int32) -> Result[Aig, AigerError] {
  if bits < 1 || bits > 64 {
    return Err(
      InvalidArgument(
        "adder bit width must be in 1..=64, got " + bits.to_string(),
      ),
    )
  }
  let b = AigBuilder::new()
  let av : Array[Int32] = []
  let bv : Array[Int32] = []
  for i in 0..<bits {
    av.push(b.add_input(name="a_" + i.to_string()))
  }
  for i in 0..<bits {
    bv.push(b.add_input(name="b_" + i.to_string()))
  }
  let mut carry = b.add_input(name="cin")
  for i in 0..<bits {
    let p = b.mk_xor(av[i], bv[i])
    let g = b.mk_and(av[i], bv[i])
    let sum = b.mk_xor(p, carry)
    let _ = b.add_output(sum, name="sum_" + i.to_string())
    carry = b.mk_or(g, b.mk_and(p, carry))
  }
  let _ = b.add_output(carry, name="cout")
  b.add_comment(
    bits.to_string() + "-bit Ripple-Carry Adder (original Apache-2.0)",
  )
  b.build()
}

///|
/// Build an `n`-bit Carry-Lookahead (parallel prefix) Adder, functionally identical to
/// `make_ripple_carry_adder(bits)` with strictly shallower combinational logic depth for `bits >= 4`.
pub fn make_carry_lookahead_adder(bits : Int32) -> Result[Aig, AigerError] {
  if bits < 1 || bits > 64 {
    return Err(
      InvalidArgument(
        "adder bit width must be in 1..=64, got " + bits.to_string(),
      ),
    )
  }
  let b = AigBuilder::new()
  let av : Array[Int32] = []
  let bv : Array[Int32] = []
  for i in 0..<bits {
    av.push(b.add_input(name="a_" + i.to_string()))
  }
  for i in 0..<bits {
    bv.push(b.add_input(name="b_" + i.to_string()))
  }
  let cin = b.add_input(name="cin")

  // Bit-level generate g[i] = a[i] & b[i], propagate p[i] = a[i] ^ b[i]
  let g_init : Array[Int32] = []
  let p_init : Array[Int32] = []
  for i in 0..<bits {
    g_init.push(b.mk_and(av[i], bv[i]))
    p_init.push(b.mk_xor(av[i], bv[i]))
  }

  // Kogge-Stone parallel prefix carry computation (O(log bits) depth)
  let g = Array::makei(bits, fn(i) { g_init[i] })
  let p = Array::makei(bits, fn(i) { p_init[i] })
  let mut dist = 1
  while dist < bits {
    let next_g = Array::makei(bits, fn(i) { g[i] })
    let next_p = Array::makei(bits, fn(i) { p[i] })
    for i in dist..<bits {
      next_g[i] = b.mk_or(g[i], b.mk_and(p[i], g[i - dist]))
      next_p[i] = b.mk_and(p[i], p[i - dist])
    }
    for i in 0..<bits {
      g[i] = next_g[i]
      p[i] = next_p[i]
    }
    dist = dist << 1
  }

  let mut prev_carry = cin
  for i in 0..<bits {
    let sum = b.mk_xor(p_init[i], prev_carry)
    let _ = b.add_output(sum, name="sum_" + i.to_string())
    prev_carry = b.mk_or(g[i], b.mk_and(p[i], cin))
  }
  let _ = b.add_output(prev_carry, name="cout")
  b.add_comment(
    bits.to_string() +
    "-bit Kogge-Stone Carry-Lookahead Adder (original Apache-2.0)",
  )
  b.build()
}

///|
/// Build an `n`-bit Ripple-Carry Adder with a subtle injected single-bit carry bug on the MSB
/// (useful for verifying miter SAT counterexample discovery).
pub fn make_buggy_adder(bits : Int32) -> Result[Aig, AigerError] {
  if bits < 2 || bits > 64 {
    return Err(
      InvalidArgument(
        "buggy adder bit width must be in 2..=64, got " + bits.to_string(),
      ),
    )
  }
  let b = AigBuilder::new()
  let av : Array[Int32] = []
  let bv : Array[Int32] = []
  for i in 0..<bits {
    av.push(b.add_input(name="a_" + i.to_string()))
  }
  for i in 0..<bits {
    bv.push(b.add_input(name="b_" + i.to_string()))
  }
  let mut carry = b.add_input(name="cin")
  for i in 0..<bits {
    let p = b.mk_xor(av[i], bv[i])
    let g = b.mk_and(av[i], bv[i])
    let sum = b.mk_xor(p, carry)
    let _ = b.add_output(sum, name="sum_" + i.to_string())
    if i == bits - 1 {
      // Injected fault: drops propagate-carry term when all inputs are 1 on the MSB
      let fault_mask = b.mk_and(av[i], b.mk_and(bv[i], carry))
      let correct_cout = b.mk_or(g, b.mk_and(p, carry))
      carry = b.mk_xor(correct_cout, fault_mask)
    } else {
      carry = b.mk_or(g, b.mk_and(p, carry))
    }
  }
  let _ = b.add_output(carry, name="cout")
  b.add_comment(
    bits.to_string() + "-bit Buggy Adder (fault-injection equivalence test)",
  )
  b.build()
}

///|
/// Build an `n`-bit unsigned magnitude comparator (`a < b`, `a == b`, `a > b`).
pub fn make_comparator_circuit(bits : Int32) -> Result[Aig, AigerError] {
  if bits < 1 || bits > 32 {
    return Err(
      InvalidArgument(
        "comparator bit width must be in 1..=32, got " + bits.to_string(),
      ),
    )
  }
  let b = AigBuilder::new()
  let av : Array[Int32] = []
  let bv : Array[Int32] = []
  for i in 0..<bits {
    av.push(b.add_input(name="a_" + i.to_string()))
  }
  for i in 0..<bits {
    bv.push(b.add_input(name="b_" + i.to_string()))
  }
  let mut eq = LIT_TRUE
  let mut lt = LIT_FALSE
  let mut gt = LIT_FALSE
  let mut i = bits - 1
  while i >= 0 {
    let bit_eq = b.mk_xnor(av[i], bv[i])
    let bit_lt = b.mk_and(lit_not(av[i]), bv[i])
    let bit_gt = b.mk_and(av[i], lit_not(bv[i]))
    lt = b.mk_or(lt, b.mk_and(eq, bit_lt))
    gt = b.mk_or(gt, b.mk_and(eq, bit_gt))
    eq = b.mk_and(eq, bit_eq)
    i = i - 1
  }
  let _ = b.add_output(lt, name="lt")
  let _ = b.add_output(eq, name="eq")
  let _ = b.add_output(gt, name="gt")
  b.add_comment(
    bits.to_string() +
    "-bit Unsigned Magnitude Comparator (original Apache-2.0)",
  )
  b.build()
}

///|
/// Build an `n`-bit sequential binary counter with `enable` input, synchronous reset to `0`,
/// and an AIGER 1.9 `bad` state property firing when `count == bad_value`.
/// Reachable in exactly `bad_value` cycles when `enable` is held HIGH.
pub fn make_mod_counter_safety(
  bits : Int32,
  bad_value : Int32,
) -> Result[Aig, AigerError] {
  if bits < 1 || bits > 16 {
    return Err(
      InvalidArgument(
        "counter bit width must be in 1..=16, got " + bits.to_string(),
      ),
    )
  }
  let max_val = (1 << bits) - 1
  if bad_value < 0 || bad_value > max_val {
    return Err(
      InvalidArgument(
        "bad_value " +
        bad_value.to_string() +
        " out of range 0.." +
        max_val.to_string(),
      ),
    )
  }
  let b = AigBuilder::new()
  let en = b.add_input(name="en")
  let latch_ids : Array[Int32] = []
  let q : Array[Int32] = []
  for i in 0..<bits {
    let (idx, lit) = b.add_latch(reset=ResetZero, name="cnt_" + i.to_string())
    latch_ids.push(idx)
    q.push(lit)
  }
  let mut carry = en
  for i in 0..<bits {
    let next_q = b.mk_xor(q[i], carry)
    carry = b.mk_and(q[i], carry)
    let _ = b.set_latch_next(latch_ids[i], next_q)
    let _ = b.add_output(q[i], name="q_" + i.to_string())
  }
  let bad_terms : Array[Int32] = []
  for i in 0..<bits {
    if ((bad_value >> i) & 1) != 0 {
      bad_terms.push(q[i])
    } else {
      bad_terms.push(lit_not(q[i]))
    }
  }
  let is_bad = b.mk_and_many(bad_terms)
  let _ = b.add_bad(is_bad, name="cnt_eq_" + bad_value.to_string())
  b.add_comment(
    bits.to_string() +
    "-bit Sequential Counter Safety Benchmark (bad at count=" +
    bad_value.to_string() +
    ")",
  )
  b.build()
}

///|
/// Build a full AIGER 1.9 showcase sequential Traffic-Light Mutual-Exclusion Arbiter
/// exercising ALL AIGER 1.9 features:
/// - `ResetZero`, `ResetOne`, and `ResetUndef` latches
/// - `O` primary outputs (`ns_green`, `ew_green`)
/// - `B` safety bad state (`both_green` = `ns_green & ew_green`, proven safe/unreachable!)
/// - `C` invariant environment constraint (`!(req_ns & emergency_lock)` or valid sensor input)
/// - `J` justice (liveness) property (`ns_green` infinitely often)
/// - `F` fairness constraint (`req_ns` infinitely often)
/// - Full symbol table (`i`, `l`, `o`, `b`, `c`, `j`, `f`) and comments
pub fn make_traffic_light_fsm() -> Aig {
  let b = AigBuilder::new()
  let req_ns = b.add_input(name="req_ns")
  let req_ew = b.add_input(name="req_ew")
  let fault_inj = b.add_input(name="sensor_fault")

  // Latch 0: ns_green starts at 1 (ResetOne)
  let (l_ns, ns_g) = b.add_latch(reset=ResetOne, name="ns_green")
  // Latch 1: ew_green starts at 0 (ResetZero)
  let (l_ew, ew_g) = b.add_latch(reset=ResetZero, name="ew_green")
  // Latch 2: turn_pref starts uninitialized (ResetUndef, AIGER 1.9!)
  let (l_turn, turn) = b.add_latch(reset=ResetUndef, name="turn_pref")

  // Under valid environment (!sensor_fault), grant mutually exclusive green lights:
  // If req_ew & (!req_ns | turn) -> switch to EW; else NS stays/becomes green.
  let grant_ew_raw = b.mk_and(req_ew, b.mk_or(lit_not(req_ns), turn))
  let next_ew = b.mk_or(grant_ew_raw, fault_inj)
  let next_ns = b.mk_or(lit_not(grant_ew_raw), fault_inj)
  let next_turn = lit_not(turn)

  let _ = b.set_latch_next(l_ns, next_ns)
  let _ = b.set_latch_next(l_ew, next_ew)
  let _ = b.set_latch_next(l_turn, next_turn)

  let _ = b.add_output(ns_g, name="out_ns_green")
  let _ = b.add_output(ew_g, name="out_ew_green")

  // Bad state: mutual exclusion violation (both lights green simultaneously)
  let both_green = b.mk_and(ns_g, ew_g)
  let _ = b.add_bad(both_green, name="mutex_violation")

  // Environment invariant constraint: sensor_fault is always FALSE
  let _ = b.add_constraint(lit_not(fault_inj), name="no_sensor_fault")

  // Justice (liveness): NS and EW each eventually receive green
  let _ = b.add_justice([ns_g], name="ns_liveness")
  // Fairness: requests arrive infinitely often
  let _ = b.add_fairness(req_ns, name="fair_req_ns")

  b.add_comment(
    "AIGER 1.9 Traffic-Light Mutual-Exclusion Arbiter (original Apache-2.0)",
  )
  b.add_comment(
    "Exercises M I L O A B C J F + ResetZero/ResetOne/ResetUndef + symbols",
  )
  finalize_infallible(b)
}

///|
/// List built-in clean-room benchmark circuit names supported by `generate_circuit`.
pub fn available_circuits() -> Array[String] {
  [
    "half_adder", "full_adder", "adder4_ripple", "adder4_cla", "adder4_buggy", "adder8_ripple",
    "adder8_cla", "comparator4", "counter3_bad5", "traffic_light_19",
  ]
}

///|
/// Generate a built-in original clean-room benchmark circuit by name.
pub fn generate_circuit(name : String) -> Result[Aig, AigerError] {
  match name {
    "half_adder" => Ok(make_half_adder())
    "full_adder" => Ok(make_full_adder())
    "adder4_ripple" => make_ripple_carry_adder(4)
    "adder4_cla" => make_carry_lookahead_adder(4)
    "adder4_buggy" => make_buggy_adder(4)
    "adder8_ripple" => make_ripple_carry_adder(8)
    "adder8_cla" => make_carry_lookahead_adder(8)
    "comparator4" => make_comparator_circuit(4)
    "counter3_bad5" => make_mod_counter_safety(3, 5)
    "traffic_light_19" => Ok(make_traffic_light_fsm())
    _ =>
      Err(
        InvalidArgument(
          "unknown benchmark circuit '" +
          name +
          "' (available: half_adder, full_adder, adder4_ripple, adder4_cla, adder4_buggy, adder8_ripple, adder8_cla, comparator4, counter3_bad5, traffic_light_19)",
        ),
      )
  }
}
