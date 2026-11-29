extends SceneTree
## Test headless del GUARDADO/CARGA de partida (suite 26, carril AR).
##
##   godot --headless --path game -s scripts/test_game_state.gd
##
## Se prueba el archivo JSON versionado de `game/scripts/game_state.gd`:
##   - ida/vuelta: arma (catalogo e INSTANCIA), armadura con calidad por slot e
##     inventario se conservan; los espejos `equipment`/`inventory` coinciden con
##     `player`; sin mundo no se escribe el bloque `world`
##   - **condicion v2**: vida por parte, partes amputadas, `hp`, `max_hp`, sangre,
##     sangrado en curso, stun, tambaleo y KO (por sangre y por stun) vuelven
##     exactos; cargar sobre un luchador herido pisa su condicion con la guardada
##   - **migracion v1**: un archivo v1 (sin `player.combat`) carga el personaje y
##     deja al luchador SANO, con `migrated`, `migrated_from = 1` y el aviso
##     `migrado_v1`
##   - **combat mal formado en v2**: error `combate` y el luchador NO se toca (ni
##     equipo, ni vida, ni sangre); un `hp` incoherente con las partes se avisa y
##     se recalcula (la suma manda)
##   - version mala (futura, texto, ausente, 0) -> `{ok:false}` y el luchador NO
##     se toca
##   - JSON corrupto / archivo vacio / `null` / array / player no-objeto -> error
##     controlado, nunca una excepcion
##   - archivo ausente: `exists`, `load`, `metadata` y `clear` lo informan
##   - campos desconocidos (raiz, player, equipment, combat, world) -> aviso en
##     `warnings`, carga ok
##   - mundo: relaciones de faccion (rango -100..100) y `town_state`, con
##     descarte de lo malo y conservacion de lo bueno
##   - `metadata` resume (hp, max_hp, sangre, partes, KO) sin aplicar; `clear`
##     borra; `created` sobrevive a un re-guardado y se refresca sobre un corrupto
##   - doble ida/vuelta determinista y `load` sin luchador (solo lectura)
##   - `Fighter.load_combat` directo: valida entero antes de tocar nada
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
	_check(GS.VERSION == 2, "VERSION = 2 (combate en `player.combat`)")
	_check(GS.MIN_VERSION == 1, "MIN_VERSION = 1 (se puede leer y migrar la v1)")
	_check(GS.VERSION > GS.MIN_VERSION, "hay al menos una version migrable")
	_check(GS.COMBAT_VERSION == F.COMBAT_STATE_VERSION,
			"la version del bloque combat coincide con Fighter (%d)" % F.COMBAT_STATE_VERSION)
	_check(GS.BODY_PARTS == F.PARTS, "BODY_PARTS del guardado == Fighter.PARTS (%d partes)"
			% F.PARTS.size())
	_check(GS.PART_HP_FRACTION == F.PART_HP_FRACTION,
			"PART_HP_FRACTION replicado == el del motor")
	_check(GS.DEFAULT_PATH.begins_with("user://") and GS.DEFAULT_PATH.ends_with(".json"),
			"la ruta por defecto es un .json dentro de user:// (%s)" % GS.DEFAULT_PATH)
	_check(not GS.exists(MISSING), "exists() false con archivo ausente")

	await process_frame
	_test_roundtrip()
	_test_combat_roundtrip()
	_test_combat_blood_ko()
	_test_combat_max_hp()
	_test_v1_migration()
	_test_combat_malformed()
	_test_load_combat_direct()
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
	_check(int(res.get("version", 0)) == GS.VERSION, "save() devuelve la version 2")
	_check((res.get("combat", {}) as Dictionary).has("part_damage"),
			"save() devuelve el bloque combat")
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
		_check(int(root.get("version", 0)) == 2, "version en disco = 2")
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
		var combat_block: Dictionary = player.get("combat", {})
		_check(int(combat_block.get("version", 0)) == GS.COMBAT_VERSION,
				"player.combat lleva su version")
		_check(int((combat_block.get("part_damage", {}) as Dictionary).size()) == 7,
				"player.combat trae las 7 partes")
		_check(is_equal_approx(float(combat_block.get("max_hp", 0.0)), f.max_hp),
				"player.combat.max_hp = el del luchador")

	# cargar en un luchador distinto, herido y con otro equipo
	var g = _new_fighter("P1", "")
	g.equip_default_set()
	g.take_hit({"total": 30.0, "cut": 30.0, "stun": 5.0}, "chest", 1.2)
	g.tick(2.0)
	_check(g.hp < g.max_hp, "el destino arranca herido (%.1f)" % g.hp)

	var loaded: Dictionary = GS.load(MAIN, g)
	_check(bool(loaded.get("ok", false)),
			"load() -> ok (%s)" % String(loaded.get("message", "")))
	_check(bool(loaded.get("applied", false)), "load() informa que se aplico")
	_check(bool(loaded.get("fighter_ok", false)), "load_state() del Fighter -> true")
	_check(bool(loaded.get("combat_ok", false)), "load_combat() del Fighter -> true")
	_check(not bool(loaded.get("migrated", true)), "un archivo v2 no se migra")
	_check(int(loaded.get("version", 0)) == 2, "load() devuelve la version")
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

	# la condicion guardada (sana) pisa la del destino
	_check(is_equal_approx(g.hp, f.hp), "load RESTAURA la vida guardada (%.1f)" % g.hp)
	_check(is_equal_approx(g.hp, g.max_hp), "el guardado sano deja la vida llena")
	_check(is_equal_approx(g.blood, f.blood), "load RESTAURA la sangre guardada (%.1f)" % g.blood)
	_check(absf(float(g.part_damage.get("chest", 0.0))) < TOL,
			"load limpia el dano por parte (la herida no viajaba)")
	_check(absf(g.stun) < TOL, "load restaura el stun guardado (0)")
	_check(not g.is_ko(), "el destino ya no esta KO")
	_check(JSON.stringify(g.serialize_combat()) == JSON.stringify(f.serialize_combat()),
			"serialize_combat(load(save(f))) == serialize_combat(f)")


