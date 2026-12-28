///|
/// Structural-hashing And-Inverter Graph builder (`AigBuilder`).
///
/// Automatically performs constant propagation (`0 & x = 0`, `1 & x = x`),
/// idempotence (`x & x = x`), complementarity (`x & !x = 0`), canonical operand
/// ordering (`rhs0 >= rhs1`), and 2-input structural hashing deduplication.
struct AigBuilder {
  mut next_var : Int32
  inputs : Array[Int32]
  latches : Array[AigLatch]
  outputs : Array[Int32]
  bad : Array[Int32]
  constraints : Array[Int32]
  justice : Array[Array[Int32]]
  fairness : Array[Int32]
  ands : Array[AigAnd]
  strash_table : Map[Int64, Int32]
  symbols : Array[AigSymbol]
  comments : Array[String]
}

///|
/// Result of Cone-of-Influence (COI) compaction, including input/latch index remapping.
#derive(Debug, Eq, ToJson)
pub(all) struct CoiResult {
  aig : Aig
  kept_input_indices : Array[Int32]
  kept_latch_indices : Array[Int32]
  removed_inputs : Int32
  removed_latches : Int32
  removed_ands : Int32
}

///|
/// Result of bounded model checking (BMC) unrolling over `steps` timeframes.
#derive(Debug, Eq, ToJson)
pub(all) struct BmcUnroll {
  miter : Aig
  steps : Int32
  undef_latch_indices : Array[Int32]
  inputs_per_step : Int32
  bad_per_step : Int32
}

///|
/// Create an empty `AigBuilder`.
pub fn AigBuilder::new() -> AigBuilder {
  {
    next_var: 1,
    inputs: [],
    latches: [],
    outputs: [],
    bad: [],
    constraints: [],
    justice: [],
    fairness: [],
    ands: [],
    strash_table: Map([]),
    symbols: [],
    comments: [],
  }
}

///|
/// Allocate a fresh primary input and return its positive literal (`even >= 2`).
pub fn AigBuilder::add_input(self : AigBuilder, name~ : String = "") -> Int32 {
  let v = self.next_var
  self.next_var = v + 1
  let lit = v << 1
  let idx = self.inputs.length()
  self.inputs.push(lit)
  if name.length() > 0 {
    self.symbols.push({ kind: SymInput, index: idx, name, })
  }
  lit
}

///|
/// Allocate a latch placeholder with `reset` (default `ResetZero`) and `next = LIT_FALSE`.
/// Returns `(latch_index, present_state_lit)`. Call `set_latch_next` once the next-state
/// cone is constructed.
pub fn AigBuilder::add_latch(
  self : AigBuilder,
  reset~ : LatchReset = ResetZero,
  name~ : String = "",
) -> (Int32, Int32) {
  let v = self.next_var
  self.next_var = v + 1
  let lit = v << 1
  let idx = self.latches.length()
  self.latches.push({ lhs: lit, next: LIT_FALSE, reset, })
  if name.length() > 0 {
    self.symbols.push({ kind: SymLatch, index: idx, name, })
  }
  (idx, lit)
}

///|
/// Connect the next-state literal for previously allocated latch `latch_idx`.
pub fn AigBuilder::set_latch_next(
  self : AigBuilder,
  latch_idx : Int32,
  next_lit : Int32,
) -> Result[Unit, AigerError] {
  if latch_idx < 0 || latch_idx >= self.latches.length() {
    return Err(
      InvalidArgument(
        "latch index " +
        latch_idx.to_string() +
        " out of range 0..<" +
        self.latches.length().to_string(),
      ),
    )
  }
  let cur = self.latches[latch_idx]
  self.latches[latch_idx] = { lhs: cur.lhs, next: next_lit, reset: cur.reset, }
  Ok(())
}

///|
/// Negate a literal (`lit ^ 1`).
pub fn AigBuilder::mk_not(self : AigBuilder, lit : Int32) -> Int32 {
  let _ = self
  lit_not(lit)
}

