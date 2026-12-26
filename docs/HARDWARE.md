# Linksys NAS200 Hardware Reference

NAS200 Basic targets the **Linksys NAS200** (SerComm ND51 hardware platform) running entirely out of internal 8 MiB NOR flash.

## System Specifications

| Component | Details |
| :--- | :--- |
| **SoC / CPU** | RDC R3210 (`i486SX`, 32-bit x86, no FPU; kernel compiled with `CONFIG_M486SX=y` + `CONFIG_MATH_EMULATION=y`) |
| **RAM** | 32 MiB SDRAM + 16 MiB LZ4/ZRAM compressed swap (`S01early`) |
| **Internal Flash** | 8 MiB CFI NOR Flash (`0xff800000–0xffffffff`) |
| **Bootloader** | Stock RedBoot (32-bit x86 boot protocol `0x0201`, preserved read-only in `mtd3`) |
| **SATA Controller** | Silicon Image SiL3512 PCI 2-port SATA (`sata_sil`) supporting GPT > 2 TB drives |
| **Ethernet NIC** | RDC R6040 10/100 Fast Ethernet (`r6040` + `icplus` PHY) — factory MAC read from `mtd3` offset `0x1f9f0` |
| **USB Ports** | 2× USB 2.0 host ports (EHCI / OHCI) for external drives & One-Touch Backup |
| **RTC** | Seiko S-35390A I²C real-time clock on bit-banged RDC321x GPIO (`rtc-s35390a`) |
| **Hardware Watchdog** | RDC321x watchdog timer (`rdc321x_wdt`, fed every 10s with 30s timeout by `S70hwmond`, disarmed cleanly on shutdown/upgrade) |

## 8 MiB NOR Flash Partition Map

Verified against stock Linksys NAS200 `V3.4R62` (`nasi200-164.bin`):

| Partition | Flash Offset | Size | Access in Linux | Contents |
| :--- | :--- | :--- | :--- | :--- |
| `mtd0` | `0x000000 – 0x1c0000` | 1.75 MiB (1,835,008 B) | Read/Write (upgrade) | Linux 6.12 LTS `bzImage` (XZ compressed) |
| `mtd1` | `0x1c0000 – 0x7c0000` | 6.00 MiB (6,291,456 B) | Read/Write (upgrade) | SquashFS-XZ rootfs (`<= 6,291,386 B`) + 70-byte SerComm `nd51.pid` footer at `0x7bffba` |
| `mtd2` | `0x7c0000 – 0x7e0000` | 128 KiB | Read/Write (`nas200-cfg`) | Persistent compressed config store (`N2BC` header + length + MD5 prefix + `.tar.gz`, max 120 KiB); factory `.bin` carries 32-byte ASCII MD5 trailer at `0x7dffe0` |
| `mtd3` | `0x7e0000 – 0x800000` | 128 KiB | **Read-Only** | Stock RedBoot bootloader + factory MAC address at offset `0x1f9f0` (129,520) |

## GPIO LEDs, Fan, Buzzer & Buttons

Exposed via the open-source Linux 6.12 platform driver (`buildroot/patches/linux/0002-x86-nas200-platform-support.patch`):

- **LEDs / Outputs** (`/sys/class/leds/nas200:*`, controlled via `nas200-led`):
  - `blue:power`, `red:status`, `red:disk1`, `red:disk2`, `red:diskfull`, `blue:usb1`, `blue:usb2`, `blue:backup`, `fan`, `buzzer`
- **Physical Buttons** (`gpio-keys-polled`, monitored by `nas200-hwmond`):
  - **Power (`KEY_POWER`, GPIO 3):** Graceful system shutdown (`beep2` + `shutdown` LED + `poweroff`)
  - **Reset (`KEY_RESTART`, GPIO 5):** Hold `>= 5` seconds to restore factory defaults and reboot (`beep3` + `nas200-cfg reset` + `reboot`)
  - **USB 1 Eject (`KEY_EJECTCD`, GPIO 14):** Safely unmount USB Port 1
  - **USB 2 Eject (`KEY_EJECTCLOSECD`, GPIO 54):** Safely unmount USB Port 2
  - **One-Touch Copy (`KEY_COPY`, GPIO 56):** Trigger One-Touch USB Backup to `Public/USB_Backup/<timestamp>`

## Serial Console Pinout

The NAS200 mainboard exposes a 4-pin 3.3V TTL UART header (`J1`):

- **Settings:** `38400 8N1`, no hardware/software flow control
- **Voltage:** **3.3V TTL only** (do not connect 5V RS-232 directly)
- **Usage:** Interrupt RedBoot during power-on (`Ctrl+C`) for TFTP RAM-boot testing or flash recovery, or watch Linux boot messages (`console=ttyS0,38400`).
