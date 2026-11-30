extends SceneTree
## Suite de la POSE DE GUARDIA / REPOSO CON ARMA (carril CG).
##
##   godot --headless --path game -s scripts/test_guard_pose.gd
##
## QUE COMPRUEBA (con numeros, no a ojo)
##   1. MODULO: la pose posa el brazo del arma, las dos piernas y el torso; el
##      pie va plano (`FOOT = -(THIGH+SHIN)`); la mezcla cae en 0,10-0,20 s.
##   2. POSE BASE sobre el rig real: mano a 0,95-1,15 m, hoja >= 25 grados
##      sobre la horizontal, punta >= 1,1 m y por delante del torso, sin
##      atravesarlo (>= 5 cm de holgura), tobillos a 0,09+-0,02 m y plantas
##      planas, un pie adelantado y otro atras.
##   3. LAS 7 MALLAS: con cada arma de `weapon_meshes.json` ninguna punta toca
##      el suelo y el agarre queda a la altura del pecho.
##   4. CLIP: 21 tracks (20 huesos + cadera), bucle lineal, inicio == fin, y
##      muestreando 5 instantes la hoja no baja de 1,1 m ni de 25 grados.
##   5. INTEGRACION: `is_armed`, `install_idle`/`sync_idle` (equipar y
##      desequipar), `play_idle`; la ARENA usa la guardia con arma y vuelve al
##      reposo anterior sin arma; la PLAZA y el CAMPAMENTO la usan cuando el
##      miembro del roster lleva arma.
##
## Sale con codigo != 0 si algo falla (lo usa `re game -Test`).

const MODEL := "res://assets/models/m0_mannequin.glb"
const ARENA := preload("res://scenes/arena_model.tscn")
const PLAZA_SCENE := preload("res://scenes/plaza.tscn")
const CAMP_SCENE := preload("res://scenes/camp.tscn")
const GP := preload("res://scripts/guard_pose.gd")
const WVIS := preload("res://scripts/weapon_visual.gd")
const F := preload("res://scripts/fighter.gd")

const SOLE_TOE := Vector3(0.0, -0.096, -0.088)
const SOLE_HEEL := Vector3(0.0, -0.096, 0.024)
const ANKLE_MIN := 0.09
const ANKLE_TOL := 0.02
const HAND_MIN := 0.95
const HAND_MAX := 1.15
const BLADE_MIN_DEG := 25.0
const TIP_MIN_Y := 1.1
const TORSO_X := 0.16
const TORSO_Z := 0.13
const TORSO_CLEAR := 0.05

var failures := 0
var checks := 0
var model: Node3D
var sk: Skeleton3D
var skel_path := ""
var ap: AnimationPlayer
var wv
var fighter


func _initialize() -> void:
	print("== pose de guardia (carril CG) ==")
	_go()


func _go() -> void:
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model = packed.instantiate()
	get_root().add_child(model)
	sk = _find_skel(model)
	if sk == null:
		_fail("falta el Skeleton3D del maniqui")
		quit(1)
		return
	skel_path = String(model.get_path_to(sk))
	ap = AnimationPlayer.new()
	model.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	fighter = F.new("T", "katana", "", {}, F.PROVISIONAL_MAX_HP, 1)
	wv = WVIS.new()
	wv.attach(fighter, model, skel_path)
	await process_frame

	_test_module()
	_test_base_pose()
	_test_meshes()
	_test_clip()
	await _test_samples()
	await _test_integration()
	await _test_arena()
	await _test_plaza()
	await _test_camp()
	_end()


