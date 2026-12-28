///|
const SCHEMA_V1 : String = "moonbit.aiger.v1"

///|
let b64_alphabet : String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

///|
fn bytes_to_base64(data : Bytes) -> String {
  let n = data.length()
  let out_len = (n + 2) / 3 * 4
  let sb = StringBuilder(capacity=out_len)
  let mut i = 0
  while i < n {
    let b0 = data[i].to_int()
    let has1 = i + 1 < n
    let has2 = i + 2 < n
    let b1 = if has1 { data[i + 1].to_int() } else { 0 }
    let b2 = if has2 { data[i + 2].to_int() } else { 0 }
    let triple = (b0 << 16) | (b1 << 8) | b2
    sb.write_char(b64_alphabet[(triple >> 18) & 0x3F].to_int().unsafe_to_char())
    sb.write_char(b64_alphabet[(triple >> 12) & 0x3F].to_int().unsafe_to_char())
    if has1 {
      sb.write_char(
        b64_alphabet[(triple >> 6) & 0x3F].to_int().unsafe_to_char(),
      )
    } else {
      sb.write_char('=')
    }
    if has2 {
      sb.write_char(b64_alphabet[triple & 0x3F].to_int().unsafe_to_char())
    } else {
      sb.write_char('=')
    }
    i = i + 3
  }
  sb.to_string()
}

///|
fn error_envelope(e : @aiger.AigerError) -> Json {
  {
    "ok": ToJson::to_json(false),
    "schema": ToJson::to_json(SCHEMA_V1),
    "error": ToJson::to_json(e),
  }
}

///|
fn parse_format_name(
  fmt : String,
) -> Result[@aiger.AigerFormat, @aiger.AigerError] {
  match fmt {
    "aag" | "ascii" => Ok(@aiger.Ascii)
    "aig" | "binary" => Ok(@aiger.Binary)
    _ =>
      Err(
        @aiger.InvalidArgument(
          "unknown target format '" + fmt + "' (expected 'aag' or 'aig')",
        ),
      )
  }
}

///|
fn format_name(fmt : @aiger.AigerFormat) -> String {
  match fmt {
    @aiger.Ascii => "aag"
    @aiger.Binary => "aig"
  }
}

///|
fn serialize_for_format(
  aig : @aiger.Aig,
  fmt : @aiger.AigerFormat,
) -> Result[Bytes, @aiger.AigerError] {
  match fmt {
    @aiger.Ascii => @aiger.encode_ascii_bytes(aig)
    @aiger.Binary => @aiger.encode_binary(aig)
  }
}

///|
fn parse_bit_vector_csv(
  spec : String,
) -> Result[Array[Array[Bool]], @aiger.AigerError] {
  if spec.length() == 0 {
    return Ok([])
  }
  let cycles : Array[Array[Bool]] = []
  let mut cur : Array[Bool] = []
  for ch in spec {
    if ch == ',' || ch == ';' || ch == '\n' {
      cycles.push(cur)
      cur = []
    } else if ch == ' ' || ch == '\r' || ch == '\t' {
      ()
    } else if ch == '0' {
      cur.push(false)
    } else if ch == '1' {
      cur.push(true)
    } else {
      return Err(
        @aiger.InvalidArgument(
          "invalid bit '" +
          ch.to_string() +
          "' in simulation vector (expected 0/1 separated by ',')",
        ),
      )
    }
  }
  cycles.push(cur)
  Ok(cycles)
}

///|
/// Inspect any AIGER 1.0 / 1.9 `.aag` or `.aig` buffer and return structural stats & SHA-256 JSON.
#export_name("inspect_aiger_json")
pub fn inspect_aiger_json(data : Bytes) -> String {
  let out : Json = match @aiger.parse_aiger(data) {
    Err(e) => error_envelope(e)
    Ok((fmt, aig)) =>
      match @aiger.compute_stats(aig) {
        Err(e) => error_envelope(e)
        Ok(stats) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "input_format": ToJson::to_json(format_name(fmt)),
            "input_bytes": ToJson::to_json(data.length()),
            "stats": ToJson::to_json(stats),
            "symbols": ToJson::to_json(aig.symbols),
            "comments": ToJson::to_json(aig.comments),
          }
      }
  }
  out.stringify()
}

