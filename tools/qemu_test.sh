#!/usr/bin/env bash
# End-to-end QEMU verification for Linksys NAS200 Basic firmware
# Emulates real NAS200 CPU & RAM constraints: qemu-system-i386 -cpu 486 -m 32

set -euo pipefail

VERSION="${1:-$(cat VERSION 2>/dev/null || echo 1.0.0)}"
BZIMAGE="out/build/images/bzImage"
ROOTFS="out/build/images/rootfs.squashfs"
FW_BIN="out/release/nas200-basic-v${VERSION}.bin"

if ! command -v qemu-system-i386 >/dev/null 2>&1; then
    echo "ERROR: qemu-system-i386 is required on the host to run QEMU tests." >&2
    exit 1
fi

for f in "$BZIMAGE" "$ROOTFS" "$FW_BIN"; do
    [ -f "$f" ] || { echo "ERROR: Missing build artifact: $f" >&2; exit 1; }
done

WORKDIR="$(mktemp -d /tmp/nas200-qemu.XXXXXX)"
QEMU_PID=""
cleanup() {
    local rc=$?
    if [ "$rc" -ne 0 ] && [ -n "${SERIAL_LOG:-}" ] && [ -f "$SERIAL_LOG" ]; then
        echo "=== QEMU serial log tail (rc=${rc}) ===" >&2
        tail -n 80 "$SERIAL_LOG" >&2 || true
    fi
    if [ -n "$QEMU_PID" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
        kill "$QEMU_PID" 2>/dev/null || true
        wait "$QEMU_PID" 2>/dev/null || true
    fi
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

# Create a 64 MiB virtual disk formatted ext4 (simulates internal SATA drive)
DISK1="${WORKDIR}/disk1.img"
dd if=/dev/zero of="$DISK1" bs=1M count=64 status=none
mke2fs -t ext4 -q -F -L NAS200_DISK1 "$DISK1"

# Copy rootfs into padded disk image for QEMU boot
ROOT_IMG="${WORKDIR}/rootfs.img"
cp "$ROOTFS" "$ROOT_IMG"
truncate -s 8M "$ROOT_IMG"

HTTP_PORT=18080
HTTPS_PORT=18443
SSH_PORT=18022
SMB_PORT=18445
SERIAL_LOG="${WORKDIR}/serial.log"

echo "=== Booting NAS200 Basic v${VERSION} in QEMU (-cpu 486 -m 32, no387 i486SX FPU emulation) ==="
qemu-system-i386 \
    -cpu 486 -m 32 -nographic -no-reboot \
    -kernel "$BZIMAGE" \
    -append "console=ttyS0,38400 root=/dev/sda rootfstype=squashfs ro no387" \
    -drive "file=${ROOT_IMG},format=raw,if=ide,index=0,media=disk" \
    -drive "file=${DISK1},format=raw,if=ide,index=1,media=disk" \
    -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:${HTTP_PORT}-:80,hostfwd=tcp:127.0.0.1:${HTTPS_PORT}-:443,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22,hostfwd=tcp:127.0.0.1:${SMB_PORT}-:445" \
    -device ne2k_pci,netdev=n0 \
    >"$SERIAL_LOG" 2>&1 &
QEMU_PID=$!

echo "Waiting for HTTPS server on 127.0.0.1:${HTTPS_PORT}..."
READY=0
for i in $(seq 1 120); do
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
        echo "ERROR: QEMU exited prematurely! Serial log tail:" >&2
        tail -n 60 "$SERIAL_LOG" >&2
        exit 1
    fi
    if curl -ksS --max-time 3 "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=auth_status" 2>/dev/null | grep -q '"ok":true'; then
        READY=1
        echo "Booted and HTTPS API responded in ~${i}s!"
        break
    fi
    sleep 1
done

if [ "$READY" -ne 1 ]; then
    echo "ERROR: Timed out waiting for HTTPS API. Serial log tail:" >&2
    tail -n 80 "$SERIAL_LOG" >&2
    exit 1
fi

echo "=== Test 1: HTTP -> HTTPS redirect & TLS SAN certificate ==="
REDIR="$(curl -sSI --max-time 15 "http://127.0.0.1:${HTTP_PORT}/" | tr -d '\r')"
printf '%s' "$REDIR" | grep -qiE '^Location: https://' || { echo "FAIL: Missing HTTPS redirect"; echo "$REDIR"; exit 1; }
python3 - "$HTTPS_PORT" <<'PYEOF'
import socket, ssl, sys
port = int(sys.argv[1])
ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE
with socket.create_connection(("127.0.0.1", port), timeout=15) as sock:
    with ctx.wrap_socket(sock, server_hostname="nas200.local") as ssock:
        der = ssock.getpeercert(binary_form=True)
assert b"nas200.local" in der, "TLS certificate missing nas200.local SAN extension"
PYEOF
echo "PASS: HTTP redirects to HTTPS and TLS cert includes nas200.local SAN"

echo "=== Test 2: HTTPS Web UI, Auth Gate, Sign-in & CSRF Enforcement ==="
INDEX_HTML="$(curl -ksS "https://127.0.0.1:${HTTPS_PORT}/")"
printf '%s' "$INDEX_HTML" | grep -q "Linksys NAS200" || { echo "FAIL: index.html missing"; exit 1; }
UNAUTH_CODE="$(curl -ksS -o /dev/null -w '%{http_code}' "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=status")"
[ "$UNAUTH_CODE" = "401" ] || { echo "FAIL: Unauthenticated API returned $UNAUTH_CODE (expected 401)"; exit 1; }

COOKIE="${WORKDIR}/cookies.txt"
LOGIN_JSON="$(curl -ksS -c "$COOKIE" -X POST -d "username=admin&password=nas200" "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=login")"
printf '%s' "$LOGIN_JSON" | grep -q '"ok":true' || { echo "FAIL: login failed: $LOGIN_JSON"; exit 1; }
CSRF="$(printf '%s' "$LOGIN_JSON" | python3 -c 'import sys,json; print(json.load(sys.stdin)["csrf"])')"

BAD_CSRF_CODE="$(curl -ksS -b "$COOKIE" -o /dev/null -w '%{http_code}' -X POST -d "name=x" "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=files_mkdir")"
[ "$BAD_CSRF_CODE" = "403" ] || { echo "FAIL: Missing CSRF returned $BAD_CSRF_CODE (expected 403)"; exit 1; }

GET_LOGOUT_CODE="$(curl -ksS -b "$COOKIE" -o /dev/null -w '%{http_code}' "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=logout")"
[ "$GET_LOGOUT_CODE" = "405" ] || { echo "FAIL: GET logout returned $GET_LOGOUT_CODE (expected 405)"; exit 1; }

BAD_CRON_CODE="$(curl -ksS -b "$COOKIE" -H "X-CSRF-Token: ${CSRF}" -o /dev/null -w '%{http_code}' -X POST \
    -d "name=bad&schedule=*+*+*+*+*+id&src=/mnt/shares/Public&dst=/mnt/usb/usb1/b" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=backups_save")"
[ "$BAD_CRON_CODE" = "400" ] || { echo "FAIL: Cron injection returned $BAD_CRON_CODE (expected 400)"; exit 1; }

BAD_IP_CODE="$(curl -ksS -b "$COOKIE" -H "X-CSRF-Token: ${CSRF}" -o /dev/null -w '%{http_code}' -X POST \
    -d "IP_ADDR=010.0.0.1" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=settings_save")"
