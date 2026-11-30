extends SceneTree
## Test headless del SELECTOR DE CLIP (`game/scripts/clip_selector.gd`).
##
##   godot --headless --path game -s scripts/test_clip_selector.gd
##
## Comprueba (suite 15):
##   1. REGLA: las tecnicas laterales/cruzadas caen en el clip lateral, las
##      descendentes en el descendente y el resto en el sagital, con la prioridad
##      lateral -> descendente -> sagital. La lista exacta se contrasta contra los
##      dos JSON (`combat.json` y `combat_mods.json`), no contra una copia a mano.
##   2. BUILD: el diccionario es compatible con `BoneClip.build` (mismas claves)
##      mas `clip`, el clip lateral trae 13 tracks y el descendente/sagital 12, y
##      la duracion es el `playback_s` medido.
##   3. UNIFORME: `uniform_variant()` despacha al modulo correcto (13 vs 12
##      tracks), conserva las MISMAS poses y reparte las claves por igual.
##      Un diccionario de `BoneClip.build` a secas sigue funcionando (sagital).
##   4. REPOSO: el idle de la arena/A-B es el superconjunto (13 tracks, resetea
##      la clavicula) y `rest_animation(kind)` elige el juego de tracks; el
##      descendente usa el mismo juego de 12 que el sagital.
##   5. ESCENA: `arena_model.tscn` carga, ataca con el clip que dice el selector
##      y anota `clip_kind`; `ab_test.tscn` carga, construye medido y uniforme
##      del mismo clip y escribe la columna `clip` del CSV.
##
## No abre ventana ni usa el editor: todo headless sobre el maniqui .glb.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CS := preload("res://scripts/clip_selector.gd")
const BC := preload("res://scripts/bone_clip.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const CD := preload("res://scripts/clip_downward.gd")
const CF := preload("res://scripts/clip_fit.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.002
const CSV_PATH := "res://data/ab_results.csv"

## Lista exacta que sale de `LATERAL_KEYS` y `DOWNWARD_KEYS` sobre los JSON
## versionados. Si se cambia una palabra clave hay que actualizar esto y
## `docs/m0-clips.md`.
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
const BASE_DESCENDENTE := [
	"Downward cut",
	"Downward cut static",
]
const MODS_DESCENDENTE := [
	"nitoryu_double_chop",
	"nitoryu_leg_cut",
	"nitoryu_main_hand_backhand",
	"nitoryu_main_hand_chop",
	"nitoryu_main_hand_level_cut",
	"nitoryu_off_hand_backhand",
	"nitoryu_off_hand_belly_cut",
	"nitoryu_off_hand_downward_cut",
	"nitoryu_off_hand_downward_cut_static",
	"nitoryu_off_hand_high_cut",
	"nitoryu_off_hand_shoulder_cut",
	"nitoryu_one_two",
	"nitoryu_three_cuts",
	"nitoryu_twin_overhead",
	"nitoryu_twin_shear",
]
const BASE_PESADO := ["heavy downcut", "heavy swing"]
const MODS_PESADO := []
const BASE_BIGCHOP := ["heavy downcut v2"]
const MODS_BIGCHOP := [
	"nitoryu_big_chop",
	"nitoryu_big_chop_2",
	"nitoryu_our_rengeki",
]
const BASE_COMBO := ["Downward combo"]
const MODS_COMBO := ["nitoryu_off_hand_combo", "nitoryu_two_step"]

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

	var base_lat := _ids_with(base, CS.CLIP_LATERAL)
	var mods_lat := _ids_with(mods, CS.CLIP_LATERAL)
	_check(base_lat == BASE_LATERAL,
			"base: laterales exactas %s" % str(BASE_LATERAL))
	_check(mods_lat == MODS_LATERAL,
			"mods: laterales exactas (%d)" % MODS_LATERAL.size())
	_check(base_lat.size() == 2, "base: 2 de 44 son laterales")
	_check(mods_lat.size() == 12, "mods: 12 de 38 son laterales")

	var base_down := _ids_with(base, CS.CLIP_DESCENDENTE)
	var mods_down := _ids_with(mods, CS.CLIP_DESCENDENTE)
	_check(base_down == BASE_DESCENDENTE,
			"base: descendentes exactas (%d)" % BASE_DESCENDENTE.size())
	_check(mods_down == MODS_DESCENDENTE,
			"mods: descendentes exactas (%d)" % MODS_DESCENDENTE.size())
	_check(base_down.size() == 2, "base: 2 de 44 son descendentes")
	_check(mods_down.size() == 15, "mods: 15 de 38 son descendentes")

	# los tres clips nuevos: cada uno con su nombre de animacion medido
	var base_pes := _ids_with(base, CS.CLIP_PESADO)
	var mods_pes := _ids_with(mods, CS.CLIP_PESADO)
	_check(base_pes == BASE_PESADO, "base: pesados exactos %s" % str(BASE_PESADO))
	_check(mods_pes == MODS_PESADO, "mods: sin pesados (%d)" % mods_pes.size())

	var base_big := _ids_with(base, CS.CLIP_BIGCHOP)
	var mods_big := _ids_with(mods, CS.CLIP_BIGCHOP)
	_check(base_big == BASE_BIGCHOP, "base: `bigchopv2` exacto %s" % str(BASE_BIGCHOP))
	_check(mods_big == MODS_BIGCHOP,
			"mods: `bigchopv2` exacto (%d)" % MODS_BIGCHOP.size())

	var base_com := _ids_with(base, CS.CLIP_COMBO)
	var mods_com := _ids_with(mods, CS.CLIP_COMBO)
	_check(base_com == BASE_COMBO, "base: combo exacto %s" % str(BASE_COMBO))
	_check(mods_com == MODS_COMBO, "mods: combo exacto (%d)" % MODS_COMBO.size())

	_check(base_lat.size() + base_down.size() + base_pes.size() \
			+ base_big.size() + base_com.size() == 8,
			"base: 8 de 44 no son sagitales (%d)"
			% (base_lat.size() + base_down.size() + base_pes.size() \
			+ base_big.size() + base_com.size()))

	# las laterales de la base: la animacion medida es `chop left` y el id no
	# lleva la palabra, asi que la regla mira LAS DOS cosas
	var cut := DATA.by_id(base, "Cut left")
	_check(String(cut.animation) == "chop left", "Cut left anima `chop left`")
	_check(CS.is_lateral(cut), "Cut left -> lateral por la animacion")
	_check(CS.kind_of(cut) == CS.CLIP_LATERAL, "kind_of devuelve el literal lateral")
	# `chop left` tambien lleva "chop": la prioridad lateral manda
	_check(CS.is_downward(cut), "Cut left tambien casaria la clave `chop`")
	_check(CS.kind_of(cut) == CS.CLIP_LATERAL,
			"pero la prioridad lateral -> descendente -> sagital lo deja lateral")

	var down := DATA.by_id(base, "Downward cut")
	_check(String(down.animation) == "chop down", "Downward cut anima `chop down`")
	_check(not CS.is_lateral(down), "Downward cut no es lateral")
	_check(CS.is_downward(down), "Downward cut -> descendente por `chop`/`down`")
	_check(CS.kind_of(down) == CS.CLIP_DESCENDENTE,
			"kind_of devuelve el literal descendente")

	var sag := DATA.by_id(base, "ma Double strike")
	_check(not CS.is_lateral(sag) and not CS.is_downward(sag),
			"ma Double strike no es ni lateral ni descendente")
	_check(CS.kind_of(sag) == CS.CLIP_SAGITAL, "-> sagital")

	# casos sinteticos: una palabra clave basta, en id o en animation, y no
	# distingue mayusculas (los JSON de mods mezclan estilos)
	var cases := [
		[{"id": "x", "animation": "chop left"}, "lateral", "chop left en animation"],
		[{"id": "foo cross bar"}, "lateral", "cross en id"],
		[{"id": "X cut"}, "lateral", "X cut en mayusculas"],
		[{"id": "kiriharai"}, "lateral", "kiriharai"],
		[{"id": "spin attack"}, "lateral", "spin"],
		[{"id": "nitoryu_twin_sweep"}, "lateral", "sweep"],
		[{"id": "nitoryu_fan_sweep"}, "lateral", "fan"],
		[{"id": "nitoryu_figure_eight"}, "lateral", "figure_eight"],
		[{"id": "Nitoryu_CROSS_Slash"}, "lateral", "mayusculas"],
		[{"id": "nitoryu_off_hand_downward_cut", "animation": "chop down"},
				"descendente", "nitoryu_ descendente"],
		[{"id": "heavy swing"}, "pesado", "heavy swing"],
		[{"id": "heavy downcut v2", "animation": "bigchopv2"},
				"bigchop", "heavy downcut v2 -> bigchopv2"],
		[{"id": "nitoryu_big_chop"}, "bigchop", "big_chop en el id"],
		[{"id": "Downward combo", "animation": "downward combo"},
				"combo", "downward combo"],
		[{"id": "nitoryu_off_hand_combo"}, "combo", "combo en el id"],
		[{"id": "overhead smash"}, "descendente", "overhead"],
		[{"id": "zangeki1"}, "descendente", "zangeki"],
		[{"id": "chop down static"}, "descendente", "chop down"],
		[{"id": "ma chudan"}, "sagital", "ma chudan"],
		[{"id": "Block up", "animation": "blk front hi"}, "sagital", "bloqueo"],
		[{}, "sagital", "tecnica vacia"],
	]
	for c in cases:
		_check(CS.kind_of(c[0]) == String(c[1]), "regla: %s" % String(c[2]))

	# ninguna tecnica de los dos JSON se cuela en el clip equivocado
	var wrong := 0
	for t in base + mods:
		var id := String(t.get("id", ""))
		var expected := CS.CLIP_SAGITAL
		if id in BASE_LATERAL or id in MODS_LATERAL:
			expected = CS.CLIP_LATERAL
		elif id in BASE_COMBO or id in MODS_COMBO:
			expected = CS.CLIP_COMBO
		elif id in BASE_BIGCHOP or id in MODS_BIGCHOP:
			expected = CS.CLIP_BIGCHOP
		elif id in BASE_PESADO or id in MODS_PESADO:
			expected = CS.CLIP_PESADO
		elif id in BASE_DESCENDENTE or id in MODS_DESCENDENTE:
			expected = CS.CLIP_DESCENDENTE
		if CS.kind_of(t) != expected:
			wrong += 1
	_check(wrong == 0, "ninguna tecnica mal clasificada (%d)" % wrong)
	_check(CS.CLIP_KINDS == ["sagital", "descendente", "lateral", "pesado",
			"bigchop", "combo"], "los seis valores de `clip`")


func _ids_with(list: Array, kind: String) -> Array:
	var out := []
	for t in list:
		if CS.kind_of(t) == kind:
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
	# con el volcado local `Cut left` usa el clip DENSO (20 tracks, 12-20 claves
	# por hueso); sin el, el de 5 poses (13 tracks). Las dos cosas son validas.
	var dense_lat := bool(lat.get("dense", false))
	_check(dense_lat == CF.available("chop left"),
			"Cut left: denso solo si hay volcado de `chop left` (%s)" % str(dense_lat))
	var lat_tracks := (lat.anim as Animation).get_track_count()
	_check(lat_tracks == (20 if dense_lat else 13),
			"lateral: %d tracks (%d)" % [20 if dense_lat else 13, lat_tracks])
	_check((lat.source as Animation).get_track_count() == lat_tracks,
			"lateral: el clip de origen trae los mismos %d" % lat_tracks)
	if dense_lat:
		_check(lat_tracks == 20 and int(lat.keys_total) > 200,
				"lateral denso: 20 huesos y %d claves" % int(lat.keys_total))
		_check(_dense_keys_ok(lat.anim as Animation), "lateral denso: 12-20 claves por track")
		_check(float(lat.duration) == float(lat_tech.playback_s)
				or absf(float(lat.duration) - float(lat_tech.playback_s)) < TOL,
				"lateral denso: el retimer lleva la base a playback_s")
	else:
		# Cut left termina en el impacto (playback == impact): 4 marcas
		_check(lat.retimer.src_marks.size() == 4,
				"Cut left termina en el impacto: 4 marcas (%d)"
				% lat.retimer.src_marks.size())

	var down_tech := DATA.by_id(base, "Downward cut")
	var down := CS.build(sk, skel_path, down_tech)
	_check(String(down.clip) == "descendente",
			"Downward cut construye el clip descendente")
	_check(bool(down.valid), "el retimer descendente es valido")
	var dense_down := bool(down.get("dense", false))
	_check(dense_down == CF.available("chop down"),
			"Downward cut: denso solo si hay volcado (%s)" % str(dense_down))
	var down_tracks := (down.anim as Animation).get_track_count()
	_check(down_tracks == (20 if dense_down else 12),
			"descendente: %d tracks (%d)" % [20 if dense_down else 12, down_tracks])
	_check((down.source as Animation).get_track_count() == down_tracks,
			"descendente: el clip de origen trae los mismos %d" % down_tracks)
	if not dense_down:
		_check(down.retimer.src_marks.size() == 5,
				"Downward cut trae 5 marcas (pico incluido): %d"
				% down.retimer.src_marks.size())
	_check(absf(float(down.duration) - float(down_tech.playback_s)) < TOL,
			"descendente: duracion == playback_s medido (%.3f)" % float(down.duration))

	# los tres clips nuevos se construyen con su tecnica y duran lo medido
	var new_kinds := [
		["heavy downcut", CS.CLIP_PESADO, 13, 6],
		["heavy downcut v2", CS.CLIP_BIGCHOP, 13, 6],
		["Downward combo", CS.CLIP_COMBO, 13, 8],
	]
	for row in new_kinds:
		var tech := DATA.by_id(base, String(row[0]))
		var c := CS.build(sk, skel_path, tech)
		_check(String(c.clip) == String(row[1]),
				"%s -> clip %s" % [String(row[0]), String(row[1])])
		_check(bool(c.valid), "%s: retimer valido" % String(row[0]))
		var dense_c := bool(c.get("dense", false))
		var anim_name := String(tech.get("animation", "")).to_lower()
		_check(dense_c == CF.available(anim_name),
				"%s: denso == hay volcado (%s)" % [String(row[0]), str(dense_c)])
		var want := 20 if dense_c else int(row[2])
		_check((c.anim as Animation).get_track_count() == want,
				"%s: %d tracks (%d)" % [String(row[0]), want,
				(c.anim as Animation).get_track_count()])
		_check(absf(float(c.duration) - float(tech.playback_s)) < TOL,
				"%s: duracion == playback_s (%.3f)" % [String(row[0]),
				float(c.duration)])
		if not dense_c:
			_check(c.retimer.src_marks.size() == int(row[3]),
					"%s: %d marcas (%d)" % [String(row[0]), int(row[3]),
					c.retimer.src_marks.size()])

	var sag_tech := DATA.by_id(base, "ma Double strike")
	var sag := CS.build(sk, skel_path, sag_tech)
	_check(String(sag.clip) == "sagital",
			"ma Double strike construye el clip sagital")
	_check(bool(sag.valid), "el retimer sagital es valido")
	_check((sag.anim as Animation).get_track_count() == 12,
			"sagital: 12 tracks (%d)" % (sag.anim as Animation).get_track_count())
	# sin volcado, el descendente usa EL MISMO juego de tracks que el sagital
	if not dense_down:
		_check(_paths(down.source) == _paths(sag.source),
				"descendente y sagital animan los mismos 12 huesos")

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
	var counts := {}
	var dense_n := 0
	for t in DATA.load_all() + DATA.load_all("res://data/combat_mods.json"):
		var c := CS.build(sk, skel_path, t)
		if not bool(c.valid) or c.anim == null:
			bad += 1
			continue
		if bool(c.get("dense", false)):
			dense_n += 1
		var kind := String(c.clip)
		counts[kind] = int(counts.get(kind, 0)) + 1
		if kind != CS.kind_of(t):
			bad_kind += 1
		if absf(float(c.anim.length) - float(t.playback_s)) > TOL:
			bad_len += 1
	print("  tecnicas=%d invalidas=%d tipo_mal=%d longitud_mal=%d  %s"
			% [82, bad, bad_kind, bad_len, str(counts)])
	_check(bad == 0 and bad_kind == 0 and bad_len == 0,
			"las 82 tecnicas construyen con el clip y la duracion correctos")
	print("  densos: %d de 82 tecnicas usan un clip reconstruido de la medida" % dense_n)
	if CF.available("chop down"):
		_check(dense_n >= 12,
				"con volcado, >= 12 de 82 usan clip denso (%d)" % dense_n)
		_check(dense_n < 82, "el resto cae al clip de 5 poses (%d de 82)" % (82 - dense_n))
	_check(int(counts.get(CS.CLIP_DESCENDENTE, 0)) == 17,
			"17 de 82 tecnicas usan el clip descendente (%d)"
			% int(counts.get(CS.CLIP_DESCENDENTE, 0)))
	_check(int(counts.get(CS.CLIP_LATERAL, 0)) == 14,
			"14 de 82 tecnicas usan el clip lateral (%d)"
			% int(counts.get(CS.CLIP_LATERAL, 0)))
	_check(int(counts.get(CS.CLIP_PESADO, 0)) == 2,
			"2 de 82 usan el clip pesado (%d)"
			% int(counts.get(CS.CLIP_PESADO, 0)))
	_check(int(counts.get(CS.CLIP_BIGCHOP, 0)) == 4,
			"4 de 82 usan el clip bigchop (%d)"
			% int(counts.get(CS.CLIP_BIGCHOP, 0)))
	_check(int(counts.get(CS.CLIP_COMBO, 0)) == 3,
			"3 de 82 usan el clip combo (%d)"
			% int(counts.get(CS.CLIP_COMBO, 0)))
	_check(int(counts.get(CS.CLIP_SAGITAL, 0)) == 42,
			"42 de 82 tecnicas siguen en el sagital (%d)"
			% int(counts.get(CS.CLIP_SAGITAL, 0)))


func _paths(a: Animation) -> Array:
	var out := []
	for ti in a.get_track_count():
		out.append(String(a.track_get_path(ti)))
	out.sort()
	return out


# -------------------------------------------------------------- 3. uniforme ----

func _test_uniform() -> void:
	print("\n-- control uniforme del A/B --")
	var base := DATA.load_all()
	var lat := CS.build(sk, skel_path, DATA.by_id(base, "Cut left"))
	var lat_uni := CS.uniform_variant(lat)
	_check(lat_uni is Animation, "uniform_variant devuelve una Animation")
	_check(lat_uni.get_track_count() == (lat.anim as Animation).get_track_count(),
			"uniforme lateral conserva los tracks (%d)" % lat_uni.get_track_count())
	_check(absf(lat_uni.length - float(lat.duration)) < TOL,
			"uniforme lateral dura lo mismo (%.3f)" % lat_uni.length)
	# el control uniforme tiene las MISMAS claves que la fuente: las 12-20 por
	# hueso en un clip denso, las marcas del retimer en uno de 5 poses
	var dense_lat_u := bool(lat.get("dense", false))
	var n: int = (lat.source as Animation).track_get_key_count(0) if dense_lat_u \
			else lat.retimer.src_marks.size()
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

	var sag := CS.build(sk, skel_path, DATA.by_id(base, "ma Double strike"))
	var sag_uni := CS.uniform_variant(sag)
	_check(sag_uni.get_track_count() == 12,
			"uniforme sagital conserva los 12 tracks (%d)" % sag_uni.get_track_count())
	_check(absf(sag_uni.length - float(sag.duration)) < TOL,
			"uniforme sagital dura lo mismo (%.3f)" % sag_uni.length)
	_check(_same_poses(sag.source, sag_uni),
			"uniforme sagital usa las MISMAS poses")

	var down := CS.build(sk, skel_path, DATA.by_id(base, "Downward cut"))
	var down_uni := CS.uniform_variant(down)
	_check(down_uni is Animation, "uniform_variant descendente devuelve una Animation")
	_check(down_uni.get_track_count() == (down.anim as Animation).get_track_count(),
			"uniforme descendente conserva los tracks (%d)"
			% down_uni.get_track_count())
	_check(absf(down_uni.length - float(down.duration)) < TOL,
			"uniforme descendente dura lo mismo (%.3f)" % down_uni.length)
	_check(_same_poses(down.source, down_uni),
			"uniforme descendente usa las MISMAS poses")
	var dn: int = (down.source as Animation).track_get_key_count(0) \
			if bool(down.get("dense", false)) else down.retimer.src_marks.size()
	var dtimes := _key_times(down_uni, 0)
	_check(dtimes.size() == dn, "uniforme descendente: %d claves (%d)"
			% [dn, dtimes.size()])

	# el control uniforme despacha tambien a los tres clips nuevos y conserva
	# sus poses (solo cambia el reparto temporal)
	for tech_name in ["heavy downcut", "heavy downcut v2", "Downward combo"]:
		var tech := DATA.by_id(base, String(tech_name))
		var measured := CS.build(sk, skel_path, tech)
		var uni := CS.uniform_variant(measured)
		_check(uni is Animation, "uniforme %s es Animation" % String(tech_name))
		_check(uni.get_track_count() == (measured.anim as Animation).get_track_count(),
				"uniforme %s conserva los tracks (%d)" % [String(tech_name),
				uni.get_track_count()])
		_check(absf(uni.length - float(measured.duration)) < TOL,
				"uniforme %s dura lo mismo (%.3f)" % [String(tech_name), uni.length])
		_check(_same_poses(measured.source, uni),
				"uniforme %s usa las MISMAS poses" % String(tech_name))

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
	_check(idle.get_track_count() == 20,
			"idle de arena/A-B = superconjunto de 20 tracks (%d)" % idle.get_track_count())
	_check(_has_path(idle, "shoulder.R"), "idle resetea la clavicula (shoulder.R)")
	_check(_has_path(idle, "neck") and _has_path(idle, "head"),
			"idle resetea cuello y cabeza (los clips densos los animan)")
	_check(_has_path(idle, "hand.L") and _has_path(idle, "foot.L"),
			"idle resetea el lado izquierdo")
	_check(_has_rotation_track(idle, "hips"),
			"idle trae la rotacion de cadera (los clips densos la animan)")
	_check(_has_position_track(idle, "hips"), "idle trae el track de posicion de cadera")
	_check(idle.length > 0.99, "idle de 1 s (%.2f)" % idle.length)

	var sag_rest := CS.rest_animation(sk, skel_path)
	_check(sag_rest.get_track_count() == 12,
			"rest por defecto = sagital (12 tracks, %d)" % sag_rest.get_track_count())
	var lat_rest := CS.rest_animation(sk, skel_path, CS.CLIP_LATERAL)
	_check(lat_rest.get_track_count() == 13,
			"rest lateral = 13 tracks (%d)" % lat_rest.get_track_count())
	var down_rest := CS.rest_animation(sk, skel_path, CS.CLIP_DESCENDENTE)
	_check(down_rest.get_track_count() == 12,
			"rest descendente = 12 tracks (%d)" % down_rest.get_track_count())
	_check(_paths(down_rest) == _paths(sag_rest),
			"rest descendente y sagital animan los mismos huesos")
	_check(_has_position_track(down_rest, "hips"),
			"rest descendente trae el track de posicion de cadera")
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
		_check(installed != null and installed.get_track_count() == 20,
				"la arena instala el idle de 20 tracks")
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
	var queue_kinds := {}
	for t in ab.queue:
		var k := CS.kind_of(t)
		queue_kinds[k] = int(queue_kinds.get(k, 0)) + 1
	print("  cola por defecto: %s" % str(queue_kinds))
	_check(queue_kinds.size() >= 4,
			"la cola por defecto mezcla >= 4 clips distintos (%d: %s)"
			% [queue_kinds.size(), str(queue_kinds)])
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
	var missing_down := []
	for id in MODS_DESCENDENTE:
		if not by_id.has(id):
			missing_down.append(id)
		elif CS.kind_of(by_id[id]) != CS.CLIP_DESCENDENTE:
			missing_down.append(id)
	_check(missing_down.is_empty(),
			"las %d descendentes de Nitoryu entran y se marcan descendente (%s)"
			% [MODS_DESCENDENTE.size(), str(missing_down)])
	# sin `--controls` el filtro de pares identicos deja fuera `Cut left` y
	# `Cut left static`, que son los DOS laterales de la base: la cola por
	# defecto no trae laterales. Si trae descendentes (casi toda la base de
	# cortes). Por eso el lateral se prueba forzandolo abajo.
	_check(lat == 0, "por defecto la cola no trae laterales (0 de %d)" % ab.queue.size())
	var down_in_queue := 0
	for t in ab.queue:
		if CS.kind_of(t) == CS.CLIP_DESCENDENTE:
			down_in_queue += 1
	_check(down_in_queue > 0,
			"por defecto la cola SI trae descendentes (%d de %d)"
			% [down_in_queue, ab.queue.size()])
	_check(String(ab.cur.get("clip", "")) == CS.kind_of(ab.cur),
			"el intento en curso anota el clip que le toca")
	_check(ab.anim_a != null and ab.anim_b != null, "A y B construidos")
	if ab.anim_a != null and ab.anim_b != null:
		_check(ab.anim_a.get_track_count() == ab.anim_b.get_track_count(),
				"medido y uniforme son del MISMO clip (%d tracks)"
				% ab.anim_a.get_track_count())
		_check(String(ab.anim_a.track_get_path(0)) == String(ab.anim_b.track_get_path(0)),
				"y animan el mismo esqueleto")

	# fuerza un intento LATERAL, uno DESCENDENTE y otro SAGITAL: es el mismo
	# camino que usa el A/B cuando la tecnica es de barrido o de tajo, pero sin
	# depender del barajado. La cola lleva un intento de mas para que `_record()`
	# no llegue a `_finish()` (que programa el cierre de la escena a los 2 s).
	var base := DATA.load_all()
	var lat_tech := DATA.by_id(base, "Cut left")
	var down_tech := DATA.by_id(base, "Downward cut")
	var sag_tech := DATA.by_id(base, "ma Double strike")
	ab.queue = [lat_tech, down_tech, sag_tech, sag_tech]
	ab.trial = 0
	ab._begin_trial()
	await process_frame
	_check(String(ab.cur.get("clip", "")) == CS.CLIP_LATERAL,
			"intento forzado: clip=lateral")
	var lat_tracks := 20 if CF.available("chop left") else 13
	_check(ab.anim_a.get_track_count() == lat_tracks
			and ab.anim_b.get_track_count() == lat_tracks,
			"lateral medido y uniforme: %d tracks (%d/%d)"
			% [lat_tracks, ab.anim_a.get_track_count(), ab.anim_b.get_track_count()])

	# dos votos simulados (lo que hace `--auto` sin teclas): uno descendente,
	# otro sagital y otro lateral, para que el CSV lleve los tres valores
	ab._record(1)
	await process_frame
	_check(String(ab.cur.get("clip", "")) == CS.CLIP_DESCENDENTE,
			"intento forzado: clip=descendente")
	var down_tracks := 20 if CF.available("chop down") else 12
	_check(ab.anim_a.get_track_count() == down_tracks
			and ab.anim_b.get_track_count() == down_tracks,
			"descendente medido y uniforme: %d tracks (%d/%d)"
			% [down_tracks, ab.anim_a.get_track_count(), ab.anim_b.get_track_count()])
	ab._record(2)
	await process_frame
	_check(String(ab.cur.get("clip", "")) == CS.CLIP_SAGITAL,
			"intento forzado: clip=sagital")
	_check(ab.anim_a.get_track_count() == 12 and ab.anim_b.get_track_count() == 12,
			"sagital medido y uniforme: 12 tracks (%d/%d)"
			% [ab.anim_a.get_track_count(), ab.anim_b.get_track_count()])
	ab._record(2)
	await process_frame
	_check(ab.rows.size() == 3, "tres intentos registrados (%d)" % ab.rows.size())
	var clips_ok := true
	var winners_ok := true
	for r in ab.rows:
		if not (String(r.get("clip", "")) in CS.CLIP_KINDS):
			clips_ok = false
		if not (String(r.get("winner", "")) in ["measured", "uniform"]):
			winners_ok = false
	_check(clips_ok, "cada fila anota clip=sagital|descendente|lateral")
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
		_check(lines == 3, "una fila por intento (%d)" % lines)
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


func _has_rotation_track(a: Animation, bone: String) -> bool:
	for ti in a.get_track_count():
		if a.track_get_type(ti) == Animation.TYPE_ROTATION_3D \
				and String(a.track_get_path(ti)).ends_with(":" + bone):
			return true
	return false


## Un clip denso trae 12-20 claves por track (no una por frame ni 8 a mano).
func _dense_keys_ok(a: Animation) -> bool:
	for ti in a.get_track_count():
		var n := a.track_get_key_count(ti)
		if n < 12 or n > 20:
			return false
	return a.get_track_count() > 0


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
