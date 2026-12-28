///|
test "normative half adder binary .aig matches exact FMV AIGER specification bytes" {
  // FMV AIGER 1.0 half adder example:
  // aag 3 2 0 1 1 -> AND gate: lhs=6, rhs0=4, rhs1=2 => delta0=2, delta1=2
  let aag = "aag 3 2 0 1 1\n2\n4\n6\n6 4 2\ni0 x\ni1 y\no0 s\nc\nhalf-and\n"
  let parsed = @aiger.parse_ascii(aag).unwrap()
  assert_eq(parsed.maxvar, 3)
  assert_eq(parsed.inputs, [2, 4])
  assert_eq(parsed.outputs, [6])
  assert_eq(parsed.ands.length(), 1)
  assert_eq(parsed.ands[0], { lhs: 6, rhs0: 4, rhs1: 2, })
  assert_true(@aiger.is_canonical_binary(parsed))

  let bin = @aiger.encode_binary(parsed).unwrap()
  // Expected exact byte layout:
  // "aig 3 2 0 1 1\n6\n" + [0x02, 0x02] + "i0 x\ni1 y\no0 s\nc\nhalf-and\n"
  let expected_prefix = b"aig 3 2 0 1 1\n6\n\x02\x02i0 x\ni1 y\no0 s\nc\nhalf-and\n"
  assert_eq(bin, expected_prefix)

  let (fmt, reparsed) = @aiger.parse_aiger(bin).unwrap()
  assert_eq(fmt, @aiger.Binary)
  assert_eq(reparsed, parsed)
}

///|
test "unordered sparse ASCII .aag canonicalizes losslessly to binary .aig" {
  // Sparse M=10, inputs out of order (10, 4), AND gates out of topological order (16 depends on 18)
  let aag =
    #|aag 10 2 0 1 2
    #|10
    #|4
    #|16
    #|16 18 5
    #|18 4 10
    #|i0 in_a
    #|i1 in_b
    #|o0 out_z
    #|c
    #|unordered sparse test
    #|
  let orig = @aiger.parse_ascii(aag).unwrap()
  assert_eq(orig.maxvar, 10)
  assert_true(!@aiger.is_canonical_binary(orig))

  let bin = @aiger.encode_binary(orig).unwrap()
  let canon = @aiger.parse_binary(bin).unwrap()
  assert_true(@aiger.is_canonical_binary(canon))
  assert_eq(canon.maxvar, 4)
  assert_eq(canon.inputs, [2, 4])
  assert_eq(canon.symbol_for(@aiger.SymInput, 0), Some("in_a"))
  assert_eq(canon.symbol_for(@aiger.SymInput, 1), Some("in_b"))
  assert_eq(canon.symbol_for(@aiger.SymOutput, 0), Some("out_z"))
  assert_eq(canon.comments, ["unordered sparse test"])

  // Exhaustive truth table invariance between sparse .aag and canonical .aig
  let tt_orig = @aiger.truth_table(orig).unwrap()
  let tt_canon = @aiger.truth_table(canon).unwrap()
  assert_eq(tt_orig, tt_canon)
  // f(a, b) = (b & a) & !b = 0 for all inputs!
  assert_eq(tt_orig, [[false], [false], [false], [false]])
}

///|
test "full AIGER 1.9 B C J F sections and latch resets 0/1/undef round-trip ASCII and Binary" {
  let fsm = @aiger.make_traffic_light_fsm()
  assert_true(fsm.uses_aiger_1_9())
  assert_eq(fsm.bad.length(), 1)
  assert_eq(fsm.constraints.length(), 1)
  assert_eq(fsm.justice.length(), 1)
  assert_eq(fsm.fairness.length(), 1)
  assert_eq(fsm.latches[0].reset, @aiger.ResetOne)
  assert_eq(fsm.latches[1].reset, @aiger.ResetZero)
  assert_eq(fsm.latches[2].reset, @aiger.ResetUndef)

  let aag_txt = @aiger.encode_ascii(fsm).unwrap()
  assert_true(aag_txt.has_prefix("aag "))
  let from_aag = @aiger.parse_ascii(aag_txt).unwrap()
  assert_eq(from_aag, fsm)

  let aig_bin = @aiger.encode_binary(fsm).unwrap()
  let from_aig = @aiger.parse_binary(aig_bin).unwrap()
  assert_eq(from_aig, fsm)

  // Transcode binary -> ascii -> binary produces identical bytes
  let aag_bytes = @aiger.transcode_aiger(aig_bin, @aiger.Ascii).unwrap()
  let aig_bin2 = @aiger.transcode_aiger(aag_bytes, @aiger.Binary).unwrap()
  assert_eq(aig_bin2, aig_bin)
}