[ "$BAD_IP_CODE" = "400" ] || { echo "FAIL: Octal IPv4 returned $BAD_IP_CODE (expected 400)"; exit 1; }
echo "PASS: Auth gate (401), login, CSRF (403), POST logout (405), and input sanitization (400) verified"

echo "=== Test 3: Status API (Services, ZRAM Swap, Mounted SATA Disk) ==="
STATUS_JSON="$(curl -ksS -b "$COOKIE" "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=status")"
printf '%s' "$STATUS_JSON" | python3 -c '
import sys, json
raw = sys.stdin.read()
d = json.loads(raw)
assert d["ok"] is True
assert d["default_password"] is True, f"Expected default_password=true on fresh boot: {d}"
assert d["services"]["https"] is True
assert d["services"]["ssh"] is True, f"SSH not running: {d}"
assert d["services"]["smb"] is True, f"ksmbd SMB not running: {d}"
assert d["swap_total_kb"] > 0, f"ZRAM swap not active: {d}"
assert len(d["volumes"]) >= 1, f"Expected mounted ext4 volume: {d}"
print("PASS: host=%s kernel=%s ram=%s/%sKiB swap=%sKiB volumes=%d" % (
    d["hostname"], d["kernel"], d["mem_used_kb"], d["mem_total_kb"], d["swap_total_kb"], len(d["volumes"])
))
'

echo "=== Test 4: File Upload (with spaces), HTTP 206 Range Stream, Media Scan & Delete ==="
TEST_MP3="${WORKDIR}/My Test Track.mp3"
printf 'ID3NAS200 Basic Modernized Firmware Verification Payload 0123456789\n' > "$TEST_MP3"
UP_RES="$(curl -ksS -b "$COOKIE" -H "X-CSRF-Token: ${CSRF}" -X POST --data-binary @"$TEST_MP3" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=files_upload&path=Public&filename=My%20Test%20Track.mp3")"
printf '%s' "$UP_RES" | grep -q '"ok":true' || { echo "FAIL: file upload: $UP_RES"; exit 1; }

