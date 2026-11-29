extends SceneTree
## Test headless de la IA de la escuadra (carril AV): `game/scripts/enemy_ai.gd`
## y su conexion en `arena_model.gd`.
##
##   godot --headless --path game -s scripts/test_enemy_ai.gd
##
## QUE COMPRUEBA
##   1. decisiones por distancia: fuera de alcance -> `approach`, en alcance ->
##      `attack` con una tecnica valida para el arma;
##   2. cooldown: tras lanzar una tecnica vuelve `idle` hasta que pasa su
##      `playback_s` + margen;
##   3. bloqueo: el rival atacando + tirada de `block_chance`; con probabilidad 0
##      no bloquea nunca;
##   4. retirada: vida o sangre bajas -> `retreat`, con histeresis al recuperarse;
##   5. determinismo: dos IA con la misma semilla dan la misma secuencia;
##   6. la IA NO muta el `Fighter` (se compara `serialize_combat()`);
##   7. la arena: el objetivo se acerca y pega a P1 (vida de P1 baja), con su
##      `AttackTimeline` y su clip; los huecos de mas no atacan hasta que toca;
##   8. slots: humanoide 1 atacante, `beak_thing` 3;
##   9. humo de 240 frames: la escuadra pelea, el HUD lo cuenta y dos arenas con
##      la misma semilla acaban en el mismo estado (determinismo de punta a punta).

