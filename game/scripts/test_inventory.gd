extends SceneTree
## Test headless del INVENTARIO y la RECOGIDA (suite 25, carril AQ).
##
##   godot --headless --path game -s scripts/test_inventory.gd
##
## El inventario es minimo a proposito: `id -> cantidad` con los ids REALES de
## `economy.json` / `weapons.json` / `armors.json`. Aqui se comprueba:
##   - `pick_up` suma cantidades (forma `{id, qty}`, forma de `Economy.loot_for`
##     `{item_id, qty}`, `qty` por defecto 1 y listas de drops)
##   - ids vacios/desconocidos, qty 0/negativa/no entera y basura se RECHAZAN
##     sin romper ni sumar nada
##   - `inventory_count`, `inventory_text` (orden determinista) y peso (kg de la
##     tabla, sin limite de carga)
##   - `equip_from_inventory`: arma (catalogo e instancia) y armadura (id pelado
##     y `id@calidad`); gasta la unidad y devuelve lo anterior al inventario
##   - `serialize`/`load_state` conservan arma, set por slot e inventario; no
##     tocan vida/sangre; ids malos -> `false` sin romper
##   - el combate no cambia: mismo golpe de `Damage.hit()` antes y despues de
##     recoger, `take_hit` intacto y `reset()` NO vacia el inventario
##   - la arena recoge el botin de AK en el inventario de P1 (automatico al caer
##     y `G` manual), sin duplicar, persistente entre rondas y con la linea
##     `P1 inv:` en el HUD

