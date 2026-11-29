class_name TextPack
extends RefCounted
## Pack de texto propio colombiano (M3, carril BH): viste el grafo medido con la
## frase del PNJ.
##
## QUE HACE
## --------
## Lee `game/data/world_text.json` (SOLO LECTURA; 12 facciones x 6 contextos x
## 7 lineas = 504) y devuelve una frase determinista:
##
##   TextPack.line("cortocircuito", "greeting", 42, {"player": "Ana"})
##       -> {ok, faction, faction_name, context, seed, index, id, template,
##           text, missing, note}
##
##   TextPack.factions()   -> los 12 ids del pack (orden del JSON)
##   TextPack.contexts()   -> greeting threat trade rumor surrender taunt
##   TextPack.lines(f, c)  -> las lineas crudas de una faccion y contexto
##   TextPack.resolve_faction("the_holy_nation") -> "procesion_del_clavo"
##       (puente medido -> tema, lo declara `FactionProfile.MEASURED_FACTION`)
##
## LA ELECCION ES DETERMINISTA
## ---------------------------
## `id = hash(faccion|contexto|semilla) % n_lineas` (FNV-1a propio, no
## `String.hash()`): el mismo PNJ con la misma semilla dice siempre lo mismo, y
## no hace falta guardar estado de conversacion. La semilla la pone el llamador
## (`NpcTalk.greeting` ya la deriva del PNJ, la faccion, la relacion y la ronda).
##
## PLACEHOLDERS
## ------------
## Cuatro y solo cuatro: `{player}` `{town}` `{faction}` `{item}`. Se sustituyen
## con `ctx` (las claves van sin llaves: `{"player": "Ana"}`); si falta una, se
## usa un relleno neutro documentado (`DEFAULTS`) para que el HUD nunca pinte
## llaves. Un token desconocido (`{pueblo}`) NO se toca y se informa en
## `missing`; el pack medido no trae ninguno.
##
## LO QUE NO HACE
## --------------
##   * No contiene ni copia texto de Kenshi: las 504 lineas son propias
##     (`docs/m3-texto.md`), validadas por `scripts/validate_text.py`.
##   * No cambia el grafo `dialogue.json` ni inventa condiciones/efectos.
##   * No elige el contexto por su cuenta: se lo pide `NpcTalk` con una regla
##     documentada (relacion, trueque); aqui solo se lee el contexto pedido.
##   * No escribe en disco ni guarda estado de conversacion.

const PATH := "res://data/world_text.json"
const FACTION_PROFILE := preload("res://scripts/faction_profile.gd")

## Los seis contextos del pack, en el orden de `meta.contexts`.
const CONTEXTS := ["greeting", "threat", "trade", "rumor", "surrender", "taunt"]
## Los cuatro huecos y su relleno neutro (nunca se pinta una llave).
const PLACEHOLDERS := ["player", "town", "faction", "item"]
const DEFAULTS := {
	"player": "forastero",
	"town": "un pueblo",
	"faction": "la otra banda",
	"item": "lo que trae",
}

static var _cache := {}


# --- Carga -------------------------------------------------------------------

static func _load_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("TextPack: no se pudo abrir " + path)
		return null
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("TextPack: JSON invalido en " + path)
	return parsed


