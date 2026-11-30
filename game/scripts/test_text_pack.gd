extends SceneTree
## Test headless del pack de texto propio (carril BH, suite 32):
## `game/scripts/text_pack.gd`, su cableado en `npc_talk.gd` y la tecla `T` de
## `arena_model.gd`.
##
##   godot --headless --path game -s scripts/test_text_pack.gd
##
## QUE COMPRUEBA
##   1. el pack carga: 12 facciones x 6 contextos x 7 lineas = 504, con los
##      totales del `meta` cuadrando y cada contexto entre 6 y 8 lineas;
##   2. la eleccion es determinista (misma semilla -> misma linea) y las 7 lineas
##      de cada contexto son alcanzables (el hash no se queda corto);
##   3. los cuatro placeholders se sustituyen SIEMPRE (sin llaves en el HUD) y un
##      token desconocido se deja y se informa en `missing`;
##   4. faccion o contexto desconocidos -> `{ok: false}` con nota, sin texto
##      inventado; el puente medido->tema es el declarado;
##   5. el saludo de `NpcTalk.greeting` trae la FRASE REAL (`speech`) del pack,
##      con el contexto que toca (threat/greeting/trade/rumor) y el id del nodo;
##      `summary` la pinta junto al id;
##   6. la arena: `T` pinta la frase y las opciones sin tocar el combate, y las
##      teclas ESP/C/B/H/G/ESC no cambian;
##   7. ley: el texto es propio (sin marcas de Kenshi ni las palabras vetadas),
##      de 20 a 190 caracteres, sin llaves ni dobles espacios;
##   8. todas las suites de `game.ps1` existen, no se repiten y ninguna de las
##      suites de `scripts/` (salvo las standalone declaradas) falta de la lista.

