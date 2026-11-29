extends SceneTree
## Test headless del modelo de facciones (game/scripts/faction.gd).
##
##   godot --headless --path game -s scripts/test_faction.gd
##
## Comprueba invariantes de los tres JSON de M2 a traves del modelo:
##   - cargan las 103 facciones, 967 escuadras, 126 tareas y 220 paquetes
##   - `relation` es SIMETRICA y respeta el valor declarado
##   - `is_hostile` usa `enemy_threshold`; `is_allied` usa ALLY_MIN
##   - toda referencia de faccion -> faccion / escuadra y escuadra -> PNJ resuelve
##   - la composicion de las plantillas no esta vacia donde debe estarlo
##   - los goals de IA apuntan a tareas existentes
## Los numeros salen de `factions.json` / `squads.json` / `ai_packages.json`;
## se pueden rehacer con `python scripts\export_factions_json.py`.

const FACTION := preload("res://scripts/faction.gd")

## Constantes del volcado (docs/m2-facciones.md). Si el exportador cambia, el
## test lo delata antes que el juego.
const EXPECTED_FACTIONS := 103
const EXPECTED_SQUADS := 967
const EXPECTED_TASKS := 126
const EXPECTED_PACKAGES := 220
const EXPECTED_RELATION_EDGES := 202
const EXPECTED_CONFLICT_PAIRS := 3
const EXPECTED_EMPTY_SQUADS := 68
const EXPECTED_UNRESOLVED_MEMBERS := 4
const EXPECTED_SPAWN_STATES := 179

var failures := 0


