extends Node3D
## Arena M0 â€” combate con los tiempos MEDIDOS de Kenshi.
##
##   ESP : atacar (tecnica elegida por pesos)     C : cancelar     B : bloquear
##
## Rig provisional articulado (hombro-codo-mano), sin assets de Kenshi:
## el arma describe el arco segun las fases medidas (windup/hesitate/impact).

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const SEL := preload("res://scripts/technique_selector.gd")

const HIT_STOP := 0.10
const REST_X := -0.35
const RAISED_X := -2.30
const STRUCK_X := 1.00
const ELBOW_REST := 0.50
const ELBOW_RAISED := 0.90
const ELBOW_STRIKE := 0.15

var techs: Array = []
var selector
var tl
var p1: Dictionary
var p2: Dictionary
var hud: Label
var hit_stop := 0.0
var p2_block := false


func _ready() -> void:
	techs = DATA.load_all()
	if techs.is_empty():
		push_error("arena: sin combat.json")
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
	cam.position = Vector3(0, 2.2, 4.6)
	cam.rotation_degrees = Vector3(-12, 0, 0)
	add_child(cam)
	cam.make_current()

	p1 = _make_fighter(Color(0.85, 0.62, 0.35), Vector3(-0.8, 0, 0), PI / 2.0)
	p2 = _make_fighter(Color(0.30, 0.55, 0.30), Vector3(0.8, 0, 0), -PI / 2.0)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 18)
	layer.add_child(hud)


func _make_fighter(color: Color, pos: Vector3, yaw: float) -> Dictionary:
	var fighter := Node3D.new()
	fighter.position = pos
	fighter.rotation.y = yaw

	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.25
	cap.height = 1.4
	body.mesh = cap
	body.position.y = 0.9
	body.material_override = _mat(color)
	fighter.add_child(body)

	var shoulder := Node3D.new()
	shoulder.position = Vector3(0, 1.30, 0)
	shoulder.rotation.x = REST_X

	var upper := MeshInstance3D.new()
	var ub := BoxMesh.new()
	ub.size = Vector3(0.11, 0.45, 0.11)
	upper.mesh = ub
	upper.position = Vector3(0, -0.225, 0)
	upper.material_override = _mat(color)
	shoulder.add_child(upper)

	var elbow := Node3D.new()
	elbow.position = Vector3(0, -0.45, 0)
	elbow.rotation.x = ELBOW_REST

	var fore := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(0.10, 0.40, 0.10)
	fore.mesh = fb
	fore.position = Vector3(0, -0.20, 0)
	fore.material_override = _mat(color)
	elbow.add_child(fore)

	var hand := Node3D.new()
	hand.position = Vector3(0, -0.40, 0)
	var blade := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(0.05, 0.05, 1.0)
	blade.mesh = bb
	blade.position = Vector3(0, 0, 0.50)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.82, 0.82, 0.88)
	wmat.metallic = 0.85
	blade.material_override = wmat
	hand.add_child(blade)

	elbow.add_child(hand)
	shoulder.add_child(elbow)
	fighter.add_child(shoulder)
	add_child(fighter)

	return {"node": fighter, "shoulder": shoulder, "elbow": elbow, "hand": hand}


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


func _new_attack() -> void:
	var tech: Dictionary = selector.pick("katanas", 1.8, 50.0)
	if tech.is_empty():
		push_error("arena: ninguna tecnica valida para katanas")
		return
	tl = TL.new(tech)
	tl.blocked = p2_block
	tl.impact.connect(_on_impact)
	tl.clash.connect(_on_clash)
	tl.phase_changed.connect(
		func(ph): hud.text = "%s | %s  t=%.3fs" % [tech.id, ph, tl.t]
	)
	p1.shoulder.rotation.x = REST_X
	p1.elbow.rotation.x = ELBOW_REST
	tl.start()


func _on_impact(_hit: int) -> void:
	hit_stop = HIT_STOP
	hud.text = "%s | IMPACTO t=%.3fs  (hit-stop %.0f ms)" % [tl.tech.id, tl.t, HIT_STOP * 1000.0]


func _on_clash() -> void:
	hit_stop = HIT_STOP
	var dir: Vector3 = (p1.node.position - p2.node.position).normalized()
	p1.node.position += dir * 0.25
	p2.node.position -= dir * 0.25
	hud.text = "%s | CLASH t=%.3fs  (bloqueo)" % [tl.tech.id, tl.t]


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("block_p2"):
		p2_block = not p2_block
		print("P2 bloqueo: ", p2_block)
	elif event.is_action_pressed("cancel_p1") and tl and tl.can_cancel():
		hud.text = "%s | CANCELADO t=%.3fs" % [tl.tech.id, tl.t]
		tl = null
	elif event.is_action_pressed("attack_p1") \
			and (tl == null or tl.state in [TL.State.DONE, TL.State.CLASHED]):
		p1.node.position.x = -0.8
		p2.node.position.x = 0.8
		_new_attack()


func _process(delta: float) -> void:
	if hit_stop > 0.0:
		hit_stop -= delta
		delta = 0.0

	if tl:
		tl.advance(delta)
		_pose_attack(p1, tl)
	_pose_block(p2)


func _pose_attack(parts: Dictionary, timeline) -> void:
	var p: Dictionary = timeline.phases()
	var hesitate: float = maxf(p.get("hesitate_s", 0.001), 0.001)
	var impact: float = maxf(p.get("impact_s", hesitate), hesitate + 0.001)
	var end: float = maxf(float(timeline.tech.get("playback_s", 0.0)), impact + 0.001)

	var shoulder_x: float
	var elbow_x: float
	if timeline.t <= hesitate:
		shoulder_x = remap(timeline.t, 0.0, hesitate, REST_X, RAISED_X)
		elbow_x = remap(timeline.t, 0.0, hesitate, ELBOW_REST, ELBOW_RAISED)
	elif timeline.t <= impact:
		shoulder_x = remap(timeline.t, hesitate, impact, RAISED_X, STRUCK_X)
		elbow_x = remap(timeline.t, hesitate, impact, ELBOW_RAISED, ELBOW_STRIKE)
	else:
		shoulder_x = remap(timeline.t, impact, end, STRUCK_X, REST_X)
		elbow_x = remap(timeline.t, impact, end, ELBOW_STRIKE, ELBOW_REST)

	parts.shoulder.rotation.x = shoulder_x
	parts.elbow.rotation.x = elbow_x


func _pose_block(parts: Dictionary) -> void:
	if p2_block:
		parts.shoulder.rotation.x = -1.15
		parts.elbow.rotation.x = 1.45
	else:
		parts.shoulder.rotation.x = REST_X
		parts.elbow.rotation.x = ELBOW_REST
