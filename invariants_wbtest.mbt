///|
test "wb unsigned LEB128 exact boundary round-trip (1, 2, 3, 4, 5 bytes)" {
  let values = [
    0, 1, 2, 127, 128, 129, 255, 16383, 16384, 65535, 2097151, 2097152, 268435455,
    268435456, 1073741822,
  ]
  for v in values {
    let buf : Array[Byte] = []
    encode_leb128(buf, v)
    let bytes = Bytes::from_array(buf)
    let (decoded, next_pos) = decode_leb128(bytes, 0).unwrap()
    assert_eq(decoded, v)
    assert_eq(next_pos, bytes.length())
  }
  // Exact length checks at 7-bit boundaries
  let b1 : Array[Byte] = []
  encode_leb128(b1, 127)
  assert_eq(b1.length(), 1)
  let b2 : Array[Byte] = []
  encode_leb128(b2, 128)
  assert_eq(b2.length(), 2)
  let b3 : Array[Byte] = []
  encode_leb128(b3, 16384)
  assert_eq(b3.length(), 3)
}

///|
test "wb strict UTF-8 encode/decode round-trip across 1/2/3/4-byte scalar values" {
  let sample = "ASCII_0123 | café | 硬件形式化验证 | \u{1F680}"
  let encoded = encode_utf8_bytes(sample)
  let decoded = decode_utf8_strict(encoded, 0, encoded.length()).unwrap()
  assert_eq(decoded, sample)

  // Reject overlong 2-byte NUL (0xC0 0x80) and UTF-16 surrogate U+D800 (0xED 0xA0 0x80)
  assert_true(decode_utf8_strict(b"\xC0\x80", 0, 2) is Err(InvalidUtf8(_, _)))
  assert_true(
    decode_utf8_strict(b"\xED\xA0\x80", 0, 3) is Err(InvalidUtf8(_, _)),
  )
  assert_true(
    decode_utf8_strict(b"\xF4\x90\x80\x80", 0, 4) is Err(InvalidUtf8(_, _)),
  )
}

///|
test "wb strict UTF-16 LE/BE supplementary scalar round-trip and surrogate rejection" {
  // Encode "A\u{1F680}" (ASCII + supplementary plane U+1F680 -> surrogate pair D83D DE80)
  let u16_le = b"\xFF\xFE\x41\x00\x3D\xD8\x80\xDE"
  let u16_be = b"\xFE\xFF\x00\x41\xD8\x3D\xDE\x80"
  assert_eq(decode_text_bytes_strict(u16_le).unwrap(), "A\u{1F680}")
  assert_eq(decode_text_bytes_strict(u16_be).unwrap(), "A\u{1F680}")
  // Truncated high surrogate at EOF rejected fail-closed
  assert_true(
    decode_text_bytes_strict(b"\xFF\xFE\x3D\xD8") is Err(InvalidUtf8(_, _)),
  )
}

///|
test "wb DPLL 2WL solver handles empty clauses, tautologies, and PHP(3,2) UNSAT" {
  // Empty clause -> UNSAT
  let cnf_empty : DimacsCnf = {
    num_vars: 2,
    clauses: [[]],
    var_map: [],
    asserted_lits: [],
    comments: [],
  }
  assert_eq(solve_cnf(cnf_empty), Unsat)

  // Tautology-only CNF -> SAT
  let cnf_taut : DimacsCnf = {
    num_vars: 2,
    clauses: [[1, -1], [2, -2, 2]],
    var_map: [],
    asserted_lits: [],
    comments: [],
  }
  assert_true(solve_cnf(cnf_taut) is Sat(_))

  // Pigeonhole principle PHP(3, 2): 3 pigeons into 2 holes -> UNSAT
  // Vars: p_{i,h} = i*2 + h + 1 for i in 0..2, h in 0..1 (6 vars)
  let php : DimacsCnf = {
    num_vars: 6,
    clauses: [
      [1, 2],
      [3, 4],
      [5, 6],
      [-1, -3],
      [-1, -5],
      [-3, -5],
      [-2, -4],
      [-2, -6],
      [-4, -6],
    ],
    var_map: [],
    asserted_lits: [],
    comments: [],
  }
  assert_eq(solve_cnf(php), Unsat)
}

///|
test "wb audit_aig rejects invalid sim_samples <= 0 and corrupted circuits fail-closed" {
  let ha = make_half_adder()
  assert_true(audit_aig(ha, sim_samples=0) is Err(InvalidArgument(_)))

  // Synthesize a deliberately invalid Aig with a combinational cycle
  let cyclic : Aig = {
    maxvar: 2,
    inputs: [2],
    latches: [],
    outputs: [4],
    bad: [],
    constraints: [],
    justice: [],
    fairness: [],
    ands: [{ lhs: 4, rhs0: 4, rhs1: 2, }],
    symbols: [],
    comments: [],
  }
  assert_true(audit_aig(cyclic) is Err(AuditFailed(_)))
}
