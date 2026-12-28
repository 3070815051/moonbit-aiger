///|
/// Encode a non-negative integer as AIGER unsigned LEB128 (7-bit varint).
fn encode_leb128(out : Array[Byte], value : Int32) -> Unit {
  let mut x = value
  while x >= 128 {
    out.push(((x & 0x7F) | 0x80).to_byte())
    x = x >> 7
  }
  out.push((x & 0x7F).to_byte())
}

///|
/// Decode an AIGER unsigned LEB128 varint starting at `pos`, returning `(value, next_pos)`.
/// Rejects EOF truncation and 31-bit integer overflow fail-closed.
fn decode_leb128(
  data : Bytes,
  pos : Int32,
) -> Result[(Int32, Int32), AigerError] {
  let mut x : Int64 = 0L
  let mut shift = 0
  let mut p = pos
  let n = data.length()
  let max_lit_64 = (AIGER_MAX_VAR * 2 + 1).to_int64()
  while true {
    if p >= n {
      return Err(
        UnexpectedEof(
          p, "truncated unsigned LEB128 delta in binary AND section",
        ),
      )
    }
    let b = data[p].to_int()
    p = p + 1
    if shift > 28 {
      return Err(
        InvalidVarint(pos, "unsigned LEB128 varint exceeds 32-bit range"),
      )
    }
    let chunk = (b & 0x7F).to_int64() << shift
    x = x | chunk
    if x > max_lit_64 {
      return Err(
        InvalidVarint(
          pos, "unsigned LEB128 delta exceeds maximum literal bound",
        ),
      )
    }
    if (b & 0x80) == 0 {
      return Ok((x.to_int(), p))
    }
    shift = shift + 7
  }
  Err(InvalidVarint(pos, "unreachable varint termination"))
}

///|
/// Read a single LF-terminated line (accepting optional `\r` immediately before `\n`)
/// from a raw byte buffer, returning `(decoded_line, next_pos)`.
fn read_lf_line_strict(
  data : Bytes,
  pos : Int32,
  line_no : Int32,
  require_lf : Bool,
) -> Result[(String, Int32), AigerError] {
  let n = data.length()
  if pos >= n {
    return Err(
      UnexpectedEof(pos, "unexpected EOF reading line " + line_no.to_string()),
    )
  }
  let mut end = pos
  while end < n && data[end] != b'\n' {
    end = end + 1
  }
  if end >= n && require_lf {
    return Err(
      UnexpectedEof(pos, "missing LF terminator on line " + line_no.to_string()),
    )
  }
  let text_end = if end > pos && data[end - 1] == b'\r' { end - 1 } else { end }
  let line = match decode_utf8_strict(data, pos, text_end) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let next_pos = if end < n { end + 1 } else { n }
  Ok((line, next_pos))
}

