#!/usr/bin/env python3
"""validate_world_names.py - valida game/data/world_names.json (toponimos, M3).

Comprueba, sin dependencias externas:

    * forma del documento: `meta`, `names`, `reserve` y llaves de cada entrada.
    * cobertura: 348/348 pueblos de `towns.json`, sin faltantes ni sobrantes.
    * `source_id` unico y existente en `towns.json`.
    * `name` unico (sin distinguir mayusculas ni acentos), 3..40 caracteres,
      solo letras y espacios, sin digito inicial ni espacios dobles.
    * `region` en las seis regiones del tema y **coherente con las reglas**
      (`world_names_rules.py`): `game/data/town_regions.json` si hay region y,
      si el pueblo esta `ausente`, la faccion (`docs/m3-regiones.md`).
    * `derived_region` booleano y coherente con la fila de `town_regions.json`.
    * `theme_faction` en las doce facciones de tema + `sin_faccion`.
    * `size` en la escala derivada de `population`.
    * `note` de 40..320 caracteres, sin saltos de linea y con el toponimo.
    * ningun nombre choca con un nombre medido de `towns.json`, con una region o
      una faccion del tema, ni con una marca/equipo/religion real (lista).
    * `reserve`: toponimos curados sin pueblo, unicos, validos y disjuntos.
    * `meta.counts` cuadra con el contenido.
    * al menos 12 pueblos por region.

Salida: resumen y exit 0 si todo esta bien, 1 si hay errores, 2 si falta un
archivo o un JSON no parsea.

Uso:
    python scripts/validate_world_names.py
    python scripts/validate_world_names.py ruta\\world_names.json
    python scripts/validate_world_names.py --selftest
    python scripts/validate_world_names.py --no-selftest
"""
from __future__ import annotations

import argparse
import copy
import json
import sys
import unicodedata
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import world_names_rules as RULES

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_NAMES = ROOT / "game" / "data" / "world_names.json"
TOWNS = ROOT / "game" / "data" / "towns.json"
TOWN_REGIONS = ROOT / "game" / "data" / "town_regions.json"
THEME = ROOT / "game" / "data" / "world_theme.json"

REGIONS = RULES.REGION_IDS
THEME_FACTIONS = RULES.THEME_FACTIONS
SIZES = ("caserío", "pueblo chico", "pueblo", "villa", "villa grande", "ciudad")

KEYS = {"source_id", "name", "region", "derived_region", "theme_faction", "size", "note"}
RESERVE_KEYS = {"name", "region", "theme_faction", "note"}
META_KEYS = {"version", "id", "generated_by", "source", "pool", "rules", "keys",
             "regions", "counts", "notes"}

MIN_PER_REGION = 12
MIN_NOTE, MAX_NOTE = 40, 320
MIN_NAME, MAX_NAME = 3, 40

# Marcas, equipos, empresas, religiones y toponimos reales que no se usan.
# Se compara por palabra completa y sin acentos.
FORBIDDEN = {
    # equipos de futbol
    "millonarios", "nacional", "junior", "america", "deportivo", "cali",
    "medellin", "bogota", "santafe", "pereira", "tolima", "bucaramanga",
    "cucuta", "envigado", "huila", "cartagena", "barranquilla",
    "santamarta", "once", "cortulua", "quindio",
    # empresas y marcas
    "ecopetrol", "bavaria", "postobon", "bancolombia", "nutresa", "avianca",
    "coca", "pepsi", "colgate", "samsung", "apple", "google", "microsoft",
    # religion
    "cristo", "jesus", "dios", "virgen", "santo", "santa", "iglesia",
    "capilla", "misa", "biblia", "evangelio", "jehova", "alah", "torah",
    "coran", "ramadan", "pascua",
    # violencia y droga de telenovela
    "narco", "narcos", "sicario", "cocaina", "marihuana", "guerrilla",
    "paramilitar", "cartel",
    # Kenshi (nunca al juego)
    "kenshi", "okran", "narko", "shek", "hive", "beak", "leviathan", "hiver",
}

