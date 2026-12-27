#!/usr/bin/env python3
"""Generate a minimal 32-bit x86 Multiboot1 ELF shim that reproduces the exact
Linksys NAS200 stock RedBoot (eCos 2.0, protocol 0x0201) Linux boot handoff.

Used by tools/qemu_test.sh (Stage 11) to prove that bzImage boots cleanly on
qemu-system-i386 -cpu 486 -m 32 when:
  - boot_params[0x22c..0xfff] (including BP_init_size at 0x260) is poisoned
    with 0xDEADBEEF (simulating uninitialized DRAM on cold boot),
  - only 0x000..0x1ff is zeroed and only 48 bytes (0x200..0x22f) are copied,
  - alt_mem_k = 0x7c00 (32 MiB RAM) and e820_entries = 0,
  - hdr.version = 0x0201, type_of_loader = 0x20, cmd_line_ptr = 0x93400,
  - dummy ramdisk_image = 0x01a00000, ramdisk_size = 0x00600000.

QEMU loads this ELF via `-kernel redboot-shim.elf -initrd bzImage`.
"""

from __future__ import annotations

import argparse
import struct
import sys

LOAD_ADDR = 0x00400000
MB_MAGIC = 0x1BADB002
MB_FLAGS = 0x00000003  # page-align modules + provide memory info


