extends Node3D
## PLAZA JUGABLE (carril CB): un sitio 3D pequeño donde estar, no un mundo.
##
## QUÉ HAY
## ------
##   - Un terreno plano de 64 x 64 m con **tres materiales** (tierra del pueblo,
##     pasto del borde y arena de la avanzada). Se construye con `PlaneMesh`:
##     Terrain3D (GDExtension) no se instala para no meter un binario nativo en
##     la importación headless; el terreno real queda para otro carril.
##   - Tres edificios del kit CC0 kkyqr (dos casas con techo de zinc y una
##     tienda con toldo), más bidones, cajas, una cerca, un cartel y vegetación.
##   - P1 con el maniquí propio, `WalkCycle` de andar/correr y colisión de
##     cápsula contra el suelo y los edificios. Cámara 3/4 que sigue.
##   - Tres NPC quietos (dos de La Banda del Sur y una buhonera de Los Tóxicos)
##     que saludan con `NpcTalk` + `TextPack` al pulsar `T`.
##   - Una zona de arena al borde de la plaza: al entrar dispara UNA vez una
##     pelea con el mismo destino y la misma escuadra que `Travel` (La Chagra,
##     Los Tóxicos). Al acabar se vuelve a la plaza con botín y heridas.
##
## QUÉ ES MEDIDO Y QUÉ ES DISEÑO
## ----------------------------
##   MEDIDO: el sitio (`trade_outpost` -> Quebrada Verde, El Bajo Monte, La
##   Banda del Sur) sale de `world_names.json` y `world_theme.json`. La escuadra
##   sale del árbitro (`AIDirector.squad_for`) por el mismo camino que
##   `travel.gd`; el saludo sale del grafo medido y del pack propio. Los modelos
##   se normalizan a 1 u = 1 m con `blender/kit_normalize.py`.
##   DISEÑO: la distribución de los edificios, la velocidad a pie (1,45 m/s del
##   perfil `walk`), el radio de habla (2,6 m), el radio del gatillo (2,8 m) y
##   los topes de la escuadra. No hay dato de Kenshi para nada de eso.
##
## LÍMITES: sin interior de edificios, sin misiones, sin audio, sin
## pathfinding de NPC (están quietos), sin guardado del sitio (la partida se
## crea al abrir) y una sola pelea por visita. Ver `docs/m3-plaza.md`.

const RUN := preload("res://scripts/run_state.gd")
const LOOP := preload("res://scripts/run_loop.gd")
const TRAVEL := preload("res://scripts/travel.gd")
const F := preload("res://scripts/fighter.gd")
const FP := preload("res://scripts/faction_profile.gd")
const NPC := preload("res://scripts/npc_talk.gd")
const WC := preload("res://scripts/walk_cycle.gd")
const GP := preload("res://scripts/guard_pose.gd")   # CG: guardia con arma
const WVIS := preload("res://scripts/weapon_visual.gd")

const DATA_PATH := "res://data/plaza.json"
const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const ASSET_DIR := "res://assets/models/plaza/"
const ARENA_SCENE := "res://scenes/arena_model.tscn"

## Velocidad a pie: la del perfil `walk` de `walk_cycle.gd` (1,45 m/s). Correr
## usa el perfil `run` (3,60 m/s) con Shift. DISEÑO: no hay dato de locomoción.
const WALK_SPEED := 1.45
const RUN_SPEED := 3.60
## Radio para que un NPC conteste a `T` (m). DISEÑO.
const TALK_RANGE_M := 2.6
## Cuántos segundos queda la frase en el HUD. DISEÑO.
const DIALOGUE_HOLD_S := 12.0
const P1_COLOR := Color(0.85, 0.35, 0.25)
const ZINC_COLOR := Color(0.62, 0.64, 0.66)

signal encounter_started(setup)
signal battle_finished(result)

var data: Dictionary = {}
var site: Dictionary = {}
var npcs: Array = []
var run = null

var world_root: Node3D
var p1_body: CharacterBody3D
var p1_visual: Dictionary = {}
var p1_phase := 0.0
var p1_speed := 0.0
var cam: Camera3D
var hud: Label
var hud_layer: CanvasLayer
var npc_nodes: Array = []

var status := ""
var dialogue_text := ""
var dialogue_until := 0.0
var near_npc := -1

## Encuentro: se arma al abrir la plaza y se dispara UNA vez por visita.
var encounter_armed := true
var encounter_used := false
var encounter_triggers := 0
var encounter_setup: Dictionary = {}
var zone_node: Node3D = null

## La pelea real (arena_model). En tests se apaga `battle_enabled` para probar
## el gatillo y el cierre sin montar la arena.
var battle_enabled := true
var arena = null
var battle: Dictionary = {}

var _test_move := Vector2.ZERO
var _use_test_move := false
var _terrain_materials: Array = []


