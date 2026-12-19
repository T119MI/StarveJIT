#!/usr/bin/env python3
"""Compare stock with same-build, same-platform DST differential parity recordings."""

from __future__ import annotations

import argparse
from collections import Counter
import json
from pathlib import Path
from typing import Dict, Iterator, Tuple


def load(path: Path) -> Dict:
    with path.open(encoding="utf-8") as stream:
        result = json.load(stream)
    if not isinstance(result, dict) or result.get("mode") not in ("stock", "jit", "interpreter"):
        raise ValueError(f"{path} is not a single DST recording")
    rows = result.get("rows")
    if not rows or not isinstance(rows, dict):
        raise ValueError(f"{path} has no observations")
    if not all(isinstance(v, str) for v in rows.values()):
        raise ValueError(f"{path} includes a non-string observation")
    failed = [k for k, v in rows.items() if v.startswith("UNEXPECTED")]
    if failed:
        raise ValueError(f"{path} includes failed setup or probe sections {failed}")
    return result


def compare(reference: Dict, observed: Dict) -> Iterator[Tuple[str, object, object]]:
    for k in ("build", "os", "exe_sha256", "scripts_sha256", "suite_sha256"):
        if not reference.get(k) or reference[k] != observed.get(k):
            raise ValueError(f"Incompatible input {k}: {reference.get(k)!r} != {observed.get(k)!r}")
    a, b = reference["rows"], observed["rows"]
    for key in sorted(set(a) | set(b)):
        if a.get(key) != b.get(key):
            yield key, a.get(key), b.get(key)
    for k in ("stale_refs", "dup_nv", "anim_miss", "hex_grid"):
        if k in reference or k in observed:
            if reference.get(k) != observed.get(k):
                yield "diagnostic/" + k, reference.get(k), observed.get(k)


def changes(before: set[str], after: set[str]) -> dict[str, list[str]]:
    """Compare the keys differing from the same stock recording in two runs."""
    return {
        "restored": sorted(before - after),
        "still_different": sorted(before & after),
        "new": sorted(after - before),
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("stock", type=Path)
    ap.add_argument("samples", type=Path, nargs="+")
    ap.add_argument("--baseline", type=Path,
                    help="Classify changes from a previous run of the same runtime mode")
    ap.add_argument("--details", action="store_true")
    args = ap.parse_args(argv)
    ref = load(args.stock)
    if ref.get("mode") != "stock":
        ap.error("The first result must be stock")
    baseline = load(args.baseline) if args.baseline else None
    if baseline is not None:
        if baseline["mode"] == "stock":
            ap.error("--baseline must be a JIT or interpreter recording")
        before = {k for k, _, _ in compare(ref, baseline)}
    rc = 0
    for p in args.samples:
        sample = load(p)
        if baseline is not None and sample["mode"] != baseline["mode"]:
            ap.error(f"{p} and --baseline must use the same runtime mode")
        delta = list(compare(ref, sample))
        groups = dict(Counter(k.split("/")[0] for k, _, _ in delta))
        print(p.name, "matched inputs", len(ref["rows"]), "differences", len(delta), groups)
        if baseline is not None:
            print(json.dumps(changes(before, {k for k, _, _ in delta})))
        if delta:
            rc = 1
        if args.details:
            for k, left, right in delta:
                print(k, "stock", repr(left), "observed", repr(right))
    return rc


if __name__ == "__main__":
    raise SystemExit(main())
