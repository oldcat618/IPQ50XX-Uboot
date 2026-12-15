#!/usr/bin/env python3
# tools/elftombn.py -- build.sh 兼容垫片。
#
# build.sh 的非 WMA302 分支调用:
#   python3 -B tools/elftombn.py -f ./u-boot.strip -o ./u-boot.mbn -v <ver> -p <plat>
# 但仓库里从来没有提交过真正的 elftombn.py —— 任何平台级/全设备构建都在这一步
# 12 台全挂（CI 实测 2026-12-14）。发版流水线 release-tools/ci-build.sh 用的
# 是 release-tools/appsbl_packager.py（维护者重写的 APPSBL 打包器），本垫片
# 就是把 build.sh 的调用转发过去，让两条流水线共用同一套打包逻辑。
#
# 输入形状差异（这是第二个坑）：
#   ci-build.sh  给 packager 喂的是 objcopy 过的 u-boot.bin
#                —— 恰好 1 个 LOAD + 1 个 GNU_STACK，天然满足契约；
#   build.sh     给的是 strip 过的 u-boot ELF
#                —— 多个 LOAD、带节表、带 RELRO，packager 直接拒收。
# 所以契约不符时按 "PT_LOAD 并成一整段连续镜像" 重排一次（等价于 objcopy -O
# binary 再套一个最小 ELF 头），这是所有 QCA APPSBL 加载器的通用形状。
#
# 支持范围：
#   v3 = ipq5018 APPSBL（入口 0x4A920000，本仓库所有 ipq5018 机型的 TEXT_BASE）
#   v6 = ipq6018 APPSBL（入口 0x4A400000）
#   其它平台（ipq53xx/ipq807x/ipq95xx）packager 没有对应契约，明确报错。

import argparse
import pathlib
import struct
import sys

PT_LOAD = 1
PT_GNU_STACK = 0x6474E551
ELF32_HEADER_SIZE = 52
ELF32_PHDR_SIZE = 32
EH = struct.Struct("<16sHHIIIIIHHHHHH")
PH = struct.Struct("<IIIIIIII")

# 与 appsbl_packager 的契约常量保持一致（加载窗口/对齐）
CONTRACT = {
    3: {"entry": 0x4A920000, "sdram_end": 0x4AA00000, "align": 0x1000},
    6: {"entry": 0x4A400000, "sdram_end": 0x4A500000, "align": 0x20},
}


def _load_segments(data):
    """返回 [(vaddr, filesz, bytes), ...]，按 vaddr 排序。"""
    if len(data) < ELF32_HEADER_SIZE or data[:7] != b"\x7fELF\x01\x01\x01":
        raise ValueError("不是 ELF32 小端")
    fields = EH.unpack_from(data)
    entry, phoff = fields[4], fields[5]
    phentsize, phnum = fields[9], fields[10]
    if phentsize != ELF32_PHDR_SIZE or phnum == 0:
        raise ValueError("program header 表几何不符")
    segs = []
    for i in range(phnum):
        o = phoff + i * phentsize
        if o + ELF32_PHDR_SIZE > len(data):
            break
        p_type, p_off, p_va, p_pa, p_fsz, p_msz, p_fl, p_al = PH.unpack_from(data, o)
        if p_type != PT_LOAD or p_fsz == 0:
            continue
        if p_off + p_fsz > len(data):
            raise ValueError("LOAD 段越界")
        segs.append((p_va, p_fsz, data[p_off:p_off + p_fsz]))
    if not segs:
        raise ValueError("没有可用的 PT_LOAD 段")
    segs.sort(key=lambda s: s[0])
    return entry, segs


def _flatten(segs):
    """把多个 LOAD 拼成一整段连续镜像（空隙补 0），返回 (base, blob)。"""
    base = segs[0][0]
    end = max(va + fsz for va, fsz, _ in segs)
    blob = bytearray(end - base)
    for va, fsz, payload in segs:
        blob[va - base:va - base + fsz] = payload
    return base, bytes(blob)


def _build_elf(entry, base, blob, align):
    """生成 objcopy -O binary 等价形状：1 个 LOAD + 1 个空 GNU_STACK。"""
    ident = b"\x7fELF\x01\x01\x01" + b"\x00" * 9
    phoff = ELF32_HEADER_SIZE
    p_off = phoff + 2 * ELF32_PHDR_SIZE
    pad = (-p_off) % align
    p_off += pad
    eh = EH.pack(ident, 2, 40, 1, entry, phoff, 0, 0x05000000,
                 ELF32_HEADER_SIZE, ELF32_PHDR_SIZE, 2, 40, 0, 0)
    ph1 = PH.pack(PT_LOAD, p_off, base, base, len(blob), len(blob), 7, align)
    ph2 = PH.pack(PT_GNU_STACK, 0, 0, 0, 0, 0, 7, 0x10)
    head = eh + ph1 + ph2
    return head + b"\x00" * (p_off - len(head)) + blob


def _fallback(data, mbn_version, reason):
    spec = CONTRACT.get(mbn_version)
    if spec is None:
        raise ValueError("平台没有 MBN 契约（%s）" % reason)
    entry, segs = _load_segments(data)
    if entry != spec["entry"]:
        raise ValueError("入口 0x%08X 不是 0x%08X（%s）"
                         % (entry, spec["entry"], reason))
    base, blob = _flatten(segs)
    if base + len(blob) > spec["sdram_end"]:
        raise ValueError("镜像 0x%X B 超出 SDRAM 窗口（%s）" % (len(blob), reason))
    return _build_elf(entry, base, blob, spec["align"])


def main():
    ap = argparse.ArgumentParser(
        description="ELF -> APPSBL MBN (shim over release-tools/appsbl_packager.py)")
    ap.add_argument("-f", "--input", required=True)
    ap.add_argument("-o", "--output", required=True)
    ap.add_argument("-v", "--mbn-version", required=True, type=int)
    ap.add_argument("-p", "--platform", required=True)
    a = ap.parse_args()

    # __file__ = <repo>/u-boot-2016/tools/elftombn.py
    here = pathlib.Path(__file__).resolve()
    release_tools = here.parents[2] / "release-tools"
    if not (release_tools / "appsbl_packager.py").is_file():
        print("elftombn: 找不到 release-tools/appsbl_packager.py（应在仓库根下）",
              file=sys.stderr)
        return 2
    sys.path.insert(0, str(release_tools))
    import appsbl_packager as pack

    data = pathlib.Path(a.input).read_bytes()
    try:
        mbn = pack.package_elf(data, mbn_version=a.mbn_version)
        shape = "契约形状（objcopy 产物）"
    except pack.PackError as exc:
        try:
            data = _fallback(data, a.mbn_version, str(exc))
            mbn = pack.package_elf(data, mbn_version=a.mbn_version)
            shape = "已重排（原 ELF 多 LOAD：%s）" % exc
        except (ValueError, pack.PackError) as exc2:
            print("elftombn: %s mbn v%d: %s" % (a.platform, a.mbn_version, exc2),
                  file=sys.stderr)
            return 2

    out = pathlib.Path(a.output)
    out.write_bytes(mbn)
    print("elftombn: %s %d bytes (mbn v%d, %s, %s)"
          % (out, len(mbn), a.mbn_version, a.platform, shape))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
