extends SceneTree
## Test headless de la GALERIA DE CLIPS (`game/scenes/clip_gallery.tscn`).
##
##   godot --headless --path game -s scripts/test_clip_gallery.gd
##
## Comprueba la suite de la vitrina de animaciones (no la arena, no el A/B):
##   1. ESCENA: `clip_gallery.tscn` carga sobre el maniqui .glb y monta camara,
##      luz, piso, AnimationPlayer y HUD sin depender de `arena_model.tscn`.
##   2. BASES: el modo por defecto lista las 14 animaciones base en el orden
##      documentado y cada una tiene al menos una tecnica real que la usa.
##   3. CLIP: cada base construye un clip VALIDO con duracion == `playback_s`
##      de su tecnica representativa (denso si hay volcado; 5 poses si no) y su
##      `Animation` mide lo mismo.
##   4. CONTROL: `uniform_variant()` del mismo clip conserva las MISMAS poses y
##      reparte las claves por igual; en los clips densos conserva ademas el
##      numero de claves. Es el control que se ve al pulsar `S`.
##   4b. TODAS (tecla T): lista las 82 tecnicas (44 + 38, sin duplicados, en el
##      orden de los JSON), cada una con clip valido y duracion == playback_s,
##      su animacion base, su clip y la marca de mod; el HUD lo ensena.
##   5. HUD: nombre/id, animacion base, tipo de clip, duracion, claves,
##      densa/5 poses y (en bases) los ids de las tecnicas; en modo medido NO
##      aparecen las palabras "measured" ni "uniform".
##   6. TECLAS: flechas y A/D cambian de entrada (reinstalando el idle), ESPACIO
##      reproduce, L alterna el bucle, S cambia los tiempos, T los dos modos de
##      lista, F el rotulo y ESC pide salir sin romper la escena.
##
## No abre ventana ni usa el editor. Si no esta `re/kenshi/reference/` (o
## `CLIP_FIT_REFERENCE_DIR`) el test sigue en verde con los clips de 5 poses y lo
## imprime; con el volcado comprueba tambien la reconstruccion densa.

const SCENE := "res://scenes/clip_gallery.tscn"
const MODS := "res://data/combat_mods.json"
const G := preload("res://scripts/clip_gallery.gd")
const CS := preload("res://scripts/clip_selector.gd")
const CF := preload("res://scripts/clip_fit.gd")
const DATA := preload("res://scripts/combat_data.gd")

const TOL := 0.002

var failures := 0
var gallery


func _initialize() -> void:
	print("== galeria de clips M0 ==")
	_run()


func _run() -> void:
	await process_frame
	var packed: PackedScene = load(SCENE)
	_check(packed != null, "%s carga" % SCENE)
	if packed == null:
		_end()
		return
	gallery = packed.instantiate()
	get_root().add_child(gallery)
	await process_frame
	await process_frame

	if gallery.entries.is_empty():
		_fail("la galeria no construyo ninguna base")
		_end()
		return

	_test_scene()
	_test_bases()
	_test_clips()
	_test_control()
	_test_all_techniques()
	_test_hud()
	_test_keys()
	_test_escape()

	gallery.queue_free()
	await process_frame
	_end()


func _end() -> void:
	if failures == 0:
		print("\n== CLIP GALLERY OK ==")
	else:
		print("\n== FALLOS CLIP GALLERY: %d ==" % failures)
	quit(0 if failures == 0 else 1)


# --------------------------------------------------------------- 1. escena ----

func _test_scene() -> void:
	print("\n-- escena --")
	_check(gallery.get_node_or_null("HUD") != null, "hay capa de HUD")
	_check(gallery.hud != null and gallery.keys_label != null, "HUD y leyenda de teclas")
	_check(gallery.overlay_label != null and not gallery.overlay_label.visible,
			"el rotulo empieza oculto (F lo enciende)")
	_check(gallery.sk != null and gallery.sk.get_bone_count() == 20,
			"maniqui .glb con 20 huesos")
	_check(gallery.ap != null, "hay AnimationPlayer")
	_check(gallery.ap.has_animation_library("")
			and gallery.ap.get_animation_library("").has_animation("idle")
			and gallery.ap.get_animation_library("").has_animation("clip"),
			"idle y clip instalados")
	_check(gallery.get_node_or_null("Camera3D") != null
			or _find_type(gallery, "Camera3D") != null, "hay camara 3D")
	_check(_find_type(gallery, "DirectionalLight3D") != null, "hay luz")
	_check(_find_type(gallery, "MeshInstance3D") != null, "hay piso")
	# misma composicion que la arena (3/4, katana visible)
	var cam := _find_type(gallery, "Camera3D") as Camera3D
	if cam != null:
		_check(cam.position.is_equal_approx(G.CAM_POS),
				"camara 3/4 en la composicion de la arena (%s)" % str(cam.position))


