///|
test "reject invalid header magic, M < I+L+A, and binary M != I+L+A" {
  assert_true(
    @aiger.parse_ascii("bad 1 1 0 0 0\n2\n") is Err(@aiger.InvalidHeader(1, _)),
  )
  assert_true(
    @aiger.parse_ascii("aag 1 2 0 0 0\n2\n4\n")
    is Err(@aiger.InvalidHeader(1, _)),
  )
  assert_true(
    @aiger.parse_binary(b"aig 5 2 0 1 1\n6\n\x02\x02")
    is Err(@aiger.InvalidHeader(1, _)),
  )
  assert_true(@aiger.parse_aiger(b"xyz") is Err(@aiger.InvalidHeader(0, _)))
  assert_true(@aiger.parse_binary(b"") is Err(@aiger.UnexpectedEof(0, _)))
}

///|
test "reject odd LHS, duplicate variable definitions, and undefined literals" {
  // Odd input literal 3
  assert_true(
    @aiger.parse_ascii("aag 2 1 0 0 0\n3\n") is Err(@aiger.InvalidLhs(2, 3, _)),
  )
  // Odd AND LHS 5
  assert_true(
    @aiger.parse_ascii("aag 3 2 0 1 1\n2\n4\n6\n5 2 4\n")
    is Err(@aiger.InvalidLhs(5, 5, _)),
  )
  // Duplicate definition across input and AND gate
  assert_true(
    @aiger.parse_ascii("aag 3 2 0 1 1\n2\n4\n4\n4 2 2\n")
    is Err(@aiger.DuplicateDefinition(_, 4)),
  )
  // Output references undefined variable 3 (lit 6) when M=3, I=1, A=0
  assert_true(
    @aiger.parse_ascii("aag 3 1 0 1 0\n2\n6\n")
    is Err(@aiger.UndefinedLiteral(_, 6, _)),
  )
  // Literal out of 2*M + 1 range
  assert_true(
    @aiger.parse_ascii("aag 2 1 0 1 0\n2\n8\n")
    is Err(@aiger.InvalidSyntax(3, _)),
  )
}

///|
test "reject combinational cycles fail-closed (self-loop and multi-node cycle)" {
  // Self-loop: 4 = 4 & 2
  let self_loop = "aag 2 1 0 1 1\n2\n4\n4 4 2\n"
  assert_true(
    @aiger.parse_ascii(self_loop) is Err(@aiger.CombinationalCycle(4)),
  )

  // 2-node cycle: 4 = 6 & 2, 6 = 4 & 2
  let two_cycle = "aag 3 1 0 1 2\n2\n4\n4 6 2\n6 4 2\n"
  assert_true(
    @aiger.parse_ascii(two_cycle) is Err(@aiger.CombinationalCycle(_)),
  )

  // 3-node cycle: 4 -> 6 -> 8 -> 4
  let three_cycle = "aag 4 1 0 1 3\n2\n4\n4 6 2\n6 8 2\n8 4 2\n"
  assert_true(
    @aiger.parse_ascii(three_cycle) is Err(@aiger.CombinationalCycle(_)),
  )
}

///|
test "reject invalid AIGER 1.9 latch reset values in ASCII and Binary" {
  // Latch lhs=4, reset=2 is illegal (only 0, 1, or lhs=4 allowed)
  assert_true(
    @aiger.parse_ascii("aag 2 1 1 0 0\n2\n4 2 2\n")
    is Err(@aiger.InvalidLatchReset(3, 4, 2)),
  )
  // Latch lhs=4, reset=3 is illegal
  assert_true(
    @aiger.parse_ascii("aag 2 1 1 0 0\n2\n4 2 3\n")
    is Err(@aiger.InvalidLatchReset(3, 4, 3)),
  )
  // Binary latch implicit lhs=4, reset=2 is illegal
  assert_true(
    @aiger.parse_binary(b"aig 2 1 1 0 0\n2 2\n")
    is Err(@aiger.InvalidLatchReset(2, 4, 2)),
  )
  // Valid resets 0, 1, and lhs=4 must succeed
  let ok_resets = @aiger.parse_ascii("aag 3 0 3 0 0\n2 2 0\n4 4 1\n6 6 6\n").unwrap()
  assert_eq(ok_resets.latches[0].reset, @aiger.ResetZero)
  assert_eq(ok_resets.latches[1].reset, @aiger.ResetOne)
  assert_eq(ok_resets.latches[2].reset, @aiger.ResetUndef)
}