///|
/// Losslessly transcode an AIGER `.aag` or `.aig` buffer to `target_format` (`"aag"` or `"aig"`).
#export_name("convert_aiger_json")
pub fn convert_aiger_json(data : Bytes, target_format : String) -> String {
  let out : Json = match parse_format_name(target_format) {
    Err(e) => error_envelope(e)
    Ok(dst_fmt) =>
      match @aiger.parse_aiger(data) {
        Err(e) => error_envelope(e)
        Ok((src_fmt, aig)) =>
          match serialize_for_format(aig, dst_fmt) {
            Err(e) => error_envelope(e)
            Ok(encoded) =>
              match @aiger.compute_stats(aig) {
                Err(e) => error_envelope(e)
                Ok(stats) =>
                  {
                    "ok": ToJson::to_json(true),
                    "schema": ToJson::to_json(SCHEMA_V1),
                    "input_format": ToJson::to_json(format_name(src_fmt)),
                    "output_format": ToJson::to_json(format_name(dst_fmt)),
                    "output_bytes": ToJson::to_json(encoded.length()),
                    "output_base64": ToJson::to_json(bytes_to_base64(encoded)),
                    "stats": ToJson::to_json(stats),
                  }
              }
          }
      }
  }
  out.stringify()
}

///|
/// Structurally hash (`strash`) an AIGER circuit and emit encoded bytes plus before/after metrics.
#export_name("strash_aiger_json")
pub fn strash_aiger_json(data : Bytes, target_format : String) -> String {
  let out : Json = match parse_format_name(target_format) {
    Err(e) => error_envelope(e)
    Ok(dst_fmt) =>
      match @aiger.parse_aiger(data) {
        Err(e) => error_envelope(e)
        Ok((_, aig)) =>
          match @aiger.strash(aig) {
            Err(e) => error_envelope(e)
            Ok(opt) =>
              match
                (
                  serialize_for_format(opt, dst_fmt),
                  @aiger.compute_stats(aig),
                  @aiger.compute_stats(opt),
                ) {
                (Ok(encoded), Ok(before), Ok(after)) =>
                  {
                    "ok": ToJson::to_json(true),
                    "schema": ToJson::to_json(SCHEMA_V1),
                    "output_format": ToJson::to_json(format_name(dst_fmt)),
                    "output_bytes": ToJson::to_json(encoded.length()),
                    "output_base64": ToJson::to_json(bytes_to_base64(encoded)),
                    "before": ToJson::to_json(before),
                    "after": ToJson::to_json(after),
                    "removed_ands": ToJson::to_json(
                      before.num_ands - after.num_ands,
                    ),
                  }
                (Err(e), _, _) | (_, Err(e), _) | (_, _, Err(e)) =>
                  error_envelope(e)
              }
          }
      }
  }
  out.stringify()
}

///|
/// Apply Cone-of-Influence (`prune_coi`) compaction and return encoded bytes plus compaction summary.
#export_name("coi_aiger_json")
pub fn coi_aiger_json(
  data : Bytes,
  target_format : String,
  include_outputs : Bool,
) -> String {
  let out : Json = match parse_format_name(target_format) {
    Err(e) => error_envelope(e)
    Ok(dst_fmt) =>
      match @aiger.parse_aiger(data) {
        Err(e) => error_envelope(e)
        Ok((_, aig)) =>
          match @aiger.prune_coi(aig, include_outputs~) {
            Err(e) => error_envelope(e)
            Ok(coi) =>
              match
                (
                  serialize_for_format(coi.aig, dst_fmt),
                  @aiger.compute_stats(coi.aig),
                ) {
                (Ok(encoded), Ok(stats)) =>
                  {
                    "ok": ToJson::to_json(true),
                    "schema": ToJson::to_json(SCHEMA_V1),
                    "output_format": ToJson::to_json(format_name(dst_fmt)),
                    "output_bytes": ToJson::to_json(encoded.length()),
                    "output_base64": ToJson::to_json(bytes_to_base64(encoded)),
                    "removed_inputs": ToJson::to_json(coi.removed_inputs),
                    "removed_latches": ToJson::to_json(coi.removed_latches),
                    "removed_ands": ToJson::to_json(coi.removed_ands),
                    "kept_input_indices": ToJson::to_json(
                      coi.kept_input_indices,
                    ),
                    "kept_latch_indices": ToJson::to_json(
                      coi.kept_latch_indices,
                    ),
                    "stats": ToJson::to_json(stats),
                  }
                (Err(e), _) | (_, Err(e)) => error_envelope(e)
              }
          }
      }
  }
  out.stringify()
}

