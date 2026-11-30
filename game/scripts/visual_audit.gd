extends RefCounted
## AUDITORIA VISUAL OBJETIVA de los clips densos (`game/scripts/visual_audit.gd`).
##
## QUE ES ESTO
## -----------
## Los clips densos (`clip_fit.gd`) cumplen los presupuestos ANGULARES contra la
## referencia medida (<= 4.5 grados en las marcas) y sin embargo al ojo fallan:
## los pies patinan o flotan, el cuerpo va rigido y la hoja cruza el torso. Este
## archivo mide eso que se VE, con numeros, para que la correccion no sea a ojo
## y para que un test impida volver atras.
##
## No toca `clip_fit.gd`: reproduce su `Animation` en el `Skeleton3D` real y mide
## la POSE que sale (posiciones y rotaciones globales de los huesos), no los
## tracks. Es decir, mide lo mismo que ve el jugador.
##
## LAS CINCO MEDIDAS
## -----------------
## 1. APOYO Y DESLIZAMIENTO (`feet`). En cada muestra se lee el tobillo (origen
##    del hueso `foot.L` / `foot.R`, que en reposo esta a 0.10 m del suelo) y su
##    velocidad HORIZONTAL. Un pie esta en CONTACTO si el tobillo queda a <= 0.11
##    m (1 cm de holgura sobre el reposo). Durante cada contacto se mide la
##    DERIVA (distancia horizontal entre el primer y el ultimo instante del
##    apoyo): un pie plantado no debe moverse. Patinar = contacto con deriva.
##
## 2. TORSO (`torso`). Angulo del vector cadera -> cuello contra la vertical
##    (0 grados = erguido) y su velocidad angular (grados/s). Detecta "tabla"
##    (inclinacion media > 15 grados y casi constante) y "latigazo" (> 400
##    grados/s entre muestras).
##
## 3. HOJA (`blade`). Distancia MINIMA entre el eje de la hoja y el eje
##    cadera -> cuello. La hoja se reconstruye desde el hueso `hand.R` y la
##    direccion real del arma: el nodo `M0_Katana` cuelga de `hand.R`
##    (`BoneAttachment3D`) y su eje largo mide 1.246 m (medido en
##    `docs/anim-mesh.md` y en el propio `.glb`: AABB 0.11 x 1.246 x 0.095).
##    Penetracion = la distancia baja de 0.05 m.
##
## 4. CONTINUIDAD (`continuity`). Mayor salto de rotacion entre muestras
##    consecutivas por hueso, NORMALIZADO a 1/60 s. Un pop de mas de 30 grados
##    por fotograma se ve como un tiron. Tambien cuenta NaN.
##
## 5. TABLA + JSON. `table_header()` / `format_row()` dan la linea por clip y
##    `write_json()` deja el detalle en `user://visual_audit.json`.
##
## Uso (la suite `test_visual_audit.gd` es el punto de entrada de linea de
## comandos; este archivo es el motor):
##
##     var r := await VA.audit_clip(tree, model_root, sk, ap, skel_path, "chop down")
##     print(VA.format_row(r))
##     VA.write_json(results)
##
## Muestreo: tasa de 60 Hz (dt <= 1/60 s) con un minimo de 60 muestras por clip.
## La duracion de la muestra sale del propio clip, asi que el mismo codigo mide
## un bloqueo de 0.43 s y un `heavy swing` de 4 s.
##
## QUE NO CUBRE: estetica, ropa, expresividad, intencion del gesto. Mide
## contacto, deriva, rigidez, penetracion y continuidad; no dice si el clip es
## bonito. Ver `docs/testing-visual.md`.

const CF := preload("res://scripts/clip_fit.gd")

## Nuestro rig. Los tobillos son el origen de `foot.L` / `foot.R`.
const FOOT_BONES := ["foot.L", "foot.R"]
const TORSO_A := "hips"
const TORSO_B := "neck"
const HAND_BONE := "hand.R"

## Suelo del maniqui: la malla apoya en y = 0 (`M0_Body` AABB empieza en 0.004).
const GROUND_Y := 0.0
## Contacto: tobillo a <= 0.11 m. En reposo el tobillo esta a 0.10 m (rodilla a
## 0.52, tibia de 0.42; ver `blender/make_m0_mannequin.py`), asi que la holgura
## es de 1 cm; mas que eso es un pie en el aire.
const CONTACT_Y := 0.11

