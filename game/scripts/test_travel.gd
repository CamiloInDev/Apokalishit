extends SceneTree
## Test headless del VIAJE Y ENCUENTROS (carril BU).
##
##   godot --headless --path game -s scripts/test_travel.gd
##
## Cubre:
##   - la lista de 4..6 destinos desde el campamento: posición medida, distancia
##     real (`WorldMap.distance_towns`), días de marcha, región, facción del tema
##     y tier de botín;
##   - coherencia de `days_for_km` y del tier por población/doctrina;
##   - encuentros DETERMINISTAS por semilla (pelea / comerciante / nada), la
##     regla de "no dos encuentros seguidos" y su reparto;
##   - `travel_to`: gasta días, mueve el campamento, da atletismo y deja el
##     encuentro pendiente; errores de destino/partida terminada;
##   - `RunLoop.battle_setup` con la facción del DESTINO (doctrina y arma) y el
##     tier de botín, y `camp.start_battle` montando la escuadra de esa facción;
##   - la tienda del buhonero con descuento y la compra real por `RunLoop.buy`;
##   - el campamento headless: tecla de viaje, lista en el HUD, pelea de
##     encuentro, XP repartido y muerte que cierra la partida.
##
## Rutas `user://test_travel_*`; se limpian al empezar y al terminar.

const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const TR := preload("res://scripts/travel.gd")
const PROG := preload("res://scripts/progression.gd")
const WM := preload("res://scripts/world_map.gd")
const FP := preload("res://scripts/faction_profile.gd")
const F := preload("res://scripts/fighter.gd")
const CAMP_SCENE := preload("res://scenes/camp.tscn")

