extends SceneTree
## Suite 31 — facciones > razas (carril BA, mundo colombiano).
##
##   godot --headless --path game -s scripts/test_faction_profile.gd
##
## QUE COMPRUEBA
##   1. `faction_profile.gd` carga las 12 facciones del tema y su esquema
##      (region, doctrina 0..100, tactic de grupo, gear, `skill_preset`);
##   2. los multiplicadores +-10 % salen de la doctrina y NUNCA se salen;
##   3. un humano usa la FACCION: sangre de la especie, skills de la plantilla,
##      slots de la tactica y stats EFECTIVAS (las base no se tocan);
##   4. un animal usa la RAZA (`race_stats.json`) y no tiene faccion;
##   5. sin faccion, todo se comporta como antes (suite 27 incluida);
##   6. dos facciones PELEAN DISTINTO (Los Velados no retroceden, Los Toxicos
##      amagan y huyen), con la IA real (`enemy_ai.gd`);
##   7. el arbitro (`ai_director.gd`) acepta la faccion propia, resuelve su
##      homonima medida y saca los slots del perfil, no de la raza;
##   8. humo de arena (modelo de duelo): Velados vs Toxicos se pegan de verdad.
##
## Datos de SOLO LECTURA: `world_theme.json`, `race_stats.json`,
## `stat_presets.json`, `factions.json`, `squads.json`. Ver `docs/m2-ia.md` §10
## y `docs/m3-colombia.md` §4.

