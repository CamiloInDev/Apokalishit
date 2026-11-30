extends SceneTree
## Test headless de la ARMADURA VISIBLE (carril CF, `game/scripts/armor_visual.gd`).
##
##   godot --headless --path game -s scripts/test_armor_visual.gd
##
## Comprueba lo que el jugador VE puesto, sin abrir ventana:
##   1. CATALOGO: `armor_meshes.json` completo (5 slots, 3 tiers, 3 cuerpos, 4
##      conjuntos) y el mapeo `armors.json` -> slot + tier + malla: clase, nivel
##      0-100, ropa de tela por faccion y suelo de los pies.
##   2. CUERPO: se oculta `M0_Body` del `.glb` (trae armadura modelada) y se monta
##      `body_<complexion>`; las tres complexiones miden lo que dicen y la raza
##      elige (shek robusto / colmena delgado / humano medio).
##   3. MONTAJE: el peto queda en `ArmorSlot_body` colgado del `Skeleton3D`, con
##      el skin apuntando al esqueleto y el AABB del catalogo.
##   4. SLOTS: sin armadura no se añade nada; cambiar de armadura deja UN nodo por
##      slot; 200 `refresh()` no instancian nada.
##   5. CONJUNTO: las 5 piezas de la demo -> 6 mallas (5 + cuerpo) sin duplicados.
##   6. AMPUTACION: una pieza que solo pesa el miembro cortado no se ve; las
##      mixtas se quedan para que el skin colapse el lado cortado; la protesis
##      devuelve la pieza.
##   7. DETACH: quita todo y devuelve el maniqui a su aspecto base.
##   8. ESCUADRA: la arena monta la armadura de P1 y de CADA miembro y la refresca
##      en el tick sin duplicar nodos.
##
## Sale con codigo != 0 si algo falla (lo usa `re game -Test`).

const AVIS := preload("res://scripts/armor_visual.gd")
const F := preload("res://scripts/fighter.gd")
const LIMB := preload("res://scripts/limb_visual.gd")
const WVIS := preload("res://scripts/weapon_visual.gd")
const MODEL := "res://assets/models/m0_mannequin.glb"
const MESHES_JSON := "res://data/armor_meshes.json"
const ARMORS_JSON := "res://data/armors.json"
const WEAPONS_JSON := "res://data/weapon_meshes.json"

## Tolerancia del largo del arma medido en el mundo (m).
const WEAPON_TOL := 0.02
## Suelo: ningun vertice del arma por debajo de esto en reposo (m).
const FLOOR_LIMIT := -0.02

## Set de la demo: las 5 piezas de `Fighter.DEFAULT_ARMOR_SET` con calidad 70
## (las mismas de la arena).
const DEMO_QUALITY := 70.0

var failures := 0
var checks := 0
var model_root: Node3D
var sk: Skeleton3D
var skel_path := ""


func _initialize() -> void:
	_run()


func _run() -> void:
	print("== armadura visible (carril CF) ==")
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
	await process_frame

	_test_catalog()
	_test_mapping()
	await _test_body()
	await _test_mount()
	await _test_empty_slot()
	await _test_swap()
	await _test_full_set()
	await _test_amputation()
	await _test_detach()
	await _test_weapon_with_body()
	await _test_arena()
	_end()


func _end() -> void:
	if failures == 0:
		print("\n== ARMADURA VISIBLE OK == (%d checks)" % checks)
	else:
		print("\n== FALLOS ARMADURA VISIBLE: %d de %d ==" % [failures, checks])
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
	if String(n.name) == nm:
		return n
	for c in n.get_children():
		var hit := _find(c, nm)
		if hit != null:
			return hit
	return null


## `MeshInstance3D` de un nodo por nombre (recursivo).
func _find_mesh(n: Node, nm: String) -> MeshInstance3D:
	var hit := _find(n, nm)
	return hit as MeshInstance3D


## Primer `MeshInstance3D` que cuelga de un nodo (recursivo).
func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	if n == null:
		return null
	for c in n.get_children():
		var hit := _first_mesh(c)
		if hit != null:
			return hit
	return null


func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var data = JSON.parse_string(f.get_as_text())
	return data if data is Dictionary else {}


func _fighter(p_label := "T") -> Variant:
	return F.new(p_label, "katana", "", {}, F.PROVISIONAL_MAX_HP, 1)


## Luchador con el set de la demo (5 piezas reales, calidad 70).
func _demo_fighter(p_label := "T") -> Variant:
	var f = _fighter(p_label)
	var ids := []
	for id in F.DEFAULT_ARMOR_SET:
		ids.append({"id": String(id), "quality": DEMO_QUALITY})
	f.equip_set(ids)
	return f


