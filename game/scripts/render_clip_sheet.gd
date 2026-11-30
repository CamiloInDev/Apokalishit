extends SceneTree
## Herramienta de VERIFICACION VISUAL (no es una suite).
##
##   godot --path game --resolution 480x480 -s scripts/render_clip_sheet.gd
##
## Renderiza una hoja de contactos por clip: 6 instantes (0, 20, 40, 60, 80 y
## 100 % de la duracion) en una fila. Sirve para MIRAR la animacion, que es lo
## unico que los checks numericos no dicen.
##
## Guarda en `user://clip_sheets/<base>.png` (Windows:
## %APPDATA%\Godot\app_userdata\colombian-posta-m0\clip_sheets).
##
## Requiere ventana real (no `--headless`): el renderer dummy no dibuja.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CS := preload("res://scripts/clip_selector.gd")
const CF := preload("res://scripts/clip_fit.gd")
const DATA := preload("res://scripts/combat_data.gd")

const FRAMES := 6
const SIZE := 480

var model_root: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var cam: Camera3D
var skel_path := ""
var out_dir := ""


func _initialize() -> void:
	CF.legacy_visual = OS.get_environment("CLIP_FIT_LEGACY") == "1"
	out_dir = ProjectSettings.globalize_path("user://clip_sheets")
	var custom := OS.get_environment("CLIP_SHEET_DIR")
	if custom != "":
		out_dir = custom
	DirAccess.make_dir_recursive_absolute(out_dir)
	var packed: PackedScene = load(MODEL)
	if packed == null:
		print("no carga ", MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	skel_path = String(model_root.get_path_to(sk))
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	_build_stage()
	_run()


func _build_stage() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -25, 0)
	light.light_energy = 1.3
	get_root().add_child(light)
	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(12, 0.1, 12)
	ground.mesh = box
	ground.position = Vector3(0, -0.05, 0)
	get_root().add_child(ground)
	# 3/4 FRONTAL: el modelo mira a -Z (la nariz y la visera estan en -Z), asi
	# que la camara va delante y a la izquierda del personaje (el lado de la
	# katana, hand.R). Antes estaba en +Z y se revisaba la ESPALDA.
	cam = Camera3D.new()
	cam.position = Vector3(-1.75, 1.40, -2.20)
	cam.look_at_from_position(cam.position, Vector3(0, 0.98, 0))
	get_root().add_child(cam)
	cam.current = true
	cam.fov = 50.0


func _run() -> void:
	var base := DATA.load_all()
	var jobs := [
		["chop down", "Downward cut"],
		["chop left", "Cut left"],
		["bigchopv2", "heavy downcut v2"],
		["heavy downcut", "heavy downcut"],
		["downward combo", "Downward combo"],
		["heavy swing", "heavy swing"],
		["blk front hi", "Block up"],
	]
	for job in jobs:
		await _sheet(String(job[0]), String(job[1]), base)
	print("hojas en: ", out_dir)
	quit(0)


func _sheet(animation_name: String, tech_id: String, base: Array) -> void:
	var tech := DATA.by_id(base, tech_id)
	if tech.is_empty():
		print("sin tecnica ", tech_id)
		return
	var clip := CS.build(sk, skel_path, tech)
	var anim: Animation = clip["anim"]
	# instalacion: idle + el clip, igual que la arena
	ap.clear_caches()
	var lib := ap.get_animation_library("")
	if lib == null:
		ap.add_animation_library("", AnimationLibrary.new())
	lib = ap.get_animation_library("")
	lib.add_animation("sheet", anim)
	var dur := float(anim.length)
	var sheet := Image.create(SIZE * FRAMES, SIZE, false, Image.FORMAT_RGB8)
	for i in FRAMES:
		var t := dur * float(i) / float(FRAMES - 1)
		t = minf(t, maxf(dur - 0.001, 0.0))
		ap.play("sheet")
		ap.seek(t, true)
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := get_root().get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		shot.resize(SIZE, SIZE, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(shot, Rect2i(0, 0, SIZE, SIZE), Vector2i(i * SIZE, 0))
	var name := animation_name.replace(" ", "_")
	sheet.save_png(out_dir.path_join(name + ".png"))
	print("  ", animation_name, " -> ", name, ".png  (", clip.get("clip", "?"),
			", densa=", str(clip.get("dense", false)), ", ", "%.2f s" % dur, ")")


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skel(c)
		if s != null:
			return s
	return null
