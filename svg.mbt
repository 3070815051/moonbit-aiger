///|
fn escape_xml(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    match ch {
      '&' => sb.write_string("&amp;")
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '"' => sb.write_string("&quot;")
      '\'' => sb.write_string("&#39;")
      _ => sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn reset_badge(r : LatchReset) -> String {
  match r {
    ResetZero => "0"
    ResetOne => "1"
    ResetUndef => "?"
  }
}

///|
/// Render a layered pure-MoonBit SVG circuit DAG diagram of an AIGER circuit.
///
/// Displays:
/// - Primary Inputs (blue pills) and Latches (amber flip-flop boxes with reset badge `0`/`1`/`?`)
/// - Topologically layered AND gates (teal nodes with `&`)
/// - Primary Outputs (green flags), AIGER 1.9 Bad states (red alerts), and Constraints (purple badges)
/// - Cubic Bezier interconnections with standard hardware inversion bubbles on negated edges (`lit & 1 == 1`)
pub fn render_dag_svg(
  aig : Aig,
  title~ : String = "MoonBit AIGER Circuit DAG",
  max_nodes~ : Int32 = 96,
) -> Result[String, AigerError] {
  if max_nodes < 8 {
    return Err(
      InvalidArgument("max_nodes must be >= 8, got " + max_nodes.to_string()),
    )
  }
  let canon = match canonicalize(aig) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let stats = match compute_stats(canon) {
    Ok(s) => s
    Err(e) => return Err(e)
  }

  let ni = canon.inputs.length()
  let nl = canon.latches.length()
  let na = canon.ands.length()
  let max_ands_drawn = if na > max_nodes { max_nodes } else { na }
  let truncated = na > max_ands_drawn

  // Compute topological level for every variable (0 for const/PI/Latch, 1..D for AND gates)
  let level : FixedArray[Int32] = FixedArray::make(canon.maxvar + 1, 0)
  let mut max_lvl = 0
  for i in 0..<max_ands_drawn {
    let g = canon.ands[i]
    let l0 = level[g.rhs0 >> 1]
    let l1 = level[g.rhs1 >> 1]
    let lv = (if l0 >= l1 { l0 } else { l1 }) + 1
    level[g.lhs >> 1] = lv
    if lv > max_lvl {
      max_lvl = lv
    }
  }

  // Group drawn variables into layers: 0 .. max_lvl, plus sink column max_lvl + 1
  let sink_col = max_lvl + 1
  let num_cols = sink_col + 1
  let col_nodes : Array[Array[Int32]] = Array::makei(num_cols, fn(_) { [] })
  // Constant node var 0 if referenced
  col_nodes[0].push(0)
  for i in 0..<ni {
    col_nodes[0].push(i + 1)
  }
  for l in 0..<nl {
    col_nodes[0].push(ni + l + 1)
  }
  for a in 0..<max_ands_drawn {
    let v = ni + nl + a + 1
    col_nodes[level[v]].push(v)
  }

  // Sink items: outputs, bads, constraints, justice, fairness, latch next-state feedback targets
  // Encode sink kind: 0 = output, 1 = bad, 2 = constraint, 3 = latch_next, 4 = justice, 5 = fairness
  let sym_map = build_symbol_map(canon)
  let sink_kind : Array[Int32] = []
  let sink_idx : Array[Int32] = []
  let sink_lit : Array[Int32] = []
  let sink_label : Array[String] = []

  for i in 0..<canon.outputs.length() {
    sink_kind.push(0)
    sink_idx.push(i)
    sink_lit.push(canon.outputs[i])
    let lbl = match lookup_symbol(sym_map, SymOutput, i) {
      Some(s) => s
      None => "O" + i.to_string()
    }
    sink_label.push(lbl)
  }
  for i in 0..<canon.bad.length() {
    sink_kind.push(1)
    sink_idx.push(i)
    sink_lit.push(canon.bad[i])
    let lbl = match lookup_symbol(sym_map, SymBad, i) {
      Some(s) => "BAD:" + s
      None => "B" + i.to_string()
    }
    sink_label.push(lbl)
  }
  for i in 0..<canon.constraints.length() {
    sink_kind.push(2)
    sink_idx.push(i)
    sink_lit.push(canon.constraints[i])
    let lbl = match lookup_symbol(sym_map, SymConstraint, i) {
      Some(s) => "C:" + s
      None => "C" + i.to_string()
    }
    sink_label.push(lbl)
  }
  for i in 0..<canon.justice.length() {
    let base_lbl = match lookup_symbol(sym_map, SymJustice, i) {
      Some(s) => "J:" + s
      None => "J" + i.to_string()
    }
    let prop = canon.justice[i]
    for k in 0..<prop.length() {
      sink_kind.push(4)
      sink_idx.push(i)
      sink_lit.push(prop[k])
      let lbl = if prop.length() == 1 {
        base_lbl
      } else {
        base_lbl + "[" + k.to_string() + "]"
      }
      sink_label.push(lbl)
    }
  }
  for i in 0..<canon.fairness.length() {
    sink_kind.push(5)
    sink_idx.push(i)
    sink_lit.push(canon.fairness[i])
    let lbl = match lookup_symbol(sym_map, SymFairness, i) {
      Some(s) => "F:" + s
      None => "F" + i.to_string()
    }
    sink_label.push(lbl)
  }
  for l in 0..<nl {
    sink_kind.push(3)
    sink_idx.push(l)
    sink_lit.push(canon.latches[l].next)
    let lbl = match lookup_symbol(sym_map, SymLatch, l) {
      Some(s) => "D(" + s + ")"
      None => "D(L" + l.to_string() + ")"
    }
    sink_label.push(lbl)
  }

  let mut max_rows = sink_kind.length()
  for col in 0..<sink_col {
    if col_nodes[col].length() > max_rows {
      max_rows = col_nodes[col].length()
    }
  }
  if max_rows < 3 {
    max_rows = 3
  }

  let col_step = 165
  let row_step = 52
  let margin_x = 80
  let header_h = 84
  let footer_h = 46
  let width = margin_x * 2 + (num_cols - 1) * col_step + 110
  let height = header_h + max_rows * row_step + footer_h
  let canvas_w = if width < 760 { 760 } else { width }
  let canvas_h = if height < 320 { 320 } else { height }

  let node_x : FixedArray[Int32] = FixedArray::make(canon.maxvar + 1, -1)
  let node_y : FixedArray[Int32] = FixedArray::make(canon.maxvar + 1, -1)

  for col in 0..<sink_col {
    let items = col_nodes[col]
    let x = margin_x + col * col_step
    let total_col_h = items.length() * row_step
    let avail_h = max_rows * row_step
    let start_y = header_h + (avail_h - total_col_h) / 2 + row_step / 2
    for row in 0..<items.length() {
      let v = items[row]
      node_x[v] = x
      node_y[v] = start_y + row * row_step
    }
  }

  let sink_x = margin_x + sink_col * col_step
  let sink_total_h = sink_kind.length() * row_step
  let sink_start_y = header_h +
    (max_rows * row_step - sink_total_h) / 2 +
    row_step / 2

  let sb = StringBuilder()
  sb.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 " +
    canvas_w.to_string() +
    " " +
    canvas_h.to_string() +
    "\" width=\"" +
    canvas_w.to_string() +
    "\" height=\"" +
    canvas_h.to_string() +
    "\">\n",
  )
  sb.write_string(
    "  <defs>\n" +
    "    <style>\n" +
    "      .bg { fill: #0f172a; }\n" +
    "      .hdr { fill: #1e293b; }\n" +
    "      .title { fill: #f8fafc; font: 700 17px ui-sans-serif, system-ui, sans-serif; }\n" +
    "      .sub { fill: #94a3b8; font: 12px ui-monospace, SFMono-Regular, monospace; }\n" +
    "      .lbl { fill: #f8fafc; font: 600 11px ui-monospace, SFMono-Regular, monospace; text-anchor: middle; dominant-baseline: central; }\n" +
    "      .edge-pos { fill: none; stroke: #64748b; stroke-width: 1.6; opacity: 0.85; }\n" +
    "      .edge-neg { fill: none; stroke: #f87171; stroke-width: 1.6; stroke-dasharray: 5 3; opacity: 0.92; }\n" +
    "      .bubble { fill: #0f172a; stroke: #ef4444; stroke-width: 2; }\n" +
    "      .legend { fill: #cbd5e1; font: 11px ui-sans-serif, system-ui, sans-serif; }\n" +
    "    </style>\n" +
    "  </defs>\n",
  )
  sb.write_string(
    "  <rect class=\"bg\" x=\"0\" y=\"0\" width=\"" +
    canvas_w.to_string() +
    "\" height=\"" +
    canvas_h.to_string() +
    "\" rx=\"10\" />\n",
  )
  sb.write_string(
    "  <rect class=\"hdr\" x=\"0\" y=\"0\" width=\"" +
    canvas_w.to_string() +
    "\" height=\"68\" rx=\"10\" />\n",
  )
  sb.write_string(
    "  <text class=\"title\" x=\"20\" y=\"28\">" +
    escape_xml(title) +
    "</text>\n",
  )
  let sha_short = {
    let tmp = StringBuilder()
    let mut cnt = 0
    for ch in stats.sha256_canonical_aig {
      if cnt < 16 {
        tmp.write_char(ch)
        cnt = cnt + 1
      }
    }
    tmp.to_string()
  }
  let spec_tag = if stats.uses_aiger_1_9 { "AIGER 1.9" } else { "AIGER 1.0" }
  let trunc_note = if truncated {
    " | showing " + max_ands_drawn.to_string() + "/" + na.to_string() + " ANDs"
  } else {
    ""
  }
  sb.write_string(
    "  <text class=\"sub\" x=\"20\" y=\"50\">" +
    spec_tag +
    " | M=" +
    stats.maxvar.to_string() +
    " I=" +
    stats.num_inputs.to_string() +
    " L=" +
    stats.num_latches.to_string() +
    " O=" +
    stats.num_outputs.to_string() +
    " A=" +
    stats.num_ands.to_string() +
    " B=" +
    stats.num_bad.to_string() +
    " C=" +
    stats.num_constraints.to_string() +
    " J=" +
    stats.num_justice.to_string() +
    " F=" +
    stats.num_fairness.to_string() +
    " | depth=" +
    stats.max_logic_depth.to_string() +
    " | sha256=" +
    sha_short +
    trunc_note +
    "</text>\n",
  )

  fn draw_edge(
    x1 : Int32,
    y1 : Int32,
    x2 : Int32,
    y2 : Int32,
    negated : Bool,
  ) -> Unit {
    let sx = x1 + 36
    let ex = x2 - 36
    let cx = (sx + ex) / 2
    let cls = if negated { "edge-neg" } else { "edge-pos" }
    sb.write_string(
      "  <path class=\"" +
      cls +
      "\" d=\"M " +
      sx.to_string() +
      " " +
      y1.to_string() +
      " C " +
      cx.to_string() +
      " " +
      y1.to_string() +
      ", " +
      cx.to_string() +
      " " +
      y2.to_string() +
      ", " +
      ex.to_string() +
      " " +
      y2.to_string() +
      "\" />\n",
    )
    if negated {
      let bx = ex - 5
      sb.write_string(
        "  <circle class=\"bubble\" cx=\"" +
        bx.to_string() +
        "\" cy=\"" +
        y2.to_string() +
        "\" r=\"4\" />\n",
      )
    }
  }

  // Draw AND fanin edges
  for a in 0..<max_ands_drawn {
    let g = canon.ands[a]
    let dst_v = g.lhs >> 1
    let dx = node_x[dst_v]
    let dy = node_y[dst_v]
    let v0 = g.rhs0 >> 1
    let v1 = g.rhs1 >> 1
    if node_x[v0] >= 0 {
      draw_edge(node_x[v0], node_y[v0], dx, dy - 7, lit_is_negated(g.rhs0))
    }
    if node_x[v1] >= 0 {
      draw_edge(node_x[v1], node_y[v1], dx, dy + 7, lit_is_negated(g.rhs1))
    }
  }

  // Draw sink edges
  for s in 0..<sink_kind.length() {
    let lit = sink_lit[s]
    let sv = lit >> 1
    let sy = sink_start_y + s * row_step
    if sv <= canon.maxvar && node_x[sv] >= 0 {
      draw_edge(node_x[sv], node_y[sv], sink_x, sy, lit_is_negated(lit))
    }
  }

  // Draw layer 0 nodes: const 0, PIs, latches
  sb.write_string(
    "  <rect x=\"" +
    (node_x[0] - 34).to_string() +
    "\" y=\"" +
    (node_y[0] - 14).to_string() +
    "\" width=\"68\" height=\"28\" rx=\"6\" fill=\"#334155\" stroke=\"#64748b\" stroke-width=\"1.5\" />\n" +
    "  <text class=\"lbl\" x=\"" +
    node_x[0].to_string() +
    "\" y=\"" +
    node_y[0].to_string() +
    "\">CONST 0</text>\n",
  )

  for i in 0..<ni {
    let v = i + 1
    let lbl = match lookup_symbol(sym_map, SymInput, i) {
      Some(s) => s
      None => "I" + i.to_string()
    }
    sb.write_string(
      "  <rect x=\"" +
      (node_x[v] - 36).to_string() +
      "\" y=\"" +
      (node_y[v] - 15).to_string() +
      "\" width=\"72\" height=\"30\" rx=\"14\" fill=\"#1d4ed8\" stroke=\"#60a5fa\" stroke-width=\"1.5\" />\n" +
      "  <text class=\"lbl\" x=\"" +
      node_x[v].to_string() +
      "\" y=\"" +
      node_y[v].to_string() +
      "\">" +
      escape_xml(lbl) +
      "</text>\n",
    )
  }

  for l in 0..<nl {
    let v = ni + l + 1
    let base_lbl = match lookup_symbol(sym_map, SymLatch, l) {
      Some(s) => s
      None => "L" + l.to_string()
    }
    let lbl = base_lbl + "[" + reset_badge(canon.latches[l].reset) + "]"
    sb.write_string(
      "  <rect x=\"" +
      (node_x[v] - 38).to_string() +
      "\" y=\"" +
      (node_y[v] - 15).to_string() +
      "\" width=\"76\" height=\"30\" rx=\"4\" fill=\"#b45309\" stroke=\"#fbbf24\" stroke-width=\"1.5\" />\n" +
      "  <text class=\"lbl\" x=\"" +
      node_x[v].to_string() +
      "\" y=\"" +
      node_y[v].to_string() +
      "\">" +
      escape_xml(lbl) +
      "</text>\n",
    )
  }

  // Draw AND gate nodes
  for a in 0..<max_ands_drawn {
    let g = canon.ands[a]
    let v = g.lhs >> 1
    sb.write_string(
      "  <rect x=\"" +
      (node_x[v] - 34).to_string() +
      "\" y=\"" +
      (node_y[v] - 15).to_string() +
      "\" width=\"68\" height=\"30\" rx=\"10\" fill=\"#0f766e\" stroke=\"#2dd4bf\" stroke-width=\"1.5\" />\n" +
      "  <text class=\"lbl\" x=\"" +
      node_x[v].to_string() +
      "\" y=\"" +
      node_y[v].to_string() +
      "\">&amp; " +
      g.lhs.to_string() +
      "</text>\n",
    )
  }

  // Draw sink nodes
  for s in 0..<sink_kind.length() {
    let sy = sink_start_y + s * row_step
    let (fill, stroke) = match sink_kind[s] {
      0 => ("#15803d", "#4ade80")
      1 => ("#b91c1c", "#f87171")
      2 => ("#6d28d9", "#c084fc")
      4 => ("#0369a1", "#38bdf8")
      5 => ("#be185d", "#f472b6")
      _ => ("#92400e", "#fcd34d")
    }
    sb.write_string(
      "  <rect x=\"" +
      (sink_x - 38).to_string() +
      "\" y=\"" +
      (sy - 15).to_string() +
      "\" width=\"76\" height=\"30\" rx=\"6\" fill=\"" +
      fill +
      "\" stroke=\"" +
      stroke +
      "\" stroke-width=\"1.5\" />\n" +
      "  <text class=\"lbl\" x=\"" +
      sink_x.to_string() +
      "\" y=\"" +
      sy.to_string() +
      "\">" +
      escape_xml(sink_label[s]) +
      "</text>\n",
    )
  }

  // Footer legend
  let ly = canvas_h - 18
  sb.write_string(
    "  <text class=\"legend\" x=\"20\" y=\"" +
    ly.to_string() +
    "\">Legend: Blue=PI | Amber=Latch[0/1/?] | Teal=AND | Green=O | Red=Bad | Purple=Constr | Sky=Justice | Rose=Fair | Dashed+Bubble=Neg</text>\n",
  )
  sb.write_string("</svg>\n")
  Ok(sb.to_string())
}

///|
/// Render a completely offline, self-contained HTML5 audit & DAG visualization report
/// (zero external CSS/JS/font requests) combining `AigerAuditCertificate` and inline SVG DAG.
pub fn render_html_report(
  aig : Aig,
  cert : AigerAuditCertificate,
  title~ : String = "MoonBit AIGER Verification & Audit Report",
  max_nodes~ : Int32 = 96,
) -> Result[String, AigerError] {
  let svg = match render_dag_svg(aig, title~, max_nodes~) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let badge_cls = if cert.certified { "badge-pass" } else { "badge-fail" }
  let badge_txt = if cert.certified { "CERTIFIED PASS" } else { "AUDIT FAILED" }
  let check_row = fn(name : String, ok : Bool, detail : String) -> String {
    let status_cls = if ok { "ok" } else { "fail" }
    let status_txt = if ok { "PASS" } else { "FAIL" }
    "<tr><td>" +
    escape_xml(name) +
    "</td><td class=\"" +
    status_cls +
    "\">" +
    status_txt +
    "</td><td>" +
    escape_xml(detail) +
    "</td></tr>\n"
  }

  let sb = StringBuilder()
  sb.write_string("<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n")
  sb.write_string("  <meta charset=\"utf-8\" />\n")
  sb.write_string("  <title>" + escape_xml(title) + "</title>\n")
  sb.write_string(
    "  <style>\n" +
    "    body { font-family: ui-sans-serif, system-ui, sans-serif; background: #0b1120; color: #e2e8f0; margin: 24px auto; max-width: 1120px; padding: 0 20px; }\n" +
    "    header { display: flex; justify-content: space-between; align-items: center; border-bottom: 1px solid #334155; padding-bottom: 14px; margin-bottom: 20px; }\n" +
    "    h1 { font-size: 22px; margin: 0; color: #f8fafc; }\n" +
    "    h2 { font-size: 16px; color: #93c5fd; margin-top: 24px; }\n" +
    "    .badge-pass { background: #15803d; color: #f0fdf4; padding: 6px 14px; border-radius: 999px; font-weight: 700; font-size: 13px; }\n" +
    "    .badge-fail { background: #b91c1c; color: #fef2f2; padding: 6px 14px; border-radius: 999px; font-weight: 700; font-size: 13px; }\n" +
    "    .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 12px; margin: 16px 0; }\n" +
    "    .card { background: #1e293b; border: 1px solid #334155; border-radius: 8px; padding: 12px; }\n" +
    "    .card .k { font-size: 11px; color: #94a3b8; text-transform: uppercase; }\n" +
    "    .card .v { font-size: 20px; font-weight: 700; color: #f8fafc; font-family: ui-monospace, monospace; }\n" +
    "    table { width: 100%; border-collapse: collapse; background: #1e293b; border-radius: 8px; overflow: hidden; }\n" +
    "    th, td { text-align: left; padding: 10px 12px; border-bottom: 1px solid #334155; font-size: 13px; }\n" +
    "    th { background: #0f172a; color: #94a3b8; }\n" +
    "    .ok { color: #4ade80; font-weight: 700; }\n" +
    "    .fail { color: #f87171; font-weight: 700; }\n" +
    "    .svg-box { overflow-x: auto; border: 1px solid #334155; border-radius: 10px; background: #0f172a; padding: 8px; }\n" +
    "    code { font-family: ui-monospace, SFMono-Regular, monospace; color: #38bdf8; }\n" +
    "  </style>\n</head>\n<body>\n",
  )
  sb.write_string(
    "  <header><div><h1>" +
    escape_xml(title) +
    "</h1><div>Canonical SHA-256: <code>" +
    escape_xml(cert.stats.sha256_canonical_aig) +
    "</code></div></div><span class=\"" +
    badge_cls +
    "\">" +
    badge_txt +
    "</span></header>\n",
  )

  sb.write_string("  <section class=\"grid\">\n")
  let metrics : Array[(String, String)] = [
    ("Max Variable (M)", cert.stats.maxvar.to_string()),
    ("Inputs (I)", cert.stats.num_inputs.to_string()),
    ("Latches (L)", cert.stats.num_latches.to_string()),
    ("Outputs (O)", cert.stats.num_outputs.to_string()),
    ("AND Gates (A)", cert.stats.num_ands.to_string()),
    ("Logic Depth", cert.stats.max_logic_depth.to_string()),
    (
      "Bad / Constr / J / F",
      cert.stats.num_bad.to_string() +
      " / " +
      cert.stats.num_constraints.to_string() +
      " / " +
      cert.stats.num_justice.to_string() +
      " / " +
      cert.stats.num_fairness.to_string(),
    ),
    (
      "Tseitin CNF",
      cert.cnf_vars.to_string() + "v / " + cert.cnf_clauses.to_string() + "c",
    ),
  ]
  for pair in metrics {
    sb.write_string(
      "    <div class=\"card\"><div class=\"k\">" +
      escape_xml(pair.0) +
      "</div><div class=\"v\">" +
      escape_xml(pair.1) +
      "</div></div>\n",
    )
  }
  sb.write_string("  </section>\n")

  sb.write_string("  <h2>Independent 6-Gate Audit Certificate</h2>\n")
  sb.write_string(
    "  <table><thead><tr><th>Verification Gate</th><th>Status</th><th>Detail</th></tr></thead><tbody>\n",
  )
  sb.write_string(
    check_row(
      "1. Normative Structure & Acyclicity",
      cert.structural_valid,
      "Literal bounds, unique LHS, latch resets, symbols, iterative DFS acyclicity",
    ),
  )
  sb.write_string(
    check_row(
      "2. Binary .aig Round-Trip Idempotence",
      cert.binary_roundtrip_exact,
      cert.canonical_aig_bytes.to_string() + " bytes (0-byte drift)",
    ),
  )
  sb.write_string(
    check_row(
      "3. ASCII .aag Lossless Transcoding",
      cert.ascii_roundtrip_exact,
      cert.canonical_aag_bytes.to_string() +
      " bytes -> canonical .aig exact match",
    ),
  )
  sb.write_string(
    check_row(
      "4. Structural Hashing Equivalence",
      cert.strash_equiv_verified,
      "ANDs after strash: " +
      cert.strash_ands_after.to_string() +
      " (" +
      cert.checked_vectors.to_string() +
      " vectors verified)",
    ),
  )
  sb.write_string(
    check_row(
      "5. Cone-of-Influence Equivalence",
      cert.coi_equiv_verified,
      "ANDs after COI: " +
      cert.coi_ands_after.to_string() +
      " (" +
      cert.checked_vectors.to_string() +
      " vectors verified)",
    ),
  )
  sb.write_string(
    check_row(
      "6. Tseitin DIMACS CNF Soundness & Tightness",
      cert.tseitin_cnf_verified,
      cert.cnf_vars.to_string() +
      " vars, " +
      cert.cnf_clauses.to_string() +
      " clauses verified + single-gate flip rejection",
    ),
  )
  sb.write_string("  </tbody></table>\n")

  sb.write_string("  <h2>Layered AIG Circuit DAG</h2>\n")
  sb.write_string("  <div class=\"svg-box\">\n")
  sb.write_string(svg)
  sb.write_string("  </div>\n")

  if aig.symbols.length() > 0 {
    sb.write_string(
      "  <h2>Symbol Table (" +
      aig.symbols.length().to_string() +
      " entries)</h2>\n",
    )
    sb.write_string(
      "  <table><thead><tr><th>Slot</th><th>Name</th></tr></thead><tbody>\n",
    )
    let max_syms = if aig.symbols.length() < 40 {
      aig.symbols.length()
    } else {
      40
    }
    for i in 0..<max_syms {
      let sym = aig.symbols[i]
      sb.write_string(
        "<tr><td><code>" +
        sym.kind.prefix() +
        sym.index.to_string() +
        "</code></td><td>" +
        escape_xml(sym.name) +
        "</td></tr>\n",
      )
    }
    sb.write_string("  </tbody></table>\n")
  }

  sb.write_string("</body>\n</html>\n")
  Ok(sb.to_string())
}