const EAI := preload("res://scripts/enemy_ai.gd")
const F := preload("res://scripts/fighter.gd")
const DMG := preload("res://scripts/damage.gd")
const DATA := preload("res://scripts/combat_data.gd")
const TL := preload("res://scripts/attack_timeline.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

const TOL := 1e-4
const DT := 1.0 / 60.0

var failures := 0
## Acciones que ha devuelto la IA en toda la suite (deben salir las cinco).
var seen := {}


func _initialize() -> void:
	print("== IA de la escuadra (EnemyAI) ==")
	await process_frame
	var consts: Dictionary = DMG.load_constants()
	var presets: Array = F.load_presets()
	_test_actions_by_distance(consts, presets)
	_test_cooldown(consts, presets)
	_test_block(consts, presets)
	_test_retreat(consts, presets)
	_test_determinism(consts, presets)
	_test_no_mutation(consts, presets)
	_test_actions_covered()
	await _test_arena_attacks(consts, presets)
	await _test_arena_slots(presets)
	await _test_arena_smoke()
	if failures == 0:
		print("\n== IA ENEMIGA OK ==")
	else:
		print("\n== FALLOS IA ENEMIGA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _mk(label: String, preset: String, weapon: String, seed_value: int,
		presets: Array):
	return F.new(label, weapon, "", F.preset_values(preset, presets),
			F.PROVISIONAL_MAX_HP, seed_value)


func _target(presets: Array):
	return _mk("P1", "ninja_40", "katana", 101, presets)


func _enemy(presets: Array):
	return _mk("P2", "retired_soldier", "katana", 202, presets)


func _record(decision: Dictionary) -> void:
	var action := String(decision.get("action", ""))
	seen[action] = int(seen.get(action, 0)) + 1


# --- 1. decisiones por distancia ---------------------------------------------
func _test_actions_by_distance(consts: Dictionary, presets: Array) -> void:
	print("\n-- decisiones por distancia --")
	_check(EAI.ACTIONS.size() == 5, "la IA declara 5 estados (%s)"
			% ", ".join(EAI.ACTIONS))
	var rival = _target(presets)
	var me = _enemy(presets)
	var ai = EAI.new(7, DATA.load_all())

	var far: Dictionary = ai.decide(me, rival, 5.0, consts)
	_record(far)
	_check(far.action == "approach", "a 5 m -> approach (%s)" % far.action)
	_check(String(far.reason).contains("alcance"),
			"la razon lo dice (%s)" % far.reason)
	_check(float(far.reach_m) > 0.9 and float(far.reach_m) < 1.3,
			"el alcance es el del arma (katana %.2f m)" % float(far.reach_m))
	_check(absf(float(far.reach_m) - DMG.reach_m(me.weapon, consts)) <= TOL,
			"reach_m = Damage.reach_m del arma")

	# justo dentro del margen: ya no se acerca
	var edge: float = DMG.reach_m(me.weapon, consts) + EAI.REACH_MARGIN_M
	var near: Dictionary = ai.decide(me, rival, edge - 0.01, consts)
	_record(near)
	_check(near.action == "attack", "dentro del alcance -> attack (%s)"
			% near.action)
	_check(not (near.tech as Dictionary).is_empty(),
			"trae una tecnica (%s)" % String((near.tech as Dictionary).get("id", "?")))
	var weapons: Array = (near.tech as Dictionary).get("weapons", [])
	_check(weapons.has("katanas"), "la tecnica vale para katanas (%s)"
			% ", ".join(weapons))
	_check(String(near.reason).contains(String(near.tech.id)),
			"la razon lleva la tecnica (%s)" % near.reason)
	_check(ai.cooldown(me) <= 0.0, "antes de lanzarla no hay cooldown")
	ai.attack_started(me, near.tech)
	_check(ai.cooldown(me) > 0.0, "attack_started abre cooldown (%.2fs)"
			% ai.cooldown(me))

	# aturdido / derribado / brazo inutilizado -> idle
	var stunned = _enemy(presets)
	stunned.stagger_timer = 0.4
	var d_stun: Dictionary = EAI.new(8).decide(stunned, rival, 0.8, consts)
	_record(d_stun)
	_check(d_stun.action == "idle", "aturdido -> idle (%s)" % d_stun.action)
	_check(String(d_stun.reason).contains("aturdido"),
			"la razon lo dice (%s)" % d_stun.reason)

	var downed = _enemy(presets)
	downed.part_damage["left_leg"] = downed.part_max["left_leg"]
	var d_down: Dictionary = EAI.new(9).decide(downed, rival, 0.8, consts)
	_record(d_down)
	_check(d_down.action == "idle", "piernas destruidas -> idle (%s)"
			% d_down.action)

	var armed = _enemy(presets)
	armed.part_damage["right_arm"] = armed.part_max["right_arm"]
	var d_arm: Dictionary = EAI.new(10).decide(armed, rival, 0.8, consts)
	_record(d_arm)
	_check(d_arm.action == "idle", "brazo que empuna destruido -> idle (%s)"
			% d_arm.action)
	_check(String(d_arm.reason).contains("brazo"),
			"la razon lo dice (%s)" % d_arm.reason)

	# sin objetivo no revienta
	var d_none: Dictionary = EAI.new(11).decide(null, rival, 0.8, consts)
	_record(d_none)
	_check(d_none.action == "idle", "sin unidad -> idle")
	# nunca devuelve una accion que no sea una de las cinco
	var ok_actions := true
	for d in [far, near, d_stun, d_down, d_arm, d_none]:
		if not EAI.ACTIONS.has(String(d.get("action", ""))):
			ok_actions = false
	_check(ok_actions, "todas las acciones salen de EnemyAI.ACTIONS")


# --- 2. cooldown --------------------------------------------------------------
func _test_cooldown(consts: Dictionary, presets: Array) -> void:
	print("\n-- cooldown tras atacar --")
	var rival = _target(presets)
	var me = _enemy(presets)
	var ai = EAI.new(21, DATA.load_all())
	var first: Dictionary = ai.decide(me, rival, 0.8, consts)
	_record(first)
	_check(first.action == "attack", "primer golpe disponible")
	ai.attack_started(me, first.tech)
	var playback := float(first.tech.get("playback_s", 0.0))
	var wait := playback + EAI.COOLDOWN_MARGIN_S
	_check(absf(ai.cooldown(me) - wait) <= TOL,
			"cooldown = playback %.2fs + margen %.2fs = %.2fs" % [
				playback, EAI.COOLDOWN_MARGIN_S, ai.cooldown(me)])
	var blocked: Dictionary = ai.decide(me, rival, 0.8, consts)
	_record(blocked)
	_check(blocked.action == "idle", "en cooldown -> idle (%s)" % blocked.action)
	_check(String(blocked.reason).contains("recuperando"),
			"la razon lo dice (%s)" % blocked.reason)
	ai.tick(wait * 0.5)
	_check(ai.cooldown(me) > 0.0, "a medio cooldown sigue esperando")
	ai.tick(wait * 0.5 + 0.01)
	_check(ai.cooldown(me) <= 0.0, "pasado el cooldown esta listo")
	var again: Dictionary = ai.decide(me, rival, 0.8, consts)
	_record(again)
	_check(again.action == "attack", "vuelve a atacar (%s)" % again.action)
	# dos tecnicas seguidas no son la misma tirada forzada: el selector pesa
	var techs := {}
	for i in 20:
		var ai2 = EAI.new(30 + i, DATA.load_all())
		var d: Dictionary = ai2.decide(me, rival, 0.8, consts)
		if not (d.tech as Dictionary).is_empty():
			techs[String(d.tech.id)] = true
	_check(techs.size() >= 2, "el selector reparte tecnicas (%d distintas)"
			% techs.size())


# --- 3. bloqueo ---------------------------------------------------------------
func _test_block(consts: Dictionary, presets: Array) -> void:
	print("\n-- bloqueo reactivo --")
	var rival = _target(presets)          # katana 50
	var me = _enemy(presets)              # defensa 25 -> ~32.5 %
	var expected: float = me.block_chance(rival.attack_skill_effective(), consts)
	_check(expected > 20.0 and expected < 50.0,
			"la tirada de bloqueo es la medida (~32 %%, %.1f %%)" % expected)
	var ai = EAI.new(41, DATA.load_all())
	var blocks := 0
	var rolls := 0
	for i in 12:
		var d: Dictionary = ai.decide(me, rival, 0.8, consts,
				{"target_attacking": true})
		if d.action == "block":
			blocks += 1
			_record(d)
			_check(absf(float(d.block_chance) - expected) <= TOL,
					"el bloqueo usa block_chance (%.1f %%)" % float(d.block_chance))
			_check(String(d.reason).contains("bloqueo"),
					"la razon lo dice (%s)" % d.reason)
			var repeat: Dictionary = ai.decide(me, rival, 0.8, consts,
					{"target_attacking": true})
			_check(repeat.action != "block",
					"una tirada por ventana, no una por frame (%s)" % repeat.action)
		rolls += 1
		ai.tick(EAI.BLOCK_HOLD_S)         # deja volver a tirar
	_check(blocks >= 1, "con ~32 %% sale algun bloqueo (%d de %d)" % [blocks, rolls])
	_check(ai.cooldown(me) <= 0.0, "bloquear no gasta cooldown de ataque")

	# sin rival atacando no se bloquea nunca
	var ai2 = EAI.new(42, DATA.load_all())
	var idle_blocks := 0
	for i in 12:
		var d: Dictionary = ai2.decide(me, rival, 0.8, consts)
		if d.action == "block":
			idle_blocks += 1
		ai2.tick(EAI.BLOCK_HOLD_S)
	_check(idle_blocks == 0, "sin ataque del rival no bloquea (%d)" % idle_blocks)

	# probabilidad 0 (defensa 1 contra skill 50) -> jamas bloquea
	var weak = _enemy(presets)
	weak.skills["defence"] = 1.0
	var ai3 = EAI.new(43, DATA.load_all())
	var zero_blocks := 0
	var zero_chance := 0.0
	for i in 60:
		var d: Dictionary = ai3.decide(weak, rival, 0.8, consts,
				{"target_attacking": true})
		zero_chance = maxf(zero_chance, float(d.block_chance))
		if d.action == "block":
			zero_blocks += 1
		ai3.tick(EAI.BLOCK_HOLD_S)
	_check(zero_blocks == 0, "con 0 %% no bloquea (%d)" % zero_blocks)
	_check(absf(zero_chance) <= TOL, "la probabilidad es 0 (%.1f)" % zero_chance)

	# fuera de alcance no bloquea: se acerca
	var d_far: Dictionary = EAI.new(44).decide(me, rival, 4.0, consts,
			{"target_attacking": true})
	_record(d_far)
	_check(d_far.action == "approach", "atacando pero lejos -> approach (%s)"
			% d_far.action)


# --- 4. retirada --------------------------------------------------------------
func _test_retreat(consts: Dictionary, presets: Array) -> void:
	print("\n-- retirada por vida/sangre --")
	var rival = _target(presets)
	var me = _enemy(presets)
	var ai = EAI.new(51, DATA.load_all())
	var fresh: Dictionary = ai.decide(me, rival, 0.8, consts)
	_check(fresh.action != "retreat", "sano no se retira (%s)" % fresh.action)

	me.hp = me.max_hp * 0.20
	var low_hp: Dictionary = ai.decide(me, rival, 0.8, consts)
	_record(low_hp)
	_check(low_hp.action == "retreat", "vida al 20 %% -> retreat (%s)"
			% low_hp.action)
	_check(String(low_hp.reason).contains("vida"),
			"la razon lo dice (%s)" % low_hp.reason)

	# se cura por encima del umbral de vuelta: deja de retirarse
	me.hp = me.max_hp * 0.90
	me.blood = me.blood_max()
	var back: Dictionary = ai.decide(me, rival, 0.8, consts)
	_record(back)
	_check(back.action != "retreat", "recuperado -> vuelve (%s)" % back.action)

	var bleeder = _enemy(presets)
	bleeder.blood = bleeder.blood_max() * 0.20
	var low_blood: Dictionary = EAI.new(52).decide(bleeder, rival, 0.8, consts)
	_record(low_blood)
	_check(low_blood.action == "retreat", "sangre al 20 %% -> retreat (%s)"
			% low_blood.action)
	_check(String(low_blood.reason).contains("sangre"),
			"la razon lo dice (%s)" % low_blood.reason)

	# por debajo de retirada pero sin pasar la histeresis sigue retirandose
	var band = _enemy(presets)
	band.hp = band.max_hp * 0.20
	var ai3 = EAI.new(53)
	ai3.decide(band, rival, 0.8, consts)
	band.hp = band.max_hp * 0.40      # 40 % < 45 % de vuelta
	var stay: Dictionary = ai3.decide(band, rival, 0.8, consts)
	_record(stay)
	_check(stay.action == "retreat", "en la banda (40 %%) sigue retirandose (%s)"
			% stay.action)


# --- 5. determinismo ----------------------------------------------------------
func _test_determinism(consts: Dictionary, presets: Array) -> void:
	print("\n-- determinismo con semilla --")
	var techs: Array = DATA.load_all()
	var a := EAI.new(777, techs)
	var b := EAI.new(777, techs)
	var ra = _target(presets)
	var rb = _target(presets)
	var ea = _enemy(presets)
	var eb = _enemy(presets)
	var distances := [5.0, 0.6, 0.8, 2.0, 1.3, 0.5, 3.0, 0.7, 0.9, 1.1,
			0.4, 6.0, 0.8, 0.8, 2.5, 0.6, 0.8, 0.3, 0.9, 1.0]
	var seq_a: Array = []
	var seq_b: Array = []
	for i in distances.size():
		var ctx := {"target_attacking": i % 3 == 0}
		var da: Dictionary = a.decide(ea, ra, float(distances[i]), consts, ctx)
		var db: Dictionary = b.decide(eb, rb, float(distances[i]), consts, ctx)
		seq_a.append([da.action, String(da.get("tech", {}).get("id", "")),
				da.reason])
		seq_b.append([db.action, String(db.get("tech", {}).get("id", "")),
				db.reason])
		_record(da)
		if da.action == "attack":
			a.attack_started(ea, da.tech)
			b.attack_started(eb, db.tech)
		a.tick(0.35)
		b.tick(0.35)
	_check(JSON.stringify(seq_a) == JSON.stringify(seq_b),
			"misma semilla -> misma secuencia de %d decisiones" % seq_a.size())
	if JSON.stringify(seq_a) != JSON.stringify(seq_b):
		print("    A: ", seq_a)
		print("    B: ", seq_b)
	var c := EAI.new(778, techs)
	var diff := 0
	for i in distances.size():
		var dc: Dictionary = c.decide(_enemy(presets), _target(presets),
				float(distances[i]), consts, {"target_attacking": i % 3 == 0})
		if String(dc.get("tech", {}).get("id", "")) != String(
				seq_a[i][1]):
			diff += 1
	_check(diff > 0, "otra semilla cambia alguna tecnica (%d)" % diff)


# --- 6. la IA no muta el Fighter ---------------------------------------------
func _test_no_mutation(consts: Dictionary, presets: Array) -> void:
	print("\n-- la IA solo lee el Fighter --")
	var rival = _target(presets)
	var me = _enemy(presets)
	var before := JSON.stringify(me.serialize_combat())
	var rival_before := JSON.stringify(rival.serialize_combat())
	var ai = EAI.new(61, DATA.load_all())
	for i in 30:
		var ctx := {"target_attacking": i % 2 == 0}
		ai.decide(me, rival, 0.5 + 0.1 * float(i % 5), consts, ctx)
		ai.tick(0.1)
	var after := JSON.stringify(me.serialize_combat())
	var rival_after := JSON.stringify(rival.serialize_combat())
	_check(before == after, "el estado de combate del enemigo no cambia")
	if before != after:
		print("    antes: ", before)
		print("    despues: ", after)
	_check(rival_before == rival_after, "el estado del rival tampoco cambia")
	_check(absf(me.last_block_chance) <= TOL and absf(rival.last_block_chance) <= TOL,
			"la tirada de bloqueo no escribe last_block_chance")


# --- 7. las cinco acciones aparecen ------------------------------------------
func _test_actions_covered() -> void:
	print("\n-- cobertura de estados --")
	for action in EAI.ACTIONS:
		_check(int(seen.get(action, 0)) > 0, "el estado '%s' se ejercio (%d veces)"
				% [action, int(seen.get(action, 0))])


# --- 8. la arena: el objetivo se acerca y pega -------------------------------
func _test_arena_attacks(consts: Dictionary, presets: Array) -> void:
	print("\n-- arena: el objetivo P2 ataca a P1 --")
	var arena = ARENA.instantiate()
	arena.set_process(false)
	root.add_child(arena)
	await process_frame
	if arena.enemy_units.is_empty() or arena.f1 == null:
		_fail("la arena no construyo la escuadra")
		return
	# el ataque automatico de P1 en el arranque no debe ensuciar la medida
	arena.tl = null
	arena.p1.ap.play("idle")
	var index: int = arena.target_index
	var unit: Dictionary = arena.enemy_units[index]
	_check(arena.is_attacker(index), "el objetivo ocupa un hueco de ataque")
	var hp_before: float = arena.f1.hp
	# a tiro: 0.7 m de P1 (alcance katana 1.05 + margen 0.35)
	unit.visual.root.position = Vector3(-0.2, 0, 0)
	var techs_seen := {}
	for i in 180:
		arena._process(DT)
		var etl = unit.get("tl")
		if etl != null:
			techs_seen[String(etl.tech.get("id", "?"))] = true
	_check(int(unit.get("attacks", 0)) >= 1,
			"la escuadra ataca (%d tecnicas en 3 s)" % int(unit.get("attacks", 0)))
	_check(unit.get("tl") != null, "tiene su propia linea de tiempo")
	_check(unit.get("anim") != null, "tiene su propio clip")
	_check(["sagital", "descendente", "lateral"].has(String(unit.get("clip_kind", ""))),
			"el clip es uno de los tres propios (%s)" % unit.get("clip_kind", "?"))
	_check(techs_seen.size() >= 1, "ataca con tecnicas de combat.json (%d distintas)"
			% techs_seen.size())
	_check(arena.f1.hp < hp_before, "P1 pierde vida (%.1f -> %.1f)" % [
			hp_before, arena.f1.hp])
	_check(not arena.f1.is_ko() and not arena.f1.is_dead(),
			"P1 sigue en pie tras 3 s")
	var decision: Dictionary = unit.get("decision", {})
	_check(EAI.ACTIONS.has(String(decision.get("action", ""))),
			"la decision del frame es un estado conocido (%s)" % decision.get("action", "?"))
	arena._refresh_hud()
	_check(arena.hud.text.contains("IA P2:"), "el HUD muestra la IA de la escuadra")
	_check(arena.hud.text.contains(arena.f1.hp_text()), "el HUD sigue mostrando a P1")

	# el bloqueo del objetivo se consume con el golpe de P1
	unit["block_intent"] = true
	unit["block_timer"] = 0.6
	arena.p2_block = false
	arena.f2.skills["defence"] = 25.0
	arena._new_attack()
	_check(not bool(unit.get("block_intent", false)),
			"la intencion de bloqueo se consume al golpear P1")
	_check(bool(arena.tl.blocked), "el golpe de P1 entra bloqueado por la IA")
	arena.queue_free()
	await process_frame


# --- 9. slots -----------------------------------------------------------------
func _test_arena_slots(presets: Array) -> void:
	print("\n-- arena: slots (solo atacan los que caben) --")
	var arena = ARENA.instantiate()
	arena.set_process(false)
	root.add_child(arena)
	await process_frame
	arena.tl = null
	arena.p1.ap.play("idle")
	arena.enemy_ai_enabled = true
	var size: int = arena.enemy_units.size()
	_check(size > 1, "la escuadra trae varios miembros (%d)" % size)
	# todos a tiro a proposito: aunque esten cerca, solo atacan los slots
	for i in size:
		arena.enemy_units[i].visual.root.position = Vector3(
				-0.3 + 0.25 * float(i), 0, 0.2 * float(i))
	for i in 150:
		arena._process(DT)
	var attackers := 0
	for unit in arena.enemy_units:
		if int(unit.get("attacks", 0)) > 0:
			attackers += 1
	_check(arena.max_attackers == 1, "humanoides: 1 slot (%d)" % arena.max_attackers)
	_check(attackers == 1, "solo ataca el que tiene hueco (%d de %d)" % [
			attackers, size])
	_check(arena.alive_enemies() == size, "nadie cae por la IA en 2.5 s")

	# con una raza de 3 slots atacan hasta 3 a la vez
	arena.p2_race = "beak_thing"
	arena._build_enemy_squad(presets)
	arena.tl = null
	arena.p1.ap.play("idle")
	size = arena.enemy_units.size()
	for i in size:
		arena.enemy_units[i].visual.root.position = Vector3(
				-0.3 + 0.25 * float(i), 0, 0.2 * float(i))
	for i in 150:
		arena._process(DT)
	attackers = 0
	for unit in arena.enemy_units:
		if int(unit.get("attacks", 0)) > 0:
			attackers += 1
	_check(arena.max_attackers == 3, "beak_thing: 3 slots (%d)" % arena.max_attackers)
	_check(attackers >= 2, "atacan varios a la vez (%d de %d)" % [attackers, size])
	_check(attackers <= 3, "nunca mas que slots (%d)" % attackers)
	# los que esperan se acercan al anillo de espera (x = P1 + 2.2 m)
	var waiting_ok := true
	var waiting := 0
	for unit in arena.enemy_units:
		if arena.is_attacker(int(unit.index)) or unit.fighter.is_ko():
			continue
		waiting += 1
		var pos: Vector3 = unit.visual.root.position
		if absf(pos.x - (arena.p1.root.position.x + 2.2)) > 0.35:
			waiting_ok = false
	_check(waiting == 0 or waiting_ok,
			"los %d que esperan se colocan en el anillo (x ~ %.1f)" % [
				waiting, arena.p1.root.position.x + 2.2])
	arena.queue_free()
	await process_frame


# --- 10. humo de 240 frames ---------------------------------------------------
func _test_arena_smoke() -> void:
	print("\n-- humo: 240 frames de escuadra peleando --")
	var arena = ARENA.instantiate()
	arena.set_process(false)
	root.add_child(arena)
	await process_frame
	_check(arena.enemy_ai_enabled, "la IA viene encendida")
	var hp0: float = arena.f1.hp
	for i in 240:
		arena._process(DT)
	_check(is_instance_valid(arena), "la arena sobrevive 240 frames")
	_check(arena.f1.hp < hp0, "la escuadra le hizo dano a P1 (%.1f -> %.1f)" % [
			hp0, arena.f1.hp])
	var attacked := 0
	for unit in arena.enemy_units:
		attacked += int(unit.get("attacks", 0))
	_check(attacked >= 1, "hubo %d ataques de la escuadra en 4 s" % attacked)
	_check(arena.alive_enemies() == arena.enemy_units.size(),
			"la escuadra no se autodestruye (%d en pie)" % arena.alive_enemies())
	arena._refresh_hud()
	_check(arena.hud.text.contains("IA P2:"), "el HUD anota la IA")

	# determinismo de punta a punta: otra arena acaba igual
	var arena2 = ARENA.instantiate()
	arena2.set_process(false)
	root.add_child(arena2)
	await process_frame
	for i in 240:
		arena2._process(DT)
	_check(absf(arena.f1.hp - arena2.f1.hp) <= TOL,
			"dos arenas -> misma vida de P1 (%.3f / %.3f)" % [
				arena.f1.hp, arena2.f1.hp])
	var attacked2 := 0
	for unit in arena2.enemy_units:
		attacked2 += int(unit.get("attacks", 0))
	_check(attacked == attacked2, "dos arenas -> mismos ataques (%d / %d)" % [
			attacked, attacked2])
	arena.queue_free()
	arena2.queue_free()
	await process_frame


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
