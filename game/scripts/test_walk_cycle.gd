extends SceneTree
## Suite del CICLO DE CAMINAR propio (carril BX): `game/scripts/test_walk_cycle.gd`.
##
##   godot --headless --path game -s scripts/test_walk_cycle.gd
##
## QUE COMPRUEBA (con numeros, no a ojo)
##   1. PERFILES: `walk` y `run` existen, comparten la logica y cambian las
##      constantes de diseno (zancada, apoyo, altura de paso, braceo).
##   2. CINEMATICA: la zancada manda (ciclo = 2 pasos); la amplitud del femur
##      sale de la zancada; la pierna de apoyo va recta y el pie libre sube.
##   3. TIEMPO: la fase avanza `velocidad / zancada`; un ciclo recorre `CYCLE_M`
##      (error <= 3 cm por paso); la cadencia anda/corre sale de la misma
##      formula.
##   4. POSE: bucle sin costura (pose(0) == pose(1), keyframes < 1 grado),
##      contrafase de brazos, bob simetrico de la cadera.
##   5. CLIP: 12 tracks, 41 claves, bucle lineal, NINGUN track de ESCALA (no
##      rompe el desmembramiento visual), primer y ultimo keyframe iguales.
##   6. ESQUELETO REAL a 60 Hz: apoyo, deriva del pie de apoyo en el mundo
##      (<= 3 cm, con el avance de la raiz), altura del pie libre (0.08-0.20 m),
##      sin penetracion, contrafase global, continuidad y bucle.
##   7. ARENA + `PlayerController`: al acercarse reproduce `walk` con la
##      cadencia velocidad/zancada; al pararse vuelve a `idle`; la fase se
##      congela; mezclas idle<->walk instaladas (sin pop).
##
## NO HAY volcado de caminar de Kenshi: esta suite mide el DISENO de
## `walk_cycle.gd` contra la geometria medida del rig. Ver `docs/m0-caminar.md`.

const MODEL := "res://assets/models/m0_mannequin.glb"
const ARENA := preload("res://scenes/arena_model.tscn")
const WC := preload("res://scripts/walk_cycle.gd")
const WALK := preload("res://scripts/walk_clip.gd")
const PC := preload("res://scripts/player_controller.gd")
const CS := preload("res://scripts/clip_selector.gd")

const DT := 1.0 / 60.0
const RATE := 60.0
const SAMPLES := 121              # 1 s de clip a 120 Hz (>= 60 Hz)
const CONTACT_Y := 0.11           # tobillo en contacto (igual que visual_audit)
const ANKLE_MIN_M := 0.09
const ANKLE_MAX_M := 0.115
const DRIFT_MAX_M := 0.03
const CLEAR_MIN_M := 0.08
const CLEAR_MAX_M := 0.20
const PENETRATION_MAX_M := 0.01
const SEAM_MAX_DEG := 1.0
const POP_MAX_DEG := 30.0
const TORSO_MAX_DEG := 15.0

## Puntos de la suela en el mundo con el pie en reposo (clip_fit.SOLE_*).
const SOLE_TOE := Vector3(0.0, -0.096, -0.088)
const SOLE_HEEL := Vector3(0.0, -0.096, 0.024)

var failures := 0
var checks := 0
var model: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var skel_path := ""


func _initialize() -> void:
	print("== ciclo de caminar (carril BX) ==")
	await process_frame
	_run()


