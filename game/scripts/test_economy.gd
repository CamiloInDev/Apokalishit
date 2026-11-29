extends SceneTree
## Test headless de la economia M2 (game/scripts/economy.gd).
##
##   godot --headless --path game -s scripts/test_economy.gd
##
## No va en `scripts/game.ps1`: es una suite propia del carril AB.
##
## Comprueba el contrato del modelo sobre `game/data/economy.json`:
##   - cargan las 541 entradas, 159 listas de vendedores y 21 grupos de botin
##   - todo id es unico y toda ref de item / arma / armadura resuelve
##   - ningun precio es <= 0 con valor > 0, y compra >= venta SIEMPRE
##   - la relacion de faccion abarata la compra y mejora la venta
##   - `trade profit margins` (0.2) da un jitter de +-20 %
##   - `food price mult` (2.0) solo toca `food crop` (water), no a bread
##   - `sword price mult` (1.1) entra en la katana: 500 -> 550
##   - la venta de botin usa `loot price mult` (0.15 regular, 0.15 gear)
##   - `ref.trade prices` de TOWN aplica el % local (bread 110 en Stone Camp)
##   - `buy mult` de SQUAD_TEMPLATE paga menos (policia 0.25)
##   - `vendor_items` no inventa: desconocido -> [] y no vacio en los reales
##   - el botin es determinista por semilla y cambia entre semillas
##   - ids desconocidos -> {} / [] sin reventar
##
## Los numeros esperados se pueden rehacer a mano: steel bars 100 de valor,
## jitter -0.039 -> 96; katana 500 x 1.1 = 550, jitter +0.154 -> 635.

const ECON := preload("res://scripts/economy.gd")

const EXPECTED_ITEMS := 541
const EXPECTED_VENDORS := 159
const EXPECTED_SHOPS := 327
const EXPECTED_LOOT_GROUPS := 21
const EXPECTED_TOWNS := 7

const TOL := 1e-3

var failures := 0
var data: Dictionary


