#!/usr/bin/env python3
"""校验 WMA302 构建产物。

用法: python3 verify_slot.py bin/<版本>

主产物 *.appsbl.bin 必须是 512 KiB 的 ELF32 小端、入口 0x4A920000、
所有 LOAD 段落在槽内 —— 这就是原厂 0:APPSBL 的格式（实测自 appsbl-stock.bin）。

可选 *.normal_boot.bin 是另一套镜像（LZMA，链 0x49900000），有就顺带校验。

任一项不符返回 1。
"""
import glob
import lzma
import os
import struct
import sys

APPSBL_SLOT = 0x80000        # 524288
APPSBL_ENTRY = 0x4A920000
NORMAL_SLOT = 0x40000        # 262144
B_RESET = b"\xbe\x00\x00\xea"


def fail(msg):
    print("!! %s" % msg)
    return False


def check_elf(path, slot, want_entry, tag):
    ok = True
    size = os.path.getsize(path)
    with open(path, "rb") as f:
        d = f.read()

    print("%-12s %8d B  头 %s" % (tag, size, d[:4].hex()))
    if size != slot:
        ok = fail("%s 大小应为 %d，实际 %d" % (tag, slot, size))
    if d[:4] != b"\x7fELF":
        return fail("%s 不是 ELF（头 %s）" % (tag, d[:4].hex()))
    if d[4] != 1 or d[5] != 1:
        return fail("%s 不是 ELF32 小端（class=%d data=%d）" % (tag, d[4], d[5]))

    entry, phoff = struct.unpack_from("<II", d, 24)
    phentsize, phnum = struct.unpack_from("<HH", d, 42)
    print("             ELF32 入口 0x%08X，%d 个 phdr" % (entry, phnum))

    if entry != want_entry:
        ok = fail("%s 入口应为 0x%08X，实际 0x%08X" % (tag, want_entry, entry))

    loads = 0
    for i in range(phnum):
        o = phoff + i * phentsize
        if o + 32 > len(d):
            ok = fail("%s program header 越界" % tag)
            break
        p_type, p_off, p_va, p_pa, p_fsz, p_msz, p_fl, p_al = struct.unpack_from("<8I", d, o)
        if p_type != 1:      # PT_LOAD
            continue
        loads += 1
        print("             LOAD off=0x%06X vaddr=0x%08X filesz=0x%06X memsz=0x%06X"
              % (p_off, p_va, p_fsz, p_msz))
        if p_off + p_fsz > slot:
            ok = fail("%s LOAD 段越界：0x%X+0x%X > 0x%X" % (tag, p_off, p_fsz, slot))
        if p_va < want_entry:
            ok = fail("%s LOAD vaddr 0x%08X 低于入口 0x%08X" % (tag, p_va, want_entry))

    if loads == 0:
        ok = fail("%s 没有 LOAD 段" % tag)
    return ok


def check_lzma(path, want_size, tag):
    ok = True
    size = os.path.getsize(path)
    with open(path, "rb") as f:
        d = f.read()

    print("%-12s %8d B  头 %s" % (tag, size, d[:5].hex()))
    if size != want_size:
        ok = fail("%s 大小应为 %d，实际 %d" % (tag, want_size, size))
    if d[:5] != b"\x5d\x00\x00\x80\x00":
        return fail("%s 不是 LZMA-Alone" % tag)

    declared = struct.unpack("<Q", d[5:13])[0]
    try:
        raw = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(d)
    except Exception as e:
        return fail("%s 解压失败: %s" % (tag, e))

    print("             解压 %d B（声明 %d B）首字 %s" % (len(raw), declared, raw[:4].hex()))
    if len(raw) != declared:
        ok = fail("%s 解压长度与声明不一致" % tag)
    if raw[:4] != B_RESET:
        ok = fail("%s 首字不是 b reset" % tag)
    return ok


def main(argv):
    if len(argv) < 1:
        print(__doc__)
        return 1
    out = argv[0]
    if not os.path.isdir(out):
        fail("目录不存在: %s" % out)
        return 1

    print("=== 输出目录 ===")
    for f in sorted(os.listdir(out)):
        print("  %-56s %8d" % (f, os.path.getsize(os.path.join(out, f))))
    print()

    def pick(pat):
        hits = sorted(glob.glob(os.path.join(out, pat)))
        return hits[0] if hits else None

    appsbl = pick("*.appsbl.bin")
    if not appsbl:
        fail("没有找到 *.appsbl.bin")
        return 1

    ok = check_elf(appsbl, APPSBL_SLOT, APPSBL_ENTRY, "APPSBL")

    normal = pick("*.normal_boot.bin")
    if normal:
        ok = check_lzma(normal, NORMAL_SLOT, "normal_boot") and ok
    else:
        print("normal_boot  未产出（本目标只做 APPSBL）")

    print()
    print("结果: %s" % ("通过" if ok else "失败"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
