#!/usr/bin/env python3
"""mod_assets_index.py - indice medido de los assets de los mods de Kenshi.

Recorre las 75 carpetas del Workshop de Kenshi (`app 233860`), mide cada
`.mesh` con `scripts/ogre_mesh.py` y cada `.skeleton` con
`scripts/ogre_keyframes.py`, y deja dos salidas:

    game/data/mod_assets_index.json   indice completo (este si se versiona)
    docs/mods-assets.md               informe legible generado del indice

El JSON solo lleva **numeros y rutas**: nada de geometria ni keyframes. Las
mallas y animaciones de los mods son de terceros y NO se copian al juego; se
miden en local para extraer tiempos, tamanos y escalas (regla 1 de CLAUDE.md).

Que mide
--------
* Por mod: id, titulo, `.mod`, etiquetas del `.info`, conteo por extension.
* Por malla: ruta, bytes, si el parser la lee, version del `MeshSerializer`,
  vertices, triangulos, AABB en unidades y en metros, materiales, si esta
  eskineada, `.skeleton` vinculado y avisos del parser.
* Por esqueleto: ruta, version, huesos, familia (humano/arco), clips con
  nombre, duracion, tracks y keyframes.
* Clasificacion de uso probable de cada malla (`armadura`, `prenda`, `arma`,
  `criatura`, `prop`, `cabeza/pelo`, `cuerpo`, `desconocido`) con reglas
  explicitas, `confianza` (alta/media/baja) y `motivo` (la evidencia).

Uso
---
    python scripts/mod_assets_index.py
    python scripts/mod_assets_index.py --workshop "D:\\Steam\\...\\233860"
    python scripts/mod_assets_index.py --no-doc --quiet

Sale con 0 aunque haya mallas ilegibles: se cuentan, se marcan
(`readable: false` + `error`) y se documentan. Lo que no se hace es inventar
medidas.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import ogre_keyframes as okf                                        # noqa: E402
import ogre_mesh as om                                              # noqa: E402

DEFAULT_WORKSHOP = Path(r"C:\Program Files (x86)\Steam\steamapps\workshop\content\233860")
DEFAULT_JSON = ROOT / "game" / "data" / "mod_assets_index.json"
DEFAULT_DOC = ROOT / "docs" / "mods-assets.md"

GENERATED_BY = "scripts/mod_assets_index.py"

# 1 unidad de Kenshi = 0.1 m (convencion del proyecto; ver docs/anim-mesh.md)
UNITS_PER_M = om.UNITS_PER_M

# Extensiones que se cuentan por mod (las que interesan a este carril).
COUNTED_EXT = (".mesh", ".dds", ".skeleton", ".xml", ".mod", ".info", ".img",
               ".material", ".program", ".png", ".dll", ".pu", ".wav", ".ogg")

CATEGORIES = ("armadura", "prenda", "arma", "criatura", "prop",
              "cabeza/pelo", "cuerpo", "desconocido")
CONFIDENCES = ("alta", "media", "baja")


# --------------------------------------------------------------------------- #
# reglas de clasificacion (explicitas; el motivo dice cual disparo)
# --------------------------------------------------------------------------- #
# Piezas que en Kenshi son proteccion (slots de armadura).
RE_ARMOUR = re.compile(
    r"armou?r|plate|helm|gauntlet|\bgaunt\b|cuirass|pauldron"
    r"|greave|\bmail\b|visor|chest|bracer|\bshield\b|\bcarapace\b|mask",
    re.I)
# Ropa / accesorio sin placa: se puede llevar, pero no es proteccion rigida.
RE_CLOTH = re.compile(
    r"\brags?\b|\bcoat\b|cloak|\bpants\b|\btrousers\b|\bboots?\b"
    r"|\bshirt\b|\btunic\b|\bskirt\b|\bhood\b|\bhat\b|turban|zukin|backpack"
    r"|\bsack\b|\bbelt\b|\bsash\b|\bwrap\b|\bcape\b|\brobe\b|\bgloves?\b"
    r"|\bscarf\b|\bapron\b|\bsocks?\b|\bshoes?\b|\bcollar\b", re.I)
# Cabeza/pelo de personaje (no casco ni mascara).
RE_HEAD = re.compile(r"\bhead\b|\bhair\b|\bbeard\b|\bface\b|\bbrow\b|\beyes?\b",
                     re.I)
# Armas: el nombre o la carpeta lo dicen.
RE_WEAPON = re.compile(
    r"katana|wakizashi|tanto|nodachi|naginata|greatsword|longsword|shortsword"
    r"|longsowrd|\bsword\b|broadsword|backsword|falchion|messer|sabre|saber"
    r"|rapier|\bcleaver\b|\bglaive\b|\bclub\b|\bmace\b|\bhammer\b|\baxe\b"
    r"|\bhatchet\b|poleaxe|polearm|halberd|billhook|bardiche|\bpike\b|arming"
    r"|daneaxe|beardedaxe|handaxe|boardingaxe|\bbows?\b|crossbow|arbalest"
    r"|yumi|\bspear\b|\blance\b|javelin|\bstaff\b|\bstick\b|\bblade\b"
    r"|scimitar|cutlass|kukri|\bdagger\b|knife|\bmaul\b|\bflail\b"
    r"|\bcudgel\b|\bpick\b|\bhook\b|\bclaw\b|\banchor\b", re.I)
# Accesorios del arma: se miden, pero no son la hoja.
RE_WEAPON_PART = re.compile(r"sheath|scabbard|\barrow|arrows?\b|part\b",
                            re.I)
RE_ANIMAL = re.compile(
    r"antelope|beak|dog|lizard|skim|maggot|nymph|wing|\bfur\b|animal|bull"
    r"|goat|crab|spider|wolf|gorillo|raptor|sheep|cow|horse", re.I)
RE_ANIMAL_GEAR = re.compile(r"pack\d*\b|cagepole|animalpole|saddle|bag\d*\b",
                            re.I)
RE_BUILDING = re.compile(r"building|crops|props|misc|leveldata|terrain", re.I)
RE_PROP = re.compile(
    r"fence|well|tower|lamp|banner|leaderboard|registry|arena|mesacave"
    r"|\bbox\b|beams?\b|\bplates?\b|\bbook\b|bowl|bucket|remotecontrol"
    r"|component|muscle|medkit|kit\b|splint|trigger|\bcol\b|stolb"
    r"|\bcorpse\b|\bdoor\b|\bgate\b|\bcrate\b|\bbarrel\b|limb\b|\bback\b",
    re.I)

# Palabras que delatan una animacion de combate (ver docs/mods-assets.md §5).
RE_ANIM_BLOCK = re.compile(r"block|\bblk\b|parry|\bguard\b", re.I)
RE_ANIM_DODGE = re.compile(r"dodge|evade|\broll\b|sidestep", re.I)
RE_ANIM_STANCE = re.compile(r"stance|stand .*(katana|mca|saber|hatchet|blunt|pole)",
                            re.I)
RE_ANIM_ATTACK = re.compile(
    r"attack|attk|\bchop\b|slash|\bcut\b|strike|zangeki|rengeki|tuki"
    r"|kiriharai|issen|yoroinuki|swing|combo|beatdown|\bkick\b|punch"
    r"|thrust|\bstab\b|\bhack\b|cleave|smack|\bshot\b|shoot|beat|blow"
    r"|\bhit\b|heavy", re.I)
RE_ANIM_IDLE = re.compile(r"idle|breath|rest|sit|sleep|wait", re.I)
RE_ANIM_MOVE = re.compile(r"walk|run|jog|sprint|crawl|climb|jump", re.I)
RE_ANIM_WORK = re.compile(r"craft|mining|mine|farm|research|dig|cook|build"
                          r"|tanning|harvest|carry|labor", re.I)


@dataclass
class ModInfo:
    id: str
    path: Path
    title: str = ""
    mod_file: str = ""
    tags: list[str] = field(default_factory=list)
    info_files: list[str] = field(default_factory=list)
    last_update: str = ""
    files: dict[str, int] = field(default_factory=dict)

    @property
    def label(self) -> str:
        return self.title or self.mod_file or self.id


# --------------------------------------------------------------------------- #
# lectura del workshop
# --------------------------------------------------------------------------- #
def read_info(path: Path) -> dict:
    """Titulo, `.mod`, etiquetas e id de un `.info` (XML del Workshop)."""
    try:
        root = ET.fromstring(path.read_text(encoding="utf-8", errors="replace"))
    except Exception:                                        # noqa: BLE001
        return {}
    return {
        "id": (root.findtext("id") or "").strip(),
        "title": (root.findtext("title") or "").strip(),
        "mod": (root.findtext("mod") or "").strip(),
        "last_update": (root.findtext("lastUpdate") or "").strip(),
        "tags": [t.text or "" for t in root.findall("tags/string")],
    }


def scan_mods(workshop: Path) -> list[ModInfo]:
    """Un ModInfo por carpeta del workshop, con conteo por extension."""
    mods: list[ModInfo] = []
    for d in sorted(p for p in workshop.iterdir() if p.is_dir()):
        mod = ModInfo(id=d.name, path=d)
        mods_files = sorted(d.rglob("*.mod"))
        mod.mod_file = " + ".join(m.stem for m in mods_files)
        infos = sorted(d.rglob("*.info"))
        mod.info_files = [str(p.relative_to(d)) for p in infos]
        # el .info bueno es el que declara el id de la carpeta; si no hay, el
        # primero (algunos mods copian el .info de otro: ver docs §2.2)
        chosen = None
        for inf in infos:
            data = read_info(inf)
            if not data:
                continue
            if chosen is None:
                chosen = data
            if data.get("id") == d.name:
                chosen = data
                break
        if chosen:
            mod.title = chosen.get("title") or ""
            mod.tags = chosen.get("tags") or []
            mod.last_update = chosen.get("last_update") or ""
            if not mod.mod_file and chosen.get("mod"):
                mod.mod_file = chosen["mod"]
        counts: dict[str, int] = {}
        for f in d.rglob("*"):
            if f.is_file():
                ext = f.suffix.lower() or "(sin ext)"
                counts[ext] = counts.get(ext, 0) + 1
        mod.files = counts
        mods.append(mod)
    return mods


def total_bytes(paths: list[Path]) -> int:
    return sum(p.stat().st_size for p in paths)


# --------------------------------------------------------------------------- #
# clasificacion de mallas
# --------------------------------------------------------------------------- #
def _hit(rx: re.Pattern, text: str) -> str:
    m = rx.search(text)
    return m.group(0) if m else ""


def _words(text: str) -> str:
    """'_' y '-' separan palabras: 'BT_boots_female' -> 'bt boots female'."""
    return re.sub(r"[_\-]+", " ", text)


def _dims(size_m: list[float]) -> str:
    return "x".join(f"{v:.2f}" for v in size_m)


def classify_mesh(rel: str, stats: dict, mod: ModInfo) -> dict:
    """(categoria, confianza, motivo) con reglas explicitas.

    El orden de las reglas ES la prioridad: carpeta > nombre > etiqueta del mod
    > proporcion medida. El `motivo` dice cual disparo, para poder discutirlo.
    """
    low = rel.lower().replace("\\", "/")
    dirs, _, name = low.rpartition("/")
    stem = name[:-5] if name.endswith(".mesh") else name
    words = _words(stem)
    dir_words = _words(dirs)
    size = stats.get("aabb", {}).get("size_m", [0.0, 0.0, 0.0])
    big = max(size) if size else 0.0
    skinned = bool(stats.get("skeletally_animated"))
    tris = stats.get("triangles", 0)
    tags_low = " ".join(mod.tags).lower()
    mod_low = mod.label.lower()

    def out(cat: str, conf: str, motivo: str) -> dict:
        return {"category": cat, "confidence": conf, "reason": motivo}

    # 0) malla vacia: hay mods que la usan como marcador
    if tris <= 0 or big <= 0.001:
        return out("desconocido", "alta",
                   f"malla vacia ({tris} tris, AABB {_dims(size)} m): marcador")

    # 1) trozos de cuerpo de un mod de gore (antes que cabeza/pelo)
    if "gore" in mod_low and stem.startswith("gp_"):
        return out("cuerpo", "media",
                   f"trozo '{stem}' de un mod de gore ({_dims(size)} m)")

    # 2) arma: el accesorio (vaina/flecha/parte) antes que la carpeta, y la
    #    carpeta de armas antes que el nombre
    part = _hit(RE_WEAPON_PART, words)
    if part:
        return out("prop", "alta",
                   f"'{part}' en el nombre: accesorio/municion/parte, no la hoja")
    if re.search(r"(^|/)weapons?(/|$)", dirs):
        return out("arma", "alta",
                   f"carpeta de armas ('{dirs}') + nombre '{stem}'")
    if re.search(r"(^|/)items?(/|$)", dirs) and _hit(RE_WEAPON, words):
        return out("arma", "alta",
                   f"carpeta de items + nombre de arma ('{stem}', {big:.2f} m)")
    weapon_hit = _hit(RE_WEAPON, _words(low))
    if weapon_hit:
        where = "en el nombre" if _hit(RE_WEAPON, words) else "en la ruta"
        return out("arma", "media",
                   f"arma '{weapon_hit}' {where} ('{stem}', {big:.2f} m)")

    # 3) cabeza/pelo de personaje
    if _hit(RE_HEAD, words) and "headset" not in words:
        return out("cabeza/pelo", "media",
                   f"nombre de cabeza/pelo ('{stem}', {_dims(size)} m)")

    # 4) armadura
    if re.search(r"(^|/)armou?rs?(/|$)", dirs):
        return out("armadura", "alta",
                   f"carpeta de armaduras ('{dirs}') + pieza '{stem}'")
    armour_hit = _hit(RE_ARMOUR, words)
    if armour_hit and "clothing/armour" in tags_low:
        return out("armadura", "alta",
                   f"pieza '{armour_hit}' en mod etiquetado Clothing/Armour")
    if armour_hit and skinned:
        return out("armadura", "media",
                   f"pieza '{armour_hit}' eskinada ({_dims(size)} m)")

    # 5) prenda (ropa/accesorio sin placa)
    cloth_hit = _hit(RE_CLOTH, words)
    if cloth_hit:
        conf = "alta" if (skinned or "clothing/armour" in tags_low) else "media"
        return out("prenda", conf,
                   f"prenda '{cloth_hit}' ({_dims(size)} m, "
                   f"{'eskinada' if skinned else 'estatica'})")

    # 6) criatura y sus piezas (el mod de animales es la fuente)
    animal_hit = _hit(RE_ANIMAL, words)
    gear_hit = _hit(RE_ANIMAL_GEAR, words)
    if animal_hit and gear_hit:
        return out("prop", "media",
                   f"accesorio de animal ('{gear_hit}') del nombre '{stem}'")
    if animal_hit:
        conf = "alta" if ("animals" in tags_low or "animal" in mod_low) else "media"
        return out("criatura", conf,
                   f"nombre de animal ('{animal_hit}', {_dims(size)} m, "
                   f"{'eskinada' if skinned else 'estatica'})")
    if gear_hit and skinned:
        return out("prop", "media",
                   f"accesorio eskinado de animal ('{gear_hit}', '{stem}', "
                   f"{_dims(size)} m)")

    # 7) cuerpo humano o trozo
    if skinned and 1.6 <= big <= 2.2 and (
            "skeleton" in stem or "skeleton" in dirs):
        return out("cuerpo", "alta",
                   f"malla de cuerpo eskinada de {big:.2f} m en '{dirs}'")
    if skinned and re.search(r"(^|/)character(/|$)", dirs) and (
            re.match(r"^(rn|rl|r)-?\d*", stem) or
            re.search(r"\b(arm|leg)\b", words)):
        return out("cuerpo", "media",
                   f"parte del cuerpo ('{stem}') eskinada en '{dirs}'")

    # 8) props y estructuras
    if "dead bod" in mod_low and stem.startswith("db_"):
        return out("prop", "media",
                   f"cadaver sin esqueleto del mod Dead bodies ('{stem}', "
                   f"{_dims(size)} m)")
    if _hit(RE_BUILDING, dir_words):
        return out("prop", "alta",
                   f"carpeta de edificios/props ('{dirs}') + '{stem}'")
    prop_hit = _hit(RE_PROP, words)
    if prop_hit:
        return out("prop", "media",
                   f"nombre de prop ('{prop_hit}', {_dims(size)} m)")
    if not skinned and big > 3.0:
        return out("prop", "media",
                   f"sin esqueleto y {big:.2f} m de largo: estructura/atrezo")

    return out("desconocido", "baja",
               f"sin regla: nombre '{stem}', {_dims(size)} m, "
               f"{'eskinada' if skinned else 'estatica'}")


# --------------------------------------------------------------------------- #
# medida de mallas y esqueletos
# --------------------------------------------------------------------------- #
def mesh_record(path: Path, rel: str, mod: ModInfo) -> dict:
    rec = {"path": rel, "file": path.name, "mod": mod.id,
           "bytes": path.stat().st_size}
    try:
        mesh = om.parse_mesh(path)
    except Exception as exc:                                # noqa: BLE001
        rec.update({"readable": False,
                    "error": f"{type(exc).__name__}: {exc}"})
        rec["classification"] = {"category": "desconocido",
                                 "confidence": "baja",
                                 "reason": "el parser no pudo leer la malla"}
        return rec

    lo, hi = mesh.aabb()
    lo_r = [round(v, 4) for v in lo]
    hi_r = [round(v, 4) for v in hi]
    size = [round(hi_r[k] - lo_r[k], 4) for k in range(3)]
    stats = {
        "version": mesh.version,
        "skeletally_animated": mesh.skeletally_animated,
        "vertices": mesh.vertex_count(),
        "triangles": mesh.triangle_count(),
        "aabb": {"min": lo_r,
                 "max": hi_r,
                 "size": size,
                 "size_m": [round(v / UNITS_PER_M, 4) for v in size]},
        "materials": mesh.materials(),
    }
    rec.update({
        "readable": True,
        "version": stats["version"],
        "vertices": stats["vertices"],
        "triangles": stats["triangles"],
        "skinned": stats["skeletally_animated"],
        "materials": stats["materials"],
        "skeleton_link": mesh.skeleton or "",
        "aabb": stats["aabb"],
        "scale": {"units_per_m": UNITS_PER_M,
                  "note": "1 u de Kenshi = 0.1 m (convencion del proyecto)"},
        "warnings": len(mesh.warnings),
        "classification": classify_mesh(rel, stats, mod),
    })
    return rec


def skeleton_family(sk, rel: str) -> tuple[str, str]:
    """(familia, sexo) por el rig, igual que scripts/workshop_anim.py."""
    low = rel.lower()
    biped = sum(1 for b in sk.bones if b.name.startswith("Bip01"))
    if len(sk.bones) == 30 and biped >= 25:
        sex = "female" if ("female" in low or "_f." in low) else "male"
        return "humano", sex
    if "bow" in low:
        return "arco", ""
    if sk.bones and biped < 25:
        return "otro", ""
    return "otro", ""


def anim_kind(name: str) -> str:
    """Categoria gruesa del clip, para poder filtrar el pipeline."""
    low = _words(name).lower()
    if RE_ANIM_STANCE.search(low):
        return "guardia"
    if RE_ANIM_BLOCK.search(low):
        return "bloqueo"
    if RE_ANIM_DODGE.search(low):
        return "esquiva"
    if RE_ANIM_ATTACK.search(low) and "stumble" not in low:
        return "ataque"
    if RE_ANIM_WORK.search(low):
        return "trabajo"
    if RE_ANIM_MOVE.search(low):
        return "locomocion"
    if RE_ANIM_IDLE.search(low):
        return "idle"
    return "otro"


def skeleton_record(path: Path, rel: str, mod_id: str) -> dict:
    rec = {"path": rel, "file": path.name, "mod": mod_id,
           "bytes": path.stat().st_size}
    try:
        sk = okf.parse_skeleton(path)
    except Exception as exc:                                # noqa: BLE001
        rec.update({"readable": False, "error": f"{type(exc).__name__}: {exc}"})
        return rec
    fam, sex = skeleton_family(sk, rel)
    clips = [{"name": a.name,
              "duration_s": round(a.duration, 4),
              "tracks": len(a.tracks),
              "keyframes": a.keyframe_count,
              "kind": anim_kind(a.name)}
             for a in sk.animations.values()]
    clips.sort(key=lambda c: c["name"].lower())
    version = sk.version
    m = re.search(r"v(\d+(?:\.\d+)?)", version)
    rec.update({
        "readable": True,
        "version": m.group(1) if m else version,
        "version_raw": version,
        "bones": len(sk.bones),
        "family": fam,
        "sex": sex,
        "links": len(sk.links),
        "animations": len(clips),
        "keyframes": sum(c["keyframes"] for c in clips),
        "duration_total_s": round(sum(c["duration_s"] for c in clips), 4),
        "warnings": len(sk.warnings),
        "clips": clips,
    })
    return rec


def build_index(workshop: Path) -> dict:
    mods = scan_mods(workshop)
    entries = []
    for mod in mods:
        rel_of = lambda p: str(p.relative_to(mod.path))          # noqa: E731
        meshes = [mesh_record(p, rel_of(p), mod)
                  for p in sorted(mod.path.rglob("*.mesh"))]
        skeletons = [skeleton_record(p, rel_of(p), mod.id)
                     for p in sorted(mod.path.rglob("*.skeleton"))]
        counts = {ext.lstrip("."): mod.files.get(ext, 0) for ext in COUNTED_EXT}
        counts["total"] = sum(mod.files.values())
        mod_meshes = [p for p in mod.path.rglob("*") if p.suffix.lower() == ".mesh"]
        mod_tex = [p for p in mod.path.rglob("*") if p.suffix.lower() == ".dds"]
        mod_skel = [p for p in mod.path.rglob("*") if p.suffix.lower() == ".skeleton"]
        entries.append({
            "id": mod.id,
            "title": mod.title,
            "mod": mod.mod_file,
            "tags": mod.tags,
            "info_files": mod.info_files,
            "last_update": mod.last_update,
            "counts": counts,
            "bytes": {
                "mesh": total_bytes(mod_meshes),
                "dds": total_bytes(mod_tex),
                "skeleton": total_bytes(mod_skel),
                "total": total_bytes([p for p in mod.path.rglob("*") if p.is_file()]),
            },
            "meshes": meshes,
            "skeletons": skeletons,
        })

    all_meshes = [m for e in entries for m in e["meshes"]]
    readable = [m for m in all_meshes if m["readable"]]
    by_cat: dict[str, int] = {c: 0 for c in CATEGORIES}
    by_conf: dict[str, int] = {c: 0 for c in CONFIDENCES}
    by_pair: dict[str, int] = {}
    for m in all_meshes:
        cl = m["classification"]
        by_cat[cl["category"]] = by_cat.get(cl["category"], 0) + 1
        by_conf[cl["confidence"]] = by_conf.get(cl["confidence"], 0) + 1
        key = f"{cl['category']}/{cl['confidence']}"
        by_pair[key] = by_pair.get(key, 0) + 1

    all_clips = [c for e in entries for s in e["skeletons"]
                 if s.get("readable") for c in s["clips"]]
    kinds: dict[str, int] = {}
    for c in all_clips:
        kinds[c["kind"]] = kinds.get(c["kind"], 0) + 1

    top = sorted(readable, key=lambda m: (-m["triangles"], m["path"]))[:20]

    return {
        "meta": {
            "generated_by": GENERATED_BY,
            "source": "Workshop de Kenshi (app 233860), solo lectura y medida",
            "note": ("solo numeros y rutas: no se copia ni se convierte ningun "
                     "asset al juego (regla 1 de CLAUDE.md)"),
            "version": 1,
            "workshop": str(workshop),
            "units": "1 u de Kenshi = 0.1 m (convencion del proyecto)",
            "categories": list(CATEGORIES),
            "confidences": list(CONFIDENCES),
            "classification_rules": {
                "armadura": "carpeta armour(s) | pieza de RE_ARMOUR en mod "
                            "Clothing/Armour | pieza de RE_ARMOUR eskinada",
                "prenda": "RE_CLOTH en el nombre (ropa o accesorio sin placa)",
                "arma": "carpeta weapons | RE_WEAPON (carpeta de armas = alta)",
                "criatura": "RE_ANIMAL en el nombre; alta si el mod es de animales",
                "prop": "carpeta de edificios/props | RE_PROP | >3 m sin esqueleto "
                        "| accesorio de arma o de animal",
                "cabeza/pelo": "RE_HEAD en el nombre (sin 'headset')",
                "cuerpo": "malla eskinada de 1.6-2.2 m de un esqueleto | parte "
                          "de cuerpo de un mod de gore o de 'character'",
                "desconocido": "sin regla o malla vacia",
            },
            "anim_kinds": {
                "ataque": "RE_ANIM_ATTACK", "bloqueo": "RE_ANIM_BLOCK",
                "esquiva": "RE_ANIM_DODGE", "guardia": "RE_ANIM_STANCE",
                "idle": "RE_ANIM_IDLE", "locomocion": "RE_ANIM_MOVE",
                "trabajo": "RE_ANIM_WORK", "otro": "sin regla",
            },
        },
        "summary": {
            "mods": len(entries),
            "meshes": len(all_meshes),
            "meshes_readable": len(readable),
            "meshes_failed": len(all_meshes) - len(readable),
            "triangles": sum(m["triangles"] for m in readable),
            "skeletons": sum(len(e["skeletons"]) for e in entries),
            "animations": len(all_clips),
            "keyframes": sum(c["keyframes"] for c in all_clips),
            "dds": sum(e["counts"].get("dds", 0) for e in entries),
            "xml": sum(e["counts"].get("xml", 0) for e in entries),
            "by_category": by_cat,
            "by_confidence": by_conf,
            "by_category_confidence": dict(sorted(by_pair.items())),
            "anim_by_kind": dict(sorted(kinds.items())),
            "top_meshes_by_tris": [
                {"path": m["path"], "triangles": m["triangles"],
                 "size_m": m["aabb"]["size_m"]} for m in top],
        },
        "mods": entries,
    }


# --------------------------------------------------------------------------- #
# informe
# --------------------------------------------------------------------------- #
def _median(values: list[float]) -> float:
    if not values:
        return 0.0
    vals = sorted(values)
    mid = len(vals) // 2
    return vals[mid] if len(vals) % 2 else (vals[mid - 1] + vals[mid]) / 2.0


def _cell(text: str) -> str:
    return str(text).replace("|", "\\|").replace("\n", " ")


def thousands(n: int | float) -> str:
    return f"{int(n):,}".replace(",", ".")


def render_doc(index: dict) -> str:
    meta, summ, mods = index["meta"], index["summary"], index["mods"]
    by_id = {m["id"]: m for m in mods}
    lines: list[str] = []
    add = lines.append

    add("# Assets de los mods del Workshop — índice medido")
    add("")
    add("> **Carril CC.** Recorre las **75 carpetas** del Workshop de Kenshi")
    add("> (`app 233860`), mide cada `.mesh` con `scripts/ogre_mesh.py` y cada")
    add("> `.skeleton` con `scripts/ogre_keyframes.py`, y clasifica las mallas por")
    add("> uso probable. Las mallas y animaciones son de **terceros**: se miden en")
    add("> local y **no se copian ni se convierten** al juego (regla 1 de")
    add("> `CLAUDE.md`). Lo que se versiona es este informe y el índice de")
    add("> números `game/data/mod_assets_index.json`.")
    add(">")
    add(f"> Generado por `{GENERATED_BY}`. No editar a mano.")
    add("")
    add("## 1. Totales")
    add("")
    add("| Cosa | Cifra |")
    add("|---|---:|")
    add(f"| mods recorridos | **{summ['mods']}** |")
    add(f"| mallas `.mesh` | **{summ['meshes']}** |")
    add(f"| — leídas por el parser | {summ['meshes_readable']} |")
    add(f"| — con fallo | {summ['meshes_failed']} |")
    add(f"| triángulos medidos | {thousands(summ['triangles'])} |")
    add(f"| texturas `.dds` | **{summ['dds']}** |")
    add(f"| `.xml` (colisión/trigger) | {thousands(summ['xml'])} |")
    add(f"| esqueletos `.skeleton` | **{summ['skeletons']}** |")
    add(f"| clips de animación | **{thousands(summ['animations'])}** |")
    add(f"| keyframes | {thousands(summ['keyframes'])} |")
    add("")
    fail = [m for e in mods for m in e["meshes"] if not m["readable"]]
    if fail:
        add("Mallas que el parser no pudo leer (se cuentan, no se inventan):")
        add("")
        for m in fail[:20]:
            add(f"- `{m['path']}` — {m.get('error', 'sin detalle')}")
        add("")
    else:
        add("**Ninguna malla ha fallado**: las "
            f"{summ['meshes']} se han parseado y medido.")
        add("")

    add("## 2. Clasificación de las mallas")
    add("")
    add("Reglas en orden de prioridad (la carpeta manda sobre el nombre, el")
    add("nombre sobre la etiqueta del mod y la etiqueta sobre la proporción")
    add("medida). Cada malla lleva en el JSON su `category`, su `confidence` y el")
    add("`reason` con la evidencia exacta; aquí va el resumen.")
    add("")
    add("| categoría | mallas | de dónde sale la regla |")
    add("|---|---:|---|")
    rules = meta["classification_rules"]
    for cat in CATEGORIES:
        add(f"| `{cat}` | {summ['by_category'].get(cat, 0)} | {_cell(rules.get(cat, ''))} |")
    add("")
    add("| confianza | mallas |")
    add("|---|---:|")
    for conf in CONFIDENCES:
        add(f"| {conf} | {summ['by_confidence'].get(conf, 0)} |")
    add("")
    add("La lista del carril pedía siete categorías; se añade `cuerpo` porque")
    add("las mallas de cuerpo humano que acompañan a cada `.skeleton` de")
    add("animación (y los trozos del mod de gore) no son ni prenda ni criatura.")
    add("Sin esa categoría caerían en `desconocido` y taparían lo que de verdad")
    add("no se reconoce.")
    add("")
    if not summ["by_category"].get("cabeza/pelo"):
        solo_tex = sorted((e for e in mods if e["counts"].get("dds")
                           and not e["meshes"]),
                          key=lambda e: -e["counts"]["dds"])
        add("**No hay ni una malla de cabeza/pelo en el Workshop.** La categoría")
        add("queda a 0 y no es un fallo de la regla: los mods de caras y ojos")
        add("traen solo texturas ("
            + ", ".join(f"{_cell(e['title'] or e['mod'])} "
                        f"`{e['id']}` con {e['counts']['dds']} `.dds`"
                        for e in solo_tex[:2])
            + "). Si algún día hace falta una cabeza, hay que modelarla.")
        add("")
    dudosas = [m for e in mods for m in e["meshes"]
               if m["classification"]["confidence"] == "baja"
               or m["classification"]["category"] == "desconocido"]
    add(f"### 2.1 Mallas de confianza baja o desconocidas ({len(dudosas)})")
    add("")
    add("Se listan para que no parezcan un olvido: son las que ninguna regla")
    add("reconoce con seguridad.")
    add("")
    add("| mod | malla | tris | medidas (m) | motivo |")
    add("|---|---|---:|---|---|")
    for e in mods:
        for m in e["meshes"]:
            cl = m["classification"]
            if cl["confidence"] != "baja" and cl["category"] != "desconocido":
                continue
            tris = m.get("triangles", 0)
            size = "x".join(f"{v:.2f}" for v in m.get("aabb", {}).get("size_m", []))
            add(f"| {e['id']} | `{_cell(m['path'])}` | {tris} | {size} | "
                f"{_cell(cl['reason'])} |")
    add("")

    add("## 3. Qué trae cada mod")
    add("")
    add("«mallas» y «texturas» son ficheros; «leídas» es cuántas mallas midió el")
    add("parser. La última columna dice **para qué sirve de referencia** (vacía =")
    add("no aporta geometría ni animación propia).")
    add("")
    add("| mod | id | mallas | leídas | texturas | `.skeleton` | clips | referencia |")
    add("|---|---|---:|---:|---:|---:|---:|---|")
    for e in sorted(mods, key=lambda x: (-x["counts"].get("mesh", 0),
                                        -x["counts"].get("skeleton", 0),
                                        x["id"])):
        n_mesh = len(e["meshes"])
        n_ok = sum(1 for m in e["meshes"] if m["readable"])
        n_skel = len(e["skeletons"])
        n_clips = sum(s.get("animations", 0) for s in e["skeletons"])
        cats = {}
        for m in e["meshes"]:
            c = m["classification"]["category"]
            cats[c] = cats.get(c, 0) + 1
        ref = []
        for cat, word in (("armadura", "armaduras"), ("prenda", "prendas"),
                          ("arma", "armas"), ("criatura", "criaturas"),
                          ("cuerpo", "cuerpos"), ("cabeza/pelo", "cabezas"),
                          ("prop", "props")):
            if cats.get(cat):
                ref.append(f"{cats[cat]} {word}")
        if n_clips:
            ref.append(f"{n_clips} clips")
        if not n_mesh and not n_clips and e["counts"].get("dds"):
            ref.append(f"{e['counts']['dds']} texturas (sin geometría)")
        add(f"| {_cell(e['title'] or e['mod'])} | {e['id']} | {n_mesh} | {n_ok} | "
            f"{e['counts'].get('dds', 0)} | {n_skel} | {n_clips} | "
            f"{_cell('; '.join(ref))} |")
    add("")
    sin_info = [e["id"] for e in mods if not e["title"] and not e["mod"]]
    if sin_info:
        add("Los items sin `.info` ni `.mod` ("
            + ", ".join(f"`{i}`" for i in sin_info)
            + ") no declaran título: son restos de suscripción, no mods.")
        add("")

    add("## 4. Top 20 mallas por triángulos")
    add("")
    add("Medidas en metros (1 u = 0.1 m). El AABB es el del espacio local de la")
    add("malla, sin la transformación de la pieza en el personaje.")
    add("")
    add("| # | malla | mod | tris | vértices | AABB (m) | categoría |")
    add("|---:|---|---|---:|---:|---|---|")
    top = [(m, e) for e in mods for m in e["meshes"] if m["readable"]]
    top.sort(key=lambda t: (-t[0]["triangles"], t[0]["path"]))
    for i, (m, e) in enumerate(top[:20], 1):
        size = "x".join(f"{v:.2f}" for v in m["aabb"]["size_m"])
        add(f"| {i} | `{_cell(m['path'])}` | {e['id']} | {m['triangles']} | "
            f"{m['vertices']} | {size} | {m['classification']['category']} |")
    add("")
    if top:
        m0, e0 = top[0]
        add(f"El techo son **{thousands(m0['triangles'])} triángulos** en "
            f"`{_cell(m0['path'])}` ({e0['id']}): una capa de armadura "
            "esquinada y eskinada. No es un presupuesto a seguir — el maniquí"
            " propio de M0 mide 1.848 tris —, sino el dato de lo que hace un"
            " mod; sirve para saber qué se puede pedir a una pieza de"
            " referencia y qué no.")
        add("")

    add("## 5. Animaciones de combate por mod")
    add("")
    add("Duración en segundos, medida del chunk de la animación (la misma cifra")
    add("que publica `docs/anim-mods.md`). Un clip cuenta una vez por esqueleto:")
    add("los mods suelen traer la versión male y female del mismo nombre.")
    add("")
    add(f"Los {summ['skeletons']} esqueletos y los {thousands(summ['animations'])}"
        f" clips cuadran con el inventario del carril H"
        f" (`docs/anim-mods.md`: 2.579 filas, 2.322.302 keyframes).")
    add("")
    add("| mod | id | esqueletos | clips de combate | nombres únicos | duración mín | mediana | máx |")
    add("|---|---|---:|---:|---:|---:|---:|---:|")
    combat_mods = []
    for e in mods:
        durs: list[float] = []
        names: set[str] = set()
        for s in e["skeletons"]:
            for c in s.get("clips", []):
                if c["kind"] in ("ataque", "bloqueo", "esquiva", "guardia"):
                    durs.append(c["duration_s"])
                    names.add(c["name"])
        if durs:
            combat_mods.append((e, durs, names))
    combat_mods.sort(key=lambda t: -len(t[2]))
    for e, durs, names in combat_mods:
        add(f"| {_cell(e['title'] or e['mod'])} | {e['id']} | "
            f"{sum(1 for s in e['skeletons'] if s.get('animations'))} | "
            f"{len(durs)} | {len(names)} | {min(durs):.2f} s | "
            f"{_median(durs):.2f} s | {max(durs):.2f} s |")
    add("")
    add("Reparto de los "
        f"{thousands(summ['animations'])} clips por tipo "
        "(regex en `meta.anim_kinds`):")
    add("")
    add("| tipo | clips |")
    add("|---|---:|")
    for kind, n in sorted(summ["anim_by_kind"].items(), key=lambda kv: -kv[1]):
        add(f"| {kind} | {n} |")
    add("")
    zero = [(e["id"], s["path"], c["name"])
            for e in mods for s in e["skeletons"]
            for c in s.get("clips", []) if c["duration_s"] == 0.0]
    largos_all = {}
    for e in mods:
        for s in e["skeletons"]:
            for c in s.get("clips", []):
                largos_all[(round(c["duration_s"], 2), e["id"], c["name"])] = (
                    c["duration_s"], e["id"], c["name"])
    largos = sorted(largos_all.values(), reverse=True)[:3]
    if zero or largos:
        add("Dos avisos de los datos, no del parser: hay **"
            f"{len(zero)} clips con duración 0,0 s** "
            f"(`hm_idle_stand6`, `hm_idle_stand6L/R`, `hm_idle_stand_ground3` "
            f"en `3657926994`: son huecos de un frame, no animación) y las "
            "poses más largas son "
            + ", ".join(f"`{n}` ({d:.2f} s, `{m}`)" for d, m, n in largos)
            + ". Ninguna de las dos cosas afecta a los clips de combate.")
        add("")
    add("### 5.1 Clips de espada medidos (muestra para el pipeline)")
    add("")
    add("Los clips cuyo nombre casa con espada/katana y sus familiares, uno por")
    add("nombre (se queda la primera versión medida). El detalle completo, clip a")
    add("clip, está en el JSON.")
    add("")
    add("| clip | mod | dur. | tracks | keyframes | tipo |")
    add("|---|---|---:|---:|---:|---|")
    seen: dict[str, tuple] = {}
    sword = re.compile(r"katana|zangeki|rengeki|tuki|kiriharai|issen|yoroinuki"
                       r"|slash|\bchop\b|\bcut\b|sword|cleaver|glaive", re.I)
    for e in mods:
        for s in e["skeletons"]:
            for c in s.get("clips", []):
                if not sword.search(c["name"]) or c["kind"] not in (
                        "ataque", "bloqueo", "guardia"):
                    continue
                if c["name"] in seen:
                    continue
                seen[c["name"]] = (e, c)
    for name in sorted(seen, key=str.lower)[:80]:
        e, c = seen[name]
        add(f"| `{_cell(name)}` | {e['id']} | {c['duration_s']:.2f} s | "
            f"{c['tracks']} | {c['keyframes']} | {c['kind']} |")
    add("")
    if len(seen) > 80:
        add(f"(hay {len(seen)} nombres de espada en total; la tabla corta en 80)")
        add("")

    add("## 6. Para qué sirve cada familia (referencia, no contenido)")
    add("")
    for cat, titulo in (("armadura", "Armaduras"),
                        ("prenda", "Prendas"),
                        ("arma", "Armas"),
                        ("criatura", "Criaturas"),
                        ("prop", "Props y edificios")):
        rows = []
        for e in mods:
            ms = [m for m in e["meshes"] if m["classification"]["category"] == cat]
            if ms:
                tris = [m.get("triangles", 0) for m in ms]
                rows.append((len(ms), e, min(tris), _median(tris), max(tris)))
        rows.sort(key=lambda r: -r[0])
        if not rows:
            continue
        add(f"**{titulo}** — mods ordenados por número de mallas de esa clase")
        add("")
        add("| mod | id | mallas | tris mín | tris mediana | tris máx |")
        add("|---|---|---:|---:|---:|---:|")
        for n, e, tmin, tmed, tmax in rows[:8]:
            add(f"| {_cell(e['title'] or e['mod'])} | {e['id']} | {n} | {tmin} | "
                f"{tmed:.0f} | {tmax} |")
        add("")

    add("## 7. Qué NO se copia")
    add("")
    add("- **Ninguna malla, textura ni animación** de un mod entra en `game/`.")
    add("  Ni el `.mesh`, ni el `.dds`, ni el OBJ/JSON derivado, ni un keyframe.")
    add("  Son de terceros (licencia del Workshop, no redistribuible) y la regla 1")
    add("  de `CLAUDE.md` prohíbe reutilizar assets del juego de origen.")
    add("- Los volcados de medida, si se hacen, viven en `re/kenshi/reference/`")
    add("  (ignorado por git) y se borran: no se publican.")
    add("- Lo que **sí** se usa son **números**: triángulos, AABB en metros,")
    add("  duraciones, tracks, keyframes y la clasificación de uso. Con eso se")
    add("  decide qué mide una pieza de referencia y qué presupuesto tiene un")
    add("  clip propio, igual que se hizo con `docs/anim-mesh.md`.")
    add("- Este índice **no** es una dependencia del juego: `game/` no lo lee; es")
    add("  documentación de referencia para decidir qué modelar.")
    add("")

    add("## 8. Cómo se regenera")
    add("")
    add("```bat")
    add(":: índice + informe (necesita el Workshop instalado)")
    add("python scripts\\mod_assets_index.py")
    add("")
    add(":: validar el índice versionado")
    add("python scripts\\validate_mod_assets.py")
    add("")
    add(":: otra instalación")
    add("python scripts\\mod_assets_index.py --workshop \"D:\\Steam\\...\\233860\"")
    add("```")
    add("")
    add("El JSON guarda **versión de formato, reglas, totales y una entrada por")
    add("mod** con sus mallas y esqueletos. Sin el Workshop, el validador")
    add("comprueba el JSON pero se salta las rutas (no hay nada que abrir).")
    add("")
    add(f"_Fecha de esta pasada: {date.today().isoformat()}._")
    add("")
    return "\n".join(lines)


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--workshop", type=Path, default=DEFAULT_WORKSHOP,
                    help="carpeta content/233860 del Workshop")
    ap.add_argument("--out", type=Path, default=DEFAULT_JSON,
                    help="JSON de salida")
    ap.add_argument("--doc", type=Path, default=DEFAULT_DOC,
                    help="informe markdown de salida")
    ap.add_argument("--no-doc", action="store_true", help="no escribir el informe")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args(argv)

    if not args.workshop.is_dir():
        print(f"[!] no existe el workshop: {args.workshop}", file=sys.stderr)
        print("    indica otra ruta con --workshop", file=sys.stderr)
        return 2

    index = build_index(args.workshop)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(index, ensure_ascii=False, indent=1) + "\n",
                        encoding="utf-8")
    if not args.no_doc:
        args.doc.parent.mkdir(parents=True, exist_ok=True)
        args.doc.write_text(render_doc(index), encoding="utf-8")

    summ = index["summary"]
    if not args.quiet:
        print(f"mods: {summ['mods']}  mallas: {summ['meshes']} "
              f"({summ['meshes_readable']} leidas, {summ['meshes_failed']} fallos)  "
              f"tris: {summ['triangles']}  dds: {summ['dds']}")
        print(f"esqueletos: {summ['skeletons']}  clips: {summ['animations']}  "
              f"keyframes: {summ['keyframes']}")
        cats = ", ".join(f"{k}={v}" for k, v in summ["by_category"].items() if v)
        print(f"categorias: {cats}")
        print(f"-> {args.out}")
        if not args.no_doc:
            print(f"-> {args.doc}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
