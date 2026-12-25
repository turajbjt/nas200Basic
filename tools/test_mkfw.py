#!/usr/bin/env python3
"""Unit tests for NAS200 Basic firmware packer (tools/mkfw.py)."""

import os
import tempfile
import unittest

from tools import mkfw


class TestMkFw(unittest.TestCase):
    def setUp(self) -> None:
        self.repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        self.pid_path = os.path.join(self.repo_root, "assets", "nd51.pid")
        self.redboot_path = os.path.join(self.repo_root, "assets", "redboot.bin")

    def _make_fake_kernel(self, size: int = 4096) -> bytes:
        buf = bytearray(size)
        buf[0x1FE:0x200] = b"\x55\xaa"
        buf[0x202:0x206] = b"HdrS"
        return bytes(buf)

    def _make_fake_rootfs(self, size: int = 8192) -> bytes:
        buf = bytearray(size)
        buf[0:4] = b"hsqs"
        return bytes(buf)

    def test_pack_and_verify_roundtrip(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            kp = os.path.join(td, "bzImage")
            rp = os.path.join(td, "rootfs.squashfs")
            out = os.path.join(td, "fw.bin")
            with open(kp, "wb") as f:
                f.write(self._make_fake_kernel())
            with open(rp, "wb") as f:
                f.write(self._make_fake_rootfs())

            info = mkfw.pack_firmware(kp, rp, self.redboot_path, self.pid_path, out)
            self.assertEqual(info["image_size"], mkfw.IMAGE_SIZE)

            v = mkfw.verify_firmware(out, self.pid_path)
            self.assertEqual(v["md5"], info["md5"])

    def test_rejects_oversized_kernel(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            kp = os.path.join(td, "bzImage")
            rp = os.path.join(td, "rootfs.squashfs")
            out = os.path.join(td, "fw.bin")
            with open(kp, "wb") as f:
                f.write(self._make_fake_kernel(mkfw.KERNEL_MAX_SIZE + 1))
            with open(rp, "wb") as f:
                f.write(self._make_fake_rootfs())

            with self.assertRaises(ValueError):
                mkfw.pack_firmware(kp, rp, self.redboot_path, self.pid_path, out)

    def test_rejects_oversized_rootfs(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            kp = os.path.join(td, "bzImage")
            rp = os.path.join(td, "rootfs.squashfs")
            out = os.path.join(td, "fw.bin")
            with open(kp, "wb") as f:
                f.write(self._make_fake_kernel())
            with open(rp, "wb") as f:
                f.write(self._make_fake_rootfs(mkfw.ROOTFS_MAX_SIZE + 1))

            with self.assertRaises(ValueError):
                mkfw.pack_firmware(kp, rp, self.redboot_path, self.pid_path, out)

    def test_detects_corrupted_byte(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            kp = os.path.join(td, "bzImage")
            rp = os.path.join(td, "rootfs.squashfs")
            out = os.path.join(td, "fw.bin")
            with open(kp, "wb") as f:
                f.write(self._make_fake_kernel())
            with open(rp, "wb") as f:
                f.write(self._make_fake_rootfs())
            mkfw.pack_firmware(kp, rp, self.redboot_path, self.pid_path, out)

            with open(out, "rb") as f:
                raw = bytearray(f.read())
            raw[0x100] ^= 0xFF
            with open(out, "wb") as f:
                f.write(raw)

            with self.assertRaises(ValueError):
                mkfw.verify_firmware(out, self.pid_path)

    def test_verifies_reference_stock_image_if_present(self) -> None:
        ref = os.path.join(self.repo_root, "nasi200-164.bin")
        if os.path.exists(ref):
            info = mkfw.verify_firmware(ref, self.pid_path)
            self.assertEqual(info["md5"], "9f192385cf166e5c9bf557086cb53008")


if __name__ == "__main__":
    unittest.main()
