extends SceneTree
## Test headless del SELECTOR DE CLIP (`game/scripts/clip_selector.gd`).
##
##   godot --headless --path game -s scripts/test_clip_selector.gd
##
## Comprueba (suite 13):
##   1. REGLA: las tecnicas laterales/cruzadas caen en el clip lateral y el resto
##      en el sagital. La lista exacta se contrasta contra los dos JSON
##      (`combat.json` y `combat_mods.json`), no contra una copia a mano.
##   2. BUILD: el diccionario es compatible con `BoneClip.build` (mismas claves)
##      mas `clip`, el clip lateral trae 13 tracks y el sagital 12, y la
##      duracion es el `playback_s` medido.
##   3. UNIFORME: `uniform_variant()` despacha al modulo correcto (13 vs 12
##      tracks), conserva las MISMAS poses y reparte las claves por igual.
##      Un diccionario de `BoneClip.build` a secas sigue funcionando (sagital).
##   4. REPOSO: el idle de la arena/A-B es el superconjunto (13 tracks, resetea
##      la clavicula) y `rest_animation(kind)` elige el juego de tracks.
##   5. ESCENA: `arena_model.tscn` carga, ataca con el clip que dice el selector
##      y anota `clip_kind`; `ab_test.tscn` carga, construye medido y uniforme
##      del mismo clip y escribe la columna `clip` del CSV.
##
## No abre ventana ni usa el editor: todo headless sobre el maniqui .glb.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CS := preload("res://scripts/clip_selector.gd")
const BC := preload("res://scripts/bone_clip.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.002
const CSV_PATH := "res://data/ab_results.csv"

## Lista exacta que sale de `LATERAL_KEYS` sobre los JSON versionados. Si se
## cambia una palabra clave hay que actualizar esto y `docs/m0-clips.md`.
const BASE_LATERAL := ["Cut left", "Cut left static"]
const MODS_LATERAL := [
	"nitoryu_cross_slash",
	"nitoryu_fan_sweep",
	"nitoryu_figure_eight",
	"nitoryu_main_hand_chest_cut",
	"nitoryu_off_hand_chest_cut",
	"nitoryu_off_hand_cut",
	"nitoryu_off_hand_cut_static",
	"nitoryu_off_hand_rising_cut",
	"nitoryu_spin",
	"nitoryu_twin_body_cut",
	"nitoryu_twin_sweep",
	"nitoryu_x_cut",
]

var failures := 0
var model_root: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var skel_path := ""


func _initialize() -> void:
	print("== selector de clip M0 ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("falta el Skeleton3D del maniqui")
		quit(1)
		return
	skel_path = String(model_root.get_path_to(sk))
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	_run()


func _run() -> void:
	await process_frame
	await _test_classification()
	await _test_build()
	await _test_uniform()
	await _test_rest()
	await _test_arena_scene()
	await _test_ab_scene()
	await process_frame
	if failures == 0:
		print("\n== CLIP SELECTOR OK ==")
	else:
		print("\n== FALLOS CLIP SELECTOR: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# ---------------------------------------------------------------- 1. regla ----

func _test_classification() -> void:
	print("\n-- regla de seleccion --")
	var base := DATA.load_all()
	var mods := DATA.load_all("res://data/combat_mods.json")
	_check(base.size() == 44, "combat.json trae las 44 tecnicas (%d)" % base.size())
	_check(mods.size() == 38, "combat_mods.json trae las 38 de Nitoryu (%d)" % mods.size())

	var base_lat := _lateral_ids(base)
	var mods_lat := _lateral_ids(mods)
	_check(base_lat == BASE_LATERAL,
			"base: laterales exactas %s" % str(BASE_LATERAL))
	_check(mods_lat == MODS_LATERAL,
			"mods: laterales exactas (%d)" % MODS_LATERAL.size())
	_check(base_lat.size() == 2, "base: 2 de 44 son laterales")
	_check(mods_lat.size() == 12, "mods: 12 de 38 son laterales")

	# las laterales de la base: la animacion medida es `chop left` y el id no
	# lleva la palabra, asi que la regla mira LAS DOS cosas
	var cut := DATA.by_id(base, "Cut left")
	_check(String(cut.animation) == "chop left", "Cut left anima `chop left`")
	_check(CS.is_lateral(cut), "Cut left -> lateral por la animacion")
	_check(CS.kind_of(cut) == CS.CLIP_LATERAL, "kind_of devuelve el literal lateral")
	var down := DATA.by_id(base, "Downward cut")
	_check(not CS.is_lateral(down), "Downward cut -> sagital")
	_check(CS.kind_of(down) == CS.CLIP_SAGITAL, "kind_of devuelve el literal sagital")

	# casos sinteticos: una palabra clave basta, en id o en animation, y no
	# distingue mayusculas (los JSON de mods mezclan estilos)
	var cases := [
		[{"id": "x", "animation": "chop left"}, true, "chop left en animation"],
		[{"id": "foo cross bar"}, true, "cross en id"],
		[{"id": "X cut"}, true, "X cut en mayusculas"],
		[{"id": "kiriharai"}, true, "kiriharai"],
		[{"id": "spin attack"}, true, "spin"],
		[{"id": "nitoryu_twin_sweep"}, true, "sweep"],
		[{"id": "nitoryu_fan_sweep"}, true, "fan"],
		[{"id": "nitoryu_figure_eight"}, true, "figure_eight"],
		[{"id": "Nitoryu_CROSS_Slash"}, true, "mayusculas"],
		[{"id": "nitoryu_off_hand_downward_cut", "animation": "chop down"},
				false, "nitoryu_ descendente sigue sagital"],
		[{"id": "heavy swing"}, false, "heavy swing"],
		[{"id": "ma chudan"}, false, "ma chudan"],
		[{}, false, "tecnica vacia"],
	]
	for c in cases:
		_check(CS.is_lateral(c[0]) == bool(c[1]), "regla: %s" % String(c[2]))

	# ninguna otra tecnica de los dos JSON se cuela como lateral
	var wrong := 0
	for t in base + mods:
		var expected := String(t.get("id", "")) in (BASE_LATERAL + MODS_LATERAL)
		if CS.is_lateral(t) != expected:
			wrong += 1
	_check(wrong == 0, "ninguna tecnica mal clasificada (%d)" % wrong)
	_check(CS.CLIP_KINDS == ["sagital", "lateral"], "los dos valores de `clip`")


func _lateral_ids(list: Array) -> Array:
	var out := []
	for t in list:
		if CS.is_lateral(t):
			out.append(String(t.get("id", "")))
	out.sort()
	return out


# ---------------------------------------------------------------- 2. build ----

func _test_build() -> void:
	print("\n-- build compatible con BoneClip --")
	var base := DATA.load_all()
	var lat_tech := DATA.by_id(base, "Cut left")
	var lat := CS.build(sk, skel_path, lat_tech)
	_check(lat.has("clip"), "el diccionario trae `clip`")
	_check(String(lat.clip) == "lateral", "Cut left construye el clip lateral")
	_check(bool(lat.valid), "el retimer lateral es valido")
	_check(lat.anim is Animation, "`anim` es una Animation")
	_check(lat.source is Animation, "`source` es una Animation")
	_check(lat.retimer != null, "`retimer` viene del Retimer")
	_check(String(lat.skeleton_path) == skel_path, "`skeleton_path` se conserva")
	_check(absf(float(lat.duration) - float(lat_tech.playback_s)) < TOL,
			"duracion == playback_s medido (%.3f)" % float(lat.duration))
	_check(absf(float((lat.anim as Animation).length) - float(lat.duration)) < TOL,
			"length del clip == duracion del retimer")
	_check((lat.anim as Animation).get_track_count() == 13,
			"lateral: 13 tracks (%d)" % (lat.anim as Animation).get_track_count())
	_check((lat.source as Animation).get_track_count() == 13,
			"lateral: el clip de origen tambien tiene 13")
	# Cut left termina en el impacto (playback == impact): 4 marcas
	_check(lat.retimer.src_marks.size() == 4,
			"Cut left termina en el impacto: 4 marcas (%d)" % lat.retimer.src_marks.size())

	var sag_tech := DATA.by_id(base, "Downward cut")
	var sag := CS.build(sk, skel_path, sag_tech)
	_check(String(sag.clip) == "sagital", "Downward cut construye el clip sagital")
	_check(bool(sag.valid), "el retimer sagital es valido")
	_check((sag.anim as Animation).get_track_count() == 12,
			"sagital: 12 tracks (%d)" % (sag.anim as Animation).get_track_count())

	# compatibilidad: las claves de BoneClip.build estan todas, mas `clip`
	var raw := BC.build(sk, skel_path, sag_tech)
	var missing := []
	for k in raw.keys():
		if not sag.has(k):
			missing.append(k)
	_check(missing.is_empty(), "mismas claves que BoneClip.build (+ `clip`)")
	_check(sag.size() == raw.size() + 1, "exactamente una clave mas (%d vs %d)"
			% [sag.size(), raw.size()])
	_check(not raw.has("clip"), "BoneClip.build sigue sin `clip` (no se toco)")

	# todas las tecnicas de los dos JSON construyen un clip valido del tipo que
	# dice la regla y con la duracion medida
	var bad := 0
	var bad_kind := 0
	var bad_len := 0
	for t in DATA.load_all() + DATA.load_all("res://data/combat_mods.json"):
		var c := CS.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		if String(c.clip) != CS.kind_of(t):
			bad_kind += 1
		if absf(float(c.anim.length) - float(t.playback_s)) > TOL:
			bad_len += 1
	print("  tecnicas=%d invalidas=%d tipo_mal=%d longitud_mal=%d"
			% [82, bad, bad_kind, bad_len])
	_check(bad == 0 and bad_kind == 0 and bad_len == 0,
			"las 82 tecnicas construyen con el clip y la duracion correctos")


# -------------------------------------------------------------- 3. uniforme ----

func _test_uniform() -> void:
	print("\n-- control uniforme del A/B --")
	var base := DATA.load_all()
	var lat := CS.build(sk, skel_path, DATA.by_id(base, "Cut left"))
	var lat_uni := CS.uniform_variant(lat)
	_check(lat_uni is Animation, "uniform_variant devuelve una Animation")
	_check(lat_uni.get_track_count() == 13,
			"uniforme lateral conserva los 13 tracks (%d)" % lat_uni.get_track_count())
	_check(absf(lat_uni.length - float(lat.duration)) < TOL,
			"uniforme lateral dura lo mismo (%.3f)" % lat_uni.length)
	var n: int = lat.retimer.src_marks.size()
	var times := _key_times(lat_uni, 0)
	_check(times.size() == n, "uniforme lateral: %d claves (%d)" % [n, times.size()])
	if times.size() == n and n >= 2:
		var step := float(lat.duration) / float(n - 1)
		var uni_ok := true
		for i in n:
			if absf(float(times[i]) - step * float(i)) > TOL:
				uni_ok = false
		_check(uni_ok, "claves repartidas por igual cada %.3f s" % step)
	_check(_same_poses(lat.source, lat_uni),
			"uniforme lateral usa las MISMAS poses (solo cambia el tiempo)")

	var sag := CS.build(sk, skel_path, DATA.by_id(base, "Downward cut"))
	var sag_uni := CS.uniform_variant(sag)
	_check(sag_uni.get_track_count() == 12,
			"uniforme sagital conserva los 12 tracks (%d)" % sag_uni.get_track_count())
	_check(absf(sag_uni.length - float(sag.duration)) < TOL,
			"uniforme sagital dura lo mismo (%.3f)" % sag_uni.length)
	_check(_same_poses(sag.source, sag_uni),
			"uniforme sagital usa las MISMAS poses")

	# compatibilidad: un diccionario de BoneClip.build a secas (sin `clip`) se
	# trata como sagital y no rompe
	var raw := BC.build(sk, skel_path, DATA.by_id(base, "heavy swing"))
	var raw_uni := CS.uniform_variant(raw)
	_check(raw_uni.get_track_count() == 12,
			"dict sin `clip` -> uniforme sagital (%d tracks)" % raw_uni.get_track_count())
	_check(absf(raw_uni.length - float(raw.duration)) < TOL,
			"dict sin `clip`: conserva la duracion")


func _same_poses(src: Animation, retimed: Animation) -> bool:
	for ti in src.get_track_count():
		var keys := mini(src.track_get_key_count(ti), retimed.track_get_key_count(ti))
		for k in keys:
			var a: Variant = src.track_get_key_value(ti, k)
			var b: Variant = retimed.track_get_key_value(ti, k)
			if a is Quaternion and b is Quaternion:
				if not (a as Quaternion).is_equal_approx(b as Quaternion):
					return false
			elif a is Vector3 and b is Vector3:
				if not (a as Vector3).is_equal_approx(b as Vector3):
					return false
	return true


# ---------------------------------------------------------------- 4. reposo ----

func _test_rest() -> void:
	print("\n-- reposo --")
	var idle := CS.idle_animation(sk, skel_path)
	_check(idle.get_track_count() == 13,
			"idle de arena/A-B = superconjunto de 13 tracks (%d)" % idle.get_track_count())
	_check(_has_path(idle, "shoulder.R"), "idle resetea la clavicula (shoulder.R)")
	_check(_has_position_track(idle, "hips"), "idle trae el track de posicion de cadera")
	_check(idle.length > 0.99, "idle de 1 s (%.2f)" % idle.length)

	var sag_rest := CS.rest_animation(sk, skel_path)
	_check(sag_rest.get_track_count() == 12,
			"rest por defecto = sagital (12 tracks, %d)" % sag_rest.get_track_count())
	var lat_rest := CS.rest_animation(sk, skel_path, CS.CLIP_LATERAL)
	_check(lat_rest.get_track_count() == 13,
			"rest lateral = 13 tracks (%d)" % lat_rest.get_track_count())
	var other_rest := CS.rest_animation(sk, skel_path, "otro")
	_check(other_rest.get_track_count() == 12,
			"kind desconocido cae al sagital (%d)" % other_rest.get_track_count())


# ----------------------------------------------------------------- 5. escena ----

func _test_arena_scene() -> void:
	print("\n-- arena_model.tscn --")
	var packed: PackedScene = load("res://scenes/arena_model.tscn")
	_check(packed != null, "arena_model.tscn carga")
	if packed == null:
		return
	var arena := packed.instantiate()
	get_root().add_child(arena)
	await process_frame
	await process_frame
	_check(arena.anim != null, "la arena construyo el clip del primer ataque")
	_check(arena.tl != null, "la arena arranco la linea de tiempo")
	_check(arena.hud != null, "la arena tiene HUD")
	if arena.tl != null:
		var expected := CS.kind_of(arena.tl.tech)
		_check(String(arena.clip_kind) == expected,
				"clip_kind (%s) == regla para %s" % [arena.clip_kind, arena.tl.tech.id])
		var installed: Animation = arena.p1.ap.get_animation_library("").get_animation("idle")
		_check(installed != null and installed.get_track_count() == 13,
				"la arena instala el idle de 13 tracks")
	arena.queue_free()
	await process_frame


func _test_ab_scene() -> void:
	print("\n-- ab_test.tscn (modo --auto simulado) --")
	var packed: PackedScene = load("res://scenes/ab_test.tscn")
	_check(packed != null, "ab_test.tscn carga")
	if packed == null:
		return
	var ab := packed.instantiate()
	get_root().add_child(ab)
	await process_frame

	_check(ab.queue.size() > 0, "el A/B armo la cola (%d intentos)" % ab.queue.size())
	var mixed_ok := true
	var lat := 0
	for t in ab.queue:
		if not (CS.kind_of(t) in CS.CLIP_KINDS):
			mixed_ok = false
		if CS.is_lateral(t):
			lat += 1
	_check(mixed_ok, "cada intento de la cola usa el clip que dice la regla")
	var mods_in_default := 0
	for t in ab.queue:
		if String(t.get("id", "")).begins_with("nitoryu_"):
			mods_in_default += 1
	_check(mods_in_default == 0, "sin --mods la cola no trae Nitoryu (%d)" % mods_in_default)

	# `--mods`: misma funcion que usa `_ready` al arrancar con el flag
	var base_only: Array = ab._collect_attacks(false)
	var with_mods: Array = ab._collect_attacks(true)
	_check(base_only.size() == 34,
			"sin --mods: 34 ataques de la base (%d)" % base_only.size())
	_check(with_mods.size() == 72,
			"con --mods: 72 ataques (base 34 + Nitoryu 38) (%d)" % with_mods.size())
	var by_id := {}
	var nitoryu := 0
	for t in with_mods:
		var id := String(t.get("id", ""))
		by_id[id] = t
		if id.begins_with("nitoryu_"):
			nitoryu += 1
	_check(nitoryu == 38, "con --mods entran las 38 de Nitoryu (%d)" % nitoryu)
	_check(by_id.size() == with_mods.size(),
			"sin ids duplicados al mezclar (%d unicos)" % by_id.size())
	var missing := []
	for id in MODS_LATERAL:
		if not by_id.has(id):
			missing.append(id)
		elif CS.kind_of(by_id[id]) != CS.CLIP_LATERAL:
			missing.append(id)
	_check(missing.is_empty(),
			"las %d laterales de Nitoryu entran y el selector las marca lateral (%s)"
			% [MODS_LATERAL.size(), str(missing)])
	# sin `--controls` el filtro de pares identicos deja fuera `Cut left` y
	# `Cut left static`, que son los DOS laterales de la base: la cola por
	# defecto es toda sagital. Por eso el lateral se prueba forzandolo abajo.
	_check(lat == 0, "por defecto la cola es sagital (0 laterales de %d)" % ab.queue.size())
	_check(String(ab.cur.get("clip", "")) == CS.kind_of(ab.cur),
			"el intento en curso anota el clip que le toca")
	_check(ab.anim_a != null and ab.anim_b != null, "A y B construidos")
	if ab.anim_a != null and ab.anim_b != null:
		_check(ab.anim_a.get_track_count() == ab.anim_b.get_track_count(),
				"medido y uniforme son del MISMO clip (%d tracks)"
				% ab.anim_a.get_track_count())
		_check(String(ab.anim_a.track_get_path(0)) == String(ab.anim_b.track_get_path(0)),
				"y animan el mismo esqueleto")

	# fuerza un intento LATERAL y otro SAGITAL: es el mismo camino que usa el
	# A/B cuando la tecnica es de barrido, pero sin depender del barajado. La
	# cola lleva un intento de mas para que `_record()` no llegue a `_finish()`
	# (que programa el cierre de la escena a los 2 s).
	var base := DATA.load_all()
	var lat_tech := DATA.by_id(base, "Cut left")
	var sag_tech := DATA.by_id(base, "Downward cut")
	ab.queue = [lat_tech, sag_tech, sag_tech]
	ab.trial = 0
	ab._begin_trial()
	await process_frame
	_check(String(ab.cur.get("clip", "")) == CS.CLIP_LATERAL,
			"intento forzado: clip=lateral")
	_check(ab.anim_a.get_track_count() == 13 and ab.anim_b.get_track_count() == 13,
			"lateral medido y uniforme: 13 tracks (%d/%d)"
			% [ab.anim_a.get_track_count(), ab.anim_b.get_track_count()])

	# dos votos simulados (lo que hace `--auto` sin teclas): uno lateral y otro
	# sagital, para que el CSV lleve los dos valores
	ab._record(1)
	await process_frame
	_check(String(ab.cur.get("clip", "")) == CS.CLIP_SAGITAL,
			"intento forzado: clip=sagital")
	_check(ab.anim_a.get_track_count() == 12 and ab.anim_b.get_track_count() == 12,
			"sagital medido y uniforme: 12 tracks (%d/%d)"
			% [ab.anim_a.get_track_count(), ab.anim_b.get_track_count()])
	ab._record(2)
	await process_frame
	_check(ab.rows.size() == 2, "dos intentos registrados (%d)" % ab.rows.size())
	var clips_ok := true
	var winners_ok := true
	for r in ab.rows:
		if not (String(r.get("clip", "")) in CS.CLIP_KINDS):
			clips_ok = false
		if not (String(r.get("winner", "")) in ["measured", "uniform"]):
			winners_ok = false
	_check(clips_ok, "cada fila anota clip=sagital|lateral")
	_check(winners_ok, "la semantica measured/uniform no cambia")

	# CSV: se escribe de verdad, se comprueba y se RESTAURA el que hubiera
	var csv_abs := ProjectSettings.globalize_path(CSV_PATH)
	var had_csv := FileAccess.file_exists(CSV_PATH)
	var backup := FileAccess.get_file_as_bytes(CSV_PATH) if had_csv else PackedByteArray()
	ab._write_csv()
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	_check(f != null, "el A/B escribe el CSV")
	if f != null:
		var header := f.get_line()
		var lines := 0
		var last_col_ok := true
		while not f.eof_reached():
			var line := f.get_line()
			if line.strip_edges() == "":
				continue
			lines += 1
			var last := line.get_slice(",", line.get_slice_count(",") - 1)
			last_col_ok = last_col_ok and (last in CS.CLIP_KINDS)
		f.close()
		_check(header.ends_with(",clip"), "el CSV anade la columna `clip` al final")
		_check(header.begins_with("trial,tech,choice,winner,order"),
				"las columnas existentes y su orden no cambian")
		_check(lines == 2, "una fila por intento (%d)" % lines)
		_check(last_col_ok, "cada fila del CSV trae el clip")
	if had_csv:
		var out := FileAccess.open(csv_abs, FileAccess.WRITE)
		if out != null:
			out.store_buffer(backup)
			out.close()
	elif FileAccess.file_exists(CSV_PATH):
		DirAccess.remove_absolute(csv_abs)

	ab.queue_free()
	await process_frame


# ------------------------------------------------------------------ util ----

func _has_path(a: Animation, bone: String) -> bool:
	for ti in a.get_track_count():
		if String(a.track_get_path(ti)).ends_with(":" + bone):
			return true
	return false


func _has_position_track(a: Animation, bone: String) -> bool:
	for ti in a.get_track_count():
		if a.track_get_type(ti) == Animation.TYPE_POSITION_3D \
				and String(a.track_get_path(ti)).ends_with(":" + bone):
			return true
	return false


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