///|
/// Parse an AIGER 1.0 or 1.9 Binary (`.aig`) bitstream with strict fail-closed validation.
/// Enforces `M == I + L + A`, exact LEB128 delta bounds (`lhs > rhs0 >= rhs1`),
/// latch reset validity (`0`, `1`, or `lhs`), strict UTF-8 symbol/comment decoding,
/// and full structural validation.
pub fn parse_binary(data : Bytes) -> Result[Aig, AigerError] {
  if data.length() == 0 {
    return Err(UnexpectedEof(0, "empty AIGER binary input"))
  }
  let mut pos = 0
  let mut line_no = 1
  let (hdr_line, next_p) = match read_lf_line_strict(data, pos, line_no, true) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  pos = next_p
  line_no = line_no + 1

  let hdr = match parse_header_line(hdr_line, "aig") {
    Ok(h) => h
    Err(e) => return Err(e)
  }
  if hdr.maxvar != hdr.num_inputs + hdr.num_latches + hdr.num_ands {
    return Err(
      InvalidHeader(
        1,
        "binary AIGER requires M == I + L + A, found M=" +
        hdr.maxvar.to_string() +
        " vs I+L+A=" +
        (hdr.num_inputs + hdr.num_latches + hdr.num_ands).to_string(),
      ),
    )
  }
  let max_lit = hdr.maxvar * 2 + 1

  // Implicit inputs 2, 4, ..., 2*I
  let inputs : Array[Int32] = Array::make(hdr.num_inputs, 0)
  for i in 0..<hdr.num_inputs {
    inputs[i] = (i + 1) * 2
  }

  fn read_single_lit(ctx : String) -> Result[Int32, AigerError] {
    let (ln, np) = match read_lf_line_strict(data, pos, line_no, true) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let cur_ln = line_no
    pos = np
    line_no = line_no + 1
    let toks = match split_strict_spaces(ln, cur_ln) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    if toks.length() != 1 {
      return Err(
        InvalidSyntax(
          cur_ln,
          "expected 1 literal for " +
          ctx +
          ", found " +
          toks.length().to_string(),
        ),
      )
    }
    parse_uint_token(toks[0], cur_ln, max_lit)
  }

  // Latches (implicit lhs = 2*(I + 1 + idx))
  let latches : Array[AigLatch] = []
  for idx in 0..<hdr.num_latches {
    let lhs = (hdr.num_inputs + idx + 1) * 2
    let (ln, np) = match read_lf_line_strict(data, pos, line_no, true) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let cur_ln = line_no
    pos = np
    line_no = line_no + 1
    let toks = match split_strict_spaces(ln, cur_ln) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    if toks.length() != 1 && toks.length() != 2 {
      return Err(
        InvalidSyntax(
          cur_ln,
          "binary latch line expects 1 or 2 fields (<next> [<reset>]), found " +
          toks.length().to_string(),
        ),
      )
    }
    let next = match parse_uint_token(toks[0], cur_ln, max_lit) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let reset = if toks.length() == 2 {
      match parse_latch_reset(toks[1], lhs, max_lit, cur_ln) {
        Ok(r) => r
        Err(e) => return Err(e)
      }
    } else {
      ResetZero
    }
    latches.push({ lhs, next, reset, })
  }

  // Outputs
  let outputs : Array[Int32] = []
  for _ in 0..<hdr.num_outputs {
    match read_single_lit("output") {
      Ok(lit) => outputs.push(lit)
      Err(e) => return Err(e)
    }
  }

  // Bad properties (AIGER 1.9)
  let bad : Array[Int32] = []
  for _ in 0..<hdr.num_bad {
    match read_single_lit("bad property") {
      Ok(lit) => bad.push(lit)
      Err(e) => return Err(e)
    }
  }

  // Invariant constraints (AIGER 1.9)
  let constraints : Array[Int32] = []
  for _ in 0..<hdr.num_constraints {
    match read_single_lit("constraint") {
      Ok(lit) => constraints.push(lit)
      Err(e) => return Err(e)
    }
  }

  // Justice sizes + literals (AIGER 1.9)
  let justice_sizes : Array[Int32] = []
  for _ in 0..<hdr.num_justice {
    let (ln, np) = match read_lf_line_strict(data, pos, line_no, true) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let cur_ln = line_no
    pos = np
    line_no = line_no + 1
    let toks = match split_strict_spaces(ln, cur_ln) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    if toks.length() != 1 {
      return Err(InvalidSyntax(cur_ln, "justice size line expects 1 integer"))
    }
    match parse_uint_token(toks[0], cur_ln, AIGER_MAX_VAR) {
      Ok(sz) => justice_sizes.push(sz)
      Err(e) => return Err(e)
    }
  }
  let justice : Array[Array[Int32]] = []
  for sz in justice_sizes {
    let prop : Array[Int32] = []
    for _ in 0..<sz {
      match read_single_lit("justice literal") {
        Ok(lit) => prop.push(lit)
        Err(e) => return Err(e)
      }
    }
    justice.push(prop)
  }

  // Fairness constraints (AIGER 1.9)
  let fairness : Array[Int32] = []
  for _ in 0..<hdr.num_fairness {
    match read_single_lit("fairness constraint") {
      Ok(lit) => fairness.push(lit)
      Err(e) => return Err(e)
    }
  }

  // Binary AND gates (2*A LEB128 deltas)
  let ands : Array[AigAnd] = []
  for idx in 0..<hdr.num_ands {
    let lhs = (hdr.num_inputs + hdr.num_latches + idx + 1) * 2
    let gate_offset = pos
    let (delta0, p1) = match decode_leb128(data, pos) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if delta0 < 1 || delta0 > lhs {
      return Err(BinaryOrderViolation(gate_offset, lhs, lhs - delta0, 0))
    }
    let rhs0 = lhs - delta0
    let (delta1, p2) = match decode_leb128(data, p1) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if delta1 < 0 || delta1 > rhs0 {
      return Err(BinaryOrderViolation(p1, lhs, rhs0, rhs0 - delta1))
    }
    let rhs1 = rhs0 - delta1
    pos = p2
    ands.push({ lhs, rhs0, rhs1, })
  }

  // Optional trailing symbol table and comment section
  let symbols : Array[AigSymbol] = []
  let comments : Array[String] = []
  while pos < data.length() {
    let (ln, np) = match read_lf_line_strict(data, pos, line_no, false) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let cur_ln = line_no
    pos = np
    line_no = line_no + 1
    if ln == "c" {
      if pos < data.length() {
        let rest = match decode_utf8_strict(data, pos, data.length()) {
          Ok(s) => s
          Err(e) => return Err(e)
        }
        let comment_lines = split_lines_preserve(rest)
        for cl in comment_lines {
          comments.push(cl)
        }
      }
      break
    }
    match parse_symbol_line(ln, cur_ln) {
      Ok(sym) => symbols.push(sym)
      Err(e) => return Err(e)
    }
  }

  let aig : Aig = {
    maxvar: hdr.maxvar,
    inputs,
    latches,
    outputs,
    bad,
    constraints,
    justice,
    fairness,
    ands,
    symbols,
    comments,
  }
  match validate_aig(aig) {
    Ok(_) => Ok(aig)
    Err(e) => Err(e)
  }
}

