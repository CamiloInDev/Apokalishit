extends SceneTree
## Test headless del GUARDADO/CARGA de partida (suite 26, carril AR).
##
##   godot --headless --path game -s scripts/test_game_state.gd
##
## Se prueba el archivo JSON versionado de `game/scripts/game_state.gd`:
##   - ida/vuelta: arma (catalogo e INSTANCIA), armadura con calidad por slot e
##     inventario se conservan; los espejos `equipment`/`inventory` coinciden con
##     `player` y sin mundo no se escribe el bloque `world`
##   - version mala (futura, texto, ausente, 0) -> `{ok:false}` y el luchador NO
##     se toca (ni vida, ni sangre, ni equipo)
##   - JSON corrupto / archivo vacio / `null` / array / player no-objeto -> error
##     controlado, nunca una excepcion
##   - archivo ausente: `exists`, `load`, `metadata` y `clear` lo informan
##   - campos desconocidos (raiz, player, world) -> aviso en `warnings`, carga ok
##   - mundo: relaciones de faccion (rango -100..100) y `town_state`, con
##     descarte de lo malo y conservacion de lo bueno
##   - `metadata` resume sin aplicar; `clear` borra; `created` sobrevive a un
##     re-guardado y se refresca sobre un archivo corrupto
##   - doble ida/vuelta determinista y `load` sin luchador (solo lectura)
##
## Todas las rutas son `user://test_game_state_*` y se limpian al empezar y al
## terminar: la suite no toca `user://save.json`.

const GS := preload("res://scripts/game_state.gd")
const F := preload("res://scripts/fighter.gd")

const MAIN := "user://test_game_state_main.json"
const WORLD := "user://test_game_state_world.json"
const MESSY := "user://test_game_state_messy.json"
const RAW := "user://test_game_state_raw.json"
const SECOND := "user://test_game_state_second.json"
const MISSING := "user://test_game_state_missing.json"
const PATHS := [MAIN, WORLD, MESSY, RAW, SECOND, MISSING]

const INSTANCE_ID := "katana@ancient/refitted_blade"
const TOL := 1e-4

var failures := 0
var checks := 0
var presets: Array


