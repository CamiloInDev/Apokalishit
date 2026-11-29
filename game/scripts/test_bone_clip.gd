extends SceneTree
## Test headless del clip de HUESO (game/scripts/bone_clip.gd).
##
##   godot --headless --path game -s scripts/test_bone_clip.gd
##
## Comprueba lo que el arco de nodos de `swing_clip.gd` no podia dar:
##   1. el value de cada clave es la rotacion local COMPLETA (rest * R) y el de
##      la cadera la posicion local, no el desplazamiento;
##   2. el AnimationPlayer reproduce el clip sobre los huesos de verdad;
##   3. la coreografia de la hoja y la POSTURA medidas contra Kenshi
##      (`docs/referencia-kenshi.md` §6-§8): amago con la mano baja y atras,
##      torso inclinado adelante desde el amago, rodilla a 60 grados, paso de
##      0.48 m y pies plantados;
##   4. el retiming conserva la pose de impacto, recorta la duracion y coloca el
##      PICO del amago en 0.55 x hesitate (no en el hesitate).
##
## UMBRALES CAMBIADOS EN LA SEGUNDA PASADA (y por que)
## ---------------------------------------------------
## Los de la primera pasada pedian justo lo que la referencia mide como desvio:
##   * amago "mano a la altura del hombro o mas arriba" (dy > -0.12)
##     -> ahora la mano queda 0.21-0.45 m POR DEBAJO del hombro, como `chop
##        left` (-0.45 m medidos). Es el cambio de pose mas visible.
##   * amago "el torso va atras" (chest.z > +0.015)
##     -> ahora el torso va ADELANTE ya en el amago (chest.z < -0.02): Kenshi
##        mantiene -22 grados desde el amago y nuestro +12 era el desvio mayor.
##   * "el brazo no se estira" medido como |r2 - r0| < 0.02
##     -> se mide por segmentos (humero y antebrazo constantes) y
##        `r_mano <= r_resto + 0.02`: con el codo a 86 grados la mano esta MAS
##        CERCA del hombro (0.36 m), lo que no es estirar el brazo, es doblarlo.
##   * "9 tracks" -> 12: se anaden `foot.L`/`foot.R` (contragiro para dejar la
##        planta plana) y el track de POSICION de `hips` (cadera -0.145 m).
##   * paso: "el pie derecho avanza >0.08 y el izquierdo queda atras >0.04"
##     -> se conserva, mas un minimo de paso total 0.40 m (medido 0.48; Kenshi
##        0.56-0.61).
## Invariantes que NO se han tocado: mano delante en el impacto, hoja sube en el
## amago, pies en el suelo (<5 cm), BonePose y keyframes coinciden, el retiming
## conserva la pose y la duracion.

## UMBRALES CAMBIADOS EN LA TERCERA PASADA (carril AU, y por que)
## -----------------------------------------------------------------
## El clip se recalibro contra `katana_zangeki1` (`docs/m0-clip-sagital.md` §5).
## Ocho checks de la segunda pasada pedian justo lo que la medida nueva
## contradice, asi que se reescribieron (no se elimino ninguno):
##   * "clave de cadera en reposo == rest local" -> "== rest local + HIPS_DROP[0]":
##     la pose 0 ya no es la de pie, es la guardia de la referencia (rodilla -57).
##   * "reposo: brazo en el plano del cuerpo" (dz < 0.10) -> dz < 0.20: con el
##     torso de la guardia inclinado -9 grados el hombro queda 0.12 m por delante
##     de la mano que cuelga.
##   * "reposo: torso derecho" -> "reposo: la guardia se inclina -9 grados"
##     (referencia -10.7): la pose 0 lleva el torso de la guardia de katana.
##   * "pico: la mano por debajo del hombro" (dy < -0.20) -> dy > +0.05: la
##     referencia en su pico tiene la mano POR ENCIMA del hombro (+0.13).
##   * "pico: mano atras" (dz > 0.15) -> "la mano sube > 0.45 m sobre la cadera":
##     con el humero adelantado la mano ya no va atras; la invariante util es que
##     suba (medido 0.63, referencia 0.58).
##   * rodilla del impacto -45..-70 -> -70..-88: la referencia mide -79.2 y el
##     clip -79.0 (la guardia de la referencia es mas profunda que `chop left`).
##   * codo del impacto > 60 grados -> 5..30 medido en 3D: la referencia mide
##     15.0 y el clip 11.5. La proyeccion sagital (`_flex_ref`) da -9.2 porque el
##     hombro lleva yaw (-0.75); se usa la flexion 3D de `clip_measure.gd`, que es
##     la que decide en `scripts/compare_clips.py`.
##   * punta de la hoja en el impacto y 0.8..1.8 -> 0.5..1.4: la punta queda a
##     0.63 (la mano a 0.71) con la hoja barriendo adelante; la referencia la
##     tiene a -0.31 (casi en el suelo) y el agarre fijo de `BoneAttachment3D` no
##     baja mas sin clavar la hoja.
## Invariantes que NO se han tocado: mano delante en el impacto, hoja sube en el
## pico, pies en el suelo (<5 cm), tobillos a su altura, paso >= 0.40 m, BonePose
## y keyframes coinciden, el retiming conserva la pose y la duracion.