func _armor_rec(armor_id: String) -> Dictionary:
	for a in _json(ARMORS_JSON).get("armors", []):
		if String(a.get("id", "")) == armor_id:
			return a
	return {}


# --- 1. catalogo -------------------------------------------------------------
func _test_catalog() -> void:
	print("\n-- 1. catalogo de mallas (armor_meshes.json) --")
	var doc := _json(MESHES_JSON)
	_check("carga armor_meshes.json", not doc.is_empty())
	_check("version 1", int(doc.get("meta", {}).get("version", 0)) == 1)
	_check("5 slots en meta", (doc.get("meta", {}).get("slots", []) as Array).size() == 5)
	_check("37 piezas en el catalogo (%d)" % AVIS.pieces().size(),
			AVIS.pieces().size() == 37)
	var pieces_ok := true
	var by_slot := {}
	for slot in AVIS.SLOTS:
		var armor := AVIS.armor_meshes(slot)
		by_slot[slot] = armor.size()
		if armor.size() < 1:
			pieces_ok = false
		for p in armor:
			if AVIS.scene_for(String(p.get("id", ""))) == null:
				pieces_ok = false
	_check("cada slot con mallas de armadura cargables %s" % str(by_slot),
			pieces_ok)
	var four_ok := true
	for slot in ["head", "body", "legs", "feet"]:
		if int(by_slot.get(slot, 0)) != 3:
			four_ok = false
	_check("head/body/legs/feet con 3 calidades cada uno", four_ok)
	_check("shirt solo necesita 1 (el resto es ropa de faccion)",
			by_slot.get("shirt", 0) == 1)
	var tiers_ok := true
	for slot in ["head", "body", "legs", "feet"]:
		var tiers := []
		for p in AVIS.armor_meshes(slot):
			tiers.append(int(p.get("tier", -1)))
		if tiers != [0, 1, 2]:
			tiers_ok = false
	_check("head/body/legs/feet con tiers 0,1,2", tiers_ok)
	_check("3 cuerpos en el catalogo", AVIS.bodies().size() == 3)
	_check("4 conjuntos completos", AVIS.sets().size() == 4)
	var bodies_ok := true
	for c in AVIS.COMPLEXIONS:
		if AVIS.body_scene(String(c)) == null:
			bodies_ok = false
	_check("los 3 cuerpos cargan (delgado/medio/robusto)", bodies_ok)
	_check("cada pieza de armadura <= 500 tris",
			_armor_tris_ok())


func _armor_tris_ok() -> bool:
	for p in AVIS.armor_meshes("body") + AVIS.armor_meshes("legs") \
			+ AVIS.armor_meshes("head") + AVIS.armor_meshes("feet"):
		if int(p.get("tris", 0)) > 500:
			return false
	return true


