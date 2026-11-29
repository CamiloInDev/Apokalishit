#!/usr/bin/env python3
"""validate_text.py - valida game/data/world_text.json (pack de texto propio, M3).

Comprueba, sin dependencias externas:

    * forma del documento: `meta` y `factions` con las claves declaradas.
    * `meta`: version, contextos, placeholders, roles, topes de longitud y
      conteos que cuadren con el contenido real.
    * cruce con game/data/world_theme.json: mismas facciones (ni una mas ni una
      menos), mismo `name` y misma `region`; el texto no puede inventar faccion.
    * cobertura 12 x 6: cada faccion tiene los 6 contextos y cada contexto trae
      entre 6 y 8 lineas (504 lineas hoy).
    * lineas: longitud 20..190, sin espacios dobles ni bordes, con puntuacion
      final y con `¿`/`¡` balanceados.
    * placeholders: solo {player}, {town}, {faction}, {item}; ninguno suelto y
      cada uno usado al menos 8 veces en todo el pack.
    * duplicados exactos (sin distinguir mayusculas ni acentos) y aperturas
      repetidas (mismas 3 primeras palabras en el mismo contexto, tope 3).
    * palabras prohibidas: marcas, equipos, religiosos, politicos, bandas,
      cliches de narco y nombres propios de Kenshi (por registro, no por tema).
    * acentos: lista de formas sin tilde que nunca son correctas en este pack.
    * 18 casos negativos sobre copias en memoria.

Salida: resumen y exit 0 si todo esta bien, 1 si hay errores, 2 si falta un
archivo o el JSON no parsea. Los mensajes son ASCII (solo ids), aunque el JSON
use UTF-8 con acentos.

Uso:
    python scripts/validate_text.py
    python scripts/validate_text.py ruta\\world_text.json
    python scripts/validate_text.py --no-selftest
"""
from __future__ import annotations

import argparse
import copy
import json
import re
import sys
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_TEXT = ROOT / "game" / "data" / "world_text.json"
THEME = ROOT / "game" / "data" / "world_theme.json"

CONTEXTS = ("greeting", "threat", "trade", "rumor", "surrender", "taunt")
PLACEHOLDERS = ("{player}", "{town}", "{faction}", "{item}")
TOP_KEYS = {"meta", "factions"}
FACTION_KEYS = {"name", "region", "voice", "roles", "lines"}
META_KEYS = {"version", "id", "name", "fecha", "generated_by", "source", "legal",
             "language", "contexts", "placeholders", "roles", "counts",
             "per_context", "line_length", "mapping", "rules", "notes"}
MAPPING_KEYS = {"status", "note", "key", "context_source", "caveat"}

MIN_LINES = 6
MAX_LINES = 8
MIN_LEN = 20
MAX_LEN = 190
MIN_VOICE = 30
MIN_ROLES = 1
MAX_ROLES = 3
MIN_PLACEHOLDER_USES = 8
OPENER_LIMIT = 3          # 4 lineas con las mismas 3 palabras ya es formula

PLACEHOLDER_RE = re.compile(r"\{[^{}]*\}")
BOUND = r"(?<![0-9A-Za-z\u00c0-\u024f])"
END_BOUND = r"(?![0-9A-Za-z\u00c0-\u024f])"

