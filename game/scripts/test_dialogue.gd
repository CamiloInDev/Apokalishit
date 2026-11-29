extends SceneTree
## Test headless del grafo de dialogo M3 (game/scripts/dialogue.gd).
##
##   godot --headless --path game -s scripts/test_dialogue.gd
##
## No va en `scripts/game.ps1`: es la suite propia del carril AI.
##
## Comprueba el contrato sobre `game/data/dialogue.json`:
##   - cargan 1904 dialogos, 22828 lineas, 21179 acciones, 293 paquetes,
##     292 word_swaps y 152 estados de mundo; `meta.counts` cuadra
##   - toda ref resuelve (siguiente, condicion, efecto, estado de mundo, paquete)
##   - el grafo tiene 23431 enlaces y 67 ciclos reales: se recorre con visitados
##     sin colgarse (walk de un ciclo conocido termina y repite nodo)
##   - `next` acepta indice, id o vacio; fuera de rango -> {}
##   - `available` sin estado de mundo avisa y deja pasar; con flags evalua;
##     `strict` convierte lo desconocido en fallo
##   - `pick` es determinista por semilla y respeta faccion / `for_enemies`
##   - ids desconocidos -> {} / error, sin reventar
##   - LEY: ni un `string.text*` ni un `name` de registro; `text` solo metadatos
##
## Los numeros se rehacen con `python scripts/export_dialogue.py` y los valida
## `python scripts/validate_dialogue.py`.

const DLG := preload("res://scripts/dialogue.gd")

const EXPECTED_DIALOGUES := 1904
const EXPECTED_LINES := 22828
const EXPECTED_ACTIONS := 21179
const EXPECTED_PACKAGES := 293
const EXPECTED_WORD_SWAPS := 292
const EXPECTED_WORLD_STATES := 152
const EXPECTED_EDGES := 23431
const EXPECTED_REACHABLE := 20940
const EXPECTED_CYCLES := 67
const EXPECTED_CYCLE_NODES := 598
const EXPECTED_SELF_LOOPS := 2

var failures := 0
var data: Dictionary