# ---------------------------------------------------------------- 2. bases ----

func _test_bases() -> void:
	print("\n-- las 14 bases --")
	_check(gallery.entries.size() == 14,
			"el modo activo arranca en las 14 bases (%d)" % gallery.entries.size())
	_check(gallery.base_entries.size() == 14,
			"lista las 14 bases (%d)" % gallery.base_entries.size())
	var got: Array = []
	for e in gallery.base_entries:
		got.append(String(e.base))
	_check(got == G.BASES, "orden documentado (golpes y luego bloqueos)")
	var missing: Array = []
	var empty_ids: Array = []
	for e in gallery.base_entries:
		var rep: Dictionary = e.tech
		if String(rep.get("animation", "")).to_lower() != String(e.base):
			missing.append(String(e.base))
		if (e.tech_ids as Array).is_empty():
			empty_ids.append(String(e.base))
	_check(missing.is_empty(), "cada base tiene una tecnica representativa real (%s)"
			% str(missing))
	_check(empty_ids.is_empty(), "cada base lista las tecnicas que la usan (%s)"
			% str(empty_ids))
	var total := 0
	for e in gallery.base_entries:
		total += (e.tech_ids as Array).size()
	print("  tecnicas cubiertas por las 14 bases: %d" % total)
	_check(total == 45, "se listan las 45 tecnicas que usan las 14 bases (%d)" % total)


# ---------------------------------------------------------------- 3. clips ----

func _test_clips() -> void:
	print("\n-- clip de cada base --")
	var ref_ok := CF.available(String(gallery.base_entries[0].base))
	print("  volcado local: %s" % ("disponible (clips densos)" if ref_ok
			else "no disponible (clips de 5 poses)"))
	for e in gallery.base_entries:
		var base := String(e.base)
		var playback := float(e.playback)
		var duration := float(e.duration)
		_check(bool(e.clip.get("valid", false)), "%s: retimer valido" % base)
		_check(absf(duration - playback) < TOL,
				"%s: duracion %.3f == playback %.3f" % [base, duration, playback])
		var measured: Animation = e.measured
		_check(measured != null and measured.get_track_count() > 0,
				"%s: el clip trae tracks (%d)" % [base,
				measured.get_track_count() if measured != null else 0])
		if measured != null:
			_check(absf(measured.length - playback) < TOL,
					"%s: Animation.length == playback (%.3f)" % [base, measured.length])
		_check(String(e.kind) in CS.CLIP_KINDS,
				"%s: tipo de clip valido (%s)" % [base, String(e.kind)])
		_check(CS.kind_of(e.tech) == String(e.kind),
				"%s: el tipo coincide con la regla del selector" % base)
		_check(int(e.keys) > 0 and int(e.tracks) > 0,
				"%s: claves y tracks anotados (%d claves, %d tracks)"
				% [base, int(e.keys), int(e.tracks)])
		if ref_ok and CF.available(base):
			_check(bool(e.dense), "%s: con volcado se usa el clip denso" % base)
		else:
			_check(not bool(e.dense), "%s: sin volcado cae al clip de 5 poses" % base)


# -------------------------------------------------------------- 4. control ----

