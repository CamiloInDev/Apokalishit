"""Local static helper for the R.E.A. workflow (not versioned).

Parses kenshi_x64.exe PE headers, finds ASCII strings, and locates
RIP-relative references to a virtual address inside .text.
Prints RVAs; the game VA is 0x140000000 + RVA.
"""
import struct, sys, re

PATH = r"C:\Program Files (x86)\Steam\steamapps\common\Kenshi\kenshi_x64.exe"

def load():
    data = open(PATH, "rb").read()
    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    nsec = struct.unpack_from("<H", data, e_lfanew + 6)[0]
    opt_size = struct.unpack_from("<H", data, e_lfanew + 20)[0]
    sec_off = e_lfanew + 24 + opt_size
    secs = []
    for i in range(nsec):
        o = sec_off + 40 * i
        name = data[o:o + 8].rstrip(b"\0").decode("latin1")
        vsize, vaddr, rawsize, rawptr = struct.unpack_from("<IIII", data, o + 8)
        secs.append((name, vaddr, vsize, rawptr, rawsize))
    return data, secs

def rva2off(secs, rva):
    for name, vaddr, vsize, rawptr, rawsize in secs:
        if vaddr <= rva < vaddr + max(vsize, rawsize):
            return rawptr + (rva - vaddr)
    return None

def off2rva(secs, off):
    for name, vaddr, vsize, rawptr, rawsize in secs:
        if rawptr <= off < rawptr + rawsize:
            return vaddr + (off - rawptr)
    return None

def find_strings(data, secs, needle):
    hits = []
    b = needle.encode()
    start = 0
    while True:
        i = data.find(b, start)
        if i < 0:
            break
        start = i + 1
        # must be NUL-terminated and preceded by NUL or non-printable (string start)
        if data[i + len(b):i + len(b) + 1] != b"\0":
            continue
        if i > 0 and 32 <= data[i - 1] < 127:
            continue
        rva = off2rva(secs, i)
        if rva:
            hits.append((rva, data[i:i + 120].split(b"\0")[0].decode("latin1")))
    return hits

RIP_OPCODES = {
    0x8D: "lea", 0x8B: "mov", 0x89: "mov-store", 0x3B: "cmp", 0x39: "cmp",
    0x33: "xor", 0x2B: "sub", 0x03: "add", 0x01: "add", 0x0F: "?",
}

def find_riprefs(data, secs, target_rva):
    """Scan .text for instructions whose RIP-relative disp32 resolves to target."""
    text = None
    for name, vaddr, vsize, rawptr, rawsize in secs:
        if name == ".text":
            text = (vaddr, rawptr, rawsize)
    if not text:
        return []
    tvaddr, trawptr, trawsize = text
    out = []
    blob = data[trawptr:trawptr + trawsize]
    for i in range(len(blob) - 7):
        # REX prefix optional; look for modrm with mod=00 rm=101
        modrm = blob[i + 2]
        if modrm & 0xC7 != 0x05:
            continue
        op = blob[i + 1]
        rex = blob[i]
        if rex not in (0x48, 0x4C, 0x49, 0x44, 0x4A, 0x4D):
            continue
        if op not in RIP_OPCODES:
            continue
        disp = struct.unpack_from("<i", blob, i + 3)[0]
        insn_rva = tvaddr + i
        if insn_rva + 7 + disp == target_rva:
            out.append((insn_rva, rex, op, RIP_OPCODES[op]))
    return out

def grep_strings(secs, data, pat, minlen=5):
    rx = re.compile(pat, re.I)
    out = []
    for name, vaddr, vsize, rawptr, rawsize in secs:
        if name not in (".rdata", ".data"):
            continue
        blob = data[rawptr:rawptr + rawsize]
        for m in re.finditer(rb"[\x20-\x7e]{%d,}" % minlen, blob):
            s = m.group().decode("latin1")
            if rx.search(s):
                out.append((vaddr + m.start(), s))
    return out

if __name__ == "__main__":
    data, secs = load()
    mode = sys.argv[1]
    if mode == "grep":
        seen = set()
        for pat in sys.argv[2:]:
            print("== " + pat)
            for rva, s in grep_strings(secs, data, pat):
                if s in seen:
                    continue
                seen.add(s)
                print("  va=0x%X  %r" % (0x140000000 + rva, s[:110]))
        sys.exit(0)
    if mode == "str":
        for n in sys.argv[2:]:
            print("== " + n)
            for rva, s in find_strings(data, secs, n):
                print("  rva=0x%X va=0x%X  %r" % (rva, 0x140000000 + rva, s))
    elif mode == "ref":
        for a in sys.argv[2:]:
            rva = int(a, 16)
            print("== refs to 0x%X (va 0x%X)" % (rva, 0x140000000 + rva))
            for insn, rex, op, nm in find_riprefs(data, secs, rva):
                print("  at rva=0x%X va=0x%X  %s" % (insn, 0x140000000 + insn, nm))