func _initialize() -> void:
	print("== guardado y carga ==")
	presets = F.load_presets()
	if presets.is_empty():
		_fail("no cargan stat_presets.json")
		quit(1)
		return
	_cleanup()
	_check(GS.VERSION >= 1, "VERSION es un entero >= 1 (%d)" % GS.VERSION)
	_check(GS.MIN_VERSION <= GS.VERSION, "MIN_VERSION <= VERSION")
	_check(GS.DEFAULT_PATH.begins_with("user://") and GS.DEFAULT_PATH.ends_with(".json"),
			"la ruta por defecto es un .json dentro de user:// (%s)" % GS.DEFAULT_PATH)
	_check(not GS.exists(MISSING), "exists() false con archivo ausente")

	await process_frame
	_test_roundtrip()
	_test_world()
	_test_bad_version()
	_test_corrupt()
	_test_missing()
	_test_unknown_fields()
	_test_mirrors()
	_test_metadata_and_clear()
	_test_created()
	_test_double_roundtrip()
	_test_no_fighter()
	_cleanup()

	var leftovers := 0
	for path in PATHS:
		if GS.exists(String(path)):
			leftovers += 1
	_check(leftovers == 0, "la suite deja user:// limpio")
	if failures == 0:
		print("\n== GUARDADO OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS GUARDADO: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


# --- casos -------------------------------------------------------------------

func _test_roundtrip() -> void:
	print("\n-- ida/vuelta de personaje --")
	var f = _new_fighter("P1")
	f.equip_weapon_instance(INSTANCE_ID)
	f.equip_set(_demo_set())
	f.pick_up([{"id": "steel_bars", "qty": 3}, {"id": "bread", "qty": 2},
			{"id": INSTANCE_ID, "qty": 1}])
	var before := JSON.stringify(f.serialize())
	var hp_before: float = f.hp

	var res: Dictionary = GS.save(MAIN, f)
	_check(bool(res.get("ok", false)),
			"save() -> ok (%s)" % String(res.get("message", "")))
	_check(int(res.get("version", 0)) == GS.VERSION, "save() devuelve la version 1")
	_check(String(res.get("path", "")) == MAIN, "save() devuelve la ruta")
	_check(int(res.get("bytes", 0)) > 0, "save() informa bytes (%d)" % res.get("bytes", 0))
	_check((res.get("warnings", []) as Array).is_empty(), "sin avisos al guardar")
	_check(GS.exists(MAIN), "exists() true tras guardar")
	_check(JSON.stringify(f.serialize()) == before, "guardar NO muta al luchador")
	_check(is_equal_approx(f.hp, hp_before), "guardar NO toca la vida")

	var created := String(res.get("created", ""))
	_check(created.length() >= 19 and created.contains("T") and created.contains("-"),
			"created es una fecha ISO (%s)" % created)

	var root = _read_json(MAIN)
	_check(root is Dictionary, "el archivo guardado es un objeto JSON")
	if root is Dictionary:
		_check(int(root.get("version", 0)) == 1, "version en disco = 1")
		_check(String(root.get("created", "")) == created, "created en disco = el informado")
		_check(root.get("player") is Dictionary, "trae el bloque player")
		_check(root.get("equipment") is Dictionary, "trae el espejo equipment")
		_check(root.get("inventory") is Dictionary, "trae el espejo inventory")
		_check(not root.has("world"), "sin mundo NO se escribe el bloque world")
		var player: Dictionary = root.get("player", {})
		var equipment: Dictionary = root.get("equipment", {})
		_check(String(player.get("weapon_id", "")) == INSTANCE_ID,
				"player.weapon_id guarda la instancia")
		_check(String(equipment.get("weapon_id", "")) == INSTANCE_ID,
				"equipment.weapon_id refleja el arma")
		_check(String((player.get("armor_set", {}) as Dictionary).get("head", ""))
				== "armoured_hood@70", "player.armor_set conserva la calidad (head@70)")
		_check(int((equipment.get("armor_set", {}) as Dictionary).size()) == 5,
				"equipment.armor_set trae los 5 slots")
		_check(JSON.stringify(root.get("inventory", {}))
				== JSON.stringify(player.get("inventory", {})),
				"el espejo inventory coincide con player.inventory")

	# cargar en un luchador distinto, herido y con otro equipo
	var g = _new_fighter("P1", "")
	g.equip_default_set()
	g.take_hit({"total": 30.0, "cut": 30.0, "stun": 5.0}, "chest", 1.2)
	g.tick(2.0)
	var hp_hurt: float = g.hp
	var blood_hurt: float = g.blood
	var chest_hurt: float = float(g.part_damage.get("chest", 0.0))
	var stun_hurt: float = g.stun

	var loaded: Dictionary = GS.load(MAIN, g)
	_check(bool(loaded.get("ok", false)),
			"load() -> ok (%s)" % String(loaded.get("message", "")))
	_check(bool(loaded.get("applied", false)), "load() informa que se aplico")
	_check(bool(loaded.get("fighter_ok", false)), "load_state() del Fighter -> true")
	_check(int(loaded.get("version", 0)) == 1, "load() devuelve la version")
	_check((loaded.get("state", {}) as Dictionary).has("player"),
			"load() devuelve el estado crudo")
	_check((loaded.get("warnings", []) as Array).is_empty(), "sin avisos al cargar")
	_check(g.weapon_id == INSTANCE_ID, "el arma se restaura (%s)" % g.weapon_id)
	_check(g.weapon.has("grade"), "la instancia conserva la grada")
	_check(g.armor_set_text() == f.armor_set_text(),
			"el set de armadura queda igual (%s)" % g.armor_set_text())
	_check(g.inventory_count("steel_bars") == 3, "steel_bars 3")
	_check(g.inventory_count("bread") == 2, "bread 2")
	_check(g.inventory_count(INSTANCE_ID) == 1, "la instancia pendiente sigue en el inventario")
	_check(JSON.stringify(g.serialize()) == before,
			"serialize(load(save(f))) == serialize(f)")

	# el combate no viaja en el guardado
	_check(is_equal_approx(g.hp, hp_hurt), "load NO cambia la vida (%.1f)" % g.hp)
	_check(is_equal_approx(g.blood, blood_hurt), "load NO cambia la sangre (%.1f)" % g.blood)
	_check(absf(float(g.part_damage.get("chest", 0.0)) - chest_hurt) < TOL,
			"load NO toca el dano por parte")
	_check(absf(g.stun - stun_hurt) < TOL, "load NO toca el stun")
	_check(not g.is_ko(), "el herido sigue en pie tras cargar")


func _demo_set() -> Array:
	var out := []
	for id in F.DEFAULT_ARMOR_SET:
		out.append({"id": String(id), "quality": 70})
	return out


func _test_world() -> void:
	print("\n-- mundo: relaciones y estado de pueblo --")
	var f = _new_fighter("P1")
	var relations := {"holy_nation|shek_kingdom": -40, "shek_kingdom|holy_nation": -40}
	var towns := {"admag": {"conquistado": true, "guarnicion": 4}}
	var res: Dictionary = GS.save(WORLD, f, {
		"faction_relations": relations,
		"town_state": towns,
	})
	_check(bool(res.get("ok", false)), "save() con mundo -> ok")
	var root = _read_json(WORLD)
	var world: Dictionary = (root as Dictionary).get("world", {}) if root is Dictionary else {}
	_check(int((world.get("faction_relations", {}) as Dictionary).size()) == 2,
			"se guardan las 2 relaciones")
	_check(int((world.get("faction_relations", {}) as Dictionary)
			.get("holy_nation|shek_kingdom", 0)) == -40, "el valor -40 viaja entero")
	_check(bool(((world.get("town_state", {}) as Dictionary)
			.get("admag", {}) as Dictionary).get("conquistado", false)),
			"town_state conserva los campos del pueblo")

	var only: Dictionary = GS.load(WORLD)
	_check(bool(only.get("ok", false)), "load() sin luchador -> ok (solo lectura)")
	_check(not bool(only.get("applied", false)), "sin luchador no se aplica nada")
	var only_world: Dictionary = only.get("world", {})
	_check(_world_signature(only_world) == _world_signature(world),
			"el mundo vuelve igual (ida/vuelta)")
	_check((only.get("player", {}) as Dictionary).has("weapon_id"),
			"el bloque player tambien se lee sin luchador")

	var g = _new_fighter("P1")
	var with_fighter: Dictionary = GS.load(WORLD, g)
	_check(bool(with_fighter.get("ok", false)) and bool(with_fighter.get("applied", true)),
			"load() con luchador aplica el personaje")
	_check(_world_signature(with_fighter.get("world", {})) == _world_signature(world),
			"y devuelve el mismo mundo")

	# basura en el mundo: lo malo se descarta con aviso, no se pierde el guardado
	var messy: Dictionary = GS.save(MESSY, f, {
		"faction_relations": {"holy_nation|shek_kingdom": 300, "a|b": "mucho",
				"sin_separador": 5},
		"town_state": {"admag": 3},
		"eventos": [],
	})
	_check(bool(messy.get("ok", false)), "un mundo con basura se guarda igual")
	var warnings: Array = messy.get("warnings", [])
	_check(warnings.size() >= 4, "el guardado informa los descartes (%d avisos)" % warnings.size())
	var clean: Dictionary = messy.get("world", {})
	_check(int((clean.get("faction_relations", {}) as Dictionary).size()) == 1,
			"solo sobrevive la relacion con valor numerico")
	_check(int((clean.get("faction_relations", {}) as Dictionary)
			.get("holy_nation|shek_kingdom", 0)) == 100, "300 se recorta a 100")
	_check(not clean.has("town_state"), "un town_state que no es objeto no se escribe")
	var reread: Dictionary = GS.load(MESSY)
	_check(bool(reread.get("ok", false)), "el archivo limpio se puede releer")
	_check(JSON.stringify(reread.get("world", {})) == JSON.stringify(clean),
			"y devuelve el mundo ya filtrado")


func _test_bad_version() -> void:
	print("\n-- version mala --")
	var g = _new_fighter("P1")
	g.pick_up({"id": "bread", "qty": 2})
	g.take_hit({"total": 12.0, "cut": 12.0}, "left_arm", 1.0)
	var before := _snapshot(g)

	var cases := [
		{"label": "version futura (99)", "json": '{"version": 99, "player": {}}',
				"error": "version"},
		{"label": "version como texto", "json": '{"version": "1", "player": {}}',
				"error": "version"},
		{"label": "version 0", "json": '{"version": 0, "player": {}}', "error": "version"},
		{"label": "sin version", "json": '{"created": "x", "player": {}}',
				"error": "version"},
	]
	for entry in cases:
		_write_raw(RAW, String(entry["json"]))
		var res: Dictionary = GS.load(RAW, g)
		_check(not bool(res.get("ok", true)), "%s -> ok = false" % entry["label"])
		_check(String(res.get("error", "")) == String(entry["error"]),
				"%s -> error '%s' (%s)" % [entry["label"], entry["error"], res.get("error")])
		_check(String(res.get("message", "")) != "", "%s -> trae mensaje" % entry["label"])
		_check(_same_snapshot(g, before), "%s NO toca al luchador" % entry["label"])

	# una version entera escrita como float se acepta (JSON no distingue)
	_write_raw(RAW, '{"version": 1.0, "created": "x", "player": {"weapon_id": "katana",'
			+ ' "inventory": {"bread": 1}}}')
	var g2 = _new_fighter("P1", "")
	var ok_float: Dictionary = GS.load(RAW, g2)
	_check(bool(ok_float.get("ok", false)), "version 1.0 (float) se acepta")
	_check(g2.weapon_id == "katana", "y el estado se aplica")


func _test_corrupt() -> void:
	print("\n-- JSON corrupto --")
	var g = _new_fighter("P1")
	g.pick_up({"id": "water", "qty": 1})
	var before := _snapshot(g)

	var cases := [
		{"label": "texto que no es JSON", "json": "{ esto no es un guardado",
				"error": "json_invalido"},
		{"label": "archivo vacio", "json": "   \n", "error": "json_invalido"},
		{"label": "null", "json": "null", "error": "json_invalido"},
		{"label": "array en la raiz", "json": "[1, 2, 3]", "error": "estructura"},
		{"label": "player no-objeto sin espejos", "json": '{"version": 1, "player": "P1"}',
				"error": "estructura"},
		{"label": "JSON truncado", "json": '{"version": 1, "player": {', "error": "json_invalido"},
	]
	for entry in cases:
		_write_raw(RAW, String(entry["json"]))
		var res: Dictionary = GS.load(RAW, g)
		_check(not bool(res.get("ok", true)), "%s -> ok = false" % entry["label"])
		_check(String(res.get("error", "")) == String(entry["error"]),
				"%s -> error '%s' (%s)" % [entry["label"], entry["error"], res.get("error")])
		_check(not bool(res.get("applied", true)),
				"%s -> no se aplica nada al luchador" % entry["label"])
		_check(_same_snapshot(g, before), "%s NO toca al luchador" % entry["label"])

	var meta: Dictionary = GS.metadata(RAW)
	_check(not bool(meta.get("ok", true)), "metadata() de un guardado corrupto -> ok = false")
	_check(not String(meta.get("error", "")).is_empty(), "metadata() informa el error")
	_check(not bool(GS.load(RAW).get("ok", true)), "load() sin luchador tampoco revienta")


func _test_missing() -> void:
	print("\n-- archivo ausente --")
	_check(not GS.exists(MISSING), "exists() -> false")
	_check(not GS.clear(MISSING), "clear() de lo que no existe -> false")

	var g = _new_fighter("P1")
	g.pick_up({"id": "bread", "qty": 1})
	var before := _snapshot(g)
	var res: Dictionary = GS.load(MISSING, g)
	_check(not bool(res.get("ok", true)), "load() -> ok = false")
	_check(String(res.get("error", "")) == "no_existe",
			"error 'no_existe' (%s)" % res.get("error"))
	_check(_same_snapshot(g, before), "no toca al luchador")

	var meta: Dictionary = GS.metadata(MISSING)
	_check(not bool(meta.get("ok", true)), "metadata() -> ok = false")
	_check(String(meta.get("error", "")) == "no_existe", "metadata() -> 'no_existe'")
	_check(not bool(meta.get("exists", true)), "metadata() -> exists = false")

	var empty_path: Dictionary = GS.save("", g)
	_check(not bool(empty_path.get("ok", true)), "save() con ruta vacia -> ok = false")
	_check(String(empty_path.get("error", "")) == "ruta_vacia", "error 'ruta_vacia'")


func _test_unknown_fields() -> void:
	print("\n-- campos desconocidos --")
	_write_raw(RAW, '{"version": 1, "created": "2026-01-01T00:00:00",'
			+ ' "dlc": {"x": 1},'
			+ ' "player": {"version": 1, "label": "P1", "weapon_id": "katana",'
			+ '   "armor_set": {}, "inventory": {"bread": 2}, "cheat": true},'
			+ ' "equipment": {"weapon_id": "katana", "armor_set": {}, "ranura": "x"},'
			+ ' "world": {"eventos": [], "town_state": {}}}')
	var g = _new_fighter("P1", "")
	var res: Dictionary = GS.load(RAW, g)
	_check(bool(res.get("ok", false)), "un guardado con campos extra se carga")
	_check(bool(res.get("applied", false)), "y se aplica al luchador")
	_check(g.weapon_id == "katana", "lo conocido se aplica (katana)")
	_check(g.inventory_count("bread") == 2, "el inventario se aplica (bread 2)")
	_check(g.armor_by_slot.is_empty(), "armor_set vacio = sin armadura")

	var warnings: Array = res.get("warnings", [])
	_check(warnings.size() == 4, "un aviso por campo desconocido (%d)" % warnings.size())
	for key in ["dlc", "cheat", "ranura", "eventos"]:
		var found := false
		for line in warnings:
			if String(line).contains(String(key)):
				found = true
		_check(found, "el aviso menciona '%s'" % key)

	var known_bad := false
	for line in warnings:
		if String(line).contains("label") or String(line).contains("weapon_id"):
			known_bad = true
	_check(not known_bad, "los campos conocidos no generan aviso")


func _test_mirrors() -> void:
	print("\n-- espejos sin player y espejos que no coinciden --")
	# guardado escrito a mano, sin bloque player
	_write_raw(RAW, '{"version": 1, "created": "2026-01-01T00:00:00",'
			+ ' "equipment": {"weapon_id": "wakizashi", "armor_set": {"head": "armoured_hood@40"}},'
			+ ' "inventory": {"water": 2}}')
	var g = _new_fighter("P1", "")
	var res: Dictionary = GS.load(RAW, g)
	_check(bool(res.get("ok", false)), "sin player se carga desde los espejos")
	_check(bool(res.get("fighter_ok", false)), "y el Fighter acepta el estado")
	_check(g.weapon_id == "wakizashi", "arma reconstruida (wakizashi)")
	_check(int((g.armor_by_slot.get("head", {}) as Dictionary).get("level", -1)) == 40,
			"la calidad se reconstruye (head@40)")
	_check(g.inventory_count("water") == 2, "inventario reconstruido (water 2)")
	var aviso := false
	for line in res.get("warnings", []):
		if String(line).contains("reconstruye"):
			aviso = true
	_check(aviso, "y se avisa de la reconstruccion")

	# espejos que no coinciden: manda player
	_write_raw(RAW, '{"version": 1, "created": "2026-01-01T00:00:00",'
			+ ' "player": {"weapon_id": "katana", "armor_set": {}, "inventory": {"bread": 1}},'
			+ ' "equipment": {"weapon_id": "wakizashi", "armor_set": {"head": "armoured_hood@90"}},'
			+ ' "inventory": {"bread": 9}}')
	var h = _new_fighter("P1", "")
	var mismatch: Dictionary = GS.load(RAW, h)
	_check(bool(mismatch.get("ok", false)), "los espejos distintos no invalidan el guardado")
	_check(h.weapon_id == "katana", "manda player en el arma (katana)")
	_check(h.armor_by_slot.is_empty(), "manda player en el set (vacio)")
	_check(h.inventory_count("bread") == 1, "manda player en el inventario (bread 1)")
	var avisos := 0
	for line in mismatch.get("warnings", []):
		if String(line).contains("no coincide"):
			avisos += 1
	_check(avisos >= 3, "se avisa de las 3 discrepancias (%d)" % avisos)


func _test_metadata_and_clear() -> void:
	print("\n-- metadata y clear --")
	var f = _new_fighter("P1")
	f.equip_weapon_instance(INSTANCE_ID)
	f.equip_set(_demo_set())
	f.pick_up([{"id": "steel_bars", "qty": 3}, {"id": "bread", "qty": 2},
			{"id": "water", "qty": 1}])
	var saved: Dictionary = GS.save(MAIN, f, {"town_state": {"admag": {"x": 1}}})

	var meta: Dictionary = GS.metadata(MAIN)
	_check(bool(meta.get("ok", false)), "metadata() -> ok")
	_check(bool(meta.get("exists", false)), "metadata() -> exists")
	_check(int(meta.get("version", 0)) == 1, "metadata() -> version 1")
	_check(String(meta.get("created", "")) == String(saved.get("created", "")),
			"metadata() -> el mismo created que save()")
	_check(int(meta.get("bytes", 0)) > 0, "metadata() -> bytes > 0")
	_check(String(meta.get("player_label", "")) == "P1", "metadata() -> label P1")
	_check(String(meta.get("weapon_id", "")) == INSTANCE_ID, "metadata() -> el arma")
	_check(int(meta.get("armor_slots", 0)) == 5, "metadata() -> 5 slots de armadura")
	_check(int(meta.get("inventory_ids", 0)) == 3, "metadata() -> 3 ids en el inventario")
	_check(int(meta.get("inventory_units", 0)) == 6, "metadata() -> 6 unidades")
	_check(int(meta.get("towns", 0)) == 1, "metadata() -> 1 pueblo en town_state")
	_check(int(meta.get("faction_relations", 0)) == 0, "metadata() -> 0 relaciones")

	_check(GS.clear(MAIN), "clear() borra el guardado -> true")
	_check(not GS.exists(MAIN), "exists() -> false despues de clear")
	_check(not GS.clear(MAIN), "clear() otra vez -> false")
	var after: Dictionary = GS.load(MAIN)
	_check(not bool(after.get("ok", true)), "load() despues de clear -> ok = false")


func _test_created() -> void:
	print("\n-- created se conserva al re-guardar --")
	var f = _new_fighter("P1")
	_write_raw(RAW, '{"version": 1, "created": "1999-12-31T23:59:59", "player": {}}')
	var res: Dictionary = GS.save(RAW, f)
	_check(bool(res.get("ok", false)), "se puede guardar sobre un archivo valido")
	_check(String(res.get("created", "")) == "1999-12-31T23:59:59",
			"created se conserva (%s)" % res.get("created", ""))

	_write_raw(SECOND, "{ roto")
	var fresh: Dictionary = GS.save(SECOND, f)
	_check(bool(fresh.get("ok", false)), "se puede guardar sobre un archivo corrupto")
	_check(String(fresh.get("created", "")) != "1999-12-31T23:59:59",
			"sobre un corrupto se pone un created nuevo")
	_check(bool(GS.load(SECOND).get("ok", false)), "y el archivo queda legible")


func _test_double_roundtrip() -> void:
	print("\n-- doble ida/vuelta --")
	var f = _new_fighter("P1")
	f.equip_weapon_instance(INSTANCE_ID)
	f.equip_set(_demo_set())
	f.pick_up([{"id": "steel_bars", "qty": 2}, {"id": "wakizashi", "qty": 1}])
	var original := JSON.stringify(f.serialize())
	GS.save(MAIN, f)

	var g = _new_fighter("P1", "")
	GS.load(MAIN, g)
	var second: Dictionary = GS.save(SECOND, g)
	_check(bool(second.get("ok", false)), "se puede guardar lo cargado")
	var root_a = _read_json(MAIN)
	var root_b = _read_json(SECOND)
	_check(JSON.stringify((root_a as Dictionary).get("player", {}))
			== JSON.stringify((root_b as Dictionary).get("player", {})),
			"player estable tras dos pasadas")
	_check(JSON.stringify((root_a as Dictionary).get("equipment", {}))
			== JSON.stringify((root_b as Dictionary).get("equipment", {})),
			"equipment estable tras dos pasadas")

	var h = _new_fighter("P1", "")
	var third: Dictionary = GS.load(SECOND, h)
	_check(bool(third.get("ok", false)), "el segundo guardado carga")
	_check(JSON.stringify(h.serialize()) == original,
			"serialize final == el del principio")


func _test_no_fighter() -> void:
	print("\n-- sin luchador --")
	var res: Dictionary = GS.save(RAW, null)
	_check(not bool(res.get("ok", true)), "save(null) -> ok = false")
	_check(String(res.get("error", "")) == "sin_luchador", "error 'sin_luchador'")

	var bad: Dictionary = GS.load(WORLD, "no soy un Fighter")
	_check(not bool(bad.get("ok", true)), "load() con un objeto que no es Fighter -> ok = false")
	_check(String(bad.get("error", "")) == "sin_luchador", "error 'sin_luchador'")


# --- utilidades ---------------------------------------------------------------

func _new_fighter(label := "P1", weapon := "katana"):
	return F.new(label, weapon, "", F.preset_values("ninja_40", presets),
			F.PROVISIONAL_MAX_HP, 101)


func _write_raw(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_fail("no se pudo escribir " + path)
		return
	file.store_string(text)
	file.close()


func _read_json(path: String):
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed


## Firma del mundo que no depende de si el JSON devolvio 40 o 40.0.
func _world_signature(world) -> String:
	if not (world is Dictionary):
		return "<no es Dictionary>"
	var bits := []
	var relations = world.get("faction_relations", {})
	var rel_bits := []
	if relations is Dictionary:
		var rel_keys: Array = (relations as Dictionary).keys()
		rel_keys.sort()
		for key in rel_keys:
			rel_bits.append("%s=%d" % [String(key), int(relations[key])])
	bits.append("rel[%s]" % ",".join(rel_bits))
	var towns = world.get("town_state", {})
	var town_bits := []
	if towns is Dictionary:
		var town_ids: Array = (towns as Dictionary).keys()
		town_ids.sort()
		for town_id in town_ids:
			town_bits.append("%s=%s" % [String(town_id), JSON.stringify(towns[town_id])])
	bits.append("towns[%s]" % ",".join(town_bits))
	return " ".join(bits)


## Foto del estado que un guardado NO debe tocar (vida, sangre, heridas y equipo).
func _snapshot(f) -> Dictionary:
	return {
		"hp": f.hp,
		"blood": f.blood,
		"parts": JSON.stringify(f.part_damage),
		"stun": f.stun,
		"weapon": f.weapon_id,
		"armor": f.armor_set_text(),
		"inventory": JSON.stringify(f.inventory),
	}


func _same_snapshot(f, snapshot: Dictionary) -> bool:
	var now := _snapshot(f)
	return is_equal_approx(float(now["hp"]), float(snapshot["hp"])) \
			and is_equal_approx(float(now["blood"]), float(snapshot["blood"])) \
			and String(now["parts"]) == String(snapshot["parts"]) \
			and is_equal_approx(float(now["stun"]), float(snapshot["stun"])) \
			and String(now["weapon"]) == String(snapshot["weapon"]) \
			and String(now["armor"]) == String(snapshot["armor"]) \
			and String(now["inventory"]) == String(snapshot["inventory"])


func _cleanup() -> void:
	for path in PATHS:
		var p := String(path)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
	print("  [XX] " + label)
	failures += 1
