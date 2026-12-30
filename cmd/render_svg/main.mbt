///|
fn main {
  let fsm = @aiger.make_traffic_light_fsm()
  match
    @aiger.render_dag_svg(
      fsm,
      title="MoonBit AIGER 1.9 Traffic-Light Mutual-Exclusion Arbiter",
    ) {
    Ok(svg) => println(svg)
    Err(e) => println(ToJson::to_json(e).stringify())
  }
}