func _ready() -> void:
	_load_data()
	run = RUN.create("sin_nada", 61)
	if run != null:
		run.current_town = String(site.get("town_id", RUN.HOME_TOWN))
	world_root = Node3D.new()
	world_root.name = "World"
	add_child(world_root)
	_build_environment()
	_build_ground()
	_build_buildings()
	_build_props()
	_build_npcs()
	_build_player()
	_build_hud()
	_refresh_hud()


# --- Datos -------------------------------------------------------------------

func _load_data() -> void:
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("Plaza: no se pudo abrir " + DATA_PATH)
		data = {}
	else:
		var parsed = JSON.parse_string(file.get_as_text())
		data = parsed if parsed is Dictionary else {}
	site = data.get("site", {})
	site = site if site is Dictionary else {}
	npcs = data.get("npcs", []) if data.get("npcs", []) is Array else []


func site_name() -> String:
	return String(site.get("name", "Quebrada Verde"))


func site_region() -> String:
	return String(site.get("region_name", "El Bajo Monte"))


func site_faction() -> String:
	return String(site.get("theme_faction", "arco_quemado"))


func site_faction_name() -> String:
	return FP.faction_name(site_faction())


# --- Montaje del sitio -------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.52, 0.68)
	sky_mat.sky_horizon_color = Color(0.86, 0.78, 0.62)
	sky_mat.ground_horizon_color = Color(0.52, 0.45, 0.34)
	sky_mat.ground_bottom_color = Color(0.28, 0.25, 0.20)
	sky_mat.sun_angle_max = 18.0
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.68, 0.58)
	env.fog_density = 0.006
	var we := WorldEnvironment.new()
	we.environment = env
	world_root.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -38, 0)
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.93, 0.80)
	sun.shadow_enabled = true
	world_root.add_child(sun)

	cam = Camera3D.new()
	cam.name = "Camera3D"
	cam.fov = 60.0
	world_root.add_child(cam)
	cam.make_current()


func _build_ground() -> void:
	var ground_m := float(site.get("ground_m", 64.0))
	var plaza_m := float(site.get("plaza_m", 24.0))
	var sand_m := float(site.get("sand_m", 15.0))
	var center: Array = site.get("sand_center", [14.0, 14.0])

	var grass_mat := _ground_material("pasto", Color(0.28, 0.36, 0.18), 0.055, 10.0, 11)
	var dirt_mat := _ground_material("tierra", Color(0.42, 0.32, 0.22), 0.065, 7.0, 23)
	var sand_mat := _ground_material("arena", Color(0.66, 0.56, 0.39), 0.080, 8.0, 37)
	_terrain_materials = [grass_mat, dirt_mat, sand_mat]

	_add_ground_patch(ground_m, Vector2.ZERO, -0.02, grass_mat)
	_add_ground_patch(plaza_m, Vector2.ZERO, 0.005, dirt_mat)
	_add_ground_patch(sand_m, Vector2(float(center[0]), float(center[1])),
			0.012, sand_mat)

	# Suelo con colisión (capa 1) y paredes de borde invisibles.
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ground_m, 0.5, ground_m)
	shape.shape = box
	shape.position.y = -0.25
	body.add_child(shape)
	world_root.add_child(body)
	_add_border(Vector3(0, 1.5, -ground_m * 0.5), Vector3(ground_m, 3.0, 0.5))
	_add_border(Vector3(0, 1.5, ground_m * 0.5), Vector3(ground_m, 3.0, 0.5))
	_add_border(Vector3(-ground_m * 0.5, 1.5, 0), Vector3(0.5, 3.0, ground_m))
	_add_border(Vector3(ground_m * 0.5, 1.5, 0), Vector3(0.5, 3.0, ground_m))


func _ground_material(label: String, color: Color, frequency: float,
		uv_scale: float, noise_seed: int) -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.seed = noise_seed
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	var mat := StandardMaterial3D.new()
	mat.resource_name = label
	mat.albedo_color = color
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(uv_scale, uv_scale, 1.0)
	mat.roughness = 0.95
	mat.metallic = 0.0
	return mat


func _add_ground_patch(size: float, center: Vector2, y: float,
		mat: StandardMaterial3D) -> void:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(size, size)
	mesh.subdivide_width = 1
	mesh.subdivide_depth = 1
	var node := MeshInstance3D.new()
	node.name = "Ground_" + mat.resource_name
	node.mesh = mesh
	node.material_override = mat
	node.position = Vector3(center.x, y, center.y)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world_root.add_child(node)


func _add_border(position: Vector3, size: Vector3, visible := false) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = position
	world_root.add_child(body)
	if visible:
		var mesh := MeshInstance3D.new()
		var m := BoxMesh.new()
		m.size = size
		mesh.mesh = m
		mesh.position = position
		world_root.add_child(mesh)