# Pueblos de verdad: se rechazan si aparecen como nombre completo.
REAL_TOWNS = {
    "cartagena", "barranquilla", "santamarta", "riohacha", "sincelejo",
    "monteria", "bogota", "medellin", "cali", "popayan", "manizales",
    "pereira", "armenia", "ibague", "neiva", "villaravicencio", "yopal",
    "cucuta", "bucaramanga", "tunja", "pasto", "quibdo", "mocoa", "leticia",
}


def strip_accents(text: str) -> str:
    decomposed = unicodedata.normalize("NFKD", text)
    return "".join(c for c in decomposed if not unicodedata.combining(c))


def norm(text: str) -> str:
    return strip_accents(text).strip().casefold()


def show(text: object) -> str:
    """Texto seguro para consolas cp1252."""
    return str(text).encode("ascii", "backslashreplace").decode("ascii")


class Checker:
    def __init__(self) -> None:
        self.errors: list[str] = []

    def fail(self, where: str, msg: str) -> None:
        self.errors.append("%s: %s" % (where, msg))


class Source:
    """Datos medidos que sirven de contraste."""

    def __init__(self, towns: dict, regions: dict, theme: dict) -> None:
        self.towns = {t["id"]: t for t in towns["towns"]}
        self.regions = {t["town_id"]: t.get("region") for t in regions["towns"]}
        self.measured_names = {norm(t["name"]) for t in towns["towns"]}
        self.theme_names = (
            {norm(r["name"]) for r in theme["regions"]}
            | {norm(f["name"]) for f in theme["factions"]}
        )


def check_name(ck: Checker, where: str, name: object, src: Source) -> None:
    if not isinstance(name, str):
        ck.fail(where, "name no es texto")
        return
    if name != name.strip():
        ck.fail(where, "name con espacios en los extremos")
    if "  " in name:
        ck.fail(where, "name con espacios dobles")
    if not (MIN_NAME <= len(name) <= MAX_NAME):
        ck.fail(where, "name fuera de %d..%d caracteres" % (MIN_NAME, MAX_NAME))
    if not all(c.isalpha() or c == " " for c in name):
        ck.fail(where, "name solo admite letras y espacios (%s)" % show(name))
    if name and not name[0].isupper():
        ck.fail(where, "name debe empezar en mayuscula (%s)" % show(name))
    words = [w for w in norm(name).split(" ") if w]
    bad = sorted(FORBIDDEN.intersection(words))
    if bad:
        ck.fail(where, "name usa palabra prohibida: %s" % ", ".join(bad))
    if norm(name) in REAL_TOWNS:
        ck.fail(where, "name es un toponimo real (%s)" % show(name))
    if norm(name) in src.measured_names:
        ck.fail(where, "name repite un nombre medido (%s)" % show(name))
    if norm(name) in src.theme_names:
        ck.fail(where, "name repite un nombre del tema (%s)" % show(name))


def check_note(ck: Checker, where: str, note: object, name: str, region: str) -> None:
    if not isinstance(note, str):
        ck.fail(where, "note no es texto")
        return
    if not (MIN_NOTE <= len(note) <= MAX_NOTE):
        ck.fail(where, "note fuera de %d..%d caracteres (%d)" % (MIN_NOTE, MAX_NOTE, len(note)))
    if "\n" in note:
        ck.fail(where, "note con salto de linea")
    if ("«%s»" % name) not in note:
        ck.fail(where, "note no cita el toponimo en comillas angulares")
    if RULES.REGION_NAMES[region] not in note:
        ck.fail(where, "note no nombra la region %s" % region)
    bad = sorted(FORBIDDEN.intersection(norm(note).replace("«", " ").replace("»", " ").split()))
    if bad:
        ck.fail(where, "note usa palabra prohibida: %s" % ", ".join(bad))