///|
/// Construct a structurally hashed 2-input AND gate (`a & b`).
pub fn AigBuilder::mk_and(self : AigBuilder, a : Int32, b : Int32) -> Int32 {
  if a == LIT_FALSE || b == LIT_FALSE {
    return LIT_FALSE
  }
  if a == LIT_TRUE {
    return b
  }
  if b == LIT_TRUE {
    return a
  }
  if a == b {
    return a
  }
  if a == lit_not(b) {
    return LIT_FALSE
  }
  let (rhs0, rhs1) = if a >= b { (a, b) } else { (b, a) }
  let key = (rhs0.to_int64() << 32) | (rhs1.to_int64() & 0xFFFF_FFFFL)
  match self.strash_table.get(key) {
    Some(existing) => existing
    None => {
      let v = self.next_var
      self.next_var = v + 1
      let lhs = v << 1
      self.ands.push({ lhs, rhs0, rhs1, })
      self.strash_table[key] = lhs
      lhs
    }
  }
}

///|
/// Construct `a | b` via De Morgan's law `!( !a & !b )`.
pub fn AigBuilder::mk_or(self : AigBuilder, a : Int32, b : Int32) -> Int32 {
  lit_not(self.mk_and(lit_not(a), lit_not(b)))
}

///|
/// Construct `!(a & b)`.
pub fn AigBuilder::mk_nand(self : AigBuilder, a : Int32, b : Int32) -> Int32 {
  lit_not(self.mk_and(a, b))
}

///|
/// Construct `!(a | b) = !a & !b`.
pub fn AigBuilder::mk_nor(self : AigBuilder, a : Int32, b : Int32) -> Int32 {
  self.mk_and(lit_not(a), lit_not(b))
}

///|
/// Construct `a ^ b = (a | b) & !(a & b)`.
pub fn AigBuilder::mk_xor(self : AigBuilder, a : Int32, b : Int32) -> Int32 {
  let n_ab = lit_not(self.mk_and(a, b))
  let n_nanb = lit_not(self.mk_and(lit_not(a), lit_not(b)))
  self.mk_and(n_ab, n_nanb)
}

///|
/// Construct `!(a ^ b)` (logical equivalence / XNOR).
pub fn AigBuilder::mk_xnor(self : AigBuilder, a : Int32, b : Int32) -> Int32 {
  lit_not(self.mk_xor(a, b))
}

///|
/// Construct 2:1 multiplexer `if cond then then_lit else else_lit`.
pub fn AigBuilder::mk_ite(
  self : AigBuilder,
  cond : Int32,
  then_lit : Int32,
  else_lit : Int32,
) -> Int32 {
  let t = self.mk_and(cond, then_lit)
  let e = self.mk_and(lit_not(cond), else_lit)
  self.mk_or(t, e)
}

///|
/// Construct logical implication `a -> b = !a | b`.
pub fn AigBuilder::mk_implies(self : AigBuilder, a : Int32, b : Int32) -> Int32 {
  self.mk_or(lit_not(a), b)
}

///|
/// Construct a balanced tree conjunction over `lits` (returns `LIT_TRUE` for empty array).
pub fn AigBuilder::mk_and_many(self : AigBuilder, lits : Array[Int32]) -> Int32 {
  if lits.length() == 0 {
    return LIT_TRUE
  }
  let mut cur : Array[Int32] = []
  for lit in lits {
    cur.push(lit)
  }
  while cur.length() > 1 {
    let next : Array[Int32] = []
    let mut i = 0
    while i < cur.length() {
      if i + 1 < cur.length() {
        next.push(self.mk_and(cur[i], cur[i + 1]))
      } else {
        next.push(cur[i])
      }
      i = i + 2
    }
    cur = next
  }
  cur[0]
}

///|
/// Construct a balanced tree disjunction over `lits` (returns `LIT_FALSE` for empty array).
pub fn AigBuilder::mk_or_many(self : AigBuilder, lits : Array[Int32]) -> Int32 {
  if lits.length() == 0 {
    return LIT_FALSE
  }
  let mut cur : Array[Int32] = []
  for lit in lits {
    cur.push(lit)
  }
  while cur.length() > 1 {
    let next : Array[Int32] = []
    let mut i = 0
    while i < cur.length() {
      if i + 1 < cur.length() {
        next.push(self.mk_or(cur[i], cur[i + 1]))
      } else {
        next.push(cur[i])
      }
      i = i + 2
    }
    cur = next
  }
  cur[0]
}

