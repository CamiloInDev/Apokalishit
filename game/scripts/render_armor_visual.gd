extends SceneTree
## Renderiza cuatro conjuntos de la armadura propia para MIRARLOS (carril CF).
##
##   "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
##     --path game -s scripts/render_armor_visual.gd
##
## Abre una ventana (no `--headless`: sin render no hay imagen), monta el maniqui
## con `ArmorVisual` y `WeaponVisual` —el mismo codigo que la arena— y guarda en
## `docs/armaduras-cf/`:
##
##   cf_conjuntos_frente.png       los 4 de frente
##   cf_conjuntos_tres_cuartos.png los 4 en tres cuartos
##   cf_close_<conjunto>.png       primer plano del torso de cada uno
##
## Cada figura lleva la katana EQUIPADA (la de serie del `.glb` queda oculta) y
## el brazo que empuna va en pose de catalogo (`POSE_*`): el reposo de la arena
## deja la punta a 1,4 cm del suelo y en una hoja se lee como una vara clavada.
## Por cada figura se imprime el largo del arma en el mundo y su vertice mas bajo.
##
## Los cuatro son piezas REALES de `armors.json` mapeadas por el visual (no se
## elige la malla a mano): asi la hoja comprueba el mapeo ademas del montaje.
## Complementa a `blender/render_armor_sheet.py` (que pinta el catalogo pieza a
## pieza sobre un cuerpo): esto pinta lo que lleva puesto un `Fighter`.

const AV := preload("res://scripts/armor_visual.gd")
const WV := preload("res://scripts/weapon_visual.gd")
const BP := preload("res://scripts/bone_pose.gd")
const F := preload("res://scripts/fighter.gd")
const MODEL := "res://assets/models/m0_mannequin.glb"
const OUT_DIR := "res://../docs/armaduras-cf/"

## Pose de CATALOGO del brazo que empuna (grados). El reposo de la arena deja la
## katana a 50 grados abajo-adelante con la punta a 1,4 cm del suelo; en una hoja
## eso se lee como una vara clavada. Se levanta el brazo lo justo para que la hoja
## quede a la vista y despegada del cuerpo y del suelo (medido: punta a ~0,66 m,
## minimo de vertices 0,63 m). El resto del rig va en reposo.
const POSE_PITCH := 15.0
const POSE_YAW := -35.0
const POSE_FORE := 20.0

## Figuras montadas: `{label, av, wv, mesh}` (para medir tras el primer frame).
var _built: Array = []


func _initialize() -> void:
	_run()


func _run() -> void:
	# el root no esta "inside tree" durante `_initialize`: sin este frame, los
	# huesos que se posan se revierten al entrar el esqueleto y la camara no
	# puede mirar (ver la trampa del carril CA con `look_at`).
	await process_frame
	get_root().size = Vector2i(1280, 760)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.20, 0.22, 0.25)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.82)
	env.environment.ambient_light_energy = 0.9
	get_root().add_child(env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -35, 0)
	light.light_energy = 1.1
	get_root().add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 140, 0)
	fill.light_energy = 0.35
	get_root().add_child(fill)

	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(16, 0.1, 12)
	ground.mesh = box
	ground.position = Vector3(0, -0.05, 0)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.35, 0.34, 0.32)
	ground.material_override = gm
	get_root().add_child(ground)

	var cam := Camera3D.new()
	cam.fov = 36.0
	get_root().add_child(cam)
	cam.look_at_from_position(Vector3(0.25, 1.45, -6.4), Vector3(0.0, 0.98, 0.0))
	cam.make_current()

	var outfits := _outfits()
	var x := -2.25
	for o in outfits:
		_add(o, Vector3(x, 0, 0))
		x += 1.5

	await process_frame
	await process_frame
	# ahora sí: transforms globales validas (el arma cuelga del BoneAttachment)
	for entry in _built:
		print("%-12s -> %s  cuerpo %s  arma %s (largo %.3f m, y_min %.3f m)" % [
				String(entry.label), str(entry.av.equipped_mesh_ids()),
				entry.av.complexion, entry.wv.current_id,
				_weapon_len(entry.mesh), _weapon_min_y(entry.mesh)])
	await RenderingServer.frame_post_draw
	_save("cf_conjuntos_frente.png")
	cam.fov = 38.0
	cam.look_at_from_position(Vector3(-1.9, 1.62, -6.4), Vector3(0.0, 0.98, 0.0))
	await process_frame
	await RenderingServer.frame_post_draw
	_save("cf_conjuntos_tres_cuartos.png")
	# primer plano del torso de cada conjunto (piezas flotando / clipping)
	cam.fov = 40.0
	var px := -2.25
	for o in outfits:
		cam.look_at_from_position(Vector3(px - 0.55, 1.35, -1.5),
				Vector3(px, 1.22, 0.0))
		await process_frame
		await RenderingServer.frame_post_draw
		_save("cf_close_%s.png" % String(o.label))
		px += 1.5
	quit()


