class_name Travel
extends RefCounted
## VIAJE Y ENCUENTROS (carril BU): el campamento se mueve por el mapa medido.
##
## QUÉ ES MEDIDO Y QUÉ ES DISEÑO (docs/m3-viaje.md)
## -------------------------------------------------
## - **Medido**: los pueblos y sus coordenadas (`world_positions.json`, carril
##   AN), su región (`town_regions.json` / `world_names.json`), su población
##   (`towns.json`) y la facción del tema que les asignó el carril BB. La
##   distancia sale de `WorldMap.distance_towns` en el plano de REFERENCIA
##   (`world = ""`), el mismo que particiona `town_regions.json`; no se mezclan
##   mundos explícitos.
## - **Diseño**: la marcha diaria (2 km/día), el radio de búsqueda (6 km), el
##   número de destinos (4..6), la probabilidad de encuentro (40 % pelea, 30 %
##   comerciante, 30 % nada), la regla de "no dos encuentros seguidos", el
##   descuento del buhonero (20 %) y el tope de rivales por día. Nada de esto
##   está en el FCS.
## - La escuadra enemiga SÍ sale del árbitro: `AIDirector.squad_for(faccion,
##   rol, semilla)` con el rol que el pueblo declara (`WorldMap.guard_role`).
##
## API
## ---
##   Travel.destinations(run)            -> 4..6 destinos cercanos (dicts)
##   Travel.travel_to(run, dest)         -> gasta días, mueve el campamento y
##                                          tira el encuentro (determinista)
##   Travel.encounter_setup(run)         -> lo que lee `RunLoop.battle_setup`
##   Travel.merchant_offers(run)         -> tienda del buhonero (-20 %)
##   Travel.clear_encounter(run)         -> el encuentro ya se peleó
##   Travel.days_for_km(km) / Travel.loot_tier_for(...)
##
## LÍMITES: sin mapa 3D ni viaje visual (el viaje es una lista de teclas y un
## contador de días); sin hambre, agua ni peaje; el camino no cura (solo pasa el
## día); una sola tirada de encuentro por viaje.

const WM := preload("res://scripts/world_map.gd")
const FP := preload("res://scripts/faction_profile.gd")
const AI := preload("res://scripts/ai_director.gd")
const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const PROG := preload("res://scripts/progression.gd")

const NAMES_PATH := "res://data/world_names.json"

## Marcha diaria (DISEÑO): a pie, por trocha y con el botín a cuestas. La
## distancia sí es medida; el tiempo que se tarda, no.
const MARCH_KM_PER_DAY := 2.0
## Unidades de Kenshi -> metros (1 u = 0,1 m, medido).
const UNIT_TO_M := 0.1
## Radio de búsqueda de destinos: 60.000 u = 6 km (DISEÑO).
const SEARCH_RADIUS_U := 60000.0
## Distancia mínima para contar como otro pueblo (DISEÑO): 50 m. Varias
## colocaciones `override` caen en la MISMA coordenada que el campamento y no
## son un viaje.
const MIN_DESTINATION_KM := 0.05
## Destinos que ofrece la lista (DISEÑO): 6, y por lo menos 4 si el filtro
## estricto (facción de tema + población) deja menos.
const MAX_DESTINATIONS := 6
const MIN_DESTINATIONS := 4
## Reparto del encuentro sobre 100 (DISEÑO). Base sin reputación.
const FIGHT_CHANCE := 40
const MERCHANT_CHANCE := 30
## Reputación con la facción del DESTINO (carril CE). Escala la tirada sin
## cambiar los dados: la misma semilla da el mismo `roll`, pero las bandas se
## mueven. Umbrales de DISEÑO (no hay constante medida de "te atacan por
## reputación"; `Faction` solo mide relaciones entre facciones).
const REP_HOSTILE_AT := -25
const REP_FRIENDLY_AT := 25
## Puntos porcentuales que mueve cada estado de ánimo (DISEÑO).
const REP_SHIFT := 20
## Tope de rivales en un encuentro (el mismo del bucle de partida).
const ENCOUNTER_MAX := 4
## Descuento del buhonero del camino (DISEÑO).
const MERCHANT_DISCOUNT := 0.8
## Facción de reserva si el destino no tiene escuadra válida (la de la demo).
const FALLBACK_FACTION := "berserkers"

static var _names := {}
static var _regions := {}
static var _names_loaded := false
static var _theme_by_measured := {}
static var _inverse_loaded := false


# --- Datos de nombres y regiones (solo lectura) ------------------------------

