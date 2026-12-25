#!/usr/bin/env python3
"""Verify that every ELF executable/shared object in target rootfs has all NEEDED libs."""

from __future__ import annotations

import os
import subprocess
import sys


def main() -> int:
    target = sys.argv[1] if len(sys.argv) > 1 else "out/build/target"
    readelf = sys.argv[2] if len(sys.argv) > 2 else "out/build/host/bin/i486-buildroot-linux-musl-readelf"

    libs: set[str] = set()
    for d in ("lib", "usr/lib", "usr/lib/lighttpd"):
        p = os.path.join(target, d)
        if os.path.isdir(p):
            libs.update(os.listdir(p))

    checked = 0
    missing: list[tuple[str, str]] = []
    for dp, _, fns in os.walk(target):
        for fn in fns:
            fp = os.path.join(dp, fn)
            if os.path.islink(fp):
                continue
            if not (os.access(fp, os.X_OK) or fn.endswith(".so") or ".so." in fn):
                continue
            try:
                with open(fp, "rb") as f:
                    if f.read(4) != b"\x7fELF":
                        continue
            except OSError:
                continue
            checked += 1
            out = subprocess.check_output(
                [readelf, "-d", fp], text=True, stderr=subprocess.DEVNULL
            )
            for line in out.splitlines():
                if "(NEEDED)" in line:
                    lib = line.split("[", 1)[1].split("]", 1)[0]
                    if lib not in libs:
                        missing.append((fp, lib))

    if missing:
        for fp, lib in missing:
            print(f"MISSING {lib}: {fp}", file=sys.stderr)
        return 1

    print(f"OK: Audited {checked} ELF binaries/libraries in {target}; 0 missing dependencies.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
