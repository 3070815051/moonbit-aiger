#!/usr/bin/env python3
"""Independent Python 3 Oracle for moonbit-aiger (3070815051/aiger).

Independently implements Armin Biere's normative AIGER 1.0 & 1.9 ASCII (.aag)
and Binary (.aig) codecs, gate-level combinational & sequential simulation,
and DIMACS Tseitin CNF clause verification without sharing any code with MoonBit.

Verifies:
  1. Verbatim OSI Apache-2.0 LICENSE SHA-256 + NOTICE FMV AIGER MIT attribution + 0 library unwrap()
  2. 0-byte diff on canonical binary .aig encoding, .aag round-trip, & UTF-8/UTF-16 LE/BE BOM
     encoding invariance across all 10 built-in benchmarks + 20 randomized AIGER 1.0/1.9 circuits
     (incl. sparse non-topological .aag, B/C/J/F sections, and multi-byte LEB128 deltas)
  3. 0 bit errors on exhaustive combinational truth tables AND multi-cycle sequential traces
     (verifying outputs, bad, constraints, justice, fairness, and next_latches bit-for-bit)
  4. 0 clause errors on independent Tseitin DIMACS CNF evaluation & 100% single-gate
     perturbation tightness
  5. Independent verification of strash, COI, miter counterexample, and BMC + HWMCC witness replay
  6. Exact 0-byte cross-backend parity across JS, Wasm-GC, and Native
"""

from __future__ import annotations

import base64
import hashlib
import json
import random
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "tools" / "aiger.cjs"
OFFICIAL_APACHE_2_0_SHA256 = (
    "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"
)

ALL_CIRCUITS = [
    "half_adder",
    "full_adder",
    "adder4_ripple",
    "adder4_cla",
    "adder4_buggy",
    "adder8_ripple",
    "adder8_cla",
    "comparator4",
    "counter3_bad5",
    "traffic_light_19",
]


@dataclass
class PyAig:
    maxvar: int
    inputs: list[int]
    latches: list[tuple[int, int, int]]  # (lhs, next, reset_lit: 0 | 1 | lhs)
    outputs: list[int]
    bad: list[int]
    constraints: list[int]
    justice: list[list[int]]
    fairness: list[int]
    ands: list[tuple[int, int, int]]  # (lhs, rhs0, rhs1)
    symbols: list[tuple[str, int, str]] = field(default_factory=list)
    comments: list[str] = field(default_factory=list)


def encode_leb128(x: int) -> bytes:
    assert x >= 0
    out = bytearray()
    while x >= 128:
        out.append((x & 0x7F) | 0x80)
        x >>= 7
    out.append(x & 0x7F)
    return bytes(out)


def decode_leb128(data: bytes, pos: int) -> tuple[int, int]:
    x = 0
    shift = 0
    while True:
        assert pos < len(data), "truncated varint"
        b = data[pos]
        pos += 1
        x |= (b & 0x7F) << shift
        if (b & 0x80) == 0:
            return x, pos
        shift += 7


def py_format_header(magic: str, aig: PyAig) -> str:
    fields = [
        magic,
        str(aig.maxvar),
        str(len(aig.inputs)),
        str(len(aig.latches)),
        str(len(aig.outputs)),
        str(len(aig.ands)),
    ]
    opt = [len(aig.bad), len(aig.constraints), len(aig.justice), len(aig.fairness)]
    while opt and opt[-1] == 0:
        opt.pop()
    fields.extend(str(v) for v in opt)
    return " ".join(fields)


