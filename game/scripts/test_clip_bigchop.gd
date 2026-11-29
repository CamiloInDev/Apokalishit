extends SceneTree
## Test headless del CUARTO clip propio: el GOLPE PESADO POR ENCIMA DE LA
## CABEZA (`game/scripts/clip_bigchop.gd`).
##
##   godot --headless --path game -s scripts/test_clip_bigchop.gd
##
## NO esta en `scripts/game.ps1` (lo posee otro carril y el clip se prueba
## standalone, igual que `test_clip_downward.gd`). El selector lo cablea el
## coordinador; aqui solo se comprueba el clip y su diferencia con el
## descendente.
##
## Que comprueba:
##   1. TRACKS: 13 (los 12 del descendente + la clavicula) + el de posicion de
##      la cadera; cada path apunta a un hueso real; el value es `rest * R` con
##      el yaw del hombro, del torso y de la clavicula; la cadera lleva y y z.
##   2. POSES: 6 marcas. El reposo es la guardia; la carga sube el arma por
##      detras; el amago la deja SOBRE LA CABEZA con el torso ARQUEADO ATRAS y
##      la cadera atras y abajo; el impacto la clava adelante-abajo (cae >= 0.7
##      m) con el torso adelante; el asentamiento se queda abajo medio clip; la
##      recuperacion vuelve a la guardia.
##   3. ARCO: arco vertical (>= 0.70 m), recorrido > 2.6 m, hoja por encima de
##      la cabeza (> 2.30 m) y una mano que NO cruza el eje al golpear: el
##      hachazo es sagital, no un barrido.
##   4. SUELO: tobillos a <= 5 cm de su altura de reposo y pies sin deslizar,
##      aunque la cadera se va 7 cm atras en el amago y 5 adelante en el golpe.
##   5. RETIMING: 6 marcas (pico en 0.55 x hesitate, amago en el hesitate,
##      impacto en `impact_s`, asentamiento a mitad de la recuperacion y final
##      en `playback_s`), duracion = playback, claves monotonas, recuperacion
##      > 50 % del clip, el control uniforme del A/B lleva las mismas poses y
##      las 44 tecnicas del CSV se retimean sin romper el clip.
##   6. DISTINTO DEL DESCENDENTE: 13 vs 12 tracks, 6 vs 5 poses, el torso va
##      al contrario en el amago, la cadera baja mas y avanza, y las manos de
##      los dos clips para la MISMA tecnica (`heavy downcut v2`) difieren.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CB := preload("res://scripts/clip_bigchop.gd")
const CD := preload("res://scripts/clip_downward.gd")
const BP := preload("res://scripts/bone_pose.gd")
const DATA := preload("res://scripts/combat_data.gd")
const CM := preload("res://scripts/clip_measure.gd")

const TOL := 0.02
const REST := 0
const CHARGE := 1
const COAST := 2
const STRUCK := 3
const SETTLE := 4
const END := 5

const DOWN_MIN := 0.70        # arco vertical de la mano (m)
const PATH_MIN := 2.60        # recorrido de la mano (m)
const BLADE_UP := 2.30        # punta de la hoja en el amago (m)
const DROP_MIN := 0.65        # caida de la mano entre amago e impacto (m)
const ANKLE_TOL := 0.05       # "pies plantados": 5 cm
const FOOT_SLIDE := 0.04      # deriva horizontal del pie (m)
const TOE_MAX := 0.07         # punta del pie sobre el suelo
const DIFF_HAND := 0.25       # diferencia minima de mano con el descendente (m)
const DIFF_HAND_HIT := 0.20   # idem en el impacto (los dos remates acaban bajos)
const DIFF_TORSO := 20.0      # diferencia minima de torso (grados)
const DIFF_TIP := 0.40        # diferencia minima de la punta de la hoja (m)

var failures := 0
var model_root: Node3D
var sk: Skeleton3D
var katana: MeshInstance3D
var ap: AnimationPlayer
var skel_path := ""
var upper := -1
var fore := -1
var hand := -1
var hips := -1
var chest := -1
var clav := -1
var rest_pose: Dictionary

## Datos guardados por pose para no repetir busquedas: indice -> Dictionary.
var poses := {}


