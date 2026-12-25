#!/usr/bin/env python3
"""Linksys NAS200 SerComm 8 MiB firmware image packer and verifier.

Exact flash layout verified against stock Linksys NAS200 V3.4R62 (nasi200-164):
  0x000000 - 0x1c0000  (1.75 MiB) : mtd0 Kernel (bzImage)
  0x1c0000 - 0x7bffba  (~6.0 MiB) : mtd1 SquashFS rootfs
  0x7bffba - 0x7c0000  (70 bytes) : SerComm PID footer ("sErCoMm" + 56B + "sErCoMm")
  0x7c0000 - 0x7dffe0  (~128 KiB) : mtd2 Config partition (zero-filled in factory .bin)
  0x7dffe0 - 0x7e0000  (32 bytes) : ASCII hex MD5 of full 8 MiB image with this field zeroed
  0x7e0000 - 0x800000  (128 KiB)  : mtd3 Stock RedBoot bootloader
"""

from __future__ import annotations

import argparse
import hashlib
import os
import sys
import tempfile

IMAGE_SIZE = 0x800000  # 8 MiB

KERNEL_OFFSET = 0x000000
KERNEL_MAX_SIZE = 0x1C0000  # 1,835,008 bytes (1.75 MiB)

ROOTFS_OFFSET = 0x1C0000
PID_OFFSET = 0x7BFFBA
PID_SIZE = 70  # 7 + 56 + 7
ROOTFS_MAX_SIZE = PID_OFFSET - ROOTFS_OFFSET  # 6,291,386 bytes

CONFIG_OFFSET = 0x7C0000
MD5_OFFSET = 0x7DFFE0
MD5_SIZE = 32

REDBOOT_OFFSET = 0x7E0000
REDBOOT_SIZE = 0x20000  # 131,072 bytes (128 KiB)

SERCOMM_TAG = b"sErCoMm"


def _read_bounded(path: str, max_bytes: int, label: str) -> bytes:
    size = os.path.getsize(path)
    if size == 0 or size > max_bytes:
        raise ValueError(
            f"{label} size {size} bytes invalid (must be 1..{max_bytes} bytes)"
        )
    with open(path, "rb") as f:
        data = f.read(max_bytes + 1)
    if len(data) != size or len(data) > max_bytes:
        raise ValueError(f"{label} size changed or exceeds {max_bytes} bytes")
    return data


def build_pid_footer(pid_path: str) -> bytes:
    with open(pid_path, "r", encoding="ascii") as f:
        hex_str = f.read().strip()
    if len(hex_str) != 112:
        raise ValueError(f"Expected 112 hex chars in PID file, got {len(hex_str)}")
    raw_pid = bytes.fromhex(hex_str)
    footer = SERCOMM_TAG + raw_pid + SERCOMM_TAG
    if len(footer) != PID_SIZE:
        raise ValueError(f"Unexpected PID footer size: {len(footer)}")
    return footer


def compute_image_md5(image: bytes | bytearray) -> bytes:
    if len(image) != IMAGE_SIZE:
        raise ValueError(f"Expected {IMAGE_SIZE}-byte image, got {len(image)}")
    h = hashlib.md5()
    h.update(image[:MD5_OFFSET])
    h.update(b"\x00" * MD5_SIZE)
    h.update(image[MD5_OFFSET + MD5_SIZE :])
    return h.hexdigest().encode("ascii")


def pack_firmware(
    kernel_path: str,
    rootfs_path: str,
    redboot_path: str,
    pid_path: str,
    output_path: str,
) -> dict[str, int | str]:
    kernel = _read_bounded(kernel_path, KERNEL_MAX_SIZE, "Kernel")
    if kernel[0x202:0x206] != b"HdrS":
        raise ValueError("Kernel image missing x86 bzImage 'HdrS' signature at 0x202")

    rootfs = _read_bounded(rootfs_path, ROOTFS_MAX_SIZE, "Rootfs")
    if rootfs[:4] != b"hsqs":
        raise ValueError("Rootfs image missing little-endian SquashFS 'hsqs' magic")

    redboot = _read_bounded(redboot_path, REDBOOT_SIZE, "RedBoot")
    pid_footer = build_pid_footer(pid_path)

    buf = bytearray(IMAGE_SIZE)
    buf[KERNEL_OFFSET : KERNEL_OFFSET + len(kernel)] = kernel
    buf[ROOTFS_OFFSET : ROOTFS_OFFSET + len(rootfs)] = rootfs
    buf[PID_OFFSET : PID_OFFSET + PID_SIZE] = pid_footer
    buf[REDBOOT_OFFSET : REDBOOT_OFFSET + len(redboot)] = redboot

    md5_ascii = compute_image_md5(buf)
    buf[MD5_OFFSET : MD5_OFFSET + MD5_SIZE] = md5_ascii

    out_abs = os.path.abspath(output_path)
    out_dir = os.path.dirname(out_abs)
    os.makedirs(out_dir, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".mkfw.", suffix=".tmp", dir=out_dir)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(buf)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, out_abs)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise

    return {
        "image_size": IMAGE_SIZE,
        "kernel_size": len(kernel),
        "kernel_free": KERNEL_MAX_SIZE - len(kernel),
        "rootfs_size": len(rootfs),
        "rootfs_free": ROOTFS_MAX_SIZE - len(rootfs),
        "md5": md5_ascii.decode("ascii"),
    }


