extends SceneTree
## Test headless del ARMA VISIBLE (carril CA, `game/scripts/weapon_visual.gd`).
##
##   godot --headless --path game -s scripts/test_weapon_visual.gd
##
## Comprueba lo que el jugador VE en la mano, sin abrir ventana:
##   1. TABLA: las 34 armas jugables con malla de `weapons.json` tienen
##      asignacion en `weapon_meshes.json` y su GLB carga; los puÃ±os no tienen
##      malla y un tipo desconocido cae a la de reserva.
##   2. MONTAJE: con la katana equipada hay UN nodo `Weapon_katana` colgando de
##      un `BoneAttachment3D` sobre `hand.R`, con el AABB del GLB correcto, y la
##      KATANA INTEGRADA del maniqui (`M0_Katana`) queda OCULTA.
##   3. EMPUÃ‘ADURA: el punto de agarre cae en la palma (centro del mango de la
##      katana del maniqui), la punta queda a `total_length - grip_offset` del
##      agarre (Â±3 cm) y sale con el giro del JSON (no apunta al cielo); la hoja
##      no cruza el torso en guardia.
##   4. PUÃ‘OS: desarmar deja la mano VACIA (ningun nodo) y `has_weapon = false`;
##      la katana integrada sigue oculta.
##   5. CAMBIO DE ARMA: equipar otra cambia la malla con UN solo nodo (sin
##      duplicados); 200 `refresh()` no instancian nada.
##   6. AMPUTACION: con `right_arm` amputado el arma no se ve; al instalar la
##      protesis vuelve; al reiniciar el luchador, tambien.
##   7. ESCUADRA: la arena monta el arma de CADA `Fighter`, la refresca en el
##      tick y no deja nodos huerfanos al caer la ronda.
##
## Sale con codigo != 0 si algo falla (lo usa `re game -Test`).

const WVIS := preload("res://scripts/weapon_visual.gd")
const F := preload("res://scripts/fighter.gd")
const MODEL := "res://assets/models/m0_mannequin.glb"
const MESHES_JSON := "res://data/weapon_meshes.json"
const WEAPONS_JSON := "res://data/weapons.json"
## Tolerancia del largo de la hoja desde el agarre (m).
const TOL := 0.03
## Punto de agarre medido del maniqui (espacio del modelo, reposo).
const PALM := Vector3(-0.24, 0.88, 0.0)
## Caja del torso (|x|, z, y) para la prueba de "no atraviesa el cuerpo".
const TORSO_X := 0.16
const TORSO_Z := 0.13
const TORSO_Y := Vector2(0.60, 1.55)

var failures := 0
var checks := 0
var model_root: Node3D
var sk: Skeleton3D
var skel_path := ""


func _initialize() -> void:
	_run()


