# SSH, SFTP & CLI Reference

NAS200 Basic provides modern remote access via **Dropbear SSH/SCP** (Ed25519 host key, port forwarding disabled via `-j -k`, 30-minute idle timeout) and **`gesftpserver`** SFTP.

## Connecting

```bash
# Interactive SSH shell (default password: nas200 — change immediately!)
ssh root@<nas-ip>

# SFTP file transfer
sftp root@<nas-ip>

# SCP file copy
scp localfile.txt root@<nas-ip>:/mnt/shares/Public/
```

---

## `nas200-*` Management Utilities

All utilities live in `/usr/sbin/` (plus `/usr/bin/nas200-led`):

### Persistent Configuration (`nas200-cfg`)
Manages `/var/nas200/cfg/` stored compressed in `mtd2` (128 KiB NOR flash):
```bash
nas200-cfg load                   # Load config from mtd2 (or initialize defaults)
nas200-cfg save                   # Snapshot /etc/{passwd,shadow,group} + cfg to mtd2
nas200-cfg reset                  # Erase mtd2 and restore factory defaults
nas200-cfg backup <out.tar.gz>    # Export configuration archive
nas200-cfg restore <in.tar.gz>    # Validate & restore configuration archive to mtd2
```

### Storage & RAID (`nas200-storage`)
```bash
nas200-storage mount-all                     # Assemble MD RAID & mount SATA/USB volumes
nas200-storage umount-all                    # Sync & cleanly unmount all volumes
nas200-storage list-sata                     # List internal SATA block devices (excluding USB)
nas200-storage sync-shares                   # Rebuild /mnt/shares/* symlinks
nas200-storage spindown                      # Apply STANDBY_MINUTES via hdparm -S
nas200-storage set-mode <separate|linear|raid1|raid0>  # Format & configure SATA drives
nas200-storage fsck <device>                 # Unmount, check (ext4/vfat), and remount
nas200-storage format-usb <1|2> <ext4|vfat>  # Format mounted USB drive
```

### USB Storage (`nas200-usb`)
```bash
nas200-usb scan          # Scan and mount connected USB storage partitions
nas200-usb eject <1|2>   # Sync and safely unmount USB Port 1 or 2
```

### SMB2/SMB3 File Sharing (`nas200-smb`)
```bash
nas200-smb {start|stop|restart|reload}
nas200-smb adduser <user> <password>
nas200-smb deluser <user>
```

### Download Manager (`nas200-dl`)
```bash
nas200-dl add <url> [dest_dir]   # Start background HTTPS/HTTP/FTP/FTPS/SFTP download
nas200-dl cancel <job-id>        # Cancel an active download job
nas200-dl clear                  # Remove completed/failed/cancelled metadata
```

### Backups (`nas200-backup`)
```bash
nas200-backup onetouch        # Copy mounted USB drive to Public/USB_Backup/<timestamp>
nas200-backup run <job-id>    # Run a configured job from /var/nas200/cfg/backups.conf
```

### Network, Time, DDNS, Mail & Health
```bash
nas200-ntp sync                       # Step-sync clock via NTP & write to S-35390A RTC
nas200-ddns update                    # Push IP update to configured HTTPS DDNS provider
nas200-mail test                      # Send a TLS SMTP test email
nas200-mail send "<subj>" "<body>"    # Send an alert email (if SMTP_ENABLED=1)
nas200-healthcheck                    # Check disk-full threshold, RAID status & smart fan
```

### Firmware Upgrade (`nas200-upgrade`)
```bash
nas200-upgrade /tmp/nas200-basic-v<VER>.bin
```
Verifies exact 8 MiB size, `HdrS` kernel header, `hsqs` SquashFS magic, 70-byte SerComm `nd51.pid` footer, and full MD5 before flashing only `mtd0` and `mtd1` (leaving `mtd2` config and `mtd3` RedBoot untouched).

### Hardware LEDs, Fan, Buzzer & TLS Certificate
```bash
nas200-led <booting|ready|error|upgrading|shutdown|fan_on|fan_off|beep1|beep2|beep3|...>
nas200-gencert <cert.pem> <key.pem> [hostname]
```

## Service Init Scripts (`/etc/init.d/`)
- `S01early` (ZRAM swap, `/run` setup)
- `S05config` (load `mtd2` config, generate SSH Ed25519 & HTTPS ECDSA keys)
- `S10network` (factory MAC from `mtd3`, DHCP/static IP, TZ, RTC/NTP)
- `S20storage` (SATA/RAID/USB mounting & shares)
- `S30ssh` (Dropbear SSH/SFTP)
- `S40ksmbd` (in-kernel SMB2/SMB3)
- `S55lighttpd` (HTTPS Web UI & media streamer)
- `S60cron` (healthcheck, DDNS, NTP, scheduled backups)
- `S70hwmond` (physical button monitor daemon)
