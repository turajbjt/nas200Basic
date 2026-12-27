# Downloading & Installing NAS200 Basic Firmware

Prebuilt, QEMU-verified 8 MiB firmware images are published automatically on **GitHub Releases**:

> **[Download the Latest NAS200 Basic Release](https://github.com/turajbjt/nas200Basic/releases/latest)**

Every published release has passed ShellCheck static analysis, hardened C compilation, unit tests, ELF dependency checks, and the full **11-stage `qemu-system-i386 -cpu 486 -m 32` (`no387` i486SX FPU-emulated + stock RedBoot `0x0201` boot-protocol)** end-to-end verification suite before upload.

> [!WARNING]
> **BETA Software Notice:** Back up all important data from your SATA drives before flashing. For your first flash on physical hardware, keep a **3.3V USB-to-TTL serial adapter (`38400 8N1`)** on hand and review [docs/RECOVERY.md](RECOVERY.md).

---

## 1. Release Files

From the **[Latest Release](https://github.com/turajbjt/nas200Basic/releases/latest)** assets list:

| File | Size | Purpose |
| :--- | :--- | :--- |
| `nas200-basic-v<VER>.bin` | 8.0 MiB (8,388,608 bytes) | Standalone drop-in firmware image (verified SerComm `nd51.pid` footer + MD5 trailer). Used for **both** first-time flashing from stock Linksys firmware and subsequent in-UI upgrades. |
| `SHA256SUMS.txt` | <1 KiB | SHA-256 checksum to verify your download before flashing. |

### Verify Your Download

- **Linux:**
  ```bash
  sha256sum -c SHA256SUMS.txt
  ```
- **macOS:**
  ```bash
  shasum -a 256 -c SHA256SUMS.txt
  ```
- **Windows (PowerShell):**
  ```powershell
  Get-FileHash .\nas200-basic-v*.bin -Algorithm SHA256
  # Compare against SHA256SUMS.txt
  ```

---

## 2. First-Time Installation (From Stock Linksys NAS200 Firmware)

> **Bench Tip:** If this is your first time flashing physical hardware, consider testing via RedBoot serial RAM boot first (see [docs/RECOVERY.md](RECOVERY.md)) before committing to internal NOR flash.

### Option A: Stock Linksys Web Administration (Easiest)
1. Power on your NAS200 on your local network and log in to the stock Linksys Web UI (default `http://192.168.1.200` or your router's assigned IP).
2. Open **Administration → Firmware Upgrade** (or **Setup → Firmware Upgrade** depending on stock revision).
3. Click **Browse / Choose File** and select **`nas200-basic-v<VER>.bin`**.
4. Click **Start Upgrade** and **do not unplug power** while the NAS writes internal NOR flash and reboots (typically 1–3 minutes).

### Option B: RedBoot Serial / TFTP
If your NAS200 is at a `RedBoot>` prompt (`38400 8N1`), follow the TFTP flashing steps in [docs/RECOVERY.md](RECOVERY.md). **Never erase or overwrite `mtd3` (`RedBoot` at `0xfffe0000`).**

---

## 3. First Login & Initial Setup

1. Wait ~30–45 seconds after flashing until the blue Power LED is solid and the unit beeps once.
2. Open your browser to **`https://<nas-ip>/`** (default DHCP; static fallback is **`https://192.168.1.200/`**).
   - Plain HTTP on port `80` automatically redirects to HTTPS on port `443`.
   - Accept the browser warning for the auto-generated self-signed ECDSA P-256 TLS certificate.
3. Sign in with the default credentials:
   - **Web Admin:** `admin` / `nas200`
   - **SSH / SFTP:** `root` / `nas200`
4. Immediately navigate to **Users & SSH**:
   - Change the **Web UI Administrator (`admin`)** password.
   - Change the **SSH / SFTP Root (`root`)** password and optionally add your Ed25519 SSH public key.
5. Check **Status** and **Disks & RAID**:
   - Existing stock Linksys XFS drives mount automatically without reformatting.
   - New or blank drives can be configured as Separate, JBOD/Linear, RAID-1, or RAID-0 under **Disks & RAID**.

---

## 4. Upgrading an Existing NAS200 Basic Installation

Subsequent upgrades preserve your saved configuration (`mtd2`), TLS certificate, SSH keys, users, shares, and SATA data, and never touch RedBoot (`mtd3`):

### Via Web UI (Recommended)
1. Download the new **`nas200-basic-v<VER>.bin`** and verify it against `SHA256SUMS.txt`.
2. In the NAS200 Basic Web UI, open **Firmware & Logs**.
3. Under **Firmware Upgrade (.bin)**, choose the `.bin` file and click **Verify & Flash Firmware**.
   - `nas200-upgrade` validates exact 8 MiB size, `bzImage` header (`HdrS`), SquashFS magic (`hsqs`), full 70-byte SerComm `nd51.pid` footer, and full-image MD5 **before** erasing or writing `mtd0` + `mtd1`.
4. Wait ~1–3 minutes for flashing and automatic reboot.

### Via SSH / CLI
```bash
scp nas200-basic-v<VER>.bin root@<nas-ip>:/tmp/fw.bin
ssh root@<nas-ip> "nas200-upgrade /tmp/fw.bin"
```