const TEXT := preload("res://scripts/text_pack.gd")
const NT := preload("res://scripts/npc_talk.gd")
const F := preload("res://scripts/fighter.gd")
const PROFILE := preload("res://scripts/faction_profile.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

const EXPECTED_FACTIONS := 12
const EXPECTED_CONTEXTS := 6
const EXPECTED_LINES := 504
const EXPECTED_PER_FACTION := 42
const PER_CONTEXT_MIN := 6
const PER_CONTEXT_MAX := 8
const LENGTH_MIN := 20
const LENGTH_MAX := 190
## Suites que viven en `scripts/` y NO van en `game.ps1` (se corren a mano):
## comparadores y volcados de referencia, no forman parte de la bateria.
const STANDALONE := ["test_clip_lateral.gd", "test_compare_clips.gd",
		"test_reference_clip.gd", "test_sim_combat.gd",
		# diagnostico de calidad visual: sale ROJO a proposito hasta que el
		# carril BS corrija los clips; entonces entra en `game.ps1`
		"test_visual_audit.gd"]

## Palabras vetadas (mismo espiritu que `scripts/validate_text.py`; no se
## pretende duplicar el validador, solo cerrar la puerta en el runtime).
const FORBIDDEN := ["kenshi", "shek", "okran", "holy nation", "flotsam",
		"coca-cola", "postobon", "postobón", "narco", "sicario", "cartel",
		"capo", "marica", "hijueputa", "gonorrea", "malparido"]

const CTX := {"player": "Ana", "town": "Sotavento", "faction": "los de la loma",
		"item": "un machete"}

var failures := 0
var fighter


func _initialize() -> void:
	print("== pack de texto propio (text_pack) ==")
	await process_frame
	fighter = F.new("P2-1", "katana", "",
			F.preset_values("retired_soldier", F.load_presets()),
			F.PROVISIONAL_MAX_HP, 202)
	_test_pack_load()
	_test_determinism()
	_test_placeholders()
	_test_unknown()
	_test_greeting_speech()
	_test_law()
	_test_suites()
	await _test_arena()
	if failures == 0:
		print("\n== TEXTO OK ==")
	else:
		print("\n== FALLOS TEXTO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- 1. carga -----------------------------------------------------------------
func _test_pack_load() -> void:
	print("\n-- carga del pack --")
	var totals: Dictionary = TEXT.totals()
	_check(int(totals.get("factions", 0)) == EXPECTED_FACTIONS,
			"%d facciones (%d)" % [EXPECTED_FACTIONS, int(totals.get("factions", 0))])
	_check(int(totals.get("contexts", 0)) == EXPECTED_CONTEXTS,
			"%d contextos (%d)" % [EXPECTED_CONTEXTS, int(totals.get("contexts", 0))])
	_check(int(totals.get("lines", 0)) == EXPECTED_LINES,
			"%d lineas (%d)" % [EXPECTED_LINES, int(totals.get("lines", 0))])
	_check(TEXT.factions().size() == EXPECTED_FACTIONS, "factions() devuelve 12")
	_check(TEXT.contexts().size() == EXPECTED_CONTEXTS, "contexts() devuelve 6")
	var expected_contexts := ["greeting", "threat", "trade", "rumor",
			"surrender", "taunt"]
	_check(TEXT.contexts() == expected_contexts, "los 6 contextos del contrato")

	# mismas facciones que el tema (ni una mas ni una menos)
	var theme := PROFILE.faction_ids()
	theme.sort()
	var pack := TEXT.factions()
	pack.sort()
	_check(theme == pack, "las 12 facciones coinciden con world_theme.json")

	var bad_counts := 0
	var bad_meta := 0
	var bad_name := 0
	for faction_id in TEXT.factions():
		var count := 0
		for context_id in TEXT.contexts():
			var n := TEXT.line_count(faction_id, context_id)
			count += n
			if n < PER_CONTEXT_MIN or n > PER_CONTEXT_MAX:
				bad_counts += 1
		if int(totals.get("per_faction", {}).get(faction_id, -1)) != EXPECTED_PER_FACTION \
				or count != EXPECTED_PER_FACTION:
			bad_meta += 1
		if TEXT.faction_name(faction_id) == "" or TEXT.region(faction_id) == "":
			bad_name += 1
	_check(bad_counts == 0, "cada contexto trae %d..%d lineas" % [
			PER_CONTEXT_MIN, PER_CONTEXT_MAX])
	_check(bad_meta == 0, "cada faccion trae %d (y el meta lo dice)" % EXPECTED_PER_FACTION)
	_check(bad_name == 0, "cada faccion trae nombre y region")
	_check(TEXT.faction_name("cortocircuito") == "Los Tóxicos",
			"nombre del tema (%s)" % TEXT.faction_name("cortocircuito"))
	_check(TEXT.region("casa_de_la_niebla") == "amazonia",
			"region del tema (%s)" % TEXT.region("casa_de_la_niebla"))
	_check(TEXT.voice("procesion_del_clavo").length() >= 30,
			"la voz de la faccion es una frase (%d)" %
			TEXT.voice("procesion_del_clavo").length())
	_check(TEXT.roles("cortocircuito").has("tecnico"),
			"los roles declarados se leen (%s)" % str(TEXT.roles("cortocircuito")))
	_check(TEXT.lines("procesion_del_clavo", "greeting").size() == 7,
			"lines() devuelve las 7 plantillas")


# --- 2. determinismo ----------------------------------------------------------
func _test_determinism() -> void:
	print("\n-- eleccion determinista --")
	var a: Dictionary = TEXT.line("cortocircuito", "greeting", 42, CTX)
	_check(bool(a.get("ok", false)), "line() devuelve una linea (%s)" % a.get("note", "?"))
	_check(String(a.get("text", "")) != "", "la linea trae texto")
	_check(String(a.get("faction_name", "")) == "Los Tóxicos",
			"la linea trae el nombre de la faccion")
	_check(int(a.get("index", -1)) >= 0 and int(a.get("index", -1)) < 7,
			"index dentro de la tabla (%d)" % int(a.get("index", -1)))
	var b: Dictionary = TEXT.line("cortocircuito", "greeting", 42, CTX)
	_check(JSON.stringify(a) == JSON.stringify(b), "misma semilla -> misma linea")
	_check(String(a.get("id", "")) != "", "la linea trae id estable (%s)" % a.get("id", "?"))
	_check(String(a.get("id", "")).begins_with("cortocircuito:greeting:"),
			"el id lleva faccion y contexto")

	var bad := 0
	var unreachable := 0
	var singles := 0
	for faction_id in TEXT.factions():
		for context_id in TEXT.contexts():
			var n := TEXT.line_count(faction_id, context_id)
			var seen := {}
			var texts := {}
			for seed_value in 64:
				var row: Dictionary = TEXT.line(faction_id, context_id, seed_value, CTX)
				if not bool(row.get("ok", false)):
					bad += 1
					continue
				seen[int(row.get("index", -1))] = true
				texts[String(row.get("text", ""))] = true
			if seen.size() != n:
				unreachable += 1
			if texts.size() < 2:
				singles += 1
	_check(bad == 0, "12x6x64 elecciones validas")
	_check(unreachable == 0, "las 7 lineas de cada contexto son alcanzables")
	_check(singles == 0, "cada contexto reparte al menos 2 frases distintas")

	# el hash no depende del proceso: valor fijo comprobado a mano
	_check(TEXT._hash("") == 2166136261, "_hash(\"\") = offset FNV-1a (%d)"
			% TEXT._hash(""))
	_check(TEXT._hash("a") == 3826002220, "_hash(\"a\") = FNV-1a conocido (%d)"
			% TEXT._hash("a"))
	_check(TEXT._index_for("x", "y", 0, 7) == TEXT._index_for("x", "y", 0, 7),
			"_index_for es determinista")
	_check(TEXT._index_for("x", "y", 0, 0) == -1, "sin lineas no hay indice")
	var indices := {}
	for seed_value in 32:
		indices[TEXT._index_for("cortocircuito", "taunt", seed_value, 7)] = true
	_check(indices.size() == 7, "el hash cubre los 7 indices (%d)" % indices.size())


# --- 3. placeholders ----------------------------------------------------------
func _test_placeholders() -> void:
	print("\n-- placeholders --")
	var filled: Dictionary = TEXT.fill("Hola, {player}: {town} es de {faction}.", CTX)
	_check(String(filled.get("text", "")) == "Hola, Ana: Sotavento es de los de la loma.",
			"sustituye los tres huecos (%s)" % filled.get("text", "?"))
	_check((filled.get("missing", []) as Array).is_empty(), "sin huecos pendientes")

	var plain: Dictionary = TEXT.fill("Trae {item} y veremos.")
	_check(String(plain.get("text", "")) == "Trae lo que trae y veremos.",
			"sin ctx usa el relleno neutro (%s)" % plain.get("text", "?"))
	_check(String(TEXT.fill("Soy {player}.").get("text", "")) == "Soy forastero.",
			"el relleno de {player} es forastero")

	var unknown: Dictionary = TEXT.fill("Vengo de {pueblo}.")
	_check(String(unknown.get("text", "")) == "Vengo de {pueblo}.",
			"un token desconocido no se toca")
	_check((unknown.get("missing", []) as Array).has("{pueblo}"),
			"el token desconocido se informa en missing")

	var bad := 0
	var missing_total := 0
	var unchanged := 0
	var uses := {"player": 0, "town": 0, "faction": 0, "item": 0}
	for faction_id in TEXT.factions():
		for context_id in TEXT.contexts():
			for template in TEXT.lines(faction_id, context_id):
				var row: Dictionary = TEXT.fill(String(template), CTX)
				var text := String(row.get("text", ""))
				if text.find("{") >= 0 or text.find("}") >= 0:
					bad += 1
				if not (row.get("missing", []) as Array).is_empty():
					missing_total += 1
				if text == String(template) and String(template).find("{") >= 0:
					unchanged += 1
				for key in uses:
					if TEXT.uses(String(template), key):
						uses[key] = int(uses[key]) + 1
				if text.length() < LENGTH_MIN:
					bad += 1
	_check(bad == 0, "las 504 lineas quedan sin llaves")
	_check(missing_total == 0, "ninguna linea deja placeholders sin rellenar")
	_check(unchanged == 0, "ninguna plantilla con hueco queda intacta")
	for key in uses:
		_check(int(uses[key]) >= 1, "el pack usa {%s} (%d veces)" % [key, int(uses[key])])
	_check(int(uses["player"]) >= 50, "{player} se usa de verdad (%d)" % int(uses["player"]))

	var line: Dictionary = TEXT.line("los_salineros", "trade", 3,
			{"item": "dos panelas"})
	if String(line.get("template", "")).find("{item}") >= 0:
		_check(String(line.get("text", "")).find("dos panelas") >= 0,
				"line() sustituye con el ctx (%s)" % line.get("text", "?"))
	else:
		_check(true, "esa linea no usa {item}; el fill ya se probo arriba")


# --- 4. desconocidos y puente -------------------------------------------------
func _test_unknown() -> void:
	print("\n-- faccion, contexto y puente --")
	var bad: Dictionary = TEXT.line("faccion_fantasma", "greeting", 1, CTX)
	_check(not bool(bad.get("ok", true)), "faccion desconocida -> ok = false")
	_check(String(bad.get("note", "")) == "faccion_desconocida",
			"nota de faccion desconocida (%s)" % bad.get("note", "?"))
	_check(String(bad.get("text", "")) == "", "no inventa texto")
	var bad_ctx: Dictionary = TEXT.line("cortocircuito", "insulto", 1, CTX)
	_check(not bool(bad_ctx.get("ok", true)), "contexto desconocido -> ok = false")
	_check(String(bad_ctx.get("note", "")) == "contexto_desconocido",
			"nota de contexto desconocido (%s)" % bad_ctx.get("note", "?"))
	_check(not bool(TEXT.line("", "", 0, {}).get("ok", true)), "ids vacios -> ok = false")
	_check(TEXT.lines("no_existe", "greeting").is_empty(), "lines() de id malo -> []")
	_check(TEXT.line_count("no_existe", "greeting") == 0, "line_count de id malo -> 0")
	_check(TEXT.faction_name("no_existe") == "", "faction_name de id malo -> \"\"")
	_check(TEXT.faction_name("") == "", "faction_name de vacio -> \"\"")

	# el puente es el declarado en `FactionProfile.MEASURED_FACTION`
	_check(TEXT.resolve_faction("dead_cat") == "arco_quemado",
			"dead_cat -> arco_quemado (%s)" % TEXT.resolve_faction("dead_cat"))
	_check(TEXT.resolve_faction("the_holy_nation") == "procesion_del_clavo",
			"the_holy_nation -> procesion_del_clavo")
	_check(TEXT.resolve_faction("arco_quemado") == "arco_quemado",
			"un id del tema se devuelve tal cual")
	_check(TEXT.resolve_faction("berserkers") == "",
			"berserkers no tiene puente declarado (%s)" % TEXT.resolve_faction("berserkers"))
	_check(TEXT.resolve_faction("") == "", "vacio -> vacio")
	_check(TEXT.resolve_exact("dead_cat"), "dead_cat es puente exacto")
	_check(not TEXT.resolve_exact("patriotic_militia"),
			"patriotic_militia es aproximacion (exact = false)")

	# las 12 del tema resuelven a si mismas y tienen puente declarado
	var bridged := 0
	for faction_id in TEXT.factions():
		if TEXT.resolve_faction(faction_id) == faction_id:
			bridged += 1
	_check(bridged == EXPECTED_FACTIONS, "las 12 resuelven a si mismas (%d)" % bridged)
	var mapped := 0
	for theme_id in PROFILE.MEASURED_FACTION:
		if TEXT.resolve_faction(String(PROFILE.MEASURED_FACTION[theme_id]["id"])) == theme_id:
			mapped += 1
	_check(mapped == EXPECTED_FACTIONS, "el puente cubre las 12 (%d)" % mapped)


# --- 5. la frase entra en el saludo -------------------------------------------
func _test_greeting_speech() -> void:
	print("\n-- frase real en el saludo --")
	var hostile: Dictionary = NT.greeting(fighter, 42,
			{"faction": "dead_cat", "relation": -1})
	_check(bool(hostile.get("ok", false)), "el saludo hostil sale")
	_check(String(hostile.get("speech", "")) != "", "trae frase (%s)" % hostile.get("speech", "?"))
	_check(String(hostile.get("speech_faction", "")) == "arco_quemado",
			"la voz es la del puente medido->tema (%s)" % hostile.get("speech_faction", "?"))
	_check(String(hostile.get("speech_context", "")) == "threat",
			"relacion < 0 -> contexto threat (%s)" % hostile.get("speech_context", "?"))
	_check(bool(hostile.get("speech_ok", false)), "speech_ok = true")
	_check((hostile.get("speech_missing", []) as Array).is_empty(),
			"la frase no deja placeholders")
	var expected: Dictionary = TEXT.line("arco_quemado", "threat", 42, {})
	_check(String(hostile.get("speech", "")) == String(expected.get("text", "")),
			"la frase es la del pack para esa semilla")
	_check(String(hostile.get("speech_id", "")) == String(expected.get("id", "")),
			"el id de la linea del pack cuadra (%s)" % hostile.get("speech_id", "?"))

	var friendly: Dictionary = NT.greeting(fighter, 42,
			{"faction": "dead_cat", "relation": 5})
	_check(String(friendly.get("speech_context", "")) == "greeting",
			"relacion >= 0 -> greeting (%s)" % friendly.get("speech_context", "?"))
	_check(String(friendly.get("speech", "")) != String(hostile.get("speech", "")),
			"greeting y threat dicen cosas distintas")

	var trade: Dictionary = NT.greeting(fighter, 11,
			{"faction": "traders_guild", "relation": 5, "trade": true})
	_check(String(trade.get("speech_context", "")) == "trade",
			"trade -> contexto trade (%s)" % trade.get("speech_context", "?"))
	_check(String(trade.get("speech_faction", "")) == "los_salineros",
			"traders_guild -> los_salineros")
	var rumor: Dictionary = NT.greeting(fighter, 11,
			{"faction": "fisher", "relation": 5, "text_context": "rumor"})
	_check(String(rumor.get("speech_context", "")) == "rumor",
			"text_context manda (%s)" % rumor.get("speech_context", "?"))

	# sin puente ni faccion del tema no se inventa frase, pero el saludo sigue
	var plain: Dictionary = NT.greeting(fighter, 42,
			{"faction": "berserkers", "relation": -1})
	_check(bool(plain.get("ok", false)), "el saludo sin puente sigue saliendo")
	_check(String(plain.get("speech", "")) == "", "sin puente no hay frase")
	_check(String(plain.get("speech_note", "")) == "sin_faccion_del_tema",
			"la nota dice por que (%s)" % plain.get("speech_note", "?"))
	_check(NT.text_context("berserkers", -1, {}) == "threat",
			"text_context(-1) = threat")
	_check(NT.text_context("berserkers", 0, {}) == "greeting",
			"text_context(0) = greeting")
	_check(NT.text_context("x", 0, {"taunt": true}) == "taunt",
			"el interruptor taunt manda")
	_check(NT.text_context("x", 0, {"text_context": "rumor"}) == "rumor",
			"text_context explicito manda")

	# determinismo y variacion del habla
	var again: Dictionary = NT.greeting(fighter, 42,
			{"faction": "dead_cat", "relation": -1})
	_check(JSON.stringify(again) == JSON.stringify(hostile),
			"misma semilla -> misma frase y mismo saludo")
	var speeches := {}
	for seed_value in 24:
		var g: Dictionary = NT.greeting(fighter, seed_value,
				{"faction": "dead_cat", "relation": -1})
		speeches[String(g.get("speech", ""))] = true
	_check(speeches.size() >= 2, "%d semillas dan %d frases distintas" % [
			24, speeches.size()])

	# {player} se rellena en el HUD
	var with_player := ""
	for seed_value in 64:
		var g: Dictionary = NT.greeting(fighter, seed_value,
				{"faction": "the_holy_nation", "relation": 5,
				"player_name": "Ana"})
		if String(g.get("speech", "")).find("Ana") >= 0:
			with_player = String(g.get("speech", ""))
			break
	_check(with_player != "", "player_name rellena {player} (%s)" % with_player)

	# HUD: la frase REAL y el id del nodo, en una sola linea
	var hud: String = NT.summary(hostile)
	_check(hud.find(String(hostile.get("speech", ""))) > 0,
			"summary pinta la frase real (%s)" % hud)
	_check(hud.find("linea " + NT.short_id(String(hostile.get("line", "")))) > 0,
			"summary deja el id del nodo al lado")
	_check(hud.find("\n") < 0, "summary sigue siendo una sola linea")
	_check(hud.find("{") < 0 and hud.find("}") < 0, "summary sin llaves")
	_check(hud.find("opciones:") > 0, "summary lista las opciones")
	_check(NT.summary(plain).find("«") < 0,
			"sin frase, summary no inventa comillas")
	_check(NT.summary(plain).find("linea ") > 0,
			"sin frase, summary sigue dando el id del nodo")

	# la frase no puede ser metadatos: `text` sigue siendo pages/chars/hash
	_check(hostile.get("text", {}) is Dictionary,
			"`text` sigue siendo el dict de metadatos")
	var meta: Dictionary = hostile.get("text", {})
	var only_meta := true
	for key in meta:
		if not NT.TEXT_KEYS.has(String(key)):
			only_meta = false
	_check(only_meta and not meta.has("speech"),
			"`text` solo lleva %s" % str(NT.TEXT_KEYS))
	_check(hostile.get("speech", "") is String, "`speech` es la frase (String)")


# --- 6. ley: texto propio -----------------------------------------------------
func _test_law() -> void:
	print("\n-- ley: texto propio --")
	var bad_length := 0
	var doubles := 0
	var forbidden := 0
	var braces := 0
	var total := 0
	for faction_id in TEXT.factions():
		for context_id in TEXT.contexts():
			for template in TEXT.lines(faction_id, context_id):
				var text := String(TEXT.fill(String(template), CTX).get("text", ""))
				total += 1
				if text.length() < LENGTH_MIN or text.length() > LENGTH_MAX:
					bad_length += 1
				if text.find("  ") >= 0:
					doubles += 1
				if text.find("{") >= 0 or text.find("}") >= 0:
					braces += 1
				var low := text.to_lower()
				for word in FORBIDDEN:
					if low.find(String(word)) >= 0:
						forbidden += 1
						break
	_check(total == EXPECTED_LINES, "%d lineas revisadas" % total)
	_check(bad_length == 0, "todas entre %d y %d caracteres" % [LENGTH_MIN, LENGTH_MAX])
	_check(doubles == 0, "ninguna con doble espacio")
	_check(braces == 0, "ninguna con llaves tras el fill")
	_check(forbidden == 0, "ninguna con marcas ni palabras vetadas")

	# el pack no repite texto exacto entre facciones/contextos
	var seen := {}
	var dupes := 0
	for faction_id in TEXT.factions():
		for context_id in TEXT.contexts():
			for template in TEXT.lines(faction_id, context_id):
				var key := String(template).to_lower()
				if seen.has(key):
					dupes += 1
				seen[key] = true
	_check(dupes == 0, "sin lineas duplicadas (%d)" % dupes)


# --- 7. suites ----------------------------------------------------------------
func _test_suites() -> void:
	print("\n-- suites en game.ps1 --")
	var project := ProjectSettings.globalize_path("res://")
	var path := project.path_join("..").path_join("scripts/game.ps1")
	var file := FileAccess.open(path, FileAccess.READ)
	_check(file != null, "se puede leer scripts/game.ps1 (%s)" % path)
	if file == null:
		return
	var source := file.get_as_text()
	var listed := []
	var start := 0
	while true:
		var open := source.find("'test_", start)
		if open < 0:
			break
		var close := source.find("'", open + 1)
		if close < 0:
			break
		listed.append(source.substr(open + 1, close - open - 1))
		start = close + 1
	var expected := []
	var dir := DirAccess.open(project.path_join("scripts"))
	if dir != null:
		dir.list_dir_begin()
		var entry := dir.get_next()
		while entry != "":
			if entry.begins_with("test_") and entry.ends_with(".gd") \
					and not STANDALONE.has(entry):
				expected.append(entry)
			entry = dir.get_next()
		dir.list_dir_end()
	_check(expected.size() >= 32 and listed.size() == expected.size(),
			"game.ps1 lista todas las suites (%d de %d)" % [
			listed.size(), expected.size()])
	var not_listed := []
	for suite in expected:
		if not listed.has(suite):
			not_listed.append(String(suite))
	_check(not_listed.is_empty(), "ninguna suite queda fuera de game.ps1 (%s)" % [
			", ".join(not_listed) if not not_listed.is_empty() else "todas"])
	_check(listed.has("test_text_pack.gd"), "test_text_pack.gd esta en game.ps1")
	var missing := []
	for suite in listed:
		if not FileAccess.file_exists(project.path_join("scripts").path_join(String(suite))):
			missing.append(String(suite))
	_check(missing.is_empty(), "cada suite listada existe (%s)" % [
			", ".join(missing) if not missing.is_empty() else "todas"])
	var duplicated := {}
	var repeated := 0
	for suite in listed:
		if duplicated.has(suite):
			repeated += 1
		duplicated[suite] = true
	_check(repeated == 0, "sin suites repetidas en game.ps1")


# --- 8. la arena: T pinta frase y opciones ------------------------------------
func _test_arena() -> void:
	print("\n-- arena: tecla T con frase real --")
	_check(InputMap.has_action("talk_npc"), "existe la accion talk_npc")
	var keys := {}
	for action in ["attack_p1", "cancel_p1", "block_p2", "treat_p1", "pick_up",
			"talk_npc"]:
		_check(InputMap.has_action(action), "la accion %s sigue existiendo" % action)
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				keys[action] = int(event.physical_keycode)
	_check(int(keys.get("talk_npc", 0)) == 84, "T es la tecla 84 (%d)"
			% int(keys.get("talk_npc", 0)))
	_check(int(keys.get("attack_p1", 0)) == 32, "ESP sigue en 32")
	_check(int(keys.get("cancel_p1", 0)) == 67, "C sigue en 67")
	_check(int(keys.get("block_p2", 0)) == 66, "B sigue en 66")
	_check(int(keys.get("treat_p1", 0)) == 72, "H sigue en 72")
	_check(int(keys.get("pick_up", 0)) == 71, "G sigue en 71")

	var arena = ARENA.instantiate()
	arena.set_process(false)
	root.add_child(arena)
	await process_frame
	if arena.f1 == null or arena.f2 == null:
		_fail("la arena no construyo los luchadores")
		return
	arena.tl = null
	arena.p1.ap.play("idle")
	arena.talk_seed = 7
	_check(String(arena.talk_text_faction) == "arco_quemado",
			"la demo tiene voz del tema (%s)" % arena.talk_text_faction)

	var hp_before: float = arena.f1.hp
	var p1_before: String = JSON.stringify(arena.f1.serialize_combat())
	var p2_before: String = JSON.stringify(arena.f2.serialize_combat())
	var status_before := String(arena.status)
	var ko_before: float = arena.ko_timer
	var index_before: int = arena.target_index

	var event := InputEventAction.new()
	event.action = "talk_npc"
	event.pressed = true
	arena._unhandled_input(event)

	var greeting: Dictionary = arena.last_greeting
	_check(bool(greeting.get("ok", false)), "T calcula un saludo")
	var speech := String(greeting.get("speech", ""))
	_check(speech != "", "el saludo trae frase real (%s)" % speech)
	_check(String(greeting.get("speech_faction", "")) == "arco_quemado",
			"la voz es la del tema (%s)" % greeting.get("speech_faction", "?"))
	_check(String(greeting.get("speech_context", "")) == "threat",
			"relacion -1 -> threat (%s)" % greeting.get("speech_context", "?"))
	var expected: Dictionary = TEXT.line("arco_quemado", "threat", arena.talk_seed, {})
	_check(speech == String(expected.get("text", "")),
			"la frase es la del pack para la semilla de la arena")
	_check(arena.talk_line.find(speech) > 0, "talk_line pinta la frase")
	_check(arena.talk_line.find("opciones:") > 0, "talk_line lista las opciones")
	_check(arena.hud.text.find(speech) > 0, "el HUD pinta la frase")
	_check(arena.hud.text.find("linea " + NT.short_id(String(greeting.get("line", "")))) > 0,
			"el HUD deja el id del nodo al lado")
	_check(arena.hud.text.find("{") < 0, "el HUD no pinta llaves")
	_check(JSON.stringify(arena.f1.serialize_combat()) == p1_before,
			"T no toca la condicion de P1")
	_check(JSON.stringify(arena.f2.serialize_combat()) == p2_before,
			"T no toca la condicion del rival")
	_check(absf(arena.f1.hp - hp_before) < 1e-4, "la vida de P1 no cambia")
	_check(String(arena.status) == status_before, "el saludo no pisa la linea de combate")
	_check(arena.ko_timer == ko_before and arena.target_index == index_before,
			"no mueve ronda ni objetivo")
	_check(arena.tl == null, "no arranca ni corta la tecnica de P1")

	# misma ronda y miembro -> misma frase; otra semilla -> frase valida
	var again: Dictionary = arena.talk_to_target()
	_check(String(again.get("speech", "")) == speech, "misma ronda -> misma frase")
	arena.talk_seed += 1
	var other: Dictionary = arena.talk_to_target()
	_check(bool(other.get("ok", false)) and String(other.get("speech", "")) != "",
			"otra semilla de arena -> frase valida")
	arena.talk_seed = 7
	arena.talk_to_target()

	# la pelea sigue
	for i in 60:
		arena._process(1.0 / 60.0)
	_check(is_instance_valid(arena), "la arena sigue viva 60 frames tras T")
	_check(arena.hud.text.find(speech) > 0, "la frase sigue en el HUD")

	arena._reset_round()
	_check(arena.talk_line == "" and arena.last_greeting.is_empty(),
			"reset limpia el saludo")
	_check(arena.hud.text.find(speech) < 0, "el HUD del reset no arrastra la frase")
	arena.queue_free()
	await process_frame


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