# Formas sin tilde que no son palabras validas en este registro. Las ambiguas
# (esta/este, mas, mi, si, tu, el, se, que, como, donde, cuando, quien, cuanto,
# cual, solo, aun, rio, frio, publico, practico, medico) NO entran: ahi decide
# el contexto y el validador no adivina.
MISSING_ACCENT = (
    "aqui", "asi", "alla", "alli", "ahi", "tambien", "despues", "manana", "ano",
    "nino", "nina", "senal", "dueno", "verguenza", "arpon", "caiman", "carbon",
    "polvora", "bateria", "mediodia", "todavia", "facil", "dificil", "ultimo",
    "ultima", "proximo", "proxima", "tecnico", "politico", "unico", "fisico",
    "logico", "clasico", "basico", "rapido", "palido", "humedo", "calido", "dia",
    "guia", "energia", "policia", "garantia", "economia", "carcel", "arbol",
    "azucar", "album", "regimen", "corazon", "razon", "nacion", "oracion",
    "procesion", "rendicion", "informacion", "decision", "region", "cancion",
    "sermon", "boton", "camion", "compasion", "estacion", "funcion", "leccion",
    "mision", "opinion", "pasion", "religion", "reunion", "television",
    "version", "vision", "union", "cause", "idol", "musica", "sabado",
    "telefono", "microfono", "analisis", "sintesis", "hipotesis", "parentesis",
)

# (termino normalizado, motivo). Se busca como palabra completa sobre el texto
# sin tildes, asi que "Jesús" y "Jesus" caen en la misma regla.
BANNED = (
    # -- texto y nombres propios de Kenshi --------------------------------
    ("kenshi", "texto de Kenshi"),
    ("shek", "Kenshi"),
    ("okran", "Kenshi"),
    ("narko", "Kenshi"),
    ("holy nation", "Kenshi"),
    ("united cities", "Kenshi"),
    ("skin bandit", "Kenshi"),
    ("beak thing", "Kenshi"),
    ("flotsam", "Kenshi"),
    ("rebirth", "Kenshi"),
    # -- marcas ------------------------------------------------------------
    ("coca-cola", "marca real"),
    ("cocacola", "marca real"),
    ("postobon", "marca real"),
    ("bavaria", "marca real"),
    ("aguila", "marca real"),
    ("poker", "marca real"),
    ("alqueria", "marca real"),
    ("movistar", "marca real"),
    ("tigo", "marca real"),
    ("rappi", "marca real"),
    ("netflix", "marca real"),
    ("spotify", "marca real"),
    ("nike", "marca real"),
    ("adidas", "marca real"),
    ("toyota", "marca real"),
    ("chevrolet", "marca real"),
    ("renault", "marca real"),
    ("yamaha", "marca real"),
    ("samsung", "marca real"),
    # -- equipos de futbol -------------------------------------------------
    ("atletico nacional", "equipo real"),
    ("millonarios", "equipo real"),
    ("santa fe", "equipo real"),
    ("deportivo cali", "equipo real"),
    ("america de cali", "equipo real"),
    ("real madrid", "equipo real"),
    ("barcelona", "equipo real"),
    ("boca juniors", "equipo real"),
    ("river plate", "equipo real"),
    ("flamengo", "equipo real"),
    # -- personas reales ---------------------------------------------------
    ("pablo escobar", "persona real"),
    ("escobar", "persona real"),
    ("uribe", "politico real"),
    ("petro", "politico real"),
    ("maduro", "politico real"),
    ("chavez", "politico real"),
    ("falcao", "persona real"),
    ("shakira", "persona real"),
    ("maluma", "persona real"),
    ("j balvin", "persona real"),
    ("karol g", "persona real"),
    ("messi", "persona real"),
    ("ronaldo", "persona real"),
    ("maradona", "persona real"),
    # -- bandas y agrupaciones reales --------------------------------------
    ("aterciopelados", "banda real"),
    ("bomba estereo", "banda real"),
    ("systema solar", "banda real"),
    ("chocquibtown", "banda real"),
    # -- religiones reales -------------------------------------------------
    ("catolico", "religion real"),
    ("catolica", "religion real"),
    ("cristo", "religion real"),
    ("jesucristo", "religion real"),
    ("jesus", "religion real"),
    ("virgen", "religion real"),
    ("biblia", "religion real"),
    ("vaticano", "religion real"),
    ("iglesia", "religion real"),
    ("misa", "religion real"),
    ("catedral", "religion real"),
    ("obispo", "religion real"),
    ("rosario", "religion real"),
    ("evangelico", "religion real"),
    ("protestante", "religion real"),
    ("musulman", "religion real"),
    ("islam", "religion real"),
    ("budismo", "religion real"),
    # -- cliches de narco --------------------------------------------------
    ("narco", "cliche de narco"),
    ("narcotraficante", "cliche de narco"),
    ("sicario", "cliche de narco"),
    ("cartel", "cliche de narco"),
    ("capo", "cliche de narco"),
    ("cocaina", "cliche de narco"),
    ("marihuana", "cliche de narco"),
    ("basuco", "cliche de narco"),
    ("plata o plomo", "cliche de narco"),
    # -- insultos y estereotipos ------------------------------------------
    ("marica", "insulto"),
    ("maricon", "insulto"),
    ("hijueputa", "insulto"),
    ("gonorrea", "insulto"),
    ("malparido", "insulto"),
    ("indio", "estereotipo"),
    # -- toponimos y gentilicios reales ------------------------------------
    ("colombia", "toponimo real"),
    ("medellin", "toponimo real"),
    ("bogota", "toponimo real"),
    ("barranquilla", "toponimo real"),
    ("cartagena", "toponimo real"),
    ("mompox", "toponimo real"),
    ("magdalena", "toponimo real"),
    ("antioquia", "toponimo real"),
)


