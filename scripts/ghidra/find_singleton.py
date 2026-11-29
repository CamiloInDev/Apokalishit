"""Local static helper: locate the GLOBAL CONSTANTS singleton in memory.

Every field is read as [base + k*4]; the loader (0x14086b2b0) gives the field
order. So we collect all RIP-relative float refs in a wide data window and look
for the base that makes the most field offsets line up."""
import struct, sys
sys.path.insert(0, r"C:\Users\Usuario\AppData\Local\Temp\opencode")
import pe_xref

PATH = r"C:\Program Files (x86)\Steam\steamapps\common\Kenshi\kenshi_x64.exe"
BASE = 0x140000000
LO, HI = 0x142100000, 0x142300000

# field index -> name (from the loader at 0x14086b2b0)
FIELDS = {
    4: "blunt damage 1", 5: "blunt damage 99", 6: "cut damage 1", 7: "cut damage 99",
    8: "bow damage 1", 9: "bow damage 99", 10: "pierce damage multiplier",
    11: "stumble damage max", 12: "damage resistance min", 13: "damage resistance max",
    14: "stun recovery rate", 15: "blood recovery rate", 16: "attack chance factor",
    17: "base block chance", 18: "block chance reduction /10lvl", 19: "block chance increase /10lvl",
    20: "degeneration mult 1", 21: "degeneration mult 99", 65: "unarmed damage mult",
    68: "weight strength diff 1x", 69: "weight strength diff max",
    74: "encumbrance base",
}

data, secs = pe_xref.load()
name, tv, ts, tr, rsz = [s for s in secs if s[0] == ".text"][0]
text = data[tr:tr + rsz]

refs = {}
for i in range(len(text) - 7):
    if text[i] not in (0x48, 0x4C, 0x49, 0x44, 0x4A, 0x4D, 0xF3):
        continue
    modrm = text[i + 2] if text[i] != 0xF3 else text[i + 3]
    off = 3 if text[i] != 0xF3 else 4
    if modrm & 0xC7 != 0x05:
        continue
    disp = struct.unpack_from("<i", text, i + off)[0]
    tgt = BASE + tv + i + off + 4 + disp
    if LO <= tgt < HI:
        refs.setdefault(tgt, []).append(BASE + tv + i)

print("window refs:", len(refs))
best = []
for tgt in refs:
    for idx in FIELDS:
        base = tgt - idx * 4
        score = sum(1 for k in FIELDS if (base + k * 4) in refs)
        if score >= 5:
            best.append((score, base))
best.sort(reverse=True)
shown = set()
for score, base in best[:40]:
    if base in shown:
        continue
    shown.add(base)
    hit = sorted(k for k in FIELDS if (base + k * 4) in refs)
    print("  base=0x%X score=%d  %s" % (base, score, [FIELDS[k] for k in hit]))
