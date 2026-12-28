#!/usr/bin/env node
"use strict";

const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");

const HELP_TEXT = `moonbit-aiger CLI (Pure MoonBit AIGER 1.0 & 1.9 Codec, Analysis & Verification Toolkit)

Usage:
  node tools/aiger.cjs --help
  node tools/aiger.cjs inspect [--out <file> [--exclusive]] <input.aig|input.aag|->
  node tools/aiger.cjs convert --format <aig|aag> [--out <file> [--exclusive]] <input|-> [output]
  node tools/aiger.cjs strash [--format <aig|aag>] [--out <file> [--exclusive]] <input|-> [output]
  node tools/aiger.cjs coi [--format <aig|aag>] [--no-outputs] [--out <file> [--exclusive]] <input|-> [output]
  node tools/aiger.cjs simulate [--cycles <bits,bits,...>] [--init <bits>] [--out <file> [--exclusive]] <input|->
  node tools/aiger.cjs cnf [--assert <none|output0|bad0|bad0_constrained>] [--out <file> [--exclusive]] <input|-> [output.cnf]
  node tools/aiger.cjs miter [--max-decisions <n>] [--out <file> [--exclusive]] <circuit_a> <circuit_b>
  node tools/aiger.cjs bmc [--steps <k>] [--max-decisions <n>] [--out <file> [--exclusive]] <input|->
  node tools/aiger.cjs replay [--out <file> [--exclusive]] <circuit.aig|aag> <witness.txt|->
  node tools/aiger.cjs audit [--samples <n>] [--out <file> [--exclusive]] <input|->
  node tools/aiger.cjs diff [--out <file> [--exclusive]] <circuit_a> <circuit_b>
  node tools/aiger.cjs gen [--format <aig|aag>] [--out <file> [--exclusive]] <circuit_name> [output]
  node tools/aiger.cjs render-svg [--title <str>] [--max-nodes <n>] [--out <file> [--exclusive]] <input|-> [output.svg]
  node tools/aiger.cjs render-html [--title <str>] [--max-nodes <n>] [--out <file> [--exclusive]] <input|-> [output.html]

Options:
  --stdin                  Read primary input from standard input (alias for '-')
  --format <aig|aag>       Target AIGER serialization format (default: aig)
  --cycles <csv>           Comma-separated binary input vectors (empty = exhaustive truth table)
  --init <bits>            Initial latch bitstring for sequential simulation
  --assert <mode>          CNF target assertion: none, output0, bad0, bad0_constrained
  --steps <k>              Bounded Model Checking unrolling depth k >= 1 (default: 8)
  --samples <n>            Simulation sample count for audit certificate (default: 64)
  --max-decisions <n>      DPLL SAT decision budget (default: 200000)
  --max-nodes <n>          Maximum AND gates drawn in SVG DAG (default: 96)
  --title <text>           Custom title for SVG/HTML report
  --no-outputs             Exclude primary outputs from COI roots (keep properties only)
  --out <file>             Write output artifact or JSON summary to <file>
  --exclusive              Publish output atomically via temp file + fsync + hard-link; fail if exists

JSON Schema:
  All JSON responses include "schema": "moonbit.aiger.v1".

Exit codes:
  0  Success / valid / audit certified / miter equivalent / BMC safe / diff equivalent
  2  CLI usage, file I/O, exclusive output collision, or AIGER/UTF-8 format/validation error
  3  Verification gate failed (audit failed, miter not equivalent, BMC counterexample, diff mismatch)
`;

function loadCore() {
  const root = path.resolve(__dirname, "..");
  const candidates = [
    path.join(root, "_build", "js", "release", "build", "js", "js.js"),
    path.join(root, "_build", "js", "debug", "build", "js", "js.js"),
  ];
  for (const p of candidates) {
    if (fs.existsSync(p)) {
      return require(p);
    }
  }
  console.error(
    "Compiled MoonBit JS bundle not found. Run: moon build --target js --release"
  );
  process.exit(2);
}