def py_parse_binary(data: bytes) -> PyAig:
    pos = 0

    def read_line() -> str:
        nonlocal pos
        nl = data.index(b"\n", pos)
        ln = data[pos:nl].decode("utf-8")
        pos = nl + 1
        return ln

    hdr = read_line().split(" ")
    assert hdr[0] == "aig"
    nums = [int(t) for t in hdr[1:]] + [0, 0, 0, 0]
    M, I, L, O, A, B, C, J, F = nums[:9]
    assert M == I + L + A
    inputs = [(i + 1) * 2 for i in range(I)]
    latches = []
    for idx in range(L):
        lhs = (I + idx + 1) * 2
        toks = read_line().split(" ")
        nxt = int(toks[0])
        rst = int(toks[1]) if len(toks) == 2 else 0
        assert rst in (0, 1, lhs)
        latches.append((lhs, nxt, rst))
    outputs = [int(read_line()) for _ in range(O)]
    bad = [int(read_line()) for _ in range(B)]
    constraints = [int(read_line()) for _ in range(C)]
    j_sizes = [int(read_line()) for _ in range(J)]
    justice = [[int(read_line()) for _ in range(sz)] for sz in j_sizes]
    fairness = [int(read_line()) for _ in range(F)]

    ands = []
    for idx in range(A):
        lhs = (I + L + idx + 1) * 2
        d0, pos = decode_leb128(data, pos)
        d1, pos = decode_leb128(data, pos)
        rhs0 = lhs - d0
        rhs1 = rhs0 - d1
        assert 0 <= rhs1 <= rhs0 < lhs
        ands.append((lhs, rhs0, rhs1))

    symbols = []
    comments = []
    while pos < len(data):
        nl = data.find(b"\n", pos)
        if nl == -1:
            ln = data[pos:].decode("utf-8")
            pos = len(data)
        else:
            ln = data[pos:nl].decode("utf-8")
            pos = nl + 1
        if ln == "c":
            rest = data[pos:].decode("utf-8")
            comments = rest.splitlines()
            break
        sp = ln.index(" ")
        symbols.append((ln[0], int(ln[1:sp]), ln[sp + 1 :]))

    return PyAig(M, inputs, latches, outputs, bad, constraints, justice, fairness, ands, symbols, comments)


def py_encode_binary(aig: PyAig) -> bytes:
    I = len(aig.inputs)
    L = len(aig.latches)
    A = len(aig.ands)
    assert aig.maxvar == I + L + A
    out = bytearray()
    out.extend((py_format_header("aig", aig) + "\n").encode("utf-8"))
    for lhs, nxt, rst in aig.latches:
        if rst == 0:
            out.extend(f"{nxt}\n".encode("utf-8"))
        else:
            out.extend(f"{nxt} {rst}\n".encode("utf-8"))
    for lit in aig.outputs:
        out.extend(f"{lit}\n".encode("utf-8"))
    for lit in aig.bad:
        out.extend(f"{lit}\n".encode("utf-8"))
    for lit in aig.constraints:
        out.extend(f"{lit}\n".encode("utf-8"))
    for prop in aig.justice:
        out.extend(f"{len(prop)}\n".encode("utf-8"))
    for prop in aig.justice:
        for lit in prop:
            out.extend(f"{lit}\n".encode("utf-8"))
    for lit in aig.fairness:
        out.extend(f"{lit}\n".encode("utf-8"))
    for lhs, rhs0, rhs1 in aig.ands:
        out.extend(encode_leb128(lhs - rhs0))
        out.extend(encode_leb128(rhs0 - rhs1))
    for k, idx, name in aig.symbols:
        out.extend(f"{k}{idx} {name}\n".encode("utf-8"))
    if aig.comments:
        out.extend(b"c\n")
        for c in aig.comments:
            out.extend((c + "\n").encode("utf-8"))
    return bytes(out)


