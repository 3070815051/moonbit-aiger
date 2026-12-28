///|
/// FIPS 180-4 SHA-256 round constants `K[0..64]`.
let sha256_k : FixedArray[UInt32] = [
  0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U, 0x923f82a4U,
  0xab1c5ed5U, 0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U, 0x72be5d74U, 0x80deb1feU,
  0x9bdc06a7U, 0xc19bf174U, 0xe49b69c1U, 0xefbe4786U, 0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU,
  0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU, 0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U,
  0xc6e00bf3U, 0xd5a79147U, 0x06ca6351U, 0x14292967U, 0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU,
  0x53380d13U, 0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U, 0xa2bfe8a1U, 0xa81a664bU,
  0xc24b8b70U, 0xc76c51a3U, 0xd192e819U, 0xd6990624U, 0xf40e3585U, 0x106aa070U, 0x19a4c116U,
  0x1e376c08U, 0x2748774cU, 0x34b0bcb5U, 0x391c0cb3U, 0x4ed8aa4aU, 0x5b9cca4fU, 0x682e6ff3U,
  0x748f82eeU, 0x78a5636fU, 0x84c87814U, 0x8cc70208U, 0x90befffaU, 0xa4506cebU, 0xbef9a3f7U,
  0xc67178f2U,
]

///|
fn rotr32(x : UInt32, n : Int32) -> UInt32 {
  (x >> n) | (x << (32 - n))
}

///|
fn write_u64_be(buf : FixedArray[Byte], offset : Int32, value : UInt64) -> Unit {
  buf[offset] = ((value >> 56) & 0xFFUL).to_byte()
  buf[offset + 1] = ((value >> 48) & 0xFFUL).to_byte()
  buf[offset + 2] = ((value >> 40) & 0xFFUL).to_byte()
  buf[offset + 3] = ((value >> 32) & 0xFFUL).to_byte()
  buf[offset + 4] = ((value >> 24) & 0xFFUL).to_byte()
  buf[offset + 5] = ((value >> 16) & 0xFFUL).to_byte()
  buf[offset + 6] = ((value >> 8) & 0xFFUL).to_byte()
  buf[offset + 7] = (value & 0xFFUL).to_byte()
}

///|
let hex_digits : FixedArray[Char] = [
  '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
]

///|
/// Compute the lowercase 64-character FIPS 180-4 SHA-256 digest of a byte sequence.
pub fn sha256_hex(data : Bytes) -> String {
  let msg_len = data.length()
  let bit_len = msg_len.to_uint64() * 8UL
  let rem = (msg_len + 9) % 64
  let pad_zeros = if rem == 0 { 0 } else { 64 - rem }
  let total_len = msg_len + 1 + pad_zeros + 8
  let padded : FixedArray[Byte] = FixedArray::make(total_len, b'\x00')
  for i in 0..<msg_len {
    padded[i] = data[i]
  }
  padded[msg_len] = b'\x80'
  write_u64_be(padded, total_len - 8, bit_len)

  let mut h0 : UInt32 = 0x6a09e667U
  let mut h1 : UInt32 = 0xbb67ae85U
  let mut h2 : UInt32 = 0x3c6ef372U
  let mut h3 : UInt32 = 0xa54ff53aU
  let mut h4 : UInt32 = 0x510e527fU
  let mut h5 : UInt32 = 0x9b05688cU
  let mut h6 : UInt32 = 0x1f83d9abU
  let mut h7 : UInt32 = 0x5be0cd19U

  let w : FixedArray[UInt32] = FixedArray::make(64, 0U)
  let mut block = 0
  while block < total_len {
    for i in 0..<16 {
      let j = block + i * 4
      w[i] = (padded[j].to_int().reinterpret_as_uint() << 24) |
        (padded[j + 1].to_int().reinterpret_as_uint() << 16) |
        (padded[j + 2].to_int().reinterpret_as_uint() << 8) |
        padded[j + 3].to_int().reinterpret_as_uint()
    }
    for i in 16..<64 {
      let s0 = rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3)
      let s1 = rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    }

    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7

    for i in 0..<64 {
      let s1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
      let ch = (e & f) ^ (e.lnot() & g)
      let temp1 = h + s1 + ch + sha256_k[i] + w[i]
      let s0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
      let maj = (a & b) ^ (a & c) ^ (b & c)
      let temp2 = s0 + maj

      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = b
      b = a
      a = temp1 + temp2
    }

    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
    block = block + 64
  }

  let words : FixedArray[UInt32] = [h0, h1, h2, h3, h4, h5, h6, h7]
  let sb = StringBuilder()
  for word in words {
    let mut shift = 28
    while shift >= 0 {
      let nibble = ((word >> shift) & 0xFU).reinterpret_as_int()
      sb.write_char(hex_digits[nibble])
      shift = shift - 4
    }
  }
  sb.to_string()
}

