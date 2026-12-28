///|
/// Strict UTF-8 decoder validating overlong sequences, surrogate code points, and truncation.
fn decode_utf8_strict(
  data : Bytes,
  start : Int32,
  end : Int32,
) -> Result[String, AigerError] {
  let sb = StringBuilder()
  let mut i = start
  while i < end {
    let b0 = data[i].to_int()
    if b0 < 0x80 {
      sb.write_char(b0.unsafe_to_char())
      i = i + 1
    } else if (b0 & 0xE0) == 0xC0 {
      if i + 1 >= end {
        return Err(InvalidUtf8(i, "truncated 2-byte UTF-8 sequence"))
      }
      let b1 = data[i + 1].to_int()
      if (b1 & 0xC0) != 0x80 {
        return Err(InvalidUtf8(i + 1, "invalid UTF-8 continuation byte"))
      }
      let cp = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
      if cp < 0x80 {
        return Err(InvalidUtf8(i, "overlong 2-byte UTF-8 sequence"))
      }
      sb.write_char(cp.unsafe_to_char())
      i = i + 2
    } else if (b0 & 0xF0) == 0xE0 {
      if i + 2 >= end {
        return Err(InvalidUtf8(i, "truncated 3-byte UTF-8 sequence"))
      }
      let b1 = data[i + 1].to_int()
      let b2 = data[i + 2].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
        return Err(InvalidUtf8(i, "invalid 3-byte UTF-8 continuation"))
      }
      let cp = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
      if cp < 0x800 {
        return Err(InvalidUtf8(i, "overlong 3-byte UTF-8 sequence"))
      }
      if cp >= 0xD800 && cp <= 0xDFFF {
        return Err(InvalidUtf8(i, "UTF-16 surrogate code point in UTF-8"))
      }
      sb.write_char(cp.unsafe_to_char())
      i = i + 3
    } else if (b0 & 0xF8) == 0xF0 {
      if i + 3 >= end {
        return Err(InvalidUtf8(i, "truncated 4-byte UTF-8 sequence"))
      }
      let b1 = data[i + 1].to_int()
      let b2 = data[i + 2].to_int()
      let b3 = data[i + 3].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
        return Err(InvalidUtf8(i, "invalid 4-byte UTF-8 continuation"))
      }
      let cp = ((b0 & 0x07) << 18) |
        ((b1 & 0x3F) << 12) |
        ((b2 & 0x3F) << 6) |
        (b3 & 0x3F)
      if cp < 0x10000 || cp > 0x10FFFF {
        return Err(InvalidUtf8(i, "out-of-range 4-byte UTF-8 code point"))
      }
      sb.write_char(cp.unsafe_to_char())
      i = i + 4
    } else {
      return Err(InvalidUtf8(i, "invalid UTF-8 leading byte"))
    }
  }
  Ok(sb.to_string())
}

///|
/// Strict UTF-16 (LE or BE) decoder validating even byte length and surrogate pairs.
fn decode_utf16_strict(
  data : Bytes,
  start : Int32,
  end : Int32,
  little_endian : Bool,
) -> Result[String, AigerError] {
  let byte_len = end - start
  if byte_len < 0 || (byte_len & 1) != 0 {
    return Err(
      InvalidUtf8(
        end - 1,
        "UTF-16 stream has odd byte length (" + byte_len.to_string() + ")",
      ),
    )
  }
  let sb = StringBuilder()
  let mut i = start
  while i < end {
    let b0 = data[i].to_int()
    let b1 = data[i + 1].to_int()
    let u = if little_endian { b0 | (b1 << 8) } else { (b0 << 8) | b1 }
    if u >= 0xD800 && u <= 0xDBFF {
      if i + 3 >= end {
        return Err(
          InvalidUtf8(i, "truncated UTF-16 surrogate pair at end of input"),
        )
      }
      let nb0 = data[i + 2].to_int()
      let nb1 = data[i + 3].to_int()
      let u2 = if little_endian { nb0 | (nb1 << 8) } else { (nb0 << 8) | nb1 }
      if u2 < 0xDC00 || u2 > 0xDFFF {
        return Err(
          InvalidUtf8(
            i + 2,
            "unpaired UTF-16 high surrogate (expected low surrogate)",
          ),
        )
      }
      let cp = 0x10000 + (((u - 0xD800) << 10) | (u2 - 0xDC00))
      sb.write_char(cp.unsafe_to_char())
      i = i + 4
    } else if u >= 0xDC00 && u <= 0xDFFF {
      return Err(InvalidUtf8(i, "unpaired UTF-16 low surrogate"))
    } else {
      sb.write_char(u.unsafe_to_char())
      i = i + 2
    }
  }
  Ok(sb.to_string())
}