def build_shim_elf(cmdline: str) -> bytes:
    cmd_bytes = cmdline.encode("ascii") + b"\x00"
    if len(cmd_bytes) > 512:
        raise ValueError("Command line too long (max 512 bytes)")

    # Layout in memory starting at LOAD_ADDR (0x00400000):
    #   +0x000: 12-byte Multiboot1 header (must be 4-byte aligned in first 8 KiB)
    #   +0x010: _start (32-bit protected-mode entry, %ebx = multiboot_info*)
    #   +0x180: NUL-terminated kernel command line string
    mb_hdr = struct.pack(
        "<III",
        MB_MAGIC,
        MB_FLAGS,
        (-(MB_MAGIC + MB_FLAGS)) & 0xFFFFFFFF,
    )
    entry_addr = LOAD_ADDR + 0x10
    cmdline_addr = LOAD_ADDR + 0x180

    code = bytearray()

    def emit(b: bytes) -> None:
        code.extend(b)

    # cli; cld
    emit(b"\xfa\xfc")

    # %ebx = multiboot_info*; mods_addr = *(u32*)(%ebx + 24)
    # mov 24(%ebx), %eax
    emit(b"\x8b\x43\x18")
    # %edx = mod_start = *(u32*)(%eax + 0)
    emit(b"\x8b\x10")
    # %ebp = mod_end = *(u32*)(%eax + 4)
    emit(b"\x8b\x68\x04")

    # 1. Poison entire boot_params (0x90000..0x90fff) with 0xDEADBEEF
    # mov $0x90000, %edi; mov $0x400, %ecx; mov $0xdeadbeef, %eax; rep stosl
    emit(b"\xbf" + struct.pack("<I", 0x90000))
    emit(b"\xb9" + struct.pack("<I", 0x400))
    emit(b"\xb8" + struct.pack("<I", 0xDEADBEEF))
    emit(b"\xf3\xab")

    # 2. Zero ONLY 0x90000..0x901ff (512 bytes), matching assets/redboot.bin 0xfffe0b76
    # mov $0x90000, %edi; mov $0x80, %ecx; xor %eax, %eax; rep stosl
    emit(b"\xbf" + struct.pack("<I", 0x90000))
    emit(b"\xb9" + struct.pack("<I", 0x80))
    emit(b"\x31\xc0")
    emit(b"\xf3\xab")

    # 3. Copy ONLY 48 bytes (12 dwords) from bzImage+0x200 to 0x90200 (redboot.bin 0xfffe0baa)
    # lea 0x200(%edx), %esi; mov $0x90200, %edi; mov $12, %ecx; rep movsl
    emit(b"\x8d\xb2" + struct.pack("<I", 0x200))
    emit(b"\xbf" + struct.pack("<I", 0x90200))
    emit(b"\xb9" + struct.pack("<I", 12))
    emit(b"\xf3\xa5")

    # 4. Populate exact stock NAS200 RedBoot fields (redboot.bin 0xfffe0bbf..0xfffe0c3f)
    # movl $0x7c00, 0x901e0 (alt_mem_k = 31 MiB above 1 MiB -> 32 MiB total RAM)
    emit(b"\xc7\x05" + struct.pack("<II", 0x901E0, 0x7C00))
    # movb $0, 0x901e8 (e820_entries = 0)
    emit(b"\xc6\x05" + struct.pack("<IB", 0x901E8, 0))
    # movw $0x0100, 0x901fc (root_dev)
    emit(b"\x66\xc7\x05" + struct.pack("<IH", 0x901FC, 0x0100))
    # movw $0x0201, 0x90206 (hdr.version = 0x0201)
    emit(b"\x66\xc7\x05" + struct.pack("<IH", 0x90206, 0x0201))
    # movb $0x20, 0x90210 (hdr.type_of_loader = 0x20)
    emit(b"\xc6\x05" + struct.pack("<IB", 0x90210, 0x20))
    # movl $0x01a00000, 0x90218 (dummy ramdisk_image)
    emit(b"\xc7\x05" + struct.pack("<II", 0x90218, 0x01A00000))
    # movl $0x00600000, 0x9021c (dummy ramdisk_size)
    emit(b"\xc7\x05" + struct.pack("<II", 0x9021C, 0x00600000))
    # movl $0x93400, 0x90228 (hdr.cmd_line_ptr = 0x93400)
    emit(b"\xc7\x05" + struct.pack("<II", 0x90228, 0x93400))

    # 5. Copy kernel command line to 0x93400
    # mov $cmdline_addr, %esi; mov $0x93400, %edi; mov $len, %ecx; rep movsb
    emit(b"\xbe" + struct.pack("<I", cmdline_addr))
    emit(b"\xbf" + struct.pack("<I", 0x93400))
    emit(b"\xb9" + struct.pack("<I", len(cmd_bytes)))
    emit(b"\xf3\xa4")

    # 6. Compute protected-mode payload start = mod_start + (setup_sects + 1) * 512
    # movzbl 0x1f1(%edx), %eax
    emit(b"\x0f\xb6\x82" + struct.pack("<I", 0x1F1))
    # test %eax, %eax; jnz +5; mov $4, %eax
    emit(b"\x85\xc0\x75\x05\xb8" + struct.pack("<I", 4))
    # inc %eax; shl $9, %eax
    emit(b"\x40\xc1\xe0\x09")
    # lea (%edx,%eax,1), %esi   (pm_src)
    emit(b"\x8d\x34\x02")
    # mov %ebp, %ecx; sub %esi, %ecx  (pm_len = mod_end - pm_src)
    emit(b"\x89\xe9\x29\xf1")
    # mov $0x100000, %edi; rep movsb
    emit(b"\xbf" + struct.pack("<I", 0x100000))
    emit(b"\xf3\xa4")

    # 7. Jump to protected-mode kernel startup_32 at 0x100000 with %esi = 0x90000
    # mov $0x90000, %esi; mov $0x100000, %eax; jmp *%eax
    emit(b"\xbe" + struct.pack("<I", 0x90000))
    emit(b"\xb8" + struct.pack("<I", 0x100000))
    emit(b"\xff\xe0")

    if len(code) > (0x180 - 0x10):
        raise RuntimeError(f"Shim code overflow: {len(code)} bytes")

    payload = bytearray(0x400)
    payload[0x000 : 0x000 + len(mb_hdr)] = mb_hdr
    payload[0x010 : 0x010 + len(code)] = code
    payload[0x180 : 0x180 + len(cmd_bytes)] = cmd_bytes

    # Minimal 32-bit ELF executable (1 PT_LOAD segment at file offset 0x1000)
    ehdr_size = 52
    phdr_size = 32
    file_off = 0x1000
    ehdr = struct.pack(
        "<16sHHIIIIIHHHHHH",
        b"\x7fELF\x01\x01\x01" + b"\x00" * 9,  # ELF32 LSB
        2,  # ET_EXEC
        3,  # EM_386
        1,  # EV_CURRENT
        entry_addr,
        ehdr_size,  # e_phoff
        0,  # e_shoff
        0,  # e_flags
        ehdr_size,
        phdr_size,
        1,  # e_phnum
        0,
        0,
        0,
    )
    phdr = struct.pack(
        "<IIIIIIII",
        1,  # PT_LOAD
        file_off,
        LOAD_ADDR,
        LOAD_ADDR,
        len(payload),
        len(payload),
        7,  # PF_R | PF_W | PF_X
        0x1000,
    )

    elf = bytearray(file_off + len(payload))
    elf[0:ehdr_size] = ehdr
    elf[ehdr_size : ehdr_size + phdr_size] = phdr
    elf[file_off : file_off + len(payload)] = payload
    return bytes(elf)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build NAS200 RedBoot 0x0201 QEMU test shim ELF")
    parser.add_argument("--cmdline", required=True, help="Kernel command line placed at 0x93400")
    parser.add_argument("--output", required=True, help="Output ELF path")
    args = parser.parse_args(argv)
    elf = build_shim_elf(args.cmdline)
    with open(args.output, "wb") as f:
        f.write(elf)
    return 0


if __name__ == "__main__":
    sys.exit(main())
