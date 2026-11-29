extends SceneTree
## Test STANDALONE del volcado numerico y de la comparacion de clips.
##
##   godot --headless --path game -s scripts/test_compare_clips.gd
##
## NO esta en `scripts/game.ps1` (igual que `test_reference_clip.gd`): parte de
## sus comprobaciones necesitan los volcados locales de `re/kenshi/reference/`
## (ignorados por git) y del volcado del mod de referencia, que la mayoria de
## maquinas no tiene. Las invariantes del clip se comprueban SIEMPRE contra el
## clip construido en memoria; si faltan los volcados, se salta esa parte y el
## test sigue saliendo 0 ("no disponible").
##
## Que comprueba:
##   1. Los tres clips (`BoneClip`, `ClipLateral`, `ClipDownward`) se construyen
##      con una tecnica real de `game/data/combat.json`, el retimer es valido y
##      la duracion es > 0.
##   2. Cada muestreo trae EXACTAMENTE 41 tiempos normalizados, monotonos, de 0
##      a 1; todas las medidas son finitas y caen en rangos fisicos; el clip no
##      es degenerado (el brazo se separa del rest y la mano se mueve).
##   3. Los huesos del volcado existen en el rig, traen 41 claves con `t`
##      monotonos y cuaterniones unitarios.
##   4. Si estan los JSON (`ours_*.json`): 41 muestras, medidas finitas, mano con
##      41 filas y la MISMA duracion que el clip en memoria (el volcado no esta
##      viejo).
##   5. Si estan los volcados de la referencia (`mca_*_rig.json`): se pueden
##      medir y se imprime la lista de articulaciones fuera de umbral. Esa lista
##      es INFORMATIVA: un delta grande entre dos clips distintos es un
##      resultado medido, no un fallo de la herramienta (el veredicto vive en
##      `scripts/compare_clips.py`, que tiene `--strict`).

