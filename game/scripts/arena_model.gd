extends Node3D
## Arena M0 con el MODELO low-poly propio (blender/make_m0_mannequin.py).
##
##   re game -Play -Model        (o: godot --path game scenes/arena_model.tscn)
##
##   ESP : atacar (tecnica por pesos)    C : cancelar    B : bloquear
##
## La pose sale de un CLIP DE HUESO real (`bone_clip.gd`) reproducido por un
## AnimationPlayer, ya retimeado a los tiempos medidos de la tecnica. Antes se
## muestreaban angulos y se aplicaban a mano con `BonePose` mas dos constantes
## de signo (ARM_SIGN / ELBOW_SIGN) que habia que ajustar a ojo; ya no hacen
## falta: el clip se valida en `test_bone_clip.gd`.
##
## Cada luchador tiene su propio AnimationPlayer:
##   p1  "idle" (pose de reposo) y "swing" (golpe de la tecnica en curso)
##   p2  "idle" siempre (todavia no ataca)

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const SEL := preload("res://scripts/technique_selector.gd")
const BC := preload("res://scripts/bone_clip.gd")

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const HIT_STOP := 0.10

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
	var ap := AnimationPlayer.new()
	model.add_child(ap)

	var f := {
		"root": root,
		"model": model,
		"skeleton": sk,
		"ap": ap,
		"skel_path": String(model.get_path_to(sk)) if sk else "",
	}
	if sk:
		var idle := BC.rest_animation(sk, f.skel_path)
		_install(ap, "idle", idle)
		_install(ap, "swing", idle)
		ap.play("idle")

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


## Mete una animacion en la libreria por defecto del AnimationPlayer
## (en Godot 4 `AnimationPlayer.add_animation` ya no existe).
func _install(ap: AnimationPlayer, anim_name: String, a: Animation) -> void:
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, a)


func _new_attack() -> void:
	var tech: Dictionary = selector.pick("katanas", 1.8, 50.0)
	if tech.is_empty():
		push_error("arena_model: ninguna tecnica valida para katanas")
		return
	var clip := BC.build(p1.skeleton, p1.skel_path, tech)
	anim = clip.anim
	if not bool(clip.valid):
		push_warning("arena_model: retimer invalido para " + String(tech.get("id", "?")))
	_install(p1.ap, "swing", anim)
	p1.ap.play("swing")
	p1.ap.seek(0.0, true)

	tl = TL.new(tech)
	tl.blocked = p2_block
	tl.impact.connect(_on_impact)
	tl.clash.connect(_on_clash)
	tl.phase_changed.connect(
		func(ph): hud.text = "%s | %s  t=%.3fs" % [tech.id, ph, tl.t]
	)
	tl.start()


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
		p1.ap.play("idle")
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
		if delta > 0.0:
			tl.advance(delta)
		# el clip se reproduce por tiempo (seek) para que el hit-stop congele
		# exactamente el frame del impacto, sin acumular deriva
		p1.ap.seek(minf(tl.t, anim.length), true)
		if tl.state in [TL.State.DONE, TL.State.CLASHED]:
			p1.ap.play("idle")
	elif tl == null:
		p1.ap.play("idle")