func _run() -> void:
	print("== arma visible (carril CA) ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		_end()
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("falta el Skeleton3D del maniqui")
		_end()
		return
	skel_path = String(model_root.get_path_to(sk))
	# un frame para que el arbol valide los transforms globales del modelo
	await process_frame

	_test_table()
	_test_equipped()
	_test_unarmed()
	_test_swap()
	_test_cheap_refresh()
	_test_amputation()
	_test_all_meshes()
	_test_detach()
	await _test_arena()
	_end()


func _end() -> void:
	if failures == 0:
		print("\n== ARMA VISIBLE OK == (%d checks)" % checks)
	else:
		print("\n== FALLOS ARMA VISIBLE: %d de %d ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _check(label: String, cond: bool) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	_check(label, false)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var hit := _find_skel(c)
		if hit != null:
			return hit
	return null


## Busca un nodo por nombre (recursivo).
func _find(n: Node, nm: String) -> Node:
	if n.name == nm:
		return n
	for c in n.get_children():
		var hit := _find(c, nm)
		if hit != null:
			return hit
	return null


func _fighter(type_id: String, p_label := "T"):
	return F.new(p_label, type_id, "", {}, F.PROVISIONAL_MAX_HP, 1)


func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var data = JSON.parse_string(f.get_as_text())
	return data if data is Dictionary else {}


# --- 1. la tabla -------------------------------------------------------------
func _test_table() -> void:
	print("\n-- 1. tabla de mallas (weapon_meshes.json) --")
	var doc := _json(MESHES_JSON)
	_check("carga weapon_meshes.json (%d armas)" % WVIS.records().size(),
			not doc.is_empty() and WVIS.records().size() == 7)
	_check("version 1", int(doc.get("meta", {}).get("version", 0)) == 1)
	var no_mesh: Array = WVIS.no_mesh()
	_check("fists y fists_robo sin malla (puÃ±os)",
			no_mesh.has("fists") and no_mesh.has("fists_robo"))
	_check("malla de reserva declarada y existente",
			WVIS.record(WVIS.default_mesh()).size() > 0)

	var weapons: Array = _json(WEAPONS_JSON).get("weapons", [])
	_check("catalogo de armas con %d tipos" % weapons.size(), weapons.size() >= 34)
	var playable := 0
	for w in weapons:
		if not (w is Dictionary):
			continue
		var type_id := String(w.get("id", ""))
		var f = _fighter(type_id)
		var want := String(WVIS.assignments().get(type_id, ""))
		var got := WVIS.mesh_id_for(f)
		if no_mesh.has(type_id) or String(w.get("category", "")) == "unarmed":
			playable += 1
			_check("%s (cuerpo a cuerpo) -> puÃ±os" % type_id, got == "")
			continue
		if want == "":
			continue
		playable += 1
		_check("%s -> %s" % [type_id, want], got == want \
				and WVIS.record(got).size() > 0 \
				and WVIS.scene_for(got) != null)
		# la instancia con grada conserva el tipo
		var inst = F.new("G", type_id, "", {}, F.PROVISIONAL_MAX_HP, 1)
		inst.equip_weapon_instance({"id": type_id, "category": w.get("category", ""),
				"instance_id": "%s@x/y" % type_id})
		_check("%s@instancia -> misma malla" % type_id, WVIS.mesh_id_for(inst) == want)
	print("  (tipos con malla o con puÃ±os: %d)" % playable)
	_check("las 34 armas jugables con malla tienen GLB cargable",
			WVIS.assignments().size() == 34)
	_check("un tipo sin asignacion cae a la malla de reserva",
			WVIS.mesh_id_for(_fighter("bull_type")) == WVIS.default_mesh())
	var broken = _fighter("katana")
	broken.weapon = {"instance_id": "wakizashi@ancient/x"}
	_check("id de instancia sin registro -> tipo del id",
			WVIS.type_from_weapon_id("wakizashi@ancient/x") == "wakizashi")
	_check("sin arma (weapon vacio) -> puÃ±os", WVIS.mesh_id_for(_fighter("")) == "")


# --- 2 y 3. montaje y empuÃ±adura --------------------------------------------
func _test_equipped() -> void:
	print("\n-- 2. montaje: katana en la mano y katana integrada oculta --")
	var f = _fighter("katana", "P1")
	var wv = WVIS.new()
	_check("attach devuelve true", wv.attach(f, model_root, skel_path))
	_check("malla montada = katana", wv.current_id == "katana")
	_check("has_weapon", wv.has_weapon)
	_check("una sola instancia (built=1)", wv.built == 1)
	_check("hay nodo Weapon_katana", wv.weapon_node != null \
			and String(wv.weapon_node.name) == "Weapon_katana")
	_check("el nodo cuelga del anclaje de hand.R",
			wv.weapon_node.get_parent() == wv.holder \
			and wv.holder.get_parent() == wv.attachment)
	_check("el anclaje va sobre hand.R y cuelga del esqueleto",
			wv.attachment.bone_name == "hand.R" \
			and wv.attachment.get_parent() == sk)
	_check("un solo hijo en el anclaje (sin duplicados)",
			wv.attachment.get_child_count() == 1)
	var mesh := wv.weapon_node.get_child(0) as MeshInstance3D
	var rec: Dictionary = WVIS.record("katana")
	_check("el GLB es el correcto (AABB %0.3f m)" % mesh.get_aabb().size.y,
			mesh != null and absf(mesh.get_aabb().size.y
			- float(rec.get("total_length_m", 0.0))) <= TOL)

	var builtin := _find(model_root, "M0_Katana") as MeshInstance3D
	_check("la katana integrada del .glb esta OCULTA",
			builtin != null and not builtin.visible)
	var builtin_att := _find(model_root, "hand_R") as Node3D
	_check("y su BoneAttachment3D tambien (no se ve doble arma)",
			builtin_att != null and not builtin_att.visible)

	print("\n-- 3. empuÃ±adura: la hoja sale de la MANO y con el giro del JSON --")
	var grip: Vector3 = wv.grip_world()
	_check("el agarre cae en la palma %s (d=%.4f m)" % [str(PALM),
			grip.distance_to(PALM)], grip.distance_to(PALM) <= 0.005)
	var hand: Vector3 = wv.attachment.global_transform.origin
	_check("la muneca esta donde dice el rig (%.3f m sobre el manojo)"
			% hand.distance_to(Vector3(-0.22, 0.95, 0.0)),
			hand.distance_to(Vector3(-0.22, 0.95, 0.0)) <= 0.005)
	var tip: Vector3 = wv.blade_tip_world()
	var largo := float(rec.get("total_length_m", 0.0)) \
			- float(rec.get("grip_offset", [0, 0, 0])[1])
	_check("punta a %.3f m del agarre (declarado %.3f, Â±3 cm)" % [
			tip.distance_to(grip), largo], absf(tip.distance_to(grip) - largo) <= TOL)
	# direccion: `grip_rotation_deg` del JSON en el espacio del MODELO
	var e: Array = rec.get("grip_rotation_deg", [0, 0, 0])
	var want_dir := (Basis.from_euler(Vector3(deg_to_rad(float(e[0])),
			deg_to_rad(float(e[1])), deg_to_rad(float(e[2]))),
			EULER_ORDER_XYZ) * Vector3(0, 1, 0)).normalized()
	var got_dir := (tip - grip).normalized()
	_check("la punta sale con el giro del JSON %s" % str(want_dir),
			got_dir.dot(want_dir) > 0.9999)
	_check("el giro se consume en el espacio del hueso (no da 180 grados la vuelta)",
			(wv.holder.basis * Vector3(0, 1, 0)).normalized().y > 0.5)
	_check("en guardia la hoja baja y va hacia delante (-Z)",
			got_dir.y < -0.5 and got_dir.z < -0.5)
	var bbox := mesh.get_aabb()
	_check("el origen del GLB es la culata (AABB en Y desde 0)",
			absf(bbox.position.y) <= TOL)
	_check("la hoja no atraviesa el torso en guardia", _clears_torso(grip, tip))
	_check("blade_tip_world no es el origen", tip.length() > 0.5)
	wv.detach()
	_check("detach restaura la katana integrada", builtin.visible)
	_check("detach retira el anclaje", wv.attachment == null)


## True si el segmento agarre -> punta no entra en la caja del torso.
func _clears_torso(from: Vector3, to: Vector3) -> bool:
	for i in 21:
		var p: Vector3 = from.lerp(to, float(i) / 20.0)
		if p.y < TORSO_Y.x or p.y > TORSO_Y.y:
			continue
		if absf(p.x) <= TORSO_X and absf(p.z) <= TORSO_Z:
			return false
	return true


# --- 4. puÃ±os ---------------------------------------------------------------
func _test_unarmed() -> void:
	print("\n-- 4. desarmado: puÃ±os (nada en la mano) --")
	var f = _fighter("katana", "P1")
	var wv = WVIS.new()
	wv.attach(f, model_root, skel_path)
	_check("arma antes de desarmar", wv.has_weapon)
	_check("desarmar devuelve true", f.equip_weapon(""))
	_check("refresh detecta el cambio", wv.refresh(f))
	_check("sin arma -> has_weapon false", not wv.has_weapon)
	_check("sin arma -> ningun nodo de arma", wv.weapon_node == null)
	_check("sin arma -> current_id vacio", wv.current_id == "")
	_check("sin arma -> el anclaje queda vacio (0 hijos)",
			wv.attachment.get_child_count() == 1 \
			and wv.holder.get_child_count() == 0)
	_check("sin arma -> blade_tip_world ZERO",
			wv.blade_tip_world() == Vector3.ZERO)
	_check("sin arma -> la katana integrada SIGUE oculta",
			not (_find(model_root, "M0_Katana") as MeshInstance3D).visible)
	_check("un segundo refresh no reconstruye", not wv.refresh(f))
	_check("no se instancio nada con los puÃ±os", wv.built == 1)
	wv.detach()


# --- 5. cambio de arma y refresh barato -------------------------------------
func _test_swap() -> void:
	print("\n-- 5. cambio de arma: un solo nodo, sin duplicados --")
	var f = _fighter("katana", "P1")
	var wv = WVIS.new()
	wv.attach(f, model_root, skel_path)
	var antes: int = wv.built
	_check("cambia a jitte (maza)", f.equip_weapon("jitte") and wv.refresh(f))
	_check("la malla es la maza", wv.current_id == "maza")
	_check("una instancia nueva (built=%d)" % wv.built, wv.built == antes + 1)
	_check("UN solo nodo en el anclaje", wv.attachment.get_child_count() == 1)
	_check("UN solo nodo de arma", wv.holder.get_child_count() == 1)
	_check("el nodo es Weapon_maza",
			String(wv.weapon_node.name) == "Weapon_maza")
	var rec: Dictionary = WVIS.record("maza")
	var largo := float(rec.get("total_length_m", 0.0)) \
			- float(rec.get("grip_offset", [0, 0, 0])[1])
	_check("la maza mide lo declarado desde el agarre (%.3f m)" % largo,
			absf(wv.blade_tip_world().distance_to(wv.grip_world()) - largo) <= TOL)
	_check("cambia a staff (palo)", f.equip_weapon("staff") and wv.refresh(f))
	_check("la malla es el palo", wv.current_id == "palo")
	_check("sigue habiendo UN solo nodo", wv.holder.get_child_count() == 1)
	_check("el anclaje no acumula armas", wv.attachment.get_child_count() == 1)
	wv.detach()


func _test_cheap_refresh() -> void:
	print("\n-- 6. refresh() barato: 200 llamadas sin nodos nuevos --")
	var f = _fighter("katana", "P1")
	var wv = WVIS.new()
	wv.attach(f, model_root, skel_path)
	var built0: int = wv.built
	var hijos0: int = wv.holder.get_child_count()
	var rebuilt := 0
	for i in 200:
		if wv.refresh(f):
			rebuilt += 1
	_check("200 refresh con la misma arma: 0 reconstrucciones (%d)" % rebuilt,
			rebuilt == 0)
	_check("200 refresh: mismas instancias (%d)" % wv.built, wv.built == built0)
	_check("200 refresh: un solo nodo de arma (%d)" % wv.holder.get_child_count(),
			wv.holder.get_child_count() == hijos0)
	_check("200 refresh: sigue en la mano", wv.has_weapon and wv.current_id == "katana")
	wv.detach()


# --- 7. amputacion y protesis ----------------------------------------------
func _test_amputation() -> void:
	print("\n-- 7. brazo amputado: el arma se suelta; con protesis vuelve --")
	var f = _fighter("katana", "P1")
	var wv = WVIS.new()
	wv.attach(f, model_root, skel_path)
	_check("arma montada antes de amputar", wv.has_weapon and wv.built == 1)
	f.part_severed["right_arm"] = true
	_check("refresh ve la amputacion", wv.refresh(f))
	_check("brazo amputado -> has_weapon false", not wv.has_weapon)
	_check("brazo amputado -> la malla no se ve",
			wv.weapon_node != null and not wv.weapon_node.visible)
	_check("brazo amputado -> no se reinstancia nada (%d)" % wv.built,
			wv.built == 1)
	_check("la logica del Fighter no se toca", f.is_severed("right_arm"))
	var antes: int = wv.built
	var res: Dictionary = f.attach_prosthetic("right_arm", "scrap_right_arm")
	_check("protesis instalada", bool(res.get("ok", false)))
	_check("refresh ve la protesis", wv.refresh(f))
	_check("con protesis -> el arma vuelve a la mano", wv.has_weapon \
			and wv.weapon_node.visible)
	_check("con protesis -> se reusa la misma malla (built=%d)" % wv.built,
			wv.built == antes)
	f.reset()
	_check("reset quita la protesis y la amputacion",
			not f.is_severed("right_arm") and not f.has_prosthetic("right_arm"))
	_check("tras el reset el arma sigue en la mano",
			wv.refresh(f) or wv.has_weapon)
	_check("tras el reset has_weapon", wv.has_weapon)
	wv.detach()


# --- 8. las 7 mallas en la mano --------------------------------------------
func _test_all_meshes() -> void:
	print("\n-- 8. las 7 mallas se montan con su giro y su largo --")
	for id in WVIS.records().keys():
		var rec: Dictionary = WVIS.record(String(id))
		var f = _fighter("katana", "M")
		f.weapon = {"id": String(id), "category": "sword"}
		var wv = WVIS.new()
		var ok: bool = wv.attach(f, model_root, skel_path)
		var largo := float(rec.get("total_length_m", 0.0)) \
				- float(rec.get("grip_offset", [0, 0, 0])[1])
		var medido := wv.blade_tip_world().distance_to(wv.grip_world())
		_check("%s monta (%s, %.3f m desde el agarre)" % [id, wv.current_id, medido],
				ok and wv.current_id == String(id) and wv.has_weapon \
				and absf(medido - largo) <= TOL)
		wv.detach()


# --- 9. soltar --------------------------------------------------------------
func _test_detach() -> void:
	print("\n-- 9. soltar el visual deja el .glb como estaba --")
	var f = _fighter("katana", "P1")
	var wv = WVIS.new()
	wv.attach(f, model_root, skel_path)
	var att_node: Node = wv.attachment
	wv.detach()
	_check("detach quita el anclaje del esqueleto",
			att_node.get_parent() == null)
	_check("detach deja el visual sin esqueleto", wv.skeleton == null)
	_check("detach deja de seguir al luchador", wv.fighter == null)
	_check("detach no deja arma", wv.weapon_node == null and not wv.has_weapon)
	_check("la katana integrada vuelve a verse",
			(_find(model_root, "M0_Katana") as MeshInstance3D).visible)
	_check("su BoneAttachment3D tambien",
			(_find(model_root, "hand_R") as Node3D).visible)
	# equipar sin visual montado no rompe nada
	var wv2 = WVIS.new()
	_check("refresh sin attach devuelve false", not wv2.refresh(f))


# --- 10. la arena de verdad -------------------------------------------------
func _test_arena() -> void:
	print("\n-- 10. arena: cada Fighter con SU arma en la mano --")
	var scene: PackedScene = load("res://scenes/arena_model.tscn")
	if scene == null:
		_fail("no carga arena_model.tscn")
		return
	var arena = scene.instantiate()
	get_root().add_child(arena)
	arena.set_process(false)   # lo tickea el test, como la suite de miembros
	await process_frame
	arena._process(0.016)
	_check("P1 tiene visual de arma", arena.p1.has("weapon_visual"))
	var wv1 = arena.p1.get("weapon_visual")
	_check("P1: malla de su arma (%s)" % wv1.current_id,
			wv1.current_id == WVIS.mesh_id_for(arena.f1))
	_check("P1: el arma se ve", wv1.has_weapon)
	_check("P1: katana integrada oculta en su modelo",
			not (_find(arena.p1.model, "M0_Katana") as MeshInstance3D).visible)
	var all_ok := true
	var hidden_ok := true
	for unit in arena.enemy_units:
		var ev = unit.visual.get("weapon_visual")
		var want := WVIS.mesh_id_for(unit.fighter)
		if ev == null or ev.current_id != want or ev.has_weapon != (want != ""):
			all_ok = false
		if (_find(unit.visual.model, "M0_Katana") as MeshInstance3D).visible:
			hidden_ok = false
	_check("escuadra: cada miembro con la malla de su Fighter", all_ok)
	_check("escuadra: katana integrada oculta en todos", hidden_ok)
	# cambio de arma en medio de la pelea: un solo nodo y sin huerfanos
	var antes: int = wv1.built
	arena.f1.equip_weapon("desert_sabre")
	arena._process(0.016)
	_check("P1 cambia a espada en el tick (%s)" % wv1.current_id,
			wv1.current_id == "espada_recta")
	_check("P1: una instancia nueva (%d)" % wv1.built, wv1.built == antes + 1)
	_check("P1: un solo nodo de arma", wv1.holder.get_child_count() == 1)
	_check("P1: un solo nodo en el anclaje", wv1.attachment.get_child_count() == 1)
	# desarmar a P1 en la arena = puÃ±os
	arena.f1.equip_weapon("")
	arena._process(0.016)
	_check("P1 desarmado: puÃ±os en la arena", not wv1.has_weapon \
			and wv1.holder.get_child_count() == 0)
	# amputacion de un miembro de la escuadra
	var target = arena.enemy_units[0]
	target.fighter.part_severed["right_arm"] = true
	arena._process(0.016)
	var ev0 = target.visual.get("weapon_visual")
	_check("miembro amputado: su arma no se ve", not ev0.has_weapon)
	target.fighter.reset()
	arena._process(0.016)
	_check("miembro entero otra vez: el arma vuelve", ev0.has_weapon)
	# el reinicio de ronda no deja nodos huerfanos y conserva el equipo
	arena.f1.equip_weapon("katana")
	arena._process(0.016)
	arena._reset_round()
	arena._process(0.016)
	var atts := 0
	for n in arena.p1.skeleton.get_children():
		if String(n.name).begins_with("WeaponGrip"):
			atts += 1
	_check("la arena no duplica anclajes en el modelo de P1 (%d)" % atts, atts == 1)
	_check("tras el reinicio de ronda P1 sigue con su arma en la mano",
			wv1.has_weapon and wv1.current_id == "katana")
	arena.queue_free()
	await process_frame

