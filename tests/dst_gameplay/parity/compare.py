"""Compare observable results from isolated Linux DST Master processes."""
import argparse
import json
from pathlib import Path
import re

CASES = ("tag_string", "tag_array", "tag_empty", "tag_metatable",
         "dense", "sparse", "quote", "none", "one_nil")
MODES = {"stock": None, "off": "OFF", "on": "ON", "toggle": "ON", "candidate": "ON"}


def read_run(text, mode):
    builds = re.findall(r"(?m)^(?:\[[0-9:]+\]: )?Version: (\d+)[ \t]*$", text)
    if len(builds) != 1:
        raise ValueError(f"{mode}: expected one game version")
    injections = [s for s in text.splitlines() if s.startswith("[StarveJIT] Injected into")]
    opts = [s for s in text.splitlines() if s.startswith("[StarveJIT] Engine opts")]
    if mode == "stock":
        if injections or opts:
            raise ValueError("stock: unexpected StarveJIT runtime")
    else:
        if len(injections) != 1 or f"(JIT={MODES[mode]})" not in injections[0]:
            raise ValueError(f"{mode}: missing or incorrect JIT marker")
        if len(opts) != 1 or ("luna-thunk-v2" in opts[0].split()) != (mode != "toggle"):
            raise ValueError(f"{mode}: unexpected Luna thunk configuration")

    records = [line.split("SJPARITY|", 1)[1].rstrip("\t")
               for line in text.splitlines() if "SJPARITY|" in line]
    if len(records) != 2 * len(CASES) + 2 or records[0] != "begin" or records[-1] != "end":
        raise ValueError(f"{mode}: missing, duplicated or incomplete batch")
    results = {}
    for expected, row in zip(CASES + CASES[::-1], records[1:-1]):
        name, _, value = row.partition("|")
        if name != expected or not (value == "ok" or value.startswith(("ok|", "error|"))):
            raise ValueError(f"{mode}: invalid row for {expected}")
        if value != results.setdefault(name, value):
            raise ValueError(f"{mode}: order-sensitive result for {name}")
    if mode == "stock" and results["tag_string"] != "ok|true":
        raise ValueError("stock: expected a CLASSIFIED world entity")
    return builds[0], results


def compare(logs):
    if not (MODES.keys() - {"candidate"}) <= logs.keys():
        raise ValueError("missing required run")
    runs = {mode: read_run(text, mode) for mode, text in logs.items()}
    build, stock = runs["stock"]
    if any(b != build for b, _ in runs.values()):
        raise ValueError("mixed DST builds")
    rows = {}
    for case, reference in stock.items():
        values = {mode: results[case] for mode, (_, results) in runs.items()}
        changed = [key for key in ("off", "on") if values[key] != reference]
        rows[case] = {
            "values": values,
            "differs_from_stock": changed,
            "toggle_restores_on": "on" in changed and values["toggle"] == reference,
            "toggle_only_difference": "on" not in changed and values["toggle"] != reference,
        }
    target = "candidate" if "candidate" in runs else "on"
    remaining = [k for k, v in rows.items() if v["values"][target] != stock[k]]
    before = {k for k, v in rows.items() if "on" in v["differs_from_stock"]}
    report = {"build": build, "target": target, "differences": remaining, "cases": rows}
    if target == "candidate":
        report["restored"] = sorted(before - set(remaining))
        report["new"] = sorted(set(remaining) - before)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for mode in MODES:
        parser.add_argument("--" + mode, type=Path, required=mode != "candidate")
    args = parser.parse_args()
    try:
        result = compare({m: path.read_text(encoding="utf8", errors="replace")
                          for m, path in vars(args).items() if path})
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
    print(json.dumps(result, indent=2))
    return int(bool(result["differences"]))


if __name__ == "__main__":
    raise SystemExit(main())