# --- 2. mapeo armors.json -> slot + tier + malla ------------------------------
func _test_mapping() -> void:
	print("\n-- 2. mapeo armors.json -> slot + tier + malla --")
	# clase -> tier
	var cloth := {"armour_class": "cloth", "material_type": "cloth", "slot": "body"}
	var light := {"armour_class": "light", "material_type": "leather", "slot": "body"}
	var medium := {"armour_class": "medium", "material_type": "plate", "slot": "body"}
	var heavy := {"armour_class": "heavy", "material_type": "plate", "slot": "body"}
	_check("cloth -> tier 0", AVIS.tier_for(cloth) == 0)
	_check("light -> tier 0", AVIS.tier_for(light) == 0)
	_check("medium -> tier 1", AVIS.tier_for(medium) == 1)
	_check("heavy -> tier 2", AVIS.tier_for(heavy) == 2)
	_check("nivel 90 sube un tier (medium -> 2)",
			AVIS.tier_for({"armour_class": "medium", "level": 90}) == 2)
	_check("nivel 5 baja un tier (medium -> 0)",
			AVIS.tier_for({"armour_class": "medium", "level": 5}) == 0)
	_check("sin clase cae al material (plate -> 2)",
			AVIS.tier_for({"material_type": "plate"}) == 2)
	_check("pieza vacia -> tier 0", AVIS.tier_for({}) == 0)
	# pies: la bota de cuero NO es sandalia
	_check("bota de cuero (light) -> botas, no sandalias",
			AVIS.mesh_id_for_slot("feet", _armor_rec("drifter_s_boots")) == "botas")
	_check("sandalia de tela -> sandalias",
			AVIS.mesh_id_for_slot("feet", _armor_rec("wooden_sandals")) == "sandalias")
	_check("bota de placas (heavy) -> botas_placa",
			AVIS.mesh_id_for_slot("feet", _armor_rec("samurai_boots")) == "botas_placa")
	# las 5 piezas de la demo, con su instancia y calidad 70
	var f = _demo_fighter("Map")
	var want := {
		"head": "casco_placas",
		"body": "peto_placas",
		"legs": "quijotes_cuero",
		"feet": "botas",
		"shirt": "jubon_acolchado",
	}
	for slot in want:
		var got := AVIS.mesh_id_for_slot(slot, f.armor_by_slot.get(slot, {}), "")
		_check("%s (%s) -> %s" % [slot, F.piece_label(f.armor_by_slot.get(slot, {})),
				want[slot]], got == want[slot])
	# ropa de tela: la faccion elige la paleta
	var llano := {"armour_class": "cloth", "material_type": "cloth", "slot": "body"}
	_check("tela del cuerpo de la Guardia -> poncho_llano",
			AVIS.mesh_id_for_slot("body", llano, "guardia_del_llano") == "poncho_llano")
	_check("tela de los Velados -> poncho_velados",
			AVIS.mesh_id_for_slot("body", llano, "procesion_del_clavo")
			== "poncho_velados")
	_check("tela sin faccion -> una ropa base (no vacia)",
			AVIS.mesh_id_for_slot("body", llano, "") != "")
	_check("camisa de tela -> camisa_<faccion>",
			AVIS.mesh_id_for_slot("shirt", {"armour_class": "cloth",
			"material_type": "cloth", "slot": "shirt"}, "cortocircuito")
			== "camisa_toxicos")
	# capas: la acolchada es 1,5 cm mas gruesa por delante y por detras que el
	# peto, asi que debajo de una armadura de torso se lleva la camisa de tela
	var jubon_aabb: Array = AVIS.piece("jubon_acolchado").get("aabb", {}).get("min", [])
	var peto_aabb: Array = AVIS.piece("peto_placas").get("aabb", {}).get("min", [])
	_check("medido: el jubon es mas profundo que el peto (%.3f vs %.3f)" % [
			float(jubon_aabb[2]), float(peto_aabb[2])],
			float(jubon_aabb[2]) < float(peto_aabb[2]))
	var chain := _armor_rec("chain_shirt")
	_check("acolchada sin armadura de torso -> jubon_acolchado",
			AVIS.mesh_id_for_slot("shirt", chain, "") == "jubon_acolchado")
	_check("acolchada CON armadura de torso -> camisa de tela (no se atraviesa)",
			AVIS.mesh_id_for_slot("shirt", chain, "guardia_del_llano", true)
			== "camisa_llano")
	_check("slot desconocido -> sin malla",
			AVIS.mesh_id_for_slot("cola", medium, "") == "")
	_check("pieza vacia -> sin malla", AVIS.mesh_id_for_slot("body", {}, "") == "")


# --- 3. cuerpo base ----------------------------------------------------------
func _test_body() -> void:
	print("\n-- 3. cuerpo base: se oculta el `M0_Body` con armadura modelada --")
	var f = _fighter("Cuerpo")
	var av = AVIS.new()
	_check("attach con el luchador vacio", av.attach(f, model_root, skel_path))
	var builtin := _find_mesh(model_root, "M0_Body")
	_check("`M0_Body` del .glb queda OCULTO", builtin != null and not builtin.visible)
	_check("hay cuerpo base montado (Body_medio)", av.has_body() \
			and String(av.body_node.name) == "Body_medio")
	_check("complexion por defecto = medio", av.complexion == "medio")
	_check("el cuerpo cuelga del esqueleto del maniqui",
			av.body_node.get_parent() == sk)
	_check("su skin apunta al esqueleto del maniqui",
			av.body_node.get_node_or_null(av.body_node.skeleton) == sk)
	_check("el cuerpo medio mide 1.784 m",
			absf(av.body_node.get_aabb().size.y - 1.784) <= 0.01)
	# las tres complexiones cambian el grosor, no la altura
	var widths := {}
	for c in AVIS.COMPLEXIONS:
		var avc = AVIS.new()
		avc.attach(_fighter("C"), model_root, skel_path, String(c))
		widths[String(c)] = avc.body_node.get_aabb().size.x
		_check("complexion %s montada (%.3f m de ancho)" % [c, widths[String(c)]],
				avc.complexion == String(c) and avc.has_body())
		avc.detach()
	_check("delgado < medio < robusto en ancho",
			float(widths["delgado"]) < float(widths["medio"]) \
			and float(widths["medio"]) < float(widths["robusto"]))
	_check("la altura no cambia con la complexion (1.784 m en las tres)",
			absf(av.body_node.get_aabb().size.y - 1.784) <= 0.01)
	# raza -> complexion
	var shek = _fighter("S")
	shek.set_race("shek")
	_check("shek -> robusto", AVIS.complexion_for(shek) == "robusto")
	var hive = _fighter("H")
	hive.set_race("hive")
	_check("colmena -> delgado", AVIS.complexion_for(hive) == "delgado")
	_check("humano -> medio", AVIS.complexion_for(_fighter("U")) == "medio")
	_check("nulo -> medio", AVIS.complexion_for(null) == "medio")
	av.detach()
	_check("detach vuelve a enseñar `M0_Body`", builtin.visible)


