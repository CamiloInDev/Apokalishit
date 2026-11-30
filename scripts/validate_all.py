#!/usr/bin/env python3
"""validate_all.py - corre todos los validadores de datos del proyecto.

Un solo comando para CI y para cerrar una sesion:

    python scripts/validate_all.py

Cada validador es un script independiente que sale 0 si sus datos son validos.
Los que necesitan el juego instalado (mallas, OGRE) se saltan solos si no esta.
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

CHECKS = [
    ("equipo M1", ["validate_equipment.py"]),
    ("kits normalizados", ["validate_kit_manifest.py"]),
    ("skills M1", ["validate_skills.py"]),
    ("gradas de arma", ["validate_weapon_grades.py"]),
    ("calidad de armadura", ["validate_armor_grades.py"]),
    ("protesis de miembro", ["validate_prosthetics.py"]),
    ("catalogo de mecanicas", ["validate_mechanics_index.py"]),
    ("facciones", ["validate_factions.py"]),
    ("pueblos", ["validate_towns.py"]),
    ("posiciones", ["validate_world_positions.py"]),
    ("regiones", ["validate_regions.py"]),
    ("tema del mundo", ["validate_theme.py"]),
    ("toponimos del mundo", ["validate_world_names.py"]),
    ("dialogo", ["validate_dialogue.py"]),
    ("texto colombiano", ["validate_text.py"]),
    ("enums de dialogo", ["export_dialogue_enums.py", "--check"]),
    ("economia", ["validate_economy.py"]),
    ("tecnicas de mods", ["validate_combat_mods.py"]),
    ("A/B (selftest)", ["ab_summary.py", "--selftest"]),
    ("plan A/B (selftest)", ["ab_plan.py", "--selftest"]),
    ("keyframes OGRE", ["test_ogre_keyframes.py"]),
    ("mallas OGRE", ["test_ogre_mesh.py"]),
    ("mallas de arma", ["validate_weapon_meshes.py"]),
    ("assets de mods", ["validate_mod_assets.py"]),
    ("mallas de armadura", ["validate_armor_meshes.py"]),
]


def run(name: str, args: list[str]) -> tuple[str, int, float]:
    script = ROOT / "scripts" / args[0]
    if not script.exists():
        return name, 127, 0.0
    try:
        proc = subprocess.run(
            [sys.executable, str(script), *args[1:]],
            cwd=ROOT,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=300,
        )
    except subprocess.TimeoutExpired:
        return name, 124, 0.0
    return name, proc.returncode, 0.0


def main() -> int:
    print("== validacion completa de datos ==")
    failures = []
    skipped = []
    for name, args in CHECKS:
        code = run(name, args)[1]
        if code == 0:
            print(f"  [OK] {name}")
        elif code == 127:
            print(f"  [--] {name} (script no disponible)")
            skipped.append(name)
        else:
            print(f"  [XX] {name} (exit {code})")
            failures.append((name, code))
    print(f"\n{len(CHECKS) - len(failures) - len(skipped)} OK, "
          f"{len(failures)} fallos, {len(skipped)} saltados")
    if failures:
        for name, code in failures:
            print(f"  - {name}: exit {code}")
        return 1
    print("== DATOS OK ==")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