function readBinaryInput(argPath) {
  let raw;
  if (argPath === "-") {
    try {
      raw = fs.readFileSync(0);
    } catch (err) {
      console.error(`Failed to read stdin: ${err.message}`);
      process.exit(2);
    }
    if (raw.length === 0) {
      console.error("Empty stdin input");
      process.exit(2);
    }
  } else {
    try {
      raw = fs.readFileSync(argPath);
    } catch (err) {
      console.error(`Failed to read file '${argPath}': ${err.message}`);
      process.exit(2);
    }
  }
  return new Uint8Array(raw.buffer, raw.byteOffset, raw.byteLength);
}

function writeFileOutput(destPath, content, exclusive) {
  const resolved = path.resolve(destPath);
  const parent = path.dirname(resolved);
  const buf = Buffer.isBuffer(content) ? content : Buffer.from(content, "utf8");
  if (!exclusive) {
    try {
      fs.writeFileSync(resolved, buf);
      return;
    } catch (err) {
      console.error(`Failed to write '${destPath}': ${err.message}`);
      process.exit(2);
    }
  }
  const tmpName = `.aiger-tmp-${process.pid}-${crypto.randomBytes(6).toString("hex")}`;
  const tmpPath = path.join(parent, tmpName);
  let fd = null;
  let linked = false;
  try {
    fd = fs.openSync(tmpPath, "wx", 0o644);
    fs.writeFileSync(fd, buf);
    fs.fsyncSync(fd);
    fs.closeSync(fd);
    fd = null;
    fs.linkSync(tmpPath, resolved);
    linked = true;
  } catch (err) {
    if (fd !== null) {
      try {
        fs.closeSync(fd);
      } catch (_) {}
    }
    try {
      if (fs.existsSync(tmpPath)) {
        fs.unlinkSync(tmpPath);
      }
    } catch (_) {}
    console.error(`Failed exclusive publish to '${destPath}': ${err.message}`);
    process.exit(2);
  }
  try {
    fs.unlinkSync(tmpPath);
  } catch (err) {
    console.error(
      `Published '${destPath}' but failed cleaning temp '${tmpPath}': ${err.message}`
    );
    process.exit(2);
  }
  if (!linked) {
    process.exit(2);
  }
}

function writeStdoutAndExit(text, exitCode) {
  process.stdout.on("error", (err) => {
    console.error(`stdout: ${err.message}`);
    process.exit(2);
  });
  process.stdout.write(text, () => {
    process.exit(exitCode);
  });
}

function parseIntOpt(name, raw) {
  if (!/^-?\d+$/.test(raw)) {
    console.error(`${name} must be an integer, got '${raw}'`);
    process.exit(2);
  }
  const n = Number(raw);
  if (!Number.isSafeInteger(n)) {
    console.error(`${name} out of safe integer range: '${raw}'`);
    process.exit(2);
  }
  return n;
}

