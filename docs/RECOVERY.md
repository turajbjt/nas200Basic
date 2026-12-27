# Recovery, Serial Console & Factory Reset

NAS200 Basic **never overwrites `mtd3` (stock RedBoot)**, so you can always recover the unit over serial + TFTP if an upgrade fails or a bad configuration locks you out.

---

## 1. Software / Hardware Factory Reset (No Serial Required)

If you locked yourself out of the network or forgot the Web UI / SSH password:

- **Physical Reset Button:** While the NAS200 is powered on and booted, press and hold the rear **Reset** button for **at least 5 seconds**.
  - The buzzer beeps 3 times, `nas200-cfg reset` erases `mtd2` and restores factory defaults (`admin`/`nas200`, `root`/`nas200`, DHCP with `192.168.1.200` fallback), and the unit reboots.
  - **Your SATA drive data is untouched.**
- **Via Web UI:** **Firmware & Logs → Factory Reset**.
- **Via SSH:** `nas200-cfg reset && reboot`.

---

## 2. RedBoot Serial Console Setup

1. Connect a **3.3V USB-to-TTL serial adapter** to the internal 4-pin UART header (`38400 8N1`, no flow control).
2. Open a terminal (`minicom`, `picocom`, or `screen`):
   ```bash
   picocom -b 38400 /dev/ttyUSB0
   ```
3. Power on the NAS200 and press **`Ctrl+C`** within the 1–2 second RedBoot countdown until you see:
   ```text
   RedBoot>
   ```

---

## 3. Bench Test: RAM-Boot Kernel Over TFTP (Non-Destructive)

Before flashing physical NOR flash for the first time, you can test booting the Linux 6.12 `bzImage` in RAM without touching flash:

1. Host `out/build/images/bzImage` on a TFTP server on your LAN (e.g., `192.168.1.10`).
2. At the `RedBoot>` prompt (NAS200 uses x86 RedBoot's `linux` command, loading the kernel at `0x400000` so it does not overlap the `0x100000` protected-mode entry):
   ```text
   ip_address -l 192.168.1.200/24 -h 192.168.1.10
   load -r -b 0x00400000 bzImage
   linux -b 0x400000 -l 0x200000 -c "console=ttyS0,38400 root=/dev/mtdblock1"
   ```
   Confirm the kernel decompresses and boots cleanly on the RDC R3210 CPU, detects `r6040`, `sata_sil`, and NOR flash `mtd0`–`mtd3`.

---

## 4. Full RedBoot TFTP Flash Recovery

If the NAS200 fails to boot from internal flash, you can recover over RedBoot serial + TFTP (run `help` at `RedBoot>` to confirm your unit's exact `flash` / `upgrade` command syntax before writing):

### Split `nas200-basic-v<VER>.bin` on Your PC
```bash
# Extract mtd0 (kernel, 1.75 MiB = 28 * 64 KiB)
dd if=nas200-basic-v<VER>.bin of=mtd0-kernel.bin bs=65536 count=28

# Extract mtd1 (rootfs + SerComm PID footer, 6.00 MiB = 96 * 64 KiB)
dd if=nas200-basic-v<VER>.bin of=mtd1-rootfs.bin bs=65536 skip=28 count=96
```

### Flash via RedBoot TFTP

> [!CAUTION]
> **Double-check every flash address!** RedBoot lives at `0xfffe0000–0xffffffff` (`mtd3`). Writing past `0xfffbffff` will overwrite `mtd2` config or brick RedBoot.

```text
RedBoot> help
RedBoot> ip_address -l 192.168.1.200/24 -h <TFTP_SERVER_IP>

# Option A: SerComm built-in TFTP recovery (accepts the full 8 MiB nas200-basic-v<VER>.bin via Linksys/SerComm recovery tool)
RedBoot> upgrade

# Option B: Direct flash write from TFTP (verify `flash` flag syntax with `help flash` on your unit)
#   mtd0 kernel : flash address 0xff800000, length 0x001c0000
#   mtd1 rootfs : flash address 0xff9c0000, length 0x00600000
RedBoot> load -r -b 0x00400000 mtd0-kernel.bin
RedBoot> load -r -b 0x00400000 mtd1-rootfs.bin
RedBoot> reset
```

Wait for each flash write to finish completely before entering the next command.
