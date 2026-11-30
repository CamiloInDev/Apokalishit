extends Node3D
## GALERIA DE CLIPS M0: ensena, sin votar nada, las 14 animaciones base de las
## que salen los seis clips propios (sagital/descendente/lateral/pesado/bigchop/
## combo) y el clip DENSO reconstruido de la medida (`clip_fit.gd`).
##
##   godot --path game scenes/clip_gallery.tscn
##
## DOS MODOS (`T`)
##   bases    las 14 animaciones base con clip denso: nombres legibles, tipo de
##            clip y TODAS las tecnicas que las usan.
##   tecnicas las 82 tecnicas jugables (`combat.json` 44 + `combat_mods.json`
##            38), una a una, con su id, su animacion base, el clip con el que
##            se dibuja, su `playback_s`, si es densa o de 5 poses y sus claves.
##
## POR QUE EXISTE
## --------------
## La arena ensena UN ataque al azar y el test A/B pide votar a ciegas. Esta
## escena es la vitrina: se recorren las bases o las 82 tecnicas de una en una,
## se ve el clip ya retimeado al `playback_s` de la tecnica, y con `S` se cambia
## al MISMO clip con las claves repartidas por igual (el control del A/B). No
## toca la arena, el A/B ni `game/data/`: solo lee los dos JSON de combate y
## compone lo que ya existe (`ClipSelector`).
##
## TECLAS (todas documentadas en pantalla)
##   ← / A     anterior
##   → / D     siguiente
##   ESPACIO   reproduce el clip desde el principio
##   L         bucle si/no
##   S         tiempos: medidos (Kenshi) <-> reparto regular (control del A/B)
##   T         alterna entre las 14 BASES y las 82 TECNICAS
##   F         rotulo: superpone el nombre y su duracion
##   ESC       salir
##
## HUD: en bases, nombre, tipo de clip, duracion medida, claves, tracks, si la
## reconstruccion es DENSA (12-26 claves por hueso) o de 5 poses (respaldo
## cuando no esta el volcado local) y los ids de TODAS las tecnicas que la usan.
## En tecnicas, ademas el id, la animacion base, si es de mod (prefijo
## `nitoryu_`) y el clip con el que se dibuja. No hay texto de Kenshi.
##
## REPRODUCCION: se construye con `ClipSelector.build()` a partir de la tecnica
## (la representativa de la base, o la tecnica misma en el modo "tecnicas"), asi
## que el clip ya viene retimeado a `playback_s`. El control `S` usa
## `ClipSelector.uniform_variant()` sobre el mismo diccionario: mismas poses,
## mismas claves, reparto temporal regular. Al cambiar se reinstala el idle de
## 20 tracks (`ClipSelector.idle_animation`) para que un clip de 5 poses no
## herede el cuello/brazo izquierdo congelados de uno denso.
##
## LIMITES (docs/m0-galeria.md): solo 45 de las 82 tecnicas tienen base con
## volcado denso; las otras 37 (`attack1`, `ma chudan`, patadas...) se ven con
## su clip de 5 poses y el HUD lo dice. Sin `re/kenshi/reference/` (o sin
## `CLIP_FIT_REFERENCE_DIR`) todas se ven con el clip de 5 poses.

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const MODS_PATH := "res://data/combat_mods.json"

const DATA := preload("res://scripts/combat_data.gd")
const CS := preload("res://scripts/clip_selector.gd")

## Las 14 animaciones base con clip denso, en el orden en que se recorren:
## primero los 8 golpes y luego los 6 bloqueos. Son las claves de
## `ClipFit.CLIPS` (en minusculas, como el campo `animation` de la tecnica).
const BASES := [
	"chop down",
	"chop left",
	"chop down static",
	"bigchopv2",
	"heavy downcut",
	"heavy swing",
	"desperate attack",
	"downward combo",
	"blk front hi",
	"blk rear hi",
	"blk rear left",
	"blk right",
	"blk thrust",
	"block left upper",
]

## Modo de tiempos. `measured` = retimer a las fases del FCS; `regular` = el
## control del A/B (mismas poses repartidas por igual). El HUD NO usa las
## palabras "measured"/"uniform": escribe MEDIDOS / REPARTO REGULAR.
const MODE_MEASURED := "measured"
const MODE_REGULAR := "regular"

## Modo de LISTA (`T`): las 14 bases o las 82 tecnicas.
const VIEW_BASES := "bases"
const VIEW_TECHS := "techs"