func _test_control() -> void:
	print("\n-- control de tiempos (S) --")
	for e in gallery.base_entries:
		var base := String(e.base)
		var src: Animation = e.clip.get("source") as Animation
		var uni: Animation = e.uniform_anim
		_check(uni != null, "%s: uniform_variant devuelve Animation" % base)
		if uni == null or src == null:
			continue
		_check(uni.get_track_count() == src.get_track_count(),
				"%s: conserva los %d tracks" % [base, src.get_track_count()])
		_check(absf(uni.length - float(e.duration)) < TOL,
				"%s: dura lo mismo (%.3f)" % [base, uni.length])
		var poses_ok := true
		var even_ok := true
		var counts_ok := true
		for ti in src.get_track_count():
			var ns := src.track_get_key_count(ti)
			var nu := uni.track_get_key_count(ti)
			if bool(e.dense) and ns != nu:
				counts_ok = false
			var common := mini(ns, nu)
			for k in common:
				if not _same_value(src.track_get_key_value(ti, k),
						uni.track_get_key_value(ti, k)):
					poses_ok = false
			if nu >= 2:
				var step := float(e.duration) / float(nu - 1)
				for k in nu:
					if absf(uni.track_get_key_time(ti, k) - step * float(k)) > TOL:
						even_ok = false
		_check(poses_ok, "%s: el control usa las MISMAS poses" % base)
		_check(even_ok, "%s: claves repartidas por igual" % base)
		if bool(e.dense):
			_check(counts_ok, "%s: el control denso conserva el numero de claves" % base)

	# el modo cambia la animacion instalada, no la base
	gallery.select(0)
	var entry: Dictionary = gallery.entry()
	gallery.set_timing(G.MODE_MEASURED)
	var inst: Animation = gallery.ap.get_animation_library("").get_animation("clip")
	_check(inst == entry.measured, "modo medido instala el clip medido")
	gallery.set_timing(G.MODE_REGULAR)
	inst = gallery.ap.get_animation_library("").get_animation("clip")
	_check(inst == entry.uniform_anim, "modo regular instala el control (S)")
	_check(absf(inst.length - float(entry.duration)) < TOL,
			"el control instalado dura el playback (%.3f)" % inst.length)
	gallery.set_timing(G.MODE_MEASURED)


# ------------------------------------------------ 4b. todas las tecnicas ----

func _test_all_techniques() -> void:
	print("\n-- modo todas las tecnicas (T) --")
	gallery.toggle_view()
	_check(gallery.view_mode == G.VIEW_TECHS, "T entra en el modo tecnicas")
	_check(gallery.entries.size() == 82,
			"el modo tecnicas lista las 82 (%d)" % gallery.entries.size())
	_check(gallery.tech_entries.size() == 82,
			"hay una entrada por tecnica (%d)" % gallery.tech_entries.size())

	var got: Array = []
	var base_count := 0
	var mod_count := 0
	var unique := {}
	for e in gallery.tech_entries:
		var id := String(e.id)
		got.append(id)
		unique[id] = true
		if bool(e.is_mod):
			mod_count += 1
		else:
			base_count += 1
	_check(base_count == 44, "44 tecnicas de combat.json (%d)" % base_count)
	_check(mod_count == 38, "38 tecnicas de mods (%d)" % mod_count)
	_check(unique.size() == 82, "82 ids distintos (%d)" % unique.size())
	var expected: Array = []
	for t in DATA.load_all() + DATA.load_all(MODS):
		expected.append(String(t.get("id", "")))
	_check(got == expected, "el orden es combat.json y luego combat_mods.json")

	# cada una construye su clip: se acumulan los fallos para no imprimir 82
	# lineas por condicion, pero se comprueban TODAS.
	var bad_valid: Array = []
	var bad_duration: Array = []
	var bad_length: Array = []
	var bad_kind: Array = []
	var bad_base: Array = []
	var bad_mod: Array = []
	var bad_uniform: Array = []
	var bad_playback: Array = []
	for e in gallery.tech_entries:
		var id := String(e.id)
		var playback := float(e.playback)
		var measured: Animation = e.measured
		if not bool(e.clip.get("valid", false)):
			bad_valid.append(id)
		if playback <= 0.0:
			bad_playback.append(id)
		if absf(float(e.duration) - playback) > TOL:
			bad_duration.append(id)
		if measured == null or absf(measured.length - playback) > TOL:
			bad_length.append(id)
		if not (String(e.kind) in CS.CLIP_KINDS) \
				or CS.kind_of(e.tech) != String(e.kind):
			bad_kind.append(id)
		if String(e.base) == "" or (e.tech_ids as Array).is_empty():
			bad_base.append(id)
		if bool(e.is_mod) != id.begins_with("nitoryu_"):
			bad_mod.append(id)
		if e.uniform_anim == null:
			bad_uniform.append(id)
	_check(bad_playback.is_empty(), "las 82 traen playback_s (%s)" % str(bad_playback))
	_check(bad_valid.is_empty(), "las 82 construyen retimer valido (%s)"
			% str(bad_valid))
	_check(bad_duration.is_empty(), "las 82: duration == playback_s (%s)"
			% str(bad_duration))
	_check(bad_length.is_empty(), "las 82: Animation.length == playback_s (%s)"
			% str(bad_length))
	_check(bad_kind.is_empty(), "las 82: tipo de clip valido y segun la regla (%s)"
			% str(bad_kind))
	_check(bad_base.is_empty(), "las 82: animacion base y tecnica anotadas (%s)"
			% str(bad_base))
	_check(bad_mod.is_empty(), "las 82: la marca de mod coincide con nitoryu_ (%s)"
			% str(bad_mod))
	_check(bad_uniform.is_empty(), "las 82 tienen su control regular (%s)"
			% str(bad_uniform))

	# el HUD del modo tecnicas: id, base, mod y clip con el que se dibuja
	var mod_index := -1
	for i in gallery.tech_entries.size():
		if bool(gallery.tech_entries[i].is_mod):
			mod_index = i
			break
	_check(mod_index >= 0, "hay tecnicas de mods que ensenar")
	if mod_index >= 0:
		gallery.select(mod_index)
		var mod_entry: Dictionary = gallery.entry()
		var text: String = gallery.hud.text
		_check(text.contains("MODO TECNICAS"), "el HUD avisa del modo tecnicas")
		_check(text.contains(String(mod_entry.id)), "el HUD muestra el id")
		_check(text.contains("MOD (Nitoryu)"), "el HUD marca la tecnica de mod")
		_check(text.contains("Animacion base: " + String(mod_entry.base)),
				"el HUD muestra la animacion base")
		_check(text.contains("Se dibuja con el clip: " + String(mod_entry.kind)),
				"el HUD dice con que clip se dibuja (%s)" % String(mod_entry.kind))
		_check(text.contains("%.3f s" % float(mod_entry.duration)),
				"el HUD muestra el playback medido")
		_check(text.contains("%d claves" % int(mod_entry.keys)),
				"el HUD muestra el numero de claves")
	gallery.select(0)
	var base_text: String = gallery.hud.text
	_check(base_text.contains("Origen: base"), "una tecnica base se marca como base")
	var inst: Animation = gallery.ap.get_animation_library("").get_animation("clip")
	_check(inst != null
			and absf(inst.length - float(gallery.entry().duration)) < TOL,
			"el clip instalado en modo tecnicas dura el playback")

	# volver a las bases no pierde el modo
	_send(KEY_T)
	_check(gallery.view_mode == G.VIEW_BASES and gallery.entries.size() == 14,
			"T vuelve al modo bases (14)")
	gallery.set_view(G.VIEW_BASES)