///|
/// Simulate a combinational or sequential AIGER circuit given comma-separated binary cycle vectors
/// (or empty string to compute exhaustive truth table for combinational circuits with `I <= 12`).
#export_name("simulate_aiger_json")
pub fn simulate_aiger_json(
  data : Bytes,
  cycles_csv : String,
  init_latches_bits : String,
) -> String {
  let out : Json = match @aiger.parse_aiger(data) {
    Err(e) => error_envelope(e)
    Ok((_, aig)) =>
      if cycles_csv.length() == 0 && aig.is_combinational() {
        match @aiger.truth_table(aig) {
          Err(e) => error_envelope(e)
          Ok(rows) =>
            {
              "ok": ToJson::to_json(true),
              "schema": ToJson::to_json(SCHEMA_V1),
              "mode": ToJson::to_json("exhaustive_truth_table"),
              "num_rows": ToJson::to_json(rows.length()),
              "rows": ToJson::to_json(rows),
            }
        }
      } else {
        match parse_bit_vector_csv(cycles_csv) {
          Err(e) => error_envelope(e)
          Ok(cycles) =>
            if aig.is_combinational() && cycles.length() == 1 {
              match @aiger.simulate_comb_single(aig, cycles[0]) {
                Err(e) => error_envelope(e)
                Ok(res) =>
                  {
                    "ok": ToJson::to_json(true),
                    "schema": ToJson::to_json(SCHEMA_V1),
                    "mode": ToJson::to_json("combinational_single"),
                    "result": ToJson::to_json(res),
                  }
              }
            } else {
              let init_res = if init_latches_bits.length() == 0 {
                Ok(@aiger.default_init_latches(aig))
              } else {
                match parse_bit_vector_csv(init_latches_bits) {
                  Ok(rows) =>
                    if rows.length() == 1 {
                      Ok(rows[0])
                    } else {
                      Err(
                        @aiger.InvalidArgument(
                          "init_latches must be a single bitstring",
                        ),
                      )
                    }
                  Err(e) => Err(e)
                }
              }
              match init_res {
                Err(e) => error_envelope(e)
                Ok(init_latches) =>
                  match @aiger.simulate_seq(aig, init_latches, cycles) {
                    Err(e) => error_envelope(e)
                    Ok(trace) =>
                      {
                        "ok": ToJson::to_json(true),
                        "schema": ToJson::to_json(SCHEMA_V1),
                        "mode": ToJson::to_json("sequential_trace"),
                        "trace": ToJson::to_json(trace),
                      }
                  }
              }
            }
        }
      }
  }
  out.stringify()
}

///|
/// Export Tseitin DIMACS CNF text and metadata for an AIGER circuit.
/// `assert_mode`: `"none"`, `"output0"`, `"bad0"`, `"bad0_constrained"`.
#export_name("export_cnf_json")
pub fn export_cnf_json(data : Bytes, assert_mode : String) -> String {
  let out : Json = match @aiger.parse_aiger(data) {
    Err(e) => error_envelope(e)
    Ok((_, aig)) => {
      let cnf_res = match assert_mode {
        "none" => @aiger.to_dimacs_cnf(aig)
        "output0" => @aiger.to_dimacs_cnf(aig, assert_outputs=[0])
        "bad0" => @aiger.to_dimacs_cnf(aig, assert_bad=[0])
        "bad0_constrained" =>
          @aiger.to_dimacs_cnf(aig, assert_bad=[0], assert_constraints=true)
        _ =>
          Err(
            @aiger.InvalidArgument(
              "unknown assert_mode '" +
              assert_mode +
              "' (expected none, output0, bad0, bad0_constrained)",
            ),
          )
      }
      match cnf_res {
        Err(e) => error_envelope(e)
        Ok(cnf) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "num_vars": ToJson::to_json(cnf.num_vars),
            "num_clauses": ToJson::to_json(cnf.clauses.length()),
            "asserted_lits": ToJson::to_json(cnf.asserted_lits),
            "dimacs": ToJson::to_json(@aiger.format_dimacs(cnf)),
          }
      }
    }
  }
  out.stringify()
}

///|
/// Run formal combinational miter equivalence verification between two AIGER circuits.
#export_name("miter_equiv_json")
pub fn miter_equiv_json(
  a_bytes : Bytes,
  b_bytes : Bytes,
  max_decisions : Int32,
) -> String {
  let out : Json = match
    (@aiger.parse_aiger(a_bytes), @aiger.parse_aiger(b_bytes)) {
    (Err(e), _) | (_, Err(e)) => error_envelope(e)
    (Ok((_, a)), Ok((_, b))) =>
      match @aiger.check_combinational_equiv(a, b, max_decisions~) {
        Err(e) => error_envelope(e)
        Ok(res) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "equivalence": ToJson::to_json(res),
          }
      }
  }
  out.stringify()
}

///|
/// Run Bounded Model Checking (BMC) on an AIGER 1.9 circuit for up to `max_steps` cycles.
/// Includes normative HWMCC `witness_text` whenever a counterexample is discovered.
#export_name("bmc_check_json")
pub fn bmc_check_json(
  data : Bytes,
  max_steps : Int32,
  max_decisions : Int32,
) -> String {
  let out : Json = match @aiger.parse_aiger(data) {
    Err(e) => error_envelope(e)
    Ok((_, aig)) =>
      match @aiger.check_bmc(aig, max_steps, max_decisions~) {
        Err(e) => error_envelope(e)
        Ok(res) => {
          let witness_json : Json = if res.counterexample_found {
            match @aiger.format_aiger_witness(res) {
              Ok(txt) => ToJson::to_json(txt)
              Err(_) => Json::null()
            }
          } else {
            Json::null()
          }
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "bmc": ToJson::to_json(res),
            "witness_text": witness_json,
          }
        }
      }
  }
  out.stringify()
}