func _build_buildings() -> void:
	var list: Array = data.get("buildings", [])
	for raw in list:
		if not (raw is Dictionary):
			continue
		var spec: Dictionary = raw
		var node := _instantiate_asset(String(spec.get("asset", "")))
		if node == null:
			continue
		var pos: Array = spec.get("position", [0, 0, 0])
		node.position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		node.rotation_degrees.y = float(spec.get("yaw_deg", 0.0))
		world_root.add_child(node)
		if bool(spec.get("zinc_roof", false)):
			_tint_roofs(node, ZINC_COLOR)
		_tint_material(node, "grama", Color(0.24, 0.30, 0.16))
		var col: Array = spec.get("collider", [])
		if col.size() >= 3:
			_add_border(node.position + Vector3(0, float(col[1]) * 0.5, 0),
					Vector3(float(col[0]), float(col[1]), float(col[2])))
		if String(spec.get("asset", "")) == "mercado":
			_add_awning(node.position)


func _build_props() -> void:
	var list: Array = data.get("props", [])
	for raw in list:
		if not (raw is Dictionary):
			continue
		var spec: Dictionary = raw
		var node := _instantiate_asset(String(spec.get("asset", "")))
		if node == null:
			continue
		var pos: Array = spec.get("position", [0, 0, 0])
		node.position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		node.rotation_degrees.y = float(spec.get("yaw_deg", 0.0))
		world_root.add_child(node)
		var col: Array = spec.get("collider", [])
		if col.size() >= 3:
			_add_border(node.position + Vector3(0, float(col[1]) * 0.5, 0),
					Vector3(float(col[0]), float(col[1]), float(col[2])))
	# Cajas de madera junto a la tienda: volúmenes simples, sin asset.
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.38, 0.24, 0.12)
	wood.roughness = 0.9
	var spots := [Vector3(5.4, 0, -12.3), Vector3(6.0, 0, -12.0),
			Vector3(5.7, 0, -12.7), Vector3(5.7, 0.56, -12.3),
			Vector3(-5.0, 0, -6.0)]
	for i in spots.size():
		var size := 0.55 if i != 3 else 0.5
		var crate := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(size, size, size)
		crate.mesh = box
		crate.material_override = wood
		crate.position = spots[i] + Vector3(0, size * 0.5, 0)
		crate.rotation_degrees.y = float(i) * 13.0
		world_root.add_child(crate)
	_add_sign()
	_add_hostile_marker()


## Marca la zona de encuentro: un maniquí hostil con aro rojo y un paño. La
## pelea la dispara el radio, no el NPC: así el gatillo es medible en tests.
func _add_hostile_marker() -> void:
	var zone := _zone_position()
	var root := Node3D.new()
	root.name = "HostileMarker"
	root.position = zone
	root.rotation_degrees.y = -140.0
	world_root.add_child(root)
	_make_mannequin(root)
	_ring_at(root, Color(0.72, 0.16, 0.10))
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.035
	cyl.bottom_radius = 0.045
	cyl.height = 1.9
	pole.mesh = cyl
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.18, 0.14, 0.10)
	pole_mat.roughness = 0.9
	pole.material_override = pole_mat
	pole.position = Vector3(0.95, 0.95, 0.0)
	root.add_child(pole)
	var cloth := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.95, 0.48, 0.035)
	cloth.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.10, 0.08)
	mat.roughness = 1.0
	cloth.material_override = mat
	cloth.position = Vector3(1.44, 1.55, 0.0)
	root.add_child(cloth)
	zone_node = root


func _add_sign() -> void:
	var node := _instantiate_asset("placa_educativa")
	if node == null:
		return
	node.position = Vector3(-7.0, 0, -0.5)
	node.rotation_degrees.y = -94.0
	world_root.add_child(node)
	var label := Label3D.new()
	label.name = "SignLabel"
	label.text = site_name().to_upper() + "\ntrueque · " + site_faction_name()
	label.font_size = 42
	label.pixel_size = 0.008
	label.outline_size = 8
	label.modulate = Color(0.96, 0.92, 0.80)
	label.outline_modulate = Color(0.10, 0.08, 0.06)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(-7.0, 2.35, -0.5)
	world_root.add_child(label)


func _add_awning(shop_pos: Vector3) -> void:
	var stripes := _stripe_texture()
	var canvas := StandardMaterial3D.new()
	canvas.albedo_texture = stripes
	canvas.uv1_scale = Vector3(5.0, 1.0, 1.0)
	canvas.roughness = 0.9
	canvas.cull_mode = BaseMaterial3D.CULL_DISABLED

	var pivot := Node3D.new()
	pivot.name = "Awning"
	pivot.position = shop_pos + Vector3(0, 2.62, 4.05)
	pivot.rotation_degrees.x = 14.0
	world_root.add_child(pivot)

	var canopy := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(5.6, 0.07, 2.6)
	canopy.mesh = box
	canopy.material_override = canvas
	pivot.add_child(canopy)

	var valance := MeshInstance3D.new()
	var vbox := BoxMesh.new()
	vbox.size = Vector3(5.6, 0.34, 0.06)
	valance.mesh = vbox
	valance.material_override = canvas
	valance.position = Vector3(0, -0.20, 1.30)
	pivot.add_child(valance)

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.20, 0.16, 0.12)
	post_mat.roughness = 0.9
	for side in [-2.6, 2.6]:
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.045
		cyl.bottom_radius = 0.055
		cyl.height = 2.4
		post.mesh = cyl
		post.material_override = post_mat
		post.position = shop_pos + Vector3(float(side), 1.2, 5.30)
		world_root.add_child(post)


