extends SceneTree
## Test headless del arbitro de escuadra (game/scripts/ai_director.gd).
##
##   godot --headless --path game -s scripts/test_ai_director.gd
##
## Comprueba, sin tocar la arena ni el combate:
##   - composicion dentro de los min/max declarados y `size` recalculado
##   - un solo `leader` (o ninguno si la plantilla lo declara a 0)
##   - determinismo por semilla y variedad entre semillas
##   - reserva de rol y errores de faccion / rol sin plantillas
##   - las 68 plantillas sin composicion nunca se eligen
##   - slots de ataque 1..N para las 54 razas y el tope propio
##   - goals resueltos (nombre + enum crudo) y herencia sin ciclos
##   - condiciones de aparicion con y sin estado de mundo
## Los datos salen de `game/data/*.json`; ver docs/m2-ia.md.

const FACTION := preload("res://scripts/faction.gd")
const AIDirector := preload("res://scripts/ai_director.gd")

const EXPECTED_RACES := 54
const EXPECTED_FACTIONS := 103
const EXPECTED_ROLES := 5

## Valores medidos en type_27 y exportados a `constants.json` (docs/m2-ia.md).
## Si el exportador cambia, el test lo delata antes que el juego.
const MEASURED_MAX_SLOTS := 1
const SQUAD_SIZE_CAP := 10
const MAX_SQUADS := 10
const MAX_FACTION_SIZE := 30
const ATTACK_CHANCE_FACTOR := 0.05

## Plantillas concretas que usa el test (ids estables del volcado).
const CANNIBAL_RAID := "cannibal_raid_1"
const EMPIRE_ARMY := "empire_army"
const SLAVER_CARAVAN := "slaver_caravan"
const SWAMP_GENINS := "swamp_ninja_genins"
const EMPTY_RESIDENT := ["generators", "small_generator_shack"]

var failures := 0