const MODEL := "res://assets/models/m0_mannequin.glb"
const BC := preload("res://scripts/bone_clip.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const CD := preload("res://scripts/clip_downward.gd")
const RC := preload("res://scripts/reference_clip.gd")
const CM := preload("res://scripts/clip_measure.gd")

const SAMPLES := 41
const DUR_TOL := 1e-6
const MIN_SWING_DEG := 20.0
const MIN_HAND_TRAVEL_M := 0.20
const MAX_HAND_REACH_M := 1.2
const QUAT_TOL := 1e-3

## Mismas especificaciones que `dump_our_clips.gd`: un clip propio, la tecnica
## que lo retimea y el volcado de la referencia con el que se compara.
const SPECS := [
	{"clip": "sagital", "stroke": "sagital", "technique": "Downward cut",
		"reference": "katana_zangeki1"},
	{"clip": "lateral", "stroke": "lateral", "technique": "Cut left",
		"reference": "katana_kiriharai"},
	{"clip": "downward", "stroke": "descendente", "technique": "Downward cut",
		"reference": "katana_zangeki1"},
]

## Rangos fisicos de las medidas (grados / metros). Un valor fuera de aqui es un
## error de medida, no una diferencia entre clips.
const RANGES := {
	"shoulder_swing_deg": [0.0, 180.0],
	"shoulder_pitch_deg": [-180.0, 180.0],
	"elbow_deg": [-180.0, 180.0],
	"torso_pitch_deg": [-90.0, 90.0],
	"torso_yaw_deg": [-180.0, 180.0],
	"knee_R_deg": [-180.0, 30.0],
	"knee_L_deg": [-180.0, 30.0],
	"hip_pitch_R_deg": [-180.0, 180.0],
	"hand_height_m": [-1.0, 1.5],
	"hand_forward_m": [-1.5, 1.5],
	"hand_lateral_m": [-1.5, 1.5],
	"stance_width_m": [0.0, 1.5],
	"step_m": [-2.5, 2.5],
	"hips_drop_m": [-0.6, 0.1],
}

## Umbrales del veredicto (los mismos de `scripts/compare_clips.py`, que es el
## que imprime la tabla). Aqui solo se listan las articulaciones que fallan.
const HARD := {
	"shoulder_swing_deg": 10.0,
	"torso_pitch_deg": 10.0,
	"torso_yaw_deg": 10.0,
	"knee_R_deg": 15.0,
	"step_m": 0.10,
}

var failures := 0
var checks := 0
var model_root: Node3D
var sk: Skeleton3D
var skel_path := ""
var ap: AnimationPlayer
var rest := {}


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	print("== test_compare_clips ==")
	var techniques := _techniques()
	if not _check_model():
		_finish()
		return
	rest = CM.rest_positions(sk)
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())

	var out_dir := RC.reference_dir()
	var any_dump := false
	for spec in SPECS:
		var tech: Dictionary = techniques.get(String(spec.technique), {})
		_check(not tech.is_empty(), "%s: la tecnica %s existe"
				% [spec.clip, spec.technique])
		if tech.is_empty():
			continue
		var built := _build(String(spec.stroke), tech)
		var anim: Animation = built.get("anim")
		_check(anim != null and anim.get_track_count() > 0,
				"%s: el clip se construye (%d tracks)"
				% [spec.clip, anim.get_track_count() if anim != null else 0])
		if anim == null or anim.get_track_count() == 0:
			continue
		_check(bool(built.valid) and float(built.duration) > 0.0,
				"%s: retimer valido y duracion %.3f s"
				% [spec.clip, float(built.duration)])

		var sample := await CM.sample(self, sk, ap, anim, rest, SAMPLES, "measured")
		var marks := CM.marks(built.retimer, float(built.duration))
		_check_sample(spec, sample, marks)

		var ours_path := out_dir.path_join("ours_%s.json" % spec.clip)
		var own := {}
		if FileAccess.file_exists(ours_path):
			any_dump = true
			own = _read_json(ours_path)
			_check_file(String(spec.clip), own, float(built.duration), true)
		else:
			print("  [--] %s: no hay volcado (se salta; se genera con "
					+ "dump_our_clips.gd)" % ours_path.get_file())

		var ref_path := out_dir.path_join("mca_%s_rig.json" % spec.reference)
		if own.is_empty() or not FileAccess.file_exists(ref_path):
			print("  [--] %s: referencia no disponible (%s)"
					% [spec.clip, ref_path.get_file()])
			continue
		var ref := _read_json(ref_path)
		_check_file(String(spec.reference), ref, -1.0, false)
		_report_deltas(String(spec.clip), String(spec.reference), own, ref, marks)

	if any_dump:
		print("  (volcados en %s)" % out_dir)
	_finish()


