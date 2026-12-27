# Linksys NAS200 Basic — Modernized Drop-In Firmware (Beta)

> [!WARNING]
> **BETA Software — Back Up Your Data First.** This firmware is under active development. Always back up important data from your SATA drives before flashing, and keep a **3.3V USB-to-TTL serial adapter (`38400 8N1`)** on hand for your first flash on physical hardware. See [docs/RECOVERY.md](docs/RECOVERY.md).

An updated, standalone drop-in revision of the original Linksys NAS200 firmware (RDC R3210 i486SX, 32 MB RAM, 8 MiB NOR Flash) that fits entirely inside internal flash and builds a stock-compatible 8 MiB `.bin` image uploadable directly through the NAS200 **Administration → Firmware Upgrade** page.

Its goal is strictly to bring the original stock Linksys NAS200 abilities to modern, secure equivalents—without adding extra bloat or requiring external OS storage.

---

## Download Prebuilt Firmware

Prebuilt, QEMU-verified firmware images are published automatically on **GitHub Releases** (currently 1.1.2):

> **[Download the Latest NAS200 Basic Release](https://github.com/turajbjt/nas200Basic/releases/latest)**

- **`nas200-basic-v<VER>.bin`** — 8.0 MiB standalone drop-in firmware image (verified SerComm `nd51.pid` + MD5)
- **`SHA256SUMS.txt`** — SHA-256 checksums for download verification

See **[docs/INSTALL.md](docs/INSTALL.md)** for checksum verification, first-time flashing from stock Linksys firmware, and subsequent in-UI upgrades.

---

## What Was Upgraded (Stock 2008 → Modern Revision)

| Area | Stock Linksys NAS200 (V3.4R62) | NAS200 Basic (Modernized) |
| :--- | :--- | :--- |
| **Linux Kernel** | Linux 2.6.19 + binary `pbuttons.ko` | **Linux 6.12 LTS** (last LTS with native i486SX + RDC321X), RedBoot `0x0201` fixup, open-source platform driver (MTD, GPIO LEDs/fan/buzzer, polled buttons, Seiko S-35390A I²C RTC, hardware power-off), 16 MiB ZRAM swap |
| **Toolchain & Base** | GCC 3.3.4, glibc 2.3.2, BusyBox 1.00-rc2 | **GCC 14, musl 1.2.5, BusyBox 1.37** (Buildroot 2026.02.3 LTS) |
| **Web Admin UI** | Plain HTTP (`thttpd 2.23beta1`), 2008 frames UI | **HTTPS (`lighttpd` + `mbedTLS`, TLS 1.2/1.3 ECDSA P-256)** with auto-redirect, session + CSRF + CSP + strict input sanitization, and a modern responsive Light/Dark UI |
| **Remote Access & File Transfer** | Telnet (`inetd`) + FTP (`bftpd 1.0.22`) | **SSH / SCP / SFTP** (`Dropbear` Ed25519 + `gesftpserver`), key & password auth |
| **Windows File Sharing** | Samba 3.0.22 (SMB1 only) | **Linux in-kernel `ksmbd` (SMB2 / SMB3)** + `ksmbd-tools` (Windows 10/11, macOS, Linux compatible) |
| **Media Server** | Closed-source TwonkyMedia 4.x | **HTTPS Web Media Library & Player** (Photos lightbox, HTML5 Audio & Video with HTTP 206 seeking) |
| **Download Manager** | `wget 1.10.2` (HTTP/FTP) | **Modern HTTPS/HTTP/SFTP Queue** (`curl` + `mbedTLS` + CA certs) |
| **Storage & RAID** | `mdadm 2.4`, `smartmontools 5.36`, `hdparm 6.9`, XFS | **Modern `mdadm`, `smartmontools 7.x`, `hdparm 9.x`, `e2fsprogs` (ext4), `dosfstools`**, Separate / JBOD-Linear / RAID-1 / RAID-0, plus **`xfs.ko`** to read/write existing stock XFS drives |
| **DDNS & Email Alerts** | Defunct TZO DDNS + plain `smtpclient` | **HTTPS DDNS** (DuckDNS, No-IP, DynDNS, Custom URL) + **TLS SMTP Alerts** (`STARTTLS` / `SMTPS`) |
| **Backup & USB** | Scheduled copy + One-Touch button | **Cron Scheduled Backups**, **One-Touch USB Copy**, USB 1/2 hotplug automount & safe eject |

---

## Documentation

- **[docs/INSTALL.md](docs/INSTALL.md)** — Downloading prebuilt releases, verifying SHA-256 checksums, first-time flashing & upgrading
- **[docs/WEBUI.md](docs/WEBUI.md)** — HTTPS Web Administration UI walkthrough
- **[docs/STORAGE.md](docs/STORAGE.md)** — SATA disk modes, RAID, stock XFS compatibility, SMART/spindown & USB storage
- **[docs/CLI.md](docs/CLI.md)** — SSH/SFTP access and `nas200-*` command-line reference
- **[docs/HARDWARE.md](docs/HARDWARE.md)** — Hardware specs, 8 MiB flash map, LEDs, buttons & serial console pinout
- **[docs/RECOVERY.md](docs/RECOVERY.md)** — RedBoot serial/TFTP recovery, RAM-boot testing & hardware factory reset
- **[CHANGELOG.md](CHANGELOG.md)** — Full version history

---

## Flash Layout (8 MiB NOR Flash — Direct Stock Upload Compatible)

* `mtd0` (`0x000000–0x1c0000`, 1.75 MiB): Linux 6.12 LTS `bzImage` (XZ)
* `mtd1` (`0x1c0000–0x7c0000`, 6.00 MiB): SquashFS-XZ rootfs + SerComm `nd51.pid` footer at `0x7bffba`
* `mtd2` (`0x7c0000–0x7e0000`, 128 KiB): Persistent compressed config store (`N2BC` + checksum) + factory MD5 trailer at `0x7dffe0`
* `mtd3` (`0x7e0000–0x800000`, 128 KiB): Stock RedBoot (**mounted read-only in Linux**, factory MAC read from offset `0x1f9f0`)

---

## Building From Source

```bash
# 1. Build the reproducible Buildroot 2026.02 LTS Docker image (verifies Buildroot SHA-256)
make docker

# 2. Compile Linux 6.12 LTS + rootfs, pack the 8 MiB .bin, and generate SHA256SUMS.txt
make all release-bundle

# 3. Verify image format & run 11-stage QEMU (-cpu 486 -m 32, no387 + RedBoot 0x0201) end-to-end verification
make test-unit
make test-qemu
```

Output release files:
- `out/release/nas200-basic-v<VERSION>.bin` (exactly 8,388,608 bytes, verified SerComm `nd51.pid` + MD5)
- `out/release/SHA256SUMS.txt`

## Quick First Login

1. Connect via **HTTPS**: `https://<nas-ip>/` (accept the auto-generated self-signed ECDSA P-256 certificate).
   * Default Web Admin login: **`admin`** / **`nas200`**
   * Default SSH / SFTP login: **`root`** / **`nas200`**
2. Change both passwords immediately under **Users & SSH**.