func _demo_set() -> Array:
	var out := []
	for id in F.DEFAULT_ARMOR_SET:
		out.append({"id": String(id), "quality": 70})
	return out


# --- condicion de la partida (v2) -------------------------------------------

func _test_combat_roundtrip() -> void:
	print("\n-- ida/vuelta de la condicion (combate v2) --")
	var f = _new_fighter("P1")
	f.equip_set(_demo_set())
	f.pick_up({"id": "steel_bars", "qty": 2})
	# heridas REALES por la API: brazo amputado, pecho y estomago danados
	f.take_hit({"total": 20.0, "cut": 20.0}, "right_arm", 1.2)
	f.take_hit({"total": 12.0, "cut": 12.0}, "chest", 1.0)
	f.take_hit({"total": 9.0, "cut": 9.0}, "stomach", 0.3)
	f.tick(3.0)
	# escalares que el motor mueve en partida (no hay setter publico)
	f.stun = 7.5
	f.ko_buildup = 13.0
	f.stagger_timer = 0.35
	f.ko_by_stun = true
	_check(f.is_severed("right_arm"), "la fixture amputa el brazo derecho")
	_check(f.blood < f.blood_max(), "la fixture ha perdido sangre (%.1f)" % f.blood)
	_check(f.bleed_rate > 0.0, "la fixture sigue sangrando (%.2f/s)" % f.bleed_rate)
	var before: Dictionary = f.serialize_combat()

	var res: Dictionary = GS.save(MAIN, f)
	_check(bool(res.get("ok", false)), "save() de un herido -> ok")
	var root = _read_json(MAIN)
	var combat_block: Dictionary = {}
	if root is Dictionary:
		combat_block = ((root as Dictionary).get("player", {}) as Dictionary).get("combat", {})
	_check(bool(combat_block.get("ko_by_stun", false)), "el KO por stun viaja al archivo")
	_check(bool((combat_block.get("part_severed", {}) as Dictionary)
			.get("right_arm", false)), "la parte amputada viaja al archivo")

	var g = _new_fighter("P1", "")
	g.equip_default_set()
	var loaded: Dictionary = GS.load(MAIN, g)
	_check(bool(loaded.get("ok", false)), "load() -> ok")
	_check(bool(loaded.get("combat_ok", false)), "load_combat() -> true")
	_check(not bool(loaded.get("migrated", true)), "no se migra nada")
	_check(JSON.stringify(g.serialize_combat()) == JSON.stringify(before),
			"la condicion vuelve identica (serialize_combat)")
	_check(g.is_severed("right_arm"), "la amputacion se restaura")
	_check(absf(float(g.part_damage.get("chest", 0.0)) - 12.0) < TOL, "dano del pecho 12")
	_check(absf(float(g.part_damage.get("stomach", 0.0)) - 9.0) < TOL, "dano del estomago 9")
	_check(absf(float(g.part_damage.get("right_arm", 0.0)) - 20.0) < TOL, "dano del brazo 20")
	_check(not g.is_usable("right_arm"), "el brazo amputado no es usable")
	_check(is_equal_approx(g.hp, f.hp) and g.hp < g.max_hp,
			"vida total restaurada (%.1f)" % g.hp)
	_check(is_equal_approx(g.blood, f.blood), "sangre restaurada (%.1f)" % g.blood)
	_check(is_equal_approx(g.blood_loss_accum, f.blood_loss_accum),
			"perdida acumulada restaurada (%.1f)" % g.blood_loss_accum)
	_check(absf(g.stun - 7.5) < TOL, "stun restaurado (%.1f)" % g.stun)
	_check(absf(g.ko_buildup - 13.0) < TOL, "ko_buildup restaurado (%.1f)" % g.ko_buildup)
	_check(absf(g.stagger_timer - 0.35) < TOL,
			"stagger_timer restaurado (%.2f)" % g.stagger_timer)
	_check(g.ko_by_stun and g.is_ko(), "el KO por stun se restaura")
	_check(is_equal_approx(g.wound_bleed_mult, 1.2),
			"el arma de la herida abierta se restaura (%.1f)" % g.wound_bleed_mult)
	_check(is_equal_approx(g.bleed_rate, f.bleed_rate) and g.bleed_rate > 0.0,
			"el sangrado en curso se restaura (%.2f/s)" % g.bleed_rate)
	_check(f.blood_ko_timer <= 0.0 and g.blood_ko_timer <= 0.0,
			"sin KO por sangre en la fixture")
	_check(g.weapon_id == "katana" and g.inventory_count("steel_bars") == 2,
			"equipo e inventario tambien se restauran")
	_check(g.last_damage.is_empty(), "last_damage no viaja en el guardado")

	var meta: Dictionary = GS.metadata(MAIN)
	_check(is_equal_approx(float(meta.get("hp", 0.0)), f.hp), "metadata.hp")
	_check(is_equal_approx(float(meta.get("max_hp", 0.0)), f.max_hp), "metadata.max_hp")
	_check(is_equal_approx(float(meta.get("blood", 0.0)), f.blood), "metadata.blood")
	_check(int(meta.get("parts_damaged", 0)) == 3, "metadata cuenta 3 partes danadas")
	_check(int(meta.get("parts_severed", 0)) == 1, "metadata cuenta 1 amputada")
	_check(bool(meta.get("ko", false)), "metadata marca KO (por stun)")
	_check(not bool(meta.get("migrated", true)), "metadata: v2 no migrado")


