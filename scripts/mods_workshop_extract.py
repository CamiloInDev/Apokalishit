#!/usr/bin/env python3
"""mods_workshop_extract.py - vuelca TODOS los .mod del workshop de Kenshi.

Barre la carpeta del workshop, extrae cada `.mod` con `kenshi_extract.py` y deja
un volcado por mod en `re/kenshi/dumps/mods_workshop/<id>/` (ignorado por git).
Si un mod falla, lo apunta y sigue: la tanda no se aborta.

Se lanza aparte (no importa el extractor) para que un `.mod` corrupto que tumbe
`kenshimod` no se lleve por delante el resto de la tanda.

Uso:
    python scripts/mods_workshop_extract.py
    python scripts/mods_workshop_extract.py --workshop "<ruta>" --out "<ruta>"
    python scripts/mods_workshop_extract.py --only 1691422256,3782553319
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_WORKSHOP = Path(
    r"C:\Program Files (x86)\Steam\steamapps\workshop\content\233860"
)
DEFAULT_OUT = ROOT / "re" / "kenshi" / "dumps" / "mods_workshop"
EXTRACT = ROOT / "scripts" / "kenshi_extract.py"
TIMEOUT = 600


def slug(s: str) -> str:
    s = re.sub(r"[^0-9A-Za-z]+", "-", s).strip("-").lower()
    return s or "mod"


def find_mods(workshop: Path) -> list[tuple[str, Path]]:
    """(etiqueta_unica, ruta .mod) de toda la carpeta del workshop."""
    found: list[tuple[str, Path]] = []
    for appid_dir in sorted(p for p in workshop.iterdir() if p.is_dir()):
        mods = sorted(appid_dir.rglob("*.mod"))
        if not mods:
            continue
        if len(mods) == 1:
            found.append((appid_dir.name, mods[0]))
        else:  # un taller con varios .mod dentro (p. ej. un parche + el original)
            for m in mods:
                rel = m.relative_to(appid_dir).parent.name or "root"
                found.append((f"{appid_dir.name}__{slug(rel)}", m))
    return found


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--workshop", type=Path, default=DEFAULT_WORKSHOP)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--only", default="", help="ids del workshop separados por coma")
    ap.add_argument("--force", action="store_true", help="reextrae aunque ya exista")
    args = ap.parse_args()

    if not args.workshop.is_dir():
        print(f"no existe la carpeta del workshop: {args.workshop}")
        return 2
    only = {x.strip() for x in args.only.split(",") if x.strip()}

    mods = find_mods(args.workshop)
    if only:
        mods = [(k, p) for k, p in mods if k.split("__")[0] in only]
    args.out.mkdir(parents=True, exist_ok=True)

    manifest: list[dict] = []
    for i, (label, path) in enumerate(mods, 1):
        dest = args.out / label
        entry = {
            "mod_id": label.split("__")[0],
            "label": label,
            "name": path.stem,
            "file": str(path),
            "size": path.stat().st_size,
            "out": label,
            "ok": False,
            "skipped": False,
            "records": 0,
            "counts": {},
            "error": "",
        }
        done = dest / "records.jsonl"
        if done.exists() and not args.force:
            entry["ok"] = True
            entry["skipped"] = True
            with done.open(encoding="utf-8") as fh:
                entry["records"] = sum(1 for line in fh if line.strip())
            manifest.append(entry)
            print(f"[{i}/{len(mods)}] {label}  ya estaba")
            continue

        print(f"[{i}/{len(mods)}] {label}  {path.name}", flush=True)
        try:
            proc = subprocess.run(
                [sys.executable, str(EXTRACT), str(path), str(dest)],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=TIMEOUT,
                cwd=str(ROOT),
            )
        except subprocess.TimeoutExpired:
            entry["error"] = f"timeout {TIMEOUT}s"
            manifest.append(entry)
            print(f"    FALLO: {entry['error']}")
            continue
        except Exception as exc:  # noqa: BLE001 - seguimos con el siguiente mod
            entry["error"] = f"{type(exc).__name__}: {exc}"
            manifest.append(entry)
            print(f"    FALLO: {entry['error']}")
            continue

        log = (proc.stdout or "") + (proc.stderr or "")
        (dest / "extract.log").write_text(log, encoding="utf-8", errors="replace")
        if proc.returncode != 0 or not done.exists():
            tail = log.strip().splitlines()[-1:] or ["sin salida"]
            entry["error"] = f"exit {proc.returncode}: {tail[0][:200]}"
            manifest.append(entry)
            print(f"    FALLO: {entry['error']}")
            continue

        entry["ok"] = True
        counts: dict[str, int] = {}
        for line in (proc.stdout or "").splitlines():
            m = re.match(r"\s+(\S+\.csv)\s+\((\d+) registros, typecode (\d+)\)", line)
            if m:
                counts[m.group(3)] = int(m.group(2))
        entry["counts"] = counts
        entry["records"] = sum(counts.values())
        manifest.append(entry)
        print(f"    ok: {entry['records']} registros en {len(counts)} tipos")

    mpath = args.out / "manifest.json"
    mpath.write_text(json.dumps(manifest, indent=1, ensure_ascii=False), encoding="utf-8")

    ok = sum(1 for m in manifest if m["ok"] and not m["skipped"])
    skipped = sum(1 for m in manifest if m.get("skipped"))
    fail = [m for m in manifest if not m["ok"]]
    print(f"\n{len(manifest)} mods, {ok} extraidos, {skipped} ya estaban, "
          f"{len(fail)} fallidos -> {mpath}")
    for m in fail:
        print(f"  FALLO {m['label']}: {m['error']}")
    # 0 siempre: los fallos se leen del manifiesto, la tanda no aborta
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
