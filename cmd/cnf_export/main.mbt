///|
fn main {
  let rca = @aiger.make_ripple_carry_adder(4).unwrap()
  let cla = @aiger.make_carry_lookahead_adder(4).unwrap()
  let miter = @aiger.build_miter(rca, cla).unwrap()
  let cnf = @aiger.to_dimacs_cnf(miter, assert_outputs=[0]).unwrap()
  println(@aiger.format_dimacs(cnf))
}