# --- 4. montaje del peto ------------------------------------------------------
func _test_mount() -> void:
	print("\n-- 4. montaje: el peto en el torso --")
	var f = _fighter("Peto")
	f.equip_set([{"id": "armoured_rags", "quality": DEMO_QUALITY}])
	var av = AVIS.new()
	av.attach(f, model_root, skel_path)
	_check("una pieza montada", av.piece_count() == 1)
	_check("slot body = peto_placas",
			String(av.equipped_mesh_ids().get("body", "")) == "peto_placas")
	var holder := av.slot_node("body")
	var mesh := av.slot_mesh("body")
	_check("hay nodo ArmorSlot_body colgado del esqueleto",
			holder != null and holder.get_parent() == sk \
			and String(holder.name) == "ArmorSlot_body")
	_check("un solo hijo: la malla Armor_peto_placas",
			holder.get_child_count() == 1 and mesh != null \
			and String(mesh.name) == "Armor_peto_placas")
	_check("el skin de la pieza apunta al esqueleto del maniqui",
			mesh.get_node_or_null(mesh.skeleton) == sk)
	_check("sin slots de mas", av.slot_node("head") == null \
			and av.slot_node("legs") == null and av.slot_node("shirt") == null \
			and av.slot_node("feet") == null)
	var rec := AVIS.piece("peto_placas")
	var declared: Array = rec.get("aabb", {}).get("min", [0, 0, 0])
	var want_y := float(declared[1])
	_check("el AABB cae en el torso (y desde %.3f, declarado %.3f)" % [
			mesh.get_aabb().position.y, want_y],
			absf(mesh.get_aabb().position.y - want_y) <= 0.01)
	_check("el peto empieza por encima de la cintura",
			mesh.get_aabb().position.y >= 1.05)
	_check("deriva de bind <= 2 mm", _deriva_bind(mesh, sk) <= 0.002)
	_check("la malla sigue los huesos del torso (spine/chest)",
			(bones_used("peto_placas") as Array).has("spine") \
			and (bones_used("peto_placas") as Array).has("chest"))
	av.detach()


func bones_used(mesh_id: String) -> Array:
	return AVIS.piece(mesh_id).get("bones_used", [])


## Mayor desviacion entre los binds del skin y los rests del esqueleto (m).
func _deriva_bind(mi: MeshInstance3D, skel: Skeleton3D) -> float:
	if mi == null or mi.skin == null:
		return 99.0
	var peor := 0.0
	for i in mi.skin.get_bind_count():
		var nombre := String(mi.skin.get_bind_name(i))
		var bone := skel.find_bone(nombre)
		if bone < 0:
			continue
		var rest := skel.get_bone_global_rest(bone)
		var bind := mi.skin.get_bind_pose(i).affine_inverse()
		peor = max(peor, (rest.origin - bind.origin).length())
		peor = max(peor, rest.basis.get_rotation_quaternion().angle_to(
				bind.basis.get_rotation_quaternion()))
	return peor


# --- 5. slot vacio y cambio de armadura --------------------------------------
func _test_empty_slot() -> void:
	print("\n-- 5. sin armadura en un slot no se añade nada --")
	var f = _fighter("Vacio")
	var av = AVIS.new()
	av.attach(f, model_root, skel_path)
	_check("sin armadura -> 0 piezas", av.piece_count() == 0)
	_check("sin armadura -> 0 nodos de slot", av.slots.is_empty())
	_check("sin armadura -> el cuerpo base SI esta (desnudo)",
			av.has_body() and not (_find_mesh(model_root, "M0_Body") as Node3D).visible)
	var before := _children_of(sk)
	_check("refresh sin cambios devuelve false", not av.refresh(f))
	_check("refresh sin cambios no toca el arbol",
			_children_of(sk) == before)
	# equipar la primera pieza: aparece
	f.equip_set([{"id": "armoured_rags", "quality": DEMO_QUALITY}])
	_check("equipar el peto reconstruye (true)", av.refresh(f))
	_check("ahora hay 1 pieza", av.piece_count() == 1)
	_check("y 1 nodo de slot", av.slots.size() == 1)
	# quitar la armadura: desaparece
	f.equip_set([])
	_check("quitar la armadura reconstruye (true)", av.refresh(f))
	_check("vuelve a 0 piezas y 0 nodos", av.piece_count() == 0 \
			and av.slots.is_empty())
	av.detach()


