extends SceneTree
## Volcado NUMERICO de los tres clips propios (y de la referencia retargeteada)
## para poder compararlos con `scripts/compare_clips.py`.
##
##   godot --headless --path game -s scripts/dump_our_clips.gd
##
## QUE ESCRIBE (siempre en `re/kenshi/reference/`, IGNORADO por git)
## --------------------------------------------------------------------
##   * `ours_sagital.json`, `ours_lateral.json`, `ours_downward.json`
##     Los tres clips del juego (`bone_clip.gd`, `clip_lateral.gd`,
##     `clip_downward.gd`) construidos sobre `m0_mannequin.glb` y muestreados a
##     41 tiempos NORMALIZADOS (0..1).
##   * `mca_<clip>_rig.json`
##     El volcado del mod (`mca_katana_zangeki1.json`, `mca_katana_kiriharai.json`,
##     tambien local e ignorado) cargado con `reference_clip.gd` y muestreado por
##     el MISMO camino. Sin esto no se puede comparar en metros: el JSON de MCA
##     solo trae cuaterniones de delta y la altura de la cadera, no posiciones de
##     mano ni de pies.
##
## Las medidas viven en `clip_measure.gd` para que este volcado y su test
## (`test_compare_clips.gd`) no puedan medir cosas distintas.
##
## POR QUE 41 MUESTRAS Y T NORMALIZADO
## -----------------------------------
## Las duraciones no coinciden (0.688 s de `Cut left` frente a 1.667 s de
## `katana_kiriharai`) y lo que se compara es la FORMA del gesto en el mismo
## instante relativo: t = t_s / duracion. Las marcas del retimer (`hesitate`,
## `impact`) se guardan tambien normalizadas para mirar el gesto en el mismo
## punto, no solo el promedio de la curva.
##
## Esto NO es contenido del juego: no se hornea nada y nada de esto se lee desde
## la arena. La referencia es de un mod de terceros: solo se mira y se mide
## (regla 1 de `CLAUDE.md`, `docs/anim-retarget.md` §6).

const MODEL := "res://assets/models/m0_mannequin.glb"
const BC := preload("res://scripts/bone_clip.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const CD := preload("res://scripts/clip_downward.gd")
const RC := preload("res://scripts/reference_clip.gd")
const CM := preload("res://scripts/clip_measure.gd")

const SAMPLES := 41

## Los tres clips propios, con la tecnica que los retimea y el volcado de MCA
## con el que se comparan. `sagital` y `downward` comparten referencia: los dos
## son cortes descendentes y `katana_zangeki1` es el unico descendente medido;
## compararlos contra el mismo clip es justo lo que dice cual de los dos se
## parece mas. `Downward cut` (chop down) es la tecnica base descendente.
const CLIPS := [
	{"clip": "sagital", "stroke": "sagital", "source": "BoneClip",
		"technique": "Downward cut", "reference": "katana_zangeki1"},
	{"clip": "lateral", "stroke": "lateral", "source": "ClipLateral",
		"technique": "Cut left", "reference": "katana_kiriharai"},
	{"clip": "downward", "stroke": "descendente", "source": "ClipDownward",
		"technique": "Downward cut", "reference": "katana_zangeki1"},
]

var failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var packed: PackedScene = load(MODEL)
	if packed == null:
		print("[XX] no carga " + MODEL)
		quit(1)
		return
	var model_root: Node3D = packed.instantiate()
	get_root().add_child(model_root)
	var sk := _find_skel(model_root)
	if sk == null:
		print("[XX] el modelo no trae Skeleton3D")
		quit(1)
		return
	var skel_path := String(model_root.get_path_to(sk))
	var out_dir := RC.reference_dir()
	print("clip propio -> %s" % out_dir)

	var techniques := _techniques()
	var rest := CM.rest_positions(sk)
	var ap := AnimationPlayer.new()
	model_root.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())

	var refs_done := {}
	for spec in CLIPS:
		var tech: Dictionary = techniques.get(String(spec.technique), {})
		if tech.is_empty():
			print("[XX] no existe la tecnica %s en res://data/combat.json"
					% spec.technique)
			failures += 1
			continue
		var built := _build(String(spec.stroke), sk, skel_path, tech)
		var anim: Animation = built.get("anim")
		if anim == null or anim.get_track_count() == 0:
			print("[XX] %s: el clip no se pudo construir" % spec.clip)
			failures += 1
			continue
		var sample := await CM.sample(self, sk, ap, anim, rest, SAMPLES, "measured")
		var rounded := _round_sample(sample)
		var data := {
			"generated_by": "game/scripts/dump_our_clips.gd",
			"kind": "own",
			"clip": spec.clip,
			"stroke": spec.stroke,
			"source": spec.source,
			"technique": spec.technique,
			"technique_animation": tech.get("animation", ""),
			"reference": spec.reference,
			"reference_file": "mca_%s_rig.json" % spec.reference,
			"duration_s": _r(float(built.duration)),
			"samples": SAMPLES,
			"time": "t normalizado = t_s / duracion, 0..1",
			"marks": _round_marks(CM.marks(built.retimer, float(built.duration))),
			"src_marks": _arr(built.retimer.src_marks),
			"dst_marks": _arr(built.retimer.dst_marks),
			"units": "angulos en grados; distancias en metros; x derecha negativa, adelante = -z",
			"measures": rounded.measures,
			"hand": rounded.hand,
			"bones": rounded.bones,
		}
		_write(out_dir.path_join("ours_%s.json" % spec.clip), data)
		print("  %-8s %-14s %5.3f s  %2d tracks  -> ours_%s.json"
				% [spec.clip, spec.technique, float(built.duration),
				anim.get_track_count(), spec.clip])

		var ref := String(spec.reference)
		if refs_done.has(ref):
			continue
		refs_done[ref] = true
		if not RC.available(ref):
			print("  [--] referencia no disponible: %s (se sigue sin ella)"
					% RC.reference_path(ref))
			continue
		var rdata := RC.load_clip(ref)
		if rdata.is_empty():
			print("  [XX] no se puede leer %s" % RC.reference_path(ref))
			failures += 1
			continue
		var ranim := RC.build(sk, skel_path, rdata)
		var rsample := await CM.sample(self, sk, ap, ranim, rest, SAMPLES, "reference")
		var rrounded := _round_sample(rsample)
		var rblocks := {
			"generated_by": "game/scripts/dump_our_clips.gd",
			"kind": "reference_on_rig",
			"clip": ref,
			"stroke": "",
			"source": "ReferenceClip (reference_clip.gd)",
			"mca_json": "mca_%s.json" % ref,
			"duration_s": _r(float(rdata.get("duration_s", 0.0))),
			"samples": SAMPLES,
			"time": "t normalizado = t_s / duracion, 0..1",
			"marks": {},
			"reference_profile": rdata.get("source_profile", {}),
			"legal": rdata.get("legal", ""),
			"units": "angulos en grados; distancias en metros; x derecha negativa, adelante = -z",
			"measures": rrounded.measures,
			"hand": rrounded.hand,
			"bones": rrounded.bones,
		}
		_write(out_dir.path_join("mca_%s_rig.json" % ref), rblocks)
		print("  ref      %-18s %5.3f s  %2d tracks  -> mca_%s_rig.json"
				% [ref, float(rdata.get("duration_s", 0.0)),
				ranim.get_track_count(), ref])

	if failures == 0:
		print("\n== VOLCADO OK ==")
	else:
		print("\n== VOLCADO CON FALLOS: %d ==" % failures)
	quit(0 if failures == 0 else 1)