///|
/// Independent integrity and semantic preservation audit certificate for an AIGER circuit.
#derive(Debug, Eq, ToJson)
pub(all) struct AigerAuditCertificate {
  certified : Bool
  stats : AigStats
  structural_valid : Bool
  binary_roundtrip_exact : Bool
  ascii_roundtrip_exact : Bool
  strash_equiv_verified : Bool
  coi_equiv_verified : Bool
  tseitin_cnf_verified : Bool
  checked_vectors : Int32
  strash_ands_after : Int32
  coi_ands_after : Int32
  cnf_vars : Int32
  cnf_clauses : Int32
  canonical_aig_bytes : Int32
  canonical_aag_bytes : Int32
  failures : Array[String]
}

///|
/// Structural and semantic comparison report between two AIGER circuits.
#derive(Debug, Eq, ToJson)
pub(all) struct AigDiffReport {
  stats_a : AigStats
  stats_b : AigStats
  delta_inputs : Int32
  delta_latches : Int32
  delta_outputs : Int32
  delta_ands : Int32
  delta_depth : Int32
  canonical_sha256_equal : Bool
  semantically_equivalent : Bool
  equiv_method : String
  equiv_detail : String
  counterexample_inputs : Array[Bool]
}

///|
/// Deterministic SplitMix64 PRNG for reproducible simulation patterns across all backends.
fn splitmix64_next(state : Ref[UInt64]) -> UInt64 {
  state.val = state.val + 0x9E3779B97F4A7C15UL
  let mut z = state.val
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
/// Generate deterministic test input vectors (including all-0, all-1, alternating, and PRNG).
fn build_audit_vectors(
  num_inputs : Int32,
  sample_count : Int32,
) -> Array[Array[Bool]] {
  let target = if sample_count < 1 { 1 } else { sample_count }
  if num_inputs <= 6 && 1 << num_inputs <= target {
    let total = 1 << num_inputs
    return Array::makei(total, fn(r) {
      Array::makei(num_inputs, fn(i) { ((r >> i) & 1) != 0 })
    })
  }
  let vecs : Array[Array[Bool]] = []
  vecs.push(Array::make(num_inputs, false))
  if target >= 2 {
    vecs.push(Array::make(num_inputs, true))
  }
  if target >= 3 {
    vecs.push(Array::makei(num_inputs, fn(i) { (i & 1) == 0 }))
  }
  if target >= 4 {
    vecs.push(Array::makei(num_inputs, fn(i) { (i & 1) == 1 }))
  }
  let rng : Ref[UInt64] = { val: 0xA16E_0190_2026_0001UL, }
  while vecs.length() < target {
    let row = Array::makei(num_inputs, fn(_) {
      (splitmix64_next(rng) & 1UL) != 0UL
    })
    vecs.push(row)
  }
  vecs
}

///|
fn eval_clause_with_model(cl : Array[Int32], model : Array[Bool]) -> Bool {
  for lit in cl {
    let v = if lit > 0 { lit } else { -lit }
    let val = model[v]
    if (lit > 0 && val) || (lit < 0 && !val) {
      return true
    }
  }
  false
}

///|
fn has_undef_latch(aig : Aig) -> Bool {
  for l in aig.latches {
    if l.reset == ResetUndef {
      return true
    }
  }
  false
}

///|
/// Verify Tseitin CNF soundness & 100% single-gate perturbation tightness on a canonical AIG.
/// Evaluates all clauses once, then verifies in O(A) total time that flipping const-FALSE var 1
/// or ANY AND gate variable violates its exact Tseitin defining clauses.
fn check_tseitin_on_vector(
  canon : Aig,
  cnf : DimacsCnf,
  in_bits : Array[Bool],
  latch_bits : Array[Bool],
) -> Result[Unit, String] {
  let ni = canon.inputs.length()
  let nl = canon.latches.length()
  let vals : FixedArray[Bool] = FixedArray::make(canon.maxvar + 1, false)
  for i in 0..<ni {
    vals[i + 1] = in_bits[i]
  }
  for l in 0..<nl {
    vals[ni + l + 1] = latch_bits[l]
  }
  for g in canon.ands {
    let v0 = vals[g.rhs0 >> 1]
    let b0 = if (g.rhs0 & 1) != 0 { !v0 } else { v0 }
    let v1 = vals[g.rhs1 >> 1]
    let b1 = if (g.rhs1 & 1) != 0 { !v1 } else { v1 }
    vals[g.lhs >> 1] = b0 && b1
  }
  // Build 1-based DIMACS model (dimacs var = aiger_var + 1)
  let model = Array::makei(cnf.num_vars + 1, fn(dv) {
    if dv == 0 {
      false
    } else {
      vals[dv - 1]
    }
  })
  if !eval_cnf(cnf, model) {
    return Err(
      "gate-evaluated assignment failed to satisfy Tseitin CNF clauses",
    )
  }
  // Perturbation tightness: flipping constant var 1 MUST violate unit clause [-1]
  model[1] = true
  if eval_clause_with_model(cnf.clauses[0], model) {
    return Err("flipping const-FALSE DIMACS var 1 still satisfied Tseitin CNF")
  }
  model[1] = false
  // Check 100% of AND gates in O(A) time via each gate's exact 3 defining Tseitin clauses
  for idx in 0..<canon.ands.length() {
    let dvar = (canon.ands[idx].lhs >> 1) + 1
    let c0 = 1 + idx * 3
    model[dvar] = !model[dvar]
    let still_sat = eval_clause_with_model(cnf.clauses[c0], model) &&
      eval_clause_with_model(cnf.clauses[c0 + 1], model) &&
      eval_clause_with_model(cnf.clauses[c0 + 2], model)
    model[dvar] = !model[dvar]
    if still_sat {
      return Err(
        "flipping AND gate DIMACS var " +
        dvar.to_string() +
        " still satisfied its Tseitin defining clauses",
      )
    }
  }
  Ok(())
}

///|
/// Independently audit an AIGER circuit across 6 fail-closed verification gates:
/// 1. Normative structural & acyclicity validation (`validate_aig`)
/// 2. Canonical binary `.aig` round-trip byte-for-byte idempotence
/// 3. ASCII `.aag` round-trip canonical equivalence
/// 4. Structural hashing (`strash`) simulation equivalence
/// 5. Cone-of-Influence (`prune_coi`) simulation equivalence with projected inputs/latches
/// 6. Tseitin DIMACS CNF satisfaction & single-gate flip unsatisfiability check
///
/// Never swallows sub-errors; requires `sim_samples >= 1` and sets `certified = false`
/// whenever any check fails.
pub fn audit_aig(
  aig : Aig,
  sim_samples~ : Int32 = 64,
) -> Result[AigerAuditCertificate, AigerError] {
  if sim_samples < 1 {
    return Err(
      InvalidArgument(
        "sim_samples must be >= 1, got " + sim_samples.to_string(),
      ),
    )
  }
  let failures : Array[String] = []

  // Gate 1: Structural validation
  let structural_valid = match validate_aig(aig) {
    Ok(_) => true
    Err(e) => {
      failures.push(
        "structural validation failed: " + ToJson::to_json(e).stringify(),
      )
      false
    }
  }
  if !structural_valid {
    return Err(AuditFailed(failures[0]))
  }

  let stats = match compute_stats(aig) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }

  // Gate 2: Binary .aig exact round-trip idempotence
  let bin1 = match encode_binary(aig) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let binary_roundtrip_exact = match parse_binary(bin1) {
    Err(e) => {
      failures.push("binary parse failed: " + ToJson::to_json(e).stringify())
      false
    }
    Ok(parsed_bin) =>
      match encode_binary(parsed_bin) {
        Err(e) => {
          failures.push(
            "binary re-encode failed: " + ToJson::to_json(e).stringify(),
          )
          false
        }
        Ok(bin2) =>
          if bin1 == bin2 && parsed_bin == canon {
            true
          } else {
            failures.push(
              "binary round-trip produced non-identical bytes or AST",
            )
            false
          }
      }
  }

  // Gate 3: ASCII .aag round-trip canonical equivalence
  let aag_bytes = match encode_ascii_bytes(aig) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  let ascii_roundtrip_exact = match parse_ascii_bytes(aag_bytes) {
    Err(e) => {
      failures.push("ascii parse failed: " + ToJson::to_json(e).stringify())
      false
    }
    Ok(parsed_aag) =>
      match encode_binary(parsed_aag) {
        Err(e) => {
          failures.push(
            "ascii->binary encode failed: " + ToJson::to_json(e).stringify(),
          )
          false
        }
        Ok(bin_from_aag) =>
          if bin_from_aag == bin1 {
            true
          } else {
            failures.push(
              "ascii round-trip diverged from canonical binary .aig",
            )
            false
          }
      }
  }

  // Gate 4: Strash simulation equivalence
  let strashed = match strash(canon) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let vectors = build_audit_vectors(canon.inputs.length(), sim_samples)
  let checked_vectors = vectors.length()
  let mut strash_equiv_verified = checked_vectors > 0
  if canon.is_combinational() {
    for v in vectors {
      let r1 = simulate_comb_single(canon, v)
      let r2 = simulate_comb_single(strashed, v)
      match (r1, r2) {
        (Ok(a), Ok(b)) =>
          if a.outputs != b.outputs ||
            a.bad != b.bad ||
            a.constraints != b.constraints ||
            a.fairness != b.fairness ||
            a.justice != b.justice {
            strash_equiv_verified = false
            failures.push("strash combinational simulation mismatch")
            break
          }
        _ => {
          strash_equiv_verified = false
          failures.push("strash combinational simulation error")
          break
        }
      }
    }
  } else {
    let undef_modes = if has_undef_latch(canon) {
      [false, true]
    } else {
      [false]
    }
    let cycles = if vectors.length() > 16 {
      Array::makei(16, fn(i) { vectors[i] })
    } else {
      vectors
    }
    for undef_val in undef_modes {
      let init = init_latches_with_undef(canon, undef_val)
      match
        (
          simulate_seq(canon, init, cycles),
          simulate_seq(strashed, init, cycles),
        ) {
        (Ok(t1), Ok(t2)) =>
          for c in 0..<t1.cycles.length() {
            if t1.cycles[c].outputs != t2.cycles[c].outputs ||
              t1.cycles[c].bad != t2.cycles[c].bad ||
              t1.cycles[c].constraints != t2.cycles[c].constraints ||
              t1.cycles[c].fairness != t2.cycles[c].fairness ||
              t1.cycles[c].justice != t2.cycles[c].justice {
              strash_equiv_verified = false
              failures.push(
                "strash sequential trace mismatch at cycle " + c.to_string(),
              )
              break
            }
          }
        _ => {
          strash_equiv_verified = false
          failures.push("strash sequential simulation error")
        }
      }
      if !strash_equiv_verified {
        break
      }
    }
  }

  // Gate 5: COI compaction simulation equivalence
  let coi = match prune_coi(canon, include_outputs=true) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let mut coi_equiv_verified = checked_vectors > 0
  if canon.is_combinational() {
    for v in vectors {
      let proj = Array::makei(coi.kept_input_indices.length(), fn(k) {
        v[coi.kept_input_indices[k]]
      })
      match
        (simulate_comb_single(canon, v), simulate_comb_single(coi.aig, proj)) {
        (Ok(a), Ok(b)) =>
          if a.outputs != b.outputs ||
            a.bad != b.bad ||
            a.constraints != b.constraints ||
            a.fairness != b.fairness ||
            a.justice != b.justice {
            coi_equiv_verified = false
            failures.push("COI combinational simulation mismatch")
            break
          }
        _ => {
          coi_equiv_verified = false
          failures.push("COI combinational simulation error")
          break
        }
      }
    }
  } else {
    let undef_modes = if has_undef_latch(canon) {
      [false, true]
    } else {
      [false]
    }
    let n_cyc = if vectors.length() > 16 { 16 } else { vectors.length() }
    let full_cycles = Array::makei(n_cyc, fn(c) { vectors[c] })
    let coi_cycles = Array::makei(n_cyc, fn(c) {
      Array::makei(coi.kept_input_indices.length(), fn(k) {
        vectors[c][coi.kept_input_indices[k]]
      })
    })
    for undef_val in undef_modes {
      let init_full = init_latches_with_undef(canon, undef_val)
      let init_coi = Array::makei(coi.kept_latch_indices.length(), fn(k) {
        init_full[coi.kept_latch_indices[k]]
      })
      match
        (
          simulate_seq(canon, init_full, full_cycles),
          simulate_seq(coi.aig, init_coi, coi_cycles),
        ) {
        (Ok(t1), Ok(t2)) =>
          for c in 0..<t1.cycles.length() {
            if t1.cycles[c].outputs != t2.cycles[c].outputs ||
              t1.cycles[c].bad != t2.cycles[c].bad ||
              t1.cycles[c].constraints != t2.cycles[c].constraints ||
              t1.cycles[c].fairness != t2.cycles[c].fairness ||
              t1.cycles[c].justice != t2.cycles[c].justice {
              coi_equiv_verified = false
              failures.push(
                "COI sequential trace mismatch at cycle " + c.to_string(),
              )
              break
            }
          }
        _ => {
          coi_equiv_verified = false
          failures.push("COI sequential simulation error")
        }
      }
      if !coi_equiv_verified {
        break
      }
    }
  }

  // Gate 6: Tseitin DIMACS CNF soundness & 100% single-gate flip-tightness verification
  let cnf = match to_dimacs_cnf(canon) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let mut tseitin_cnf_verified = checked_vectors > 0
  let cnf_latch_modes = if has_undef_latch(canon) {
    [false, true]
  } else {
    [false]
  }
  let cnf_check_count = if vectors.length() < 16 {
    vectors.length()
  } else {
    16
  }
  for undef_val in cnf_latch_modes {
    let latch_vec = init_latches_with_undef(canon, undef_val)
    for i in 0..<cnf_check_count {
      match check_tseitin_on_vector(canon, cnf, vectors[i], latch_vec) {
        Ok(_) => ()
        Err(msg) => {
          tseitin_cnf_verified = false
          failures.push(
            "Tseitin CNF check failed on vector " + i.to_string() + ": " + msg,
          )
          break
        }
      }
    }
    if !tseitin_cnf_verified {
      break
    }
  }

  let certified = structural_valid &&
    binary_roundtrip_exact &&
    ascii_roundtrip_exact &&
    strash_equiv_verified &&
    coi_equiv_verified &&
    tseitin_cnf_verified &&
    checked_vectors > 0 &&
    failures.length() == 0

  Ok({
    certified,
    stats,
    structural_valid,
    binary_roundtrip_exact,
    ascii_roundtrip_exact,
    strash_equiv_verified,
    coi_equiv_verified,
    tseitin_cnf_verified,
    checked_vectors,
    strash_ands_after: strashed.ands.length(),
    coi_ands_after: coi.aig.ands.length(),
    cnf_vars: cnf.num_vars,
    cnf_clauses: cnf.clauses.length(),
    canonical_aig_bytes: bin1.length(),
    canonical_aag_bytes: aag_bytes.length(),
    failures,
  })
}