func _stripe_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var red := int(x / 8) % 2 == 0
			img.set_pixel(x, y, Color(0.62, 0.14, 0.10) if red
					else Color(0.88, 0.80, 0.62))
	return ImageTexture.create_from_image(img)


func _instantiate_asset(asset: String) -> Node3D:
	if asset == "":
		return null
	var path := ASSET_DIR + asset + "_norm.glb"
	if not ResourceLoader.exists(path):
		push_warning("Plaza: falta " + path)
		return null
	var packed: PackedScene = load(path)
	if packed == null:
		return null
	var node: Node3D = packed.instantiate()
	node.name = asset.capitalize().replace(" ", "")
	return node


## Sustituye el material del tejado por zinc galvanizado (el kit trae teja roja).
func _tint_roofs(node: Node, color: Color) -> void:
	var zinc := StandardMaterial3D.new()
	zinc.resource_name = "zinc"
	zinc.albedo_color = color
	zinc.metallic = 0.55
	zinc.roughness = 0.45
	var stack: Array = [node]
	while not stack.is_empty():
		var current = stack.pop_back()
		if current is MeshInstance3D:
			var mi := current as MeshInstance3D
			if mi.mesh != null:
				for i in mi.mesh.get_surface_count():
					var mat = mi.mesh.surface_get_material(i)
					if mat != null and String(mat.resource_name).to_lower().contains("telhado"):
						mi.set_surface_override_material(i, zinc)
		for child in current.get_children():
			stack.append(child)


