///|
/// Result of 64-bit word-parallel combinational evaluation (up to 64 patterns in one pass).
#derive(Debug, Eq, ToJson)
pub(all) struct SimWordResult {
  outputs : Array[UInt64]
  bad : Array[UInt64]
  constraints : Array[UInt64]
  fairness : Array[UInt64]
  justice : Array[Array[UInt64]]
}

///|
/// Single-cycle boolean evaluation snapshot for combinational or sequential simulation.
#derive(Debug, Eq, ToJson)
pub(all) struct SimCycleResult {
  outputs : Array[Bool]
  bad : Array[Bool]
  constraints : Array[Bool]
  fairness : Array[Bool]
  justice : Array[Array[Bool]]
  latch_values : Array[Bool]
  next_latches : Array[Bool]
}

///|
/// Complete multi-cycle sequential trace and AIGER 1.9 safety/constraint witness report.
#derive(Debug, Eq, ToJson)
pub(all) struct SimTraceResult {
  cycles : Array[SimCycleResult]
  bad_hits : Array[(Int32, Int32)]
  constraint_violated_at : Int32?
  first_bad_cycle : Int32?
  valid_witness : Bool
}

///|
/// Parsed HWMCC AIGER witness trace (`status`, property tag, initial latch bits, cycle input bits).
#derive(Debug, Eq, ToJson)
pub(all) struct AigerWitness {
  status : String
  property_tag : String
  init_latches : Array[Bool]
  input_cycles : Array[Array[Bool]]
}

///|
const ALL_ONES_U64 : UInt64 = 0xFFFF_FFFF_FFFF_FFFFUL

///|
fn eval_lit_u64(vals : FixedArray[UInt64], lit : Int32) -> UInt64 {
  let base = vals[lit >> 1]
  if (lit & 1) != 0 {
    base ^ ALL_ONES_U64
  } else {
    base
  }
}

///|
fn eval_lit_bool(vals : FixedArray[Bool], lit : Int32) -> Bool {
  let base = vals[lit >> 1]
  if (lit & 1) != 0 {
    !base
  } else {
    base
  }
}

///|
/// Evaluate up to 64 combinational input patterns in parallel using 64-bit `UInt64` bit-slicing.
/// Rejects sequential circuits (`L > 0`) or mismatched input word array length fail-closed.
pub fn simulate_comb_words(
  aig : Aig,
  input_words : Array[UInt64],
) -> Result[SimWordResult, AigerError] {
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  if !canon.is_combinational() {
    return Err(
      DimensionMismatch(
        "simulate_comb_words requires combinational AIG (L == 0), found L=" +
        canon.latches.length().to_string(),
      ),
    )
  }
  if input_words.length() != canon.inputs.length() {
    return Err(
      DimensionMismatch(
        "expected " +
        canon.inputs.length().to_string() +
        " input words, got " +
        input_words.length().to_string(),
      ),
    )
  }
  let vals : FixedArray[UInt64] = FixedArray::make(canon.maxvar + 1, 0UL)
  for i in 0..<input_words.length() {
    vals[i + 1] = input_words[i]
  }
  for g in canon.ands {
    vals[g.lhs >> 1] = eval_lit_u64(vals, g.rhs0) & eval_lit_u64(vals, g.rhs1)
  }
  let outputs = Array::makei(canon.outputs.length(), fn(i) {
    eval_lit_u64(vals, canon.outputs[i])
  })
  let bad = Array::makei(canon.bad.length(), fn(i) {
    eval_lit_u64(vals, canon.bad[i])
  })
  let constraints = Array::makei(canon.constraints.length(), fn(i) {
    eval_lit_u64(vals, canon.constraints[i])
  })
  let fairness = Array::makei(canon.fairness.length(), fn(i) {
    eval_lit_u64(vals, canon.fairness[i])
  })
  let justice : Array[Array[UInt64]] = []
  for prop in canon.justice {
    justice.push(
      Array::makei(prop.length(), fn(i) { eval_lit_u64(vals, prop[i]) }),
    )
  }
  Ok({ outputs, bad, constraints, fairness, justice, })
}