const MODEL := "res://assets/models/m0_mannequin.glb"
const BC := preload("res://scripts/bone_clip.gd")
const BP := preload("res://scripts/bone_pose.gd")
const CM := preload("res://scripts/clip_measure.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.02
## Poses del clip: 0 rest, 1 peak (pico del amago), 2 coast, 3 struck, 4 rest.
const PEAK := 1
const COAST := 2
const STRUCK := 3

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
var _rest_m := {}


func _initialize() -> void:
	print("== clip de hueso M0 ==")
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
	upper = sk.find_bone(BC.BONE_SHOULDER)
	fore = sk.find_bone(BC.BONE_ELBOW)
	hand = sk.find_bone(BC.BONE_WRIST)
	hips = sk.find_bone(BC.BONE_HIPS)
	skel_path = String(model_root.get_path_to(sk))

	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	_run()


func _run() -> void:
	await process_frame
	await _test_tracks()
	await _test_source_poses()
	await _test_blade()
	await _test_retime()
	await process_frame
	if failures == 0:
		print("\n== CLIP HUESO OK ==")
	else:
		print("\n== FALLOS CLIP HUESO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tracks() -> void:
	print("\n-- tracks --")
	var src := BC.source_animation(sk, skel_path)
	_check(src.get_track_count() == 12,
			"12 tracks (brazo 3 + torso 2 + piernas 6 + posicion de cadera 1): %d"
			% src.get_track_count())
	var paths: Array[String] = []
	for ti in src.get_track_count():
		paths.append(String(src.track_get_path(ti)))
	_check(paths.has("%s:%s" % [skel_path, BC.BONE_SHOULDER]),
			"track del hombro apunta al hueso real (%s)" % "; ".join(paths))
	_check(paths.has("%s:%s" % [skel_path, BC.BONE_WRIST]),
			"track de la muneca apunta al hueso real")
	_check(paths.has("%s:%s" % [skel_path, "spine"]), "track del torso (spine)")
	_check(paths.has("%s:%s" % [skel_path, "thigh.R"]), "track de la pierna derecha")
	_check(paths.has("%s:%s" % [skel_path, "shin.L"]), "track de la pantorrilla izquierda")
	_check(paths.has("%s:%s" % [skel_path, "foot.R"]),
			"track del pie derecho (contragiro: planta plana)")
	_check(paths.has("%s:%s" % [skel_path, BC.BONE_HIPS]),
			"track de la cadera (baja la cadera)")
	_check(src.length > 0.99 and src.length < 1.01, "clip de origen de 1 s (%.3f)" % src.length)

	# el value de la clave incluye el rest: su desviacion respecto al rest debe
	# ser justo el angulo pedido (y no el angulo "solo", que romperia la jerarquia)
	var ti := -1
	for i in src.get_track_count():
		if String(src.track_get_path(i)).ends_with(BC.BONE_SHOULDER):
			ti = i
	var q: Quaternion = src.track_get_key_value(ti, 0)
	var rest_q := sk.get_bone_rest(upper).basis.get_rotation_quaternion()
	_check(absf(q.angle_to(rest_q) - absf(float(BC.SHOULDER[0]))) < 0.001,
			"clave = rest * R (desvio %.4f rad == |angulo| %.4f)"
			% [q.angle_to(rest_q), absf(float(BC.SHOULDER[0]))])

	# el track de cadera guarda la POSICION LOCAL (rest + desplazamiento), no el
	# desplazamiento: con el valor "solo" el hueso se iria al origen del padre.
	var ht := _hips_track(src)
	_check(ht >= 0, "el track de la cadera es de tipo POSITION_3D")
	if ht >= 0:
		var p0: Vector3 = src.track_get_key_value(ht, 0)
		var guard := BP.local_position(sk, hips, Vector3(0.0, float(BC.HIPS_DROP[0]), 0.0))
		_check(p0.distance_to(guard) < 1e-5,
				"clave de cadera en reposo = rest local + HIPS_DROP[0] (%s)" % p0)
		var p3: Vector3 = src.track_get_key_value(ht, STRUCK)
		_check(p3.y < p0.y - 0.10,
				"en el impacto la cadera baja %.3f m (dy=%.3f)"
				% [float(BC.HIPS_DROP[0]) - float(BC.HIPS_DROP[STRUCK]), p3.y - p0.y])

	# el reposo lleva el MISMO track de cadera: si faltara, al volver del golpe
	# el hueso se quedaria en la altura del ultimo clip
	var idle := BC.rest_animation(sk, skel_path)
	_check(_hips_track(idle) >= 0, "el clip de reposo tambien trae el track de cadera")
	_check(idle.get_track_count() == 12, "el reposo tiene los mismos 12 tracks (%d)"
			% idle.get_track_count())


func _test_source_poses() -> void:
	print("\n-- poses del clip de origen --")
	# referencia con el setter ya verificado en test_arm.gd (BonePose), sobre
	# TODOS los huesos que anima el clip (cuerpo completo, incluido el yaw y la
	# altura de la cadera)
	ap.stop()
	_pose_with_bonepose(STRUCK)
	await process_frame
	var ref_hand := _hand_pos()
	var ref_chest := _bone_pos("chest")
	var ref_foot_r := _bone_pos("foot.R")
	var ref_foot_l := _bone_pos("foot.L")
	var ref_hips := _bone_pos("hips")
	_reset_all()

	var src := BC.source_animation(sk, skel_path)
	_install("src", src)
	ap.play("src")
	ap.pause()

	await _seek(0.0, "rest")
	var shoulder := sk.get_bone_global_pose(upper).origin
	var h0 := _hand_pos()
	var foot0 := _bone_pos("foot.R")
	var ankle0 := _bone_pos("foot.R").y
	_check(h0.distance_to(ref_hand) > 0.01, "la pose de impacto difiere del reposo")
	_check(h0.y < shoulder.y - 0.2, "reposo: la mano cuelga (dy=%+.2f)" % (h0.y - shoulder.y))
	_check(absf(h0.z - shoulder.z) < 0.20,
			"reposo: el brazo cuelga junto al cuerpo (dz=%+.2f)" % (h0.z - shoulder.z))
	var guard_pitch: float = float(_measure().torso_pitch_deg)
	_check(guard_pitch < -6.0 and guard_pitch > -14.0,
			"reposo: la guardia inclina el torso %.1f grados (referencia -10.7)"
			% guard_pitch)

	# ---- PICO del coilado: el arma arriba, el torso ya enrollado --------------
	await _seek(float(BC.SRC_MARKS[PEAK]), "peak")
	var h_up := _hand_pos()
	var shoulder_up := sk.get_bone_global_pose(upper).origin
	_check(h_up.y > shoulder_up.y + 0.05,
			"pico: la mano sube por encima del hombro, como la referencia (dy=%+.2f; "
			% (h_up.y - shoulder_up.y) + "referencia +0.13)")
	var peak_hand := float(_measure().hand_height_m)
	_check(peak_hand > 0.45,
			"pico: la mano sube %.2f m sobre la cadera (referencia 0.58; antes 0.24)"
			% peak_hand)
	_check(_bone_pos("chest").z < -0.02,
			"amago: el torso se inclina ADELANTE (dz=%+.2f; antes iba +0.05 atras)"
			% _bone_pos("chest").z)
	_check(_ankle_gap(ankle0) < 0.03,
			"amago: tobillos a la altura del reposo (d=%.3f m)" % _ankle_gap(ankle0))
	_check(_toe_y("foot.R") < 0.07 and _toe_y("foot.L") < 0.07,
			"amago: las plantas siguen en el suelo (punta y=%.3f / %.3f)"
			% [_toe_y("foot.R"), _toe_y("foot.L")])

	# ---- COAST: el arma ya esta bajando en el `hesitate` ----------------------
	await _seek(float(BC.SRC_MARKS[COAST]), "coast")
	var h_coast := _hand_pos()
	_check(h_coast.y < h_up.y + 0.02, "en el hesitate el arma ya NO sube (dy=%+.2f)"
			% (h_coast.y - h_up.y))

	# ---- IMPACTO -------------------------------------------------------------
	await _seek(float(BC.SRC_MARKS[STRUCK]), "struck")
	var h_hit := _hand_pos()
	_check(h_hit.z < shoulder.z - 0.15, "impacto: mano adelante (dz=%+.2f)"
			% (h_hit.z - shoulder.z))
	_check(h_hit.y < shoulder.y, "impacto: mano baja (dy=%+.2f)" % (h_hit.y - shoulder.y))
	var chest := _bone_pos("chest")
	_check(chest.z < -0.05, "impacto: el torso se inclina adelante (dz=%+.2f)" % chest.z)
	var foot_r := _bone_pos("foot.R")
	var foot_l := _bone_pos("foot.L")
	_check(foot_r.z < foot0.z - 0.08, "impacto: el pie derecho avanza (dz=%+.2f)"
			% (foot_r.z - foot0.z))
	_check(foot_l.z > foot0.z + 0.04, "impacto: el pie izquierdo queda atras (dz=%+.2f)"
			% (foot_l.z - foot0.z))
	_check(foot_r.z - foot_l.z < -0.40,
			"impacto: paso de %.2f m (Kenshi 0.56-0.61; antes 0.37)" % (foot_l.z - foot_r.z))
	_check(_ankle_gap(ankle0) < 0.03,
			"impacto: tobillos a la altura del reposo (d=%.3f m)" % _ankle_gap(ankle0))
	_check(_toe_y("foot.R") < 0.07 and _toe_y("foot.L") < 0.07,
			"impacto: los pies no se despegan ni se hunden (punta y=%.3f / %.3f)"
			% [_toe_y("foot.R"), _toe_y("foot.L")])
	_check(absf(_hips_pos().y - float(BC.HIPS_DROP[STRUCK]) - 0.95) < 0.02,
			"impacto: la cadera baja 0.145 m (y=%.3f)" % _hips_pos().y)

	# angulos articulares en el convenio de la referencia (`ogre_measure.py`:
	# positivo = adelante; aqui el modelo mira a -Z, por eso el signo se invierte)
	var knee_r := _flex_ref("thigh.R", "shin.R", "foot.R")
	_check(knee_r < -70.0 and knee_r > -88.0,
			"impacto: rodilla derecha flexionada %.1f grados (referencia -79.2; antes -60)"
			% knee_r)
	# la flexion 3D (la que decide en compare_clips.py): la proyeccion sagital no
	# sirve con el hombro en yaw (-0.75), da -9 grados para un codo casi estirado.
	var elbow: float = float(_measure().elbow_deg)
	_check(elbow > 5.0 and elbow < 30.0,
			"impacto: codo %.1f grados en 3D (referencia 15.0; antes 86)" % elbow)

	# el clip de hueso y BonePose dan la MISMA pose de cuerpo completo
	_check(h_hit.distance_to(ref_hand) < TOL,
			"clave de hueso y BonePose coinciden en la mano (d=%.3f m)"
			% h_hit.distance_to(ref_hand))
	_check(chest.distance_to(ref_chest) < TOL,
			"clave de hueso y BonePose coinciden en el pecho (d=%.3f m)"
			% chest.distance_to(ref_chest))
	_check(foot_r.distance_to(ref_foot_r) < TOL,
			"clave de hueso y BonePose coinciden en el pie derecho (d=%.3f m)"
			% foot_r.distance_to(ref_foot_r))
	_check(foot_l.distance_to(ref_foot_l) < TOL,
			"clave de hueso y BonePose coinciden en el pie izquierdo (d=%.3f m)"
			% foot_l.distance_to(ref_foot_l))
	_check(_hips_pos().distance_to(ref_hips) < TOL,
			"clave de hueso y BonePose coinciden en la cadera (d=%.3f m)"
			% _hips_pos().distance_to(ref_hips))

	# rigidez: los segmentos del brazo no cambian y la mano NUNCA queda mas lejos
	# del hombro que en reposo (doblarse no es estirarse)
	var shoulder_hit := sk.get_bone_global_pose(upper).origin
	var r0 := h0.distance_to(shoulder)
	var r2 := h_hit.distance_to(shoulder_hit)
	_check(absf(_seg("upperarm.R", "forearm.R") - _rest_seg("upperarm.R", "forearm.R")) < 0.005,
			"el humero no se estira (%.3f m)" % _seg("upperarm.R", "forearm.R"))
	_check(absf(_seg("forearm.R", "hand.R") - _rest_seg("forearm.R", "hand.R")) < 0.005,
			"el antebrazo no se estira (%.3f m)" % _seg("forearm.R", "hand.R"))
	_check(r2 < r0 + 0.005,
			"la mano no queda mas lejos del hombro que en reposo (r: %.3f / %.3f)"
			% [r0, r2])


func _test_blade() -> void:
	print("\n-- coreografia de la hoja --")
	var src := BC.source_animation(sk, skel_path)
	_install("src2", src)
	ap.play("src2")
	ap.pause()

	await _seek(0.0, "rest")
	var box_rest := _katana_box()
	var punta_rest := _punta(box_rest, _hand_pos())
	var grip_rest := _hand_pos()
	_check(punta_rest.y < grip_rest.y, "reposo: la punta queda por debajo del puño (dy=%+.2f)"
			% (punta_rest.y - grip_rest.y))

	await _seek(float(BC.SRC_MARKS[PEAK]), "peak")
	var punta_up := _punta(_katana_box(), _hand_pos())
	_check(punta_up.y > punta_rest.y + 0.25,
			"amago: la hoja SUBE respecto al reposo (+%.2f m)" % (punta_up.y - punta_rest.y))
	_check(punta_up.y > 1.4,
			"amago: la punta queda por encima de la cabeza (y=%.2f)" % punta_up.y)

	await _seek(float(BC.SRC_MARKS[STRUCK]), "struck")
	var punta_hit := _punta(_katana_box(), _hand_pos())
	_check(punta_hit.z < -0.4, "impacto: la punta va adelante (z=%+.2f)" % punta_hit.z)
	_check(punta_hit.y > 0.5 and punta_hit.y < 1.4,
			"impacto: la punta queda a altura de golpe (y=%.2f; referencia -0.31, "
			% punta_hit.y + "agarre fijo)")
	_check(punta_hit.y < punta_up.y - 0.25,
			"impacto: la punta BAJA respecto al amago (%.2f -> %.2f)"
			% [punta_up.y, punta_hit.y])


func _test_retime() -> void:
	print("\n-- retiming --")
	var tech := {
		"id": "TEST",
		"phases": {"hesitate_s": 0.22, "impact_s": 0.41},
		"playback_s": 0.55,
	}
	var clip := BC.build(sk, skel_path, tech)
	_check(bool(clip.valid), "el retimer de la tecnica es valido")
	var anim: Animation = clip.anim
	_check(absf(anim.length - float(clip.duration)) < 0.002,
			"duracion del clip == playback medido (%.3f vs %.3f)" % [anim.length, clip.duration])
	_check(anim.get_track_count() == 12, "el retimeado conserva los 12 tracks de hueso")

	# el PICO del amago cae en 0.55 x hesitate, no en el hesitate
	var rtm = clip.retimer
	_check(rtm.src_marks.size() == 5, "5 marcas de origen (pico incluido): %d"
			% rtm.src_marks.size())
	_check(absf(float(rtm.dst_marks[1]) - 0.55 * 0.22) < 0.002,
			"el pico cae en 0.55 x hesitate = 0.121 s (%.3f)" % float(rtm.dst_marks[1]))
	_check(absf(float(rtm.dst_marks[2]) - 0.22) < 0.002,
			"la pose de bajada cae en el hesitate (%.3f)" % float(rtm.dst_marks[2]))

	_install("ret", anim)
	ap.play("ret")
	ap.pause()

	# en el instante de impacto la pose debe ser la de "struck"
	await _seek(0.41, "impacto retimeado")
	var h_ret := _hand_pos()
	var puntas := _punta(_katana_box(), h_ret)
	_check(puntas.z < -0.4, "pose de impacto conservada tras retimear (z=%+.2f)" % puntas.z)

	# y en el pico la hoja esta arriba (la fase no se pierde al retimear)
	await _seek(0.0, "reposo retimeado")
	var punta_rest_ret := _punta(_katana_box(), _hand_pos())
	await _seek(0.55 * 0.22, "pico retimeado")
	var punta_pico := _punta(_katana_box(), _hand_pos())
	_check(punta_pico.y > punta_rest_ret.y + 0.25,
			"pico del amago conservado tras retimear (punta y=%.2f)" % punta_pico.y)

	# las claves del clip retimeado deben ser monotonas y no pasarse de length
	var mono := true
	for ti in anim.get_track_count():
		var prev := -INF
		for k in anim.track_get_key_count(ti):
			var t := anim.track_get_key_time(ti, k)
			if t < prev - 1e-9:
				mono = false
			prev = t
	_check(mono, "claves monotonas en todos los tracks")

	# tecnica LENTA (impacto > 1 s): es donde `track_set_key_time` corrompia el
	# clip por reordenar el track. El control del A/B usa este mismo camino.
	var slow := {
		"id": "SLOW",
		"phases": {"hesitate_s": 0.013, "impact_s": 1.133},
		"playback_s": 1.5,
	}
	var slow_clip := BC.build(sk, skel_path, slow)
	var stimes := _key_times(slow_clip.anim, 0)
	_check(stimes.size() == 5, "tecnica lenta: 5 claves (impacto > 1 s): %d" % stimes.size())
	if stimes.size() == 5:
		_check(absf(stimes[2] - 0.013) < 0.002,
				"tecnica lenta: la bajada cae en el hesitate (%.3f)" % stimes[2])
		_check(absf(stimes[3] - 1.133) < 0.002,
				"tecnica lenta: la clave del impacto cae en 1.133 (%.3f)" % stimes[3])
		_check(absf(stimes[4] - 1.5) < 0.002,
				"tecnica lenta: la recuperacion cae en 1.5 (%.3f)" % stimes[4])

	var uni := BC.uniform_variant(slow_clip)
	var utimes := _key_times(uni, 0)
	_check(utimes.size() == 5, "control uniforme: 5 claves (%d)" % utimes.size())
	if utimes.size() == 5:
		_check(absf(utimes[1] - 0.375) < 0.002, "control uniforme: 1/4 de 1.5 s (%.3f)" % utimes[1])
		_check(absf(utimes[2] - 0.75) < 0.002, "control uniforme: 2/4 de 1.5 s (%.3f)" % utimes[2])
		_check(absf(utimes[3] - 1.125) < 0.002, "control uniforme: 3/4 de 1.5 s (%.3f)" % utimes[3])
	# el control conserva las mismas poses que el clip medido
	var same := true
	for ti in slow_clip.source.get_track_count():
		var n := mini(slow_clip.source.track_get_key_count(ti),
				uni.track_get_key_count(ti))
		for k in n:
			var qa: Variant = slow_clip.source.track_get_key_value(ti, k)
			var qb: Variant = uni.track_get_key_value(ti, k)
			if qa is Quaternion and qb is Quaternion:
				if not (qa as Quaternion).is_equal_approx(qb as Quaternion):
					same = false
			elif qa is Vector3 and qb is Vector3:
				if not (qa as Vector3).is_equal_approx(qb as Vector3):
					same = false
	_check(same, "el control A/B usa las MISMAS poses (solo cambia el tiempo)")

	# tecnica que TERMINA en el impacto (`playback == impact`): el retimer tiene
	# una marca menos (sin recuperacion) y el control uniforme tambien. Si el
	# control llevara las 5, el A/B compararia contenido ademas de tiempo.
	var cut := {
		"id": "CUT",
		"phases": {"hesitate_s": 0.30, "impact_s": 0.60},
		"playback_s": 0.60,
	}
	var cut_clip := BC.build(sk, skel_path, cut)
	_check(cut_clip.retimer.src_marks.size() == 4,
			"clip que termina en el impacto: 4 marcas (%d)"
			% cut_clip.retimer.src_marks.size())
	var cut_uni := BC.uniform_variant(cut_clip)
	var ctimes := _key_times(cut_uni, 0)
	_check(ctimes.size() == 4, "control de 4 marcas: 4 claves (%d)" % ctimes.size())
	if ctimes.size() == 4:
		_check(absf(ctimes[1] - 0.20) < 0.002,
				"control de 4 marcas: 1/3 en 0.20 (%.3f)" % ctimes[1])
		_check(absf(ctimes[2] - 0.40) < 0.002,
				"control de 4 marcas: 2/3 en 0.40 (%.3f)" % ctimes[2])
		_check(absf(ctimes[3] - 0.60) < 0.002,
				"control de 4 marcas: el final en 0.60 (%.3f)" % ctimes[3])

	# las 44 tecnicas del CSV con el perfil de 5 marcas (es lo que reproduce la
	# arena): clip valido, claves monotonas y duracion == playback medido
	var techs: Array = DATA.load_all()
	var bad := 0
	var bad_mono := 0
	var bad_len := 0
	var bad_peak := 0
	for t in techs:
		var c := BC.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		var p: Dictionary = t.phases
		var h := maxf(float(p.get("hesitate_s", 0.0)), 0.001)
		var n: int = c.retimer.src_marks.size()
		var peak_ok := n < 5 or absf(float(c.retimer.dst_marks[1]) - 0.55 * h) < 0.002
		if not peak_ok:
			bad_peak += 1
		for ti in c.anim.get_track_count():
			var prev := -INF
			for k in c.anim.track_get_key_count(ti):
				var kt: float = c.anim.track_get_key_time(ti, k)
				if kt <= prev:
					bad_mono += 1
					break
				prev = kt
		if absf(c.anim.length - float(t.playback_s)) > 0.002:
			bad_len += 1
	print("  tecnicas=%d  invalidas=%d  no-monotonas=%d  longitud_mal=%d  pico_mal=%d"
			% [techs.size(), bad, bad_mono, bad_len, bad_peak])
	_check(techs.size() >= 40, "se cargaron las tecnicas del CSV (%d)" % techs.size())
	_check(bad == 0, "todas validas")
	_check(bad_mono == 0, "claves monotonas")
	_check(bad_len == 0, "length == playback_s medido")
	_check(bad_peak == 0, "el pico cae en 0.55 x hesitate en todas")


func _seek(t: float, _label: String) -> void:
	ap.seek(t, true)
	await process_frame


## Mete una animacion en la libreria por defecto del AnimationPlayer
## (en Godot 4 `AnimationPlayer.add_animation` ya no existe).
func _install(anim_name: String, anim: Animation) -> void:
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, anim)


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


func _hand_pos() -> Vector3:
	return sk.get_bone_global_pose(hand).origin


func _hips_pos() -> Vector3:
	return sk.get_bone_global_pose(hips).origin


func _bone_pos(bone_name: String) -> Vector3:
	var b := sk.find_bone(bone_name)
	return sk.get_bone_global_pose(b).origin if b >= 0 else Vector3.ZERO


## Altura de la PUNTA del pie (planta, no tobillo): el hueso `foot` tiene 0.15 m
## y su +Y apunta a la punta; sirve de referencia para "pies en el suelo".
func _toe_y(bone_name: String) -> float:
	var b := sk.find_bone(bone_name)
	if b < 0:
		return 99.0
	var g := sk.get_bone_global_pose(b)
	return (g.origin + g.basis.y.normalized() * 0.15).y


func _ankle_gap(rest_y: float) -> float:
	return maxf(absf(_bone_pos("foot.R").y - rest_y), absf(_bone_pos("foot.L").y - rest_y))


func _seg(a: String, b: String) -> float:
	return _bone_pos(a).distance_to(_bone_pos(b))


func _rest_seg(a: String, b: String) -> float:
	return (sk.get_bone_global_rest(sk.find_bone(a)).origin
			- sk.get_bone_global_rest(sk.find_bone(b)).origin).length()


## Angulo del antebrazo respecto al humero (flexion del codo), en el convenio de
## la referencia: positivo = el codo dobla hacia adelante. Formula de `flex()` en
## scripts/ogre_measure.py; alli "adelante" es +Z y en este rig es -Z, por eso el
## signo se invierte.
func _flex(a: String, b: String, c: String) -> float:
	var r1 := sk.get_bone_global_rest(sk.find_bone(b)).origin \
			- sk.get_bone_global_rest(sk.find_bone(a)).origin
	var r2 := sk.get_bone_global_rest(sk.find_bone(c)).origin \
			- sk.get_bone_global_rest(sk.find_bone(b)).origin
	var p1 := _bone_pos(b) - _bone_pos(a)
	var p2 := _bone_pos(c) - _bone_pos(b)
	var fr := atan2(r1.z * r2.y - r1.y * r2.z, r1.y * r2.y + r1.z * r2.z)
	var fn := atan2(p1.z * p2.y - p1.y * p2.z, p1.y * p2.y + p1.z * p2.z)
	return wrapf(fn - fr, -PI, PI)


## `_flex` en grados y con el signo de la referencia.
func _flex_ref(a: String, b: String, c: String) -> float:
	return -rad_to_deg(_flex(a, b, c))


## Aplica una pose del clip con el setter de referencia (BonePose), hueso a hueso,
## incluidos el giro lateral y la altura de la cadera.
func _pose_with_bonepose(index: int) -> void:
	var p := BC.source_pose(index)
	var y := BC.source_yaw(index)
	for bone_name in p:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.set_angles(sk, b, float(p[bone_name]), float(y.get(bone_name, 0.0)))
	BP.translate_bone(sk, hips, BC.source_hips_drop(index))


func _reset_all() -> void:
	for bone_name in BC.ANGLES:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.reset_bone(sk, b)
	if hips >= 0:
		BP.reset_bone(sk, hips)


## Medidas 3D de la pose actual con el mismo codigo que `dump_our_clips.gd` y
## `scripts/compare_clips.py` (`clip_measure.gd`): asi lo que comprueba este test
## y lo que decide el comparador no pueden divergir.
func _measure() -> Dictionary:
	if _rest_m.is_empty():
		_rest_m = CM.rest_positions(sk)
	return CM.measure(sk, _rest_m)


func _hips_track(a: Animation) -> int:
	for ti in a.get_track_count():
		if a.track_get_type(ti) == Animation.TYPE_POSITION_3D \
				and String(a.track_get_path(ti)).ends_with(BC.BONE_HIPS):
			return ti
	return -1


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _key_times(a: Animation, track: int) -> Array:
	var out := []
	for k in a.track_get_key_count(track):
		out.append(a.track_get_key_time(track, k))
	return out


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