const FP := preload("res://scripts/faction_profile.gd")
const F := preload("res://scripts/fighter.gd")
const EAI := preload("res://scripts/enemy_ai.gd")
const AI := preload("res://scripts/ai_director.gd")
const DMG := preload("res://scripts/damage.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 1e-4
## Las 12 facciones del tema (orden de `world_theme.json`).
const FACTION_IDS := [
	"procesion_del_clavo", "cortocircuito", "arco_quemado", "los_faros",
	"los_salineros", "consejo_de_aguas", "los_terrazos", "la_contaduria",
	"los_fundidores", "consejos_de_marea", "casa_de_la_niebla",
	"guardia_del_llano",
]
## Puente declarado (docs/m3-colombia.md §4.8): propio -> medido.
const MEASURED := {
	"procesion_del_clavo": "the_holy_nation",
	"cortocircuito": "flotsam_ninjas",
	"arco_quemado": "dead_cat",
	"los_faros": "patriotic_militia",
	"los_salineros": "traders_guild",
	"consejo_de_aguas": "fisher",
	"los_terrazos": "empire_peasants",
	"la_contaduria": "united_cities",
	"los_fundidores": "free_traders",
	"consejos_de_marea": "swampers",
	"casa_de_la_niebla": "western_hive",
	"guardia_del_llano": "shek_kingdom",
}
## Aproximaciones declaradas (no hay homonima exacta).
const APPROXIMATE := ["los_faros", "consejo_de_aguas", "los_fundidores"]

var failures := 0


func _initialize() -> void:
	print("== facciones > razas (carril BA) ==")
	if FP.faction_ids().is_empty():
		_fail("no carga world_theme.json")
		quit(1)
		return
	await process_frame
	var consts: Dictionary = DMG.load_constants()
	var presets: Array = F.load_presets()
	_test_catalog()
	_test_doctrine()
	_test_multipliers()
	_test_gear_and_presets()
	_test_human_faction()
	_test_creature_race()
	_test_no_faction(presets)
	_test_effective_stats(consts)
	_test_two_factions(consts, presets)
	_test_slots(consts)
	_test_director()
	_test_smoke(consts, presets)
	if failures == 0:
		print("\n== PERFIL FACCIONES OK ==")
	else:
		print("\n== FALLOS FACCIONES: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- 1. catalogo del tema -----------------------------------------------------
func _test_catalog() -> void:
	print("\n-- 1. catalogo de facciones --")
	var ids: Array = FP.faction_ids()
	_check(ids.size() == 12, "carga 12 facciones (%d)" % ids.size())
	_check(ids == FACTION_IDS, "el orden del tema se conserva")
	_check(FP.data()["regions"].size() == 6, "carga las 6 regiones")
	var names := {}
	var colors := {}
	var regions_ok := true
	var sizes_ok := true
	for id in FACTION_IDS:
		var prof: Dictionary = FP.profile(String(id))
		_check(not prof.is_empty(), "perfil de %s" % String(id))
		if prof.is_empty():
			continue
		var name := String(prof.get("name", ""))
		names[name] = true
		if not (FP.data()["regions"] as Dictionary).has(String(prof.get("region", ""))):
			regions_ok = false
		var palette: Array = prof.get("colors", [])
		if palette.size() < 2 or palette.size() > 4:
			sizes_ok = false
		for color in palette:
			colors[String(color)] = true
		if String(prof.get("silhouette", "")).length() < 25:
			sizes_ok = false
		if String(prof.get("symbol", "")).length() < 10:
			sizes_ok = false
	_check(names.size() == 12, "12 nombres distintos (%d)" % names.size())
	_check(regions_ok, "cada faccion cae en una region del tema")
	_check(sizes_ok, "paleta 2..4, silueta >= 25 y simbolo >= 10")
	_check(colors.size() >= 12, "paleta propia por faccion (%d colores)" % colors.size())
	_check(FP.profile("no_existe").is_empty(), "faccion desconocida -> perfil {}")
	_check(FP.profile("").is_empty(), "id vacio -> perfil {}")
	_check(FP.faction_name("procesion_del_clavo") == "Los Velados",
			"nombre visible del tema (%s)" % FP.faction_name("procesion_del_clavo"))


# --- 2. doctrina --------------------------------------------------------------
func _test_doctrine() -> void:
	print("\n-- 2. doctrina 0..100 y tactica --")
	var groups: Array = FP.data()["meta"].get("group_tactics", [])
	_check(groups.size() == 9, "el tema declara 9 tacticas (%d)" % groups.size())
	var in_range := true
	var groups_ok := true
	var ints_ok := true
	for id in FACTION_IDS:
		var doctrine: Dictionary = FP.doctrine(String(id))
		for key in FP.DOCTRINE_KEYS:
			var value = doctrine.get(key, null)
			if not (value is int) or int(value) < 0 or int(value) > 100:
				ints_ok = false
			if not (groups as Array).has(FP.tactics(String(id)).get("group", "")):
				groups_ok = false
		var tac: Dictionary = FP.tactics(String(id))
		if float(tac.get("standoff", 0.0)) < 0.5 or float(tac.get("standoff", 0.0)) > 1.0:
			in_range = false
		if float(tac.get("cooldown_mult", 0.0)) <= 0.0:
			in_range = false
	_check(ints_ok, "los 5 enteros de doctrina son int 0..100 en las 12")
	_check(groups_ok, "la tactica de grupo sale de meta.group_tactics")
	_check(in_range, "standoff 0.5..1.0 y cooldown_mult > 0")
	var vel: Dictionary = FP.doctrine("procesion_del_clavo")
	_check(int(vel["aggression"]) == 70 and int(vel["block"]) == 50
			and int(vel["feint"]) == 25 and int(vel["morale"]) == 90
			and int(vel["retreat"]) == 10, "Los Velados 70/50/25/90/10")
	_check(String(vel["group"]) == "line", "Los Velados en linea (%s)" % vel["group"])
	var tox: Dictionary = FP.doctrine("cortocircuito")
	_check(int(tox["aggression"]) == 60 and int(tox["block"]) == 30
			and int(tox["feint"]) == 60 and int(tox["morale"]) == 50
			and int(tox["retreat"]) == 55, "Los Toxicos 60/30/60/50/55")
	_check(String(tox["group"]) == "swarm", "Los Toxicos en enjambre (%s)" % tox["group"])
	var faros: Dictionary = FP.doctrine("los_faros")
	_check(int(faros["block"]) == 65 and String(faros["group"]) == "squad",
			"Los Faros bloquean y sostienen")


# --- 3. multiplicadores +-10 % ------------------------------------------------
func _test_multipliers() -> void:
	print("\n-- 3. multiplicadores suaves (0.9..1.1) --")
	_check(absf(FP.multiplier_for(0.0) - 0.9) <= TOL, "doctrina 0 -> 0.90")
	_check(absf(FP.multiplier_for(50.0) - 1.0) <= TOL, "doctrina 50 -> 1.00")
	_check(absf(FP.multiplier_for(100.0) - 1.1) <= TOL, "doctrina 100 -> 1.10")
	_check(absf(FP.MULT_MIN - 0.9) <= TOL and absf(FP.MULT_MAX - 1.1) <= TOL,
			"el rango declarado es 0.9..1.1")
	var inside := true
	var derived := true
	for id in FACTION_IDS:
		var prof: Dictionary = FP.profile(String(id))
		var mults: Dictionary = prof["multipliers"]
		var doctrine: Dictionary = prof["doctrine"]
		for key in ["strength", "endurance", "speed"]:
			var value := float(mults.get(key, 0.0))
			if value < 0.9 - TOL or value > 1.1 + TOL:
				inside = false
		if absf(float(mults["strength"])
				- FP.multiplier_for(float(doctrine["aggression"]))) > TOL:
			derived = false
		if absf(float(mults["endurance"])
				- FP.multiplier_for(float(doctrine["morale"]))) > TOL:
			derived = false
		if absf(float(mults["speed"])
				- FP.multiplier_for(float(doctrine["feint"]))) > TOL:
			derived = false
	_check(inside, "las 12 facciones quedan dentro de 0.9..1.1")
	_check(derived, "fuerza=agresion, aguante=moral, velocidad=amago")
	var vel: Dictionary = FP.multipliers("procesion_del_clavo")
	_check(absf(float(vel["strength"]) - 1.04) <= TOL, "Velados fuerza 1.04")
	_check(absf(float(vel["endurance"]) - 1.08) <= TOL, "Velados aguante 1.08")
	_check(absf(float(vel["speed"]) - 0.95) <= TOL, "Velados velocidad 0.95")
	var tox: Dictionary = FP.multipliers("cortocircuito")
	_check(absf(float(tox["strength"]) - 1.02) <= TOL
			and absf(float(tox["endurance"]) - 1.0) <= TOL
			and absf(float(tox["speed"]) - 1.02) <= TOL,
			"Toxicos 1.02 / 1.00 / 1.02")
	_check(absf(FP.stat_multiplier("procesion_del_clavo", "katana") - 1.04) <= TOL,
			"el arma muerde por fuerza (katana x1.04)")
	_check(absf(FP.stat_multiplier("procesion_del_clavo", "toughness2") - 1.08) <= TOL,
			"toughness por aguante (x1.08)")
	_check(absf(FP.stat_multiplier("procesion_del_clavo", "athletics") - 0.95) <= TOL,
			"atletismo por velocidad (x0.95)")
	_check(absf(FP.stat_multiplier("procesion_del_clavo", "cooking") - 1.0) <= TOL,
			"una skill sin doctrina no se mueve (cooking x1.0)")
	_check(absf(FP.stat_multiplier("", "katana") - 1.0) <= TOL,
			"sin faccion no hay multiplicador")


# --- 4. equipo y plantilla ----------------------------------------------------
func _test_gear_and_presets() -> void:
	print("\n-- 4. equipo y skill_preset --")
	var gear_ok := true
	var preset_ok := true
	var values_ok := true
	var classes_ok := true
	var slots_ok := true
	var weapon_classes := ["", "katanas", "sabre", "hackers", "blunt", "heavy",
			"polearm", "unarmed"]
	var armor_slots := ["", "head", "body", "legs", "feet", "shirt"]
	for id in FACTION_IDS:
		var prof: Dictionary = FP.profile(String(id))
		var gear: Dictionary = prof["gear"]
		var weapons: Array = gear.get("weapons", [])
		var armor: Array = gear.get("armor", [])
		if weapons.is_empty() or weapons.size() > 5:
			gear_ok = false
		if armor.is_empty() or armor.size() > 5:
			gear_ok = false
		var preset := String(prof.get("skill_preset", ""))
		if not FP.has_preset(preset):
			preset_ok = false
		if FP.preset_values(preset).size() != 33:
			values_ok = false
		var wmap: Dictionary = gear.get("weapon_classes", {})
		for label in weapons:
			if not weapon_classes.has(String(wmap.get(String(label), "?"))):
				classes_ok = false
		var amap: Dictionary = gear.get("armor_slots", {})
		for label in armor:
			if not armor_slots.has(String(amap.get(String(label), "?"))):
				slots_ok = false
	_check(gear_ok, "cada faccion trae 1..5 armas y 1..5 piezas de armadura")
	_check(classes_ok, "cada arma declara una clase medida (o '')")
	_check(slots_ok, "cada pieza declara un slot real (o '')")
	_check(preset_ok, "las 12 `skill_preset` existen en stat_presets.json")
	_check(values_ok, "cada plantilla trae las 33 skills")
	var vel_preset: String = FP.skill_preset("procesion_del_clavo")
	_check(vel_preset == "40", "Los Velados usan la plantilla 40 (%s)" % vel_preset)
	_check(FP.skill_preset("casa_de_la_niebla") == "doctor_2",
			"La Casa de la Niebla usa doctor_2")
	_check(FP.skill_preset("la_contaduria") == "retired_soldier",
			"La Contaduria usa retired_soldier")
	_check(FP.has_preset("40") and not FP.has_preset("no_existe"),
			"has_preset discrimina")
	_check(FP.preset_ids().size() == 51, "51 plantillas medidas (%d)"
			% FP.preset_ids().size())
	var vel_classes: Dictionary = FP.profile("procesion_del_clavo")["gear"]["weapon_classes"]
	_check(String(vel_classes.get("machete_de_penitencia", "")) == "hackers",
			"machete -> hackers")
	_check(String(vel_classes.get("cadena_con_clavo", "")) == "blunt",
			"cadena -> blunt")
	var llano_gear: Dictionary = FP.profile("guardia_del_llano")["gear"]
	_check(String(llano_gear["weapon_classes"].get("lanza_de_res", "")) == "polearm",
			"lanza -> polearm")
	_check(String(llano_gear["weapon_classes"].get("rejon", "")) == "polearm",
			"rejon -> polearm")
	var cont_gear: Dictionary = FP.profile("la_contaduria")["gear"]
	_check(String(cont_gear["weapon_classes"].get("fusil_de_cerrojo", "")) == "",
			"el fusil no finge ser arma cuerpo a cuerpo")
	var vel_slots: Dictionary = FP.profile("procesion_del_clavo")["gear"]["armor_slots"]
	_check(String(vel_slots.get("tunica_acolchada", "")) == "body",
			"tunica -> body")
	_check(String(vel_slots.get("capirote_de_cuero", "")) == "head",
			"capirote -> head")
	_check(String(vel_slots.get("guantes_de_reliquia", "")) == "shirt",
			"guantes -> shirt")
	_check(bool(FP.profile("procesion_del_clavo")["gear"].get("provisional", false)),
			"el mapeo de gear se declara PROVISIONAL")


# --- 5. humano usa la faccion -------------------------------------------------
func _test_human_faction() -> void:
	print("\n-- 5. humano = faccion (una sola especie) --")
	var vel = _fighter("procesion_del_clavo", "", 1)
	_check(vel.faction_id == "procesion_del_clavo", "el luchador queda con su faccion")
	_check(vel.race_id == "human", "la especie sigue siendo humana (%s)" % vel.race_id)
	_check(absf(vel.blood_max() - 150.0) <= TOL, "sangre de la especie: %.0f" % vel.blood_max())
	_check(vel.skill_preset_id == "40", "skill_preset del perfil (%s)" % vel.skill_preset_id)
	_check(absf(vel.skill("katana") - 40.0) <= TOL,
			"skills cargadas de la plantilla (katana %.0f)" % vel.skill("katana"))
	_check(vel.attack_slots() == 2, "line -> 1 base + 1 = %d slots" % vel.attack_slots())
	var tox = _fighter("cortocircuito", "", 2)
	_check(tox.attack_slots() == 3, "swarm -> 1 + 2 = %d slots" % tox.attack_slots())
	var faros = _fighter("los_faros", "", 3)
	_check(faros.attack_slots() == 1, "squad -> %d slot" % faros.attack_slots())
	var mixed = _fighter("los_faros", "30", 4)
	_check(mixed.skill_preset_id == "30" and absf(mixed.skill("katana") - 30.0) <= TOL,
			"con skills propias NO se pisa la plantilla del perfil")
	_check(not mixed.set_faction("no_existe"), "set_faction desconocida -> false")
	_check(mixed.faction_id == "los_faros", "un id malo no cambia la faccion")
	mixed.clear_faction()
	_check(mixed.faction_id == "" and mixed.attack_slots() == 1,
			"sin faccion vuelve a 1 slot")
	_check(absf(mixed.blood_max() - 150.0) <= TOL,
			"sin faccion la sangre sigue siendo 150")
	_check(mixed.set_faction("") and mixed.faction_id == "",
			"set_faction('') limpia")
	var prof: Dictionary = FP.profile("procesion_del_clavo")
	_check(String(prof.get("silhouette", "")).contains("Túnica"),
			"el perfil describe la silueta")
	_check((prof.get("colors", []) as Array).has("#5B2A5E"),
			"el perfil trae la paleta del tema")


# --- 6. animal usa la raza ----------------------------------------------------
func _test_creature_race() -> void:
	print("\n-- 6. animal = raza (race_stats.json) --")
	var beak: Dictionary = FP.creature_race("beak_thing")
	_check(not beak.is_empty(), "beak_thing esta en race_stats")
	_check(FP.creature_race("human").is_empty(), "el humano NO es una raza de criatura")
	_check(FP.creature_race("").is_empty(), "id vacio -> {}")
	_check(not FP.has_creature_race("no_existe"), "criatura desconocida -> false")
	var ids: Array = FP.creature_race_ids()
	_check(ids.size() == 53, "53 criaturas sin el humano (%d)" % ids.size())
	_check(not (ids as Array).has("human"), "la lista de criaturas excluye human")
	_check(FP.creature_race_ids() == FP.creature_race_ids(), "la lista es determinista")
	var beast = F.new("B1", "katana", "", F.preset_values("30"), F.PROVISIONAL_MAX_HP, 5)
	_check(beast.set_race("beak_thing"), "set_race('beak_thing') -> true")
	_check(beast.faction_id == "", "un animal no tiene faccion")
	_check(absf(beast.blood_max() - float(beak.get("max_blood", 0.0))) <= TOL,
			"su sangre sale de la raza (%.0f)" % beast.blood_max())
	_check(beast.attack_slots() == 1 + int(beak.get("extra_attack_slots", 0)),
			"slots = 1 + extra de la raza (%d)" % beast.attack_slots())
	_check(absf(beast.stat_multiplier("katana") - 1.0) <= TOL,
			"un animal no lleva multiplicadores de doctrina")
	_check(not beast.set_race("human"), "un humano no se pone por raza")
	_check(not beast.set_race("no_existe"), "raza desconocida -> false")
	_check(beast.race_id == "beak_thing", "la raza buena se conserva (%s)" % beast.race_id)


# --- 7. sin faccion todo igual ------------------------------------------------
func _test_no_faction(presets: Array) -> void:
	print("\n-- 7. sin faccion: comportamiento de siempre --")
	var plain = F.new("P1", "katana", "", F.preset_values("ninja_40", presets),
			F.PROVISIONAL_MAX_HP, 101)
	_check(plain.faction_id == "" and not plain.is_factional(), "sin faccion")
	_check(plain.faction_profile().is_empty() and plain.doctrine().is_empty(),
			"perfil y doctrina vacios")
	_check(absf(plain.blood_max() - 150.0) <= TOL, "sangre 150 (humano medido)")
	_check(plain.attack_slots() == 1, "1 slot, como antes (%d)" % plain.attack_slots())
	_check(absf(plain.stat_multiplier("katana") - 1.0) <= TOL, "multiplicador 1.0")
	_check(absf(plain.effective_skill("katana") - plain.skill("katana")) <= TOL,
			"skill efectiva = base sin faccion")
	_check(absf(plain.attack_skill_effective() - plain.attack_skill()) <= TOL,
			"ataque efectivo = base (brazo entero)")
	_check(absf(plain.defence_skill_effective() - plain.defence_skill()) <= TOL,
			"defensa efectiva = base")
	_check(absf(plain.toughness_effective() - plain.toughness()) <= TOL,
			"toughness efectiva = base")
	_check(absf(plain.move_speed_factor() - 1.0) <= TOL,
			"velocidad 1.0 sin heridas ni faccion (%.3f)" % plain.move_speed_factor())
	_check(plain.serialize_combat().has("race_id"), "el guardado de combate no cambia")
	var roundtrip: bool = plain.load_combat(plain.serialize_combat())
	_check(roundtrip, "load_combat(serialize_combat()) sigue valiendo")


# --- 8. multiplicadores en stats EFECTIVAS ------------------------------------
func _test_effective_stats(consts: Dictionary) -> void:
	print("\n-- 8. stats efectivas (no las base) --")
	var vel = _fighter("procesion_del_clavo", "40", 11)
	_check(absf(vel.skill("katana") - 40.0) <= TOL,
			"la base NO se modifica (katana 40)")
	_check(absf(vel.effective_skill("katana") - 41.6) <= TOL,
			"la efectiva si (40 x 1.04 = %.2f)" % vel.effective_skill("katana"))
	_check(absf(vel.attack_skill_effective() - 41.6) <= TOL,
			"el ataque usa la efectiva (%.2f)" % vel.attack_skill_effective())
	_check(absf(vel.skill("defence") - 40.0) <= TOL, "defensa base intacta")
	_check(absf(vel.defence_skill_effective() - 43.2) <= TOL,
			"defensa efectiva 40 x 1.08 = %.2f" % vel.defence_skill_effective())
	var chance_vel: float = vel.block_chance(40.0, consts)
	var chance_ref: float = DMG.block_chance(40.0, 43.2, consts)
	_check(absf(chance_vel - chance_ref) <= TOL,
			"la tirada de bloqueo usa la defensa efectiva (%.1f %%)" % chance_vel)
	_check(absf(vel.strength_stat() - 41.6) <= TOL,
			"fuerza efectiva 40 x 1.04 = %.2f" % vel.strength_stat())
	_check(absf(vel.move_speed_factor() - 0.95) <= TOL,
			"velocidad efectiva 0.95 (%.3f)" % vel.move_speed_factor())
	var ter = _fighter("los_terrazos", "15", 12)
	_check(absf(ter.toughness() - 10.0) <= TOL, "toughness base 10")
	_check(absf(ter.toughness_effective() - 10.5) <= TOL,
			"toughness efectiva 10 x 1.05 = %.2f" % ter.toughness_effective())
	var plain = F.new("P2", "katana", "", F.preset_values("15"),
			F.PROVISIONAL_MAX_HP, 13)
	_check(ter.ko_skill_factor() < plain.ko_skill_factor(),
			"mas aguante -> menos stun (%.2f < %.2f)" % [
				ter.ko_skill_factor(), plain.ko_skill_factor()])
	_check(absf(vel.effective_skill("cooking") - vel.skill("cooking")) <= TOL,
			"una skill fuera de la doctrina queda igual")
	_check(vel.attack_skill() == 40.0,
			"attack_skill() sigue devolviendo la base (%s)" % str(vel.attack_skill()))


# --- 9. dos facciones pelean distinto ----------------------------------------
func _test_two_factions(consts: Dictionary, presets: Array) -> void:
	print("\n-- 9. Los Velados vs Los Toxicos --")
	var vel = _fighter("procesion_del_clavo", "30", 21)
	var tox = _fighter("cortocircuito", "30", 22)
	var vel_ai = EAI.new(301, DATA.load_all())
	var tox_ai = EAI.new(302, DATA.load_all())
	_check(vel_ai.set_faction("procesion_del_clavo"), "la IA adopta Los Velados")
	_check(tox_ai.set_faction("cortocircuito"), "la IA adopta Los Toxicos")
	_check(vel_ai.has_doctrine() and tox_ai.has_doctrine(), "las dos tienen doctrina")
	_check(not EAI.new(303).set_faction("no_existe"),
			"set_faction desconocida en la IA -> false")
	# la IA adopta sola la faccion del luchador (no hace falta tocar la IA)
	var lazy_ai := EAI.new(304, DATA.load_all())
	var lazy = _fighter("cortocircuito", "30", 23)
	lazy.hp = lazy.max_hp * 0.20
	var lazy_decision: Dictionary = lazy_ai.decide(lazy, vel, 1.0, consts)
	_check(String(lazy_decision.get("faction", "")) == "cortocircuito",
			"la IA adopta la faccion del Fighter (%s)" % lazy_decision.get("faction", ""))
	_check(lazy_ai.has_doctrine() and lazy_decision.action == "retreat",
			"y con ella se retira al 20 %% (%s)" % lazy_decision.action)
	_check(absf(float(lazy_decision.get("retreat_factor", 0.0)) - 1.05) <= TOL,
			"con el factor de su doctrina (%.2f)" % lazy_decision.get("retreat_factor", 0.0))

	# vida al 20 %: el Velado no se retira, el Toxico si
	vel.hp = vel.max_hp * 0.20
	tox.hp = tox.max_hp * 0.20
	var d_vel: Dictionary = vel_ai.decide(vel, tox, 1.0, consts)
	var d_tox: Dictionary = tox_ai.decide(tox, vel, 1.0, consts)
	_check(d_vel.action != "retreat", "Los Velados con 20 %% siguen en pie (%s)"
			% d_vel.action)
	_check(d_tox.action == "retreat", "Los Toxicos con 20 %% se retiran (%s)"
			% d_tox.action)
	_check(String(d_tox.reason).contains("vida"), "la razon lo dice (%s)" % d_tox.reason)
	_check(vel_ai.retreat_hp_threshold() < 0.15,
			"el umbral del Velado baja a %.2f" % vel_ai.retreat_hp_threshold())
	_check(tox_ai.retreat_hp_threshold() > 0.30,
			"el umbral del Toxico sube a %.2f" % tox_ai.retreat_hp_threshold())
	_check(vel_ai.retreat_factor() < tox_ai.retreat_factor(),
			"factor de retirada %.2f < %.2f" % [
				vel_ai.retreat_factor(), tox_ai.retreat_factor()])

	# sangre al 20 %: igual
	var vel2 = _fighter("procesion_del_clavo", "30", 23)
	var tox2 = _fighter("cortocircuito", "30", 24)
	vel2.blood = vel2.blood_max() * 0.20
	tox2.blood = tox2.blood_max() * 0.20
	_check(EAI.new(304).decision_text({}) == "-", "decision_text({}) = '-'")
	var vel3_ai := EAI.new(305, DATA.load_all())
	vel3_ai.set_faction("procesion_del_clavo")
	var tox3_ai := EAI.new(306, DATA.load_all())
	tox3_ai.set_faction("cortocircuito")
	_check(vel3_ai.decide(vel2, tox2, 1.0, consts).action != "retreat",
			"el Velado desangrado no huye")
	_check(tox3_ai.decide(tox2, vel2, 1.0, consts).action == "retreat",
			"el Toxico desangrado huye")

	# alcance de plantada: carga > linea > emboscada
	var llano_ai := EAI.new(307, DATA.load_all())
	llano_ai.set_faction("guardia_del_llano")
	var niebla_ai := EAI.new(308, DATA.load_all())
	niebla_ai.set_faction("casa_de_la_niebla")
	var katana: Dictionary = vel.weapon
	var c_charge: float = llano_ai.contact_distance(katana, consts)
	var c_line: float = vel_ai.contact_distance(katana, consts)
	var c_ambush: float = niebla_ai.contact_distance(katana, consts)
	var c_plain: float = EAI.new(309).contact_distance(katana, consts)
	_check(c_charge > c_line and c_line > c_ambush,
			"carga %.2f > linea %.2f > emboscada %.2f" % [
				c_charge, c_line, c_ambush])
	_check(c_line < c_plain, "la linea se arrima mas que sin doctrina (%.2f < %.2f)"
			% [c_line, c_plain])
	_check(absf(c_plain - (DMG.reach_m(katana, consts) + EAI.REACH_MARGIN_M)) <= TOL,
			"sin doctrina el alcance de siempre")

	# bloqueo: Terrazos (70) sesga mas que Toxicos (30)
	var ter_ai := EAI.new(310, DATA.load_all())
	ter_ai.set_faction("los_terrazos")
	_check(ter_ai.block_bias() > 1.1 and tox_ai.block_bias() < 0.9,
			"sesgo de bloqueo 1.16 vs 0.84 (%.2f / %.2f)" % [
				ter_ai.block_bias(), tox_ai.block_bias()])
	var ter = _fighter("los_terrazos", "30", 25)
	var chance_ter: float = clampf(ter.block_chance(vel.attack_skill_effective(), consts)
			* ter_ai.block_bias(), 0.0, 100.0)
	var chance_tox: float = clampf(tox.block_chance(vel.attack_skill_effective(), consts)
			* tox_ai.block_bias(), 0.0, 100.0)
	_check(chance_ter > chance_tox,
			"Terrazos bloquean mas que Toxicos (%.1f %% > %.1f %%)" % [
				chance_ter, chance_tox])

	# amago: la Niebla amaga mas que el Velado
	_check(niebla_ai.feint_chance() > vel_ai.feint_chance(),
			"amago Niebla %.0f > Velado %.0f" % [
				niebla_ai.feint_chance(), vel_ai.feint_chance()])
	_check(absf(vel_ai.feint_chance() - 25.0) <= TOL, "el Velado amaga poco (25)")

	# tactica: enjambre encadena antes que asedio
	var siege_ai := EAI.new(311, DATA.load_all())
	siege_ai.set_faction("la_contaduria")
	_check(tox_ai.cooldown_multiplier() < 1.0,
			"swarm encadena antes (x%.2f)" % tox_ai.cooldown_multiplier())
	_check(siege_ai.cooldown_multiplier() > 1.0,
			"siege espera mas (x%.2f)" % siege_ai.cooldown_multiplier())
	var tech: Dictionary = {"id": "prueba", "playback_s": 1.0}
	var siege = _fighter("la_contaduria", "retired_soldier", 26)
	tox_ai.attack_started(tox, tech)
	siege_ai.attack_started(siege, tech)
	_check(tox_ai.cooldown(tox) < siege_ai.cooldown(siege),
			"el cooldown del enjambre es menor (%.2f < %.2f)" % [
				tox_ai.cooldown(tox), siege_ai.cooldown(siege)])

	# stats efectivas distintas con la misma plantilla
	_check(vel.effective_skill("katana") > tox.effective_skill("katana"),
			"el Velado pega mas fuerte (%.2f > %.2f)" % [
				vel.effective_skill("katana"), tox.effective_skill("katana")])
	_check(tox.move_speed_factor() > vel.move_speed_factor(),
			"el Toxico se mueve mas (%.3f > %.3f)" % [
				tox.move_speed_factor(), vel.move_speed_factor()])
	_check(vel_ai.decide(vel, tox, 0.9, consts).faction == "procesion_del_clavo",
			"la decision declara la faccion")
	_check(absf(float(vel_ai.decide(vel, tox, 0.9, consts).feint_chance) - 25.0) <= TOL,
			"la decision expone el amago de la doctrina")

	# determinismo con faccion
	var a := EAI.new(320, DATA.load_all())
	var b := EAI.new(320, DATA.load_all())
	a.set_faction("cortocircuito")
	b.set_faction("cortocircuito")
	var fa = _fighter("cortocircuito", "30", 28)
	var fb = _fighter("cortocircuito", "30", 28)
	var ra = _fighter("procesion_del_clavo", "30", 29)
	var rb = _fighter("procesion_del_clavo", "30", 29)
	var seq_a: Array = []
	var seq_b: Array = []
	for i in 40:
		var ctx := {"target_attacking": i % 4 == 0}
		var da: Dictionary = a.decide(fa, ra, 0.5 + 0.05 * float(i % 12), consts, ctx)
		var db: Dictionary = b.decide(fb, rb, 0.5 + 0.05 * float(i % 12), consts, ctx)
		seq_a.append([da.action, String(da.tech.get("id", "")), da.reason])
		seq_b.append([db.action, String(db.tech.get("id", "")), db.reason])
		if da.action == "attack":
			a.attack_started(fa, da.tech)
		if db.action == "attack":
			b.attack_started(fb, db.tech)
		a.tick(0.2)
		b.tick(0.2)
	_check(JSON.stringify(seq_a) == JSON.stringify(seq_b),
			"misma faccion + misma semilla -> misma secuencia (%d)" % seq_a.size())


# --- 10. slots por perfil ------------------------------------------------------
func _test_slots(consts: Dictionary) -> void:
	print("\n-- 10. slots de ataque por perfil --")
	var expected := {
		"procesion_del_clavo": 2,     # line +1
		"cortocircuito": 3,           # swarm +2
		"arco_quemado": 2,            # wall +1
		"los_faros": 1,               # squad +0
		"los_salineros": 1,           # squad +0
		"consejo_de_aguas": 2,        # line +1
		"los_terrazos": 2,            # wall +1
		"la_contaduria": 1,           # siege +0
		"los_fundidores": 1,          # squad +0
		"consejos_de_marea": 1,       # ambush +0
		"casa_de_la_niebla": 1,       # ambush +0
		"guardia_del_llano": 2,       # charge +1
	}
	var all_ok := true
	for id in FACTION_IDS:
		var slots: int = FP.attack_slots(String(id), 1)
		if slots != int(expected[String(id)]):
			all_ok = false
		if slots < 1 or slots > FP.ATTACK_SLOTS_CAP:
			all_ok = false
	_check(all_ok, "las 12 tácticas dan los slots esperados (1..8)")
	var br: Dictionary = FP.attack_slots_breakdown("cortocircuito")
	_check(int(br["slots"]) == 3 and int(br["extra"]) == 2 and int(br["base"]) == 1,
			"enjambre = base 1 + extra 2")
	_check(String(br["group"]) == "swarm" and String(br["source"]) == "faction_profile",
			"el desglose dice de donde sale")
	_check(FP.attack_slots("procesion_del_clavo", 4) == 5,
			"la base del llamante se respeta (4 + 1 = 5)")
	_check(int(FP.attack_slots_breakdown("no_existe")["slots"]) == 1,
			"sin perfil, base sola")
	var vel = _fighter("procesion_del_clavo", "", 31)
	var tox = _fighter("cortocircuito", "", 32)
	var plain = F.new("P", "katana", "", F.preset_values("30"),
			F.PROVISIONAL_MAX_HP, 33)
	_check(vel.attack_slots() == 2 and tox.attack_slots() == 3,
			"el luchador hereda los slots del perfil (%d / %d)" % [
				vel.attack_slots(), tox.attack_slots()])
	_check(plain.attack_slots() == 1 and plain.base_attack_slots() == 1,
			"sin faccion: base medida 1")
	_check(FP.ATTACK_SLOTS_CAP == AI.MAX_ATTACK_SLOTS_CAP,
			"el tope de slots coincide con el arbitro (%d)" % FP.ATTACK_SLOTS_CAP)


# --- 11. arbitro: faccion propia -> escuadra medida --------------------------
func _test_director() -> void:
	print("\n-- 11. el arbitro pide la escuadra de la faccion --")
	var res: Dictionary = AI.resolve_faction("procesion_del_clavo")
	_check(String(res.get("id", "")) == "the_holy_nation",
			"Los Velados -> the_holy_nation (%s)" % res.get("id", ""))
	_check(String(res.get("theme", "")) == "procesion_del_clavo", "resuelve el tema")
	_check(bool(res.get("exact", false)) and String(res.get("source", "")) != "",
			"la resolucion declara fuente y exactitud")
	var approx := AI.resolve_faction("los_faros")
	_check(String(approx.get("id", "")) == "patriotic_militia"
			and not bool(approx.get("exact", true)),
			"Los Faros -> aproximacion declarada (%s)" % approx.get("id", ""))
	var unknown := AI.resolve_faction("no_existe")
	_check(String(unknown.get("id", "")) == "", "faccion desconocida -> id vacio")
	var all_squads := true
	var all_sizes := true
	for id in FACTION_IDS:
		var squad: Dictionary = AI.squad_for(String(id), "default", 2)
		if not bool(squad.get("ok", false)):
			all_squads = false
			print("    sin escuadra: %s (%s)" % [String(id), squad.get("error", "")])
			continue
		if String(squad.get("faction_theme", "")) != String(id):
			all_squads = false
		if String(squad.get("faction", "")) != String(MEASURED[String(id)]):
			all_squads = false
		if int(squad.get("size", 0)) < 1 or int(squad.get("size", 0)) > 10:
			all_sizes = false
	_check(all_squads, "las 12 facciones propias encuentran escuadra medida")
	_check(all_sizes, "todas dan 1..10 miembros")
	var holy: Dictionary = AI.squad_for("procesion_del_clavo", "default", 2)
	_check(String(holy.get("faction_source", "")).begins_with("theme:"),
			"la fuente dice que viene del tema (%s)" % holy.get("faction_source", ""))
	_check((holy.get("members", []) as Array).size() > 0, "la escuadra trae miembros")
	var bad: Dictionary = AI.squad_for("no_existe", "default", 2)
	_check(not bool(bad.get("ok", true)) and String(bad.get("error", ""))
			== "faccion_desconocida", "faccion desconocida -> error declarado")
	var slots: Dictionary = AI.attack_slots_breakdown("cortocircuito", "human", {})
	_check(int(slots.get("slots", 0)) == 3, "el arbitro da 3 slots al enjambre")
	_check(String(slots.get("slots_source", "")) == "faction_profile",
			"los slots vienen del perfil")
	_check(String(slots.get("theme", "")) == "cortocircuito"
			and String(slots.get("group", "")) == "swarm", "desglose con tema y tactica")
	var slots_beak: Dictionary = AI.attack_slots_breakdown("cortocircuito", "beak_thing", {})
	_check(int(slots_beak.get("slots", 0)) == 3,
			"un humano con faccion IGNORA la raza (%d)" % slots_beak.get("slots", 0))
	_check(int(AI.attack_slots("berserkers", "human", {})) == 1,
			"una faccion medida sigue con 1 slot")
	_check(int(AI.attack_slots("berserkers", "beak_thing", {})) == 3,
			"la raza sigue mandando en la faccion medida (beak 3)")
	_check(int(AI.attack_slots("", "leviathan", {})) == 4,
			"sin faccion, leviathan conserva sus 4 slots")


# --- 12. humo: dos facciones se pegan ----------------------------------------
func _test_smoke(consts: Dictionary, presets: Array) -> void:
	print("\n-- 12. humo de arena: Los Velados vs Los Toxicos --")
	var vel = _fighter("procesion_del_clavo", "40", 41)
	var tox = _fighter("cortocircuito", "20", 42)
	# Con armadura (la de la demo) y partes rotando, como en la arena: sin eso el
	# primer golpe al pecho destruye la parte y el duelo acaba en 2 golpes.
	vel.equip_default_set()
	tox.equip_default_set()
	var parts := ["chest", "head", "right_arm", "stomach", "left_leg",
			"left_arm", "right_leg"]
	var vel_ai = EAI.new(501, DATA.load_all())
	var tox_ai = EAI.new(502, DATA.load_all())
	vel_ai.set_faction("procesion_del_clavo")
	tox_ai.set_faction("cortocircuito")
	var hits_vel := 0
	var hits_tox := 0
	var actions := {}
	var unknown_action := false
	for i in 900:
		for pair in [[vel_ai, vel, tox, 0], [tox_ai, tox, vel, 1]]:
			var ai = pair[0]
			var me = pair[1]
			var foe = pair[2]
			ai.tick(0.05)
			var d: Dictionary = ai.decide(me, foe, 1.0, consts)
			if not EAI.ACTIONS.has(String(d.get("action", ""))):
				unknown_action = true
			actions[String(d.get("action", ""))] = true
			if String(d.get("action", "")) == "attack":
				var part := String(parts[(hits_vel + hits_tox) % parts.size()])
				var dmg: Dictionary = DMG.hit(me.weapon, foe.armor_for(part), part,
						me.attack_skill_effective(), consts)
				foe.take_hit(dmg, part, float(me.weapon.get("bleed_mult", 1.0)))
				ai.attack_started(me, d.tech)
				if int(pair[3]) == 0:
					hits_vel += 1
				else:
					hits_tox += 1
		if vel.is_ko() or tox.is_ko():
			break
	_check(hits_vel > 0, "el Velado conecta (%d golpes)" % hits_vel)
	_check(hits_tox > 0, "el Toxico conecta (%d golpes)" % hits_tox)
	_check(vel.hp < vel.max_hp and tox.hp < tox.max_hp,
			"los dos pierden vida (%.1f / %.1f)" % [vel.hp, tox.hp])
	_check(not unknown_action, "la IA solo devuelve acciones conocidas")
	_check((actions as Dictionary).has("attack"), "el estado attack se ejercio")
	_check(vel.hp >= 0.0 and tox.hp >= 0.0, "la vida nunca es negativa")
	_check(is_finite(vel.blood) and is_finite(tox.blood),
			"la sangre sigue siendo un numero")
	_check(vel.faction_id != tox.faction_id, "cada uno pelea con su faccion")
	_check(absf(vel.attack_skill_effective() - tox.attack_skill_effective()) > TOL,
			"y con stats efectivas distintas (%.2f / %.2f)" % [
				vel.attack_skill_effective(), tox.attack_skill_effective()])
	print("    Velados %d golpes, Toxicos %d golpes; vida final %.1f / %.1f" % [
			hits_vel, hits_tox, vel.hp, tox.hp])


# --- helpers ------------------------------------------------------------------
func _fighter(faction_id: String, preset: String, seed_value: int,
		weapon := "katana") -> Object:
	var skills: Dictionary = {}
	if preset != "":
		skills = F.preset_values(preset)
	return F.new("T", weapon, "", skills, F.PROVISIONAL_MAX_HP, seed_value,
			faction_id)


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