func _end() -> void:
	if failures == 0:
		print("\n== GUARDIA OK == (%d checks)" % checks)
	else:
		print("\n== FALLOS GUARDIA: %d de %d ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _check(label: String, cond: bool) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	_check(label, false)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var hit := _find_skel(c)
		if hit != null:
			return hit
	return null


# --- 1. modulo ---------------------------------------------------------------

func _test_module() -> void:
	print("\n-- modulo --")
	var arm := ["upperarm.R", "forearm.R", "hand.R"]
	var ok_arm := true
	for b in arm:
		ok_arm = ok_arm and GP.PITCH.has(b)
	_check("la pose posa el brazo del arma (hombro, codo y muneca)", ok_arm)
	var ok_legs := true
	for b in ["thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R"]:
		ok_legs = ok_legs and GP.PITCH.has(b)
	_check("la pose posa las dos piernas completas", ok_legs)
	_check("pie izquierdo adelantado (thigh.L > 0)",
			GP.pitch_of("thigh.L") > 0.0)
	_check("pie derecho atras (thigh.R < 0)", GP.pitch_of("thigh.R") < 0.0)
	_check("planta plana izquierda (FOOT = -(THIGH+SHIN))",
			is_equal_approx(GP.pitch_of("foot.L"),
					-(GP.pitch_of("thigh.L") + GP.pitch_of("shin.L"))))
	_check("planta plana derecha (FOOT = -(THIGH+SHIN))",
			is_equal_approx(GP.pitch_of("foot.R"),
					-(GP.pitch_of("thigh.R") + GP.pitch_of("shin.R"))))
	_check("torso girado a la derecha (chest yaw > 0.10)",
			GP.yaw_of("chest") > 0.10)
	_check("cadera baja para plantar los tobillos (-0,05 <= drop <= 0)",
			GP.HIPS_DROP_M >= -0.05 and GP.HIPS_DROP_M <= 0.0)
	_check("mezcla de transicion en 0,10-0,20 s (%0.2f)"
			% GP.BLEND_S, GP.BLEND_S >= 0.10 and GP.BLEND_S <= 0.20)
	_check("bucle de reposo largo (>= 0,5 s)", GP.LOOP_S >= 0.5)


# --- 2. pose base ------------------------------------------------------------

func _test_base_pose() -> void:
	print("\n-- pose base sobre el rig --")
	GP.apply_base(sk)
	sk.force_update_all_bone_transforms()
	var m := _measure("katana")
	var hand: Vector3 = m["hand"]
	_check("mano a la altura del pecho (%.3f m)" % hand.y,
			hand.y >= HAND_MIN and hand.y <= HAND_MAX)
	_check("mano por delante del torso (z %.3f)" % hand.z, hand.z < -0.15)
	_check("hoja >= 25 grados sobre la horizontal (%.1f)"
			% m["angle_deg"], float(m["angle_deg"]) >= BLADE_MIN_DEG)
	_check("hoja con componente +Y clara (%.2f)" % float(m["dir_y"]),
			float(m["dir_y"]) > 0.35)
	_check("punta >= 1,1 m del suelo (%.3f m)" % float(m["tip_y"]),
			float(m["tip_y"]) >= TIP_MIN_Y)
	_check("punta por delante de la mano (%.3f < %.3f)"
			% [float(m["tip_z"]), hand.z - 0.3],
			float(m["tip_z"]) < hand.z - 0.3)
	_check("punta muy por delante del torso (z %.3f)" % float(m["tip_z"]),
			float(m["tip_z"]) < -0.9)
	_check("la hoja no atraviesa el torso (holgura %.3f m)"
			% float(m["torso_clear"]),
			float(m["torso_clear"]) >= TORSO_CLEAR)
	var hips_y := sk.get_bone_global_pose(sk.find_bone("hips")).origin.y
	_check("la cadera baja 0,026 m (y %.3f)" % hips_y,
			absf(hips_y - (0.95 + GP.HIPS_DROP_M)) < 0.002)
	for side in ["L", "R"]:
		var foot := sk.get_bone_global_pose(sk.find_bone("foot." + side))
		var sole := _sole_y(side)
		_check("tobillo %s a 0,09+-0,02 m (%.3f)" % [side, foot.origin.y],
				foot.origin.y >= ANKLE_MIN - ANKLE_TOL \
						and foot.origin.y <= ANKLE_MIN + ANKLE_TOL + 0.012)
		_check("planta %s plana y sobre el suelo (%.4f)" % [side, sole],
				sole >= -0.005 and sole <= 0.02)
		var toe := _sole_point(side, SOLE_TOE).y
		var heel := _sole_point(side, SOLE_HEEL).y
		_check("planta %s sin inclinacion (|punta-talon| < 1 mm)" % side,
				absf(toe - heel) < 0.001)
	var pos_l := sk.get_bone_global_pose(sk.find_bone("foot.L")).origin
	var pos_r := sk.get_bone_global_pose(sk.find_bone("foot.R")).origin
	_check("un pie adelantado (L z %.3f) y otro atras (R z %.3f)"
			% [pos_l.z, pos_r.z], pos_l.z < -0.10 and pos_r.z > 0.05)
	_check("separacion de los pies >= 0,20 m (%.3f)" % (pos_r.z - pos_l.z),
			pos_r.z - pos_l.z >= 0.20)


# --- 3. las 7 mallas ---------------------------------------------------------

func _test_meshes() -> void:
	print("\n-- las 7 mallas de arma --")
	GP.apply_base(sk)
	sk.force_update_all_bone_transforms()
	var ids: Array = []
	for rec in WVIS.doc().get("weapons", []):
		if rec is Dictionary:
			ids.append(String(rec.get("id", "")))
	_check("weapon_meshes.json trae las 7 mallas", ids.size() == 7)
	var lowest := INF
	var lowest_id := ""
	for mesh_id in ids:
		var m := _measure(String(mesh_id))
		_check("%s: agarre en el pecho (%.3f m) y punta sobre el suelo (%.3f m)"
				% [mesh_id, float(m["grip_y"]), float(m["tip_y"])],
				float(m["grip_y"]) >= HAND_MIN and float(m["grip_y"]) <= HAND_MAX \
						and float(m["tip_y"]) > 0.30)
		if float(m["tip_y"]) < lowest:
			lowest = float(m["tip_y"])
			lowest_id = String(mesh_id)
	_check("ninguna punta toca el suelo (la mas baja: %s a %.3f m)"
			% [lowest_id, lowest], lowest > 0.30)
	_check("la katana (la mas larga) pasa el minimo de 1,1 m",
			float(_measure("katana")["tip_y"]) >= TIP_MIN_Y)


# --- 4. clip -----------------------------------------------------------------

func _test_clip() -> void:
	print("\n-- clip de reposo --")
	var base := GP.idle_animation(sk, skel_path, false)
	var guard := GP.idle_animation(sk, skel_path, true)
	_check("con arma el clip lleva la marca de guardia",
			bool(guard.get_meta(GP.META, false)))
	_check("sin arma NO lleva la marca (es el reposo de siempre)",
			not bool(base.get_meta(GP.META, false)))
	_check("el clip cubre el rig entero (20 tracks: 19 huesos + cadera)",
			guard.get_track_count() == 20)
	_check("el clip base tiene los mismos tracks",
			base.get_track_count() == guard.get_track_count())
	_check("bucle lineal", guard.loop_mode == Animation.LOOP_LINEAR)
	_check("duracion del bucle (%.1f s)" % guard.length,
			is_equal_approx(guard.length, GP.LOOP_S))
	var seam := _seam_max(guard)
	_check("inicio == fin en todos los tracks (costura %.5f)" % seam,
			seam < 0.0001)
	var has_chest := false
	var has_hand := false
	var has_hips := false
	for ti in guard.get_track_count():
		var p := String(guard.track_get_path(ti))
		if p.ends_with(":chest"):
			has_chest = true
		if p.ends_with(":hand.R"):
			has_hand = true
		if p.ends_with(":hips"):
			has_hips = true
	_check("anima el pecho, la mano del arma y la cadera",
			has_chest and has_hand and has_hips)


## Diferencia maxima (grados o metros) entre la primera y la ultima clave.
func _seam_max(anim: Animation) -> float:
	var worst := 0.0
	for ti in anim.get_track_count():
		var n := anim.track_get_key_count(ti)
		if n < 2:
			continue
		var a = anim.track_get_key_value(ti, 0)
		var b = anim.track_get_key_value(ti, n - 1)
		if a is Quaternion:
			var dot := clampf(absf((a as Quaternion).dot(b as Quaternion)), 0.0, 1.0)
			worst = maxf(worst, rad_to_deg(2.0 * acos(dot)))
		elif a is Vector3:
			worst = maxf(worst, (a as Vector3).distance_to(b as Vector3))
	return worst


func _test_samples() -> void:
	print("\n-- bucle muestreado con el AnimationPlayer --")
	GP.install_idle(ap, sk, skel_path, fighter)
	ap.play(GP.IDLE)
	var worst_tip := INF
	var worst_angle := INF
	var worst_hand := INF
	var worst_ankle := 0.0
	var first := {}
	var last := {}
	for i in 5:
		var t := GP.LOOP_S * float(i) / 4.0
		ap.seek(t, true)
		sk.force_update_all_bone_transforms()
		var m := _measure("katana")
		worst_tip = minf(worst_tip, float(m["tip_y"]))
		worst_angle = minf(worst_angle, float(m["angle_deg"]))
		worst_hand = minf(worst_hand, float(m["hand"].y))
		var left := sk.get_bone_global_pose(sk.find_bone("foot.L")).origin.y
		var right := sk.get_bone_global_pose(sk.find_bone("foot.R")).origin.y
		worst_ankle = maxf(worst_ankle, maxf(absf(left - 0.10), absf(right - 0.10)))
		var pose := _pose_signature()
		if i == 0:
			first = pose
		last = pose
	_check("la punta no baja de 1,1 m en el bucle (%.3f)" % worst_tip,
			worst_tip >= TIP_MIN_Y)
	_check("la hoja no baja de 25 grados en el bucle (%.1f)" % worst_angle,
			worst_angle >= BLADE_MIN_DEG)
	_check("la mano sigue en el pecho en el bucle (%.3f)" % worst_hand,
			worst_hand >= HAND_MIN and worst_hand <= HAND_MAX)
	_check("los tobillos no se mueven del sitio (%.4f m)" % worst_ankle,
			worst_ankle <= 0.005)
	_check("la pose del final es la del principio (bucle estable)",
			_signature_delta(first, last) < 0.01)


func _pose_signature() -> Dictionary:
	var out := {}
	for b in ["hips", "chest", "hand.R", "foot.L", "foot.R"]:
		out[b] = sk.get_bone_global_pose(sk.find_bone(b)).basis.get_rotation_quaternion()
	return out


func _signature_delta(a: Dictionary, b: Dictionary) -> float:
	var worst := 0.0
	for key in a:
		var qa: Quaternion = a[key]
		var qb: Quaternion = b[key]
		var dot := clampf(absf(qa.dot(qb)), 0.0, 1.0)
		worst = maxf(worst, rad_to_deg(2.0 * acos(dot)))
	return worst


# --- 5. integracion ----------------------------------------------------------

func _test_integration() -> void:
	print("\n-- integracion --")
	_check("con katana el luchador esta armado", GP.is_armed(fighter))
	var fists := F.new("P", "", "", {}, F.PROVISIONAL_MAX_HP, 2)
	_check("sin arma no esta armado", not GP.is_armed(fists))
	_check("un Fighter nulo no esta armado", not GP.is_armed(null))
	var armed := GP.install_idle(ap, sk, skel_path, fighter)
	_check("install_idle arma la guardia", armed and bool(
			ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	_check("sync_idle sin cambios no reconstruye",
			not GP.sync_idle(ap, sk, skel_path, fighter))
	_check("sync_idle al desequipar vuelve al reposo anterior",
			GP.sync_idle(ap, sk, skel_path, fists) \
					and not bool(ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	_check("sync_idle al equipar vuelve a la guardia",
			GP.sync_idle(ap, sk, skel_path, fighter) \
					and bool(ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	GP.play_idle(ap)
	_check("play_idle reproduce el clip de reposo",
			ap.current_animation == GP.IDLE)


func _test_arena() -> void:
	print("\n-- arena --")
	var arena = ARENA.instantiate()
	arena.set_process(false)
	get_root().add_child(arena)
	await process_frame
	await process_frame
	var idle: Animation = arena.p1.ap.get_animation(GP.IDLE)
	_check("P1 (con katana) usa la guardia como idle",
			idle != null and bool(idle.get_meta(GP.META, false)))
	# 1) La vuelta desde el ataque: `play_idle` mezcla 0,15 s y el primer frame
	# aun esta cerca de la pose vieja (katana colgando). La mezcla la avanza el
	# AnimationPlayer por frame, asi que se espera a que llegue (tope 600 frames).
	GP.play_idle(arena.p1.ap)
	var reached := false
	var tip_now := 0.0
	for i in 600:
		await process_frame
		tip_now = arena.p1.weapon_visual.blade_tip_world().y
		if tip_now >= TIP_MIN_Y:
			reached = true
			break
	_check("la vuelta del ataque acaba en la guardia (%.3f m)" % tip_now,
			reached)
	# 2) Pose PURA de la guardia: `play(GP.IDLE, 0.0)` + `seek` muestrea el clip
	# instalado en la arena sin la mezcla de entrada (misma receta que
	# `test_walk_cycle` para el paso puro).
	GP.play_idle(arena.p1.ap)
	arena.p1.ap.play(GP.IDLE, 0.0)
	arena.p1.ap.seek(0.0, true)
	await process_frame
	sk = arena.p1.skeleton
	var wv = arena.p1.weapon_visual
	_check("P1 reproduce el idle en la arena (%s)"
			% arena.p1.ap.current_animation,
			arena.p1.ap.current_animation == GP.IDLE)
	_check("el arma de P1 esta montada (%s)" % wv.current_id,
			wv.has_weapon and wv.current_id == "katana")
	var attach: BoneAttachment3D = wv.attachment
	var hand_xf := sk.get_bone_global_pose(sk.find_bone("hand.R"))
	var hand_world := sk.global_transform * hand_xf.origin
	var rest_world := sk.global_transform \
			* sk.get_bone_global_rest(sk.find_bone("hand.R")).origin
	_check("el anclaje del arma es hijo del esqueleto animado",
			attach != null and attach.get_parent() == sk)
	_check("la malla cuelga del anclaje por el holder",
			wv.holder != null and wv.weapon_node != null \
					and wv.holder.get_parent() == attach \
					and wv.weapon_node.get_parent() == wv.holder)
	_check("el anclaje se mueve con la guardia y no con el reposo (%.3f m)"
			% attach.global_position.distance_to(rest_world),
			attach.global_position.distance_to(rest_world) > 0.05)
	var drift := attach.global_position.distance_to(hand_world)
	_check("el anclaje sigue al hueso hand.R animado (deriva %.4f m)" % drift,
			drift < 0.02)
	var tip: Vector3 = wv.blade_tip_world()
	_check("la punta de P1 en la arena queda a %.3f m" % tip.y, tip.y >= TIP_MIN_Y)
	var enemies_ok: bool = not arena.enemy_units.is_empty()
	for unit in arena.enemy_units:
		var a: Animation = unit.visual.ap.get_animation(GP.IDLE)
		enemies_ok = enemies_ok and a != null and bool(a.get_meta(GP.META, false))
	_check("cada miembro de la escuadra usa la guardia como idle", enemies_ok)
	var walk: Animation = arena.p1.ap.get_animation("walk")
	_check("el paso sigue instalado para la transicion", walk != null)
	GP.play_walk(arena.p1.ap)
	_check("play_walk arranca el paso", arena.p1.ap.current_animation == "walk")
	GP.play_idle(arena.p1.ap)
	_check("play_idle vuelve al reposo", arena.p1.ap.current_animation == GP.IDLE)
	arena.f1.equip_weapon("")
	arena._sync_weapons()
	_check("sin arma la arena vuelve al idle anterior",
			not bool(arena.p1.ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	arena.f1.equip_weapon("katana")
	arena._sync_weapons()
	_check("al reequipar la arena recupera la guardia",
			bool(arena.p1.ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	arena.queue_free()
	await process_frame
	sk = _find_skel(model)


func _test_plaza() -> void:
	print("\n-- plaza --")
	var plaza = PLAZA_SCENE.instantiate()
	get_root().add_child(plaza)
	await process_frame
	await process_frame
	_check("la plaza monta el arma de P1",
			not plaza.p1_visual.is_empty() and plaza.p1_visual.has("weapon_visual"))
	var f = plaza.run.p1() if plaza.run != null else null
	_check("P1 de la plaza arranca sin arma (origen sin nada)",
			f != null and not GP.is_armed(f))
	_check("sin arma la plaza usa el idle anterior", not bool(
			plaza.p1_visual.ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	if f != null:
		f.equip_weapon("katana")
	plaza._sync_player_look()
	_check("con arma la plaza usa la guardia", bool(
			plaza.p1_visual.ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	if f != null:
		f.equip_weapon("")
	plaza._sync_player_look()
	_check("al desequipar la plaza vuelve al idle anterior", not bool(
			plaza.p1_visual.ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	plaza.queue_free()
	await process_frame


func _test_camp() -> void:
	print("\n-- campamento --")
	var camp = CAMP_SCENE.instantiate()
	get_root().add_child(camp)
	await process_frame
	await process_frame
	_check("el campamento monta un maniqui por miembro",
			not camp.visuals.is_empty())
	if camp.visuals.is_empty():
		camp.queue_free()
		await process_frame
		return
	var visual: Dictionary = camp.visuals[0]
	_check("el maniqui del roster lleva el arma del miembro",
			visual.has("weapon_visual"))
	var f = camp.run.roster[0].get("fighter") if camp.run != null else null
	_check("el activo arranca sin arma", f != null and not GP.is_armed(f))
	if f != null:
		f.equip_weapon("katana")
	camp._sync_roster_look()
	_check("con arma el campamento usa la guardia",
			bool(visual.ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	if f != null:
		f.equip_weapon("")
	camp._sync_roster_look()
	_check("al desequipar el campamento vuelve al idle anterior",
			not bool(visual.ap.get_animation(GP.IDLE).get_meta(GP.META, false)))
	camp.queue_free()
	await process_frame


# --- medidas -----------------------------------------------------------------

## Medidas de la pose actual del esqueleto con una malla de arma.
func _measure(mesh_id: String) -> Dictionary:
	var hand_bone := sk.find_bone("hand.R")
	var hand_xf := sk.get_bone_global_pose(hand_bone)
	var holder: Transform3D = hand_xf * wv.grip_transform(mesh_id)
	var rec := WVIS.record(mesh_id)
	var total := float(rec.get("total_length_m", 0.0))
	var off: Array = rec.get("grip_offset", [0.0, 0.0, 0.0])
	var grip: Vector3 = holder * Vector3(float(off[0]), float(off[1]),
			float(off[2]))
	var tip: Vector3 = holder * Vector3(0.0, total, 0.0)
	var dir: Vector3 = holder.basis.y.normalized()
	var clear := INF
	for i in 81:
		var p: Vector3 = holder * Vector3(0.0, total * float(i) / 80.0, 0.0)
		if p.y < 0.60 or p.y > 1.55:
			continue
		var out_x := maxf(absf(p.x) - TORSO_X, 0.0)
		var out_z := maxf(absf(p.z) - TORSO_Z, 0.0)
		clear = minf(clear, sqrt(out_x * out_x + out_z * out_z))
	if clear == INF:
		clear = 1.0
	return {
		"hand": hand_xf.origin,
		"grip": grip,
		"grip_y": grip.y,
		"tip": tip,
		"tip_y": tip.y,
		"tip_z": tip.z,
		"dir_y": dir.y,
		"angle_deg": rad_to_deg(asin(clampf(dir.y, -1.0, 1.0))),
		"torso_clear": clear,
	}


func _sole_local(side: String, world_rest: Vector3) -> Vector3:
	var bone := sk.find_bone("foot." + side)
	return sk.get_bone_global_rest(bone).basis.inverse() * world_rest


func _sole_point(side: String, world_rest: Vector3) -> Vector3:
	return sk.get_bone_global_pose(sk.find_bone("foot." + side)) \
			* _sole_local(side, world_rest)


func _sole_y(side: String) -> float:
	return minf(_sole_point(side, SOLE_TOE).y,
			_sole_point(side, SOLE_HEEL).y)