## Cambia el material `name` de un asset por un color plano (p. ej. la losa de
## pasto que trae cada casa del kit, que cantaba sobre la tierra de la plaza).
func _tint_material(node: Node, material_name: String, color: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.resource_name = material_name
	mat.albedo_color = color
	mat.roughness = 0.95
	var stack: Array = [node]
	while not stack.is_empty():
		var current = stack.pop_back()
		if current is MeshInstance3D:
			var mi := current as MeshInstance3D
			if mi.mesh != null:
				for i in mi.mesh.get_surface_count():
					var existing = mi.mesh.surface_get_material(i)
					if existing != null \
							and String(existing.resource_name).to_lower().contains(material_name):
						mi.set_surface_override_material(i, mat)
		for child in current.get_children():
			stack.append(child)


# --- NPCs --------------------------------------------------------------------

func _build_npcs() -> void:
	npc_nodes = []
	for i in npcs.size():
		if not (npcs[i] is Dictionary):
			continue
		var entry: Dictionary = npcs[i]
		var root := Node3D.new()
		root.name = "NPC_" + String(entry.get("id", str(i)))
		var pos: Array = entry.get("position", [0, 0, 0])
		root.position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		root.rotation_degrees.y = float(entry.get("yaw_deg", 0.0))
		world_root.add_child(root)
		var visual := _make_mannequin(root)
		_ring_at(root, _color_from_hex(String(entry.get("ring", "#C4553B"))))
		var body := StaticBody3D.new()
		body.collision_layer = 4
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.32
		cap.height = 1.65
		shape.shape = cap
		shape.position.y = 0.85
		body.add_child(shape)
		root.add_child(body)
		npc_nodes.append({"entry": entry, "root": root, "visual": visual})


func nearest_npc(range_m := TALK_RANGE_M) -> int:
	if p1_body == null:
		return -1
	var best := -1
	var best_d := range_m
	for i in npc_nodes.size():
		var root: Node3D = npc_nodes[i]["root"]
		var d := Vector2(root.global_position.x - p1_body.global_position.x,
				root.global_position.z - p1_body.global_position.z).length()
		if d <= best_d:
			best_d = d
			best = i
	return best


## Saludo real: grafo medido (`Dialogue.pick`) + frase del pack propio. Sin
## texto de Kenshi: `speech` sale de `world_text.json`.
func greet_npc(index: int) -> Dictionary:
	if index < 0 or index >= npc_nodes.size():
		return {}
	var entry: Dictionary = npc_nodes[index]["entry"]
	var theme := String(entry.get("theme_faction", site_faction()))
	var measured := TRAVEL.measured_faction(theme)
	var faction := measured if measured != "" else theme
	var opts := {
		"faction": faction,
		"text_faction": theme,
		"relation": 0,
		"town": site_name(),
		"player_name": "forastero",
	}
	var greeting: Dictionary = NPC.greeting(
			{"label": String(entry.get("name", "PNJ")), "faction": faction},
			int(run.seed) + index * 17 + 3, opts)
	if bool(greeting.get("ok", false)) and String(greeting.get("speech", "")) != "":
		dialogue_text = "%s [%s]: «%s»" % [
			String(entry.get("name", "PNJ")), FP.faction_name(theme),
			String(greeting.get("speech", ""))]
	else:
		dialogue_text = NPC.summary(greeting)
	dialogue_until = Time.get_ticks_msec() / 1000.0 + DIALOGUE_HOLD_S
	status = "hablaste con %s" % String(entry.get("name", "PNJ"))
	_refresh_hud()
	return greeting


# --- P1 ----------------------------------------------------------------------

func _build_player() -> void:
	var spawn: Array = site.get("spawn", [0, 0, 5])
	p1_body = CharacterBody3D.new()
	p1_body.name = "P1"
	p1_body.position = Vector3(float(spawn[0]), float(spawn[1]), float(spawn[2]))
	p1_body.collision_layer = 2
	p1_body.collision_mask = 1 | 4
	p1_body.floor_snap_length = 0.3
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.30
	cap.height = 1.70
	shape.shape = cap
	shape.position.y = 0.85
	p1_body.add_child(shape)
	world_root.add_child(p1_body)
	p1_visual = _make_mannequin(p1_body)
	_ring_at(p1_body, P1_COLOR)
	_update_camera(0.0, true)


func _make_mannequin(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "Model"
	parent.add_child(root)
	var packed: PackedScene = load(MODEL_PATH)
	if packed == null:
		return {"root": root, "model": null, "skeleton": null, "ap": null}
	var model: Node3D = packed.instantiate()
	root.add_child(model)
	var sk := _find_skeleton(model)
	var ap := AnimationPlayer.new()
	model.add_child(ap)
	var visual := {"root": root, "model": model, "skeleton": sk, "ap": ap,
			"skel_path": String(model.get_path_to(sk)) if sk != null else ""}
	if sk != null:
		var path := String(visual["skel_path"])
		# CG: en la plaza el jugador lleva SU arma (la del roster). Con arma el
		# idle es la guardia; sin arma (origen "sin nada") es el reposo de siempre.
		var fighter = run.p1() if run != null else null
		var wv = WVIS.new()
		if wv.attach(fighter, model, path):
			visual["weapon_visual"] = wv
		GP.install_idle(ap, sk, path, fighter)
		var walk_anim: Animation = WC.build(sk, path, WC.GAIT_WALK).get(
				"anim", Animation.new())
		_install(ap, "walk", walk_anim)
		ap.play("idle")
	return visual


func _ring_at(parent: Node3D, color: Color) -> void:
	var ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.38
	cyl.bottom_radius = 0.38
	cyl.height = 0.02
	ring.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.35
	ring.material_override = mat
	ring.position.y = 0.012
	parent.add_child(ring)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var hit := _find_skeleton(child)
		if hit != null:
			return hit
	return null


func _install(ap: AnimationPlayer, anim_name: String, a: Animation) -> void:
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, a)


func _physics_process(delta: float) -> void:
	if arena != null and bool(battle.get("active", false)):
		return
	if p1_body == null:
		return
	var input := _test_move if _use_test_move else _read_move()
	_apply_movement(input, delta)
	_update_walk(delta)


## Dirección de entrada en ejes locales de pantalla: `y = -1` es adelante.
func _read_move() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1.0
	return v.normalized()


## Mueve a P1 en el plano XZ y resuelve la colisión. Público para los tests.
func _apply_movement(input: Vector2, delta: float) -> void:
	if p1_body == null:
		return
	var direction := input
	if direction.length() > 1.0:
		direction = direction.normalized()
	var forward := Vector3(-0.62, 0.0, -0.78).normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var move := (right * direction.x + forward * (-direction.y)).normalized() \
			if direction.length() > 0.01 else Vector3.ZERO
	var running := Input.is_key_pressed(KEY_SHIFT) and not _use_test_move
	p1_speed = 0.0
	if move.length() > 0.01:
		p1_speed = RUN_SPEED if running else WALK_SPEED
		var factor := 1.0
		if run != null and run.p1() != null:
			factor = clampf(run.p1().move_speed_factor(), 0.0, 1.0)
		p1_speed *= factor
		p1_body.velocity.x = move.x * p1_speed
		p1_body.velocity.z = move.z * p1_speed
		var yaw := atan2(-move.x, -move.z)
		p1_body.rotation.y = lerp_angle(p1_body.rotation.y, yaw,
				clampf(12.0 * delta, 0.0, 1.0))
	else:
		p1_body.velocity.x = 0.0
		p1_body.velocity.z = 0.0
	if p1_body.is_on_floor():
		p1_body.velocity.y = -0.1
	else:
		p1_body.velocity.y = maxf(p1_body.velocity.y - 20.0 * delta, -20.0)
	p1_body.move_and_slide()


func _update_walk(delta: float) -> void:
	if p1_visual.is_empty() or p1_visual.get("ap") == null:
		return
	var ap: AnimationPlayer = p1_visual["ap"]
	if p1_speed <= 0.0:
		if ap.current_animation != "idle":
			GP.play_idle(ap)
		return
	var gait := String(WC.profile_for_speed(p1_speed).get("id", WC.GAIT_WALK))
	p1_phase = fposmod(p1_phase + WC.phase_advance(p1_speed, delta, gait), 1.0)
	if ap.current_animation != "walk":
		GP.play_walk(ap)
	var walk := ap.get_animation("walk")
	if walk != null:
		ap.seek(p1_phase * walk.length, true)


# --- Cámara / HUD -------------------------------------------------------------

func _sync_player_look() -> void:
	if p1_visual.is_empty() or p1_visual.get("ap") == null:
		return
	var fighter = run.p1() if run != null else null
	if p1_visual.has("weapon_visual"):
		p1_visual["weapon_visual"].refresh(fighter)
	var sk: Skeleton3D = p1_visual.get("skeleton")
	if sk != null:
		GP.sync_idle(p1_visual["ap"], sk,
				String(p1_visual.get("skel_path", "")), fighter)


func _process(delta: float) -> void:
	if arena != null and bool(battle.get("active", false)):
		_check_battle()
		return
	_sync_player_look()
	_update_camera(delta, false)
	near_npc = nearest_npc()
	if encounter_armed and not encounter_used and p1_body != null:
		var dist := _zone_distance()
		if dist >= 0.0 and dist <= float(data.get("encounter", {}).get(
				"radius_m", 2.8)):
			_trigger_encounter()
	_refresh_hud()


func _update_camera(delta: float, snap: bool) -> void:
	if cam == null or p1_body == null:
		return
	var target := p1_body.global_position + Vector3(0, 1.05, 0)
	var want := target + Vector3(5.6, 4.6, 7.0)
	if snap or delta <= 0.0:
		cam.global_position = want
	else:
		cam.global_position = cam.global_position.lerp(want,
				clampf(5.0 * delta, 0.0, 1.0))
	cam.look_at(target, Vector3.UP)


func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "HUD"
	add_child(hud_layer)
	hud = Label.new()
	hud.name = "PlazaHUD"
	hud.position = Vector2(16, 12)
	hud.size = Vector2(940, 620)
	hud.add_theme_font_size_override("font_size", 17)
	hud.add_theme_color_override("font_color", Color(0.97, 0.94, 0.86))
	hud.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.03))
	hud.add_theme_constant_override("outline_size", 5)
	hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hud_layer.add_child(hud)
	hud_layer.visible = true