## Los 4 conjuntos de la hoja: piezas de `armors.json` que el visual mapea solo.
func _outfits() -> Array:
	return [
		# tela de la Banda del Sur + chatarra de grado bajo
		{"label": "harapiento", "faction": "arco_quemado", "complexion": "delgado",
			"pieces": [{"id": "armoured_hood", "quality": 5.0},
				{"id": "rag_shirt", "quality": 1.0},
				{"id": "halfpants_ragged", "quality": 1.0},
				{"id": "wooden_sandals", "quality": 1.0},
				{"id": "cloth_shirt", "quality": 1.0}]},
		# el set de la demo de la arena (calidad 70)
		{"label": "aduanero", "faction": "la_contaduria", "complexion": "medio",
			"pieces": [{"id": "armoured_hood", "quality": 70.0},
				{"id": "armoured_rags", "quality": 70.0},
				{"id": "drifter_s_leather_pants", "quality": 70.0},
				{"id": "drifter_s_boots", "quality": 70.0},
				{"id": "chain_shirt", "quality": 70.0}]},
		# placas de grado alto (tier 2) sobre cuerpo robusto
		{"label": "penitente", "faction": "procesion_del_clavo", "complexion": "robusto",
			"pieces": [{"id": "ancient_samurai_helmet", "quality": 95.0},
				{"id": "ancient_samurai_armour", "quality": 95.0},
				{"id": "ancient_samurai_legplates", "quality": 95.0},
				{"id": "samurai_boots", "quality": 95.0},
				{"id": "chainmail", "quality": 95.0}]},
		# poncho de la Guardia del Llano
		{"label": "llanero", "faction": "guardia_del_llano", "complexion": "medio",
			"pieces": [{"id": "armoured_hood", "quality": 70.0},
				{"id": "monk_robe", "quality": 1.0},
				{"id": "monk_pants", "quality": 1.0},
				{"id": "drifter_s_boots", "quality": 70.0},
				{"id": "cloth_shirt", "quality": 1.0}]},
	]


func _add(outfit: Dictionary, pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	get_root().add_child(root)
	var ps: PackedScene = load(MODEL)
	var model: Node3D = ps.instantiate()
	root.add_child(model)
	var sk := _find_skel(model)
	var f = F.new(String(outfit.label), "katana", "", {}, F.PROVISIONAL_MAX_HP, 1)
	f.set_faction(String(outfit.faction))
	f.equip_set(outfit.pieces)
	var av = AV.new()
	av.attach(f, model, String(model.get_path_to(sk)), String(outfit.complexion))
	# la malla del arma EQUIPADA (y la integrada del .glb oculta): lo mismo que
	# hace la arena; sin esto la hoja enseñaria la katana de serie del maniqui
	var wv = WV.new()
	wv.attach(f, model, String(model.get_path_to(sk)))
	# brazo de catalogo (ver POSE_*): la hoja, despegada del cuerpo y del suelo
	BP.set_angles(sk, sk.find_bone("upperarm.R"), deg_to_rad(POSE_PITCH),
			deg_to_rad(POSE_YAW))
	BP.set_angles(sk, sk.find_bone("forearm.R"), deg_to_rad(POSE_FORE))
	var lab := Label3D.new()
	lab.text = String(outfit.label)
	lab.font_size = 64
	lab.pixel_size = 0.0022
	lab.position = Vector3(0, 2.02, 0)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.modulate = Color(0.95, 0.93, 0.88)
	root.add_child(lab)
	_built.append({"label": String(outfit.label), "av": av, "wv": wv,
			"mesh": _first_mesh(wv.weapon_node)})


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


## Largo de la hoja medido EN EL MUNDO (eje del arma del AABB local).
func _weapon_len(m: MeshInstance3D) -> float:
	if m == null:
		return 0.0
	return (m.global_transform.basis * Vector3(0.0, m.get_aabb().size.y, 0.0)).length()


## Vértice mas bajo del arma en el mundo (pose actual).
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
	var dir := ProjectSettings.globalize_path("res://").path_join("../docs/armaduras-cf")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(nm)
	var err := img.save_png(path)
	print("guardado ", path, " (err %d)" % err)