## Pack indexado, una carga por proceso: `{meta, factions, order, contexts,
## totals}`. `factions[id] = {name, region, voice, roles, lines: {ctx: [..]}}`.
static func data() -> Dictionary:
	if not _cache.is_empty():
		return _cache
	var doc = _load_json(PATH)
	var meta := {}
	var factions := {}
	var order: Array = []
	if doc is Dictionary:
		meta = doc.get("meta", {}) if doc.get("meta", {}) is Dictionary else {}
		var raw = doc.get("factions", {})
		if raw is Dictionary:
			for id in raw:
				var entry = raw[id]
				if not (entry is Dictionary):
					continue
				var lines_in = entry.get("lines", {})
				var lines := {}
				if lines_in is Dictionary:
					for context_id in lines_in:
						var rows = lines_in[context_id]
						if rows is Array:
							lines[String(context_id)] = rows.duplicate()
				factions[String(id)] = {
					"name": String(entry.get("name", "")),
					"region": String(entry.get("region", "")),
					"voice": String(entry.get("voice", "")),
					"roles": entry.get("roles", []).duplicate() \
							if entry.get("roles", []) is Array else [],
					"lines": lines,
				}
				order.append(String(id))
	var contexts: Array = []
	var meta_contexts = meta.get("contexts", [])
	if meta_contexts is Array and not meta_contexts.is_empty():
		for context_id in meta_contexts:
			contexts.append(String(context_id))
	else:
		contexts = CONTEXTS.duplicate()
	var totals := {"factions": order.size(), "contexts": contexts.size(),
			"lines": 0, "per_faction": {}}
	for id in order:
		var count := 0
		var lines: Dictionary = factions[id].lines
		for context_id in lines:
			count += (lines[context_id] as Array).size()
		totals["per_faction"][id] = count
		totals["lines"] += count
	_cache = {
		"meta": meta, "factions": factions, "order": order,
		"contexts": contexts, "totals": totals,
	}
	return _cache


## Solo para tests: vuelve a leer el JSON.
static func reload() -> void:
	_cache = {}


# --- Consultas ---------------------------------------------------------------

static func faction_ids() -> Array:
	return (data()["order"] as Array).duplicate()


## Alias de `faction_ids()` (nombre pedido por el contrato del carril).
static func factions() -> Array:
	return faction_ids()


static func contexts() -> Array:
	return (data()["contexts"] as Array).duplicate()


static func has_faction(faction_id: String) -> bool:
	return (data()["factions"] as Dictionary).has(faction_id)


static func has_context(context_id: String) -> bool:
	return contexts().has(context_id)


static func faction_name(faction_id: String) -> String:
	var entry = (data()["factions"] as Dictionary).get(faction_id, null)
	return String((entry as Dictionary).get("name", "")) if entry is Dictionary else ""


static func region(faction_id: String) -> String:
	var entry = (data()["factions"] as Dictionary).get(faction_id, null)
	return String((entry as Dictionary).get("region", "")) if entry is Dictionary else ""


static func voice(faction_id: String) -> String:
	var entry = (data()["factions"] as Dictionary).get(faction_id, null)
	return String((entry as Dictionary).get("voice", "")) if entry is Dictionary else ""


static func roles(faction_id: String) -> Array:
	var entry = (data()["factions"] as Dictionary).get(faction_id, null)
	if not (entry is Dictionary):
		return []
	var out = (entry as Dictionary).get("roles", [])
	return (out as Array).duplicate() if out is Array else []


## Las lineas crudas (plantillas con placeholders) de una faccion y contexto.
static func lines(faction_id: String, context_id: String) -> Array:
	var entry = (data()["factions"] as Dictionary).get(faction_id, null)
	if not (entry is Dictionary):
		return []
	var table = (entry as Dictionary).get("lines", {})
	if not (table is Dictionary):
		return []
	var rows = (table as Dictionary).get(context_id, null)
	return (rows as Array).duplicate() if rows is Array else []


static func line_count(faction_id: String, context_id: String) -> int:
	return lines(faction_id, context_id).size()


## Totales del pack: `{factions, contexts, lines, per_faction}`.
static func totals() -> Dictionary:
	return (data()["totals"] as Dictionary).duplicate(true)


## Facción del TEMA a partir de una facción MEDIDA (`factions.json`). Acepta
## tambien un id del tema (lo devuelve tal cual) y devuelve "" si el puente no
## la declara (`FactionProfile.MEASURED_FACTION`). El puente es de diseño: las
## tres marcadas `exact = false` son la aproximacion mas cercana.
static func resolve_faction(measured_id: String) -> String:
	if measured_id == "":
		return ""
	if has_faction(measured_id):
		return measured_id
	for theme_id in FACTION_PROFILE.MEASURED_FACTION:
		var bridge = FACTION_PROFILE.MEASURED_FACTION[theme_id]
		if bridge is Dictionary and String((bridge as Dictionary).get("id", "")) == measured_id:
			return String(theme_id)
	return ""