func hud_text() -> String:
	var fighter = run.p1() if run != null else null
	var lines: Array = []
	lines.append("%s — %s · %s" % [site_name().to_upper(), site_region(),
			site_faction_name()])
	if fighter != null:
		lines.append("día %d · %s · vida %s · sangre %s" % [int(run.day),
				run.money_text(), fighter.hp_text(), fighter.blood_text()])
	else:
		lines.append("día %d" % (int(run.day) if run != null else 1))
	lines.append("WASD/flechas mover · Shift correr · T hablar · ESC salir")
	if near_npc >= 0 and not (arena != null and bool(battle.get("active", false))):
		var entry: Dictionary = npc_nodes[near_npc]["entry"]
		lines.append("T: hablar con %s (%s)" % [String(entry.get("name", "PNJ")),
				FP.faction_name(String(entry.get("theme_faction", "")))])
	if dialogue_text != "" and Time.get_ticks_msec() / 1000.0 <= dialogue_until:
		lines.append("")
		lines.append(dialogue_text)
	if not encounter_used:
		var enc: Dictionary = data.get("encounter", {})
		var d := _zone_distance()
		lines.append("avanzada de %s en la arena del borde: %.0f m %s" % [
				FP.faction_name(String(enc.get("theme_faction", "cortocircuito"))),
				maxf(0.0, d), "· ¡ENTRA!" if d <= float(enc.get("radius_m", 2.8))
				else ""])
	if status != "":
		lines.append("")
		lines.append(status)
	return "\n".join(lines)


func _refresh_hud() -> void:
	if hud != null:
		hud.text = hud_text()


# --- Encuentro ----------------------------------------------------------------

func _zone_position() -> Vector3:
	var enc: Dictionary = data.get("encounter", {})
	var zone: Array = enc.get("zone", [14.0, 14.0])
	return Vector3(float(zone[0]), 0.0, float(zone[1]))


func _zone_distance() -> float:
	if p1_body == null:
		return -1.0
	var zone := _zone_position()
	return Vector2(zone.x - p1_body.global_position.x,
			zone.z - p1_body.global_position.z).length()


