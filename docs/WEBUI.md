# Web Administration UI Guide

NAS200 Basic provides a modern, responsive Light/Dark **HTTPS** management interface served by `lighttpd` + `mbedTLS` (TLS 1.2/1.3, auto-generated ECDSA P-256 certificate with `DNS:<hostname>` and `DNS:<hostname>.local` SAN).

- **URL:** `https://<nas-ip>/` (HTTP port `80` redirects to HTTPS port `443` by default)
- **Default Login:** `admin` / `nas200` (a persistent security warning banner reminds you to change it immediately under **Users & SSH**)
- **Security:** `HttpOnly; SameSite=Strict; Secure` 8-hour sessions, per-IP brute-force login throttling (`HTTP 429` lockout after 5 failures in 5 minutes), CSRF tokens + Same-Origin checks on all `POST` actions (including Sign Out), strict Content-Security-Policy (`CSP`), DOM-safe rendering (zero `innerHTML`), and strict server-side input validation.

---

## Navigation Overview

### Overview
- **Status:** Device hostname, firmware version, kernel, IP/MAC, uptime, load average, NTP/DDNS status, HTTPS/SSH/SMB service badges, RAM + 16 MiB ZRAM swap meters, mounted SATA/USB volumes, and live Software RAID status (`/proc/mdstat`).
- **My Files:** Browse mounted shares, create folders, upload files, download files, and delete items inside shares. Symlinks are blocked from listing, streaming, and overwrite.
- **Media Library:** Filterable gallery (**All**, **Photos**, **Audio**, **Video**) scanning configured shares up to 3 levels deep. Supports modal photo lightbox and native HTML5 audio/video playback with HTTP `206 Partial Content` byte-range scrubbing.
- **Downloads:** Headless background download queue (`curl` + `mbedTLS`) supporting `https://`, `http://`, `ftp://`, `ftps://`, and `sftp://` into any share's `Downloads/` folder, with live status, cancel, and clear controls.

### Administration
- **Users & SSH:**
  - Create/delete NAS users (synced to Linux + `ksmbd` SMB2/SMB3 password database).
  - Change **Web Admin (`admin`)** and **SSH Root (`root`)** passwords.
  - Manage root SSH `authorized_keys` (supports standard `ssh-ed25519`, `ssh-rsa`, `ecdsa-sha2-*`, and `sk-*` public keys; up to 16 keys).
- **Shared Folders:** Add, edit, or remove SMB2/SMB3 & Web shares on any mounted volume, with guest toggle and comma-separated read-write (`rw_users`) / read-only (`ro_users`) access lists.
- **Disks & RAID:**
  - Inspect internal SATA drives, capacity, S.M.A.R.T. health, temperature, power state, and run filesystem checks (`e2fsck`/`fsck.fat`).
  - Reconfigure disk layout (`separate`, `linear`, `raid1`, `raid0`).
  - Configure HDD standby timeout (`0–240` min), Disk Full alert threshold (`50–99%`), and Smart Cooling Fan toggle, plus manual Fan On/Off controls.
  - Safely eject or format USB 1 / USB 2 (`ext4` or `FAT32`).
- **Backup:**
  - Trigger **One-Touch USB Copy** immediately.
  - Create, run, or delete cron-scheduled folder backup jobs (validated 5-field cron schedules copying between `/mnt/shares`, `/mnt/volumes`, and `/mnt/usb`) and inspect the backup log.
- **System Settings:**
  - **Identity & Network:** Hostname, description, SMB workgroup, DHCP or Static IPv4/netmask/gateway/DNS.
  - **Services & Security:** HTTP→HTTPS redirect, SMB (`ksmbd`), SSH/SFTP enable, SSH password login toggle (uncheck for key-only), SSH port (`1–65535`).
  - **Date, Time & NTP:** POSIX timezone (`UTC0`, `EST5EDT`, etc.), NTP toggle, NTP server, and **Sync Clock Now**.
  - **Dynamic DNS (HTTPS DDNS):** DuckDNS, No-IP, DynDNS, or custom HTTP(S) URL with **Update DDNS Now**.
  - **Email Alerts (TLS SMTP):** STARTTLS (587), SMTPS (465), or LAN plain SMTP with **Send Test Email**.
- **Firmware & Logs:**
  - Upload and verify an 8 MiB `.bin` firmware image (RAM-staged flasher verifies `mtd0` + `mtd1` read-back MD5s and reboots from RAM; preserves `mtd2` config and `mtd3` RedBoot).
  - Download encrypted/compressed config backup (`.tar.gz`), restore config backup, Factory Reset, Reboot, Power Off, and view live system logs.
