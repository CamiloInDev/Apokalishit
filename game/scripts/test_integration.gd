extends SceneTree
## Test headless de la INTEGRACIÓN de mecánicas (carril CE).
##
##   godot --headless --path game -s scripts/test_integration.gd
##
## Cierra los huecos que el carril CE documenta en `docs/integracion.md`:
##
##   1. TIENDAS REALES: el campamento (y el buhonero) venden con las listas de
##      vendedor MEDIDAS de `economy.json` — las tiendas que declara el pueblo
##      donde se acampa (`towns.json`) — con stock, precio de `Economy` y
##      calidad en la armadura; la lista corta de `origins.json` sigue delante
##      como puesto propio y como respaldo si no hay dato.
##   2. DIÁLOGO CON ESTADO: `NpcTalk.world_state` construye el estado de mundo
##      con la partida, las opciones que no pasan sus condiciones NO se ofrecen
##      y los efectos del nodo elegido (dinero, ítems, reputación) vuelven al
##      `RunState`.
##   3. REPUTACIÓN EN ENCUENTROS: la tirada de `Travel.encounter_for` mueve sus
##      bandas con la reputación con la facción del destino (mismos dados).
##   4. PRÓTESIS EN CAMPAÑA: la prótesis del origen (y las del baúl) se instalan
##      en el miembro amputado con `engineer` suficiente, la pieza sale de donde
##      estaba, la penalización se nota en `effective_skill`/`move_speed_factor`
##      y la instalación sobrevive al guardado.
##
## Y comprueba que el guardado conserva lo aplicado.
##
## Los ids de nodo y de tienda salen de los datos: el test los BUSCA y verifica
## sus condiciones/efectos contra `Dialogue`, no los da por sabidos. Rutas
## `user://test_integration*`; se limpian al empezar y al terminar.

const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const TR := preload("res://scripts/travel.gd")
const ECON := preload("res://scripts/economy.gd")
const WM := preload("res://scripts/world_map.gd")
const FP := preload("res://scripts/faction_profile.gd")
const F := preload("res://scripts/fighter.gd")
const DLG := preload("res://scripts/dialogue.gd")
const NT := preload("res://scripts/npc_talk.gd")
const PX := preload("res://scripts/prosthetics.gd")
const CAMP_SCENE := preload("res://scenes/camp.tscn")