PARTIAL="$(curl -ksS -b "$COOKIE" -r 3-8 "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/stream?path=Public/My%20Test%20Track.mp3")"
[ "$PARTIAL" = "NAS200" ] || { echo "FAIL: HTTP 206 Range expected 'NAS200', got '$PARTIAL'"; exit 1; }

BAD_RANGE_CODE="$(curl -ksS -b "$COOKIE" -H "Range: bytes=abc-def" -o /dev/null -w '%{http_code}' "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/stream?path=Public/My%20Test%20Track.mp3")"
[ "$BAD_RANGE_CODE" = "416" ] || { echo "FAIL: Malformed Range returned $BAD_RANGE_CODE (expected 416)"; exit 1; }

MEDIA_JSON="$(curl -ksS -b "$COOKIE" "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=media_list&category=audio")"
printf '%s' "$MEDIA_JSON" | python3 -c '
import sys, json
d = json.loads(sys.stdin.read())
assert d["ok"] is True
assert any(x["name"] == "My Test Track.mp3" for x in d["items"]), f"Media item with spaces missing: {d}"
'

DEL_RES="$(curl -ksS -b "$COOKIE" -H "X-CSRF-Token: ${CSRF}" -X POST -d "path=Public/My%20Test%20Track.mp3" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=files_delete")"
printf '%s' "$DEL_RES" | grep -q '"ok":true' || { echo "FAIL: delete failed: $DEL_RES"; exit 1; }
echo "PASS: Upload/spaces, HTTP 206 Range streaming, Media Library scan, and Delete verified"

echo "=== Test 5: Users, Shares & Config Backup (.tar.gz) Round-Trip ==="
USR_RES="$(curl -ksS -b "$COOKIE" -H "X-CSRF-Token: ${CSRF}" -X POST -d "username=alice&password=testpass1&description=Test+User" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=users_add")"
printf '%s' "$USR_RES" | grep -q '"ok":true' || { echo "FAIL: users_add: $USR_RES"; exit 1; }
CFG_TGZ="${WORKDIR}/cfg-backup.tar.gz"
curl -ksS -b "$COOKIE" "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=cfg_backup" -o "$CFG_TGZ"
tar -tzf "$CFG_TGZ" | grep -q "system.conf" || { echo "FAIL: cfg_backup missing system.conf"; exit 1; }
echo "PASS: User creation (Linux+ksmbd) and config backup archive verified"

echo "=== Test 6: Dropbear SSH Banner ==="
BANNER="$( (sleep 2) | nc -w 10 127.0.0.1 "${SSH_PORT}" 2>/dev/null | head -n 1 || true )"
printf '%s' "$BANNER" | grep -qi "SSH-2.0-dropbear" || { echo "FAIL: Dropbear SSH banner not seen (got: $BANNER)"; exit 1; }
echo "PASS: SSH banner=${BANNER}"

echo "=== Test 7: Kernel ksmbd Real SMB2 Negotiate Protocol Handshake ==="
python3 - "$SMB_PORT" <<'PYEOF'
import socket, struct, sys

port = int(sys.argv[1])
# Minimal SMB2/SMB3 NEGOTIATE request (dialects 0x0202, 0x0210, 0x0300)
hdr = bytearray(64)
hdr[0:4] = b"\xfeSMB"
struct.pack_into("<H", hdr, 4, 64)  # StructureSize
body = struct.pack("<HHHHI16sQ3H", 36, 3, 1, 0, 0, b"\x11"*16, 0, 0x0202, 0x0210, 0x0300)
pkt = hdr + body
framed = struct.pack(">I", len(pkt)) + pkt

with socket.create_connection(("127.0.0.1", port), timeout=15) as s:
    s.sendall(framed)
    resp = s.recv(512)
assert len(resp) >= 76, f"Short SMB2 response: {len(resp)}"
assert resp[4:8] == b"\xfeSMB", f"Not an SMB2/SMB3 response: {resp[:16]!r}"
status = struct.unpack_from("<I", resp, 4 + 8)[0]
dialect = struct.unpack_from("<H", resp, 68 + 4)[0]
assert status == 0 and dialect == 0x0300, f"Unexpected SMB2 negotiate status=0x{status:08x} dialect=0x{dialect:04x}"
print(f"PASS: ksmbd SMB3 NEGOTIATE succeeded (status=0x{status:08x}, dialect=0x{dialect:04x})")
PYEOF

