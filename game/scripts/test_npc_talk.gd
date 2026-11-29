extends SceneTree
## Test headless del saludo de PNJ (carril AW): `game/scripts/npc_talk.gd` y su
## tecla `T` en `arena_model.gd`.
##
##   godot --headless --path game -s scripts/test_npc_talk.gd
##
## QUE COMPRUEBA
##   1. `greeting` es determinista (misma semilla -> mismo dialogo/linea/opciones)
##      y reparte dialogos distintos entre semillas;
##   2. la relacion sale de `opts` o del dato medido (`Faction.relation`); sin
##      faccion de P1 modelada se queda en la constante y se dice cual se uso;
##   3. una linea con condicion (6071, 3 condiciones) avisa `world_state_ausente`
##      y deja pasar sin estado; con flags evalua y puede bloquear;
##   4. todas las opciones devueltas resuelven en el grafo (`Dialogue.node`,
##      `Dialogue.next`) y traen sus recuentos, nunca texto;
##   5. ley: ni texto de Kenshi ni `name`/`string.*`; `text` solo pages/chars/hash;
##      ningun id inventado y ningun string largo fuera de nuestros avisos;
##   6. ids desconocidos y PNJ nulo -> `{}`/`ok=false`, sin reventar;
##   7. la arena: `T` pinta el saludo del objetivo en el HUD, no toca `tl`, la
##      vida, el estado de la IA ni el botin, y el resto de teclas no cambia;
##   8. los NOMBRES del enum medido (carril AX): `condition_names`/`effect_names`
##      salen de `dialogue_enums.json`, el HUD los pinta (`cond:`/`accion:`) y
##      `evaluate` usa la semantica del binario (`DC_`/`DA_`, `who`, tipos).