# -------------------------------------------------------------------- HUD ----

func _test_hud() -> void:
	print("\n-- HUD --")
	gallery.set_view(G.VIEW_BASES)
	gallery.set_timing(G.MODE_MEASURED)
	for i in gallery.base_entries.size():
		gallery.select(i)
		var e: Dictionary = gallery.entry()
		var text: String = gallery.hud.text
		_check(text.contains(String(e.base)),
				"HUD nombra la base %s" % String(e.base))
		_check(text.contains("Tipo de clip: " + String(e.kind)),
				"HUD dice el tipo de clip (%s)" % String(e.kind))
		_check(text.contains("Tecnica representativa: " + String(e.id)),
				"HUD dice la tecnica representativa (%s)" % String(e.id))
		_check(text.contains("%.3f s" % float(e.duration)),
				"HUD dice la duracion medida (%.3f s)" % float(e.duration))
		_check(text.contains("%d claves" % int(e.keys)),
				"HUD dice el numero de claves (%d)" % int(e.keys))
		_check(text.contains("densa") or text.contains("5 poses"),
				"HUD dice si es densa o de 5 poses")
		var ids: Array = e.tech_ids
		_check(text.contains(String(ids[0])),
				"HUD lista las tecnicas (%s...)" % String(ids[0]))
	# en modo medido no se cuela la etiqueta interna del A/B
	var low: String = gallery.hud.text.to_lower()
	_check(not low.contains("measured"), "el HUD medido no dice 'measured'")
	_check(not low.contains("uniform"), "el HUD medido no dice 'uniform'")
	# y el modo regular se anuncia en castellano
	gallery.set_timing(G.MODE_REGULAR)
	_check(gallery.hud.text.contains("REPARTO REGULAR"),
			"el HUD regular avisa del control del A/B")
	gallery.set_timing(G.MODE_MEASURED)