///|
/// Serialize any valid `Aig` to normative canonical AIGER 1.0 / 1.9 Binary (`.aig`) bytes.
/// Automatically canonicalizes non-topological or sparse-indexed `.aag` circuits
/// (`M = I + L + A`, `lhs > rhs0 >= rhs1`) before emitting LEB128 deltas.
pub fn encode_binary(aig : Aig) -> Result[Bytes, AigerError] {
  let canon = if is_canonical_binary(aig) {
    match validate_aig(aig) {
      Ok(_) => aig
      Err(e) => return Err(e)
    }
  } else {
    match canonicalize(aig) {
      Ok(c) => c
      Err(e) => return Err(e)
    }
  }
  let out : Array[Byte] = []
  push_utf8(out, format_header_line("aig", canon))
  out.push(b'\n')

  for latch in canon.latches {
    push_utf8(out, latch.next.to_string())
    match latch.reset {
      ResetZero => ()
      ResetOne => push_utf8(out, " 1")
      ResetUndef => {
        out.push(b' ')
        push_utf8(out, latch.lhs.to_string())
      }
    }
    out.push(b'\n')
  }
  for lit in canon.outputs {
    push_utf8(out, lit.to_string())
    out.push(b'\n')
  }
  for lit in canon.bad {
    push_utf8(out, lit.to_string())
    out.push(b'\n')
  }
  for lit in canon.constraints {
    push_utf8(out, lit.to_string())
    out.push(b'\n')
  }
  for prop in canon.justice {
    push_utf8(out, prop.length().to_string())
    out.push(b'\n')
  }
  for prop in canon.justice {
    for lit in prop {
      push_utf8(out, lit.to_string())
      out.push(b'\n')
    }
  }
  for lit in canon.fairness {
    push_utf8(out, lit.to_string())
    out.push(b'\n')
  }
  for gate in canon.ands {
    let delta0 = gate.lhs - gate.rhs0
    let delta1 = gate.rhs0 - gate.rhs1
    encode_leb128(out, delta0)
    encode_leb128(out, delta1)
  }
  for sym in canon.symbols {
    push_utf8(out, sym.kind.prefix())
    push_utf8(out, sym.index.to_string())
    out.push(b' ')
    push_utf8(out, sym.name)
    out.push(b'\n')
  }
  if canon.comments.length() > 0 {
    out.push(b'c')
    out.push(b'\n')
    for line in canon.comments {
      push_utf8(out, line)
      out.push(b'\n')
    }
  }
  Ok(Bytes::from_array(out))
}

///|
/// Auto-detect AIGER format (`.aag` ASCII in UTF-8/UTF-8-BOM/UTF-16-LE/BE-BOM or `.aig` Binary)
/// from raw bytes and parse strictly fail-closed.
pub fn parse_aiger(data : Bytes) -> Result[(AigerFormat, Aig), AigerError] {
  let n = data.length()
  // Check UTF-16 LE / BE BOM ASCII `.aag`
  if n >= 2 &&
    (
      (data[0] == b'\xFF' && data[1] == b'\xFE') ||
      (data[0] == b'\xFE' && data[1] == b'\xFF')
    ) {
    match parse_ascii_bytes(data) {
      Ok(aig) => return Ok((Ascii, aig))
      Err(e) => return Err(e)
    }
  }
  let start = if n >= 3 &&
    data[0] == b'\xEF' &&
    data[1] == b'\xBB' &&
    data[2] == b'\xBF' {
    3
  } else {
    0
  }
  if n - start < 4 {
    return Err(InvalidHeader(0, "input shorter than 4-byte AIGER header magic"))
  }
  let b0 = data[start]
  let b1 = data[start + 1]
  let b2 = data[start + 2]
  let b3 = data[start + 3]
  if b0 == b'a' && b1 == b'a' && b2 == b'g' && b3 == b' ' {
    match parse_ascii_bytes(data) {
      Ok(aig) => Ok((Ascii, aig))
      Err(e) => Err(e)
    }
  } else if start == 0 && b0 == b'a' && b1 == b'i' && b2 == b'g' && b3 == b' ' {
    match parse_binary(data) {
      Ok(aig) => Ok((Binary, aig))
      Err(e) => Err(e)
    }
  } else {
    Err(
      InvalidHeader(
        0, "unrecognized AIGER header magic (expected 'aag ' or 'aig ')",
      ),
    )
  }
}

///|
/// Losslessly transcode raw AIGER bytes (`.aag` or `.aig`) to the requested target format.
pub fn transcode_aiger(
  data : Bytes,
  target : AigerFormat,
) -> Result[Bytes, AigerError] {
  let (_, aig) = match parse_aiger(data) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match target {
    Ascii => encode_ascii_bytes(aig)
    Binary => encode_binary(aig)
  }
}