const TOL := 0.002

## Misma composicion que la arena: 3/4 desde la derecha, katana visible.
const CAM_POS := Vector3(2.2, 2.0, 3.4)
const CAM_TARGET := Vector3(0, 1.1, 0)
## El maniqui mira a -Z; con yaw -90 grados queda de frente a la camara (igual
## que P1 en `arena_model.gd`).
const MODEL_YAW := -PI / 2.0

var techs: Array = []
## Una entrada por base (14): {base, kind, tech, tech_ids, clip, measured,
## uniform_anim, duration, playback, dense, keys, keys_max, tracks,
## reconstruction}. En modo tecnicas anade id y is_mod.
var base_entries: Array = []
## Una entrada por tecnica jugable (82), en el orden de los dos JSON.
var tech_entries: Array = []
## Lista ACTIVA (la que recorren las flechas). Apunta a `base_entries` o a
## `tech_entries` segun `view_mode`.
var entries: Array = []
var view_mode := VIEW_BASES
var index := 0
## Ultima posicion visitada en cada modo (T no pierde el sitio).
var index_by_mode := {VIEW_BASES: 0, VIEW_TECHS: 0}
var timing := MODE_MEASURED
var looping := true
var overlay := false
## `false` en los tests: ESC deja `quit_requested` pero no cierra el proceso.
var quit_on_escape := true
var quit_requested := false

var model_root: Node3D
var sk: Skeleton3D
var skel_path := ""
var ap: AnimationPlayer
var idle: Animation
var hud: Label
var keys_label: Label
var overlay_label: Label
var time_label: Label
var progress: ProgressBar


func _ready() -> void:
	techs = DATA.load_all()
	techs.append_array(DATA.load_all(MODS_PATH))
	_build_scene()
	base_entries = build_entries(sk, skel_path, techs)
	tech_entries = build_technique_entries(sk, skel_path, techs)
	if base_entries.is_empty():
		push_error("clip_gallery: sin tecnicas para las 14 bases")
		return
	entries = base_entries
	select(0)


# --- construccion de la escena ----------------------------------------------

func _build_scene() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_energy = 1.2
	add_child(light)

	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(20, 0.2, 20)
	ground.mesh = box
	ground.position = Vector3(0, -0.1, 0)
	add_child(ground)

	var cam := Camera3D.new()
	cam.position = CAM_POS
	add_child(cam)
	cam.look_at(CAM_TARGET)
	cam.make_current()

	model_root = Node3D.new()
	model_root.position = Vector3.ZERO
	model_root.rotation.y = MODEL_YAW
	add_child(model_root)

	var scene: PackedScene = load(MODEL_PATH)
	var model: Node3D = scene.instantiate()
	model_root.add_child(model)
	sk = _find_skeleton(model)
	skel_path = String(model.get_path_to(sk)) if sk != null else ""
	ap = AnimationPlayer.new()
	model.add_child(ap)
	if sk != null:
		idle = CS.idle_animation(sk, skel_path)
		_install(ap, "idle", idle)
		ap.play("idle")
		ap.animation_finished.connect(_on_animation_finished)

	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)

	hud = Label.new()
	hud.position = Vector2(18, 12)
	hud.size = Vector2(1180, 560)
	hud.add_theme_font_size_override("font_size", 18)
	hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(hud)

	# Rotulo opcional (`F`): grande y encima del maniqui, con contorno para que
	# se lea sobre el cuerpo.
	overlay_label = Label.new()
	overlay_label.anchor_left = 0.0
	overlay_label.anchor_right = 1.0
	overlay_label.anchor_top = 0.0
	overlay_label.anchor_bottom = 1.0
	overlay_label.offset_left = 40
	overlay_label.offset_right = -40
	overlay_label.offset_top = 40
	overlay_label.offset_bottom = -140
	overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	overlay_label.add_theme_font_size_override("font_size", 34)
	overlay_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	overlay_label.add_theme_constant_override("outline_size", 10)
	overlay_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_label.visible = false
	layer.add_child(overlay_label)

	# Barra de tiempo, encima de la leyenda de teclas.
	progress = ProgressBar.new()
	progress.anchor_top = 1.0
	progress.anchor_bottom = 1.0
	progress.offset_left = 18
	progress.offset_top = -96
	progress.offset_right = 378
	progress.offset_bottom = -86
	progress.show_percentage = false
	progress.min_value = 0.0
	progress.max_value = 1.0
	progress.value = 0.0
	layer.add_child(progress)

	time_label = Label.new()
	time_label.anchor_top = 1.0
	time_label.anchor_bottom = 1.0
	time_label.offset_left = 390
	time_label.offset_top = -101
	time_label.offset_right = 900
	time_label.offset_bottom = -81
	time_label.add_theme_font_size_override("font_size", 14)
	layer.add_child(time_label)

	keys_label = Label.new()
	keys_label.anchor_top = 1.0
	keys_label.anchor_bottom = 1.0
	keys_label.anchor_right = 1.0
	keys_label.offset_left = 18
	keys_label.offset_top = -70
	keys_label.offset_right = -18
	keys_label.offset_bottom = -12
	keys_label.add_theme_font_size_override("font_size", 15)
	keys_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	keys_label.text = _keys_text()
	layer.add_child(keys_label)


