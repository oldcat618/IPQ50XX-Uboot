#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build the two TP-Link WMA302 boot images.

The WMA302 has two U-Boot levels, and they want different formats:

    0:APPSBL    @ 0x2A0000  512 KiB  plain ELF32, entry 0x4A920000
    normal_boot @ 0x700000  256 KiB  LZMA-Alone, linked 0x49900000

Only the first level is built here: the APPSBL slot takes a standard ELF32
(the stock format of that slot), not an MBN. The RAM trial image is the same
U-Boot linked at 0x49900000 - the address the factory normal_boot used, so
the two never overlap.

Modes:

    elf    ELF32 -> slot image. The file is padded with 0x00 to --slot.
           With --exec the ELF is rewritten for a stock "bootelf": e_type
           becomes ET_EXEC, every PT_LOAD gets p_paddr = p_vaddr and every
           allocated section gets sh_addr = p_vaddr + (sh_offset - p_offset),
           so that both load_elf_image_phdr() and load_elf_image_shdr()
           put the image where it is linked.
    uimg   ELF32 -> legacy uImage of type standalone (IH_OS_U_BOOT). The
           payload is the memory image of the ELF, the same bytes
           "objcopy -O binary" would produce, so the stock "bootm" moves
           them to the load address and jumps to the entry point.
    lzma   raw binary -> LZMA-Alone slot image (normal_boot format).
    raw    raw binary -> slot image, padded with 0xFF.

usage:
  wma302_slot.py --mode elf --slot 0x80000 --entry 0x4A920000 in.elf out.bin
  wma302_slot.py --mode elf --entry 0x49900000 --exec in.elf out.ram.elf
  wma302_slot.py --mode uimg --entry 0x49900000 in.elf out.ram.uimg
