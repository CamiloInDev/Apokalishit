extends SceneTree
## Test headless del TERCER clip propio: el corte DESCENDENTE
## (`game/scripts/clip_downward.gd`).
##
##   godot --headless --path game -s scripts/test_clip_downward.gd
##
## NO esta en `scripts/game.ps1` (lo posee otro carril y el clip se prueba
## standalone, igual que `test_clip_lateral.gd`). El selector SI lo usa: la
## integracion se comprueba en `test_clip_selector.gd` (suite 15).
##
## Que comprueba:
##   1. TRACKS: 12 (el mismo juego que el clip sagital, SIN clavicula) + el de
##      posicion de la cadera; cada path apunta a un hueso real; el value es
##      `rest * R` con el yaw del hombro y del torso incluido.
##   2. POSES: el reposo cuelga la mano; el pico la sube a la DERECHA con el codo
##      cerrado (~37 grados) y la hoja por encima de la cabeza; el amago la deja
##      en su punto mas alto con el torso ya desenrollando; el impacto la baja
##      ~0.8 m, la cruza a +X y la deja adelante con la hoja barriendo
##      adelante-abajo.
##   3. ARCO: arco vertical (>= 0.70 m; medido 0.88, referencia 0.87), cruce
##      lateral (>= 0.40 m; medido 0.63), recorrido > 2.6 m y el pico de altura
##      entre el 45 y el 65 % del clip (medido 55 %; referencia 52 %), con la
##      velocidad maxima DESPUES del pico (referencia: 61 %).
##   4. SUELO: tobillos a <= 5 cm de su altura de reposo, puntas fuera del suelo
##      (< 0.07 m), pies sin deslizar lateralmente (< 4 cm) y cadera solo
##      vertical (sin desplazamiento horizontal).
##   5. RETIMING: 5 marcas, pico en 0.55 x hesitate, impacto en `impact_s`,
##      duracion = playback, claves monotonas, la pose de impacto sobrevive, el
##      control uniforme del A/B lleva las MISMAS poses y las 44 tecnicas del CSV
##      se retimean sin romper el clip.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CD := preload("res://scripts/clip_downward.gd")
const BP := preload("res://scripts/bone_pose.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.02
const PEAK := 1
const COAST := 2
const STRUCK := 3

const DOWN_MIN := 0.70        # arco vertical de la mano (m); medido 0.88
const LATERAL_MIN := 0.40     # cruce lateral de la mano (m); medido 0.63
const PATH_MIN := 2.60        # recorrido de la mano (m); medido 3.65
const BLADE_UP := 1.75        # punta de la hoja en el pico (m)
const DROP_MIN := 0.60        # caida de la mano entre amago e impacto (m); 0.83
const ANKLE_TOL := 0.05       # "pies plantados": 5 cm
const FOOT_SLIDE := 0.04      # deriva horizontal del pie (m)
const TOE_MAX := 0.07         # punta del pie sobre el suelo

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

## Datos guardados por pose para no repetir busquedas: indice -> Dictionary.
var poses := {}


func _initialize() -> void:
	print("== clip descendente M0 ==")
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
	upper = sk.find_bone(CD.BONE_SHOULDER)
	fore = sk.find_bone(CD.BONE_ELBOW)
	hand = sk.find_bone(CD.BONE_WRIST)
	hips = sk.find_bone(CD.BONE_HIPS)
	chest = sk.find_bone("chest")
	skel_path = String(model_root.get_path_to(sk))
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
	await process_frame
	if failures == 0:
		print("\n== CLIP DESCENDENTE OK ==")
	else:
		print("\n== FALLOS CLIP DESCENDENTE: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tracks() -> void:
	print("\n-- tracks --")
	var src := CD.source_animation(sk, skel_path)
	_check(src.get_track_count() == 12,
			"12 tracks (los mismos del clip sagital, sin clavicula): %d"
			% src.get_track_count())
	var paths: Array[String] = []
	for ti in src.get_track_count():
		paths.append(String(src.track_get_path(ti)))
	for pair in [[CD.BONE_SHOULDER, "hombro"], [CD.BONE_ELBOW, "antebrazo"],
			[CD.BONE_WRIST, "muneca"], ["spine", "spine"], ["chest", "pecho"],
			["thigh.R", "muslo derecho"], ["shin.L", "pantorrilla izquierda"],
			["foot.R", "pie derecho"], [CD.BONE_HIPS, "cadera"]]:
		_check(paths.has("%s:%s" % [skel_path, pair[0]]),
				"track de %s apunta al hueso real" % pair[1])
	_check(src.length > 0.99 and src.length < 1.01,
			"clip de origen de 1 s (%.3f)" % src.length)

	# el value de la clave incluye el rest: `rest * R` y no `R` suelto
	var ti := _track_of(src, CD.BONE_SHOULDER)
	var q: Quaternion = src.track_get_key_value(ti, PEAK)
	var rest_q := sk.get_bone_rest(upper).basis.get_rotation_quaternion()
	var expected := BP.local_basis(sk, upper, float(CD.SHOULDER[PEAK]),
			float(CD.SHOULDER_YAW[PEAK])).get_rotation_quaternion()
	_check(q.is_equal_approx(expected), "clave del hombro == BonePose.local_basis (rest * R)")
	_check(absf(q.angle_to(rest_q) - expected.angle_to(rest_q)) < 1e-4,
			"la clave no es el angulo suelto: desvio contra el rest %.3f rad"
			% q.angle_to(rest_q))
	# el yaw del hombro suma de verdad (si no, es el clip sagital otra vez)
	var sin_yaw := BP.local_basis(sk, upper, float(CD.SHOULDER[PEAK]), 0.0) \
			.get_rotation_quaternion()
	_check(q.angle_to(sin_yaw) > 0.20,
			"el yaw del hombro cambia la clave %.0f grados"
			% rad_to_deg(q.angle_to(sin_yaw)))

	# hueso con yaw (pecho): la clave combina pitch y yaw, no solo pitch
	var tc := _track_of(src, "chest")
	var qc: Quaternion = src.track_get_key_value(tc, PEAK)
	var expected_c := BP.local_basis(sk, chest, float(CD.CHEST[PEAK]),
			float(CD.CHEST_YAW[PEAK])).get_rotation_quaternion()
	_check(qc.is_equal_approx(expected_c), "clave del pecho incluye el yaw (giro del torso)")

	# track de cadera: POSICION LOCAL (rest + desplazamiento), no el desplazamiento
	var ht := _hips_track(src)
	_check(ht >= 0, "el track de la cadera es de tipo POSITION_3D")
	if ht >= 0:
		var p0: Vector3 = src.track_get_key_value(ht, 0)
		var p3: Vector3 = src.track_get_key_value(ht, STRUCK)
		var rest0 := BP.local_position(sk, hips, CD.source_hips_drop(0))
		_check(p0.distance_to(rest0) < 1e-5,
				"clave de cadera en reposo = rest local + pose 0 (%s)" % p0)
		_check(absf((p3.y - p0.y)
				- (float(CD.HIPS_DROP[STRUCK]) - float(CD.HIPS_DROP[0]))) < 1e-4,
				"en el impacto la cadera baja %.3f m" % (p3.y - p0.y))

	var idle := CD.rest_animation(sk, skel_path)
	_check(idle.get_track_count() == 12,
			"el clip de reposo lleva los mismos 12 tracks (%d)" % idle.get_track_count())
	_check(_hips_track(idle) >= 0, "el reposo tambien lleva el track de cadera")
	var same_paths := true
	for ti2 in src.get_track_count():
		if not _has_path(idle, String(src.track_get_path(ti2))):
			same_paths = false
	_check(same_paths, "reposo y clip animan exactamente los mismos huesos")


func _test_poses() -> void:
	print("\n-- poses (choreografia descendente) --")
	var src := CD.source_animation(sk, skel_path)
	_install("src", src)
	ap.play("src")
	ap.pause()

	for i in CD.SRC_MARKS.size():
		await _seek(float(CD.SRC_MARKS[i]))
		poses[i] = _snapshot()

	var rest: Dictionary = poses[0]
	var pico: Dictionary = poses[PEAK]
	var amago: Dictionary = poses[COAST]
	var hit: Dictionary = poses[STRUCK]
	print("  mano rel cadera: pico %s | amago %s | impacto %s"
			% [pico.hand_rel_hips, amago.hand_rel_hips, hit.hand_rel_hips])
	print("  punta hoja: pico y %.2f | amago y %.2f | impacto (y %.2f, z %.2f)"
			% [pico.tip.y, amago.tip.y, hit.tip.y, hit.tip.z])
	print("  codo: pico %.0f | amago %.0f | impacto %.0f grados"
			% [pico.elbow, amago.elbow, hit.elbow])
	print("  yaw pecho: pico %.0f | amago %.0f | impacto %.0f grados"
			% [pico.chest_yaw, amago.chest_yaw, hit.chest_yaw])

	# ---- reposo ----
	_check(rest.hand.y < rest.shoulder.y - 0.2,
			"reposo: la mano cuelga (dy=%+.2f)" % (rest.hand.y - rest.shoulder.y))
	_check(rest.hand.x < 0.0, "reposo: la mano esta en el lado derecho (x=%+.2f)" % rest.hand.x)
	_check(absf(rest.chest_yaw) < 3.0, "reposo: torso de frente (yaw=%+.1f)" % rest.chest_yaw)

	# ---- pico: la mano arranca arriba, a la derecha, codo cerrado, hoja al cielo ----
	_check(pico.hand_rel_hips.x < -0.10,
			"pico: la mano esta a la DERECHA (x=%+.2f rel cadera)" % pico.hand_rel_hips.x)
	_check(pico.hand_rel_hips.y > rest.hand_rel_hips.y + 0.35,
			"pico: la mano sube respecto al reposo (dy=%+.2f sobre la cadera)"
			% (pico.hand_rel_hips.y - rest.hand_rel_hips.y))
	_check(pico.tip.y > BLADE_UP,
			"pico: la hoja apunta ARRIBA (punta y=%.2f)" % pico.tip.y)
	_check(pico.tip.y > rest.tip.y + 1.20,
			"pico: la hoja sube %.2f m sobre el reposo" % (pico.tip.y - rest.tip.y))
	_check(pico.chest_yaw < -50.0,
			"pico: el torso esta COILADO a la derecha (yaw=%.0f grados)" % pico.chest_yaw)
	_check(pico.elbow > 28.0 and pico.elbow < 62.0,
			"pico: codo cerrado %.0f grados (guardia con la hoja al hombro)" % pico.elbow)

	# ---- amago: la mano en su punto mas alto y la hoja sobre la cabeza ----
	_check(amago.hand.y > pico.hand.y,
			"amago: la mano sigue subiendo (%.2f -> %.2f)" % [pico.hand.y, amago.hand.y])
	_check(amago.hand_rel_hips.y > 0.70,
			"amago: la mano %.2f m sobre la cadera (referencia 0.86)" % amago.hand_rel_hips.y)
	_check(amago.tip.y > 2.10,
			"amago: la hoja queda por encima de la cabeza (punta y=%.2f)" % amago.tip.y)
	_check(amago.tip.y > pico.tip.y,
			"amago: la hoja esta mas alta que en el pico (%.2f -> %.2f)"
			% [pico.tip.y, amago.tip.y])
	_check(amago.elbow > 65.0 and amago.elbow < 125.0,
			"amago: el codo se abre a %.0f grados" % amago.elbow)
	_check(amago.chest_yaw > pico.chest_yaw + 40.0,
			"amago: el torso ya desenrolla (%.0f -> %.0f grados)"
			% [pico.chest_yaw, amago.chest_yaw])

	# ---- impacto: la mano cae, cruza y va adelante; la hoja barre abajo ----
	_check(hit.hand.y < amago.hand.y - DROP_MIN,
			"impacto: la mano CAE %.2f m desde el amago" % (amago.hand.y - hit.hand.y))
	_check(hit.hand_rel_hips.y < 0.12,
			"impacto: la mano queda a la altura de la cadera (y=%+.2f)"
			% hit.hand_rel_hips.y)
	_check(hit.hand_rel_hips.x > 0.10,
			"impacto: la mano CRUZA el eje a +X (x=%+.2f rel cadera)"
			% hit.hand_rel_hips.x)
	_check(hit.hand_rel_hips.x - pico.hand_rel_hips.x > 0.28,
			"impacto: cruce lateral de %.2f m desde el pico (referencia 0.60)"
			% (hit.hand_rel_hips.x - pico.hand_rel_hips.x))
	_check(hit.hand_rel_hips.z < -0.30,
			"impacto: la mano queda adelante del cuerpo (z=%+.2f)"
			% hit.hand_rel_hips.z)
	_check(hit.tip.z < -0.70,
			"impacto: la hoja barre ADELANTE (punta z=%+.2f)" % hit.tip.z)
	_check(hit.tip.y < 0.50,
			"impacto: la hoja queda abajo (punta y=%.2f)" % hit.tip.y)
	_check(hit.tip.y < amago.tip.y - 1.80,
			"impacto: la hoja baja %.2f m desde el amago" % (amago.tip.y - hit.tip.y))
	_check(hit.elbow > 145.0 and hit.elbow < 178.0,
			"impacto: el codo se abre a %.0f grados" % hit.elbow)
	_check(hit.chest_yaw > 40.0,
			"impacto: el torso ha cruzado a la izquierda (yaw=%.0f grados)" % hit.chest_yaw)
	_check(hit.chest_yaw - pico.chest_yaw > 110.0,
			"el torso gira %.0f grados entre pico e impacto (referencia 136)"
			% (hit.chest_yaw - pico.chest_yaw))

	# ---- coherencia con el setter de referencia (BonePose) ----
	ap.stop()
	_pose_with_bonepose(STRUCK)
	await process_frame
	var ref := _snapshot()
	_check(ref.hand.distance_to(hit.hand) < TOL,
			"BonePose y las claves coinciden en la mano (d=%.3f)"
			% ref.hand.distance_to(hit.hand))
	_check(ref.chest.distance_to(hit.chest) < TOL,
			"BonePose y las claves coinciden en el pecho (d=%.3f)"
			% ref.chest.distance_to(hit.chest))
	_check(ref.hips.distance_to(hit.hips) < TOL,
			"BonePose y las claves coinciden en la cadera (d=%.3f)"
			% ref.hips.distance_to(hit.hips))
	_check(ref.tip.distance_to(hit.tip) < TOL,
			"BonePose y las claves coinciden en la punta de la hoja (d=%.3f)"
			% ref.tip.distance_to(hit.tip))
	_reset_all()

	# ---- rigidez del brazo ----
	var r_rest: float = (rest.hand as Vector3).distance_to(rest.shoulder)
	var r_hit: float = (hit.hand as Vector3).distance_to(hit.shoulder)
	var pico_reach: float = (pico.hand as Vector3).distance_to(pico.shoulder)
	var amago_reach: float = (amago.hand as Vector3).distance_to(amago.shoulder)
	_check(absf(float(hit.seg_upper) - float(rest.seg_upper)) < 0.005,
			"el humero conserva su longitud (%.3f m)" % float(hit.seg_upper))
	_check(absf(float(hit.seg_fore) - float(rest.seg_fore)) < 0.005,
			"el antebrazo conserva su longitud (%.3f m)" % float(hit.seg_fore))
	_check(r_hit <= r_rest + 0.02,
			"la mano no se sale del brazo (%.3f <= %.3f m)" % [r_hit, r_rest])
	_check(pico_reach < r_rest - 0.10 and amago_reach < r_rest - 0.10,
			"en el pico y el amago el codo acerca la mano (%.3f / %.3f vs %.3f m)"
			% [pico_reach, amago_reach, r_rest])


func _test_arc() -> void:
	print("\n-- arco vertical --")
	var src := CD.source_animation(sk, skel_path)
	_install("arc", src)
	ap.play("arc")
	ap.pause()
	var n := 40
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var path := 0.0
	var prev := Vector3.ZERO
	var peak_y := -INF
	var peak_frac := 0.0
	var max_speed := 0.0
	var speed_frac := 0.0
	var tip_max := -INF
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
		tip_max = maxf(tip_max, _tip().y)
		min_x = minf(min_x, rel.x)
		max_x = maxf(max_x, rel.x)
		min_y = minf(min_y, rel.y)
		max_y = maxf(max_y, rel.y)
	var down := max_y - min_y
	var lateral := max_x - min_x
	print("  y %+.2f..%+.2f (arco %.2f m) | x %+.2f..%+.2f (cruce %.2f m)"
			% [min_y, max_y, down, min_x, max_x, lateral])
	print("  recorrido %.2f m | pico y %+.2f al %.0f %% | vel max %.2f m/s al %.0f %%"
			% [path, peak_y, peak_frac * 100.0, max_speed, speed_frac * 100.0])
	print("  punta de la hoja mas alta: %.2f m" % tip_max)
	_check(min_y < 0.10, "la mano baja hasta la cadera (y min=%+.2f)" % min_y)
	_check(max_y > 0.70, "la mano sube a la altura de la cabeza (y max=%+.2f)" % max_y)
	_check(down > DOWN_MIN,
			"arco vertical %.2f m (> %.2f; referencia zangeki1 0.87)"
			% [down, DOWN_MIN])
	_check(min_x < -0.25, "la mano arranca a la derecha (x min=%+.2f)" % min_x)
	_check(max_x > 0.10, "la mano termina cruzada (x max=%+.2f)" % max_x)
	_check(lateral > LATERAL_MIN,
			"cruce lateral %.2f m (> %.2f; referencia 0.72)" % [lateral, LATERAL_MIN])
	_check(path > PATH_MIN, "recorrido de la mano %.2f m (> %.2f)" % [path, PATH_MIN])
	_check(peak_frac > 0.45 and peak_frac < 0.65,
			"el pico de altura cae al %.0f %% (referencia 52 %%)" % (peak_frac * 100.0))
	_check(speed_frac > peak_frac,
			"la velocidad maxima (%.0f %%) llega DESPUES del pico (%.0f %%)"
			% [speed_frac * 100.0, peak_frac * 100.0])
	_check(tip_max > 2.10, "la hoja pasa por encima de la cabeza (y max=%.2f)" % tip_max)


func _test_ground() -> void:
	print("\n-- cadera y pies plantados --")
	var src := CD.source_animation(sk, skel_path)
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
	for i in 21:
		await _seek(src.length * float(i) / 20.0)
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
	print("  tobillos %.3f m | punta %.3f | deriva pie %.3f | cadera horiz %.5f"
			% [worst_ankle, worst_toe, worst_slide, worst_hips_h])
	_check(worst_ankle < ANKLE_TOL,
			"tobillos a < %.0f cm de su altura de reposo (peor %.3f m)"
			% [ANKLE_TOL * 100.0, worst_ankle])
	_check(worst_toe < TOE_MAX,
			"ninguna punta se hunde ni se despega (peor y=%.3f)" % worst_toe)
	_check(worst_slide < FOOT_SLIDE,
			"los pies no deslizan (peor deriva %.3f m)" % worst_slide)
	_check(worst_hips_h < 1e-4,
			"la cadera solo baja (desplazamiento horizontal %.5f m)" % worst_hips_h)
	await _seek(float(CD.SRC_MARKS[STRUCK]))
	_check(_bone_pos("hips").y < hips0.y - 0.05,
			"en el impacto la cadera baja (dy=%+.3f m)" % (_bone_pos("hips").y - hips0.y))


func _test_retime() -> void:
	print("\n-- retiming --")
	var tech := {
		"id": "TEST_DESCENDENTE",
		"phases": {"hesitate_s": 0.22, "impact_s": 0.41},
		"playback_s": 0.55,
	}
	var clip := CD.build(sk, skel_path, tech)
	_check(bool(clip.valid), "el retimer de la tecnica es valido")
	var anim: Animation = clip.anim
	_check(absf(anim.length - float(clip.duration)) < 0.002,
			"duracion == playback medido (%.3f vs %.3f)" % [anim.length, clip.duration])
	_check(anim.get_track_count() == 12, "el retimeado conserva los 12 tracks")
	var rtm = clip.retimer
	_check(rtm.src_marks.size() == 5, "5 marcas de origen (pico incluido): %d"
			% rtm.src_marks.size())
	_check(absf(float(rtm.dst_marks[1]) - 0.55 * 0.22) < 0.002,
			"el pico cae en 0.55 x hesitate = 0.121 s (%.3f)"
			% float(rtm.dst_marks[1]))
	_check(absf(float(rtm.dst_marks[2]) - 0.22) < 0.002,
			"el amago cae en el hesitate (%.3f)" % float(rtm.dst_marks[2]))
	_check(absf(float(rtm.dst_marks[3]) - 0.41) < 0.002,
			"el impacto cae en impact_s (%.3f)" % float(rtm.dst_marks[3]))

	_install("ret", anim)
	ap.play("ret")
	ap.pause()
	await _seek(0.41)
	var hit_hand := _hand_rel_hips()
	var hit_tip := _tip()
	print("  impacto retimeado: mano x=%+.2f y=%+.2f z=%+.2f | punta y=%.2f z=%+.2f"
			% [hit_hand.x, hit_hand.y, hit_hand.z, hit_tip.y, hit_tip.z])
	_check(hit_hand.x > 0.10, "pose de impacto conservada: la mano cruza (x=%+.2f)"
			% hit_hand.x)
	_check(hit_hand.y < 0.12, "pose de impacto conservada: la mano baja (y=%+.2f)"
			% hit_hand.y)
	_check(hit_tip.z < -0.70, "pose de impacto conservada: la hoja va adelante (z=%+.2f)"
			% hit_tip.z)
	await _seek(0.55 * 0.22)
	_check(_tip().y > BLADE_UP, "pico conservado tras retimear: hoja arriba (y=%.2f)"
			% _tip().y)

	var mono := true
	for ti in anim.get_track_count():
		var prev_t := -INF
		for k in anim.track_get_key_count(ti):
			var t := anim.track_get_key_time(ti, k)
			if t < prev_t - 1e-9:
				mono = false
			prev_t = t
	_check(mono, "claves monotonas en todos los tracks")

	var uni := CD.uniform_variant(clip)
	var utimes := _key_times(uni, 0)
	_check(utimes.size() == 5, "control uniforme: 5 claves (%d)" % utimes.size())
	if utimes.size() == 5:
		_check(absf(utimes[1] - 0.1375) < 0.002 and absf(utimes[2] - 0.275) < 0.002
				and absf(utimes[3] - 0.4125) < 0.002,
				"control uniforme: 1/4, 2/4 y 3/4 de 0.55 s (%.3f/%.3f/%.3f)"
				% [utimes[1], utimes[2], utimes[3]])
	var same := true
	for ti in clip.source.get_track_count():
		var nk := mini(clip.source.track_get_key_count(ti), uni.track_get_key_count(ti))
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
	var cut := {
		"id": "CUT_DESCENDENTE",
		"phases": {"hesitate_s": 0.30, "impact_s": 0.60},
		"playback_s": 0.60,
	}
	var cut_clip := CD.build(sk, skel_path, cut)
	_check(cut_clip.retimer.src_marks.size() == 4,
			"clip que termina en el impacto: 4 marcas (%d)"
			% cut_clip.retimer.src_marks.size())

	# una tecnica real del CSV: `Downward cut` (chop down)
	var base: Array = DATA.load_all()
	var real := DATA.by_id(base, "Downward cut")
	var real_clip := CD.build(sk, skel_path, real)
	_check(bool(real_clip.valid) and real_clip.anim.get_track_count() == 12,
			"Downward cut construye un clip descendente de 12 tracks")
	_check(absf(float(real_clip.anim.length) - float(real.playback_s)) < 0.002,
			"Downward cut dura su playback_s (%.3f)" % float(real_clip.anim.length))

	# las 44 tecnicas del CSV: clip valido, monotono, duracion y pico
	var techs: Array = DATA.load_all()
	var bad := 0
	var bad_mono := 0
	var bad_len := 0
	var bad_peak := 0
	for t in techs:
		var c := CD.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		var p: Dictionary = t.phases
		var h := maxf(float(p.get("hesitate_s", 0.0)), 0.001)
		var nn: int = c.retimer.src_marks.size()
		if nn >= 5 and absf(float(c.retimer.dst_marks[1]) - 0.55 * h) >= 0.002:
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
			"las 44 tecnicas se retimean sin romper el clip descendente")


# --- utilidades -------------------------------------------------------------

func _snapshot() -> Dictionary:
	var h := sk.get_bone_global_pose(hand).origin
	var hp := sk.get_bone_global_pose(hips).origin
	return {
		"hand": h,
		"hips": hp,
		"shoulder": sk.get_bone_global_pose(upper).origin,
		"chest": sk.get_bone_global_pose(chest).origin,
		"hand_rel_hips": h - hp,
		"tip": _tip(),
		"elbow": rad_to_deg((sk.get_bone_global_pose(upper).origin
				- sk.get_bone_global_pose(fore).origin).angle_to(h
				- sk.get_bone_global_pose(fore).origin)),
		"chest_yaw": _yaw_deg("chest"),
		"seg_upper": _seg("upperarm.R", "forearm.R"),
		"seg_fore": _seg("forearm.R", "hand.R"),
	}


func _pose_with_bonepose(index: int) -> void:
	var p := CD.source_pose(index)
	var y := CD.source_yaw(index)
	for bone_name in p:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.set_angles(sk, b, float(p[bone_name]), float(y.get(bone_name, 0.0)))
	BP.translate_bone(sk, hips, CD.source_hips_drop(index))


func _reset_all() -> void:
	for bone_name in CD.ANGLES:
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
				and String(a.track_get_path(ti)).ends_with(CD.BONE_HIPS):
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
