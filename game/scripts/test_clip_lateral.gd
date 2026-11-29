extends SceneTree
## Test headless del SEGUNDO clip propio: el corte LATERAL
## (`game/scripts/clip_lateral.gd`).
##
##   godot --headless --path game -s scripts/test_clip_lateral.gd
##
## NO esta en `scripts/game.ps1`: la arena y el selector usan el clip a traves de
## `clip_selector.gd`, que si tiene suite (15) en `re.cmd game -Test`; este test
## cubre el clip por dentro y se lanza a mano (`docs/m0-clip-lateral.md` §5).
##
## Que comprueba (76 checks):
##   1. TRACKS: 13 (12 de `bone_clip.gd` + la clavicula) + el de posicion de la
##      cadera; cada path apunta a un hueso real; el value es `rest * R`.
##   2. POSES: el reposo cuelga la mano; el pico la deja a la DERECHA y la hoja
##      encima de la cabeza; el amago es el EXTREMO derecho del coilado, con la
##      hoja arriba; el impacto la cruza a +X, la lleva adelante y gira el torso
##      ~108 grados.
##   3. ARCO: la mano cruza el eje del cuerpo y barre >= 0.55 m en x (medido
##      0.81; la referencia `kiriharai` mide 0.89 en su rig). Recorrido > 1.8 m.
##   4. SUELO: tobillos a <= 5 cm de su altura de reposo, puntas fuera del suelo
##      (< 0.07 m), pies sin deslizar lateralmente (< 4 cm) y cadera solo
##      vertical (sin desplazamiento horizontal).
##   5. BRAZO: humero y antebrazo conservan su longitud, el codo se queda en
##      rango humano y la mano no se sale del alcance.
##   6. RETIMING: 5 marcas, pico en 0.55 x hesitate, impacto en `impact_s`,
##      duracion = playback, claves monotonas, la pose de impacto sobrevive y el
##      control uniforme del A/B lleva las MISMAS poses.
##   7. `BonePose` (setter de referencia) y las claves del clip dan la misma
##      pose de cuerpo completo: el clip no puede divergir del camino medido.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CL := preload("res://scripts/clip_lateral.gd")
const BP := preload("res://scripts/bone_pose.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.02
const PEAK := 1
const COAST := 2
const STRUCK := 3

const LATERAL_MIN := 0.55       # barrido lateral de la mano (m); medido 0.81
const ARC_MIN := 1.80           # recorrido de la mano (m); medido 2.80
const BLADE_UP := 1.75          # punta de la hoja en el pico/amago (m)
const ANKLE_TOL := 0.05         # "pies plantados": 5 cm
const FOOT_SLIDE := 0.04        # deriva horizontal del pie (m)
const TOE_MAX := 0.07           # punta del pie sobre el suelo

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
	print("== clip lateral M0 ==")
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
	upper = sk.find_bone(CL.BONE_SHOULDER)
	fore = sk.find_bone(CL.BONE_ELBOW)
	hand = sk.find_bone(CL.BONE_WRIST)
	hips = sk.find_bone(CL.BONE_HIPS)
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
		print("\n== CLIP LATERAL OK ==")
	else:
		print("\n== FALLOS CLIP LATERAL: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tracks() -> void:
	print("\n-- tracks --")
	var src := CL.source_animation(sk, skel_path)
	_check(src.get_track_count() == 13,
			"13 tracks (12 + clavicula, y posicion de cadera): %d" % src.get_track_count())
	var paths: Array[String] = []
	for ti in src.get_track_count():
		paths.append(String(src.track_get_path(ti)))
	for pair in [[CL.BONE_CLAVICLE, "clavicula"], [CL.BONE_SHOULDER, "hombro"],
			[CL.BONE_ELBOW, "antebrazo"], [CL.BONE_WRIST, "muneca"],
			["spine", "spine"], ["chest", "pecho"], ["thigh.R", "muslo derecho"],
			["shin.L", "pantorrilla izquierda"], ["foot.R", "pie derecho"],
			[CL.BONE_HIPS, "cadera"]]:
		_check(paths.has("%s:%s" % [skel_path, pair[0]]),
				"track de %s apunta al hueso real" % pair[1])
	_check(src.length > 0.99 and src.length < 1.01,
			"clip de origen de 1 s (%.3f)" % src.length)

	# el value de la clave incluye el rest: `rest * R` y no `R` suelto
	var ti := _track_of(src, CL.BONE_SHOULDER)
	var q: Quaternion = src.track_get_key_value(ti, PEAK)
	var rest_q := sk.get_bone_rest(upper).basis.get_rotation_quaternion()
	var expected := BP.local_basis(sk, upper, float(CL.SHOULDER[PEAK]),
			float(CL.SHOULDER_YAW[PEAK])).get_rotation_quaternion()
	_check(q.is_equal_approx(expected), "clave del hombro == BonePose.local_basis (rest * R)")
	_check(absf(q.angle_to(rest_q) - expected.angle_to(rest_q)) < 1e-4,
			"la clave no es el angulo suelto: desvio contra el rest %.3f rad"
			% q.angle_to(rest_q))

	# hueso con yaw (pecho): la clave combina pitch y yaw, no solo pitch
	var tc := _track_of(src, "chest")
	var qc: Quaternion = src.track_get_key_value(tc, PEAK)
	var expected_c := BP.local_basis(sk, chest, float(CL.CHEST[PEAK]),
			float(CL.CHEST_YAW[PEAK])).get_rotation_quaternion()
	_check(qc.is_equal_approx(expected_c), "clave del pecho incluye el yaw (giro lateral)")

	# track de cadera: POSICION LOCAL (rest + desplazamiento), no el desplazamiento
	var ht := _hips_track(src)
	_check(ht >= 0, "el track de la cadera es de tipo POSITION_3D")
	if ht >= 0:
		var p0: Vector3 = src.track_get_key_value(ht, 0)
		var p3: Vector3 = src.track_get_key_value(ht, STRUCK)
		_check(p0.distance_to(BP.local_position(sk, hips, CL.source_hips_drop(0))) < 1e-5,
				"clave de cadera en reposo = rest local + HIPS_DROP[0] (%s)" % p0)
		_check(absf((p3.y - p0.y)
				- (float(CL.HIPS_DROP[STRUCK]) - float(CL.HIPS_DROP[0]))) < 1e-4,
				"en el impacto la cadera queda %.3f m respecto al reposo" % (p3.y - p0.y))

	var idle := CL.rest_animation(sk, skel_path)
	_check(idle.get_track_count() == 13,
			"el clip de reposo lleva los mismos 13 tracks (%d)" % idle.get_track_count())
	_check(_hips_track(idle) >= 0, "el reposo tambien lleva el track de cadera")


func _test_poses() -> void:
	print("\n-- poses (choreografia lateral) --")
	var src := CL.source_animation(sk, skel_path)
	_install("src", src)
	ap.play("src")
	ap.pause()

	for i in CL.SRC_MARKS.size():
		await _seek(float(CL.SRC_MARKS[i]))
		poses[i] = _snapshot()

	var rest: Dictionary = poses[0]
	var pico: Dictionary = poses[PEAK]
	var amago: Dictionary = poses[COAST]
	var hit: Dictionary = poses[STRUCK]
	print("  mano rel cadera: pico %s | amago %s | impacto %s"
			% [pico.hand_rel_hips, amago.hand_rel_hips, hit.hand_rel_hips])
	print("  punta hoja: pico y %.2f | amago y %.2f | impacto (y %.2f, z %.2f)"
			% [pico.tip.y, amago.tip.y, hit.tip.y, hit.tip.z])
	print("  yaw pecho: pico %.0f | impacto %.0f grados"
			% [pico.chest_yaw, hit.chest_yaw])

	# ---- reposo ----
	_check(rest.hand.y < rest.shoulder.y - 0.2,
			"reposo: la mano cuelga (dy=%+.2f)" % (rest.hand.y - rest.shoulder.y))
	_check(rest.hand.x < 0.0, "reposo: la mano esta en el lado derecho (x=%+.2f)" % rest.hand.x)
	_check(absf(rest.chest_yaw) < 3.0, "reposo: torso de frente (yaw=%+.1f)" % rest.chest_yaw)

	# ---- pico del amago: mano arriba y a la derecha, hoja al cielo ----
	_check(pico.hand_rel_hips.x < -0.20,
			"pico: la mano esta a la DERECHA (x=%+.2f rel cadera)" % pico.hand_rel_hips.x)
	_check(pico.hand.y > rest.hand.y + 0.15,
			"pico: la mano sube respecto al reposo (dy=%+.2f)" % (pico.hand.y - rest.hand.y))
	_check(pico.tip.y > BLADE_UP,
			"pico: la hoja apunta ARRIBA (punta y=%.2f)" % pico.tip.y)
	_check(pico.tip.y > rest.tip.y + 0.25,
			"pico: la hoja sube respecto al reposo (+%.2f m)" % (pico.tip.y - rest.tip.y))
	_check(pico.chest_yaw < -20.0,
			"pico: el torso esta COILADO a la derecha (yaw=%.0f grados)" % pico.chest_yaw)
	_check(pico.elbow > 40.0 and pico.elbow < 130.0,
			"pico: codo doblado %.0f grados (barre doblado, no estirado)" % pico.elbow)

	# ---- amago: la hoja sigue arriba y el brazo llega al extremo del coilado ----
	_check(amago.tip.y > BLADE_UP - 0.05,
			"amago: la hoja sigue arriba (punta y=%.2f)" % amago.tip.y)
	_check(amago.hand_rel_hips.x < pico.hand_rel_hips.x,
			"amago: la mano llega al EXTREMO derecho del coilado (x %+.2f < %+.2f del pico)"
			% [amago.hand_rel_hips.x, pico.hand_rel_hips.x])
	_check(amago.chest_yaw < 0.0,
			"amago: el torso aun va girado a la derecha (yaw=%.0f)" % amago.chest_yaw)

	# ---- impacto: la mano cruza, va adelante y la hoja barre ----
	_check(hit.hand_rel_hips.x > 0.25,
			"impacto: la mano CRUZA el eje a +X (x=%+.2f rel cadera)"
			% hit.hand_rel_hips.x)
	_check(hit.hand_rel_hips.x - amago.hand_rel_hips.x > 0.55,
			"impacto: barrido lateral de %.2f m desde el amago"
			% (hit.hand_rel_hips.x - amago.hand_rel_hips.x))
	_check(hit.hand_rel_hips.z < -0.18,
			"impacto: la mano queda adelante del cuerpo (z=%+.2f)" % hit.hand_rel_hips.z)
	_check(hit.hand.z < hit.chest.z - 0.10,
			"impacto: la mano va por delante del pecho (dz=%+.2f)" % (hit.hand.z - hit.chest.z))
	_check(hit.chest_yaw > 25.0,
			"impacto: el torso ha cruzado a la izquierda (yaw=%.0f grados)" % hit.chest_yaw)
	_check(hit.chest_yaw - pico.chest_yaw > 80.0,
			"el torso gira %.0f grados entre pico e impacto (medido en la referencia ~100)"
			% (hit.chest_yaw - pico.chest_yaw))
	_check(hit.tip.z < -0.50,
			"impacto: la hoja barre ADELANTE (punta z=%+.2f)" % hit.tip.z)
	_check(hit.tip.y < amago.tip.y - 0.80,
			"impacto: la hoja BAJA respecto al amago (%.2f -> %.2f)"
			% [amago.tip.y, hit.tip.y])
	_check(hit.elbow > 120.0 and hit.elbow < 175.0,
			"impacto: el codo se abre %.0f grados al cruzar" % hit.elbow)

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
	_check(absf(float(hit.seg_upper) - float(rest.seg_upper)) < 0.005,
			"el humero conserva su longitud (%.3f m)" % float(hit.seg_upper))
	_check(absf(float(hit.seg_fore) - float(rest.seg_fore)) < 0.005,
			"el antebrazo conserva su longitud (%.3f m)" % float(hit.seg_fore))
	_check(r_hit <= r_rest + 0.02,
			"la mano no se sale del brazo (%.3f <= %.3f m)" % [r_hit, r_rest])
	_check(pico_reach < r_rest - 0.05,
			"en el pico el codo dobla y acerca la mano (%.3f vs %.3f m)"
			% [pico_reach, r_rest])


func _test_arc() -> void:
	print("\n-- arco lateral --")
	var src := CL.source_animation(sk, skel_path)
	_install("arc", src)
	ap.play("arc")
	ap.pause()
	var n := 40
	var min_x := INF
	var max_x := -INF
	var path := 0.0
	var prev := Vector3.ZERO
	for i in n + 1:
		await _seek(src.length * float(i) / float(n))
		var rel: Vector3 = _hand_rel_hips()
		if i > 0:
			path += rel.distance_to(prev)
		prev = rel
		min_x = minf(min_x, rel.x)
		max_x = maxf(max_x, rel.x)
	var span := max_x - min_x
	print("  x %.2f..%.2f (barrido %.2f m) | recorrido %.2f m" % [min_x, max_x, span, path])
	_check(min_x < -0.20, "la mano arranca a la derecha (x min=%+.2f)" % min_x)
	_check(max_x > 0.25, "la mano termina a la izquierda (x max=%+.2f)" % max_x)
	_check(span > LATERAL_MIN,
			"barrido lateral %.2f m (> %.2f; referencia kiriharai 0.89)" % [span, LATERAL_MIN])
	_check(path > ARC_MIN, "recorrido de la mano %.2f m (> %.2f)" % [path, ARC_MIN])


func _test_ground() -> void:
	print("\n-- cadera y pies plantados --")
	var src := CL.source_animation(sk, skel_path)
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
	await _seek(float(CL.SRC_MARKS[COAST]))
	var hips_amago := _bone_pos("hips").y
	_check(hips_amago < hips0.y - 0.05,
			"en el amago la cadera baja respecto al reposo (dy=%+.3f m)"
			% (hips_amago - hips0.y))
	await _seek(float(CL.SRC_MARKS[STRUCK]))
	var rest_hips_y := sk.get_bone_global_rest(hips).origin.y
	_check(_bone_pos("hips").y < rest_hips_y - 0.02
			and _bone_pos("hips").y > hips_amago,
			"impacto: la cadera sigue bajo el rest pero por encima del amago (dy=%+.3f m)"
			% (_bone_pos("hips").y - rest_hips_y))


func _test_retime() -> void:
	print("\n-- retiming --")
	var tech := {
		"id": "TEST_LATERAL",
		"phases": {"hesitate_s": 0.22, "impact_s": 0.41},
		"playback_s": 0.55,
	}
	var clip := CL.build(sk, skel_path, tech)
	_check(bool(clip.valid), "el retimer de la tecnica es valido")
	var anim: Animation = clip.anim
	_check(absf(anim.length - float(clip.duration)) < 0.002,
			"duracion == playback medido (%.3f vs %.3f)" % [anim.length, clip.duration])
	_check(anim.get_track_count() == 13, "el retimeado conserva los 13 tracks")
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
	print("  impacto retimeado: mano x=%+.2f z=%+.2f | punta y=%.2f z=%+.2f"
			% [hit_hand.x, hit_hand.z, hit_tip.y, hit_tip.z])
	_check(hit_hand.x > 0.25, "pose de impacto conservada: la mano sigue cruzada (x=%+.2f)"
			% hit_hand.x)
	_check(hit_tip.z < -0.50, "pose de impacto conservada: la hoja va adelante (z=%+.2f)"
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

	var uni := CL.uniform_variant(clip)
	var utimes := _key_times(uni, 0)
	_check(utimes.size() == 5, "control uniforme: 5 claves (%d)" % utimes.size())
	if utimes.size() == 5:
		_check(absf(utimes[1] - 0.1375) < 0.002 and absf(utimes[2] - 0.275) < 0.002
				and absf(utimes[3] - 0.4125) < 0.002,
				"control uniforme: 1/4, 2/4 y 3/4 de 0.55 s (%.3f/%.3f/%.3f)"
				% [utimes[1], utimes[2], utimes[3]])
	var same := true
	for ti in clip.source.get_track_count():
		var n := mini(clip.source.track_get_key_count(ti), uni.track_get_key_count(ti))
		for k in n:
			var qa: Variant = clip.source.track_get_key_value(ti, k)
			var qb: Variant = uni.track_get_key_value(ti, k)
			if qa is Quaternion and qb is Quaternion:
				if not (qa as Quaternion).is_equal_approx(qb as Quaternion):
					same = false
			elif qa is Vector3 and qb is Vector3:
				if not (qa as Vector3).is_equal_approx(qb as Vector3):
					same = false
	_check(same, "el control A/B usa las MISMAS poses (solo cambia el tiempo)")

	# tecnica que termina en el impacto: 4 marcas y el barrido no se pierde
	var cut := {
		"id": "CUT_LATERAL",
		"phases": {"hesitate_s": 0.30, "impact_s": 0.60},
		"playback_s": 0.60,
	}
	var cut_clip := CL.build(sk, skel_path, cut)
	_check(cut_clip.retimer.src_marks.size() == 4,
			"clip que termina en el impacto: 4 marcas (%d)"
			% cut_clip.retimer.src_marks.size())

	# las 44 tecnicas del CSV: clip valido, monotono, duracion y pico
	var techs: Array = DATA.load_all()
	var bad := 0
	var bad_mono := 0
	var bad_len := 0
	var bad_peak := 0
	for t in techs:
		var c := CL.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		var p: Dictionary = t.phases
		var h := maxf(float(p.get("hesitate_s", 0.0)), 0.001)
		var n: int = c.retimer.src_marks.size()
		if n >= 5 and absf(float(c.retimer.dst_marks[1]) - 0.55 * h) >= 0.002:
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
			"las 44 tecnicas se retimean sin romper el clip lateral")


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
	var p := CL.source_pose(index)
	var y := CL.source_yaw(index)
	for bone_name in p:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.set_angles(sk, b, float(p[bone_name]), float(y.get(bone_name, 0.0)))
	BP.translate_bone(sk, hips, CL.source_hips_drop(index))


func _reset_all() -> void:
	for bone_name in CL.ANGLES:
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


func _hips_track(a: Animation) -> int:
	for ti in a.get_track_count():
		if a.track_get_type(ti) == Animation.TYPE_POSITION_3D \
				and String(a.track_get_path(ti)).ends_with(CL.BONE_HIPS):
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