## Agrupa las tecnicas por `animation` y arma una entrada por base. Es estatica
## para que el test pueda construir las 14 sin abrir la escena.
static func build_entries(skel: Skeleton3D, skeleton_path: String, all_techs: Array) -> Array:
	var by_anim := {}
	var seen := {}
	for t in all_techs:
		if not (t is Dictionary):
			continue
		var id := String(t.get("id", ""))
		if id == "" or seen.has(id):
			continue
		seen[id] = true
		var name := String(t.get("animation", "")).to_lower().strip_edges()
		if name == "":
			continue
		if not by_anim.has(name):
			by_anim[name] = []
		by_anim[name].append(t)

	var out: Array = []
	for base in BASES:
		var list: Array = by_anim.get(String(base), [])
		if list.is_empty():
			continue
		var rep := representative(list)
		var ids: Array = []
		for t in list:
			ids.append(String(t.get("id", "")))
		var e := _make_entry(skel, skeleton_path, String(base), rep, ids)
		if e.is_empty():
			continue
		e["id"] = String(rep.get("id", ""))
		e["is_mod"] = String(e["id"]).begins_with("nitoryu_")
		out.append(e)
	return out


## Una entrada por TECNICA jugable (44 de `combat.json` + 38 de
## `combat_mods.json`, sin repetir ids), en el mismo orden que los JSON. Cada
## una construye su propio clip: es el modo "todas las tecnicas" de la tecla T.
static func build_technique_entries(skel: Skeleton3D, skeleton_path: String,
		all_techs: Array) -> Array:
	var out: Array = []
	var seen := {}
	for t in all_techs:
		if not (t is Dictionary):
			continue
		var id := String(t.get("id", ""))
		if id == "" or seen.has(id):
			continue
		seen[id] = true
		var base := String(t.get("animation", "")).to_lower().strip_edges()
		var e := _make_entry(skel, skeleton_path, base, t, [id])
		if e.is_empty():
			continue
		e["id"] = id
		e["is_mod"] = id.begins_with("nitoryu_")
		out.append(e)
	return out


## Entrada comun a los dos modos: clip medido, control regular, duracion,
## claves, tracks y si la reconstruccion es densa o de 5 poses.
static func _make_entry(skel: Skeleton3D, skeleton_path: String, base: String,
		tech: Dictionary, ids: Array) -> Dictionary:
	var clip := CS.build(skel, skeleton_path, tech)
	var uniform_anim := CS.uniform_variant(clip)
	var dense := bool(clip.get("dense", false))
	var source: Animation = clip.get("source", clip.get("anim")) as Animation
	var tracks := source.get_track_count() if source != null else 0
	var keys := int(clip.get("keys_total", 0))
	if keys <= 0 and source != null:
		keys = _count_keys(source)
	var keys_max := _max_keys(source)
	return {
		"base": base,
		"kind": String(clip.get("clip", CS.CLIP_SAGITAL)),
		"tech": tech,
		"tech_ids": ids,
		"clip": clip,
		"measured": clip.get("anim") as Animation,
		"uniform_anim": uniform_anim,
		"duration": float(clip.get("duration", 0.0)),
		"playback": float(tech.get("playback_s", 0.0)),
		"dense": dense,
		"keys": keys,
		"keys_max": keys_max,
		"tracks": tracks,
		"reconstruction": _reconstruction_text(dense, keys_max),
	}