## Ficha del encuentro: el mismo `Travel.destination` + `Travel.squad_for` que
## usa el viaje del campamento. La escuadra sale del árbitro por facción/rol.
func encounter_spec() -> Dictionary:
	var enc: Dictionary = data.get("encounter", {})
	var town_id := String(enc.get("town_id", "scout_post"))
	var dest: Dictionary = TRAVEL.destination(run, town_id)
	if dest.is_empty():
		var theme := String(enc.get("theme_faction", "cortocircuito"))
		dest = {
			"id": town_id,
			"name": String(enc.get("name", "La Chagra")),
			"region": "amazonia",
			"theme_faction": theme,
			"faction_name": FP.faction_name(theme),
			"measured_faction": TRAVEL.measured_faction(theme),
			"population": 40,
			"aggression": 55,
			"loot_tier": "mid",
			"km": 0.0,
		}
	var squad: Dictionary = TRAVEL.squad_for(run, dest)
	if squad.is_empty():
		squad = {"ok": false, "faction": "berserkers", "theme": "",
				"role": "default", "size": 1, "error": "sin escuadra"}
	var setup := {
		"kind": "pelea",
		"town": town_id,
		"name": String(dest.get("name", "")),
		"region": String(dest.get("region", "")),
		"theme_faction": String(dest.get("theme_faction", "")),
		"faction_name": String(dest.get("faction_name", "")),
		"measured_faction": String(dest.get("measured_faction", "")),
		"loot_tier": String(dest.get("loot_tier", "low")),
		"squad": squad,
		"seed": int(run.seed) + 131,
		"source": "plaza",
		"label": String(enc.get("label", "avanzada")),
	}
	return {"destination": dest, "squad": squad, "setup": setup}


## Dispara el encuentro UNA vez por visita (no se rearma). Devuelve `{}` si ya
## se disparó. Con `battle_enabled = false` solo deja el estado y el pending.
func _trigger_encounter() -> Dictionary:
	if not encounter_armed or encounter_used:
		return {}
	encounter_armed = false
	encounter_used = true
	encounter_triggers += 1
	var spec := encounter_spec()
	encounter_setup = spec.get("setup", {})
	if run != null:
		run.pending_encounter = encounter_setup
		run.log("plaza: %s entra al descampado" % String(
				encounter_setup.get("faction_name", "una escuadra")))
	status = "ENCUENTRO: %s (%s)" % [
			String(encounter_setup.get("faction_name", "?")),
			String(encounter_setup.get("label", ""))]
	encounter_started.emit(encounter_setup)
	_refresh_hud()
	if battle_enabled:
		start_battle()
	return encounter_setup


## Monta la arena con la escuadra del encuentro. Es el mismo `RunLoop.battle_setup`
## que usa el campamento, así que la facción, el rol, la semilla, el arma y el
## tier de botín vienen del mismo sitio.
func start_battle() -> Dictionary:
	if run == null or bool(run.over):
		return {"ok": false, "error": "partida terminada"}
	if arena != null:
		return {"ok": false, "error": "ya hay una pelea"}
	var setup: Dictionary = LOOP.battle_setup(run)
	if not bool(setup.get("ok", false)):
		return setup
	var packed: PackedScene = load(ARENA_SCENE)
	if packed == null:
		return {"ok": false, "error": "arena no encontrada"}
	arena = packed.instantiate()
	arena.enemy_faction = String(setup.get("enemy_faction", ""))
	arena.enemy_role = String(setup.get("enemy_role", "default"))
	arena.enemy_seed = int(setup.get("enemy_seed", 0))
	arena.enemy_preset = ""
	add_child(arena)

	var gear: Dictionary = (setup.get("p1", {}) as Dictionary).get("gear", {})
	var combat: Dictionary = (setup.get("p1", {}) as Dictionary).get(
			"combat", {})
	arena.f1.load_state(gear)
	arena.f1.load_combat(combat)
	var carried: Dictionary = (setup.get("p1", {}) as Dictionary).get(
			"skills", {})
	if carried.is_empty():
		var preset := String((setup.get("p1", {}) as Dictionary).get("preset", ""))
		if preset != "":
			carried = F.preset_values(preset, F.load_presets())
	arena.f1.skills = carried.duplicate(true)
	arena.f1.faction_id = String((setup.get("p1", {}) as Dictionary).get(
			"faction", ""))
	if arena.f1.faction_id != "":
		arena.f1.set_faction(arena.f1.faction_id, false)
	arena.f1.label = String((setup.get("p1", {}) as Dictionary).get(
			"name", "P1"))
	if run.roster.size() > 0:
		run.roster[0]["fighter"] = arena.f1
	arena.tl = null
	arena.feint_timer = 0.0
	arena.hit_stop = 0.0
	arena.reset_combat_stats()
	if arena.p1 != null:
		arena.p1.ap.play("idle")

	var enemy_preset := String(setup.get("enemy_preset", ""))
	var enemy_theme := String(setup.get("enemy_faction", ""))
	for i in arena.enemy_units.size():
		var unit: Dictionary = arena.enemy_units[i]
		var pieces: Array = []
		for piece_id in F.DEFAULT_ARMOR_SET:
			pieces.append({"id": String(piece_id),
					"quality": float(setup.get("enemy_quality", 30.0))})
		unit.fighter.equip_set(pieces)
		if enemy_theme != "":
			unit.fighter.set_faction(enemy_theme, false)
		if enemy_preset != "":
			unit.fighter.skills = F.preset_values(enemy_preset,
					F.load_presets())
		var weapon_id := _faction_weapon(enemy_theme, i)
		if weapon_id != "":
			unit.fighter.equip_weapon(weapon_id)
	var wanted := clampi(int(setup.get("enemies", arena.enemy_units.size())), 1,
			arena.enemy_units.size())
	while arena.enemy_units.size() > wanted:
		var popped: Dictionary = arena.enemy_units.pop_back()
		if popped.get("visual") != null and is_instance_valid(popped.visual.root):
			popped.visual.root.queue_free()
	arena.target_index = 0
	arena._sync_target()
	arena._layout_squad()

	var tier := String(setup.get("loot_tier", ""))
	if tier in ["low", "mid", "high"]:
		arena.loot_tier = tier
		arena.loot_tier_source = "plaza:" + String(setup.get("label", ""))
	if enemy_theme != "":
		arena.talk_text_faction = enemy_theme
	var measured := String(setup.get("enemy_measured", ""))
	if measured != "":
		arena.talk_faction = measured

	battle = {"setup": setup, "active": true, "start_day": int(run.day)}
	world_root.visible = false
	hud_layer.visible = false
	status = "pelea: " + String(setup.get("label", ""))
	return {"ok": true, "setup": setup}


