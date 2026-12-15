#!/usr/bin/env python3
"""u-boot.bin -> TP-Link / QCA 槽镜像（LZMA-Alone，补 0xFF 到槽大小）。

两个槽位，内容格式相同，只有大小不同：

  0x40000 (256 KiB)  0:normal_boot   @ 0x700000   二级 U-Boot（A 槽）
  0x80000 (512 KiB)  0:APPSBL        @ 0x2A0000   SBL 之后那一级（QCA 叫法）

用法:
  python3 pack_slot.py u-boot.bin out.bin                       # 256 KiB, LZMA
  python3 pack_slot.py --slot 0x80000 u-boot.bin out.bin        # 512 KiB, LZMA
  python3 pack_slot.py --slot 0x80000 --raw u-boot.bin out.bin  # 512 KiB, 裸镜像

--raw 不做压缩，只补 0xFF 到槽大小。用于原厂槽里其实是裸镜像的情况：
U-Boot 未压缩 516776 B 时，512 KiB 槽仍富余 7512 B。

输入必须是裸二进制（u-boot.bin），不是 ELF、不是 MBN、不是已有槽镜像。

硬约束：
  - 槽内容必须是 LZMA-Alone 流（没有裸镜像回退）
  - 链接基址必须是 0x49900000（见 include/configs/ipq5018.h 的 WMA302 分支）
  - 解压后上限：256 KiB 槽按 640 KiB 卡（保守值），512 KiB 槽按 1.125 MiB 卡
"""
import lzma
import os
import struct
import sys

SLOT_256 = 0x40000           # 262144，normal_boot / normal_boot_bak
SLOT_512 = 0x80000           # 524288，0:APPSBL / 0:APPSBL_1
DICT_SIZE = 0x800000         # 与原厂一致: 8 MB

# 解压后上限。256 KiB 槽的 640 KiB 来自早前分析（保守值，未见一级固件直接证据）；
# 512 KiB 槽按 0x49900000 -> 0x49A20000 之间实际可用的 1.125 MiB 卡。
MAX_UNC_256 = 0xA0000
MAX_UNC_512 = 0x120000


def usage():
    print(__doc__)


def main(argv):
    slot = SLOT_256
    raw_mode = False
    pos = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--raw":
            raw_mode = True
        elif a == "--slot":
            i += 1
            if i >= len(argv):
                print("!! --slot 后面要跟大小，例如 0x80000")
                return 1
            try:
                slot = int(argv[i], 0)
            except ValueError:
                print("!! 无法解析槽大小: %r" % argv[i])
                return 1
        elif a in ("-h", "--help"):
            usage()
            return 0
        else:
            pos.append(a)
        i += 1

    if len(pos) < 2:
        usage()
        return 1

    if slot not in (SLOT_256, SLOT_512):
        print("!! 不认识的槽大小 0x%x，只支持 0x40000 / 0x80000" % slot)
        return 1

    max_unc = MAX_UNC_256 if slot == SLOT_256 else MAX_UNC_512

    src, dst = pos[0], pos[1]
    raw = open(src, "rb").read()
    print("输入 %s  %d B  槽 0x%x (%d B)" % (src, len(raw), slot, slot))

    if raw[:4] == b"\x7fELF":
        print("!! %s 是 ELF，一级不认 ELF，只认 objcopy 出来的裸二进制。" % src)
        print("   请改用同一目录下的 u-boot.bin（或 *.u-boot.bin）：")
        print("     arm-openwrt-linux-objcopy -O binary u-boot u-boot.bin")
        return 1

    if not raw_mode and raw[:5] == b"\x5d\x00\x00\x80\x00":
        print("!! %s 已经是 LZMA-Alone 槽镜像，不要二次压缩。" % src)
        return 1

    limit = slot if raw_mode else max_unc
    if len(raw) > limit:
        print("!! 未压缩 %d B 超过 0x%x（0x%x 槽的上限），装不下" % (len(raw), limit, slot))
        print("   WMA302 的 CONFIG_SYS_TEXT_BASE 必须是 0x49900000")
        print("   （include/configs/ipq5018.h 里的 TPLINK_WMA302 分支），")
        print("   链在 0x4A920000 会多占 2 MB，直接超限。")
        return 1

    # U-Boot 镜像第一个字是异常向量表的 b reset（0xEA0000BE，小端 be 00 00 ea）。
    # 不是这个值说明 objcopy 的起点不是 TEXT_BASE，链基址多半错了。
    if raw[:4] != b"\xbe\x00\x00\xea":
        print("!! 首 4 字节 %s 不是 'b reset'（be 00 00 ea）" % raw[:4].hex())
        print("   检查 CONFIG_SYS_TEXT_BASE 是否为 0x49900000，")
        print("   以及是否喂进来的是 objcopy 产物而不是别的段。")
        return 1

    if raw_mode:
        out = raw + b"\xff" * (slot - len(raw))
        os.makedirs(os.path.dirname(dst) or ".", exist_ok=True)
        with open(dst, "wb") as f:
            f.write(out)
        print("裸镜像      %d B（未压缩）" % len(raw))
        print("填充        %d B 0xFF" % (slot - len(raw)))
        print("输出 %s  %d B（槽占用 %.1f%%）" % (dst, len(out), 100.0 * len(raw) / slot))
        return 0

    filters = [{
        "id": lzma.FILTER_LZMA1,
        "dict_size": DICT_SIZE,
        "lc": 3, "lp": 0, "pb": 2,
        "mode": lzma.MODE_NORMAL,
        "nice_len": 64, "mf": lzma.MF_BT4, "depth": 0,
    }]
    comp = bytearray(lzma.compress(raw, format=lzma.FORMAT_ALONE, filters=filters))
    # Python 写的是「未知长度」0xFFFF..，必须改回真实长度
    comp[5:13] = struct.pack("<Q", len(raw))
    assert comp[:5] == b"\x5d\x00\x00\x80\x00", comp[:5].hex()

    if len(comp) > slot:
        print("!! 压缩后 %d B 超过槽大小 %d（差 %d B）" % (len(comp), slot, len(comp) - slot))
        return 1

    out = bytes(comp) + b"\xff" * (slot - len(comp))
    os.makedirs(os.path.dirname(dst) or ".", exist_ok=True)
    with open(dst, "wb") as f:
        f.write(out)

    print("压缩流      %d B  (dict=8MB, lc3/lp0/pb2, nice64/depth0)" % len(comp))
    print("填充        %d B 0xFF" % (slot - len(comp)))
    print("输出 %s  %d B（槽占用 %.1f%%）" % (dst, len(out), 100.0 * len(comp) / slot))

    # 往返校验
    back = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(out)
    print("往返校验    %s (%d B)" % ("OK" if back == raw else "失败", len(back)))
    return 0 if back == raw else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
