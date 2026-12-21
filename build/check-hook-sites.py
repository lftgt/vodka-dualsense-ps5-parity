# check-hook-sites.py <title executable>
#
# Static check of the DualSense PS5-parity module's hook sites, without
# starting the game: the bytes every hook compares before it is placed
# (crates/larp-hle/src/modules/gameinput/dualsense/*.rs in skuza-oss/vodka
# with PR #544), read from the title's image on disk.
#
# Usage:  python check-hook-sites.py "D:\Games\GTA6.Xbox\game_scarlett_master.exe"
# Every site should print OK. A DIFF line means that hook would be refused
# ("DualSense: ...: not placed") on this title build.
#
# The addresses and bytes below are for the title build the patch was written
# for, the same one larp-hle's mouselook::BUILD names. They were checked
# against VODKA 0.8.1 + PR #544 (merge commit 8d73158a).
import struct
import sys

path = sys.argv[1]
data = open(path, "rb").read()
pe = struct.unpack_from("<I", data, 0x3C)[0]
assert data[pe:pe + 4] == b"PE\0\0"
nsec = struct.unpack_from("<H", data, pe + 6)[0]
opt = pe + 24
magic = struct.unpack_from("<H", data, opt)[0]
base = struct.unpack_from("<Q" if magic == 0x20B else "<I", data, opt + 24 if magic == 0x20B else opt + 28)[0]
sections = []
for i in range(nsec):
    at = opt + struct.unpack_from("<H", data, pe + 20)[0] + 40 * i
    vsize, vaddr, rsize, raddr = struct.unpack_from("<IIII", data, at + 8)
    sections.append((vaddr, max(vsize, rsize), raddr))


def offset(rva):
    for vaddr, size, raddr in sections:
        if vaddr <= rva < vaddr + size:
            return raddr + (rva - vaddr)
    raise SystemExit("rva %#x is in no section" % rva)


# (what, rva, expected bytes, or ("pointer", rva the slot must hold as base+rva))
SITES = [
    ("mod.rs        pad apply slot", 0x65F1CF0, ("pointer", 0xC16250)),
    ("haptics.rs    Haptics_XBOX_Gain name", 0x5AD0DD4, bytes([0xBA, 0x1B, 0x18, 0x13, 0xF6])),
    ("haptics.rs    mixer output step", 0x4E59960, bytes([0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0xA0, 0x00, 0x00, 0x00, 0x48, 0x8B, 0xB1, 0xB0, 0x07, 0x00, 0x00])),
    ("notch.rs      producer call", 0xD1AB6A, bytes([0xE8, 0xA1, 0x09, 0x00, 0x00])),
    ("limiter.rs    gate call", 0x381FEE6, bytes([0xE8, 0xA5, 0x75, 0x78, 0x01])),
    ("limiter.rs    stamp (after the call)", 0x381FEE6 + 5, bytes([0x48, 0x89, 0xF9, 0x89, 0xAE, 0x14, 0x01, 0x00, 0x00])),
    ("rumble.rs     rumble curve", 0x43A2BA0, bytes([0xC5, 0xFA, 0x10, 0x05, 0x30, 0x43, 0xC2, 0x01, 0xC5, 0xE8, 0x57, 0xD2, 0xC5, 0xFA, 0x5D, 0xC1])),
    ("rumble.rs     shake submit", 0x112D920, bytes([0x48, 0x83, 0xEC, 0x38, 0xC5, 0xF2, 0x59, 0x05, 0x64, 0xA8, 0x71, 0x05])),
    ("rumble.rs     rumble tracks", 0x2234860, bytes([0x48, 0x83, 0xEC, 0x38, 0xC5, 0xF2, 0x59, 0x05, 0x24, 0x39, 0x61, 0x04])),
    ("speaker.rs    mix group makers call", 0x1D2DD9D, bytes([0xE8, 0x2E, 0x52, 0xF8, 0x03])),
    ("speaker.rs    selector 6 fallback", 0x4DE69CF, bytes([0xBF, 0x02, 0x00, 0x00, 0x00])),
    ("speaker.rs    group lookup call", 0x4DE6AB3, bytes([0xE8, 0x98, 0x07, 0x00, 0x00])),
    ("speaker.rs    selector 6 jump", 0x4DE6BC0, bytes([0x0F, 0x84, 0xF6, 0x03, 0x00, 0x00])),
    ("speaker.rs    sound send", 0x4DE7800, bytes([0x48, 0x83, 0xEC, 0x48, 0x83, 0xF9, 0xFF, 0x74])),
    ("vehicle.rs    settings lookup", 0x83CA10, bytes([0xFF, 0xC9, 0x83, 0xF9, 0x04, 0x77, 0x1B])),
    ("speaker.rs    scanner store (LARP_DS_LOG)", 0xB9A3BD, bytes([0x66, 0x41, 0x89, 0x84, 0x24, 0x82, 0x03, 0x00, 0x00])),
]

out = getattr(sys.stdout, "buffer", sys.stdout)
out.write(("image base %#x, %d sections\n" % (base, nsec)).encode())
bad = 0
for what, rva, want in SITES:
    at = offset(rva)
    if isinstance(want, tuple):
        got = struct.unpack_from("<Q", data, at)[0]
        ok = got == base + want[1]
        shown = "%#x (want base+%#x)" % (got, want[1])
    else:
        got = data[at:at + len(want)]
        ok = got == want
        shown = " ".join("%02x" % b for b in got)
    bad += not ok
    out.write(("%s %-42s rva %#010x  %s\n" % ("OK  " if ok else "DIFF", what, rva, shown)).encode())
out.write(("%d of %d sites differ\n" % (bad, len(SITES))).encode())
sys.exit(1 if bad else 0)