# --- 6. cambio de armadura sin duplicar --------------------------------------
func _test_swap() -> void:
	print("\n-- 6. cambio de armadura: un solo nodo por slot --")
	var f = _fighter("Cambio")
	f.equip_set([{"id": "armoured_rags", "quality": DEMO_QUALITY}])
	var av = AVIS.new()
	av.attach(f, model_root, skel_path)
	var before: int = av.built
	# misma clase, grado alto: sube de tier (peto -> placas_soldadas)
	f.equip_set([{"id": "armoured_rags", "quality": 95.0}])
	_check("el cambio reconstruye (true)", av.refresh(f))
	_check("la malla nueva es placas_soldadas",
			String(av.equipped_mesh_ids().get("body", "")) == "placas_soldadas")
	_check("una sola instancia nueva", av.built == before + 1)
	_check("un solo nodo ArmorSlot_body", _count_named(sk, "ArmorSlot_body") == 1)
	_check("el nodo viejo se fue (1 hijo)", av.slot_node("body").get_child_count() == 1)
	# el mismo equipo otra vez no reconstruye
	_check("refresh con lo mismo devuelve false", not av.refresh(f))
	# cambiar a tela: poncho de la faccion
	f.set_faction("guardia_del_llano")
	f.equip_set([{"id": "armoured_rags", "quality": 5.0}])
	av.refresh(f)
	_check("grado 5 -> chatarra (chaleco_cuero)",
			String(av.equipped_mesh_ids().get("body", "")) == "chaleco_cuero")
	f.equip_armor_piece({"id": "ropa_del_llano", "slot": "body",
			"armour_class": "cloth", "material_type": "cloth",
			"coverage_groups": {}}, "body")
	av.refresh(f)
	_check("tela del cuerpo -> poncho_llano por faccion",
			String(av.equipped_mesh_ids().get("body", "")) == "poncho_llano")
	_check("sigue habiendo un solo nodo por slot (%d)" % av.slots.size(),
			av.slots.size() == 1 and _count_named(sk, "ArmorSlot_body") == 1)
	av.detach()


# --- 7. conjunto completo y 200 refresh --------------------------------------
func _test_full_set() -> void:
	print("\n-- 7. conjunto completo: 5 slots + cuerpo, sin duplicados --")
	var f = _demo_fighter("Set")
	var av = AVIS.new()
	av.attach(f, model_root, skel_path)
	_check("5 piezas montadas", av.piece_count() == 5)
	_check("5 nodos de slot", av.slots.size() == 5)
	_check("las 5 mallas de la demo %s" % str(av.equipped_mesh_ids()),
			av.equipped_mesh_ids().size() == 5)
	_check("bajo el peto la camisa es de tela, no la acolchada (%s)"
			% String(av.equipped_mesh_ids().get("shirt", "")),
			String(av.equipped_mesh_ids().get("shirt", "")).begins_with("camisa_"))
	var roles := 0
	for slot in AVIS.SLOTS:
		if av.slot_mesh(slot) != null and av.slot_node(slot).get_child_count() == 1:
			roles += 1
	_check("una malla por slot (%d de 5)" % roles, roles == 5)
	_check("6 mallas nuevas (5 piezas + cuerpo)", av.built + av.built_bodies == 6)
	var kids := _children_of(sk)
	var built: int = av.built
	# 200 refresh: nada nuevo
	var grew := false
	for i in 200:
		if av.refresh(f):
			grew = true
	_check("200 refresh no reconstruyen nada", not grew)
	_check("200 refresh no instancian mallas (%d == %d)" % [av.built, built],
			av.built == built)
	_check("el arbol del esqueleto no crece (%d == %d)" % [_children_of(sk), kids],
			_children_of(sk) == kids)
	_check("siguen 5 piezas", av.piece_count() == 5)
	# el conjunto se puede montar en las 3 complexiones
	var all_ok := true
	for c in AVIS.COMPLEXIONS:
		var avc = AVIS.new()
		avc.attach(f, model_root, skel_path, String(c))
		if avc.piece_count() != 5 or not avc.has_body():
			all_ok = false
		avc.detach()
	_check("el conjunto se monta en las 3 complexiones", all_ok)
	av.detach()