func _initialize() -> void:
	print("== facciones y escuadras (M2) ==")
	var data := FACTION.data()
	if data.is_empty():
		_fail("no cargan factions.json / squads.json / ai_packages.json")
		quit(1)
		return
	await process_frame
	_test_load(data)
	_test_ids_and_refs(data)
	_test_relations(data)
	_test_hostility()
	_test_squads()
	_test_composition()
	_test_ai(data)
	if failures == 0:
		print("\n== FACCIONES OK ==")
	else:
		print("\n== FALLOS FACCIONES: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_load(data: Dictionary) -> void:
	print("\n-- carga de los tres JSON --")
	_check(data["factions"].size() == EXPECTED_FACTIONS,
			"%d facciones" % EXPECTED_FACTIONS)
	_check(data["squads"].size() == EXPECTED_SQUADS,
			"%d escuadras" % EXPECTED_SQUADS)
	_check(FACTION.task_count() == EXPECTED_TASKS, "%d tareas de IA" % EXPECTED_TASKS)
	_check(FACTION.package_count() == EXPECTED_PACKAGES,
			"%d paquetes de IA" % EXPECTED_PACKAGES)
	var factions_meta: Dictionary = data["meta"]["factions"].get("counts", {})
	_check(int(factions_meta.get("factions", -1)) == EXPECTED_FACTIONS,
			"meta.counts.factions cuadra")
	_check(int(factions_meta.get("relation_edges", -1)) == EXPECTED_RELATION_EDGES,
			"meta.counts.relation_edges = %d" % EXPECTED_RELATION_EDGES)
	var squads_meta: Dictionary = data["meta"]["squads"].get("counts", {})
	_check(int(squads_meta.get("squads", -1)) == EXPECTED_SQUADS,
			"meta.counts.squads cuadra")
	_check(int(squads_meta.get("composition_empty", -1)) == EXPECTED_EMPTY_SQUADS,
			"%d escuadras sin composicion" % EXPECTED_EMPTY_SQUADS)
	_check(FACTION.faction_name("police") == "Police", "police se llama Police")
	_check(FACTION.squad_name("cannibal_home_guards") == "Cannibal home guards",
			"la plantilla de guardia canibal se resuelve por id")


func _test_ids_and_refs(data: Dictionary) -> void:
	print("\n-- ids y referencias --")
	var factions: Dictionary = data["factions"]
	var squads: Dictionary = data["squads"]
	var tasks: Dictionary = data["tasks"]
	var packages: Dictionary = data["packages"]
	var bad_ids := 0
	var no_name := 0
	for faction_id in factions:
		var faction: Dictionary = factions[faction_id]
		if not _is_slug(String(faction_id)):
			bad_ids += 1
		if String(faction.get("name", "")).strip_edges() == "":
			no_name += 1
	_check(bad_ids == 0, "todos los ids de faccion son slug ASCII")
	_check(no_name == 0, "todas las facciones tienen nombre")
	_check(FACTION.faction_ids().size() == EXPECTED_FACTIONS,
			"faction_ids() no repite (claves de diccionario)")

	var relations := 0
	var unresolved_relations := 0
	for faction_id in factions:
		for relation in factions[faction_id].get("relations", []):
			relations += 1
			if not factions.has(String(relation.get("faction_id", ""))):
				unresolved_relations += 1
	_check(relations == EXPECTED_RELATION_EDGES,
			"%d relaciones en el modelo" % EXPECTED_RELATION_EDGES)
	_check(unresolved_relations == 0, "toda relacion apunta a una faccion existente")

	var unresolved_squad_refs := 0
	var unreachable_tasks := 0
	for faction_id in factions:
		for role in FACTION.SQUAD_ROLES + ["default_resident"]:
			for squad_id in FACTION.squad_for(String(faction_id), role):
				if not squads.has(String(squad_id)):
					unresolved_squad_refs += 1
		for goal in factions[faction_id].get("ai", {}).get("goals", []):
			if goal.get("task_id") != null and not tasks.has(String(goal["task_id"])):
				unreachable_tasks += 1
	_check(unresolved_squad_refs == 0, "toda escuadra de faccion existe")
	_check(unreachable_tasks == 0, "toda tarea de faccion existe")

	var squads_with_bad_faction := 0
	for squad_id in squads:
		var squad_faction := FACTION.squad_faction(String(squad_id))
		if squad_faction != "" and not factions.has(squad_faction):
			squads_with_bad_faction += 1
	_check(squads_with_bad_faction == 0, "toda escuadra apunta a una faccion existente")

	var unresolved_members := 0
	var unresolved_animals := 0
	var bad_goal_task := 0
	for squad_id in squads:
		for member in squads[squad_id].get("members", []):
			var role := String(member.get("role", ""))
			var is_animal := role == "animal" or role == "animal2"
			if is_animal:
				if String(member.get("animal_name", "")).strip_edges() == "":
					unresolved_animals += 1
			elif member.get("character_id") == null:
				unresolved_members += 1
		for package_id in squads[squad_id].get("ai_packages", []):
			if not packages.has(String(package_id)):
				bad_goal_task += 1
	_check(unresolved_animals == 0, "todo animal de escuadra tiene nombre")
	_check(unresolved_members == EXPECTED_UNRESOLVED_MEMBERS,
			"%d PNJ sin resolver (refs de otros mods)" % EXPECTED_UNRESOLVED_MEMBERS)
	_check(bad_goal_task == 0, "todo paquete de IA de escuadra existe")


func _test_relations(data: Dictionary) -> void:
	print("\n-- relaciones: simetria y fuente --")
	var factions: Dictionary = data["factions"]
	var asymmetric := 0
	var conflicts := 0
	for faction_id in factions:
		for relation in factions[faction_id].get("relations", []):
			var other := String(relation.get("faction_id", ""))
			if other == "":
				continue
			if FACTION.relation(String(faction_id), other) != FACTION.relation(other, String(faction_id)):
				asymmetric += 1
	_check(asymmetric == 0, "relation(a, b) == relation(b, a) en las %d parejas"
			% EXPECTED_RELATION_EDGES)
	var seen := {}
	for faction_id in factions:
		var fid := String(faction_id)
		for relation in factions[faction_id].get("relations", []):
			var other := String(relation.get("faction_id", ""))
			var key := fid + "|" + other if fid < other else other + "|" + fid
			seen[key] = true
	for key in seen:
		var parts := String(key).split("|")
		if FACTION.relation_conflict(parts[0], parts[1]):
			conflicts += 1
	_check(conflicts == EXPECTED_CONFLICT_PAIRS,
			"%d parejas con valores declarados distintos" % EXPECTED_CONFLICT_PAIRS)

	# Simetria del valor: se busca una pareja declarada sin conflicto.
	var declared_ok := 0
	var declared_checked := 0
	for faction_id in factions:
		for relation in factions[faction_id].get("relations", []):
			var other := String(relation.get("faction_id", ""))
			if other == "" or FACTION.relation_conflict(String(faction_id), other):
				continue
			declared_checked += 1
			if FACTION.relation(String(faction_id), other) == int(relation.get("value", 0)):
				declared_ok += 1
	_check(declared_checked > 0 and declared_ok == declared_checked,
			"las %d parejas sin conflicto devuelven el valor declarado" % declared_checked)

	_check(FACTION.relation("police", "police") == FACTION.SELF_RELATION,
			"una faccion consigo misma vale %d" % FACTION.SELF_RELATION)
	_check(FACTION.relation_source("police", "dust_bandits") == "ambas",
			"police y dust_bandits se declaran enemigos mutuamente")
	_check(FACTION.relation_source("cannibal_hunters", "cannibals") == "a",
			"cannibal_hunters declara sola su relacion con cannibals")
	_check(FACTION.relation_source("united_cities", "police") == "b",
			"la relacion united_cities-police la declara police")
	_check(FACTION.relation_conflict("spiders", "wildlife"),
			"spiders/wildlife es una pareja en conflicto (0 vs 100)")

	# Pareja sin declarar: manda default_relation de la primera.
	var no_edge := _find_undeclared_pair(factions)
	_check(no_edge.size() == 2, "hay parejas sin relacion declarada")
	if no_edge.size() == 2:
		var a: String = no_edge[0]
		var b: String = no_edge[1]
		_check(FACTION.relation(a, b) == FACTION.default_relation(a),
				"sin relacion declarada vale default_relation (%s -> %s)"
				% [FACTION.faction_name(a), FACTION.faction_name(b)])
		_check(FACTION.relation_source(a, b) == "ninguna",
				"relation_source dice 'ninguna' en una pareja vacia")


func _test_hostility() -> void:
	print("\n-- hostilidad y alianza --")
	_check(FACTION.is_hostile("police", "dust_bandits"),
			"police considera enemiga a dust_bandits (-100 <= -10)")
	_check(FACTION.is_hostile("dust_bandits", "police"),
			"y al reves (simetrico)")
	_check(not FACTION.is_allied("police", "dust_bandits"),
			"dos enemigos no son aliados")
	_check(FACTION.is_allied("united_cities", "police"),
			"united_cities y police son aliados (100)")
	_check(not FACTION.is_hostile("united_cities", "police"),
			"un aliado no es enemigo")
	_check(FACTION.relationship_label("police", "dust_bandits") == "enemigo",
			"etiqueta 'enemigo'")
	_check(FACTION.relationship_label("united_cities", "police") == "aliado",
			"etiqueta 'aliado'")
	_check(FACTION.relationship_label("police", "police") == "mismo",
			"etiqueta 'mismo'")
	_check(FACTION.relationship_label("no_existe", "police") == "desconocida",
			"etiqueta 'desconocida' para un id que no existe")
	_check(not FACTION.is_hostile("no_existe", "police"),
			"una faccion desconocida no es hostil (no revienta)")
	_check(not FACTION.is_allied("police", "dueño_del_mundo"),
			"ni aliada")

	# El umbral manda: todo enemigo declarado esta en o bajo su umbral.
	var data := FACTION.data()
	var bad_enemies := 0
	var bad_allies := 0
	for faction_id in data["factions"]:
		for enemy in data["factions"][faction_id].get("enemies", []):
			if not FACTION.relation_conflict(String(faction_id), String(enemy)) \
					and not FACTION.is_hostile(String(faction_id), String(enemy)):
				bad_enemies += 1
		for ally in data["factions"][faction_id].get("allies", []):
			if not FACTION.relation_conflict(String(faction_id), String(ally)) \
					and not FACTION.is_allied(String(faction_id), String(ally)):
				bad_allies += 1
	_check(bad_enemies == 0, "toda faccion de `enemies` da is_hostile")
	_check(bad_allies == 0, "toda faccion de `allies` da is_allied")
	_check(FACTION.enemy_threshold("police") == -10,
			"police usa el umbral -10 (long.enemy classification)")


func _test_squads() -> void:
	print("\n-- escuadras por faccion --")
	_check(FACTION.squad_for("cannibals", "bar") == ["cannibal_raid_1"],
			"cannibals tiene una escuadra de bar (cannibal_raid_1)")
	_check(FACTION.squad_for("united_cities", "default") == ["empire_guard"],
			"united_cities tiene empire_guard por defecto")
	_check(FACTION.squad_for("united_cities", "roaming") == ["empire_army"],
			"united_cities manda empire_army de patrulla")
	_check(FACTION.squad_for("police", "default") == [],
			"police no declara escuadras por defecto (lista vacia, no error)")
	_check(FACTION.squad_for("no_existe", "default") == [],
			"faccion desconocida -> []")
	var refs := FACTION.squad_refs("united_cities", "roaming")
	_check(refs.size() == 1 and int(refs[0].get("count", -1)) == 20,
			"squad_refs conserva count (20) y prioridad (100)")
	_check(int(refs[0].get("priority", -1)) == 100, "y la prioridad")
	_check(FACTION.squad_faction("cannibal_home_guards") == "cannibals",
			"la plantilla de guardia canibal es de Cannibals")
	_check(FACTION.squad_faction("raiders_assault") == "",
			"raiders_assault no fija faccion (la pone el pueblo)")
	var resident := FACTION.squad_for("united_cities", "default_resident")
	_check(resident.size() <= 1, "default_resident devuelve como mucho una escuadra")


func _test_composition() -> void:
	print("\n-- composicion (personajes, cantidades, rango) --")
	var comp := FACTION.composition("cannibal_home_guards")
	_check(not comp.is_empty(), "composition() devuelve datos")
	_check(String(comp.get("faction", "")) == "cannibals", "con su faccion")
	_check(not bool(comp.get("empty", true)), "y no esta vacia")
	var size: Dictionary = comp.get("size", {})
	_check(int(size.get("min", 0)) == 11 and int(size.get("max", 0)) == 15,
			"tamano 11..15 (9..13 canibales + 2 jefes)")
	var members: Array = comp.get("members", [])
	_check(members.size() == 2, "dos entradas de composicion")
	if members.size() == 2:
		_check(String(members[0]["role"]) == "squad", "primero la tropa")
		_check(String(members[0]["character"]) == "cannibal", "la tropa es 'cannibal'")
		_check(int(members[0]["min"]) == 9 and int(members[0]["max"]) == 13,
				"9..13 canibales")
		_check(String(members[1]["role"]) == "leader", "y luego el jefe")
		_check(String(members[1]["character"]) == "cannibal_chief",
				"el jefe es 'cannibal_chief'")
	_check(FACTION.composition("no_existe").is_empty(),
			"composicion de una escuadra desconocida -> {}")
	_check(not FACTION.has_composition("wandering_squad"),
			"wandering_squad no tiene composicion (plantilla vacia)")
	_check(FACTION.has_composition("cannibal_home_guards"), "y esta si")

	var raiders := FACTION.composition("raiders_assault")
	var raider_size: Dictionary = raiders.get("size", {})
	_check(int(raider_size.get("min", 0)) == 16 and int(raider_size.get("max", 0)) == 101,
			"raiders_assault 16..101 (15..100 + jefe)")

	var data := FACTION.data()
	var with_members := 0
	var empty := 0
	var bad_size := 0
	for squad_id in data["squads"]:
		var squad: Dictionary = data["squads"][squad_id]
		var squad_size: Dictionary = squad.get("size", {})
		if bool(squad.get("composition_empty", true)):
			empty += 1
			continue
		with_members += 1
		if int(squad_size.get("min", 0)) > int(squad_size.get("max", 0)):
			bad_size += 1
	_check(empty == EXPECTED_EMPTY_SQUADS,
			"%d escuadras vacias contadas igual que el JSON" % EXPECTED_EMPTY_SQUADS)
	_check(with_members == EXPECTED_SQUADS - EXPECTED_EMPTY_SQUADS,
			"%d escuadras con composicion" % (EXPECTED_SQUADS - EXPECTED_EMPTY_SQUADS))
	_check(bad_size == 0, "ninguna escuadra con min > max")

	var conditions := 0
	var conditions_with_squad := 0
	var bad_condition := 0
	for squad_id in data["squads"]:
		var raw: Array = data["squads"][squad_id].get("spawn_state_raw", [])
		if not raw.is_empty():
			conditions_with_squad += 1
		for condition in raw:
			conditions += 1
			if String(condition.get("strid", "")).strip_edges() == "":
				bad_condition += 1
	_check(conditions == EXPECTED_SPAWN_STATES,
			"%d condiciones de aparicion (WORLD_EVENT_STATE crudo)" % EXPECTED_SPAWN_STATES)
	_check(conditions_with_squad > 0, "repartidas en %d escuadras" % conditions_with_squad)
	_check(bad_condition == 0, "toda condicion conserva su strid")
	_check(int(data["meta"]["squads"]["counts"].get("spawn_state_refs", -1))
			== EXPECTED_SPAWN_STATES, "meta.counts.spawn_state_refs cuadra")

	var empty_composition := 0
	for faction_id in ["united_cities", "cannibals", "the_holy_nation"]:
		for role in FACTION.SQUAD_ROLES:
			for squad_id in FACTION.squad_for(String(faction_id), role):
				if not FACTION.has_composition(String(squad_id)):
					empty_composition += 1
	_check(empty_composition == 0,
			"las escuadras de united_cities/cannibals/the_holy_nation no estan vacias")


func _test_ai(data: Dictionary) -> void:
	print("\n-- puente de IA --")
	var tasks: Dictionary = data["tasks"]
	var packages: Dictionary = data["packages"]
	var bad_tasks := 0
	var goals := 0
	var bad_inherits := 0
	for package_id in packages:
		var package: Dictionary = packages[package_id]
		for channel in ["leader", "squad", "squad2", "slave"]:
			for goal in package.get("goals", {}).get(channel, []):
				goals += 1
				if goal.get("task") == null or not tasks.has(String(goal["task"])):
					bad_tasks += 1
		for parent in package.get("inherits_from", []):
			if not packages.has(String(parent)):
				bad_inherits += 1
	_check(goals > 1000, "%d goals de IA en los paquetes" % goals)
	_check(bad_tasks == 0, "todo goal apunta a una tarea existente")
	_check(bad_inherits == 0, "toda herencia de paquete existe")
	var attack_goals := FACTION.goals("attack_all", "leader")
	_check(attack_goals.size() == 1, "attack_all tiene un goal de lider")
	if attack_goals.size() == 1:
		_check(String(attack_goals[0]["task"]) == "attack_enemies_and_neutrals",
				"la tarea es attack_enemies_and_neutrals")
		_check(String(attack_goals[0]["name"]) == "attack enemies and neutrals",
				"con su nombre resuelto")
	_check(FACTION.ai_package("no_existe").is_empty(), "paquete desconocido -> {}")
	_check(FACTION.goals("no_existe", "squad") == [], "goals de un paquete desconocido -> []")
	_check(not data["tasks"].is_empty() and not data["packages"].is_empty(),
			"tareas y paquetes cargan")


# --- utilidades --------------------------------------------------------------
func _find_undeclared_pair(factions: Dictionary) -> Array:
	var ids := factions.keys()
	ids.sort()
	for i in range(min(ids.size(), 20)):
		for j in range(i + 1, min(ids.size(), 20)):
			var a := String(ids[i])
			var b := String(ids[j])
			var declared := false
			for relation in factions[a].get("relations", []):
				if String(relation.get("faction_id", "")) == b:
					declared = true
			for relation in factions[b].get("relations", []):
				if String(relation.get("faction_id", "")) == a:
					declared = true
			if not declared:
				return [a, b]
	return []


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
