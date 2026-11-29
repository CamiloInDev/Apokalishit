extends SceneTree
## Captura las 3 poses del clip (reposo / amago / impacto) a PNG, sin abrir el
## editor. Sirve para revisar el rig con los ojos cuando no hay GUI:
##
##   godot --path game -s scripts/shot_poses.gd
##   -> game/shots/pose_rest.png, pose_raised.png, pose_struck.png
##      (las tres poses en una sola tira horizontal)
##
## No es un test: no valida nada, solo deja evidencia visual.

const MODEL := "res://assets/models/m0_mannequin.glb"
const SWING := preload("res://scripts/swing_clip.gd")
const BP := preload("res://scripts/bone_pose.gd")

const TILE := Vector2i(560, 560)
const POSES := [
	["rest", SWING.REST_X, SWING.ELBOW_REST],
	["raised", SWING.RAISED_X, SWING.ELBOW_RAISED],
	["struck", SWING.STRUCK_X, SWING.ELBOW_STRIKE],
]

var sk: Skeleton3D
var upper := -1
var fore := -1


func _initialize() -> void:
	DisplayServer.window_set_size(TILE)
	var world := Node3D.new()
	get_root().add_child(world)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_energy = 1.4
	world.add_child(light)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.10, 0.12, 0.16)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.65)
	e.ambient_light_energy = 1.0
	env.environment = e
	world.add_child(env)

	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(20, 0.2, 20)
	ground.mesh = box
	ground.position = Vector3(0, -0.1, 0)
	world.add_child(ground)

	# camara 3/4 FRONTAL: el personaje mira a -Z, asi que la camara va al -Z
	# para ver el golpe de frente (la katana va en la mano derecha).
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.look_at_from_position(Vector3(-1.5, 1.5, -2.1), Vector3(0, 1.0, -0.3))
	cam.make_current()

	var packed: PackedScene = load(MODEL)
	var model: Node3D = packed.instantiate()
	world.add_child(model)
	sk = _find_skel(model)
	upper = sk.find_bone("upperarm.R")
	fore = sk.find_bone("forearm.R")
	_run()


func _run() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute("res://shots")
	var strip := Image.create(TILE.x * POSES.size(), TILE.y, false, Image.FORMAT_RGBA8)
	for col in POSES.size():
		var pose: Array = POSES[col]
		BP.rotate_bone(sk, upper, pose[1])
		BP.rotate_bone(sk, fore, pose[2])
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var shot: Image = get_root().get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		shot.save_png("res://shots/pose_%s.png" % pose[0])
		strip.blit_rect(shot, Rect2i(Vector2i.ZERO, TILE), Vector2i(TILE.x * col, 0))
		print("%s -> %dx%d" % [pose[0], shot.get_width(), shot.get_height()])
	strip.save_png("res://shots/poses.png")
	quit(0)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var h := _find_skel(c)
		if h != null:
			return h
	return null
