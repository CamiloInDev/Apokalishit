extends SceneTree
## Test headless de la arena 1 vs N: escuadra de P2 y slots de ataque.
##
##   godot --headless --path game -s scripts/test_squad_arena.gd
##
## La composicion sale de `AIDirector.squad_for(faccion, rol, semilla)` (datos
## medidos de `factions.json`/`squads.json`) y el maximo de atacantes de
## `AIDirector.attack_slots(faccion, raza)`. Aqui se comprueba:
##   - la escuadra de la arena coincide con la del arbitro y es determinista
##   - el maximo de atacantes es el de los slots de la raza (humano 1, bestia 3)
##   - un golpe solo toca al objetivo; el resto de la escuadra queda intacto
##   - al caer el objetivo entra el siguiente (rotacion) y la ronda sigue
##   - con toda la escuadra KO la ronda termina y `reset` la levanta entera
##   - el HUD muestra `P2 vivos/total slots N` y la lista corta

const AI := preload("res://scripts/ai_director.gd")
const F := preload("res://scripts/fighter.gd")
const DATA := preload("res://scripts/combat_data.gd")
const DMG := preload("res://scripts/damage.gd")
const TL := preload("res://scripts/attack_timeline.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

const TOL := 1e-4


class FixedSelector:
	var tech: Dictionary

	func _init(t: Dictionary) -> void:
		tech = t

	func pick(_weapon: String, _distance: float, _skill: float) -> Dictionary:
		return tech


var failures := 0


func _initialize() -> void:
	print("== arena 1 vs N (escuadra y slots) ==")
	await process_frame
	_test_composition()
	_test_slots()
	await _test_arena()
	if failures == 0:
		print("\n== ESCUADRA OK ==")
	else:
		print("\n== FALLOS ESCUADRA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _sum_members(squad: Dictionary) -> int:
	var total := 0
	for m in squad.get("members", []):
		total += int(m.get("count", 0))
	return total


func _test_composition() -> void:
	print("\n-- composicion (AIDirector.squad_for) --")
	var a: Dictionary = AI.squad_for("berserkers", "default", 2)
	var b: Dictionary = AI.squad_for("berserkers", "default", 2)
	_check(bool(a.get("ok", false)), "la faccion 'berserkers' da una escuadra")
	_check(int(a.get("size", 0)) > 0, "la escuadra tiene tamano (%d)" % int(a.get("size", 0)))
	_check(a.get("members", []) == b.get("members", []) and a.get("size") == b.get("size"),
			"misma semilla -> misma composicion")
	_check(int(a.get("size", 0)) == _sum_members(a),
			"size = suma de los miembros (%d)" % _sum_members(a))
	_check(String(a.get("template", "")) != "", "trae plantilla (%s)"
			% a.get("template"))
	var other: Dictionary = AI.squad_for("berserkers", "default", 1)
	_check(int(other.get("size", 0)) != int(a.get("size", 0)) \
			or other.get("members", []) != a.get("members", []),
			"otra semilla cambia la tirada (seed 1 = %d, seed 2 = %d)" % [
				int(other.get("size", 0)), int(a.get("size", 0))])
	# el tope global medido de escuadra no se pasa nunca
	var cap: int = AI.squad_size_cap()
	_check(cap > 0 and int(a.get("size", 0)) <= cap,
			"la escuadra respeta el tope medido (%d <= %d)" % [int(a.get("size", 0)), cap])


func _test_slots() -> void:
	print("\n-- slots de ataque (AIDirector.attack_slots) --")
	var consts: Dictionary = DMG.load_constants()
	var human: Dictionary = AI.attack_slots_breakdown("berserkers", "human", consts)
	_check(int(human.get("slots", 0)) >= 1, "humanoide: al menos 1 slot")
	_check(int(human.get("extra", -1)) == 0, "humanoide: sin slots extra de raza")
	var beast: Dictionary = AI.attack_slots_breakdown("berserkers", "beak_thing", consts)
	_check(int(beast.get("slots", 0)) > int(human.get("slots", 0)),
			"una bestia trae slots extra (beak_thing = %d)" % int(beast.get("slots", 0)))
	_check(int(beast.get("slots", 0)) == int(AI.attack_slots("berserkers", "beak_thing")),
			"attack_slots coincide con su desglose")
	_check(int(AI.attack_slots("berserkers", "leviathan", consts)) >= 4,
			"leviathan = 4 slots (medido)")


func _test_arena() -> void:
	print("\n-- arena: escuadra instanciada --")
	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	if arena.tl == null:
		_fail("la arena no arranco su tecnica")
		return
	var tech := DATA.by_id(DATA.load_all(), "Cut left")
	arena.selector = FixedSelector.new(tech)
	arena.p2_block = false
	arena.f2.skills["defence"] = 1.0     # 0 % de bloqueo
	arena.hit_index = 0

	# composicion identica a la del arbitro
	var expected: Dictionary = AI.squad_for(arena.P2_FACTION, arena.P2_ROLE, arena.P2_SEED)
	_check(String(arena.squad.get("template", "")) == String(expected.get("template", "")),
			"la arena pide la escuadra al arbitro (%s)" % arena.squad.get("template", ""))
	_check(arena.enemy_units.size() == mini(int(expected.get("size", 0)), arena.MAX_SQUAD),
			"instancia un luchador por miembro (%d)" % arena.enemy_units.size())
	_check(arena.enemy_units.size() > 1, "la escuadra tiene mas de un rival")
	var labels := {}
	for unit in arena.enemy_units:
		labels[String(unit.fighter.label)] = true
		_check(not unit.fighter.is_ko(), "%s empieza en pie" % unit.fighter.label)
	_check(labels.size() == arena.enemy_units.size(), "cada miembro tiene su Fighter")

	# slots: humanos 1 atacante a la vez
	var human_slots: int = AI.attack_slots(arena.P2_FACTION, "human", arena.consts)
	_check(arena.max_attackers == human_slots,
			"max_attackers = attack_slots de la raza (%d)" % arena.max_attackers)
	_check(arena.max_attackers < arena.enemy_units.size(),
			"hay escuadra esperando (slots %d < %d rivales)" % [
				arena.max_attackers, arena.enemy_units.size()])
	# los que esperan no estan delante
	var front := 0
	for i in arena.enemy_units.size():
		var pos: Vector3 = arena.enemy_units[i].visual.root.position
		if i == arena.target_index or pos.z < 0.0:
			front += 1
	_check(front <= arena.max_attackers + 1,
			"como mucho slots+1 rivales delante (%d)" % front)

	# con una raza de 3 slots vuelven a estar 3 delante
	arena.p2_race = "beak_thing"
	arena._build_enemy_squad(F.load_presets())
	_check(arena.max_attackers == AI.attack_slots(arena.P2_FACTION, "beak_thing"),
			"con beak_thing los slots suben a %d" % arena.max_attackers)
	_check(arena.max_attackers == 3, "beak_thing = 3 atacantes a la vez")
	var ahead := 0
	for i in arena.enemy_units.size():
		if arena.enemy_units[i].visual.root.position.z < 0.0:
			ahead += 1
	_check(ahead == arena.max_attackers - 1 or ahead == arena.max_attackers,
			"3 (o 2 mas el objetivo) colocados delante (%d)" % ahead)
	# vuelta a humanoide para el resto del test
	arena.p2_race = "human"
	arena._build_enemy_squad(F.load_presets())

	# HUD con escuadra y slots
	arena._refresh_hud()
	_check(arena.hud.text.contains("P2 %d/%d" % [
			arena.alive_enemies(), arena.enemy_units.size()]),
			"el HUD cuenta vivos/total (%s)" % arena.hud.text.split("\n")[0])
	_check(arena.hud.text.contains("slots %d" % arena.max_attackers),
			"el HUD dice los slots")
	_check(arena.hud.text.contains("esc:"), "el HUD lista la escuadra")
	_check(arena.hud.text.contains("P2 objetivo:"), "el HUD nombra el objetivo")

	# un golpe solo toca al objetivo
	var target = arena.f2
	var others := []
	for i in arena.enemy_units.size():
		if i != arena.target_index:
			others.append(arena.enemy_units[i].fighter)
	arena._new_attack()
	var hp_before: float = target.hp
	arena._on_impact(1)
	_check(target.hp < hp_before, "el objetivo recibe el golpe")
	var untouched := true
	for other in others:
		if absf(float(other.hp) - float(other.max_hp)) > TOL:
			untouched = false
	_check(untouched, "el resto de la escuadra queda intacto (%d rivales)" % others.size())
	_check(arena.alive_enemies() == arena.enemy_units.size(),
			"nadie cae con un solo golpe")

	# rotacion: cae el objetivo y entra el siguiente
	var fallen_label := String(target.label)
	target.take_hit({"total": 9999.0, "cut": 9999.0}, "head")
	_check(target.is_ko(), "el objetivo cae")
	var old_index: int = arena.target_index
	arena._check_ko()
	_check(arena.target_index != old_index, "entra otro rival (rotacion)")
	_check(arena.f2 != target, "el objetivo activo cambia de Fighter")
	_check(String(arena.status).contains("entra"),
			"el HUD avisa de la entrada (%s)" % arena.status)
	_check(arena.f2.label != fallen_label, "el nuevo objetivo no es el caido")
	_check(arena.alive_enemies() == arena.enemy_units.size() - 1,
			"queda un rival menos en pie (%d)" % arena.alive_enemies())
	_check(arena.tl == null, "la tecnica en curso se corta al cambiar de rival")
	_check(arena.ko_timer <= 0.0, "la ronda NO termina con la escuadra en pie")

	# y se puede seguir pegando al que entra
	arena.p2_block = false
	arena.f2.skills["defence"] = 1.0
	arena._new_attack()
	var hp2: float = arena.f2.hp
	arena._on_impact(1)
	_check(arena.f2.hp < hp2, "el nuevo objetivo recibe dano")

	# escuadra entera KO -> fin de ronda
	for unit in arena.enemy_units:
		if not unit.fighter.is_ko():
			unit.fighter.take_hit({"total": 9999.0}, "head")
	arena._check_ko()
	_check(arena.alive_enemies() == 0, "no queda nadie en pie")
	_check(arena.ko_timer > 0.0, "la ronda termina (temporizador de reinicio)")
	_check(String(arena.status).contains("escuadra P2 KO"),
			"el HUD lo dice (%s)" % arena.status)

	# reset: la escuadra entera vuelve
	arena._reset_round()
	_check(arena.alive_enemies() == arena.enemy_units.size(),
			"reset levanta toda la escuadra (%d)" % arena.alive_enemies())
	_check(arena.target_index == 0, "reset vuelve al primer rival")
	_check(arena.f2 == arena.enemy_units[0].fighter, "el objetivo es el #1")
	var full := true
	for unit in arena.enemy_units:
		if absf(float(unit.fighter.hp) - float(unit.fighter.max_hp)) > TOL:
			full = false
		if float(unit.visual.model.rotation_degrees.z) != 0.0:
			full = false
	_check(full, "reset deja la escuadra entera sana y de pie")

	# determinismo: una segunda arena trae la misma escuadra
	var arena2 = ARENA.instantiate()
	root.add_child(arena2)
	await process_frame
	_check(arena2.enemy_units.size() == arena.enemy_units.size(),
			"dos arenas -> misma escuadra (%d)" % arena2.enemy_units.size())
	_check(String(arena2.squad.get("template", "")) == String(arena.squad.get("template", "")),
			"dos arenas -> misma plantilla")


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