static func _load_names() -> void:
	if _names_loaded:
		return
	_names_loaded = true
	var file := FileAccess.open(NAMES_PATH, FileAccess.READ)
	if file == null:
		push_error("Travel: no se pudo abrir " + NAMES_PATH)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("Travel: JSON inválido en " + NAMES_PATH)
		return
	for entry in (parsed as Dictionary).get("names", []):
		if not (entry is Dictionary):
			continue
		var id := String((entry as Dictionary).get("source_id", ""))
		if id != "":
			_names[id] = entry
	for region in (parsed as Dictionary).get("meta", {}).get("regions", []):
		if region is Dictionary and String((region as Dictionary).get("id", "")) != "":
			_regions[String(region["id"])] = String(region.get("name", ""))
	_build_inverse()


## Solo para tests: vuelve a leer nombres y el puente de facciones.
static func reload() -> void:
	_names = {}
	_regions = {}
	_names_loaded = false
	_theme_by_measured = {}
	_inverse_loaded = false


## Puente medido -> tema recorriendo el declarado en `FactionProfile`
## (`MEASURED_FACTION`). No se inventa otra tabla.
static func _build_inverse() -> void:
	if _inverse_loaded:
		return
	_inverse_loaded = true
	for faction_id in FP.faction_ids():
		var mapped: Dictionary = FP.measured_faction(String(faction_id))
		var measured := String(mapped.get("id", ""))
		if measured != "" and not _theme_by_measured.has(measured):
			_theme_by_measured[measured] = String(faction_id)


static func name_of(town_id: String) -> String:
	_load_names()
	var entry = _names.get(town_id, {})
	return String((entry as Dictionary).get("name", "")) if entry is Dictionary else ""


static func region_of(town_id: String) -> String:
	_load_names()
	var entry = _names.get(town_id, {})
	if not (entry is Dictionary):
		return ""
	return String((entry as Dictionary).get("region", ""))


static func region_name(region_id: String) -> String:
	_load_names()
	return String(_regions.get(region_id, region_id))


static func size_of(town_id: String) -> String:
	_load_names()
	var entry = _names.get(town_id, {})
	return String((entry as Dictionary).get("size", "")) if entry is Dictionary else ""


## Facción del TEMA del pueblo (carril BB). Si el pueblo no está en
## `world_names.json`, se traduce su facción medida con el puente declarado.
static func theme_faction(town_id: String) -> String:
	_load_names()
	var entry = _names.get(town_id, {})
	if entry is Dictionary:
		var theme := String((entry as Dictionary).get("theme_faction", ""))
		if theme != "" and theme != "sin_faccion" and FP.has_faction(theme):
			return theme
	var measured := String(WM.town(town_id).get("faction", ""))
	if measured == "":
		return ""
	return String(_theme_by_measured.get(measured, ""))


static func faction_name(theme_id: String) -> String:
	return FP.faction_name(theme_id)


## Id MEDIDO de la facción del tema (`the_holy_nation` para los Velados).
static func measured_faction(theme_id: String) -> String:
	return String(FP.measured_faction(theme_id).get("id", ""))


# --- Distancias y días -------------------------------------------------------

static func km_between(a: String, b: String) -> float:
	var units := WM.distance_towns(a, b, "")
	if units < 0.0:
		return -1.0
	return units * UNIT_TO_M / 1000.0


## Días de marcha para una distancia (mínimo 1: no se viaja en el mismo día).
static func days_for_km(km: float) -> int:
	if not is_finite(km) or km <= 0.0:
		return 0
	return maxi(1, ceili(km / MARCH_KM_PER_DAY))


## Nivel de botín del destino (DISEÑO sobre población y doctrina medidas).
static func loot_tier_for(population: int, aggression := 50) -> String:
	if population >= 100 or aggression >= 70:
		return "high"
	if population >= 20 or aggression >= 55:
		return "mid"
	return "low"


## Tope de rivales del día (misma escala que `RunLoop.battle_setup`).
static func day_enemy_cap(day: int) -> int:
	return clampi(1 + int(maxi(0, int(day) - 1) / 2), 1, ENCOUNTER_MAX)


# --- Destinos ----------------------------------------------------------------

static func origin_town(run) -> String:
	if run != null:
		var current := String(run.current_town)
		if current != "":
			return current
		var home := String(run.home_town)
		if home != "":
			return home
	return RUN.HOME_TOWN


