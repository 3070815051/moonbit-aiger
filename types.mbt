///|
/// Constant FALSE literal (`0`, variable `0` with positive polarity).
pub const LIT_FALSE : Int32 = 0

///|
/// Constant TRUE literal (`1`, variable `0` with negative polarity).
pub const LIT_TRUE : Int32 = 1

///|
/// Maximum supported AIGER variable index (`2^29 - 1`), ensuring `2 * maxvar + 2`
/// never overflows signed 32-bit `Int`.
pub const AIGER_MAX_VAR : Int32 = 536870911

///|
/// AIGER serialization format (`Ascii` = `.aag`, `Binary` = `.aig`).
#derive(Debug, Eq, ToJson)
pub(all) enum AigerFormat {
  Ascii
  Binary
}

///|
/// AIGER 1.9 latch initial reset semantics.
#derive(Debug, Eq, ToJson)
pub(all) enum LatchReset {
  /// Latch resets to constant FALSE (`0`, AIGER 1.0 default).
  ResetZero
  /// Latch resets to constant TRUE (`1`, AIGER 1.9).
  ResetOne
  /// Latch starts uninitialized / nondeterministic (`reset == lhs`, AIGER 1.9).
  ResetUndef
}

///|
/// Sequential state-holding latch definition.
#derive(Debug, Eq, ToJson)
pub(all) struct AigLatch {
  lhs : Int32
  next : Int32
  reset : LatchReset
}

///|
/// Two-input combinational AND gate definition (`lhs = rhs0 & rhs1`).
#derive(Debug, Eq, ToJson)
pub(all) struct AigAnd {
  lhs : Int32
  rhs0 : Int32
  rhs1 : Int32
}

///|
/// AIGER 1.0 & 1.9 symbol table section prefix (`i`, `l`, `o`, `b`, `c`, `j`, `f`).
#derive(Debug, Eq, ToJson)
pub(all) enum SymbolKind {
  SymInput
  SymLatch
  SymOutput
  SymBad
  SymConstraint
  SymJustice
  SymFairness
}

///|
/// Single entry in the AIGER symbol table (`<kind><index> <name>`).
#derive(Debug, Eq, ToJson)
pub(all) struct AigSymbol {
  kind : SymbolKind
  index : Int32
  name : String
}

///|
/// Normative AIGER 1.0 & 1.9 header counts (`M I L O A [B [C [J [F]]]]`).
#derive(Debug, Eq, ToJson)
pub(all) struct AigHeader {
  maxvar : Int32
  num_inputs : Int32
  num_latches : Int32
  num_outputs : Int32
  num_ands : Int32
  num_bad : Int32
  num_constraints : Int32
  num_justice : Int32
  num_fairness : Int32
}

///|
/// Complete in-memory representation of an AIGER 1.0 / 1.9 And-Inverter Graph.
#derive(Debug, Eq, ToJson)
pub(all) struct Aig {
  maxvar : Int32
  inputs : Array[Int32]
  latches : Array[AigLatch]
  outputs : Array[Int32]
  bad : Array[Int32]
  constraints : Array[Int32]
  justice : Array[Array[Int32]]
  fairness : Array[Int32]
  ands : Array[AigAnd]
  symbols : Array[AigSymbol]
  comments : Array[String]
}

///|
/// Structural and cryptographic inspection summary for an AIGER circuit.
#derive(Debug, Eq, ToJson)
pub(all) struct AigStats {
  maxvar : Int32
  num_inputs : Int32
  num_latches : Int32
  num_outputs : Int32
  num_ands : Int32
  num_bad : Int32
  num_constraints : Int32
  num_justice : Int32
  num_fairness : Int32
  num_symbols : Int32
  max_logic_depth : Int32
  is_combinational : Bool
  is_canonical_binary : Bool
  uses_aiger_1_9 : Bool
  sha256_canonical_aig : String
}

