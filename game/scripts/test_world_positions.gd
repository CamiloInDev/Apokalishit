extends SceneTree
## Test headless de las POSICIONES del mapa M3 (carril AS2).
##
##   godot --headless --path game -s scripts/test_world_positions.gd
##
## No va en `scripts/game.ps1`: es la suite propia del carril AS2, como
## `test_world_map.gd` lo es del carril AG y `scripts/validate_world_positions.py`
## del carril AN. Comprueba el contrato sobre `game/data/world_positions.json`:
##   - cargan 348 pueblos, 403 colocaciones, 624 zonas y 15.580 edificios
##   - 275 pueblos con posicion (172 medidas, 103 derivadas) y 73 ausentes
##   - `town_position` respeta mundo explicito y no cae a otro mundo
##   - `distance_towns` es simetrica, en plano x/z y -1.0 si falta el dato
##   - `nearest_town` / `towns_in_radius` coinciden con los pueblos del doc
##   - `zone_for_town` no inventa dueno y suma las 383 zonas enlazadas
##   - `position_status` distingue medida/derivada/ausente/desconocido
##   - no hay NaN/Inf en coordenadas ni distancias
##
## Los numeros se rehacen con `python scripts/parse_leveldata.py` y los valida
## `python scripts/validate_world_positions.py`.

const WM := preload("res://scripts/world_map.gd")

const EXPECTED_TOWNS := 348
const EXPECTED_WITH_POSITION := 275
const EXPECTED_MEASURED := 172
const EXPECTED_DERIVED := 103
const EXPECTED_ABSENT := 73
const EXPECTED_PLACEMENTS := 403
const EXPECTED_ZONES := 624
const EXPECTED_BUILDINGS := 15580
const EXPECTED_LINKED_ZONES := 383
const EXPECTED_PLACEMENTS_BY_WORLD := {
	"base": 20,
	"Newwworld": 78,
	"rebirth": 286,
	"Dialogue": 19,
}
const WORLDS := ["base", "Newwworld", "rebirth", "Dialogue"]

var failures := 0
var data: Dictionary


