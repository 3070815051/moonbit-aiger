///|
fn run_demo() -> Result[String, @aiger.AigerError] {
  let rca = match @aiger.make_ripple_carry_adder(4) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cla = match @aiger.make_carry_lookahead_adder(4) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let miter = match @aiger.build_miter(rca, cla) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cnf = match @aiger.to_dimacs_cnf(miter, assert_outputs=[0]) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok(@aiger.format_dimacs(cnf))
}

///|
fn main {
  match run_demo() {
    Ok(out) => println(out)
    Err(e) => println(ToJson::to_json(e).stringify())
  }
}