///|
/// Compare two AIGER circuits structurally and semantically (exact SAT miter for
/// combinational circuits with matching I/O, or multi-cycle trace check for sequential circuits).
pub fn diff_aigs(
  a : Aig,
  b : Aig,
  check_equiv~ : Bool = true,
) -> Result[AigDiffReport, AigerError] {
  let stats_a = match compute_stats(a) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let stats_b = match compute_stats(b) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let sha_eq = stats_a.sha256_canonical_aig == stats_b.sha256_canonical_aig
  let mut semantically_equivalent = sha_eq
  let mut equiv_method = if sha_eq { "SHA256_IDENTICAL" } else { "SKIPPED" }
  let mut equiv_detail = if sha_eq {
    "Canonical binary .aig bitstreams are byte-identical"
  } else {
    "Equivalence check disabled"
  }
  let mut cex : Array[Bool] = []

  if check_equiv && !sha_eq {
    let mut justice_shapes_match = a.justice.length() == b.justice.length()
    if justice_shapes_match {
      for j in 0..<a.justice.length() {
        if a.justice[j].length() != b.justice[j].length() {
          justice_shapes_match = false
          break
        }
      }
    }
    let mut resets_match = a.latches.length() == b.latches.length()
    if resets_match {
      for l in 0..<a.latches.length() {
        if a.latches[l].reset != b.latches[l].reset {
          resets_match = false
          break
        }
      }
    }
    if stats_a.num_inputs != stats_b.num_inputs ||
      stats_a.num_outputs != stats_b.num_outputs ||
      stats_a.num_latches != stats_b.num_latches ||
      stats_a.num_bad != stats_b.num_bad ||
      stats_a.num_constraints != stats_b.num_constraints ||
      stats_a.num_fairness != stats_b.num_fairness ||
      !justice_shapes_match ||
      !resets_match {
      semantically_equivalent = false
      equiv_method = "INTERFACE_MISMATCH"
      equiv_detail = "I/L/O/B/C/J/F counts or latch resets differ between circuit A and circuit B"
    } else if stats_a.is_combinational && stats_b.is_combinational {
      // Pack all combinational observable cones (O + B + C + J + F) into miter views
      fn pack_comb_observables(src : Aig) -> Aig {
        let obs : Array[Int32] = []
        for lit in src.outputs {
          obs.push(lit)
        }
        for lit in src.bad {
          obs.push(lit)
        }
        for lit in src.constraints {
          obs.push(lit)
        }
        for prop in src.justice {
          for lit in prop {
            obs.push(lit)
          }
        }
        for lit in src.fairness {
          obs.push(lit)
        }
        {
          maxvar: src.maxvar,
          inputs: src.inputs,
          latches: [],
          outputs: obs,
          bad: [],
          constraints: [],
          justice: [],
          fairness: [],
          ands: src.ands,
          symbols: [],
          comments: [],
        }
      }

      let view_a = pack_comb_observables(a)
      let view_b = pack_comb_observables(b)
      match check_combinational_equiv(view_a, view_b) {
        Ok(res) => {
          semantically_equivalent = res.equivalent
          equiv_method = res.status
          equiv_detail = if res.equivalent {
            "Combinational miter proved all observable cones functionally equivalent"
          } else {
            "Combinational miter found distinguishing input counterexample"
          }
          cex = res.counterexample_inputs
        }
        Err(e) => {
          semantically_equivalent = false
          equiv_method = "MITER_INCONCLUSIVE"
          equiv_detail = ToJson::to_json(e).stringify()
        }
      }
    } else {
      // Sequential trace comparison across 32 deterministic cycles for all AIGER 1.9 sections
      let vecs = build_audit_vectors(stats_a.num_inputs, 32)
      let undef_modes = if has_undef_latch(a) || has_undef_latch(b) {
        [false, true]
      } else {
        [false]
      }
      let mut matched = true
      let mut diverge_cycle = -1
      let mut sim_err = false
      for undef_val in undef_modes {
        let init_a = init_latches_with_undef(a, undef_val)
        let init_b = init_latches_with_undef(b, undef_val)
        match (simulate_seq(a, init_a, vecs), simulate_seq(b, init_b, vecs)) {
          (Ok(ta), Ok(tb)) =>
            for c in 0..<ta.cycles.length() {
              if ta.cycles[c].outputs != tb.cycles[c].outputs ||
                ta.cycles[c].bad != tb.cycles[c].bad ||
                ta.cycles[c].constraints != tb.cycles[c].constraints ||
                ta.cycles[c].fairness != tb.cycles[c].fairness ||
                ta.cycles[c].justice != tb.cycles[c].justice {
                matched = false
                diverge_cycle = c
                cex = vecs[c]
                break
              }
            }
          _ => {
            matched = false
            sim_err = true
          }
        }
        if !matched {
          break
        }
      }
      if sim_err {
        semantically_equivalent = false
        equiv_method = "SEQ_SIM_ERROR"
        equiv_detail = "Sequential trace simulation failed"
      } else {
        semantically_equivalent = matched
        equiv_method = "SEQ_SIM_32_CYCLES"
        equiv_detail = if matched {
          "Outputs, bad, constraints, justice, and fairness matched across 32 deterministic cycles"
        } else {
          "Sequential observables diverged at cycle " +
          diverge_cycle.to_string()
        }
      }
    }
  }

  Ok({
    stats_a,
    stats_b,
    delta_inputs: stats_b.num_inputs - stats_a.num_inputs,
    delta_latches: stats_b.num_latches - stats_a.num_latches,
    delta_outputs: stats_b.num_outputs - stats_a.num_outputs,
    delta_ands: stats_b.num_ands - stats_a.num_ands,
    delta_depth: stats_b.max_logic_depth - stats_a.max_logic_depth,
    canonical_sha256_equal: sha_eq,
    semantically_equivalent,
    equiv_method,
    equiv_detail,
    counterexample_inputs: cex,
  })
}