func _initialize() -> void:
	print("== arbitro de escuadra (M2, carril Z) ==")
	if FACTION.data().is_empty():
		_fail("no cargan los JSON de facciones")
		quit(1)
		return
	await process_frame
	_test_constants()
	_test_composition()
	_test_rolls_and_seeds()
	_test_role_fallback()
	_test_errors()
	_test_sweep()
	_test_attack_slots()
	_test_goals()
	_test_conditions()
	if failures == 0:
		print("\n== IA ESCUADRA OK ==")
	else:
		print("\n== FALLOS IA ESCUADRA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_constants() -> void:
	print("\n-- constantes medidas (type_27 -> constants.json) --")
	var doc = FACTION.load_json("res://data/constants.json")
	_check(doc is Dictionary, "constants.json carga")
	if not (doc is Dictionary):
		return
	var combat: Dictionary = doc.get("combat", {})
	var faction: Dictionary = doc.get("faction", {})
	var meta: Dictionary = doc.get("meta", {})
	var source_fields: Dictionary = doc.get("source_fields", {})
	_check(int(combat.get("max_num_attack_slots", -1)) == MEASURED_MAX_SLOTS,
			"combat.max_num_attack_slots = %d" % MEASURED_MAX_SLOTS)
	_check(is_equal_approx(float(combat.get("attack_chance_factor", 0.0)),
			ATTACK_CHANCE_FACTOR),
			"combat.attack_chance_factor = %.2f" % ATTACK_CHANCE_FACTOR)
	_check(int(faction.get("max_squads", -1)) == MAX_SQUADS,
			"faction.max_squads = %d" % MAX_SQUADS)
	_check(int(faction.get("max_squad_size", -1)) == SQUAD_SIZE_CAP,
			"faction.max_squad_size = %d" % SQUAD_SIZE_CAP)
	_check(int(faction.get("max_faction_size", -1)) == MAX_FACTION_SIZE,
			"faction.max_faction_size = %d" % MAX_FACTION_SIZE)
	_check(int(meta.get("version", 0)) >= 4, "meta.version >= 4")
	_check(String(source_fields.get("max_num_attack_slots", ""))
			== "long.max num attack slots", "source_fields del campo medido")
	_check(AIDirector.squad_size_cap() == SQUAD_SIZE_CAP,
			"el arbitro usa el tope de escuadra (%d)" % SQUAD_SIZE_CAP)


func _test_composition() -> void:
	print("\n-- composicion --")
	var raid: Dictionary = AIDirector.squad_for("cannibals", "bar", 7)
	_check(bool(raid.get("ok", false)), "cannibals/bar devuelve una escuadra")
	_check(String(raid.get("error", "")) == "", "sin error")
	_check(String(raid.get("faction", "")) == "cannibals", "faccion = cannibals")
	_check(String(raid.get("role_requested", "")) == "bar"
			and String(raid.get("role_used", "")) == "bar", "rol bar sin reserva")
	_check(String(raid.get("warning", "")) == "", "sin aviso en el caso normal")
	_check(String(raid.get("template", "")) == CANNIBAL_RAID,
			"la unica plantilla de bar es %s" % CANNIBAL_RAID)
	_check(String(raid.get("template_name", "")) == "Cannibal raid 1",
			"el nombre de la plantilla sale del JSON")

	var members: Array = raid.get("members", [])
	_check(members.size() == 2, "dos entradas: tropa y lider")
	var squad_entry := {}
	var leader_entry := {}
	for entry in members:
		if String(entry.get("role", "")) == "squad":
			squad_entry = entry
		elif String(entry.get("role", "")) == "leader":
			leader_entry = entry
	_check(not squad_entry.is_empty(), "hay entrada de rol squad")
	_check(not leader_entry.is_empty(), "hay entrada de rol leader")
	if not squad_entry.is_empty():
		var count := int(squad_entry.get("count", -1))
		_check(count >= 5 and count <= 24, "tropa dentro de 5..24 (%d)" % count)
		_check(String(squad_entry.get("id", "")) == "cannibal",
				"la tropa es cannibal")
	if not leader_entry.is_empty():
		_check(int(leader_entry.get("count", 0)) == 1, "un solo lider")
	_check(String(raid.get("leader", "")) == "cannibal",
			"leader = cannibal")
	_check((raid.get("leaders", []) as Array).size() == 1, "leaders tiene 1 id")

	var size := int(raid.get("size", -1))
	var size_range: Dictionary = raid.get("size_range", {})
	_check(size == _sum_members(members), "size = suma de miembros no animales")
	_check(size >= int(size_range.get("min", 0)) and size <= int(size_range.get("max", 0)),
			"size %d dentro de %d..%d" % [size, int(size_range.get("min", 0)),
			int(size_range.get("max", 0))])
	var declared: Dictionary = FACTION.get_squad(CANNIBAL_RAID).get("size", {})
	_check(int(size_range.get("min", -1)) == int(declared.get("min", -2))
			and int(size_range.get("max", -1)) == int(declared.get("max", -2)),
			"size_range es el declarado en squads.json")
	_check((raid.get("ai_packages", []) as Array).size() == 3,
			"la plantilla trae sus 3 paquetes de IA")
	_check((raid.get("conditions", []) as Array).is_empty(),
			"cannibal_raid_1 no tiene condiciones")
	_check(int(raid.get("size_cap", 0)) == SQUAD_SIZE_CAP,
			"size_cap = %d (constants.json)" % SQUAD_SIZE_CAP)
	_check(not bool(raid.get("capped", true)) and int(raid.get("size_uncapped", -1)) == size,
			"7 caben en el tope: sin recorte")

	var army: Dictionary = AIDirector.squad_for("united_cities", "roaming", 3)
	_check(bool(army.get("ok", false)), "united_cities/roaming devuelve escuadra")
	_check(String(army.get("template", "")) == EMPIRE_ARMY,
			"la unica plantilla de roaming es %s" % EMPIRE_ARMY)
	var army_size := int(army.get("size", -1))
	var army_range: Dictionary = army.get("size_range", {})
	_check(army_size == _sum_members(army.get("members", [])),
			"empire_army: size recalculado")
	_check(army_size == SQUAD_SIZE_CAP, "empire_army recortada a %d" % SQUAD_SIZE_CAP)
	_check(bool(army.get("capped", false))
			and int(army.get("size_uncapped", 0)) > SQUAD_SIZE_CAP,
			"se marca el recorte y se conserva el tamano sin tope")
	_check(army_size <= int(army_range.get("max", 0)),
			"empire_army: no pasa del maximo declarado")
	_check(String(army.get("warning", "")).contains("max_squad_size"),
			"el recorte deja aviso")
	_check(_leader_count(army.get("members", [])) == 1,
			"el recorte no toca al lider")
	_check(String(army.get("leader", "")) == "samurai_sergeant",
			"el mando se conserva tras el recorte")

	# Tope por debajo del minimo declarado: general_epson_army 21..101 -> 10.
	var general: Dictionary = AIDirector.squad_for("united_cities", "special", 5)
	_check(String(general.get("template", "")) == "general_epson_army",
			"united_cities/special es general_epson_army")
	_check(int(general.get("size", 0)) == SQUAD_SIZE_CAP
			and bool(general.get("capped", false)),
			"21..101 se recorta al tope (%d)" % SQUAD_SIZE_CAP)
	_check(String(general.get("warning", "")).contains("tope_global_bajo_min_declarado"),
			"se avisa que el recorte baja del min declarado (21)")
	_check(String(general.get("leader", "")) == "lord_commander_epson",
			"el general sigue mandando con 9 tropas")


func _test_rolls_and_seeds() -> void:
	print("\n-- tiradas y semillas --")
	var a: Dictionary = AIDirector.squad_for("cannibals", "bar", 7)
	var b: Dictionary = AIDirector.squad_for("cannibals", "bar", 7)
	_check(JSON.stringify(a) == JSON.stringify(b),
			"misma semilla -> misma escuadra exacta")

	var sizes := {}
	var seed_variety_ok := true
	var capped_seeds := 0
	for seed in range(0, 50):
		var rolled: Dictionary = AIDirector.squad_for("cannibals", "bar", seed)
		if not bool(rolled.get("ok", false)):
			seed_variety_ok = false
			break
		var rolled_size := int(rolled.get("size", 0))
		sizes[rolled_size] = true
		var range_dict: Dictionary = rolled.get("size_range", {})
		if bool(rolled.get("capped", false)):
			capped_seeds += 1
			if rolled_size > SQUAD_SIZE_CAP:
				seed_variety_ok = false
				break
		elif rolled_size < int(range_dict.get("min", 0)) \
				or rolled_size > int(range_dict.get("max", 0)):
			seed_variety_ok = false
			break
	_check(seed_variety_ok, "50 semillas: ok y size dentro de rango (o al tope)")
	_check(sizes.size() > 1, "50 semillas dan mas de un tamano (%d)" % sizes.size())
	_check(capped_seeds > 0, "algunas semillas superan el tope y se recortan (%d)"
			% capped_seeds)

	var negative: Dictionary = AIDirector.squad_for("cannibals", "bar", -5)
	_check(bool(negative.get("ok", false)), "semilla negativa funciona")
	var big: Dictionary = AIDirector.squad_for("cannibals", "bar", 2147483647)
	_check(bool(big.get("ok", false)), "semilla grande funciona")

	# Cada miembro respeta SUS min/max declarados, salvo cuando el tope global
	# recorta (ahi el aviso lo dice y el test de arriba lo cubre).
	var template: Dictionary = FACTION.get_squad(CANNIBAL_RAID)
	var bounds_ok := true
	for entry in template.get("members", []):
		var role := String(entry.get("role", ""))
		if role == "random":
			continue
		var low := int(entry.get("min", 0))
		var high := int(entry.get("max", 0))
		if high == 0:
			high = low
		for seed in range(0, 30):
			var rolled: Dictionary = AIDirector.squad_for("cannibals", "bar", seed)
			if bool(rolled.get("capped", false)):
				continue
			for got in rolled.get("members", []):
				if String(got.get("role", "")) != role:
					continue
				if String(got.get("id", "")) != _member_id(entry):
					continue
				var count := int(got.get("count", -1))
				if count < low or count > high:
					bounds_ok = false
	_check(bounds_ok, "cada entrada cae en su min..max si no hay recorte")


func _test_role_fallback() -> void:
	print("\n-- reserva de rol --")
	var fallback: Dictionary = AIDirector.squad_for("slave_traders", "special", 1)
	_check(bool(fallback.get("ok", false)), "rol sin plantillas no rompe")
	_check(String(fallback.get("role_requested", "")) == "special"
			and String(fallback.get("role_used", "")) == "default",
			"special cae en default")
	_check(String(fallback.get("template", "")) == SLAVER_CARAVAN,
			"la plantilla de default es %s" % SLAVER_CARAVAN)
	_check(String(fallback.get("warning", "")) != "",
			"la reserva deja aviso")

	var any_role: Dictionary = AIDirector.squad_for("flotsam_ninjas", "any", 4)
	_check(bool(any_role.get("ok", false)), "rol any junta todos los roles")
	_check(String(any_role.get("role_used", "")) == "any", "role_used = any")

	var empty_skipped := true
	for seed in range(0, 40):
		var resident: Dictionary = AIDirector.squad_for("flotsam_ninjas", "residents", seed)
		if not bool(resident.get("ok", false)):
			empty_skipped = false
			break
		if String(resident.get("template", "")) in EMPTY_RESIDENT:
			empty_skipped = false
			break
	_check(empty_skipped, "las plantillas sin composicion nunca se eligen")


func _test_errors() -> void:
	print("\n-- errores de ids --")
	var unknown_faction: Dictionary = AIDirector.squad_for("no_existe", "default", 1)
	_check(not bool(unknown_faction.get("ok", true))
			and String(unknown_faction.get("error", "")) == "faccion_desconocida",
			"faccion desconocida -> faccion_desconocida")
	_check((unknown_faction.get("members", []) as Array).is_empty(),
			"el error no devuelve miembros")
	_check(int(unknown_faction.get("size", -1)) == 0, "el error deja size 0")

	# 73 facciones no declaran `ref.squads`: no hay nada que elegir.
	var no_squads: Dictionary = AIDirector.squad_for("adventurers_guild", "default", 1)
	_check(not bool(no_squads.get("ok", true))
			and String(no_squads.get("error", "")) == "rol_sin_plantillas",
			"faccion sin escuadras -> rol_sin_plantillas")

	# Rol inexistente: se valida antes de buscar plantillas.
	var no_role: Dictionary = AIDirector.squad_for("cannibals", "no_existe", 1)
	_check(not bool(no_role.get("ok", true))
			and String(no_role.get("error", "")) == "rol_desconocido",
			"rol inexistente -> rol_desconocido")


func _test_sweep() -> void:
	print("\n-- barrido de facciones y roles --")
	var ok_count := 0
	var capped_count := 0
	var sweep_ok := true
	var role_known := true
	for faction_id in FACTION.faction_ids():
		for role in FACTION.SQUAD_ROLES:
			var squad: Dictionary = AIDirector.squad_for(String(faction_id), String(role), 1)
			if not bool(squad.get("ok", false)):
				if String(squad.get("error", "")) != "rol_sin_plantillas":
					sweep_ok = false
				continue
			ok_count += 1
			var size := int(squad.get("size", 0))
			var bounds: Dictionary = squad.get("size_range", {})
			# 119 plantillas son solo animales (max 0) o tropa con 0..n: size 0
			# es un resultado valido, pero siempre debe cuadrar con los miembros.
			if size < 0 or size != _sum_members(squad.get("members", [])):
				sweep_ok = false
			if bool(squad.get("capped", false)):
				capped_count += 1
				if size != int(squad.get("size_cap", -1)):
					sweep_ok = false
			elif size < int(bounds.get("min", 0)) or size > int(bounds.get("max", 0)):
				sweep_ok = false
			if size > int(bounds.get("max", 0)) or size > SQUAD_SIZE_CAP:
				sweep_ok = false
			var template := String(squad.get("template", ""))
			if not template in _ids_for_role(String(faction_id),
					String(squad.get("role_used", ""))):
				role_known = false
	_check(ok_count > 100, "mas de 100 combinaciones faccion/rol dan escuadra (%d)"
			% ok_count)
	_check(sweep_ok, "todas: size recalculado, <= tope y coherente con el rango")
	_check(capped_count > 0, "el barrido ejercita el tope (%d recortes)" % capped_count)
	_check(role_known, "toda plantilla pertenece al rol declarado en role_used")
	_check(FACTION.faction_ids().size() == EXPECTED_FACTIONS,
			"%d facciones barridas" % EXPECTED_FACTIONS)
	_check(FACTION.SQUAD_ROLES.size() == EXPECTED_ROLES,
			"%d roles barridos" % EXPECTED_ROLES)


func _test_attack_slots() -> void:
	print("\n-- slots de ataque --")
	_check(AIDirector.race_ids().size() == EXPECTED_RACES,
			"%d razas en race_stats.json" % EXPECTED_RACES)

	var human: Dictionary = AIDirector.attack_slots_breakdown("cannibals", "human", {})
	_check(int(human.get("base", 0)) == MEASURED_MAX_SLOTS,
			"base = %d (constants.json)" % MEASURED_MAX_SLOTS)
	_check(String(human.get("source", "")) == "measured",
			"la base se marca measured (type_27)")
	_check(int(human.get("extra", -1)) == 0, "human no tiene extra")
	_check(int(human.get("slots", 0)) == MEASURED_MAX_SLOTS,
			"human usa la base")
	_check(bool(human.get("race_known", false)), "human es una raza conocida")
	_check(bool(human.get("faction_known", false)), "cannibals es una faccion conocida")
	_check(AIDirector.attack_slots("cannibals", "human", {}) == MEASURED_MAX_SLOTS,
			"attack_slots devuelve int %d" % MEASURED_MAX_SLOTS)

	var beak: Dictionary = AIDirector.attack_slots_breakdown("cannibals", "beak_thing", {})
	_check(int(beak.get("extra", 0)) == 2, "beak thing suma 2 extra")
	_check(int(beak.get("slots", 0)) == 3, "beak thing -> 3 slots (1+2)")

	var leviathan: Dictionary = AIDirector.attack_slots_breakdown("cannibals", "leviathan", {})
	_check(int(leviathan.get("extra", 0)) == 3, "leviathan suma 3 extra")
	_check(int(leviathan.get("slots", 0)) == 4, "leviathan -> 4 slots (1+3)")

	var override_two: Dictionary = AIDirector.attack_slots_breakdown(
			"cannibals", "human", {"max_num_attack_slots": 2})
	_check(int(override_two.get("slots", 0)) == 2, "consts sube la base a 2")
	_check(String(override_two.get("source", "")) == "consts:max_num_attack_slots",
			"consts manda sobre constants.json")

	var capped: Dictionary = AIDirector.attack_slots_breakdown(
			"cannibals", "leviathan", {"max_num_attack_slots": 99})
	_check(int(capped.get("slots", 0)) == AIDirector.MAX_ATTACK_SLOTS_CAP,
			"99 + 3 se recorta a %d" % AIDirector.MAX_ATTACK_SLOTS_CAP)
	_check(bool(capped.get("capped", false)), "el recorte se marca")

	var floor_slots: Dictionary = AIDirector.attack_slots_breakdown(
			"cannibals", "human", {"max_attack_slots": -4})
	_check(int(floor_slots.get("slots", 0)) == 1, "base negativa -> 1 slot")

	var unknown_race: Dictionary = AIDirector.attack_slots_breakdown(
			"cannibals", "no_race", {})
	_check(not bool(unknown_race.get("race_known", true)), "raza desconocida se marca")
	_check(int(unknown_race.get("extra", -1)) == 0
			and int(unknown_race.get("slots", 0)) == MEASURED_MAX_SLOTS,
			"raza desconocida no suma extra")
	var unknown_faction: Dictionary = AIDirector.attack_slots_breakdown(
			"no_existe", "human", {})
	_check(not bool(unknown_faction.get("faction_known", true)),
			"faccion desconocida se marca sin romper")
	_check(int(unknown_faction.get("slots", 0)) == MEASURED_MAX_SLOTS,
			"la faccion no cambia los slots")

	var all_in_range := true
	var all_ints := true
	for race_id in AIDirector.race_ids():
		var slots := AIDirector.attack_slots("cannibals", String(race_id))
		if slots < 1 or slots > AIDirector.MAX_ATTACK_SLOTS_CAP:
			all_in_range = false
		if typeof(slots) != TYPE_INT:
			all_ints = false
	_check(all_in_range, "54 razas: slots en 1..%d" % AIDirector.MAX_ATTACK_SLOTS_CAP)
	_check(all_ints, "attack_slots devuelve enteros")


func _test_goals() -> void:
	print("\n-- goals y herencia --")
	var home: Dictionary = AIDirector.goals("cannibals_at_home")
	_check(bool(home.get("ok", false)), "cannibals_at_home resuelve")
	_check(String(home.get("name", "")) == "Cannibals at home", "nombre del paquete")
	_check(bool(home.get("clears_existing_jobs", false)),
			"cannibals_at_home limpia trabajos previos")
	_check((home.get("goals", []) as Array).size() == 11, "11 goals")
	_check((home.get("channels", {}).get("leader", []) as Array).size() == 11,
			"los 11 goals son del canal leader")
	_check((home.get("chain", []) as Array) == ["cannibals_at_home"],
			"sin herencia: cadena de 1")

	var goals_array: Array = home.get("goals", [])
	var fields_ok := true
	var names_ok := true
	var tasks_ok := true
	var tasks_map: Dictionary = home.get("tasks", {})
	for goal in goals_array:
		if not (goal is Dictionary):
			fields_ok = false
			continue
		for key in ["channel", "task", "name", "start_hour", "end_hour", "weight",
				"from", "depth"]:
			if not goal.has(key):
				fields_ok = false
		if String(goal.get("name", "")) == "":
			names_ok = false
		if int(goal.get("depth", -1)) != 0:
			fields_ok = false
		var task_id := String(goal.get("task", ""))
		if not tasks_map.has(task_id):
			tasks_ok = false
	_check(fields_ok, "cada goal trae canal, horas, peso y procedencia")
	_check(names_ok, "cada goal tiene el nombre de su tarea")
	_check(tasks_ok, "cada tarea esta en el mapa tasks")
	_check(tasks_map.size() == 11, "11 tareas distintas")

	var raw_enum_ok := true
	for task_id in tasks_map:
		var info: Dictionary = tasks_map[task_id]
		if int(info.get("task", 0)) < 14 or int(info.get("task", 0)) > 288:
			raw_enum_ok = false
		if int(info.get("classification", 0)) < 1 \
				or int(info.get("classification", 0)) > 3:
			raw_enum_ok = false
	_check(raw_enum_ok, "el enum AI_TASK va crudo, en los rangos del volcado")

	var king: Dictionary = AIDirector.goals("throne_room_king")
	# throne_room_king hereda addon_get_rid_of_intruders -> night_shifts:
	# 3 goals propios de leader + 7 de squad se amplian con la herencia.
	_check((king.get("chain", []) as Array) == ["throne_room_king",
			"addon_get_rid_of_intruders", "night_shifts"],
			"herencia encadenada a 2 niveles")
	_check((king.get("channels", {}).get("leader", []) as Array).size() == 7,
			"throne_room_king: 7 goals de leader con herencia")
	_check((king.get("channels", {}).get("squad", []) as Array).size() == 9,
			"throne_room_king: 9 goals de squad con herencia")
	var own_goals := 0
	for goal in king.get("goals", []):
		if int(goal.get("depth", -1)) == 0:
			own_goals += 1
	_check(own_goals == 10, "10 goals propios y el resto heredados (depth 1..2)")

	var inherited: Dictionary = AIDirector.goals("ai_package_2")
	_check(bool(inherited.get("ok", false)), "ai_package_2 resuelve")
	_check((inherited.get("chain", []) as Array) == ["ai_package_2",
			"addon_wandering_slaver_base"], "herencia resuelta hijo -> padre")
	_check((inherited.get("goals", []) as Array).size() == 5,
			"hereda los 5 goals del padre")
	var parent_goals := 0
	for goal in inherited.get("goals", []):
		if String(goal.get("from", "")) == "addon_wandering_slaver_base" \
				and int(goal.get("depth", -1)) == 1:
			parent_goals += 1
	_check(parent_goals == 5, "los 5 goals llevan from/depth del padre")

	var empty: Dictionary = AIDirector.goals("a")
	_check(bool(empty.get("ok", false)), "un paquete sin goals sigue siendo valido")
	_check((empty.get("goals", []) as Array).is_empty(), "0 goals")
	_check(String(empty.get("warning", "")) == "paquete_sin_goals",
			"se avisa de paquete_sin_goals")

	var missing: Dictionary = AIDirector.goals("no_existe")
	_check(not bool(missing.get("ok", true))
			and String(missing.get("error", "")) == "paquete_desconocido",
			"paquete desconocido -> paquete_desconocido")


func _test_conditions() -> void:
	print("\n-- condiciones de aparicion --")
	var no_state: Dictionary = AIDirector.can_spawn(SWAMP_GENINS, {})
	_check(bool(no_state.get("ok", false)), "sin estado de mundo deja pasar")
	_check(not bool(no_state.get("evaluated", true)), "se marca como no evaluado")
	_check(String(no_state.get("warning", "")) != "", "deja aviso")
	_check(int(no_state.get("conditions", 0)) == 1, "swamp_ninja_genins: 1 condicion")

	var satisfied: Dictionary = AIDirector.can_spawn(
			SWAMP_GENINS, {"1532248-__May 18.mod": 1})
	_check(bool(satisfied.get("ok", false))
			and bool(satisfied.get("evaluated", false)),
			"con estado y valor 1 pasa")
	_check(int(satisfied.get("passed", 0)) == 1, "1 condicion pasada")
	_check((satisfied.get("failed", []) as Array).is_empty(), "sin fallos")

	var mismatch: Dictionary = AIDirector.can_spawn(
			SWAMP_GENINS, {"1532248-__May 18.mod": 0})
	_check(not bool(mismatch.get("ok", true)), "valor 0 no cumple la condicion")
	_check((mismatch.get("failed", []) as Array) == ["1532248-__May 18.mod"],
			"el strid fallido se lista")

	var missing_key: Dictionary = AIDirector.can_spawn(SWAMP_GENINS, {"otro_strid": 1})
	_check(not bool(missing_key.get("ok", true)),
			"estado sin el strid -> no se confirma")
	_check((missing_key.get("unknown", []) as Array) == ["1532248-__May 18.mod"],
			"el strid desconocido se lista")

	var wrapped: Dictionary = AIDirector.can_spawn(
			SWAMP_GENINS, {"states": {"1532248-__May 18.mod": 1}})
	_check(bool(wrapped.get("evaluated", false)) and bool(wrapped.get("ok", false)),
			"acepta el envoltorio states")

	var zero_value: Dictionary = AIDirector.can_spawn(
			"anti_slaver_override", {"59029-Dialogue.mod": 0})
	_check(bool(zero_value.get("ok", false)), "una condicion a 0 tambien es una condicion")

	var no_conditions: Dictionary = AIDirector.can_spawn(CANNIBAL_RAID, {})
	_check(bool(no_conditions.get("ok", false))
			and int(no_conditions.get("conditions", -1)) == 0,
			"sin condiciones pasa sin evaluar")
	_check(String(no_conditions.get("warning", "")) == "sin_condiciones",
			"aviso sin_condiciones")

	var from_squad: Dictionary = AIDirector.squad_for("united_cities", "roaming", 2)
	var from_result: Dictionary = AIDirector.can_spawn(from_squad, {})
	_check(bool(from_result.get("ok", false))
			and int(from_result.get("conditions", 0)) == 1,
			"acepta la salida de squad_for (empire_army)")
	var from_squad_state: Dictionary = AIDirector.can_spawn(from_squad,
			{"59583-Dialogue.mod": 1})
	_check(bool(from_squad_state.get("evaluated", false))
			and bool(from_squad_state.get("ok", false)),
			"la condicion heredada del JSON de escuadra se evalua")

	var bad_squad: Dictionary = AIDirector.can_spawn("no_existe", {})
	_check(not bool(bad_squad.get("ok", true))
			and String(bad_squad.get("error", "")) == "escuadra_desconocida",
			"escuadra desconocida -> escuadra_desconocida")


# --- Utilidades --------------------------------------------------------------

## Suma de cantidades sin animales (los animales no cuentan en `size`).
func _sum_members(members: Array) -> int:
	var total := 0
	for entry in members:
		if entry is Dictionary and not bool(entry.get("animal", false)):
			total += int(entry.get("count", 0))
	return total


func _leader_count(members: Array) -> int:
	var total := 0
	for entry in members:
		if entry is Dictionary and String(entry.get("role", "")) == "leader":
			total += int(entry.get("count", 0))
	return total


func _member_id(entry: Dictionary) -> String:
	if entry.get("character_id") != null:
		return String(entry["character_id"])
	if entry.get("animal_name") != null:
		return String(entry["animal_name"])
	return ""


func _ids_for_role(faction_id: String, role: String) -> Array:
	var roles := FACTION.SQUAD_ROLES.duplicate()
	roles.append("default_resident")
	var out := []
	for squad_role in roles:
		for ref in FACTION.squad_refs(faction_id, String(squad_role)):
			if ref is Dictionary:
				out.append(String(ref.get("id", "")))
	return out


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
