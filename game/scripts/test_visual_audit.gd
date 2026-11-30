extends SceneTree
## Suite y linea de comandos de la AUDITORIA VISUAL OBJETIVA
## (`game/scripts/visual_audit.gd`).
##
##   godot --headless --path game -s scripts/test_visual_audit.gd
##
## Mide, sobre las 14 animaciones base densas, lo que al ojo falla y los
## presupuestos angulares (<= 4.5 grados en las marcas) no ven:
##
##   1. APOYO: fraccion del clip con al menos un pie en contacto
##      (tobillo <= 0.11 m) >= 60 %.
##   2. DESLIZAMIENTO: deriva horizontal de cada pie DURANTE un apoyo
##      <= 3 cm (un pie plantado no se mueve).
##   3. TORSO: inclinacion media del eje cadera -> cuello <= 15 grados. Se
##      informan ademas la "tabla" (inclinacion casi constante) y el latigazo
##      (> 400 grados/s).
##   4. HOJA: distancia minima entre el eje de la hoja (1.246 m desde `hand.R`
##      en la direccion del arma) y el eje del torso >= 5 cm.
##   5. CONTINUIDAD: ningun salto de rotacion > 30 grados por 1/60 s y ningun
##      NaN.
##
## La tabla de resumen y el volcado `user://visual_audit.json` los produce esta
## misma ejecucion. Los umbrales y el porque estan en `docs/testing-visual.md`;
## las constantes viven en `visual_audit.gd`.
##
## Sin volcado local (`re/kenshi/reference/`, ignorado por git) no hay clips
## densos que auditar: imprime las bases saltadas y sale 0, igual que
## `test_clip_fit.gd`.

const MODEL := "res://assets/models/m0_mannequin.glb"
const VA := preload("res://scripts/visual_audit.gd")
const CF := preload("res://scripts/clip_fit.gd")

## La hoja mide 1.246 m en el `.glb` (eje largo del AABB) y en la referencia
## medida (`docs/anim-mesh.md` §4: 1.18-1.27 m). Si el modelo cambia, la
## auditoria tiene que enterarse.
const BLADE_LEN_M := 1.246
const BLADE_LEN_TOL := 0.01
const DUR_MIN := 0.2
const SAMPLES_MIN := 60

var failures := 0
var checks := 0
var model_root: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var skel_path := ""