///|
/// Evaluate a single combinational input vector (`Array[Bool]`).
pub fn simulate_comb_single(
  aig : Aig,
  input_bits : Array[Bool],
) -> Result[SimCycleResult, AigerError] {
  let words = Array::makei(input_bits.length(), fn(i) {
    if input_bits[i] {
      1UL
    } else {
      0UL
    }
  })
  let res = match simulate_comb_words(aig, words) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  let outputs = Array::makei(res.outputs.length(), fn(i) {
    (res.outputs[i] & 1UL) != 0UL
  })
  let bad = Array::makei(res.bad.length(), fn(i) { (res.bad[i] & 1UL) != 0UL })
  let constraints = Array::makei(res.constraints.length(), fn(i) {
    (res.constraints[i] & 1UL) != 0UL
  })
  let fairness = Array::makei(res.fairness.length(), fn(i) {
    (res.fairness[i] & 1UL) != 0UL
  })
  let justice : Array[Array[Bool]] = []
  for prop in res.justice {
    justice.push(Array::makei(prop.length(), fn(i) { (prop[i] & 1UL) != 0UL }))
  }
  Ok({
    outputs,
    bad,
    constraints,
    fairness,
    justice,
    latch_values: [],
    next_latches: [],
  })
}

///|
/// Exhaustively evaluate all `2^I` truth-table rows of a combinational AIG (`I <= 12`)
/// using 64-bit word-parallel simulation batches.
/// Row `r` corresponds to input `i` having bit `(r >> i) & 1`.
pub fn truth_table(aig : Aig) -> Result[Array[Array[Bool]], AigerError] {
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  if !canon.is_combinational() {
    return Err(
      DimensionMismatch(
        "truth_table requires combinational AIG (L == 0), found L=" +
        canon.latches.length().to_string(),
      ),
    )
  }
  let ni = canon.inputs.length()
  if ni > 12 {
    return Err(
      InvalidArgument(
        "exhaustive truth_table supports I <= 12 (up to 4096 rows), got I=" +
        ni.to_string(),
      ),
    )
  }
  let total_rows = 1 << ni
  let rows : Array[Array[Bool]] = []
  let mut base = 0
  while base < total_rows {
    let chunk = if total_rows - base >= 64 { 64 } else { total_rows - base }
    let in_words : Array[UInt64] = Array::make(ni, 0UL)
    for bit in 0..<chunk {
      let pattern = base + bit
      let mask = 1UL << bit
      for i in 0..<ni {
        if ((pattern >> i) & 1) != 0 {
          in_words[i] = in_words[i] | mask
        }
      }
    }
    let res = match simulate_comb_words(canon, in_words) {
      Ok(r) => r
      Err(e) => return Err(e)
    }
    for bit in 0..<chunk {
      let mask = 1UL << bit
      let out_row = Array::makei(res.outputs.length(), fn(o) {
        (res.outputs[o] & mask) != 0UL
      })
      rows.push(out_row)
    }
    base = base + chunk
  }
  Ok(rows)
}

///|
/// Compute initial latch state vector from latch reset specifications, instantiating
/// uninitialized `ResetUndef` latches to `undef_val` (`ResetZero -> false`, `ResetOne -> true`).
pub fn init_latches_with_undef(aig : Aig, undef_val : Bool) -> Array[Bool] {
  Array::makei(aig.latches.length(), fn(i) {
    match aig.latches[i].reset {
      ResetOne => true
      ResetZero => false
      ResetUndef => undef_val
    }
  })
}

///|
/// Compute default initial latch state vector from latch reset specifications
/// (`ResetZero -> false`, `ResetOne -> true`, `ResetUndef -> false`).
pub fn default_init_latches(aig : Aig) -> Array[Bool] {
  init_latches_with_undef(aig, false)
}

