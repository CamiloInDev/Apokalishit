extends SceneTree
## Test headless del clip de HUESO (game/scripts/bone_clip.gd).
##
##   godot --headless --path game -s scripts/test_bone_clip.gd
##
## Comprueba lo que el arco de nodos de `swing_clip.gd` no podia dar:
##   1. el value de cada clave es la rotacion local COMPLETA (rest * R): con
##      angulo 0 el esqueleto queda en reposo, no desplazado;
##   2. el AnimationPlayer reproduce el clip sobre los huesos de verdad;
##   3. la coreografia de la hoja: sube en el amago y golpea al frente;
##   4. el retiming conserva la pose de impacto y recorta la duracion.

const MODEL := "res://assets/models/m0_mannequin.glb"
const BC := preload("res://scripts/bone_clip.gd")
const BP := preload("res://scripts/bone_pose.gd")

const TOL := 0.02

var failures := 0
var model_root: Node3D
var sk: Skeleton3D
var katana: MeshInstance3D
var ap: AnimationPlayer
var skel_path := ""
var upper := -1
var fore := -1
var hand := -1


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
	_check(src.get_track_count() == 9, "9 tracks (brazo 3 + torso 2 + piernas 4): %d"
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


func _test_source_poses() -> void:
	print("\n-- poses del clip de origen --")
	# referencia con el setter ya verificado en test_arm.gd (BonePose), sobre
	# TODOS los huesos que anima el clip (cuerpo completo)
	ap.stop()
	_pose_with_bonepose(2)
	await process_frame
	var ref_hand := _hand_pos()
	var ref_chest := _bone_pos("chest")
	var ref_foot_r := _bone_pos("foot.R")
	var ref_foot_l := _bone_pos("foot.L")
	_reset_all()

	var src := BC.source_animation(sk, skel_path)
	_install("src", src)
	ap.play("src")

	await _seek(0.0, "rest")
	var shoulder := sk.get_bone_global_pose(upper).origin
	var h0 := _hand_pos()
	var foot0 := _bone_pos("foot.R")
	_check(h0.distance_to(ref_hand) > 0.01, "la pose de impacto difiere del reposo")
	_check(h0.y < shoulder.y - 0.2, "reposo: la mano cuelga (dy=%+.2f)" % (h0.y - shoulder.y))
	_check(absf(h0.z - shoulder.z) < 0.1, "reposo: brazo en el plano del cuerpo (dz=%+.2f)"
			% (h0.z - shoulder.z))
	_check(absf(_bone_pos("chest").z) < 0.01, "reposo: torso derecho")

	await _seek(0.40, "raised")
	var h_up := _hand_pos()
	_check(h_up.y > shoulder.y - 0.12, "amago: mano a la altura del hombro o mas arriba (dy=%+.2f)"
			% (h_up.y - shoulder.y))
	_check(h_up.z > shoulder.z, "amago: mano atras (+Z) (dz=%+.2f)" % (h_up.z - shoulder.z))
	_check(_bone_pos("chest").z > 0.015, "amago: el torso va atras (dz=%+.2f)"
			% _bone_pos("chest").z)
	var foot_up_r := _bone_pos("foot.R")
	_check(foot_up_r.y < 0.16, "amago: el pie no se despega (y=%.2f)" % foot_up_r.y)

	await _seek(0.65, "struck")
	var h_hit := _hand_pos()
	_check(h_hit.z < shoulder.z - 0.15, "impacto: mano adelante (dz=%+.2f)"
			% (h_hit.z - shoulder.z))
	_check(h_hit.y < shoulder.y, "impacto: mano baja (dy=%+.2f)" % (h_hit.y - shoulder.y))
	var chest := _bone_pos("chest")
	_check(chest.z < -0.03, "impacto: el torso se inclina adelante (dz=%+.2f)" % chest.z)
	var foot_r := _bone_pos("foot.R")
	var foot_l := _bone_pos("foot.L")
	_check(foot_r.z < foot0.z - 0.08, "impacto: el pie derecho avanza (dz=%+.2f)"
			% (foot_r.z - foot0.z))
	_check(foot_l.z > foot0.z + 0.04, "impacto: el pie izquierdo queda atras (dz=%+.2f)"
			% (foot_l.z - foot0.z))
	_check(foot_r.y < 0.16 and foot_l.y < 0.16, "impacto: los pies no se despegan (y=%.2f / %.2f)"
			% [foot_r.y, foot_l.y])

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

	# rigidez: el brazo no se estira. Se mide contra el hombro EN LA MISMA POSE
	# (con el torso inclinado el hombro ya no esta donde estaba en reposo).
	var shoulder_hit := sk.get_bone_global_pose(upper).origin
	var r0 := h0.distance_to(shoulder)
	var r2 := h_hit.distance_to(shoulder_hit)
	_check(absf(r2 - r0) < TOL, "el brazo no se estira (r: %.3f / %.3f)" % [r0, r2])


func _test_blade() -> void:
	print("\n-- coreografia de la hoja --")
	var src := BC.source_animation(sk, skel_path)
	_install("src2", src)
	ap.play("src2")

	await _seek(0.0, "rest")
	var box_rest := _katana_box()
	var punta_rest := _punta(box_rest, _hand_pos())
	var grip_rest := _hand_pos()
	_check(punta_rest.y < grip_rest.y, "reposo: la punta queda por debajo del puño (dy=%+.2f)"
			% (punta_rest.y - grip_rest.y))

	await _seek(0.40, "raised")
	var punta_up := _punta(_katana_box(), _hand_pos())
	_check(punta_up.y > punta_rest.y + 0.25,
			"amago: la hoja SUBE respecto al reposo (+%.2f m)" % (punta_up.y - punta_rest.y))

	await _seek(0.65, "struck")
	var punta_hit := _punta(_katana_box(), _hand_pos())
	_check(punta_hit.z < -0.4, "impacto: la punta va adelante (z=%+.2f)" % punta_hit.z)
	_check(punta_hit.y > 0.8 and punta_hit.y < 1.8,
			"impacto: la punta queda a altura de golpe (y=%.2f)" % punta_hit.y)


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
	_check(anim.get_track_count() == 9, "el retimeado conserva los 9 tracks de hueso")

	_install("ret", anim)
	ap.play("ret")

	# en el instante de impacto la pose debe ser la de "struck"
	await _seek(0.41, "impacto retimeado")
	var h_ret := _hand_pos()
	var puntas := _punta(_katana_box(), h_ret)
	_check(puntas.z < -0.4, "pose de impacto conservada tras retimear (z=%+.2f)" % puntas.z)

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
	_check(stimes.size() == 4, "tecnica lenta: 4 claves (impacto > 1 s): %d" % stimes.size())
	if stimes.size() == 4:
		_check(absf(stimes[2] - 1.133) < 0.002,
				"tecnica lenta: la clave del impacto cae en 1.133 (%.3f)" % stimes[2])
		_check(absf(stimes[3] - 1.5) < 0.002,
				"tecnica lenta: la recuperacion cae en 1.5 (%.3f)" % stimes[3])

	var uni := BC.uniform_variant(slow_clip)
	var utimes := _key_times(uni, 0)
	_check(utimes.size() == 4, "control uniforme: 4 claves (%d)" % utimes.size())
	if utimes.size() == 4:
		_check(absf(utimes[1] - 0.5) < 0.002, "control uniforme: 1/3 de 1.5 s (%.3f)" % utimes[1])
		_check(absf(utimes[2] - 1.0) < 0.002, "control uniforme: 2/3 de 1.5 s (%.3f)" % utimes[2])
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
	_check(same, "el control A/B usa las MISMAS poses (solo cambia el tiempo)")

	# tecnica que TERMINA en el impacto (`playback == impact`): el retimer tiene
	# 3 marcas y el control uniforme tambien. Si el control llevara las 4, el A/B
	# compararia contenido (con recuperacion) ademas de tiempo.
	var cut := {
		"id": "CUT",
		"phases": {"hesitate_s": 0.30, "impact_s": 0.60},
		"playback_s": 0.60,
	}
	var cut_clip := BC.build(sk, skel_path, cut)
	_check(cut_clip.retimer.src_marks.size() == 3,
			"clip que termina en el impacto: 3 marcas (%d)"
			% cut_clip.retimer.src_marks.size())
	var cut_uni := BC.uniform_variant(cut_clip)
	var ctimes := _key_times(cut_uni, 0)
	_check(ctimes.size() == 3, "control de 3 marcas: 3 claves (%d)" % ctimes.size())
	if ctimes.size() == 3:
		_check(absf(ctimes[1] - 0.30) < 0.002,
				"control de 3 marcas: la mitad en 0.30 (%.3f)" % ctimes[1])
		_check(absf(ctimes[2] - 0.60) < 0.002,
				"control de 3 marcas: el final en 0.60 (%.3f)" % ctimes[2])


func _seek(t: float, label: String) -> void:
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


func _bone_pos(bone_name: String) -> Vector3:
	var b := sk.find_bone(bone_name)
	return sk.get_bone_global_pose(b).origin if b >= 0 else Vector3.ZERO


## Aplica una pose del clip con el setter de referencia (BonePose), hueso a hueso.
func _pose_with_bonepose(index: int) -> void:
	var p := BC.source_pose(index)
	for bone_name in p:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.rotate_bone(sk, b, float(p[bone_name]))


func _reset_all() -> void:
	for bone_name in BC.ANGLES:
		var b := sk.find_bone(String(bone_name))
		if b >= 0:
			BP.reset_bone(sk, b)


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
