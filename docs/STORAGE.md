# Storage, RAID & USB Guide

NAS200 Basic supports internal SATA drives (up to 2 bays via SiL3512) and 2 external USB storage ports, managed through the Web UI (**Disks & RAID**, **Shared Folders**, **Backup**) or `nas200-storage` / `nas200-usb`.

## Supported Filesystems

- **ext4** *(default for newly formatted SATA drives and RAID arrays)* — modern journaling, GPT partitioning (`> 2 TB` supported), `noatime`
- **XFS** (`xfs.ko`) — automatic read/write mounting of **existing stock Linksys NAS200 XFS drives** without reformatting (probes stock partition 2, partition 1, or whole disk)
- **FAT32 (`vfat`) & exFAT** — supported for USB flash drives and external hard drives

## SATA Disk Modes

Configure under **Disks & RAID → Volume Mode** (or `nas200-storage set-mode <mode>`):

| Mode | Drives Required | Description |
| :--- | :--- | :--- |
| `separate` | 1 or 2 | Each SATA drive formatted independently as `ext4` (`/mnt/volumes/disk1`, `/mnt/volumes/disk2`). **Recommended** for simplicity. |
| `linear` | 2 | Combined JBOD (`md0` linear array) spanning both drives as one volume (`/mnt/volumes/md0`). |
| `raid1` | 2 | Mirrored software RAID-1 (`md0`) for single-drive fault tolerance. |
| `raid0` | 2 | Striped software RAID-0 (`md0`) for combined capacity and speed (no redundancy). |

> [!CAUTION]
> Changing Volume Mode wipes partition tables and reformats all internal SATA drives. Back up your data first.

## Mount Points & Shares

- **Mounted SATA/RAID Volumes:** `/mnt/volumes/disk1`, `/mnt/volumes/disk2`, or `/mnt/volumes/md0`
- **Mounted USB Ports:** `/mnt/usb/usb1`, `/mnt/usb/usb2`
- **Active Share Symlinks:** `/mnt/shares/<ShareName>` (also exposed via SMB2/SMB3 `ksmbd` and the Web UI **My Files** / **Media Library**)
  - On first boot with a mounted volume, a default guest-accessible `Public` share is created automatically.
  - Mounted USB drives appear automatically as `/mnt/shares/USB1` and `/mnt/shares/USB2` (and SMB shares `USB1`/`USB2`).
  - Large Web UI uploads automatically stage on SATA (`<first_volume>/.nas200_uploads`) when a volume is mounted so 32 MB RAM is not exhausted.

## S.M.A.R.T., HDD Standby & Smart Fan

- **S.M.A.R.T. Health & Temperature:** Displayed under **Disks & RAID** using `smartmontools 7.x`.
- **HDD Standby Timeout:** Configurable from `0` (disabled) to `240` minutes (`hdparm -S`).
- **Smart Cooling Fan:** When enabled (`FAN_SMART=1`), `nas200-healthcheck` (runs every 10 minutes via cron) powers off the fan when all SATA disks are in standby and turns it back on when active.
- **Disk Full & RAID Alerts:** `nas200-healthcheck` lights the `diskfull` or `status` LED and sends a TLS SMTP alert (if configured) when any volume exceeds `DISK_FULL_THRESHOLD` (50–99%) or when `/proc/mdstat` reports a degraded array.

## USB Drives & One-Touch Backup

- Plugging a formatted USB drive into Port 1 or Port 2 automatically mounts it via `mdev` → `nas200-usb hotplug`, turns on the corresponding USB LED, beeps once, and reloads `ksmbd`.
- Always click **Safely Eject USB 1/2** in **Disks & RAID** or press the front **USB Eject** button before unplugging.
- Pressing the front **Copy** button (or clicking **Run One-Touch USB Copy Now** in **Backup**) copies the mounted USB drive into `Public/USB_Backup/<YYYYMMDD-HHMMSS>/`.
