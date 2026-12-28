#!/usr/bin/env python3
"""Subprocess CLI contract test suite for `tools/aiger.cjs` (34 real subprocess contracts)."""

from __future__ import annotations

import json
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "tools" / "aiger.cjs"
EX = ROOT / "examples"


def run_cli(args, *, stdin_bytes: bytes | None = None, cwd: Path | None = None):
    return subprocess.run(
        ["node", str(CLI), *args],
        cwd=str(cwd or ROOT),
        input=stdin_bytes,
        capture_output=True,
        timeout=30,
    )


def main() -> int:
    passed = 0

    def check(label: str, cond: bool, detail: str = "") -> None:
        nonlocal passed
        if not cond:
            raise AssertionError(f"FAIL [{label}]: {detail}")
        passed += 1

    # 1. --help exits 0 and documents schema & exit codes
    r = run_cli(["--help"])
    check("help-exit0", r.returncode == 0 and b"moonbit.aiger.v1" in r.stdout, r.stderr.decode())

    # 2. Unknown subcommand exits 2
    r = run_cli(["bogus-cmd"])
    check("unknown-cmd-exit2", r.returncode == 2, f"rc={r.returncode}")

    # 3. Unknown flag exits 2
    r = run_cli(["inspect", "--nope", str(EX / "half_adder.aig")])
    check("unknown-opt-exit2", r.returncode == 2, f"rc={r.returncode}")

    # 4. Missing file exits 2
    r = run_cli(["inspect", str(EX / "does_not_exist.aig")])
    check("missing-file-exit2", r.returncode == 2, f"rc={r.returncode}")

    # 5. Inspect binary .aig file
    r = run_cli(["inspect", str(EX / "half_adder.aig")])
    j = json.loads(r.stdout.decode("utf-8"))
    check("inspect-aig", r.returncode == 0 and j["ok"] and j["schema"] == "moonbit.aiger.v1" and j["input_format"] == "aig" and j["stats"]["num_ands"] == 3)

    # 6. Inspect ASCII .aag AIGER 1.9 file via --stdin
    aag_bytes = (EX / "traffic_light_19.aag").read_bytes()
    r = run_cli(["inspect", "--stdin"], stdin_bytes=aag_bytes)
    j = json.loads(r.stdout.decode("utf-8"))
    check("inspect-stdin-19", r.returncode == 0 and j["ok"] and j["stats"]["uses_aiger_1_9"] and j["stats"]["num_bad"] == 1 and j["stats"]["num_constraints"] == 1 and j["stats"]["num_justice"] == 1 and j["stats"]["num_fairness"] == 1)

    # 7. Inspect ASCII .aag with UTF-8 BOM + CRLF via '-' stdin
    bom_crlf = b"\xef\xbb\xbf" + aag_bytes.replace(b"\n", b"\r\n")
    r = run_cli(["inspect", "-"], stdin_bytes=bom_crlf)
    j2 = json.loads(r.stdout.decode("utf-8"))
    check("inspect-bom-crlf-invariance", r.returncode == 0 and j2["stats"]["sha256_canonical_aig"] == j["stats"]["sha256_canonical_aig"])

    # 8. Invalid UTF-8 rejected fail-closed with exit 2
    r = run_cli(["inspect", "-"], stdin_bytes=b"aag 1 1 0 0 0\n2\ni0 \xff\n")
    j_err = json.loads(r.stdout.decode("utf-8"))
    check("invalid-utf8-exit2", r.returncode == 2 and j_err["ok"] is False and j_err["schema"] == "moonbit.aiger.v1")

    # 9. Empty stdin exits 2
    r = run_cli(["inspect", "-"], stdin_bytes=b"")
    check("empty-stdin-exit2", r.returncode == 2)

    # 10. Combinational cycle rejected fail-closed with exit 2
    r = run_cli(["inspect", "-"], stdin_bytes=b"aag 2 1 0 1 1\n2\n4\n4 4 2\n")
    j_cyc = json.loads(r.stdout.decode("utf-8"))
    check("cycle-exit2", r.returncode == 2 and j_cyc["ok"] is False)

    # 11. Binary truncated varint rejected fail-closed with exit 2
    r = run_cli(["inspect", "-"], stdin_bytes=b"aig 3 2 0 1 1\n6\n\x80")
    check("truncated-varint-exit2", r.returncode == 2)

    with tempfile.TemporaryDirectory(prefix="aiger-cli-test-") as td:
        tdir = Path(td)

        # 12. Convert .aag -> .aig with --out --exclusive matches reference fixture byte-for-byte
        out_aig = tdir / "tl_out.aig"
        r = run_cli(["convert", "--format", "aig", "--out", str(out_aig), "--exclusive", str(EX / "traffic_light_19.aag")])
        check("convert-aag-to-aig-exclusive", r.returncode == 0 and out_aig.read_bytes() == (EX / "traffic_light_19.aig").read_bytes())

        # 13. --exclusive collision on existing file fails with exit 2 and preserves original bytes
        orig_bytes = out_aig.read_bytes()
        r = run_cli(["convert", "--format", "aig", "--out", str(out_aig), "--exclusive", str(EX / "half_adder.aag")])
        check("exclusive-collision-exit2", r.returncode == 2 and out_aig.read_bytes() == orig_bytes)

        # 14. Convert .aig -> .aag matches reference ASCII fixture
        out_aag = tdir / "tl_out.aag"
        r = run_cli(["convert", "--format", "aag", "--out", str(out_aag), str(EX / "traffic_light_19.aig")])
        check("convert-aig-to-aag", r.returncode == 0 and out_aag.read_bytes() == (EX / "traffic_light_19.aag").read_bytes())

        # 15. Strash reduces redundant gates on synthetic messy .aag
        messy = b"aag 6 2 0 1 3\n2\n4\n12\n8 4 2\n10 2 4\n12 8 10\n"
        out_strash = tdir / "opt.aig"
        r = run_cli(["strash", "--stdin", "--out", str(out_strash)], stdin_bytes=messy)
        js = json.loads(r.stdout.decode("utf-8"))
        check("strash-reduces-ands", r.returncode == 0 and js["before"]["num_ands"] == 3 and js["after"]["num_ands"] == 1 and js["removed_ands"] == 2)

        # 16. COI removes unreachable input and AND gate
        dead_aag = b"aag 4 2 0 1 1\n2\n4\n2\n8 4 2\n"
        out_coi = tdir / "coi.aig"
        r = run_cli(["coi", "--stdin", "--out", str(out_coi)], stdin_bytes=dead_aag)
        jc = json.loads(r.stdout.decode("utf-8"))
        check("coi-prunes-dead", r.returncode == 0 and jc["removed_inputs"] == 1 and jc["removed_ands"] == 1)

        # 17. Simulate exhaustive truth table on half_adder
        r = run_cli(["simulate", str(EX / "half_adder.aig")])
        jsim = json.loads(r.stdout.decode("utf-8"))
        check("simulate-truth-table", r.returncode == 0 and jsim["mode"] == "exhaustive_truth_table" and jsim["num_rows"] == 4 and jsim["rows"] == [[False, False], [True, False], [True, False], [False, True]])

        # 18. Simulate sequential counter3_bad5 hitting bad state at cycle 5
        r = run_cli(["simulate", "--cycles", "1,1,1,1,1,0", str(EX / "counter3_bad5.aag")])
        jseq = json.loads(r.stdout.decode("utf-8"))
        check("simulate-seq-witness", r.returncode == 0 and jseq["trace"]["valid_witness"] is True and jseq["trace"]["first_bad_cycle"] == 5)

        # 19. Export Tseitin DIMACS CNF to file
        out_cnf = tdir / "ha.cnf"
        r = run_cli(["cnf", "--assert", "output0", "--out", str(out_cnf), "--exclusive", str(EX / "half_adder.aig")])
        jcnf = json.loads(r.stdout.decode("utf-8"))
        cnf_txt = out_cnf.read_text(encoding="utf-8")
        check("cnf-export", r.returncode == 0 and jcnf["num_vars"] == 6 and "p cnf 6 " in cnf_txt and "-1 0\n" in cnf_txt)

        # 20. Miter equivalence: adder4_ripple == adder4_cla -> exit 0
        r = run_cli(["miter", str(EX / "adder4_ripple.aig"), str(EX / "adder4_cla.aig")])
        jm = json.loads(r.stdout.decode("utf-8"))
        check("miter-equiv-exit0", r.returncode == 0 and jm["equivalence"]["equivalent"] is True)

        # 21. Miter non-equivalence: adder4_ripple != adder4_buggy -> exit 3 with counterexample
        r = run_cli(["miter", str(EX / "adder4_ripple.aig"), str(EX / "adder4_buggy.aig")])
        jm2 = json.loads(r.stdout.decode("utf-8"))
        check("miter-buggy-exit3", r.returncode == 3 and jm2["equivalence"]["equivalent"] is False and len(jm2["equivalence"]["counterexample_inputs"]) == 9)

        # 22. BMC safe check: traffic_light_19 safe for 8 steps -> exit 0
        r = run_cli(["bmc", "--steps", "8", str(EX / "traffic_light_19.aig")])
        jb = json.loads(r.stdout.decode("utf-8"))
        check("bmc-safe-exit0", r.returncode == 0 and jb["bmc"]["counterexample_found"] is False and jb["bmc"]["safe_up_to"] == 8)

        # 23. BMC counterexample found: counter3_bad5 at step 5 -> exit 3
        r = run_cli(["bmc", "--steps", "6", str(EX / "counter3_bad5.aag")])
        jb2 = json.loads(r.stdout.decode("utf-8"))
        check("bmc-cex-exit3", r.returncode == 3 and jb2["bmc"]["counterexample_found"] is True and jb2["bmc"]["failing_step"] == 5 and jb2["bmc"]["witness_replayed_ok"] is True)

        # 24. Audit certificate pass -> exit 0
        r = run_cli(["audit", "--samples", "32", str(EX / "traffic_light_19.aig")])
        ja = json.loads(r.stdout.decode("utf-8"))
        check("audit-pass-exit0", r.returncode == 0 and ja["audit"]["certified"] is True and ja["audit"]["tseitin_cnf_verified"] is True)

        # 25. Diff equivalent circuits (adder4_ripple vs adder4_cla) -> exit 0
        r = run_cli(["diff", str(EX / "adder4_ripple.aig"), str(EX / "adder4_cla.aig")])
        jd = json.loads(r.stdout.decode("utf-8"))
        check("diff-equiv-exit0", r.returncode == 0 and jd["diff"]["semantically_equivalent"] is True and jd["diff"]["delta_depth"] < 0)

        # 26. Diff non-equivalent circuits (adder4_ripple vs adder4_buggy) -> exit 3
        r = run_cli(["diff", str(EX / "adder4_ripple.aig"), str(EX / "adder4_buggy.aig")])
        jd2 = json.loads(r.stdout.decode("utf-8"))
        check("diff-buggy-exit3", r.returncode == 3 and jd2["diff"]["semantically_equivalent"] is False)

        # 27. Render SVG & offline HTML to path containing spaces & non-ASCII characters from external CWD
        sub_dir = tdir / "测试 dir 01"
        sub_dir.mkdir(parents=True, exist_ok=True)
        svg_path = sub_dir / "dag 视图.svg"
        html_path = sub_dir / "report 报告.html"
        r_svg = run_cli(["render-svg", "--out", str(svg_path), "--exclusive", str(EX / "traffic_light_19.aig")], cwd=sub_dir)
        r_html = run_cli(["render-html", "--out", str(html_path), "--exclusive", str(EX / "traffic_light_19.aig")], cwd=sub_dir)
        svg_txt = svg_path.read_text(encoding="utf-8")
        html_txt = html_path.read_text(encoding="utf-8")
        check("render-svg-nonascii-cwd", r_svg.returncode == 0 and svg_txt.startswith("<svg ") and "</svg>" in svg_txt and "J:ns_liveness" in svg_txt and "F:fair_req_ns" in svg_txt)
        check("render-html-nonascii-cwd", r_html.returncode == 0 and html_txt.startswith("<!DOCTYPE html>") and "CERTIFIED PASS" in html_txt)

        # 29-31. UTF-16 LE BOM & UTF-16 BE BOM encoding invariance + malformed UTF-16 fail-closed exit 2
        aag_text = aag_bytes.decode("utf-8")
        u16le_bytes = aag_text.encode("utf-16-le")
        u16be_bytes = aag_text.encode("utf-16-be")
        r_u16le = run_cli(["inspect", "-"], stdin_bytes=b"\xff\xfe" + u16le_bytes)
        j_u16le = json.loads(r_u16le.stdout.decode("utf-8"))
        check("inspect-utf16le-invariance", r_u16le.returncode == 0 and j_u16le["stats"]["sha256_canonical_aig"] == j["stats"]["sha256_canonical_aig"])

        r_u16be = run_cli(["inspect", "-"], stdin_bytes=b"\xfe\xff" + u16be_bytes)
        j_u16be = json.loads(r_u16be.stdout.decode("utf-8"))
        check("inspect-utf16be-invariance", r_u16be.returncode == 0 and j_u16be["stats"]["sha256_canonical_aig"] == j["stats"]["sha256_canonical_aig"])

        r_u16bad = run_cli(["inspect", "-"], stdin_bytes=b"\xff\xfe\x61\x00\x61")
        check("invalid-utf16-exit2", r_u16bad.returncode == 2)

        # 32. BMC witness_text round-trip via `replay --stdin` -> exit 0
        wit_txt = jb2.get("witness_text")
        check("bmc-emits-witness-and-replay-exit0", isinstance(wit_txt, str) and wit_txt.startswith("1\nb0\n"))
        r_rep = run_cli(["replay", "--stdin", str(EX / "counter3_bad5.aag")], stdin_bytes=wit_txt.encode("utf-8"))
        j_rep = json.loads(r_rep.stdout.decode("utf-8"))
        check("replay-valid-witness-exit0", r_rep.returncode == 0 and j_rep["trace"]["valid_witness"] is True and j_rep["trace"]["first_bad_cycle"] == 5)

        # 33. Replay non-firing witness -> exit 3 (and invalid tag -> exit 2)
        r_rep_bad = run_cli(["replay", "--stdin", str(EX / "counter3_bad5.aag")], stdin_bytes=b"1\nb0\n000\n0\n0\n.\n")
        j_rep_bad = json.loads(r_rep_bad.stdout.decode("utf-8"))
        r_rep_err = run_cli(["replay", "--stdin", str(EX / "counter3_bad5.aag")], stdin_bytes=b"1\nbogus\n000\n0\n.\n")
        check("replay-invalid-exit3-and-syntax-exit2", r_rep_bad.returncode == 3 and j_rep_bad["trace"]["valid_witness"] is False and r_rep_err.returncode == 2)

    print(f"PASS All {passed} Node.js CLI subprocess contracts verified for tools/aiger.cjs!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
