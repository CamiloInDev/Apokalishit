extends SceneTree
## Test headless del BOTIN de la arena (suite 20, carril AK).
##
##   godot --headless --path game -s scripts/test_arena_loot.gd
##
## El botin sale de `Economy.loot_for(tier, seed)` (`game/scripts/economy.gd`):
## pools y bandas medidos en el FCS (`loot_groups` / `loot_tiers`). La arena solo
## decide CUANDO se tira (al caer el rival, una vez) y CON QUE semilla (miembro +
## ronda). Aqui se comprueba:
##   - el nivel por rol es valido y documentado; rol desconocido -> low
##   - el botin es determinista por semilla y no viene vacio
##   - NO se tira por golpe: solo cuando el rival cae (KO o muerte)
##   - se tira UNA vez por caida (no se duplica ni llamando dos veces)
##   - toda la escuadra cae -> una tirada por miembro, ids unicos
##   - el HUD resume los drops (`botin (tier): id×n ...`)
##   - `reset` limpia la ronda y cambia la semilla (no repite el botin)
##   - sin NaN/infinitos y con valor/precio cuadrados con los drops

const ECON := preload("res://scripts/economy.gd")
const DATA := preload("res://scripts/combat_data.gd")
const F := preload("res://scripts/fighter.gd")
const ARENA := preload("res://scenes/arena_model.tscn")
const ARENA_SCRIPT := preload("res://scripts/arena_model.gd")

const TOL := 1e-4

var failures := 0


class FixedSelector:
	var tech: Dictionary

	func _init(t: Dictionary) -> void:
		tech = t

	func pick(_weapon: String, _distance: float, _skill: float) -> Dictionary:
		return tech