const MAIN := "user://test_integration.json"
const PROSTHETIC_SAVE := "user://test_integration_prosthetic.json"
const PATHS := [MAIN, PROSTHETIC_SAVE]

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== integración de mecánicas (carril CE) ==")
	_cleanup()
	_test_real_shops()
	_test_shop_stock()
	_test_shop_fallback()
	_test_merchant()
	_test_reputation_bands()
	_test_reputation_encounters()
	_test_world_state()
	_test_dialogue_blocked()
	_test_dialogue_effects()
	_test_save_keeps_applied()
	_test_prosthetics()
	await process_frame
	await _test_camp()
	_cleanup()

	var leftovers := 0
	for path in PATHS:
		if RUN.exists(String(path)):
			leftovers += 1
	_check(leftovers == 0, "la suite deja user:// limpio")

	if failures == 0:
		print("\n== INTEGRACIÓN OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS INTEGRACIÓN: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


# --- 1. tiendas reales -------------------------------------------------------

func _test_real_shops() -> void:
	print("\n-- tienda del campamento con listas medidas --")
	var run = RUN.create("chatarrero", 77)
	var offers: Array = LOOP.shop_offers(run)
	_check(offers.size() >= 4, "la tienda trae al menos 4 ofertas (%d)" % offers.size())
	_check(offers.size() <= 9, "y no pasa de 9 (teclas 1..9): %d" % offers.size())

	# El puesto propio va delante y es el de `origins.json`.
	var stall := 0
	var real := 0
	for raw in offers:
		var offer: Dictionary = raw
		if String(offer.get("source", "")) == "stall":
			stall += 1
		elif String(offer.get("source", "")) == "shop":
			real += 1
	_check(stall > 0, "el puesto propio sigue en la lista (%d ofertas)" % stall)
	_check(real > 0, "hay ofertas de las tiendas del pueblo (%d)" % real)

	# Las tiendas del pueblo que usa salen de `towns.json` y existen en
	# `economy.json`: es el puente medido, no una lista a mano.
	var shop_ids: Array = LOOP._shop_ids_for(run)
	_check(not shop_ids.is_empty(), "el pueblo declara tiendas (%d)" % shop_ids.size())
	var missing := 0
	var not_trader := 0
	for shop_id in shop_ids:
		if ECON.shop_by_id(String(shop_id)).is_empty():
			missing += 1
	_check(missing == 0, "todas las tiendas del pueblo existen en economy.json")
	var town_shops: Array = WM.town(String(run.current_town)).get("shops", [])
	for shop in town_shops:
		if (shop is Dictionary) and bool((shop as Dictionary).get("is_trader", false)) \
				and not shop_ids.has(String((shop as Dictionary).get("id", ""))):
			not_trader += 1
	_check(not_trader == 0, "solo se ofrecen las tiendas que son comercio")

	# Cada oferta real se puede defender con el dato: el ítem está entre los
	# productos de algún vendedor de esa tienda.
	var unresolved := 0
	var priced := 0
	var quality_ok := 0
	var quality_none := 0
	for raw in offers:
		var offer: Dictionary = raw
		if String(offer.get("source", "")) != "shop":
			continue
		var shop_id := String(offer.get("shop", ""))
		var item_id := String(offer.get("id", ""))
		if not LOOP.shop_has_product(shop_id, item_id):
			unresolved += 1
		if int(offer.get("unit_price", 0)) > 0:
			priced += 1
		var quality = offer.get("quality", null)
		if quality != null:
			quality_ok += 1
			if String(offer.get("stored_id", "")) != "%s@%d" % [item_id, int(quality)]:
				unresolved += 1
			if int(quality) < LOOP.SHOP_QUALITY_MIN \
					or int(quality) > LOOP.SHOP_QUALITY_MAX:
				unresolved += 1
		else:
			quality_none += 1
	_check(unresolved == 0, "cada oferta real está en la lista de su vendedor")
	_check(priced == real, "todas las ofertas reales tienen precio de Economy")
	_check(quality_ok + quality_none == real, "la calidad solo va en la armadura")

	# Precio: sale de `Economy` y, en armadura, lleva el multiplicador de calidad.
	var armour_checked := 0
	for raw in offers:
		var offer: Dictionary = raw
		if String(offer.get("source", "")) != "shop" or offer.get("quality", null) == null:
			continue
		var base := ECON.price(String(offer["id"]), LOOP.MARKET_RELATION, true,
				{"town_id": String(run.current_town)})
		var expected := maxi(1, int(roundf(float(base.get("buy", 0))
				* LOOP.quality_price_mult(float(offer["quality"])))))
		if int(offer["unit_price"]) == expected:
			armour_checked += 1
	_check(armour_checked == quality_ok,
			"el precio de la armadura es Economy × calidad (%d)" % armour_checked)

	# La plaza del pueblo no tiene armería; el catálogo de respaldo sí: se
	# comprueba ahí que la calidad y su precio salen de verdad.
	var armour_offers: Array = LOOP.shop_offers(run,
			{"shop_ids": ["shop_armor_uc"], "max_offers": 5})
	var armours := 0
	for raw in armour_offers:
		var offer: Dictionary = raw
		if String(offer.get("source", "")) != "shop":
			continue
		if offer.get("quality", null) == null:
			continue
		armours += 1
		var base := ECON.price(String(offer["id"]), LOOP.MARKET_RELATION, true, {})
		var expected := maxi(1, int(roundf(float(base.get("buy", 0))
				* LOOP.quality_price_mult(float(offer["quality"])))))
		if int(offer["unit_price"]) != expected:
			armours = -1000
	_check(armours > 0, "la armería vende armadura con calidad (%d)" % armours)

	# Determinista: la misma partida y el mismo día dan la misma tienda.
	var again: Array = LOOP.shop_offers(run)
	var ids_a: Array = []
	var ids_b: Array = []
	for offer in offers:
		ids_a.append(String((offer as Dictionary).get("stored_id", "")))
	for offer in again:
		ids_b.append(String((offer as Dictionary).get("stored_id", "")))
	_check(ids_a == ids_b, "la misma semilla y día dan la misma tienda")
	run.day += 1
	var next_day: Array = LOOP.shop_offers(run)
	var ids_c: Array = []
	for offer in next_day:
		ids_c.append(String((offer as Dictionary).get("stored_id", "")))
	_check(ids_a != ids_c, "el día mueve la mercancía de la tienda")


func _test_shop_stock() -> void:
	print("\n-- existencias y compra --")
	var run = RUN.create("chatarrero", 78)
	run.money = 1000000
	var ledger := {}
	var offers: Array = LOOP.shop_offers(run, {"stock": ledger})
	var real: Dictionary = {}
	for raw in offers:
		if String((raw as Dictionary).get("source", "")) == "shop":
			real = raw
			break
	_check(not real.is_empty(), "hay una oferta real para comprar")
	if real.is_empty():
		return
	# La prueba compra para el baúl: no se autoequipa (eso ya lo cubre
	# `test_run_state`); así el check del ítem es determinista.
	real["equip"] = false
	var stock := int(real.get("stock", 0))
	_check(stock >= LOOP.STOCK_MIN and stock <= LOOP.STOCK_MAX,
			"el stock está en %d..%d (%d)" % [LOOP.STOCK_MIN, LOOP.STOCK_MAX, stock])
	var money_before := int(run.money)
	var bought: Dictionary = LOOP.buy(run, real, {"stock": ledger})
	_check(bool(bought.get("ok", false)), "se compra una unidad de la oferta real")
	_check(int(run.money) == money_before - int(real["total"]),
			"el dinero baja el total de la oferta")
	_check(run.stash_count(String(real["stored_id"])) == int(real["qty"]),
			"el ítem entra al baúl")
	_check(int(ledger.get(String(real["stored_id"]), -1)) == stock - 1,
			"el libro de existencias descuenta la unidad")

	# Agotar la oferta: cuando no quedan unidades, no se vende más.
	var stored := String(real["stored_id"])
	var guard := 0
	while int(real.get("stock", 0)) > 0 and guard < 10:
		LOOP.buy(run, real, {"stock": ledger})
		guard += 1
	_check(int(real.get("stock", 0)) == 0, "la oferta se queda sin existencias")
	var sold_out: Dictionary = LOOP.buy(run, real, {"stock": ledger})
	_check(not bool(sold_out.get("ok", true)), "sin existencias no se compra")
	_check(String(sold_out.get("error", "")).contains("sin stock"),
			"el error dice que no hay existencias")
	_check(run.stash_count(stored) == stock, "no entra nada de más al baúl")

	var rebuilt: Array = LOOP.shop_offers(run, {"stock": ledger})
	var still := false
	for raw in rebuilt:
		if String((raw as Dictionary).get("stored_id", "")) == stored:
			still = true
	_check(not still, "la oferta agotada desaparece de la tienda siguiente")


func _test_shop_fallback() -> void:
	print("\n-- respaldo de la lista corta --")
	var run = RUN.create("chatarrero", 79)
	var offers: Array = LOOP.shop_offers(run, {"shop_ids": ["tienda_que_no_existe"]})
	_check(offers.size() >= 4, "sin tienda válida queda la lista corta (%d)"
			% offers.size())
	var sources := {}
	for raw in offers:
		sources[String((raw as Dictionary).get("source", ""))] = true
	_check(sources.has("stall"), "el puesto propio sigue ahí")
	_check(not sources.has("shop"), "y no se inventan ofertas de tienda")
	# Sin partida (run NULL) no hay pueblo: respaldo del catálogo de la plaza.
	var bare: Array = LOOP.shop_offers(null)
	_check(bare.size() >= 4, "sin partida también hay lista (%d)" % bare.size())


func _test_merchant() -> void:
	print("\n-- buhonero con el catálogo del pueblo --")
	var run = RUN.create("chatarrero", 80)
	run.money = 1000000
	var base: Array = LOOP.shop_offers(run)
	var offers: Array = TR.merchant_offers(run)
	_check(offers.size() == base.size(),
			"el buhonero ofrece el mismo catálogo (%d)" % offers.size())
	var discounted := 0
	var with_stock := 0
	for raw in offers:
		var offer: Dictionary = raw
		if int(offer.get("total", 0)) < int(offer.get("list_price", 0)):
			discounted += 1
		if int(offer.get("stock", 0)) >= 1:
			with_stock += 1
	_check(discounted == offers.size(), "todas las ofertas del buhonero llevan -20 %")
	_check(with_stock == offers.size(), "y todas traen existencias")
	if offers.is_empty():
		return
	var first: Dictionary = offers[0]
	var bought: Dictionary = LOOP.buy(run, first, {})
	_check(bool(bought.get("ok", false)), "se puede comprar al buhonero")


# --- 2. reputación en encuentros ---------------------------------------------

func _test_reputation_bands() -> void:
	print("\n-- bandas del encuentro por reputación --")
	var neutral: Dictionary = TR.encounter_bands(0)
	_check(int(neutral["fight"]) == TR.FIGHT_CHANCE, "neutral: pelea %d" % TR.FIGHT_CHANCE)
	_check(int(neutral["merchant"]) == TR.MERCHANT_CHANCE,
			"neutral: buhonero %d" % TR.MERCHANT_CHANCE)
	_check(int(neutral["nothing"]) == 100 - TR.FIGHT_CHANCE - TR.MERCHANT_CHANCE,
			"neutral: el resto es viaje tranquilo")
	_check(String(neutral["mood"]) == "neutral", "0 es trato neutral")

	var hostile: Dictionary = TR.encounter_bands(TR.REP_HOSTILE_AT)
	_check(int(hostile["fight"]) == TR.FIGHT_CHANCE + TR.REP_SHIFT,
			"hostil: más pelea (%d %%)" % int(hostile["fight"]))
	_check(int(hostile["merchant"]) == TR.MERCHANT_CHANCE - TR.REP_SHIFT,
			"hostil: menos buhonero (%d %%)" % int(hostile["merchant"]))
	_check(String(hostile["mood"]) == "hostil", "el umbral hostil es %d"
			% TR.REP_HOSTILE_AT)

	var friendly: Dictionary = TR.encounter_bands(TR.REP_FRIENDLY_AT)
	_check(int(friendly["fight"]) == TR.FIGHT_CHANCE - TR.REP_SHIFT,
			"amistosa: menos pelea (%d %%)" % int(friendly["fight"]))
	_check(int(friendly["merchant"]) == TR.MERCHANT_CHANCE + TR.REP_SHIFT,
			"amistosa: más buhonero (%d %%)" % int(friendly["merchant"]))
	_check(String(friendly["mood"]) == "amistosa", "el umbral amistoso es %d"
			% TR.REP_FRIENDLY_AT)

	_check(String(TR.encounter_bands(TR.REP_HOSTILE_AT + 1)["mood"]) == "neutral",
			"un punto por encima del umbral hostil vuelve a neutral")
	_check(String(TR.encounter_bands(TR.REP_FRIENDLY_AT - 1)["mood"]) == "neutral",
			"un punto por debajo del umbral amistoso vuelve a neutral")
	var extreme: Dictionary = TR.encounter_bands(100)
	_check(int(extreme["fight"]) + int(extreme["merchant"])
			+ int(extreme["nothing"]) == 100, "las bandas siempre suman 100")


func _test_reputation_encounters() -> void:
	print("\n-- encuentros con la reputación del destino --")
	var run = RUN.create("sin_nada", 4242)
	var dests: Array = TR.destinations(run)
	_check(dests.size() >= 4, "hay destinos para probar (%d)" % dests.size())
	# Mismos dados: se buscan semillas cuya tirada caiga en las bandas que la
	# reputación mueve (20..39 y 40..59). Con el destino de la primera posición
	# basta: la tirada incluye semilla|pueblo|viajes|día.
	var low_band := {}
	var mid_band := {}
	for seed_value in range(1, 400):
		var probe = RUN.create("sin_nada", seed_value)
		var probe_dests: Array = TR.destinations(probe)
		if probe_dests.is_empty():
			continue
		var probe_dest: Dictionary = probe_dests[0]
		var roll := TR._hash("%d|%s|%d|%d" % [int(probe.seed),
				String(probe_dest.get("id", "")), int(probe.trips),
				int(probe.day)]) % 100
		if roll >= 20 and roll <= 39 and low_band.is_empty():
			low_band = {"seed": seed_value, "dest": probe_dest, "roll": roll}
		if roll >= 40 and roll <= 59 and mid_band.is_empty():
			mid_band = {"seed": seed_value, "dest": probe_dest, "roll": roll}
		if not low_band.is_empty() and not mid_band.is_empty():
			break
	_check(not low_band.is_empty(), "hay una tirada en 20..39 (la mueve amistosa)")
	_check(not mid_band.is_empty(), "hay una tirada en 40..59 (la mueve hostil)")

	if not low_band.is_empty():
		var probe = RUN.create("sin_nada", int(low_band["seed"]))
		var dest: Dictionary = low_band["dest"]
		_check(TR.encounter_for(probe, dest, 0) == "pelea",
				"tirada %d neutral -> pelea" % int(low_band["roll"]))
		_check(TR.encounter_for(probe, dest, 100) == "comerciante",
				"la misma tirada con reputación amistosa -> buhonero")
		_check(TR.encounter_for(probe, dest, -100) == "pelea",
				"y con hostil sigue siendo pelea")

	if not mid_band.is_empty():
		var probe2 = RUN.create("sin_nada", int(mid_band["seed"]))
		var dest2: Dictionary = mid_band["dest"]
		_check(TR.encounter_for(probe2, dest2, 0) == "comerciante",
				"tirada %d neutral -> buhonero" % int(mid_band["roll"]))
		_check(TR.encounter_for(probe2, dest2, -100) == "pelea",
				"la misma tirada con reputación hostil -> pelea")
		_check(TR.encounter_for(probe2, dest2, 100) == "comerciante",
				"y con amistosa sigue siendo buhonero")

	# La partida manda: `run.reputation` sin parámetro explícito.
	if not mid_band.is_empty():
		var probe3 = RUN.create("sin_nada", int(mid_band["seed"]))
		var dest3: Dictionary = mid_band["dest"]
		var theme := String(dest3.get("theme_faction", ""))
		_check(theme != "", "el destino declara facción del tema (%s)" % theme)
		probe3.reputation[theme] = TR.REP_HOSTILE_AT - 10
		_check(TR.encounter_for(probe3, dest3) == "pelea",
				"la reputación hostil guardada en la partida cambia la tirada")
		probe3.reputation[theme] = TR.REP_FRIENDLY_AT + 10
		_check(TR.encounter_for(probe3, dest3) == "comerciante",
				"y la amistosa también")

	# Se guarda con el viaje: reputación y estado de ánimo en `last_travel`.
	var travel_run = RUN.create("deudor", 4242)
	var tdest: Dictionary = TR.destinations(travel_run)[0]
	var ttheme := String(tdest.get("theme_faction", ""))
	travel_run.reputation[ttheme] = -60
	var res: Dictionary = TR.travel_to(travel_run, tdest)
	_check(bool(res.get("ok", false)), "el viaje se hace")
	_check(int((travel_run.last_travel as Dictionary).get("reputation", 0)) == -60,
			"last_travel guarda la reputación con el destino")
	_check(String((travel_run.last_travel as Dictionary).get("mood", "")) == "hostil",
			"y su estado de ánimo")
	_check(travel_run.log_text().contains("reputación hostil"),
			"el diario lo apunta cuando no es neutral")

	# La regla de "no dos encuentros seguidos" sigue mandando sobre la reputación.
	travel_run.last_travel = {"encounter": "pelea"}
	travel_run.reputation[ttheme] = 100
	_check(TR.encounter_for(travel_run, tdest) == "nada",
			"tras un encuentro, ni la reputación amistosa trae otro")


# --- 3. diálogo con estado ---------------------------------------------------

func _test_world_state() -> void:
	print("\n-- estado de mundo del diálogo --")
	var run = RUN.create("chatarrero", 91)
	run.money = 750
	run.reputation["arco_quemado"] = -40
	var ws: Dictionary = NT.world_state(run, {"faction": "arco_quemado"})
	_check(ws.has("flags") and ws.has("target_flags"),
			"el estado trae las dos bolsas del contrato")
	var flags: Dictionary = ws["flags"]
	var target: Dictionary = ws["target_flags"]
	_check(int(target.get("c2", -1)) == 750, "el dinero del jugador está en c2")
	_check(int(target.get("c66", -1)) == 750, "y en c66 (puede pagar recompensa)")
	_check(int(target.get("c3", 999)) == -40, "la reputación con la facción en c3")
	_check(int(flags.get("c1", 999)) == -40, "la relación con el PNJ en c1")
	_check(int(target.get("c12", 0)) > 0, "el nivel de tecnología sale del mejor skill")
	_check(int(ws.get("money", -1)) == 750, "el mundo lleva el dinero")
	_check(String(ws.get("faction", "")) == "arco_quemado", "y la facción del PNJ")
	_check(not bool(ws.get("strict", true)), "sin strict las condiciones sin dato pasan")

	var active = run.p1()
	active.equip_weapon("")
	_check(bool(NT.world_state(run)["target_flags"].get("c48", false)),
			"sin arma, DC_IM_UNARMED es cierto")
	active.equip_weapon("iron_stick")
	_check(not bool(NT.world_state(run)["target_flags"].get("c48", true)),
			"con arma, deja de serlo")
	var leg := "left_leg"
	active.part_severed[leg] = true
	_check(bool(NT.world_state(run)["target_flags"].get("c27", false)),
			"una pierna amputada pone DC_BROKEN_LEG")
	active.part_severed[leg] = false
	run.prosthetics = [{"slot": "left_leg", "id": "basic_peg_leg", "name": "pata"}]
	_check(bool(NT.world_state(run)["target_flags"].get("c79", false)),
			"una prótesis pone DC_HAS_ROBOT_LIMBS")
	run.prosthetics = []


func _test_dialogue_blocked() -> void:
	print("\n-- opción bloqueada por condición --")
	var parent := "8821-Dialogue.mod"
	var choice := "1740-gamedata.base"
	if DLG.node(parent).is_empty() or DLG.node(choice).is_empty():
		_check(false, "el nodo de prueba (%s) sigue en dialogue.json" % parent)
		return
	_check(DLG.choices(parent).has(choice), "la línea de prueba ofrece la opción")
	var conditions: Array = DLG.resolved_conditions(choice)
	var money_cond := {}
	for cond in conditions:
		if int((cond as Dictionary).get("condition", -1)) == 2 \
				or int((cond as Dictionary).get("condition", -1)) == 66:
			money_cond = cond
	_check(not money_cond.is_empty(), "la opción tiene una condición de dinero")
	_check(int((money_cond as Dictionary).get("who", 0)) != 0,
			"y esa condición es del jugador (who != 0)")

	var poor = RUN.create("sin_nada", 5)
	poor.money = 0
	var poor_ws: Dictionary = NT.world_state(poor, {"faction": "arco_quemado"})
	var poor_split: Dictionary = NT.choices_visible(parent, poor_ws)
	_check(bool(poor_split.get("world_state_given", false)),
			"con partida el estado de mundo está presente")
	_check(not (poor_split["visible"] as Array).has(choice),
			"sin dinero la opción NO se ofrece")
	var blocked := 0
	for entry in poor_split["blocked"]:
		if String((entry as Dictionary).get("id", "")) == choice:
			blocked += 1
	_check(blocked == 1, "y sale en la lista de bloqueadas con su motivo")

	var rich = RUN.create("sin_nada", 5)
	rich.money = 100000
	var rich_split: Dictionary = NT.choices_visible(parent,
			NT.world_state(rich, {"faction": "arco_quemado"}))
	_check((rich_split["visible"] as Array).has(choice),
			"con dinero la opción sí se ofrece")
	var still_blocked := false
	for entry in rich_split["blocked"]:
		if String((entry as Dictionary).get("id", "")) == choice:
			still_blocked = true
	_check(not still_blocked, "y ya no está bloqueada")

	var no_state: Dictionary = NT.choices_visible(parent)
	_check((no_state["visible"] as Array).has(choice),
			"sin estado de mundo no se bloquea nada (se avisa)")

	# El saludo con `run` construye el estado y separa las opciones.
	var npc := {"label": "voz", "faction": "arco_quemado"}
	var greeting: Dictionary = NT.greeting(npc, 1234, {"run": rich,
			"faction": "arco_quemado", "theme": "arco_quemado"})
	_check(bool(greeting.get("ok", false)), "el saludo con partida sale")
	_check(String(greeting.get("relation_source", "")) == "run.reputation",
			"la relación sale de la reputación de la partida")
	_check(bool(greeting.get("world_state_given", false)),
			"el saludo avisa de que tiene estado de mundo")
	_check(int((greeting.get("available", {}) as Dictionary).get("evaluated", -1)) >= 0,
			"y evalúa lo que puede")
	_check((greeting.get("visible_choices", []) as Array).size()
			<= (greeting.get("choices", []) as Array).size(),
			"las visibles nunca pasan de las totales")


func _test_dialogue_effects() -> void:
	print("\n-- efectos del diálogo aplicados a la partida --")
	# Ítem: una línea que REGALA un ítem al jugador (ref.give_item, T_ME).
	var give_parent := "53869-Dialogue.mod"
	var give_node := "53885-Dialogue.mod"
	if DLG.node(give_parent).is_empty() or DLG.node(give_node).is_empty():
		_check(false, "el nodo de regalo (%s) sigue en dialogue.json" % give_node)
	else:
		_check(DLG.choices(give_parent).has(give_node),
				"la línea del regalo ofrece ese nodo")
		var refs: Array = DLG.refs(give_node).get("give_item", [])
		_check(not refs.is_empty(), "el nodo declara un ítem de regalo")
		var gift := String((refs[0] as Dictionary).get("id", "")) if not refs.is_empty() else ""
		var qty := int(((refs[0] as Dictionary).get("params", [1]) as Array)[0]) \
				if not refs.is_empty() else 1
		var run = RUN.create("chatarrero", 92)
		var before := run.stash_count(gift)
		var res: Dictionary = NT.apply_choice(give_parent, give_node, {"run": run})
		_check(bool(res.get("ok", false)), "el regalo se aplica")
		_check(bool(res.get("synced", false)), "y se vuelca a la partida")
		_check(run.stash_count(gift) == before + qty,
				"el ítem (%s ×%d) llega al baúl" % [gift, qty])
		_check((res.get("changes", []) as Array).size() > 0,
				"el resultado informa de lo que cambió")
		_check(run.log_text().contains("diálogo:"), "el diario apunta el diálogo")

	# Dinero: una línea que COBRA (DA_TAKE_MONEY).
	var pay_parent := "4577-dialogue-02.mod"
	var pay_node := "4578-dialogue-02.mod"
	if DLG.node(pay_node).is_empty():
		_check(false, "el nodo de cobro (%s) sigue en dialogue.json" % pay_node)
	else:
		var expected := _money_delta(pay_node)
		_check(expected != 0, "el nodo de cobro mueve dinero (%+d)" % expected)
		var payer = RUN.create("chatarrero", 93)
		payer.money = 5000
		var money_before := int(payer.money)
		var paid: Dictionary = NT.apply_choice(pay_parent, pay_node, {"run": payer})
		_check(bool(paid.get("ok", false)), "el cobro se aplica")
		_check(int(payer.money) == money_before + expected,
				"el dinero de la partida cambia lo que dice el efecto")
		var broke = RUN.create("sin_nada", 93)
		broke.money = 0
		var refused: Dictionary = NT.apply_choice(pay_parent, pay_node, {"run": broke})
		_check(not bool(refused.get("ok", true)),
				"sin dinero el cobro no se aplica (transacción entera)")
		_check(int(broke.money) == 0, "y no deja la partida a medias")

	# Reputación: una línea que cambia relaciones (ref.change_relations).
	var rel_parent := "51002-Dialogue.mod"
	var rel_node := "51005-Dialogue.mod"
	if DLG.node(rel_node).is_empty():
		_check(false, "el nodo de reputación (%s) sigue en dialogue.json" % rel_node)
	else:
		var changes: Array = DLG.refs(rel_node).get("change_relations", [])
		_check(not changes.is_empty(), "el nodo declara facciones a cambiar")
		var target := String((changes[0] as Dictionary).get("id", ""))
		var delta := int(((changes[0] as Dictionary).get("params", [0]) as Array)[0])
		# El efecto habla en id MEDIDO; la partida guarda por facción del TEMA si
		# hay puente declarado (así lo lee el viaje). Se comprueba la misma regla.
		var theme_equiv: String = NT._theme_for_measured(target)
		var store_key := theme_equiv if theme_equiv != "" else target
		var social = RUN.create("chatarrero", 94)
		var res2: Dictionary = NT.apply_choice(rel_parent, rel_node, {"run": social})
		_check(bool(res2.get("ok", false)), "el cambio de reputación se aplica")
		_check(int(social.reputation_of(store_key)) == clampi(delta, -100, 100),
				"la reputación con %s queda en %+d (clave %s)" % [target, delta,
						store_key])
		if theme_equiv != "":
			_check(social.reputation.has(theme_equiv),
					"y se guarda en la facción del tema (%s)" % theme_equiv)
		else:
			_check(social.reputation.has(target), "y se guarda en la facción medida")
		_check(not (res2.get("changes", []) as Array).is_empty(),
				"el resultado trae el cambio")

	# Sin partida no se toca un `RunState`: el efecto solo cambia el `world`.
	var world := {"money": 1000, "faction_relations": {}}
	var lonely: Dictionary = NT.apply_choice(pay_parent, pay_node,
			{"world": world, "player_faction": "player"})
	_check(bool(lonely.get("ok", true)), "con `world` suelto el efecto también se aplica")
	_check(not bool(lonely.get("synced", true)), "pero no dice haber sincronizado")


# --- 4. guardado -------------------------------------------------------------

func _test_save_keeps_applied() -> void:
	print("\n-- el guardado conserva lo aplicado --")
	_cleanup()
	var run = RUN.create("chatarrero", 95)
	run.money = 5000
	run.reputation["arco_quemado"] = -40
	# Un ítem de regalo, un cobro y un cambio de reputación.
	NT.apply_choice("53869-Dialogue.mod", "53885-Dialogue.mod", {"run": run})
	NT.apply_choice("4577-dialogue-02.mod", "4578-dialogue-02.mod", {"run": run})
	var rel: Dictionary = NT.apply_choice("51002-Dialogue.mod", "51005-Dialogue.mod",
			{"run": run})
	_check(bool(rel.get("ok", false)), "la partida acumula los tres efectos")
	var money_before := int(run.money)
	var stash_count := int(run.stash_count("basic_first_aid_kit"))
	var rep_ninjas := int(run.reputation_of("flotsam_ninjas"))
	var rep_holy := int(run.reputation_of("the_holy_nation"))

	var saved: Dictionary = run.save(MAIN)
	_check(bool(saved.get("ok", false)), "la partida se guarda")
	var loaded: Dictionary = RUN.load_run(MAIN)
	_check(bool(loaded.get("ok", false)), "y se carga")
	if not bool(loaded.get("ok", false)):
		return
	var back = loaded["run"]
	_check(int(back.money) == money_before, "el dinero aplicado sobrevive")
	_check(int(back.stash_count("basic_first_aid_kit")) == stash_count,
			"el ítem del diálogo sobrevive")
	_check(int(back.reputation_of("flotsam_ninjas")) == rep_ninjas,
			"la reputación que bajó sobrevive")
	_check(int(back.reputation_of("the_holy_nation")) == rep_holy,
			"y la que subió también")
	_check(int(back.stash_count("basic_first_aid_kit")) > 0,
			"el baúl no se queda vacío al cargar")


# --- 4. prótesis del origen --------------------------------------------------

func _test_prosthetics() -> void:
	print("\n-- prótesis del origen: instalar en campaña --")
	var origin = RUN.create("chatarrero", 101)
	_check(origin.prosthetics.size() == 1,
			"el Chatarrero arranca con una prótesis pendiente")
	var entry = origin.prosthetics[0]
	var origin_id := String((entry as Dictionary).get("id", ""))
	_check(not PX.has(origin_id),
			"el id del origen (%s) no está en el catálogo" % origin_id)
	var resolved := LOOP.prosthetic_id_for(entry)
	_check(PX.has(resolved), "se resuelve a una pieza del catálogo (%s)" % resolved)
	_check(PX.part_of(resolved) == String((entry as Dictionary).get("slot", "")),
			"y es de la parte que declara el origen (%s)" % PX.part_of(resolved))

	# Oferta antes de amputar: sale, pero avisa de que la parte está sana.
	var healthy_offers: Array = LOOP.prosthetic_offers(origin)
	var origin_offer: Dictionary = {}
	for raw in healthy_offers:
		if String((raw as Dictionary).get("source", "")) == "origen":
			origin_offer = raw
	_check(not origin_offer.is_empty(), "la prótesis del origen se ofrece")
	_check(not bool(origin_offer.get("can_attach", true)),
			"con el brazo sano no se puede instalar")
	_check(String(origin_offer.get("reason", "")).contains("sana"),
			"y el motivo dice que la parte está sana")

	# Amputar el brazo izquierdo con las banderas reales de `take_hit`.
	var fighter = origin.p1()
	var base_capacity := float(fighter.part_max["left_arm"])
	var attack_before: float = fighter.effective_skill("attack")
	_sever(fighter, "left_arm")
	_check(fighter.is_severed("left_arm"), "el brazo queda amputado")
	var offers: Array = LOOP.prosthetic_offers(origin)
	_check(offers.size() == 1, "tras amputar queda 1 prótesis instalable")
	if offers.is_empty():
		return
	_check(String((offers[0] as Dictionary).get("id", "")) == resolved,
			"la oferta es la pieza resuelta")
	_check(bool((offers[0] as Dictionary).get("can_attach", false)),
			"con engineer 10 la chatarra no pide skill")
	_check(int((offers[0] as Dictionary).get("qty", 0)) == 1,
			"queda una unidad (la del origen)")

	var res: Dictionary = LOOP.install_prosthetic(origin, resolved)
	_check(bool(res.get("ok", false)), "la prótesis se instala")
	_check(String(fighter.prosthetic_of("left_arm")) == resolved,
			"queda puesta en el brazo izquierdo")
	_check(origin.prosthetics.is_empty(), "sale de la lista del origen")
	_check(float(fighter.part_max["left_arm"]) > base_capacity,
			"el miembro gana capacidad (%.0f → %.0f)" % [base_capacity,
					float(fighter.part_max["left_arm"])])
	_check(is_equal_approx(fighter.effective_skill("attack"),
			attack_before * (1.0 - PX.skill_penalty(resolved))),
			"la penalización de skills físicas se aplica en effective_skill")
	_check(LOOP.prosthetics_text(origin).contains(resolved),
			"el HUD del campamento pinta la prótesis activa")
	_check(LOOP.prosthetics_text(origin).contains("skills físicas"),
			"y su penalización")
	_check(LOOP.prosthetic_offers(origin).is_empty(),
			"ya no queda nada que instalar")

	# No se instala dos veces en la misma parte, y no se gasta la pieza.
	origin.stash_add(resolved, 1)
	var twice: Dictionary = LOOP.install_prosthetic(origin, resolved)
	_check(not bool(twice.get("ok", true)),
			"no se instala una segunda prótesis en la misma parte")
	_check(String(twice.get("error", "")).contains("ya lleva"),
			"el mensaje dice que la parte ya lleva una")
	_check(origin.stash_count(resolved) == 1, "y la pieza del baúl no se consume")

	# Parte sana: rechazo y nada gastado.
	var healthy = RUN.create("chatarrero", 102)
	healthy.stash_add("scrap_left_leg", 1)
	var sana: Dictionary = LOOP.install_prosthetic(healthy, "scrap_left_leg")
	_check(not bool(sana.get("ok", true)), "en una parte sana no se instala")
	_check(String(sana.get("error", "")).contains("sana"),
			"el mensaje dice que la parte está sana")
	_check(healthy.stash_count("scrap_left_leg") == 1, "y no se gasta la pieza")

	# Ingeniería insuficiente: el preset 30 tiene engineer 10 e industrial pide 25.
	var rookie = RUN.create("chatarrero", 103)
	_sever(rookie.p1(), "left_arm")
	rookie.stash_add("industrial_left_arm", 1)
	var poor: Dictionary = LOOP.install_prosthetic(rookie, "industrial_left_arm")
	_check(not bool(poor.get("ok", true)),
			"sin engineer suficiente no se instala")
	_check(String(poor.get("error", "")).contains("insuficiente"),
			"el mensaje lo explica (%s)" % String(poor.get("error", "")))
	_check(not rookie.p1().has_prosthetic("left_arm"),
			"la parte sigue sin prótesis")
	_check(rookie.stash_count("industrial_left_arm") == 1,
			"y la pieza sigue en el baúl")

	# Pierna: sin pierna no se anda; con la prótesis de chatarra, sí (×0.85).
	var leg = RUN.create("chatarrero", 104)
	var leg_fighter = leg.p1()
	var base_move := float(leg_fighter.move_speed_factor())
	_sever(leg_fighter, "right_leg")
	_check(is_equal_approx(leg_fighter.move_speed_factor(), 0.0),
			"una pierna amputada deja el movimiento en 0")
	leg.stash_add("scrap_right_leg", 1)
	var leg_res: Dictionary = LOOP.install_prosthetic(leg, "scrap_right_leg")
	_check(bool(leg_res.get("ok", false)), "la pierna de chatarra se instala")
	_check(leg_fighter.move_speed_factor() > 0.0, "con la pierna vuelve a andar")
	_check(leg.stash_count("scrap_right_leg") == 0,
			"la pieza del baúl desaparece (se consumió)")
	_check(is_equal_approx(leg_fighter.move_speed_factor(),
			base_move * PX.move_factor("scrap_right_leg")),
			"y paga el ×%.2f de velocidad de la chatarra"
					% PX.move_factor("scrap_right_leg"))

	# Round-trip: la prótesis puesta viaja en `combat` y vuelve.
	var saved: Dictionary = leg.save(PROSTHETIC_SAVE)
	_check(bool(saved.get("ok", false)), "la partida con prótesis se guarda")
	var loaded: Dictionary = RUN.load_run(PROSTHETIC_SAVE)
	_check(bool(loaded.get("ok", false)), "y se carga")
	if not bool(loaded.get("ok", false)):
		return
	var back = loaded.get("run")
	_check(String(back.p1().prosthetic_of("right_leg")) == "scrap_right_leg",
			"al cargar, la prótesis sigue puesta")
	_check(is_equal_approx(float(back.p1().part_max["right_leg"]),
			float(leg_fighter.part_max["right_leg"])),
			"la capacidad del miembro sobrevive")
	_check(is_equal_approx(back.p1().move_speed_factor(),
			leg_fighter.move_speed_factor()),
			"y la penalización de velocidad, también")
	_check(back.p1().is_severed("right_leg"),
			"la parte sigue marcada como amputada (anatomía)")
	_check((back.prosthetics as Array).size() == (leg.prosthetics as Array).size(),
			"la lista de pendientes del origen no se toca al guardar")


# --- 5. campamento -----------------------------------------------------------

func _test_camp() -> void:
	print("\n-- campamento: tienda, diálogo y prótesis en runtime --")
	var camp = CAMP_SCENE.instantiate()
	root.add_child(camp)
	await process_frame
	camp.run = RUN.create("chatarrero", 96)
	camp.run.money = 100000
	camp.open_shop()
	_check(camp.mode == "shop", "la tecla de compra abre la tienda")
	var real := 0
	for raw in camp.shop:
		if String((raw as Dictionary).get("source", "")) == "shop":
			real += 1
	_check(real > 0, "la tienda del campamento usa las listas medidas (%d)" % real)
	_check(camp.hud.text.contains("TIENDA"), "el HUD pinta la tienda")
	var bought: Dictionary = camp.buy_offer(0)
	_check(bool(bought.get("ok", false)), "se compra desde el campamento")
	_check(not camp.shop_stock.is_empty(), "el campamento lleva el libro de existencias")

	camp.mode = "camp"
	# El saludo es determinista por semilla y día: se busca un día con opciones
	# disponibles (hay nodos sin salida en el grafo medido).
	var found := false
	for day in range(1, 31):
		camp.run.day = day
		camp.open_talk()
		if camp.mode == "talk" and not camp.talk_options.is_empty():
			found = true
			break
	_check(found, "la tecla de hablar abre un diálogo con opciones")
	_check(String(camp.talk_faction) != "sin facción",
			"el PNJ es la facción del pueblo (%s)" % camp.talk_faction)
	_check(camp.hud.text.contains("HABLAR"), "el HUD pinta el diálogo")
	_check(camp.hud.text.contains("reputación:"), "y la reputación con el pueblo")
	if found:
		var option: Dictionary = camp.talk_options[0]
		_check(String(option.get("label", "")) != "", "la opción tiene etiqueta propia")
		var chosen: Dictionary = camp.choose_talk_option(0)
		_check(chosen.has("ok"), "responder devuelve el resultado del efecto")
	# ESC solo cierra la charla: se fuerza el modo para no cerrar el árbol.
	camp.mode = "talk"
	camp._on_escape()
	_check(camp.mode == "camp", "ESC corta la charla")

	# Prótesis en el campamento (tecla 9): brazo amputado + pieza del origen.
	camp.run = RUN.create("chatarrero", 105)
	var camp_fighter = camp.run.p1()
	_sever(camp_fighter, "left_arm")
	camp.open_prosthetics()
	_check(camp.mode == "prosthetic", "la tecla 9 abre la lista de prótesis")
	_check(camp.hud.text.contains("PRÓTESIS"), "el HUD pinta el modo PRÓTESIS")
	_check(camp.prosthetic_options.size() == 1, "hay una prótesis instalable")
	if not camp.prosthetic_options.is_empty():
		var installed: Dictionary = camp.choose_prosthetic(0)
		_check(bool(installed.get("ok", false)), "se instala desde el campamento")
		_check(camp.mode == "camp", "vuelve al campamento tras instalar")
		_check(camp.hud.text.contains("prótesis activas:"),
				"el HUD pinta la prótesis activa")
		_check(camp.hud.text.contains("skills físicas"),
				"y su penalización")
		_check(camp.run.prosthetics.is_empty(),
				"la pendiente ya no se lista")
	camp.queue_free()
	await process_frame


# --- utilidades --------------------------------------------------------------

## Amputa una parte con las banderas reales de `take_hit` (el golpe pasa de la
## capacidad del miembro), como hace `test_prosthetics.gd`.
func _sever(fighter, part: String) -> void:
	var dmg := {"total": float(fighter.part_max[part]) + 1.0, "cut": 0.0}
	fighter.take_hit(dmg, part, 1.0)

## Delta de dinero que aplica un nodo con sus efectos `DA_TAKE_MONEY` (8) /
## `DA_GIVE_MONEY` (9). 0 si no mueve dinero.
func _money_delta(node_id: String) -> int:
	var total := 0
	for effect in DLG.effects(node_id):
		if not (effect is Dictionary):
			continue
		var action_id := String((effect as Dictionary).get("action", ""))
		var name := int(DLG.effect(action_id).get("name", -1))
		var params: Array = (effect as Dictionary).get("params", []) \
				if (effect as Dictionary).get("params", []) is Array else []
		if params.is_empty():
			continue
		if name == 8:
			total -= int(params[0])
		elif name == 9:
			total += int(params[0])
	return total


func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("  [OK] " + label)
	else:
		failures += 1
		print("  FALLO  " + label)


## Ayuda para el bucle de agotar existencias: no cuenta check, solo evita ruido.
func _noop() -> void:
	pass


func _cleanup() -> void:
	for path in PATHS:
		RUN.clear(String(path))