const MAIN := "user://test_travel.json"
const PATHS := [MAIN]

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== viaje y encuentros (carril BU) ==")
	_cleanup()
	_test_anchor_and_destinations()
	_test_distances_and_days()
	_test_loot_tiers()
	_test_encounters_deterministic()
	_test_travel_effects()
	_test_travel_errors()
	_test_fight_encounter_setup()
	_test_merchant()
	await process_frame
	await _test_camp_travel()
	_cleanup()

	var leftovers := 0
	for path in PATHS:
		if RUN.exists(String(path)):
			leftovers += 1
	_check(leftovers == 0, "la suite deja user:// limpio")

	if failures == 0:
		print("\n== VIAJE OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS VIAJE: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


# --- destinos ----------------------------------------------------------------

func _test_anchor_and_destinations() -> void:
	print("\n-- ancla del campamento y destinos medidos --")
	_check(RUN.HOME_TOWN == "trade_outpost", "el ancla es la colocación medida del carril BU")
	_check(TR.name_of("trade_outpost") == "Quebrada Verde",
			"el campamento arranca en Quebrada Verde (topónimo propio)")
	_check(TR.region_of("trade_outpost") == "amazonia",
			"Quebrada Verde está en El Bajo Monte")
	_check(TR.region_name("amazonia") == "El Bajo Monte",
			"la región se llama El Bajo Monte")
	var run = RUN.create("sin_nada", 4242)
	_check(String(run.home_town) == RUN.HOME_TOWN, "RunState.create fija home_town")
	_check(String(run.current_town) == RUN.HOME_TOWN, "y current_town")
	var dests: Array = TR.destinations(run)
	_check(dests.size() >= 4 and dests.size() <= 6,
			"la lista trae entre 4 y 6 destinos (%d)" % dests.size())
	var ids := {}
	var themes := {}
	var previous := -1.0
	var sorted_ok := true
	for raw in dests:
		var dest: Dictionary = raw
		var id := String(dest.get("id", ""))
		_check(id != "" and not ids.has(id), "destino único: " + id)
		ids[id] = true
		themes[String(dest.get("theme_faction", ""))] = true
		_check(String(dest.get("name", "")) != "", "el destino %s tiene topónimo propio" % id)
		_check(String(dest.get("region", "")) != "", "el destino %s tiene región" % id)
		var km := float(dest.get("km", -1.0))
		_check(km > 0.0 and km <= 6.0 + 0.001,
				"%s está dentro del radio de 6 km (%.2f)" % [id, km])
		if km < previous - 0.001:
			sorted_ok = false
		previous = km
		_check(int(dest.get("days", 0)) == TR.days_for_km(km),
				"los días de %s salen de la distancia" % id)
		_check(int(dest.get("days", 0)) >= 1, "un viaje dura al menos 1 día (%s)" % id)
		_check(FP.has_faction(String(dest.get("theme_faction", ""))),
				"%s tiene facción del tema" % id)
		_check(String(dest.get("measured_faction", "")) != "",
				"%s declara su facción medida" % id)
		_check(int(dest.get("population", 0)) > 0,
				"%s tiene población (>0) por el filtro estricto" % id)
	_check(sorted_ok, "la lista va de más cerca a más lejos")
	_check(themes.size() >= 3, "hay al menos 3 facciones distintas cerca (%d)"
			% themes.size())
	var first: Dictionary = dests[0]
	_check(String(first.get("id", "")) == "world_s_end",
			"el destino más cercano es Raudal Grande")
	_check(String(first.get("faction_name", "")) == "Los Salineros",
			"Raudal Grande es de Los Salineros")
	_check(float(first.get("km", 0.0)) > 1.70 and float(first.get("km", 0.0)) < 1.80,
			"está a ~1,75 km (medido)")
	_check(TR.origin_town(run) == "trade_outpost", "origin_town usa current_town")
	run.current_town = ""
	_check(TR.origin_town(run) == RUN.HOME_TOWN,
			"sin current_town se cae al ancla de La Pausa")


func _test_distances_and_days() -> void:
	print("\n-- distancias y marcha --")
	var km := TR.km_between("trade_outpost", "world_s_end")
	var units: float = WM.distance_towns("trade_outpost", "world_s_end", "")
	_check(is_equal_approx(km, units * 0.1 / 1000.0),
			"km_between es la distancia de WorldMap en km")
	_check(absf(km - 1.7462) < 0.01, "trade_outpost -> world_s_end = 1,746 km")
	_check(is_equal_approx(TR.km_between("world_s_end", "trade_outpost"), km),
			"la distancia es simétrica")
	_check(TR.km_between("no_existe", "world_s_end") < 0.0,
			"un pueblo inexistente no da distancia")
	_check(TR.days_for_km(0.0) == 0, "0 km no es un viaje")
	_check(TR.days_for_km(0.1) == 1, "0,1 km = 1 día (mínimo)")
	_check(TR.days_for_km(2.0) == 1, "2 km caben en un día de marcha")
	_check(TR.days_for_km(2.1) == 2, "2,1 km piden 2 días")
	_check(TR.days_for_km(3.0) == 2, "3 km = 2 días")
	_check(TR.days_for_km(4.1) == 3, "4,1 km = 3 días")
	_check(TR.MARCH_KM_PER_DAY == 2.0, "la marcha diaria de diseño son 2 km/día")


func _test_loot_tiers() -> void:
	print("\n-- tier del botín del destino --")
	_check(TR.loot_tier_for(0, 50) == "low", "pueblo vacío -> botín bajo")
	_check(TR.loot_tier_for(19, 50) == "low", "pop 19 -> botín bajo")
	_check(TR.loot_tier_for(20, 50) == "mid", "pop 20 -> botín medio")
	_check(TR.loot_tier_for(99, 50) == "mid", "pop 99 -> botín medio")
	_check(TR.loot_tier_for(100, 50) == "high", "pop 100 -> botín alto")
	_check(TR.loot_tier_for(10, 70) == "high",
			"una facción agresiva (70) sube el tier aunque el pueblo sea chico")
	_check(TR.loot_tier_for(10, 55) == "mid", "agresión 55 -> medio")
	_check(TR.day_enemy_cap(1) == 1, "día 1: un rival como mucho en un encuentro")
	_check(TR.day_enemy_cap(5) == 3, "día 5: hasta 3 rivales")
	_check(TR.day_enemy_cap(30) == 4, "el tope de rivales es 4")


# --- encuentros ---------------------------------------------------------------

func _test_encounters_deterministic() -> void:
	print("\n-- encuentros deterministas --")
	var run = RUN.create("sin_nada", 4242)
	var dest: Dictionary = TR.destinations(run)[0]
	var a := TR.encounter_for(run, dest)
	var b := TR.encounter_for(run, dest)
	_check(a == b, "la misma semilla y el mismo destino dan el mismo encuentro")
	_check(["pelea", "comerciante", "nada"].has(a), "el encuentro es uno de los tres")
	var counts := {}
	for seed_value in range(1, 201):
		var probe = RUN.create("sin_nada", seed_value)
		var kind := TR.encounter_for(probe, dest)
		counts[kind] = int(counts.get(kind, 0)) + 1
	_check(int(counts.get("pelea", 0)) > 20, "hay peleas en el camino (%d de 200)"
			% int(counts.get("pelea", 0)))
	_check(int(counts.get("comerciante", 0)) > 20,
			"hay buhoneros (%d de 200)" % int(counts.get("comerciante", 0)))
	_check(int(counts.get("nada", 0)) > 20, "y viajes tranquilos (%d de 200)"
			% int(counts.get("nada", 0)))
	# No dos encuentros seguidos.
	run.last_travel = {"encounter": "pelea"}
	_check(TR.encounter_for(run, dest) == "nada",
			"tras una pelea, el siguiente viaje no trae encuentro")
	run.last_travel = {"encounter": "comerciante"}
	_check(TR.encounter_for(run, dest) == "nada",
			"tras un buhonero, tampoco")
	var forced := 0
	for seed_value in range(1, 60):
		var probe = RUN.create("sin_nada", seed_value)
		probe.last_travel = {"encounter": "nada"}
		if TR.encounter_for(probe, dest) != "nada":
			forced += 1
	_check(forced > 0, "tras un viaje tranquilo sí puede tocar encuentro (%d)" % forced)
	# El viaje cuenta: cambiar `trips` o el día mueve la tirada de algún destino.
	var trips_changed := false
	for i in TR.destinations(run).size():
		var probe = RUN.create("sin_nada", 4242)
		probe.last_travel = {"encounter": "nada"}
		var dest_i: Dictionary = TR.destinations(probe)[i]
		var before := TR.encounter_for(probe, dest_i)
		probe.trips = 1
		if TR.encounter_for(probe, dest_i) != before:
			trips_changed = true
	_check(trips_changed, "el número de viajes entra en la tirada")
	var day_changed := false
	for i in TR.destinations(run).size():
		var probe = RUN.create("sin_nada", 4242)
		probe.last_travel = {"encounter": "nada"}
		var dest_i: Dictionary = TR.destinations(probe)[i]
		var before := TR.encounter_for(probe, dest_i)
		probe.day = 9
		if TR.encounter_for(probe, dest_i) != before:
			day_changed = true
	_check(day_changed, "el día entra en la tirada")


func _test_travel_effects() -> void:
	print("\n-- efectos de viajar --")
	var run = RUN.create("deudor", 4242)
	run.last_travel = {"encounter": "pelea"}      # fuerza "nada" (viaje tranquilo)
	var dest: Dictionary = TR.destinations(run)[0]
	var day_before := int(run.day)
	var athletics_before := PROG.xp_of(run, run.p1(), "athletics")
	var res: Dictionary = TR.travel_to(run, dest)
	_check(bool(res.get("ok", false)), "travel_to() -> ok")
	_check(int(run.day) == day_before + int(dest["days"]),
			"el día avanza los días de marcha (%d)" % int(dest["days"]))
	_check(int(run.trips) == 1, "se cuenta el viaje")
	_check(String(run.current_town) == String(dest["id"]),
			"el campamento se muda al destino")
	_check(String((run.last_travel as Dictionary).get("town", "")) == String(dest["id"]),
			"last_travel guarda el pueblo")
	_check(String((run.last_travel as Dictionary).get("encounter", "")) == "nada",
			"este viaje salió sin encuentro")
	_check((run.pending_encounter as Dictionary).is_empty(),
			"sin encuentro no hay pelea pendiente")
	_check(PROG.xp_of(run, run.p1(), "athletics") > athletics_before,
			"la marcha entrena atletismo")
	_check(is_equal_approx(PROG.xp_of(run, run.p1(), "athletics") - athletics_before,
			float(TR.days_for_km(float(dest["km"])) * 4)), "4 XP por cada día andado")
	_check(run.log_text().contains("viaje a"), "el diario apunta el viaje")
	# desde el destino hay otra lista válida (4..6)
	var from_here: Array = TR.destinations(run)
	_check(from_here.size() >= 4 and from_here.size() <= 6,
			"desde el destino también hay 4..6 destinos (%d)" % from_here.size())
	var back := false
	for raw in from_here:
		if String((raw as Dictionary).get("id", "")) == "trade_outpost":
			back = true
	_check(back, "el camino de vuelta al campamento está en la lista")


func _test_travel_errors() -> void:
	print("\n-- viajes inválidos --")
	var run = RUN.create("sin_nada", 7)
	var dest: Dictionary = TR.destinations(run)[0]
	_check(not bool(TR.travel_to(run, {}).get("ok", true)), "un destino vacío no viaja")
	_check(not bool(TR.travel_to(run, {"id": "trade_outpost", "name": "x",
			"days": 1}).get("ok", true)), "viajar al mismo pueblo no vale")
	var ended = RUN.create("sin_nada", 7)
	ended.over = true
	_check(not bool(TR.travel_to(ended, dest).get("ok", true)),
			"una partida terminada no viaja")
	_check(not bool(TR.travel_to(null, dest).get("ok", true)), "sin partida no se viaja")


func _test_fight_encounter_setup() -> void:
	print("\n-- encuentro de pelea y facción del destino --")
	var run = RUN.create("sin_nada", 4242)
	var dests: Array = TR.destinations(run)
	var fight_seed := -1
	var fight_index := -1
	for seed_value in range(1, 400):
		var probe = RUN.create("sin_nada", seed_value)
		var probe_dests: Array = TR.destinations(probe)
		for i in probe_dests.size():
			if TR.encounter_for(probe, probe_dests[i]) == "pelea":
				fight_seed = seed_value
				fight_index = i
				break
		if fight_seed > 0:
			break
	_check(fight_seed > 0, "hay una semilla con pelea en el camino")
	if fight_seed < 0:
		return
	var fight_run = RUN.create("sin_nada", fight_seed)
	var fdest: Dictionary = TR.destinations(fight_run)[fight_index]
	var travel: Dictionary = TR.travel_to(fight_run, fdest)
	_check(String(travel.get("encounter", "")) == "pelea", "el viaje tira pelea")
	_check(not (fight_run.pending_encounter as Dictionary).is_empty(),
			"el encuentro queda pendiente de pelear")
	_check(TR.encounter_setup(fight_run) == fight_run.pending_encounter,
			"encounter_setup() devuelve el pendiente")
	var setup: Dictionary = LOOP.battle_setup(fight_run)
	_check(bool(setup.get("encounter", false)), "battle_setup marca el encuentro")
	_check(String(setup.get("label", "")).contains("Encuentro en"),
			"la etiqueta es «Encuentro en …»")
	_check(String(setup.get("enemy_faction", "")) == String(fdest["theme_faction"]),
			"manda la facción del DESTINO (%s)" % String(fdest["theme_faction"]))
	_check(String(setup.get("loot_tier", "")) == String(fdest["loot_tier"]),
			"el tier del botín es el del destino")
	_check(int(setup.get("enemies", 0)) >= 1 and int(setup.get("enemies", 0)) <= 4,
			"la escuadra del destino se recorta a 1..4")
	_check(String(setup.get("enemy_role", "")) != "", "el rol de escuadra se resuelve")
	# La pelea consume el encuentro, haya ido como haya ido.
	var fin: Dictionary = LOOP.finish_battle(fight_run, "derrota", {"swings": 3})
	_check(bool(fin.get("ok", false)), "la pelea cierra")
	_check((fight_run.pending_encounter as Dictionary).is_empty(),
			"el encuentro se consume con la pelea")
	var after: Dictionary = LOOP.battle_setup(fight_run)
	_check(not bool(after.get("encounter", true)),
			"sin encuentro vuelve la pelea del día")
	_check(String(after.get("enemy_faction", "")) == "guardia_del_llano",
			"sin viaje manda la facción del ORIGEN (Guardia del Llano)")
	_check(String(after.get("enemy_preset", "")) != "",
			"la plantilla del día sigue asignándose")


func _test_merchant() -> void:
	print("\n-- buhonero del camino --")
	var seed_value := -1
	var index := -1
	for candidate in range(1, 400):
		var probe = RUN.create("sin_nada", candidate)
		var dests: Array = TR.destinations(probe)
		for i in dests.size():
			if TR.encounter_for(probe, dests[i]) == "comerciante":
				seed_value = candidate
				index = i
				break
		if seed_value > 0:
			break
	_check(seed_value > 0, "hay una semilla con buhonero")
	if seed_value < 0:
		return
	var run = RUN.create("chatarrero", seed_value)
	run.money = 100000
	var dest: Dictionary = TR.destinations(run)[index]
	var res: Dictionary = TR.travel_to(run, dest)
	_check(String(res.get("encounter", "")) == "comerciante", "el viaje tira buhonero")
	var offers: Array = res.get("offers", [])
	_check(offers.size() == LOOP.shop_offers(run).size(),
			"el buhonero ofrece la lista corta del campamento")
	_check((run.pending_encounter as Dictionary).is_empty(),
			"un buhonero no deja pelea pendiente")
	if offers.is_empty():
		return
	var first: Dictionary = offers[0]
	var unit := int(first.get("unit_price", 0))
	var qty := int(first.get("qty", 1))
	_check(int(first.get("total", 0)) < int(first.get("list_price", 0)),
			"el precio del buhonero es menor que el de la plaza")
	_check(int(first.get("total", 0)) == maxi(1, int(roundf(float(unit) * float(qty)
			* TR.MERCHANT_DISCOUNT))), "el total es unitario x cantidad x 0,8")
	_check(bool(first.get("affordable", false)), "con dinero, la oferta es pagable")
	var money_before := int(run.money)
	var stash_before := int(run.stash_count(String(first.get("stored_id", ""))))
	var bought: Dictionary = LOOP.buy(run, first)
	_check(bool(bought.get("ok", false)), "se puede comprar al buhonero")
	_check(int(run.money) == money_before - int(first.get("total", 0)),
			"cobra el precio con descuento")
	_check(int(run.stash_count(String(first.get("stored_id", "")))) == stash_before + 1,
			"lo comprado entra en el baúl")


# --- campamento headless ------------------------------------------------------

func _test_camp_travel() -> void:
	print("\n-- campamento: tecla de viaje, pelea y muerte --")
	# Semilla cuyo primer destino tenga un viaje tranquilo (no monta arena aún).
	var calm_seed := -1
	for candidate in range(1, 400):
		var probe = RUN.create("chatarrero", candidate)
		var dests: Array = TR.destinations(probe)
		if not dests.is_empty() and TR.encounter_for(probe, dests[0]) == "nada":
			calm_seed = candidate
			break
	_check(calm_seed > 0, "hay una semilla con viaje tranquilo")
	if calm_seed < 0:
		return
	RUN.pending = RUN.create("chatarrero", calm_seed)
	var camp = CAMP_SCENE.instantiate()
	get_root().add_child(camp)
	await process_frame
	await process_frame
	var day_before := int(camp.run.day)
	camp.open_travel()
	await process_frame
	_check(camp.mode == "travel", "la tecla de viaje abre la lista")
	_check(camp.destinations.size() >= 4, "la lista del campamento tiene 4..6 destinos")
	_check(camp.hud.text.contains("VIAJAR"), "el HUD pinta el modo VIAJAR")
	_check(camp.hud.text.contains("km"), "el HUD muestra distancias")
	var res: Dictionary = camp.choose_destination(0)
	await process_frame
	_check(bool(res.get("ok", false)), "el campamento viaja al destino")
	_check(int(camp.run.day) > day_before, "el viaje gasta días")
	_check(camp.mode == "camp", "vuelve al campamento si no hay encuentro")
	_check(camp.hud.text.contains("acampada:"),
			"el HUD muestra dónde acampa la partida")
	camp.queue_free()
	await process_frame
	RUN.pending = null

	# Encuentro de pelea: se monta la escuadra de la facción del destino.
	var battle_seed := -1
	var battle_index := 0
	for candidate in range(1, 400):
		var probe = RUN.create("sin_nada", candidate)
		var dests: Array = TR.destinations(probe)
		for i in dests.size():
			if TR.encounter_for(probe, dests[i]) == "pelea":
				battle_seed = candidate
				battle_index = i
				break
		if battle_seed > 0:
			break
	_check(battle_seed > 0, "hay semilla de encuentro para la arena")
	if battle_seed < 0:
		return
	RUN.pending = RUN.create("sin_nada", battle_seed)
	var battle_camp = CAMP_SCENE.instantiate()
	get_root().add_child(battle_camp)
	await process_frame
	var bdests: Array = TR.destinations(battle_camp.run)
	var bdest: Dictionary = bdests[battle_index]
	var travel: Dictionary = TR.travel_to(battle_camp.run, bdest)
	_check(String(travel.get("encounter", "")) == "pelea", "el viaje del campamento es pelea")
	var started: Dictionary = battle_camp.start_battle()
	await process_frame
	await process_frame
	_check(bool(started.get("ok", false)), "la arena se monta para el encuentro")
	_check(battle_camp.arena != null, "hay arena")
	if battle_camp.arena == null:
		return
	_check(String(battle_camp.arena.enemy_faction) == String(bdest["theme_faction"]),
			"la arena usa la facción del destino")
	var setup: Dictionary = started.get("setup", {})
	_check(battle_camp.arena.enemy_units.size() == int(setup.get("enemies", -1)),
			"la escuadra montada es la del destino")
	_check(String(battle_camp.arena.loot_tier) == String(bdest["loot_tier"]),
			"el botín de la arena es el tier del destino")
	_check(String(battle_camp.arena.talk_text_faction) == String(bdest["theme_faction"]),
			"el saludo usa la voz de la facción del destino")
	var unit: Dictionary = battle_camp.arena.enemy_units[0]
	var category := String(unit.fighter.weapon.get("category", ""))
	var profile: Dictionary = FP.profile(String(bdest["theme_faction"]))
	var classes: Dictionary = {}
	for label in (profile.get("gear", {}) as Dictionary).get("weapons", []):
		var cls := FP.weapon_class(String(label))
		if cls != "":
			classes[cls] = true
	_check(classes.has(category), "el rival lleva un arma de la categoría del tema (%s)"
			% category)
	_check(String(unit.fighter.faction_id) == String(bdest["theme_faction"]),
			"el rival tiene la facción del destino (doctrina)")
	# XP de la pelea con contadores y victoria forzada.
	battle_camp.arena.combat_stats = {"swings": 100, "hits": 60, "blocks": 10,
			"taken_hit": 0, "hits_taken": 8, "feints": 2, "treatments": 1}
	var day0 := int(battle_camp.run.day)
	battle_camp._finish_battle("victoria")
	await process_frame
	_check(battle_camp.mode == "camp", "la victoria vuelve al campamento")
	_check(int(battle_camp.run.day) == day0 + 1, "la pelea sube un día")
	_check(not (battle_camp.run.last_gains as Array).is_empty(),
			"la pelea dejó subidas de skill para el HUD")
	_check(battle_camp.hud.text.contains("última pelea"),
			"el HUD del campamento pinta lo que subió")
	_check((battle_camp.run.pending_encounter as Dictionary).is_empty(),
			"el encuentro quedó consumido")
	# La progresión NO se pierde al montar otra pelea: el nivel viaja con las
	# skills del activo al luchador de la arena.
	var attack_after := float(battle_camp.run.p1().skill("attack"))
	battle_camp.start_battle()
	await process_frame
	await process_frame
	_check(battle_camp.arena != null, "se monta la pelea siguiente")
	if battle_camp.arena != null:
		_check(is_equal_approx(float(battle_camp.arena.f1.skill("attack")), attack_after),
				"el nivel de attack viaja al luchador de la arena")
	# Muerte del activo en otra pelea: cierra la partida.
	if battle_camp.arena != null:
		battle_camp.arena.f1.take_hit({"total": 5000.0, "cut": 500.0, "blunt": 0.0,
				"pierce": 0.0, "stun": 0.0}, "chest")
		await process_frame
		await process_frame
	_check(bool(battle_camp.run.over), "si el activo muere, la partida se cierra")
	_check(battle_camp.mode == "over", "el campamento pasa a fin de partida")
	_check(battle_camp.hud.text.contains("FIN DE PARTIDA"),
			"el HUD pinta el resumen final")
	battle_camp.queue_free()
	await process_frame
	RUN.pending = null


# --- utilidades ---------------------------------------------------------------

func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("  [OK] " + label)
	else:
		failures += 1
		print("  [FALLO] " + label)


func _cleanup() -> void:
	for path in PATHS:
		RUN.clear(String(path))