func _run() -> void:
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model = packed.instantiate()
	get_root().add_child(model)
	sk = _find_skel(model)
	if sk == null:
		_fail("falta el Skeleton3D")
		quit(1)
		return
	skel_path = String(model.get_path_to(sk))
	ap = AnimationPlayer.new()
	model.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	_install(ap, "idle", CS.idle_animation(sk, skel_path))
	await process_frame

	_test_geometry()
	_test_profiles()
	_test_time()
	_test_pose()
	var walk := WC.build(sk, skel_path, "walk")
	var run := WC.build(sk, skel_path, "run")
	_test_clip("walk", walk)
	_test_clip("run", run)
	_test_compat(walk)
	await _test_skeleton("walk", walk)
	await _test_skeleton("run", run)
	await _test_transition(walk)
	await _test_arena()

	print("\n%d checks" % checks)
	if failures == 0:
		print("\n== CAMINAR OK ==")
	else:
		print("\n== FALLOS CAMINAR: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- 1. geometria ------------------------------------------------------------

func _test_geometry() -> void:
	print("\n-- geometria del rig y de la zancada --")
	_check(absf(WC.LEG_LEN_M - (WC.FEMUR_M + WC.SHIN_M)) < 1e-9,
			"pierna = femur + tibia (%.2f m)" % WC.LEG_LEN_M)
	var hips := sk.get_bone_global_rest(sk.find_bone("hips")).origin.y
	var ankle := sk.get_bone_global_rest(sk.find_bone("foot.L")).origin.y
	_check(absf(hips - WC.HIP_Y) < 0.001,
			"cadera del rig a %.3f m (constante %.3f)" % [hips, WC.HIP_Y])
	_check(absf(ankle - WC.ANKLE_Y) < 0.001,
			"tobillo del rig a %.3f m (constante %.3f)" % [ankle, WC.ANKLE_Y])
	for gait in WC.GAITS:
		var step := WC.step_m(gait)
		_check(absf(WC.cycle_m(gait) - 2.0 * step) < 1e-9,
				"%s: un ciclo son dos pasos (%.2f m)" % [gait, 2.0 * step])
		var expected := asin(WC.ground_travel_m(gait) * 0.5 / WC.LEG_LEN_M)
		_check(absf(WC.thigh_angle(gait) - expected) < 1e-9,
				"%s: apertura del femur = asin(apoyo/(2L)) (%.3f rad)"
				% [gait, expected])
	var travel := WC.ground_travel_m("walk")
	_check(absf(travel - WC.step_m("walk")) < 1e-9,
			"andar: el apoyo barre un paso entero (%.3f m)" % travel)
	var run_travel := WC.ground_travel_m("run")
	_check(run_travel < WC.step_m("run"),
			"correr: el apoyo barre menos que un paso (%.3f < %.2f m); el resto es vuelo"
			% [run_travel, WC.step_m("run")])
	var half := travel * 0.5
	var drop := WC.LEG_LEN_M - sqrt(WC.LEG_LEN_M * WC.LEG_LEN_M - half * half)
	_check(absf(WC.hips_base_y("walk") - (WC.HIP_Y - drop * 0.5)) < 1e-9,
			"base de la cadera = mitad de la caida del apoyo (%.4f m)"
			% WC.hips_base_y("walk"))
	_check(absf(WC.sole_clearance(0.25) - 0.004) < 1e-6,
			"en contacto la suela queda a 4 mm del suelo (no lo hunde)")
	_check(WC.in_stance(0.25, true) and WC.in_stance(0.25, false),
			"a 1/4 de ciclo las DOS piernas estan en apoyo (contacto)")
	_check(not WC.in_stance(0.0, true, "walk")
			and WC.in_stance(0.0, false, "walk"),
			"a fase 0 la izquierda vuela y la derecha apoya")
	_check(absf(WC.leg_offset(0.25, true) - WC.step_m("walk") * 0.5) < 1e-9
			and absf(WC.leg_offset(0.75, true) + WC.step_m("walk") * 0.5) < 1e-9,
			"el pie de apoyo va de +paso/2 a -paso/2")


# --- 2. perfiles -------------------------------------------------------------

func _test_profiles() -> void:
	print("\n-- dos cadencias con la misma logica --")
	_check(WC.GAITS.size() == 2 and WC.GAITS.has(WC.GAIT_WALK)
			and WC.GAITS.has(WC.GAIT_RUN), "hay perfil walk y run")
	_check(String(WC.profile("walk")["id"]) == "walk"
			and String(WC.profile("run")["id"]) == "run",
			"los perfiles se identifican por su id")
	_check(WC.step_m("run") > WC.step_m("walk"),
			"correr da un paso mas largo (%.2f > %.2f m)"
			% [WC.step_m("run"), WC.step_m("walk")])
	_check(float(WC.profile("run")["lift_m"]) > float(WC.profile("walk")["lift_m"]),
			"correr levanta mas el pie (%.2f > %.2f m)"
			% [WC.profile("run")["lift_m"], WC.profile("walk")["lift_m"]])
	_check(float(WC.profile("run")["arm_swing"]) > float(WC.profile("walk")["arm_swing"]),
			"correr bracea mas (%.2f > %.2f rad)"
			% [WC.profile("run")["arm_swing"], WC.profile("walk")["arm_swing"]])
	_check(float(WC.profile("run")["stance_frac"]) < float(WC.profile("walk")["stance_frac"]),
			"correr tiene fase de vuelo (apoyo %.0f%% < %.0f%%)"
			% [100.0 * float(WC.profile("run")["stance_frac"]),
			100.0 * float(WC.profile("walk")["stance_frac"])])
	_check(String(WC.profile_for_speed(1.6)["id"]) == "walk",
			"a 1.6 m/s se anda")
	_check(String(WC.profile_for_speed(3.6)["id"]) == "run",
			"a 3.6 m/s se corre")
	_check(String(WC.profile_for_speed(WC.RUN_THRESHOLD_MPS)["id"]) == "run",
			"el umbral %.1f m/s ya elige correr" % WC.RUN_THRESHOLD_MPS)
	var copy := WC.profile("walk")
	copy["step_m"] = 99.0
	_check(absf(WC.step_m("walk") - 0.70) < 1e-9,
			"profile() devuelve copia (mutarla no toca el perfil)")


# --- 3. tiempo y patinaje ----------------------------------------------------

func _test_time() -> void:
	print("\n-- fase, cadencia y distancia --")
	var speed := 1.6
	var cycle := WC.cycle_m("walk")
	_check(absf(WC.cycle_duration(speed, "walk") - cycle / speed) < 1e-9,
			"duracion del ciclo = zancada / velocidad (%.3f s)"
			% WC.cycle_duration(speed, "walk"))
	_check(absf(WC.cadence_hz(speed, "walk") - speed / cycle) < 1e-9,
			"cadencia = velocidad / zancada (%.3f ciclos/s)"
			% WC.cadence_hz(speed, "walk"))
	var adv := WC.phase_advance(speed, DT, "walk")
	_check(absf(adv - speed * DT / cycle) < 1e-12,
			"la fase avanza velocidad/zancada por frame (%.6f vueltas)" % adv)
	var distance := 0.0
	var phase := 0.0
	var steps := int(round(WC.cycle_duration(speed, "walk") / DT))
	for i in steps:
		distance += speed * DT
		phase = fposmod(phase + WC.phase_advance(speed, DT, "walk"), 1.0)
	_check(absf(distance - cycle) < 0.03,
			"un ciclo recorre la zancada (%.3f m, error %.1f cm)"
			% [distance, 100.0 * absf(distance - cycle)])
	_check(phase < 0.02 or phase > 0.98,
			"la fase vuelve al principio tras un ciclo (%.3f)" % phase)
	_check(WC.cycle_duration(0.0, "walk") == 0.0
			and WC.cadence_hz(0.0, "walk") == 0.0,
			"parado no hay ciclo ni cadencia")
	_check(WC.cycle_duration(3.2, "walk") < WC.cycle_duration(1.6, "walk"),
			"mas velocidad = ciclo mas corto (misma zancada)")
	var run_rate := WC.cadence_hz(3.6, "run")
	_check(absf(run_rate - 3.6 / WC.cycle_m("run")) < 1e-9,
			"correr usa la misma formula (%.2f ciclos/s)" % run_rate)
	_check(WC.cycle_duration(3.6, "run") < WC.cycle_duration(1.6, "walk"),
			"el ciclo de correr dura menos que el de andar")
	var ok := true
	for v in [0.5, 1.25, 2.0, 3.6]:
		var f := WC.phase_advance(v, 1.0, "walk")
		if absf(f - v / WC.cycle_m("walk")) > 1e-9:
			ok = false
	_check(ok, "la velocidad de fase es velocidad/zancada a cualquier velocidad")


# --- 4. pose -----------------------------------------------------------------

func _test_pose() -> void:
	print("\n-- pose de diseno y bucle --")
	var a := WC.pose_at(0.0)
	var b := WC.pose_at(1.0)
	var same := true
	for bone in a:
		if absf(float(a[bone]) - float(b[bone])) > 1e-9:
			same = false
	_check(same, "pose(0) == pose(1) (bucle sin salto)")
	_check(absf(WC.hips_bob(0.0) - WC.hips_bob(0.5)) < 1e-9
			and absf(WC.hips_bob(0.0) + WC.hips_bob(0.25)) < 1e-9,
			"bob de cadera simetrico (dos por ciclo)")
	_check(WC.hips_bob(0.0) > 0.0 and WC.hips_bob(0.25) < 0.0,
			"la cadera sube a mitad de apoyo y baja en el contacto")
	var quarter := WC.pose_at(0.25)
	_check(float(quarter[WC.BONE_THIGH_L]) > 0.0,
			"a 1/4 el muslo izq va delante")
	_check(float(quarter[WC.BONE_THIGH_R]) < 0.0,
			"el muslo der va detras (contrafase)")
	_check(float(quarter[WC.BONE_UPPERARM_L])
			* float(quarter[WC.BONE_THIGH_L]) < 0.0,
			"el brazo izq va opuesto a la pierna izq")
	_check(float(quarter[WC.BONE_UPPERARM_R])
			* float(quarter[WC.BONE_THIGH_R]) < 0.0,
			"el brazo der va opuesto a la pierna der")
	var knee := 0.0
	for i in 9:
		var p := 0.25 + 0.5 * float(i) / 8.0
		knee = maxf(knee, absf(float(WC.pose_at(p)[WC.BONE_SHIN_L])))
	_check(knee < 1e-9, "la rodilla de apoyo va recta en la pose de diseno")
	var base := WC.hips_base_y("walk")
	_check(absf(WC.hips_height(0.0, "walk") - WC.HIP_Y) < 1e-9,
			"a fase 0 la cadera esta a la altura de reposo (%.3f m)"
			% WC.hips_height(0.0, "walk"))
	_check(WC.hips_height(0.25, "walk") < base,
			"en el contacto la cadera baja (%.3f < %.3f m)"
			% [WC.hips_height(0.25, "walk"), base])
	_check(WC.foot_forward(0.25) - WC.foot_forward(0.75)
			- WC.step_m("walk") < 1e-9,
			"la zancada de la pose es un paso (%.3f m)"
			% (WC.foot_forward(0.25) - WC.foot_forward(0.75)))


# --- 5. clip construido ------------------------------------------------------

func _test_clip(gait: String, info: Dictionary) -> void:
	print("\n-- clip %s --" % gait)
	var anim: Animation = info.anim
	_check(int(info.tracks) == 12 and anim.get_track_count() == 12,
			"12 tracks (%d)" % anim.get_track_count())
	_check(anim.loop_mode == Animation.LOOP_LINEAR, "bucle lineal")
	_check(absf(anim.length - WC.LENGTH_S) < 1e-9,
			"duracion nominal de %.1f s" % WC.LENGTH_S)
	_check(int(info.keys) == WC.KEYS, "claves por ciclo (%d)" % int(info.keys))
	var scale_tracks := 0
	var rot_tracks := 0
	var pos_tracks := 0
	var bad_keys := 0
	var bad_path := 0
	var seam_deg := 0.0
	var seam_pos := 0.0
	for ti in anim.get_track_count():
		var type := anim.track_get_type(ti)
		if type == Animation.TYPE_SCALE_3D:
			scale_tracks += 1
		elif type == Animation.TYPE_ROTATION_3D:
			rot_tracks += 1
		elif type == Animation.TYPE_POSITION_3D:
			pos_tracks += 1
		if anim.track_get_key_count(ti) != WC.KEYS:
			bad_keys += 1
		if not String(anim.track_get_path(ti)).begins_with(skel_path + ":"):
			bad_path += 1
		if type == Animation.TYPE_ROTATION_3D:
			var qa: Quaternion = anim.track_get_key_value(ti, 0)
			var qb: Quaternion = anim.track_get_key_value(ti, WC.KEYS - 1)
			seam_deg = maxf(seam_deg, _q_angle_deg(qa, qb))
		elif type == Animation.TYPE_POSITION_3D:
			var pa: Vector3 = anim.track_get_key_value(ti, 0)
			var pb: Vector3 = anim.track_get_key_value(ti, WC.KEYS - 1)
			seam_pos = maxf(seam_pos, pa.distance_to(pb))
	_check(scale_tracks == 0,
			"sin TYPE_SCALE_3D (el desmembramiento no se rompe)")
	_check(rot_tracks == 11 and pos_tracks == 1,
			"11 rotaciones + 1 posicion de cadera (%d/%d)" % [rot_tracks, pos_tracks])
	_check(bad_keys == 0, "todas las claves por track (%d)" % WC.KEYS)
	_check(bad_path == 0, "todos los tracks apuntan al esqueleto")
	_check(seam_deg < SEAM_MAX_DEG,
			"primer y ultimo keyframe de rotacion a %.3f grados (< %.0f)"
			% [seam_deg, SEAM_MAX_DEG])
	_check(seam_pos < 0.001,
			"primer y ultimo keyframe de posicion a %.4f m" % seam_pos)
	var feet := 0
	for bone in [WC.BONE_FOOT_L, WC.BONE_FOOT_R]:
		for ti in anim.get_track_count():
			if String(anim.track_get_path(ti)).ends_with(":" + String(bone)):
				feet += 1
	_check(feet == 2, "los dos pies tienen track (pie plano apoyado)")
	_check(absf(float(info.cycle_m) - 2.0 * float(info.step_m)) < 1e-9
			and String(info.gait) == gait,
			"metadata coherente (%s, ciclo %.2f m)" % [gait, info.cycle_m])


# --- compatibilidad con walk_clip.gd (API del carril BR) ---------------------

func _test_compat(info_walk: Dictionary) -> void:
	print("\n-- compatibilidad con walk_clip.gd (arena / test_auto_combat) --")
	_check(absf(WALK.STEP_M - WC.step_m("walk")) < 1e-9
			and absf(WALK.CYCLE_M - WC.cycle_m("walk")) < 1e-9,
			"constantes de zancada del envoltorio (%.2f / %.2f m)"
			% [WALK.STEP_M, WALK.CYCLE_M])
	_check(int(WALK.KEYS) == WC.KEYS, "claves del envoltorio (%d)" % WALK.KEYS)
	_check(absf(WALK.thigh_angle() - WC.thigh_angle("walk")) < 1e-12,
			"thigh_angle() delega en walk_cycle")
	_check(absf(WALK.phase_advance(1.6, DT)
			- WC.phase_advance(1.6, DT, "walk")) < 1e-12,
			"phase_advance() delega en walk_cycle")
	var pa := WALK.pose_at(0.25)
	var pb := WC.pose_at(0.25, "walk")
	_check(absf(float(pa[WALK.BONE_THIGH_L]) - float(pb[WC.BONE_THIGH_L])) < 1e-12,
			"pose_at() delega en walk_cycle")
	_check(absf(WALK.hips_bob(0.25) - WC.hips_bob(0.25, "walk")) < 1e-12,
			"hips_bob() delega en walk_cycle")
	_check(absf(WALK.foot_forward(0.25) - WC.foot_forward(0.25, true, "walk")) < 1e-12,
			"foot_forward() delega en walk_cycle")
	var built := WALK.build(sk, skel_path)
	_check(int(built.tracks) == 12 and absf(float(built.cycle_m)
			- float(info_walk.cycle_m)) < 1e-9,
			"build() devuelve el mismo clip de andar (12 tracks)")


# --- 6. esqueleto real -------------------------------------------------------

func _test_skeleton(gait: String, info: Dictionary) -> void:
	print("\n-- %s sobre el esqueleto (%.0f Hz) --" % [gait, RATE])
	var anim: Animation = info.anim
	_install(ap, gait, anim)
	_reset_skeleton(sk)
	ap.play(gait, 0.0)      # sin mezcla: se muestrea el clip puro
	ap.pause()
	ap.seek(anim.length * 0.5, true)
	await process_frame
	ap.seek(0.0, true)
	await process_frame

	var profile: Dictionary = info.profile
	var stance := float(profile["stance_frac"])
	var cycle := WC.cycle_m(gait)
	var foot_bone := {"L": sk.find_bone("foot.L"), "R": sk.find_bone("foot.R")}
	var hand_l := sk.find_bone("hand.L")
	var hand_r := sk.find_bone("hand.R")
	var bones := _bone_list()
	var sole_local := {}
	for side in ["L", "R"]:
		var rest := sk.get_bone_global_rest(int(foot_bone[side])).basis
		sole_local[side] = {
			"toe": rest.inverse() * SOLE_TOE,
			"heel": rest.inverse() * SOLE_HEEL,
		}
	var heights := {"L": [], "R": []}
	var ankle_xz := {"L": [], "R": []}
	var sole := {"L": [], "R": []}
	var hand_z := {"L": [], "R": []}
	var feet_z := {"L": [], "R": []}
	var torso_deg := 0.0
	var q0 := {}
	var q1 := {}
	var prev_q := {}
	var pop := 0.0
	var pop_bone := ""
	var dt := anim.length / float(SAMPLES - 1)

	for i in SAMPLES:
		var t := anim.length * float(i) / float(SAMPLES - 1)
		ap.seek(t, true)
		await process_frame
		for side in ["L", "R"]:
			var fx := sk.get_bone_global_pose(int(foot_bone[side]))
			(heights[side] as Array).append(fx.origin.y)
			(ankle_xz[side] as Array).append(Vector2(fx.origin.x, fx.origin.z))
			var lo := 1e9
			for key in sole_local[side]:
				var p: Vector3 = fx * (sole_local[side][key] as Vector3)
				lo = minf(lo, p.y)
			(sole[side] as Array).append(lo)
			(feet_z[side] as Array).append(fx.origin.z)
		(hand_z["L"] as Array).append(
				sk.get_bone_global_pose(hand_l).origin.z)
		(hand_z["R"] as Array).append(
				sk.get_bone_global_pose(hand_r).origin.z)
		var hips_p := sk.get_bone_global_pose(sk.find_bone("hips")).origin
		var neck_p := sk.get_bone_global_pose(sk.find_bone("neck")).origin
		var torso_v := neck_p - hips_p
		torso_deg = maxf(torso_deg, rad_to_deg(
				acos(clampf(torso_v.normalized().y, -1.0, 1.0))))
		for bone in bones:
			var q: Quaternion = sk.get_bone_global_pose(int(bone)).basis \
					.get_rotation_quaternion()
			if i == 0:
				q0[bone] = q
			if i == SAMPLES - 1:
				q1[bone] = q
			if prev_q.has(bone):
				var delta := _q_angle_deg(prev_q[bone] as Quaternion, q)
				var per_frame := delta * (1.0 / RATE) / dt
				if per_frame > pop:
					pop = per_frame
					pop_bone = String(sk.get_bone_name(int(bone)))
			prev_q[bone] = q
	ap.stop()
	_reset_skeleton(sk)
	ap.play("idle")
	ap.seek(0.0, true)
	await process_frame

	# 6.1 apoyo: al menos un pie en contacto
	var support := 0
	for i in SAMPLES:
		if minf(float((heights["L"] as Array)[i]),
				float((heights["R"] as Array)[i])) <= CONTACT_Y:
			support += 1
	var support_frac := float(support) / float(SAMPLES)
	var min_support := 0.95 if gait == "walk" else 0.70
	_check(support_frac >= min_support,
			"apoyo: al menos un pie en el suelo el %.0f%% del ciclo (>= %.0f%%)"
			% [100.0 * support_frac, 100.0 * min_support])

	# 6.2 deriva del pie de apoyo EN EL MUNDO (raiz avanzando)
	for side in ["L", "R"]:
		var start := WC.STANCE_START_L if side == "L" else WC.STANCE_START_R
		var first := Vector2.ZERO
		var got := false
		var drift := 0.0
		var contact := 0
		for i in SAMPLES:
			var phase := fposmod(float(i) / float(SAMPLES - 1), 1.0)
			var h: float = float((heights[side] as Array)[i])
			if h <= CONTACT_Y:
				contact += 1
			var local := fposmod(phase - start, 1.0)
			if local <= stance + 1e-9:
				var p: Vector2 = (ankle_xz[side] as Array)[i] \
						- Vector2(0.0, cycle * local)
				if not got:
					first = p
					got = true
				drift = maxf(drift, first.distance_to(p))
		_check(contact > SAMPLES / 4,
				"%s: la mitad del ciclo esta en apoyo (%d muestras)"
				% [side, contact])
		_check(drift <= DRIFT_MAX_M,
				"%s: deriva del pie de apoyo %.1f cm (<= %.0f cm)"
				% [side, 100.0 * drift, 100.0 * DRIFT_MAX_M])

	# 6.3 altura del pie libre y penetracion
	var global_min := 1e9
	var global_max := -1e9
	for side in ["L", "R"]:
		var start := WC.STANCE_START_L if side == "L" else WC.STANCE_START_R
		var clear := -1e9
		for i in SAMPLES:
			var phase := fposmod(float(i) / float(SAMPLES - 1), 1.0)
			var local := fposmod(phase - start, 1.0)
			var sy: float = float((sole[side] as Array)[i])
			global_min = minf(global_min, sy)
			global_max = maxf(global_max, sy)
			if local > stance + 1e-9:
				clear = maxf(clear, sy)
		_check(clear >= CLEAR_MIN_M and clear <= CLEAR_MAX_M,
				"%s: pie libre a %.3f m del suelo (%.2f-%.2f)"
				% [side, clear, CLEAR_MIN_M, CLEAR_MAX_M])
	_check(global_min >= -PENETRATION_MAX_M,
			"ningun pie atraviesa el suelo (min %.4f m)" % global_min)
	_check(global_max <= 0.35, "ningun pie sube mas de 35 cm (%.3f)"
			% global_max)

	# 6.4 tobillo de apoyo a la altura del reposo
	var contact_min := 1e9
	var contact_max := -1e9
	for i in SAMPLES:
		for side in ["L", "R"]:
			var h: float = float((heights[side] as Array)[i])
			if h <= CONTACT_Y:
				contact_min = minf(contact_min, h)
				contact_max = maxf(contact_max, h)
	_check(contact_min >= ANKLE_MIN_M and contact_max <= ANKLE_MAX_M,
			"tobillo de apoyo entre %.3f y %.3f m" % [contact_min, contact_max])

	# 6.5 contrafase de brazos y piernas (global)
	var q_i := int(round(0.25 * float(SAMPLES - 1)))
	var q_j := int(round(0.75 * float(SAMPLES - 1)))
	_check(float((feet_z["L"] as Array)[q_i]) < float((feet_z["R"] as Array)[q_i]),
			"a 1/4 el pie izq esta delante del der")
	_check(float((hand_z["L"] as Array)[q_i]) > float((hand_z["R"] as Array)[q_i]),
			"a 1/4 la mano izq esta detras (contrafase)")
	_check(float((feet_z["L"] as Array)[q_j]) > float((feet_z["R"] as Array)[q_j]),
			"a 3/4 el pie izq esta detras")
	_check(float((hand_z["L"] as Array)[q_j]) < float((hand_z["R"] as Array)[q_j]),
			"a 3/4 la mano izq esta delante")
	var hand_range: Array = hand_z["L"]
	var range_z := float(hand_range.max()) - float(hand_range.min())
	var range_min := 0.12 if gait == "walk" else 0.30
	_check(range_z >= range_min,
			"braceo de %.2f m de recorrido (>= %.2f)"
			% [range_z, range_min])
	_check(torso_deg <= TORSO_MAX_DEG,
			"torso con balanceo minimo (%.1f grados <= %.0f)"
			% [torso_deg, TORSO_MAX_DEG])

	# 6.6 continuidad y bucle
	_check(pop <= POP_MAX_DEG,
			"sin pops: peor salto %.1f grados/frame en %s (<= %.0f)"
			% [pop, pop_bone, POP_MAX_DEG])
	var seam := 0.0
	var seam_bone := ""
	for bone in q0:
		var d := _q_angle_deg(q0[bone] as Quaternion, q1[bone] as Quaternion)
		if d > seam:
			seam = d
			seam_bone = String(sk.get_bone_name(int(bone)))
	_check(seam < SEAM_MAX_DEG,
			"bucle sobre el esqueleto: %.3f grados en %s (< %.0f)"
			% [seam, seam_bone, SEAM_MAX_DEG])


# --- 7. transicion idle <-> walk ---------------------------------------------

func _test_transition(walk: Dictionary) -> void:
	print("\n-- transicion idle <-> walk (sin pop) --")
	_check(absf(ap.get_blend_time("idle", "walk") - WC.BLEND_IN_S) < 1e-9,
			"mezcla idle->walk de %.2f s" % ap.get_blend_time("idle", "walk"))
	_check(absf(ap.get_blend_time("walk", "idle") - WC.BLEND_OUT_S) < 1e-9,
			"mezcla walk->idle de %.2f s" % ap.get_blend_time("walk", "idle"))
	var anim: Animation = walk.anim
	# medir el peor salto de rotacion por frame al arrancar el paso
	_reset_skeleton(sk)
	ap.stop()
	ap.play("idle")
	ap.seek(0.0, true)
	await process_frame
	await process_frame
	var blended := await _switch_pop(anim, true)
	_reset_skeleton(sk)
	ap.stop()
	ap.play("idle")
	ap.seek(0.0, true)
	await process_frame
	await process_frame
	var raw := await _switch_pop(anim, false)
	ap.set_blend_time("idle", "walk", WC.BLEND_IN_S)
	ap.set_blend_time("walk", "idle", WC.BLEND_OUT_S)
	_check(blended <= POP_MAX_DEG,
			"arrancar el paso con mezcla: %.1f grados/frame (<= %.0f)"
			% [blended, POP_MAX_DEG])
	_check(blended < raw * 0.75 or raw <= POP_MAX_DEG,
			"la mezcla suaviza el arranque (%.1f vs %.1f sin mezcla)"
			% [blended, raw])
	# parar: walk -> idle
	var stop_blended := await _stop_pop(anim, true)
	var stop_raw := await _stop_pop(anim, false)
	ap.set_blend_time("idle", "walk", WC.BLEND_IN_S)
	ap.set_blend_time("walk", "idle", WC.BLEND_OUT_S)
	_check(stop_blended <= POP_MAX_DEG,
			"parar el paso con mezcla: %.1f grados/frame (<= %.0f)"
			% [stop_blended, POP_MAX_DEG])
	_check(stop_blended < stop_raw * 0.75 or stop_raw <= POP_MAX_DEG,
			"la mezcla suaviza la parada (%.1f vs %.1f sin mezcla)"
			% [stop_blended, stop_raw])
	ap.stop()
	_reset_skeleton(sk)
	ap.play("idle")


## Peor salto por frame en los primeros 0.3 s de idle -> walk (el mismo
## `play`+`seek` que hace la arena, a fase 0.25, la mas separada del idle).
func _switch_pop(anim: Animation, with_blend: bool) -> float:
	if not with_blend:
		ap.set_blend_time("idle", "walk", 0.0)
		ap.set_blend_time("walk", "idle", 0.0)
	var prev := _pose_quats()
	var worst := 0.0
	ap.play("walk")
	for i in 18:
		ap.seek(anim.length * 0.25, true)
		await process_frame
		var cur := _pose_quats()
		for bone in cur:
			worst = maxf(worst, _q_angle_deg(prev[bone] as Quaternion,
					cur[bone] as Quaternion))
		prev = cur
	return worst


## Peor salto por frame al parar (walk a fase 0.25 -> idle), con o sin mezcla.
func _stop_pop(_anim: Animation, with_blend: bool) -> float:
	ap.stop()
	_reset_skeleton(sk)
	ap.play("walk")
	ap.seek(WC.LENGTH_S * 0.25, true)
	await process_frame
	await process_frame
	if not with_blend:
		ap.set_blend_time("walk", "idle", 0.0)
	var prev := _pose_quats()
	var worst := 0.0
	ap.play("idle")
	for i in 18:
		await process_frame
		var cur := _pose_quats()
		for bone in cur:
			worst = maxf(worst, _q_angle_deg(prev[bone] as Quaternion,
					cur[bone] as Quaternion))
		prev = cur
	return worst


# --- 8. arena + PlayerController ---------------------------------------------

func _test_arena() -> void:
	print("\n-- arena y PlayerController --")
	var arena = ARENA.instantiate()
	arena.set_process(false)
	get_root().add_child(arena)
	await process_frame
	arena.enemy_ai_enabled = false
	var p1 = arena.p1
	var pc = arena.player_ai
	_check(pc != null, "la arena monta el controlador de P1")
	_check(absf(arena.p1.ap.get_blend_time("idle", "walk") - WC.BLEND_IN_S) < 1e-9,
			"la arena tiene la mezcla idle->walk instalada")
	arena.p2.root.position = p1.root.position + Vector3(5.0, 0.0, 0.0)
	pc.set_order(PC.ORDER_ATTACK)
	pc.set_target(arena.f2, arena.p2.root)
	var factor := clampf(arena.f1.move_speed_factor(), 0.0, 1.0)
	var phase_before := float(arena.p1_walk_phase)
	for i in 60:
		arena._process(DT)
	var walked := 0
	for i in 20:
		arena._process(DT)
		if arena.p1_walking:
			walked += 1
	_check(pc.is_walking(), "el controlador pide andar al acercarse")
	_check(walked > 15, "P1 anda de verdad (%d frames)" % walked)
	_check(arena.p1.ap.current_animation == "walk",
			"la arena reproduce el clip de paso (%s)"
			% arena.p1.ap.current_animation)
	_check(absf(pc.walk_speed() - PC.APPROACH_SPEED_MPS * factor) < 1e-6,
			"velocidad de paso = la de acercamiento (%.2f m/s)" % pc.walk_speed())
	_check(absf(pc.walk_stride() - WC.cycle_m(WC.GAIT_WALK)) < 1e-9,
			"zancada = ciclo del perfil (%.2f m)" % pc.walk_stride())
	_check(absf(pc.walk_cadence_hz() - pc.walk_speed() / pc.walk_stride()) < 1e-9,
			"cadencia = velocidad/zancada (%.3f ciclos/s)" % pc.walk_cadence_hz())
	_check(pc.walk_phase_advance(DT) > 0.0,
			"la fase avanza cada frame (%.6f vueltas)" % pc.walk_phase_advance(DT))
	var phase_a := float(arena.p1_walk_phase)
	var frames := 30
	var phase_delta_ref := 0.0
	for i in frames:
		arena._process(DT)
		phase_delta_ref += pc.walk_phase_advance(DT)
	var phase_b := float(arena.p1_walk_phase)
	var measured := fposmod(phase_b - phase_a, 1.0)
	_check(absf(measured - phase_delta_ref) < 1e-6,
			"la arena avanza la fase lo mismo que el controlador (%.6f)"
			% measured)
	_check(absf(measured - pc.walk_cadence_hz() * DT * frames) < 1e-6,
			"la fase avanza a la cadencia medida (%.3f == %.3f)"
			% [measured, pc.walk_cadence_hz() * DT * frames])
	_check(phase_b >= 0.0 and phase_b < 1.0,
			"la fase se queda en [0, 1) (%.3f)" % phase_b)

	# parar: mantener posicion -> idle y fase congelada
	pc.set_order(PC.ORDER_HOLD)
	var stopped := false
	for i in 30:
		arena._process(DT)
		if not arena.p1_walking:
			stopped = true
			break
	_check(stopped, "al pararse deja de reproducir el paso")
	_check(not pc.is_walking(), "el controlador ya no pide andar")
	_check(pc.walk_speed() == 0.0 and pc.walk_cadence_hz() == 0.0,
			"velocidad y cadencia a cero al pararse")
	_check(arena.p1.ap.current_animation == "idle",
			"vuelve al idle (%s)" % arena.p1.ap.current_animation)
	var frozen := float(arena.p1_walk_phase)
	for i in 10:
		arena._process(DT)
	_check(absf(arena.p1_walk_phase - frozen) < 1e-12,
			"la fase del paso se congela al pararse (%.3f)" % frozen)
	# volver a andar: fase continua (no salta)
	pc.set_order(PC.ORDER_ATTACK)
	for i in 10:
		arena._process(DT)
	_check(arena.p1_walking, "vuelve a andar al reenganchar")
	_check(absf(fposmod(arena.p1_walk_phase - frozen, 1.0)) < 0.25,
			"la fase retoma desde donde estaba, sin saltar")
	arena.queue_free()
	await process_frame


# --- utilidades --------------------------------------------------------------

func _bone_list() -> Array:
	var out := []
	for i in sk.get_bone_count():
		out.append(i)
	return out


func _pose_quats() -> Dictionary:
	var out := {}
	for i in sk.get_bone_count():
		out[i] = sk.get_bone_global_pose(i).basis.get_rotation_quaternion()
	return out


func _reset_skeleton(skel: Skeleton3D) -> void:
	if skel == null:
		return
	for i in skel.get_bone_count():
		skel.set_bone_pose(i, skel.get_bone_rest(i))
		skel.set_bone_pose_scale(i, Vector3.ONE)


func _install(player: AnimationPlayer, anim_name: String, a: Animation) -> void:
	if not player.has_animation_library(""):
		player.add_animation_library("", AnimationLibrary.new())
	var lib := player.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, a)


## Angulo entre dos quaterniones, robusto para angulos pequenos (la formula con
## `angle_to` pierde precision en float32 cerca de 0: ruido de ~0.04 grados).
func _q_angle_deg(a: Quaternion, b: Quaternion) -> float:
	var d1 := (a - b).length()
	var d2 := (a + b).length()
	var d := minf(d1, d2)
	return rad_to_deg(2.0 * asin(clampf(d * 0.5, 0.0, 1.0)))


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skel(c)
		if s != null:
			return s
	return null


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
	failures += 1
	print("  [XX] %s" % label)