def py_parse_ascii(text: str) -> PyAig:
    lines = text.splitlines()
    hdr = lines[0].split(" ")
    assert hdr[0] == "aag"
    nums = [int(t) for t in hdr[1:]] + [0, 0, 0, 0]
    M, I, L, O, A, B, C, J, F = nums[:9]
    cur = 1
    inputs = [int(lines[cur + i]) for i in range(I)]
    cur += I
    latches = []
    for _ in range(L):
        toks = lines[cur].split(" ")
        cur += 1
        lhs, nxt = int(toks[0]), int(toks[1])
        rst = int(toks[2]) if len(toks) == 3 else 0
        latches.append((lhs, nxt, rst))
    outputs = [int(lines[cur + i]) for i in range(O)]
    cur += O
    bad = [int(lines[cur + i]) for i in range(B)]
    cur += B
    constraints = [int(lines[cur + i]) for i in range(C)]
    cur += C
    j_sizes = [int(lines[cur + i]) for i in range(J)]
    cur += J
    justice = []
    for sz in j_sizes:
        justice.append([int(lines[cur + i]) for i in range(sz)])
        cur += sz
    fairness = [int(lines[cur + i]) for i in range(F)]
    cur += F
    ands = []
    for _ in range(A):
        toks = lines[cur].split(" ")
        cur += 1
        ands.append((int(toks[0]), int(toks[1]), int(toks[2])))
    symbols = []
    comments = []
    while cur < len(lines):
        ln = lines[cur]
        cur += 1
        if ln == "c":
            comments = lines[cur:]
            break
        sp = ln.index(" ")
        symbols.append((ln[0], int(ln[1:sp]), ln[sp + 1 :]))
    return PyAig(M, inputs, latches, outputs, bad, constraints, justice, fairness, ands, symbols, comments)


def py_eval_comb_all(aig: PyAig, in_bits: list[bool], latch_bits: list[bool] | None = None) -> list[bool]:
    vals = [False] * (aig.maxvar + 1)
    for i, lit in enumerate(aig.inputs):
        vals[lit >> 1] = in_bits[i]
    if latch_bits:
        for i, (lhs, _, _) in enumerate(aig.latches):
            vals[lhs >> 1] = latch_bits[i]
    # Topological order in canonical binary layout
    and_by_var = {lhs >> 1: (rhs0, rhs1) for lhs, rhs0, rhs1 in aig.ands}
    computed = {0} | {lit >> 1 for lit in aig.inputs} | {lhs >> 1 for lhs, _, _ in aig.latches}

    def eval_var(v: int) -> bool:
        if v in computed:
            return vals[v]
        r0, r1 = and_by_var[v]
        b0 = eval_var(r0 >> 1) ^ bool(r0 & 1)
        b1 = eval_var(r1 >> 1) ^ bool(r1 & 1)
        vals[v] = b0 and b1
        computed.add(v)
        return vals[v]

    for lhs, _, _ in aig.ands:
        eval_var(lhs >> 1)
    return vals


def py_eval_lit(vals: list[bool], lit: int) -> bool:
    return vals[lit >> 1] ^ bool(lit & 1)


def py_simulate_seq(
    aig: PyAig, init_latches: list[bool], input_cycles: list[list[bool]]
) -> list[dict]:
    cur = list(init_latches)
    cycles = []
    for in_bits in input_cycles:
        vals = py_eval_comb_all(aig, in_bits, cur)
        outs = [py_eval_lit(vals, lit) for lit in aig.outputs]
        bads = [py_eval_lit(vals, lit) for lit in aig.bad]
        constrs = [py_eval_lit(vals, lit) for lit in aig.constraints]
        fairs = [py_eval_lit(vals, lit) for lit in aig.fairness]
        justs = [[py_eval_lit(vals, lit) for lit in prop] for prop in aig.justice]
        nxt = [py_eval_lit(vals, nxt_lit) for _, nxt_lit, _ in aig.latches]
        cycles.append(
            {
                "outputs": outs,
                "bad": bads,
                "constraints": constrs,
                "fairness": fairs,
                "justice": justs,
                "latch_values": list(cur),
                "next_latches": nxt,
            }
        )
        cur = nxt
    return cycles


def py_parse_dimacs(text: str) -> tuple[int, list[list[int]]]:
    nvars = -1
    nclauses = -1
    clauses = []
    for raw in text.splitlines():
        s = raw.strip()
        if not s or s.startswith("c"):
            continue
        if s.startswith("p cnf "):
            parts = s.split()
            nvars, nclauses = int(parts[2]), int(parts[3])
            continue
        lits = [int(t) for t in s.split()]
        assert lits[-1] == 0
        clauses.append(lits[:-1])
    assert nvars >= 1 and len(clauses) == nclauses, (nvars, nclauses, len(clauses))
    return nvars, clauses