func _test_combat_blood_ko() -> void:
	print("\n-- KO por sangre y reloj de 75 s --")
	var f = _new_fighter("P1")
	f.blood = -30.0
	f.blood_ko_timer = 61.5
	f.ko_by_blood = true
	f.blood_loss_accum = 180.0
	f.wound_bleed_mult = 1.2
	f.part_damage["left_leg"] = float(f.part_max["left_leg"])
	f.hp = f.max_hp - f.part_damage["left_leg"]
	f.bleed_rate = f.compute_bleed_rate()
	_check(f.is_ko(), "la fixture esta KO por sangre")
	_check(f.bleed_rate > 0.0, "y sigue sangrando (%.2f/s)" % f.bleed_rate)

	_check(bool(GS.save(MAIN, f).get("ok", false)), "save() con KO por sangre -> ok")
	var g = _new_fighter("P1", "")
	g.pick_up({"id": "bread", "qty": 1})
	var res: Dictionary = GS.load(MAIN, g)
	_check(bool(res.get("ok", false)), "load() -> ok")
	_check(g.ko_by_blood, "ko_by_blood se restaura")
	_check(is_equal_approx(g.blood, -30.0), "la sangre negativa se restaura (%.1f)" % g.blood)
	_check(is_equal_approx(g.blood_ko_timer, 61.5),
			"el reloj del KO se restaura (%.1f s)" % g.blood_ko_timer)
	_check(is_equal_approx(g.blood_loss_accum, 180.0), "la perdida acumulada se restaura")
	_check(g.is_ko() and not g.is_dead(), "KO por sangre, no muerte")
	_check(is_equal_approx(g.wound_bleed_mult, 1.2), "el sangrado sigue abierto")
	_check(is_equal_approx(g.bleed_rate, f.bleed_rate) and g.bleed_rate > 0.0,
			"la tasa de sangrado se recalcula igual (%.2f/s)" % g.bleed_rate)
	_check(g.inventory_count("bread") == 0, "el inventario viene del guardado (sin bread)")
	var meta: Dictionary = GS.metadata(MAIN)
	_check(bool(meta.get("ko", false)), "metadata marca KO por sangre")
	_check(float(meta.get("blood", 0.0)) < 0.0, "metadata.blood negativo")
	_check(float(meta.get("hp", 0.0)) > 0.0, "metadata.hp: el KO por sangre no vacia la vida")


