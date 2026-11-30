extends SceneTree
## Herramienta de VERIFICACION VISUAL (no es una suite), carril CA.
##
##   godot --path game --resolution 640x640 -s scripts/render_weapon_hand.gd
##
## Renderiza, con el arma REAL montada por `weapon_visual.gd`:
##   - `arma_en_la_mano.png`: las 7 mallas + los puños, 4x2, de 3/4 frontal
##     (la camara mira el lado de `hand.R`), en la pose de reposo;
##   - `arma_closeup.png`: macro de la mano con la katana y con el machete, para
##     ver que la hoja sale del puño y no del codo y que no cruza el torso.
##
## Guarda en `user://weapon_sheets` (o en `$WEAPON_SHEET_DIR`).
## Requiere ventana real (no `--headless`): el renderer dummy no dibuja.

const MODEL := "res://assets/models/m0_mannequin.glb"
const CS := preload("res://scripts/clip_selector.gd")
const F := preload("res://scripts/fighter.gd")
const WVIS := preload("res://scripts/weapon_visual.gd")

const CELL := 320
const COLS := 4
const ROWS := 2

var model_root: Node3D
var sk: Skeleton3D
var skel_path := ""
var cam: Camera3D
var out_dir := ""


func _initialize() -> void:
	out_dir = ProjectSettings.globalize_path("user://weapon_sheets")
	var custom := OS.get_environment("WEAPON_SHEET_DIR")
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
	_build_stage()
	_install_idle()
	_run()


func _build_stage() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -25, 0)
	light.light_energy = 1.3
	get_root().add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 140, 0)
	fill.light_energy = 0.45
	get_root().add_child(fill)
	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(12, 0.1, 12)
	ground.mesh = box
	ground.position = Vector3(0, -0.05, 0)
	get_root().add_child(ground)
	# 3/4 FRONTAL del lado de hand.R (el modelo mira a -Z)
	cam = Camera3D.new()
	cam.position = Vector3(-1.75, 1.40, -2.20)
	cam.look_at_from_position(cam.position, Vector3(0, 0.98, 0))
	cam.fov = 50.0
	get_root().add_child(cam)
	cam.current = true


func _install_idle() -> void:
	var ap := AnimationPlayer.new()
	model_root.add_child(ap)
	var idle: Animation = CS.idle_animation(sk, skel_path)
	ap.add_animation_library("", AnimationLibrary.new())
	ap.get_animation_library("").add_animation("idle", idle)
	ap.play("idle")
	ap.seek(0.0, true)


func _run() -> void:
	await _grid()
	await _closeups()
	print("hojas en: ", out_dir)
	quit(0)


## 4x2: katana, espada, machete, cuchillo / navaja, maza, palo, puños.
func _grid() -> void:
	var jobs := ["katana", "espada_recta", "machete_peinilla", "cuchillo",
			"navaja", "maza", "palo", ""]
	var sheet := Image.create(CELL * COLS, CELL * ROWS, false, Image.FORMAT_RGB8)
	var wv = WVIS.new()
	for i in jobs.size():
		var id := String(jobs[i])
		var f = F.new("R", "katana", "", {}, F.PROVISIONAL_MAX_HP, 1)
		if id != "":
			f.weapon = {"id": id, "category": "sword"}
		else:
			f.weapon = {}
		wv.detach()
		wv.attach(f, model_root, skel_path)
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := _grab(CELL)
		var at := Vector2i((i % COLS) * CELL, (i / COLS) * CELL)
		sheet.blit_rect(shot, Rect2i(0, 0, CELL, CELL), at)
		print("  celda %d: %s (%s)" % [i, id, wv.current_id])
	wv.detach()
	sheet.save_png(out_dir.path_join("arma_en_la_mano.png"))


## Macro de la mano: katana y machete, desde el lado del puño.
func _closeups() -> void:
	var shots := []
	for id in ["katana", "machete_peinilla"]:
		var f = F.new("R", "katana", "", {}, F.PROVISIONAL_MAX_HP, 1)
		f.weapon = {"id": String(id), "category": "sword"}
		var wv = WVIS.new()
		wv.attach(f, model_root, skel_path)
		await process_frame
		# camara pegada a la mano (-0.24, 0.88, 0) desde delante y a la derecha
		cam.position = Vector3(-1.05, 1.15, -0.95)
		cam.look_at_from_position(cam.position, Vector3(-0.24, 0.80, -0.15))
		cam.fov = 45.0
		await RenderingServer.frame_post_draw
		shots.append(_grab(CELL * 2))
		wv.detach()
	var sheet := Image.create(CELL * 4, CELL * 2, false, Image.FORMAT_RGB8)
	for i in shots.size():
		sheet.blit_rect(shots[i], Rect2i(0, 0, CELL * 2, CELL * 2),
				Vector2i(i * CELL * 2, 0))
	sheet.save_png(out_dir.path_join("arma_closeup.png"))


func _grab(size: int) -> Image:
	var shot := get_root().get_texture().get_image()
	shot.convert(Image.FORMAT_RGB8)
	shot.resize(size, size, Image.INTERPOLATE_BILINEAR)
	return shot


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var hit := _find_skel(c)
		if hit != null:
			return hit
	return null