## Ficha de un destino desde el pueblo de origen. `{}` si no vale.
static func destination(run, town_id: String) -> Dictionary:
	var origin := origin_town(run)
	if town_id == "" or town_id == origin:
		return {}
	var name := name_of(town_id)
	if name == "":
		return {}
	var record: Dictionary = WM.town(town_id)
	if record.is_empty() or bool(record.get("removed", false)):
		return {}
	var pos := WM.town_position(town_id, "")
	if pos.is_empty():
		return {}
	var km := km_between(origin, town_id)
	if km < MIN_DESTINATION_KM:
		return {}
	var theme := theme_faction(town_id)
	var pop_doc: Dictionary = WM.population(town_id)
	var population := int(pop_doc.get("max", 0))
	var region := region_of(town_id)
	var aggression := int(FP.doctrine(theme).get("aggression", 50)) if theme != "" else 50
	return {
		"id": town_id,
		"name": name,
		"region": region,
		"region_name": region_name(region),
		"size": size_of(town_id),
		"distance_u": km * 1000.0 / UNIT_TO_M,
		"km": km,
		"days": days_for_km(km),
		"theme_faction": theme,
		"faction_name": faction_name(theme) if theme != "" else "sin facción",
		"measured_faction": measured_faction(theme) if theme != "" else "",
		"population": population,
		"aggression": aggression,
		"loot_tier": loot_tier_for(population, aggression),
		"x": float(pos.get("x", 0.0)),
		"z": float(pos.get("z", 0.0)),
	}


## Lista de 4..6 destinos cercanos. Primero con facción de tema y población
## (>0); si quedan menos de 4, se relaja el filtro. Orden: distancia y, en
## empate, id (determinista).
static func destinations(run, limit := MAX_DESTINATIONS) -> Array:
	var origin := origin_town(run)
	var pos := WM.town_position(origin, "")
	if pos.is_empty():
		return []
	var radius: Array = WM.towns_in_radius(float(pos["x"]), float(pos["z"]),
			SEARCH_RADIUS_U, "")
	var strict := _collect(run, origin, radius, true)
	if strict.size() < MIN_DESTINATIONS:
		strict = _collect(run, origin, radius, false)
	if strict.size() > limit:
		strict.resize(limit)
	return strict


static func _collect(run, origin: String, radius: Array, strict: bool) -> Array:
	var out: Array = []
	var seen := {}
	for raw in radius:
		if not (raw is Dictionary):
			continue
		var town_id := String((raw as Dictionary).get("id", ""))
		if town_id == "" or town_id == origin or seen.has(town_id):
			continue
		var dest := destination(run, town_id)
		if dest.is_empty():
			continue
		if strict and (String(dest["theme_faction"]) == ""
				or int(dest["population"]) <= 0):
			continue
		# Varios pueblos "override" comparten coordenada: cuenta uno solo (el
		# primero que llega ya viene ordenado por distancia desde `towns_in_radius`).
		var key := "%d:%d" % [int(roundf(float(dest["x"]) / 100.0)),
				int(roundf(float(dest["z"]) / 100.0))]
		if seen.has(key):
			continue
		seen[key] = true
		seen[town_id] = true
		out.append(dest)
	out.sort_custom(_near_first)
	return out


static func _near_first(a: Dictionary, b: Dictionary) -> bool:
	var ka := float(a.get("km", INF))
	var kb := float(b.get("km", INF))
	if not is_equal_approx(ka, kb):
		return ka < kb
	return String(a.get("id", "")) < String(b.get("id", ""))


# --- Encuentros (deterministas por semilla) ----------------------------------

## Tipo de encuentro del viaje SIN mutar la partida: "pelea", "comerciante" o
## "nada". Determinista por semilla + destino + viajes + día. Regla: después de
## un encuentro (pelea o comerciante) el siguiente viaje no puede traer otro.
##
## La REPUTACIÓN con la facción del destino mueve las bandas, no los dados
## (`encounter_bands`): hostil -> más pelea, amistosa -> más buhonero. `reputation`
## explícito manda (para tests y para el HUD); si no viene, se usa la de la
## partida con la facción del destino.
static func encounter_for(run, dest: Dictionary, reputation = null) -> String:
	var last := String((run.last_travel as Dictionary).get("encounter", "nada"))
	if last == "pelea" or last == "comerciante":
		return "nada"
	var rep := 0
	if reputation != null:
		rep = int(reputation)
	else:
		rep = int(run.reputation_of(String(dest.get("theme_faction", ""))))
	var bands := encounter_bands(rep)
	var signature := "%d|%s|%d|%d" % [int(run.seed), String(dest.get("id", "")),
			int(run.trips), int(run.day)]
	var roll := _hash(signature) % 100
	var fight := int(bands["fight"])
	if roll < fight:
		return "pelea"
	if roll < fight + int(bands["merchant"]):
		return "comerciante"
	return "nada"