const F := preload("res://scripts/fighter.gd")
const DMG := preload("res://scripts/damage.gd")
const EQ := preload("res://scripts/equipment.gd")
const ECON := preload("res://scripts/economy.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

const TOL := 1e-4
const INSTANCE_ID := "katana@ancient/refitted_blade"

var failures := 0
var checks := 0
var consts: Dictionary
var presets: Array


func _initialize() -> void:
	print("== inventario y recogida ==")
	consts = DMG.load_constants()
	presets = F.load_presets()
	if consts.is_empty() or presets.is_empty():
		_fail("no cargan constants.json / stat_presets.json")
		quit(1)
		return
	await process_frame
	_test_pick_up_basics()
	_test_rejections()
	_test_weight_and_text()
	_test_equip_weapon()
	_test_equip_armor()
	_test_serialize_roundtrip()
	_test_load_bad_state()
	_test_combat_untouched()
	await _test_arena()
	if failures == 0:
		print("\n== INVENTARIO OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS INVENTARIO: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _new_fighter(label := "P1"):
	return F.new(label, "katana", "", F.preset_values("ninja_40", presets),
			F.PROVISIONAL_MAX_HP, 101)


func _test_pick_up_basics() -> void:
	print("\n-- pick_up: suma cantidades --")
	var f = _new_fighter()
	_check(f.inventory.is_empty(), "arranca sin inventario")
	_check(f.inventory_text() == "-", "inventory_text() vacio -> '-'")
	_check(is_zero_approx(f.inventory_weight()), "peso 0 con inventario vacio")
	_check(f.inventory_count("steel_bars") == 0, "inventory_count desconocido -> 0")

	var res: Dictionary = f.pick_up({"id": "steel_bars", "qty": 2})
	_check(bool(res.get("ok", false)), "pick_up({id, qty}) devuelve ok")
	_check(int(res.get("count", 0)) == 2, "suma 2 unidades (count %d)" % res.get("count", -1))
	_check(int((res.get("added", {}) as Dictionary).get("steel_bars", 0)) == 2,
			"el informe trae added.steel_bars = 2")
	_check(f.inventory_count("steel_bars") == 2, "inventory_count = 2")
	_check(int(res.get("items", 0)) == 1, "items distintos = 1")

	# la forma de Economy.loot_for usa `item_id`
	res = f.pick_up({"item_id": "steel_bars", "qty": 3})
	_check(bool(res.get("ok", false)) and f.inventory_count("steel_bars") == 5,
			"acepta la forma {item_id, qty} de Economy.loot_for (5)")

	# sin qty -> 1
	res = f.pick_up({"id": "bread"})
	_check(int(res.get("count", 0)) == 1, "qty ausente = 1")
	_check(f.inventory_count("bread") == 1, "bread×1")

	# lista de drops
	res = f.pick_up([{"id": "bread", "qty": 2}, {"id": "water", "qty": 4}])
	_check(bool(res.get("ok", false)), "acepta una lista de drops")
	_check(int(res.get("count", 0)) == 6, "la lista suma 6 unidades (bread 2 + water 4)")
	_check(f.inventory_count("bread") == 3, "bread acumula 3")
	_check(f.inventory_count("water") == 4, "water 4")

	# qty entera en float (JSON) tambien vale
	f.pick_up({"id": "water", "qty": 2.0})
	_check(f.inventory_count("water") == 6, "qty 2.0 (float entera) suma 2")

	# ids ordenados
	var ids: Array = f.inventory_ids()
	var sorted_copy := ids.duplicate()
	sorted_copy.sort()
	_check(JSON.stringify(ids) == JSON.stringify(sorted_copy),
			"inventory_ids() va ordenado (%s)" % ", ".join(ids))

	# el inventario del JSON de la arena no se comparte entre luchadores
	var g = _new_fighter("P2-1")
	_check(g.inventory.is_empty(), "otro luchador arranca con el inventario vacio")

	# una lista vacia es un no-op valido
	res = f.pick_up([])
	_check(bool(res.get("ok", true)) and int(res.get("count", -1)) == 0,
			"pick_up([]) no suma nada y no falla")


func _test_rejections() -> void:
	print("\n-- pick_up: ids y cantidades invalidas --")
	var f = _new_fighter()
	f.pick_up({"id": "bread", "qty": 1})
	var before := JSON.stringify(f.serialize().get("inventory", {}))

	var res: Dictionary = f.pick_up({"id": "no_existe", "qty": 1})
	_check(not bool(res.get("ok", true)), "id desconocido -> ok = false")
	_check(not (res.get("rejected", []) as Array).is_empty(), "id desconocido se informa")
	_check(String(((res.get("rejected", []) as Array)[0] as Dictionary).get("reason", ""))
			.contains("desconocido"), "el motivo dice 'desconocido'")

	res = f.pick_up({"id": "", "qty": 1})
	_check(not bool(res.get("ok", true)), "id vacio -> rechazado")

	var bad_qty := [
		{"id": "bread", "qty": 0},
		{"id": "bread", "qty": -3},
		{"id": "bread", "qty": 1.5},
		{"id": "bread", "qty": "3"},
	]
	for entry in bad_qty:
		res = f.pick_up(entry)
		_check(not bool(res.get("ok", true)),
				"qty invalida rechazada (%s)" % str(entry.get("qty")))

	res = f.pick_up("bread")
	_check(not bool(res.get("ok", true)), "un string suelto no es un drop")
	res = f.pick_up(null)
	_check(not bool(res.get("ok", true)), "null no es un drop")
	res = f.pick_up([{"id": "bread", "qty": 1}, {"id": "no_existe", "qty": 1}])
	_check(not bool(res.get("ok", true)), "lista mixta -> ok = false")
	_check(f.inventory_count("bread") == 2, "lo VALIDO de la lista mixta si entra (2)")
	_check(JSON.stringify(f.serialize().get("inventory", {})) != before,
			"el inventario solo cambio con lo valido")
	_check(f.inventory_count("no_existe") == 0, "lo invalido no entra")

	# instancia de arma con fabricante/modelo inexistente
	res = f.pick_up({"id": "katana@ancient/no_existe", "qty": 1})
	_check(not bool(res.get("ok", true)), "instancia con modelo inexistente -> rechazada")
	_check(f.inventory_count("katana@ancient/no_existe") == 0, "no entra al inventario")

	# instancias validas si entran
	res = f.pick_up({"id": INSTANCE_ID, "qty": 1})
	_check(bool(res.get("ok", false)), "instancia valida (%s) si entra" % INSTANCE_ID)
	res = f.pick_up({"id": "armoured_hood@70", "qty": 1})
	_check(bool(res.get("ok", false)), "armadura con calidad (armoured_hood@70) si entra")
	res = f.pick_up({"id": "armoured_hood@no", "qty": 1})
	_check(not bool(res.get("ok", true)), "armadura con nivel no numerico -> rechazada")


func _test_weight_and_text() -> void:
	print("\n-- peso y texto --")
	var f = _new_fighter()
	f.pick_up([{"id": "steel_bars", "qty": 2}, {"id": "bread", "qty": 3}])
	var expected := 2.0 * float(ECON.item_by_id("steel_bars").get("weight_kg", 0.0)) \
			+ 3.0 * float(ECON.item_by_id("bread").get("weight_kg", 0.0))
	_check(absf(f.inventory_weight() - expected) < TOL,
			"peso = suma qty x weight_kg (%.2f)" % f.inventory_weight())
	_check(absf(f.item_weight("steel_bars")
			- float(ECON.item_by_id("steel_bars").get("weight_kg", 0.0))) < TOL,
			"item_weight lee weight_kg del catalogo")
	_check(absf(f.item_weight("armoured_rags@70")
			- float(F.armor_record("armoured_rags").get("weight_kg", 0.0))) < TOL,
			"item_weight de una pieza con calidad usa el tipo base")
	_check(is_zero_approx(f.item_weight("no_existe")), "item_weight desconocido -> 0")

	var txt := f.inventory_text()
	_check(txt == "bread×3 · steel_bars×2", "inventory_text ordenado y con id×n (%s)" % txt)
	_check(f.inventory_text().count("×") == 2, "una entrada por id distinto")
	f.pick_up({"id": "bread", "qty": 1})
	_check(f.inventory_text().contains("bread×4"), "el texto refleja la cantidad nueva")
	_check(f.inventory_text().count("bread") == 1, "un id no se repite en el texto")


func _test_equip_weapon() -> void:
	print("\n-- equipar arma desde el inventario --")
	var f = _new_fighter()
	_check(f.weapon_id == "katana", "arranca con katana")
	_check(not f.equip_from_inventory("wakizashi"), "sin la unidad en el inventario -> false")

	var res: Dictionary = f.pick_up({"id": "wakizashi", "qty": 1})
	_check(bool(res.get("ok", false)), "se recoge la wakizashi")
	_check(f.equip_from_inventory("wakizashi"), "equip_from_inventory(wakizashi) -> true")
	_check(f.weapon_id == "wakizashi", "weapon_id = wakizashi (%s)" % f.weapon_id)
	_check(String(f.weapon.get("id", "")) == "wakizashi", "weapon es la wakizashi")
	_check(f.inventory_count("wakizashi") == 0, "gasta la unidad equipada")
	_check(f.inventory_count("katana") == 1, "la katana anterior vuelve al inventario")
	_check(f.equip_from_inventory("wakizashi") == false, "ya no queda wakizashi -> false")

	# la skill de ataque ya sale de la categoria de la wakizashi
	_check(is_equal_approx(f.attack_skill(),
			float(f.skills.get(String(F.WEAPON_SKILL.get(String(f.weapon.get("category", "")),
					"attack")), F.PROVISIONAL_SKILL))),
			"attack_skill usa la skill de la categoria equipada")

	# arma de instancia: conserva la grada y el id guardado
	f.pick_up({"id": INSTANCE_ID, "qty": 1})
	_check(f.equip_from_inventory(INSTANCE_ID), "equipa la instancia de katana")
	_check(f.weapon_id == INSTANCE_ID, "weapon_id guarda el id de instancia")
	_check(f.weapon.has("grade"), "el arma instanciada trae grade")
	_check(absf(float(f.weapon.get("weight_kg", 0.0)) - 1.4) < 0.05,
			"peso de la grada (1.4 kg, %.2f)" % float(f.weapon.get("weight_kg", 0.0)))
	_check(f.inventory_count("wakizashi") == 1, "la wakizashi vuelve al inventario")
	_check(f.inventory_count("katana") == 1, "la katana del cambio anterior sigue ahi")

	# un item que no es arma ni armadura no se equipa ni se consume
	f.pick_up({"id": "steel_bars", "qty": 2})
	_check(not f.equip_from_inventory("steel_bars"), "un material no se equipa")
	_check(f.inventory_count("steel_bars") == 2, "el material no se consume")

	# id metido a mano que no existe en las tablas: false sin tocar el equipo
	f.inventory["no_existe"] = 1
	var weapon_before: String = f.weapon_id
	_check(not f.equip_from_inventory("no_existe"), "id desconocido en el inventario -> false")
	_check(f.weapon_id == weapon_before, "el arma anterior no se toca")
	_check(f.inventory_count("no_existe") == 1, "y no se gasta")


func _demo_set() -> Array:
	var out := []
	for id in F.DEFAULT_ARMOR_SET:
		out.append({"id": String(id), "quality": 70})
	return out


func _test_equip_armor() -> void:
	print("\n-- equipar armadura desde el inventario --")
	var f = _new_fighter()
	f.equip_set(_demo_set())
	_check(String((f.armor_by_slot.get("head", {}) as Dictionary).get("id", "")) == "armoured_hood",
			"la demo empieza con armoured_hood en la cabeza")
	_check(int((f.armor_by_slot.get("head", {}) as Dictionary).get("level", -1)) == 70,
			"y con calidad 70")

	# id pelado: registro del catalogo (sin nivel), la pieza vieja vuelve
	f.pick_up({"id": "armoured_hood", "qty": 1})
	_check(f.equip_from_inventory("armoured_hood"), "equipa armoured_hood (id pelado)")
	var head: Dictionary = f.armor_by_slot.get("head", {})
	_check(String(head.get("id", "")) == "armoured_hood", "la cabeza es armoured_hood")
	_check(not head.has("level"), "id pelado = catalogo base (sin nivel)")
	_check(f.inventory_count("armoured_hood@70") == 1, "la pieza de calidad 70 vuelve al inventario")
	_check(f.inventory_count("armoured_hood") == 0, "se gasta la unidad equipada")
	_check(f.armor_id == "armoured_rags@70", "armor_id (slot body) no cambia (%s)" % f.armor_id)

	# id con calidad: entra instanciada y conserva el nivel
	f.pick_up({"id": "chain_shirt@40", "qty": 1})
	_check(f.equip_from_inventory("chain_shirt@40"), "equipa chain_shirt@40")
	var shirt: Dictionary = f.armor_by_slot.get("shirt", {})
	_check(String(shirt.get("id", "")) == "chain_shirt", "la camisa es chain_shirt")
	_check(int(shirt.get("level", -1)) == 40, "conserva la calidad 40")
	_check(absf(float(shirt.get("quality", 0.0)) - 0.4) < TOL, "quality = 0.4")
	_check(f.inventory_count("chain_shirt@70") == 1, "la camisa anterior vuelve al inventario")

	# una pieza de OTRO slot no toca las demas
	_check(String((f.armor_by_slot.get("legs", {}) as Dictionary).get("id", ""))
			== "drifter_s_leather_pants", "el pantalon sigue puesto")
	_check(f.equip_from_inventory("chain_shirt@40") == false, "sin unidad -> false")
	_check(String((f.armor_by_slot.get("shirt", {}) as Dictionary).get("id", "")) == "chain_shirt",
			"un false no cambia el set")


func _test_serialize_roundtrip() -> void:
	print("\n-- serialize / load_state --")
	var f = _new_fighter()
	f.equip_set(_demo_set())
	f.pick_up([{"id": "wakizashi", "qty": 1}, {"id": "steel_bars", "qty": 3},
			{"id": INSTANCE_ID, "qty": 1}])
	f.equip_from_inventory("wakizashi")
	var state: Dictionary = f.serialize()
	_check(state.has("weapon_id") and state.has("armor_id") and state.has("inventory"),
			"serialize trae weapon_id, armor_id e inventory")
	_check(state.has("armor_set"), "y el set completo por slot (armor_set)")
	_check(String(state.get("weapon_id", "")) == "wakizashi", "weapon_id persistido")
	_check(int((state.get("armor_set", {}) as Dictionary).size()) == 5, "5 slots persistidos")
	_check(String((state.get("armor_set", {}) as Dictionary).get("head", "")) == "armoured_hood@70",
			"la calidad viaja en el id (head = armoured_hood@70)")

	# el estado es una copia: mutarlo no toca al luchador
	var copy: Dictionary = state.duplicate(true)
	(copy["inventory"] as Dictionary)["steel_bars"] = 999
	_check(f.inventory_count("steel_bars") == 3, "serialize devuelve una copia del inventario")

	var g := F.new("P1", "", "", F.preset_values("ninja_40", presets), F.PROVISIONAL_MAX_HP, 7)
	_check(g.load_state(state), "load_state -> true")
	_check(g.weapon_id == "wakizashi", "el arma se restaura (%s)" % g.weapon_id)
	_check(String(g.weapon.get("id", "")) == "wakizashi", "el dict del arma tambien")
	_check(JSON.stringify(g.serialize()) == JSON.stringify(state),
			"serialize(load(state)) == state (equipo e inventario)")
	_check(g.armor_set_text() == f.armor_set_text(), "el set de armadura queda igual")
	_check(g.inventory_count("steel_bars") == 3, "el inventario se restaura (steel_bars 3)")
	_check(g.inventory_count(INSTANCE_ID) == 1, "y la instancia pendiente tambien")

	# no toca el combate
	g.take_hit({"total": 20.0, "cut": 20.0}, "chest")
	var hp_hurt: float = g.hp
	g.load_state(state)
	_check(is_equal_approx(g.hp, hp_hurt), "load_state NO cambia la vida (%.1f)" % g.hp)

	# estado viejo sin armor_set: usa armor_id (un solo slot)
	var old := {"weapon_id": "katana", "armor_id": "armoured_rags", "inventory": {}}
	var h := F.new("P1", "", "", {}, F.PROVISIONAL_MAX_HP, 3)
	_check(h.load_state(old), "estado viejo (sin armor_set) carga")
	_check(h.weapon_id == "katana", "arma del estado viejo")
	_check(String((h.armor_by_slot.get("body", {}) as Dictionary).get("id", "")) == "armoured_rags",
			"armor_id cae en el slot body")
	_check(h.inventory.is_empty(), "sin inventory -> inventario vacio")

	# estado vacio: deja sin arma y sin armadura
	var empty := F.new("P1", "katana", "", {}, F.PROVISIONAL_MAX_HP, 3)
	empty.equip_set(_demo_set())
	_check(empty.load_state({}), "estado vacio carga")
	_check(empty.weapon_id == "" and empty.weapon.is_empty(), "estado vacio = sin arma")
	_check(empty.armor_by_slot.is_empty(), "estado vacio = sin armadura")


func _test_load_bad_state() -> void:
	print("\n-- load_state con ids malos --")
	var state := {
		"weapon_id": "no_existe",
		"armor_set": {"head": "armoured_hood@70", "body": "no_existe"},
		"inventory": {"bread": 2, "steel_bars": 0, "water": -1, "bad": "x"},
	}
	var f := F.new("P1", "katana", "", {}, F.PROVISIONAL_MAX_HP, 5)
	_check(not f.load_state(state), "ids malos -> load_state devuelve false")
	_check(f.weapon_id == "" and f.weapon.is_empty(), "arma invalida -> sin arma")
	_check(String((f.armor_by_slot.get("head", {}) as Dictionary).get("id", "")) == "armoured_hood",
			"lo valido de armor_set si carga")
	_check(not f.armor_by_slot.has("body"), "la pieza invalida no entra")
	_check(f.inventory_count("bread") == 2, "el inventario valido si carga (bread 2)")
	_check(not f.inventory.has("steel_bars") and not f.inventory.has("water"),
			"qty <= 0 se descarta")
	_check(not f.inventory.has("bad"), "qty no numerica se descarta")
	_check(f.inventory.has("bread"), "sin NaN ni claves rotas")
	# el inventario acepta ids sin catalogo al CARGAR (estado del jugador), pero
	# `pick_up` (botin NUEVO) los rechaza: asimetria documentada en §1.10
	var raw := {"inventory": {"lo_que_sea": 2}}
	var g := F.new("P1", "", "", {}, F.PROVISIONAL_MAX_HP, 5)
	_check(g.load_state(raw), "un id sin catalogo en un guardado no invalida la carga")
	_check(g.inventory_count("lo_que_sea") == 2, "se conserva tal cual")
	_check(not g.equip_from_inventory("lo_que_sea"), "pero no se puede equipar")


func _test_combat_untouched() -> void:
	print("\n-- el inventario no toca el combate --")
	var f = _new_fighter()
	var dmg_before: Dictionary = DMG.hit(f.weapon, f.armor_for("chest"), "chest",
			f.attack_skill_effective(), consts)
	var hp_before: float = f.hp
	f.pick_up([{"id": "steel_bars", "qty": 5}, {"id": "wakizashi", "qty": 1},
			{"id": "armoured_hood@20", "qty": 1}])
	var dmg_after: Dictionary = DMG.hit(f.weapon, f.armor_for("chest"), "chest",
			f.attack_skill_effective(), consts)
	_check(absf(float(dmg_before.get("total", 0.0)) - float(dmg_after.get("total", 0.0))) < TOL,
			"recoger NO cambia el golpe (%.3f)" % float(dmg_after.get("total", 0.0)))
	_check(is_equal_approx(f.hp, hp_before), "recoger NO cambia la vida")

	var inv_before := JSON.stringify(f.inventory)
	var res: Dictionary = f.take_hit(dmg_after, "chest", float(f.weapon.get("bleed_mult", 1.0)))
	_check(float(res.get("applied", 0.0)) > 0.0, "el golpe sigue entrando (%.2f)" % res.get("applied", 0.0))
	_check(JSON.stringify(f.inventory) == inv_before, "pelear NO toca el inventario")

	f.tick(1.0)
	_check(JSON.stringify(f.inventory) == inv_before, "tick() NO toca el inventario")

	var inv_keep := JSON.stringify(f.inventory)
	f.reset()
	_check(JSON.stringify(f.inventory) == inv_keep, "reset() conserva el inventario")

	# equipar desde el inventario SI cambia el golpe (es equipo, no adorno)
	f.pick_up({"id": "armoured_rags@100", "qty": 1})
	var armor_before: String = f.armor_id_for("chest")
	f.equip_from_inventory("armoured_rags@100")
	_check(f.armor_id_for("chest") != armor_before,
			"equipar cambia la pieza que cubre el pecho (%s -> %s)" % [
				armor_before, f.armor_id_for("chest")])
	var dmg_equipped: Dictionary = DMG.hit(f.weapon, f.armor_for("chest"), "chest",
			f.attack_skill_effective(), consts)
	_check(float(dmg_equipped.get("total", 0.0))
			<= float(dmg_before.get("total", 0.0)) + TOL,
			"con armadura mejor el golpe no sube (%.3f)" % float(dmg_equipped.get("total", 0.0)))


func _test_arena() -> void:
	print("\n-- arena: el botin de AK se recoge en P1 --")
	_check(InputMap.has_action("pick_up"), "existe la accion pick_up (tecla G)")
	if InputMap.has_action("pick_up"):
		var key_g := false
		for ev in InputMap.action_get_events("pick_up"):
			if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_G:
				key_g = true
		_check(key_g, "pick_up esta atada a la G fisica")

	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	_check(arena.auto_pickup, "la recogida es automatica por defecto")
	_check(arena.f1.inventory.is_empty(), "P1 arranca sin inventario")
	arena._refresh_hud()
	_check(arena.hud.text.contains("P1 inv: -"), "el HUD anuncia 'P1 inv: -' al empezar")

	# cae el primer rival: tirada + recogida automatica
	var index: int = arena.target_index
	var expected_seed: int = arena.loot_seed_for(index)
	var expected_drops: Array = ECON.loot_for(arena.loot_tier, expected_seed)
	var expected_qty := {}
	for drop in expected_drops:
		var id := String(drop.get("item_id", ""))
		expected_qty[id] = int(expected_qty.get(id, 0)) + int(drop.get("qty", 0))
	arena.f2.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	_check(arena.f2.is_ko(), "el objetivo cae")
	arena._check_ko()
	_check(arena.loot_log.size() == 1, "una tirada de botin")
	_check(bool((arena.loot_log[0] as Dictionary).get("picked", false)),
			"la tirada queda marcada como recogida")
	var all_in := true
	for id in expected_qty:
		if arena.f1.inventory_count(String(id)) != int(expected_qty[id]):
			all_in = false
	_check(all_in, "el inventario de P1 tiene el botin exacto (%s)" % arena.f1.inventory_text())
	_check(int(arena.last_pickup.get("count", 0)) == _sum_keys(expected_qty),
			"last_pickup cuenta las unidades recogidas")
	_check(arena.status.contains("recogido:"), "la linea de la caida dice 'recogido:'")

	arena._refresh_hud()
	_check(arena.hud.text.contains("P1 inv:") and not arena.hud.text.contains("P1 inv: -"),
			"el HUD tiene la linea del inventario con contenido")
	var hud_ok := true
	for id in expected_qty:
		if not arena.hud.text.contains("%s×%d" % [String(id), int(expected_qty[id])]):
			hud_ok = false
	_check(hud_ok, "el HUD anota id×n del inventario")
	var weight_before: float = arena.f1.inventory_weight()
	_check(weight_before > 0.0, "el inventario pesa algo (%.1f kg)" % weight_before)
	_check(arena.hud.text.contains("%.1f kg" % weight_before), "y el HUD muestra el peso")

	# G (o la funcion) es idempotente: no duplica
	var inv_snapshot := JSON.stringify(arena.f1.inventory)
	var again: Dictionary = arena.try_pick_up()
	_check(int(again.get("count", 0)) == 0, "recoger dos veces no suma de nuevo")
	_check(JSON.stringify(arena.f1.inventory) == inv_snapshot, "el inventario no cambia")
	_check(arena.status.contains("no hay botin pendiente"), "el estado lo dice")

	# recogida manual: con auto_pickup apagado, G recoge
	arena.auto_pickup = false
	arena.f2.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	arena._check_ko()
	var pending := false
	for entry in arena.loot_log:
		if not bool((entry as Dictionary).get("picked", true)):
			pending = true
	_check(pending, "sin auto_pickup la tirada queda pendiente")
	_check(JSON.stringify(arena.f1.inventory) == inv_snapshot,
			"y el inventario no cambia solo")
	var manual: Dictionary = arena.try_pick_up()
	_check(int(manual.get("count", 0)) > 0, "G recoge el botin pendiente (%d uds)" % manual.get("count", 0))
	_check(arena.status.contains("RECOGIDO"), "el estado confirma la recogida manual")
	var no_pending := true
	for entry in arena.loot_log:
		if not bool((entry as Dictionary).get("picked", false)):
			no_pending = false
	_check(no_pending, "ya no queda botin pendiente")

	# el inventario sobrevive al reset (es del personaje, no de la ronda)
	var persisted := JSON.stringify(arena.f1.inventory)
	arena._reset_round()
	_check(arena.loot_log.is_empty(), "reset limpia el libro de la ronda")
	_check(JSON.stringify(arena.f1.inventory) == persisted,
			"reset NO vacia el inventario de P1")
	arena._refresh_hud()
	_check(arena.hud.text.contains("P1 inv:") and arena.hud.text.contains("×"),
			"el HUD mantiene el inventario tras el reset")

	# con auto_pickup encendido otra vez, la ronda nueva vuelve a recoger
	arena.auto_pickup = true
	var inv_before_round: int = arena.f1.inventory.size()
	arena.f2.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	arena._check_ko()
	_check(bool((arena.loot_log[0] as Dictionary).get("picked", false)),
			"la ronda nueva vuelve a recoger automaticamente")
	_check(int(arena.last_pickup.get("count", -1)) > 0, "last_pickup se refresca")
	_check(arena.f1.inventory.size() >= inv_before_round, "el inventario no pierde ids")

	# el botin real de la escuadra se puede equipar si es arma/armadura
	var equipped := ""
	for id in arena.f1.inventory_ids():
		if not F.resolve_weapon(String(id)).is_empty() or \
				not F.resolve_armor_piece(String(id)).is_empty():
			if arena.f1.equip_from_inventory(String(id)):
				equipped = String(id)
				break
	if equipped != "":
		_check(arena.f1.weapon_id == equipped
				or arena.f1.armor_by_slot.has(String(F.resolve_armor_piece(equipped).get("slot", ""))),
				"el botin equipable se puede poner (%s)" % equipped)
	else:
		print("  (aviso) el botin de esta ronda no trae arma/armadura equipable")
	arena._refresh_hud()
	_check(not arena.hud.text.contains("nan"), "el HUD no trae NaN")


func _sum_keys(d: Dictionary) -> int:
	var total := 0
	for key in d:
		total += int(d[key])
	return total


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
	print("  [XX] " + label)
	failures += 1