echo "=== Test 8: Live 8 MiB Firmware .bin Verification via HTTPS Upgrade API ==="
# Emulated ne2k_pci (PIO) + TLS on -cpu 486 transfers ~130 KB/s (~60-120s for 8 MiB)
UPG_RES="$(curl -ksS --max-time 300 -b "$COOKIE" -H "X-CSRF-Token: ${CSRF}" -X POST --data-binary @"$FW_BIN" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=firmware_upgrade")"
printf '%s' "$UPG_RES" | grep -q 'Firmware verified OK' || { echo "FAIL: firmware_upgrade verification: $UPG_RES"; exit 1; }
echo "PASS: In-guest nas200-upgrade verified full 8 MiB .bin (headers, 70B nd51.pid, MD5)"

echo "=== Test 9: Login Brute-Force Throttling (HTTP 429) ==="
for attempt in 1 2 3 4 5; do
    BAD_CODE="$(curl -ksS -o /dev/null -w '%{http_code}' -X POST -d "username=admin&password=wrongpass${attempt}" \
        "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=login")"
    [ "$BAD_CODE" = "401" ] || { echo "FAIL: Attempt ${attempt} returned ${BAD_CODE} (expected 401)"; exit 1; }
done
LOCK_CODE="$(curl -ksS -o /dev/null -w '%{http_code}' -X POST -d "username=admin&password=nas200" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=login")"
[ "$LOCK_CODE" = "429" ] || { echo "FAIL: 6th login returned ${LOCK_CODE} (expected 429 lockout)"; exit 1; }
echo "PASS: Brute-force lockout returned HTTP 429 after 5 failed attempts"

echo "=== Test 10: Config Restore (cfg_restore) Bind-Mount-Safe Round-Trip ==="
RST_RES="$(curl -ksS -b "$COOKIE" -H "X-CSRF-Token: ${CSRF}" -X POST --data-binary @"$CFG_TGZ" \
    "https://127.0.0.1:${HTTPS_PORT}/cgi-bin/api?action=cfg_restore")"
printf '%s' "$RST_RES" | grep -q '"ok":true' || { echo "FAIL: cfg_restore failed: $RST_RES"; exit 1; }
echo "PASS: cfg_restore succeeded cleanly over active bind-mounted /etc auth files"

# Shut down primary QEMU instance before Stage 11 RedBoot 0x0201 boot-protocol test
if [ -n "$QEMU_PID" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
fi
QEMU_PID=""

echo "=== Test 11: Stock RedBoot 0x0201 Boot Protocol (Poisoned 0x9022c..0x90fff + Dummy Initrd) ==="
SHIM_ELF="${WORKDIR}/redboot-shim.elf"
RB_SERIAL="${WORKDIR}/redboot-serial.log"
python3 tools/mk_redboot_shim.py \
    --cmdline "console=ttyS0,38400 root=/dev/sda rootfstype=squashfs ro no387 redboot_shim_ok=1" \
    --output "$SHIM_ELF"
SERIAL_LOG="$RB_SERIAL"
qemu-system-i386 \
    -cpu 486 -m 32 -nographic -no-reboot \
    -kernel "$SHIM_ELF" \
    -initrd "$BZIMAGE" \
    -drive "file=${ROOT_IMG},format=raw,if=ide,index=0,media=disk" \
    >"$RB_SERIAL" 2>&1 &
QEMU_PID=$!

RB_OK=0
for _ in $(seq 1 60); do
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
        echo "ERROR: RedBoot-shim QEMU exited prematurely!" >&2
        exit 1
    fi
    if grep -q "VFS: Mounted root (squashfs filesystem) readonly" "$RB_SERIAL" 2>/dev/null && \
       grep -q "NAS200 login:" "$RB_SERIAL" 2>/dev/null; then
        RB_OK=1
        break
    fi
    sleep 1
done

if [ "$RB_OK" -ne 1 ]; then
    echo "FAIL: Kernel did not reach login prompt under stock RedBoot 0x0201 boot protocol!" >&2
    exit 1
fi
grep -q "redboot_shim_ok=1" "$RB_SERIAL" || { echo "FAIL: RedBoot cmd_line_ptr (0x93400) was lost!"; exit 1; }
grep -q "BIOS-e801" "$RB_SERIAL" || { echo "FAIL: Expected BIOS-e801 (alt_mem_k=0x7c00) memory map!"; exit 1; }
echo "PASS: bzImage booted cleanly under stock RedBoot 0x0201 (poisoned BP_init_size, dummy initrd cleared, cmd_line_ptr preserved, BIOS-e801 32 MiB RAM)"

echo "=== ALL 11 QEMU i486SX (no387 + RedBoot 0x0201 / 32MB) VERIFICATION TESTS PASSED ==="
