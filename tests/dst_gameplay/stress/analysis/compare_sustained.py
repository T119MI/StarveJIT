"""Compare two three-run, profiler-off 1,504 cohorts after manual scene checks."""

import argparse
import json
import math
import sys
from pathlib import Path
from statistics import median

_DIR = str(Path(__file__).resolve().parent)
if _DIR not in sys.path:
    sys.path.insert(0, _DIR)
from audit import audit
from progress import compare


def read(folder, metric):
    return json.loads((folder / (metric + ".json")).read_text())


def validate(paths, *, stock_before=False):
    if len(paths) != 6 or len({path.resolve() for path in paths}) != 6:
        raise ValueError("Supply six distinct run directories")
    settings = {}
    for index, path in enumerate(paths):
        result = audit(path)
        if result["workload"] != 1504 or result["exclusions"]:
            raise ValueError(f"{path}: expected a valid sustained run, got {result}")
        if (path / "processing.json").exists():
            raise ValueError(f"{path}: profiler active")
        if not (path / "native-log-errors.json").is_file():
            raise ValueError(f"{path}: native log check missing")
        capture = read(path, "capture")
        # Historical v2 runs used ordinary entity retirement and did not
        # record the build. Only compare them to similarly recorded runs.
        current = capture.get("version", 1) >= 3
        fixed = capture.get("fixed_population") if current else False
        if not isinstance(fixed, bool):
            raise ValueError(f"{path}: missing or invalid population setting")
        if fixed != settings.setdefault("fixed_population", fixed):
            raise ValueError(f"{path}: different population settings")
        for side in "sc":
            if any((path / (side + suffix)).exists() for suffix in (".sjprof", "-profile.json")):
                raise ValueError(f"{path}: profiler active")
            runtime = read(path, side + "-runtime")
            build = runtime.get("build")
            if current and not build:
                raise ValueError(f"{path}: missing DST build")
            if build != settings.setdefault("build", build):
                raise ValueError(f"{path}: different DST builds")
            if runtime["mods"] != settings.setdefault((side, "mods"), runtime["mods"]):
                raise ValueError(f"{path}: {side} enabled mods differ")
            stock = stock_before and index < 3
            method = runtime.get("method", {}).get("enabled")
            if stock_before:
                if not current:
                    raise ValueError(f"{path}: stock comparison requires recorded builds")
                if stock:
                    if runtime["vm"] != "Lua 5.1" or runtime["jit"] is not False or method is not None:
                        raise ValueError(f"{path}: {side} expected stock DST before")
                elif not runtime["vm"].startswith("StarveJIT ") or runtime["jit"] is not True:
                    raise ValueError(f"{path}: {side} expected StarveJIT with JIT enabled after")
            signature = (runtime["jit"], method)
            if signature != settings.setdefault((side, stock), signature):
                raise ValueError(f"{path}: {side} JIT settings differ")


def summarize(before, after, *, stock_before=False):
    if len(before) != 3 or len(after) != 3:
        raise ValueError("Each cohort needs three runs")
    paths = before + after
    validate(paths, stock_before=stock_before)
    timing = compare(paths)
    result = {"shared_ticks": timing["ticks"]}
    for metric in ("server-tps", "client-fps", "shared-tick-ms"):
        def values(group):
            if metric == "shared-tick-ms":
                return [timing["elapsed_ms"][str(path)] for path in group]
            return [read(path, metric) for path in group]

        a, b = values(before), values(after)
        if any(not math.isfinite(x) or x <= 0 for x in a + b):
            raise ValueError(f"{metric}: expected positive, finite measurements")
        result[metric] = {
            "before": a, "after": b,
            "before_median": median(a), "after_median": median(b),
            "change_percent": 100 * (median(b) / median(a) - 1),
        }
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, nargs=3, required=True)
    parser.add_argument("--after", type=Path, nargs=3, required=True)
    parser.add_argument("--stock-before", action="store_true",
                        help="Require stock DST on both sides before and StarveJIT with JIT enabled after")
    args = parser.parse_args()
    print(json.dumps(summarize(args.before, args.after, stock_before=args.stock_before), indent=2))