const NT := preload("res://scripts/npc_talk.gd")
const DLG := preload("res://scripts/dialogue.gd")
const F := preload("res://scripts/fighter.gd")
const FACTION := preload("res://scripts/faction.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

## Linea real con 3 condiciones (docs/m3-dialogo.md §6) y su unica salida.
const COND_LINE := "6071-Dialogue.mod"
const COND_LINE_CHOICE := "13806-Escapes.mod"
const COND_LINE_CONDITIONS := 3
const COND_LINE_PAGES := 2
const COND_LINE_CHARS := 44

## Semillas que se recorren para que salgan varias ramas del grafo.
const SEEDS := 24

var failures := 0
var npc


func _initialize() -> void:
	print("== saludo de PNJ (npc_talk) ==")
	await process_frame
	npc = F.new("P2-1", "katana", "",
			F.preset_values("retired_soldier", F.load_presets()),
			F.PROVISIONAL_MAX_HP, 202)
	_test_greeting_deterministic()
	_test_greeting_shape()
	_test_conditional_line()
	_test_choices()
	_test_summary()
	_test_enums()
	_test_no_text()
	_test_unknown()
	await _test_arena()
	if failures == 0:
		print("\n== SALUDO OK ==")
	else:
		print("\n== FALLOS SALUDO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _opts(extra := {}) -> Dictionary:
	var out := {"faction": "berserkers", "relation": -1}
	for key in extra:
		out[key] = extra[key]
	return out


# --- 1. eleccion determinista -------------------------------------------------
func _test_greeting_deterministic() -> void:
	print("\n-- eleccion determinista --")
	var a: Dictionary = NT.greeting(npc, 42, _opts())
	_check(bool(a.get("ok", false)), "greeting devuelve un saludo")
	_check(a.get("npc", "") == "P2-1", "el PNJ es el del Fighter (%s)" % a.get("npc", "?"))
	_check(a.get("faction", "") == "berserkers", "la faccion es la pedida")
	_check(int(a.get("relation", 0)) == -1, "la relacion es la de opts (-1)")
	_check(a.get("relation_source", "") == "opts", "relation_source = opts")
	_check(String(a.get("line", "")) != "", "trae linea de entrada (%s)" % a.get("line", "?"))
	_check(String(a.get("dialogue", "")) != "",
			"trae el DIALOGUE elegido (%s)" % a.get("dialogue", "?"))
	_check(int(a.get("candidates", 0)) > 0,
			"informa de los candidatos (%d)" % int(a.get("candidates", 0)))
	_check(float(a.get("weight", 0.0)) > 0.0, "informa del peso")

	var b: Dictionary = NT.greeting(npc, 42, _opts())
	_check(JSON.stringify(a) == JSON.stringify(b),
			"misma semilla -> mismo saludo entero")
	var c: Dictionary = NT.greeting(npc, 43, _opts())
	_check(bool(c.get("ok", false)) and String(c.get("line", "")) != "",
			"otra semilla -> saludo valido (%s)" % c.get("line", "?"))

	var lines := {}
	var dialogues := {}
	for seed_value in SEEDS:
		var g: Dictionary = NT.greeting(npc, seed_value, _opts())
		if not bool(g.get("ok", false)):
			_fail("semilla %d sin saludo" % seed_value)
			continue
		lines[String(g.get("line", ""))] = true
		dialogues[String(g.get("dialogue", ""))] = true
	_check(lines.size() >= 2, "%d semillas dan %d lineas distintas" % [
			SEEDS, lines.size()])
	_check(dialogues.size() >= 2, "%d semillas dan %d dialogos distintos" % [
			SEEDS, dialogues.size()])

	# sin faccion declarada: universales, sin reventar
	var plain: Dictionary = NT.greeting(npc, 42)
	_check(bool(plain.get("ok", false)) and plain.get("faction", "") == "",
			"sin opts -> faccion vacia y saludo universal")

	# un diccionario tambien vale como PNJ (sin Fighter)
	var as_dict: Dictionary = NT.greeting({"label": "PNJ-X"}, 3)
	_check(bool(as_dict.get("ok", false)) and as_dict.get("npc", "") == "PNJ-X",
			"acepta un dict con label (%s)" % as_dict.get("npc", "?"))
	var dict_faction: Dictionary = NT.greeting(
			{"label": "PNJ-Y", "faction": "the_holy_nation"}, 3)
	_check(dict_faction.get("faction", "") == "the_holy_nation",
			"el dict puede traer faccion")

	# relacion medida entre facciones
	var expected: int = FACTION.relation("berserkers", "united_cities")
	var derived: Dictionary = NT.greeting(npc, 5,
			{"faction": "berserkers", "player_faction": "united_cities"})
	_check(int(derived.get("relation", 9999)) == expected,
			"player_faction -> relacion medida (%d)" % expected)
	_check(derived.get("relation_source", "") == "faction.relation",
			"relation_source = faction.relation")
	var explicit: Dictionary = NT.greeting(npc, 5,
			{"faction": "berserkers", "player_faction": "united_cities",
			"relation": -7})
	_check(int(explicit.get("relation", 0)) == -7
			and explicit.get("relation_source", "") == "opts",
			"relation explicita manda sobre player_faction")
	var unknown: Dictionary = NT.greeting(npc, 5,
			{"faction": "faccion_que_no_existe", "player_faction": "united_cities"})
	_check(unknown.get("relation_source", "") == "faccion_desconocida",
			"faccion desconocida -> se dice (%s)" % unknown.get("relation_source", "?"))
	_check(bool(unknown.get("ok", false)), "con faccion rara cae a los universales")
	var friendly: Dictionary = NT.greeting(npc, 42, _opts({"relation": 10}))
	_check(int(a.get("candidates", 0)) >= int(friendly.get("candidates", 0)),
			"relacion hostil no reduce candidatos (%d >= %d)" % [
				int(a.get("candidates", 0)), int(friendly.get("candidates", 0))])


# --- 2. forma del saludo ------------------------------------------------------
func _test_greeting_shape() -> void:
	print("\n-- forma del saludo --")
	var g: Dictionary = NT.greeting(npc, 42, _opts())
	var keys := ["ok", "npc", "faction", "relation", "relation_source", "seed",
			"dialogue", "line", "speaker", "text", "conditions", "effects",
			"world_state_refs", "choices", "available", "candidates", "weight",
			"for_enemies", "note"]
	var missing := []
	for key in keys:
		if not g.has(key):
			missing.append(key)
	_check(missing.is_empty(), "trae las %d claves (faltan %s)" % [
			keys.size(), ", ".join(missing) if not missing.is_empty() else "ninguna"])
	_check(int(g.get("seed", -1)) == 42, "devuelve la semilla usada")
	_check(int(g.get("speaker", -99)) == DLG.speaker(g.get("line", "")),
			"speaker = Dialogue.speaker")
	_check(int(g.get("conditions", -1)) == DLG.conditions(g.get("line", "")).size(),
			"conditions cuenta las condiciones reales (%d)" % int(g.get("conditions", -1)))
	_check(int(g.get("effects", -1)) == DLG.effects(g.get("line", "")).size(),
			"effects cuenta los efectos reales")
	_check(int(g.get("world_state_refs", -1))
			== DLG.world_state_refs(g.get("line", "")).size(),
			"world_state_refs cuenta las refs de estado")
	_check(g.get("choices", []) == DLG.choices(g.get("line", "")),
			"choices = Dialogue.choices de la linea")
	_check(g.get("available", {}) is Dictionary
			and bool(g.get("available", {}).get("ok", false)),
			"available viene calculado y deja pasar sin estado")

	var bad := 0
	for seed_value in SEEDS:
		var h: Dictionary = NT.greeting(npc, seed_value, _opts())
		if String(h.get("line", "")) == "":
			bad += 1
			continue
		if not DLG.has_line(String(h.get("line", ""))):
			bad += 1
		if int(h.get("conditions", -1)) != DLG.conditions(h.get("line", "")).size():
			bad += 1
		if h.get("choices", []) != DLG.choices(h.get("line", "")):
			bad += 1
		var meta: Dictionary = h.get("text", {})
		if int(meta.get("chars", -1)) != int(DLG.text_meta(h.get("line", "")).get("chars", -2)):
			bad += 1
	_check(bad == 0, "%d semillas -> linea, condiciones, opciones y chars cuadran" % SEEDS)


# --- 3. linea con condicion ---------------------------------------------------
func _test_conditional_line() -> void:
	print("\n-- linea con condicion (6071) --")
	var av: Dictionary = NT.available(COND_LINE)
	_check(bool(av.get("ok", false)), "sin estado de mundo deja pasar")
	_check(bool(av.get("world_state_present", true)) == false,
			"world_state_present = false (0 registros en base)")
	_check(str(av.get("warning", "")).find("world_state_ausente") >= 0,
			"avisa world_state_ausente")
	_check(bool(av.get("advised", false)), "advised = true sin estado")
	_check(bool(av.get("world_state_given", true)) == false,
			"world_state_given = false")
	_check(int(av.get("conditions", 0)) == COND_LINE_CONDITIONS,
			"%d condiciones medidas" % COND_LINE_CONDITIONS)
	_check(int(av.get("unknown_total", 0)) == COND_LINE_CONDITIONS,
			"las %d quedan sin evaluar" % COND_LINE_CONDITIONS)

	var flags := {
		"8218-Dialogue.mod": true,
		"12262-Dialogue (10).mod": true,
		"16821-Dialogue.mod": true,
	}
	var all_true: Dictionary = NT.available(COND_LINE, {"flags": flags})
	_check(bool(all_true.get("ok", false)), "3 flags true -> pasa")
	_check(int(all_true.get("evaluated", 0)) == COND_LINE_CONDITIONS,
			"las 3 se evaluan")
	_check(bool(all_true.get("world_state_given", false)), "world_state_given = true")
	_check(str(all_true.get("warning", "")) == "", "sin aviso cuando evalua todo")
	var one_false := flags.duplicate()
	one_false["8218-Dialogue.mod"] = false
	var blocked: Dictionary = NT.available(COND_LINE, {"flags": one_false})
	_check(bool(blocked.get("ok", true)) == false, "un flag false bloquea")
	var strict: Dictionary = NT.available(COND_LINE,
			{"flags": {"8218-Dialogue.mod": true}, "strict": true})
	_check(bool(strict.get("ok", true)) == false,
			"strict + condicion desconocida -> bloquea")

	# un saludo real cuya linea de entrada trae condiciones
	var found := {}
	for seed_value in SEEDS:
		var g: Dictionary = NT.greeting(npc, seed_value, _opts())
		if int(g.get("conditions", 0)) > 0:
			found = g
			break
	_check(not found.is_empty(),
			"alguna semilla de %d saluda con una linea condicionada" % SEEDS)
	if not found.is_empty():
		var line := String(found.get("line", ""))
		var gav: Dictionary = found.get("available", {})
		_check(int(found.get("conditions", 0)) == DLG.conditions(line).size(),
				"la linea condicionada (%s) cuenta sus %d condiciones" % [
					NT.short_id(line), int(found.get("conditions", 0))])
		_check(bool(gav.get("ok", false)) and bool(gav.get("advised", false)),
				"su available avisa y deja pasar")
		_check(str(gav.get("warning", "")).find("world_state_ausente") >= 0,
				"el aviso es world_state_ausente")


# --- 4. opciones --------------------------------------------------------------
func _test_choices() -> void:
	print("\n-- opciones de la linea --")
	var options: Array = NT.choices(COND_LINE)
	_check(options.size() == 1, "6071 -> 1 salida (%d)" % options.size())
	if options.size() == 1:
		var opt: Dictionary = options[0]
		_check(opt.get("id", "") == COND_LINE_CHOICE,
				"la salida es 13806 (%s)" % opt.get("id", "?"))
		_check(bool(opt.get("exists", false)), "la salida existe")
		_check(opt.get("kind", "") == "line", "la salida es una linea")
		_check(int(opt.get("chance", 0)) == 100, "chance 100 (0 crudo = sin valor)")
		_check(int(opt.get("conditions", -1))
				== DLG.conditions(COND_LINE_CHOICE).size(),
				"la salida trae su recuento de condiciones")
		_check(int(opt.get("pages", -1))
				== int(DLG.text_meta(COND_LINE_CHOICE).get("pages", 0)),
				"la salida trae cajas, no texto")
		_check(bool(opt.get("available_ok", false)), "la salida pasaria sin estado")
		_check(str(opt.get("warning", "")).find("world_state_ausente") >= 0,
				"la salida avisa de que falta el estado de mundo")
		_check(not opt.has("text"), "la opcion no lleva campo text")

	_check(NT.choices("no-existe.mod").is_empty(), "opciones de un id desconocido -> []")
	_check(NT.choices("").is_empty(), "opciones de id vacio -> []")
	_check(NT.choices(COND_LINE, "basura").size() == 1,
			"world_state no-dict en choices -> se ignora")

	var dead_ends := 0
	var total_options := 0
	var broken := 0
	for seed_value in SEEDS:
		var g: Dictionary = NT.greeting(npc, seed_value, _opts())
		var line := String(g.get("line", ""))
		if line == "":
			broken += 1
			continue
		var choices: Array = NT.choices(line)
		total_options += choices.size()
		if choices.is_empty():
			dead_ends += 1
		for opt in choices:
			var choice_id := String(opt.get("id", ""))
			if not bool(opt.get("exists", false)) or DLG.node(choice_id).is_empty():
				broken += 1
			elif String(DLG.next(line, choice_id).get("id", "")) != choice_id:
				broken += 1
			elif not bool(opt.get("available_ok", true)):
				broken += 1
	_check(broken == 0, "%d saludos: toda opcion resuelve en el grafo" % SEEDS)
	_check(total_options > 0, "hay %d opciones en total" % total_options)
	_check(dead_ends < SEEDS, "la mayoria de las entradas tienen opciones (%d sin salida)"
			% dead_ends)

	_check(NT.short_id(COND_LINE) == "6071", "short_id recorta el sufijo (%s)"
			% NT.short_id(COND_LINE))
	_check(NT.short_id("1533687-__world reactions Slavers.mod") == "1533687",
			"short_id con sufijo raro")
	_check(NT.short_id("no-existe") == "no-existe", "short_id deja los ids cortos")
	_check(NT.short_id("") == "", "short_id de vacio")


# --- 5. linea del HUD ---------------------------------------------------------
func _test_summary() -> void:
	print("\n-- linea del HUD --")
	var g: Dictionary = NT.greeting(npc, 42, _opts())
	var line: String = NT.summary(g)
	var expected := "%s [berserkers]: linea %s (%d cajas, %d condiciones) -> opciones: " % [
		"P2-1", NT.short_id(String(g.get("line", ""))),
		int((g.get("text", {}) as Dictionary).get("pages", 0)),
		int(g.get("conditions", 0))]
	_check(line.begins_with(expected), "formato del HUD (%s)" % line)
	_check(line.find(".mod") < 0, "el HUD usa ids cortos, no los strid completos")
	_check(line.find("\n") < 0, "el saludo es una sola linea")
	_check(line.find("cajas") > 0 and line.find("condiciones") > 0,
			"el HUD dice cajas y condiciones")
	_check(NT.summary({}) == "saludo: -", "sin saludo -> \"saludo: -\"")
	var empty := NT.summary({"ok": false, "npc": "P2-9", "note": "sin PNJ"})
	_check(empty.find("P2-9: sin saludo") == 0,
			"saludo fallido -> lo dice (%s)" % empty)


# --- 5b. enums medidos en el saludo y en el HUD --------------------------------
func _test_enums() -> void:
	print("\n-- enums medidos en el saludo (carril AX) --")
	var g: Dictionary = NT.greeting(npc, 42, _opts())
	var named := ["speaker_name", "condition_names", "effect_names", "target_type",
			"target_type_name"]
	var missing := []
	for key in named:
		if not g.has(key):
			missing.append(key)
	_check(missing.is_empty(), "el saludo trae los nombres (faltan %s)" % [
			", ".join(missing) if not missing.is_empty() else "ninguna"])
	_check(String(g.get("speaker_name", "")) == DLG.speaker_name(int(g.get("speaker", -1))),
			"speaker_name = Dialogue.speaker_name")
	var line_id := String(g.get("line", ""))
	_check(int(g.get("target_type", -1))
			== int(DLG.line(line_id).get("target_is_type", 0)),
			"target_type es el del nodo")
	_check(String(g.get("target_type_name", ""))
			== DLG.target_type_name(int(g.get("target_type", 0))),
			"target_type_name sale del enum (%s)" % g.get("target_type_name", ""))

	# las 24 semillas: nombres coherentes con los recuentos y con el prefijo
	var bad := 0
	var with_conditions := {}
	var with_effects := {}
	for seed_value in SEEDS:
		var h: Dictionary = NT.greeting(npc, seed_value, _opts())
		var line := String(h.get("line", ""))
		if line == "":
			bad += 1
			continue
		var cnames: Array = h.get("condition_names", [])
		var enames: Array = h.get("effect_names", [])
		if cnames.size() != int(h.get("conditions", -1)):
			bad += 1
		if enames.size() != int(h.get("effects", -1)):
			bad += 1
		for name in cnames:
			if not String(name).begins_with("DC_"):
				bad += 1
		for name in enames:
			if not String(name).begins_with("DA_"):
				bad += 1
		for opt in NT.choices(line):
			var opt_cnames: Array = opt.get("condition_names", [])
			var opt_enames: Array = opt.get("effect_names", [])
			if opt_cnames.size() != int(opt.get("conditions", -1)):
				bad += 1
			if opt_enames.size() != int(opt.get("effects", -1)):
				bad += 1
			var type_name := String(opt.get("target_type_name", ""))
			if type_name != "" and not type_name.begins_with("OT_"):
				bad += 1
			if String(opt.get("speaker_name", "")) != DLG.speaker_name(
					DLG.speaker(String(opt.get("id", "")))):
				bad += 1
		if not cnames.is_empty():
			with_conditions = h
		if not enames.is_empty():
			with_effects = h
	_check(bad == 0, "%d saludos: nombres = recuentos y con prefijo DC_/DA_" % SEEDS)
	_check(not with_conditions.is_empty(),
			"alguna semilla saluda con condiciones con nombre")
	_check(not with_effects.is_empty(), "alguna semilla saluda con efectos con nombre")

	# el HUD pinta los nombres del enum
	var cond_hud := NT.summary(with_conditions)
	_check(cond_hud.find("| cond: DC_") > 0, "el HUD pinta cond: DC_ (%s)" % cond_hud)
	var effects_hud := NT.summary(with_effects)
	_check(effects_hud.find("| accion: DA_") > 0,
			"el HUD pinta accion: DA_ (%s)" % effects_hud)
	var both := {
		"ok": true, "npc": "PNJ", "faction": "f", "line": "1-x.mod",
		"text": {"pages": 1}, "conditions": 2, "choices": [],
		"condition_names": ["DC_RELATIONS", "DC_IS_ALLY"],
		"effects": 2, "effect_names": ["DA_TRADE", "DA_GO_HOME"],
	}
	var both_hud := NT.summary(both)
	_check(both_hud == ("PNJ [f]: linea 1 (1 cajas, 2 condiciones) -> opciones: -"
			+ " | cond: DC_RELATIONS, DC_IS_ALLY | accion: DA_TRADE, DA_GO_HOME"),
			"formato exacto con nombres (%s)" % both_hud)
	var many := both.duplicate()
	many["condition_names"] = ["DC_RELATIONS", "DC_IS_ALLY", "DC_IS_ENEMY", "DC_IS_KO",
			"DC_IS_DEAD"]
	_check(NT.summary(many).find("+2") > 0, "la lista larga se resume (+2)")
	var no_names := both.duplicate()
	no_names["condition_names"] = []
	no_names["effect_names"] = []
	_check(NT.summary(no_names).find("| cond:") < 0, "sin nombres no se anade cola")

	# la via medida del motor
	var av: Dictionary = NT.evaluate(COND_LINE)
	_check(av.get("exists", false) and int(av.get("conditions", 0)) == COND_LINE_CONDITIONS,
			"evaluate devuelve las %d condiciones" % COND_LINE_CONDITIONS)
	var bodies := 0
	for cond in av.get("results", []):
		if String(cond.get("condition_name", "")) != "":
			bodies += 1
	_check(bodies == COND_LINE_CONDITIONS, "las 3 traen su nombre medido")
	_check(int(av.get("bodies_used", -1)) == 0, "sin estado no decide ninguna")
	var measured := NT.evaluate(COND_LINE, {"flags": {
		"8218-Dialogue.mod": false, "12262-Dialogue (10).mod": false,
		"16821-Dialogue.mod": true}})
	_check(bool(measured.get("ok", false)), "con los valores del FCS pasa")
	_check(int(measured.get("bodies_used", -1)) == COND_LINE_CONDITIONS,
			"con estado decide las 3")
	var inverted := NT.evaluate(COND_LINE, {"flags": {
		"8218-Dialogue.mod": true, "12262-Dialogue (10).mod": true,
		"16821-Dialogue.mod": true}})
	_check(bool(inverted.get("ok", true)) == false,
			"value 0 + estado true bloquea (semantica medida)")
	_check(NT.evaluate("no-existe.mod").get("error", "") == "nodo_desconocido",
			"evaluate de un nodo desconocido -> error")


# --- 6. ley: sin texto del juego ----------------------------------------------
func _test_no_text() -> void:
	print("\n-- ley: ni texto ni nombres --")
	var problems := []
	for seed_value in SEEDS:
		var g: Dictionary = NT.greeting(npc, seed_value, _opts())
		problems.append_array(_scan(g, "greeting"))
		for opt in NT.choices(String(g.get("line", ""))):
			problems.append_array(_scan(opt, "choice"))
	_check(problems.is_empty(), "sin texto de Kenshi ni claves prohibidas (%s)" % [
			", ".join(problems) if not problems.is_empty() else "0 fallos"])
	if not problems.is_empty():
		for problem in problems.slice(0, 5):
			print("    ", problem)

	var g: Dictionary = NT.greeting(npc, 42, _opts())
	var meta: Dictionary = g.get("text", {})
	var allowed := true
	for key in meta:
		if not NT.TEXT_KEYS.has(String(key)):
			allowed = false
	_check(allowed, "text solo pages/chars/hash")
	_check(int(meta.get("pages", 0)) >= 1, "la linea trae al menos 1 caja")
	_check(int(meta.get("chars", 0)) > 0, "y caracteres contados")
	var hash := String(meta.get("hash", ""))
	_check(hash.length() == 12 and hash.is_valid_hex_number(), "hash de 12 hex")
	_check(not g.has("name"), "el saludo no lleva name")
	_check(not g.has("string.text"), "el saludo no lleva string.text")
	# el texto no se puede reconstruir: solo quedan los metadatos
	var meta_keys := g.keys()
	_check(meta_keys.has("text") and meta_keys.has("line") \
			and meta_keys.has("dialogue"), "solo metadatos de texto")


## Recorre el dict y anota lo que no puede salir de este modulo: `name`,
## `string.*`, texto con salto de linea, cadenas largas fuera de nuestros avisos.
func _scan(value, path: String) -> Array:
	var problems := []
	if value is Dictionary:
		for key in value:
			var key_text := String(key)
			if key_text == "name" or key_text.begins_with("string."):
				problems.append("%s.%s prohibido" % [path, key_text])
			if key_text == "text" and value[key] is String:
				problems.append("%s.text es una frase" % path)
			if key_text == "warning" or key_text == "note" or key_text == "reason":
				continue
			problems.append_array(_scan(value[key], "%s.%s" % [path, key_text]))
	elif value is Array:
		for i in value.size():
			problems.append_array(_scan(value[i], "%s[%d]" % [path, i]))
	elif value is String:
		var text := String(value)
		# `speech` es la frase PROPIA del pack (carril BH): larga a proposito.
		# Se vigila que no traiga saltos ni placeholders sin rellenar, no su
		# longitud; el resto de cadenas siguen limitadas a ids.
		if path.ends_with(".speech"):
			if text.find("\n") >= 0:
				problems.append("%s tiene salto de linea" % path)
			if text.find("{") >= 0 or text.find("}") >= 0:
				problems.append("%s deja placeholders" % path)
			return problems
		if text.find("\n") >= 0:
			problems.append("%s tiene salto de linea" % path)
		if text.length() > NT.MAX_ID_LENGTH:
			problems.append("%s es una cadena larga (%d)" % [path, text.length()])
	return problems


# --- 7. ids desconocidos ------------------------------------------------------
func _test_unknown() -> void:
	print("\n-- ids y PNJ desconocidos --")
	var none: Dictionary = NT.greeting(null, 1)
	_check(bool(none.get("ok", true)) == false, "PNJ nulo -> ok = false")
	_check(none.get("note", "") == "sin PNJ", "PNJ nulo -> nota (%s)" % none.get("note", "?"))
	var unnamed: Dictionary = NT.greeting({}, 1)
	_check(unnamed.get("note", "") == "PNJ sin nombre", "PNJ sin label -> nota")
	_check(bool(unnamed.get("ok", true)) == false, "PNJ sin label -> ok = false")
	_check(NT.summary(unnamed).find("sin saludo") >= 0,
			"el HUD lo dice en vez de pintar una linea vacia")

	var av: Dictionary = NT.available("no-existe.mod")
	_check(bool(av.get("ok", true)) == false, "available desconocido -> ok = false")
	_check(bool(av.get("exists", true)) == false, "available desconocido -> exists = false")
	_check(av.get("error", "") == "nodo_desconocido", "available -> nodo_desconocido")
	var weird: Dictionary = NT.available(COND_LINE, "no soy un dict")
	_check(bool(weird.get("ok", false)), "world_state no-dict -> se ignora y deja pasar")
	_check(bool(weird.get("world_state_given", true)) == false,
			"world_state no-dict -> world_state_given = false")
	_check(DLG.line("no-existe.mod").is_empty(), "Dialogue sigue devolviendo {}")


# --- 8. la arena: tecla T -----------------------------------------------------
func _test_arena() -> void:
	print("\n-- arena: tecla T (saludo del objetivo) --")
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
	var hp_before: float = arena.f1.hp
	var p1_before: String = JSON.stringify(arena.f1.serialize_combat())
	var p2_before: String = JSON.stringify(arena.f2.serialize_combat())
	var status_before := String(arena.status)
	var ko_before: float = arena.ko_timer
	var index_before: int = arena.target_index
	var hits_before: int = arena.hit_index
	var label_expected := String(arena.f2.label)

	var event := InputEventAction.new()
	event.action = "talk_npc"
	event.pressed = true
	arena._unhandled_input(event)

	var greeting: Dictionary = arena.last_greeting
	_check(bool(greeting.get("ok", false)), "T calcula un saludo")
	_check(arena.talk_line != "", "deja la linea del saludo en el HUD")
	_check(arena.hud.text.find("linea") > 0, "el HUD pinta la linea del saludo")
	_check(arena.hud.text.find(label_expected + " [berserkers]") > 0,
			"el HUD dice PNJ y faccion (%s [%s])" % [label_expected, arena.talk_faction])
	_check(arena.hud.text.find("P2 objetivo:") > 0, "el HUD conserva el objetivo")
	_check(arena.hud.text.find("IA P2:") > 0, "el HUD conserva la IA")
	_check(JSON.stringify(arena.f1.serialize_combat()) == p1_before,
			"T no toca la condicion de P1")
	_check(JSON.stringify(arena.f2.serialize_combat()) == p2_before,
			"T no toca la condicion del rival")
	_check(absf(arena.f1.hp - hp_before) < 1e-4, "la vida de P1 no cambia")
	_check(String(arena.status) == status_before, "el saludo no pisa la linea de combate")
	_check(arena.ko_timer == ko_before and arena.target_index == index_before
			and arena.hit_index == hits_before, "no mueve ronda, objetivo ni partes")
	_check(arena.tl == null, "no arranca ni corta la tecnica de P1")

	# durante un ataque: la tecnica sigue donde estaba
	arena.p2_block = true
	arena._new_attack()
	var tl_before = arena.tl
	var t_before: float = arena.tl.t
	var anim_before := String(arena.clip_kind)
	arena.talk_to_target()
	_check(arena.tl == tl_before, "T no cambia la tecnica en curso (mismo objeto)")
	_check(absf(arena.tl.t - t_before) < 1e-6, "el reloj de la tecnica no se mueve")
	_check(String(arena.clip_kind) == anim_before, "el clip en curso no cambia")

	# determinismo de la arena: misma ronda y miembro -> mismo saludo
	var again: Dictionary = arena.talk_to_target()
	_check(again.get("line", "") == greeting.get("line", ""),
			"misma ronda y miembro -> mismo saludo (%s)" % again.get("line", "?"))
	arena.talk_seed += 1
	var other: Dictionary = arena.talk_to_target()
	_check(bool(other.get("ok", false)) and other.get("line", "") != "",
			"otra semilla de arena -> saludo valido")
	arena.talk_seed = 7
	arena.talk_to_target()

	# la pelea sigue: 60 frames con la IA encendida
	for i in 60:
		arena._process(1.0 / 60.0)
	_check(is_instance_valid(arena), "la arena sigue viva 60 frames tras T")
	_check(arena.hud.text.find("linea") > 0, "el saludo sigue en el HUD")
	_check(arena.talk_line.find("-> opciones: ") > 0, "el HUD lista las opciones")

	# rotacion: el saludo es del rival que cae, no del siguiente
	var old_index: int = arena.target_index
	arena.f2.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	arena._check_ko()
	if arena.target_index != old_index:
		_check(arena.talk_line == "", "al entrar otro rival se borra el saludo")
		_check(arena.hud.text.find("linea") < 0, "el HUD no arrastra el saludo viejo")
	else:
		_check(true, "no habia siguiente rival en la escuadra")

	# reset: HUD limpio
	arena._reset_round()
	_check(arena.talk_line == "" and arena.last_greeting.is_empty(),
			"reset limpia el saludo")
	_check(arena.hud.text.find("linea") < 0, "el HUD del reset no trae saludo")
	arena.queue_free()
	await process_frame


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
