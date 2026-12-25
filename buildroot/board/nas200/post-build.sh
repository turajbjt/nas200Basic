#!/bin/sh
# Post-build script for NAS200 Basic:
#  1. Embeds firmware version & build timestamp
#  2. Installs Web UI static assets & CGI API from /work/webui
#  3. Removes unused library/binary bloat to keep SquashFS-XZ comfortably under 6.0 MiB

set -eu

TARGET_DIR="$1"
VERSION="${NAS200_VERSION:-1.0.0}"
BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

mkdir -p "${TARGET_DIR}/etc/nas200" "${TARGET_DIR}/www/cgi-bin"
cat > "${TARGET_DIR}/etc/nas200-release" <<EOF
NAS200_NAME="Linksys NAS200 Basic"
NAS200_VERSION="${VERSION}"
NAS200_BUILD_DATE="${BUILD_DATE}"
EOF

# Embed stock SerComm PID for strict hardware verification during firmware upgrades
if [ -f "/work/assets/nd51.pid" ]; then
    tr -d '\r\n ' < /work/assets/nd51.pid > "${TARGET_DIR}/etc/nas200-nd51.pid"
fi

# Copy modernized Web UI if present
if [ -d "/work/webui" ]; then
    cp -a /work/webui/* "${TARGET_DIR}/www/"
    chmod 0755 "${TARGET_DIR}/www/cgi-bin/"* 2>/dev/null || true
fi

# Ensure init scripts & helper scripts are executable
chmod 0755 "${TARGET_DIR}/etc/init.d/"* 2>/dev/null || true
chmod 0755 "${TARGET_DIR}/usr/sbin/nas200-"* 2>/dev/null || true
chmod 0755 "${TARGET_DIR}/usr/share/udhcpc/default.script" 2>/dev/null || true

# Remove default Buildroot init scripts we manage cleanly ourselves (including legacy telnet!)
rm -f "${TARGET_DIR}/etc/init.d/S50lighttpd" \
      "${TARGET_DIR}/etc/init.d/S50dropbear" \
      "${TARGET_DIR}/etc/init.d/S50telnet" \
      "${TARGET_DIR}/etc/init.d/S50crond" \
      "${TARGET_DIR}/etc/init.d/S41ifplugd" \
      "${TARGET_DIR}/etc/init.d/S40network" \
      "${TARGET_DIR}/etc/init.d/S20urandom" \
      "${TARGET_DIR}/etc/init.d/S11modules" \
      "${TARGET_DIR}/etc/init.d/S10mdev" \
      "${TARGET_DIR}/etc/init.d/S02klogd" \
      "${TARGET_DIR}/etc/init.d/S02sysctl" \
      "${TARGET_DIR}/etc/init.d/S01syslogd" \
      "${TARGET_DIR}/etc/init.d/S01seedrng" \
      "${TARGET_DIR}/etc/init.d/S80ksmbd" \
      2>/dev/null || true

# Trim unused glib2/libnl/util-linux/mdmon/ca-cert duplicates to keep rootfs comfortably inside 6 MiB NOR flash.
# ksmbd.tools only needs libglib-2.0, libnl-3, libnl-genl-3; sfdisk only needs libfdisk, libuuid, libblkid, libsmartcols.
rm -f "${TARGET_DIR}/usr/lib/libgio-2.0.so"* \
      "${TARGET_DIR}/usr/lib/libgobject-2.0.so"* \
      "${TARGET_DIR}/usr/lib/libgmodule-2.0.so"* \
      "${TARGET_DIR}/usr/lib/libgthread-2.0.so"* \
      "${TARGET_DIR}/usr/lib/libgirepository-2.0.so"* \
      "${TARGET_DIR}/usr/lib/libnl-route-3.so"* \
      "${TARGET_DIR}/usr/lib/libnl-nf-3.so"* \
      "${TARGET_DIR}/usr/lib/libnl-cli-3.so"* \
      "${TARGET_DIR}/usr/lib/libnl-idiag-3.so"* \
      "${TARGET_DIR}/usr/lib/libnl-xfrm-3.so"* \
      "${TARGET_DIR}/lib/libmount.so"* \
      "${TARGET_DIR}/usr/lib/libmount.so"* \
      "${TARGET_DIR}/sbin/mdmon" \
      "${TARGET_DIR}/sbin/fdisk" \
      "${TARGET_DIR}/sbin/cfdisk" \
      "${TARGET_DIR}/sbin/wipefs" \
      "${TARGET_DIR}/sbin/swaplabel" \
      "${TARGET_DIR}/sbin/fsfreeze" \
      "${TARGET_DIR}/sbin/fstrim" \
      "${TARGET_DIR}/sbin/blkdiscard" \
      "${TARGET_DIR}/sbin/blkzone" \
      "${TARGET_DIR}/sbin/blockdev" \
      "${TARGET_DIR}/sbin/chcpu" \
      "${TARGET_DIR}/sbin/ctrlaltdel" \
      "${TARGET_DIR}/sbin/findfs" \
      "${TARGET_DIR}/sbin/fsck.cramfs" \
      "${TARGET_DIR}/sbin/fsck.minix" \
      "${TARGET_DIR}/sbin/mkfs.bfs" \
      "${TARGET_DIR}/sbin/mkfs.cramfs" \
      "${TARGET_DIR}/sbin/mkfs.minix" \
      "${TARGET_DIR}/sbin/mkfs" \
      "${TARGET_DIR}/sbin/nologin" \
      "${TARGET_DIR}/sbin/pivot_root" \
      "${TARGET_DIR}/sbin/raw" \
      "${TARGET_DIR}/sbin/rfkill" \
      "${TARGET_DIR}/sbin/rtcwake" \
      "${TARGET_DIR}/sbin/sulogin" \
      "${TARGET_DIR}/sbin/switch_root" \
      "${TARGET_DIR}/sbin/zramctl" \
      "${TARGET_DIR}/bin/lsblk" \
      "${TARGET_DIR}/bin/findmnt" \
      "${TARGET_DIR}/bin/pipesz" \
      "${TARGET_DIR}/bin/wdctl" \
      "${TARGET_DIR}/bin/lsfd" \
      "${TARGET_DIR}/bin/lslogins" \
      "${TARGET_DIR}/usr/bin/lscpu" \
      "${TARGET_DIR}/usr/bin/lsipc" \
      "${TARGET_DIR}/usr/bin/lsirq" \
      "${TARGET_DIR}/usr/bin/lslocks" \
      "${TARGET_DIR}/usr/bin/lsmem" \
      "${TARGET_DIR}/usr/bin/lsns" \
      "${TARGET_DIR}/usr/bin/cal" \
      "${TARGET_DIR}/usr/bin/choom" \
      "${TARGET_DIR}/usr/bin/chrt" \
      "${TARGET_DIR}/usr/bin/col"* \
      "${TARGET_DIR}/usr/bin/column" \
      "${TARGET_DIR}/usr/bin/fincore" \
      "${TARGET_DIR}/usr/bin/flock" \
      "${TARGET_DIR}/usr/bin/getopt" \
      "${TARGET_DIR}/usr/bin/hardlink" \
      "${TARGET_DIR}/usr/bin/hexdump" \
      "${TARGET_DIR}/usr/bin/ionice" \
      "${TARGET_DIR}/usr/bin/ipcmk" \
      "${TARGET_DIR}/usr/bin/ipcrm" \
      "${TARGET_DIR}/usr/bin/ipcs" \
      "${TARGET_DIR}/usr/bin/irqtop" \
      "${TARGET_DIR}/usr/bin/isosize" \
      "${TARGET_DIR}/usr/bin/last"* \
      "${TARGET_DIR}/usr/bin/look" \
      "${TARGET_DIR}/usr/bin/mcookie" \
      "${TARGET_DIR}/usr/bin/mesg" \
      "${TARGET_DIR}/usr/bin/namei" \
      "${TARGET_DIR}/usr/bin/nsenter" \
      "${TARGET_DIR}/usr/bin/prlimit" \
      "${TARGET_DIR}/usr/bin/rename" \
      "${TARGET_DIR}/usr/bin/renice" \
      "${TARGET_DIR}/usr/bin/rev" \
      "${TARGET_DIR}/usr/bin/script"* \
      "${TARGET_DIR}/usr/bin/setarch" \
      "${TARGET_DIR}/usr/bin/setpriv" \
      "${TARGET_DIR}/usr/bin/setsid" \
      "${TARGET_DIR}/usr/bin/setterm" \
      "${TARGET_DIR}/usr/bin/taskset" \
      "${TARGET_DIR}/usr/bin/ul" \
      "${TARGET_DIR}/usr/bin/unshare" \
      "${TARGET_DIR}/usr/bin/utmpdump" \
      "${TARGET_DIR}/usr/bin/uuid"* \
      "${TARGET_DIR}/usr/bin/wall" \
      "${TARGET_DIR}/usr/bin/whereis" \
      "${TARGET_DIR}/usr/bin/gapplication" \
      "${TARGET_DIR}/usr/bin/gdbus" \
      "${TARGET_DIR}/usr/bin/gi-"* \
      "${TARGET_DIR}/usr/bin/gio"* \
      "${TARGET_DIR}/usr/bin/gsettings" \
      "${TARGET_DIR}/usr/bin/gresource" \
      "${TARGET_DIR}/usr/sbin/smartd" \
      "${TARGET_DIR}/usr/sbin/update-smart-drivedb" \
      "${TARGET_DIR}/usr/sbin/addpart" \
      "${TARGET_DIR}/usr/sbin/delpart" \
      "${TARGET_DIR}/usr/sbin/partx" \
      "${TARGET_DIR}/usr/sbin/resizepart" \
      "${TARGET_DIR}/usr/sbin/ldattach" \
      "${TARGET_DIR}/usr/sbin/readprofile" \
      "${TARGET_DIR}/usr/sbin/tunelp" \
      2>/dev/null || true

# Keep BusyBox symlinks for any util-linux tools we removed (including mkswap/swapon/swapoff)
rm -f "${TARGET_DIR}/sbin/mkswap" "${TARGET_DIR}/sbin/swapon" "${TARGET_DIR}/sbin/swapoff" 2>/dev/null || true
for bb_tool in /bin/dmesg /sbin/mkswap /sbin/swapon /sbin/swapoff /sbin/pivot_root /sbin/switch_root /sbin/sulogin /usr/bin/flock /usr/bin/hexdump /usr/bin/ionice /usr/bin/renice /usr/bin/setsid; do
    if [ ! -e "${TARGET_DIR}${bb_tool}" ] || [ ! -L "${TARGET_DIR}${bb_tool}" ]; then
        ln -sf /bin/busybox "${TARGET_DIR}${bb_tool}"
    fi
done

# Keep only the lighttpd modules we actually use (mbedtls, cgi, redirect, alias, dirlisting, accesslog)
if [ -d "${TARGET_DIR}/usr/lib/lighttpd" ]; then
    for mod in "${TARGET_DIR}/usr/lib/lighttpd/"mod_*.so; do
        [ -e "$mod" ] || continue
        case "$(basename "$mod")" in
            mod_mbedtls.so|mod_cgi.so|mod_redirect.so|mod_alias.so|mod_auth.so|mod_authn_file.so|mod_deflate.so|mod_setenv.so)
                ;;
            *)
                rm -f "$mod"
                ;;
        esac
    done
fi

# Trim smartmontools drivedb & unused docs/locales/gconv to preserve flash headroom
rm -rf "${TARGET_DIR}/usr/share/smartmontools" \
       "${TARGET_DIR}/usr/share/glib-2.0" \
       "${TARGET_DIR}/usr/share/doc" \
       "${TARGET_DIR}/usr/share/man" \
       "${TARGET_DIR}/usr/share/info" \
       "${TARGET_DIR}/usr/share/locale" \
       "${TARGET_DIR}/usr/share/i18n" \
       "${TARGET_DIR}/usr/lib/gconv" \
       2>/dev/null || true

echo "post-build: NAS200 Basic v${VERSION} staged successfully."