## Construye el clip del tipo que toca. Misma API en los tres modulos.
func _build(stroke: String, sk: Skeleton3D, skel_path: String,
		tech: Dictionary) -> Dictionary:
	if stroke == "lateral":
		return CL.build(sk, skel_path, tech)
	if stroke == "descendente":
		return CD.build(sk, skel_path, tech)
	return BC.build(sk, skel_path, tech)


func _round_sample(sample: Dictionary) -> Dictionary:
	var cols := {}
	for key in CM.METRICS:
		var values: Array = []
		for v in sample.measures[key]:
			values.append(_r(float(v)))
		cols[key] = values
	var hand := []
	for row in sample.hand:
		hand.append([_r(float(row[0])), _r(float(row[1])),
				_r(float(row[2])), _r(float(row[3]))])
	var bones := {}
	for name in sample.bones:
		var keys := []
		for k in sample.bones[name]:
			var q: Array = k["q"]
			keys.append({"t": _r(float(k["t"])),
					"q": [_r(float(q[0])), _r(float(q[1])),
					_r(float(q[2])), _r(float(q[3]))]})
		bones[name] = keys
	return {"measures": cols, "hand": hand, "bones": bones}


func _round_marks(marks: Dictionary) -> Dictionary:
	var out := {}
	for key in marks:
		out[key] = _r(float(marks[key]))
	return out


func _techniques() -> Dictionary:
	var path := "res://data/combat.json"
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		print("[XX] no abre " + path)
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var out := {}
	if typeof(data) != TYPE_ARRAY:
		return out
	for tech in data:
		if typeof(tech) == TYPE_DICTIONARY and tech.has("id"):
			out[String(tech["id"])] = tech
	return out


func _write(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("[XX] no se puede escribir " + path)
		failures += 1
		return
	f.store_string(JSON.stringify(data, " ", true, true))
	f.close()


func _arr(values: PackedFloat64Array) -> Array:
	var out := []
	for v in values:
		out.append(_r(float(v)))
	return out


func _r(x: float) -> float:
	if not is_finite(x):
		return 0.0
	return round(x * 1000000.0) / 1000000.0


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var h := _find_skel(c)
		if h != null:
			return h
	return null