## Bandas de la tirada para una reputación (-100..100). DISEÑO:
##   hostil  (<= -25): pelea 40+20 = 60, comerciante 30-20 = 10, nada 30
##   neutral (-24..24): pelea 40, comerciante 30, nada 30 (el reparto de antes)
##   amistosa (>= 25): pelea 40-20 = 20, comerciante 30+20 = 50, nada 30
## Los extremos se recortan a 5..90 y el total nunca pasa de 100.
static func encounter_bands(reputation := 0) -> Dictionary:
	var rep := clampi(int(reputation), -100, 100)
	var mood := "neutral"
	if rep <= REP_HOSTILE_AT:
		mood = "hostil"
	elif rep >= REP_FRIENDLY_AT:
		mood = "amistosa"
	var fight := FIGHT_CHANCE
	var merchant := MERCHANT_CHANCE
	if mood == "hostil":
		fight += REP_SHIFT
		merchant -= REP_SHIFT
	elif mood == "amistosa":
		fight -= REP_SHIFT
		merchant += REP_SHIFT
	fight = clampi(fight, 5, 90)
	merchant = clampi(merchant, 5, 90)
	if fight + merchant > 100:
		merchant = 100 - fight
	return {
		"reputation": rep,
		"mood": mood,
		"fight": fight,
		"merchant": merchant,
		"nothing": 100 - fight - merchant,
	}


## Escuadra del destino: rol que declara el pueblo y composición del árbitro.
## `{}` si el destino no tiene facción válida (el llamante usa `berserkers`).
static func squad_for(run, dest: Dictionary) -> Dictionary:
	var theme := String(dest.get("theme_faction", ""))
	if theme == "" or not FP.has_faction(theme):
		return {}
	var role := String(WM.guard_role(String(dest.get("id", ""))))
	if role == "":
		role = "default"
	var seed_base := int(run.seed) if run != null else 0
	var day := int(run.day) if run != null else 1
	var seed_value := seed_base + int(dest.get("population", 0)) \
			+ (_hash(String(dest.get("id", ""))) % 997)
	var squad: Dictionary = AI.squad_for(theme, role, seed_value)
	if not bool(squad.get("ok", false)):
		squad = AI.squad_for(theme, "default", seed_value)
	if not bool(squad.get("ok", false)):
		return {}
	var want := clampi(int(squad.get("size", 1)), 1, ENCOUNTER_MAX)
	var cap := day_enemy_cap(day)
	return {
		"ok": true,
		"theme": theme,
		"faction": String(squad.get("faction", "")),
		"role": String(squad.get("role_used", role)),
		"size": mini(want, cap),
		"size_raw": int(squad.get("size", 0)),
		"template": String(squad.get("template", "")),
		"template_name": String(squad.get("template_name", "")),
		"seed": seed_value,
		"cap": cap,
	}


## Ficha del encuentro para `RunLoop.battle_setup` / `camp.start_battle`.
static func encounter_setup(run) -> Dictionary:
	if run == null:
		return {}
	var pending = run.pending_encounter
	return pending if pending is Dictionary else {}


static func clear_encounter(run) -> void:
	if run != null:
		run.pending_encounter = {}


# --- Viaje -------------------------------------------------------------------