///|
/// Run multi-cycle sequential simulation of an AIGER 1.0 / 1.9 circuit, validating
/// initial latch consistency against `ResetZero`/`ResetOne` (allowing arbitrary initial values
/// for `ResetUndef`), recording all outputs, latch transitions, bad-state hits, and invariant
/// constraint violations.
pub fn simulate_seq(
  aig : Aig,
  init_latches : Array[Bool],
  input_cycles : Array[Array[Bool]],
) -> Result[SimTraceResult, AigerError] {
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let ni = canon.inputs.length()
  let nl = canon.latches.length()
  if init_latches.length() != nl {
    return Err(
      DimensionMismatch(
        "expected " +
        nl.to_string() +
        " initial latch bits, got " +
        init_latches.length().to_string(),
      ),
    )
  }
  for l in 0..<nl {
    match canon.latches[l].reset {
      ResetZero =>
        if init_latches[l] {
          return Err(
            InvalidArgument(
              "latch " +
              l.to_string() +
              " has fixed ResetZero but init bit is true",
            ),
          )
        }
      ResetOne =>
        if !init_latches[l] {
          return Err(
            InvalidArgument(
              "latch " +
              l.to_string() +
              " has fixed ResetOne but init bit is false",
            ),
          )
        }
      ResetUndef => ()
    }
  }
  let cur_latches = Array::makei(nl, fn(i) { init_latches[i] })
  let vals : FixedArray[Bool] = FixedArray::make(canon.maxvar + 1, false)
  let cycles : Array[SimCycleResult] = []
  let bad_hits : Array[(Int32, Int32)] = []
  let mut constraint_violated_at : Int32? = None
  let mut first_bad_cycle : Int32? = None
  let mut valid_witness = false

  for t in 0..<input_cycles.length() {
    let in_vec = input_cycles[t]
    if in_vec.length() != ni {
      return Err(
        DimensionMismatch(
          "cycle " +
          t.to_string() +
          " expected " +
          ni.to_string() +
          " input bits, got " +
          in_vec.length().to_string(),
        ),
      )
    }
    vals[0] = false
    for i in 0..<ni {
      vals[i + 1] = in_vec[i]
    }
    for l in 0..<nl {
      vals[ni + l + 1] = cur_latches[l]
    }
    for g in canon.ands {
      vals[g.lhs >> 1] = eval_lit_bool(vals, g.rhs0) &&
        eval_lit_bool(vals, g.rhs1)
    }

    let outputs = Array::makei(canon.outputs.length(), fn(i) {
      eval_lit_bool(vals, canon.outputs[i])
    })
    let bad = Array::makei(canon.bad.length(), fn(i) {
      eval_lit_bool(vals, canon.bad[i])
    })
    let constraints = Array::makei(canon.constraints.length(), fn(i) {
      eval_lit_bool(vals, canon.constraints[i])
    })
    let fairness = Array::makei(canon.fairness.length(), fn(i) {
      eval_lit_bool(vals, canon.fairness[i])
    })
    let justice : Array[Array[Bool]] = []
    for prop in canon.justice {
      justice.push(
        Array::makei(prop.length(), fn(i) { eval_lit_bool(vals, prop[i]) }),
      )
    }
    let latch_snapshot = Array::makei(nl, fn(l) { cur_latches[l] })
    let next_latches = Array::makei(nl, fn(l) {
      eval_lit_bool(vals, canon.latches[l].next)
    })

    for c_ok in constraints {
      if !c_ok && constraint_violated_at == None {
        constraint_violated_at = Some(t)
      }
    }
    for b_idx in 0..<bad.length() {
      if bad[b_idx] {
        bad_hits.push((t, b_idx))
        if first_bad_cycle == None {
          first_bad_cycle = Some(t)
        }
        if constraint_violated_at == None {
          valid_witness = true
        }
      }
    }

    cycles.push({
      outputs,
      bad,
      constraints,
      fairness,
      justice,
      latch_values: latch_snapshot,
      next_latches,
    })
    for l in 0..<nl {
      cur_latches[l] = next_latches[l]
    }
  }

  Ok({
    cycles,
    bad_hits,
    constraint_violated_at,
    first_bad_cycle,
    valid_witness,
  })
}

///|
fn strip_leading_bom_str(text : String) -> String {
  if text.has_prefix("\u{FEFF}") {
    let sb = StringBuilder()
    let mut first = true
    for ch in text {
      if first {
        first = false
      } else {
        sb.write_char(ch)
      }
    }
    sb.to_string()
  } else {
    text
  }
}

///|
fn parse_bitstring_trit(
  line : String,
  line_no : Int32,
) -> Result[Array[Int32], AigerError] {
  let trits : Array[Int32] = []
  for ch in line {
    if ch == '0' {
      trits.push(0)
    } else if ch == '1' {
      trits.push(1)
    } else if ch == 'x' || ch == 'X' {
      trits.push(-1)
    } else {
      return Err(
        InvalidSyntax(
          line_no,
          "invalid witness bit character '" +
          ch.to_string() +
          "' (expected 0/1/x)",
        ),
      )
    }
  }
  Ok(trits)
}