func _check_sample(spec: Dictionary, sample: Dictionary, marks: Dictionary) -> void:
	var clip := String(spec.clip)
	var cols: Dictionary = sample.measures
	var n := 0
	var finite := true
	var in_range := true
	var worst := ""
	for key in CM.METRICS:
		var values: Array = cols.get(key, [])
		if values.size() != SAMPLES:
			_check(false, "%s: '%s' trae %d muestras" % [clip, key, values.size()])
			return
		for v in values:
			if not is_finite(float(v)):
				finite = false
		var range: Array = RANGES[key]
		for v in values:
			if float(v) < float(range[0]) - 0.001 or float(v) > float(range[1]) + 0.001:
				in_range = false
				worst = "%s = %.2f" % [key, float(v)]
		n = values.size()
	_check(n == SAMPLES, "%s: %d muestras por medida (41)" % [clip, n])
	_check(finite, "%s: todas las medidas son finitas" % clip)
	_check(in_range, "%s: medidas en rango fisico%s"
			% [clip, "" if in_range else " (mal: %s)" % worst])

	var times: Array = []
	for row in sample.hand:
		times.append(float(row[0]))
	var mono := true
	for i in times.size():
		var expect := float(i) / float(SAMPLES - 1)
		if absf(float(times[i]) - expect) > 1e-6:
			mono = false
		if i > 0 and float(times[i]) <= float(times[i - 1]):
			mono = false
	_check(mono, "%s: los 41 tiempos normalizados son monotonos 0..1" % clip)
	_check(times.size() == SAMPLES, "%s: la mano trae %d filas" % [clip, times.size()])

	var reach := 0.0
	var hand_ok := true
	for row in sample.hand:
		var h := Vector3(float(row[1]), float(row[2]), float(row[3]))
		if not (is_finite(h.x) and is_finite(h.y) and is_finite(h.z)):
			hand_ok = false
		reach = maxf(reach, h.length())
	_check(hand_ok, "%s: posiciones de mano finitas" % clip)
	_check(reach <= MAX_HAND_REACH_M,
			"%s: la mano no se sale de la cadera (%.2f <= %.2f m)"
			% [clip, reach, MAX_HAND_REACH_M])

	# El clip tiene que MOVERSE: si no, comparar no dice nada.
	var swing: Array = cols["shoulder_swing_deg"]
	var max_swing := 0.0
	for v in swing:
		max_swing = maxf(max_swing, float(v))
	_check(max_swing > MIN_SWING_DEG,
			"%s: el brazo se separa del rest (%.0f > %.0f grados)"
			% [clip, max_swing, MIN_SWING_DEG])
	var travel := 0.0
	var first := Vector3(float(sample.hand[0][1]), float(sample.hand[0][2]),
			float(sample.hand[0][3]))
	for row in sample.hand:
		travel = maxf(travel, first.distance_to(
				Vector3(float(row[1]), float(row[2]), float(row[3]))))
	_check(travel > MIN_HAND_TRAVEL_M,
			"%s: la mano se desplaza %.2f m (> %.2f)"
			% [clip, travel, MIN_HAND_TRAVEL_M])

	_check(float(marks.get("impact", 0.0)) > 0.0
			and float(marks.get("hesitate", 0.0)) > 0.0,
			"%s: marcas del gesto (pico %.2f, hesitate %.2f, impacto %.2f)"
			% [clip, float(marks.get("peak", 0.0)),
			float(marks.get("hesitate", 0.0)), float(marks.get("impact", 0.0))])

	# Huesos: existen en el rig, 41 claves, cuaterniones unitarios.
	var bones: Dictionary = sample.bones
	var missing := 0
	var bad_count := 0
	var bad_quat := 0
	for name in CM.JOINTS:
		if not bones.has(name):
			missing += 1
			continue
		var keys: Array = bones[name]
		if keys.size() != SAMPLES:
			bad_count += 1
			continue
		var prev := -1.0
		for k in keys:
			var t := float(k["t"])
			if t < prev - 1e-9:
				bad_count += 1
			prev = t
			var q: Array = k["q"]
			var norm := sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3])
			if absf(norm - 1.0) > QUAT_TOL:
				bad_quat += 1
	_check(missing == 0, "%s: estan los %d huesos medidos (faltan %d)"
			% [clip, CM.JOINTS.size(), missing])
	_check(bad_count == 0, "%s: 41 claves por hueso con t monotonos (malos %d)"
			% [clip, bad_count])
	_check(bad_quat == 0, "%s: cuaterniones unitarios (malos %d)"
			% [clip, bad_quat])


## Comprueba la forma de un JSON de volcado. `duration` < 0 = no se compara la
## duracion (el volcado de la referencia no sale de un clip en memoria).
func _check_file(label: String, data: Dictionary, duration: float,
		compare_duration: bool) -> void:
	if data.is_empty():
		_check(false, "%s: el volcado se puede leer" % label)
		return
	_check(int(data.get("samples", 0)) == SAMPLES,
			"%s: el volcado declara 41 muestras (%s)"
			% [label, data.get("samples", "?")])
	var measures: Dictionary = data.get("measures", {})
	var ok := true
	for key in CM.METRICS:
		var values: Array = measures.get(key, [])
		if values.size() != SAMPLES:
			ok = false
			continue
		for v in values:
			if not is_finite(float(v)):
				ok = false
	_check(ok, "%s: el volcado trae las %d medidas finitas x 41"
			% [label, CM.METRICS.size()])
	var hand: Array = data.get("hand", [])
	_check(hand.size() == SAMPLES, "%s: el volcado trae 41 posiciones de mano"
			% label)
	var bones: Dictionary = data.get("bones", {})
	_check(bones.size() >= CM.JOINTS.size(),
			"%s: el volcado trae los huesos (%d)" % [label, bones.size()])
	if compare_duration:
		var got := float(data.get("duration_s", -1.0))
		_check(absf(got - duration) <= DUR_TOL,
				"%s: el volcado no esta viejo (duracion %.6f vs %.6f)"
				% [label, got, duration])