func _initialize() -> void:
	print("== posiciones del mapa M3 (world_positions.json) ==")
	data = WM.positions_data()
	if data.is_empty():
		_fail("no carga game/data/world_positions.json")
		quit(1)
		return
	await process_frame
	_test_load()
	_test_position()
	_test_worlds()
	_test_distance()
	_test_nearest()
	_test_radius()
	_test_zones()
	_test_status()
	_test_placements()
	_test_finite()
	_test_unknown()
	if failures == 0:
		print("\n== MAPA POSICIONES OK ==")
	else:
		print("\n== FALLOS MAPA POSICIONES: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_load() -> void:
	print("\n-- cargan las tablas --")
	var counts: Dictionary = data["meta"]["counts"]
	_check(data["towns"].size() == EXPECTED_TOWNS, "%d pueblos en el volcado" % EXPECTED_TOWNS)
	_check(data["placements"].size() == EXPECTED_PLACEMENTS, "%d colocaciones" % EXPECTED_PLACEMENTS)
	_check(data["zones"].size() == EXPECTED_ZONES, "%d zonas" % EXPECTED_ZONES)
	_check(int(counts["buildings"]) == EXPECTED_BUILDINGS, "%d edificios" % EXPECTED_BUILDINGS)
	_check(WM.world_ids() == WORLDS, "4 mundos en orden base -> Dialogue")
	_check(WM.town_ids().size() == EXPECTED_TOWNS, "town_ids conserva los 348 de towns.json")

	var with_position := 0
	var measured := 0
	var absent := 0
	for town_id in WM.town_ids():
		var status := WM.position_status(town_id)
		_check_silent(bool(status["ok"]), "status ok para " + town_id)
		match _text(status["status"]):
			"medida":
				with_position += 1
				measured += 1
			"derivada":
				with_position += 1
			"ausente":
				absent += 1
			_:
				_fail("status raro para " + town_id + ": " + _text(status["status"]))
	_check(with_position == EXPECTED_WITH_POSITION, "%d pueblos con posicion" % EXPECTED_WITH_POSITION)
	_check(measured == EXPECTED_MEASURED, "%d medidas" % EXPECTED_MEASURED)
	_check(with_position - measured == EXPECTED_DERIVED, "%d derivadas" % EXPECTED_DERIVED)
	_check(absent == EXPECTED_ABSENT, "%d ausentes" % EXPECTED_ABSENT)
	_check(with_position + absent == EXPECTED_TOWNS, "275 + 73 = 348")

	var y_measured := 0
	var y_sentinel := 0
	var y_flat := 0
	for town_id in WM.town_ids():
		var pos := WM.town_position(town_id)
		if pos.is_empty():
			continue
		match _text(pos["y_status"]):
			"measured":
				y_measured += 1
				_check_silent(bool(pos["has_altitude"]), "measured implica has_altitude")
			"sentinel":
				y_sentinel += 1
				_check_silent(not bool(pos["has_altitude"]), "sentinel no es altura")
			"flat":
				y_flat += 1
				_check_silent(not bool(pos["has_altitude"]), "flat no es altura")
			_:
				_fail("y_status raro en " + town_id)
	_check(y_measured == 232, "232 posiciones de referencia con altura medida")
	_check(y_sentinel == 40, "40 con centinela -99")
	_check(y_flat == 3, "3 planas (0)")
	_check(y_measured + y_sentinel + y_flat == EXPECTED_WITH_POSITION, "232 + 40 + 3 = 275")


func _test_position() -> void:
	print("\n-- town_position --")
	var catun := WM.town_position("catun")
	_check(not catun.is_empty(), "catun tiene posicion")
	_check(catun["id"] == "catun" and catun["name"] == "Catun", "id y nombre")
	_check(catun["world"] == "base", "referencia de catun en base")
	_check(_near(float(catun["x"]), -31719.8, 0.05), "catun x = -31719.8")
	_check(_near(float(catun["z"]), 50154.3, 0.05), "catun z = 50154.3")
	_check(_near(float(catun["y"]), 0.0, 0.001), "catun y = 0")
	_check(catun["y_status"] == "flat" and not bool(catun["has_altitude"]), "catun flat sin altura")
	_check(not bool(catun["derived"]), "catun no derivada")
	_check(int(catun["placement"]) == 9, "catun colocacion 9")

	var eyesocket := WM.town_position("eyesocket")
	_check(eyesocket["y_status"] == "sentinel", "eyesocket trae centinela")
	_check(_near(float(eyesocket["y"]), -99.0, 0.001), "eyesocket y = -99")
	_check(not bool(eyesocket["has_altitude"]), "sentinel no se usa como altura")

	var catun_rebirth := WM.town_position("catun", "rebirth")
	_check(not catun_rebirth.is_empty(), "catun tambien esta en rebirth")
	_check(_near(float(catun_rebirth["x"]), -6933.4, 0.05), "catun rebirth x")
	_check(_near(float(catun_rebirth["z"]), 81717.2, 0.05), "catun rebirth z")
	_check(catun_rebirth["y_status"] == "measured", "catun rebirth con altura medida")
	_check(bool(catun_rebirth["has_altitude"]), "rebirth si tiene altura")
	_check(_near(float(catun_rebirth["y"]), 827.702, 0.01), "catun rebirth y = 827.7")
	_check(catun_rebirth["world"] == "rebirth", "mundo explicito en la copia")

	var traders := WM.town_position("traders_edge", "base")
	_check(not traders.is_empty() and bool(traders["derived"]) == false, "traders_edge base medida")
	_check(_near(float(traders["x"]), -3272.6, 0.05), "traders_edge x")

	var admag := WM.town_position("admag")
	_check(admag["world"] == "rebirth", "admag solo tiene rebirth: referencia coherente")
	_check(WM.town_position("admag", "base").is_empty(), "admag no finge posicion en base")
	_check(WM.town_position("admag", "Dialogue").is_empty(), "admag no finge posicion en Dialogue")

	var derived := WM.town_position("cannibal_village_override")
	_check(bool(derived["derived"]), "posicion derivada marcada")
	_check(_text(derived.get("from", "")) == "flotsam_village", "derivada de flotsam_village")
	_check(derived["world"] == "rebirth", "derivada en rebirth")
	var derived_world := WM.town_position("cannibal_village_override", "rebirth")
	_check(derived_world.is_empty(),
		"una derivada no tiene colocacion propia en ningun mundo")
	_check(WM.town_position("cannibal_village_override", "base").is_empty(),
		"la derivada no se cuela en base")

	_check(WM.has_position("catun"), "has_position(catun)")
	_check(WM.has_position("catun", "rebirth"), "has_position(catun, rebirth)")
	_check(not WM.has_position("bark_override_prosperous_2"), "has_position ausente = false")
	_check(not WM.has_position("no_existe"), "has_position desconocido = false")


func _test_worlds() -> void:
	print("\n-- mundos --")
	var seen := {}
	for placement in data["placements"]:
		var world := _text(placement["world"])
		seen[world] = int(seen.get(world, 0)) + 1
	for world in WORLDS:
		_check(int(seen.get(world, 0)) == int(EXPECTED_PLACEMENTS_BY_WORLD[world]),
			"%s: %d colocaciones" % [world, EXPECTED_PLACEMENTS_BY_WORLD[world]])
	_check(WM.town_position("catun", "nope").is_empty(), "mundo inexistente -> {}")
	_check(WM.towns_in_radius(0.0, 0.0, 10000.0, "nope").is_empty(), "radius en mundo inexistente -> []")
	_check(WM.nearest_town(0.0, 0.0, "nope").is_empty(), "nearest en mundo inexistente -> {}")
	_check(WM.distance_towns("catun", "traders_edge", "nope") == WM.NO_DISTANCE,
		"distancia en mundo inexistente -> -1.0")

	var dialogue_positions := 0
	for town_id in WM.town_ids():
		if not WM.town_position(town_id, "Dialogue").is_empty():
			dialogue_positions += 1
	_check(dialogue_positions == 16, "16 pueblos con posicion en Dialogue")

	var nearest_dialogue := WM.nearest_town(0.0, 0.0, "Dialogue")
	_check(not nearest_dialogue.is_empty(), "nearest en Dialogue devuelve algo")
	_check(_text(nearest_dialogue.get("world", "")) == "Dialogue", "nearest respeta el mundo")
	_check(_text(nearest_dialogue.get("world", "")) != "base", "nearest no cae a base")


func _test_distance() -> void:
	print("\n-- distancias --")
	var catun_traders := WM.distance_towns("catun", "traders_edge")
	_check(_near(catun_traders, 31365.42, 1.0), "catun -> traders_edge = 31365.4 u (3,1 km)")
	_check(_near(WM.distance_towns("catun", "traders_edge", "base"), 31365.42, 1.0),
		"misma distancia en base explicito")
	_check(_near(catun_traders, WM.distance_towns("traders_edge", "catun"), 0.0001),
		"distancia simetrica")
	_check(WM.distance_towns("catun", "catun") == 0.0, "distancia a si mismo = 0")
	_check(WM.distance_towns("catun", "no_existe") == WM.NO_DISTANCE, "desconocido -> -1.0")
	_check(WM.distance_towns("no_existe", "catun") == WM.NO_DISTANCE, "-1.0 tambien invertido")
	_check(WM.distance_towns("", "catun") == WM.NO_DISTANCE, "id vacio -> -1.0")
	_check(WM.distance_towns("catun", "admag", "base") == WM.NO_DISTANCE,
		"admag no tiene base: no se mezclan mundos")

	var eyesocket_heft := WM.distance_towns("eyesocket", "heft", "base")
	_check(_near(eyesocket_heft, 49278.46, 1.0), "eyesocket -> heft = 49278.5 u (4,9 km)")
	var catun_eyesocket := WM.distance_towns("catun", "eyesocket", "base")
	_check(_near(catun_eyesocket, 58046.99, 1.0), "catun -> eyesocket = 58047.0 u (5,8 km)")
	_check(is_finite(catun_traders) and catun_traders > 0.0, "distancia finita y positiva")

	var rebirth_pair := WM.distance_towns("catun", "admag", "rebirth")
	_check(is_finite(rebirth_pair) and rebirth_pair > 0.0, "catun -> admag en rebirth es finita")


func _test_nearest() -> void:
	print("\n-- nearest_town --")
	var origin := WM.nearest_town(0.0, 0.0, "base")
	_check(not origin.is_empty(), "hay pueblo cercano al origen en base")
	_check(_text(origin.get("id", "")) == "cannibal_village_2", "origen base -> cannibal_village_2")
	_check(_near(float(origin.get("distance", -1.0)), 16618.18, 1.0), "a 16618.2 u (1,7 km)")
	_check(float(origin["distance"]) <= 20000.0, "menos de 20 km del origen")

	var catun := WM.town_position("catun")
	var at_catun := WM.nearest_town(float(catun["x"]), float(catun["z"]))
	_check(_text(at_catun.get("id", "")) == "catun", "en catun, nearest = catun")
	_check(_near(float(at_catun.get("distance", -1.0)), 0.0, 0.001), "distancia 0")
	_check(not bool(at_catun["derived"]), "nearest devuelve la posicion normalizada")

	var rebirth := WM.nearest_town(float(catun["x"]), float(catun["z"]), "rebirth")
	_check(_text(rebirth.get("id", "")) != "", "nearest en rebirth devuelve pueblo")
	_check(_text(rebirth.get("world", "")) == "rebirth", "nearest en rebirth no cae a base")

	var far_away := WM.nearest_town(1.0e9, 1.0e9, "base")
	_check(not far_away.is_empty(), "incluso muy lejos devuelve el mas cercano")
	_check(is_finite(float(far_away["distance"])), "su distancia es finita")


func _test_radius() -> void:
	print("\n-- towns_in_radius --")
	var catun := WM.town_position("catun")
	var cx := float(catun["x"])
	var cz := float(catun["z"])
	var ring := WM.towns_in_radius(cx, cz, 30000.0, "base")
	_check(ring.size() == 4, "4 pueblos a 30 km de catun en base")
	if ring.size() == 4:
		var ids := []
		var previous := -1.0
		for town in ring:
			ids.append(_text(town["id"]))
			var distance := float(town["distance"])
			_check(distance <= 30000.0, "%s dentro del radio" % _text(town["id"]))
			_check(distance >= previous, "%s ordenado por distancia" % _text(town["id"]))
			previous = distance
		_check(ids[0] == "catun", "el primero es catun")
		_check(ids.has("stone_camp_ii"), "entra stone_camp_ii (14718.6)")
		_check(ids.has("mercenary_base"), "entra mercenary_base (16690.4)")
		_check(ids.has("brink"), "entra brink (27201.0)")
		_check(_near(float(ring[0]["distance"]), 0.0, 0.001), "catun a distancia 0")

	var tight := WM.towns_in_radius(cx, cz, 20000.0, "base")
	_check(tight.size() == 3, "a 20 km solo 3")
	_check(tight.size() > 0 and _text(tight[0]["id"]) == "catun", "el mas cercano sigue siendo catun")

	var catun_rebirth := WM.town_position("catun", "rebirth")
	var ring_rebirth := WM.towns_in_radius(float(catun_rebirth["x"]), float(catun_rebirth["z"]), 30000.0, "rebirth")
	_check(ring_rebirth.size() == 4, "4 pueblos a 30 km de catun en rebirth")
	if ring_rebirth.size() == 4:
		var rebirth_ids := []
		for town in ring_rebirth:
			rebirth_ids.append(_text(town["id"]))
			_check(_text(town["world"]) == "rebirth", "solo pueblos de rebirth")
		_check(rebirth_ids.has("the_old_prison") and rebirth_ids.has("squish") and rebirth_ids.has("capital"),
			"the_old_prison/squish/capital dentro del radio")

	_check(WM.towns_in_radius(cx, cz, 0.0, "base").is_empty(), "radio 0 -> []")
	_check(WM.towns_in_radius(cx, cz, -5.0, "base").is_empty(), "radio negativo -> []")
	var none := WM.towns_in_radius(1.0e9, 1.0e9, 10.0, "base")
	_check(none.is_empty(), "radio lejos de todo -> []")


func _test_zones() -> void:
	print("\n-- zone_for_town --")
	var catun := WM.zone_for_town("catun")
	_check(catun.size() == 2, "catun tiene 2 zonas")
	if catun.size() == 2:
		_check(catun[0]["world"] == "base" and catun[1]["world"] == "rebirth", "orden base -> rebirth")
		_check(_index_is(catun[0]["index"], 12, 21), "zona base [12,21]")
		_check(_index_is(catun[1]["index"], 30, 49), "zona rebirth [30,49]")
		_check(int(catun[0]["building_count"]) == 116, "116 edificios en base")
		_check(int(catun[1]["building_count"]) == 132, "132 en rebirth")
		_check(catun[0]["link"] == "nearest", "base enlazada por distancia")
		_check(catun[1]["link"] == "zone_cell", "rebirth enlazada por celda medida")
		_check(_near(float(catun[0]["nearest_distance"]), 138.7, 0.1), "distancia 138.7 u")
		_check(_near(float(catun[1]["nearest_distance"]), 81.6, 0.1), "distancia 81.6 u")

	var base_only := WM.zone_for_town("catun", "base")
	_check(base_only.size() == 1, "filtro de mundo en zone_for_town")
	_check(WM.zone_for_town("catun", "Newwworld").is_empty(), "catun no tiene zonas en Newwworld")

	var traders := WM.zone_for_town("traders_edge")
	_check(traders.size() == 3, "traders_edge tiene 3 zonas")
	if traders.size() == 3:
		_check(_index_is(traders[0]["index"], 15, 22) and _index_is(traders[1]["index"], 31, 45),
			"base ordenado por rejilla")
		_check(traders[2]["world"] == "rebirth", "tercera en rebirth")

	var hive := WM.zone_for_town("hive_village")
	_check(hive.size() == 18, "hive_village tiene 18 zonas")
	_check(not hive.is_empty() and hive[0]["world"] == "Newwworld", "empieza en Newwworld")

	var total := 0
	for town_id in WM.town_ids():
		for zone in WM.zone_for_town(town_id):
			total += 1
			_check_silent(zone["link"] == "zone_cell" or zone["link"] == "nearest", "link valido")
			_check_silent(float(zone["nearest_distance"]) >= 0.0, "distancia no negativa")
			if zone["link"] == "nearest":
				_check_silent(float(zone["nearest_distance"]) <= 2000.0, "nearest <= 2000 u")
	_check(total == EXPECTED_LINKED_ZONES, "las 383 zonas enlazadas tienen pueblo (sin duplicar)")

	var with_cells := 0
	for zone in WM.zone_for_town("catun"):
		if zone["link"] == "zone_cell":
			with_cells += 1
	_check(with_cells == 1, "solo la celda medida es zone_cell en catun")
	_check(WM.zone_for_town("no_existe").is_empty(), "pueblo desconocido -> []")
	_check(WM.zone_for_town("bark_override_prosperous_2").is_empty(), "pueblo ausente -> []")


func _test_status() -> void:
	print("\n-- position_status --")
	var catun := WM.position_status("catun")
	_check(bool(catun["ok"]), "catun ok")
	_check(catun["status"] == "medida", "catun medida")
	_check(catun["world"] == "base", "catun en base")
	_check(catun["y_status"] == "flat" and not bool(catun["has_altitude"]), "catun sin altura")
	_check(catun["worlds"] == ["base", "rebirth"], "catun colocado en 2 mundos")
	_check(_near(float(catun["x"]), -31719.8, 0.05), "status trae x")
	_check(_near(float(catun["z"]), 50154.3, 0.05), "status trae z")

	var eyesocket := WM.position_status("eyesocket")
	_check(eyesocket["status"] == "medida", "eyesocket medida (aunque y sea centinela)")
	_check(eyesocket["y_status"] == "sentinel", "eyesocket sentinel")
	_check(not bool(eyesocket["has_altitude"]), "sentinel: sin altura")

	var derived := WM.position_status("cannibal_village_override")
	_check(derived["status"] == "derivada", "override marcada derivada")
	_check(bool(derived["derived"]), "derived = true")
	_check(derived["world"] == "rebirth", "derivada en rebirth")

	var absent := WM.position_status("bark_override_prosperous_2")
	_check(bool(absent["ok"]), "ausente consultado ok")
	_check(absent["status"] == "ausente", "ausente")
	_check(absent["error"] == "sin_posicion", "motivo sin_posicion")
	_check(absent["world"] == "" and absent["worlds"] == [], "ausente sin mundo")
	_check(absent["name"] != "", "ausente conserva el nombre")

	var unknown := WM.position_status("no_existe")
	_check(not bool(unknown["ok"]), "desconocido no ok")
	_check(unknown["status"] == "desconocido", "desconocido")
	_check(unknown["error"] == "pueblo_desconocido", "motivo pueblo_desconocido")
	_check(WM.position_status("").status == "desconocido", "id vacio desconocido")

	var admag := WM.position_status("admag")
	_check(admag["status"] == "medida", "admag medida")
	_check(admag["world"] == "rebirth", "admag sin base: referencia rebirth")
	_check(admag["worlds"] == ["rebirth"], "admag solo rebirth")
	_check(bool(admag["has_altitude"]), "admag con altura medida")


func _test_placements() -> void:
	print("\n-- colocaciones y cruce con towns.json --")
	# `positions_by_world` guarda UNA posicion por pueblo y mundo (la primera
	# colocacion): los pueblos genericos se colocan muchas veces y el JSON no
	# duplica la fila. Se comprueba contra `placements[placement]`.
	var pairs := 0
	var bad := 0
	for entry in data["towns"]:
		var town_id := _text(entry.get("id", ""))
		var by_world = entry.get("positions_by_world", {})
		if not (by_world is Dictionary):
			continue
		for world in by_world.keys():
			pairs += 1
			var source = by_world[world]
			if not (source is Dictionary):
				bad += 1
				continue
			var pos := WM.town_position(town_id, _text(world))
			if pos.is_empty():
				bad += 1
				continue
			if not (_near(float(pos["x"]), float(source["x"]), 0.001)
					and _near(float(pos["z"]), float(source["z"]), 0.001)
					and _near(float(pos["y"]), float(source["y"]), 0.001)):
				bad += 1
			elif _text(pos["y_status"]) != _text(source["y_status"]):
				bad += 1
	_check(pairs == 223, "223 pares pueblo-mundo con posicion propia")
	_check(bad == 0, "223/223 posiciones por mundo coinciden con su colocacion fuente")

	var placements_bad := 0
	for placement in data["placements"]:
		if not WM.has_town(_text(placement["town"])):
			placements_bad += 1
	_check(placements_bad == 0, "las 403 colocaciones apuntan a un pueblo conocido")

	var mismatched := 0
	for entry in data["towns"]:
		var town_id := _text(entry.get("id", ""))
		if not WM.has_town(town_id):
			mismatched += 1
		elif WM.town_name(town_id) != _text(entry.get("name", "")):
			mismatched += 1
	_check(mismatched == 0, "348/348 ids y nombres cruzan con towns.json")

	var override_matched := 0
	for entry in data["towns"]:
		if entry.get("override_town") == null:
			continue
		override_matched += 1
	_check(override_matched == 117, "117 pueblos con override en el volcado")
	var with_derived := 0
	for entry in data["towns"]:
		var position = entry.get("position")
		if position is Dictionary and bool(position.get("derived", false)):
			with_derived += 1
	_check(with_derived == EXPECTED_DERIVED, "103 derivadas, una por override sin dato propio")


func _test_finite() -> void:
	print("\n-- sin NaN ni Inf --")
	var bad := 0
	for town_id in WM.town_ids():
		var pos := WM.town_position(town_id)
		if pos.is_empty():
			continue
		if not (is_finite(float(pos["x"])) and is_finite(float(pos["y"])) and is_finite(float(pos["z"]))):
			bad += 1
	_check(bad == 0, "275 posiciones finitas")

	var catun := WM.town_position("catun")
	var ring := WM.towns_in_radius(float(catun["x"]), float(catun["z"]), 200000.0)
	var bad_ring := 0
	var bad_order := 0
	var previous := -1.0
	for town in ring:
		var distance := float(town["distance"])
		if not is_finite(distance):
			bad_ring += 1
		if distance < previous:
			bad_order += 1
		previous = distance
	_check(bad_ring == 0, "distancias de towns_in_radius finitas")
	_check(bad_order == 0, "orden estrictamente no decreciente")
	_check(ring.size() == EXPECTED_WITH_POSITION, "radio infinito devuelve los 275 con posicion")

	_check(WM.nearest_town(NAN, 0.0).is_empty(), "nearest con NaN -> {}")
	_check(WM.nearest_town(0.0, INF).is_empty(), "nearest con Inf -> {}")
	_check(WM.towns_in_radius(NAN, 0.0, 1000.0).is_empty(), "radius con NaN -> []")
	_check(WM.towns_in_radius(0.0, 0.0, NAN).is_empty(), "radio NaN -> []")


func _test_unknown() -> void:
	print("\n-- ids y parametros desconocidos --")
	_check(WM.town_position("").is_empty(), "id vacio -> {}")
	_check(WM.town_position("no_existe").is_empty(), "id desconocido -> {}")
	_check(WM.town_position("no_existe", "base").is_empty(), "id desconocido con mundo -> {}")
	_check(WM.town_position("catun", "").world == "base", "mundo vacio = referencia")
	_check(WM.zone_for_town("").is_empty(), "zone_for_town vacio -> []")
	_check(WM.distance_towns("no_existe", "no_existe_2") == WM.NO_DISTANCE, "dos desconocidos -> -1.0")
	_check(WM.world_ids().size() == 4, "world_ids devuelve copia de 4")

	# La copia devuelta no debe romper la cache estatica.
	var first := WM.town_position("catun")
	first["x"] = 123456.0
	var again := WM.town_position("catun")
	_check(_near(float(again["x"]), -31719.8, 0.05), "town_position devuelve copia, no la cache")


func _text(value) -> String:
	if value == null:
		return ""
	return str(value)


func _near(value: float, expected: float, tolerance: float) -> bool:
	return absf(value - expected) <= tolerance


## Los indices de zona vienen de JSON como numeros; no se comparan Arrays de
## tipos distintos (`[12.0, 21.0] == [12, 21]` es false en Godot 4).
func _index_is(index, x: int, z: int) -> bool:
	if not (index is Array) or index.size() != 2:
		return false
	return int(index[0]) == x and int(index[1]) == z


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


## Igual que `_check` pero sin imprimir: para bucles de 348 casos.
func _check_silent(cond: bool, label: String) -> void:
	if not cond:
		print("  [XX] " + label)
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