func _check_battle() -> void:
	if arena == null or arena.f1 == null:
		return
	if arena.f1.is_dead() or arena.f1.is_ko():
		_finish_encounter("derrota")
		return
	if arena.alive_enemies() == 0:
		_finish_encounter("victoria")


## Cierra la pelea con `RunLoop.finish_battle`: el botín pasa al baúl, las
## heridas viven en el `Fighter` y la partida sube de día. Vuelve a la plaza.
func _finish_encounter(outcome: String) -> Dictionary:
	if run == null:
		return {}
	battle["active"] = false
	if arena != null and arena.f1 != null and run.roster.size() > 0:
		run.roster[0]["fighter"] = arena.f1
	var stats: Dictionary = {}
	if arena != null:
		stats = (arena.combat_stats as Dictionary).duplicate(true)
	var res: Dictionary = LOOP.finish_battle(run, outcome, stats)
	if arena != null:
		arena.queue_free()
		arena = null
	battle = {}
	world_root.visible = true
	if hud_layer != null:
		hud_layer.visible = true
	if cam != null:
		cam.make_current()
	var loot: Dictionary = res.get("loot", {})
	var wounds: Dictionary = res.get("wounds", {})
	status = "%s · día %d · bolsa $%d · botín %d · heridas %d parte(s)" % [
			String(res.get("outcome", outcome)).capitalize(), int(run.day),
			int(res.get("purse", 0)), (loot as Dictionary).size(),
			int((wounds as Dictionary).get("parts_damaged", 0))]
	if bool(run.over):
		status = "FIN DE PARTIDA · " + String(run.end_reason)
	battle_finished.emit(res)
	_refresh_hud()
	return res


# --- Entrada -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := int((event as InputEventKey).keycode)
	if key == 0:
		key = int((event as InputEventKey).physical_keycode)
	if key == KEY_ESCAPE:
		get_tree().quit()
	elif key == KEY_T and not (arena != null and bool(battle.get("active", false))):
		var index := nearest_npc()
		if index >= 0:
			greet_npc(index)


# --- utilidades ---------------------------------------------------------------

func _faction_weapon(theme: String, index: int) -> String:
	if theme == "":
		return ""
	var profile: Dictionary = FP.profile(theme)
	if profile.is_empty():
		return ""
	var classes: Dictionary = {}
	for label in (profile.get("gear", {}) as Dictionary).get("weapons", []):
		var category := FP.weapon_class(String(label))
		if category != "":
			classes[category] = true
	if classes.is_empty():
		return ""
	var categories: Array = classes.keys()
	categories.sort()
	var category := String(categories[_hash(theme) % categories.size()])
	var pool: Array = []
	for record in F.data()["weapons"]:
		if record is Dictionary and String(record.get("category", "")) == category \
				and float(record.get("value", 0)) > 0.0:
			pool.append(String(record.get("id", "")))
	if pool.is_empty():
		return ""
	pool.sort()
	return String(pool[(index + _hash(theme)) % pool.size()])


func _hash(text: String) -> int:
	var value := 2166136261
	for byte in text.to_utf8_buffer():
		value = (value ^ int(byte)) & 0xFFFFFFFF
		value = (value * 16777619) & 0xFFFFFFFF
	return value


func _color_from_hex(hex: String) -> Color:
	if hex.begins_with("#"):
		hex = hex.substr(1)
	if hex.length() >= 6:
		return Color.html(hex)
	return Color(0.77, 0.33, 0.23)


# --- ganchos para tests -------------------------------------------------------

## Fija una dirección de movimiento sin teclado (tests headless).
func set_test_move(direction: Vector2) -> void:
	_test_move = direction
	_use_test_move = true


func clear_test_move() -> void:
	_test_move = Vector2.ZERO
	_use_test_move = false