static func resolve_exact(measured_id: String) -> bool:
	for theme_id in FACTION_PROFILE.MEASURED_FACTION:
		var bridge = FACTION_PROFILE.MEASURED_FACTION[theme_id]
		if bridge is Dictionary and String((bridge as Dictionary).get("id", "")) == measured_id:
			return bool((bridge as Dictionary).get("exact", false))
	return has_faction(measured_id)


# --- Eleccion y sustitucion ---------------------------------------------------

## Linea del pack para `faction` + `context`, elegida por `seed` (determinista).
## `ctx` rellena `{player}` `{town}` `{faction}` `{item}` (sin llaves).
## Devuelve `{ok, faction, faction_name, context, seed, index, id, template,
## text, missing, note}`; `ok = false` con la nota si la faccion o el contexto
## no existen (nunca devuelve texto inventado).
static func line(faction_id: String, context_id: String, seed := 0,
		ctx := {}) -> Dictionary:
	var out := {
		"ok": false, "faction": faction_id,
		"faction_name": faction_name(faction_id), "context": context_id,
		"seed": int(seed), "index": -1, "id": "", "template": "",
		"text": "", "missing": [], "note": "",
	}
	if not has_faction(faction_id):
		out["note"] = "faccion_desconocida"
		return out
	if not has_context(context_id):
		out["note"] = "contexto_desconocido"
		return out
	var rows := lines(faction_id, context_id)
	if rows.is_empty():
		out["note"] = "contexto_vacio"
		return out
	var index := _index_for(faction_id, context_id, int(seed), rows.size())
	var template := String(rows[index])
	var filled := fill(template, ctx)
	out["ok"] = true
	out["index"] = index
	out["id"] = "%s:%s:%d" % [faction_id, context_id, index]
	out["template"] = template
	out["text"] = String(filled["text"])
	out["missing"] = filled["missing"]
	out["note"] = "elegida por hash(faccion|contexto|semilla) % n" \
			if (filled["missing"] as Array).is_empty() else "placeholders_sin_rellenar"
	return out


## Sustituye los cuatro huecos de una plantilla. `ctx` es `{player|town|faction|
## item: valor}`; lo que falte usa `DEFAULTS`. Devuelve `{text, missing}`: en
## `missing` van los tokens que quedaron sin sustituir (incluidos los
## desconocidos, que no se tocan).
static func fill(template: String, ctx := {}) -> Dictionary:
	var values: Dictionary = ctx if ctx is Dictionary else {}
	var text := String(template)
	for key in PLACEHOLDERS:
		var token := "{" + String(key) + "}"
		if text.find(token) < 0:
			continue
		var value := String(values.get(String(key), ""))
		if value == "":
			value = String(DEFAULTS.get(String(key), ""))
		text = text.replace(token, value)
	var missing := []
	for token in _tokens(text):
		missing.append(String(token))
	return {"text": text, "missing": missing}


## Indice determinista dentro de `count` lineas. FNV-1a de 32 bits propio (no
## depende de la version de Godot ni de la semilla del proceso).
static func _index_for(faction_id: String, context_id: String, seed: int,
		count: int) -> int:
	if count <= 0:
		return -1
	var key := "%s|%s|%d" % [faction_id, context_id, seed]
	return _hash(key) % count


## Todos los `{token}` que quedan en un texto.
static func _tokens(text: String) -> Array:
	var out := []
	var start := 0
	while true:
		var open := text.find("{", start)
		if open < 0:
			break
		var close := text.find("}", open + 1)
		if close < 0:
			out.append(text.substr(open))
			break
		out.append(text.substr(open, close - open + 1))
		start = close + 1
	return out


## FNV-1a de 32 bits sobre los bytes UTF-8. Exportada para los tests.
static func _hash(text: String) -> int:
	var value := 2166136261
	for byte in text.to_utf8_buffer():
		value = (value ^ int(byte)) & 0xFFFFFFFF
		value = (value * 16777619) & 0xFFFFFFFF
	return value


# --- Atajos para el HUD --------------------------------------------------------

## `true` si la plantilla usa el hueco `key` (`player`, `town`, ...).
static func uses(template: String, key: String) -> bool:
	return String(template).find("{" + String(key) + "}") >= 0
