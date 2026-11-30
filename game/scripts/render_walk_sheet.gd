extends SceneTree
## Herramienta de VERIFICACION VISUAL del ciclo de caminar (no es una suite).
##
##   godot --path game --resolution 960x360 -s scripts/render_walk_sheet.gd
##
## Renderiza una hoja por cadencia (`walk` y `run`): 8 instantes del ciclo
## (0..87.5 %) en fila, desde un 3/4 lateral que deja ver la zancada y el pie
## apoyado. Guarda en `user://walk_sheets/<gait>.png`
## (Windows: %APPDATA%\Godot\app_userdata\colombian-posta-m0\walk_sheets).
##
## Requiere ventana real (no `--headless`): el renderer dummy no dibuja.

const MODEL := "res://assets/models/m0_mannequin.glb"
const WC := preload("res://scripts/walk_cycle.gd")

const FRAMES := 8
const SIZE := 360

var model: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var skel_path := ""
var out_dir := ""


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("user://walk_sheets")
	var custom := OS.get_environment("WALK_SHEET_DIR")
	if custom != "":
		out_dir = custom
	DirAccess.make_dir_recursive_absolute(out_dir)
	var packed: PackedScene = load(MODEL)
	if packed == null:
		print("no carga ", MODEL)
		quit(1)
		return
	model = packed.instantiate()
	get_root().add_child(model)
	sk = _find_skel(model)
	if sk == null:
		print("sin Skeleton3D")
		quit(1)
		return
	skel_path = String(model.get_path_to(sk))
	ap = AnimationPlayer.new()
	model.add_child(ap)
	ap.add_animation_library("", AnimationLibrary.new())
	_build_stage()
	_run()


func _build_stage() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -35, 0)
	light.light_energy = 1.4
	get_root().add_child(light)
	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(14, 0.1, 14)
	ground.mesh = box
	ground.position = Vector3(0, -0.05, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.30, 0.27)
	ground.material_override = mat
	get_root().add_child(ground)
	# 3/4 lateral: el modelo mira a -Z; la camara va del lado izquierdo y algo
	# por delante para ver la zancada, el pie de apoyo y el braceo.
	var cam := Camera3D.new()
	cam.position = Vector3(-1.95, 1.05, -1.15)
	cam.look_at_from_position(cam.position, Vector3(0, 0.92, 0))
	cam.fov = 46.0
	get_root().add_child(cam)
	cam.current = true


func _run() -> void:
	for gait in WC.GAITS:
		await _sheet(String(gait))
	print("hojas en: ", out_dir)
	quit(0)


func _sheet(gait: String) -> void:
	var info := WC.build(sk, skel_path, gait)
	var anim: Animation = info.anim
	var lib := ap.get_animation_library("")
	if lib.has_animation(gait):
		lib.remove_animation(gait)
	lib.add_animation(gait, anim)
	var sheet := Image.create(SIZE * FRAMES, SIZE, false, Image.FORMAT_RGB8)
	ap.stop()
	ap.play(gait, 0.0)
	ap.pause()
	for i in FRAMES:
		var phase := float(i) / float(FRAMES)
		ap.seek(phase * anim.length, true)
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := get_root().get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		shot.resize(SIZE, SIZE, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(shot, Rect2i(0, 0, SIZE, SIZE), Vector2i(i * SIZE, 0))
	sheet.save_png(out_dir.path_join(gait + ".png"))
	print("  %s -> %s.png  (ciclo %.2f m, %.0f%% apoyo, paso %.2f m)" % [
		gait, gait, info.cycle_m,
		100.0 * float(info.profile["stance_frac"]), info.step_m])
	ap.stop()


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skel(c)
		if s != null:
			return s
	return null
