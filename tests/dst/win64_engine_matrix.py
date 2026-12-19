#!/usr/bin/env python3
"""Build or run the native Windows client and server suites for every released profile."""

import argparse
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.dst_build import get_supported_build_ids  # noqa: E402


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("build", "run"))
    args = parser.parse_args()
    out = ROOT / "build/ci-win64"
    cc = os.environ.get("WIN64_CROSS", "x86_64-w64-mingw32-") + "gcc"
    flags = ["-std=gnu11", "-O2", "-Wall", "-Wextra", "-Werror", "-fno-strict-aliasing",
             "-DSTARVEJIT=1", "-Ivm/src", "-Idst", "-Idst/opt", "-Idst/inject"]
    link = ["lib/libstarvejit_win64.a", "-static", "-static-libgcc", "-lm"]
    builds = get_supported_build_ids(ROOT)
    if args.action == "build":
        out.mkdir(parents=True, exist_ok=True)
    for build in builds:
        variant = [] if build == builds[0] else ["-include", "dst/builds/variant.h", f"-DSJ_DST_VARIANT={build}"]
        for role in ("client", "server"):
            print(f"=== DST {build} Win64 {role} ===", flush=True)
            name = f"test_dst_opt_win64_{role}"
            exe = out / f"{name}_{build}.exe"
            if args.action == "build":
                sources = [f"tests/c_api/dst_win64/{name}.c"]
                if role == "server":
                    sources[:0] = ["-DSTARVEJIT_WIN64_SRV_UNIT_TEST=1", "dst/opt/sj_dst_opt_win64_server.c"]
                cmd = [cc, *flags, *variant, *sources, *link, "-o", str(exe)]
            else:
                cmd = [str(exe)]
            subprocess.run(cmd, cwd=ROOT, env=dict(os.environ, STARVEJIT_REPORTS="0"), check=True, timeout=180)


if __name__ == "__main__":
    main()