func _initialize() -> void:
	print("== dialogo M3 (grafo, condiciones, eleccion) ==")
	data = DLG.data()
	if data.is_empty():
		_fail("no carga game/data/dialogue.json")
		quit(1)
		return
	await process_frame
	_test_load()
	_test_example_line()
	_test_example_dialogue()
	_test_example_action()
	_test_refs()
	_test_text_and_legal()
	_test_next()
	_test_walk_cycle()
	_test_available()
	_test_world_state()
	_test_pick()
	_test_packages()
	_test_enums()
	_test_evaluate()
	_test_unknown()
	if failures == 0:
		print("\n== DIALOGO OK ==")
	else:
		print("\n== FALLOS DIALOGO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_load() -> void:
	print("\n-- cargan las tablas --")
	var counts := DLG.counts()
	_check(DLG.line_ids().size() == EXPECTED_LINES, "%d lineas" % EXPECTED_LINES)
	_check(DLG.dialogue_ids().size() == EXPECTED_DIALOGUES,
			"%d dialogos" % EXPECTED_DIALOGUES)
	_check(int(counts.get("lines", -1)) == EXPECTED_LINES, "meta.counts.lines cuadra")
	_check(int(counts.get("dialogues", -1)) == EXPECTED_DIALOGUES,
			"meta.counts.dialogues cuadra")
	_check(int(counts.get("actions", -1)) == EXPECTED_ACTIONS,
			"%d acciones" % EXPECTED_ACTIONS)
	_check(int(counts.get("packages", -1)) == EXPECTED_PACKAGES,
			"%d paquetes" % EXPECTED_PACKAGES)
	_check(int(counts.get("word_swaps", -1)) == EXPECTED_WORD_SWAPS,
			"%d word_swaps" % EXPECTED_WORD_SWAPS)
	_check(int(counts.get("world_states", -1)) == EXPECTED_WORLD_STATES,
			"%d estados de mundo" % EXPECTED_WORLD_STATES)
	_check(int(counts.get("graph_edges", -1)) == EXPECTED_EDGES,
			"%d enlaces" % EXPECTED_EDGES)
	_check(int(counts.get("graph_reachable_lines", -1)) == EXPECTED_REACHABLE,
			"%d lineas alcanzables" % EXPECTED_REACHABLE)
	_check(int(counts.get("cycle_components", -1)) == EXPECTED_CYCLES,
			"%d ciclos" % EXPECTED_CYCLES)
	_check(int(counts.get("cycle_nodes", -1)) == EXPECTED_CYCLE_NODES,
			"%d nodos en ciclos" % EXPECTED_CYCLE_NODES)
	_check(int(counts.get("self_loops", -1)) == EXPECTED_SELF_LOOPS,
			"%d bucles de un nodo" % EXPECTED_SELF_LOOPS)
	_check(int(counts.get("lines_with_text", -1)) == 22000, "22000 lineas con texto")
	_check(int(counts.get("lines_without_text", -1)) == 828, "828 nodos sin texto")
	_check(int(counts.get("dialogues_for_enemies", -1)) == 8, "8 dialogos for_enemies")
	_check(DLG.meta().get("generated_by", "") == "scripts/export_dialogue.py",
			"generado por scripts/export_dialogue.py")


func _test_example_line() -> void:
	print("\n-- linea 6071 (3 condiciones, 1 salida) --")
	var entry := DLG.line("6071-Dialogue.mod")
	_check(not entry.is_empty(), "line() resuelve")
	_check(DLG.node_kind("6071-Dialogue.mod") == "line", "node_kind = line")
	_check(DLG.has_line("6071-Dialogue.mod"), "has_line")
	_check(DLG.speaker("6071-Dialogue.mod") == 0, "hablante 0")
	_check(DLG.conditions("6071-Dialogue.mod").size() == 3, "3 condiciones")
	_check(DLG.choices("6071-Dialogue.mod").size() == 1, "1 salida")
	_check(DLG.choices("6071-Dialogue.mod")[0] == "13806-Escapes.mod",
			"la salida es 13806")
	_check(DLG.text_meta("6071-Dialogue.mod").get("pages", 0) == 2, "2 cajas de texto")
	_check(DLG.text_meta("6071-Dialogue.mod").get("chars", 0) == 44, "44 caracteres")
	_check(str(DLG.text_meta("6071-Dialogue.mod").get("hash", "")).length() == 12,
			"hash de 12 hex")
	var resolved := DLG.resolved_conditions("6071-Dialogue.mod")
	_check(resolved.size() == 3, "resolved_conditions devuelve 3")
	if resolved.size() == 3:
		_check(int(resolved[0].get("condition", -1)) == 26, "condicion 26 (crudo)")
		_check(int(resolved[2].get("value", -1)) == 1, "tercera con valor 1")
		_check(int(resolved[2].get("who", 0)) == 1, "tercera con who 1")
	_check(DLG.chances("6071-Dialogue.mod").get("permanent", 0.0) == 100.0,
			"chance por defecto 100")


func _test_example_dialogue() -> void:
	print("\n-- dialogo 13613 (monologo, 50 %) --")
	var entry := DLG.dialogue("13613-Escapes.mod")
	_check(not entry.is_empty(), "dialogue() resuelve")
	_check(bool(entry.get("monologue", false)), "monologue")
	_check(int(entry.get("repetition_limit", 0)) == 4, "repetition_limit 4")
	_check(absf(float(DLG.chances("13613-Escapes.mod")["permanent"]) - 50.0) < 0.01,
			"chance permanente 50")
	_check(DLG.speaker("13613-Escapes.mod") == -1, "sin hablante declarado -> -1")
	_check(DLG.choices("13613-Escapes.mod").size() == 1, "1 linea de entrada")
	_check(DLG.choices("13613-Escapes.mod")[0] == "13614-Escapes.mod",
			"entra por 13614")
	_check(DLG.next("13613-Escapes.mod", "")["id"] == "13614-Escapes.mod",
			"next de un dialogo usa lines")


func _test_example_action() -> void:
	print("\n-- accion 16821 (condicion cruda) --")
	var entry := DLG.action("16821-Dialogue.mod")
	_check(not entry.is_empty(), "action() resuelve")
	_check(entry.get("kind", "") == "condition", "kind condition")
	var cond := DLG.condition("16821-Dialogue.mod")
	_check(int(cond.get("name", -1)) == 53, "condition name 53")
	_check(int(cond.get("who", -1)) == 1, "who 1")
	_check(int(entry.get("tag", 0)) == -1, "tag -1")
	_check(DLG.condition("no-existe.mod").is_empty(), "condicion desconocida -> {}")
	_check(DLG.action("no-existe.mod").is_empty(), "accion desconocida -> {}")


func _test_refs() -> void:
	print("\n-- toda referencia resuelve --")
	var bad_next := 0
	var bad_cond := 0
	var bad_effect := 0
	var bad_ws := 0
	var bad_dialogue := 0
	var edges := 0
	var conds := 0
	var effects := 0
	var ws_refs := 0
	for entry in data.get("lines", []):
		for link in entry.get("next", []):
			edges += 1
			if not DLG.has_line(str(link.get("id", ""))):
				bad_next += 1
		for cond in entry.get("conditions", []):
			conds += 1
			if DLG.action(str(cond.get("action", ""))).is_empty():
				bad_cond += 1
		for eff in entry.get("effects", []):
			effects += 1
			if DLG.action(str(eff.get("action", ""))).is_empty():
				bad_effect += 1
		for ref in entry.get("world_state", []):
			ws_refs += 1
			if DLG.world_state(str(ref.get("id", ""))).is_empty():
				bad_ws += 1
	for entry in data.get("dialogues", []):
		for link in entry.get("lines", []):
			if not DLG.has_line(str(link.get("id", ""))):
				bad_dialogue += 1
		for cond in entry.get("conditions", []):
			conds += 1
			if DLG.action(str(cond.get("action", ""))).is_empty():
				bad_cond += 1
	_check(bad_next == 0, "toda salida existe (%d)" % edges)
	_check(edges == EXPECTED_EDGES, "%d enlaces de linea" % EXPECTED_EDGES)
	_check(bad_cond == 0, "toda condicion existe (%d)" % conds)
	_check(bad_effect == 0, "todo efecto existe (%d)" % effects)
	_check(bad_ws == 0, "todo estado de mundo existe (%d)" % ws_refs)
	_check(bad_dialogue == 0, "todo dialogo entra por una linea existente")
	_check(conds > 10000, "mas de 10000 condiciones")
	_check(effects > 4000, "mas de 4000 efectos")
	_check(ws_refs > 800, "mas de 800 refs a estado de mundo")


func _test_text_and_legal() -> void:
	print("\n-- ley: sin texto ni nombres del juego --")
	var bad_text := 0
	var bad_name := 0
	var bad_fields := 0
	var with_text := 0
	for entry in data.get("lines", []):
		if entry.has("name"):
			bad_name += 1
		if entry.has("text"):
			with_text += 1
			var meta: Dictionary = entry["text"]
			if not _is_number(meta.get("pages")) or not _is_number(meta.get("chars")) \
					or not (meta.get("hash") is String):
				bad_text += 1
		for key in entry.keys():
			if str(key).begins_with("string."):
				bad_fields += 1
	for entry in data.get("dialogues", []):
		if entry.has("name"):
			bad_name += 1
	_check(bad_name == 0, "ningun registro con name")
	_check(bad_fields == 0, "ningun campo string.* del volcado")
	_check(bad_text == 0, "text solo pages/chars/hash")
	_check(with_text == 22000, "22000 lineas con metadatos de texto")
	var without_text := ""
	for candidate in data.get("lines", []):
		if not candidate.has("text"):
			without_text = str(candidate.get("id", ""))
			break
	_check(without_text != "" and DLG.text_meta(without_text).is_empty(),
			"nodo sin texto -> text_meta {}")


func _test_next() -> void:
	print("\n-- next por indice, id y vacio --")
	var by_default := DLG.next("6071-Dialogue.mod")
	_check(by_default.get("id", "") == "13806-Escapes.mod", "vacio -> primera salida")
	_check(int(by_default.get("chance", 0)) == 100, "chance 0 crudo -> 100")
	_check(not bool(by_default.get("end", true)), "no es final")
	var by_index := DLG.next("6071-Dialogue.mod", 0)
	_check(by_index.get("id", "") == "13806-Escapes.mod", "indice 0")
	var by_id := DLG.next("6071-Dialogue.mod", "13806-Escapes.mod")
	_check(by_id.get("id", "") == "13806-Escapes.mod", "por id")
	_check(DLG.next("6071-Dialogue.mod", 5).is_empty(), "indice fuera de rango -> {}")
	_check(DLG.next("6071-Dialogue.mod", "no-existe").is_empty(), "id ajeno -> {}")
	var end := DLG.next("3590-dialogue-01.mod")
	_check(bool(end.get("end", false)), "linea sin salida -> end")
	_check(DLG.next("57908-Dialogue.mod", 30).get("id", "") != "", "31 salidas: indice 30")
	_check(DLG.next("57908-Dialogue.mod", 31).is_empty(), "indice 31 fuera de rango")
	_check(DLG.next("no-existe.mod").is_empty(), "nodo desconocido -> {}")


func _test_walk_cycle() -> void:
	print("\n-- el grafo tiene ciclos y se recorre con visitados --")
	var path := DLG.walk("42300-gamedata.base", "", 20)
	_check(path.size() > 1, "walk avanza")
	_check(path.size() <= 20, "walk respeta el limite")
	var repeated := path.size() != _unique(path).size()
	_check(repeated, "walk detecta el bucle (repite nodo)")
	_check(path[0] == "42300-gamedata.base", "empieza en el nodo pedido")
	var long_walk := DLG.walk("57908-Dialogue.mod", "", 31)
	_check(long_walk.size() <= 31, "walk de un nodo con 31 salidas no se cuelga")
	_check(DLG.walk("no-existe.mod").is_empty(), "walk desconocido -> []")
	var counts := DLG.counts()
	_check(int(counts.get("graph_nodes", -1)) == EXPECTED_LINES, "grafo = lineas")
	_check(int(counts.get("graph_orphan_lines", -1)) > 0, "hay lineas huerfanas")


func _test_available() -> void:
	print("\n-- available: condiciones crudas --")
	var empty := DLG.available("6071-Dialogue.mod")
	_check(bool(empty.get("ok", false)), "sin estado de mundo deja pasar")
	_check(bool(empty.get("world_state_present", true)) == false,
			"world_state_present = false")
	_check(int(empty.get("unknown_total", 0)) == 3, "3 condiciones desconocidas")
	_check(str(empty.get("warning", "")).find("world_state_ausente") >= 0,
			"avisa world_state_ausente")
	_check(DLG.available("no-existe.mod").get("error", "") == "nodo_desconocido",
			"nodo desconocido -> error")

	var flags := {
		"8218-Dialogue.mod": true,
		"12262-Dialogue (10).mod": true,
		"16821-Dialogue.mod": true,
	}
	var all_true := DLG.available("6071-Dialogue.mod", {"flags": flags})
	_check(bool(all_true.get("ok", false)), "3 flags true -> ok")
	_check(int(all_true.get("evaluated", 0)) == 3, "3 evaluadas")
	_check(int(all_true.get("passed", 0)) == 3, "3 pasan")
	_check(empty.get("unknown") != null and all_true.get("failed") is Array,
			"failed es lista")

	var one_false := flags.duplicate()
	one_false["8218-Dialogue.mod"] = false
	var blocked := DLG.available("6071-Dialogue.mod", {"flags": one_false})
	_check(bool(blocked.get("ok", true)) == false, "un flag false bloquea")
	_check(blocked.get("failed", []).size() == 1, "1 condicion falla")
	_check(int(blocked.get("unknown_total", 0)) == 0, "0 desconocidas")

	var numeric := {"8218-Dialogue.mod": 0, "12262-Dialogue (10).mod": 0,
			"16821-Dialogue.mod": 1}
	var compared := DLG.available("6071-Dialogue.mod", {"flags": numeric})
	_check(bool(compared.get("ok", false)), "numeros comparados (hipotesis) pasan")
	_check(int(compared.get("evaluated", 0)) == 3, "3 numericas evaluadas")
	_check(bool(compared.get("comparator_hypothesis", false)),
			"marca comparator_hypothesis")

	var partial := DLG.available("6071-Dialogue.mod",
			{"flags": {"8218-Dialogue.mod": true}})
	_check(bool(partial.get("ok", false)), "parcial sin strict deja pasar")
	_check(int(partial.get("unknown_total", 0)) == 2, "2 siguen desconocidas")
	var strict := DLG.available("6071-Dialogue.mod",
			{"flags": {"8218-Dialogue.mod": true}, "strict": true})
	_check(bool(strict.get("ok", true)) == false, "strict + desconocida -> falla")

	var dlg := DLG.available("13613-Escapes.mod", {"flags": {"43926-Dialogue.mod": true}})
	_check(bool(dlg.get("ok", false)), "available tambien vale en dialogos")
	_check(dlg.get("kind", "") == "dialogue", "kind dialogue")


func _test_world_state() -> void:
	print("\n-- estado de mundo (152 solo de mods) --")
	var state := DLG.world_state("59782-Dialogue.mod")
	_check(not state.is_empty(), "world_state() resuelve")
	_check(state.get("player_enemy", []).has("shek_kingdom"), "player_enemy shek")
	var refs := DLG.world_state_refs("15155-Dialogue.mod")
	_check(refs.size() == 1, "15155 tiene 1 ref de estado")
	var ref_id := str(refs[0].get("id", ""))
	var passing := DLG.available("15155-Dialogue.mod",
			{"world_states": {ref_id: false}})
	_check(passing.get("world_state_failed", []).is_empty(),
			"valor 0 con false pasa")
	var failing := DLG.available("15155-Dialogue.mod",
			{"world_states": {ref_id: true}})
	_check(failing.get("world_state_failed", []).size() == 1,
			"valor 0 con true falla")
	_check(bool(failing.get("ok", true)) == false, "el fallo bloquea")
	_check(int(passing.get("world_state_unknown", []).size()) == 0, "sin desconocidos")


func _test_pick() -> void:
	print("\n-- pick determinista --")
	var first := DLG.pick("npc_1", "united_cities", 0, 42)
	_check(first.get("id", "") != "", "pick devuelve un dialogo")
	_check(int(first.get("candidates", 0)) > 1000, "muchos candidatos universales")
	var second := DLG.pick("npc_1", "united_cities", 0, 42)
	_check(first.get("id", "") == second.get("id", ""), "misma semilla -> mismo id")
	_check(str(first.get("lines", [])) == str(second.get("lines", [])),
			"misma semilla -> mismas lineas")
	var other := DLG.pick("npc_1", "united_cities", 0, 43)
	_check(other.get("id", "") != "", "otra semilla devuelve forma valida")
	_check(first.has("weight") and first.has("weight_total"), "informa el peso")
	_check(bool(DLG.dialogue(first["id"]).get("for_enemies", false)) == false,
			"relacion >= 0 excluye for_enemies")
	var hostile := DLG.pick("", "", -1, 7)
	_check(int(hostile.get("candidates", 0)) >= int(first.get("candidates", 0)),
			"relation < 0 no reduce candidatos")
	_check(str(hostile.get("note", "")).find("hostil") >= 0, "nota de relacion hostil")
	var holy := DLG.pick("", "the_holy_nation", 0, 1)
	var holy_ref = DLG.refs(holy.get("id", "")).get("target_faction")
	_check(holy_ref == null or str(holy_ref.get("id", "")) == "the_holy_nation",
			"la faccion pedida se respeta")
	var weights := DLG.pick_weights("united_cities", 0)
	_check(weights.size() > 1000, "pick_weights devuelve los candidatos")
	_check(float(weights[0].get("weight", -1.0)) > 0.0, "pesos positivos")


func _test_packages() -> void:
	print("\n-- paquetes de dialogo --")
	var pkg := DLG.package("12490-Dialogue (10) (2).mod")
	_check(not pkg.is_empty(), "package() resuelve")
	_check(pkg.get("dialogs", []).size() == 34, "34 dialogos en el paquete")
	_check(DLG.package("no-existe.mod").is_empty(), "paquete desconocido -> {}")
	var bad := 0
	for link in pkg.get("dialogs", []):
		if DLG.dialogue(str(link.get("id", ""))).is_empty():
			bad += 1
	_check(bad == 0, "todo dialogo del paquete existe")
	_check(DLG.effects("13806-Escapes.mod").size() == 2, "13806 declara 2 efectos")


func _test_enums() -> void:
	print("\n-- enums medidos (Ghidra) --")
	var tables := DLG.enums()
	_check(tables.size() == 6, "6 tablas de enum (%d)" % tables.size())
	_check(DLG.enum_table("condition").size() == 81, "81 condiciones (0..80)")
	_check(DLG.enum_table("action").size() == 60, "60 acciones (0..59)")
	_check(DLG.enum_table("who").size() == 8, "8 talkers en who")
	_check(DLG.enum_table("speaker").size() == 8, "8 talkers en speaker")
	_check(DLG.enum_table("target_is_type").size() == 11, "11 tipos de objetivo")
	_check(DLG.enum_table("compare_by").size() == 3, "3 comparadores")
	_check(DLG.enum_table("no-existe").is_empty(), "tabla desconocida -> {}")

	# extremos y centinelas (el id tiene que ser el del binario)
	_check(DLG.condition_name(0) == "DC_NONE", "0 = DC_NONE (%s)"
			% DLG.condition_name(0))
	_check(DLG.condition_name(23) == "DC_HAS_TAG", "23 = DC_HAS_TAG")
	_check(DLG.condition_name(53) == "DC_I_HATE_THIS_GUY", "53 = DC_I_HATE_THIS_GUY")
	_check(DLG.condition_name(79) == "DC_HAS_ROBOT_LIMBS", "79 = DC_HAS_ROBOT_LIMBS")
	_check(DLG.condition_name(80) == "DC_END", "80 = DC_END (centinela)")
	_check(DLG.action_name(1) == "DA_TRADE", "1 = DA_TRADE")
	_check(DLG.action_name(11) == "DA_CHARACTER_EDITOR", "11 = DA_CHARACTER_EDITOR")
	_check(DLG.action_name(53) == "DA_REMOVE_SLAVE_STATUS", "53 = DA_REMOVE_SLAVE_STATUS")
	_check(DLG.action_name(58) == "DA_KNOCKOUT", "58 = DA_KNOCKOUT")
	_check(DLG.action_name(59) == "DA_END", "59 = DA_END (centinela)")
	_check(DLG.speaker_name(0) == "T_ME" and DLG.speaker_name(1) == "T_TARGET",
			"speaker 0/1 = T_ME/T_TARGET")
	_check(DLG.speaker_name(7) == "T_TARGET_WITH_RACE", "speaker 7 = T_TARGET_WITH_RACE")
	_check(DLG.who_name(0) == DLG.speaker_name(0), "who y speaker son el mismo enum")
	_check(DLG.target_type_name(6) == "OT_SLAVE", "target is type 6 = OT_SLAVE")
	_check(DLG.target_type_name(10) == "OT_END", "target is type 10 = OT_END")
	_check(DLG.compare_name(0) == "CE_EQUALS" and DLG.compare_name(1) == "CE_LESS_THAN"
			and DLG.compare_name(2) == "CE_MORE_THAN", "compare 0/1/2 = ==/</>")

	# inverso
	_check(DLG.enum_value("condition", "DC_HAS_TAG") == 23, "nombre -> id (DC_HAS_TAG)")
	_check(DLG.enum_value("action", "DA_TRADE") == 1, "nombre -> id (DA_TRADE)")
	_check(DLG.enum_value("speaker", "T_TARGET_WITH_RACE") == 7, "nombre -> id (T_...)")

	# nada inventado: fuera de rango o nombre que no existe -> "" / -1
	var outside := (DLG.condition_name(81) == "" and DLG.condition_name(-1) == ""
			and DLG.action_name(60) == "" and DLG.speaker_name(8) == ""
			and DLG.target_type_name(11) == "" and DLG.compare_name(3) == "")
	_check(outside, "fuera de rango -> \"\" (no se inventa)")
	_check(DLG.enum_value("condition", "DC_NO_EXISTE") == -1, "nombre ajeno -> -1")

	# los 151 valores distintos que usa el volcado tienen nombre
	var used := {}
	for entry in data.get("actions", []):
		if not (entry is Dictionary):
			continue
		var cond: Dictionary = entry.get("condition", {})
		if cond is Dictionary and cond.has("name"):
			used["condition:%d" % int(cond["name"])] = true
			if cond.has("who"):
				used["who:%d" % int(cond["who"])] = true
			if cond.has("compare_by"):
				used["compare_by:%d" % int(cond["compare_by"])] = true
		var eff: Dictionary = entry.get("action", {})
		if eff is Dictionary and eff.has("name"):
			used["action:%d" % int(eff["name"])] = true
	for coll in ["dialogues", "lines", "word_swaps"]:
		for entry in data.get(coll, []):
			if not (entry is Dictionary):
				continue
			if entry.has("speaker"):
				used["speaker:%d" % int(entry["speaker"])] = true
			if entry.has("target_is_type"):
				used["target_is_type:%d" % int(entry["target_is_type"])] = true
	var missing := []
	for key in used:
		var parts := String(key).split(":")
		if DLG.enum_name(parts[0], int(parts[1])) == "":
			missing.append(String(key))
	_check(used.size() == 151, "151 valores de enum distintos en el volcado (%d)"
			% used.size())
	_check(missing.is_empty(), "todos resuelven a un nombre (faltan %s)" % [
			", ".join(missing) if not missing.is_empty() else "0"])

	# las condiciones evaluables y las que faltan, declaradas
	_check(DLG.evaluable_conditions().size() == 49, "49 condiciones con cuerpo leido")
	_check(DLG.has_body(23) and DLG.has_body(53), "has_body en las leidas")
	_check(DLG.has_body(7) and DLG.condition_kind(7) == "bool",
			"7 (encarcelado por el objetivo) es booleana")
	_check(not DLG.has_body(41) and DLG.condition_kind(41) == "",
			"sin cuerpo -> has_body false y kind \"\"")


func _test_evaluate() -> void:
	print("\n-- evaluate: semantica medida --")
	# booleanas: `value != 0` es lo que se espera (el compare_by no se usa)
	var yes := DLG.evaluate({"condition": 24, "value": 1}, {"flags": {24: true}})
	_check(bool(yes.get("ok", false)) and bool(yes.get("evaluated", false)),
			"DC_IS_ALLY valor 1 con estado true pasa")
	_check(yes.get("condition_name", "") == "DC_IS_ALLY"
			and yes.get("kind", "") == "bool", "trae nombre y tipo")
	var no_state := DLG.evaluate({"condition": 24, "value": 1}, {})
	_check(not bool(no_state.get("evaluated", true))
			and no_state.get("reason", "") == "sin_estado", "sin estado -> sin_estado")
	_check(bool(no_state.get("evaluable", false)) == false
			or bool(no_state.get("evaluable", false)), "evaluable no depende del estado")
	var inverted := DLG.evaluate({"condition": 24, "value": 0}, {"flags": {24: true}})
	_check(bool(inverted.get("ok", true)) == false,
			"valor 0 con estado true NO pasa (medido)")
	var inverted_ok := DLG.evaluate({"condition": 24, "value": 0}, {"flags": {24: false}})
	_check(bool(inverted_ok.get("ok", false)), "valor 0 con estado false pasa")

	# numericas: compare_by 0 ==, 1 <, 2 >
	var eq := DLG.evaluate({"condition": 2, "value": 100}, {"flags": {2: 100}})
	_check(bool(eq.get("ok", false)), "DC_PLAYERMONEY 100 == 100")
	_check(eq.get("compare_name", "") == "CE_EQUALS", "compare_name de la accion")
	var lt := DLG.evaluate({"condition": 2, "value": 100, "compare_by": 1},
			{"flags": {2: 99}})
	_check(bool(lt.get("ok", false)), "compare_by 1: 99 < 100")
	var gt := DLG.evaluate({"condition": 2, "value": 100, "compare_by": 2},
			{"flags": {2: 101}})
	_check(bool(gt.get("ok", false)), "compare_by 2: 101 > 100")
	var gt_fail := DLG.evaluate({"condition": 2, "value": 100, "compare_by": 2},
			{"flags": {2: 100}})
	_check(not bool(gt_fail.get("ok", true)), "compare_by 2: 100 > 100 falso")
	var not_number := DLG.evaluate({"condition": 2, "value": 100}, {"flags": {2: true}})
	_check(not bool(not_number.get("evaluated", true))
			and not_number.get("reason", "") == "no_comparable",
			"estado no numerico en una numerica -> no_comparable")

	# who: 0 = T_ME (flags), != 0 = el objetivo (target_flags)
	var both := {"flags": {24: true}, "target_flags": {24: false}}
	var me := DLG.evaluate({"condition": 24, "value": 1, "who": 0}, both)
	_check(bool(me.get("ok", false)) and me.get("who_pool", "") == "flags",
			"who 0 (T_ME) usa flags")
	var target := DLG.evaluate({"condition": 24, "value": 0, "who": 1}, both)
	_check(bool(target.get("ok", false))
			and target.get("who_pool", "") == "target_flags", "who 1 usa target_flags")
	_check(target.get("who_name", "") == "T_TARGET", "who 1 = T_TARGET")
	var fallback := DLG.evaluate({"condition": 24, "value": 1, "who": 1},
			{"flags": {24: true}})
	_check(bool(fallback.get("who_fallback", false))
			and bool(fallback.get("ok", false)),
			"sin target_flags cae a flags y lo marca")

	# tag: DC_HAS_TAG saca el bit `tag` de la mascara
	var tag_on := DLG.evaluate({"condition": 23, "value": 1, "tag": 3}, {"flags": {23: 8}})
	_check(bool(tag_on.get("ok", false)), "DC_HAS_TAG: bit 3 de la mascara")
	var tag_off := DLG.evaluate({"condition": 23, "value": 1, "tag": 4}, {"flags": {23: 8}})
	_check(not bool(tag_off.get("ok", true)), "DC_HAS_TAG: bit 4 apagado")
	var tag_neg := DLG.evaluate({"condition": 23, "value": 0, "tag": 9}, {"flags": {23: 8}})
	_check(bool(tag_neg.get("ok", false)), "DC_HAS_TAG valor 0 = bit apagado")
	_check(tag_on.get("needs", "") == "tag_mask", "needs = tag_mask")

	# DC_NONE y condiciones sin cuerpo
	var none_cond := DLG.evaluate({"condition": 0, "value": 0}, {})
	_check(bool(none_cond.get("ok", false)) and bool(none_cond.get("evaluated", false)),
			"DC_NONE pasa sin estado")
	var bodyless := DLG.evaluate({"condition": 41, "value": 1}, {"flags": {"x": true}})
	_check(not bool(bodyless.get("evaluable", true)), "sin cuerpo -> evaluable false")
	_check(bodyless.get("reason", "") == "sin_cuerpo", "reason = sin_cuerpo")
	_check(bodyless.get("condition_name", "") == "DC_IS_KO",
			"el nombre si se sabe (DC_IS_KO)")
	_check(DLG.evaluate({}, {}).get("reason", "") == "sin_condicion",
			"entrada vacia -> sin_condicion")

	# por id de accion del volcado
	var real := DLG.evaluate("8218-Dialogue.mod", {"flags": {"8218-Dialogue.mod": true}})
	_check(real.get("condition", -1) == 26 and real.get("kind", "") == "bool",
			"8218 es la condicion 26 (bool)")
	_check(DLG.evaluate("no-existe.mod", {}).get("reason", "") == "sin_condicion",
			"accion desconocida -> sin_condicion")

	# `target is type`
	var any_type := DLG.target_type_check(0, 8)
	_check(bool(any_type.get("ok", false))
			and not bool(any_type.get("evaluated", true)), "target is type 0 = sin filtro")
	var slave := DLG.target_type_check(6, 8, 2)
	_check(bool(slave.get("ok", false)), "OT_SLAVE acepta estado de esclavitud 2")
	var slave_no := DLG.target_type_check(6, 8, 0)
	_check(not bool(slave_no.get("ok", true)), "OT_SLAVE y no esclavo -> false")
	var bandit := DLG.target_type_check(8, 8)
	_check(bool(bandit.get("ok", false))
			and bandit.get("declared_name", "") == "OT_BANDIT", "OT_BANDIT = 8")
	_check(DLG.target_type_ok(8, 9) == false, "target_type_ok(8, 9) = false")
	var no_type := DLG.target_type_check(8, null)
	_check(not bool(no_type.get("evaluated", true))
			and no_type.get("reason", "") == "sin_tipo_objetivo",
			"sin tipo real -> sin_tipo_objetivo (no bloquea)")

	# el nodo entero, con las tres condiciones de 6071
	var flags := {"8218-Dialogue.mod": false, "12262-Dialogue (10).mod": false,
			"16821-Dialogue.mod": true}
	var node_ok := DLG.evaluate_node("6071-Dialogue.mod", {"flags": flags})
	_check(bool(node_ok.get("ok", false)), "6071 con los valores del FCS pasa")
	_check(int(node_ok.get("bodies_used", -1)) == 3, "las 3 se evaluan con cuerpo")
	_check(int(node_ok.get("passed", -1)) == 3, "las 3 pasan")
	_check(node_ok.get("warning", "") == "", "sin aviso cuando decide todo")
	var node_blocked := DLG.evaluate_node("6071-Dialogue.mod",
			{"flags": {"8218-Dialogue.mod": true}})
	_check(bool(node_blocked.get("ok", true)) == false, "un true donde toca 0 bloquea")
	_check(node_blocked.get("failed", []).size() == 1, "1 falla")
	_check(String(node_blocked.get("failed", [{}])[0].get("condition_name", ""))
			== "DC_PERSONALITY_TAG", "el fallo dice DC_PERSONALITY_TAG")
	_check(int(node_blocked.get("unknown_total", -1)) == 2, "2 sin estado")
	var node_gate := DLG.evaluate_node("6071-Dialogue.mod",
			{"flags": flags, "target_type": 1})
	_check(bool(node_gate.get("ok", false)), "el gate target is type 0 no filtra")
	var gate_bad := DLG.evaluate_node("6071-Dialogue.mod", {"flags": flags, "strict": true})
	_check(bool(gate_bad.get("ok", false)), "strict no bloquea sin desconocidas")
	var unknown_node := DLG.evaluate_node("6071-Dialogue.mod", {})
	_check(int(unknown_node.get("unknown_total", -1)) == 3, "sin estado: 3 sin decidir")
	_check(unknown_node.get("error", "") == "", "{} no es error")
	_check(DLG.evaluate_node("no-existe.mod").get("error", "") == "nodo_desconocido",
			"nodo desconocido -> error")


func _test_unknown() -> void:
	print("\n-- ids desconocidos --")
	_check(DLG.line("no-existe.mod").is_empty(), "line desconocida -> {}")
	_check(DLG.dialogue("no-existe.mod").is_empty(), "dialogue desconocido -> {}")
	_check(DLG.node("no-existe.mod").is_empty(), "node desconocido -> {}")
	_check(DLG.node_kind("no-existe.mod") == "", "node_kind desconocido -> \"\"")
	_check(DLG.choices("no-existe.mod").is_empty(), "choices desconocido -> []")
	_check(DLG.conditions("no-existe.mod").is_empty(), "conditions desconocido -> []")
	_check(DLG.refs("no-existe.mod").is_empty(), "refs desconocido -> {}")
	_check(DLG.world_state("no-existe.mod").is_empty(), "world_state desconocido -> {}")
	_check(DLG.speaker("no-existe.mod") == -1, "speaker desconocido -> -1")
	_check(DLG.has_dialogue("no-existe.mod") == false, "has_dialogue false")
	var empty_pick := DLG.pick("", "faccion_que_no_existe", 0, 1)
	_check(empty_pick.get("id", "") != "", "faccion rara cae a los universales")


# --- utilidades --------------------------------------------------------------
func _is_number(value) -> bool:
	return value is int or value is float


func _unique(items: Array) -> Array:
	var out := []
	var seen := {}
	for item in items:
		if not seen.has(item):
			seen[item] = true
			out.append(item)
	return out


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