///|
fn parse_witness_property_tags(
  tag_line : String,
  line_no : Int32,
) -> Result[Array[(Char, Int32)], AigerError] {
  let toks = match split_strict_spaces(tag_line, line_no) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let tags : Array[(Char, Int32)] = []
  for tok in toks {
    let chars : Array[Char] = []
    for ch in tok {
      chars.push(ch)
    }
    if chars.length() < 2 {
      return Err(
        InvalidSyntax(
          line_no,
          "invalid HWMCC witness property tag '" +
          tok +
          "' (expected b<n>, j<n>, or o<n>)",
        ),
      )
    }
    let prefix = chars[0]
    if prefix != 'b' && prefix != 'j' && prefix != 'o' {
      return Err(
        InvalidSyntax(
          line_no,
          "unknown HWMCC witness property prefix '" +
          prefix.to_string() +
          "' in '" +
          tok +
          "' (expected b, j, or o)",
        ),
      )
    }
    let idx_sb = StringBuilder()
    for i in 1..<chars.length() {
      idx_sb.write_char(chars[i])
    }
    let idx = match
      parse_uint_token(idx_sb.to_string(), line_no, AIGER_MAX_VAR) {
      Ok(v) => v
      Err(_) =>
        return Err(
          InvalidSyntax(
            line_no,
            "invalid property index in witness tag '" + tok + "'",
          ),
        )
    }
    tags.push((prefix, idx))
  }
  Ok(tags)
}

///|
/// Parse an HWMCC AIGER witness trace (`1\nb0\n<init_latches>\n<cycle_inputs>...\n.\n`).
/// Strips optional UTF-8 BOM, validates status (`0`/`1`/`2`), validates HWMCC property tags
/// (`b<n>`, `j<n>`, `o<n>`), and parses initial latch and per-cycle input vectors fail-closed.
pub fn parse_aiger_witness(text : String) -> Result[AigerWitness, AigerError] {
  let clean = strip_leading_bom_str(text)
  let lines = split_lines_preserve(clean)
  if lines.length() < 4 {
    return Err(
      InvalidSyntax(
        1, "AIGER witness must contain status, property, init state, and terminator '.'",
      ),
    )
  }
  let status = lines[0]
  if status != "1" && status != "0" && status != "2" {
    return Err(
      InvalidSyntax(
        1,
        "invalid AIGER witness status '" + status + "' (expected 0, 1, or 2)",
      ),
    )
  }
  let property_tag = lines[1]
  match parse_witness_property_tags(property_tag, 2) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let init_trits = match parse_bitstring_trit(lines[2], 3) {
    Ok(trits) => trits
    Err(e) => return Err(e)
  }
  let init_latches = Array::makei(init_trits.length(), fn(i) {
    init_trits[i] == 1
  })
  let input_cycles : Array[Array[Bool]] = []
  let mut terminated = false
  for idx in 3..<lines.length() {
    let ln = lines[idx]
    if ln == "." {
      terminated = true
      break
    }
    match parse_bitstring_trit(ln, idx + 1) {
      Ok(trits) =>
        input_cycles.push(Array::makei(trits.length(), fn(i) { trits[i] == 1 }))
      Err(e) => return Err(e)
    }
  }
  if !terminated {
    return Err(
      UnexpectedEof(
        lines.length() + 1,
        "missing '.' terminator at end of AIGER witness",
      ),
    )
  }
  Ok({ status, property_tag, init_latches, input_cycles, })
}

