extends SceneTree
## ACEPTACION de la FIDELIDAD de los clips densos (`clip_fit.gd`), CON PRESUPUESTO.
##
##   godot --headless --path game -s scripts/test_acceptance_clips.gd
##
## Las 36 suites de `game.ps1` comprueban que las cosas ESTAN (presencia). Esta
## pone numeros que tienen que cumplirse o falla. Por cada animacion base:
##
##   presupuesto                         valor          fuente
##   error angular en las marcas        <= 5 grados    encargo M0
##   p95 de la curva                    <= 12 grados   medido 2.2-8.1 (margen 40 %)
##   peor instante de la curva          <= 20 grados   medido 4.6-17.4
##   claves por track                   <= 30          encargo M0 (hoy 12-20)
##   altura de la cadera                <= 0.05 m      medido 0.000
##   duracion == playback_s             (82 tecnicas)  contrato del selector
##   monotonos estrictos                sin claves repetidas
##   distinto del clip de 5 poses       mano > 0.20 m  test_clip_fit usa 0.15
##   claves totales < claves del volcado               el clip es una reduccion
##
## Si no esta el volcado local (`re/kenshi/reference/`, IGNORADO por git) la
## suite se SALTA con un mensaje y sale 0: en CI sin referencia no hay nada que
## medir. No se hornea ningun dato de la referencia en el repo (regla 1).
##
## No duplica `test_clip_fit.gd` (177 checks de forma y diferencias deliberadas):
## mide los mismos presupuestos con la puerta mas dura (curva max 20 en vez de
## 25, mano 0.20 en vez de 0.15) y ademas la duracion de las 82 tecnicas.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CF := preload("res://scripts/clip_fit.gd")
const CS := preload("res://scripts/clip_selector.gd")
const CD := preload("res://scripts/clip_downward.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const CB := preload("res://scripts/clip_bigchop.gd")
const CH := preload("res://scripts/clip_heavy.gd")
const CC := preload("res://scripts/clip_combo.gd")
const DATA := preload("res://scripts/combat_data.gd")

## Presupuestos (ver cabecera y `docs/testing-aceptacion.md`).
const MARK_BUDGET := 5.0        # grados, peor marca
const CURVE_P95 := 12.0         # grados
const CURVE_MAX := 20.0         # grados, peor instante
const KEYS_PER_TRACK := 30      # claves maximas por track
const HIPS_BUDGET := 0.05      # metros
const DIFF_HAND := 0.20        # metros contra el clip de 5 poses
const DUR_TOL := 0.002         # segundos, duracion == playback_s
## Las 82 del proyecto: 44 entradas de `combat.json` (34 attack + 10 block) mas
## las 38 de Nitoryu en `combat_mods.json` (el mismo conteo que
## `test_clip_selector.gd`).
const EXPECTED_TECHS := 82

## Piernas resueltas por IK (`clip_fit._plant_feet`): dejan de seguir la medida
## angular para plantar el pie. Su fidelidad se mide en `test_clip_visual.gd`
## (contacto, deriva, tobillo) y aqui se informa aparte.
const IK_BONES := ["thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R"]

var failures := 0
var checks := 0
var skipped := 0
var model_root: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var skel_path := ""
var rows: Array = []


func _initialize() -> void:
	print("== aceptacion: fidelidad de clips (con presupuesto) ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("falta el Skeleton3D en " + MODEL)
		quit(1)
		return
	skel_path = String(model_root.get_path_to(sk))
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	_run()


func _run() -> void:
	await process_frame
	var missing := []
	for name in CF.clips():
		if not CF.available(String(name)):
			missing.append(String(name))
	if missing.size() == CF.clips().size():
		print("\n  [--] sin volcado local en %s" % CF.reference_dir())
		print("       faltan las 5 bases: %s" % ", ".join(missing))
		print("       Se generan con `python scripts/retarget_mca.py` / `scripts/ogre_keyframes.py`.")
		print("\n== ACEPTACION CLIPS: SALTADA (sin volcado local) ==")
		quit(0)
		return
	if not missing.is_empty():
		print("\n  [--] bases sin volcado (se saltan): %s" % ", ".join(missing))

	for name in CF.clips():
		if CF.available(String(name)):
			await _test_base(String(name))
	await _test_playback()
	_print_summary()

	print("\n%d checks, %d bases saltadas" % [checks, skipped])
	if failures == 0:
		print("\n== ACEPTACION CLIPS OK ==")
	else:
		print("\n== FALLOS ACEPTACION CLIPS: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --- una animacion base -----------------------------------------------------

func _test_base(name: String) -> void:
	print("\n-- %s --" % name)
	var fit: Dictionary = CF.fitted(sk, skel_path, name)
	if not bool(fit.get("fitted", false)):
		_fail("%s NO es un clip denso (respaldo): %s" % [name, fit.get("reason", "")])
		return
	var ref: Dictionary = CF.load_reference(name)
	var anim: Animation = fit["anim"]
	_check(absf(float(fit["duration"]) - float(ref["duration"])) < 1e-6,
			"%s: duracion == medida (%.3f s)" % [name, float(fit["duration"])])

	# --- claves: tope por track, monotonia estricta, menos que el volcado ---
	var counts := []
	var keys_total := 0
	var mono_bad := 0
	var unit_bad := 0
	for ti in anim.get_track_count():
		var n := anim.track_get_key_count(ti)
		counts.append(n)
		keys_total += n
		var prev := -INF
		for k in n:
			var t := anim.track_get_key_time(ti, k)
			if t <= prev:
				mono_bad += 1
			prev = t
			if anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D:
				var q: Quaternion = anim.track_get_key_value(ti, k)
				if absf(q.length() - 1.0) > 1e-3:
					unit_bad += 1
	var max_keys: int = counts.max() if not counts.is_empty() else 0
	_check(max_keys <= KEYS_PER_TRACK,
			"%s: %d claves por track como maximo (presupuesto %d)" % [
				name, max_keys, KEYS_PER_TRACK])
	_check(mono_bad == 0,
			"%s: claves estrictamente monotonas (%d repetidas)" % [name, mono_bad])
	_check(unit_bad == 0,
			"%s: cuaterniones unitarios (%d mal)" % [name, unit_bad])
	_check(keys_total < int(fit["source_keys"]),
			"%s: %d claves totales < %d del volcado (%.0f %% menos)" % [
				name, keys_total, int(fit["source_keys"]),
				100.0 * (1.0 - float(keys_total) / float(fit["source_keys"]))])

	# --- marcas: la pose DEL CLIP contra la medida en cada clave ---
	_install(anim, "acc")
	ap.play("acc")
	ap.pause()
	var marks_worst := 0.0
	var marks_bone := ""
	var ik_worst := 0.0
	var hips_worst := 0.0
	var warmup: Array = (fit.get("pops", {}) as Dictionary).get("warmup", [])
	var unique := {}
	for bone in fit["tracks"]:
		if bone == "hips.position":
			continue
		for t in (fit["tracks"][bone] as Dictionary)["key_times"]:
			unique[float(t)] = true
	var ordered: Array = unique.keys()
	ordered.sort()
	for tv in ordered:
		ap.seek(float(tv), true)
		await process_frame
		var ours := _ours()
		for bone in fit["tracks"]:
			if bone == "hips.position":
				continue
			var info: Dictionary = fit["tracks"][bone]
			var key_times: Array = info["key_times"]
			var ref_times: Array = info["ref_times"]
			var smooth: Array = info.get("smooth_times", [])
			for k in key_times.size():
				if absf(float(key_times[k]) - float(tv)) > 1e-5:
					continue
				if bool(info.get("warmup", false)) and k == 0:
					continue
				if _has_time(smooth, float(key_times[k])):
					continue
				var want: Quaternion = (CF.reference_pose(ref,
						float(ref_times[k]))["bones"] as Dictionary)[bone]
				var d := CF.angle_deg(ours[bone], want)
				if IK_BONES.has(String(bone)):
					ik_worst = maxf(ik_worst, d)
				elif d > marks_worst:
					marks_worst = d
					marks_bone = "%s@%.3f" % [bone, float(ref_times[k])]
		var hips_dy := _hips_dy()
		var hin: Dictionary = fit["tracks"]["hips.position"]
		for k in (hin["key_times"] as Array).size():
			if absf(float(hin["key_times"][k]) - float(tv)) > 1e-5:
				continue
			var want_y: float = float((CF.reference_pose(ref,
					float(hin["ref_times"][k])) as Dictionary)["hips_y"]) \
					* CF.HIPS_HEIGHT_SCALE
			hips_worst = maxf(hips_worst, absf(hips_dy - want_y))
	_check(marks_worst <= MARK_BUDGET,
			"%s: peor marca %.2f grados <= %.0f (%s) | piernas IK %.1f"
			% [name, marks_worst, MARK_BUDGET, marks_bone, ik_worst])
	_check(hips_worst <= HIPS_BUDGET,
			"%s: cadera a %.3f m <= %.2f" % [name, hips_worst, HIPS_BUDGET])

	# --- curva: 41 tiempos uniformes entre claves ---
	var curve := await _curve(anim, ref, warmup)
	_check(float(curve["p95"]) <= CURVE_P95,
			"%s: curva p95 %.2f grados <= %.0f" % [name, float(curve["p95"]), CURVE_P95])
	_check(float(curve["max"]) <= CURVE_MAX,
			"%s: peor instante %.2f grados <= %.0f" % [name, float(curve["max"]), CURVE_MAX])

	# --- no es una copia del clip de 5 poses ---
	var diff_hand := await _diff_five(name, anim)
	_check(diff_hand > DIFF_HAND,
			"%s: la mano se separa %.2f m del clip de 5 poses (> %.2f)" % [
				name, diff_hand, DIFF_HAND])

	rows.append({
		"clip": name, "dur": float(fit["duration"]), "keys": keys_total,
		"max_keys": max_keys, "marks": marks_worst, "p95": float(curve["p95"]),
		"max": float(curve["max"]), "hips": hips_worst, "diff": diff_hand,
	})


func _curve(anim: Animation, ref: Dictionary, warmup: Array = []) -> Dictionary:
	_install(anim, "curve")
	ap.play("curve")
	ap.pause()
	var orients := []
	for i in 41:
		var t := float(anim.length) * float(i) / 40.0
		ap.seek(t, true)
		await process_frame
		var ours := _ours()
		for bone in CF.MAPPING:
			if IK_BONES.has(String(bone)):
				continue
			if i <= 1 and warmup.has(String(bone)):
				continue
			var want: Quaternion = (CF.reference_pose(ref, t)["bones"] as Dictionary)[bone]
			orients.append(CF.angle_deg(ours[bone], want))
	orients.sort()
	var idx := int(float(orients.size()) * 0.95)
	idx = clampi(idx, 0, orients.size() - 1)
	return {"p95": float(orients[idx]), "max": float(orients[orients.size() - 1])}


## Separacion maxima de la mano respecto a la cadera entre el clip denso y el de
## 5 poses de la misma base (los dos a tiempo normalizado).
func _diff_five(name: String, anim: Animation) -> float:
	var five := _fallback_animation(name)
	var worst := 0.0
	var hand_bone := sk.find_bone("hand.R")
	var hips_bone := sk.find_bone("hips")
	for i in 41:
		var tn := float(i) / 40.0
		_install(five, "five")
		ap.play("five")
		ap.pause()
		ap.seek(float(five.length) * tn, true)
		await process_frame
		var hand_five: Vector3 = sk.get_bone_global_pose(hand_bone).origin \
				- sk.get_bone_global_pose(hips_bone).origin
		_install(anim, "acc")
		ap.play("acc")
		ap.pause()
		ap.seek(float(anim.length) * tn, true)
		await process_frame
		var hand_acc: Vector3 = sk.get_bone_global_pose(hand_bone).origin \
				- sk.get_bone_global_pose(hips_bone).origin
		worst = maxf(worst, hand_five.distance_to(hand_acc))
	return worst


# --- duracion de las 82 tecnicas --------------------------------------------

## Contrato del selector: `ClipSelector.build()` devuelve un clip cuya duracion
## es el `playback_s` medido de la tecnica, sea denso o de 5 poses.
func _test_playback() -> void:
	print("\n-- duracion == playback_s en las 82 tecnicas --")
	var techs: Array = DATA.load_all() + DATA.load_all("res://data/combat_mods.json")
	var bad_len := 0
	var bad_valid := 0
	var dense := 0
	var worst := 0.0
	var worst_id := "-"
	var built := 0
	for t in techs:
		var tech: Dictionary = t
		var clip: Dictionary = CS.build(sk, skel_path, tech)
		if clip.is_empty():
			bad_len += 1
			continue
		built += 1
		var d := absf(float(clip.get("duration", 0.0)) - float(tech.get("playback_s", 0.0)))
		if d > worst:
			worst = d
			worst_id = String(tech.get("id", "?"))
		if d > DUR_TOL:
			bad_len += 1
		if not bool(clip.get("valid", false)):
			bad_valid += 1
		if bool(clip.get("dense", false)):
			dense += 1
	_check(techs.size() == EXPECTED_TECHS,
			"%d tecnicas en combat.json + combat_mods.json (esperadas %d)" % [
				techs.size(), EXPECTED_TECHS])
	_check(built == techs.size(),
			"las %d tecnicas construyen clip (%d)" % [techs.size(), built])
	_check(bad_len == 0,
			"duracion == playback_s en las %d (peor delta %.4f s en %s, presupuesto %.3f)" % [
				techs.size(), worst, worst_id, DUR_TOL])
	_check(bad_valid == 0,
			"retimer valido en las %d (%d invalidas)" % [techs.size(), bad_valid])
	_check(dense >= 5,
			"%d tecnicas usan el clip DENSO (bases con volcado)" % dense)


# --- salida -----------------------------------------------------------------

func _print_summary() -> void:
	print("\n== resumen (presupuesto | medido) ==")
	print("  %-15s %6s %6s %6s %7s %6s %6s %6s"
			% ["clip", "dur", "claves", "max/tr", "marcas", "p95", "max", "mano"])
	for row in rows:
		print("  %-15s %6.3f %6d %6d %7.2f %6.2f %6.2f %6.2f"
				% [row.clip, row.dur, row.keys, row.max_keys, row.marks,
				row.p95, row.max, row.diff])
	print("  presupuesto      -      -     %d      %.1f    %.1f    %.1f    %.2f"
			% [KEYS_PER_TRACK, MARK_BUDGET, CURVE_P95, CURVE_MAX, DIFF_HAND])


# --- utilidades -------------------------------------------------------------

func _fallback_animation(name: String) -> Animation:
	match name:
		"chop down":
			return CD.source_animation(sk, skel_path)
		"chop left":
			return CL.source_animation(sk, skel_path)
		"bigchopv2":
			return CB.source_animation(sk, skel_path)
		"heavy downcut":
			return CH.source_animation(sk, skel_path)
		_:
			return CC.source_animation(sk, skel_path)


## Delta de rotacion de cada hueso del M0 en el mundo, respecto al rest (el
## mismo convenio que `test_clip_fit.gd` y que `reference_pose`).
func _ours() -> Dictionary:
	var out := {}
	for bone_name in CF.MAPPING:
		var b := sk.find_bone(String(bone_name))
		var delta: Basis = sk.get_bone_global_pose(b).basis \
				* sk.get_bone_global_rest(b).basis.inverse()
		out[bone_name] = delta.get_rotation_quaternion().normalized()
	return out


func _hips_dy() -> float:
	var hips := sk.find_bone("hips")
	return sk.get_bone_global_pose(hips).origin.y - sk.get_bone_global_rest(hips).origin.y


func _has_time(times: Array, t: float) -> bool:
	for v in times:
		if absf(float(v) - t) <= 1e-5:
			return true
	return false


func _install(anim: Animation, anim_name: String) -> void:
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, anim)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var h := _find_skel(c)
		if h != null:
			return h
	return null


func _check(cond: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
	print("  [XX] " + label)
	failures += 1