///|
test "reject truncated varints, varint overflow, and binary order violations" {
  // Truncated LEB128 byte with continuation MSB=1
  assert_true(
    @aiger.parse_binary(b"aig 3 2 0 1 1\n6\n\x80")
    is Err(@aiger.UnexpectedEof(_, _)),
  )
  // Overflowing 6-byte LEB128 varint
  assert_true(
    @aiger.parse_binary(b"aig 3 2 0 1 1\n6\n\x81\x81\x81\x81\x81\x01")
    is Err(@aiger.InvalidVarint(_, _)),
  )
  // Binary order violation: delta0 == 0 implies rhs0 == lhs (combinational self-loop)
  assert_true(
    @aiger.parse_binary(b"aig 3 2 0 1 1\n6\n\x00\x02")
    is Err(@aiger.BinaryOrderViolation(_, 6, 6, _)),
  )
  // Binary order violation: delta0 > lhs (underflow rhs0 < 0)
  assert_true(
    @aiger.parse_binary(b"aig 3 2 0 1 1\n6\n\x07\x00")
    is Err(@aiger.BinaryOrderViolation(_, 6, -1, _)),
  )
  // Binary order violation: delta1 > rhs0 (underflow rhs1 < 0)
  assert_true(
    @aiger.parse_binary(b"aig 3 2 0 1 1\n6\n\x02\x05")
    is Err(@aiger.BinaryOrderViolation(_, 6, 4, -1)),
  )
}

///|
test "reject malformed symbols, duplicate symbols, trailing spaces, and invalid UTF-8" {
  // Unknown symbol kind 'z0'
  assert_true(
    @aiger.parse_ascii("aag 1 1 0 0 0\n2\nz0 foo\n")
    is Err(@aiger.InvalidSymbol(3, _)),
  )
  // Out-of-range symbol index i1 when I=1
  assert_true(
    @aiger.parse_ascii("aag 1 1 0 0 0\n2\ni1 foo\n")
    is Err(@aiger.InvalidSymbol(_, _)),
  )
  // Duplicate symbol i0
  assert_true(
    @aiger.parse_ascii("aag 1 1 0 0 0\n2\ni0 a\ni0 b\n")
    is Err(@aiger.InvalidSymbol(_, _)),
  )
  // Trailing space on header line
  assert_true(
    @aiger.parse_ascii("aag 1 1 0 0 0 \n2\n") is Err(@aiger.InvalidSyntax(1, _)),
  )
  // Extra token on input line
  assert_true(
    @aiger.parse_ascii("aag 1 1 0 0 0\n2 99\n")
    is Err(@aiger.InvalidSyntax(2, _)),
  )
  // Invalid UTF-8 byte 0xFF in symbol table of ASCII file
  let bad_utf8 = b"aag 1 1 0 0 0\n2\ni0 \xFF\n"
  assert_true(
    @aiger.parse_ascii_bytes(bad_utf8) is Err(@aiger.InvalidUtf8(_, _)),
  )
  // Invalid UTF-8 byte in comment section of binary file
  let bad_bin_utf8 = b"aig 1 1 0 0 0\nc\n\xC0\xAF\n"
  assert_true(
    @aiger.parse_binary(bad_bin_utf8) is Err(@aiger.InvalidUtf8(_, _)),
  )
}

