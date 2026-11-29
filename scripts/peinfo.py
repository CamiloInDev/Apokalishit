#!/usr/bin/env python3
"""peinfo.py - lectura de cabeceras PE sin dependencias externas.

Uso:  python scripts/peinfo.py <archivo.exe|.dll>
Salida: resumen legible de arquitectura, subsistema, secciones, CLR y debug.
"""
from __future__ import annotations

import json
import struct
import sys
from pathlib import Path

MACHINES = {
    0x014C: "x86 (32-bit)",
    0x8664: "x64 (AMD64)",
    0xAA64: "ARM64",
    0x01C0: "ARM",
    0x01C4: "ARMv7 (Thumb-2)",
    0x0200: "IA64",
}
SUBSYSTEMS = {
    1: "NATIVE", 2: "GUI (Windows)", 3: "CUI (consola)",
    5: "OS/2 CUI", 7: "POSIX CUI", 9: "Windows CE GUI",
    10: "EFI app", 13: "Xbox", 16: "Windows Boot",
}
CHAR_DLL = 0x2000
CHAR_EXECUTABLE = 0x0002


def u16(b: bytes, o: int) -> int:
    return struct.unpack_from("<H", b, o)[0]


def u32(b: bytes, o: int) -> int:
    return struct.unpack_from("<I", b, o)[0]


def parse(path: Path) -> dict:
    data = path.read_bytes()
    info: dict = {"file": str(path), "size": len(data)}

    if data[:2] != b"MZ":
        raise ValueError("no es un PE (falta firma MZ)")
    e_lfanew = u32(data, 0x3C)
    if data[e_lfanew:e_lfanew + 4] != b"PE\0\0":
        raise ValueError("no es un PE (falta firma PE\\0\\0)")

    coff = e_lfanew + 4
    machine = u16(data, coff)
    nsections = u16(data, coff + 2)
    timestamp = u32(data, coff + 4)
    opt_size = u16(data, coff + 16)
    characteristics = u16(data, coff + 18)

    opt = coff + 20
    magic = u16(data, opt)
    is64 = magic == 0x20B
    pe32_plus = "PE32+" if is64 else "PE32"

    # offsets dentro del optional header
    entry = u32(data, opt + 16)
    image_base = struct.unpack_from("<Q", data, opt + 24)[0] if is64 else u32(data, opt + 28)
    subsystem = u16(data, opt + 68)
    dll_chars = u16(data, opt + 70)
    num_dirs_off = opt + (108 if is64 else 92)
    num_dirs = u32(data, num_dirs_off)
    dirs_off = num_dirs_off + 4

    dirs = []
    for i in range(min(num_dirs, 16)):
        rva = u32(data, dirs_off + i * 8)
        size = u32(data, dirs_off + i * 8 + 4)
        dirs.append((rva, size))

    info.update(
        machine=MACHINES.get(machine, f"desconocida (0x{machine:04X})"),
        format=pe32_plus,
        sections=nsections,
        timestamp=timestamp,
        entry_rva=entry,
        image_base=image_base,
        subsystem=SUBSYSTEMS.get(subsystem, str(subsystem)),
        is_dll=bool(characteristics & CHAR_DLL),
        is_exe=bool(characteristics & CHAR_EXECUTABLE),
        is_dotnet=len(dirs) > 14 and dirs[14][0] != 0,
        has_debug=len(dirs) > 6 and dirs[6][0] != 0,
        has_resources=len(dirs) > 2 and dirs[2][0] != 0,
        has_relocs=len(dirs) > 5 and dirs[5][0] != 0,
        dll_characteristics=f"0x{dll_chars:04X}",
    )

    sect_off = opt + opt_size
    sections = []
    for i in range(nsections):
        o = sect_off + i * 40
        name = data[o:o + 8].rstrip(b"\0").decode("latin-1", "replace")
        vsize, vaddr, rawsize, rawptr = (
            u32(data, o + 8), u32(data, o + 12), u32(data, o + 16), u32(data, o + 20),
        )
        ch = u32(data, o + 36)
        sections.append({
            "name": name,
            "vaddr": vaddr,
            "vsize": vsize,
            "rawsize": rawsize,
            "raw_ptr": rawptr,
            "entropy": round(shannon(_raw(data, rawptr, rawsize), 256), 2) if rawsize else 0.0,
            "exec": bool(ch & 0x20000000),
            "write": bool(ch & 0x80000000),
        })
    info["section_list"] = sections

    ptr = None
    try:
        pdb = find_pdb(data, dirs, sections)
        if pdb:
            ptr = pdb
    except Exception:
        pass
    info["pdb"] = ptr
    return info


def _raw(data: bytes, off: int, size: int) -> bytes:
    return data[off:off + min(size, 65536)]


def shannon(blob: bytes, nbuckets: int) -> float:
    import math
    if not blob:
        return 0.0
    counts = [0] * nbuckets
    for byte in blob:
        counts[byte] += 1
    total = len(blob)
    return -sum((c / total) * math.log2(c / total) for c in counts if c)


def find_pdb(data: bytes, dirs, sections) -> str | None:
    if len(dirs) < 7 or dirs[6][0] == 0:
        return None
    rva, size = dirs[6]
    raw = rva_to_offset(rva, sections)
    if raw is None:
        return None
    for i in range(0, min(size, 4096) - 28, 4):
        o = raw + i
        if u32(data, o) == 0x53445352:  # 'RSDS'
            end = data.find(b"\0", o + 24)
            if end > 0:
                return data[o + 24:end].decode("utf-8", "replace")
    return None


def rva_to_offset(rva: int, sections) -> int | None:
    for s in sections:
        span = max(s["vsize"], s["rawsize"])
        if s["vaddr"] <= rva < s["vaddr"] + span:
            return s["raw_ptr"] + (rva - s["vaddr"])
    return None


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    path = Path(sys.argv[1])
    try:
        info = parse(path)
    except Exception as exc:  # noqa: BLE001
        print(f"[!] {exc}")
        return 1

    print(f"  machine      : {info['machine']}  ({info['format']})")
    print(f"  tipo         : {'DLL' if info['is_dll'] else 'EXE'}")
    print(f"  subsistema   : {info['subsystem']}")
    print(f"  entry RVA    : 0x{info['entry_rva']:X}   image base: 0x{info['image_base']:X}")
    flags = []
    if info["is_dotnet"]:
        flags.append(".NET/CLR")
    if info["has_debug"]:
        flags.append("debug dir")
    if info["has_resources"]:
        flags.append("recursos")
    if info["has_relocs"]:
        flags.append("relocs")
    print(f"  flags        : {', '.join(flags) if flags else 'ninguna'}")
    if info["pdb"]:
        print(f"  pdb          : {info['pdb']}")
    print(f"  secciones    : {len(info['section_list'])}")
    for s in info["section_list"]:
        perms = "".join(["r", "w" if s["write"] else "-", "x" if s["exec"] else "-"])
        print(f"    {s['name']:<8} rva=0x{s['vaddr']:<8X} size=0x{s['rawsize']:<8X} ent={s['entropy']:<5} {perms}")

    if "-j" in sys.argv:
        print(json.dumps(info, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
