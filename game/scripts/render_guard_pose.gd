extends SceneTree
## Render de la POSE DE GUARDIA con las 7 mallas de arma (carril CG).
##
##   "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
##     --path game -s scripts/render_guard_pose.gd
##
## Abre ventana (sin render no hay imagen), monta SIETE maniquis con la armadura
## de la demo y una malla de arma distinta cada uno, todos con el idle de
## guardia (`guard_pose.gd`, el mismo codigo que la arena) y guarda en
## `docs/m1-guardia/`:
##
##   guardia_7_armas.png     los 7 de frente en tres cuartos
##   guardia_perfil.png      vista de perfil (se ve la hoja adelante y el paso)
##   guardia_close.png       primer plano del torso y la empunadura (katana)
##
## Por cada figura imprime el largo del arma, la punta, el angulo de la hoja y
## el vertice mas bajo en el mundo: la hoja comprueba que ninguna toca el suelo.

const AV := preload("res://scripts/armor_visual.gd")
const WV := preload("res://scripts/weapon_visual.gd")
const GP := preload("res://scripts/guard_pose.gd")
const F := preload("res://scripts/fighter.gd")
const ARENA := preload("res://scripts/arena_model.gd")
const MODEL := "res://assets/models/m0_mannequin.glb"
const OUT_DIR := "res://../docs/m1-guardia/"
const MESHES := ["katana", "espada_recta", "palo", "machete_peinilla", "maza",
		"cuchillo", "navaja"]

var _built: Array = []
var _cam: Camera3D


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	get_root().size = Vector2i(1400, 720)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.18, 0.20, 0.22)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.76, 0.79, 0.83)
	env.environment.ambient_light_energy = 0.95
	get_root().add_child(env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, -32, 0)
	light.light_energy = 1.25
	get_root().add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18, 145, 0)
	fill.light_energy = 0.40
	get_root().add_child(fill)

	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(20, 0.1, 14)
	ground.mesh = box
	ground.position = Vector3(0, -0.05, 0)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.34, 0.33, 0.31)
	ground.material_override = gm
	get_root().add_child(ground)

	_cam = Camera3D.new()
	_cam.fov = 34.0
	get_root().add_child(_cam)
	_cam.look_at_from_position(Vector3(0.15, 1.55, -8.4), Vector3(0.0, 1.05, 0.0))
	_cam.make_current()

	# 7 figuras en fila (el grupo de 7 queda centrado en x)
	var x := -3.6
	for mesh_id in MESHES:
		_add(String(mesh_id), Vector3(x, 0, 0))
		x += 1.2

	await process_frame
	await process_frame
	for entry in _built:
		var m = entry.wv.weapon_node
		var tip: Vector3 = entry.wv.blade_tip_world()
		var dir: Vector3 = m.global_transform.basis.y.normalized()
		print("%-16s largo %.3f m  punta y %.3f m  angulo %.1f deg  y_min %.3f m" % [
				String(entry.label), entry.wv.total_length_m(), tip.y,
				rad_to_deg(asin(clampf(dir.y, -1.0, 1.0))),
				_weapon_min_y(_first_mesh(m))])
	await RenderingServer.frame_post_draw
	_save("guardia_7_armas.png")

	# perfil del primer maniqui (katana): hoja adelante y un pie delante del otro.
	# Se ocultan los otros seis para que la silueta se lea (la fila va en x).
	for entry in _built:
		entry.root.visible = String(entry.label) == "katana"
	_cam.fov = 30.0
	_cam.look_at_from_position(Vector3(-7.9, 1.48, -0.35),
			Vector3(-3.6, 1.05, -0.12))
	await process_frame
	await RenderingServer.frame_post_draw
	_save("guardia_perfil.png")

	# primer plano del torso/mano con la katana (de frente, para que la hoja no
	# se confunda con el cuerpo)
	_cam.fov = 36.0
	_cam.look_at_from_position(Vector3(-3.15, 1.38, -2.35),
			Vector3(-3.58, 1.14, -0.20))
	await process_frame
	await RenderingServer.frame_post_draw
	_save("guardia_close.png")
	quit()


func _add(mesh_id: String, pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	get_root().add_child(root)
	var ps: PackedScene = load(MODEL)
	var model: Node3D = ps.instantiate()
	root.add_child(model)
	var sk := _find_skel(model)
	var path := String(model.get_path_to(sk))
	var f = F.new(mesh_id, "katana", "", {}, F.PROVISIONAL_MAX_HP, 1)
	f.weapon = {"id": mesh_id, "category": "katana"}
	f.weapon_id = mesh_id
	f.equip_set(ARENA.demo_armor_set())
	var av = AV.new()
	av.attach(f, model, path)
	var wv = WV.new()
	wv.attach(f, model, path)
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	GP.install_idle(ap, sk, path, f)
	ap.play(GP.IDLE)
	ap.seek(0.0, true)
	var lab := Label3D.new()
	lab.text = mesh_id
	lab.font_size = 56
	lab.pixel_size = 0.0022
	lab.position = Vector3(0, 2.02, 0)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.modulate = Color(0.95, 0.93, 0.88)
	root.add_child(lab)
	_built.append({"label": mesh_id, "av": av, "wv": wv, "root": root})


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var hit := _find_skel(c)
		if hit != null:
			return hit
	return null


func _first_mesh(n: Node) -> Node:
	if n is MeshInstance3D:
		return n
	if n == null:
		return null
	for c in n.get_children():
		var hit := _first_mesh(c)
		if hit != null:
			return hit
	return null


func _weapon_min_y(m: MeshInstance3D) -> float:
	if m == null:
		return 0.0
	var verts: PackedVector3Array = m.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var low := 1e9
	for v in verts:
		low = minf(low, (m.global_transform * v).y)
	return low


func _save(nm: String) -> void:
	var img := get_root().get_texture().get_image()
	var dir := ProjectSettings.globalize_path("res://").path_join("../docs/m1-guardia")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(nm)
	var err := img.save_png(path)
	print("guardado ", path, " (err %d)" % err)