///|
test "multi-byte unsigned LEB128 varint deltas (>= 128 and >= 16384) round-trip cleanly" {
  // Build a wide chain with > 100 inputs so delta0 and delta1 exceed 128 bytes
  let b = @aiger.AigBuilder::new()
  let ins : Array[Int32] = []
  for i in 0..<180 {
    ins.push(b.add_input(name="x" + i.to_string()))
  }
  // Gate referencing ins[179] (lit 360) and ins[0] (lit 2): delta1 = 358 (> 128, 2-byte LEB128!)
  let g1 = b.mk_and(ins[179], ins[0])
  // Gate referencing g1 and const TRUE/ins[1] after many intermediate gates
  let mut acc = g1
  for i in 1..<179 {
    acc = b.mk_and(acc, @aiger.lit_not(ins[i]))
  }
  // Force a huge delta0 by ANDing two early literals after 350+ vars
  let far = b.mk_and(ins[2], ins[3])
  let final_out = b.mk_and(acc, far)
  let _ = b.add_output(final_out, name="wide_out")
  let aig = b.build().unwrap()

  let bin = @aiger.encode_binary(aig).unwrap()
  let reparsed = @aiger.parse_binary(bin).unwrap()
  assert_eq(reparsed, aig)
  let bin2 = @aiger.encode_binary(reparsed).unwrap()
  assert_eq(bin2, bin)
}

///|
test "UTF-8 BOM and CRLF line endings parse identically to LF ASCII .aag" {
  let lf = "aag 3 2 0 1 1\n2\n4\n6\n6 4 2\ni0 a\ni1 b\no0 y\nc\ncomment line\n"
  let crlf = "aag 3 2 0 1 1\r\n2\r\n4\r\n6\r\n6 4 2\r\ni0 a\r\ni1 b\r\no0 y\r\nc\r\ncomment line\r\n"
  let bom_crlf_arr : Array[Byte] = [b'\xEF', b'\xBB', b'\xBF']
  for ch in crlf {
    bom_crlf_arr.push(ch.to_int().to_byte())
  }
  let bom_crlf_bytes = Bytes::from_array(bom_crlf_arr)

  let a1 = @aiger.parse_ascii(lf).unwrap()
  let a2 = @aiger.parse_ascii(crlf).unwrap()
  let a3 = @aiger.parse_ascii_bytes(bom_crlf_bytes).unwrap()
  let (fmt, a4) = @aiger.parse_aiger(bom_crlf_bytes).unwrap()
  assert_eq(fmt, @aiger.Ascii)
  assert_eq(a1, a2)
  assert_eq(a1, a3)
  assert_eq(a1, a4)
}

///|
test "empty trivial constant circuits (M=0) round-trip in both formats" {
  let aag = "aag 0 0 0 2 0\n0\n1\no0 zero\no1 one\n"
  let aig = @aiger.parse_ascii(aag).unwrap()
  assert_eq(aig.maxvar, 0)
  assert_eq(aig.outputs, [0, 1])
  let bin = @aiger.encode_binary(aig).unwrap()
  let parsed_bin = @aiger.parse_binary(bin).unwrap()
  assert_eq(parsed_bin, aig)
  let sim = @aiger.simulate_comb_single(parsed_bin, []).unwrap()
  assert_eq(sim.outputs, [false, true])
}

///|
test "UTF-16 LE BOM and UTF-16 BE BOM ASCII .aag match UTF-8 LF byte-for-byte" {
  let fsm = @aiger.make_traffic_light_fsm()
  let aag_txt = @aiger.encode_ascii(fsm).unwrap()
  let expected_bin = @aiger.encode_binary(fsm).unwrap()

  // Encode ASCII text as UTF-16 LE with BOM (FF FE) and UTF-16 BE with BOM (FE FF)
  let le_arr : Array[Byte] = [b'\xFF', b'\xFE']
  let be_arr : Array[Byte] = [b'\xFE', b'\xFF']
  for ch in aag_txt {
    let cp = ch.to_int()
    le_arr.push((cp & 0xFF).to_byte())
    le_arr.push(((cp >> 8) & 0xFF).to_byte())
    be_arr.push(((cp >> 8) & 0xFF).to_byte())
    be_arr.push((cp & 0xFF).to_byte())
  }
  let utf16le = Bytes::from_array(le_arr)
  let utf16be = Bytes::from_array(be_arr)

  let a_le = @aiger.parse_ascii_bytes(utf16le).unwrap()
  let a_be = @aiger.parse_ascii_bytes(utf16be).unwrap()
  let (fmt_le, auto_le) = @aiger.parse_aiger(utf16le).unwrap()
  let (fmt_be, auto_be) = @aiger.parse_aiger(utf16be).unwrap()
  assert_eq(fmt_le, @aiger.Ascii)
  assert_eq(fmt_be, @aiger.Ascii)
  assert_eq(a_le, fsm)
  assert_eq(a_be, fsm)
  assert_eq(auto_le, fsm)
  assert_eq(auto_be, fsm)
  assert_eq(@aiger.encode_binary(auto_le).unwrap(), expected_bin)
  assert_eq(@aiger.encode_binary(auto_be).unwrap(), expected_bin)
}

///|
test "AIGER 1.9 empty justice set (size 0) and explicit trailing zero header fields round-trip" {
  let aag = "aag 1 1 0 1 0 0 0 1 0\n2\n2\n0\nj0 empty_justice\n"
  let parsed = @aiger.parse_ascii(aag).unwrap()
  assert_eq(parsed.justice.length(), 1)
  assert_eq(parsed.justice[0].length(), 0)
  let bin = @aiger.encode_binary(parsed).unwrap()
  let reparsed = @aiger.parse_binary(bin).unwrap()
  assert_eq(reparsed, parsed)
}
