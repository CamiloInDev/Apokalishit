extends SceneTree
## Test headless del MODO PARTIDA (carril BO, "inicio solo").
##
##   godot --headless --path game -s scripts/test_run_state.gd
##
## Cubre la capa de partida por encima de la arena:
##   - `origins.json`: los 3 orígenes ("Sin nada", "Deudor", "Chatarrero"),
##     texto propio (sin Kenshi), validación contra las tablas medidas, equipo,
##     dinero, reputación y prótesis sin bonificación (carril BP).
##   - `RunState.create()`: dinero/gear/roster inicial de cada origen, semilla
##     determinista y `null` con un id desconocido.
##   - guardado `run_v1`: ida/vuelta con sobre + un `GameState` v2 por luchador
##     (dinero, día, roster, baúl, heridas, prótesis, origen), `created`
##     conservado y doble pasada estable.
##   - validación al cargar: JSON corrupto, vacío, versión mala, roster sin
##     `p1`, dinero negativo, inventario con cantidad 0, luchador que falta ->
##     `{ok:false}` sin devolver una partida a medias.
##   - venta del botín y compra con los precios de `Economy` (y sin alcanzar).
##   - reclutamiento: oferta determinista, no paga si falta dinero, paga y entra
##     con su `Fighter`, tope de roster y "campamento lleno".
##   - tratamiento con venda/botiquín del baúl (y sin item).
##   - fin de pelea: botín al baúl, día +1, heridas persistentes, descanso.
##   - muerte de P1: cierra la partida con resumen (días, peleas, muertes).
##   - campamento headless: la escena carga, monta el rig y el HUD, abre la
##     tienda, lanza la pelea y cierra la partida si el activo muere.
##
## Todas las rutas son `user://test_run_*` y se limpian al empezar y al terminar.

const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const ORIGINS := preload("res://scripts/origins.gd")
const F := preload("res://scripts/fighter.gd")
const ECON := preload("res://scripts/economy.gd")
const CAMP_SCENE := preload("res://scenes/camp.tscn")