## Deltas en las marcas del gesto. Lista INFORMATIVA: se mide en las mismas
## fracciones normalizadas del clip propio (`hesitate`, `impact`).
func _report_deltas(clip: String, refname: String, own: Dictionary,
		ref: Dictionary, marks: Dictionary) -> void:
	var hesitate := float(marks.get("hesitate", 0.5))
	var impact := float(marks.get("impact", 1.0))
	var a: Dictionary = own.get("measures", {})
	var b: Dictionary = ref.get("measures", {})
	var out_of_range: Array[String] = []
	var measured := 0
	for key in HARD:
		var va: Array = a.get(key, [])
		var vb: Array = b.get(key, [])
		if va.size() != SAMPLES or vb.size() != SAMPLES:
			continue
		measured += 1
		var d_hes := _diff(key, _interp(va, hesitate), _interp(vb, hesitate))
		var d_imp := _diff(key, _interp(va, impact), _interp(vb, impact))
		var worst := maxf(absf(d_hes), absf(d_imp))
		if worst > float(HARD[key]):
			out_of_range.append("%s %.1f (umbral %.1f)"
					% [key, worst, float(HARD[key])])
	_check(measured == HARD.size(),
			"%s: se pudieron medir las %d articulaciones duras" % [clip, HARD.size()])
	if out_of_range.is_empty():
		print("  [OK] %s vs %s: deltas dentro de umbral en las marcas (%.2f, %.2f)"
				% [clip, refname, hesitate, impact])
	else:
		print("  [--] %s vs %s: %d articulacion(es) fuera de umbral (informativo): %s"
				% [clip, refname, out_of_range.size(), ", ".join(out_of_range)])


func _diff(key: String, ours: float, ref: float) -> float:
	if key in ["shoulder_pitch_deg", "torso_pitch_deg", "torso_yaw_deg"]:
		var d := fposmod(ours - ref + 180.0, 360.0) - 180.0
		return d
	return ours - ref


func _interp(values: Array, frac: float) -> float:
	var n := values.size()
	var x := clampf(frac, 0.0, 1.0) * float(n - 1)
	var i := int(floor(x))
	if i >= n - 1:
		return float(values[n - 1])
	var u := x - float(i)
	return float(values[i]) * (1.0 - u) + float(values[i + 1]) * u


func _build(stroke: String, tech: Dictionary) -> Dictionary:
	if stroke == "lateral":
		return CL.build(sk, skel_path, tech)
	if stroke == "descendente":
		return CD.build(sk, skel_path, tech)
	return BC.build(sk, skel_path, tech)


func _techniques() -> Dictionary:
	var path := "res://data/combat.json"
	var f := FileAccess.open(path, FileAccess.READ)
	var out := {}
	if f == null:
		return out
	var data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) != TYPE_ARRAY:
		return out
	for tech in data:
		if typeof(tech) == TYPE_DICTIONARY and tech.has("id"):
			out[String(tech["id"])] = tech
	return out


func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return data if typeof(data) == TYPE_DICTIONARY else {}


func _check_model() -> bool:
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		return false
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("el modelo no trae Skeleton3D")
		return false
	skel_path = String(model_root.get_path_to(sk))
	return true


func _finish() -> void:
	if failures == 0:
		print("\n== COMPARACION DE CLIPS OK == (%d checks)" % checks)
	else:
		print("\n== FALLOS COMPARACION DE CLIPS: %d de %d ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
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