func _initialize() -> void:
	print("== botin de la arena ==")
	await process_frame
	_test_tiers()
	_test_determinism()
	await _test_arena()
	if failures == 0:
		print("\n== BOTIN OK ==")
	else:
		print("\n== FALLOS BOTIN: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tiers() -> void:
	print("\n-- nivel de botin por rol (HIPOTESIS documentada) --")
	var expected := {
		"default": "low",
		"residents": "low",
		"bar": "low",
		"roaming": "mid",
		"special": "high",
	}
	for role in expected:
		_check(ARENA_SCRIPT.loot_tier_for(role) == expected[role],
				"rol %s -> %s" % [role, expected[role]])
	for role in ARENA_SCRIPT.LOOT_TIER_BY_ROLE:
		_check(ARENA_SCRIPT.LOOT_TIERS.has(ARENA_SCRIPT.loot_tier_for(role)),
				"%s cae en un nivel medido (%s)" % [role, ARENA_SCRIPT.loot_tier_for(role)])
	_check(ARENA_SCRIPT.loot_tier_for("no_existe") == ARENA_SCRIPT.LOOT_FALLBACK_TIER,
			"rol desconocido -> %s (fallback)" % ARENA_SCRIPT.LOOT_FALLBACK_TIER)
	_check(ARENA_SCRIPT.loot_tier_for("") == ARENA_SCRIPT.LOOT_FALLBACK_TIER, "rol vacio -> fallback")


func _test_determinism() -> void:
	print("\n-- botin determinista por semilla --")
	for tier in ARENA_SCRIPT.LOOT_TIERS:
		var a: Array = ECON.loot_for(tier, 202)
		var b: Array = ECON.loot_for(tier, 202)
		_check(not a.is_empty(), "el nivel %s no viene vacio" % tier)
		_check(JSON.stringify(a) == JSON.stringify(b),
				"%s: misma semilla -> mismo botin" % tier)
		var finite := true
		for drop in a:
			if not is_finite(float(drop.get("value", NAN))) \
					or not is_finite(float(drop.get("unit_price", NAN))) \
					or not is_finite(float(drop.get("qty", NAN))):
				finite = false
			if int(drop.get("qty", 0)) < 1:
				finite = false
			if ECON.item_by_id(String(drop.get("item_id", ""))).is_empty():
				finite = false
		_check(finite, "%s: drops reales, qty >= 1 y sin NaN" % tier)
	var signatures := {}
	for seed_value in range(12):
		signatures[JSON.stringify(ECON.loot_for("low", seed_value))] = true
	_check(signatures.size() >= 3,
			"12 semillas dan al menos 3 botines distintos (%d)" % signatures.size())


func _test_arena() -> void:
	print("\n-- arena: se tira al caer, una vez, y el reset no repite --")
	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	if arena.tl == null:
		_fail("la arena no arranco su tecnica")
		return
	var tech := DATA.by_id(DATA.load_all(), "Cut left")
	arena.selector = FixedSelector.new(tech)
	arena.p2_block = false
	arena.f2.skills["defence"] = 1.0
	arena.hit_index = 0

	# nivel de la escuadra de la demo (berserkers / default)
	_check(arena.loot_tier == ARENA_SCRIPT.loot_tier_for(arena.P2_ROLE),
			"la arena usa el nivel de su rol (%s)" % arena.loot_tier)
	_check(arena.loot_tier == "low", "berserkers/default -> low")
	_check(arena.loot_tier_source == "role:default",
			"el nivel se marca como derivado del rol (%s)" % arena.loot_tier_source)
	_check(arena.loot_round == 0, "la arena arranca en la ronda 0")
	_check(arena.loot_log.is_empty(), "no hay botin antes de que caiga nadie")
	arena._refresh_hud()
	_check(arena.hud.text.contains("botin: -"), "el HUD anuncia 'botin: -' al empezar")

	# un golpe sin KO NO tira botin
	arena.f2.skills["defence"] = 1.0
	arena._new_attack()
	var target = arena.f2
	var hp_before: float = target.hp
	arena._on_impact(1)
	_check(target.hp < hp_before, "el golpe entra (vida %s)" % target.hp_text())
	_check(not target.is_ko(), "el rival sigue en pie tras un golpe")
	_check(arena.loot_log.is_empty(), "un golpe sin KO NO tira botin")

	# al caer: una tirada con la semilla del miembro y la ronda
	var index: int = arena.target_index
	var expected_seed: int = arena.loot_seed_for(index)
	var fallen_label := String(target.label)
	target.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	_check(target.is_ko(), "el objetivo cae")
	arena._check_ko()
	_check(arena.loot_log.size() == 1, "cae alguien -> una tirada de botin")
	var entry: Dictionary = arena.loot_log[0]
	_check(String(entry.get("unit", "")) == fallen_label,
			"la tirada es del caido (%s)" % entry.get("unit", "?"))
	_check(String(entry.get("tier", "")) == arena.loot_tier,
			"la tirada usa el nivel de la escuadra (%s)" % entry.get("tier", "?"))
	_check(int(entry.get("seed", -1)) == expected_seed,
			"semilla = miembro %d + ronda %d (%d)" % [index, arena.loot_round, expected_seed])
	var drops: Array = entry.get("drops", [])
	_check(not drops.is_empty(), "el botin del caido no viene vacio (%d tipos)" % drops.size())
	_check(JSON.stringify(drops) == JSON.stringify(ECON.loot_for(arena.loot_tier, expected_seed)),
			"el botin es el de Economy.loot_for(tier, seed)")

	# valor y precio cuadran con los drops, sin NaN
	var value := 0
	var price := 0
	var finite := true
	var ids := {}
	for drop in drops:
		var qty := int(drop.get("qty", 0))
		value += int(drop.get("value", 0)) * qty
		price += int(drop.get("unit_price", 0)) * qty
		ids[String(drop.get("item_id", ""))] = true
		if not is_finite(float(drop.get("value", NAN))) \
				or not is_finite(float(drop.get("unit_price", NAN))):
			finite = false
	_check(finite, "drops sin NaN ni infinitos")
	_check(value == int(entry.get("value", -1)), "value = suma(valor x qty) = %d" % value)
	_check(price == int(entry.get("price", -1)), "price = suma(precio x qty) = %d" % price)
	_check(value > 0, "el botin low vale algo (> 0)")

	# HUD con los ids
	arena._refresh_hud()
	_check(arena.hud.text.contains("botin (" + arena.loot_tier + ")"),
			"el HUD anota el nivel del botin")
	var hud_ok := true
	for id in ids:
		if not arena.hud.text.contains(String(id)):
			hud_ok = false
	_check(hud_ok, "el HUD contiene los ids del botin (%s)" % ", ".join(ids.keys()))
	var hud_qty := true
	for drop in drops:
		if not arena.hud.text.contains("%s×%d" % [String(drop.get("item_id", "")),
				int(drop.get("qty", 0))]):
			hud_qty = false
	_check(hud_qty, "el HUD anota id×cantidad")
	_check(arena.status.contains("botin:"), "la linea de la caida menciona el botin")
	_check(not arena.status.contains("nan"), "el estado no trae NaN")

	# no se duplica: mismo miembro no vuelve a tirar
	var before_size: int = arena.loot_log.size()
	var repeat: Dictionary = arena._roll_loot(index)
	_check(repeat.is_empty(), "el mismo miembro no vuelve a tirar")
	_check(arena.loot_log.size() == before_size, "no se duplica la tirada")

	# el primer botin de la ronda 0 (para comparar con otra arena y con el reset)
	var round0_sig := JSON.stringify(drops)
	var round0_seed := expected_seed

	# escuadra entera: una tirada por miembro y ninguna repetida
	for unit in arena.enemy_units:
		if not unit.fighter.is_ko() and not unit.fighter.is_dead():
			unit.fighter.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
			arena._check_ko()
	_check(arena.alive_enemies() == 0, "no queda nadie en pie")
	_check(arena.loot_log.size() == arena.enemy_units.size(),
			"una tirada por miembro (%d de %d)" % [
				arena.loot_log.size(), arena.enemy_units.size()])
	var units_seen := {}
	var seeds_seen := {}
	var all_ok := true
	for row in arena.loot_log:
		units_seen[String(row.get("unit", ""))] = true
		seeds_seen[int(row.get("seed", -1))] = true
		if (row.get("drops", []) as Array).is_empty():
			all_ok = false
	_check(units_seen.size() == arena.enemy_units.size(), "cada miembro aparece una vez")
	_check(seeds_seen.size() == arena.loot_log.size(), "cada miembro usa su semilla")
	_check(all_ok, "todas las tiradas traen drops")
	_check(arena.status.contains("escuadra P2 KO"), "la ronda termina al caer la escuadra")

	# reset: limpia la ronda, no repite y deja volver a tirar
	var old_round: int = arena.loot_round
	arena._reset_round()
	_check(arena.loot_round == old_round + 1, "reset avanza la ronda (%d)" % arena.loot_round)
	_check(arena.loot_log.is_empty(), "reset limpia el botin de la ronda")
	arena._refresh_hud()
	_check(arena.hud.text.contains("botin: -"), "el HUD vuelve a 'botin: -'")
	var unlooted := true
	for unit in arena.enemy_units:
		if bool(unit.get("looted", true)):
			unlooted = false
	_check(unlooted, "reset deja a todos sin botin tirado")
	var new_seed: int = arena.loot_seed_for(0)
	_check(new_seed != round0_seed, "la ronda nueva cambia la semilla (%d != %d)" % [
			new_seed, round0_seed])
	arena.f2.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	arena._check_ko()
	_check(arena.loot_log.size() == 1, "tras el reset se vuelve a tirar")
	if arena.loot_log.size() == 1:
		var again: Dictionary = arena.loot_log[0]
		_check(int(again.get("seed", -1)) == new_seed, "usa la semilla de la ronda nueva")
		_check(JSON.stringify(again.get("drops", []))
				== JSON.stringify(ECON.loot_for(arena.loot_tier, new_seed)),
				"el botin nuevo es determinista")
		_check(int(again.get("seed", -1)) != round0_seed, "no repite la semilla anterior")
		_check(not (again.get("drops", []) as Array).is_empty(), "y no viene vacio")
		# la firma puede coincidir por azar, pero la semilla ya es otra: se anota
		if JSON.stringify(again.get("drops", [])) == round0_sig:
			print("  (aviso) la ronda 1 dio los mismos items que la ronda 0 con otra semilla")

	# determinismo entre arenas: misma ronda y miembro -> mismo botin
	var arena2 = ARENA.instantiate()
	root.add_child(arena2)
	await process_frame
	arena2.f2.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	arena2._check_ko()
	_check(arena2.loot_log.size() == 1, "la segunda arena tira botin")
	if arena2.loot_log.size() == 1:
		var twin: Dictionary = arena2.loot_log[0]
		_check(int(twin.get("seed", -1)) == arena2.loot_seed_for(0)
				and arena2.loot_round == 0, "dos arenas -> misma semilla (ronda 0)")
		_check(JSON.stringify(twin.get("drops", [])) == round0_sig,
				"dos arenas -> mismo botin para el mismo miembro")


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
