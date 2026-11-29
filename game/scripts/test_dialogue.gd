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