## Presupuestos (los del encargo; ver `docs/testing-visual.md` §2).
const SUPPORT_MIN := 0.60      # fraccion del clip con al menos un pie en contacto
const DRIFT_MAX := 0.03        # metros de deriva durante un apoyo
const TORSO_MEAN_MAX := 15.0   # grados de inclinacion media
const BLADE_CLEAR_MIN := 0.05  # metros libres entre hoja y eje del torso
const POP_MAX_DEG := 30.0      # grados de salto por 1/60 s (normalizado)
const WHIPLASH_DPS := 400.0    # grados/s del torso entre muestras
const STIFF_SPREAD_DEG := 3.0  # "tabla": inclinacion casi constante

## Muestreo.
const RATE_HZ := 60.0
const MIN_SAMPLES := 61        # 60 intervalos -> >= 60 muestras

## Puntuacion 0-100: pesos de cada medida. Se documentan porque la nota es un
## resumen, no una verdad unica. Ademas, cada presupuesto incumplido resta
## `FAIL_PENALTY` puntos (`score()`), para que un clip con dos defectos graves no
## saque buena nota por compensacion.
const WEIGHT_SUPPORT := 25.0
const WEIGHT_DRIFT := 30.0
const WEIGHT_TORSO := 15.0
const WEIGHT_BLADE := 15.0
const WEIGHT_CONTINUITY := 15.0
const FAIL_PENALTY := 15.0
## Deriva a la que la nota de deslizamiento llega a 0 (3 cm es el presupuesto;
## 13 cm de deriva ya es patinar de verdad).
const DRIFT_ZERO := 0.13
## Inclinacion a la que la nota del torso llega a 0.
const TORSO_ZERO := 35.0


# --- API --------------------------------------------------------------------

