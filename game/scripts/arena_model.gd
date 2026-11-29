extends Node3D
## Arena M0 con el MODELO low-poly propio (blender/make_m0_mannequin.py).
##
##   re game -Play -Model        (o: godot --path game scenes/arena_model.tscn)
##
##   ESP : atacar (tecnica por pesos)    C : cancelar    B : bloquear
##
## Diferencia con arena.gd: en vez del rig procedural de cajas, se instancia el
## .glb con Skeleton3D y la katana cuelga de hand.R via BoneAttachment3D. La
## animacion sigue saliendo del clip RETIMEADO a los tiempos medidos.
##
## NOTA: los signos/ejes de la pose de brazo son provisionales; hay que
## ajustarlos viendo la escena (ARM_SIGN, ELBOW_SIGN).

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const SEL := preload("res://scripts/technique_selector.gd")
const SWING := preload("res://scripts/swing_clip.gd")
const BP := preload("res://scripts/bone_pose.gd")

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const HIT_STOP := 0.10
## Signos de la flexion medida con el clip retimeado (ver test_arm.gd): con +1
## el brazo va adelante cuando el clip pide angulo positivo.
const ARM_SIGN := 1.0
const ELBOW_SIGN := 1.0

var techs: Array = []
var selector
var tl
var anim: Animation
var p1: Dictionary
var p2: Dictionary
var hud: Label
var hit_stop := 0.0
var p2_block := false


func _ready() -> void:
	techs = DATA.load_all()
	if techs.is_empty():
		push_error("arena_model: sin combat.json")
	selector = SEL.new(techs, 777)
	_build_scene()
	_new_attack()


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
	cam.position = Vector3(2.2, 2.0, 3.4)
	add_child(cam)
	cam.look_at(Vector3(0, 1.1, 0))
	cam.make_current()

	p1 = _spawn_fighter(Color(0.85, 0.35, 0.25), Vector3(-0.9, 0, 0), -PI / 2.0)
	p2 = _spawn_fighter(Color(0.25, 0.65, 0.35), Vector3(0.9, 0, 0), PI / 2.0)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 18)
	layer.add_child(hud)


func _spawn_fighter(color: Color, pos: Vector3, yaw: float) -> Dictionary:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	add_child(root)

	var scene: PackedScene = load(MODEL_PATH)
	var model: Node3D = scene.instantiate()
	root.add_child(model)

	var sk := _find_skeleton(model)
	var f := {
		"root": root,
		"model": model,
		"skeleton": sk,
		"upperarm": sk.find_bone("upperarm.R") if sk else -1,
		"forearm": sk.find_bone("forearm.R") if sk else -1,
	}
	# aro de color a los pies para distinguir p1/p2
	var ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.38
	cyl.bottom_radius = 0.38
	cyl.height = 0.02
	ring.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	ring.material_override = mat
	ring.position.y = 0.01
	root.add_child(ring)
	return f


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var hit := _find_skeleton(c)
		if hit != null:
			return hit
	return null


func _new_attack() -> void:
	var tech: Dictionary = selector.pick("katanas", 1.8, 50.0)
	if tech.is_empty():
		push_error("arena_model: ninguna tecnica valida para katanas")
		return
	var clip := SWING.build(tech)
	anim = clip.anim
	tl = TL.new(tech)
	tl.blocked = p2_block
	tl.impact.connect(_on_impact)
	tl.clash.connect(_on_clash)
	tl.phase_changed.connect(
		func(ph): hud.text = "%s | %s  t=%.3fs" % [tech.id, ph, tl.t]
	)
	_pose(p1, SWING.REST_X, SWING.ELBOW_REST)
	_pose(p2, SWING.REST_X, SWING.ELBOW_REST)
	tl.start()


func _pose(f: Dictionary, shoulder_x: float, elbow_x: float) -> void:
	var sk: Skeleton3D = f.skeleton
	if sk == null:
		return
	# Eje sagital (X del mundo): +angulo = brazo adelante. Ver bone_pose.gd.
	BP.rotate_bone(sk, f.upperarm, shoulder_x * ARM_SIGN)
	BP.rotate_bone(sk, f.forearm, elbow_x * ELBOW_SIGN)


func _on_impact(_hit: int) -> void:
	hit_stop = HIT_STOP
	hud.text = "%s | IMPACTO t=%.3fs" % [tl.tech.id, tl.t]


func _on_clash() -> void:
	hit_stop = HIT_STOP
	var dir: Vector3 = (p1.root.position - p2.root.position).normalized()
	p1.root.position += dir * 0.25
	p2.root.position -= dir * 0.25
	hud.text = "%s | CLASH t=%.3fs (bloqueo)" % [tl.tech.id, tl.t]


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("block_p2"):
		p2_block = not p2_block
	elif event.is_action_pressed("cancel_p1") and tl and tl.can_cancel():
		hud.text = "%s | CANCELADO t=%.3fs" % [tl.tech.id, tl.t]
		tl = null
	elif event.is_action_pressed("attack_p1") \
			and (tl == null or tl.state in [TL.State.DONE, TL.State.CLASHED]):
		p1.root.position.x = -0.9
		p2.root.position.x = 0.9
		_new_attack()


func _process(delta: float) -> void:
	if hit_stop > 0.0:
		hit_stop -= delta
		delta = 0.0

	if tl and anim:
		tl.advance(delta)
		var pose: Dictionary = SWING.sample(anim, tl.t)
		_pose(p1, pose.shoulder_x, pose.elbow_x)
		_pose(p2, SWING.REST_X, SWING.ELBOW_REST)
	elif tl == null:
		_pose(p1, SWING.REST_X, SWING.ELBOW_REST)
		_pose(p2, SWING.REST_X, SWING.ELBOW_REST)