## Primera tecnica "jugable" de la lista: con fases y `playback_s` medidos, que
## es lo que necesita el retimer. Si ninguna los trae, la primera.
static func representative(list: Array) -> Dictionary:
	for t in list:
		if (t as Dictionary).has("phases") and (t as Dictionary).has("playback_s"):
			return t
	return list[0]


static func _count_keys(a: Animation) -> int:
	var total := 0
	for ti in a.get_track_count():
		total += a.track_get_key_count(ti)
	return total


static func _max_keys(a: Animation) -> int:
	var best := 0
	if a == null:
		return 0
	for ti in a.get_track_count():
		best = maxi(best, a.track_get_key_count(ti))
	return best


static func _reconstruction_text(dense: bool, keys_max: int) -> String:
	if dense:
		return "densa, reconstruida de la medida (hasta %d claves por hueso)" % keys_max
	return "5 poses (respaldo: falta el volcado local de esta base)"


# --- navegacion y reproduccion ----------------------------------------------

func entry() -> Dictionary:
	if entries.is_empty():
		return {}
	return entries[clampi(index, 0, entries.size() - 1)]


func current_animation() -> Animation:
	var e := entry()
	if e.is_empty():
		return null
	return (e.measured if timing == MODE_MEASURED else e.uniform_anim) as Animation


func next_base() -> void:
	select(index + 1)


func prev_base() -> void:
	select(index - 1)


func select(i: int) -> void:
	if entries.is_empty():
		return
	index = wrapi(i, 0, entries.size())
	index_by_mode[view_mode] = index
	_apply()


## `T`: alterna las 14 bases <-> las 82 tecnicas. Cada modo recuerda por donde
## iba (no se pierde el sitio al volver).
func toggle_view() -> void:
	index_by_mode[view_mode] = index
	view_mode = VIEW_TECHS if view_mode == VIEW_BASES else VIEW_BASES
	entries = tech_entries if view_mode == VIEW_TECHS else base_entries
	if entries.is_empty():
		return
	index = clampi(int(index_by_mode.get(view_mode, 0)), 0, entries.size() - 1)
	_apply()


func set_view(mode: String) -> void:
	if mode == view_mode:
		return
	if mode != VIEW_BASES and mode != VIEW_TECHS:
		return
	toggle_view()


## Carga la base actual con el modo de tiempos y reproduce desde el principio.
## Reinstala el idle (20 tracks) antes del clip para no arrastrar huesos que el
## clip anterior animaba y el nuevo no.
func _apply() -> void:
	if ap == null or entry().is_empty():
		return
	_install(ap, "idle", idle)
	ap.play("idle")
	ap.seek(0.0, true)
	_install(ap, "clip", current_animation())
	ap.play("clip")
	ap.seek(0.0, true)
	_refresh_hud()


func replay() -> void:
	if ap == null or entry().is_empty():
		return
	ap.play("clip")
	ap.seek(0.0, true)
	_refresh_hud()


func toggle_loop() -> void:
	looping = not looping
	_refresh_hud()


func toggle_timing() -> void:
	timing = MODE_REGULAR if timing == MODE_MEASURED else MODE_MEASURED
	_apply()


func set_timing(mode: String) -> void:
	if mode != MODE_MEASURED and mode != MODE_REGULAR:
		return
	if timing == mode:
		return
	timing = mode
	_apply()


func toggle_overlay() -> void:
	overlay = not overlay
	overlay_label.visible = overlay
	_refresh_hud()


func request_quit() -> void:
	quit_requested = true
	if quit_on_escape:
		get_tree().quit()


## Al acabar el clip: si el bucle esta encendido se repite; si no, se queda en
## la ultima pose (util para mirar el impacto congelado).
func _on_animation_finished(anim_name: StringName) -> void:
	if String(anim_name) != "clip" or not looping:
		return
	ap.play("clip")
	ap.seek(0.0, true)


# --- HUD --------------------------------------------------------------------