function parseArgs(argv) {
  const opts = {
    stdin: false,
    format: "aig",
    cycles: "",
    init: "",
    assertMode: "none",
    steps: 8,
    samples: 64,
    maxDecisions: 200000,
    maxNodes: 96,
    title: "MoonBit AIGER Circuit DAG",
    includeOutputs: true,
    out: null,
    exclusive: false,
    help: false,
  };
  const positional = [];
  let i = 0;
  while (i < argv.length) {
    const a = argv[i];
    if (a === "--help" || a === "-h") {
      opts.help = true;
      i += 1;
    } else if (a === "--stdin") {
      opts.stdin = true;
      i += 1;
    } else if (a === "--exclusive") {
      opts.exclusive = true;
      i += 1;
    } else if (a === "--no-outputs") {
      opts.includeOutputs = false;
      i += 1;
    } else if (a === "--format") {
      if (i + 1 >= argv.length) {
        console.error("--format requires a value (aig|aag)");
        process.exit(2);
      }
      opts.format = argv[i + 1];
      i += 2;
    } else if (a === "--cycles") {
      if (i + 1 >= argv.length) {
        console.error("--cycles requires a value");
        process.exit(2);
      }
      opts.cycles = argv[i + 1];
      i += 2;
    } else if (a === "--init") {
      if (i + 1 >= argv.length) {
        console.error("--init requires a value");
        process.exit(2);
      }
      opts.init = argv[i + 1];
      i += 2;
    } else if (a === "--assert") {
      if (i + 1 >= argv.length) {
        console.error("--assert requires a value");
        process.exit(2);
      }
      opts.assertMode = argv[i + 1];
      i += 2;
    } else if (a === "--steps") {
      if (i + 1 >= argv.length) {
        console.error("--steps requires an integer");
        process.exit(2);
      }
      opts.steps = parseIntOpt("--steps", argv[i + 1]);
      i += 2;
    } else if (a === "--samples") {
      if (i + 1 >= argv.length) {
        console.error("--samples requires an integer");
        process.exit(2);
      }
      opts.samples = parseIntOpt("--samples", argv[i + 1]);
      i += 2;
    } else if (a === "--max-decisions") {
      if (i + 1 >= argv.length) {
        console.error("--max-decisions requires an integer");
        process.exit(2);
      }
      opts.maxDecisions = parseIntOpt("--max-decisions", argv[i + 1]);
      i += 2;
    } else if (a === "--max-nodes") {
      if (i + 1 >= argv.length) {
        console.error("--max-nodes requires an integer");
        process.exit(2);
      }
      opts.maxNodes = parseIntOpt("--max-nodes", argv[i + 1]);
      i += 2;
    } else if (a === "--title") {
      if (i + 1 >= argv.length) {
        console.error("--title requires a value");
        process.exit(2);
      }
      opts.title = argv[i + 1];
      i += 2;
    } else if (a === "--out") {
      if (i + 1 >= argv.length) {
        console.error("--out requires a file path");
        process.exit(2);
      }
      opts.out = argv[i + 1];
      i += 2;
    } else if (a.startsWith("--")) {
      console.error(`Unknown option '${a}'`);
      process.exit(2);
    } else {
      positional.push(a);
      i += 1;
    }
  }
  return { opts, positional };
}

function emitJsonResult(payload, outPath, exclusive, exitCode) {
  const text = JSON.stringify(payload, null, 2) + "\n";
  if (outPath) {
    writeFileOutput(outPath, text, exclusive);
  }
  writeStdoutAndExit(text, exitCode);
}

function emitBinaryTransform(payload, outFile, exclusive) {
  if (!payload.ok) {
    writeStdoutAndExit(JSON.stringify(payload, null, 2) + "\n", 2);
    return;
  }
  const bytes = Buffer.from(payload.output_base64, "base64");
  if (outFile) {
    writeFileOutput(outFile, bytes, exclusive);
    const summary = { ...payload };
    delete summary.output_base64;
    summary.written_to = path.resolve(outFile);
    writeStdoutAndExit(JSON.stringify(summary, null, 2) + "\n", 0);
  } else {
    writeStdoutAndExit(JSON.stringify(payload, null, 2) + "\n", 0);
  }
}