def norm(text: str) -> str:
    """Minusculas, sin tildes y con espacios simples (para comparar)."""
    text = unicodedata.normalize("NFD", text)
    text = "".join(ch for ch in text if unicodedata.category(ch) != "Mn")
    return re.sub(r"\s+", " ", text.casefold()).strip()


def words(text: str) -> list[str]:
    return re.findall(r"[a-z0-9]+", norm(text))


class Checker:
    def __init__(self) -> None:
        self.errors: list[str] = []

    def fail(self, where: str, msg: str) -> None:
        self.errors.append(f"{where}: {msg}")

    # -- helpers -----------------------------------------------------------
    @staticmethod
    def _str_list(value: object) -> bool:
        return (isinstance(value, list)
                and all(isinstance(v, str) and v.strip() for v in value))

    # -- top level ---------------------------------------------------------
    def check_top(self, data: object) -> dict:
        if not isinstance(data, dict):
            self.fail("raiz", "el JSON debe ser un objeto")
            return {}
        missing = TOP_KEYS - set(data)
        extra = set(data) - TOP_KEYS
        if missing:
            self.fail("raiz", f"faltan claves: {sorted(missing)}")
        if extra:
            self.fail("raiz", f"claves no declaradas: {sorted(extra)}")
        if not isinstance(data.get("meta"), dict):
            self.fail("meta", "debe ser un objeto")
        if not isinstance(data.get("factions"), dict) or not data.get("factions"):
            self.fail("factions", "debe ser un objeto no vacio indexado por id")
        return data

    # -- meta --------------------------------------------------------------
    def check_meta(self, meta: object, counts: dict,
                   used_placeholders: Counter) -> None:
        if not isinstance(meta, dict):
            return
        missing = META_KEYS - set(meta)
        extra = set(meta) - META_KEYS
        if missing:
            self.fail("meta", f"faltan claves: {sorted(missing)}")
        if extra:
            self.fail("meta", f"claves no declaradas: {sorted(extra)}")

        version = meta.get("version")
        if isinstance(version, bool) or not isinstance(version, int) or version < 1:
            self.fail("meta.version", "debe ser un entero >= 1")
        for key in ("id", "name", "fecha", "generated_by", "source", "legal", "language"):
            if not isinstance(meta.get(key), str) or not meta.get(key, "").strip():
                self.fail(f"meta.{key}", "debe ser una cadena no vacia")

        if meta.get("contexts") != list(CONTEXTS):
            self.fail("meta.contexts", f"debe declarar exactamente {list(CONTEXTS)}")
        if meta.get("placeholders") != list(PLACEHOLDERS):
            self.fail("meta.placeholders", f"debe declarar exactamente {list(PLACEHOLDERS)}")

        roles = meta.get("roles")
        if not self._str_list(roles):
            self.fail("meta.roles", "debe ser una lista de cadenas no vacia")
            roles = []
        elif len(set(roles)) != len(roles):
            self.fail("meta.roles", "tiene roles repetidos")
        for role in roles:
            if not re.fullmatch(r"[a-z][a-z0-9_]*", role):
                self.fail("meta.roles", f"rol '{role}' debe ser snake_case ASCII")

        limits = meta.get("per_context")
        if not isinstance(limits, dict) or set(limits) != {"min", "max"}:
            self.fail("meta.per_context", "debe tener exactamente min y max")
        else:
            if limits.get("min") != MIN_LINES or limits.get("max") != MAX_LINES:
                self.fail("meta.per_context", f"debe ser min {MIN_LINES} y max {MAX_LINES}")

        size = meta.get("line_length")
        if not isinstance(size, dict) or set(size) != {"min", "max"}:
            self.fail("meta.line_length", "debe tener exactamente min y max")
        elif size.get("min") != MIN_LEN or size.get("max") != MAX_LEN:
            self.fail("meta.line_length", f"debe ser min {MIN_LEN} y max {MAX_LEN}")

        declared = meta.get("counts")
        if not isinstance(declared, dict):
            self.fail("meta.counts", "debe ser un objeto")
        else:
            expected = {"factions", "contexts", "lines", "per_faction", "per_context"}
            if set(declared) != expected:
                self.fail("meta.counts", f"debe declarar exactamente {sorted(expected)}")
            for key, value in counts.items():
                if declared.get(key) != value:
                    self.fail("meta.counts", f"{key}={declared.get(key)!r} no cuadra con {value!r}")

        mapping = meta.get("mapping")
        if not isinstance(mapping, dict):
            self.fail("meta.mapping", "debe ser un objeto")
        else:
            missing = MAPPING_KEYS - set(mapping)
            extra = set(mapping) - MAPPING_KEYS
            if missing:
                self.fail("meta.mapping", f"faltan claves: {sorted(missing)}")
            if extra:
                self.fail("meta.mapping", f"claves no declaradas: {sorted(extra)}")
            sources = mapping.get("context_source")
            if not isinstance(sources, dict) or set(sources) != set(CONTEXTS):
                self.fail("meta.mapping.context_source", "debe cubrir los 6 contextos")
            elif not all(isinstance(v, str) and v.strip() for v in sources.values()):
                self.fail("meta.mapping.context_source", "cada contexto debe explicarse")
            if not isinstance(mapping.get("status"), str) or not mapping.get("status"):
                self.fail("meta.mapping.status", "debe decir en que estado esta")
            for key in ("note", "key", "caveat"):
                if not isinstance(mapping.get(key), str) or not mapping.get(key):
                    self.fail(f"meta.mapping.{key}", "debe ser una cadena no vacia")

        rules = meta.get("rules")
        if not self._str_list(rules) or not rules:
            self.fail("meta.rules", "debe ser una lista de reglas no vacia")
        notes = meta.get("notes")
        if not self._str_list(notes):
            self.fail("meta.notes", "debe ser una lista de cadenas (puede estar vacia)")

        for ph in PLACEHOLDERS:
            if used_placeholders.get(ph, 0) < MIN_PLACEHOLDER_USES:
                self.fail("placeholders",
                          f"{ph} se usa {used_placeholders.get(ph, 0)} veces (minimo {MIN_PLACEHOLDER_USES})")
        for ph in used_placeholders:
            if ph not in PLACEHOLDERS:
                self.fail("placeholders", f"{ph} no esta declarado en meta.placeholders")

    # -- faction -----------------------------------------------------------
    def check_faction(self, fid: str, block: object, theme: dict,
                      roles_ok: set[str]) -> None:
        where = f"faction '{fid}'"
        if not isinstance(block, dict):
            self.fail(where, "debe ser un objeto")
            return
        missing = FACTION_KEYS - set(block)
        extra = set(block) - FACTION_KEYS
        if missing:
            self.fail(where, f"faltan campos: {sorted(missing)}")
        if extra:
            self.fail(where, f"campos no declarados: {sorted(extra)}")

        if fid not in theme:
            self.fail(where, "el id no existe en world_theme.json")
        else:
            if block.get("name") != theme[fid].get("name"):
                self.fail(where, f"name '{block.get('name')}' no es el del tema "
                                 f"'{theme[fid].get('name')}'")
            if block.get("region") != theme[fid].get("region"):
                self.fail(where, f"region '{block.get('region')}' no es la del tema "
                                 f"'{theme[fid].get('region')}'")

        voice = block.get("voice")
        if not isinstance(voice, str) or len(voice.strip()) < MIN_VOICE:
            self.fail(where, f"voice debe describir el registro (>= {MIN_VOICE} chars)")

        roles = block.get("roles")
        if not isinstance(roles, list) or not all(isinstance(r, str) for r in roles):
            self.fail(where, "roles debe ser una lista de cadenas")
        else:
            if not (MIN_ROLES <= len(roles) <= MAX_ROLES):
                self.fail(where, f"roles debe tener {MIN_ROLES}..{MAX_ROLES} elementos")
            if len(set(roles)) != len(roles):
                self.fail(where, "roles tiene repetidos")
            for role in roles:
                if role not in roles_ok:
                    self.fail(where, f"rol '{role}' no esta en meta.roles")

        lines = block.get("lines")
        if not isinstance(lines, dict):
            self.fail(where, "lines debe ser un objeto por contexto")
            return
        missing = set(CONTEXTS) - set(lines)
        extra = set(lines) - set(CONTEXTS)
        if missing:
            self.fail(where, f"faltan contextos: {sorted(missing)}")
        if extra:
            self.fail(where, f"contextos no declarados: {sorted(extra)}")
        for ctx in CONTEXTS:
            bucket = lines.get(ctx)
            if bucket is None:
                continue
            if not self._str_list(bucket):
                self.fail(f"{where} / {ctx}", "debe ser una lista de cadenas no vacias")
                continue
            if not (MIN_LINES <= len(bucket) <= MAX_LINES):
                self.fail(f"{where} / {ctx}",
                          f"{len(bucket)} lineas fuera de {MIN_LINES}..{MAX_LINES}")

    # -- lineas ------------------------------------------------------------
    def check_line(self, where: str, line: object) -> None:
        if not isinstance(line, str):
            self.fail(where, "la linea debe ser una cadena")
            return
        if line != line.strip():
            self.fail(where, "tiene espacios en los bordes")
        if "  " in line:
            self.fail(where, "tiene espacios dobles")
        if any(ch in line for ch in "\t\r\n"):
            self.fail(where, "tiene tabulador o salto de linea")
        if line and line == line.upper() and any(c.isalpha() for c in line):
            self.fail(where, "esta toda en mayusculas")
        if not any(ch.isalpha() for ch in line):
            self.fail(where, "no tiene letras")
        if not (MIN_LEN <= len(line) <= MAX_LEN):
            self.fail(where, f"longitud {len(line)} fuera de {MIN_LEN}..{MAX_LEN}")
        if line and line[-1] not in ".?!":
            self.fail(where, "debe cerrar con punto, interrogacion o exclamacion")
        if line.count("?") != line.count("¿"):
            self.fail(where, "interrogacion sin abrir o sin cerrar")
        if line.count("!") != line.count("¡"):
            self.fail(where, "exclamacion sin abrir o sin cerrar")

        # placeholders: los declarados, completos y sin llaves sueltas
        found = PLACEHOLDER_RE.findall(line)
        for token in found:
            if token not in PLACEHOLDERS:
                self.fail(where, f"placeholder desconocido {token!r}")
        rest = PLACEHOLDER_RE.sub("", line)
        if "{" in rest or "}" in rest:
            self.fail(where, "llave suelta (placeholder mal cerrado)")

        # palabras prohibidas (sobre el texto normalizado, palabra completa)
        flat = norm(line)
        for term, why in BANNED:
            pattern = BOUND + re.escape(term).replace(r"\ ", r"\s+") + END_BOUND
            if re.search(pattern, flat):
                self.fail(where, f"contiene '{term}' ({why})")

        # formas sin tilde que en este registro siempre son error
        low = line.casefold()
        for term in MISSING_ACCENT:
            if re.search(BOUND + re.escape(term) + END_BOUND, low):
                self.fail(where, f"'{term}' sin tilde")