///|
/// Register a primary output literal with optional symbol name.
pub fn AigBuilder::add_output(
  self : AigBuilder,
  lit : Int32,
  name~ : String = "",
) -> Int32 {
  let idx = self.outputs.length()
  self.outputs.push(lit)
  if name.length() > 0 {
    self.symbols.push({ kind: SymOutput, index: idx, name, })
  }
  idx
}

///|
/// Register an AIGER 1.9 bad-state safety property literal.
pub fn AigBuilder::add_bad(
  self : AigBuilder,
  lit : Int32,
  name~ : String = "",
) -> Int32 {
  let idx = self.bad.length()
  self.bad.push(lit)
  if name.length() > 0 {
    self.symbols.push({ kind: SymBad, index: idx, name, })
  }
  idx
}

///|
/// Register an AIGER 1.9 invariant constraint literal.
pub fn AigBuilder::add_constraint(
  self : AigBuilder,
  lit : Int32,
  name~ : String = "",
) -> Int32 {
  let idx = self.constraints.length()
  self.constraints.push(lit)
  if name.length() > 0 {
    self.symbols.push({ kind: SymConstraint, index: idx, name, })
  }
  idx
}

///|
/// Register an AIGER 1.9 justice (liveness) property consisting of a set of literals.
pub fn AigBuilder::add_justice(
  self : AigBuilder,
  lits : Array[Int32],
  name~ : String = "",
) -> Int32 {
  let idx = self.justice.length()
  let copy : Array[Int32] = []
  for lit in lits {
    copy.push(lit)
  }
  self.justice.push(copy)
  if name.length() > 0 {
    self.symbols.push({ kind: SymJustice, index: idx, name, })
  }
  idx
}

///|
/// Register an AIGER 1.9 fairness constraint literal.
pub fn AigBuilder::add_fairness(
  self : AigBuilder,
  lit : Int32,
  name~ : String = "",
) -> Int32 {
  let idx = self.fairness.length()
  self.fairness.push(lit)
  if name.length() > 0 {
    self.symbols.push({ kind: SymFairness, index: idx, name, })
  }
  idx
}

///|
/// Append a comment line to the AIGER comment section.
pub fn AigBuilder::add_comment(self : AigBuilder, line : String) -> Unit {
  self.comments.push(line)
}

///|
/// Finalize the builder into a validated, canonical binary-ready `Aig`,
/// sweeping any unreachable dead AND gates while preserving all declared inputs,
/// latches, outputs, properties, symbols, and comments.
pub fn AigBuilder::build(self : AigBuilder) -> Result[Aig, AigerError] {
  let maxvar = self.next_var - 1
  let and_idx_by_var : FixedArray[Int32] = FixedArray::make(maxvar + 1, -1)
  for i in 0..<self.ands.length() {
    and_idx_by_var[self.ands[i].lhs >> 1] = i
  }
  // Sweep dead AND gates not reachable from any latch next, output, bad, constraint, justice, or fairness
  let live_and : FixedArray[Bool] = FixedArray::make(self.ands.length(), false)
  let worklist : Array[Int32] = []

  fn mark_lit(lit : Int32) -> Unit {
    let v = lit >> 1
    if v > 0 && v <= maxvar {
      let idx = and_idx_by_var[v]
      if idx >= 0 && !live_and[idx] {
        live_and[idx] = true
        worklist.push(idx)
      }
    }
  }

  for latch in self.latches {
    mark_lit(latch.next)
  }
  for lit in self.outputs {
    mark_lit(lit)
  }
  for lit in self.bad {
    mark_lit(lit)
  }
  for lit in self.constraints {
    mark_lit(lit)
  }
  for prop in self.justice {
    for lit in prop {
      mark_lit(lit)
    }
  }
  for lit in self.fairness {
    mark_lit(lit)
  }
  while worklist.pop() is Some(idx) {
    let g = self.ands[idx]
    mark_lit(g.rhs0)
    mark_lit(g.rhs1)
  }

  let kept_ands : Array[AigAnd] = []
  for i in 0..<self.ands.length() {
    if live_and[i] {
      kept_ands.push(self.ands[i])
    }
  }

  let raw : Aig = {
    maxvar,
    inputs: self.inputs,
    latches: self.latches,
    outputs: self.outputs,
    bad: self.bad,
    constraints: self.constraints,
    justice: self.justice,
    fairness: self.fairness,
    ands: kept_ands,
    symbols: self.symbols,
    comments: self.comments,
  }
  canonicalize(raw)
}