# --- 8. amputacion -----------------------------------------------------------
func _test_amputation() -> void:
	print("\n-- 8. amputacion: el lado cortado no se ve --")
	# regla estatica: pieza que solo pesa el miembro cortado
	var bota_izq := {"bones_used": ["shin.L", "foot.L"]}
	var bota_dos := {"bones_used": ["shin.L", "foot.L", "shin.R", "foot.R"]}
	var peto := {"bones_used": ["spine", "chest", "shoulder.L", "shoulder.R"]}
	var f = _demo_fighter("Amputado")
	_check("bota izquierda con la pierna cortada -> se oculta",
			AVIS.piece_on_severed_limb(bota_izq, f) == false)
	f.part_severed["left_leg"] = true
	_check("bota izquierda -> oculta", AVIS.piece_on_severed_limb(bota_izq, f))
	_check("botas de las dos piernas -> se quedan (el skin colapsa una)",
			not AVIS.piece_on_severed_limb(bota_dos, f))
	_check("peto -> se queda", not AVIS.piece_on_severed_limb(peto, f))
	f.part_severed["left_arm"] = true
	_check("brazo cortado no oculta un pantalon", \
			not AVIS.piece_on_severed_limb(bota_dos, f))
	f.prosthetics["left_leg"] = "simple_peg"
	_check("con protesis la pieza vuelve",
			not AVIS.piece_on_severed_limb(bota_izq, f) and f.has_prosthetic("left_leg"))
	f.reset()
	_check("al reiniciar el luchador vuelve a estar entera",
			not AVIS.piece_on_severed_limb(bota_izq, f))
	# en el arbol: con el catalogo actual NINGUNA pieza es de un solo lado (todas
	# las grebas/botas pesan las dos), asi que no se oculta nada: el lado cortado
	# lo colapsa `LimbVisual` (escala ~0 del hueso padre)
	var g = _demo_fighter("Amputado2")
	var av = AVIS.new()
	av.attach(g, model_root, skel_path)
	g.part_severed["left_leg"] = true
	_check("refresh con la pierna cortada no duplica ni oculta piezas mixtas",
			not av.refresh(g) and av.piece_count() == 5)
	_check("la regla mira los huesos del CATALOGO (grebas: shin.L y shin.R)",
			(AVIS.piece("grebas_chatarra").get("bones_used", []) as Array).has("shin.L")
			and not AVIS.piece_on_severed_limb(AVIS.piece("grebas_chatarra"), g))
	var limb = LIMB.new()
	limb.apply(sk, "left_leg")
	var bone := sk.find_bone("thigh.L")
	_check("`LimbVisual` colapsa el muslo cortado (escala %.3f)" % \
			sk.get_bone_pose_scale(bone).x,
			sk.get_bone_pose_scale(bone).x <= 0.01)
	limb.clear(sk, "left_leg")
	g.reset()
	av.refresh(g)
	_check("al curar, las botas siguen ahi y el muslo vuelve",
			av.slot_node("feet") != null and sk.get_bone_pose_scale(bone).x > 0.5)
	av.detach()


# --- 9. detach ---------------------------------------------------------------
func _test_detach() -> void:
	print("\n-- 9. detach: el maniqui vuelve a su aspecto base --")
	var f = _demo_fighter("Detach")
	var av = AVIS.new()
	av.attach(f, model_root, skel_path)
	var base := _children_of(sk)
	_check("antes de detach hay armadura", av.piece_count() == 5 and av.has_body())
	av.detach()
	_check("0 piezas y 0 nodos de slot", av.piece_count() == 0 and av.slots.is_empty())
	_check("sin cuerpo base", not av.has_body() and av.body_node == null)
	_check("`M0_Body` visible otra vez", _find_mesh(model_root, "M0_Body").visible)
	_check("ningun ArmorSlot_ huerfano en el esqueleto",
			_count_prefix(sk, "ArmorSlot_") == 0)
	_check("ningun Body_ huerfano en el esqueleto",
			_count_prefix(sk, "Body_") == 0)
	_check("el esqueleto vuelve a su arbol base", _children_of(sk) < base)
	_check("detach libera las referencias", av.fighter == null and av.skeleton == null)
	_check("refresh tras detach no hace nada", not av.refresh(f))