## Audita una animacion base. Requiere el `Skeleton3D` dentro del arbol (para
## que `AnimationPlayer` y el `BoneAttachment3D` del arma se actualicen) y un
## `AnimationPlayer` ya metido en el mismo arbol.
##
## Devuelve `{}` si el clip no tiene volcado (`fitted = false`): el llamador lo
## salta.
static func audit_clip(tree: SceneTree, model_root: Node3D, sk: Skeleton3D,
		ap: AnimationPlayer, skel_path: String,
		animation_name: String) -> Dictionary:
	var fit: Dictionary = CF.fitted(sk, skel_path, animation_name)
	if not bool(fit.get("fitted", false)):
		return {}
	var anim: Animation = fit["anim"] as Animation
	var duration := float(fit.get("duration", anim.length))
	if duration <= 0.0:
		return {}
	var samples := maxi(MIN_SAMPLES, int(ceil(duration * RATE_HZ)) + 1)
	var dt := duration / float(samples - 1)

	var katana := _find_katana(model_root)
	var blade_len := _blade_length(katana)
	var hips_b := sk.find_bone(TORSO_A)
	var neck_b := sk.find_bone(TORSO_B)
	var hand_b := sk.find_bone(HAND_BONE)
	var foot_b := {}
	for foot_name in FOOT_BONES:
		foot_b[foot_name] = sk.find_bone(String(foot_name))

	var bones := _tracked_bones(sk)
	var prev_rot := {}
	var prev_torso := Vector3.ZERO
	var prev_torso_t := 0.0

	var heights := {"foot.L": [], "foot.R": []}
	var feet_pos := {"foot.L": [], "foot.R": []}
	var speeds := {"foot.L": [], "foot.R": []}
	var torso_deg: Array[float] = []
	var torso_omega: Array[float] = []
	var clearances: Array[float] = []
	var clear_at: Array[float] = []
	var nan_count := 0
	var pop_max := 0.0
	var pop_bone := ""
	var pop_at := 0.0

	_install(ap, anim, "visual_audit")
	reset_skeleton(sk)
	ap.play("visual_audit")
	ap.pause()
	# Godot pierde la PRIMERA aplicacion de `seek` despues de `play` + `pause`
	# (medido en 4.7.2): el primer muestreo leeria la pose de reposo y el salto
	# reposo -> primer fotograma se colaria como un pop de ~50 grados. Dos
	# seeks de calentamiento dejan el mezclador aplicando cada `seek`.
	ap.seek(duration * 0.5, true)
	await tree.process_frame
	ap.seek(0.0, true)
	await tree.process_frame

	for i in samples:
		var t := duration * float(i) / float(samples - 1)
		ap.seek(t, true)
		await tree.process_frame

		# --- pies ---
		var hips := sk.get_bone_global_pose(hips_b).origin
		var neck := sk.get_bone_global_pose(neck_b).origin
		if not _finite_v(hips) or not _finite_v(neck):
			nan_count += 1
		var torso_v := neck - hips
		var deg := rad_to_deg(acos(clampf(torso_v.normalized().y, -1.0, 1.0)))
		torso_deg.append(deg)
		if i > 0:
			var wdt := t - prev_torso_t
			if wdt > 1e-9 and prev_torso.length() > 1e-6 and torso_v.length() > 1e-6:
				var w := rad_to_deg(prev_torso.angle_to(torso_v)) / wdt
				torso_omega.append(w)
		prev_torso = torso_v
		prev_torso_t = t

		for foot_name in FOOT_BONES:
			var p := sk.get_bone_global_pose(int(foot_b[foot_name])).origin
			if not _finite_v(p):
				nan_count += 1
			(heights[foot_name] as Array).append(p.y - GROUND_Y)
			(feet_pos[foot_name] as Array).append(Vector2(p.x, p.z))
			var spd := 0.0
			var arr: Array = feet_pos[foot_name]
			if arr.size() >= 2:
				var prev: Vector2 = arr[arr.size() - 2]
				spd = prev.distance_to(Vector2(p.x, p.z)) / dt
			(speeds[foot_name] as Array).append(spd)

		# --- hoja ---
		if katana != null:
			var katana_dir := _blade_dir(katana)
			var hand := sk.get_bone_global_pose(hand_b).origin
			var tip := hand + katana_dir * blade_len
			var d := _seg_seg_distance(hand, tip, hips, neck)
			clearances.append(d)
			clear_at.append(t)

		# --- continuidad ---
		for bone in bones:
			var q: Quaternion = sk.get_bone_global_pose(int(bone[1])).basis.get_rotation_quaternion()
			if not _finite_q(q):
				nan_count += 1
			var name := String(bone[0])
			if prev_rot.has(name):
				var delta := _angle_between(prev_rot[name] as Quaternion, q)
				# normalizado a 1/60 s: dt puede ser menor (clips cortos con 61
				# muestras), y el presupuesto esta escrito por fotograma
				var pop := delta * (1.0 / RATE_HZ) / dt
				if pop > pop_max:
					pop_max = pop
					pop_bone = name
					pop_at = t
			prev_rot[name] = q

	_install_remove(ap, "visual_audit")
	reset_skeleton(sk)
	if katana != null:
		await tree.process_frame

	var feet := {}
	var drift_max := 0.0
	var drift_median := 0.0
	var drift_all: Array[float] = []
	var speed_max := 0.0
	for foot_name in FOOT_BONES:
		var hs: Array = heights[foot_name]
		var ps: Array = feet_pos[foot_name]
		var ss: Array = speeds[foot_name]
		var runs := _contact_runs(hs)
		var drifts: Array[float] = []
		var worst_run := []
		var worst_drift := -1.0
		for run in runs:
			var a: Vector2 = ps[int(run[0])]
			var b: Vector2 = ps[int(run[1])]
			var d := a.distance_to(b)
			drifts.append(d)
			if d > worst_drift:
				worst_drift = d
				worst_run = run
		var hmin := INF
		var hmax := -INF
		var contact := 0
		for k in hs.size():
			var h := float(hs[k])
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
			if h <= CONTACT_Y:
				contact += 1
		var dmax := 0.0
		for d in drifts:
			dmax = maxf(dmax, float(d))
			drift_all.append(float(d))
		var smax := 0.0
		for s in ss:
			smax = maxf(smax, float(s))
		speed_max = maxf(speed_max, smax)
		var window: Array[float] = []
		if worst_run.size() == 2:
			var t0: float = float(worst_run[0]) * dt
			var t1: float = float(worst_run[1]) * dt
			window = [t0, t1]
		feet[foot_name] = {
			"height_min_m": hmin,
			"height_max_m": hmax,
			"contact_frac": float(contact) / float(samples),
			"contact_runs": runs.size(),
			"drift_max_m": dmax,
			"drift_median_m": _median(drifts),
			"drift_window_s": window,
			"speed_max_m_s": smax,
			"speed_p95_m_s": _percentile(ss, 0.95),
		}
		drift_max = maxf(drift_max, dmax)
	drift_median = _median(drift_all)
	var support_frac := _support_fraction(heights)

	var tmean := 0.0
	var tmax := -INF
	var tmin := INF
	for d in torso_deg:
		tmean += d
		tmax = maxf(tmax, d)
		tmin = minf(tmin, d)
	tmean /= float(torso_deg.size())
	var omega_max := 0.0
	for w in torso_omega:
		omega_max = maxf(omega_max, w)

	var clear_min := INF
	var clear_min_at := 0.0
	for k in clearances.size():
		if clearances[k] < clear_min:
			clear_min = clearances[k]
			clear_min_at = clear_at[k]
	var blade_ok := katana != null and not clearances.is_empty()
	var penetration := 0.0
	if blade_ok:
		penetration = maxf(0.0, BLADE_CLEAR_MIN - clear_min)

	var r := {
		"clip": animation_name,
		"duration_s": duration,
		"samples": samples,
		"dt_s": dt,
		"fitted": true,
		"keys_total": int(fit.get("keys_total", 0)),
		"tracks": (fit.get("tracks", {}) as Dictionary).size(),
		"feet": feet,
		"support_frac": support_frac,
		"drift_max_m": drift_max,
		"drift_median_m": drift_median,
		"foot_speed_max_m_s": speed_max,
		"torso": {
			"mean_deg": tmean,
			"max_deg": tmax,
			"min_deg": tmin,
			"spread_deg": tmax - tmin,
			"omega_max_dps": omega_max,
			"stiff": tmean > TORSO_MEAN_MAX and (tmax - tmin) < STIFF_SPREAD_DEG,
			"whiplash": omega_max > WHIPLASH_DPS,
		},
		"blade": {
			"available": blade_ok,
			"length_m": blade_len,
			"clear_min_m": clear_min if blade_ok else -1.0,
			"clear_at_s": clear_min_at,
			"penetration_m": penetration,
			"node": String(katana.name) if katana != null else "",
		},
		"continuity": {
			"pop_max_deg": pop_max,
			"pop_bone": pop_bone,
			"pop_at_s": pop_at,
			"nan": nan_count,
			"bones": bones.size(),
		},
	}
	r["failures"] = budget_failures(r)
	r["notes"] = _notes(r)
	r["score"] = score(r)
	return r


