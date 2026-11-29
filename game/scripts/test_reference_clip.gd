extends SceneTree
## Test STANDALONE del clip de referencia retargeteado (prueba de concepto).
##
##   godot --headless --path game -s scripts/test_reference_clip.gd
##
## NO esta en `scripts/game.ps1`: el JSON de entrada es un volcado LOCAL de un
## mod de Kenshi (`re/kenshi/reference/`, ignorado por git) que la mayoria de
## maquinas no tiene. Si falta, el test sale 0 diciendo "referencia no
## disponible": no es un fallo del proyecto, es que no hay nada que medir.
##
## Que comprueba (si el volcado esta):
##   1. `reference_clip.gd` construye un `Animation` con un track ROTATION_3D por
##      cada hueso del mapeo (19 de 20: `root` no se anima a proposito) mas uno
##      POSITION_3D de altura de cadera; cada path apunta a un hueso real.
##   2. La duracion del clip es la medida (±0.02 s) y las claves son monotonas.
##   3. La mano derecha DESCRIBE UN ARCO: > 0.3 m de desplazamiento respecto a
##      la cadera. Es lo que el clip propio (`bone_clip.gd`) da con una tabla de
##      angulos; aqui el recorrido sale de los keyframes del mod.
##   4. El brazo no se rompe: los segmentos conservan su longitud, el codo queda
##      en un rango humano (20-175 grados) y la mano nunca se mete en el hombro
##      (<0.15 m). Un codo de 41 grados NO es un fallo: el guardia de katana de
##      MCA dobla igual (medido en el propio clip, ver docs/anim-retarget.md).
##   5. El clip esta EN EL SITIO: la cadera no se desplaza en horizontal (la
##      raiz horneada de MCA, 1,5-1,7 m, se quito en el volcado). Si se conserva
##      su descenso vertical (0,07-0,37 m), que es lo que mantiene los pies en
##      el suelo al doblar las rodillas.
##   6. Direccion del gesto, por clip: zangeki1 baja la mano >0.4 m y termina
##      adelante (-Z); kiriharai barre en lateral (x) >0.4 m.
##
## Lo que NO comprueba: que la pose se vea bonita. Esto es una referencia para
## mirar y medir, no un clip del juego (docs/anim-retarget.md).

const MODEL := "res://assets/models/m0_mannequin.glb"
const RC := preload("res://scripts/reference_clip.gd")

## Clips con su comprobacion de direccion. El umbral sale de la medida del
## volcado: la mano recorre 3.4/3.0 m y se desplaza 0.75/0.67 m de la cadera.
const CLIPS := {
	"katana_zangeki1": {
		"kind": "descendente",
		"drop_m": 0.40,     # de su punto mas alto al mas bajo (medido 0.87)
		"forward_m": 0.10,  # el punto mas bajo, adelante (-Z) de la cadera
	},
	"katana_kiriharai": {
		"kind": "lateral",
		"lateral_m": 0.40,  # recorrido en x (medido 0.89)
	},
}

const ARC_MIN := 0.30
const DUR_TOL := 0.02
const ELBOW_MIN := 20.0
const ELBOW_MAX := 175.0
const HAND_MIN := 0.15