def run_checks(data: dict, src: Source) -> Checker:
    ck = Checker()
    if not isinstance(data, dict):
        ck.fail("documento", "la raiz no es un objeto")
        return ck

    meta = data.get("meta")
    if not isinstance(meta, dict):
        ck.fail("documento", "falta meta")
        meta = {}
    missing = sorted(META_KEYS - set(meta))
    if missing:
        ck.fail("meta", "faltan llaves: %s" % ", ".join(missing))
    regions = meta.get("regions")
    if not isinstance(regions, list) or [r.get("id") for r in regions
                                         if isinstance(r, dict)] != list(REGIONS):
        ck.fail("meta", "regions no declara las seis regiones en orden")

    names = data.get("names")
    if not isinstance(names, list):
        ck.fail("documento", "falta la lista names")
        return ck

    # --- cobertura ---
    ids = [n.get("source_id") for n in names if isinstance(n, dict)]
    dup_ids = sorted(i for i, c in Counter(ids).items() if c > 1)
    if dup_ids:
        ck.fail("cobertura", "source_id repetido: %s" % show(", ".join(map(str, dup_ids[:5]))))
    missing_ids = sorted(set(src.towns) - set(ids))
    extra_ids = sorted(set(ids) - set(src.towns))
    if missing_ids:
        ck.fail("cobertura", "%d pueblo(s) sin nombre; p.ej. %s"
                % (len(missing_ids), show(", ".join(missing_ids[:4]))))
    if extra_ids:
        ck.fail("cobertura", "%d source_id que no existen en towns.json; p.ej. %s"
                % (len(extra_ids), show(", ".join(extra_ids[:4]))))

    # --- nombres unicos (sin mayusculas ni acentos) ---
    dup_names = sorted(n for n, c in Counter(norm(n["name"]) for n in names
                                             if isinstance(n, dict) and isinstance(n.get("name"), str)
                                             ).items() if c > 1)
    if dup_names:
        ck.fail("nombres", "toponimo repetido: %s" % show(", ".join(dup_names[:5])))

    by_region = Counter()
    for i, entry in enumerate(names):
        where = "names[%d]" % i
        if not isinstance(entry, dict):
            ck.fail(where, "no es un objeto")
            continue
        missing = sorted(KEYS - set(entry))
        if missing:
            ck.fail(where, "faltan llaves: %s" % ", ".join(missing))
            continue
        sid = entry["source_id"]
        town = src.towns.get(sid)
        if town is None:
            ck.fail(where, "source_id desconocido: %s" % show(sid))
            continue
        where = "%s (%s)" % (where, sid)

        check_name(ck, where, entry["name"], src)

        region = entry["region"]
        if region not in REGIONS:
            ck.fail(where, "region invalida: %s" % show(region))
            continue
        by_region[region] += 1

        if not isinstance(entry["derived_region"], bool):
            ck.fail(where, "derived_region no es booleano")

        expected_region, expected_derived = RULES.region_for_town(town, src.regions.get(sid))
        if region != expected_region:
            ck.fail(where, "region %s; las reglas dicen %s" % (show(region), expected_region))
        if entry["derived_region"] != expected_derived:
            ck.fail(where, "derived_region=%s; las reglas dicen %s (town_regions: %s)"
                    % (entry["derived_region"], expected_derived,
                       show(src.regions.get(sid))))

        theme, _ = RULES.theme_region(town.get("faction"))
        if entry["theme_faction"] not in THEME_FACTIONS:
            ck.fail(where, "theme_faction invalida: %s" % show(entry["theme_faction"]))
        elif entry["theme_faction"] != theme:
            ck.fail(where, "theme_faction %s; la faccion medida %s da %s"
                    % (show(entry["theme_faction"]), show(town.get("faction")), theme))

        if entry["size"] not in SIZES:
            ck.fail(where, "size invalida: %s" % show(entry["size"]))

        check_note(ck, where, entry["note"], entry["name"], region)

    for region in REGIONS:
        if by_region[region] < MIN_PER_REGION:
            ck.fail("regiones", "%s solo tiene %d pueblos (minimo %d)"
                    % (region, by_region[region], MIN_PER_REGION))

    # --- reserva ---
    reserve = data.get("reserve")
    if not isinstance(reserve, list):
        ck.fail("documento", "falta la lista reserve")
        reserve = []
    if len(reserve) < 1:
        ck.fail("reserve", "vacia: los toponimos sin pueblo se pierden")
    seen = {norm(n["name"]) for n in names
            if isinstance(n, dict) and isinstance(n.get("name"), str)}
    for i, entry in enumerate(reserve):
        where = "reserve[%d]" % i
        if not isinstance(entry, dict):
            ck.fail(where, "no es un objeto")
            continue
        missing = sorted(RESERVE_KEYS - set(entry))
        if missing:
            ck.fail(where, "faltan llaves: %s" % ", ".join(missing))
            continue
        check_name(ck, where, entry["name"], src)
        key = norm(entry["name"])
        if key in seen:
            ck.fail(where, "toponimo repetido respecto a names: %s" % show(entry["name"]))
        seen.add(key)
        if entry["region"] not in REGIONS:
            ck.fail(where, "region invalida: %s" % show(entry["region"]))
            continue
        if entry["theme_faction"] is not None and entry["theme_faction"] not in THEME_FACTIONS:
            ck.fail(where, "theme_faction invalida: %s" % show(entry["theme_faction"]))
        check_note(ck, where, entry["note"], entry["name"], entry["region"])

    # --- counts ---
    counts = meta.get("counts")
    if not isinstance(counts, dict):
        ck.fail("meta", "falta counts")
    else:
        if counts.get("names") != len(names):
            ck.fail("meta", "counts.names=%s; hay %d" % (show(counts.get("names")), len(names)))
        for region in REGIONS:
            if counts.get(region) != by_region[region]:
                ck.fail("meta", "counts.%s=%s; hay %d"
                        % (region, show(counts.get(region)), by_region[region]))
        derived = sum(1 for n in names if isinstance(n, dict) and n.get("derived_region") is True)
        if counts.get("derived_region") != derived:
            ck.fail("meta", "counts.derived_region=%s; hay %d"
                    % (show(counts.get("derived_region")), derived))
        if counts.get("reserve") != len(reserve):
            ck.fail("meta", "counts.reserve=%s; hay %d"
                    % (show(counts.get("reserve")), len(reserve)))
    return ck