const MAIN := "user://test_run.json"
const SECOND := "user://test_run_second.json"
const CORRUPT := "user://test_run_corrupt.json"
const EMPTY := "user://test_run_empty.json"
const BAD_VERSION := "user://test_run_bad_version.json"
const PATHS := [MAIN, SECOND, CORRUPT, EMPTY, BAD_VERSION]
const TOL := 1e-3

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== modo partida (origen, campamento y bucle) ==")
	_cleanup()
	_check(ORIGINS.data().get("ok", false), "origins.json carga")
	_test_origins_data()
	_test_origin_starts()
	_test_prosthetics()
	_test_save_roundtrip()
	_test_corrupt_and_validation()
	_test_sell()
	_test_buy()
	_test_recruit()
	_test_treat()
	_test_finish_battle()
	_test_death()
	_test_rest()
	_test_battle_setup()
	await process_frame
	await _test_camp_scene()
	_cleanup()

	var leftovers := 0
	for path in PATHS:
		if RUN.exists(String(path)):
			leftovers += 1
	_check(leftovers == 0, "la suite deja user:// limpio")

	if failures == 0:
		print("\n== MODO PARTIDA OK (%d checks) ==" % checks)
	else:
		print("\n== FALLOS MODO PARTIDA: %d de %d checks ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


# --- orígenes ----------------------------------------------------------------

func _test_origins_data() -> void:
	print("\n-- origins.json --")
	var ids: Array = ORIGINS.ids()
	ids.sort()
	var expected := ["chatarrero", "deudor", "sin_nada"]
	_check(ids == expected, "hay exactamente los 3 orígenes pedidos (%s)" % str(ids))
	var validated: Dictionary = ORIGINS.validate_all()
	_check(bool(validated.get("ok", false)), "validate_all() verde: %s"
			% str(validated.get("errors", [])))
	_check(int(validated.get("checked", 0)) >= 10, "valida orígenes, roles, tienda y nombres")
	_check(ORIGINS.origin("sin_nada").get("text", []).size() >= 3,
			"cada origen trae al menos 3 líneas de texto propio")
	var banned := 0
	for origin in ORIGINS.all():
		for line in (origin as Dictionary).get("text", []):
			if String(line).to_lower().contains("kenshi"):
				banned += 1
	_check(banned == 0, "ningún texto de origen menciona Kenshi")

	var sin_nada: Dictionary = ORIGINS.origin("sin_nada")
	var deudor: Dictionary = ORIGINS.origin("deudor")
	var chatarrero: Dictionary = ORIGINS.origin("chatarrero")
	_check(int(sin_nada.get("start_money", -1)) == 0, "Sin nada: 0 de dinero")
	_check(String((sin_nada.get("gear", {}) as Dictionary).get("weapon", "x")) == "",
			"Sin nada: sin arma")
	_check(((sin_nada.get("gear", {}) as Dictionary).get("armor", []) as Array).is_empty(),
			"Sin nada: sin armadura")
	_check(int(deudor.get("start_money", -1)) == 50, "Deudor: 50 de dinero")
	_check(String((deudor.get("gear", {}) as Dictionary).get("weapon", "")) != "",
			"Deudor: arma (mala)")
	_check(float((deudor.get("reputation", {}) as Dictionary).get("la_contaduria", 0)) < 0,
			"Deudor: La Contaduría lo busca (reputación negativa)")
	_check(int(chatarrero.get("start_money", -1)) == 120, "Chatarrero: 120 de dinero")
	_check(String((chatarrero.get("gear", {}) as Dictionary).get("weapon", "")) != "",
			"Chatarrero: herramienta")
	_check((chatarrero.get("prosthetics", []) as Array).size() == 1,
			"Chatarrero: una prótesis de chatarra")
	for origin in ORIGINS.all():
		_check(((origin as Dictionary).get("first_fight", {}) as Dictionary).has("label"),
				"%s: first_fight con etiqueta" % String((origin as Dictionary).get("id", "")))

	var roles: Dictionary = ORIGINS.recruit_roles()
	_check(roles.size() >= 3, "hay al menos 3 roles de recluta")
	_check(ORIGINS.shop().size() >= 4, "la tienda del campamento trae lista corta")


func _test_origin_starts() -> void:
	print("\n-- arranque de cada origen --")
	for origin_id in ORIGINS.ids():
		var run = RUN.create(String(origin_id), 1234)
		_check(run != null, "%s: RunState.create" % String(origin_id))
		if run == null:
			continue
		var origin: Dictionary = ORIGINS.origin(String(origin_id))
		_check(run.day == 1, "%s: día 1" % String(origin_id))
		_check(run.money == int(origin.get("start_money", -1)),
				"%s: dinero inicial %d" % [String(origin_id), int(origin.get("start_money", 0))])
		_check(run.roster.size() == 1, "%s: roster de 1 (solo P1)" % String(origin_id))
		_check(run.roster[0].get("slot", "") == RUN.ACTIVE_SLOT,
				"%s: el activo es el slot p1" % String(origin_id))
		var p1 = run.p1()
		_check(p1 != null, "%s: P1 existe" % String(origin_id))
		var gear: Dictionary = origin.get("gear", {})
		_check(p1.weapon_id == String(gear.get("weapon", "")),
				"%s: arma inicial" % String(origin_id))
		_check(p1.armor_by_slot.size() == (gear.get("armor", []) as Array).size(),
				"%s: armadura inicial" % String(origin_id))
		_check(p1.hp > 0.0 and is_equal_approx(p1.hp, p1.max_hp),
				"%s: P1 empieza entero" % String(origin_id))
		_check(p1.skills.size() >= 20, "%s: skills del preset cargadas" % String(origin_id))
		_check(run.origin_id == String(origin_id), "%s: origin_id guardado" % String(origin_id))
		_check(run.prosthetics.size() == (origin.get("prosthetics", []) as Array).size(),
				"%s: prótesis del origen" % String(origin_id))

	_check(RUN.create("no_existe", 1) == null, "un origen desconocido no crea partida")
	var a = RUN.create("deudor", 999)
	var b = RUN.create("deudor", 999)
	_check(a.seed == b.seed and a.money == b.money and a.p1().weapon_id == b.p1().weapon_id,
			"misma semilla -> mismo arranque")


func _test_prosthetics() -> void:
	print("\n-- prótesis sin efecto (carril BP) --")
	var run = RUN.create("chatarrero", 7)
	var p1 = run.p1()
	var reference = RUN.make_fighter("referencia", "iron_stick", ["worn_out_shorts"],
			"30", "", 7)
	_check(is_equal_approx(p1.attack_skill_effective(),
			reference.attack_skill_effective()),
			"la prótesis no cambia la skill de ataque")
	_check(is_equal_approx(p1.move_speed_factor(), reference.move_speed_factor()),
			"la prótesis no cambia la velocidad")
	_check(float(p1.part_damage.get("left_arm", -1.0)) == 0.0,
			"el brazo con prótesis no lleva daño")
	_check(float((run.prosthetics[0] as Dictionary).get("bonus", 1.0)) == 0.0,
			"la prótesis guarda bonus 0")
	_check(String((run.prosthetics[0] as Dictionary).get("id", "")) != ""
			and not (run.prosthetics[0] as Dictionary).is_empty(),
			"la prótesis trae un id instalable")


# --- guardado ----------------------------------------------------------------

func _test_save_roundtrip() -> void:
	print("\n-- guardado run_v1: ida y vuelta --")
	var run = RUN.create("deudor", 777)
	run.money = 640
	run.reputation["la_contaduria"] = -35
	run.stash_add("steel_bars", 3)
	run.stash_add("dried_meat", 1)
	run.p1().take_hit(_damage(22.0, 12.0), "chest")
	run.day = 4
	run.battles = 2
	run.won = 1
	run.lost = 1
	var offer: Dictionary = LOOP.recruit_offer(run)
	run.money = int(offer.get("price", 0)) + 100
	var hired: Dictionary = LOOP.recruit(run, offer)
	_check(bool(hired.get("ok", false)), "se puede reclutar antes de guardar")
	_check(run.roster.size() == 2, "el roster tiene 2 antes de guardar")
	var hp_before: float = run.p1().hp
	var chest_before: float = float(run.p1().part_damage.get("chest", 0.0))

	var saved: Dictionary = run.save(MAIN)
	_check(bool(saved.get("ok", false)), "save() -> ok (%s)" % String(saved.get("message", "")))
	_check(int(saved.get("fighters", 0)) == 2, "save() escribe un archivo por luchador")
	_check(RUN.exists(MAIN), "el sobre existe en disco")
	_check(RUN.exists(RUN.fighter_path(MAIN, "p1")), "el luchador p1 existe en disco")

	var loaded: Dictionary = RUN.load_run(MAIN)
	_check(bool(loaded.get("ok", false)), "load_run() -> ok (%s)"
			% String(loaded.get("message", "")))
	var run2 = loaded.get("run")
	_check(run2 != null, "load_run() devuelve una partida")
	if run2 == null:
		return
	_check(run2.origin_id == "deudor", "se conserva el origen")
	_check(run2.day == 4, "se conserva el día")
	_check(run2.money == run.money, "se conserva el dinero")
	_check(run2.roster.size() == 2, "se conserva el roster")
	_check(run2.roster[0].get("name") == run.roster[0].get("name"),
			"se conserva el nombre del activo")
	_check(run2.roster[1].get("name") == String(offer.get("name", "")),
			"se conserva el nombre del recluta")
	_check(run2.roster[1].get("faction") == String(offer.get("faction", "")),
			"se conserva la facción del recluta")
	_check(run2.stash_count("steel_bars") == 3, "se conserva el baúl")
	_check(run2.prosthetics.size() == 0, "Deudor no trae prótesis")
	_check(absf(run2.p1().hp - hp_before) < TOL, "se conserva la vida de P1")
	_check(absf(float(run2.p1().part_damage.get("chest", 0.0)) - chest_before) < TOL,
			"se conservan las heridas por parte")
	_check(run2.p1().weapon_id == run.p1().weapon_id, "se conserva el arma")
	_check(run2.p1().armor_set_text() == run.p1().armor_set_text(),
			"se conserva el set de armadura")
	_check(run2.p1().skills.size() >= 20, "el recluta conserva sus skills")
	_check(int(run2.battles) == 2 and int(run2.won) == 1 and int(run2.lost) == 1,
			"se conservan las cuentas de pelea")
	_check(run2.reputation_of("la_contaduria") < 0.0, "se conserva la reputación")

	var created := String(saved.get("created", ""))
	var again: Dictionary = run2.save(SECOND)
	_check(bool(again.get("ok", false)), "se puede volver a guardar")
	_check(String(again.get("created", "")) == created, "created se conserva al re-guardar")
	var third: Dictionary = RUN.load_run(SECOND)
	_check(bool(third.get("ok", false)), "el segundo guardado carga")
	var run3 = third.get("run")
	_check(run3 != null and JSON.stringify(run3.serialize_shell().get("roster"))
			== JSON.stringify(run2.serialize_shell().get("roster")),
			"el roster es estable tras dos pasadas")

	_check(RUN.clear(MAIN), "clear() borra la partida y sus luchadores")
	_check(not RUN.exists(MAIN), "después de clear no queda el sobre")
	_check(not RUN.exists(RUN.fighter_path(MAIN, "p1")), "tampoco el archivo de P1")


func _test_corrupt_and_validation() -> void:
	print("\n-- validación al cargar --")
	var missing: Dictionary = RUN.load_run("user://test_run_nunca.json")
	_check(not bool(missing.get("ok", true)), "archivo ausente -> ok false")
	_check(String(missing.get("error", "")) == "no_existe", "error 'no_existe'")

	_write(CORRUPT, "{ roto")
	var corrupt: Dictionary = RUN.load_run(CORRUPT)
	_check(not bool(corrupt.get("ok", true)), "JSON corrupto -> ok false")
	_check(String(corrupt.get("error", "")) == "json_invalido", "error 'json_invalido'")
	_check(corrupt.get("run") == null, "un JSON corrupto no devuelve partida")

	_write(EMPTY, "   ")
	var empty: Dictionary = RUN.load_run(EMPTY)
	_check(not bool(empty.get("ok", true)), "archivo vacío -> ok false")

	var run = RUN.create("sin_nada", 42)
	var shell: Dictionary = run.serialize_shell()
	var cases := [
		["version", func(s): s["version"] = "run_v9"],
		["roster", func(s): s["roster"] = []],
		["p1 primero", func(s): s["roster"][0]["slot"] = "r9"],
		["dinero negativo", func(s): s["money"] = -1],
		["inventario 0", func(s): s["inventory"] = {"steel_bars": 0}],
		["día 0", func(s): s["day"] = 0],
		["prótesis mala", func(s): s["prosthetics"] = [{"slot": "cola", "id": "x"}]],
	]
	for entry in cases:
		var broken: Dictionary = shell.duplicate(true)
		(entry[1] as Callable).call(broken)
		_write(BAD_VERSION, JSON.stringify(broken))
		var res: Dictionary = RUN.load_run(BAD_VERSION)
		_check(not bool(res.get("ok", true)), "rechaza %s" % String(entry[0]))
		_check(res.get("run") == null, "%s: no devuelve partida a medias" % String(entry[0]))

	# Luchador que falta: el sobre se lee, pero el roster no se puede cargar.
	var ok_save: Dictionary = run.save(MAIN)
	_check(bool(ok_save.get("ok", false)), "se guarda para probar el archivo que falta")
	DirAccess.remove_absolute(RUN.fighter_path(MAIN, "p1"))
	var partial: Dictionary = RUN.load_run(MAIN)
	_check(not bool(partial.get("ok", true)), "sin el archivo de p1 -> ok false")
	_check(String(partial.get("error", "")) == "luchador_no_cargado",
			"error 'luchador_no_cargado'")


# --- economía ----------------------------------------------------------------

func _test_sell() -> void:
	print("\n-- venta del botín --")
	var run = RUN.create("sin_nada", 3)
	run.stash_add("steel_bars", 2)
	run.stash_add("dried_meat", 1)
	run.stash_add("armoured_rags", 1)
	var expected := 0
	for entry in [["steel_bars", 2], ["dried_meat", 1], ["armoured_rags", 1]]:
		var price: Dictionary = LOOP.sell_price(String(entry[0]))
		expected += int(price.get("sell", 0)) * int(entry[1])
	var before := int(run.money)
	var res: Dictionary = LOOP.sell_loot(run)
	_check(bool(res.get("ok", false)), "sell_loot() -> ok")
	_check(int(res.get("total", -1)) == expected, "el total es Σ precio de venta × cantidad")
	_check(int(run.money) == before + expected, "el dinero sube exactamente el total")
	_check(run.inventory.is_empty(), "el baúl queda vacío tras vender")
	_check((res.get("sold", []) as Array).size() == 3, "se venden los 3 tipos")
	var empty: Dictionary = LOOP.sell_loot(run)
	_check(not bool(empty.get("ok", true)), "vender un baúl vacío -> ok false")


func _test_buy() -> void:
	print("\n-- compra del campamento --")
	var run = RUN.create("chatarrero", 4)
	var offers: Array = LOOP.shop_offers(run)
	_check(offers.size() >= 4, "la tienda trae al menos 4 ofertas")
	var priced := true
	for offer in offers:
		if int((offer as Dictionary).get("unit_price", 0)) <= 0:
			priced = false
	_check(priced, "todas las ofertas tienen precio de `Economy`")
	run.money = 100000
	var first: Dictionary = offers[0]
	var money_before := int(run.money)
	var bought: Dictionary = LOOP.buy(run, first)
	_check(bool(bought.get("ok", false)), "con dinero, comprar -> ok")
	_check(int(run.money) == money_before - int(first.get("total", 0)),
			"el dinero baja el total de la oferta")
	_check(run.stash_count(String(first.get("stored_id", ""))) == int(first.get("qty", 1)),
			"el item entra al baúl")
	run.money = 0
	var poor: Dictionary = LOOP.buy(run, offers[1])
	_check(not bool(poor.get("ok", true)), "sin dinero, comprar -> ok false")
	_check(String(poor.get("error", "")).contains("no alcanza"), "el error dice que no alcanza")
	_check(run.stash_count(String(offers[1].get("stored_id", ""))) == 0,
			"sin dinero no entra nada al baúl")
	var bogus := {"id": "no_existe", "stored_id": "no_existe", "qty": 1, "total": 1}
	run.money = 100
	var bad: Dictionary = LOOP.buy(run, bogus)
	_check(not bool(bad.get("ok", true)), "un id desconocido no se compra")
	_check(int(run.money) == 100, "un id desconocido no cobra")

	# Autoequipado: Sin nada compra su primera arma y sale armado del campamento.
	var fresh = RUN.create("sin_nada", 44)
	fresh.money = 100000
	var stick_offer: Dictionary = {}
	for offer in LOOP.shop_offers(fresh):
		if String((offer as Dictionary).get("stored_id", "")) == "iron_stick":
			stick_offer = offer
	_check(not stick_offer.is_empty(), "la tienda vende un arma barata")
	var armed: Dictionary = LOOP.buy(fresh, stick_offer)
	_check(bool(armed.get("equipped", false)), "comprar un arma la equipa si no hay")
	_check(fresh.p1().weapon_id == "iron_stick", "P1 queda armado con la barra")
	_check(fresh.stash_count("iron_stick") == 0, "el arma equipada no queda en el baúl")

	fresh.stash_add("armoured_rags@40", 1)
	var equipped: Dictionary = LOOP.equip_from_stash(fresh, "armoured_rags@40")
	_check(bool(equipped.get("ok", false)), "equip_from_stash equipa del baúl")
	_check(fresh.p1().armor_by_slot.has("body"), "la armadura entra en el slot body")
	_check(fresh.stash_count("armoured_rags@40") == 0, "la pieza equipada sale del baúl")
	fresh.stash_add("steel_bars", 1)
	var no_equip: Dictionary = LOOP.equip_from_stash(fresh, "steel_bars")
	_check(not bool(no_equip.get("ok", true)), "un material no se equipa")
	_check(fresh.stash_count("steel_bars") == 1, "lo que no se equipa vuelve al baúl")


# --- reclutamiento -----------------------------------------------------------

func _test_recruit() -> void:
	print("\n-- reclutamiento --")
	var run = RUN.create("sin_nada", 5)
	var offer: Dictionary = LOOP.recruit_offer(run)
	_check(bool(offer.get("ok", false)), "recruit_offer() -> ok")
	_check(int(offer.get("price", 0)) > 0, "la oferta tiene precio")
	_check(String(offer.get("name", "")) != "", "la oferta tiene nombre propio")
	_check(String(offer.get("faction", "")) != "", "la oferta tiene facción del tema")
	_check(int(run.money) == 0, "Sin nada empieza sin dinero")
	var poor: Dictionary = LOOP.recruit(run, offer)
	_check(not bool(poor.get("ok", true)), "sin dinero no se recluta")
	_check(run.roster.size() == 1, "el roster no cambia al fallar")

	run.money = int(offer.get("price", 0))
	var hired: Dictionary = LOOP.recruit(run, offer)
	_check(bool(hired.get("ok", false)), "pagando, el recluta entra")
	_check(run.roster.size() == 2, "el roster pasa a 2")
	_check(int(run.money) == 0, "el dinero baja al precio de la oferta")
	_check(int(run.offers_made) == 1, "la oferta consumida cuenta")
	var member: Dictionary = hired.get("member", {})
	var fighter = member.get("fighter")
	_check(fighter != null, "el recluta trae su Fighter")
	_check(not fighter.weapon.is_empty(), "el recluta trae arma")
	_check(fighter.faction_id == String(offer.get("faction", "")),
			"el recluta lleva la facción del tema")
	_check(fighter.skills.size() >= 20, "el recluta trae skills medidas")

	# Determinismo: misma semilla + mismo offers_made -> mismo nombre y rol.
	var twin = RUN.create("sin_nada", 5)
	var offer2: Dictionary = LOOP.recruit_offer(twin)
	_check(String(offer2.get("name", "")) == String(offer.get("name", ""))
			and String(offer2.get("role", "")) == String(offer.get("role", "")),
			"la oferta es determinista con la semilla")

	# Tope de roster.
	var full = RUN.create("sin_nada", 6)
	full.money = 1000000
	var guard := 0
	while full.roster.size() < RUN.ROSTER_CAP and guard < 10:
		var next_offer: Dictionary = LOOP.recruit_offer(full)
		if not bool(next_offer.get("ok", false)):
			break
		LOOP.recruit(full, next_offer)
		guard += 1
	_check(full.roster.size() == RUN.ROSTER_CAP, "el roster llega al tope %d" % RUN.ROSTER_CAP)
	var over: Dictionary = LOOP.recruit_offer(full)
	_check(not bool(over.get("ok", true)), "con el campamento lleno no hay oferta")
	_check(String(over.get("error", "")).contains("lleno"), "el error avisa del tope")


# --- tratamiento y bucle ------------------------------------------------------

func _test_treat() -> void:
	print("\n-- tratamiento en el campamento --")
	var run = RUN.create("deudor", 8)
	var p1 = run.p1()
	p1.take_hit(_damage(30.0, 20.0), "chest")
	var damaged_before: float = float(p1.part_damage.get("chest", 0.0))
	_check(damaged_before > 0.0, "hay daño en el pecho")
	var no_item: Dictionary = LOOP.treat(run)
	_check(not bool(no_item.get("ok", true)), "sin botiquín no se trata")
	run.stash_add(LOOP.MEDKIT_ID, 1)
	var treated: Dictionary = LOOP.treat(run)
	_check(bool(treated.get("ok", false)), "con botiquín, tratar -> ok")
	_check(String(treated.get("kind", "")) == F.TREATMENT_MEDKIT, "usa un botiquín")
	_check(float(p1.part_damage.get("chest", 0.0)) < damaged_before, "el pecho mejora")
	_check(run.stash_count(LOOP.MEDKIT_ID) == 0, "el botiquín se gasta del baúl")

	p1.bleed_rate = 2.0
	p1.wound_bleed_mult = 1.0
	run.stash_add(LOOP.BANDAGE_ID, 1)
	var bandaged: Dictionary = LOOP.treat(run)
	_check(bool(bandaged.get("ok", false)), "sangrando, tratar -> venda")
	_check(String(bandaged.get("kind", "")) == F.TREATMENT_VENDA, "usa la venda")
	_check(p1.bleed_rate == 0.0, "la venda detiene el sangrado")
	_check(run.stash_count(LOOP.BANDAGE_ID) == 0, "la venda se gasta del baúl")


func _test_finish_battle() -> void:
	print("\n-- fin de pelea: botín, día y heridas --")
	var run = RUN.create("sin_nada", 9)
	var p1 = run.p1()
	p1.take_hit(_damage(24.0, 12.0), "chest")
	var chest_before: float = float(p1.part_damage.get("chest", 0.0))
	p1.pick_up([{"id": "steel_bars", "qty": 2}, {"id": "dried_meat", "qty": 1}])
	_check(p1.inventory.size() == 2, "el luchador lleva el botín de la pelea")
	var money_before: int = int(run.money)
	var res: Dictionary = LOOP.finish_battle(run, "victoria")
	_check(bool(res.get("ok", false)), "finish_battle() -> ok")
	_check(int(res.get("purse", 0)) == LOOP.PURSE_WIN, "la victoria paga la bolsa")
	_check(int(run.money) == money_before + LOOP.PURSE_WIN,
			"la bolsa entra en el dinero")
	_check(int(res.get("day_before", 0)) == 1 and int(res.get("day_after", 0)) == 2,
			"el día sube 1 -> 2")
	_check(int(run.battles) == 1 and int(run.won) == 1, "cuenta la pelea ganada")
	_check(int(res.get("loot_value", 0)) > 0, "el botín tiene valor de venta")
	_check(run.stash_count("steel_bars") == 2, "el botín pasa al baúl")
	_check(p1.inventory.is_empty(), "el inventario del luchador queda vacío")
	_check(float(p1.part_damage.get("chest", 0.0)) > 0.0,
			"las heridas siguen (persistentes) tras la pelea")
	_check(float(p1.part_damage.get("chest", 0.0)) < chest_before,
			"la noche cura un pase, no todo")
	_check(not bool(run.over), "la partida sigue")
	var defeat: Dictionary = LOOP.finish_battle(run, "derrota")
	_check(bool(defeat.get("ok", false)), "una derrota no cierra la partida")
	_check(int(run.lost) == 1, "cuenta la derrota")
	_check(int(defeat.get("purse", 0)) == LOOP.PURSE_LOSS,
			"la derrota también paga bolsa (se puede empezar sin nada)")


func _test_death() -> void:
	print("\n-- muerte de P1: fin de partida --")
	var run = RUN.create("sin_nada", 10)
	var p1 = run.p1()
	p1.take_hit(_damage(500.0, 200.0), "chest")
	_check(p1.is_dead(), "P1 se puede matar (pecho destruido)")
	var res: Dictionary = LOOP.finish_battle(run, "derrota")
	_check(bool(res.get("died", false)), "finish_battle marca la muerte")
	_check(bool(run.over), "la partida queda cerrada")
	_check(int(run.deaths) == 1, "cuenta la muerte")
	_check(String(run.end_reason).contains("murió"), "el motivo dice que murió")
	_check(run.summary().has("days") and run.summary().has("battles")
			and run.summary().has("deaths"), "el resumen trae días, peleas y muertes")
	_check(run.summary_text().contains("Día") and run.summary_text().contains("muertes"),
			"el resumen es legible")
	var after: Dictionary = LOOP.finish_battle(run, "victoria")
	_check(not bool(after.get("ok", true)), "una partida cerrada no sigue peleando")
	_check(not LOOP.recruit_offer(run).get("ok", true), "una partida cerrada no recluta")


func _test_rest() -> void:
	print("\n-- noche de campamento --")
	var run = RUN.create("chatarrero", 12)
	var p1 = run.p1()
	p1.take_hit(_damage(30.0, 20.0), "chest")
	var before: float = float(p1.part_damage.get("chest", 0.0))
	p1.bleed_rate = 3.0
	p1.wound_bleed_mult = 1.2
	p1.blood = F.BLOOD_KO_THRESHOLD - 5.0
	p1.ko_by_blood = true
	p1.blood_ko_timer = 60.0
	var rest: Dictionary = LOOP.rest(run, 1)
	_check(bool(rest.get("ok", true)), "rest() -> ok")
	_check(not p1.ko_by_blood, "la noche despierta el KO por sangre")
	_check(p1.blood_ko_timer == 0.0, "el temporizador de KO queda a 0")
	_check(p1.blood > F.BLOOD_KO_THRESHOLD, "la sangre queda por encima del umbral")
	_check(p1.wound_bleed_mult == 0.0, "la noche venda las heridas")
	var expected := float(p1.part_max.get("chest", 0.0)) * F.HEAL_RATE_MULT
	_check(absf(float(p1.part_damage.get("chest", 0.0)) - maxf(0.0, before - expected)) < 0.05,
			"cada parte cura un pase medido (heal rate mult)")

	# Un miembro amputado se cose en el campamento: vuelve a ser usable, con la
	# herida al 99 % (la amputación permanente queda para las prótesis del BP).
	var arm_run = RUN.create("sin_nada", 15)
	var arm = arm_run.p1()
	arm.take_hit(_damage(40.0, 0.0), "right_arm")
	_check(arm.is_severed("right_arm"), "el brazo queda amputado en la pelea")
	var stitched: Dictionary = LOOP.rest(arm_run, 1)
	_check((stitched.get("stitched", []) as Array).has("right_arm"),
			"la noche cose el miembro amputado")
	_check(arm.is_usable("right_arm"), "el brazo vuelve al servicio")
	_check(float(arm.part_damage.get("right_arm", 0.0)) > 0.0,
			"pero la herida del brazo sigue ahí")

	var dead = RUN.make_fighter("muerto", "iron_stick", [], "30", "", 3)
	dead.take_hit(_damage(500.0, 200.0), "head")
	_check(dead.is_dead(), "el segundo luchador está muerto")
	var dead_run = RUN.create("sin_nada", 14)
	dead_run.roster.append({"slot": "r1", "name": "muerto", "role": "peon",
			"faction": "", "stat_preset": "30", "day_joined": 1, "paid": 0,
			"fighter": dead})
	LOOP.rest(dead_run, 1)
	_check(dead.is_dead(), "la noche no revive a un muerto")
	_check(dead_run.roster.size() == 2, "el roster conserva al caído")


func _test_battle_setup() -> void:
	print("\n-- qué se lleva a la arena --")
	var run = RUN.create("sin_nada", 15)
	var setup: Dictionary = LOOP.battle_setup(run)
	_check(bool(setup.get("ok", false)), "battle_setup() -> ok")
	_check(String(setup.get("label", "")).contains("peaje"),
			"el primer combate usa la etiqueta del origen")
	_check(int(setup.get("enemy_quality", -1)) == 20, "el primer set enemigo es calidad 20")
	_check(int(setup.get("enemies", -1)) == 1, "el primer combate es 1 contra 1")
	_check(String(setup.get("enemy_preset", "")) == "15",
			"el primer rival usa la plantilla floja (15)")
	var p1: Dictionary = setup.get("p1", {})
	_check(String((p1.get("gear", {}) as Dictionary).get("weapon_id", "x")) == "",
			"Sin nada va a la arena sin arma")
	_check((p1.get("combat", {}) as Dictionary).has("part_damage"),
			"la condición de combate viaja en el setup")

	run.money = 1000000
	var offer: Dictionary = LOOP.recruit_offer(run)
	LOOP.recruit(run, offer)
	var with_reserve: Dictionary = LOOP.battle_setup(run)
	_check((with_reserve.get("reserves", []) as Array).size() == 1,
			"el recluta sano aparece como relevo")

	run.day = 5
	run.battles = 1
	var later: Dictionary = LOOP.battle_setup(run)
	_check(int(later.get("enemy_quality", -1)) == 36,
			"el set enemigo sube 4 por día (20 + 4×4)")
	_check(int(later.get("enemies", -1)) == 3, "el día 5 pelean 3 rivales")
	_check(String(later.get("enemy_preset", "")) == "30",
			"el día 5 el rival usa la plantilla media (30)")
	_check(String(later.get("label", "")).contains("día 5"),
			"a partir del segundo combate la etiqueta es del día")
	run.day = 9
	var late: Dictionary = LOOP.battle_setup(run)
	_check(int(late.get("enemies", -1)) == 4, "el día 9 pelean 4 rivales (tope)")
	_check(String(late.get("enemy_preset", "")) == "retired_soldier",
			"el final escala a la plantilla del soldado retirado")


# --- campamento headless ------------------------------------------------------

func _test_camp_scene() -> void:
	print("\n-- campamento headless --")
	RUN.pending = RUN.create("chatarrero", 21)
	var camp = CAMP_SCENE.instantiate()
	get_root().add_child(camp)
	await process_frame
	await process_frame
	_check(camp.run != null, "el campamento tiene partida")
	_check(camp.hud != null and camp.hud.text.contains("CAMPAMENTO"),
			"el HUD del campamento se pinta")
	_check(camp.mode == "camp", "arranca en modo campamento")
	_check(camp.hud.text.contains("día 1"), "el HUD muestra el día")
	_check(camp.hud.text.contains("baúl"), "el HUD muestra el baúl")
	_check(camp.run.roster.size() == 1, "el campamento trae el roster del origen")

	camp.open_shop()
	await process_frame
	_check(camp.mode == "shop", "la tecla de comprar abre la tienda")
	_check(camp.shop.size() >= 4, "la tienda del campamento tiene ofertas")
	camp.mode = "camp"
	camp.run.money = 100000
	var bought: Dictionary = camp.buy_offer(0)
	_check(bool(bought.get("ok", false)), "se compra desde el campamento")
	_check(camp.run.stash_text() != "-", "lo comprado aparece en el baúl")

	var money_before_sell: int = int(camp.run.money)
	var sold: Dictionary = camp.sell_loot()
	_check(bool(sold.get("ok", false)), "se vende el botín desde el campamento")
	_check(int(camp.run.money) > money_before_sell, "vender sube el dinero")

	# Reclutar antes de pelear: el recluta entrará como relevo.
	camp.run.money = 1000000
	camp.open_recruit()
	var recruit_name := String(camp.offer.get("name", ""))
	_check(not recruit_name.is_empty(), "el campamento ofrece un recluta")
	var hired: Dictionary = camp.recruit_npc()
	_check(bool(hired.get("ok", false)) and camp.run.roster.size() == 2,
			"el recluta entra en el roster")

	var battle: Dictionary = camp.start_battle()
	_check(bool(battle.get("ok", false)), "el campamento lanza la arena")
	await process_frame
	_check(camp.arena != null, "la arena está montada")
	_check(camp.arena.enemy_units.size() == 1,
			"el campamento recorta la escuadra del día 1 (1 vs 1)")
	_check(camp.mode == "battle", "el HUD del campamento se aparta durante la pelea")
	_check(camp.run.roster[0].get("fighter") == camp.arena.f1,
			"el activo y el luchador de la arena son el mismo")
	_check(is_equal_approx(float(camp.arena.f1.skill("blunt")), 30.0),
			"el activo conserva la plantilla del origen (no la de la arena)")

	# KO (no muerte) del activo con un relevo sano: entra el recluta.
	camp.arena.f1.blood = -30.0
	camp.arena.f1.ko_by_blood = true
	await process_frame
	await process_frame
	_check(camp.arena != null and camp.mode == "battle",
			"con un relevo sano la pelea sigue")
	_check(camp.run.roster[0].get("name") == recruit_name,
			"el recluta pasa a ser el activo")
	_check(camp.run.roster.size() == 2, "el caído sigue en el roster")
	_check(camp.run.roster[1].get("fighter").is_ko(), "el caído queda KO")

	# Muerte forzada del activo: el bucle tiene que cerrar la partida y volver.
	camp.arena.f1.take_hit(_damage(5000.0, 500.0), "chest")
	await process_frame
	await process_frame
	_check(bool(camp.run.over), "si el activo muere, la partida se cierra")
	_check(camp.arena == null, "la arena se libera al terminar")
	_check(camp.mode == "over", "el campamento pasa a fin de partida")
	_check(camp.hud.text.contains("FIN DE PARTIDA"), "el HUD pinta el resumen")
	_check(camp.hud.text.contains("muertes"), "el resumen cuenta las muertes")

	camp.queue_free()
	await process_frame
	RUN.pending = null


# --- utilidades ---------------------------------------------------------------

func _damage(total: float, cut: float) -> Dictionary:
	return {"total": total, "cut": cut, "blunt": 0.0, "pierce": 0.0, "stun": 0.0}


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_fail("no se pudo escribir " + path)
		return
	file.store_string(text)
	file.close()


func _cleanup() -> void:
	for path in PATHS:
		RUN.clear(String(path))


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
	print("  [XX] " + label)
	failures += 1
