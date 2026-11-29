"""Local static helper: find code that touches a struct displacement.

Scans .text for MOVSS/MOVSD/MOVUPS-style instructions whose disp32 equals a
given offset, e.g. 0x114 (armour cut-resistance slot seen in the tooltip).
Reports the instruction addresses so the containing function can be decompiled.
"""
import struct, sys
sys.path.insert(0, r"C:\Users\Usuario\AppData\Local\Temp\opencode")
import pe_xref

PATH = r"C:\Program Files (x86)\Steam\steamapps\common\Kenshi\kenshi_x64.exe"
BASE = 0x140000000

data, secs = pe_xref.load()
name, tv, ts, tr, rsz = [s for s in secs if s[0] == ".text"][0]
text = data[tr:tr + rsz]

def scan_disp(disp, prefixes=((0xF3, 0x0F, 0x11), (0xF3, 0x0F, 0x10), (0x0F, 0x11), (0x0F, 0x10))):
    pat = struct.pack("<i", disp)
    hits = []
    start = 0
    while True:
        i = text.find(pat, start)
        if i < 0:
            break
        start = i + 1
        # instruction layout: prefix bytes, then modrm (mod=10 -> disp32), then disp
        modrm = text[i - 1]
        if modrm & 0xC0 != 0x80 or modrm & 0x07 == 0x04:
            continue
        for plen, pre in ((3, prefixes[0]), (3, prefixes[1]), (2, prefixes[2]), (2, prefixes[3])):
            if i - 1 - plen < 0:
                continue
            if tuple(text[i - 1 - plen:i - 1]) == pre:
                hits.append((tv + i - 1 - plen, pre))
    return hits

if __name__ == "__main__":
    for a in sys.argv[1:]:
        disp = int(a, 16)
        hits = scan_disp(disp)
        print("== disp 0x%X : %d hits" % (disp, len(hits)))
        for va, pre in hits[:40]:
            print("   0x%X  (%s)" % (BASE + va, " ".join("%02X" % b for b in pre)))
