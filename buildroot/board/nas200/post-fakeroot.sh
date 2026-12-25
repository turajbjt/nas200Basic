#!/bin/sh
# Post-fakeroot script for NAS200 Basic (operates on temporary squashfs staging dir,
# keeping out/build/target intact for clean incremental rebuilds).
set -eu

TARGET_DIR="$1"

# Symlink runtime-writable files in read-only SquashFS rootfs
mkdir -p "${TARGET_DIR}/root" "${TARGET_DIR}/mnt"
rm -rf "${TARGET_DIR}/root/.ssh" "${TARGET_DIR}/etc/hosts" "${TARGET_DIR}/etc/TZ" "${TARGET_DIR}/etc/resolv.conf"
ln -s /var/nas200/cfg/ssh "${TARGET_DIR}/root/.ssh"
ln -s ../run/hosts "${TARGET_DIR}/etc/hosts"
ln -s ../run/TZ "${TARGET_DIR}/etc/TZ"
ln -s ../run/resolv.conf "${TARGET_DIR}/etc/resolv.conf"

# Keep consolidated /etc/ssl/certs/ca-certificates.crt, drop duplicate individual pem files
rm -rf "${TARGET_DIR}/usr/share/ca-certificates" 2>/dev/null || true
find "${TARGET_DIR}/etc/ssl/certs" -maxdepth 1 -type l -delete 2>/dev/null || true

# Drop unused e2fsprogs helper utilities to preserve flash headroom
rm -f "${TARGET_DIR}/sbin/tune2fs" \
      "${TARGET_DIR}/bin/chattr" \
      "${TARGET_DIR}/bin/lsattr" \
      "${TARGET_DIR}/bin/compile_et" \
      "${TARGET_DIR}/bin/mk_cmds" \
      2>/dev/null || true
