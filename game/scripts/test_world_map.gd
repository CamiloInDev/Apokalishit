extends SceneTree
## Test headless del mapa de pueblos M3 (game/scripts/world_map.gd).
##
##   godot --headless --path game -s scripts/test_world_map.gd
##
## No va en `scripts/game.ps1`: es la suite propia del carril AG.
##
## Comprueba el contrato sobre `game/data/towns.json`:
##   - cargan los 348 pueblos (346 activos + 2 REMOVED) y 3 layouts
##   - toda ref resuelve: faccion, residentes/bar/roaming, override, tiendas,
##     vendedores e items de precio local
##   - la poblacion es derivada (declared=false) y min <= max
##   - la guarnicion sale de residentes (o de la faccion si el pueblo no tiene)
##   - `towns_of` filtra por faccion y por activos
##   - las condiciones de mundo quedan crudas (WORLD_EVENT_STATE no existe)
##   - `spawn_guards` es determinista por semilla y avisa que no evaluo estado
##   - ids desconocidos -> {} / [] / error, sin reventar
##
## Los numeros se rehacen con `python scripts/export_towns.py` y los valida
## `python scripts/validate_towns.py`.

const WM := preload("res://scripts/world_map.gd")
const FACTION := preload("res://scripts/faction.gd")
const ECON := preload("res://scripts/economy.gd")

const EXPECTED_TOWNS := 348
const EXPECTED_ACTIVE := 346
const EXPECTED_REMOVED := 2
const EXPECTED_LAYOUTS := 3
const EXPECTED_WITH_FACTION := 326
const EXPECTED_WITH_RESIDENTS := 274
const EXPECTED_WITH_POPULATION := 293
const EXPECTED_WITH_GARRISON := 151
const EXPECTED_GARRISON_SQUADS := 234
const EXPECTED_SHOP_LINKS := 872
const EXPECTED_VENDOR_LINKS := 1598
const EXPECTED_WITH_CONDITIONS := 126
const EXPECTED_CONDITION_REFS := 297
const EXPECTED_WITH_COLOR := 161
const EXPECTED_WITH_PRICES := 7
const EXPECTED_TRADE_PRICE_ROWS := 42
const EXPECTED_WITHOUT_FACTION := 22
const EXPECTED_WITH_SHOPS := 229
const EXPECTED_OVERRIDES := 117
const EXPECTED_UNRESOLVED_BUILDINGS := 1022
const EXPECTED_UNRESOLVED_CULTURE := 37

var failures := 0
var data: Dictionary