## Audita las 14 bases (o las que tengan volcado) y devuelve un array de
## resultados; las que no tienen volcado se omiten y se informan en `skipped`.
static func audit_all(tree: SceneTree, model_root: Node3D, sk: Skeleton3D,
		ap: AnimationPlayer, skel_path: String) -> Dictionary:
	var results: Array = []
	var skipped: Array[String] = []
	for name_v in CF.clips():
		var name := String(name_v)
		if not CF.available(name):
			skipped.append(name)
			continue
		var r := await audit_clip(tree, model_root, sk, ap, skel_path, name)
		if r.is_empty():
			skipped.append(name)
			continue
		results.append(r)
	return {"clips": results, "skipped": skipped}


# --- presupuestos, nota y notas ---------------------------------------------

## Lista de presupuestos incumplidos, con el valor medido en el mensaje. Vacia =
## el clip cumple. Es lo que usa el test para fallar.
static func budget_failures(r: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var support := float(r.get("support_frac", 0.0))
	if support < SUPPORT_MIN:
		out.append("contacto %.0f %% < %.0f %%" % [100.0 * support, 100.0 * SUPPORT_MIN])
	for foot_name in FOOT_BONES:
		var f: Dictionary = (r.get("feet", {}) as Dictionary).get(foot_name, {})
		var drift := float(f.get("drift_max_m", 0.0))
		if drift > DRIFT_MAX:
			out.append("deriva %s %.1f cm > %.0f cm"
					% [foot_name, 100.0 * drift, 100.0 * DRIFT_MAX])
	var torso: Dictionary = r.get("torso", {})
	if float(torso.get("mean_deg", 0.0)) > TORSO_MEAN_MAX:
		out.append("inclinacion media %.1f grados > %.0f"
				% [float(torso.get("mean_deg", 0.0)), TORSO_MEAN_MAX])
	var blade: Dictionary = r.get("blade", {})
	if bool(blade.get("available", false)) \
			and float(blade.get("clear_min_m", INF)) < BLADE_CLEAR_MIN:
		out.append("penetracion: hoja a %.1f cm del torso (< %.0f cm)"
				% [100.0 * float(blade.get("clear_min_m", 0.0)),
				100.0 * BLADE_CLEAR_MIN])
	var cont: Dictionary = r.get("continuity", {})
	if float(cont.get("pop_max_deg", 0.0)) > POP_MAX_DEG:
		out.append("pop %.1f grados/fotograma en %s (> %.0f)"
				% [float(cont.get("pop_max_deg", 0.0)),
				String(cont.get("pop_bone", "?")), POP_MAX_DEG])
	if int(cont.get("nan", 0)) > 0:
		out.append("NaN en %d muestras" % int(cont.get("nan", 0)))
	return out


## Nota 0-100. Cada medida aporta su peso; ver las constantes `WEIGHT_*`.
## Encima, cada presupuesto incumplido resta `FAIL_PENALTY`: un clip con el pie
## patinando y un pop no puede aprobar por compensacion.
static func score(r: Dictionary) -> float:
	var support := float(r.get("support_frac", 0.0))
	var s_support := WEIGHT_SUPPORT * clampf(support / SUPPORT_MIN, 0.0, 1.0)
	var drift := float(r.get("drift_max_m", 0.0))
	var s_drift := WEIGHT_DRIFT * clampf(
			1.0 - maxf(0.0, drift - DRIFT_MAX) / (DRIFT_ZERO - DRIFT_MAX), 0.0, 1.0)
	var tmean := float((r.get("torso", {}) as Dictionary).get("mean_deg", 0.0))
	var s_torso := WEIGHT_TORSO * clampf(
			1.0 - maxf(0.0, tmean - TORSO_MEAN_MAX) / (TORSO_ZERO - TORSO_MEAN_MAX),
			0.0, 1.0)
	var blade: Dictionary = r.get("blade", {})
	var s_blade := WEIGHT_BLADE
	if bool(blade.get("available", false)):
		s_blade = WEIGHT_BLADE * clampf(
				float(blade.get("clear_min_m", 0.0)) / BLADE_CLEAR_MIN, 0.0, 1.0)
	var cont: Dictionary = r.get("continuity", {})
	var s_cont := WEIGHT_CONTINUITY
	if float(cont.get("pop_max_deg", 0.0)) > POP_MAX_DEG \
			or int(cont.get("nan", 0)) > 0:
		s_cont = 0.0
	var penalties := FAIL_PENALTY * float((r.get("failures", []) as Array).size())
	return clampf(s_support + s_drift + s_torso + s_blade + s_cont - penalties,
			0.0, 100.0)


## Notas legibles (no son fallos: son lo que la tabla no cabe).
static func _notes(r: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var torso: Dictionary = r.get("torso", {})
	if bool(torso.get("stiff", false)):
		out.append("tabla: %.1f grados casi fijos" % float(torso.get("mean_deg", 0.0)))
	if bool(torso.get("whiplash", false)):
		out.append("latigazo: %.0f grados/s" % float(torso.get("omega_max_dps", 0.0)))
	var feet: Dictionary = r.get("feet", {})
	for foot_name in FOOT_BONES:
		var f: Dictionary = feet.get(foot_name, {})
		if float(f.get("height_max_m", 0.0)) > 0.60:
			out.append("%s sube a %.2f m" % [foot_name, float(f.get("height_max_m", 0.0))])
		if float(f.get("height_min_m", 0.0)) < -0.01:
			out.append("%s %.1f cm bajo el suelo"
					% [foot_name, -100.0 * float(f.get("height_min_m", 0.0))])
	if not bool((r.get("blade", {}) as Dictionary).get("available", false)):
		out.append("hoja no medida (sin nodo de katana)")
	return out


# --- tabla y JSON -----------------------------------------------------------

## Fila de la tabla de consola:
## clip | contacto% | deriva | inclinacion | penetracion | pops | nota
## `nota` lleva etiquetas cortas de lo que falla (o de lo que conviene mirar);
## el numero medido de cada fallo sale en el bloque por clip y en el JSON.
static func format_row(r: Dictionary) -> String:
	var blade: Dictionary = r.get("blade", {})
	var pen := float(blade.get("penetration_m", 0.0)) * 100.0
	var cont: Dictionary = r.get("continuity", {})
	var note := "OK"
	var fails: Array = r.get("failures", [])
	if fails.size() > 0:
		note = _tags(r)
	elif (r.get("notes", []) as Array).size() > 0:
		note = ", ".join(r.get("notes", []))
	return "%-17s %6.0f%% %6.1f %8.1f %9.1f %6.1f  %s" % [
		String(r.get("clip", "?")), 100.0 * float(r.get("support_frac", 0.0)),
		100.0 * float(r.get("drift_max_m", 0.0)),
		float((r.get("torso", {}) as Dictionary).get("mean_deg", 0.0)), pen,
		float(cont.get("pop_max_deg", 0.0)), note]


## Etiquetas cortas de los presupuestos incumplidos, en el orden de la tabla.
static func _tags(r: Dictionary) -> String:
	var tags: Array[String] = []
	var seen := {}
	for f_v in r.get("failures", []):
		var f := String(f_v)
		var tag := "?"
		if f.begins_with("contacto"):
			tag = "apoyo"
		elif f.begins_with("deriva"):
			tag = "deriva"
		elif f.begins_with("inclinacion"):
			tag = "torso"
		elif f.begins_with("penetracion"):
			tag = "hoja"
		elif f.begins_with("pop"):
			tag = "pop"
		elif f.begins_with("NaN"):
			tag = "NaN"
		if not seen.has(tag):
			seen[tag] = true
			tags.append(tag)
	return ", ".join(tags)


## Cabecera de la tabla, con las unidades.
static func table_header() -> String:
	return "%-17s %6s %6s %8s %9s %6s  %s" % [
		"clip", "apoyo", "deriva", "inclinac", "penetr", "pop", "nota"]


## Unidades de la tabla.
static func table_units() -> String:
	return "%-17s %6s %6s %8s %9s %6s  %s" % [
		"", "%", "cm", "grados", "cm", "g/f", ""]


## Escribe el volcado completo en `user://visual_audit.json` (o en `path`).
## Devuelve la ruta absoluta escrita.
static func write_json(results: Array, path: String = "user://visual_audit.json") -> String:
	var payload := {
		"tool": "visual_audit",
		"version": 1,
		"thresholds": {
			"support_min": SUPPORT_MIN,
			"drift_max_m": DRIFT_MAX,
			"torso_mean_max_deg": TORSO_MEAN_MAX,
			"blade_clear_min_m": BLADE_CLEAR_MIN,
			"pop_max_deg": POP_MAX_DEG,
			"whiplash_dps": WHIPLASH_DPS,
			"contact_y_m": CONTACT_Y,
			"rate_hz": RATE_HZ,
			"min_samples": MIN_SAMPLES,
		},
		"clips": results,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	return ProjectSettings.globalize_path(path)


# --- muestreo ---------------------------------------------------------------

## Anade el clip al `AnimationPlayer` con un nombre temporal. `clear_caches`
## evita que un track de una animacion anterior se quede pegado.
static func _install(ap: AnimationPlayer, anim: Animation, name: String) -> void:
	ap.clear_caches()
	if ap.get_animation_library("") == null:
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, anim)


static func _install_remove(ap: AnimationPlayer, name: String) -> void:
	if ap.get_animation_library("") != null:
		ap.get_animation_library("").remove_animation(name)


## Deja el esqueleto en reposo entre clips (si no, los huesos que un clip no
## anima se quedan con la ultima pose del anterior).
static func reset_skeleton(sk: Skeleton3D) -> void:
	for b in sk.get_bone_count():
		sk.set_bone_pose(b, sk.get_bone_rest(b))


## Pares (nombre, indice) de los huesos con track de rotacion del clip denso.
## Se leen del rig real para no depender de `clip_fit.MAPPING` (aunque sea el
## mismo): lo que se audita es lo que el `Animation` mueve.
static func _tracked_bones(sk: Skeleton3D) -> Array:
	var out: Array = []
	for i in sk.get_bone_count():
		var name := sk.get_bone_name(i)
		if name == "root":
			continue
		out.append([name, i])
	return out


static func _find_katana(model_root: Node3D) -> MeshInstance3D:
	if model_root == null:
		return null
	var by_name := model_root.find_child("M0_Katana", true, false)
	if by_name is MeshInstance3D:
		return by_name as MeshInstance3D
	# respaldo: la malla mas ALARGADA (la katana mide 1.246 x 0.11 x 0.095:
	# relacion 11:1; el cuerpo 1.79 x 0.56 x 0.27: 3:1). No basta "un eje > 1 m"
	# porque el cuerpo tambien lo cumple.
	var best: MeshInstance3D = null
	var best_ratio := 0.0
	for n in _all_nodes(model_root):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var size := mi.mesh.get_aabb().size
		var longest := maxf(size.x, maxf(size.y, size.z))
		var shortest := minf(size.x, minf(size.y, size.z))
		if longest < 0.8 or shortest <= 1e-6:
			continue
		var ratio := longest / shortest
		if ratio > best_ratio:
			best_ratio = ratio
			best = mi
	return best if best_ratio >= 5.0 else null


static func _all_nodes(root: Node) -> Array:
	var out: Array = []
	for c in root.get_children():
		out.append(c)
		out.append_array(_all_nodes(c))
	return out


## Longitud de la hoja: el eje largo del AABB de la katana (1.246 m medido).
static func _blade_length(katana: MeshInstance3D) -> float:
	if katana == null or katana.mesh == null:
		return 1.246
	var size := katana.mesh.get_aabb().size
	return maxf(size.x, maxf(size.y, size.z))


## Direccion de la hoja en el mundo: la columna del eje largo del AABB del
## arma, pasada por su transformacion global (que cuelga de `hand.R`).
static func _blade_dir(katana: MeshInstance3D) -> Vector3:
	var size := katana.mesh.get_aabb().size
	var b := katana.global_transform.basis
	var dir: Vector3
	if size.y >= size.x and size.y >= size.z:
		dir = b.y
	elif size.x >= size.z:
		dir = b.x
	else:
		dir = b.z
	return dir.normalized()


## Fraccion de muestras con AL MENOS un pie en contacto.
static func _support_fraction(heights: Dictionary) -> float:
	var l: Array = heights["foot.L"]
	var r: Array = heights["foot.R"]
	if l.is_empty() or r.is_empty():
		return 0.0
	var hits := 0
	for i in l.size():
		if float(l[i]) <= CONTACT_Y or float(r[i]) <= CONTACT_Y:
			hits += 1
	return float(hits) / float(l.size())


## Tramos de contacto consecutivos: [[i0, i1], ...] con los indices de la
## primera y la ultima muestra del tramo.
static func _contact_runs(heights: Array) -> Array:
	var runs: Array = []
	var start := -1
	for i in heights.size():
		var down := float(heights[i]) <= CONTACT_Y
		if down and start < 0:
			start = i
		elif not down and start >= 0:
			runs.append([start, i - 1])
			start = -1
	if start >= 0:
		runs.append([start, heights.size() - 1])
	return runs


# --- geometria --------------------------------------------------------------

## Distancia minima entre dos segmentos en 3D (Ericson, `Real-Time Collision
## Detection` §5.1.9). Devuelve 0 si se cruzan.
static func _seg_seg_distance(p1: Vector3, q1: Vector3, p2: Vector3,
		q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-12 and e <= 1e-12:
		return p1.distance_to(p2)
	if a <= 1e-12:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-12:
			s = clampf(-c / a, 0.0, 1.0)
			t = 0.0
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			if denom != 0.0:
				s = clampf((b * f - c * e) / denom, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	var c1 := p1 + d1 * s
	var c2 := p2 + d2 * t
	return c1.distance_to(c2)


## Angulo absoluto entre dos rotaciones (q y -q son el mismo giro).
static func _angle_between(a: Quaternion, b: Quaternion) -> float:
	var dot := absf(a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w)
	return rad_to_deg(2.0 * acos(clampf(dot, 0.0, 1.0)))


static func _finite_q(q: Quaternion) -> bool:
	return is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w)


static func _finite_v(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


static func _median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var n := sorted.size()
	if n % 2 == 1:
		return float(sorted[n / 2])
	return 0.5 * (float(sorted[n / 2 - 1]) + float(sorted[n / 2]))


static func _percentile(values: Array, q: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var idx := clampi(int(floor(q * float(sorted.size() - 1))), 0, sorted.size() - 1)
	return float(sorted[idx])