func _initialize() -> void:
	print("== clip golpe pesado (bigchopv2) M0 ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	katana = _find_katana(model_root)
	if sk == null or katana == null:
		_fail("faltan Skeleton3D o katana")
		quit(1)
		return
	upper = sk.find_bone(CB.BONE_SHOULDER)
	fore = sk.find_bone(CB.BONE_ELBOW)
	hand = sk.find_bone(CB.BONE_WRIST)
	hips = sk.find_bone(CB.BONE_HIPS)
	chest = sk.find_bone("chest")
	clav = sk.find_bone(CB.BONE_CLAVICLE)
	skel_path = String(model_root.get_path_to(sk))
	rest_pose = CM.rest_positions(sk)
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	_run()


func _run() -> void:
	await process_frame
	await _test_tracks()
	await _test_poses()
	await _test_arc()
	await _test_ground()
	await _test_retime()
	await _test_distinct()
	await process_frame
	if failures == 0:
		print("\n== CLIP GOLPE PESADO OK ==")
	else:
		print("\n== FALLOS CLIP GOLPE PESADO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tracks() -> void:
	print("\n-- tracks --")
	var src := CB.source_animation(sk, skel_path)
	_check(src.get_track_count() == 13,
			"13 tracks (12 del descendente + clavicula): %d"
			% src.get_track_count())
	var paths: Array[String] = []
	for ti in src.get_track_count():
		paths.append(String(src.track_get_path(ti)))
	for pair in [[CB.BONE_CLAVICLE, "clavicula"],
			[CB.BONE_SHOULDER, "hombro"], [CB.BONE_ELBOW, "antebrazo"],
			[CB.BONE_WRIST, "muneca"], ["spine", "spine"], ["chest", "pecho"],
			["thigh.R", "muslo derecho"], ["shin.L", "pantorrilla izquierda"],
			["foot.R", "pie derecho"], [CB.BONE_HIPS, "cadera"]]:
		_check(paths.has("%s:%s" % [skel_path, pair[0]]),
				"track de %s apunta al hueso real" % pair[1])
	_check(src.length > 0.99 and src.length < 1.01,
			"clip de origen de 1 s (%.3f)" % src.length)

	# el value de la clave incluye el rest: `rest * R` y no `R` suelto
	var ti := _track_of(src, CB.BONE_SHOULDER)
	var q: Quaternion = src.track_get_key_value(ti, COAST)
	var expected := BP.local_basis(sk, upper, float(CB.SHOULDER[COAST]),
			float(CB.SHOULDER_YAW[COAST])).get_rotation_quaternion()
	_check(q.is_equal_approx(expected),
			"clave del hombro == BonePose.local_basis (rest * R)")
	var rest_q := sk.get_bone_rest(upper).basis.get_rotation_quaternion()
	_check(absf(q.angle_to(rest_q) - expected.angle_to(rest_q)) < 1e-4,
			"la clave no es el angulo suelto: desvio contra el rest %.3f rad"
			% q.angle_to(rest_q))
	# el yaw del hombro suma de verdad
	var sin_yaw := BP.local_basis(sk, upper, float(CB.SHOULDER[COAST]), 0.0) \
			.get_rotation_quaternion()
	_check(q.angle_to(sin_yaw) > 0.10,
			"el yaw del hombro cambia la clave %.0f grados"
			% rad_to_deg(q.angle_to(sin_yaw)))

	# la clavicula lleva yaw (si no, no hace nada: solo giraria sobre su eje)
	var tc := _track_of(src, CB.BONE_CLAVICLE)
	var qcl: Quaternion = src.track_get_key_value(tc, STRUCK)
	var exp_cl := BP.local_basis(sk, clav, 0.0,
			float(CB.CLAVICLE_YAW[STRUCK])).get_rotation_quaternion()
	_check(qcl.is_equal_approx(exp_cl), "clave de la clavicula incluye su yaw")
	_check(qcl.angle_to(Quaternion.IDENTITY) > 0.05,
			"la clavicula gira %.0f grados al cruzar"
			% rad_to_deg(qcl.angle_to(Quaternion.IDENTITY)))

	# hueso con yaw (pecho): la clave combina pitch y yaw, no solo pitch
	var tch := _track_of(src, "chest")
	var qc: Quaternion = src.track_get_key_value(tch, COAST)
	var expected_c := BP.local_basis(sk, chest, float(CB.CHEST[COAST]),
			float(CB.CHEST_YAW[COAST])).get_rotation_quaternion()
	_check(qc.is_equal_approx(expected_c),
			"clave del pecho incluye el yaw (giro del torso)")

	# track de cadera: POSICION LOCAL (rest + desplazamiento), con y y z
	var ht := _hips_track(src)
	_check(ht >= 0, "el track de la cadera es de tipo POSITION_3D")
	var rest0 := BP.local_position(sk, hips, CB.source_hips_drop(0))
	if ht >= 0:
		var p0: Vector3 = src.track_get_key_value(ht, 0)
		var pc: Vector3 = src.track_get_key_value(ht, COAST)
		var pi: Vector3 = src.track_get_key_value(ht, STRUCK)
		_check(p0.distance_to(rest0) < 1e-5,
				"clave de cadera en reposo = rest local + pose 0 (%s)" % p0)
		_check(absf((pi.y - p0.y)
				- (float(CB.HIPS_OFFSET[STRUCK].y) - float(CB.HIPS_OFFSET[0].y)))
				< 1e-4,
				"en el impacto la cadera baja %.3f m" % (pi.y - p0.y))
		_check(pi.z < pc.z - 0.02,
				"la cadera AVANZA del amago al impacto (z %.3f -> %.3f)"
				% [pc.z, pi.z])

	var idle := CB.rest_animation(sk, skel_path)
	_check(idle.get_track_count() == 13,
			"el clip de reposo lleva los mismos 13 tracks (%d)"
			% idle.get_track_count())
	_check(_hips_track(idle) >= 0, "el reposo tambien lleva el track de cadera")
	var same_paths := true
	for ti2 in src.get_track_count():
		if not _has_path(idle, String(src.track_get_path(ti2))):
			same_paths = false
	_check(same_paths, "reposo y clip animan exactamente los mismos huesos")
	var hid := _hips_track(idle)
	if hid >= 0:
		var h0: Vector3 = idle.track_get_key_value(hid, 0)
		var h1: Vector3 = idle.track_get_key_value(hid, 1)
		_check(h0.distance_to(h1) < 1e-6,
				"el reposo no mueve la cadera (es una guardia fija)")
		_check(absf(h0.y - rest0.y) < 1e-6,
				"el reposo se queda en la guardia (y=%.3f)" % h0.y)


func _test_poses() -> void:
	print("\n-- poses (choreografia del hachazo) --")
	var src := CB.source_animation(sk, skel_path)
	_install("src", src)
	ap.play("src")
	ap.pause()

	for i in CB.SRC_MARKS.size():
		await _seek(float(CB.SRC_MARKS[i]))
		poses[i] = _snapshot()

	var rest: Dictionary = poses[REST]
	var carga: Dictionary = poses[CHARGE]
	var amago: Dictionary = poses[COAST]
	var hit: Dictionary = poses[STRUCK]
	var settle: Dictionary = poses[SETTLE]
	for i in CB.SRC_MARKS.size():
		var p: Dictionary = poses[i]
		print("  %-13s mano (%+.2f,%+.2f,%+.2f) alto %.2f adel %+.2f | punta (%.2f,%.2f) | hombro %.0f | codo %.0f | torso %+.0f | rodilla %.0f | cadera y %+.2f z %+.2f"
				% [CB.POSE_NAMES[i], p.hand_rel_hips.x, p.hand_rel_hips.y,
				p.hand_rel_hips.z, p.hand_height_m, p.hand_forward_m,
				p.tip.y, p.tip.z, p.shoulder_swing_deg, p.elbow,
				p.torso_pitch_deg, p.knee_R_deg,
				p.hips_world.y - rest.hips_world.y,
				p.hips_world.z - rest.hips_world.z])

	# ---- reposo ----
	_check(rest.hand_rel_hips.y < rest.shoulder.y - rest.hips_world.y - 0.2,
			"reposo: la mano cuelga (dy=%+.2f)"
			% (rest.hand.y - rest.shoulder.y))
	_check(rest.hand_rel_hips.x < 0.0,
			"reposo: la mano esta en el lado derecho (x=%+.2f)"
			% rest.hand_rel_hips.x)
	_check(absf(rest.torso_yaw_deg) < 5.0,
			"reposo: torso de frente (yaw=%+.1f)" % rest.torso_yaw_deg)
	_check(rest.knee_R_deg < -45.0 and rest.knee_R_deg > -70.0,
			"reposo: guardia con la rodilla a %.0f grados" % rest.knee_R_deg)

	# ---- carga: el arma sube por detras ----
	_check(carga.hand.y > rest.hand.y + 0.35,
			"carga: la mano sube %.2f m" % (carga.hand.y - rest.hand.y))
	_check(carga.tip.y > 1.60,
			"carga: la hoja ya apunta arriba (punta y=%.2f)" % carga.tip.y)

	# ---- amago: manos sobre la cabeza, torso arqueado ATRAS ----
	_check(amago.hand.y > carga.hand.y,
			"amago: la mano sigue subiendo (%.2f -> %.2f)"
			% [carga.hand.y, amago.hand.y])
	_check(amago.hand_rel_hips.y > 0.70,
			"amago: la mano %.2f m sobre la cadera" % amago.hand_rel_hips.y)
	_check(amago.tip.y > BLADE_UP,
			"amago: la hoja por encima de la cabeza (punta y=%.2f)" % amago.tip.y)
	_check(amago.tip.y > rest.tip.y + 1.80,
			"amago: la hoja sube %.2f m sobre el reposo" % (amago.tip.y - rest.tip.y))
	_check(amago.torso_pitch_deg > 2.0,
			"amago: el torso se ARQUEA ATRAS (%+.1f grados; referencia +6.1)"
			% amago.torso_pitch_deg)
	_check(amago.torso_pitch_deg > rest.torso_pitch_deg + 10.0,
			"amago: el torso va %.1f grados mas atras que en la guardia"
			% (amago.torso_pitch_deg - rest.torso_pitch_deg))
	_check(amago.elbow > 40.0 and amago.elbow < 150.0,
			"amago: el codo queda a %.0f grados (hachazo de dos manos)" % amago.elbow)
	_check(amago.knee_R_deg < -80.0,
			"amago: la rodilla baja a %.0f grados (referencia -48 en el golpe)"
			% amago.knee_R_deg)
	_check(amago.shoulder_swing_deg > 90.0,
			"amago: el humero pasa de la horizontal (%.0f grados de swing; la referencia 130 porque su bind cuelga 21.7 adelante y el nuestro recto)"
			% amago.shoulder_swing_deg)

	# ---- impacto: la hoja cae y se clava adelante-abajo ----
	_check(hit.hand.y < amago.hand.y - DROP_MIN,
			"impacto: la mano CAE %.2f m desde el amago"
			% (amago.hand.y - hit.hand.y))
	_check(hit.hand_rel_hips.y < 0.05,
			"impacto: la mano queda a la altura de la cadera (y=%+.2f)"
			% hit.hand_rel_hips.y)
	_check(hit.hand_forward_m > 0.15,
			"impacto: la mano va adelante (%.2f m delante de la cadera)"
			% hit.hand_forward_m)
	_check(hit.hand_rel_hips.x < 0.15,
			"impacto: la mano NO cruza el eje (x=%+.2f): el hachazo es sagital"
			% hit.hand_rel_hips.x)
	_check(hit.tip.z < -0.75,
			"impacto: la hoja barre ADELANTE (punta z=%+.2f)" % hit.tip.z)
	_check(hit.tip.y < 0.45,
			"impacto: la hoja queda abajo (punta y=%.2f)" % hit.tip.y)
	_check(hit.tip.y < amago.tip.y - 1.90,
			"impacto: la hoja baja %.2f m desde el amago"
			% (amago.tip.y - hit.tip.y))
	_check(hit.elbow > 150.0,
			"impacto: el codo se estira a %.0f grados (referencia casi recto)"
			% hit.elbow)
	_check(hit.torso_pitch_deg < -20.0,
			"impacto: el torso cae ADELANTE (%+.1f grados; referencia -22.2)"
			% hit.torso_pitch_deg)
	_check(hit.torso_pitch_deg < amago.torso_pitch_deg - 25.0,
			"el torso latiga %.0f grados del amago al impacto"
			% (amago.torso_pitch_deg - hit.torso_pitch_deg))
	_check(hit.knee_R_deg < -90.0,
			"impacto: la rodilla se hunde a %.0f grados" % hit.knee_R_deg)
	_check(hit.shoulder_swing_deg < 60.0,
			"impacto: el humero ha bajado a %.0f grados de su rest (referencia 13)"
			% hit.shoulder_swing_deg)

	# ---- asentamiento: sigue abajo (la recuperacion es lenta) ----
	_check(settle.hand_rel_hips.y < 0.20,
			"asentamiento: la mano sigue abajo (y=%+.2f)"
			% settle.hand_rel_hips.y)
	_check(settle.torso_pitch_deg < -15.0,
			"asentamiento: el torso sigue adelante (%+.1f)" % settle.torso_pitch_deg)
	_check(settle.hips_world.y < rest.hips_world.y - 0.10,
			"asentamiento: la cadera sigue baja (%.2f m)"
			% (rest.hips_world.y - settle.hips_world.y))

	# ---- coherencia con el setter de referencia (BonePose) ----
	for index in [COAST, STRUCK]:
		ap.stop()
		_pose_with_bonepose(index)
		await process_frame
		var ref := _snapshot()
		var pose: Dictionary = poses[index]
		_check(ref.hand.distance_to(pose.hand) < TOL,
				"BonePose y las claves coinciden en la mano (%s, d=%.3f)"
				% [CB.POSE_NAMES[index], ref.hand.distance_to(pose.hand)])
		_check(ref.chest.distance_to(pose.chest) < TOL,
				"BonePose y las claves coinciden en el pecho (%s, d=%.3f)"
				% [CB.POSE_NAMES[index], ref.chest.distance_to(pose.chest)])
		_check(ref.hips.distance_to(pose.hips) < TOL,
				"BonePose y las claves coinciden en la cadera (%s, d=%.3f)"
				% [CB.POSE_NAMES[index], ref.hips.distance_to(pose.hips)])
		_check(ref.tip.distance_to(pose.tip) < TOL,
				"BonePose y las claves coinciden en la punta (%s, d=%.3f)"
				% [CB.POSE_NAMES[index], ref.tip.distance_to(pose.tip)])
		_reset_all()

	# ---- rigidez del brazo ----
	var r_rest: float = (rest.hand as Vector3).distance_to(rest.shoulder)
	var r_hit: float = (hit.hand as Vector3).distance_to(hit.shoulder)
	var amago_reach: float = (amago.hand as Vector3).distance_to(amago.shoulder)
	_check(absf(float(hit.seg_upper) - float(rest.seg_upper)) < 0.005,
			"el humero conserva su longitud (%.3f m)" % float(hit.seg_upper))
	_check(absf(float(hit.seg_fore) - float(rest.seg_fore)) < 0.005,
			"el antebrazo conserva su longitud (%.3f m)" % float(hit.seg_fore))
	_check(r_hit <= r_rest + 0.02,
			"la mano no se sale del brazo (%.3f <= %.3f m)" % [r_hit, r_rest])
	_check(amago_reach > r_rest - 0.15,
			"en el amago el brazo esta casi extendido (%.3f vs %.3f m)"
			% [amago_reach, r_rest])


func _test_arc() -> void:
	print("\n-- arco vertical --")
	var src := CB.source_animation(sk, skel_path)
	_install("arc", src)
	ap.play("arc")
	ap.pause()
	var n := 48
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var min_z := INF
	var max_z := -INF
	var path := 0.0
	var prev := Vector3.ZERO
	var peak_y := -INF
	var peak_frac := 0.0
	var max_speed := 0.0
	var speed_frac := 0.0
	var tip_max := -INF
	var tip_near_body := INF
	var dt := src.length / float(n)
	for i in n + 1:
		await _seek(src.length * float(i) / float(n))
		var rel: Vector3 = _hand_rel_hips()
		if i > 0:
			var d := rel.distance_to(prev)
			path += d
			if d / dt > max_speed:
				max_speed = d / dt
				speed_frac = float(i) / float(n)
		prev = rel
		if rel.y > peak_y:
			peak_y = rel.y
			peak_frac = float(i) / float(n)
		var tip := _tip()
		tip_max = maxf(tip_max, tip.y)
		tip_near_body = minf(tip_near_body, tip.distance_to(_bone_pos("chest")))
		min_x = minf(min_x, rel.x)
		max_x = maxf(max_x, rel.x)
		min_y = minf(min_y, rel.y)
		max_y = maxf(max_y, rel.y)
		min_z = minf(min_z, rel.z)
		max_z = maxf(max_z, rel.z)
	var down := max_y - min_y
	var lateral := max_x - min_x
	print("  y %+.2f..%+.2f (arco %.2f m) | x %+.2f..%+.2f (lateral %.2f m)"
			% [min_y, max_y, down, min_x, max_x, lateral])
	print("  z %+.2f..%+.2f (avance %.2f m) | recorrido %.2f m"
			% [min_z, max_z, min_z - max_z, path])
	print("  pico y %+.2f al %.0f %% | vel max %.2f m/s al %.0f %%"
			% [peak_y, peak_frac * 100.0, max_speed, speed_frac * 100.0])
	print("  punta de la hoja mas alta: %.2f m | distancia minima al pecho %.2f m"
			% [tip_max, tip_near_body])
	_check(min_y < 0.10, "la mano baja hasta la cadera (y min=%+.2f)" % min_y)
	_check(max_y > 0.70, "la mano sube por encima de la cabeza (y max=%+.2f)" % max_y)
	_check(down > DOWN_MIN,
			"arco vertical %.2f m (> %.2f; referencia 0.81)" % [down, DOWN_MIN])
	_check(min_z < -0.20,
			"la mano llega adelante al golpear (z min=%+.2f)" % min_z)
	_check(max_z > 0.10,
			"la mano pasa por detras en la carga (z max=%+.2f)" % max_z)
	_check(path > PATH_MIN, "recorrido de la mano %.2f m (> %.2f)" % [path, PATH_MIN])
	_check(speed_frac > peak_frac,
			"la velocidad maxima (%.0f %%) llega DESPUES del pico (%.0f %%)"
			% [speed_frac * 100.0, peak_frac * 100.0])
	_check(tip_max > BLADE_UP,
			"la hoja pasa por encima de la cabeza (y max=%.2f)" % tip_max)
	_check(lateral < 0.60,
			"el arco no barre de lado (lateral %.2f m < 0.60)" % lateral)
	_check(tip_near_body > 0.35,
			"la hoja no atraviesa el cuerpo (distancia minima al pecho %.2f m)"
			% tip_near_body)


func _test_ground() -> void:
	print("\n-- cadera y pies plantados --")
	var src := CB.source_animation(sk, skel_path)
	_install("ground", src)
	ap.play("ground")
	ap.pause()
	await _seek(0.0)
	var ankle_r := _bone_pos("foot.R").y
	var ankle_l := _bone_pos("foot.L").y
	var foot_r0 := _bone_pos("foot.R")
	var foot_l0 := _bone_pos("foot.L")
	var hips0 := _bone_pos("hips")
	var worst_ankle := 0.0
	var worst_toe := 0.0
	var worst_slide := 0.0
	var worst_hips_h := 0.0
	var max_hips_fwd := 0.0
	var max_hips_back := 0.0
	for i in 25:
		await _seek(src.length * float(i) / 24.0)
		worst_ankle = maxf(worst_ankle, absf(_bone_pos("foot.R").y - ankle_r))
		worst_ankle = maxf(worst_ankle, absf(_bone_pos("foot.L").y - ankle_l))
		worst_toe = maxf(worst_toe, maxf(_toe_y("foot.R"), _toe_y("foot.L")))
		worst_slide = maxf(worst_slide, Vector2(
				_bone_pos("foot.R").x - foot_r0.x, _bone_pos("foot.R").z - foot_r0.z).length())
		worst_slide = maxf(worst_slide, Vector2(
				_bone_pos("foot.L").x - foot_l0.x, _bone_pos("foot.L").z - foot_l0.z).length())
		var hp := _bone_pos("hips")
		worst_hips_h = maxf(worst_hips_h,
				Vector2(hp.x - hips0.x, hp.z - hips0.z).length())
		max_hips_fwd = maxf(max_hips_fwd, hips0.z - hp.z)
		max_hips_back = maxf(max_hips_back, hp.z - hips0.z)
	print("  tobillos %.3f m | punta %.3f | deriva pie %.3f | cadera horiz %.3f (adel %+.2f atras %+.2f)"
			% [worst_ankle, worst_toe, worst_slide, worst_hips_h,
			max_hips_fwd, max_hips_back])
	_check(worst_ankle < ANKLE_TOL,
			"tobillos a < %.0f cm de su altura de reposo (peor %.3f m)"
			% [ANKLE_TOL * 100.0, worst_ankle])
	_check(worst_toe < TOE_MAX,
			"ninguna punta se hunde ni se despega (peor y=%.3f)" % worst_toe)
	_check(worst_toe > -0.02,
			"la punta no se hunde en el suelo (peor y=%.3f)" % worst_toe)
	_check(worst_slide < FOOT_SLIDE,
			"los pies no deslizan aunque la cadera se mueva (peor %.3f m)"
			% worst_slide)
	_check(max_hips_fwd > 0.03,
			"la cadera AVANZA %.3f m en el golpe (paso de peso)" % max_hips_fwd)
	_check(max_hips_back > 0.03,
			"la cadera va %.3f m ATRAS en el amago" % max_hips_back)


func _test_retime() -> void:
	print("\n-- retiming --")
	var base: Array = DATA.load_all()
	var heavy := DATA.by_id(base, "heavy downcut v2")
	_check(String(heavy.get("animation", "")) == "bigchopv2",
			"heavy downcut v2 se anima con bigchopv2")
	var clip := CB.build(sk, skel_path, heavy)
	_check(bool(clip.valid), "el retimer de bigchopv2 es valido")
	var anim: Animation = clip.anim
	_check(absf(anim.length - float(clip.duration)) < 0.002,
			"duracion == playback medido (%.3f vs %.3f)"
			% [anim.length, clip.duration])
	_check(anim.get_track_count() == 13, "el retimeado conserva los 13 tracks")
	var rtm = clip.retimer
	_check(rtm.src_marks.size() == 6,
			"6 marcas (asentamiento incluido): %d" % rtm.src_marks.size())
	var ph: Dictionary = heavy.phases
	var hesitate := float(ph.hesitate_s)
	var impact := float(ph.impact_s)
	var playback := float(heavy.playback_s)
	_check(absf(float(rtm.dst_marks[1]) - 0.55 * hesitate) < 0.002,
			"el pico cae en 0.55 x hesitate = %.3f s (%.3f)"
			% [0.55 * hesitate, float(rtm.dst_marks[1])])
	_check(absf(float(rtm.dst_marks[2]) - hesitate) < 0.002,
			"el amago cae en el hesitate (%.3f)" % float(rtm.dst_marks[2]))
	_check(absf(float(rtm.dst_marks[3]) - impact) < 0.002,
			"el impacto cae en impact_s (%.3f)" % float(rtm.dst_marks[3]))
	_check(absf(float(rtm.dst_marks[4]) - (impact + 0.5 * (playback - impact))) < 0.002,
			"el asentamiento cae a mitad de la recuperacion (%.3f)"
			% float(rtm.dst_marks[4]))
	_check(absf(float(rtm.dst_marks[5]) - playback) < 0.002,
			"el clip termina en el playback medido (%.3f)"
			% float(rtm.dst_marks[5]))
	_check((playback - impact) / playback > 0.50,
			"la recuperacion ocupa el %.0f %% del clip (lenta)"
			% (100.0 * (playback - impact) / playback))

	# donde cae el pico de la mano EN EL CLIP JUGADO (la referencia lo pone al
	# 30 %; el reparto de fases del FCS lo deja en el hesitate, 20 %)
	_install("peak", anim)
	ap.play("peak")
	ap.pause()
	var n := 48
	var peak_y := -INF
	var peak_at := 0.0
	for i in n + 1:
		var tn := float(i) / float(n)
		await _seek(float(anim.length) * tn)
		var hy := _hand_rel_hips().y
		if hy > peak_y:
			peak_y = hy
			peak_at = tn
	print("  pico de la mano en el clip jugado: %.0f %% (%.2f m; referencia 30 %%)"
			% [peak_at * 100.0, peak_y])
	_check(peak_at > 0.15 and peak_at < 0.32,
			"el pico de la mano cae al %.0f %% del clip (referencia 30 %%)"
			% (peak_at * 100.0))
	_check(peak_at < 0.40,
			"el pico llega ANTES del impacto (%.0f %% < 45 %%)" % (peak_at * 100.0))

	_install("ret", anim)
	ap.play("ret")
	ap.pause()
	await _seek(impact)
	var hit_hand := _hand_rel_hips()
	var hit_tip := _tip()
	print("  impacto retimeado: mano x=%+.2f y=%+.2f z=%+.2f | punta y=%.2f z=%+.2f"
			% [hit_hand.x, hit_hand.y, hit_hand.z, hit_tip.y, hit_tip.z])
	_check(hit_hand.y < 0.05,
			"pose de impacto conservada: la mano baja (y=%+.2f)" % hit_hand.y)
	_check(hit_hand.z < -0.20,
			"pose de impacto conservada: la mano adelante (z=%+.2f)" % hit_hand.z)
	_check(hit_tip.z < -0.75,
			"pose de impacto conservada: la hoja adelante (z=%+.2f)" % hit_tip.z)
	await _seek(hesitate)
	_check(_tip().y > BLADE_UP,
			"amago conservado tras retimear: hoja arriba (y=%.2f)" % _tip().y)
	await _seek(impact + 0.5 * (playback - impact))
	_check(_hand_rel_hips().y < 0.20,
			"asentamiento conservado: la mano sigue abajo (y=%+.2f)"
			% _hand_rel_hips().y)

	var mono := true
	for ti in anim.get_track_count():
		var prev_t := -INF
		for k in anim.track_get_key_count(ti):
			var t := anim.track_get_key_time(ti, k)
			if t < prev_t - 1e-9:
				mono = false
			prev_t = t
	_check(mono, "claves monotonas en todos los tracks")

	var uni := CB.uniform_variant(clip)
	var utimes := _key_times(uni, 0)
	_check(utimes.size() == 6, "control uniforme: 6 claves (%d)" % utimes.size())
	if utimes.size() == 6:
		var ok := true
		for i in 6:
			if absf(utimes[i] - playback * float(i) / 5.0) > 0.002:
				ok = false
		_check(ok, "control uniforme: las 6 poses repartidas por igual")
	var same := true
	for ti in clip.source.get_track_count():
		var nk := mini(clip.source.track_get_key_count(ti),
				uni.track_get_key_count(ti))
		for k in nk:
			var qa: Variant = clip.source.track_get_key_value(ti, k)
			var qb: Variant = uni.track_get_key_value(ti, k)
			if qa is Quaternion and qb is Quaternion:
				if not (qa as Quaternion).is_equal_approx(qb as Quaternion):
					same = false
			elif qa is Vector3 and qb is Vector3:
				if not (qa as Vector3).is_equal_approx(qb as Vector3):
					same = false
	_check(same, "el control A/B usa las MISMAS poses (solo cambia el tiempo)")

	# tecnica que termina en el impacto: 4 marcas y el tajo no se pierde
	var cut := DATA.by_id(base, "Cut left")
	var cut_clip := CB.build(sk, skel_path, cut)
	_check(cut_clip.retimer.src_marks.size() == 4,
			"clip que termina en el impacto: 4 marcas (%d)"
			% cut_clip.retimer.src_marks.size())
	_check(absf(cut_clip.anim.length - float(cut.playback_s)) < 0.002,
			"el clip corto dura su playback_s (%.3f)" % cut_clip.anim.length)

	# las 44 tecnicas del CSV: clip valido, monotono, duracion y pico
	var techs: Array = DATA.load_all()
	var bad := 0
	var bad_mono := 0
	var bad_len := 0
	var bad_peak := 0
	for t in techs:
		var c := CB.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		var p: Dictionary = t.phases
		var h := maxf(float(p.get("hesitate_s", 0.0)), 0.001)
		if c.retimer.src_marks.size() >= 5 \
				and absf(float(c.retimer.dst_marks[1]) - 0.55 * h) >= 0.002:
			bad_peak += 1
		for ti in c.anim.get_track_count():
			var prev_t := -INF
			for k in c.anim.track_get_key_count(ti):
				var kt: float = c.anim.track_get_key_time(ti, k)
				if kt <= prev_t:
					bad_mono += 1
					break
				prev_t = kt
		if absf(c.anim.length - float(t.playback_s)) > 0.002:
			bad_len += 1
	print("  tecnicas=%d  invalidas=%d  no-monotonas=%d  longitud_mal=%d  pico_mal=%d"
			% [techs.size(), bad, bad_mono, bad_len, bad_peak])
	_check(techs.size() >= 40, "se cargaron las tecnicas del CSV (%d)" % techs.size())
	_check(bad == 0 and bad_mono == 0 and bad_len == 0 and bad_peak == 0,
			"las 44 tecnicas se retimean sin romper el clip pesado")


func _test_distinct() -> void:
	print("\n-- distinto del clip descendente --")
	var base: Array = DATA.load_all()
	var heavy := DATA.by_id(base, "heavy downcut v2")
	var big := CB.build(sk, skel_path, heavy)
	var down := CD.build(sk, skel_path, heavy)
	_check(big.anim.get_track_count() == 13 and down.anim.get_track_count() == 12,
			"13 tracks el pesado vs 12 el descendente")
	_check(CB.SRC_MARKS.size() == 6 and CD.SRC_MARKS.size() == 5,
			"6 poses el pesado vs 5 el descendente")

	# las poses de origen, en sus propias marcas
	var big_src := CB.source_animation(sk, skel_path)
	var down_src := CD.source_animation(sk, skel_path)
	var diff_hand := 0.0
	var diff_tip := 0.0
	for i in 11:
		var t := float(i) / 10.0
		_install("dsrc", down_src)
		ap.play("dsrc")
		ap.pause()
		await _seek(t)
		var dh := _hand_rel_hips()
		var dt := _tip()
		_install("bsrc", big_src)
		ap.play("bsrc")
		ap.pause()
		await _seek(t)
		diff_hand = maxf(diff_hand, _hand_rel_hips().distance_to(dh))
		diff_tip = maxf(diff_tip, _tip().distance_to(dt))
	print("  mayor diferencia de mano %.2f m | punta %.2f m"
			% [diff_hand, diff_tip])
	_check(diff_hand > DIFF_HAND,
			"las manos de los dos clips difieren %.2f m (> %.2f)"
			% [diff_hand, DIFF_HAND])
	_check(diff_tip > DIFF_TIP,
			"las hojas de los dos clips difieren %.2f m (> %.2f)"
			% [diff_tip, DIFF_TIP])

	# el torso va al contrario en el amago
	var big_amago := CB.source_pose(COAST)
	var down_amago := CD.source_pose(2)
	var big_torso := float(big_amago["spine"]) + float(big_amago["chest"])
	var down_torso := float(down_amago["spine"]) + float(down_amago["chest"])
	_check(big_torso > 0.0 and down_torso < -0.4,
			"el torso va al contrario en el amago (pesado %+.2f vs descendente %+.2f rad)"
			% [big_torso, down_torso])
	_check(rad_to_deg(big_torso - down_torso) > DIFF_TORSO,
			"los torsos difieren %.0f grados en el amago"
			% rad_to_deg(big_torso - down_torso))
	_check(float(CB.HIPS_OFFSET[STRUCK].y) < float(CD.HIPS_DROP[3]) - 0.02,
			"la cadera del pesado baja mas en el impacto (%.2f vs %.2f m)"
			% [float(CB.HIPS_OFFSET[STRUCK].y), float(CD.HIPS_DROP[3])])
	_check(absf(float(CB.HIPS_OFFSET[COAST].z)) > 0.03,
			"el pesado mueve la cadera en Z (%.2f m); el descendente no"
			% float(CB.HIPS_OFFSET[COAST].z))

	# la MISMA tecnica en los dos clips, en el impacto medido
	var impact := float(heavy.phases.impact_s)
	_install("bigret", big.anim)
	ap.play("bigret")
	ap.pause()
	await _seek(impact)
	var hand_big := _hand_rel_hips()
	var tip_big := _tip()
	_install("downret", down.anim)
	ap.play("downret")
	ap.pause()
	await _seek(impact)
	var hand_down := _hand_rel_hips()
	var tip_down := _tip()
	print("  impacto: pesado mano (%+.2f,%+.2f,%+.2f) punta y %.2f z %+.2f"
			% [hand_big.x, hand_big.y, hand_big.z, tip_big.y, tip_big.z])
	print("  impacto: descendente mano (%+.2f,%+.2f,%+.2f) punta y %.2f z %+.2f"
			% [hand_down.x, hand_down.y, hand_down.z, tip_down.y, tip_down.z])
	_check(hand_big.distance_to(hand_down) > DIFF_HAND_HIT,
			"en el impacto las manos difieren %.2f m (> %.2f)"
			% [hand_big.distance_to(hand_down), DIFF_HAND_HIT])
	_check(tip_big.distance_to(tip_down) > DIFF_TIP,
			"en el impacto las hojas difieren %.2f m (> %.2f)"
			% [tip_big.distance_to(tip_down), DIFF_TIP])

	# recuperacion lenta: el pesado MANTIENE el seguimiento (torso) hasta el
	# asentamiento, mientras el descendente ya esta enderezandose
	var settle := impact + 0.5 * (float(heavy.playback_s) - impact)
	var big_hit := await _torso_at(big.anim, impact)
	var big_settle := await _torso_at(big.anim, settle)
	var down_hit := await _torso_at(down.anim, impact)
	var down_settle := await _torso_at(down.anim, settle)
	var big_hold := absf(big_settle - big_hit)
	var down_hold := absf(down_settle - down_hit)
	print("  torso: pesado impacto %.1f -> vuelta %.1f (se mueve %.1f) | descendente %.1f -> %.1f (%.1f)"
			% [big_hit, big_settle, big_hold, down_hit, down_settle, down_hold])
	_check(big_hold < down_hold * 0.6,
			"el pesado mantiene el seguimiento a mitad de la vuelta (%.1f vs %.1f grados)"
			% [big_hold, down_hold])


# --- utilidades -------------------------------------------------------------

func _snapshot() -> Dictionary:
	var m := CM.measure(sk, rest_pose)
	var h := sk.get_bone_global_pose(hand).origin
	var hp := sk.get_bone_global_pose(hips).origin
	return {
		"hand": h,
		"hips": hp,
		"hips_world": hp,
		"shoulder": sk.get_bone_global_pose(upper).origin,
		"chest": sk.get_bone_global_pose(chest).origin,
		"hand_rel_hips": h - hp,
		"tip": _tip(),
		"elbow": rad_to_deg((sk.get_bone_global_pose(upper).origin
				- sk.get_bone_global_pose(fore).origin).angle_to(h
				- sk.get_bone_global_pose(fore).origin)),
		"chest_yaw": _yaw_deg("chest"),
		"shoulder_swing_deg": float(m.shoulder_swing_deg),
		"torso_pitch_deg": float(m.torso_pitch_deg),
		"torso_yaw_deg": float(m.torso_yaw_deg),
		"knee_R_deg": float(m.knee_R_deg),
		"hand_height_m": float(m.hand_height_m),
		"hand_forward_m": float(m.hand_forward_m),
		"hand_lateral_m": float(m.hand_lateral_m),
		"hips_drop_m": float(m.hips_drop_m),
		"seg_upper": _seg("upperarm.R", "forearm.R"),
		"seg_fore": _seg("forearm.R", "hand.R"),
	}


## Torso (grados) del clip `anim` en el instante `t`.
func _torso_at(anim: Animation, t: float) -> float:
	_install("probe_torso", anim)
	ap.play("probe_torso")
	ap.pause()
	await _seek(t)
	return float(CM.measure(sk, rest_pose).torso_pitch_deg)


func _pose_with_bonepose(index: int) -> void:
	var p := CB.source_pose(index)
	var y := CB.source_yaw(index)
	for bone_name in p:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.set_angles(sk, b, float(p[bone_name]), float(y.get(bone_name, 0.0)))
	BP.translate_bone(sk, hips, CB.source_hips_drop(index))


func _reset_all() -> void:
	for bone_name in CB.ANGLES:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.reset_bone(sk, b)
	if hips >= 0:
		BP.reset_bone(sk, hips)


func _seek(t: float) -> void:
	ap.seek(t, true)
	await process_frame


func _install(anim_name: String, anim: Animation) -> void:
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, anim)


func _hand_rel_hips() -> Vector3:
	return sk.get_bone_global_pose(hand).origin - sk.get_bone_global_pose(hips).origin


func _bone_pos(bone_name: String) -> Vector3:
	var b := sk.find_bone(bone_name)
	return sk.get_bone_global_pose(b).origin if b >= 0 else Vector3.ZERO


func _toe_y(bone_name: String) -> float:
	var b := sk.find_bone(bone_name)
	if b < 0:
		return 99.0
	var g := sk.get_bone_global_pose(b)
	return (g.origin + g.basis.y.normalized() * 0.15).y


func _seg(a: String, b: String) -> float:
	return _bone_pos(a).distance_to(_bone_pos(b))


func _yaw_deg(bone_name: String) -> float:
	var b := sk.get_bone_global_pose(sk.find_bone(bone_name)).basis
	var fwd := -b.z.normalized()
	return rad_to_deg(atan2(fwd.x, -fwd.z))


func _tip() -> Vector3:
	return _punta(_katana_box(), sk.get_bone_global_pose(hand).origin)


func _katana_box() -> AABB:
	return katana.global_transform * katana.mesh.get_aabb()


func _punta(box: AABB, ref: Vector3) -> Vector3:
	var best := box.position
	for i in 8:
		var p := Vector3(
			box.position.x if (i & 1) == 0 else box.end.x,
			box.position.y if (i & 2) == 0 else box.end.y,
			box.position.z if (i & 4) == 0 else box.end.z)
		if p.distance_to(ref) > best.distance_to(ref):
			best = p
	return best


func _track_of(a: Animation, bone_name: String) -> int:
	for ti in a.get_track_count():
		if String(a.track_get_path(ti)).ends_with(bone_name):
			return ti
	return -1


func _has_path(a: Animation, path: String) -> bool:
	for ti in a.get_track_count():
		if String(a.track_get_path(ti)) == path:
			return true
	return false


func _hips_track(a: Animation) -> int:
	for ti in a.get_track_count():
		if a.track_get_type(ti) == Animation.TYPE_POSITION_3D \
				and String(a.track_get_path(ti)).ends_with(CB.BONE_HIPS):
			return ti
	return -1


func _key_times(a: Animation, track: int) -> Array:
	var out := []
	for k in a.track_get_key_count(track):
		out.append(a.track_get_key_time(track, k))
	return out


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var h := _find_skel(c)
		if h != null:
			return h
	return null


func _find_katana(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and String(n.name).to_lower().contains("katana"):
		return n
	for c in n.get_children():
		var h := _find_katana(c)
		if h != null:
			return h
	return null
