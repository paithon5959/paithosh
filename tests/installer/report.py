#!/usr/bin/env python3
"""Aggregates clean-container installer test results into summary.json and a terminal table."""

import json
import sys
from pathlib import Path


def load_json(p: Path):
    if not p.exists():
        return {}
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except Exception:
        return {}


def main():
    if len(sys.argv) < 2:
        print("Usage: report.py <run_dir>", file=sys.stderr)
        sys.exit(2)

    run_dir = Path(sys.argv[1])
    cells = []
    any_fail = False

    for cell_dir in sorted(p for p in run_dir.iterdir() if p.is_dir() and not p.name.startswith(".")):
        meta = load_json(cell_dir / "cell-meta.json")
        s1 = load_json(cell_dir / "stage1.json")
        s3 = load_json(cell_dir / "stage3.json")
        s4 = load_json(cell_dir / "stage4.json")

        distro = meta.get("distro") or s1.get("distro") or cell_dir.name
        wm = meta.get("wm") or s1.get("wm") or "?"
        elapsed = meta.get("elapsed_sec", 0)
        strict = s3.get("strict", distro in ("fedora", "arch-aur"))

        s3_status = s3.get("status", "fail")
        s4_status = s4.get("status", "fail")

        if strict:
            overall = "PASS" if (meta.get("install_rc") == 0 and s3_status == "pass" and s4_status in ("pass", "skipped", "interactive")) else "FAIL"
        else:
            if s3_status == "pass" and s4_status in ("pass", "skipped", "interactive"):
                overall = "PASS"
            elif s3_status == "compat_partial":
                overall = "COMPAT_PARTIAL"
            else:
                overall = "FAIL"

        if overall == "FAIL":
            any_fail = True

        missing_core = [m["id"] for m in s3.get("audit_summary", {}).get("missing_core", [])]
        cell_report = {
            "cell": cell_dir.name,
            "distro": distro,
            "wm": wm,
            "overall": overall,
            "elapsed_sec": elapsed,
            "install_rc": meta.get("install_rc"),
            "stage3_status": s3_status,
            "stage4_status": s4_status,
            "missing_core": missing_core,
            "failures": s3.get("failures", []),
            "stage4_reason": s4.get("reason", ""),
            "logs": {
                "install": str(cell_dir / "install.log"),
                "quickshell": str(cell_dir / "quickshell-smoke.log"),
                "wm": str(cell_dir / "wm-smoke.log"),
            },
        }
        (cell_dir / "report.json").write_text(json.dumps(cell_report, indent=2) + "\n", encoding="utf-8")
        cells.append(cell_report)

    summary = {"run_dir": str(run_dir), "overall": "FAIL" if any_fail else "PASS", "cells": cells}
    (run_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    print("==================================================================")
    print("  Paithosh Clean-Slate Installer Test Summary")
    print("==================================================================")
    print(f"  {'CELL':<18} {'RESULT':<15} {'STAGE3':<14} {'STAGE4':<10} {'TIME':>6}  NOTES")
    print("  " + "-" * 64)
    for c in cells:
        notes = ""
        if c["missing_core"]:
            notes = f"missing core: {', '.join(c['missing_core'][:4])}" + ("..." if len(c["missing_core"]) > 4 else "")
        elif c["failures"]:
            notes = c["failures"][0]
        elif c["stage4_reason"] and c["stage4_reason"] != "ok":
            notes = c["stage4_reason"]
        print(f"  {c['cell']:<18} {c['overall']:<15} {c['stage3_status']:<14} {c['stage4_status']:<10} {c['elapsed_sec']:>5}s  {notes}")
    print("==================================================================")
    print(f"  Summary JSON : {run_dir / 'summary.json'}")
    print("==================================================================")

    sys.exit(1 if any_fail else 0)


if __name__ == "__main__":
    main()