def load_theme() -> dict[str, dict] | None:
    if not THEME.is_file():
        print(f"ERROR: no existe {THEME}", file=sys.stderr)
        return None
    try:
        data = json.loads(THEME.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: world_theme.json invalido: {exc}", file=sys.stderr)
        return None
    factions = data.get("factions") if isinstance(data, dict) else None
    if not isinstance(factions, list):
        print("ERROR: world_theme.json sin lista 'factions'", file=sys.stderr)
        return None
    return {f.get("id"): f for f in factions
            if isinstance(f, dict) and isinstance(f.get("id"), str)}


def run_checks(data: dict, theme: dict[str, dict]) -> tuple[Checker, dict]:
    ck = Checker()
    data = ck.check_top(data)
    factions = data.get("factions") if isinstance(data.get("factions"), dict) else {}
    meta = data.get("meta") if isinstance(data.get("meta"), dict) else {}

    roles_ok = set(meta.get("roles")) if isinstance(meta.get("roles"), list) else set()

    per_context: Counter = Counter()
    bucket_sizes: set[int] = set()
    used_placeholders: Counter = Counter()
    all_lines: list[tuple[str, str]] = []
    seen: dict[str, str] = {}
    openers: dict[tuple[str, str], list[str]] = defaultdict(list)
    lengths: list[int] = []
    total = 0
    per_faction = {}

    for fid, block in factions.items():
        ck.check_faction(fid, block, theme, roles_ok)
        if not isinstance(block, dict) or not isinstance(block.get("lines"), dict):
            continue
        n_faction = 0
        for ctx in CONTEXTS:
            bucket = block["lines"].get(ctx)
            if not isinstance(bucket, list):
                continue
            n_faction += len(bucket)
            per_context[ctx] += len(bucket)
            bucket_sizes.add(len(bucket))
            if len(bucket) >= 1:
                for idx, line in enumerate(bucket):
                    where = f"faction '{fid}' / {ctx}[{idx}]"
                    ck.check_line(where, line)
                    if not isinstance(line, str):
                        continue
                    total += 1
                    lengths.append(len(line))
                    for token in PLACEHOLDER_RE.findall(line):
                        used_placeholders[token] += 1
                    signature = " ".join(words(line))
                    if signature in seen:
                        ck.fail(where, f"linea duplicada de {seen[signature]}")
                    else:
                        seen[signature] = where
                    all_lines.append((where, signature))
                    opener = " ".join(words(line)[:3])
                    if opener:
                        openers[(ctx, opener)].append(where)
        per_faction[fid] = n_faction

    for (ctx, opener), where_list in sorted(openers.items()):
        if len(where_list) > OPENER_LIMIT:
            ck.fail(f"aperturas / {ctx}", f"'{opener}' abre {len(where_list)} lineas "
                                        f"(tope {OPENER_LIMIT}): {where_list[:4]}")

    # casi-duplicados: 8 palabras seguidas iguales en dos lineas distintas
    shingles: dict[str, str] = {}
    flagged: set[str] = set()
    for where, signature in all_lines:
        w = signature.split()
        for i in range(len(w) - 7):
            shingle = " ".join(w[i:i + 8])
            prev = shingles.get(shingle)
            if prev is None:
                shingles[shingle] = where
            elif prev != where and where not in flagged:
                flagged.add(where)
                ck.fail(where, f"casi duplicada de {prev}: repite '{shingle}'")

    # el texto no inventa ni olvida facciones del tema
    theme_ids = set(theme)
    text_ids = set(factions)
    for fid in sorted(theme_ids - text_ids):
        ck.fail("facciones", f"falta la faccion '{fid}' de world_theme.json")
    for fid in sorted(text_ids - theme_ids):
        ck.fail("facciones", f"la faccion '{fid}' no existe en world_theme.json")

    counts = {
        "factions": len(factions),
        "contexts": len(CONTEXTS),
        "lines": total,
        "per_faction": max(per_faction.values()) if per_faction else 0,
        "per_context": max(bucket_sizes) if bucket_sizes else 0,
    }
    if len(bucket_sizes) > 1:
        ck.fail("contextos", f"los contextos no traen las mismas lineas: {sorted(bucket_sizes)}")
    if per_faction and len(set(per_faction.values())) > 1:
        ck.fail("facciones", f"no todas tienen las mismas lineas: {per_faction}")
    ck.check_meta(meta, counts, used_placeholders)

    stats = {
        "per_context": per_context,
        "placeholders": used_placeholders,
        "lengths": lengths,
        "per_faction": per_faction,
    }
    return ck, stats


# -- casos negativos -------------------------------------------------------

def first_line(d: dict) -> list:
    return d["factions"]["procesion_del_clavo"]["lines"]["greeting"]


def replace_token(d: dict, token: str, new: str) -> None:
    for block in d["factions"].values():
        for bucket in block["lines"].values():
            for i, line in enumerate(bucket):
                if token in line:
                    bucket[i] = line.replace(token, new, 1)
                    return
    raise KeyError(token)


def mut_drop_context(d: dict) -> None:
    d["factions"]["procesion_del_clavo"]["lines"].pop("rumor")


def mut_five_lines(d: dict) -> None:
    first_line(d)[:] = first_line(d)[:5]


def mut_nine_lines(d: dict) -> None:
    first_line(d)[:] = first_line(d) + first_line(d)[:2]


def mut_unknown_placeholder(d: dict) -> None:
    replace_token(d, "{town}", "{pueblo}")


def mut_stray_brace(d: dict) -> None:
    first_line(d)[0] = first_line(d)[0] + " {"


def mut_duplicate_line(d: dict) -> None:
    first_line(d)[1] = first_line(d)[0]


def mut_near_duplicate(d: dict) -> None:
    source = d["factions"]["los_faros"]["lines"]["greeting"][0]
    d["factions"]["los_salineros"]["lines"]["greeting"][0] = source + " Ahora."


def mut_too_long(d: dict) -> None:
    first_line(d)[0] = "a" * (MAX_LEN + 10)


def mut_too_short(d: dict) -> None:
    first_line(d)[0] = "Corto."


def mut_banned_brand(d: dict) -> None:
    first_line(d)[0] = "Aqui se toma Coca-Cola y no se paga."


def mut_missing_accent(d: dict) -> None:
    first_line(d)[0] = "Aqui no se pasa sin saludar, {player}."


def mut_region_mismatch(d: dict) -> None:
    d["factions"]["procesion_del_clavo"]["region"] = "caribe"


def mut_unknown_role(d: dict) -> None:
    d["factions"]["procesion_del_clavo"]["roles"] = ["penitente", "rey"]


def mut_bad_punctuation(d: dict) -> None:
    first_line(d)[0] = first_line(d)[0].rstrip(".")


def mut_open_question(d: dict) -> None:
    first_line(d)[1] = "Quien paga el paso, {player}?"


def mut_meta_counts(d: dict) -> None:
    d["meta"]["counts"]["lines"] += 1


def mut_extra_faction(d: dict) -> None:
    d["factions"]["faccion_fantasma"] = copy.deepcopy(d["factions"]["los_faros"])


def mut_empty_line(d: dict) -> None:
    first_line(d)[0] = ""


def mut_short_voice(d: dict) -> None:
    d["factions"]["los_faros"]["voice"] = "seco"


NEGATIVES = [
    ("contexto_faltante", mut_drop_context),
    ("cinco_lineas", mut_five_lines),
    ("nueve_lineas", mut_nine_lines),
    ("placeholder_desconocido", mut_unknown_placeholder),
    ("llave_suelta", mut_stray_brace),
    ("linea_duplicada", mut_duplicate_line),
    ("casi_duplicada", mut_near_duplicate),
    ("linea_larga", mut_too_long),
    ("linea_corta", mut_too_short),
    ("marca_real", mut_banned_brand),
    ("sin_tilde", mut_missing_accent),
    ("region_cambiada", mut_region_mismatch),
    ("rol_desconocido", mut_unknown_role),
    ("sin_punto_final", mut_bad_punctuation),
    ("pregunta_sin_abrir", mut_open_question),
    ("conteo_mentido", mut_meta_counts),
    ("faccion_inventada", mut_extra_faction),
    ("linea_vacia", mut_empty_line),
    ("voice_corta", mut_short_voice),
]


def selftest(data: dict, theme: dict[str, dict]) -> int:
    failed = 0
    for name, mutate in NEGATIVES:
        probe = copy.deepcopy(data)
        try:
            mutate(probe)
        except (KeyError, IndexError, TypeError) as exc:
            print(f"  FALLO selftest: '{name}' no se pudo aplicar: {exc}", file=sys.stderr)
            failed += 1
            continue
        ck, _ = run_checks(probe, theme)
        if not ck.errors:
            print(f"  FALLO selftest: '{name}' no se detecto", file=sys.stderr)
            failed += 1
    return failed


def main() -> int:
    ap = argparse.ArgumentParser(description="Valida game/data/world_text.json")
    ap.add_argument("path", nargs="?", default=str(DEFAULT_TEXT))
    ap.add_argument("--no-selftest", action="store_true", help="omite los casos negativos")
    args = ap.parse_args()

    theme = load_theme()
    if theme is None:
        return 2

    path = Path(args.path)
    if not path.is_file():
        print(f"ERROR: no existe {path}", file=sys.stderr)
        return 2
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: JSON invalido en {path}: {exc}", file=sys.stderr)
        return 2

    ck, stats = run_checks(data, theme)
    factions = data.get("factions") if isinstance(data.get("factions"), dict) else {}
    lengths = stats["lengths"]

    print(f"archivo: {path}")
    print(f"facciones: {len(factions)}   contextos: {len(CONTEXTS)}   "
          f"lineas: {len(lengths)}   por faccion: {len(lengths) // max(1, len(factions))}")
    print("por contexto: " + ", ".join(f"{ctx}={stats['per_context'].get(ctx, 0)}"
                                       for ctx in CONTEXTS))
    print("placeholders: " + ", ".join(f"{ph}={stats['placeholders'].get(ph, 0)}"
                                       for ph in PLACEHOLDERS))
    if lengths:
        print(f"longitud: min {min(lengths)}   media {sum(lengths)/len(lengths):.1f}   max {max(lengths)}")
    else:
        print("longitud: sin lineas")

    negatives = 0 if args.no_selftest else selftest(data, theme)

    if ck.errors:
        print(f"\n== FALLOS: {len(ck.errors)} ==")
        for e in ck.errors:
            print("  - " + e)
        return 1
    if negatives:
        print(f"\n== FALLOS: {negatives} caso(s) negativo(s) sin detectar ==", file=sys.stderr)
        return 1
    if not args.no_selftest:
        print(f"\nselftest: {len(NEGATIVES)} negativos, 0 fallos")
    print("== TEXTO OK == world_text.json valido")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
