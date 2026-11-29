extends SceneTree
## ACEPTACION por SOAK DETERMINISTA de la arena completa (`arena_model.tscn`).
##
##   godot --headless --path game -s scripts/test_soak_arena.gd
##
## Las 36 suites comprueban estados puntuales. Esta simula **90 s de juego** a
## paso fijo (1/60 s) con el nodo de la arena, la IA de la escuadra, el
## `AnimationPlayer` y el motor de dano REALES, y en CADA muestra verifica:
##
##   - vida total y por parte: `hp` en [0, max_hp], `sum(part_damage)` == max_hp
##     - hp (tolerancia 0.05), `part_hp(parte)` en [0, part_max(parte)];
##   - sangre y stun finitos y acotados (`stun` en [0, umbral KO de stun],
##     `blood` en [-10 x max, max]: el modelo deja sangrar por debajo de 0 y el
##     tope -10x es una guarda de desbocamiento, no un limite fisico);
##   - nada de NaN/INF en transforms de los nodos ni en las rotaciones de hueso
##     (pose local y global), muestreado a 10 Hz;
##   - `AnimationPlayer` sin pistas rotas (ruta o hueso inexistente), a 1 Hz;
##   - el combate PROGRESA: se lanzan tecnicas y hay dano aplicado.
##
## Una sola muestra que rompa un invariante hace fallar la suite. El paso es
## fijo y todas las semillas del juego (selector 777, luchadores 101/202+i,
## IA P2_SEED*31+i) son fijas: el recorrido es reproducible.
##
## El presupuesto de tiempo real del soak es < 30 s (medido ~2-6 s sin contar
## el primer `build()` del clip, que paga la cache fria del arranque).

const ARENA := preload("res://scenes/arena_model.tscn")
const F := preload("res://scripts/fighter.gd")
const TL := preload("res://scripts/attack_timeline.gd")

const SECONDS := 90.0
const DT := 1.0 / 60.0
const BUDGET_MS := 30000
const BONE_EVERY := 6        # 10 Hz: transforms y rotaciones de hueso
const TRACK_EVERY := 60      # 1 Hz: pistas de los AnimationPlayer

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== aceptacion: soak de la arena (90 s deterministicos) ==")
	_run()