func _test_combat_max_hp() -> void:
	print("\n-- max_hp del guardado manda --")
	var small = F.new("P1", "katana", "", F.preset_values("ninja_40", presets), 120.0, 9)
	small.take_hit({"total": 24.0, "cut": 24.0}, "chest", 1.0)
	_check(is_equal_approx(small.max_hp, 120.0), "la fixture tiene 120 de vida")
	_check(bool(GS.save(MAIN, small).get("ok", false)), "save() con max_hp 120 -> ok")

	var g = _new_fighter("P1")   # 150 por defecto
	_check(is_equal_approx(g.max_hp, 150.0), "el destino empieza con 150")
	var res: Dictionary = GS.load(MAIN, g)
	_check(bool(res.get("ok", false)), "load() -> ok")
	_check(is_equal_approx(g.max_hp, 120.0), "max_hp se restaura (%.1f)" % g.max_hp)
	_check(is_equal_approx(float(g.part_max.get("head", 0.0)), 14.4),
			"part_max se rehace con la fraccion del motor (head 14.4)")
	_check(is_equal_approx(float(g.part_max.get("chest", 0.0)), 30.0),
			"part_max del pecho 30 (0.25 x 120)")
	_check(is_equal_approx(g.hp, 96.0), "hp = 120 - 24 = 96 (%.1f)" % g.hp)
	_check(absf(g.part_fraction("chest") - 0.8) < TOL, "la fraccion de la parte no cambia (0.8)")


func _test_v1_migration() -> void:
	print("\n-- migracion de v1 (sin combate) --")
	_write_raw(RAW, JSON.stringify({
		"version": 1,
		"created": "2026-01-01T00:00:00",
		"player": {
			"version": 1, "label": "P1", "weapon_id": "wakizashi",
			"armor_id": "", "armor_set": {"head": "armoured_hood@40"},
			"inventory": {"water": 2},
		},
	}))
	var only: Dictionary = GS.load(RAW)
	_check(bool(only.get("ok", false)), "v1 se lee sin luchador")
	_check(bool(only.get("migrated", false)), "v1 -> migrated = true")
	_check(int(only.get("migrated_from", 0)) == 1, "migrated_from = 1")
	_check((only.get("combat", {}) as Dictionary).is_empty(), "v1 no trae bloque combat")
	var text := " | ".join(only.get("warnings", []))
	_check(text.contains("migrado_v1"), "el aviso dice migrado_v1")

	var g = _new_fighter("P1")
	g.pick_up({"id": "bread", "qty": 1})
	g.take_hit({"total": 40.0, "cut": 40.0}, "chest", 1.0)
	g.stun = 9.0
	g.ko_by_stun = true
	g.blood = 100.0
	g.part_severed["left_leg"] = true
	g.wound_bleed_mult = 1.2
	_check(g.is_ko() and g.hp < g.max_hp, "el destino llega herido y KO")

	var res: Dictionary = GS.load(RAW, g)
	_check(bool(res.get("ok", false)), "v1 se carga con luchador")
	_check(bool(res.get("applied", false)), "applied = true")
	_check(bool(res.get("migrated", false)), "load() informa la migracion")
	_check(bool(res.get("combat_ok", true)), "sin combate no hay nada que aplicar")
	_check(g.weapon_id == "wakizashi", "el arma del v1 se aplica (%s)" % g.weapon_id)
	_check(int((g.armor_by_slot.get("head", {}) as Dictionary).get("level", -1)) == 40,
			"la armadura con calidad del v1 se aplica")
	_check(g.inventory_count("water") == 2, "el inventario del v1 se aplica")
	_check(g.inventory_count("bread") == 0, "el inventario del destino se reemplaza")
	_check(is_equal_approx(g.hp, g.max_hp), "el luchador queda SANO (vida llena)")
	_check(is_equal_approx(g.blood, g.blood_max()), "sangre llena")
	_check(absf(float(g.part_damage.get("chest", 0.0))) < TOL, "sin dano por parte")
	_check(not g.is_severed("left_leg"), "sin amputaciones")
	_check(absf(g.stun) < TOL, "stun a 0")
	_check(not g.ko_by_stun and not g.ko_by_blood, "sin KO")
	_check(is_zero_approx(g.blood_ko_timer) and is_zero_approx(g.wound_bleed_mult),
			"sin reloj de KO ni herida abierta")
	_check(not g.is_ko(), "el migrado esta en pie")
	_check(JSON.stringify(g.serialize_combat()) == JSON.stringify(_new_fighter("P1").serialize_combat()),
			"la condicion migrada es la de un luchador recien creado")

	var meta: Dictionary = GS.metadata(RAW)
	_check(bool(meta.get("ok", false)) and bool(meta.get("migrated", false)),
			"metadata informa migrated")
	_check(is_zero_approx(float(meta.get("hp", 0.0))), "metadata sin condicion: hp 0")
	_check(not bool(meta.get("ko", false)), "metadata sin condicion: ko false")