## Mueve el campamento al destino: gasta días, da atletismo por la marcha y
## tira el encuentro. Devuelve
## `{ok, dest, days, encounter, setup, offers, levelups, text, error}`.
## NO pelea: el campamento decide (§`camp.open_travel`).
static func travel_to(run, dest: Dictionary) -> Dictionary:
	var out := {"ok": false, "dest": dest, "days": 0, "encounter": "nada",
			"setup": {}, "offers": [], "levelups": [], "text": "", "error": ""}
	if run == null:
		out["error"] = "sin partida"
		return out
	if bool(run.over):
		out["error"] = "la partida terminó"
		return out
	var town_id := String(dest.get("id", ""))
	if town_id == "" or String(dest.get("name", "")) == "":
		out["error"] = "destino inválido"
		return out
	if town_id == origin_town(run):
		out["error"] = "ya está en ese pueblo"
		return out
	var days := int(dest.get("days", 0))
	if days <= 0:
		out["error"] = "días de viaje inválidos"
		return out
	var encounter := encounter_for(run, dest)
	var day_from := int(run.day)
	var theme := String(dest.get("theme_faction", ""))
	var reputation := int(run.reputation_of(theme)) if theme != "" else 0
	var bands := encounter_bands(reputation)

	# La marcha da atletismo a todos los que andan (no a los muertos).
	var levelups: Array = []
	for entry in run.roster:
		var fighter = entry.get("fighter")
		if fighter == null or fighter.is_dead():
			continue
		var res: Dictionary = PROG.award_travel(run, fighter, days)
		if bool(res.get("ok", false)):
			for row in res.get("levelups", []):
				var tagged: Dictionary = (row as Dictionary).duplicate()
				tagged["name"] = String(entry.get("name", "?"))
				levelups.append(tagged)

	run.day = day_from + days
	run.trips = int(run.trips) + 1
	run.current_town = town_id
	run.last_travel = {
		"town": town_id,
		"name": String(dest.get("name", "")),
		"region": String(dest.get("region", "")),
		"km": float(dest.get("km", 0.0)),
		"days": days,
		"encounter": encounter,
		"day_from": day_from,
		"day_to": int(run.day),
		"loot_tier": String(dest.get("loot_tier", "low")),
		"reputation": reputation,
		"mood": String(bands["mood"]),
	}
	out["days"] = days
	out["encounter"] = encounter
	out["levelups"] = levelups
	out["text"] = PROG.levelups_text(levelups)

	if encounter == "pelea":
		var squad := squad_for(run, dest)
		var setup := {
			"kind": "pelea",
			"town": town_id,
			"name": String(dest.get("name", "")),
			"region": String(dest.get("region", "")),
			"theme_faction": String(dest.get("theme_faction", "")),
			"faction_name": String(dest.get("faction_name", "")),
			"measured_faction": String(dest.get("measured_faction", "")),
			"loot_tier": String(dest.get("loot_tier", "low")),
			"squad": squad,
			"seed": int(run.seed) + int(run.trips) * 131,
		}
		if squad.is_empty():
			setup["squad"] = {"ok": false, "faction": FALLBACK_FACTION,
					"theme": "", "role": "default", "size": 1,
					"error": "sin escuadra del destino"}
			setup["measured_faction"] = FALLBACK_FACTION
		run.pending_encounter = setup
		out["setup"] = setup
		run.log("viaje a %s (%d días): encuentro con %s%s" % [
				String(dest.get("name", "")), days,
				String(dest.get("faction_name", "")), _mood_note(bands)])

	elif encounter == "comerciante":
		out["offers"] = merchant_offers(run)
		run.log("viaje a %s (%d días): buhonero en el camino%s" % [
				String(dest.get("name", "")), days, _mood_note(bands)])

	else:
		run.log("viaje a %s (%d días): sin novedad%s" % [
				String(dest.get("name", "")), days, _mood_note(bands)])

	out["ok"] = true
	return out


## Tienda del buhonero: el catálogo MEDIDO del pueblo al que se llega (las
## tiendas que declara `towns.json`) con un -20 % (DISEÑO). Es de un solo
## encuentro: el campamento la cierra al salir de la tienda. `opts` se pasa tal
## cual a `RunLoop.shop_offers` (por ejemplo el libro de existencias).
static func merchant_offers(run, opts := {}) -> Array:
	var out: Array = []
	for raw in LOOP.shop_offers(run, opts):
		if not (raw is Dictionary):
			continue
		var offer: Dictionary = (raw as Dictionary).duplicate(true)
		var unit := int(offer.get("unit_price", 0))
		var qty := int(offer.get("qty", 1))
		# Se redondea al peso entero: el precio sigue saliendo de `Economy`.
		var total := maxi(1, int(roundf(float(unit) * float(qty) * MERCHANT_DISCOUNT)))
		offer["list_price"] = int(offer.get("total", 0))
		offer["total"] = total
		offer["affordable"] = int(run.money) >= total
		offer["discount"] = MERCHANT_DISCOUNT
		out.append(offer)
	return out


# --- Utilidades --------------------------------------------------------------

## Sufijo del diario cuando la reputación con el destino no es neutra.
static func _mood_note(bands: Dictionary) -> String:
	var mood := String(bands.get("mood", "neutral"))
	if mood == "neutral":
		return ""
	return " · reputación %s (%+d): pelea %d %%, buhonero %d %%" % [mood,
			int(bands.get("reputation", 0)), int(bands.get("fight", 0)),
			int(bands.get("merchant", 0))]

## FNV-1a de 32 bits (el mismo de `run_loop.gd`; determinismo propio).
static func _hash(text: String) -> int:
	var value := 2166136261
	for byte in text.to_utf8_buffer():
		value = (value ^ int(byte)) & 0xFFFFFFFF
		value = (value * 16777619) & 0xFFFFFFFF
	return value