function main() {
  const argv = process.argv.slice(2);
  if (argv.length === 0 || argv[0] === "--help" || argv[0] === "-h") {
    writeStdoutAndExit(HELP_TEXT, 0);
    return;
  }
  const cmd = argv[0];
  const { opts, positional } = parseArgs(argv.slice(1));
  if (opts.help) {
    writeStdoutAndExit(HELP_TEXT, 0);
    return;
  }

  const core = loadCore();

  function getSingleInputPath() {
    if (opts.stdin) {
      return { input: "-", extraPos: positional };
    }
    if (positional.length < 1) {
      console.error(`Command '${cmd}' requires an input file path or --stdin / -`);
      process.exit(2);
    }
    return { input: positional[0], extraPos: positional.slice(1) };
  }

  if (cmd === "inspect") {
    const { input, extraPos } = getSingleInputPath();
    if (extraPos.length > 0) {
      console.error(`Unexpected extra argument '${extraPos[0]}'`);
      process.exit(2);
    }
    const raw = readBinaryInput(input);
    const payload = JSON.parse(core.inspect_aiger_json(raw));
    emitJsonResult(payload, opts.out, opts.exclusive, payload.ok ? 0 : 2);
    return;
  }

  if (cmd === "convert" || cmd === "strash" || cmd === "coi") {
    const { input, extraPos } = getSingleInputPath();
    const dest = opts.out || (extraPos.length >= 1 ? extraPos[0] : null);
    if (extraPos.length > 1) {
      console.error(`Unexpected extra argument '${extraPos[1]}'`);
      process.exit(2);
    }
    const raw = readBinaryInput(input);
    let jsonStr;
    if (cmd === "convert") {
      jsonStr = core.convert_aiger_json(raw, opts.format);
    } else if (cmd === "strash") {
      jsonStr = core.strash_aiger_json(raw, opts.format);
    } else {
      jsonStr = core.coi_aiger_json(raw, opts.format, opts.includeOutputs);
    }
    const payload = JSON.parse(jsonStr);
    emitBinaryTransform(payload, dest, opts.exclusive);
    return;
  }

  if (cmd === "gen") {
    if (positional.length < 1 || positional.length > 2) {
      console.error("Usage: gen [--format aig|aag] [--out <file>] <circuit_name> [output]");
      process.exit(2);
    }
    const name = positional[0];
    const dest = opts.out || (positional.length === 2 ? positional[1] : null);
    const payload = JSON.parse(core.generate_circuit_json(name, opts.format));
    emitBinaryTransform(payload, dest, opts.exclusive);
    return;
  }

  if (cmd === "simulate") {
    const { input, extraPos } = getSingleInputPath();
    if (extraPos.length > 0) {
      console.error(`Unexpected extra argument '${extraPos[0]}'`);
      process.exit(2);
    }
    const raw = readBinaryInput(input);
    const payload = JSON.parse(
      core.simulate_aiger_json(raw, opts.cycles, opts.init)
    );
    emitJsonResult(payload, opts.out, opts.exclusive, payload.ok ? 0 : 2);
    return;
  }

  if (cmd === "cnf") {
    const { input, extraPos } = getSingleInputPath();
    const dest = opts.out || (extraPos.length >= 1 ? extraPos[0] : null);
    if (extraPos.length > 1) {
      console.error(`Unexpected extra argument '${extraPos[1]}'`);
      process.exit(2);
    }
    const raw = readBinaryInput(input);
    const payload = JSON.parse(core.export_cnf_json(raw, opts.assertMode));
    if (!payload.ok) {
      writeStdoutAndExit(JSON.stringify(payload, null, 2) + "\n", 2);
      return;
    }
    if (dest) {
      writeFileOutput(dest, payload.dimacs, opts.exclusive);
      const summary = { ...payload };
      delete summary.dimacs;
      summary.written_to = path.resolve(dest);
      writeStdoutAndExit(JSON.stringify(summary, null, 2) + "\n", 0);
    } else {
      writeStdoutAndExit(JSON.stringify(payload, null, 2) + "\n", 0);
    }
    return;
  }

  if (cmd === "miter") {
    if (positional.length !== 2) {
      console.error("Usage: miter [--max-decisions <n>] [--out <file>] <circuit_a> <circuit_b>");
      process.exit(2);
    }
    const rawA = readBinaryInput(positional[0]);
    const rawB = readBinaryInput(positional[1]);
    const payload = JSON.parse(
      core.miter_equiv_json(rawA, rawB, opts.maxDecisions)
    );
    const code = !payload.ok ? 2 : payload.equivalence.equivalent ? 0 : 3;
    emitJsonResult(payload, opts.out, opts.exclusive, code);
    return;
  }

  if (cmd === "bmc") {
    const { input, extraPos } = getSingleInputPath();
    if (extraPos.length > 0) {
      console.error(`Unexpected extra argument '${extraPos[0]}'`);
      process.exit(2);
    }
    const raw = readBinaryInput(input);
    const payload = JSON.parse(
      core.bmc_check_json(raw, opts.steps, opts.maxDecisions)
    );
    const code = !payload.ok
      ? 2
      : payload.bmc.counterexample_found
      ? 3
      : 0;
    emitJsonResult(payload, opts.out, opts.exclusive, code);
    return;
  }

  if (cmd === "replay") {
    let circuitPath;
    let witnessPath;
    if (opts.stdin) {
      if (positional.length !== 1) {
        console.error("Usage: replay --stdin [--out <file>] <circuit.aig|aag>");
        process.exit(2);
      }
      circuitPath = positional[0];
      witnessPath = "-";
    } else {
      if (positional.length !== 2) {
        console.error("Usage: replay [--out <file>] <circuit.aig|aag> <witness.txt|->");
        process.exit(2);
      }
      circuitPath = positional[0];
      witnessPath = positional[1];
    }
    const rawAig = readBinaryInput(circuitPath);
    const rawWit = readBinaryInput(witnessPath);
    const payload = JSON.parse(core.replay_witness_json(rawAig, rawWit));
    const code = !payload.ok
      ? 2
      : payload.trace.valid_witness
      ? 0
      : 3;
    emitJsonResult(payload, opts.out, opts.exclusive, code);
    return;
  }

  if (cmd === "audit") {
    const { input, extraPos } = getSingleInputPath();
    if (extraPos.length > 0) {
      console.error(`Unexpected extra argument '${extraPos[0]}'`);
      process.exit(2);
    }
    const raw = readBinaryInput(input);
    const payload = JSON.parse(core.audit_aiger_json(raw, opts.samples));
    const code = !payload.ok ? 2 : payload.audit.certified ? 0 : 3;
    emitJsonResult(payload, opts.out, opts.exclusive, code);
    return;
  }

  if (cmd === "diff") {
    if (positional.length !== 2) {
      console.error("Usage: diff [--out <file>] <circuit_a> <circuit_b>");
      process.exit(2);
    }
    const rawA = readBinaryInput(positional[0]);
    const rawB = readBinaryInput(positional[1]);
    const payload = JSON.parse(core.diff_aiger_json(rawA, rawB));
    const code = !payload.ok ? 2 : payload.diff.semantically_equivalent ? 0 : 3;
    emitJsonResult(payload, opts.out, opts.exclusive, code);
    return;
  }

  if (cmd === "render-svg" || cmd === "render-html") {
    const { input, extraPos } = getSingleInputPath();
    const dest = opts.out || (extraPos.length >= 1 ? extraPos[0] : null);
    if (extraPos.length > 1) {
      console.error(`Unexpected extra argument '${extraPos[1]}'`);
      process.exit(2);
    }
    const raw = readBinaryInput(input);
    const outStr =
      cmd === "render-svg"
        ? core.render_svg_from_aiger(raw, opts.title, opts.maxNodes)
        : core.render_html_from_aiger(raw, opts.title, opts.maxNodes);
    const expectedPrefix = cmd === "render-svg" ? "<svg " : "<!DOCTYPE html>";
    if (!outStr.startsWith(expectedPrefix)) {
      writeStdoutAndExit(outStr + "\n", 2);
      return;
    }
    if (dest) {
      writeFileOutput(dest, outStr, opts.exclusive);
      const summary = {
        ok: true,
        schema: "moonbit.aiger.v1",
        format: cmd === "render-svg" ? "svg" : "html",
        bytes: Buffer.byteLength(outStr, "utf8"),
        written_to: path.resolve(dest),
      };
      writeStdoutAndExit(JSON.stringify(summary, null, 2) + "\n", 0);
    } else {
      writeStdoutAndExit(outStr, 0);
    }
    return;
  }

  console.error(`Unknown subcommand '${cmd}'. Run --help for usage.`);
  process.exit(2);
}

main();