# ------------------------------------------------------------------ teclas ----

func _test_keys() -> void:
	print("\n-- teclas --")
	gallery.set_view(G.VIEW_BASES)
	gallery.select(0)
	_check(gallery.index == 0, "arranca en la primera base")
	_send(KEY_RIGHT)
	_check(gallery.index == 1, "→ avanza de base")
	_send(KEY_D)
	_check(gallery.index == 2, "D avanza de base")
	_send(KEY_LEFT)
	_check(gallery.index == 1, "← retrocede de base")
	_send(KEY_A)
	_check(gallery.index == 0, "A retrocede de base")
	# al cambiar se reinstala el idle de 20 tracks (evita huesos congelados)
	var lib: AnimationLibrary = gallery.ap.get_animation_library("")
	var idle: Animation = lib.get_animation("idle")
	_check(idle != null and idle.get_track_count() == 20,
			"al cambiar reinstala el idle de 20 tracks")
	_check(lib.has_animation("clip"), "el clip de la base esta instalado")

	_send(KEY_SPACE)
	_check(gallery.ap.current_animation == "clip", "ESPACIO reproduce el clip")
	_check(absf(gallery.ap.current_animation_position) < 0.1,
			"ESPACIO empieza desde el principio (t=%.3f)"
			% gallery.ap.current_animation_position)

	var was_looping: bool = gallery.looping
	_send(KEY_L)
	_check(gallery.looping != was_looping, "L alterna el bucle")
	_send(KEY_L)
	_check(gallery.looping == was_looping, "L vuelve a dejarlo como estaba")

	var was_overlay: bool = gallery.overlay
	_send(KEY_F)
	_check(gallery.overlay != was_overlay, "F alterna el rotulo")
	_check(gallery.overlay_label.visible == gallery.overlay,
			"el rotulo se ve cuando toca")
	_check(gallery.overlay_label.text.contains(String(gallery.entry().base)),
			"el rotulo lleva el nombre de la base")
	_check(gallery.overlay_label.text.contains("%.3f s" % float(gallery.entry().duration)),
			"el rotulo lleva la duracion")
	_send(KEY_F)
	_check(gallery.overlay == was_overlay, "F lo apaga otra vez")

	_send(KEY_S)
	_check(gallery.timing == G.MODE_REGULAR, "S pasa al reparto regular")
	_send(KEY_S)
	_check(gallery.timing == G.MODE_MEASURED, "S vuelve a los tiempos medidos")

	# T: los dos modos de lista
	_send(KEY_T)
	_check(gallery.view_mode == G.VIEW_TECHS, "T cambia al modo tecnicas")
	_check(gallery.entries.size() == 82, "el modo tecnicas trae 82")
	var tech_at: int = gallery.index
	_send(KEY_RIGHT)
	_check(gallery.index == (tech_at + 1) % 82, "→ avanza en el modo tecnicas")
	_send(KEY_A)
	_check(gallery.index == tech_at, "A retrocede en el modo tecnicas")
	_send(KEY_T)
	_check(gallery.view_mode == G.VIEW_BASES and gallery.entries.size() == 14,
			"T vuelve al modo bases (14)")


func _test_escape() -> void:
	print("\n-- ESC --")
	gallery.quit_on_escape = false
	_send(KEY_ESCAPE)
	_check(gallery.quit_requested, "ESC pide salir")
	_check(is_instance_valid(gallery), "ESC no libera la escena")
	_check(gallery.is_inside_tree(), "ESC deja la escena en el arbol")
	# sigue viva y navegable despues del ESC
	var before: int = gallery.index
	_send(KEY_RIGHT)
	_check(gallery.index == (before + 1) % gallery.entries.size(),
			"despues de ESC la galeria sigue navegando")
	gallery.quit_requested = false


# ---------------------------------------------------------------- helpers ----

func _send(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	gallery._unhandled_input(ev)


func _same_value(a: Variant, b: Variant) -> bool:
	if a is Quaternion and b is Quaternion:
		return (a as Quaternion).is_equal_approx(b as Quaternion)
	if a is Vector3 and b is Vector3:
		return (a as Vector3).is_equal_approx(b as Vector3)
	return a == b


func _find_type(node: Node, cls: String) -> Node:
	if node.is_class(cls):
		return node
	for c in node.get_children():
		var hit := _find_type(c, cls)
		if hit != null:
			return hit
	return null


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