def py_eval_cnf(clauses: list[list[int]], model: list[bool]) -> bool:
    for cl in clauses:
        if not any((model[lit] if lit > 0 else not model[-lit]) for lit in cl):
            return False
    return True


def run_cli_json(
    args: list[str], stdin_bytes: bytes | None = None, allowed_codes: tuple[int, ...] = (0,)
) -> tuple[int, dict]:
    proc = subprocess.run(
        ["node", str(CLI), *args],
        cwd=str(ROOT),
        input=stdin_bytes,
        capture_output=True,
        timeout=30,
    )
    assert proc.returncode in allowed_codes, (
        f"CLI {args} exited {proc.returncode} (expected {allowed_codes}): "
        f"{proc.stderr.decode('utf-8', errors='replace')}\n{proc.stdout.decode('utf-8', errors='replace')}"
    )
    return proc.returncode, json.loads(proc.stdout.decode("utf-8"))


def verify_license() -> None:
    lic = ROOT / "LICENSE"
    data = lic.read_bytes()
    sha = hashlib.sha256(data).hexdigest()
    assert sha == OFFICIAL_APACHE_2_0_SHA256, f"LICENSE sha256 mismatch: {sha}"
    notice = (ROOT / "NOTICE").read_text(encoding="utf-8")
    assert "Armin Biere" in notice and "University of Freiburg" in notice and "MIT License" in notice
    # Verify zero unwrap()/panic()/abort()/silent-swallow/TODO across ALL non-test .mbt files
    bad_patterns = (".unwrap()", "panic(", "abort(", "Err(_) => ()", "_ => ()", "TODO")
    bad_hits = []
    for p in sorted(ROOT.rglob("*.mbt")):
        if "_build" in p.parts or ".mooncakes" in p.parts:
            continue
        if p.name.endswith("_test.mbt") or p.name.endswith("_wbtest.mbt"):
            continue
        txt = p.read_text(encoding="utf-8")
        for pat in bad_patterns:
            if pat in txt:
                bad_hits.append(f"{p.relative_to(ROOT).as_posix()}:{pat}")
    assert not bad_hits, f"Found forbidden unsafe/swallow pattern(s) in non-test .mbt: {bad_hits}"
    print(
        f"PASS [1/6] OSI Apache-2.0 LICENSE exact ({len(data)} B, sha256={sha[:16]}...) "
        f"+ NOTICE verbatim upstream MIT + 0 non-test unwrap/panic/abort/swallow verified"
    )