///|
/// Parse and replay an HWMCC AIGER witness directly against `aig`.
///
/// Follows normative FMV `aigsim` semantics:
/// - Resolves `'x'`/`'X'` don't-care bits in the initial latch line to each latch's defined reset
///   value (`ResetZero -> false`, `ResetOne -> true`, `ResetUndef -> false`), while still
///   rejecting explicit contradictions (`0` on `ResetOne`, `1` on `ResetZero`) fail-closed.
/// - Validates all property tags (`b<n>`, `j<n>`, `o<n>`) against `aig`'s declared section bounds.
/// - Marks `valid_witness = true` strictly when `status == "1"` and a claimed safety property
///   (`b<n>` or AIGER 1.0 legacy `o<n>`) fires at a cycle with no prior or concurrent constraint
///   violation.
pub fn replay_witness(
  aig : Aig,
  witness_text : String,
) -> Result[SimTraceResult, AigerError] {
  match validate_aig(aig) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let clean = strip_leading_bom_str(witness_text)
  let lines = split_lines_preserve(clean)
  if lines.length() < 4 {
    return Err(
      InvalidSyntax(
        1, "AIGER witness must contain status, property, init state, and terminator '.'",
      ),
    )
  }
  let status = lines[0]
  if status != "1" && status != "0" && status != "2" {
    return Err(
      InvalidSyntax(
        1,
        "invalid AIGER witness status '" + status + "' (expected 0, 1, or 2)",
      ),
    )
  }
  let tags = match parse_witness_property_tags(lines[1], 2) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  for tag in tags {
    let (prefix, idx) = tag
    if prefix == 'b' && idx >= aig.bad.length() {
      return Err(
        InvalidArgument(
          "witness property b" +
          idx.to_string() +
          " out of range 0..<" +
          aig.bad.length().to_string(),
        ),
      )
    }
    if prefix == 'j' && idx >= aig.justice.length() {
      return Err(
        InvalidArgument(
          "witness property j" +
          idx.to_string() +
          " out of range 0..<" +
          aig.justice.length().to_string(),
        ),
      )
    }
    if prefix == 'o' && idx >= aig.outputs.length() {
      return Err(
        InvalidArgument(
          "witness property o" +
          idx.to_string() +
          " out of range 0..<" +
          aig.outputs.length().to_string(),
        ),
      )
    }
  }
  let init_trits = match parse_bitstring_trit(lines[2], 3) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  if init_trits.length() != aig.latches.length() {
    return Err(
      DimensionMismatch(
        "expected " +
        aig.latches.length().to_string() +
        " initial latch bits in witness, got " +
        init_trits.length().to_string(),
      ),
    )
  }
  let resolved_init = Array::makei(init_trits.length(), fn(l) {
    let t = init_trits[l]
    if t == -1 {
      match aig.latches[l].reset {
        ResetOne => true
        ResetZero => false
        ResetUndef => false
      }
    } else {
      t == 1
    }
  })
  let input_cycles : Array[Array[Bool]] = []
  let mut terminated = false
  for idx in 3..<lines.length() {
    let ln = lines[idx]
    if ln == "." {
      terminated = true
      break
    }
    match parse_bitstring_trit(ln, idx + 1) {
      Ok(trits) =>
        input_cycles.push(Array::makei(trits.length(), fn(i) { trits[i] == 1 }))
      Err(e) => return Err(e)
    }
  }
  if !terminated {
    return Err(
      UnexpectedEof(
        lines.length() + 1,
        "missing '.' terminator at end of AIGER witness",
      ),
    )
  }
  let sim = match simulate_seq(aig, resolved_init, input_cycles) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let mut claimed_valid = false
  if status == "1" {
    for t in 0..<sim.cycles.length() {
      let constraint_ok = match sim.constraint_violated_at {
        None => true
        Some(ct) => ct > t
      }
      if !constraint_ok {
        break
      }
      let cyc = sim.cycles[t]
      for tag in tags {
        let (prefix, idx) = tag
        if prefix == 'b' && cyc.bad[idx] {
          claimed_valid = true
        } else if prefix == 'o' && cyc.outputs[idx] {
          claimed_valid = true
        }
      }
      if claimed_valid {
        break
      }
    }
  }
  Ok({
    cycles: sim.cycles,
    bad_hits: sim.bad_hits,
    constraint_violated_at: sim.constraint_violated_at,
    first_bad_cycle: sim.first_bad_cycle,
    valid_witness: claimed_valid,
  })
}

///|
/// Parse and replay an HWMCC AIGER witness from raw text bytes (supporting UTF-8, UTF-8 BOM,
/// and UTF-16 LE/BE BOM fail-closed).
pub fn replay_witness_bytes(
  aig : Aig,
  witness_bytes : Bytes,
) -> Result[SimTraceResult, AigerError] {
  match decode_text_bytes_strict(witness_bytes) {
    Ok(text) => replay_witness(aig, text)
    Err(e) => Err(e)
  }
}

///|
/// Format a counterexample `BmcResult` as a normative HWMCC AIGER 1.9 witness text
/// (`1\nb<idx>\n<init_latches>\n<cycle_inputs>...\n.\n`).
pub fn format_aiger_witness(bmc : BmcResult) -> Result[String, AigerError] {
  if !bmc.counterexample_found {
    return Err(
      InvalidArgument(
        "cannot format HWMCC witness: BMC result contains no counterexample",
      ),
    )
  }
  let bad_idx = match bmc.failing_bad_index {
    Some(idx) => idx
    None =>
      return Err(
        InvalidArgument("BMC counterexample missing failing_bad_index"),
      )
  }
  let sb = StringBuilder()
  sb.write_string("1\nb")
  sb.write_string(bad_idx.to_string())
  sb.write_char('\n')
  for bit in bmc.init_latches {
    sb.write_char(if bit { '1' } else { '0' })
  }
  sb.write_char('\n')
  for row in bmc.input_cycles {
    for bit in row {
      sb.write_char(if bit { '1' } else { '0' })
    }
    sb.write_char('\n')
  }
  sb.write_string(".\n")
  Ok(sb.to_string())
}