///|
/// Parse and replay a normative HWMCC AIGER witness trace against an AIGER circuit.
#export_name("replay_witness_json")
pub fn replay_witness_json(aig_bytes : Bytes, witness_bytes : Bytes) -> String {
  let out : Json = match @aiger.parse_aiger(aig_bytes) {
    Err(e) => error_envelope(e)
    Ok((_, aig)) =>
      match @aiger.replay_witness_bytes(aig, witness_bytes) {
        Err(e) => error_envelope(e)
        Ok(trace) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "trace": ToJson::to_json(trace),
          }
      }
  }
  out.stringify()
}

///|
/// Run the 6-gate independent integrity & semantic audit certificate on an AIGER circuit.
#export_name("audit_aiger_json")
pub fn audit_aiger_json(data : Bytes, sim_samples : Int32) -> String {
  let out : Json = match @aiger.parse_aiger(data) {
    Err(e) => error_envelope(e)
    Ok((_, aig)) =>
      match @aiger.audit_aig(aig, sim_samples~) {
        Err(e) => error_envelope(e)
        Ok(cert) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "audit": ToJson::to_json(cert),
          }
      }
  }
  out.stringify()
}

///|
/// Compare two AIGER circuits structurally and semantically (`diff_aigs`).
#export_name("diff_aiger_json")
pub fn diff_aiger_json(a_bytes : Bytes, b_bytes : Bytes) -> String {
  let out : Json = match
    (@aiger.parse_aiger(a_bytes), @aiger.parse_aiger(b_bytes)) {
    (Err(e), _) | (_, Err(e)) => error_envelope(e)
    (Ok((_, a)), Ok((_, b))) =>
      match @aiger.diff_aigs(a, b, check_equiv=true) {
        Err(e) => error_envelope(e)
        Ok(report) =>
          {
            "ok": ToJson::to_json(true),
            "schema": ToJson::to_json(SCHEMA_V1),
            "diff": ToJson::to_json(report),
          }
      }
  }
  out.stringify()
}

///|
/// Generate a built-in clean-room benchmark circuit in `.aag` or `.aig` format.
#export_name("generate_circuit_json")
pub fn generate_circuit_json(name : String, target_format : String) -> String {
  let out : Json = match parse_format_name(target_format) {
    Err(e) => error_envelope(e)
    Ok(dst_fmt) =>
      match @aiger.generate_circuit(name) {
        Err(e) => error_envelope(e)
        Ok(aig) =>
          match
            (serialize_for_format(aig, dst_fmt), @aiger.compute_stats(aig)) {
            (Ok(encoded), Ok(stats)) =>
              {
                "ok": ToJson::to_json(true),
                "schema": ToJson::to_json(SCHEMA_V1),
                "circuit": ToJson::to_json(name),
                "output_format": ToJson::to_json(format_name(dst_fmt)),
                "output_bytes": ToJson::to_json(encoded.length()),
                "output_base64": ToJson::to_json(bytes_to_base64(encoded)),
                "stats": ToJson::to_json(stats),
              }
            (Err(e), _) | (_, Err(e)) => error_envelope(e)
          }
      }
  }
  out.stringify()
}

///|
/// Render a layered pure-MoonBit SVG DAG from raw AIGER bytes (or return JSON error envelope).
#export_name("render_svg_from_aiger")
pub fn render_svg_from_aiger(
  data : Bytes,
  title : String,
  max_nodes : Int32,
) -> String {
  match @aiger.parse_aiger(data) {
    Err(e) => error_envelope(e).stringify()
    Ok((_, aig)) =>
      match @aiger.render_dag_svg(aig, title~, max_nodes~) {
        Err(e) => error_envelope(e).stringify()
        Ok(svg) => svg
      }
  }
}

///|
/// Render an offline self-contained HTML5 audit & DAG report from raw AIGER bytes (or JSON error).
#export_name("render_html_from_aiger")
pub fn render_html_from_aiger(
  data : Bytes,
  title : String,
  max_nodes : Int32,
) -> String {
  match @aiger.parse_aiger(data) {
    Err(e) => error_envelope(e).stringify()
    Ok((_, aig)) =>
      match @aiger.audit_aig(aig, sim_samples=32) {
        Err(e) => error_envelope(e).stringify()
        Ok(cert) =>
          match @aiger.render_html_report(aig, cert, title~, max_nodes~) {
            Err(e) => error_envelope(e).stringify()
            Ok(html) => html
          }
      }
  }
}