///|
/// Structured fail-closed diagnostic errors with 1-based line numbers or byte offsets.
#derive(Debug, Eq, ToJson)
pub(all) enum AigerError {
  /// Invalid header line or counts. Fields: `(line_or_offset, detail)`.
  InvalidHeader(Int32, String)
  /// Syntax error on a 1-based line. Fields: `(line, detail)`.
  InvalidSyntax(Int32, String)
  /// Premature end of input. Fields: `(line_or_offset, detail)`.
  UnexpectedEof(Int32, String)
  /// Malformed UTF-8 byte sequence. Fields: `(byte_offset, detail)`.
  InvalidUtf8(Int32, String)
  /// Literal outside `[0, 2*maxvar + 1]`. Fields: `(line, lit, max_lit)`.
  LiteralOutOfRange(Int32, Int32, Int32)
  /// Invalid LHS literal (odd, zero, or out of `[2, 2*maxvar]`). Fields: `(line, lit, detail)`.
  InvalidLhs(Int32, Int32, String)
  /// Variable index defined more than once across inputs, latches, and AND gates. Fields: `(line, lhs)`.
  DuplicateDefinition(Int32, Int32)
  /// Referenced literal's variable was never defined. Fields: `(line, lit, context)`.
  UndefinedLiteral(Int32, Int32, String)
  /// Latch reset value is not `0`, `1`, or `lhs`. Fields: `(line, lhs, reset)`.
  InvalidLatchReset(Int32, Int32, Int32)
  /// Binary AND gate violated `lhs > rhs0 >= rhs1`. Fields: `(byte_offset, lhs, rhs0, rhs1)`.
  BinaryOrderViolation(Int32, Int32, Int32, Int32)
  /// Combinational cycle detected through AND gate `lhs`.
  CombinationalCycle(Int32)
  /// Malformed or overflowing unsigned LEB128 varint. Fields: `(byte_offset, detail)`.
  InvalidVarint(Int32, String)
  /// Invalid symbol table entry. Fields: `(line, detail)`.
  InvalidSymbol(Int32, String)
  /// Mismatched circuit I/O or vector dimensions.
  DimensionMismatch(String)
  /// Invalid API argument.
  InvalidArgument(String)
  /// Audit verification or witness check failed.
  AuditFailed(String)
}

///|
/// Negate an AIGER literal (`lit ^ 1`).
pub fn lit_not(lit : Int32) -> Int32 {
  lit ^ 1
}

///|
/// Strip the inversion polarity bit from an AIGER literal (`lit & ~1`).
pub fn lit_strip(lit : Int32) -> Int32 {
  lit & -2
}

///|
/// Return the inversion bit of an AIGER literal (`0` positive, `1` negated).
pub fn lit_sign(lit : Int32) -> Int32 {
  lit & 1
}

///|
/// Return `true` iff the literal carries an inversion bubble (`lit & 1 == 1`).
pub fn lit_is_negated(lit : Int32) -> Bool {
  (lit & 1) != 0
}

///|
/// Return the AIGER variable index of a literal (`lit >> 1`).
pub fn lit_var(lit : Int32) -> Int32 {
  lit >> 1
}

///|
/// Convert a non-negative variable index to its positive (even) literal (`v << 1`).
pub fn var_to_lit(v : Int32) -> Int32 {
  v << 1
}

///|
/// Return `true` iff the literal is constant FALSE (`0`) or constant TRUE (`1`).
pub fn lit_is_const(lit : Int32) -> Bool {
  lit == LIT_FALSE || lit == LIT_TRUE
}

///|
/// Return the single-character AIGER symbol prefix for `SymbolKind`.
pub fn SymbolKind::prefix(self : SymbolKind) -> String {
  match self {
    SymInput => "i"
    SymLatch => "l"
    SymOutput => "o"
    SymBad => "b"
    SymConstraint => "c"
    SymJustice => "j"
    SymFairness => "f"
  }
}

///|
/// Extract header counts from an `Aig`.
pub fn Aig::header(self : Aig) -> AigHeader {
  {
    maxvar: self.maxvar,
    num_inputs: self.inputs.length(),
    num_latches: self.latches.length(),
    num_outputs: self.outputs.length(),
    num_ands: self.ands.length(),
    num_bad: self.bad.length(),
    num_constraints: self.constraints.length(),
    num_justice: self.justice.length(),
    num_fairness: self.fairness.length(),
  }
}

///|
/// Return `true` if the circuit has zero latches (`L == 0`).
pub fn Aig::is_combinational(self : Aig) -> Bool {
  self.latches.length() == 0
}

///|
/// Return `true` if the circuit uses any AIGER 1.9 feature (`B/C/J/F` sections or non-zero latch resets).
pub fn Aig::uses_aiger_1_9(self : Aig) -> Bool {
  if self.bad.length() > 0 ||
    self.constraints.length() > 0 ||
    self.justice.length() > 0 ||
    self.fairness.length() > 0 {
    return true
  }
  for latch in self.latches {
    if latch.reset != ResetZero {
      return true
    }
  }
  false
}

///|
/// Look up the optional symbol name for `(kind, index)`.
pub fn Aig::symbol_for(self : Aig, kind : SymbolKind, index : Int32) -> String? {
  for sym in self.symbols {
    if sym.kind == kind && sym.index == index {
      return Some(sym.name)
    }
  }
  None
}

///|
/// Compute the numeric reset literal for a latch (`0`, `1`, or `lhs`).
pub fn AigLatch::reset_lit(self : AigLatch) -> Int32 {
  match self.reset {
    ResetZero => LIT_FALSE
    ResetOne => LIT_TRUE
    ResetUndef => self.lhs
  }
}