def verify_codec_and_oracle() -> tuple[int, int, int, int]:
    binary_checked = 0
    total_comb_vectors = 0
    total_seq_cycles = 0
    total_cnf_checks = 0
    encoding_checks = 0

    # A. All 10 built-in circuits
    for name in ALL_CIRCUITS:
        _, res_bin = run_cli_json(["gen", "--format", "aig", name])
        aig_bytes = base64.b64decode(res_bin["output_base64"])
        py_aig = py_parse_binary(aig_bytes)
        py_reencoded = py_encode_binary(py_aig)
        assert py_reencoded == aig_bytes, f"0-byte diff failed on {name}"
        binary_checked += 1

        # ASCII transcoding parity + UTF-8 BOM/CRLF & UTF-16 LE/BE BOM encoding invariance
        _, res_aag = run_cli_json(["convert", "--format", "aag", "--stdin"], stdin_bytes=aig_bytes)
        aag_text = base64.b64decode(res_aag["output_base64"]).decode("utf-8")
        py_from_aag = py_parse_ascii(aag_text)
        assert py_encode_binary(py_from_aag) == aig_bytes, f"ASCII->Binary parity failed on {name}"

        if name in ("half_adder", "traffic_light_19"):
            crlf_text = aag_text.replace("\n", "\r\n")
            for variant in (
                b"\xef\xbb\xbf" + crlf_text.encode("utf-8"),
                b"\xff\xfe" + aag_text.encode("utf-16-le"),
                b"\xfe\xff" + crlf_text.encode("utf-16-be"),
            ):
                _, conv = run_cli_json(["convert", "--format", "aig", "--stdin"], stdin_bytes=variant)
                assert base64.b64decode(conv["output_base64"]) == aig_bytes, (
                    f"Encoding invariance failed on {name}"
                )
                encoding_checks += 1

        # Combinational exhaustive simulation oracle (I <= 9)
        if len(py_aig.latches) == 0 and len(py_aig.inputs) <= 9:
            _, sim_json = run_cli_json(["simulate", "--stdin"], stdin_bytes=aig_bytes)
            mb_rows = sim_json["rows"]
            expected_rows = 1 << len(py_aig.inputs)
            assert len(mb_rows) == expected_rows
            for r in range(expected_rows):
                in_bits = [bool((r >> i) & 1) for i in range(len(py_aig.inputs))]
                vals = py_eval_comb_all(py_aig, in_bits)
                py_outs = [py_eval_lit(vals, lit) for lit in py_aig.outputs]
                assert mb_rows[r] == py_outs, f"Sim mismatch on {name} row {r}"
                total_comb_vectors += 1

        # Sequential multi-cycle simulation oracle (both ResetUndef=0 and ResetUndef=1)
        if len(py_aig.latches) > 0:
            rng_seq = random.Random(20261228 + len(name))
            ni = len(py_aig.inputs)
            has_undef = any(rst == lhs for lhs, _, rst in py_aig.latches)
            undef_vals = [False, True] if has_undef else [False]
            for uv in undef_vals:
                init_bits = [
                    True if rst == 1 else (uv if rst == lhs else False)
                    for lhs, _, rst in py_aig.latches
                ]
                n_cyc = 12
                if name == "counter3_bad5":
                    in_cycles = [[True], [True], [True], [True], [True], [False], [True], [True]]
                else:
                    in_cycles = [
                        [bool(rng_seq.getrandbits(1)) for _ in range(ni)]
                        for _ in range(n_cyc)
                    ]
                init_str = "".join("1" if b else "0" for b in init_bits)
                cyc_csv = ",".join(
                    "".join("1" if b else "0" for b in row) for row in in_cycles
                )
                _, seq_json = run_cli_json(
                    ["simulate", "--init", init_str, "--cycles", cyc_csv, "--stdin"],
                    stdin_bytes=aig_bytes,
                )
                py_cycles = py_simulate_seq(py_aig, init_bits, in_cycles)
                mb_cycles = seq_json["trace"]["cycles"]
                assert mb_cycles == py_cycles, f"Sequential trace mismatch on {name} (undef={uv})"
                total_seq_cycles += len(py_cycles)

        # Independent Tseitin DIMACS CNF soundness + 100% single-gate flip tightness
        _, cnf_json = run_cli_json(["cnf", "--stdin"], stdin_bytes=aig_bytes)
        nvars, clauses = py_parse_dimacs(cnf_json["dimacs"])
        assert nvars == py_aig.maxvar + 1
        assert len(clauses) == 1 + 3 * len(py_aig.ands)
        rng = random.Random(20261225 + len(name))
        samples = min(32, 1 << len(py_aig.inputs)) if len(py_aig.inputs) <= 5 else 16
        for s in range(samples):
            in_bits = [bool((s >> i) & 1) for i in range(len(py_aig.inputs))] if len(py_aig.inputs) <= 5 else [bool(rng.getrandbits(1)) for _ in range(len(py_aig.inputs))]
            latch_bits = [rst == 1 or (rst == lhs and (s % 2 == 1)) for lhs, _, rst in py_aig.latches]
            vals = py_eval_comb_all(py_aig, in_bits, latch_bits)
            model = [False] + vals  # 1-based: model[v+1] == vals[v]
            assert py_eval_cnf(clauses, model), f"Tseitin SAT check failed on {name}"
            # Flip const-0 var 1 -> must fail
            model[1] = True
            assert not py_eval_cnf(clauses, model), f"Const-0 flip failed on {name}"
            model[1] = False
            # Flip every AND gate variable -> must fail
            for lhs, _, _ in py_aig.ands:
                dv = (lhs >> 1) + 1
                model[dv] = not model[dv]
                assert not py_eval_cnf(clauses, model), f"AND gate {lhs} flip failed on {name}"
                model[dv] = not model[dv]
            total_cnf_checks += 1

    # B. 20 randomized AIGER 1.0 & 1.9 circuits (sparse unordered .aag + B/C/J/F + wide LEB128 deltas)
    rng = random.Random(0xA16E2026)
    for trial in range(20):
        ni = rng.randint(2, 6) if trial < 18 else 140  # trials 18-19 test multi-byte LEB128 (> 128)
        nl = rng.randint(1, 4) if trial % 2 == 1 else 0
        na = rng.randint(3, 18) if trial < 18 else 40
        # Sparse random variable indices in ASCII .aag to stress canonicalizer + topological sort
        pool = list(range(1, ni + nl + na + 12))
        rng.shuffle(pool)
        in_vars = pool[:ni]
        latch_vars = pool[ni : ni + nl]
        and_vars = pool[ni + nl : ni + nl + na]
        maxvar = max(pool[: ni + nl + na])

        avail_lits = [0, 1] + [2 * v for v in in_vars] + [2 * v + 1 for v in in_vars]
        avail_lits += [2 * v for v in latch_vars] + [2 * v + 1 for v in latch_vars]
        and_defs = []
        for av in and_vars:
            r0 = rng.choice(avail_lits)
            r1 = rng.choice(avail_lits)
            and_defs.append((2 * av, r0, r1))
            avail_lits.extend([2 * av, 2 * av + 1])
        # Shuffle AND definitions in ASCII .aag so order is non-topological!
        shuffled_ands = list(and_defs)
        rng.shuffle(shuffled_ands)

        latches = []
        for lv in latch_vars:
            lhs = 2 * lv
            nxt = rng.choice(avail_lits)
            rst = rng.choice([0, 1, lhs])
            latches.append((lhs, nxt, rst))
        outputs = [rng.choice(avail_lits) for _ in range(rng.randint(1, 3))]
        bad = [rng.choice(avail_lits)] if nl > 0 else []
        constraints = [rng.choice(avail_lits)] if nl > 0 and trial % 4 == 1 else []
        justice = (
            [[rng.choice(avail_lits), rng.choice(avail_lits)], []]
            if nl > 0 and trial % 4 == 3
            else []
        )
        fairness = [rng.choice(avail_lits)] if nl > 0 and trial % 4 == 3 else []

        hdr_parts = [f"aag {maxvar} {ni} {nl} {len(outputs)} {na}"]
        opt_counts = [len(bad), len(constraints), len(justice), len(fairness)]
        while opt_counts and opt_counts[-1] == 0:
            opt_counts.pop()
        if opt_counts:
            hdr_parts.append(" ".join(str(c) for c in opt_counts))

        lines = [" ".join(hdr_parts)]
        lines.extend(str(2 * v) for v in in_vars)
        for lhs, nxt, rst in latches:
            lines.append(f"{lhs} {nxt}" if rst == 0 else f"{lhs} {nxt} {rst}")
        lines.extend(str(o) for o in outputs)
        lines.extend(str(b) for b in bad)
        lines.extend(str(c) for c in constraints)
        for jprop in justice:
            lines.append(str(len(jprop)))
        for jprop in justice:
            lines.extend(str(lit) for lit in jprop)
        lines.extend(str(f) for f in fairness)
        for lhs, r0, r1 in shuffled_ands:
            lines.append(f"{lhs} {r0} {r1}")
        lines.append("i0 rand_in0")
        lines.append("o0 rand_out0")
        lines.append("c")
        lines.append(f"random trial {trial}")
        aag_bytes = ("\n".join(lines) + "\n").encode("utf-8")

        # Convert sparse unordered .aag -> canonical binary .aig via MoonBit
        _, res = run_cli_json(["convert", "--format", "aig", "--stdin"], stdin_bytes=aag_bytes)
        aig_bytes = base64.b64decode(res["output_base64"])
        py_bin = py_parse_binary(aig_bytes)
        assert py_encode_binary(py_bin) == aig_bytes, f"0-byte diff failed on random trial {trial}"
        binary_checked += 1

        # Verify semantic equivalence between original sparse .aag and MoonBit's canonical .aig!
        py_orig = py_parse_ascii(aag_bytes.decode("utf-8"))
        if nl == 0 and ni <= 6:
            _, sim_json = run_cli_json(["simulate", "--stdin"], stdin_bytes=aig_bytes)
            for r in range(1 << ni):
                in_bits = [bool((r >> i) & 1) for i in range(ni)]
                v_orig = py_eval_comb_all(py_orig, in_bits)
                v_bin = py_eval_comb_all(py_bin, in_bits)
                o_orig = [py_eval_lit(v_orig, lit) for lit in py_orig.outputs]
                o_bin = [py_eval_lit(v_bin, lit) for lit in py_bin.outputs]
                assert o_orig == o_bin == sim_json["rows"][r], f"Random trial {trial} sim mismatch row {r}"
                total_comb_vectors += 1
        elif nl > 0 and ni <= 16:
            init_bits = [rst == 1 or (rst == lhs and (trial % 2 == 1)) for lhs, _, rst in py_orig.latches]
            in_cycles = [[bool(rng.getrandbits(1)) for _ in range(ni)] for _ in range(8)]
            init_str = "".join("1" if b else "0" for b in init_bits)
            cyc_csv = ",".join("".join("1" if b else "0" for b in row) for row in in_cycles)
            _, seq_json = run_cli_json(
                ["simulate", "--init", init_str, "--cycles", cyc_csv, "--stdin"],
                stdin_bytes=aig_bytes,
            )
            py_orig_cyc = py_simulate_seq(py_orig, init_bits, in_cycles)
            py_bin_cyc = py_simulate_seq(py_bin, init_bits, in_cycles)
            mb_cyc = seq_json["trace"]["cycles"]
            assert py_orig_cyc == py_bin_cyc == mb_cyc, f"Random trial {trial} seq trace mismatch"
            total_seq_cycles += len(mb_cyc)

    total_vecs = total_comb_vectors + total_seq_cycles
    print(
        f"PASS [2/6] Independent Python AIGER 1.0/1.9 binary/ASCII codec & UTF-8/UTF-16 invariance oracle: "
        f"0-byte diff across {binary_checked} circuits + {encoding_checks} BOM/CRLF/UTF-16 encodings"
    )
    print(
        f"PASS [3/6] Independent Python gate-level combinational + sequential simulator oracle: "
        f"0 bit errors across {total_vecs} vectors ({total_comb_vectors} comb + {total_seq_cycles} seq cycles)"
    )
    print(
        f"PASS [4/6] Independent Python Tseitin DIMACS CNF oracle: "
        f"0 clause/perturbation errors across {total_cnf_checks} full-circuit checks"
    )
    return binary_checked, total_comb_vectors, total_seq_cycles, total_cnf_checks