def verify_firmware(image_path: str, pid_path: str | None = None) -> dict[str, str | int]:
    size = os.path.getsize(image_path)
    if size != IMAGE_SIZE:
        raise ValueError(f"Invalid image size: {size} (expected {IMAGE_SIZE})")

    with open(image_path, "rb") as f:
        data = f.read(IMAGE_SIZE + 1)
    if len(data) != IMAGE_SIZE:
        raise ValueError(f"Invalid image size: {len(data)} (expected {IMAGE_SIZE})")

    if data[KERNEL_OFFSET + 0x202 : KERNEL_OFFSET + 0x206] != b"HdrS":
        raise ValueError("Missing bzImage 'HdrS' signature in mtd0")

    if data[ROOTFS_OFFSET : ROOTFS_OFFSET + 4] != b"hsqs":
        raise ValueError("Missing SquashFS 'hsqs' magic at mtd1 (0x1c0000)")

    footer = data[PID_OFFSET : PID_OFFSET + PID_SIZE]
    if not (footer.startswith(SERCOMM_TAG) and footer.endswith(SERCOMM_TAG)):
        raise ValueError("Missing SerComm 'sErCoMm' PID tags at 0x7bffba")
    if pid_path is not None:
        expected_footer = build_pid_footer(pid_path)
        if footer != expected_footer:
            raise ValueError("SerComm PID mismatch against reference PID file")

    stored_md5 = data[MD5_OFFSET : MD5_OFFSET + MD5_SIZE]
    calc_md5 = compute_image_md5(data)
    if stored_md5 != calc_md5:
        raise ValueError(
            f"MD5 mismatch: stored={stored_md5!r} calculated={calc_md5!r}"
        )

    return {
        "size": len(data),
        "md5": calc_md5.decode("ascii"),
        "pid_hex": footer[7:-7].hex(),
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="NAS200 Basic firmware image packer/verifier")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_pack = sub.add_parser("pack", help="Pack an 8 MiB stock-compatible .bin firmware")
    p_pack.add_argument("--kernel", required=True, help="Path to bzImage")
    p_pack.add_argument("--rootfs", required=True, help="Path to rootfs.squashfs")
    p_pack.add_argument("--redboot", required=True, help="Path to redboot.bin")
    p_pack.add_argument("--pid", required=True, help="Path to nd51.pid")
    p_pack.add_argument("--output", required=True, help="Output .bin path")

    p_ver = sub.add_parser("verify", help="Verify an 8 MiB NAS200 .bin firmware")
    p_ver.add_argument("image", help="Path to .bin file")
    p_ver.add_argument("--pid", help="Optional reference nd51.pid to verify against")

    args = parser.parse_args(argv)
    try:
        if args.cmd == "pack":
            info = pack_firmware(
                args.kernel, args.rootfs, args.redboot, args.pid, args.output
            )
            print(
                f"Packed {args.output} ({info['image_size']} bytes)\n"
                f"  mtd0 kernel : {info['kernel_size']:>7d} / {KERNEL_MAX_SIZE} bytes "
                f"({info['kernel_free'] // 1024} KiB free)\n"
                f"  mtd1 rootfs : {info['rootfs_size']:>7d} / {ROOTFS_MAX_SIZE} bytes "
                f"({info['rootfs_free'] // 1024} KiB free)\n"
                f"  MD5         : {info['md5']}"
            )
        elif args.cmd == "verify":
            info = verify_firmware(args.image, args.pid)
            print(f"OK: {args.image} ({info['size']} bytes, MD5={info['md5']})")
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