func _initialize() -> void:
	print("== auditoria visual de los clips densos ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("falta el Skeleton3D")
		quit(1)
		return
	skel_path = String(model_root.get_path_to(sk))
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	_run()


func _run() -> void:
	await process_frame
	var missing: Array[String] = []
	for name_v in CF.clips():
		if not CF.available(String(name_v)):
			missing.append(String(name_v))
	if missing.size() > 0:
		print("\n  [--] sin volcado para: %s" % ", ".join(missing))
	var audit: Dictionary = await VA.audit_all(self, model_root,
			sk, ap, skel_path)
	var results: Array = audit.get("clips", [])
	var skipped: Array = audit.get("skipped", [])
	if results.is_empty():
		print("\n  [--] no hay ninguna base densa que auditar")
		print("       (volcado en %s)" % CF.reference_dir())
		print("\n== VISUAL AUDIT: sin volcado, nada que medir ==")
		quit(0)
		return
	if skipped.size() > 0:
		print("  [--] saltadas (sin volcado): %s" % ", ".join(skipped))

	print("")
	print(VA.table_header())
	print(VA.table_units())
	for r in results:
		print(VA.format_row(r))

	for r in results:
		_check_clip(r)

	var path := VA.write_json(results)
	print("")
	print("volcado: %s" % path)
	var written := FileAccess.file_exists("user://visual_audit.json")
	_check(written, "se escribe user://visual_audit.json")
	if written:
		var txt := FileAccess.get_file_as_string("user://visual_audit.json")
		var parsed: Variant = JSON.parse_string(txt)
		_check(typeof(parsed) == TYPE_DICTIONARY, "el JSON se parsea")
		if typeof(parsed) == TYPE_DICTIONARY:
			_check(((parsed as Dictionary).get("clips", []) as Array).size() == results.size(),
					"el JSON trae las %d bases medidas" % results.size())
			var th: Dictionary = (parsed as Dictionary).get("thresholds", {})
			_check(absf(float(th.get("contact_y_m", 0.0)) - VA.CONTACT_Y) < 1e-9,
					"el JSON documenta el umbral de contacto (%.2f m)" % VA.CONTACT_Y)

	print("")
	print("%d checks" % checks)
	if failures == 0:
		print("\n== VISUAL AUDIT OK ==")
	else:
		print("\n== FALLOS VISUAL AUDIT: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- checks por clip --------------------------------------------------------

func _check_clip(r: Dictionary) -> void:
	var clip := String(r.get("clip", "?"))
	print("\n-- %s --" % clip)

	# --- estructura de la medida ---
	_check(float(r.get("duration_s", 0.0)) > DUR_MIN,
			"%s: duracion medida %.3f s > %.1f" % [clip, float(r.get("duration_s", 0.0)), DUR_MIN])
	var samples := int(r.get("samples", 0))
	var dt := float(r.get("dt_s", 0.0))
	_check(samples >= SAMPLES_MIN, "%s: %d muestras >= %d" % [clip, samples, SAMPLES_MIN])
	_check(dt > 0.0 and dt <= 1.0 / VA.RATE_HZ + 1e-9,
			"%s: dt %.5f s <= 1/60 s" % [clip, dt])
	_check(int(r.get("keys_total", 0)) > 0,
			"%s: el clip denso tiene %d claves" % [clip, int(r.get("keys_total", 0))])
	var score := float(r.get("score", -1.0))
	_check(score >= 0.0 and score <= 100.0,
			"%s: nota %.1f/100" % [clip, score])

	for foot_name in VA.FOOT_BONES:
		var f: Dictionary = (r.get("feet", {}) as Dictionary).get(foot_name, {})
		var hmin := float(f.get("height_min_m", NAN))
		var hmax := float(f.get("height_max_m", NAN))
		var contact := float(f.get("contact_frac", -1.0))
		var drift := float(f.get("drift_max_m", -1.0))
		var speed := float(f.get("speed_max_m_s", -1.0))
		_check(is_finite(hmin) and is_finite(hmax) and hmax >= hmin,
				"%s: %s tobillo de %.3f a %.3f m" % [clip, foot_name, hmin, hmax])
		_check(contact >= 0.0 and contact <= 1.0,
				"%s: %s en contacto %.0f %% del clip" % [clip, foot_name, 100.0 * contact])
		_check(is_finite(drift) and drift >= 0.0,
				"%s: %s deriva por apoyo %.1f cm" % [clip, foot_name, 100.0 * drift])
		_check(is_finite(speed) and speed >= 0.0,
				"%s: %s velocidad horizontal max %.2f m/s" % [clip, foot_name, speed])

	var torso: Dictionary = r.get("torso", {})
	_check(is_finite(float(torso.get("mean_deg", NAN)))
			and float(torso.get("max_deg", -1.0)) >= float(torso.get("mean_deg", 0.0))
			and float(torso.get("mean_deg", 0.0)) >= float(torso.get("min_deg", 0.0)),
			"%s: inclinacion min/media/max %.1f / %.1f / %.1f grados" % [clip,
				float(torso.get("min_deg", 0.0)), float(torso.get("mean_deg", 0.0)),
				float(torso.get("max_deg", 0.0))])
	_check(is_finite(float(torso.get("omega_max_dps", NAN))),
			"%s: velocidad angular del torso max %.0f grados/s" % [clip,
				float(torso.get("omega_max_dps", 0.0))])

	var blade: Dictionary = r.get("blade", {})
	if bool(blade.get("available", false)):
		var blen := float(blade.get("length_m", 0.0))
		_check(absf(blen - BLADE_LEN_M) <= BLADE_LEN_TOL,
				"%s: hoja de %.3f m (medida %.3f +/- %.2f)"
				% [clip, blen, BLADE_LEN_M, BLADE_LEN_TOL])
		_check(is_finite(float(blade.get("clear_min_m", NAN)))
				and float(blade.get("clear_min_m", -1.0)) >= 0.0,
				"%s: distancia minima hoja-torso %.1f cm"
				% [clip, 100.0 * float(blade.get("clear_min_m", 0.0))])
	else:
		_check(false, "%s: no se encontro el nodo de la katana para medir la hoja" % clip)

	var cont: Dictionary = r.get("continuity", {})
	_check(int(cont.get("nan", 0)) == 0,
			"%s: sin NaN (%d)" % [clip, int(cont.get("nan", 0))])
	_check(int(cont.get("bones", 0)) == 19,
			"%s: continuidad medida en 19 huesos (%d)" % [clip, int(cont.get("bones", 0))])

	# --- presupuestos ---
	# Cada uno falla con el valor MEDIDO en el mensaje: el numero es lo que el
	# carril de correccion necesita, no un "falla".
	var support := float(r.get("support_frac", 0.0))
	_check(support >= VA.SUPPORT_MIN,
			"%s: apoyo %.0f %% >= %.0f %%" % [clip, 100.0 * support, 100.0 * VA.SUPPORT_MIN])
	for foot_name in VA.FOOT_BONES:
		var f: Dictionary = (r.get("feet", {}) as Dictionary).get(foot_name, {})
		var drift := float(f.get("drift_max_m", 0.0))
		_check(drift <= VA.DRIFT_MAX,
				"%s: deriva %s %.1f cm <= %.0f cm"
				% [clip, foot_name, 100.0 * drift, 100.0 * VA.DRIFT_MAX])
	var tmean := float(torso.get("mean_deg", 0.0))
	_check(tmean <= VA.TORSO_MEAN_MAX,
			"%s: inclinacion media %.1f grados <= %.0f" % [clip, tmean, VA.TORSO_MEAN_MAX])
	if bool(blade.get("available", false)):
		var clear := float(blade.get("clear_min_m", 0.0))
		_check(clear >= VA.BLADE_CLEAR_MIN,
				"%s: hoja libre %.1f cm >= %.0f cm (penetracion %.1f cm)"
				% [clip, 100.0 * clear, 100.0 * VA.BLADE_CLEAR_MIN,
				100.0 * float(blade.get("penetration_m", 0.0))])
	var pop := float(cont.get("pop_max_deg", 0.0))
	_check(pop <= VA.POP_MAX_DEG,
			"%s: pop max %.1f grados/fotograma en %s <= %.0f"
			% [clip, pop, String(cont.get("pop_bone", "?")), VA.POP_MAX_DEG])

	# Lo que conviene mirar sin ser un presupuesto (tabla, latigazo, pie que se
	# hunde). Va con numero: es informacion para el carril de correccion.
	for note in r.get("notes", []):
		print("  [..] %s: %s" % [clip, String(note)])


# --- utilidades -------------------------------------------------------------

func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skel(c)
		if s != null:
			return s
	return null


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if ok:
		print("  [ok] " + msg)
	else:
		failures += 1
		print("  [XX] " + msg)


func _fail(msg: String) -> void:
	checks += 1
	failures += 1
	print("  [XX] " + msg)
