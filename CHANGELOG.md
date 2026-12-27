# Changelog

All notable changes to **NAS200 Basic** are documented in this file. The current release version is tracked in [`VERSION`](VERSION).

---

## [1.1.2] (Beta) — 2026-12-27

### Changed
- Fixed critical real-hardware RedBoot 0x0201 pre-decompression bug in `0001-x86-nas200-redboot-boot-protocol.patch`: sanitize `boot_params` tail (`0x22c..0xfff`), populate `BP_init_size` (`VO__end - VO__text`), clear dummy initrd, and bump protocol version to `0x0202` inside `arch/x86/boot/compressed/head_32.S` BEFORE `BP_init_size(%esi)` is read.
- Fixed off-by-4 `memset` in `head32.c` (`0x228` -> `0x22c`) so RedBoot's `cmd_line_ptr` (`0x93400`) is preserved instead of zeroed.
- Improved physical NAS200 kernel config: lowered `CONFIG_PHYSICAL_START` from `0x1000000` to `0x200000` (2 MiB, leaving ~25 MiB contiguous upper RAM), added built-in fallback `CONFIG_CMDLINE` (`console=ttyS0,38400 root=/dev/mtdblock1 rootfstype=squashfs ro`), and switched PCI probing to `CONFIG_PCI_GODIRECT=y` (no BIOS scan on BIOS-less RedBoot).
- Added Stage 11 QEMU verification (`tools/mk_redboot_shim.py` + `tools/qemu_test.sh`) proving `bzImage` boots cleanly under the exact stock RedBoot `0x0201` protocol with `0xDEADBEEF`-poisoned `boot_params` tail, dummy initrd, `e820_entries=0`/`alt_mem_k=0x7c00`, and `cmd_line_ptr=0x93400`, and corrected x86 RedBoot `linux` RAM-boot commands in `docs/RECOVERY.md`.

---

## [1.1.1] (Beta) — 2026-12-27

### Changed
- Fixed Check 3 CI artifact download path (`path: out`) in `.github/workflows/ci.yml` to match the `out/` least-common-ancestor archive layout after removing `VERSION` from uploaded artifacts, unblocking QEMU verification and GitHub Release publishing.
- Pinned Check 2's uploaded firmware artifact path to exact `out/release/nas200-basic-v${{ steps.ver.outputs.version }}.bin` and updated docs/Makefile references to the 10-stage `no387` QEMU verification suite.

---

## [1.1.0] (Beta) — 2026-12-26

### Changed
- Enabled Linux x86 FPU emulation (`CONFIG_MODIFY_LDT_SYSCALL=y` + `CONFIG_MATH_EMULATION=y`) for physical no-FPU RDC R3210 (i486SX) compatibility and added `CONFIG_ICPLUS_PHY=m`.
- Hardened `nas200-upgrade` into a RAM-staged flasher (copies musl `libc.so`, `busybox`, `flash_erase`, and `nas200-led` into `/tmp`, disarms watchdog, verifies `mtd0`/`mtd1` read-back MD5s, and calls `reboot -f` from RAM) and added smart SATA/tmpfs upload staging.
- Activated hardware watchdog feeding (`/dev/watchdog`, 10s kick / 30s timeout) in `S70hwmond` with clean disarm on shutdown/upgrade.
- Hardened `nas200-cfg` with `flock` locking, bind-mount-safe `restore` (in-place `auth/` update without `EBUSY`), and `mtd2` read-back checksum verification; hardened `nas200-storage` to abort `set-mode` and `fsck` cleanly if volumes are busy.
- Added per-IP login brute-force throttling (HTTP 429 lockout after 5 failures), default-password security warning banner in the Web UI, and Subject Alternative Name (`DNS:<hostname>`, `DNS:<hostname>.local`) to `nas200-gencert` ECDSA certificates.
- Expanded QEMU CI verification to a 10-stage `no387` (i486SX FPU-emulated) suite testing SAN certs, default-password warning, brute-force lockout, and `cfg_restore`.

---

## [1.0.2] (Beta) — 2026-12-26

### Changed
- Fixed CI auto-release double-bump bug in `.github/workflows/ci.yml` by omitting `VERSION` from build artifacts and asserting exact version match before committing/tagging.
- Added `nas200-gencert.c` (via `libmbedtls-dev`) to Check 1's strict `-Werror -D_FORTIFY_SOURCE=3 -fstack-protector-strong` C static check.
- Guarded CI runner disk cleanup to run only when free disk space is below 35 GiB, saving ~90s per build.