func _test_combat_malformed() -> void:
	print("\n-- combat mal formado en v2: no toca al luchador --")
	var f = _new_fighter("P1")
	f.take_hit({"total": 15.0, "cut": 15.0}, "chest", 1.0)
	var good: Dictionary = f.serialize_combat()

	var target = _new_fighter("P1", "")
	target.equip_default_set()
	target.pick_up({"id": "bread", "qty": 2})
	target.take_hit({"total": 25.0, "cut": 25.0}, "left_arm", 1.0)
	target.stun = 4.0
	target.ko_by_stun = true
	target.blood = 111.0
	var before := _snapshot(target)

	var cases: Array = []
	var case_dummy: Dictionary = good.duplicate(true)
	case_dummy.erase("hp")
	cases.append({"label": "sin hp", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	case_dummy["hp"] = "mucho"
	cases.append({"label": "hp texto", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	case_dummy["max_hp"] = 0
	cases.append({"label": "max_hp 0", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	(case_dummy["part_damage"] as Dictionary)["chest"] = -1.0
	cases.append({"label": "parte negativa", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	(case_dummy["part_damage"] as Dictionary).erase("chest")
	cases.append({"label": "parte ausente", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	(case_dummy["part_severed"] as Dictionary)["head"] = 1
	cases.append({"label": "severed no bool", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	case_dummy.erase("ko_by_blood")
	cases.append({"label": "sin ko_by_blood", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	case_dummy["ko_by_blood"] = "true"
	cases.append({"label": "ko_by_blood texto", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	case_dummy["version"] = 2
	cases.append({"label": "combat de version 2", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	case_dummy["version"] = 1.5
	cases.append({"label": "combat de version fraccionaria", "combat": case_dummy})
	case_dummy = good.duplicate(true)
	case_dummy["race_id"] = 5
	cases.append({"label": "race_id no texto", "combat": case_dummy})

	for entry in cases:
		_write_v2(RAW, f, entry["combat"])
		var res: Dictionary = GS.load(RAW, target)
		_check(not bool(res.get("ok", true)), "%s -> ok = false" % entry["label"])
		_check(String(res.get("error", "")) == "combate",
				"%s -> error 'combate' (%s)" % [entry["label"], res.get("error")])
		_check(not bool(res.get("applied", true)),
				"%s -> no se aplica nada" % entry["label"])
		_check(_same_snapshot(target, before), "%s NO toca al luchador" % entry["label"])

	# v2 sin bloque combat tampoco es valido
	var root := _v2_root(f, good)
	(root["player"] as Dictionary).erase("combat")
	_write_raw(RAW, JSON.stringify(root))
	var missing: Dictionary = GS.load(RAW, target)
	_check(not bool(missing.get("ok", true)), "v2 sin combat -> ok = false")
	_check(String(missing.get("error", "")) == "combate", "v2 sin combat -> error 'combate'")
	_check(_same_snapshot(target, before), "v2 sin combat NO toca al luchador")

	# combat que no es objeto
	_write_v2(RAW, f, "no soy un objeto")
	var string_block: Dictionary = GS.load(RAW, target)
	_check(not bool(string_block.get("ok", true)), "combat texto -> ok = false")
	_check(String(string_block.get("error", "")) == "combate", "combat texto -> 'combate'")
	_check(_same_snapshot(target, before), "combat texto NO toca al luchador")

	var meta: Dictionary = GS.metadata(RAW)
	_check(not bool(meta.get("ok", true)) and String(meta.get("error", "")) == "combate",
			"metadata de un combat mal formado -> error 'combate'")

	# hp incoherente con las partes: se avisa y se recalcula (no invalida)
	_write_v2(RAW, f, _with_hp(good, 149.0))
	var g2 = _new_fighter("P1", "")
	var mixed: Dictionary = GS.load(RAW, g2)
	_check(bool(mixed.get("ok", false)), "hp incoherente se acepta (estructura valida)")
	var warned := false
	for line in mixed.get("warnings", []):
		if String(line).contains("no coincide con las partes"):
			warned = true
	_check(warned, "y se avisa de que se recalcula")
	_check(is_equal_approx(g2.hp, f.max_hp - 15.0),
			"manda la suma de las partes (%.1f)" % g2.hp)


func _test_load_combat_direct() -> void:
	print("\n-- Fighter.load_combat directo --")
	var f = _new_fighter("P1")
	f.take_hit({"total": 10.0, "cut": 10.0}, "chest", 1.0)
	var good: Dictionary = f.serialize_combat()

	var target = _new_fighter("P2")
	var before := _snapshot(target)
	_check(not target.load_combat(null), "load_combat(null) -> false")
	_check(not target.load_combat("x"), "load_combat(texto) -> false")
	_check(not target.load_combat({}), "load_combat({}) -> false")
	_check(not target.load_combat(good.duplicate(true).merged({"hp": "x"}, true)),
			"load_combat con hp malo -> false")
	_check(_same_snapshot(target, before), "los fallos no tocan nada")

	_check(target.load_combat(good.duplicate(true)), "load_combat(good) -> true")
	_check(is_equal_approx(target.hp, f.hp), "aplica la vida (%.1f)" % target.hp)
	_check(absf(float(target.part_damage.get("chest", 0.0)) - 10.0) < TOL,
			"aplica el dano por parte")

	# serialize_combat devuelve copia
	var copy: Dictionary = target.serialize_combat()
	copy["stun"] = 99.0
	(copy["part_damage"] as Dictionary)["chest"] = 99.0
	(copy["part_severed"] as Dictionary)["head"] = true
	_check(absf(target.stun) < TOL, "mutar el dict no toca el stun del luchador")
	_check(absf(float(target.part_damage.get("chest", 0.0)) - 10.0) < TOL,
			"mutar el dict no toca el dano del luchador")
	_check(not target.is_severed("head"), "mutar el dict no amputa nada")
	_check(target.serialize_combat().has("blood") and target.serialize_combat().has("hp"),
			"serialize_combat trae blood y hp")

	# raza desconocida: false, se conserva la raza, el resto se aplica
	var weird: Dictionary = good.duplicate(true)
	weird["race_id"] = "no_existe"
	var h = _new_fighter("P3")
	var ok_weird: bool = h.load_combat(weird)
	_check(not ok_weird, "raza desconocida -> false")
	_check(h.race_id == "human", "se conserva la raza del luchador (%s)" % h.race_id)
	_check(is_equal_approx(h.hp, f.hp), "el resto de la condicion SI se aplica")
	_check(absf(float(h.part_damage.get("chest", 0.0)) - 10.0) < TOL,
			"y el dano tambien")

	# campos y partes extra: no rompen
	var extra: Dictionary = good.duplicate(true)
	extra["futuro"] = 1
	(extra["part_damage"] as Dictionary)["cola"] = 3.0
	(extra["part_severed"] as Dictionary)["cola"] = true
	_check(_new_fighter("P4").load_combat(extra), "campos/partes extra no rompen")

	# negativos: false y se recorta a 0
	var negative: Dictionary = good.duplicate(true)
	negative["bleed_rate"] = -5.0
	negative["stun"] = -2.0
	var n = _new_fighter("P5")
	_check(not n.load_combat(negative), "negativos en escalares -> false")
	_check(is_zero_approx(n.stun), "el stun negativo se recorta a 0")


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
		{"label": "version fraccionaria", "json": '{"version": 1.5, "player": {}}',
				"error": "version"},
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
	var f = _new_fighter("P1")
	f.pick_up({"id": "bread", "qty": 2})
	var combat: Dictionary = f.serialize_combat()
	combat["futuro"] = 1
	var root := _v2_root(f, combat)
	(root["player"] as Dictionary)["cheat"] = true
	(root["equipment"] as Dictionary)["ranura"] = "x"
	root["dlc"] = {"x": 1}
	root["world"] = {"eventos": []}
	_write_raw(RAW, JSON.stringify(root))

	var g = _new_fighter("P1", "")
	var res: Dictionary = GS.load(RAW, g)
	_check(bool(res.get("ok", false)), "un guardado con campos extra se carga")
	_check(bool(res.get("applied", false)), "y se aplica al luchador")
	_check(g.weapon_id == "katana", "lo conocido se aplica (katana)")
	_check(g.inventory_count("bread") == 2, "el inventario se aplica (bread 2)")
	_check(g.armor_by_slot.is_empty(), "armor_set vacio = sin armadura")
	_check(is_equal_approx(g.hp, g.max_hp), "la condicion conocida tambien se aplica")

	var warnings: Array = res.get("warnings", [])
	_check(warnings.size() == 5, "un aviso por campo desconocido (%d)" % warnings.size())
	for key in ["dlc", "cheat", "ranura", "futuro", "eventos"]:
		var found := false
		for line in warnings:
			if String(line).contains(String(key)):
				found = true
		_check(found, "el aviso menciona '%s'" % key)

	var known_bad := false
	for line in warnings:
		if String(line).contains("label") or String(line).contains("weapon_id") \
				or String(line).contains("blood"):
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
	_check(int(meta.get("version", 0)) == GS.VERSION, "metadata() -> version 2")
	_check(not bool(meta.get("migrated", true)), "metadata() -> no migrado")
	_check(String(meta.get("created", "")) == String(saved.get("created", "")),
			"metadata() -> el mismo created que save()")
	_check(int(meta.get("bytes", 0)) > 0, "metadata() -> bytes > 0")
	_check(String(meta.get("player_label", "")) == "P1", "metadata() -> label P1")
	_check(String(meta.get("weapon_id", "")) == INSTANCE_ID, "metadata() -> el arma")
	_check(int(meta.get("armor_slots", 0)) == 5, "metadata() -> 5 slots de armadura")
	_check(int(meta.get("inventory_ids", 0)) == 3, "metadata() -> 3 ids en el inventario")
	_check(int(meta.get("inventory_units", 0)) == 6, "metadata() -> 6 unidades")
	_check(is_equal_approx(float(meta.get("hp", 0.0)), f.max_hp),
			"metadata() -> la vida guardada")
	_check(is_equal_approx(float(meta.get("max_hp", 0.0)), f.max_hp),
			"metadata() -> la vida maxima")
	_check(is_equal_approx(float(meta.get("blood", 0.0)), f.blood_max()),
			"metadata() -> la sangre")
	_check(int(meta.get("parts_damaged", -1)) == 0, "metadata() -> ninguna parte danada")
	_check(int(meta.get("parts_severed", -1)) == 0, "metadata() -> ninguna amputada")
	_check(not bool(meta.get("ko", true)), "metadata() -> no esta KO")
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


## Raiz de un guardado v2 armada a mano: el personaje sale del propio `Fighter`
## (para que los espejos cuadren) y el bloque `combat` lo pone el test.
func _v2_root(f, combat) -> Dictionary:
	var player: Dictionary = f.serialize()
	player["combat"] = combat
	var player_set = player.get("armor_set", {})
	return {
		"version": 2,
		"created": "2026-01-01T00:00:00",
		"player": player,
		"equipment": {
			"weapon_id": String(player.get("weapon_id", "")),
			"armor_id": String(player.get("armor_id", "")),
			"armor_set": (player_set as Dictionary).duplicate(true) if player_set is Dictionary else {},
		},
		"inventory": (player.get("inventory", {}) as Dictionary).duplicate(true),
	}


func _write_v2(path: String, f, combat) -> void:
	_write_raw(path, JSON.stringify(_v2_root(f, combat)))


func _with_hp(combat: Dictionary, hp_value: float) -> Dictionary:
	var copy: Dictionary = combat.duplicate(true)
	copy["hp"] = hp_value
	return copy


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