///|
/// Decode text bytes supporting UTF-8 (with optional BOM) and UTF-16 LE/BE BOM fail-closed.
fn decode_text_bytes_strict(data : Bytes) -> Result[String, AigerError] {
  let n = data.length()
  if n >= 3 && data[0] == b'\xEF' && data[1] == b'\xBB' && data[2] == b'\xBF' {
    decode_utf8_strict(data, 3, n)
  } else if n >= 2 && data[0] == b'\xFF' && data[1] == b'\xFE' {
    decode_utf16_strict(data, 2, n, true)
  } else if n >= 2 && data[0] == b'\xFE' && data[1] == b'\xFF' {
    decode_utf16_strict(data, 2, n, false)
  } else {
    decode_utf8_strict(data, 0, n)
  }
}

///|
/// Encode a MoonBit `String` to UTF-8 bytes without lossy replacement.
fn encode_utf8_bytes(text : String) -> Bytes {
  let out : Array[Byte] = []
  for ch in text {
    let cp = ch.to_int()
    if cp < 0x80 {
      out.push(cp.to_byte())
    } else if cp < 0x800 {
      out.push((0xC0 | (cp >> 6)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp < 0x10000 {
      out.push((0xE0 | (cp >> 12)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      out.push((0xF0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  Bytes::from_array(out)
}

///|
/// Append UTF-8 encoding of `text` into a byte buffer.
fn push_utf8(out : Array[Byte], text : String) -> Unit {
  for ch in text {
    let cp = ch.to_int()
    if cp < 0x80 {
      out.push(cp.to_byte())
    } else if cp < 0x800 {
      out.push((0xC0 | (cp >> 6)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp < 0x10000 {
      out.push((0xE0 | (cp >> 12)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      out.push((0xF0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
}

///|
fn symbol_section_len(aig : Aig, kind : SymbolKind) -> Int32 {
  match kind {
    SymInput => aig.inputs.length()
    SymLatch => aig.latches.length()
    SymOutput => aig.outputs.length()
    SymBad => aig.bad.length()
    SymConstraint => aig.constraints.length()
    SymJustice => aig.justice.length()
    SymFairness => aig.fairness.length()
  }
}

///|
fn symbol_kind_code(kind : SymbolKind) -> Int32 {
  match kind {
    SymInput => 0
    SymLatch => 1
    SymOutput => 2
    SymBad => 3
    SymConstraint => 4
    SymJustice => 5
    SymFairness => 6
  }
}

///|
fn symbol_key(kind : SymbolKind, index : Int32) -> Int64 {
  (symbol_kind_code(kind).to_int64() << 32) | (index.to_int64() & 0xFFFF_FFFFL)
}

///|
fn build_symbol_map(aig : Aig) -> Map[Int64, String] {
  let map : Map[Int64, String] = Map([])
  for sym in aig.symbols {
    map[symbol_key(sym.kind, sym.index)] = sym.name
  }
  map
}

///|
fn lookup_symbol(
  sym_map : Map[Int64, String],
  kind : SymbolKind,
  index : Int32,
) -> String? {
  sym_map.get(symbol_key(kind, index))
}

///|
/// Perform full fail-closed normative validation of an `Aig`:
/// - `0 <= maxvar <= AIGER_MAX_VAR` and `maxvar >= I + L + A`
/// - every input, latch, and AND LHS is even, within `[2, 2*maxvar]`, and uniquely defined
/// - every referenced literal is within `[0, 2*maxvar + 1]` and refers to constant `0` or a defined variable
/// - combinational AND graph is strictly acyclic (iterative 3-color DFS)
/// - symbol table indices are in bounds, non-duplicate, non-empty, and single-line
pub fn validate_aig(aig : Aig) -> Result[Unit, AigerError] {
  if aig.maxvar < 0 || aig.maxvar > AIGER_MAX_VAR {
    return Err(
      InvalidHeader(
        1,
        "maxvar " +
        aig.maxvar.to_string() +
        " outside valid range 0.." +
        AIGER_MAX_VAR.to_string(),
      ),
    )
  }
  let min_vars = aig.inputs.length() + aig.latches.length() + aig.ands.length()
  if aig.maxvar < min_vars {
    return Err(
      InvalidHeader(
        1,
        "maxvar " +
        aig.maxvar.to_string() +
        " is smaller than I + L + A = " +
        min_vars.to_string(),
      ),
    )
  }
  let max_lit = aig.maxvar * 2 + 1
  // def_kind: 0 = undefined, 1 = input, 2 = latch, 3 = and
  let def_kind : FixedArray[Int32] = FixedArray::make(aig.maxvar + 1, 0)
  // and_idx_by_var: -1 if not an AND gate, else index in aig.ands
  let and_idx_by_var : FixedArray[Int32] = FixedArray::make(aig.maxvar + 1, -1)

  // Register inputs
  for i in 0..<aig.inputs.length() {
    let lit = aig.inputs[i]
    if lit < 2 || lit > aig.maxvar * 2 || (lit & 1) != 0 {
      return Err(
        InvalidLhs(0, lit, "input literal must be an even integer in [2, 2*M]"),
      )
    }
    let v = lit >> 1
    if def_kind[v] != 0 {
      return Err(DuplicateDefinition(0, lit))
    }
    def_kind[v] = 1
  }

  // Register latches
  for i in 0..<aig.latches.length() {
    let latch = aig.latches[i]
    let lit = latch.lhs
    if lit < 2 || lit > aig.maxvar * 2 || (lit & 1) != 0 {
      return Err(
        InvalidLhs(0, lit, "latch LHS must be an even integer in [2, 2*M]"),
      )
    }
    let v = lit >> 1
    if def_kind[v] != 0 {
      return Err(DuplicateDefinition(0, lit))
    }
    def_kind[v] = 2
  }

  // Register AND gates
  for i in 0..<aig.ands.length() {
    let gate = aig.ands[i]
    let lit = gate.lhs
    if lit < 2 || lit > aig.maxvar * 2 || (lit & 1) != 0 {
      return Err(
        InvalidLhs(0, lit, "AND LHS must be an even integer in [2, 2*M]"),
      )
    }
    let v = lit >> 1
    if def_kind[v] != 0 {
      return Err(DuplicateDefinition(0, lit))
    }
    def_kind[v] = 3
    and_idx_by_var[v] = i
  }

  fn check_ref(lit : Int32, ctx : String) -> Result[Unit, AigerError] {
    if lit < 0 || lit > max_lit {
      return Err(LiteralOutOfRange(0, lit, max_lit))
    }
    let v = lit >> 1
    if v != 0 && def_kind[v] == 0 {
      return Err(UndefinedLiteral(0, lit, ctx))
    }
    Ok(())
  }

  for i in 0..<aig.latches.length() {
    match check_ref(aig.latches[i].next, "latch next") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  for lit in aig.outputs {
    match check_ref(lit, "output") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  for lit in aig.bad {
    match check_ref(lit, "bad property") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  for lit in aig.constraints {
    match check_ref(lit, "constraint") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  for prop in aig.justice {
    for lit in prop {
      match check_ref(lit, "justice property") {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    }
  }
  for lit in aig.fairness {
    match check_ref(lit, "fairness constraint") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  for gate in aig.ands {
    match check_ref(gate.rhs0, "AND rhs0") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    match check_ref(gate.rhs1, "AND rhs1") {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }

  // Iterative 3-color cycle detection across AND gates
  // color: 0 = unvisited, 1 = visiting (on stack), 2 = done
  let n_ands = aig.ands.length()
  let color : FixedArray[Int32] = FixedArray::make(n_ands, 0)
  let stack_gate : Array[Int32] = []
  let stack_child : Array[Int32] = []
  for start_idx in 0..<n_ands {
    if color[start_idx] != 0 {
      continue
    }
    color[start_idx] = 1
    stack_gate.push(start_idx)
    stack_child.push(0)
    while stack_gate.length() > 0 {
      let top = stack_gate.length() - 1
      let g_idx = stack_gate[top]
      let child_slot = stack_child[top]
      if child_slot == 2 {
        color[g_idx] = 2
        let _ = stack_gate.pop()
        let _ = stack_child.pop()
        continue
      }
      stack_child[top] = child_slot + 1
      let gate = aig.ands[g_idx]
      let child_lit = if child_slot == 0 { gate.rhs0 } else { gate.rhs1 }
      let child_var = child_lit >> 1
      let child_and = and_idx_by_var[child_var]
      if child_and >= 0 {
        if color[child_and] == 1 {
          return Err(CombinationalCycle(aig.ands[child_and].lhs))
        }
        if color[child_and] == 0 {
          color[child_and] = 1
          stack_gate.push(child_and)
          stack_child.push(0)
        }
      }
    }
  }

  // Validate symbol table bounds, uniqueness, and formatting
  let seen_syms : Map[Int64, Bool] = Map([])
  for sym in aig.symbols {
    let limit = symbol_section_len(aig, sym.kind)
    if sym.index < 0 || sym.index >= limit {
      return Err(
        InvalidSymbol(
          0,
          "symbol " +
          sym.kind.prefix() +
          sym.index.to_string() +
          " out of range 0..<" +
          limit.to_string(),
        ),
      )
    }
    if sym.name.length() == 0 {
      return Err(
        InvalidSymbol(
          0,
          "empty symbol name for " + sym.kind.prefix() + sym.index.to_string(),
        ),
      )
    }
    for ch in sym.name {
      if ch == '\n' || ch == '\r' {
        return Err(
          InvalidSymbol(
            0,
            "symbol name contains newline for " +
            sym.kind.prefix() +
            sym.index.to_string(),
          ),
        )
      }
    }
    let key = (symbol_kind_code(sym.kind).to_int64() << 32) |
      sym.index.to_int64()
    if seen_syms.contains(key) {
      return Err(
        InvalidSymbol(
          0,
          "duplicate symbol for " + sym.kind.prefix() + sym.index.to_string(),
        ),
      )
    }
    seen_syms[key] = true
  }

  Ok(())
}

///|
/// Return `true` iff `aig` already satisfies the strict binary `.aig` layout invariants:
/// `M == I + L + A`, inputs `2..2*I`, latches `2*(I+1)..2*(I+L)`, ANDs `2*(I+L+1)..2*(I+L+A)`,
/// and `lhs > rhs0 >= rhs1` for every AND gate.
pub fn is_canonical_binary(aig : Aig) -> Bool {
  let ni = aig.inputs.length()
  let nl = aig.latches.length()
  let na = aig.ands.length()
  if aig.maxvar != ni + nl + na {
    return false
  }
  for i in 0..<ni {
    if aig.inputs[i] != (i + 1) * 2 {
      return false
    }
  }
  for i in 0..<nl {
    if aig.latches[i].lhs != (ni + i + 1) * 2 {
      return false
    }
  }
  for i in 0..<na {
    let g = aig.ands[i]
    let expected = (ni + nl + i + 1) * 2
    if g.lhs != expected {
      return false
    }
    if g.rhs0 < 0 || g.rhs1 < 0 || g.rhs0 >= g.lhs || g.rhs1 > g.rhs0 {
      return false
    }
  }
  true
}

///|
/// Validate and re-index any valid AIGER circuit into canonical binary-ready layout:
/// `M = I + L + A`, inputs `2..2*I`, latches `2*(I+1)..2*(I+L)`, topologically sorted
/// AND gates `2*(I+L+1)..2*(I+L+A)` with `lhs > rhs0 >= rhs1`, preserving exact
/// functional semantics, section orders, symbols, and comments.
pub fn canonicalize(aig : Aig) -> Result[Aig, AigerError] {
  match validate_aig(aig) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let ni = aig.inputs.length()
  let nl = aig.latches.length()
  let na = aig.ands.length()
  let new_maxvar = ni + nl + na

  let and_idx_by_var : FixedArray[Int32] = FixedArray::make(aig.maxvar + 1, -1)
  for i in 0..<na {
    and_idx_by_var[aig.ands[i].lhs >> 1] = i
  }

  // Deterministic topological post-order DFS over AND gates
  let visited : FixedArray[Int32] = FixedArray::make(na, 0)
  let topo_order : Array[Int32] = []
  let stack_gate : Array[Int32] = []
  let stack_step : Array[Int32] = []
  for start in 0..<na {
    if visited[start] != 0 {
      continue
    }
    visited[start] = 1
    stack_gate.push(start)
    stack_step.push(0)
    while stack_gate.length() > 0 {
      let top = stack_gate.length() - 1
      let g_idx = stack_gate[top]
      let step = stack_step[top]
      if step == 2 {
        visited[g_idx] = 2
        topo_order.push(g_idx)
        let _ = stack_gate.pop()
        let _ = stack_step.pop()
        continue
      }
      stack_step[top] = step + 1
      let gate = aig.ands[g_idx]
      let child_lit = if step == 0 { gate.rhs0 } else { gate.rhs1 }
      let child_and = and_idx_by_var[child_lit >> 1]
      if child_and >= 0 && visited[child_and] == 0 {
        visited[child_and] = 1
        stack_gate.push(child_and)
        stack_step.push(0)
      }
    }
  }

  // Variable remapping table: old_var -> new_var
  let var_map : FixedArray[Int32] = FixedArray::make(aig.maxvar + 1, 0)
  let new_inputs : Array[Int32] = Array::make(ni, 0)
  for i in 0..<ni {
    let nv = i + 1
    var_map[aig.inputs[i] >> 1] = nv
    new_inputs[i] = nv * 2
  }
  for i in 0..<nl {
    let nv = ni + i + 1
    var_map[aig.latches[i].lhs >> 1] = nv
  }
  for i in 0..<na {
    let old_gate = aig.ands[topo_order[i]]
    let nv = ni + nl + i + 1
    var_map[old_gate.lhs >> 1] = nv
  }

  fn remap(lit : Int32) -> Int32 {
    (var_map[lit >> 1] << 1) | (lit & 1)
  }

  let new_latches : Array[AigLatch] = []
  for i in 0..<nl {
    let old = aig.latches[i]
    new_latches.push({
      lhs: (ni + i + 1) * 2,
      next: remap(old.next),
      reset: old.reset,
    })
  }
  let new_outputs : Array[Int32] = []
  for lit in aig.outputs {
    new_outputs.push(remap(lit))
  }
  let new_bad : Array[Int32] = []
  for lit in aig.bad {
    new_bad.push(remap(lit))
  }
  let new_constraints : Array[Int32] = []
  for lit in aig.constraints {
    new_constraints.push(remap(lit))
  }
  let new_justice : Array[Array[Int32]] = []
  for prop in aig.justice {
    let mapped : Array[Int32] = []
    for lit in prop {
      mapped.push(remap(lit))
    }
    new_justice.push(mapped)
  }
  let new_fairness : Array[Int32] = []
  for lit in aig.fairness {
    new_fairness.push(remap(lit))
  }
  let new_ands : Array[AigAnd] = []
  for i in 0..<na {
    let old = aig.ands[topo_order[i]]
    let lhs = (ni + nl + i + 1) * 2
    let r0 = remap(old.rhs0)
    let r1 = remap(old.rhs1)
    let (rhs0, rhs1) = if r0 >= r1 { (r0, r1) } else { (r1, r0) }
    new_ands.push({ lhs, rhs0, rhs1, })
  }
  let new_symbols : Array[AigSymbol] = []
  for sym in aig.symbols {
    new_symbols.push({ kind: sym.kind, index: sym.index, name: sym.name, })
  }
  let new_comments : Array[String] = []
  for line in aig.comments {
    new_comments.push(line)
  }

  Ok({
    maxvar: new_maxvar,
    inputs: new_inputs,
    latches: new_latches,
    outputs: new_outputs,
    bad: new_bad,
    constraints: new_constraints,
    justice: new_justice,
    fairness: new_fairness,
    ands: new_ands,
    symbols: new_symbols,
    comments: new_comments,
  })
}

///|
/// Compute the maximum combinational AND-gate depth of an AIGER circuit.
pub fn compute_logic_depth(aig : Aig) -> Result[Int32, AigerError] {
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let depth : FixedArray[Int32] = FixedArray::make(canon.maxvar + 1, 0)
  let mut max_gate_depth = 0
  for gate in canon.ands {
    let d0 = depth[gate.rhs0 >> 1]
    let d1 = depth[gate.rhs1 >> 1]
    let d = (if d0 >= d1 { d0 } else { d1 }) + 1
    depth[gate.lhs >> 1] = d
    if d > max_gate_depth {
      max_gate_depth = d
    }
  }
  Ok(max_gate_depth)
}

///|
/// Inspect structural metrics, canonical binary status, AIGER 1.9 usage,
/// logic depth, and canonical `.aig` SHA-256 fingerprint for `aig`.
pub fn compute_stats(aig : Aig) -> Result[AigStats, AigerError] {
  let depth = match compute_logic_depth(aig) {
    Ok(d) => d
    Err(e) => return Err(e)
  }
  let bin = match encode_binary(aig) {
    Ok(b) => b
    Err(e) => return Err(e)
  }
  Ok({
    maxvar: aig.maxvar,
    num_inputs: aig.inputs.length(),
    num_latches: aig.latches.length(),
    num_outputs: aig.outputs.length(),
    num_ands: aig.ands.length(),
    num_bad: aig.bad.length(),
    num_constraints: aig.constraints.length(),
    num_justice: aig.justice.length(),
    num_fairness: aig.fairness.length(),
    num_symbols: aig.symbols.length(),
    max_logic_depth: depth,
    is_combinational: aig.is_combinational(),
    is_canonical_binary: is_canonical_binary(aig),
    uses_aiger_1_9: aig.uses_aiger_1_9(),
    sha256_canonical_aig: sha256_hex(bin),
  })
}
