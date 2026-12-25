///|
/// Parse a non-negative ASCII decimal integer with overflow guard (`<= 2*AIGER_MAX_VAR + 1`).
fn parse_uint_token(
  token : String,
  line_no : Int32,
  max_val : Int32,
) -> Result[Int32, AigerError] {
  if token.length() == 0 {
    return Err(
      InvalidSyntax(line_no, "expected unsigned integer, found empty token"),
    )
  }
  let mut acc : Int64 = 0L
  let limit = max_val.to_int64()
  for ch in token {
    let code = ch.to_int()
    if code < 48 || code > 57 {
      return Err(
        InvalidSyntax(line_no, "invalid unsigned integer token '" + token + "'"),
      )
    }
    acc = acc * 10L + (code - 48).to_int64()
    if acc > limit {
      return Err(
        InvalidSyntax(
          line_no,
          "integer token '" +
          token +
          "' exceeds maximum allowed value " +
          max_val.to_string(),
        ),
      )
    }
  }
  Ok(acc.to_int())
}

///|
/// Split a single-space-delimited AIGER line strictly without swallowing double/leading/trailing spaces.
fn split_strict_spaces(
  line : String,
  line_no : Int32,
) -> Result[Array[String], AigerError] {
  if line.length() == 0 {
    return Err(InvalidSyntax(line_no, "unexpected blank line"))
  }
  let tokens : Array[String] = []
  let sb = StringBuilder()
  let mut prev_space = false
  let mut idx = 0
  for ch in line {
    if ch == ' ' {
      if idx == 0 || prev_space {
        return Err(
          InvalidSyntax(line_no, "unexpected leading or repeated space in line"),
        )
      }
      tokens.push(sb.to_string())
      sb.reset()
      prev_space = true
    } else if ch == '\t' {
      return Err(
        InvalidSyntax(line_no, "unexpected tab character in AIGER line"),
      )
    } else {
      sb.write_char(ch)
      prev_space = false
    }
    idx = idx + 1
  }
  if prev_space {
    return Err(InvalidSyntax(line_no, "unexpected trailing space in line"))
  }
  tokens.push(sb.to_string())
  Ok(tokens)
}

///|
/// Parse an AIGER 1.0/1.9 header line (`aag ...` or `aig ...`).
fn parse_header_line(
  line : String,
  expected_magic : String,
) -> Result[AigHeader, AigerError] {
  let tokens = match split_strict_spaces(line, 1) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  if tokens.length() < 6 || tokens.length() > 10 {
    return Err(
      InvalidHeader(
        1,
        "header must have 5 to 9 integer fields after '" +
        expected_magic +
        "', found " +
        (tokens.length() - 1).to_string(),
      ),
    )
  }
  if tokens[0] != expected_magic {
    return Err(
      InvalidHeader(
        1,
        "expected header magic '" +
        expected_magic +
        "', found '" +
        tokens[0] +
        "'",
      ),
    )
  }
  let nums : Array[Int32] = Array::make(9, 0)
  for i in 1..<tokens.length() {
    let max_field = if i == 1 { AIGER_MAX_VAR } else { AIGER_MAX_VAR }
    match parse_uint_token(tokens[i], 1, max_field) {
      Ok(v) => nums[i - 1] = v
      Err(e) => return Err(e)
    }
  }
  let maxvar = nums[0]
  let num_inputs = nums[1]
  let num_latches = nums[2]
  let num_outputs = nums[3]
  let num_ands = nums[4]
  let num_bad = nums[5]
  let num_constraints = nums[6]
  let num_justice = nums[7]
  let num_fairness = nums[8]
  if maxvar < num_inputs + num_latches + num_ands {
    return Err(
      InvalidHeader(
        1,
        "M (" +
        maxvar.to_string() +
        ") < I + L + A (" +
        (num_inputs + num_latches + num_ands).to_string() +
        ")",
      ),
    )
  }
  Ok({
    maxvar,
    num_inputs,
    num_latches,
    num_outputs,
    num_ands,
    num_bad,
    num_constraints,
    num_justice,
    num_fairness,
  })
}