func _refresh_hud() -> void:
	if hud == null:
		return
	var e := entry()
	if e.is_empty():
		hud.text = "GALERIA DE CLIPS M0\n\nSin tecnicas: revisa game/data/combat.json"
		return
	var timing_text := "MEDIDOS (fases del FCS)" if timing == MODE_MEASURED \
			else "REPARTO REGULAR (control del A/B)"
	var lines: Array = []
	if view_mode == VIEW_BASES:
		var ids: Array = e.tech_ids
		lines.append("GALERIA DE CLIPS M0  ·  MODO BASES (%d)  ·  base %d de %d"
				% [entries.size(), index + 1, entries.size()])
		lines.append("")
		lines.append("Animacion base: %s" % String(e.base))
		lines.append("Tipo de clip: %s" % String(e.kind))
		lines.append("Tecnica representativa: %s" % String(e.get("id", "")))
		lines.append("Duracion medida (playback): %.3f s   ·   %d claves   ·   %d tracks" % [
			float(e.duration), int(e.keys), int(e.tracks)])
		lines.append("Reconstruccion: %s" % String(e.reconstruction))
		lines.append("Tecnicas que la usan (%d): %s" % [ids.size(), ", ".join(ids)])
	else:
		var id := String(e.get("id", e.base))
		var origin := "MOD (Nitoryu)" if bool(e.get("is_mod", false)) else "base"
		lines.append("GALERIA DE CLIPS M0  ·  MODO TECNICAS (%d)  ·  %d de %d"
				% [entries.size(), index + 1, entries.size()])
		lines.append("")
		lines.append("Tecnica: %s" % id)
		lines.append("Animacion base: %s" % String(e.base))
		lines.append("Origen: %s   ·   Se dibuja con el clip: %s" % [
			origin, String(e.kind)])
		lines.append("Duracion medida (playback): %.3f s   ·   %d claves   ·   %d tracks" % [
			float(e.duration), int(e.keys), int(e.tracks)])
		lines.append("Reconstruccion: %s" % String(e.reconstruction))
	lines.append("")
	lines.append("Tiempos: %s" % timing_text)
	lines.append("Bucle: %s   ·   Rotulo: %s" % [
		"si" if looping else "no", "si" if overlay else "no"])
	hud.text = "\n".join(lines)
	keys_label.text = _keys_text()
	if overlay_label != null:
		var title := String(e.base)
		if view_mode == VIEW_TECHS:
			title = String(e.get("id", e.base))
		overlay_label.text = "%s\n%.3f s  ·  %s" % [
			title, float(e.duration), String(e.kind)]
		overlay_label.visible = overlay


func _keys_text() -> String:
	return "← / A  anterior   ·   → / D  siguiente   ·   " \
			+ "ESPACIO  reproducir   ·   L  bucle   ·   " \
			+ "S  tiempos: medidos / regulares   ·   T  bases / todas las tecnicas   ·   " \
			+ "F  rotulo   ·   ESC  salir"


# --- entrada ----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if _is_key(key, KEY_RIGHT) or _is_key(key, KEY_D):
		next_base()
	elif _is_key(key, KEY_LEFT) or _is_key(key, KEY_A):
		prev_base()
	elif _is_key(key, KEY_SPACE):
		replay()
	elif _is_key(key, KEY_L):
		toggle_loop()
	elif _is_key(key, KEY_S):
		toggle_timing()
	elif _is_key(key, KEY_T):
		toggle_view()
	elif _is_key(key, KEY_F):
		toggle_overlay()
	elif _is_key(key, KEY_ESCAPE):
		request_quit()


## Acepta tanto el `keycode` (letra segun distribucion) como el
## `physical_keycode` (posicion): los eventos sinteticos de los tests traen los
## dos y un teclado no latino sigue respondiendo a A/D.
static func _is_key(event: InputEventKey, code: int) -> bool:
	return event.keycode == code or event.physical_keycode == code


func _process(_delta: float) -> void:
	if ap == null or time_label == null:
		return
	var lib := ap.get_animation_library("")
	if lib == null or not lib.has_animation("clip"):
		return
	var a: Animation = lib.get_animation("clip")
	var length := maxf(a.length, 0.001)
	progress.max_value = length
	progress.value = clampf(ap.current_animation_position, 0.0, length)
	time_label.text = "t = %.3f / %.3f s   ·   %s" % [
		ap.current_animation_position, length, "bucle" if looping else "una vez"]


# --- utilidades -------------------------------------------------------------

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var hit := _find_skeleton(c)
		if hit != null:
			return hit
	return null


## Mete una animacion en la libreria por defecto del AnimationPlayer (en Godot 4
## `AnimationPlayer.add_animation` ya no existe).
func _install(player: AnimationPlayer, anim_name: String, a: Animation) -> void:
	if a == null:
		return
	if not player.has_animation_library(""):
		player.add_animation_library("", AnimationLibrary.new())
	var lib := player.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, a)
