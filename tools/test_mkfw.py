#!/usr/bin/env python3
"""Unit tests for NAS200 Basic firmware packer (tools/mkfw.py) and version bumper."""

import os
import pathlib
import tempfile
import unittest

from tools import bump_release, mkfw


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

    def test_rejects_invalid_kernel_and_rootfs_magic(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            kp = os.path.join(td, "bzImage")
            rp = os.path.join(td, "rootfs.squashfs")
            out = os.path.join(td, "fw.bin")
            with open(kp, "wb") as f:
                f.write(b"\x00" * 4096)
            with open(rp, "wb") as f:
                f.write(self._make_fake_rootfs())
            with self.assertRaises(ValueError):
                mkfw.pack_firmware(kp, rp, self.redboot_path, self.pid_path, out)

            with open(kp, "wb") as f:
                f.write(self._make_fake_kernel())
            with open(rp, "wb") as f:
                f.write(b"BAD!" + b"\x00" * 4092)
            with self.assertRaises(ValueError):
                mkfw.pack_firmware(kp, rp, self.redboot_path, self.pid_path, out)

    def test_detects_corrupted_byte_and_pid(self) -> None:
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

            # Corrupt PID tag and recompute MD5 -> must still fail PID verification
            raw[0x100] ^= 0xFF
            raw[mkfw.PID_OFFSET] ^= 0xFF
            raw[mkfw.MD5_OFFSET : mkfw.MD5_OFFSET + mkfw.MD5_SIZE] = mkfw.compute_image_md5(raw)
            with open(out, "wb") as f:
                f.write(raw)
            with self.assertRaises(ValueError):
                mkfw.verify_firmware(out, self.pid_path)

    def test_verifies_reference_stock_image_if_present(self) -> None:
        ref = os.path.join(self.repo_root, "nasi200-164.bin")
        if os.path.exists(ref):
            info = mkfw.verify_firmware(ref, self.pid_path)
            self.assertEqual(info["md5"], "9f192385cf166e5c9bf557086cb53008")


class TestBumpRelease(unittest.TestCase):
    def test_semver_bumps(self) -> None:
        self.assertEqual(bump_release.next_version("1.0.0", "patch"), "1.0.1")
        self.assertEqual(bump_release.next_version("1.0.9", "minor"), "1.1.0")
        self.assertEqual(bump_release.next_version("1.2.3", "major"), "2.0.0")
        with self.assertRaises(ValueError):
            bump_release.parse_semver("invalid")

    def test_bump_updates_version_readme_badge_and_changelog(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td)
            (root / "VERSION").write_text("1.0.0\n", encoding="utf-8")
            (root / "README.md").write_text(
                "Latest release (currently 1.0.0)\n", encoding="utf-8"
            )
            (root / "webui").mkdir()
            (root / "webui" / "index.html").write_text(
                '<span id="top-version" class="badge">v1.0.0</span>\n', encoding="utf-8"
            )
            (root / "CHANGELOG.md").write_text(
                "# Changelog\n\n---\n\n## [1.0.0] (Beta) — 2026-12-25\n\n### Added\n- Init\n",
                encoding="utf-8",
            )

            new_ver = bump_release.bump_release(
                root, part="patch", notes=["Hardening update"]
            )
            self.assertEqual(new_ver, "1.0.1")
            self.assertEqual((root / "VERSION").read_text(encoding="utf-8").strip(), "1.0.1")
            self.assertIn("(currently 1.0.1)", (root / "README.md").read_text(encoding="utf-8"))
            self.assertIn(">v1.0.1<", (root / "webui" / "index.html").read_text(encoding="utf-8"))
            cl = (root / "CHANGELOG.md").read_text(encoding="utf-8")
            self.assertIn("## [1.0.1] (Beta)", cl)
            self.assertIn("- Hardening update", cl)
            self.assertLess(cl.index("## [1.0.1]"), cl.index("## [1.0.0]"))


if __name__ == "__main__":
    unittest.main()