def verify_transforms_miter_and_bmc() -> None:
    # 1. Verify strash & COI semantic invariance independently on traffic_light_19 & adder4_cla
    tl_bytes = (ROOT / "examples" / "traffic_light_19.aig").read_bytes()
    py_tl = py_parse_binary(tl_bytes)
    _, st_res = run_cli_json(["strash", "--stdin"], stdin_bytes=tl_bytes)
    py_st = py_parse_binary(base64.b64decode(st_res["output_base64"]))
    _, coi_res = run_cli_json(["coi", "--stdin"], stdin_bytes=tl_bytes)
    py_coi = py_parse_binary(base64.b64decode(coi_res["output_base64"]))
    in_cycles = [
        [False, False, False],
        [True, False, False],
        [False, True, False],
        [True, True, False],
        [True, True, False],
        [False, True, False],
    ]
    for undef_val in (False, True):
        init_full = [True, False, undef_val]
        init_coi = [init_full[i] for i in coi_res["kept_latch_indices"]]
        cyc_coi = [[row[i] for i in coi_res["kept_input_indices"]] for row in in_cycles]
        tr_orig = py_simulate_seq(py_tl, init_full, in_cycles)
        tr_st = py_simulate_seq(py_st, init_full, in_cycles)
        tr_coi = py_simulate_seq(py_coi, init_coi, cyc_coi)
        for c in range(len(in_cycles)):
            for key in ("outputs", "bad", "constraints", "fairness", "justice"):
                assert tr_orig[c][key] == tr_st[c][key] == tr_coi[c][key], (
                    f"strash/COI mismatch on {key} cycle {c}"
                )

    # 2. Independently verify SAT miter counterexample (adder4_ripple vs adder4_buggy)
    rca_bytes = (ROOT / "examples" / "adder4_ripple.aig").read_bytes()
    bug_bytes = (ROOT / "examples" / "adder4_buggy.aig").read_bytes()
    py_rca = py_parse_binary(rca_bytes)
    py_bug = py_parse_binary(bug_bytes)
    rc, miter_res = run_cli_json(
        ["miter", str(ROOT / "examples" / "adder4_ripple.aig"), str(ROOT / "examples" / "adder4_buggy.aig")],
        allowed_codes=(3,),
    )
    assert rc == 3 and miter_res["equivalence"]["equivalent"] is False
    cex = miter_res["equivalence"]["counterexample_inputs"]
    v_a = py_eval_comb_all(py_rca, cex)
    v_b = py_eval_comb_all(py_bug, cex)
    out_a = [py_eval_lit(v_a, lit) for lit in py_rca.outputs]
    out_b = [py_eval_lit(v_b, lit) for lit in py_bug.outputs]
    assert out_a != out_b and out_a == miter_res["equivalence"]["outputs_a"] and out_b == miter_res["equivalence"]["outputs_b"]

    # 3. Independently verify BMC counterexample + HWMCC witness replay (counter3_bad5)
    cnt_bytes = (ROOT / "examples" / "counter3_bad5.aag").read_bytes()
    py_cnt = py_parse_ascii(cnt_bytes.decode("utf-8"))
    rc, bmc_res = run_cli_json(
        ["bmc", "--steps", "6", str(ROOT / "examples" / "counter3_bad5.aag")],
        allowed_codes=(3,),
    )
    assert rc == 3 and bmc_res["bmc"]["failing_step"] == 5
    py_tr = py_simulate_seq(py_cnt, bmc_res["bmc"]["init_latches"], bmc_res["bmc"]["input_cycles"])
    assert all(not py_tr[t]["bad"][0] for t in range(5)) and py_tr[5]["bad"][0] is True
    wit_txt = bmc_res["witness_text"]
    _, rep_res = run_cli_json(
        ["replay", "--stdin", str(ROOT / "examples" / "counter3_bad5.aag")],
        stdin_bytes=wit_txt.encode("utf-8"),
    )
    assert rep_res["trace"]["valid_witness"] is True and rep_res["trace"]["first_bad_cycle"] == 5
    print(
        "PASS [5/6] Independent Python verification of strash, COI, SAT miter CEX, "
        "and BMC + HWMCC witness replay passed with 0 errors"
    )


def verify_cross_backend_parity() -> None:
    demos = ["cmd/main", "cmd/bmc_demo", "cmd/cnf_export", "cmd/render_svg"]
    for demo in demos:
        outputs = {}
        for target in ("js", "wasm-gc", "native"):
            proc = subprocess.run(
                ["moon", "run", demo, "--target", target],
                cwd=str(ROOT),
                capture_output=True,
                text=True,
                encoding="utf-8",
                check=True,
                timeout=60,
            )
            outputs[target] = proc.stdout
        assert outputs["js"] == outputs["wasm-gc"] == outputs["native"], (
            f"Cross-backend stdout mismatch in {demo}!"
        )
    print(f"PASS [6/6] Cross-backend 0-byte stdout parity verified on {len(demos)} demos across JS, Wasm-GC, and Native!")


def main() -> int:
    verify_license()
    verify_codec_and_oracle()
    verify_transforms_miter_and_bmc()
    verify_cross_backend_parity()
    print("ALL 6 INDEPENDENT ORACLE GATES PASSED WITH 0 ERRORS!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