# --- 10. el arma con el cuerpo nuevo ----------------------------------------
## El cambio de cuerpo NO puede tocar el arma: se monta `ArmorVisual` (cuerpo
## propio) + `WeaponVisual` (katana equipada) y se mide el arma EN EL MUNDO.
## Regresion del fallo de la hoja: la "vara" que se veia era la katana de serie
## del `.glb` (`M0_Katana`), que la arena oculta, y el reposo de la empunadura
## (50 grados abajo-adelante, punta a 1,4 cm del suelo). Aqui se comprueba que
## con `body_medio` y `body_robusto` el arma mide lo que dice el catalogo, esta a
## escala 1, hay UNA sola y ningun vertice baja de `FLOOR_LIMIT`.
func _test_weapon_with_body() -> void:
	print("\n-- 10. el arma con el cuerpo nuevo (escala, agarre y suelo) --")
	var rec := {}
	for w in _json(WEAPONS_JSON).get("weapons", []):
		if String(w.get("id", "")) == "katana":
			rec = w
	_check("catalogo: katana declarada", not rec.is_empty())
	var total := float(rec.get("total_length_m", 0.0))
	var grip_y := float((rec.get("grip_offset", [0.0, 0.0, 0.0]) as Array)[1])
	var sin_cuerpo := await _weapon_sample("")
	_check("sin ArmorVisual: katana montada (1 nodo, %.3f m)" % sin_cuerpo.length,
			sin_cuerpo.weapons == 1 and absf(sin_cuerpo.length - total) <= WEAPON_TOL)
	for body in ["medio", "robusto"]:
		var s := await _weapon_sample(String(body))
		_check("%s: UNA sola arma montada (%d)" % [body, s.weapons], s.weapons == 1)
		_check("%s: un solo anclaje WeaponGrip (%d)" % [body, s.grips], s.grips == 1)
		_check("%s: la katana del .glb esta OCULTA (sin vara duplicada)" % body,
				not s.builtin_visible)
		_check("%s: largo del AABB en el mundo %.4f m (catalogo %.3f, +-2 cm)" % [
				body, s.length, total], absf(s.length - total) <= WEAPON_TOL)
		_check("%s: escala global del arma %s" % [body, str(s.scale)],
				(s.scale - Vector3.ONE).length() <= 0.001)
		_check("%s: agarre en la palma %s" % [body, str(s.grip)],
				s.grip.distance_to(Vector3(-0.24, 0.88, 0.0)) <= 0.005)
		_check("%s: hoja a %.3f m del agarre (catalogo %.3f)" % [
				body, s.tip.distance_to(s.grip), total - grip_y],
				absf(s.tip.distance_to(s.grip) - (total - grip_y)) <= 0.03)
		_check("%s: ningun vertice bajo el suelo (y_min %.4f >= %.2f)" % [
				body, s.min_y, FLOOR_LIMIT], s.min_y >= FLOOR_LIMIT)
		_check("%s: el cuerpo no mueve el arma (agarre y punta iguales)" % body,
				s.grip.distance_to(sin_cuerpo.grip) <= 0.0001 \
				and s.tip.distance_to(sin_cuerpo.tip) <= 0.0001)
		_check("%s: el cuerpo no escala el arma (mismo largo %.4f vs %.4f)" % [
				body, s.length, sin_cuerpo.length],
				absf(s.length - sin_cuerpo.length) <= 0.0001)


## Monta el maniqui (opcionalmente con `ArmorVisual` de esa complexion) y la
## katana equipada; devuelve las medidas del arma ya en el mundo.
func _weapon_sample(body: String) -> Dictionary:
	var root := Node3D.new()
	get_root().add_child(root)
	var packed: PackedScene = load(MODEL)
	var model: Node3D = packed.instantiate()
	root.add_child(model)
	var sk := _find_skel(model)
	var skel_path := String(model.get_path_to(sk))
	if body != "":
		var av = AVIS.new()
		av.attach(_demo_fighter("WB"), model, skel_path, body)
	var f = _fighter("W")
	var wv = WVIS.new()
	wv.attach(f, model, skel_path)
	await process_frame
	await process_frame
	var mesh := _first_mesh(wv.weapon_node) as MeshInstance3D
	var out := {"weapons": 0, "builtin_visible": false, "length": 0.0,
			"scale": Vector3.ZERO, "grip": Vector3.ZERO, "tip": Vector3.ZERO,
			"min_y": 0.0, "grips": _count_prefix(model, "WeaponGrip")}
	if mesh != null:
		var aabb := mesh.get_aabb()
		out.length = (mesh.global_transform.basis * Vector3(0.0, aabb.size.y, 0.0)).length()
		out.scale = mesh.global_transform.basis.get_scale()
		out.grip = wv.grip_world()
		out.tip = wv.blade_tip_world()
		out.min_y = _mesh_min_y(mesh)
		out.weapons = _visible_meshes(wv.weapon_node)
		var builtin := _find_mesh(model, "M0_Katana")
		out.builtin_visible = builtin != null and builtin.visible
	root.queue_free()
	await process_frame
	return out


## `MeshInstance3D` visibles colgando de un nodo (la vara montada).
func _visible_meshes(n: Node) -> int:
	if n == null:
		return 0
	var total := 0
	if n is MeshInstance3D and (n as MeshInstance3D).visible:
		total += 1
	for c in n.get_children():
		total += _visible_meshes(c)
	return total


