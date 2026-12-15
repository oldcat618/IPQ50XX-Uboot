#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
import os, struct, sys, unittest, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wma302_slot as w

BASE = 0x49900000
BODY = b"\xbe\x00\x00\xea" + b"\x11\x22\x33\x44" * 8


def fake_pie_elf(load=BASE, entry=None, body=BODY):
    """A PIE ELF32 like the one this tree links: ET_DYN, p_paddr = 0, sh_addr = 0."""
    entry = load if entry is None else entry
    ehdr = b"\x7fELF\x01\x01\x01" + bytes(9) + struct.pack(
        "<HHIIIIIHHHHHH", 3, 40, 1, entry, 52, 0, 0, 52, 32, 1, 40, 1, 0)
    off = 52 + 32
    phs = struct.pack("<8I", 1, off, load, 0, len(body), len(body) + 64, 7, 0x10000)
    shoff = off + len(body)
    # one PROGBITS section that the stock bootelf would load through sh_addr
    sh = struct.pack("<10I", 0, 1, 0x2, 0, off, len(body), 0, 0, 4, 0)
    ehdr = ehdr[:32] + struct.pack("<I", shoff) + ehdr[36:]
    return ehdr + phs + body + sh


class Test(unittest.TestCase):
    def test_elf_header(self):
        raw = fake_pie_elf()
        e_type, entry, _pho, _phe, _phn, _sho, _she, _shn = w.elf_header(raw)
        self.assertEqual(e_type, 3)                      # ET_DYN, the PIE default
        self.assertEqual(entry, BASE)

    def test_make_executable(self):
        raw, old_type, fixed_paddr, fixed_shdr = w.make_executable(fake_pie_elf())
        self.assertEqual(old_type, 3)
        e_type, entry, phoff, phentsize, phnum, shoff, shentsize, shnum = w.elf_header(raw)
        self.assertEqual(e_type, 2)                      # ET_EXEC
        self.assertEqual(entry, BASE)
        _t, phs = w.program_headers(raw)
        loads = [p for p in phs if p["type"] == w.PT_LOAD]
        self.assertTrue(loads)
        for p in loads:
            self.assertEqual(p["paddr"], p["vaddr"])     # bootelf copies here
        self.assertGreaterEqual(fixed_paddr, 1)
        self.assertGreaterEqual(fixed_shdr, 1)

    def test_memory_image(self):
        base, img = w.memory_image(fake_pie_elf())
        self.assertEqual(base, BASE)
        self.assertEqual(img, BODY)

    def test_uimage_header(self):
        _base, payload = w.memory_image(fake_pie_elf())
        img = w.make_uimage(payload, BASE, BASE, "wma302-ram", timestamp=7)
        magic, hcrc, ts, size, load, ep, dcrc, os_, arch, typ, comp = struct.unpack_from(">7I4B", img)
        self.assertEqual((magic, ts, size, load, ep), (w.IH_MAGIC, 7, len(payload), BASE, BASE))
        self.assertEqual((os_, arch, typ, comp), (w.IH_OS_U_BOOT, w.IH_ARCH_ARM, w.IH_TYPE_STANDALONE, 0))
        self.assertEqual(dcrc, zlib.crc32(img[64:]) & 0xFFFFFFFF)
        zeroed = img[:4] + bytes(4) + img[8:64]
        self.assertEqual(hcrc, zlib.crc32(zeroed) & 0xFFFFFFFF)
        self.assertEqual(img[64:], payload)

    def test_not_elf(self):
        with self.assertRaises(w.ImageError):
            w.elf_header(b"hello" * 20)

    def test_no_load_segment(self):
        ehdr = b"\x7fELF\x01\x01\x01" + bytes(9) + struct.pack(
            "<HHIIIIIHHHHHH", 2, 40, 1, BASE, 52, 0, 0, 52, 32, 0, 64, 0, 0)
        with self.assertRaises(w.ImageError):
            w.memory_image(ehdr)


if __name__ == "__main__":
    unittest.main()
