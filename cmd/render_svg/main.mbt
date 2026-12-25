///|
fn main {
  let fsm = @aiger.make_traffic_light_fsm()
  let svg = @aiger.render_dag_svg(
    fsm,
    title="MoonBit AIGER 1.9 Traffic-Light Mutual-Exclusion Arbiter",
  ).unwrap()
  println(svg)
}