func _run() -> void:
	var arena = ARENA.instantiate()
	# El soak avanza el reloj a mano (paso fijo) para que sea reproducible: el
	# motor no debe llamar tambien a `_process`.
	arena.set_process(false)
	root.add_child(arena)
	await process_frame
	_check(arena.f1 != null and arena.f2 != null, "la arena arranca con P1 y objetivo")
	_check(not arena.enemy_units.is_empty(),
			"la escuadra de P2 esta instanciada (%d)" % arena.enemy_units.size())
	_check(arena.tl != null, "P1 arranca una tecnica (%s)" % (
			String(arena.tl.tech.id) if arena.tl != null else "-"))

	var fighters: Array = [arena.f1]
	var visuals: Array = [arena.p1]
	for unit in arena.enemy_units:
		fighters.append(unit.fighter)
		visuals.append(unit.visual)
	_check(fighters.size() == visuals.size(),
			"cada luchador tiene su nodo visual (%d)" % fighters.size())

	# Puntos de partida de las invariantes de vida por parte.
	var part_max_sum := 0.0
	for part in F.PARTS:
		part_max_sum += float(arena.f1.part_max.get(part, 0.0))
	_check(absf(part_max_sum - float(arena.f1.max_hp)) < 0.01,
			"las fracciones de vida reparten max_hp (%.2f == %.2f)" % [
				part_max_sum, float(arena.f1.max_hp)])

	var steps := int(SECONDS / DT)
	var samples := 0
	var bad_hp := 0
	var bad_parts := 0
	var bad_blood := 0
	var bad_stun := 0
	var bad_nonfinite := 0
	var bad_bones := 0
	var bad_transforms := 0
	var bad_tracks := 0
	var attacks_thrown := 0
	var frames_with_damage := 0
	var kos := 0
	var rounds := 0
	var min_alive: int = int(arena.alive_enemies())
	var prev_alive: int = min_alive
	var initial_alive: int = min_alive
	var min_blood := INF
	var max_stun := 0.0
	var prev_damage := _total_part_damage(arena)
	var t0 := Time.get_ticks_msec()

	for step in steps:
		# El jugador pulsa atacar en cuanto el reloj esta libre (la condicion de
		# `_unhandled_input`), para que el soak no sea 90 s de idle.
		if arena.ko_timer <= 0.0 and arena.feint_timer <= 0.0 \
				and not arena.f1.is_staggered() and arena.p1_can_attack() \
				and (arena.tl == null or arena.tl.state in [
					TL.State.DONE, TL.State.CLASHED, TL.State.STAGGER]):
			arena._new_attack()
			attacks_thrown += 1

		arena._process(DT)
		samples += 1

		for f in fighters:
			var hp := float(f.hp)
			var max_hp := float(f.max_hp)
			if not is_finite(hp) or hp < -1e-6 or hp > max_hp + 1e-3:
				bad_hp += 1
			var damage_sum := 0.0
			for part in F.PARTS:
				var pd := float(f.part_damage.get(part, 0.0))
				var pm := float(f.part_max.get(part, 0.0))
				damage_sum += pd
				if not is_finite(pd) or pd < -1e-9 or pm <= 0.0:
					bad_parts += 1
				var ph := float(f.part_hp(part))
				if ph < -1e-6 or ph > pm + 1e-6:
					bad_parts += 1
			if absf(hp - clampf(max_hp - damage_sum, 0.0, max_hp)) > 0.05:
				bad_hp += 1

			var stun := float(f.stun)
			var ko_stun := float(f.ko_stun_threshold())
			if not is_finite(stun) or stun < -1e-6 or stun > ko_stun + 1e-6:
				bad_stun += 1
			max_stun = maxf(max_stun, stun)

			var blood := float(f.blood)
			var bmax := float(f.blood_max())
			if not is_finite(blood) or blood > bmax + 1e-3 or blood < -10.0 * bmax:
				bad_blood += 1
			min_blood = minf(min_blood, blood)

			if not is_finite(float(f.stagger_timer)) \
					or not is_finite(float(f.ko_buildup)) \
					or not is_finite(float(f.blood_loss_accum)) \
					or not is_finite(float(f.blood_ko_timer)):
				bad_nonfinite += 1

		if step % BONE_EVERY == 0:
			for v in visuals:
				var node: Node3D = v.root
				if not _finite_v3(node.position) or not _finite_v3(node.rotation) \
						or not _finite_basis(node.transform.basis):
					bad_transforms += 1
				var sk: Skeleton3D = v.skeleton
				if sk == null:
					bad_bones += 1
					continue
				for b in sk.get_bone_count():
					var pose := sk.get_bone_pose(b)
					var glob := sk.get_bone_global_pose(b)
					if not _finite_v3(pose.origin) or not _finite_basis(pose.basis) \
							or not _finite_v3(glob.origin) or not _finite_basis(glob.basis):
						bad_bones += 1

		if step % TRACK_EVERY == 0:
			bad_tracks += _broken_tracks(visuals)

		var total_damage := _total_part_damage(arena)
		if total_damage > prev_damage + 1e-9:
			frames_with_damage += 1
		prev_damage = total_damage

		var alive: int = int(arena.alive_enemies())
		if alive < prev_alive:
			kos += prev_alive - alive
		prev_alive = alive
		min_alive = mini(min_alive, alive)
		rounds = int(arena.loot_round)

	var elapsed_ms := Time.get_ticks_msec() - t0
	var damage_total := _total_part_damage(arena)
	print("\n  muestras: %d (%.0f s de juego a 1/60 s)" % [samples, SECONDS])
	print("  tiempo real: %d ms (presupuesto %d ms)" % [elapsed_ms, BUDGET_MS])
	print("  tecnicas lanzadas por P1: %d | frames con dano: %d | KO: %d | rondas: %d"
			% [attacks_thrown, frames_with_damage, kos, rounds])
	print("  vida restante P1: %.1f/%.1f | escuadra %d/%d | dano aplicado total %.1f"
			% [float(arena.f1.hp), float(arena.f1.max_hp), arena.alive_enemies(),
			initial_alive, damage_total])
	print("  sangre minima %.1f | stun maximo %.1f (umbral %.1f)"
			% [min_blood, max_stun, float(arena.f1.ko_stun_threshold())])

	_check(bad_hp == 0, "vida total en rango y consistente con las partes (%d rotas)" % bad_hp)
	_check(bad_parts == 0, "vida por parte en rango (%d rotas)" % bad_parts)
	_check(bad_blood == 0, "sangre finita y acotada (%d rotas)" % bad_blood)
	_check(bad_stun == 0, "stun finito y acotado (%d rotas)" % bad_stun)
	_check(bad_nonfinite == 0, "sin NaN/INF en el estado del luchador (%d)" % bad_nonfinite)
	_check(bad_bones == 0, "ningun hueso con transformada no finita (%d)" % bad_bones)
	_check(bad_transforms == 0, "transforms de nodo finitos (%d)" % bad_transforms)
	_check(bad_tracks == 0, "AnimationPlayer sin pistas rotas (%d)" % bad_tracks)
	_check(elapsed_ms < BUDGET_MS,
			"el soak cabe en %d ms (medido %d ms)" % [BUDGET_MS, elapsed_ms])
	_check(attacks_thrown > 0, "P1 lanzo tecnicas durante el soak (%d)" % attacks_thrown)
	_check(frames_with_damage > 0,
			"el combate progresa: hay dano aplicado (%d frames, %.1f total)" % [
				frames_with_damage, damage_total])
	_check(kos > 0,
			"el combate termina alguna vez: %d KO(s) en %d s" % [kos, int(SECONDS)])

	if failures == 0:
		print("\n== SOAK ARENA OK ==")
	else:
		print("\n== FALLOS SOAK ARENA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- invariantes auxiliares ------------------------------------------------

func _total_part_damage(arena) -> float:
	var total := 0.0
	for part in F.PARTS:
		total += float(arena.f1.part_damage.get(part, 0.0))
	for unit in arena.enemy_units:
		for part in F.PARTS:
			total += float(unit.fighter.part_damage.get(part, 0.0))
	return total


## Pistas de las animaciones instaladas que no resuelven a un nodo o a un hueso.
func _broken_tracks(visuals: Array) -> int:
	var broken := 0
	for v in visuals:
		var ap: AnimationPlayer = v.ap
		var sk: Skeleton3D = v.skeleton
		var model: Node3D = v.model
		if ap == null or sk == null:
			broken += 1
			continue
		var lib := ap.get_animation_library("")
		for anim_name in lib.get_animation_list():
			var anim: Animation = lib.get_animation(anim_name)
			if anim == null or anim.length <= 0.0:
				broken += 1
				continue
			for ti in anim.get_track_count():
				var path := String(anim.track_get_path(ti))
				var idx := path.rfind(":")
				if idx < 0:
					broken += 1
					continue
				var node_path := path.substr(0, idx)
				var bone := path.substr(idx + 1)
				if model.get_node_or_null(NodePath(node_path)) == null \
						or sk.find_bone(bone) < 0:
					broken += 1
	return broken


func _finite_v3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


func _finite_basis(b: Basis) -> bool:
	return _finite_v3(b.x) and _finite_v3(b.y) and _finite_v3(b.z)


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1