func _initialize() -> void:
	print("== economia M2 (items, vendedores, botin, precio) ==")
	data = ECON.data()
	if data.is_empty():
		_fail("no carga game/data/economy.json")
		quit(1)
		return
	await process_frame
	_test_load()
	_test_ids_and_refs()
	_test_prices()
	_test_spread()
	_test_relation()
	_test_category_mults()
	_test_loot_sale()
	_test_towns()
	_test_shops()
	_test_vendors()
	_test_loot()
	_test_unknown()
	if failures == 0:
		print("\n== ECONOMIA OK ==")
	else:
		print("\n== FALLOS ECONOMIA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_load() -> void:
	print("\n-- cargan las tablas --")
	_check(ECON.items().size() == EXPECTED_ITEMS, "%d items" % EXPECTED_ITEMS)
	_check(ECON.data()["vendors"].size() == EXPECTED_VENDORS, "%d listas de vendedores" % EXPECTED_VENDORS)
	_check(ECON.data()["shops"].size() == EXPECTED_SHOPS, "%d tiendas (SQUAD_TEMPLATE)" % EXPECTED_SHOPS)
	_check(ECON.data()["loot_groups"].size() == EXPECTED_LOOT_GROUPS, "%d grupos de botin" % EXPECTED_LOOT_GROUPS)
	_check(ECON.data()["town_trade_prices"].size() == EXPECTED_TOWNS, "%d pueblos con precios locales" % EXPECTED_TOWNS)
	var counts: Dictionary = ECON.data()["meta"]["counts"]
	_check(int(counts["items"]) == EXPECTED_ITEMS, "meta.counts.items cuadra")
	_check(int(counts["items_with_value"]) == 391, "391 items con valor > 0")
	var kinds: Dictionary = counts["items_by_kind"]
	_check(int(kinds["weapon"]) == 48, "48 armas en el catalogo")
	_check(int(kinds["armour"]) == 144, "144 armaduras")
	_check(int(kinds["container"]) == 19, "19 contenedores")
	_check(int(kinds["nest"]) == 16, "16 items de nido")
	var c := ECON.constants()
	_check(is_equal_approx(float(c["trade_profit_margins"]), 0.2), "margen de comercio 0.2 (type_27)")
	_check(is_equal_approx(float(c["food_price_mult"]), 2.0), "food price mult 2.0")
	_check(is_equal_approx(float(c["sword_price_mult"]), 1.1), "sword price mult 1.1")
	_check(is_equal_approx(float(c["loot_price_mult"]), 0.15), "loot price mult 0.15")
	_check(is_equal_approx(float(c["global_price_mult"]), 1.0), "global price mult 1.0")


func _test_ids_and_refs() -> void:
	print("\n-- ids unicos y referencias --")
	var seen := {}
	var dupes := 0
	for entry in ECON.items():
		var id := String(entry["id"])
		if seen.has(id):
			dupes += 1
		seen[id] = true
	_check(dupes == 0, "ningun id de item repetido")
	_check(seen.size() == EXPECTED_ITEMS, "541 ids distintos")

	var vendor_ids := {}
	for v in ECON.data()["vendors"]:
		vendor_ids[String(v["id"])] = true
	_check(vendor_ids.size() == EXPECTED_VENDORS, "ids de vendedor unicos")

	var unresolved := 0
	var item_products := 0
	for v in ECON.data()["vendors"]:
		for product in v["products"]:
			var kind := String(product["kind"])
			if kind != "item" and kind != "weapon" and kind != "armour" and kind != "container":
				continue
			item_products += 1
			if ECON.item_by_id(String(product["id"])).is_empty():
				unresolved += 1
	_check(unresolved == 0, "toda ref de item/arma/armadura resuelve (%d)" % item_products)
	_check(item_products > 400, "hay catalogo de sobra en las tiendas")

	var shop_ok := true
	for shop in ECON.data()["shops"]:
		for vid in shop["vendors"]:
			if not vendor_ids.has(String(vid)):
				shop_ok = false
	_check(shop_ok, "toda tienda apunta a una lista de vendedores existente")

	var ingredient_ok := true
	for entry in ECON.items():
		for ing in entry["ingredients"]:
			if ing["id"] != null and ECON.item_by_id(String(ing["id"])).is_empty():
				ingredient_ok = false
	_check(ingredient_ok, "todo ingrediente resuelve a un item")


func _test_prices() -> void:
	print("\n-- precios: valor x multiplicadores --")
	var steel := ECON.price("steel_bars")
	_check(not steel.is_empty(), "steel_bars tiene precio")
	_check(int(steel["value"]) == 100, "steel bars vale 100")
	_check(int(steel["buy"]) == 96, "steel bars se compra a 96 (jitter -0.039)")
	_check(is_equal_approx(float(steel["multipliers"]["category"]), 1.0), "material sin multiplicador de categoria")
	_check(absf(float(steel["multipliers"]["jitter"]) + 0.0391) < TOL, "jitter de steel bars -0.039 (dentro de +-0.2)")

	var katana := ECON.price("katana")
	_check(int(katana["value"]) == 500, "katana vale 500")
	_check(is_equal_approx(float(katana["multipliers"]["category"]), 1.1), "katana: sword price mult 1.1")
	_check(is_equal_approx(float(katana["market"]), 550.0), "katana: valor de mercado 550")
	_check(int(katana["buy"]) == 635, "katana se compra a 635")

	var water := ECON.price("water")
	_check(int(water["value"]) == 50, "water vale 50")
	_check(bool(ECON.item_by_id("water")["food_crop"]), "water es food crop (flag medido)")
	_check(is_equal_approx(float(water["market"]), 100.0), "water x2 por food price mult")
	_check(int(water["buy"]) == 101, "water se compra a 101")

	var bread := ECON.price("bread")
	_check(not bool(ECON.item_by_id("bread")["food_crop"]), "bread NO es food crop: no lleva el x2")
	_check(is_equal_approx(float(bread["market"]), 300.0), "bread se queda en 300")
	_check(int(bread["buy"]) == 249, "bread se compra a 249")

	var egg := ECON.item_by_id("beak_thing_egg")
	_check(not egg.is_empty(), "el huevo de beak thing esta en el catalogo")
	_check(int(egg["base_value"]) == 7000, "el huevo vale 7000 (mod rebirth)")


func _test_spread() -> void:
	print("\n-- compra >= venta en todo el catalogo --")
	var bad := 0
	var checked := 0
	for entry in ECON.items():
		if int(entry["base_value"]) <= 0:
			continue
		var p := ECON.price(String(entry["id"]), 0.0, true)
		checked += 1
		if int(p["buy"]) <= 0:
			bad += 1
			_fail("precio no positivo en %s" % entry["id"])
		if int(p["buy"]) < int(p["sell"]):
			bad += 1
			_fail("venta > compra en %s (%d > %d)" % [entry["id"], p["sell"], p["buy"]])
	_check(bad == 0, "todos los items con valor tienen 0 < venta <= compra (%d)" % checked)


func _test_relation() -> void:
	print("\n-- relacion de faccion (HIPOTESIS +-15%) --")
	var friend := ECON.price("katana", 100.0)
	var neutral := ECON.price("katana", 0.0)
	var enemy := ECON.price("katana", -100.0)
	_check(int(friend["buy"]) == 540, "amigo: katana a 540")
	_check(int(neutral["buy"]) == 635, "neutral: katana a 635")
	_check(int(enemy["buy"]) == 730, "enemigo: katana a 730")
	_check(int(friend["buy"]) < int(neutral["buy"]), "la relacion sube -> compra mas barata")
	_check(int(neutral["buy"]) < int(enemy["buy"]), "la relacion baja -> compra mas cara")
	_check(int(friend["sell"]) >= int(enemy["sell"]), "la relacion sube -> venta igual o mejor")
	_check(int(friend["sell"]) == 482 and int(enemy["sell"]) == 356, "venta: 482 amigo / 356 enemigo")
	_check(not bool(friend["verified"]["relation"]), "la relacion va marcada como NO verificada")
	_check((friend["unverified"] as Array).size() >= 5, "el precio lleva la lista de hipotesis")

	var clamped := ECON.price("katana", 500.0)
	_check(int(clamped["buy"]) == int(friend["buy"]), "relacion se recorta a +-100")


func _test_category_mults() -> void:
	print("\n-- multiplicadores de categoria de type_27 --")
	var katana := ECON.price("katana")
	var armour := ECON.item_by_id("ancient_samurai_armour")
	_check(not armour.is_empty(), "hay armaduras en el catalogo")
	var p_armour := ECON.price("ancient_samurai_armour")
	_check(is_equal_approx(float(p_armour["multipliers"]["category"]), 1.6), "armadura: armor price mult 1.6")
	var clothing := ECON.item_by_id("cargopants")
	_check(not clothing.is_empty() and String(clothing["kind"]) == "armour", "la ropa vive en el mismo catalogo")
	if not clothing.is_empty():
		var p_clothing := ECON.price(String(clothing["id"]))
		_check(is_equal_approx(float(p_clothing["multipliers"]["category"]), 1.0), "ropa: clothing price mult 1.0")
	var blueprint := {}
	for entry in ECON.items():
		if int(entry["function"] if entry["function"] != null else -1) == 11:
			blueprint = entry
			break
	_check(not blueprint.is_empty(), "hay items de plano (item function 11)")
	if not blueprint.is_empty():
		var p_blue := ECON.price(String(blueprint["id"]))
		_check(is_equal_approx(float(p_blue["multipliers"]["category"]), 1.5), "plano: blueprint price mult 1.5")
	_check(is_equal_approx(float(katana["multipliers"]["trade"]), 1.0), "arma: trade price mult 1.0")

	var override := ECON.price("katana", 0.0, true, {"global_price_mult": 2.0})
	_check(int(override["buy"]) == 1270, "consts puede forzar el global (2.0 -> 1270)")


func _test_loot_sale() -> void:
	print("\n-- venta de botin (loot price mult, medido) --")
	var steel_loot := ECON.price("steel_bars", 0.0, false, {"loot": true})
	_check(int(steel_loot["sell"]) == 16, "steel bars como botin: 16 (0.15)")
	_check(bool(steel_loot["verified"]["sell_factor"]), "el factor de botin va marcado como medido")

	var katana_loot := ECON.price("katana", 0.0, false, {"loot": true})
	_check(int(katana_loot["sell"]) == 70, "katana como botin: 70 (gear 0.15)")

	var full := ECON.price("steel_bars", 0.0, false)
	_check(int(full["sell"]) >= int(steel_loot["sell"]), "trade item se vende mejor que como botin")
	_check(bool(full["is_trade_item"]), "steel bars es trade item (se vende a precio completo)")
	_check(int(full["sell"]) == int(full["buy"]), "con jitter negativo la venta se recorta a la compra")

	var player_armour := ECON.price("ancient_samurai_armour", 0.0, false, {"loot": true, "crafted": true})
	var loot_armour := ECON.price("ancient_samurai_armour", 0.0, false, {"loot": true})
	_check(int(player_armour["sell"]) >= int(loot_armour["sell"]), "armadura propia se vende mejor que el botin")


func _test_towns() -> void:
	print("\n-- precios locales (TOWN.ref.trade prices) --")
	_check(is_equal_approx(ECON.town_price_pct("bread", "stone_camp"), 110.0), "bread +10% en Stone Camp")
	_check(is_equal_approx(ECON.town_price_pct("building_material", "stone_camp"), 50.0), "material de obra -50%")
	_check(is_equal_approx(ECON.town_price_pct("bread", "port_north"), 110.0), "Port North replica la tabla (mod rebirth)")
	_check(is_equal_approx(ECON.town_price_pct("bread", "no_existe"), 100.0), "pueblo desconocido -> 100%")
	var local := ECON.price("bread", 0.0, true, {"town_id": "stone_camp"})
	_check(int(local["buy"]) == 274, "bread a 274 en Stone Camp (249 x 1.1)")
	_check(is_equal_approx(float(local["town_pct"]), 110.0), "el precio devuelve el % local")
	_check(bool(local["verified"]["town_pct"]), "el % local va marcado como medido")


func _test_shops() -> void:
	print("\n-- tiendas y buy mult --")
	_check(is_equal_approx(ECON.shop_buy_mult("police_station_tower"), 0.25), "la policia paga 0.25")
	_check(is_equal_approx(ECON.shop_buy_mult("police_station_tower_malnourished"), 0.25), "policia desnutrida igual")
	_check(is_equal_approx(ECON.shop_buy_mult("shop_bar"), 1.0), "una tienda normal paga 1.0")
	_check(is_equal_approx(ECON.shop_buy_mult("no_existe"), 1.0), "tienda desconocida -> 1.0")
	var fence := ECON.price("steel_bars", 0.0, false, {"buy_mult": 0.25})
	_check(int(fence["sell"]) == 26, "steel bars al fence: 26")
	_check(bool(fence["verified"]["vendor_pay"]), "el buy mult va marcado como medido")
	var shop := ECON.shop_by_id("shop_bar")
	_check(not shop.is_empty(), "shop_bar existe")
	_check((shop["vendors"] as Array).size() > 0, "shop_bar tiene lista de vendedores")
	_check(float(shop["refresh_hours"]) >= 24.0, "las tiendas se refrescan (24 h)")


func _test_vendors() -> void:
	print("\n-- listas de vendedores --")
	var goods := ECON.vendor_items("all_trade_goods")
	_check(goods.size() == 60, "all trade goods trae 60 productos")
	var has_bread := false
	var all_resolved := true
	for product in goods:
		if String(product["id"]) == "bread":
			has_bread = true
		if not bool(product["resolved"]):
			all_resolved = false
	_check(has_bread, "all trade goods vende bread")
	_check(all_resolved, "todos los productos traen nombre y valor")

	var bar := ECON.vendor_items("bar")
	_check(bar.size() == 10, "el bar vende 10 productos")
	_check(int(bar[0]["chance"]) >= 0, "los productos traen chance")
	var bar_names := 0
	for product in bar:
		if String(product["name"]) != "":
			bar_names += 1
	_check(bar_names == bar.size(), "el bar resuelve todos los nombres")

	var weapons := ECON.vendor_items("weapon_vendor_outposts")
	var has_weapon := false
	for product in weapons:
		if String(product["kind"]) == "weapon":
			has_weapon = true
	_check(has_weapon, "weapon vendor Outposts vende armas")
	_check(ECON.vendor_items("no_existe").is_empty(), "vendedor desconocido -> []")
	_check(int(ECON.vendor_by_id("all_trade_goods")["items_count"]) == 100, "items_count medido (100)")


func _test_loot() -> void:
	print("\n-- botin determinista --")
	for tier in ["low", "mid", "high"]:
		var loot := ECON.loot_for(tier, 1234)
		_check(not loot.is_empty(), "el nivel %s no viene vacio" % tier)
		var ok := true
		for entry in loot:
			if ECON.item_by_id(String(entry["item_id"])).is_empty():
				ok = false
			if int(entry["qty"]) < 1 or int(entry["qty"]) > 3:
				ok = false
			if int(entry["unit_price"]) <= 0:
				ok = false
		_check(ok, "el botin %s trae items reales, cantidad 1..3 y precio" % tier)

	var a := ECON.loot_for("low", 777)
	var b := ECON.loot_for("low", 777)
	_check(JSON.stringify(a) == JSON.stringify(b), "misma semilla -> mismo botin")
	var c := ECON.loot_for("low", 778)
	_check(JSON.stringify(a) != JSON.stringify(c) or a.size() > 1, "semilla distinta cambia el botin")

	var signatures := {}
	for seed_value in range(12):
		signatures[JSON.stringify(ECON.loot_for("mid", seed_value))] = true
	_check(signatures.size() >= 3, "12 semillas dan al menos 3 botines distintos (%d)" % signatures.size())

	var tiers: Dictionary = {}
	for tier in ECON.data()["loot_tiers"]:
		tiers[String(tier["id"])] = tier
	_check(int(tiers["low"]["pool"]) == 230, "banda low: 230 items")
	_check(int(tiers["mid"]["pool"]) == 82, "banda mid: 82 items")
	_check(int(tiers["high"]["pool"]) == 50, "banda high: 50 items")
	_check(int(tiers["low"]["min_value"]) == 1 and int(tiers["low"]["max_value"]) == 250, "low = 1..250")
	_check(int(tiers["high"]["min_value"]) == 1001, "high empieza en 1001")

	var low_loot := ECON.loot_for("low", 5)
	var low_ok := true
	for entry in low_loot:
		if int(entry["value"]) > 250:
			low_ok = false
	_check(low_ok, "el botin low no pasa de 250 de valor")


func _test_unknown() -> void:
	print("\n-- ids desconocidos --")
	_check(ECON.price("no_existe").is_empty(), "price(desconocido) -> {}")
	_check(ECON.item_by_id("no_existe").is_empty(), "item_by_id(desconocido) -> {}")
	_check(ECON.vendor_by_id("no_existe").is_empty(), "vendor_by_id(desconocido) -> {}")
	_check(ECON.loot_for("no_existe", 1).is_empty(), "loot_for(nivel desconocido) -> []")
	var empty_price := ECON.price("")
	_check(empty_price.is_empty(), "price('') -> {}")
	_check(ECON.vendor_items("bar").size() > 0, "un id valido sigue funcionando despues del fallo")


func _check(cond: bool, label: String) -> void:
	if not cond:
		failures += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])


func _fail(label: String) -> void:
	_check(false, label)