///|
/// Rebuild an `Aig` with full structural hashing (strashing), constant propagation,
/// idempotence/complementarity simplification, and dead-AND-gate elimination while
/// preserving all inputs, latches, outputs, properties, symbols, and comments.
pub fn strash(aig : Aig) -> Result[Aig, AigerError] {
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let b = AigBuilder::new()
  let sym_map = build_symbol_map(canon)
  let lit_map : FixedArray[Int32] = FixedArray::make(
    canon.maxvar + 1,
    LIT_FALSE,
  )

  for i in 0..<canon.inputs.length() {
    let name = match lookup_symbol(sym_map, SymInput, i) {
      Some(s) => s
      None => ""
    }
    let new_lit = b.add_input(name~)
    lit_map[canon.inputs[i] >> 1] = new_lit
  }
  for i in 0..<canon.latches.length() {
    let latch = canon.latches[i]
    let name = match lookup_symbol(sym_map, SymLatch, i) {
      Some(s) => s
      None => ""
    }
    let (_, new_lit) = b.add_latch(reset=latch.reset, name~)
    lit_map[latch.lhs >> 1] = new_lit
  }

  fn map_lit(lit : Int32) -> Int32 {
    let base = lit_map[lit >> 1]
    if (lit & 1) != 0 {
      lit_not(base)
    } else {
      base
    }
  }

  for gate in canon.ands {
    let r0 = map_lit(gate.rhs0)
    let r1 = map_lit(gate.rhs1)
    lit_map[gate.lhs >> 1] = b.mk_and(r0, r1)
  }

  for i in 0..<canon.latches.length() {
    match b.set_latch_next(i, map_lit(canon.latches[i].next)) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  for i in 0..<canon.outputs.length() {
    let name = match lookup_symbol(sym_map, SymOutput, i) {
      Some(s) => s
      None => ""
    }
    let _ = b.add_output(map_lit(canon.outputs[i]), name~)
  }
  for i in 0..<canon.bad.length() {
    let name = match lookup_symbol(sym_map, SymBad, i) {
      Some(s) => s
      None => ""
    }
    let _ = b.add_bad(map_lit(canon.bad[i]), name~)
  }
  for i in 0..<canon.constraints.length() {
    let name = match lookup_symbol(sym_map, SymConstraint, i) {
      Some(s) => s
      None => ""
    }
    let _ = b.add_constraint(map_lit(canon.constraints[i]), name~)
  }
  for i in 0..<canon.justice.length() {
    let name = match lookup_symbol(sym_map, SymJustice, i) {
      Some(s) => s
      None => ""
    }
    let mapped : Array[Int32] = []
    for lit in canon.justice[i] {
      mapped.push(map_lit(lit))
    }
    let _ = b.add_justice(mapped, name~)
  }
  for i in 0..<canon.fairness.length() {
    let name = match lookup_symbol(sym_map, SymFairness, i) {
      Some(s) => s
      None => ""
    }
    let _ = b.add_fairness(map_lit(canon.fairness[i]), name~)
  }
  for line in canon.comments {
    b.add_comment(line)
  }
  b.build()
}

///|
/// Perform Cone-of-Influence (COI) reachability compaction backward from all active
/// root cones (outputs when `include_outputs` is true, plus all `bad`, `constraints`,
/// `justice`, and `fairness` literals), removing unreachable inputs, latches, and AND gates
/// while remapping symbols and preserving exact functional semantics.
pub fn prune_coi(
  aig : Aig,
  include_outputs~ : Bool = true,
) -> Result[CoiResult, AigerError] {
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let ni = canon.inputs.length()
  let nl = canon.latches.length()
  let na = canon.ands.length()
  let nvars = canon.maxvar + 1

  let reachable_var : FixedArray[Bool] = FixedArray::make(nvars, false)
  let worklist : Array[Int32] = []

  fn visit_lit(lit : Int32) -> Unit {
    let v = lit >> 1
    if v > 0 && v < nvars && !reachable_var[v] {
      reachable_var[v] = true
      worklist.push(v)
    }
  }

  if include_outputs {
    for lit in canon.outputs {
      visit_lit(lit)
    }
  }
  for lit in canon.bad {
    visit_lit(lit)
  }
  for lit in canon.constraints {
    visit_lit(lit)
  }
  for prop in canon.justice {
    for lit in prop {
      visit_lit(lit)
    }
  }
  for lit in canon.fairness {
    visit_lit(lit)
  }

  while worklist.pop() is Some(v) {
    if v > ni && v <= ni + nl {
      let l_idx = v - ni - 1
      visit_lit(canon.latches[l_idx].next)
    } else if v > ni + nl {
      let a_idx = v - ni - nl - 1
      let g = canon.ands[a_idx]
      visit_lit(g.rhs0)
      visit_lit(g.rhs1)
    }
  }

  let kept_input_indices : Array[Int32] = []
  let kept_latch_indices : Array[Int32] = []
  let var_map : FixedArray[Int32] = FixedArray::make(nvars, 0)
  let mut next_v = 1

  let sym_map = build_symbol_map(canon)
  let new_inputs : Array[Int32] = []
  let new_symbols : Array[AigSymbol] = []
  for i in 0..<ni {
    let old_v = i + 1
    if reachable_var[old_v] {
      let new_idx = kept_input_indices.length()
      kept_input_indices.push(i)
      var_map[old_v] = next_v
      new_inputs.push(next_v << 1)
      next_v = next_v + 1
      match lookup_symbol(sym_map, SymInput, i) {
        Some(name) =>
          new_symbols.push({ kind: SymInput, index: new_idx, name, })
        None => ()
      }
    }
  }

  let new_latch_old_indices : Array[Int32] = []
  for i in 0..<nl {
    let old_v = ni + i + 1
    if reachable_var[old_v] {
      let new_idx = kept_latch_indices.length()
      kept_latch_indices.push(i)
      new_latch_old_indices.push(i)
      var_map[old_v] = next_v
      next_v = next_v + 1
      match lookup_symbol(sym_map, SymLatch, i) {
        Some(name) =>
          new_symbols.push({ kind: SymLatch, index: new_idx, name, })
        None => ()
      }
    }
  }

  let kept_and_indices : Array[Int32] = []
  for i in 0..<na {
    let old_v = ni + nl + i + 1
    if reachable_var[old_v] {
      kept_and_indices.push(i)
      var_map[old_v] = next_v
      next_v = next_v + 1
    }
  }

  fn remap(lit : Int32) -> Int32 {
    (var_map[lit >> 1] << 1) | (lit & 1)
  }

  let new_latches : Array[AigLatch] = []
  for k in 0..<new_latch_old_indices.length() {
    let old = canon.latches[new_latch_old_indices[k]]
    let new_lhs = (kept_input_indices.length() + k + 1) << 1
    new_latches.push({ lhs: new_lhs, next: remap(old.next), reset: old.reset, })
  }

  let new_ands : Array[AigAnd] = []
  for k in 0..<kept_and_indices.length() {
    let old = canon.ands[kept_and_indices[k]]
    let new_lhs = (
        kept_input_indices.length() + kept_latch_indices.length() + k + 1
      ) <<
      1
    let r0 = remap(old.rhs0)
    let r1 = remap(old.rhs1)
    let (rhs0, rhs1) = if r0 >= r1 { (r0, r1) } else { (r1, r0) }
    new_ands.push({ lhs: new_lhs, rhs0, rhs1, })
  }

  let new_outputs : Array[Int32] = []
  if include_outputs {
    for i in 0..<canon.outputs.length() {
      new_outputs.push(remap(canon.outputs[i]))
      match lookup_symbol(sym_map, SymOutput, i) {
        Some(name) => new_symbols.push({ kind: SymOutput, index: i, name, })
        None => ()
      }
    }
  }
  let new_bad : Array[Int32] = []
  for i in 0..<canon.bad.length() {
    new_bad.push(remap(canon.bad[i]))
    match lookup_symbol(sym_map, SymBad, i) {
      Some(name) => new_symbols.push({ kind: SymBad, index: i, name, })
      None => ()
    }
  }
  let new_constraints : Array[Int32] = []
  for i in 0..<canon.constraints.length() {
    new_constraints.push(remap(canon.constraints[i]))
    match lookup_symbol(sym_map, SymConstraint, i) {
      Some(name) => new_symbols.push({ kind: SymConstraint, index: i, name, })
      None => ()
    }
  }
  let new_justice : Array[Array[Int32]] = []
  for i in 0..<canon.justice.length() {
    let mapped : Array[Int32] = []
    for lit in canon.justice[i] {
      mapped.push(remap(lit))
    }
    new_justice.push(mapped)
    match lookup_symbol(sym_map, SymJustice, i) {
      Some(name) => new_symbols.push({ kind: SymJustice, index: i, name, })
      None => ()
    }
  }
  let new_fairness : Array[Int32] = []
  for i in 0..<canon.fairness.length() {
    new_fairness.push(remap(canon.fairness[i]))
    match lookup_symbol(sym_map, SymFairness, i) {
      Some(name) => new_symbols.push({ kind: SymFairness, index: i, name, })
      None => ()
    }
  }

  let new_comments : Array[String] = []
  for line in canon.comments {
    new_comments.push(line)
  }

  let pruned : Aig = {
    maxvar: next_v - 1,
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
  }
  match validate_aig(pruned) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok({
    aig: pruned,
    kept_input_indices,
    kept_latch_indices,
    removed_inputs: ni - kept_input_indices.length(),
    removed_latches: nl - kept_latch_indices.length(),
    removed_ands: na - kept_and_indices.length(),
  })
}

///|
/// Build a combinational equivalence miter `OR_i (a.out[i] XOR b.out[i])` for two
/// combinational circuits with identical input and output counts.
/// Output `0` is constant FALSE (`0`) iff `a` and `b` are proven equivalent by strashing;
/// otherwise output `0` is satisfiable iff there exists an input distinguishing `a` and `b`.
pub fn build_miter(a : Aig, b : Aig) -> Result[Aig, AigerError] {
  let ca = match canonicalize(a) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let cb = match canonicalize(b) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  if !ca.is_combinational() || !cb.is_combinational() {
    return Err(
      DimensionMismatch(
        "combinational miter requires zero latches on both circuits (found L_a=" +
        ca.latches.length().to_string() +
        ", L_b=" +
        cb.latches.length().to_string() +
        ")",
      ),
    )
  }
  if ca.inputs.length() != cb.inputs.length() {
    return Err(
      DimensionMismatch(
        "input count mismatch: circuit A has " +
        ca.inputs.length().to_string() +
        " inputs, circuit B has " +
        cb.inputs.length().to_string(),
      ),
    )
  }
  if ca.outputs.length() != cb.outputs.length() {
    return Err(
      DimensionMismatch(
        "output count mismatch: circuit A has " +
        ca.outputs.length().to_string() +
        " outputs, circuit B has " +
        cb.outputs.length().to_string(),
      ),
    )
  }

  let builder = AigBuilder::new()
  let sym_a = build_symbol_map(ca)
  let sym_b = build_symbol_map(cb)
  let map_a : FixedArray[Int32] = FixedArray::make(ca.maxvar + 1, LIT_FALSE)
  let map_b : FixedArray[Int32] = FixedArray::make(cb.maxvar + 1, LIT_FALSE)
  for i in 0..<ca.inputs.length() {
    let name = match lookup_symbol(sym_a, SymInput, i) {
      Some(s) => s
      None =>
        match lookup_symbol(sym_b, SymInput, i) {
          Some(s) => s
          None => "in_" + i.to_string()
        }
    }
    let lit = builder.add_input(name~)
    map_a[ca.inputs[i] >> 1] = lit
    map_b[cb.inputs[i] >> 1] = lit
  }

  fn eval_a(lit : Int32) -> Int32 {
    let base = map_a[lit >> 1]
    if (lit & 1) != 0 {
      lit_not(base)
    } else {
      base
    }
  }

  fn eval_b(lit : Int32) -> Int32 {
    let base = map_b[lit >> 1]
    if (lit & 1) != 0 {
      lit_not(base)
    } else {
      base
    }
  }

  for g in ca.ands {
    map_a[g.lhs >> 1] = builder.mk_and(eval_a(g.rhs0), eval_a(g.rhs1))
  }
  for g in cb.ands {
    map_b[g.lhs >> 1] = builder.mk_and(eval_b(g.rhs0), eval_b(g.rhs1))
  }

  let diffs : Array[Int32] = []
  for i in 0..<ca.outputs.length() {
    diffs.push(builder.mk_xor(eval_a(ca.outputs[i]), eval_b(cb.outputs[i])))
  }
  let miter_out = builder.mk_or_many(diffs)
  let _ = builder.add_output(miter_out, name="miter_diff")
  builder.add_comment(
    "Combinational equivalence miter generated by 3070815051/aiger",
  )
  builder.build()
}

///|
/// Unroll a sequential AIGER circuit for `steps >= 1` timeframes for Bounded Model Checking (BMC).
///
/// Respects all AIGER 1.9 latch resets (`ResetZero`, `ResetOne`, and `ResetUndef` promoted to
/// initial-state primary inputs) and cumulative invariant `constraints`. Emits one combinational
/// output per `(step, bad_idx)` representing `bad[bad_idx](t) & AND_{s=0..t} constraints(s)`.
pub fn unroll_bmc(aig : Aig, steps : Int32) -> Result[BmcUnroll, AigerError] {
  if steps < 1 {
    return Err(
      InvalidArgument("BMC steps must be >= 1, got " + steps.to_string()),
    )
  }
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  if canon.bad.length() == 0 {
    return Err(
      InvalidArgument(
        "BMC unrolling requires at least one AIGER 1.9 bad state property (B >= 1)",
      ),
    )
  }
  let ni = canon.inputs.length()
  let nl = canon.latches.length()
  let nb = canon.bad.length()
  let builder = AigBuilder::new()

  let cur_latch : FixedArray[Int32] = FixedArray::make(nl, LIT_FALSE)
  let undef_latch_indices : Array[Int32] = []
  for l in 0..<nl {
    match canon.latches[l].reset {
      ResetZero => cur_latch[l] = LIT_FALSE
      ResetOne => cur_latch[l] = LIT_TRUE
      ResetUndef => {
        cur_latch[l] = builder.add_input(name="init_l" + l.to_string())
        undef_latch_indices.push(l)
      }
    }
  }

  let frame_map : FixedArray[Int32] = FixedArray::make(
    canon.maxvar + 1,
    LIT_FALSE,
  )
  let mut cum_constraint = LIT_TRUE

  fn eval_frame(lit : Int32) -> Int32 {
    let base = frame_map[lit >> 1]
    if (lit & 1) != 0 {
      lit_not(base)
    } else {
      base
    }
  }

  for t in 0..<steps {
    frame_map[0] = LIT_FALSE
    for i in 0..<ni {
      let in_lit = builder.add_input(
        name="t" + t.to_string() + "_i" + i.to_string(),
      )
      frame_map[i + 1] = in_lit
    }
    for l in 0..<nl {
      frame_map[ni + l + 1] = cur_latch[l]
    }
    for g in canon.ands {
      frame_map[g.lhs >> 1] = builder.mk_and(
        eval_frame(g.rhs0),
        eval_frame(g.rhs1),
      )
    }
    for c_lit in canon.constraints {
      cum_constraint = builder.mk_and(cum_constraint, eval_frame(c_lit))
    }
    for b_idx in 0..<nb {
      let bad_cond = builder.mk_and(
        eval_frame(canon.bad[b_idx]),
        cum_constraint,
      )
      let _ = builder.add_output(
        bad_cond,
        name="bad_t" + t.to_string() + "_b" + b_idx.to_string(),
      )
    }
    let next_latch : FixedArray[Int32] = FixedArray::make(nl, LIT_FALSE)
    for l in 0..<nl {
      next_latch[l] = eval_frame(canon.latches[l].next)
    }
    for l in 0..<nl {
      cur_latch[l] = next_latch[l]
    }
  }

  builder.add_comment(
    "BMC unrolling (k=" + steps.to_string() + ") generated by 3070815051/aiger",
  )
  let miter = match builder.build() {
    Ok(m) => m
    Err(e) => return Err(e)
  }
  Ok({
    miter,
    steps,
    undef_latch_indices,
    inputs_per_step: ni,
    bad_per_step: nb,
  })
}