///|
/// Parse an AIGER 1.0/1.9 symbol table line (`<kind><pos> <name>`).
fn parse_symbol_line(
  line : String,
  line_no : Int32,
) -> Result[AigSymbol, AigerError] {
  if line.length() < 4 {
    return Err(InvalidSymbol(line_no, "symbol line too short: '" + line + "'"))
  }
  let mut space_pos = -1
  let chars : Array[Char] = []
  let mut i = 0
  for ch in line {
    if ch == ' ' && space_pos < 0 {
      space_pos = i
    }
    chars.push(ch)
    i = i + 1
  }
  if space_pos < 2 || space_pos + 1 >= chars.length() {
    return Err(
      InvalidSymbol(
        line_no,
        "symbol line must match '<kind><index> <name>': '" + line + "'",
      ),
    )
  }
  let kind = match chars[0] {
    'i' => SymInput
    'l' => SymLatch
    'o' => SymOutput
    'b' => SymBad
    'c' => SymConstraint
    'j' => SymJustice
    'f' => SymFairness
    _ =>
      return Err(
        InvalidSymbol(
          line_no,
          "unknown symbol prefix '" + chars[0].to_string() + "'",
        ),
      )
  }
  let idx_sb = StringBuilder()
  for k in 1..<space_pos {
    idx_sb.write_char(chars[k])
  }
  let index = match
    parse_uint_token(idx_sb.to_string(), line_no, AIGER_MAX_VAR) {
    Ok(v) => v
    Err(_) =>
      return Err(
        InvalidSymbol(
          line_no,
          "invalid symbol index '" + idx_sb.to_string() + "'",
        ),
      )
  }
  let name_sb = StringBuilder()
  for k in (space_pos + 1)..<chars.length() {
    name_sb.write_char(chars[k])
  }
  let name = name_sb.to_string()
  if name.length() == 0 {
    return Err(InvalidSymbol(line_no, "empty symbol name"))
  }
  Ok({ kind, index, name, })
}

///|
/// Parse a latch reset token (`0`, `1`, or `lhs`).
fn parse_latch_reset(
  token : String,
  lhs : Int32,
  max_lit : Int32,
  line_no : Int32,
) -> Result[LatchReset, AigerError] {
  let val = match parse_uint_token(token, line_no, max_lit) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if val == LIT_FALSE {
    Ok(ResetZero)
  } else if val == LIT_TRUE {
    Ok(ResetOne)
  } else if val == lhs {
    Ok(ResetUndef)
  } else {
    Err(InvalidLatchReset(line_no, lhs, val))
  }
}

///|
/// Format the header line `magic M I L O A [B [C [J [F]]]]`, omitting trailing zero 1.9 counts.
fn format_header_line(magic : String, aig : Aig) -> String {
  let sb = StringBuilder()
  sb.write_string(magic)
  sb.write_char(' ')
  sb.write_string(aig.maxvar.to_string())
  sb.write_char(' ')
  sb.write_string(aig.inputs.length().to_string())
  sb.write_char(' ')
  sb.write_string(aig.latches.length().to_string())
  sb.write_char(' ')
  sb.write_string(aig.outputs.length().to_string())
  sb.write_char(' ')
  sb.write_string(aig.ands.length().to_string())
  let nb = aig.bad.length()
  let nc = aig.constraints.length()
  let nj = aig.justice.length()
  let nf = aig.fairness.length()
  if nf > 0 {
    sb.write_char(' ')
    sb.write_string(nb.to_string())
    sb.write_char(' ')
    sb.write_string(nc.to_string())
    sb.write_char(' ')
    sb.write_string(nj.to_string())
    sb.write_char(' ')
    sb.write_string(nf.to_string())
  } else if nj > 0 {
    sb.write_char(' ')
    sb.write_string(nb.to_string())
    sb.write_char(' ')
    sb.write_string(nc.to_string())
    sb.write_char(' ')
    sb.write_string(nj.to_string())
  } else if nc > 0 {
    sb.write_char(' ')
    sb.write_string(nb.to_string())
    sb.write_char(' ')
    sb.write_string(nc.to_string())
  } else if nb > 0 {
    sb.write_char(' ')
    sb.write_string(nb.to_string())
  }
  sb.to_string()
}

///|
/// Split a string into LF/CRLF-normalized lines, preserving trailing empty lines inside comments.
fn split_lines_preserve(text : String) -> Array[String] {
  let lines : Array[String] = []
  let chars : Array[Char] = []
  for ch in text {
    chars.push(ch)
  }
  let n = chars.length()
  let mut i = 0
  let sb = StringBuilder()
  while i < n {
    let ch = chars[i]
    if ch == '\r' {
      lines.push(sb.to_string())
      sb.reset()
      if i + 1 < n && chars[i + 1] == '\n' {
        i = i + 2
      } else {
        i = i + 1
      }
    } else if ch == '\n' {
      lines.push(sb.to_string())
      sb.reset()
      i = i + 1
    } else {
      sb.write_char(ch)
      i = i + 1
    }
  }
  let rem = sb.to_string()
  if rem.length() > 0 {
    lines.push(rem)
  }
  lines
}

