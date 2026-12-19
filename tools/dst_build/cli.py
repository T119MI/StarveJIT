#!/usr/bin/env python3
"""CLI for DST multi-build codegen, drift verification, full binary verification & build comparison."""

from __future__ import annotations

import argparse
import json
import pathlib
import subprocess
import sys

if __package__ in (None, ""):
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2]))

from tools.dst_build.codegen import (
    check_active_build_drift,
    generate_profiles,
    write_generated,
)
from tools.dst_build.compare_builds import compare_build_bundles
from tools.dst_build.schema import (
    DEFAULT_REPO,
    discover_binary_triple,
    get_active_build_id,
    get_supported_build_ids,
    load_active_build,
    load_build,
)
from tools.dst_build.verify_all import run_full_build_verification, verify_runtime_profiles


def verify_matrix(repo: pathlib.Path, args: argparse.Namespace) -> int:
    """Check every shipped profile against its own immutable binary set."""
    results = {}
    for bid in get_supported_build_ids(repo):
        root = args.dst_dir.resolve() / bid
        print(f"=== DST {bid} ===", flush=True)
        ok, report, errors = run_full_build_verification(
            load_build(bid, repo), discover_binary_triple(dst_dir=root),
            repo=repo, check_sha256=True,
        )
        results[bid] = {"checks": report["checks"], "errors": errors}
        if not ok:
            for error in errors:
                print(f"[FAIL] {bid} {error}", file=sys.stderr)
            continue
        print(f"  Role checks: {report['checks']}", flush=True)
        for tool, options in (
            ("verify_win64_rvas.py", []),
            ("verify_bin_cfg.py", ["--strict", "--require-dst", "--dll", str(args.dll), "--so", str(args.so)]),
        ):
            cmd = [sys.executable, str(repo / "tools" / tool), "--build", bid, "--dst-dir", str(root), *options]
            try:
                status = subprocess.run(cmd, cwd=repo, timeout=300)
            except subprocess.TimeoutExpired:
                errors.append(f"{tool} timed out")
            else:
                if status.returncode:
                    errors.append(f"{tool} exited with {status.returncode}")
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        write_generated(args.json, json.dumps(results, indent=2) + "\n")
    for bid, result in results.items():
        print(f"{bid}: {result['errors'] or 'PASS'}")
    return int(any(r["errors"] for r in results.values()))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="StarveJIT DST multi-build profile tool")
    ap.add_argument("--repo", type=pathlib.Path, default=DEFAULT_REPO)
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_gen = sub.add_parser("generate", help="Generate C .inc slices for a DST build")
    selection = p_gen.add_mutually_exclusive_group()
    selection.add_argument("--build", default=None, help="Build ID (default: active build)")
    selection.add_argument("--all", action="store_true", help="Regenerate every supported build")
    p_gen.add_argument(
        "--set-active",
        action="store_true",
        help="Also update dst/builds/active_build.json and active_*.inc redirectors",
    )

    sub.add_parser("check-drift", help="Verify zero drift between active build.json and repo files")

    p_ver = sub.add_parser("verify", help="Verify all 3 role binaries against a DST build profile")
    p_ver.add_argument("--build", default=None, help="Build ID (default: active build)")
    p_ver.add_argument("--dst-dir", default=None, help="Directory holding all 3 binaries")
    p_ver.add_argument("--bin-lin", default=None, help="Path to Linux dedicated server ELF64")
    p_ver.add_argument("--bin-srv", default=None, help="Path to Win64 dedicated server EXE")
    p_ver.add_argument("--bin-cli", default=None, help="Path to Win64 client EXE")
    p_ver.add_argument("--check-sha256", action="store_true", help="Require exact SHA-256 match")

    libs = argparse.ArgumentParser(add_help=False)
    libs.add_argument("--so", type=pathlib.Path, help="Linux engine library (default: lib/libstarvejit_dst.so)")
    libs.add_argument("--dll", type=pathlib.Path, help="Windows engine library (default: lib/win64/dbghelp.dll)")
    sub.add_parser("check-runtime", parents=[libs], help="Require the release profiles in both built libraries")
    p_matrix = sub.add_parser("matrix", parents=[libs], help="Verify all shipped profiles, Windows bindings and strict CFG checks")
    p_matrix.add_argument("--dst-dir", type=pathlib.Path, required=True, help="Directory containing a folder per build ID")
    p_matrix.add_argument("--json", type=pathlib.Path, help="Write a per-build summary")

    p_cmp = sub.add_parser("compare", help="Offline comparison between two checked-in DST builds")
    p_cmp.add_argument("--old-build", required=True)
    p_cmp.add_argument("--new-build", required=True)
    p_cmp.add_argument("--json", type=pathlib.Path, default=None)

    args = ap.parse_args(argv)
    repo = args.repo.resolve()

    if args.cmd in ("matrix", "check-runtime"):
        args.so = args.so.resolve() if args.so else repo / "lib/libstarvejit_dst.so"
        args.dll = args.dll.resolve() if args.dll else repo / "lib/win64/dbghelp.dll"
        issues = check_active_build_drift(load_active_build(repo), repo)
        issues.extend(verify_runtime_profiles(args.so, args.dll, repo))
        if issues:
            for issue in issues:
                print(f"[FAIL] {issue}", file=sys.stderr)
            return 1
        if args.cmd == "matrix":
            return verify_matrix(repo, args)
        print("[OK] Runtime profiles for all roles:", ", ".join(get_supported_build_ids(repo)))
        return 0

    if args.cmd == "generate":
        if args.all and args.set_active:
            ap.error("--all cannot be combined with --set-active")
        bid = args.build or get_active_build_id(repo)
        written = generate_profiles(repo, bid, set_active=args.set_active, all_builds=args.all)
        label = ", ".join(get_supported_build_ids(repo)) if args.all or args.set_active else bid
        print(f"[OK] Generated {len(written)} profile files for DST {label}.")
        return 0

    if args.cmd == "check-drift":
        bundle = load_active_build(repo=repo)
        issues = check_active_build_drift(bundle, repo=repo)
        if issues:
            print(f"[FAIL] Active DST Build {bundle.build_id} drift detected:", file=sys.stderr)
            for msg in issues:
                print(f"  - {msg}", file=sys.stderr)
            return 1
        print(f"[OK] Zero drift for active DST Build {bundle.build_id}.")
        return 0

    if args.cmd == "verify":
        bid = args.build or get_active_build_id(repo)
        bundle = load_build(bid, repo=repo)
        triple = discover_binary_triple(
            bin_lin=args.bin_lin,
            bin_srv=args.bin_srv,
            bin_cli=args.bin_cli,
            dst_dir=args.dst_dir,
        )
        ok, report, errors = run_full_build_verification(
            bundle, triple, repo=repo, check_sha256=args.check_sha256
        )
        print(f"=== StarveJIT Multi-Role Static Verification (DST Build {bid}) ===")
        for role, desc in report["identities"].items():
            print(f"  [{role}] {desc}")
        if report["checks"]:
            c = report["checks"]
            print(
                f"  Coverage: luna_tables={c['luna_tables_verified']} "
                f"injector_oracle={c['injector_oracle_checks']} "
                f"win64_client={c['win64_client_checks']} "
                f"linux_engine={c['linux_engine_checks']} "
                f"struct_layouts={c.get('struct_layout_checks', 0)}"
            )
        if not ok:
            print(f"\n[FAIL] {len(errors)} verification error(s):", file=sys.stderr)
            for e in errors[:50]:
                print(f"  - {e}", file=sys.stderr)
            if len(errors) > 50:
                print(f"  ... and {len(errors) - 50} more", file=sys.stderr)
            return 1
        print(f"\n[PASS] 100% of multi-role static checks passed for DST Build {bid}.")
        return 0

    if args.cmd == "compare":
        old_b = load_build(args.old_build, repo=repo)
        new_b = load_build(args.new_build, repo=repo)
        diff = compare_build_bundles(old_b, new_b)
        print(f"=== Offline Build Comparison: {old_b.build_id} -> {new_b.build_id} ===")
        print(f"  Contract changes: {len(diff['contract_diffs'])} {diff['contract_diffs']}")
        print(f"  Typed ABI layout changes: {len(diff['layout_diffs'])}")
        for ld in diff["layout_diffs"]:
            st = ld.get("status", "changed")
            dstr = f"{ld['delta']:+#x}" if ld["delta"] is not None else st
            print(f"    - {ld['class']} [{ld['abi']}].{ld['field']} ({st}): {ld['old']} -> {ld['new']} ({dstr})")
        print(f"  Luna<T> method table changes: {len(diff['luna_method_table_diffs'])}")
        for md in diff["luna_method_table_diffs"]:
            print(
                f"    - {md['role']} {md['class']} ({md['status']}): "
                f"{md['old_count']} -> {md['new_count']} "
                f"(+{md['added_methods']}, -{md['removed_methods']}, reordered={md['reordered']})"
            )
        print(f"  Changed engine RVA counts: {diff['changed_counts']}")
        for scope, kd in diff.get("symbol_key_diffs", {}).items():
            if kd["added"] or kd["removed"]:
                print(f"    - {scope} symbol keys: +{kd['added']} -{kd['removed']}")
        for scope, delta in diff["hook_diffs"].items():
            print(f"  {scope}: {delta['changed']} changed, "
                  f"{len(delta['added'])} added, {len(delta['removed'])} removed")
        if args.json:
            args.json.parent.mkdir(parents=True, exist_ok=True)
            write_generated(args.json, json.dumps(diff, indent=2) + "\n")
        return 0

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