///|
test "reject invalid miter/BMC/simulation arguments fail-closed" {
  let ha = @aiger.make_half_adder()
  let fa = @aiger.make_full_adder()
  // Mismatched input counts for miter (2 vs 3)
  assert_true(@aiger.build_miter(ha, fa) is Err(@aiger.DimensionMismatch(_)))
  // Sequential circuit rejected by combinational miter & truth_table
  let fsm = @aiger.make_traffic_light_fsm()
  assert_true(@aiger.build_miter(fsm, fsm) is Err(@aiger.DimensionMismatch(_)))
  assert_true(@aiger.truth_table(fsm) is Err(@aiger.DimensionMismatch(_)))
  // BMC requires steps >= 1 and B >= 1
  assert_true(@aiger.unroll_bmc(fsm, 0) is Err(@aiger.InvalidArgument(_)))
  assert_true(@aiger.unroll_bmc(ha, 3) is Err(@aiger.InvalidArgument(_)))
  // Sequential sim rejects wrong initial bit for fixed ResetOne latch
  assert_true(
    @aiger.simulate_seq(fsm, [false, false, false], [[false, false, false]])
    is Err(@aiger.InvalidArgument(_)),
  )
}

///|
test "reject malformed UTF-16 streams (odd length, unpaired high/low surrogates) fail-closed" {
  // Odd byte count after UTF-16 LE BOM
  let odd_le = b"\xFF\xFE\x61\x00\x61"
  assert_true(@aiger.parse_ascii_bytes(odd_le) is Err(@aiger.InvalidUtf8(_, _)))
  assert_true(@aiger.parse_aiger(odd_le) is Err(@aiger.InvalidUtf8(_, _)))
  // Unpaired high surrogate 0xD800 in UTF-16 LE
  let lone_hi = b"\xFF\xFE\x00\xD8\x61\x00"
  assert_true(
    @aiger.parse_ascii_bytes(lone_hi) is Err(@aiger.InvalidUtf8(_, _)),
  )
  // Unpaired low surrogate 0xDC00 in UTF-16 BE
  let lone_lo = b"\xFE\xFF\xDC\x00"
  assert_true(
    @aiger.parse_ascii_bytes(lone_lo) is Err(@aiger.InvalidUtf8(_, _)),
  )
}

///|
test "HWMCC witness replay validates property tags, resolves x on fixed resets, and prevents false positives" {
  let cnt = @aiger.make_mod_counter_safety(3, 5).unwrap()
  // Malformed property tag rejected fail-closed
  assert_true(
    @aiger.parse_aiger_witness("1\ngarbage\n000\n1\n.\n")
    is Err(@aiger.InvalidSyntax(2, _)),
  )
  // Out-of-range property index b1 when B == 1 rejected fail-closed
  assert_true(
    @aiger.replay_witness(cnt, "1\nb1\n000\n1\n.\n")
    is Err(@aiger.InvalidArgument(_)),
  )
  // Two-bad-state circuit where only b0 fires; witness claiming b1 MUST NOT be marked valid!
  let b = @aiger.AigBuilder::new()
  let x = b.add_input(name="x")
  let _ = b.add_bad(x, name="b0_fires")
  let _ = b.add_bad(@aiger.LIT_FALSE, name="b1_never")
  let two_bad = b.build().unwrap()
  let wrong_claim = @aiger.replay_witness(two_bad, "1\nb1\n\n1\n.\n").unwrap()
  assert_true(!wrong_claim.valid_witness)
  let right_claim = @aiger.replay_witness(two_bad, "1\nb0\n\n1\n.\n").unwrap()
  assert_true(right_claim.valid_witness)

  // Normative FMV aigsim 'x' don't-care resolution on ResetOne latch!
  let fsm = @aiger.make_traffic_light_fsm()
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
  // 'xxx' resolves latch 0 (ResetOne) -> 1, latch 1 (ResetZero) -> 0, latch 2 (ResetUndef) -> 0
  let x_replay = @aiger.replay_witness(
    unconstrained, "1\nb0\nxxx\n001\n000\n.\n",
  ).unwrap()
  assert_true(x_replay.valid_witness)
  assert_eq(x_replay.first_bad_cycle, Some(1))
  // Explicit contradiction ('0' on ResetOne latch 0) STILL rejected fail-closed!
  assert_true(
    @aiger.replay_witness(unconstrained, "1\nb0\n000\n001\n000\n.\n")
    is Err(@aiger.InvalidArgument(_)),
  )
}