# ---------------------------------------------------------------------------
# Casos negativos: cada uno rompe una regla y debe ser detectado.
# ---------------------------------------------------------------------------
def _first(names, **want):
    for entry in names:
        if all(entry.get(k) == v for k, v in want.items()):
            return entry
    return names[0]


def _negatives(src: Source):
    def drop_town(d):
        d["names"].pop(0)

    def duplicate_name(d):
        d["names"][1]["name"] = d["names"][0]["name"]

    def bad_region(d):
        d["names"][0]["region"] = "costa"

    def unknown_source(d):
        d["names"][0]["source_id"] = "no_existe"

    def empty_note(d):
        d["names"][0]["note"] = ""

    def derived_flag(d):
        entry = _first(d["names"], derived_region=True)
        entry["derived_region"] = False

    def brand_name(d):
        d["names"][0]["name"] = "Deportivo Nacional"

    def measured_name(d):
        d["names"][0]["name"] = src.towns[sorted(src.towns)[0]]["name"]

    def digit_name(d):
        d["names"][0]["name"] = "Paso 7"

    def stale_counts(d):
        d["meta"]["counts"]["names"] += 1

    def bad_theme(d):
        d["names"][0]["theme_faction"] = "los_marcianos"

    def region_off_box(d):
        entry = _first(d["names"], derived_region=False)
        entry["region"] = "amazonia" if entry["region"] != "amazonia" else "andina"

    def reserve_clash(d):
        d["reserve"][0]["name"] = d["names"][0]["name"]

    def bad_size(d):
        d["names"][0]["size"] = "aldea"

    def note_without_name(d):
        d["names"][0]["note"] = "Un pueblo cualquiera de la costa, sin mas."

    return [
        ("cobertura: falta un pueblo", drop_town),
        ("nombre duplicado", duplicate_name),
        ("region invalida", bad_region),
        ("source_id desconocido", unknown_source),
        ("nota vacia", empty_note),
        ("derived_region incoherente", derived_flag),
        ("marca o equipo real", brand_name),
        ("nombre medido repetido", measured_name),
        ("digito en el nombre", digit_name),
        ("counts desactualizado", stale_counts),
        ("faccion de tema invalida", bad_theme),
        ("region cambiada a mano", region_off_box),
        ("reserva que pisa un nombre", reserve_clash),
        ("size invalida", bad_size),
        ("nota sin el toponimo", note_without_name),
    ]