"""
import argparse
import lzma
import os
import struct
import sys
import zlib

SLOT_256 = 0x40000
SLOT_512 = 0x80000
DICT_SIZE = 0x800000          # the factory uses an 8 MB dictionary
MAX_UNC_256 = 0xA0000
MAX_UNC_512 = 0x120000

IH_MAGIC = 0x27051956
IH_OS_U_BOOT, IH_ARCH_ARM, IH_TYPE_STANDALONE, IH_COMP_NONE = 6, 2, 3, 0
PT_LOAD = 1
EM_ARM = 40
SHT_PROGBITS = 1
SHF_ALLOC = 0x2


class ImageError(Exception):
    pass


def elf_header(raw):
    """Return (entry, phoff, phentsize, phnum, shoff, shentsize, shnum)."""
    if len(raw) < 52 or raw[:4] != b"\x7fELF":
        raise ImageError("not an ELF file")
    if raw[4] != 1 or raw[5] != 1:
        raise ImageError(f"not a little-endian ELF32 file (class={raw[4]} data={raw[5]})")
    e_type, e_machine = struct.unpack_from("<HH", raw, 16)
    if e_machine != EM_ARM:
        raise ImageError(f"not an ARM ELF (e_machine={e_machine})")
    entry, phoff = struct.unpack_from("<II", raw, 24)
    shoff = struct.unpack_from("<I", raw, 32)[0]
    phentsize, phnum = struct.unpack_from("<HH", raw, 42)
    shentsize, shnum = struct.unpack_from("<HH", raw, 46)
    return e_type, entry, phoff, phentsize, phnum, shoff, shentsize, shnum


def program_headers(raw):
    _t, entry, phoff, phentsize, phnum, _s, _se, _sn = elf_header(raw)
    out = []
    for i in range(phnum):
        o = phoff + i * phentsize
        if o + 32 > len(raw):
            break
        p_type, p_off, p_va, p_pa, p_fsz, p_msz, p_flags, p_align = struct.unpack_from("<8I", raw, o)
        out.append(dict(type=p_type, off=p_off, vaddr=p_va, paddr=p_pa,
                        filesz=p_fsz, memsz=p_msz, flags=p_flags, align=p_align))
    return entry, out


def make_executable(raw):
    """Rewrite a PIE ELF so that a stock bootelf loads it where it is linked.

    The stock bootelf only accepts ET_EXEC, and it copies the segments to
    p_paddr - not to p_vaddr. A PIE has p_paddr == 0, so the segments would
    land at address 0 and the jump to e_entry would run uninitialised memory.
    The default path uses the section headers instead, and skips sections
    with sh_addr == 0, so those need the same treatment.
    """
    buf = bytearray(raw)
    e_type, entry, phoff, phentsize, phnum, shoff, shentsize, shnum = elf_header(buf)

    old_type = struct.unpack_from("<H", buf, 16)[0]
    struct.pack_into("<H", buf, 16, 2)          # ET_EXEC
    fixed_paddr = 0
    for i in range(phnum):
        o = phoff + i * phentsize
        if o + 32 > len(buf):
            break
        if struct.unpack_from("<I", buf, o)[0] != PT_LOAD:
            continue
        p_va, p_pa = struct.unpack_from("<II", buf, o + 8)
        if p_pa != p_va:
            struct.pack_into("<I", buf, o + 12, p_va)
            fixed_paddr += 1

    fixed_shdr = 0
    if shoff and shentsize >= 40 and shnum and shoff + shnum * shentsize <= len(buf):
        base_va = base_off = None
        for i in range(phnum):
            o = phoff + i * phentsize
            if o + 32 > len(buf):
                break
            if struct.unpack_from("<I", buf, o)[0] != PT_LOAD:
                continue
            p_off, p_va = struct.unpack_from("<II", buf, o + 4)
            base_va, base_off = p_va, p_off
            break
        if base_va is not None:
            for i in range(shnum):
                o = shoff + i * shentsize
                sh_type = struct.unpack_from("<I", buf, o + 4)[0]
                sh_flags, sh_addr, sh_offset = struct.unpack_from("<III", buf, o + 8)
                if sh_type != SHT_PROGBITS or not (sh_flags & SHF_ALLOC):
                    continue
                if sh_offset < base_off:
                    continue
                want = base_va + (sh_offset - base_off)
                if sh_addr != want:
                    struct.pack_into("<I", buf, o + 12, want)
                    fixed_shdr += 1

    return bytes(buf), old_type, fixed_paddr, fixed_shdr


def memory_image(raw):
    """Return (base_address, bytes) - what "objcopy -O binary" would write."""
    _entry, phs = program_headers(raw)
    loads = [p for p in phs if p["type"] == PT_LOAD and p["filesz"]]
    if not loads:
        raise ImageError("no file-backed LOAD segment")
    base = min(p["vaddr"] for p in loads)
    end = max(p["vaddr"] + p["filesz"] for p in loads)
    img = bytearray(end - base)
    for p in loads:
        off, size = p["off"], p["filesz"]
        if off + size > len(raw):
            raise ImageError("LOAD segment runs past the end of the file")
        img[p["vaddr"] - base:p["vaddr"] - base + size] = raw[off:off + size]
    return base, bytes(img)


def make_uimage(payload, load, entry, name, timestamp=0):
    raw_name = name.encode()[:31].ljust(32, b"\0")

    def header(hcrc):
        return struct.pack(">7I4B", IH_MAGIC, hcrc, timestamp, len(payload), load, entry,
                           zlib.crc32(payload) & 0xFFFFFFFF,
                           IH_OS_U_BOOT, IH_ARCH_ARM, IH_TYPE_STANDALONE, IH_COMP_NONE) + raw_name

    return header(zlib.crc32(header(0)) & 0xFFFFFFFF) + payload


def do_elf(args, raw):
    entry, phs = program_headers(raw)
    if args.exec:
        raw, old_type, fixed_paddr, fixed_shdr = make_executable(raw)
        print(f"e_type 0x{old_type:X} -> 0x2 (ET_EXEC); p_paddr fixed {fixed_paddr}; sh_addr fixed {fixed_shdr}")
    entry, phs = program_headers(raw)
    print(f"ELF32 entry 0x{entry:08X}, {len(phs)} program headers")
    if args.entry is not None and entry != args.entry:
        raise ImageError(f"entry is 0x{entry:08X}, expected 0x{args.entry:08X}")
    for p in phs:
        if p["type"] != PT_LOAD:
            continue
        print(f"  LOAD off=0x{p['off']:06X} vaddr=0x{p['vaddr']:08X} paddr=0x{p['paddr']:08X} "
              f"filesz=0x{p['filesz']:06X} memsz=0x{p['memsz']:06X}")
        if p["paddr"] != p["vaddr"]:
            raise ImageError(f"segment p_paddr 0x{p['paddr']:08X} != p_vaddr 0x{p['vaddr']:08X}")
        if args.slot and p["off"] + p["filesz"] > args.slot:
            raise ImageError(f"LOAD segment runs past the slot: 0x{p['off']:X} + 0x{p['filesz']:X}")
    if args.slot:
        if len(raw) > args.slot:
            raise ImageError(f"ELF is {len(raw)} bytes, the slot holds {args.slot}")
        out = raw + b"\x00" * (args.slot - len(raw))
        print(f"padded {args.slot - len(raw)} bytes with 0x00")
    else:
        out = raw
    with open(args.out, "wb") as f:
        f.write(out)
    print(f"{args.out}: {len(out)} bytes")
    return 0


def do_uimg(args, raw):
    entry, _phs = program_headers(raw)
    if args.entry is not None and entry != args.entry:
        raise ImageError(f"entry is 0x{entry:08X}, expected 0x{args.entry:08X}")
    base, payload = memory_image(raw)
    if args.entry is not None and base != args.entry:
        raise ImageError(f"image starts at 0x{base:08X}, expected 0x{args.entry:08X}")
    name = args.name or os.path.basename(args.out).rsplit(".", 1)[0]
    stamp = int(os.environ.get("SOURCE_DATE_EPOCH", "0"))
    out = make_uimage(payload, base, entry, name, stamp)
    with open(args.out, "wb") as f:
        f.write(out)
    print(f"{args.out}: {len(out)} bytes, load 0x{base:08X}, entry 0x{entry:08X}, "
          f"type standalone (IH_OS_U_BOOT)")
    return 0


def do_lzma_or_raw(args, raw):
    if raw[:4] != b"\xbe\x00\x00\xea":
        raise ImageError(f"first word {raw[:4].hex()} is not 'b reset' - the link base is probably wrong")
    limit = args.slot if args.mode == "raw" else (MAX_UNC_256 if args.slot <= SLOT_256 else MAX_UNC_512)
    if len(raw) > limit:
        raise ImageError(f"uncompressed {len(raw)} bytes exceed the limit 0x{limit:X}")
    if args.mode == "raw":
        out = raw + b"\xff" * (args.slot - len(raw))
        print(f"raw image, padded with 0xFF to {args.slot} bytes")
    else:
        filters = [{
            "id": lzma.FILTER_LZMA1, "dict_size": DICT_SIZE,
            "lc": 3, "lp": 0, "pb": 2, "mode": lzma.MODE_NORMAL,
            "nice_len": 64, "mf": lzma.MF_BT4, "depth": 0,
        }]
        comp = bytearray(lzma.compress(raw, format=lzma.FORMAT_ALONE, filters=filters))
        comp[5:13] = struct.pack("<Q", len(raw))
        if len(comp) > args.slot:
            raise ImageError(f"compressed {len(comp)} bytes do not fit in {args.slot}")
        out = bytes(comp) + b"\xff" * (args.slot - len(comp))
        back = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(out)
        if back != raw:
            raise ImageError("the compressed image does not round-trip")
        print(f"LZMA-Alone stream, padded with 0xFF to {args.slot} bytes")
    with open(args.out, "wb") as f:
        f.write(out)
    print(f"{args.out}: {len(out)} bytes")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--mode", required=True, choices=("elf", "uimg", "lzma", "raw"))
    ap.add_argument("--slot", type=lambda s: int(s, 0), default=0,
                    help="slot size in bytes; 0 keeps the file as it is")
    ap.add_argument("--entry", type=lambda s: int(s, 0), default=None,
                    help="entry point the ELF must have")
    ap.add_argument("--exec", action="store_true",
                    help="rewrite the ELF for a stock bootelf (ET_EXEC, p_paddr, sh_addr)")
    ap.add_argument("--name", help="uImage name, 31 bytes at most")
    ap.add_argument("infile")
    ap.add_argument("out")
    args = ap.parse_args(argv)

    if args.mode in ("elf", "uimg") and args.slot and args.slot not in (SLOT_256, SLOT_512):
        print(f"wma302_slot: unknown slot size 0x{args.slot:X}", file=sys.stderr)
        return 2
    if args.mode in ("lzma", "raw") and not args.slot:
        print(f"wma302_slot: --mode {args.mode} needs --slot", file=sys.stderr)
        return 2

    try:
        with open(args.infile, "rb") as f:
            raw = f.read()
        if args.mode == "elf":
            return do_elf(args, raw)
        if args.mode == "uimg":
            return do_uimg(args, raw)
        return do_lzma_or_raw(args, raw)
    except (OSError, ImageError) as e:
        print(f"wma302_slot: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