func _initialize() -> void:
	print("== mundo M3 (pueblos, guarnicion, vendedores) ==")
	data = WM.data()
	if data.is_empty():
		_fail("no carga game/data/towns.json")
		quit(1)
		return
	await process_frame
	_test_load()
	_test_example_town()
	_test_towns_of()
	_test_refs()
	_test_population()
	_test_conditions()
	_test_layouts()
	_test_guards()
	_test_determinism()
	_test_unknown()
	if failures == 0:
		print("\n== MUNDO OK ==")
	else:
		print("\n== FALLOS MUNDO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_load() -> void:
	print("\n-- cargan las tablas --")
	var counts: Dictionary = data["meta"]["counts"]
	_check(WM.town_ids().size() == EXPECTED_TOWNS, "%d pueblos" % EXPECTED_TOWNS)
	_check(int(counts["towns"]) == EXPECTED_TOWNS, "meta.counts.towns cuadra")
	_check(int(counts["towns_active"]) == EXPECTED_ACTIVE,
			"%d pueblos activos" % EXPECTED_ACTIVE)
	_check(int(counts["towns_removed"]) == EXPECTED_REMOVED,
			"%d pueblos REMOVED (mods)" % EXPECTED_REMOVED)
	_check(int(counts["towns_active"]) + int(counts["towns_removed"]) == EXPECTED_TOWNS,
			"activos + retirados = total")
	_check(data["meta"]["generated_by"] == "scripts/export_towns.py",
			"generado por scripts/export_towns.py")
	_check(WM.layouts().size() == EXPECTED_LAYOUTS, "%d layouts" % EXPECTED_LAYOUTS)
	_check(int(counts["layouts"]) == EXPECTED_LAYOUTS, "meta.counts.layouts cuadra")
	_check(int(counts["faction_resolved"]) == EXPECTED_WITH_FACTION,
			"%d pueblos con faccion" % EXPECTED_WITH_FACTION)
	_check(int(counts["without_faction"]) == EXPECTED_WITHOUT_FACTION,
			"%d sin faccion" % EXPECTED_WITHOUT_FACTION)
	_check(int(counts["with_residents"]) == EXPECTED_WITH_RESIDENTS,
			"%d con residentes declarados" % EXPECTED_WITH_RESIDENTS)
	_check(int(counts["with_population"]) == EXPECTED_WITH_POPULATION,
			"%d con poblacion derivada" % EXPECTED_WITH_POPULATION)
	_check(int(counts["with_garrison"]) == EXPECTED_WITH_GARRISON,
			"%d con guarnicion" % EXPECTED_WITH_GARRISON)
	_check(int(counts["garrison_squads"]) == EXPECTED_GARRISON_SQUADS,
			"%d escuadras de guarnicion" % EXPECTED_GARRISON_SQUADS)
	_check(int(counts["shops_linked"]) == EXPECTED_SHOP_LINKS,
			"%d enlaces a tienda" % EXPECTED_SHOP_LINKS)
	_check(int(counts["vendor_links"]) == EXPECTED_VENDOR_LINKS,
			"%d enlaces a vendedor" % EXPECTED_VENDOR_LINKS)
	_check(int(counts["with_shops"]) == EXPECTED_WITH_SHOPS,
			"%d pueblos con tienda" % EXPECTED_WITH_SHOPS)
	_check(int(counts["with_conditions"]) == EXPECTED_WITH_CONDITIONS,
			"%d pueblos con condiciones" % EXPECTED_WITH_CONDITIONS)
	_check(int(counts["condition_refs"]) == EXPECTED_CONDITION_REFS,
			"%d condiciones crudas" % EXPECTED_CONDITION_REFS)
	_check(int(counts["towns_with_color"]) == EXPECTED_WITH_COLOR,
			"%d pueblos con color" % EXPECTED_WITH_COLOR)
	_check(int(counts["with_trade_prices"]) == EXPECTED_WITH_PRICES,
			"%d pueblos con precios locales" % EXPECTED_WITH_PRICES)
	_check(int(counts["trade_price_rows"]) == EXPECTED_TRADE_PRICE_ROWS,
			"%d filas de precio local" % EXPECTED_TRADE_PRICE_ROWS)
	_check(int(counts["with_override_town"]) == EXPECTED_OVERRIDES,
			"%d pueblos con override" % EXPECTED_OVERRIDES)
	var unresolved: Dictionary = data["meta"]["unresolved"]
	_check(int(unresolved["debris_building"]) == EXPECTED_UNRESOLVED_BUILDINGS,
			"%d refs a BUILDING sin resolver (tipo no volcado)" % EXPECTED_UNRESOLVED_BUILDINGS)
	_check(int(unresolved["trade_culture"]) == EXPECTED_UNRESOLVED_CULTURE,
			"%d refs a ITEMS_CULTURE sin resolver" % EXPECTED_UNRESOLVED_CULTURE)
	_check(int(unresolved["world_state"]) == EXPECTED_CONDITION_REFS,
			"%d refs a WORLD_EVENT_STATE crudas" % EXPECTED_CONDITION_REFS)
	_check(int(unresolved["faction"]) == 0, "0 facciones sin resolver")
	_check(int(unresolved["residents"]) == 0, "0 residentes sin resolver")


func _test_example_town() -> void:
	print("\n-- Port North (todo declarado) --")
	var town := WM.town("port_north")
	_check(not town.is_empty(), "town('port_north') resuelve")
	_check(_text(town.get("name", "")) == "Port North", "nombre Port North")
	_check(_text(town.get("strid", "")) == "1220-gamedata.base", "strid de base")
	_check(_text(town.get("faction", "")) == "slave_traders", "faccion slave_traders")
	_check(_text(town.get("faction_name", "")) == "Slave Traders", "nombre de faccion")
	_check(bool(town.get("removed", true)) == false, "no esta retirado")
	var color: Dictionary = town.get("color", {})
	_check(_text(color.get("hex1", "")) == "#406B80", "color de faccion #406B80")
	_check(_text(color.get("name", "")) == "slavers", "nombre del color")
	var pop := WM.population("port_north")
	_check(int(pop.get("min", -1)) == 36 and int(pop.get("max", -1)) == 36,
			"poblacion derivada 36..36")
	_check(_text(pop.get("source", "")) == "town", "poblacion de residentes del pueblo")
	_check(bool(pop.get("declared", true)) == false, "poblacion marcada como derivada")
	var flags: Dictionary = town.get("flags", {})
	_check(bool(flags.get("distant_mesh", false)), "distant_mesh")
	_check(bool(flags.get("is_public", false)), "is_public")
	_check(bool(flags.get("residents_override", false)), "residents_override")
	var radius: Dictionary = town.get("radius", {})
	_check(is_equal_approx(float(radius.get("size", 0.0)), 350.0), "radio 350")
	_check(is_equal_approx(float(radius.get("town_mult", 0.0)), 1.0), "multiplicador 1")
	_check(WM.garrison("port_north").size() == 1, "1 escuadra de guarnicion")
	if WM.garrison("port_north").size() == 1:
		var guard: Dictionary = WM.garrison("port_north")[0]
		_check(_text(guard.get("squad", "")) == "work_camp_gate_guard",
				"guarnicion work_camp_gate_guard")
		_check(int(guard.get("count", 0)) == 3, "3 copias de la guardia")
		_check(_text(guard.get("source", "")) == "town", "guarnicion del pueblo")
	_check(WM.vendor_ids("port_north").size() == 3, "3 listas de vendedores")
	_check("bar" in WM.vendor_ids("port_north"), "vende bar")
	_check(WM.shop_ids("port_north").size() == 3, "3 tiendas (SQUAD_TEMPLATE)")
	_check(WM.guard_role("port_north") == "residents", "rol residents")
	_check(WM.conditions("port_north").is_empty(), "sin condiciones")
	var prices: Array = town.get("trade_prices", [])
	_check(prices.size() == 6, "6 precios locales")
	_check(_price(prices, "bread") == 110, "bread al 110 %")
	_check(_price(prices, "building_material") == 50, "material de obra al 50 %")
	var artifacts: Dictionary = town.get("artifacts", {})
	_check(int(artifacts.get("gear", {}).get("max", -1)) == 0, "sin artefactos de equipo")


func _test_towns_of() -> void:
	print("\n-- pueblos por faccion --")
	var traders := WM.towns_of("slave_traders")
	_check(traders.size() == 25, "slave_traders tiene 25 pueblos activos")
	_check(_all_faction(traders, "slave_traders"), "todos son de slave_traders")
	_check(_all_active(traders), "towns_of excluye los retirados")
	_check(WM.towns_of("adventurers_guild").size() == 10, "adventurers_guild tiene 10")
	_check(WM.towns_of("the_holy_nation").size() == 26, "the_holy_nation tiene 26")
	_check(WM.towns_of("no_existe").is_empty(), "faccion desconocida -> []")
	var cannibals := WM.towns_of("cannibals")
	var all_cannibals := WM.towns_of("cannibals", true)
	_check(cannibals.size() == 9, "cannibals tiene 9 activos")
	_check(all_cannibals.size() == 10, "con include_removed hay 10")
	_check(_has_id(all_cannibals, "cannibal_village_2"), "incluye el REMOVED")
	_check(not _has_id(cannibals, "cannibal_village_2"), "pero no en los activos")
	_check(_count_removed() == EXPECTED_REMOVED, "2 pueblos removed en el JSON")


func _test_refs() -> void:
	print("\n-- toda referencia resuelve --")
	var bad_faction := 0
	var bad_resident := 0
	var bad_bar := 0
	var bad_roaming := 0
	var bad_default := 0
	var bad_override := 0
	var bad_shop := 0
	var bad_vendor := 0
	var bad_item := 0
	var bad_condition := 0
	var bad_color := 0
	var bad_name := 0
	var bad_slug := 0
	var with_resident_population := 0
	var ids := {}
	for town in data["towns"]:
		var town_id := _text(town.get("id", ""))
		if ids.has(town_id):
			bad_slug += 1
		ids[town_id] = true
		if not _is_slug(town_id):
			bad_slug += 1
		var faction := _text(town.get("faction", ""))
		if faction != "" and not FACTION.has_faction(faction):
			bad_faction += 1
		if faction != "" and _text(town.get("faction_name", "")) == "":
			bad_name += 1
		if town.get("color") != null:
			var color: Dictionary = town["color"]
			if not _text(color.get("hex1", "")).begins_with("#") \
					or not _text(color.get("hex2", "")).begins_with("#"):
				bad_color += 1
		for ref in town.get("residents", []):
			if not FACTION.has_squad(_text(ref.get("squad", ""))):
				bad_resident += 1
		for ref in town.get("bar_squads", []):
			if not FACTION.has_squad(_text(ref.get("squad", ""))):
				bad_bar += 1
		for ref in town.get("roaming_squads", []):
			if not FACTION.has_squad(_text(ref.get("squad", ""))):
				bad_roaming += 1
		var default = town.get("default_resident")
		if default is Dictionary and not FACTION.has_squad(_text(default.get("squad", ""))):
			bad_default += 1
		var garrison := WM.garrison(town_id)
		for guard in garrison:
			if not FACTION.has_squad(_text(guard.get("squad", ""))):
				bad_resident += 1
			if int(guard.get("count", 0)) <= 0:
				bad_resident += 1
		var override = town.get("override_town")
		if override is Dictionary and override.get("id") != null \
				and not WM.has_town(_text(override["id"])):
			bad_override += 1
		for shop in town.get("shops", []):
			if ECON.shop_by_id(_text(shop.get("id", ""))).is_empty():
				bad_shop += 1
		for vendor in town.get("vendors", []):
			if ECON.vendor_by_id(_text(vendor.get("id", ""))).is_empty():
				bad_vendor += 1
		for price in town.get("trade_prices", []):
			if ECON.item_by_id(_text(price.get("item", ""))).is_empty():
				bad_item += 1
		for condition in town.get("conditions", []):
			if _text(condition.get("strid", "")) == "" \
					or not (condition.get("value") is int or condition.get("value") is float):
				bad_condition += 1
		if not town.get("residents", []).is_empty() and not WM.population(town_id).is_empty():
			with_resident_population += 1
	_check(bad_slug == 0, "ids unicos y slug")
	_check(bad_faction == 0, "toda faccion resuelve")
	_check(bad_name == 0, "toda faccion tiene nombre")
	_check(bad_color == 0, "todo color tiene hex1/hex2")
	_check(bad_resident == 0, "todo residente/guarnicion resuelve")
	_check(bad_bar == 0, "todo bar squad resuelve")
	_check(bad_roaming == 0, "todo roaming squad resuelve")
	_check(bad_default == 0, "todo default resident resuelve")
	_check(bad_override == 0, "todo override town resuelve")
	_check(bad_shop == 0, "toda tienda existe en economy")
	_check(bad_vendor == 0, "todo vendedor existe en economy")
	_check(bad_item == 0, "todo item de precio existe en economy")
	_check(bad_condition == 0, "toda condicion tiene strid y valor numerico")
	_check(with_resident_population == EXPECTED_WITH_RESIDENTS,
			"los 274 con residentes tienen poblacion")


func _test_population() -> void:
	print("\n-- poblacion derivada --")
	var bad_range := 0
	var bad_declared := 0
	var bad_source := 0
	var with_population := 0
	for town in data["towns"]:
		var town_id := _text(town.get("id", ""))
		var pop := WM.population(town_id)
		if pop.is_empty():
			continue
		with_population += 1
		var low := int(pop.get("min", -1))
		var high := int(pop.get("max", -2))
		if low < 0 or high < low:
			bad_range += 1
		if bool(pop.get("declared", true)):
			bad_declared += 1
		var residents: Array = town.get("residents", [])
		var expected_source := "town" if not residents.is_empty() else "faction"
		if _text(pop.get("source", "")) != expected_source:
			bad_source += 1
	_check(with_population == EXPECTED_WITH_POPULATION,
			"%d pueblos con poblacion" % EXPECTED_WITH_POPULATION)
	_check(bad_range == 0, "min >= 0 y min <= max en todos")
	_check(bad_declared == 0, "ninguna poblacion se marca como declarada")
	_check(bad_source == 0, "fuente town/faction coherente con los residentes")
	var mongrel := WM.population("mongrel")
	_check(_text(mongrel.get("source", "")) == "faction",
			"Mongrel usa los residentes de su faccion")
	_check(int(mongrel.get("min", 0)) == 113 and int(mongrel.get("max", 0)) == 437,
			"Mongrel 113..437")
	_check(WM.garrison("mongrel").size() == 5, "Mongrel tiene 5 escuadras")
	_check(WM.town("dust_bandit_camp").get("population") == null,
			"un pueblo sin residentes ni fallback queda sin poblacion")


func _test_conditions() -> void:
	print("\n-- condiciones crudas (WORLD_EVENT_STATE no existe) --")
	var cannibal := WM.town("cannibal_village_override")
	var conditions := WM.conditions("cannibal_village_override")
	_check(conditions.size() == 1, "_Cannibal Village (override) tiene 1 condicion")
	if conditions.size() == 1:
		_check(_text(conditions[0].get("strid", "")) == "1531892-rebirth.mod",
				"strid de la condicion")
		_check(int(conditions[0].get("value", -1)) == 0, "valor crudo 0")
	_check(not cannibal.is_empty(), "el pueblo override carga")
	var seto := WM.conditions("admag_override_seto")
	_check(seto.size() == 2, "Admag (override) Seto tiene 2 condiciones")
	_check(WM.conditions("port_north").is_empty(), "Port North no tiene condiciones")


func _test_layouts() -> void:
	print("\n-- layouts de edificio (type_63) --")
	var by_id := {}
	for layout in WM.layouts():
		by_id[_text(layout.get("id", ""))] = layout
	_check(by_id.has("bar"), "layout bar")
	_check(by_id.has("police"), "layout police")
	_check(by_id.has("civilian_default"), "layout civilian default")
	if by_id.has("bar"):
		var bar: Dictionary = by_id["bar"]
		_check(_text(bar.get("building_strid", "")) == "611-gamedata.base",
				"bar apunta al edificio 611")
		_check(bool(bar.get("building_resolved", true)) == false,
				"BUILDING no esta volcado: sin resolver")
	if by_id.has("civilian_default"):
		_check(by_id["civilian_default"].get("building_strid") == null,
				"civilian default sin edificio")


func _test_guards() -> void:
	print("\n-- spawn_guards --")
	var guards := WM.spawn_guards("port_north", 42)
	_check(bool(guards.get("ok", false)), "Port North puede engendrar guarnicion")
	_check(_text(guards.get("error", "x")) == "", "sin error")
	_check(_text(guards.get("faction", "")) == "slave_traders", "faccion de la tirada")
	_check(_text(guards.get("role", "")) == "residents", "rol pedido residents")
	_check(_text(guards.get("role_used", "")) != "", "rol usado informado")
	_check(int(guards.get("size", 0)) > 0, "tamano > 0")
	_check(int(guards.get("size", 99)) <= 10, "tamano <= tope de escuadra (10)")
	var members = guards.get("members", [])
	_check(members is Array and not members.is_empty(), "hay miembros")
	_check(_text(guards.get("template", "")) != "", "plantilla elegida")
	_check(bool(guards.get("spawn_allowed", false)), "can_spawn deja pasar")
	_check(bool(guards.get("spawn_gate", {}).get("evaluated", true)) == false,
			"no se evaluo el estado de mundo")
	var warning := _text(guards.get("spawn_gate", {}).get("warning", ""))
	_check(warning.find("world_state_ausente") >= 0, "avisa que falta WORLD_EVENT_STATE")
	_check(bool(guards.get("template_in_town", false)),
			"la plantilla esta entre las del pueblo")
	_check(_text(guards.get("town_name", "")) == "Port North", "nombre del pueblo")
	var mongrel := WM.spawn_guards("mongrel", 7)
	_check(bool(mongrel.get("ok", false)), "Mongrel engendra con residentes de faccion")
	_check(int(mongrel.get("size", 0)) > 0, "Mongrel con tamano > 0")
	var teeth := WM.spawn_guards("bad_teeth", 3)
	_check(bool(teeth.get("ok", false)), "Bad Teeth engendra")
	_check(WM.guard_role("bad_teeth") == "default",
			"sin residentes propios: rol default")


func _test_determinism() -> void:
	print("\n-- determinismo --")
	var first := WM.spawn_guards("port_north", 1234)
	var second := WM.spawn_guards("port_north", 1234)
	_check(_text(first.get("template", "")) == _text(second.get("template", "")),
			"misma semilla -> misma plantilla")
	_check(int(first.get("size", -1)) == int(second.get("size", -1)),
			"misma semilla -> mismo tamano")
	_check(str(first.get("members", [])) == str(second.get("members", [])),
			"misma semilla -> mismos miembros")
	_check(_text(first.get("leader", "")) == _text(second.get("leader", "")),
			"misma semilla -> mismo lider")
	var another := WM.spawn_guards("port_north", 99)
	_check(_text(another.get("template", "x")) != "" or bool(another.get("ok", false)),
			"otra semilla tambien devuelve forma valida")


func _test_unknown() -> void:
	print("\n-- ids desconocidos --")
	_check(not WM.has_town("no_existe"), "has_town('no_existe') = false")
	_check(WM.town("no_existe").is_empty(), "town desconocido -> {}")
	_check(WM.town("").is_empty(), "town('') -> {}")
	_check(WM.town_name("no_existe") == "", "town_name desconocido -> \"\"")
	_check(WM.garrison("no_existe").is_empty(), "garrison desconocida -> []")
	_check(WM.population("no_existe").is_empty(), "population desconocida -> {}")
	_check(WM.vendor_ids("no_existe").is_empty(), "vendor_ids desconocido -> []")
	_check(WM.shop_ids("no_existe").is_empty(), "shop_ids desconocido -> []")
	_check(WM.guard_role("no_existe") == "", "guard_role desconocido -> \"\"")
	var unknown := WM.spawn_guards("no_existe", 1)
	_check(not bool(unknown.get("ok", true)), "spawn de pueblo desconocido falla")
	_check(_text(unknown.get("error", "")) == "pueblo_desconocido",
			"error pueblo_desconocido")
	var removed := WM.spawn_guards("cannibal_village_2", 1)
	_check(_text(removed.get("error", "")) == "pueblo_retirado",
			"pueblo REMOVED no engendra")
	var no_faction := WM.spawn_guards("floodland_sword_nest", 1)
	_check(_text(no_faction.get("error", "")) == "pueblo_sin_faccion",
			"pueblo sin faccion no engendra")
	WM.reload()
	_check(WM.town_ids().size() == EXPECTED_TOWNS, "reload() vuelve a cargar 348")


# --- utilidades --------------------------------------------------------------
## Texto seguro: JSON trae null y `String(null)`/`str(null)` no valen.
func _text(value) -> String:
	if value == null:
		return ""
	return str(value)


func _price(prices: Array, item_id: String) -> int:
	for price in prices:
		if _text(price.get("item", "")) == item_id:
			return int(price.get("pct", -1))
	return -1


func _all_faction(towns: Array, faction: String) -> bool:
	for town in towns:
		if _text(town.get("faction", "")) != faction:
			return false
	return true


func _all_active(towns: Array) -> bool:
	for town in towns:
		if bool(town.get("removed", true)):
			return false
	return true


func _has_id(towns: Array, town_id: String) -> bool:
	for town in towns:
		if _text(town.get("id", "")) == town_id:
			return true
	return false


func _count_removed() -> int:
	var total := 0
	for town in data["towns"]:
		if bool(town.get("removed", false)):
			total += 1
	return total


func _is_slug(text: String) -> bool:
	if text.is_empty() or text.begins_with("_") or text.ends_with("_"):
		return false
	if text.find("__") >= 0:
		return false
	for i in range(text.length()):
		var c := text[i]
		if not (c >= "a" and c <= "z") and not (c >= "0" and c <= "9") and c != "_":
			return false
	return true


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
