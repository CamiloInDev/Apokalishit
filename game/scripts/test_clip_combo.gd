extends SceneTree
## Test headless del CUARTO clip propio: el COMBO DESCENDENTE de dos tiempos
## (`game/scripts/clip_combo.gd`).
##
##   godot --headless --path game -s scripts/test_clip_combo.gd
##
## NO esta en `scripts/game.ps1` (lo posee otro carril y el clip se prueba
## standalone, igual que `test_clip_downward.gd`). El selector todavia no lo
## usa: cuando se conecte, la integracion se comprobara en
## `test_clip_selector.gd`.
##
## Que comprueba:
##   1. TRACKS: 13 (los 12 del descendente + la clavicula, como el lateral); el
##      value es `rest * R` con el yaw del hombro y del pecho; el track de cadera
##      es POSICION LOCAL; reposo con los mismos 13 tracks.
##   2. POSES: la guardia cuelga la mano; el primer pico la sube a la DERECHA con
##      la hoja al cielo y el torso coilado; el amago la deja arriba (hesitate);
##      el primer corte la baja, la cruza y la lleva adelante; el REBOTE la
##      recoge subiendo la hoja por delante con la cadera en su punto mas bajo;
##      el segundo pico sube MAS que el primero y mas centrado; el segundo corte
##      es vertical, centrado y con el torso casi de frente.
##   3. DOS PICOS: sobre 81 muestras hay exactamente dos maximos de la punta de
##      la hoja (> 1.5 m, separados), el segundo no mas bajo que el primero, un
##      valle de mas de 1.8 m de caida entre los dos y una segunda caida despues.
##      La mano hace el mismo dibujo: sube, cae, sube, cae.
##   4. DIFERENCIA con `clip_downward.gd`: sobre la MISMA tecnica y el MISMO
##      numero de muestras, la mano se separa de media > 0.12 m (medido 0.19),
##      en la segunda mitad > 0.25 m (medido 0.37) y la punta de la hoja > 0.35 m
##      (medido 0.74); el descendente tiene UN pico de hoja y el combo DOS.
##   5. SUELO: tobillos a <= 5 cm de su altura de reposo, puntas fuera del suelo,
##      pies sin deslizar y cadera solo vertical (el rebote es el punto mas bajo).
##   6. RETIMING: `retimer_for` mapea DOS golpes cuando `combo_hits >= 2`
##      (`impact_s` y `impact2_s` del CSV), recorta a UNO cuando no, el pico cae
##      en 0.55 x hesitate, la duracion es `playback_s`, las claves son monotonas,
##      el control uniforme del A/B lleva las MISMAS poses y las 44 tecnicas del
##      CSV se retimean sin romper el clip.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CC := preload("res://scripts/clip_combo.gd")
const CD := preload("res://scripts/clip_downward.gd")
const BP := preload("res://scripts/bone_pose.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.02
const REST := 0
const PEAK_ONE := 1
const COAST := 2
const CUT_ONE := 3
const REBOUND := 4
const PEAK_TWO := 5
const CUT_TWO := 6
const RECOVER := 7

const BLADE_UP := 1.90       # punta de la hoja en cada pico (m); medido 2.21 / 2.66
const DROP_MIN := 0.60       # caida de la mano entre amago y primer corte (m)
const ANKLE_TOL := 0.05      # "pies plantados": 5 cm
const FOOT_SLIDE := 0.04     # deriva horizontal del pie (m)
const TOE_MAX := 0.07        # punta del pie sobre el suelo
const DIFF_MEAN := 0.12      # separacion media de la mano contra el descendente
const DIFF_MAX := 0.50
const DIFF_HALF := 0.25      # separacion media en la segunda mitad
const DIFF_TIP := 0.35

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
	print("== clip combo M0 ==")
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
	upper = sk.find_bone(CC.BONE_SHOULDER)
	fore = sk.find_bone(CC.BONE_ELBOW)
	hand = sk.find_bone(CC.BONE_WRIST)
	hips = sk.find_bone(CC.BONE_HIPS)
	chest = sk.find_bone("chest")
	skel_path = String(model_root.get_path_to(sk))
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	_run()


func _run() -> void:
	await process_frame
	await _test_tracks()
	await _test_poses()
	await _test_two_peaks()
	await _test_difference()
	await _test_ground()
	await _test_retime()
	await process_frame
	if failures == 0:
		print("\n== CLIP COMBO OK ==")
	else:
		print("\n== FALLOS CLIP COMBO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_tracks() -> void:
	print("\n-- tracks --")
	var src := CC.source_animation(sk, skel_path)
	_check(src.get_track_count() == 13,
			"13 tracks (12 del descendente + clavicula): %d" % src.get_track_count())
	var paths: Array[String] = []
	var all_real := true
	for ti in src.get_track_count():
		var p := String(src.track_get_path(ti))
		paths.append(p)
		if sk.find_bone(p.get_slice(":", 1)) < 0:
			all_real = false
	_check(all_real, "los 13 paths apuntan a huesos reales del rig")
	for pair in [[CC.BONE_CLAVICLE, "clavicula"], [CC.BONE_SHOULDER, "hombro"],
			[CC.BONE_ELBOW, "antebrazo"], [CC.BONE_WRIST, "muneca"], ["spine", "spine"],
			["chest", "pecho"], ["thigh.R", "muslo derecho"],
			["shin.L", "pantorrilla izquierda"], ["foot.R", "pie derecho"]]:
		_check(paths.has("%s:%s" % [skel_path, pair[0]]),
				"track de %s apunta al hueso real" % pair[1])
	_check(src.length > 0.99 and src.length < 1.01,
			"clip de origen de 1 s (%.3f)" % src.length)
	_check(CC.SRC_MARKS.size() == 8 and CC.POSE_NAMES.size() == 8,
			"8 claves y 8 nombres de pose")
	_check(CC.BEAT_ONE == CC.POSE_NAMES.find("corte_uno")
			and CC.BEAT_TWO == CC.POSE_NAMES.find("corte_dos"),
			"las dos claves de golpe son corte_uno (%d) y corte_dos (%d)"
			% [CC.BEAT_ONE, CC.BEAT_TWO])
	_check(float(CC.SRC_MARKS[0]) == 0.0 and float(CC.SRC_MARKS[7]) == 1.0,
			"las marcas van de 0 a 1 (%.2f..%.2f)" % [CC.SRC_MARKS[0], CC.SRC_MARKS[7]])
	var same_guard := true
	for bone_name in CC.ANGLES:
		if float(CC.ANGLES[bone_name][REST]) != float(CC.ANGLES[bone_name][RECOVER]):
			same_guard = false
	_check(same_guard, "la recuperacion repite la guardia (mismos angulos)")

	# el value de la clave incluye el rest: `rest * R` y no `R` suelto
	var ti := _track_of(src, CC.BONE_SHOULDER)
	var q: Quaternion = src.track_get_key_value(ti, PEAK_ONE)
	var rest_q := sk.get_bone_rest(upper).basis.get_rotation_quaternion()
	var expected := BP.local_basis(sk, upper, float(CC.SHOULDER[PEAK_ONE]),
			float(CC.SHOULDER_YAW[PEAK_ONE])).get_rotation_quaternion()
	_check(q.is_equal_approx(expected), "clave del hombro == BonePose.local_basis (rest * R)")
	_check(absf(q.angle_to(rest_q) - expected.angle_to(rest_q)) < 1e-4,
			"la clave no es el angulo suelto: desvio contra el rest %.3f rad"
			% q.angle_to(rest_q))
	# el yaw del hombro suma de verdad (si no, es el descendente otra vez)
	var sin_yaw := BP.local_basis(sk, upper, float(CC.SHOULDER[PEAK_ONE]), 0.0) \
			.get_rotation_quaternion()
	_check(q.angle_to(sin_yaw) > 0.20,
			"el yaw del hombro cambia la clave %.0f grados"
			% rad_to_deg(q.angle_to(sin_yaw)))

	# hueso con yaw (pecho): la clave combina pitch y yaw, no solo pitch
	var tc := _track_of(src, "chest")
	var qc: Quaternion = src.track_get_key_value(tc, PEAK_ONE)
	var expected_c := BP.local_basis(sk, chest, float(CC.CHEST[PEAK_ONE]),
			float(CC.CHEST_YAW[PEAK_ONE])).get_rotation_quaternion()
	_check(qc.is_equal_approx(expected_c), "clave del pecho incluye el yaw (giro del torso)")

	# la clavicula lleva yaw (13 tracks no quiere decir 3 tracks vacios)
	var tcl := _track_of(src, CC.BONE_CLAVICLE)
	var qcl: Quaternion = src.track_get_key_value(tcl, PEAK_ONE)
	var rest_cl := sk.get_bone_rest(sk.find_bone(CC.BONE_CLAVICLE)).basis
	_check(qcl.angle_to(rest_cl.get_rotation_quaternion()) > 0.05,
			"la clavicula gira %.0f grados en el primer pico"
			% rad_to_deg(qcl.angle_to(rest_cl.get_rotation_quaternion())))

	# track de cadera: POSICION LOCAL (rest + desplazamiento), no el desplazamiento
	var ht := _hips_track(src)
	_check(ht >= 0, "el track de la cadera es de tipo POSITION_3D")
	if ht >= 0:
		var p0: Vector3 = src.track_get_key_value(ht, REST)
		var p4: Vector3 = src.track_get_key_value(ht, REBOUND)
		var rest0 := BP.local_position(sk, hips, CC.source_hips_drop(REST))
		_check(p0.distance_to(rest0) < 1e-5,
				"clave de cadera en reposo = rest local + pose 0 (%s)" % p0)
		_check(absf((p4.y - p0.y)
				- (float(CC.HIPS_DROP[REBOUND]) - float(CC.HIPS_DROP[REST]))) < 1e-4,
				"en el rebote la cadera baja %.3f m" % (p4.y - p0.y))

	var idle := CC.rest_animation(sk, skel_path)
	_check(idle.get_track_count() == 13,
			"el clip de reposo lleva los mismos 13 tracks (%d)" % idle.get_track_count())
	_check(_hips_track(idle) >= 0, "el reposo tambien lleva el track de cadera")
	var same_paths := true
	for ti2 in src.get_track_count():
		if not _has_path(idle, String(src.track_get_path(ti2))):
			same_paths = false
	_check(same_paths, "reposo y clip animan exactamente los mismos huesos")


func _test_poses() -> void:
	print("\n-- poses (choreografia del combo) --")
	var src := CC.source_animation(sk, skel_path)
	_install("src", src)
	ap.play("src")
	ap.pause()

	for i in CC.SRC_MARKS.size():
		await _seek(float(CC.SRC_MARKS[i]))
		poses[i] = _snapshot()

	var rest: Dictionary = poses[REST]
	var pico1: Dictionary = poses[PEAK_ONE]
	var amago: Dictionary = poses[COAST]
	var hit1: Dictionary = poses[CUT_ONE]
	var rebote: Dictionary = poses[REBOUND]
	var pico2: Dictionary = poses[PEAK_TWO]
	var hit2: Dictionary = poses[CUT_TWO]
	print("  mano rel cadera: pico1 %s | amago %s | corte1 %s"
			% [pico1.hand_rel_hips, amago.hand_rel_hips, hit1.hand_rel_hips])
	print("  mano rel cadera: rebote %s | pico2 %s | corte2 %s"
			% [rebote.hand_rel_hips, pico2.hand_rel_hips, hit2.hand_rel_hips])
	print("  punta hoja: pico1 y %.2f | amago y %.2f | corte1 (y %.2f, z %.2f)"
			% [pico1.tip.y, amago.tip.y, hit1.tip.y, hit1.tip.z])
	print("  punta hoja: rebote y %.2f | pico2 y %.2f | corte2 (y %.2f, z %.2f)"
			% [rebote.tip.y, pico2.tip.y, hit2.tip.y, hit2.tip.z])
	print("  codo: pico1 %.0f | amago %.0f | corte1 %.0f | rebote %.0f | pico2 %.0f | corte2 %.0f"
			% [pico1.elbow, amago.elbow, hit1.elbow, rebote.elbow, pico2.elbow, hit2.elbow])
	print("  yaw pecho: pico1 %.0f | amago %.0f | corte1 %.0f | rebote %.0f | pico2 %.0f | corte2 %.0f"
			% [pico1.chest_yaw, amago.chest_yaw, hit1.chest_yaw, rebote.chest_yaw,
			pico2.chest_yaw, hit2.chest_yaw])

	# ---- reposo ----
	_check(rest.hand.y < rest.shoulder.y - 0.20,
			"reposo: la mano cuelga (dy=%+.2f)" % (rest.hand.y - rest.shoulder.y))
	_check(rest.hand.x < 0.0, "reposo: la mano esta en el lado derecho (x=%+.2f)" % rest.hand.x)
	_check(absf(rest.chest_yaw) < 3.0, "reposo: torso de frente (yaw=%+.1f)" % rest.chest_yaw)
	_check(rest.tip.y > 0.0 and rest.tip.y < 0.30,
			"reposo: la punta descansa a %.2f m, sin atravesar el suelo" % rest.tip.y)

	# ---- pico uno: la mano arranca arriba, a la derecha, hoja al cielo ----
	_check(pico1.hand_rel_hips.x < -0.10,
			"pico uno: la mano esta a la DERECHA (x=%+.2f rel cadera)" % pico1.hand_rel_hips.x)
	_check(pico1.hand_rel_hips.y > rest.hand_rel_hips.y + 0.35,
			"pico uno: la mano sube respecto al reposo (dy=%+.2f sobre la cadera)"
			% (pico1.hand_rel_hips.y - rest.hand_rel_hips.y))
	_check(pico1.tip.y > BLADE_UP,
			"pico uno: la hoja apunta ARRIBA (punta y=%.2f)" % pico1.tip.y)
	_check(pico1.tip.y > rest.tip.y + 1.20,
			"pico uno: la hoja sube %.2f m sobre el reposo" % (pico1.tip.y - rest.tip.y))
	_check(pico1.chest_yaw < -50.0,
			"pico uno: el torso esta COILADO a la derecha (yaw=%.0f grados)" % pico1.chest_yaw)
	_check(pico1.elbow > 28.0 and pico1.elbow < 62.0,
			"pico uno: codo cerrado %.0f grados (guardia con la hoja al hombro)" % pico1.elbow)

	# ---- amago: la mano en su punto mas alto y la hoja sobre la cabeza ----
	_check(amago.hand.y > pico1.hand.y,
			"amago: la mano sigue subiendo (%.2f -> %.2f)" % [pico1.hand.y, amago.hand.y])
	_check(amago.hand_rel_hips.y > 0.70,
			"amago: la mano %.2f m sobre la cadera (referencia 0.86)" % amago.hand_rel_hips.y)
	_check(amago.tip.y > 2.10,
			"amago: la hoja queda por encima de la cabeza (punta y=%.2f)" % amago.tip.y)
	_check(amago.tip.y > pico1.tip.y,
			"amago: la hoja esta mas alta que en el pico uno (%.2f -> %.2f)"
			% [pico1.tip.y, amago.tip.y])
	_check(amago.elbow > 65.0 and amago.elbow < 125.0,
			"amago: el codo se abre a %.0f grados" % amago.elbow)
	_check(amago.chest_yaw > pico1.chest_yaw + 40.0,
			"amago: el torso ya desenrolla (%.0f -> %.0f grados)"
			% [pico1.chest_yaw, amago.chest_yaw])

	# ---- primer corte: la mano cae, cruza y va adelante ----
	_check(hit1.hand.y < amago.hand.y - DROP_MIN,
			"corte uno: la mano CAE %.2f m desde el amago" % (amago.hand.y - hit1.hand.y))
	_check(hit1.hand_rel_hips.y < 0.12,
			"corte uno: la mano queda a la altura de la cadera (y=%+.2f)"
			% hit1.hand_rel_hips.y)
	_check(hit1.hand_rel_hips.x > 0.10,
			"corte uno: la mano CRUZA el eje a +X (x=%+.2f rel cadera)"
			% hit1.hand_rel_hips.x)
	_check(hit1.hand_rel_hips.x - pico1.hand_rel_hips.x > 0.28,
			"corte uno: cruce lateral de %.2f m desde el pico"
			% (hit1.hand_rel_hips.x - pico1.hand_rel_hips.x))
	_check(hit1.hand_rel_hips.z < -0.20,
			"corte uno: la mano queda adelante del cuerpo (z=%+.2f)"
			% hit1.hand_rel_hips.z)
	_check(hit1.tip.y < 0.50, "corte uno: la hoja queda abajo (punta y=%.2f)" % hit1.tip.y)
	_check(hit1.tip.z < -0.45,
			"corte uno: la hoja barre ADELANTE (punta z=%+.2f)" % hit1.tip.z)
	_check(hit1.tip.y < amago.tip.y - 1.80,
			"corte uno: la hoja baja %.2f m desde el amago" % (amago.tip.y - hit1.tip.y))
	_check(hit1.elbow > 145.0 and hit1.elbow < 178.0,
			"corte uno: el codo se abre a %.0f grados" % hit1.elbow)
	_check(hit1.chest_yaw > 40.0,
			"corte uno: el torso ha cruzado a la izquierda (yaw=%.0f grados)" % hit1.chest_yaw)
	_check(hit1.chest_yaw - pico1.chest_yaw > 100.0,
			"el torso gira %.0f grados entre el pico uno y el corte uno"
			% (hit1.chest_yaw - pico1.chest_yaw))

	# ---- rebote: recogida con la hoja subiendo y la cadera en su punto bajo ----
	_check(rebote.hand_rel_hips.y > hit1.hand_rel_hips.y + 0.15,
			"rebote: la mano se recoge (%.2f -> %.2f sobre la cadera)"
			% [hit1.hand_rel_hips.y, rebote.hand_rel_hips.y])
	_check(rebote.tip.y > hit1.tip.y + 1.20,
			"rebote: la hoja ya vuelve a subir (%.2f -> %.2f)"
			% [hit1.tip.y, rebote.tip.y])
	_check(rebote.tip.y > 1.50 and rebote.tip.y < 2.30,
			"rebote: la hoja se recoge a media altura (punta y=%.2f)" % rebote.tip.y)
	_check(float(CC.HIPS_DROP[REBOUND]) < float(CC.HIPS_DROP[CUT_ONE])
			and float(CC.HIPS_DROP[REBOUND]) < float(CC.HIPS_DROP[PEAK_TWO]),
			"rebote: es el punto mas bajo de la cadera (%.3f m)"
			% float(CC.HIPS_DROP[REBOUND]))
	_check(rebote.chest_yaw > 0.0 and rebote.chest_yaw < hit1.chest_yaw - 20.0,
			"rebote: el torso sigue cruzado pero ya reenrolla (yaw=%.0f grados)"
			% rebote.chest_yaw)

	# ---- pico dos: segundo amague, mas alto y menos coilado ----
	_check(pico2.hand_rel_hips.y > 0.70,
			"pico dos: la mano sube otra vez (%.2f m sobre la cadera)"
			% pico2.hand_rel_hips.y)
	_check(pico2.tip.y > amago.tip.y + 0.05,
			"pico dos: la hoja queda MAS ALTA que en el primer amague (%.2f vs %.2f)"
			% [pico2.tip.y, amago.tip.y])
	_check(pico2.tip.y > 2.40, "pico dos: punta y=%.2f" % pico2.tip.y)
	_check(pico2.chest_yaw < -20.0,
			"pico dos: el torso vuelve a coilarse (yaw=%.0f grados)" % pico2.chest_yaw)
	_check(pico2.chest_yaw > pico1.chest_yaw + 20.0,
			"pico dos: el segundo coilado es menor que el primero (%.0f vs %.0f)"
			% [pico2.chest_yaw, pico1.chest_yaw])

	# ---- segundo corte: vertical, centrado y adelante ----
	_check(hit2.hand_rel_hips.y < 0.12,
			"corte dos: la mano cae otra vez (y=%+.2f)" % hit2.hand_rel_hips.y)
	_check(absf(hit2.hand_rel_hips.x) < 0.15,
			"corte dos: la mano cae CENTRADA (x=%+.2f rel cadera)" % hit2.hand_rel_hips.x)
	_check(hit2.tip.y < 0.30,
			"corte dos: la hoja queda abajo (punta y=%.2f)" % hit2.tip.y)
	_check(hit2.tip.z < -0.90,
			"corte dos: la hoja barre ADELANTE (punta z=%+.2f)" % hit2.tip.z)
	_check(hit2.tip.y < pico2.tip.y - 1.80,
			"corte dos: la hoja baja %.2f m desde el segundo pico" % (pico2.tip.y - hit2.tip.y))
	_check(hit2.elbow > 145.0 and hit2.elbow < 178.0,
			"corte dos: el codo se abre a %.0f grados" % hit2.elbow)
	_check(absf(hit2.chest_yaw) < 20.0,
			"corte dos: el torso golpea casi de frente (yaw=%+.0f grados)" % hit2.chest_yaw)

	# ---- coherencia con el setter de referencia (BonePose) ----
	ap.stop()
	_pose_with_bonepose(CUT_TWO)
	await process_frame
	var ref := _snapshot()
	_check(ref.hand.distance_to(hit2.hand) < TOL,
			"BonePose y las claves coinciden en la mano (d=%.3f)"
			% ref.hand.distance_to(hit2.hand))
	_check(ref.chest.distance_to(hit2.chest) < TOL,
			"BonePose y las claves coinciden en el pecho (d=%.3f)"
			% ref.chest.distance_to(hit2.chest))
	_check(ref.hips.distance_to(hit2.hips) < TOL,
			"BonePose y las claves coinciden en la cadera (d=%.3f)"
			% ref.hips.distance_to(hit2.hips))
	_check(ref.tip.distance_to(hit2.tip) < TOL,
			"BonePose y las claves coinciden en la punta de la hoja (d=%.3f)"
			% ref.tip.distance_to(hit2.tip))
	_reset_all()

	# ---- rigidez del brazo ----
	var r_rest: float = (rest.hand as Vector3).distance_to(rest.shoulder)
	var r_hit: float = (hit2.hand as Vector3).distance_to(hit2.shoulder)
	var pico_reach: float = (pico2.hand as Vector3).distance_to(pico2.shoulder)
	_check(absf(float(hit2.seg_upper) - float(rest.seg_upper)) < 0.005,
			"el humero conserva su longitud (%.3f m)" % float(hit2.seg_upper))
	_check(absf(float(hit2.seg_fore) - float(rest.seg_fore)) < 0.005,
			"el antebrazo conserva su longitud (%.3f m)" % float(hit2.seg_fore))
	_check(r_hit <= r_rest + 0.02,
			"la mano no se sale del brazo (%.3f <= %.3f m)" % [r_hit, r_rest])
	_check(pico_reach < r_rest - 0.05,
			"en el segundo pico el codo acerca la mano (%.3f vs %.3f m)"
			% [pico_reach, r_rest])


func _test_two_peaks() -> void:
	print("\n-- dos tiempos (dos picos de hoja y de mano) --")
	var src := CC.source_animation(sk, skel_path)
	var data := await _sample(src, "scan_src", 81)
	var tip_y: Array = data.tipy
	var hand_y: Array = data.handy
	var t: Array = data.t

	var p1 := _peak(tip_y, 0, 54)
	var p2 := _peak(tip_y, 45, 76)
	var valley := _valley(tip_y, p1[0] + 1, p2[0])
	var after := _valley(tip_y, p2[0] + 1, tip_y.size() - 1)
	print("  punta: pico1 %.2f@%.0f%% | valle %.2f | pico2 %.2f@%.0f%% | 2a caida %.2f"
			% [p1[1], float(t[p1[0]]) * 100.0, valley, p2[1], float(t[p2[0]]) * 100.0, after])
	_check(p1[1] > 2.20, "el primer pico de la hoja llega a %.2f m" % p1[1])
	_check(p2[1] > 2.30, "el segundo pico de la hoja llega a %.2f m" % p2[1])
	_check(p2[1] >= p1[1] - 0.05,
			"el segundo pico NO es mas bajo que el primero (%.2f vs %.2f)" % [p2[1], p1[1]])
	_check(valley < 0.40,
			"entre los dos picos la hoja baja a %.2f m (dos tajos, no uno)" % valley)
	_check(p2[1] - valley > 1.80,
			"el segundo pico sube %.2f m desde el valle" % (p2[1] - valley))
	_check(float(t[p1[0]]) > 0.25 and float(t[p1[0]]) < 0.50,
			"el primer pico cae al %.0f %% del clip" % (float(t[p1[0]]) * 100.0))
	_check(float(t[p2[0]]) > 0.65 and float(t[p2[0]]) < 0.88,
			"el segundo pico cae al %.0f %% del clip" % (float(t[p2[0]]) * 100.0))
	_check(float(t[p2[0]]) - float(t[p1[0]]) > 0.25,
			"los dos picos estan separados %.0f %% del clip"
			% ((float(t[p2[0]]) - float(t[p1[0]])) * 100.0))
	_check(after < 0.20,
			"la segunda caida deja la hoja en %.2f m" % after)
	var count_tip := _count_peaks(tip_y, tip_y.size() / 4, 1.50)
	_check(count_tip == 2,
			"hay exactamente DOS picos de hoja por encima de 1.5 m (%d)" % count_tip)

	var h1 := _peak(hand_y, 0, 54)
	var h2 := _peak(hand_y, 45, 72)
	var hvalley := _valley(hand_y, h1[0] + 1, h2[0])
	var hafter := _valley(hand_y, h2[0] + 1, hand_y.size() - 1)
	print("  mano: pico1 %.2f | valle %.2f | pico2 %.2f | 2a caida %.2f"
			% [h1[1], hvalley, h2[1], hafter])
	_check(h1[1] > 0.60 and h2[1] > 0.60,
			"la mano sube dos veces (%.2f / %.2f m sobre la cadera)" % [h1[1], h2[1]])
	_check(hvalley < 0.15, "entre los dos picos la mano baja a %.2f m" % hvalley)
	_check(hafter < 0.15, "despues del segundo pico la mano vuelve a %.2f m" % hafter)


func _test_difference() -> void:
	print("\n-- diferencia con el clip descendente --")
	var base: Array = DATA.load_all()
	var tech := DATA.by_id(base, "Downward combo")
	var combo := CC.build(sk, skel_path, tech)
	var down := CD.build(sk, skel_path, tech)
	var a := await _sample(combo.anim, "cmp_combo", 61)
	var b := await _sample(down.anim, "cmp_down", 61)
	var sum_h := 0.0
	var sum_t := 0.0
	var max_h := 0.0
	var sum_h2 := 0.0
	var n2 := 0
	var n: int = a.hand.size()
	for i in n:
		var dh: float = (a.hand[i] as Vector3).distance_to(b.hand[i])
		var dt: float = (a.tip[i] as Vector3).distance_to(b.tip[i])
		sum_h += dh
		sum_t += dt
		max_h = maxf(max_h, dh)
		if float(i) / float(n - 1) > 0.5:
			sum_h2 += dh
			n2 += 1
	var mean_h := sum_h / float(n)
	var mean_t := sum_t / float(n)
	var mean_h2 := sum_h2 / float(maxi(n2, 1))
	print("  mano: media %.2f m, max %.2f, segunda mitad %.2f | punta: media %.2f m"
			% [mean_h, max_h, mean_h2, mean_t])
	_check(mean_h > DIFF_MEAN,
			"la mano se separa de media %.2f m (> %.2f) del descendente" % [mean_h, DIFF_MEAN])
	_check(max_h > DIFF_MAX,
			"la separacion maxima de la mano es %.2f m (> %.2f)" % [max_h, DIFF_MAX])
	_check(mean_h2 > DIFF_HALF,
			"en la segunda mitad la mano se separa %.2f m (> %.2f): el segundo golpe"
			% [mean_h2, DIFF_HALF])
	_check(mean_t > DIFF_TIP,
			"la punta de la hoja se separa de media %.2f m (> %.2f)" % [mean_t, DIFF_TIP])
	var combo_peaks := _count_peaks(a.tipy, a.tipy.size() / 4, 1.50)
	var down_peaks := _count_peaks(b.tipy, b.tipy.size() / 4, 1.50)
	_check(combo_peaks == 2 and down_peaks == 1,
			"el combo tiene 2 picos de hoja y el descendente %d" % down_peaks)


func _test_ground() -> void:
	print("\n-- cadera y pies plantados --")
	var src := CC.source_animation(sk, skel_path)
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
	var lowest := 0.0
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
		lowest = minf(lowest, hp.y - hips0.y)
	print("  tobillos %.3f m | punta %.3f | deriva pie %.3f | cadera horiz %.5f | cadera baja %.3f"
			% [worst_ankle, worst_toe, worst_slide, worst_hips_h, lowest])
	_check(worst_ankle < ANKLE_TOL,
			"tobillos a < %.0f cm de su altura de reposo (peor %.3f m)"
			% [ANKLE_TOL * 100.0, worst_ankle])
	_check(worst_toe < TOE_MAX,
			"ninguna punta se hunde ni se despega (peor y=%.3f)" % worst_toe)
	_check(worst_slide < FOOT_SLIDE,
			"los pies no deslizan (peor deriva %.3f m)" % worst_slide)
	_check(worst_hips_h < 1e-4,
			"la cadera solo baja (desplazamiento horizontal %.5f m)" % worst_hips_h)
	_check(lowest < -0.15,
			"la cadera absorbe de verdad (baja %.3f m en el rebote)" % lowest)


func _test_retime() -> void:
	print("\n-- retiming (dos golpes) --")
	var base: Array = DATA.load_all()
	var real := DATA.by_id(base, "Downward combo")
	_check(int(real.get("combo_hits", 0)) == 2,
			"el CSV dice que Downward combo tiene combo_hits=2")
	_check(CC.is_combo(real), "Downward combo se reconoce como combo")
	var cut := DATA.by_id(base, "Downward cut")
	_check(not CC.is_combo(cut), "Downward cut NO se reconoce como combo")

	var clip := CC.build(sk, skel_path, real)
	_check(bool(clip.valid), "el retimer de la tecnica es valido")
	var anim: Animation = clip.anim
	_check(absf(anim.length - float(clip.duration)) < 0.002,
			"duracion == playback medido (%.3f vs %.3f)" % [anim.length, clip.duration])
	_check(absf(float(real.playback_s) - 1.444) < 0.002,
			"Downward combo dura su playback_s (%.3f)" % float(real.playback_s))
	_check(anim.get_track_count() == 13, "el retimeado conserva los 13 tracks")
	var rtm = clip.retimer
	_check(rtm.src_marks.size() == 8, "8 marcas de origen (dos golpes): %d"
			% rtm.src_marks.size())
	var hesitate := float(real.phases.hesitate_s)
	var impact := float(real.phases.impact_s)
	var impact2 := float(real.phases.impact2_s)
	var playback := float(real.playback_s)
	_check(rtm.dst_marks.size() == 8, "8 marcas de destino")
	_check(absf(float(rtm.dst_marks[1]) - 0.55 * hesitate) < 0.002,
			"el pico cae en 0.55 x hesitate = %.3f s" % (0.55 * hesitate))
	_check(absf(float(rtm.dst_marks[2]) - hesitate) < 0.002,
			"el amago cae en el hesitate (%.3f)" % hesitate)
	_check(absf(float(rtm.dst_marks[3]) - impact) < 0.002,
			"el PRIMER corte cae en impact_s (%.3f)" % impact)
	_check(absf(float(rtm.dst_marks[6]) - impact2) < 0.002,
			"el SEGUNDO corte cae en impact2_s (%.3f)" % impact2)
	_check(float(rtm.dst_marks[3]) < float(rtm.dst_marks[4])
			and float(rtm.dst_marks[4]) < float(rtm.dst_marks[5])
			and float(rtm.dst_marks[5]) < float(rtm.dst_marks[6]),
			"rebote y pico dos caen ENTRE los dos impactos")
	_check(absf(float(rtm.dst_marks[7]) - playback) < 0.002,
			"la recuperacion cae en playback_s (%.3f)" % playback)

	# las dos poses de golpe sobreviven al retimeado
	_install("ret", anim)
	ap.play("ret")
	ap.pause()
	await _seek(impact)
	var hit1 := _snapshot()
	await _seek(impact2)
	var hit2 := _snapshot()
	print("  corte1 retimeado: mano y=%+.2f | punta y=%.2f z=%+.2f"
			% [hit1.hand_rel_hips.y, hit1.tip.y, hit1.tip.z])
	print("  corte2 retimeado: mano x=%+.2f y=%+.2f | punta y=%.2f z=%+.2f"
			% [hit2.hand_rel_hips.x, hit2.hand_rel_hips.y, hit2.tip.y, hit2.tip.z])
	_check(hit1.hand_rel_hips.y < 0.12 and hit1.tip.z < -0.45,
			"la pose del primer corte se conserva en impact_s")
	_check(absf(hit2.hand_rel_hips.x) < 0.15 and hit2.tip.z < -0.90,
			"la pose del segundo corte se conserva en impact2_s")
	await _seek(0.55 * hesitate)
	_check(_tip().y > BLADE_UP, "pico conservado tras retimear: hoja arriba (y=%.2f)"
			% _tip().y)

	var mono := true
	for ti in anim.get_track_count():
		var prev_t := -INF
		for k in anim.track_get_key_count(ti):
			var kt := anim.track_get_key_time(ti, k)
			if kt < prev_t - 1e-9:
				mono = false
			prev_t = kt
	_check(mono, "claves monotonas en todos los tracks")

	var uni := CC.uniform_variant(clip)
	var utimes := _key_times(uni, 0)
	_check(utimes.size() == 8, "control uniforme: 8 claves (%d)" % utimes.size())
	if utimes.size() == 8:
		_check(absf(float(utimes[1]) - 1.444 / 7.0) < 0.002
				and absf(float(utimes[7]) - 1.444) < 0.002,
				"control uniforme: reparte 0..playback en 8 partes (%.3f / %.3f)"
				% [float(utimes[1]), float(utimes[7])])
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

	# una tecnica de UN golpe se recorta al primer tiempo
	var one := CC.build(sk, skel_path, cut)
	_check(not CC.is_combo(cut) and one.retimer.src_marks.size() == 5,
			"Downward cut usa el recorte de un golpe (5 marcas: %d)"
			% one.retimer.src_marks.size())
	_check(absf(float(one.anim.length) - float(cut.playback_s)) < 0.002,
			"Downward cut dura su playback_s (%.3f) sin segundo golpe"
			% float(one.anim.length))
	var one_scan := await _sample(one.anim, "one", 61)
	_check(_count_peaks(one_scan.tipy, one_scan.tipy.size() / 4, 1.50) == 1,
			"el recorte de un golpe deja UN solo pico de hoja (%d)"
			% _count_peaks(one_scan.tipy, one_scan.tipy.size() / 4, 1.50))

	# las 44 tecnicas del CSV: clip valido, monotono, duracion y pico
	var techs: Array = DATA.load_all()
	var bad := 0
	var bad_mono := 0
	var bad_len := 0
	var bad_peak := 0
	var combos := 0
	for t in techs:
		var c := CC.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		if CC.is_combo(t):
			combos += 1
		var p: Dictionary = t.phases
		var h := maxf(float(p.get("hesitate_s", 0.0)), 0.001)
		if absf(float(c.retimer.dst_marks[1]) - 0.55 * h) >= 0.002:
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
	print("  tecnicas=%d  combos=%d  invalidas=%d  no-monotonas=%d  longitud_mal=%d  pico_mal=%d"
			% [techs.size(), combos, bad, bad_mono, bad_len, bad_peak])
	_check(techs.size() >= 40, "se cargaron las tecnicas del CSV (%d)" % techs.size())
	_check(combos >= 1, "al menos una tecnica del CSV declara combo_hits >= 2 (%d)" % combos)
	_check(bad == 0 and bad_mono == 0 and bad_len == 0 and bad_peak == 0,
			"las 44 tecnicas se retimean sin romper el clip combo")


# --- utilidades -------------------------------------------------------------

## Muestrea `anim` en `n` tiempos normalizados y devuelve t, tip, hand, tipy, handy.
func _sample(anim: Animation, name: String, n: int) -> Dictionary:
	_install(name, anim)
	ap.play(name)
	ap.pause()
	var out := {"t": [], "tip": [], "hand": [], "tipy": [], "handy": []}
	for i in n:
		var tn := 1.0 if n <= 1 else float(i) / float(n - 1)
		await _seek(float(anim.length) * tn)
		var h := _hand_rel_hips()
		var tp := _tip()
		(out["t"] as Array).append(tn)
		(out["hand"] as Array).append(h)
		(out["tip"] as Array).append(tp)
		(out["handy"] as Array).append(h.y)
		(out["tipy"] as Array).append(tp.y)
	return out


## Indice y valor del mayor `arr[i]` con i en [from, to].
func _peak(arr: Array, from: int, to: int) -> Array:
	var best := clampi(from, 0, arr.size() - 1)
	for i in range(maxi(from, 0), mini(to, arr.size() - 1) + 1):
		if float(arr[i]) > float(arr[best]):
			best = i
	return [best, float(arr[best])]


## Menor `arr[i]` con i en [from, to].
func _valley(arr: Array, from: int, to: int) -> float:
	var best := INF
	for i in range(maxi(from, 0), mini(to, arr.size() - 1) + 1):
		best = minf(best, float(arr[i]))
	return best


## Cuenta maximos locales por encima de `umbral` separados por `gap` muestras.
func _count_peaks(arr: Array, gap: int, umbral: float) -> int:
	var count := 0
	var last := -gap
	for i in range(1, arr.size() - 1):
		var y := float(arr[i])
		if y > umbral and y > float(arr[i - 1]) and y >= float(arr[i + 1]):
			if i - last >= gap:
				count += 1
			last = i
	return count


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
	var p := CC.source_pose(index)
	var y := CC.source_yaw(index)
	for bone_name in p:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.set_angles(sk, b, float(p[bone_name]), float(y.get(bone_name, 0.0)))
	BP.translate_bone(sk, hips, CC.source_hips_drop(index))


func _reset_all() -> void:
	for bone_name in CC.ANGLES:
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
				and String(a.track_get_path(ti)).ends_with(CC.BONE_HIPS):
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