## Vertice mas bajo de una malla rigida en el mundo (el arma no va skineada).
func _mesh_min_y(m: MeshInstance3D) -> float:
	var verts: PackedVector3Array = m.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var low := 1e9
	for v in verts:
		low = minf(low, (m.global_transform * v).y)
	return low


# --- 11. la arena de verdad --------------------------------------------------
func _test_arena() -> void:
	print("\n-- 11. arena: P1 y cada miembro con SU armadura --")
	var scene: PackedScene = load("res://scenes/arena_model.tscn")
	if scene == null:
		_fail("no carga arena_model.tscn")
		return
	var arena = scene.instantiate()
	get_root().add_child(arena)
	arena.set_process(false)   # lo tickea el test
	await process_frame
	arena._process(0.016)
	_check("P1 tiene visual de armadura", arena.p1.has("armor_visual"))
	var av1 = arena.p1.get("armor_visual")
	_check("P1 lleva sus 5 piezas", av1.piece_count() == 5)
	_check("P1 con cuerpo medio (humano)", av1.complexion == "medio")
	_check("P1: `M0_Body` oculto en su modelo",
			not (_find_mesh(arena.p1.model, "M0_Body") as Node3D).visible)
	var all_ok := true
	var bodies_ok := true
	var hidden_ok := true
	for unit in arena.enemy_units:
		var ev = unit.visual.get("armor_visual")
		if ev == null or ev.piece_count() != 5 \
				or ev.equipped_mesh_ids() != av1.equipped_mesh_ids():
			all_ok = false
		if ev == null or not ev.has_body():
			bodies_ok = false
		if (_find_mesh(unit.visual.model, "M0_Body") as Node3D).visible:
			hidden_ok = false
	_check("escuadra: cada miembro con sus 5 piezas", all_ok)
	_check("escuadra: cuerpo base montado en todos", bodies_ok)
	_check("escuadra: `M0_Body` oculto en todos", hidden_ok)
	# equipar otra armadura en medio de la pelea: un nodo por slot
	var antes: int = av1.built
	arena.f1.equip_set([{"id": "ancient_samurai_helmet", "quality": 95.0},
			{"id": "ancient_samurai_armour", "quality": 95.0},
			{"id": "ancient_samurai_legplates", "quality": 95.0},
			{"id": "samurai_boots", "quality": 95.0},
			{"id": "chainmail", "quality": 95.0}])
	arena._process(0.016)
	_check("P1 cambia de conjunto en el tick (!= %s)"
			% str(av1.equipped_mesh_ids().get("body", "")),
			String(av1.equipped_mesh_ids().get("body", "")) == "placas_soldadas")
	_check("P1: una instancia nueva por slot cambiado (%d)" % av1.built,
			av1.built == antes + 4)
	_check("P1: un solo nodo por slot", _count_prefix(arena.p1.skeleton,
			"ArmorSlot_") == 5)
	# amputacion de un miembro de la escuadra: el arma y la armadura siguen la regla
	var target = arena.enemy_units[0]
	target.fighter.part_severed["left_leg"] = true
	arena._process(0.016)
	var ev0 = target.visual.get("armor_visual")
	_check("miembro amputado: la armadura sigue montada (mixta)",
			ev0 != null and ev0.piece_count() == 5)
	target.fighter.reset()
	arena._process(0.016)
	_check("miembro entero otra vez: misma armadura sin duplicar",
			ev0.piece_count() == 5 and _count_prefix(target.visual.skeleton,
			"ArmorSlot_") == 5)
	# el reinicio de ronda no duplica nodos y conserva el equipo
	arena._reset_round()
	arena._process(0.016)
	_check("tras el reinicio: 5 piezas de P1 y 1 cuerpo",
			av1.piece_count() == 5 and av1.has_body())
	_check("tras el reinicio no se duplican nodos",
			_count_prefix(arena.p1.skeleton, "ArmorSlot_") == 5 \
			and _count_prefix(arena.p1.skeleton, "Body_") == 1)
	arena.queue_free()


# --- utilidades --------------------------------------------------------------
func _children_of(n: Node) -> int:
	return n.get_child_count()


func _count_named(n: Node, nm: String) -> int:
	var total := 0
	if String(n.name) == nm:
		total += 1
	for c in n.get_children():
		total += _count_named(c, nm)
	return total


func _count_prefix(n: Node, pre: String) -> int:
	var total := 0
	if String(n.name).begins_with(pre):
		total += 1
	for c in n.get_children():
		total += _count_prefix(c, pre)
	return total