var failures := 0
var model_root: Node3D
var sk: Skeleton3D
var skel_path := ""


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var any := false
	for clip in CLIPS:
		if not RC.available(clip):
			print("[--] referencia no disponible: %s" % RC.reference_path(clip))
			continue
		any = true
		await _test_clip(String(clip), CLIPS[clip])
	if not any:
		print("\n== REFERENCIA NO DISPONIBLE (nada que comprobar) ==")
		print("   Falta el volcado local. Se regenera con:")
		print("     python scripts/retarget_mca.py")
		print("   (necesita el mod 1975098793 de Kenshi; no se versiona)")
		quit(0)
		return
	if failures == 0:
		print("\n== CLIP DE REFERENCIA OK ==")
	else:
		print("\n== FALLOS CLIP DE REFERENCIA: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_clip(clip: String, expect: Dictionary) -> void:
	print("\n== %s (%s) ==" % [clip, expect.kind])
	var data := RC.load_clip(clip)
	if data.is_empty():
		_fail("%s: el volcado no se puede leer" % clip)
		return
	_check_model()
	if sk == null:
		return

	var anim := RC.build(sk, skel_path, data)
	var duration := float(data.get("duration_s", 0.0))
	var mapped: Dictionary = data.get("mapping", {})

	# ---- 1. tracks -----------------------------------------------------------
	var rot_tracks := 0
	var pos_tracks := 0
	var names: Array[String] = []
	var bad_path := 0
	var mono := true
	var last_t := 0.0
	for ti in anim.get_track_count():
		var type := anim.track_get_type(ti)
		if type == Animation.TYPE_ROTATION_3D:
			rot_tracks += 1
		elif type == Animation.TYPE_POSITION_3D:
			pos_tracks += 1
		var bone_name := String(anim.track_get_path(ti)).get_slice(":", 1)
		if type == Animation.TYPE_ROTATION_3D:
			names.append(bone_name)
		if sk.find_bone(bone_name) < 0:
			bad_path += 1
		var prev_t := -INF
		for k in anim.track_get_key_count(ti):
			var t := anim.track_get_key_time(ti, k)
			if t < prev_t - 1e-9:
				mono = false
			prev_t = t
			last_t = maxf(last_t, t)
	_check(rot_tracks == mapped.size(),
			"%d tracks ROTATION_3D, uno por hueso mapeado (%d)"
			% [rot_tracks, mapped.size()])
	_check(pos_tracks == 1, "1 track POSITION_3D: la altura de la cadera (%d)" % pos_tracks)
	_check(bad_path == 0, "todos los paths apuntan a un hueso del rig (malos: %d)" % bad_path)
	var missing: Array[String] = []
	for bone_name in mapped.keys():
		if not names.has(String(bone_name)):
			missing.append(String(bone_name))
	_check(missing.is_empty(), "estan los 19 huesos mapeados (%s)"
			% ("faltan: " + ", ".join(missing) if not missing.is_empty() else "ninguno falta"))
	_check(not mapped.has("root"), "`root` NO se anima (la raiz horneada se quito)")
	_check(mono, "claves monotonas en todos los tracks")

	# ---- 2. duracion ---------------------------------------------------------
	_check(absf(anim.length - duration) < DUR_TOL,
			"duracion del clip = la medida (%.3f vs %.3f s, tol %.2f)"
			% [anim.length, duration, DUR_TOL])
	_check(absf(last_t - duration) < DUR_TOL,
			"la ultima clave cae en la duracion (%.3f)" % last_t)

	# ---- reproduce y mide ----------------------------------------------------
	var ap := AnimationPlayer.new()
	model_root.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	ap.get_animation_library("").add_animation("ref", anim)
	ap.play("ref")
	ap.pause()

	var hips := sk.find_bone("hips")
	var shoulder := sk.find_bone("upperarm.R")
	var elbow := sk.find_bone("forearm.R")
	var hand := sk.find_bone("hand.R")
	var hips_rest := sk.get_bone_global_rest(hips).origin
	var upper_len := _seg("upperarm.R", "forearm.R")
	var fore_len := _seg("forearm.R", "hand.R")
	var reach := upper_len + fore_len

	var n := 48
	var pts: Array[Vector3] = []
	var path := 0.0
	var min_elbow := 999.0
	var max_elbow := -999.0
	var min_hand := 999.0
	var worst_hips_h := 0.0
	var hips_dy_min := 0.0
	var hips_dy_max := 0.0
	var foot_min := 99.0
	var foot_max := -99.0
	var worst_seg := 0.0
	for i in n + 1:
		ap.seek(anim.length * float(i) / float(n), true)
		await process_frame
		var h := sk.get_bone_global_pose(hand).origin
		var s := sk.get_bone_global_pose(shoulder).origin
		var e := sk.get_bone_global_pose(elbow).origin
		var hp := sk.get_bone_global_pose(hips).origin
		var rel := h - hp
		if i > 0:
			path += (rel - pts[i - 1]).length()
		pts.append(rel)
		var elbow_deg := rad_to_deg((s - e).angle_to(h - e))
		min_elbow = minf(min_elbow, elbow_deg)
		max_elbow = maxf(max_elbow, elbow_deg)
		min_hand = minf(min_hand, h.distance_to(s))
		worst_hips_h = maxf(worst_hips_h,
				Vector2(hp.x - hips_rest.x, hp.z - hips_rest.z).length())
		hips_dy_min = minf(hips_dy_min, hp.y - hips_rest.y)
		hips_dy_max = maxf(hips_dy_max, hp.y - hips_rest.y)
		for fb in ["foot.R", "foot.L"]:
			var fy := sk.get_bone_global_pose(sk.find_bone(fb)).origin.y
			foot_min = minf(foot_min, fy)
			foot_max = maxf(foot_max, fy)
		worst_seg = maxf(worst_seg, absf(_seg("upperarm.R", "forearm.R") - upper_len))
		worst_seg = maxf(worst_seg, absf(_seg("forearm.R", "hand.R") - fore_len))

	var disp := 0.0
	for p in pts:
		disp = maxf(disp, p.distance_to(pts[0]))

	# ---- 3. la mano describe un arco -----------------------------------------
	_check(disp > ARC_MIN,
			"la mano se desplaza %.3f m respecto a la cadera (> %.2f)" % [disp, ARC_MIN])
	_check(path > ARC_MIN, "recorrido de la mano %.2f m" % path)

	# ---- 4. el brazo no se rompe ---------------------------------------------
	_check(worst_seg < 0.005,
			"humero y antebrazo conservan su longitud (desvio max %.4f m)" % worst_seg)
	_check(min_elbow > ELBOW_MIN and max_elbow < ELBOW_MAX,
			"el codo se queda en rango humano (%.1f..%.1f grados)" % [min_elbow, max_elbow])
	_check(min_hand > HAND_MIN,
			"la mano nunca se mete en el hombro (%.3f m, alcance %.3f)" % [min_hand, reach])
	_check(min_hand <= reach, "la mano no se sale del brazo (%.3f <= %.3f)"
			% [min_hand, reach])

	# ---- 5. en el sitio ------------------------------------------------------
	_check(worst_hips_h < 1e-4,
			"la cadera no se desplaza en horizontal (%.5f m): raiz horneada quitada"
			% worst_hips_h)
	_check(hips_dy_min > -0.50 and hips_dy_max < 0.02,
			"la cadera solo baja (%.3f..%.3f m): el descenso de MCA se conserva"
			% [hips_dy_min, hips_dy_max])
	_check(foot_min > -0.02 and foot_max < 0.35,
			"los pies ni flotan ni se hunden (y %.3f..%.3f, rest 0.10)"
			% [foot_min, foot_max])

	# ---- 6. direccion del gesto ----------------------------------------------
	var ys: Array[float] = []
	var xs: Array[float] = []
	var zs: Array[float] = []
	for p in pts:
		ys.append(p.y)
		xs.append(p.x)
		zs.append(p.z)
	var max_y: float = ys.max()
	var min_y: float = ys.min()
	var max_x: float = xs.max()
	var min_x: float = xs.min()
	var max_z: float = zs.max()
	var min_z: float = zs.min()
	var low_i := ys.find(min_y)
	if expect.kind == "descendente":
		_check(max_y - min_y > float(expect.drop_m),
				"corte descendente: la mano cae %.2f m (> %.2f)"
				% [max_y - min_y, float(expect.drop_m)])
		_check(pts[low_i].z < -float(expect.forward_m),
				"corte descendente: el punto bajo queda adelante (z=%+.2f)" % pts[low_i].z)
	else:
		_check(max_x - min_x > float(expect.lateral_m),
				"barrido lateral: la mano cruza %.2f m en x (> %.2f)"
				% [max_x - min_x, float(expect.lateral_m)])

	print("  recorrido %.2f m | desplazamiento %.3f m | x %.2f..%.2f | y %.2f..%.2f | z %.2f..%.2f"
			% [path, disp, min_x, max_x, min_y, max_y, min_z, max_z])
	print("  cadera %.3f..%.3f m | pies y %.3f..%.3f | codo %.1f..%.1f grados"
			% [hips_dy_min, hips_dy_max, foot_min, foot_max, min_elbow, max_elbow])
	ap.queue_free()


func _check_model() -> void:
	if sk != null:
		return
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("el modelo no trae Skeleton3D")
		return
	skel_path = String(model_root.get_path_to(sk))


func _seg(a: String, b: String) -> float:
	var ba := sk.find_bone(a)
	var bb := sk.find_bone(b)
	if ba < 0 or bb < 0:
		return 0.0
	return sk.get_bone_global_pose(ba).origin.distance_to(sk.get_bone_global_pose(bb).origin)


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