///|
/// Parse an AIGER 1.0 or 1.9 ASCII (`.aag`) text string with strict fail-closed validation.
/// Handles optional leading UTF-8 BOM (`\u{FEFF}`) and LF/CRLF line endings cleanly.
pub fn parse_ascii(text : String) -> Result[Aig, AigerError] {
  // Strip optional leading BOM U+FEFF cleanly
  let clean = if text.has_prefix("\u{FEFF}") {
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
  let lines = split_lines_preserve(clean)
  if lines.length() == 0 {
    return Err(UnexpectedEof(1, "empty AIGER ASCII input"))
  }
  let hdr = match parse_header_line(lines[0], "aag") {
    Ok(h) => h
    Err(e) => return Err(e)
  }
  let max_lit = hdr.maxvar * 2 + 1
  let mut cursor = 1

  fn next_line(ctx : String) -> Result[(Int32, String), AigerError] {
    if cursor >= lines.length() {
      return Err(
        UnexpectedEof(cursor + 1, "unexpected EOF while reading " + ctx),
      )
    }
    let ln = lines[cursor]
    let line_no = cursor + 1
    cursor = cursor + 1
    Ok((line_no, ln))
  }

  fn parse_single_lit(ctx : String) -> Result[(Int32, Int32), AigerError] {
    let (line_no, ln) = match next_line(ctx) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let toks = match split_strict_spaces(ln, line_no) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    if toks.length() != 1 {
      return Err(
        InvalidSyntax(
          line_no,
          "expected 1 literal for " +
          ctx +
          ", found " +
          toks.length().to_string(),
        ),
      )
    }
    match parse_uint_token(toks[0], line_no, max_lit) {
      Ok(lit) => Ok((line_no, lit))
      Err(e) => Err(e)
    }
  }

  // Inputs
  let inputs : Array[Int32] = []
  for _ in 0..<hdr.num_inputs {
    let (line_no, lit) = match parse_single_lit("input") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if lit < 2 || lit > hdr.maxvar * 2 || (lit & 1) != 0 {
      return Err(
        InvalidLhs(line_no, lit, "input literal must be even in [2, 2*M]"),
      )
    }
    inputs.push(lit)
  }

  // Latches
  let latches : Array[AigLatch] = []
  for _ in 0..<hdr.num_latches {
    let (line_no, ln) = match next_line("latch") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let toks = match split_strict_spaces(ln, line_no) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    if toks.length() != 2 && toks.length() != 3 {
      return Err(
        InvalidSyntax(
          line_no,
          "latch line expects 2 or 3 fields (<lhs> <next> [<reset>]), found " +
          toks.length().to_string(),
        ),
      )
    }
    let lhs = match parse_uint_token(toks[0], line_no, max_lit) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if lhs < 2 || lhs > hdr.maxvar * 2 || (lhs & 1) != 0 {
      return Err(InvalidLhs(line_no, lhs, "latch LHS must be even in [2, 2*M]"))
    }
    let next = match parse_uint_token(toks[1], line_no, max_lit) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let reset = if toks.length() == 3 {
      match parse_latch_reset(toks[2], lhs, max_lit, line_no) {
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
    match parse_single_lit("output") {
      Ok((_, lit)) => outputs.push(lit)
      Err(e) => return Err(e)
    }
  }

  // Bad properties (AIGER 1.9)
  let bad : Array[Int32] = []
  for _ in 0..<hdr.num_bad {
    match parse_single_lit("bad property") {
      Ok((_, lit)) => bad.push(lit)
      Err(e) => return Err(e)
    }
  }

  // Invariant constraints (AIGER 1.9)
  let constraints : Array[Int32] = []
  for _ in 0..<hdr.num_constraints {
    match parse_single_lit("constraint") {
      Ok((_, lit)) => constraints.push(lit)
      Err(e) => return Err(e)
    }
  }

  // Justice property sizes + literals (AIGER 1.9)
  let justice_sizes : Array[Int32] = []
  for _ in 0..<hdr.num_justice {
    let (line_no, ln) = match next_line("justice property size") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let toks = match split_strict_spaces(ln, line_no) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    if toks.length() != 1 {
      return Err(InvalidSyntax(line_no, "justice size line expects 1 integer"))
    }
    match parse_uint_token(toks[0], line_no, AIGER_MAX_VAR) {
      Ok(sz) => justice_sizes.push(sz)
      Err(e) => return Err(e)
    }
  }
  let justice : Array[Array[Int32]] = []
  for sz in justice_sizes {
    let prop : Array[Int32] = []
    for _ in 0..<sz {
      match parse_single_lit("justice literal") {
        Ok((_, lit)) => prop.push(lit)
        Err(e) => return Err(e)
      }
    }
    justice.push(prop)
  }

  // Fairness constraints (AIGER 1.9)
  let fairness : Array[Int32] = []
  for _ in 0..<hdr.num_fairness {
    match parse_single_lit("fairness constraint") {
      Ok((_, lit)) => fairness.push(lit)
      Err(e) => return Err(e)
    }
  }

  // AND gates
  let ands : Array[AigAnd] = []
  for _ in 0..<hdr.num_ands {
    let (line_no, ln) = match next_line("AND gate") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let toks = match split_strict_spaces(ln, line_no) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    if toks.length() != 3 {
      return Err(
        InvalidSyntax(
          line_no,
          "AND gate line expects 3 literals (<lhs> <rhs0> <rhs1>), found " +
          toks.length().to_string(),
        ),
      )
    }
    let lhs = match parse_uint_token(toks[0], line_no, max_lit) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if lhs < 2 || lhs > hdr.maxvar * 2 || (lhs & 1) != 0 {
      return Err(InvalidLhs(line_no, lhs, "AND LHS must be even in [2, 2*M]"))
    }
    let rhs0 = match parse_uint_token(toks[1], line_no, max_lit) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let rhs1 = match parse_uint_token(toks[2], line_no, max_lit) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    ands.push({ lhs, rhs0, rhs1, })
  }

  // Optional symbol table and comment section
  let symbols : Array[AigSymbol] = []
  let comments : Array[String] = []
  while cursor < lines.length() {
    let ln = lines[cursor]
    let line_no = cursor + 1
    cursor = cursor + 1
    if ln == "c" {
      while cursor < lines.length() {
        comments.push(lines[cursor])
        cursor = cursor + 1
      }
      break
    }
    match parse_symbol_line(ln, line_no) {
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
/// Parse an AIGER ASCII (`.aag`) file from raw UTF-8 bytes (rejecting invalid UTF-8 fail-closed).
pub fn parse_ascii_bytes(data : Bytes) -> Result[Aig, AigerError] {
  let start = if data.length() >= 3 &&
    data[0] == b'\xEF' &&
    data[1] == b'\xBB' &&
    data[2] == b'\xBF' {
    3
  } else {
    0
  }
  match decode_utf8_strict(data, start, data.length()) {
    Ok(text) => parse_ascii(text)
    Err(e) => Err(e)
  }
}

///|
/// Serialize a valid `Aig` to normative AIGER 1.0 / 1.9 ASCII (`.aag`) text with LF line endings.
pub fn encode_ascii(aig : Aig) -> Result[String, AigerError] {
  match validate_aig(aig) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let sb = StringBuilder()
  sb.write_string(format_header_line("aag", aig))
  sb.write_char('\n')
  for lit in aig.inputs {
    sb.write_string(lit.to_string())
    sb.write_char('\n')
  }
  for latch in aig.latches {
    sb.write_string(latch.lhs.to_string())
    sb.write_char(' ')
    sb.write_string(latch.next.to_string())
    match latch.reset {
      ResetZero => ()
      ResetOne => sb.write_string(" 1")
      ResetUndef => {
        sb.write_char(' ')
        sb.write_string(latch.lhs.to_string())
      }
    }
    sb.write_char('\n')
  }
  for lit in aig.outputs {
    sb.write_string(lit.to_string())
    sb.write_char('\n')
  }
  for lit in aig.bad {
    sb.write_string(lit.to_string())
    sb.write_char('\n')
  }
  for lit in aig.constraints {
    sb.write_string(lit.to_string())
    sb.write_char('\n')
  }
  for prop in aig.justice {
    sb.write_string(prop.length().to_string())
    sb.write_char('\n')
  }
  for prop in aig.justice {
    for lit in prop {
      sb.write_string(lit.to_string())
      sb.write_char('\n')
    }
  }
  for lit in aig.fairness {
    sb.write_string(lit.to_string())
    sb.write_char('\n')
  }
  for gate in aig.ands {
    sb.write_string(gate.lhs.to_string())
    sb.write_char(' ')
    sb.write_string(gate.rhs0.to_string())
    sb.write_char(' ')
    sb.write_string(gate.rhs1.to_string())
    sb.write_char('\n')
  }
  for sym in aig.symbols {
    sb.write_string(sym.kind.prefix())
    sb.write_string(sym.index.to_string())
    sb.write_char(' ')
    sb.write_string(sym.name)
    sb.write_char('\n')
  }
  if aig.comments.length() > 0 {
    sb.write_string("c\n")
    for line in aig.comments {
      sb.write_string(line)
      sb.write_char('\n')
    }
  }
  Ok(sb.to_string())
}

///|
/// Serialize a valid `Aig` to UTF-8 encoded AIGER ASCII (`.aag`) bytes.
pub fn encode_ascii_bytes(aig : Aig) -> Result[Bytes, AigerError] {
  match encode_ascii(aig) {
    Ok(text) => Ok(encode_utf8_bytes(text))
    Err(e) => Err(e)
  }
}