---

## [1.0.1] (Beta) — 2026-12-25

### Added
- **Automated Release Pipeline & Repository Policy**:
  - Added `AGENTS.md`, `tools/bump_release.py`, and `Makefile` `bump` / `release-bundle` targets (`SHA256SUMS.txt` generation and verification).
  - Updated `.github/workflows/ci.yml` to auto-increment `VERSION`, run static analysis + unit tests + 8-stage QEMU verification, tag `v<VERSION>`, and publish downloadable GitHub Releases (`releases/latest`) with `nas200-basic-v<VERSION>.bin` and `SHA256SUMS.txt`.
- **BETA Safety Notices & Complete Documentation Suite**:
  - Added BETA warnings, top-level Prebuilt Download links in `README.md`, `CHANGELOG.md`, and full guides in `docs/INSTALL.md`, `docs/HARDWARE.md`, `docs/STORAGE.md`, `docs/RECOVERY.md`, `docs/WEBUI.md`, and `docs/CLI.md`.

### Security & Hardening
- **Web UI & CGI Input Sanitization (`webui/cgi-bin/api`, `webui/cgi-bin/stream`, `webui/index.html`, `webui/app.js`)**:
  - Separated single-line URL decoding (stripping control bytes including CR/LF) from multiline decoding (`ssh_keys_save` only) and stripped control bytes from JSON output.
  - Added strict allowlists & bounds for hostnames, octal-free IPv4, ports, emails, workgroups, share/user/file names, 5-field cron schedules, `/mnt/` backup paths, and standard SSH public key lines; enforced `POST` + CSRF + same-origin validation on `logout` and all mutating actions.
  - Added bounded staging + `trap` cleanup for `cfg_restore` (128 KiB) and `firmware_upgrade` (8 MiB), 8-hour session expiry + symlink blocking + strict HTTP `Range` parsing (`416`) in `stream`, and Content-Security-Policy (`CSP`) + HTML5 input constraints in `index.html` and `S55lighttpd`.
- **System, C Daemon & Supply-Chain Hardening**:
  - Pinned and verified Buildroot 2026.02.3 SHA-256 checksum in `docker/Dockerfile`.
  - Replaced `signal()`/`system()` with `sigaction()` + `fork()`/`execv()` in `nas200-hwmond.c`; enforced `0600` private key creation, CN sanitization, and key buffer zeroization in `nas200-gencert.c`; enabled `-Werror -Wformat=2 -Wshadow -fstack-protector-strong` in `nas200-hwmond.mk`.
  - Added Tar-Slip/symlink pre-validation in `nas200-cfg restore`, strict `curl --proto`/`--proto-redir` and `0600` credential config files in `nas200-dl`, `nas200-ddns`, and `nas200-mail`, atomic locks in `nas200-ntp` and `nas200-backup`, Dropbear `-j -k` + port validation in `S30ssh`, crontab re-validation in `S60cron`, network/kernel hardening in `sysctl.conf`, and atomic packing + expanded unit/QEMU tests.

---

## [1.0.0] (Beta) — 2026-12-25

### Added
- Initial modernized standalone 8 MiB NOR flash drop-in firmware for the Linksys NAS200 (RDC R3210 i486SX, 32 MB RAM):
  - Linux 6.12 LTS + Buildroot 2026.02.3 LTS (`i486-linux-musl`, GCC 14, BusyBox 1.37) with RedBoot `0x0201` boot protocol fixup, NAS200 GPIO/LED/button/fan/buzzer/RTC platform support, and 16 MiB ZRAM swap.
  - HTTPS Web Management UI (`lighttpd` + `mbedTLS` ECDSA P-256) with session cookies, CSRF protection, File Manager, Media Library (HTTP 206 Range seeking), Download Manager (`curl`), Users & SSH, Shared Folders, Disks & RAID (Separate/JBOD/RAID-1/RAID-0 + stock XFS support), Scheduled & One-Touch Backups, HTTPS DDNS, TLS SMTP alerts, and safe `mtd0`+`mtd1` Web UI upgrades.
  - Linux in-kernel `ksmbd` (SMB2/SMB3) + Dropbear SSH/SCP + `gesftpserver` SFTP.
  - Native Python 8 MiB SerComm firmware packer/verifier (`tools/mkfw.py`), ELF dependency audit (`tools/check_elf_deps.py`), unit tests, and 8-stage QEMU `-cpu 486 -m 32` E2E verification harness (`tools/qemu_test.sh`).