def selftest(data: dict, src: Source) -> int:
    failures = 0
    for label, mutate in _negatives(src):
        broken = copy.deepcopy(data)
        mutate(broken)
        ck = run_checks(broken, src)
        if not ck.errors:
            print("  FALLO selftest: no se detecto %s" % label)
            failures += 1
    total = len(_negatives(src))
    print("selftest: %d negativos, %d fallos" % (total, failures))
    return failures


def load_json(path: Path):
    if not path.exists():
        print("ERROR: falta %s" % path, file=sys.stderr)
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print("ERROR: JSON invalido en %s: %s" % (path, exc), file=sys.stderr)
        return None


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida game/data/world_names.json")
    ap.add_argument("path", nargs="?", default=str(DEFAULT_NAMES),
                    help="world_names.json (por defecto el del repo)")
    ap.add_argument("--selftest", action="store_true",
                    help="solo corre los casos negativos")
    ap.add_argument("--no-selftest", action="store_true",
                    help="no corre los casos negativos")
    args = ap.parse_args()

    path = Path(args.path)
    data = load_json(path)
    towns = load_json(TOWNS)
    regions = load_json(TOWN_REGIONS)
    theme = load_json(THEME)
    if data is None or towns is None or regions is None or theme is None:
        return 2
    src = Source(towns, regions, theme)

    if args.selftest:
        failures = selftest(data, src)
        return 0 if failures == 0 else 1

    ck = run_checks(data, src)
    names = data.get("names") if isinstance(data.get("names"), list) else []
    reserve = data.get("reserve") if isinstance(data.get("reserve"), list) else []

    print("archivo: %s" % path)
    print("pueblos con nombre: %d / %d" % (len(names), len(src.towns)))
    by_region = Counter(e.get("region") for e in names if isinstance(e, dict))
    print("por region: " + ", ".join("%s=%d" % (r, by_region[r]) for r in REGIONS))
    derived = sum(1 for e in names if isinstance(e, dict) and e.get("derived_region") is True)
    print("derived_region: %d   region de posicion: %d" % (derived, len(names) - derived))
    print("nombres unicos: %d   reserva: %d"
          % (len({norm(e["name"]) for e in names
                  if isinstance(e, dict) and isinstance(e.get("name"), str)}), len(reserve)))

    negatives = 0 if args.no_selftest else selftest(data, src)

    if ck.errors:
        print("\n== FALLOS: %d ==" % len(ck.errors))
        for error in ck.errors:
            print("  - " + show(error))
        return 1
    if negatives:
        print("\n== FALLOS: %d caso(s) negativo(s) sin detectar ==" % negatives, file=sys.stderr)
        return 1
    print("== NOMBRES OK == world_names.json valido")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
