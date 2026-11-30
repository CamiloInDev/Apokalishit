extends SceneTree
## Test headless de la fabrica de cuerpos, ropa y armaduras (carril CD).
##
##   godot --headless --path game -s scripts/test_armor_meshes.gd
##
## Cruza `game/data/armor_meshes.json` con los GLB de
## `game/assets/models/armor/` y con el rig real del maniqui:
##   - 3 cuerpos con 20 huesos, skin y 1.78 m de alto (AABB de la tabla)
##   - cada pieza: GLB que carga, skin con sus `bones_used`, tris declarados y
##     <= 500, materiales planos (sin textura) y AABB de la tabla
##   - el AABB cae dentro del cuerpo +-10 % y dentro de la banda de su slot
##   - ninguna pieza de `body` choca con una de `legs` (hueco > 0) en las 9
##     parejas de armadura
##   - los conjuntos completos`sets` se montan sobre el cuerpo: las 5 piezas
##     cuelgan del MISMO Skeleton3D y sus bind poses coinciden con los rests
##     (no dan un salto al equiparlas); vale con las 3 complexiones
##   - cada slot tiene >= 3 piezas y la cobertura declara su slot
##
## Sale con codigo != 0 si algo falla (lo usa `re game -Test`).

const MESHES_JSON := "res://data/armor_meshes.json"
const DIR := "res://assets/models/armor/"
const TOL_M := 0.02
const MAX_TRIS := 500

const SLOTS := ["head", "body", "legs", "feet", "shirt"]
const HUESOS := [
	"root", "hips", "spine", "chest", "neck", "head",
	"shoulder.L", "upperarm.L", "forearm.L", "hand.L",
	"shoulder.R", "upperarm.R", "forearm.R", "hand.R",
	"thigh.L", "shin.L", "foot.L",
	"thigh.R", "shin.R", "foot.R",
]
const GRUPOS := ["head", "chest", "stomach", "arms", "legs", "forelegs"]
const SLOT_GRUPO := {
	"head": ["head"], "body": ["chest", "stomach"], "legs": ["legs"],
	"feet": ["forelegs"], "shirt": ["chest", "stomach"],
}
const COMPLEXIONES := ["delgado", "medio", "robusto"]

var failures := 0
var checks := 0
var doc := {}
var piezas := {}          # id -> entrada del JSON
var cuerpo_medio: Node3D = null
var skel_medio: Skeleton3D = null


func _initialize() -> void:
	print("== cuerpos, ropa y armaduras propias ==")
	doc = _leer_json(MESHES_JSON)
	if doc.is_empty():
		_end()
		return
	for p in doc.get("pieces", []):
		if p is Dictionary:
			piezas[String(p.get("id", ""))] = p
	_test_meta()
	_test_cuerpos()
	_test_piezas()
	_test_combinaciones()
	_test_conjuntos()
	_end()


func _end() -> void:
	if cuerpo_medio != null:
		cuerpo_medio.free()
		cuerpo_medio = null
	if failures == 0:
		print("\n== ARMADURAS OK == (%d checks)" % checks)
	else:
		print("\n== FALLOS ARMADURAS: %d de %d ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _leer_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_fail("no se puede abrir " + path)
		return {}
	var data = JSON.parse_string(f.get_as_text())
	if not (data is Dictionary):
		_fail("JSON invalido en " + path)
		return {}
	return data


func _check(label: String, cond: bool) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	checks += 1
	print("  [XX] " + label)
	failures += 1


func _cerca(a: float, b: float, tol := TOL_M) -> bool:
	return abs(a - b) <= tol


# --------------------------------------------------------------------------
# metadatos


func _test_meta() -> void:
	print("\n-- metadatos --")
	var meta = doc.get("meta")
	_check("hay meta", meta is Dictionary)
	if not (meta is Dictionary):
		return
	_check("version 1", int(meta.get("version", 0)) == 1)
	_check("generado por blender/make_armor_factory.py",
			String(meta.get("generated_by", "")) == "blender/make_armor_factory.py")
	_check("unidades en metros", String(meta.get("units", "")) == "metros")
	var conv := String(meta.get("convention", ""))
	_check("convencion: 1 u = 1 m y mira a -Z",
			conv.contains("1 m") and conv.contains("-Z"))
	var slots = meta.get("slots")
	_check("los 5 slots declarados", slots is Array and slots.size() == 5)
	var bandas = meta.get("slot_bands")
	_check("bandas por slot", bandas is Dictionary and bandas.size() == 5)
	for s in SLOTS:
		_check("banda de %s" % s, bandas is Dictionary and bandas.has(s))
	_check("tope de 500 tris", int(meta.get("max_tris", 0)) == MAX_TRIS)
	_check("tolerancia del 10 %%", _cerca(float(meta.get("tolerance", 0.0)), 0.10, 0.001))
	var bb = meta.get("body_aabb")
	_check("AABB del cuerpo declarado",
			bb is Dictionary and bb.get("min") is Array and bb.get("max") is Array)
	if bb is Dictionary and bb.get("min") is Array:
		_check("el cuerpo mide 1.78 m de alto",
				_cerca(float(bb["max"][1]) - float(bb["min"][1]), 1.78, 0.03))
	var cuerpos = doc.get("bodies")
	_check("3 cuerpos", cuerpos is Array and cuerpos.size() == 3)
	if cuerpos is Array:
		var nombres := []
		for c in cuerpos:
			if c is Dictionary:
				nombres.append(String(c.get("complexion", "")))
		_check("complexiones delgado/medio/robusto",
				nombres == COMPLEXIONES)
	var sets = doc.get("sets")
	_check("conjuntos completos (>=3)", sets is Array and sets.size() >= 3)


# --------------------------------------------------------------------------
# cuerpos


func _test_cuerpos() -> void:
	print("\n-- cuerpos --")
	for body in doc.get("bodies", []):
		if not (body is Dictionary):
			continue
		_uno_cuerpo(body)


func _uno_cuerpo(body: Dictionary) -> void:
	var bid := String(body.get("id", "?"))
	var ruta := DIR + String(body.get("file", ""))
	var ps = load(ruta)
	_check("%s: carga el GLB" % bid, ps is PackedScene)
	if not (ps is PackedScene):
		return
	var raiz: Node = (ps as PackedScene).instantiate()
	var skel := _find_skeleton(raiz)
	_check("%s: trae Skeleton3D" % bid, skel != null)
	if skel == null:
		raiz.free()
		return
	_check("%s: 20 huesos (hay %d)" % [bid, skel.get_bone_count()],
			skel.get_bone_count() == 20)
	var faltan := []
	for h in HUESOS:
		if skel.find_bone(h) < 0:
			faltan.append(h)
	_check("%s: huesos del maniqui (faltan %s)" % [bid, str(faltan)],
			faltan.is_empty())
	var mi := _primera_malla(raiz)
	_check("%s: trae malla" % bid, mi != null)
	if mi == null:
		raiz.free()
		return
	_check("%s: skin con los 20 huesos" % bid,
			mi.skin != null and mi.skin.get_bind_count() >= 20)
	var caja := mi.get_aabb()
	var tabla = body.get("aabb", {})
	_check("%s: alto %.3f m (tabla %.3f)" % [bid, caja.size.y,
			float(body.get("height_m", 0.0))],
			_cerca(caja.size.y, float(body.get("height_m", 0.0)), 0.02))
	_check("%s: apoyado en el suelo (y=%.3f)" % [bid, caja.position.y],
			_cerca(caja.position.y, 0.0, 0.02))
	_check("%s: ancho %.3f m" % [bid, caja.size.x],
			caja.size.x > 0.45 and caja.size.x < 0.65)
	var ok_tabla := true
	for k in 3:
		ok_tabla = ok_tabla and _cerca(caja.position[k], float(tabla["min"][k]), 0.02)
		ok_tabla = ok_tabla and _cerca(caja.end[k], float(tabla["max"][k]), 0.02)
	_check("%s: AABB coincide con la tabla" % bid, ok_tabla)
	_check("%s: %d tris (tabla %d)" % [bid, _triangulos(mi.mesh),
			int(body.get("tris", 0))], _triangulos(mi.mesh) == int(body.get("tris", -1)))
	_check("%s: materiales planos" % bid, _sin_textura(mi))

	if body.get("complexion") == "medio":
		cuerpo_medio = (ps as PackedScene).instantiate()
		skel_medio = _find_skeleton(cuerpo_medio)
	raiz.free()


# --------------------------------------------------------------------------
# piezas


func _test_piezas() -> void:
	print("\n-- piezas --")
	var por_slot := {}
	for pid in piezas.keys():
		var p: Dictionary = piezas[pid]
		por_slot[String(p.get("slot", ""))] = int(por_slot.get(String(p.get("slot", "")), 0)) + 1
		_una_pieza(p)
	for s in SLOTS:
		_check("slot %s con >= 3 piezas (%d)" % [s, int(por_slot.get(s, 0))],
				int(por_slot.get(s, 0)) >= 3)


func _una_pieza(p: Dictionary) -> void:
	var pid := String(p.get("id", "?"))
	var ruta := DIR + String(p.get("file", ""))
	var ps = load(ruta)
	_check("%s: carga el GLB" % pid, ps is PackedScene)
	if not (ps is PackedScene):
		return
	var raiz: Node = (ps as PackedScene).instantiate()
	var skel := _find_skeleton(raiz)
	var mi := _primera_malla(raiz)
	_check("%s: malla con skin" % pid, mi != null and mi.skin != null)
	if mi == null or mi.skin == null:
		raiz.free()
		return

	var tris := _triangulos(mi.mesh)
	_check("%s: %d tris (tabla %d, tope %d)" % [pid, tris,
			int(p.get("tris", -1)), MAX_TRIS],
			tris == int(p.get("tris", -1)) and tris > 0 and tris <= MAX_TRIS)
	_check("%s: materiales planos y de paleta" % pid, _sin_textura(mi))

	var caja := mi.get_aabb()
	var tabla: Dictionary = p.get("aabb", {})
	var ok_tabla := true
	for k in 3:
		ok_tabla = ok_tabla and _cerca(caja.position[k], float(tabla["min"][k]), 0.02)
		ok_tabla = ok_tabla and _cerca(caja.end[k], float(tabla["max"][k]), 0.02)
	_check("%s: AABB coincide con la tabla" % pid, ok_tabla)

	var cuerpo: Dictionary = doc.get("meta", {}).get("body_aabb", {})
	_check("%s: AABB dentro del cuerpo +-10 %%" % pid,
			_dentro(caja, cuerpo, 0.10))
	var banda = doc.get("meta", {}).get("slot_bands", {}).get(p.get("slot"), [])
	if banda is Array and banda.size() == 2:
		_check("%s: en la banda de %s (%.3f..%.3f)" % [pid, p.get("slot"),
				caja.position.y, caja.end.y],
				caja.position.y >= float(banda[0]) - 0.011
				and caja.end.y <= float(banda[1]) + 0.011)

	var cubre = p.get("covers", [])
	var cubre_ok: bool = cubre is Array and not cubre.is_empty()
	if cubre is Array:
		for g in cubre:
			cubre_ok = cubre_ok and GRUPOS.has(String(g))
		var req: Array = SLOT_GRUPO.get(String(p.get("slot", "")), [])
		var toca := false
		for g in req:
			toca = toca or cubre.has(g)
		cubre_ok = cubre_ok and toca
	_check("%s: covers coherente con el slot" % pid, cubre_ok)
	_check("%s: tier %d valido" % [pid, int(p.get("tier", -1))],
			int(p.get("tier", -1)) in [0, 1, 2])

	var huesos: Array = p.get("bones_used", [])
	var huesos_ok := huesos is Array and not huesos.is_empty()
	if huesos is Array and skel != null:
		for h in huesos:
			huesos_ok = huesos_ok and skel.find_bone(String(h)) >= 0
	_check("%s: bones_used en el rig (%s)" % [pid, str(huesos)], huesos_ok)
	_check("%s: el skin cubre sus huesos" % pid,
			mi.skin.get_bind_count() >= huesos.size() and huesos.size() > 0)

	# la malla cuelga de su propio Skeleton3D y su path resuelve
	_check("%s: la malla cuelga del Skeleton3D" % pid,
			mi.get_node_or_null(mi.skeleton) == skel)
	raiz.free()


# --------------------------------------------------------------------------
# combinaciones: body vs legs y cuerpo real


func _test_combinaciones() -> void:
	print("\n-- combinaciones --")
	var cuerpos := []
	var piernas := []
	for pid in piezas.keys():
		var p: Dictionary = piezas[pid]
		if String(p.get("kind", "")) != "armor":
			continue
		if String(p.get("slot", "")) == "body":
			cuerpos.append(p)
		elif String(p.get("slot", "")) == "legs":
			piernas.append(p)
	_check("3 armaduras de body y 3 de legs",
			cuerpos.size() == 3 and piernas.size() == 3)

	var peor := 99.0
	var peor_txt := ""
	for b in cuerpos:
		for l in piernas:
			var hueco := float(b["aabb"]["min"][1]) - float(l["aabb"]["max"][1])
			if hueco < peor:
				peor = hueco
				peor_txt = "%s / %s" % [b["id"], l["id"]]
	_check("body y legs no se tocan: hueco minimo %.3f m (%s)"
			% [peor, peor_txt], peor > 0.0)
	_check("el hueco body/legs es >= 1 cm", peor >= 0.01)
	# las armaduras de pierna cubren las dos canillas (y alguna, el muslo)
	for l in piernas:
		var huesos: Array = l.get("bones_used", [])
		_check("%s: usa las dos canillas" % l["id"],
				huesos.has("shin.L") and huesos.has("shin.R"))


# --------------------------------------------------------------------------
# conjuntos completos montados en el cuerpo


func _test_conjuntos() -> void:
	print("\n-- conjuntos montados --")
	_check("hay el cuerpo medio para montar", cuerpo_medio != null and skel_medio != null)
	if cuerpo_medio == null or skel_medio == null:
		return

	for st in doc.get("sets", []):
		if not (st is Dictionary):
			continue
		var sid := String(st.get("id", "?"))
		var slots: Dictionary = st.get("pieces", {})
		_check("%s: los 5 slots" % sid,
				slots is Dictionary and slots.size() == 5)
		if not (slots is Dictionary):
			continue
		var montadas := []
		var sobrantes := []
		var skel := _find_skeleton(cuerpo_medio)
		for s in SLOTS:
			var pid := String(slots.get(s, ""))
			_check("%s: %s -> %s existe" % [sid, s, pid], piezas.has(pid))
			if not piezas.has(pid):
				continue
			var entrada: Dictionary = piezas[pid]
			var ps = load(DIR + String(entrada.get("file", "")))
			if not (ps is PackedScene):
				_fail("%s: no carga %s" % [sid, pid])
				continue
			var raiz: Node = (ps as PackedScene).instantiate()
			var mi := _primera_malla(raiz)
			if mi == null:
				_fail("%s: %s sin malla" % [sid, pid])
				raiz.free()
				continue
			var aabb_antes := mi.get_aabb()
			mi.get_parent().remove_child(mi)
			mi.owner = null
			mi.transform = Transform3D.IDENTITY
			skel.add_child(mi)
			mi.skeleton = mi.get_path_to(skel)
			montadas.append(mi)
			sobrantes.append(raiz)
			_check("%s: %s cuelga del Skeleton3D" % [sid, pid],
					mi.get_node_or_null(mi.skeleton) == skel)
			_check("%s: %s conserva su AABB al montar" % [sid, pid],
					mi.get_aabb().is_equal_approx(aabb_antes))
			# bind poses == rests del cuerpo: al equipar no hay salto
			var deriva := _deriva_bind(mi, skel)
			_check("%s: %s sin salto al equipar (%.2f mm)" % [sid, pid,
					deriva * 1000.0], deriva <= 0.002)

		_check("%s: 5 piezas montadas (%d)" % [sid, montadas.size()],
				montadas.size() == 5)
		# el cuerpo (5 slots) no puede tener dos piezas en el mismo sitio:
		# torso y piernas no se solapan
		var torso := _caja_de_slot(montadas, slots, "body")
		var pierna := _caja_de_slot(montadas, slots, "legs")
		_check("%s: torso y piernas no se solapan" % sid,
				torso.size.y > 0.0 and pierna.size.y > 0.0
				and torso.position.y > pierna.end.y)
		for mi in montadas:
			skel.remove_child(mi)
			mi.free()
		for r in sobrantes:
			r.free()

	# las 3 complexiones aceptan el mismo conjunto (los rests son iguales)
	print("  -- las 3 complexiones --")
	var set0: Dictionary = doc.get("sets", [])[0]
	for body in doc.get("bodies", []):
		var bid := String(body.get("id", "?"))
		var ps = load(DIR + String(body.get("file", "")))
		if not (ps is PackedScene):
			_fail("%s: no carga" % bid)
			continue
		var cuerpo: Node = (ps as PackedScene).instantiate()
		var skel := _find_skeleton(cuerpo)
		_check("%s: Skeleton3D" % bid, skel != null)
		if skel == null:
			cuerpo.free()
			continue
		var ok := true
		for s in SLOTS:
			var entrada: Dictionary = piezas.get(String(set0["pieces"].get(s, "")), {})
			var pps = load(DIR + String(entrada.get("file", "")))
			if not (pps is PackedScene):
				ok = false
				continue
			var raiz: Node = (pps as PackedScene).instantiate()
			var mi := _primera_malla(raiz)
			if mi == null:
				ok = false
				raiz.free()
				continue
			mi.get_parent().remove_child(mi)
			mi.owner = null
			skel.add_child(mi)
			mi.skeleton = mi.get_path_to(skel)
			ok = ok and _deriva_bind(mi, skel) <= 0.002
			skel.remove_child(mi)
			mi.free()
			raiz.free()
		_check("%s: monta el conjunto %s sin salto" % [bid, set0["id"]], ok)
		cuerpo.free()


# --------------------------------------------------------------------------
# utilidades


func _deriva_bind(mi: MeshInstance3D, skel: Skeleton3D) -> float:
	"""Mayor desviacion entre los binds del skin y los rests del cuerpo.

	`Skin.get_bind_pose()` devuelve la matriz INVERSA del bind (lo comprueba
	`docs/m1-armaduras-propias.md`), por eso se invierte antes de comparar.
	"""
	if mi.skin == null:
		return 99.0
	var peor := 0.0
	for i in mi.skin.get_bind_count():
		var nombre := String(mi.skin.get_bind_name(i))
		var b := skel.find_bone(nombre)
		if b < 0:
			continue
		var rest := skel.get_bone_global_rest(b)
		var bind := mi.skin.get_bind_pose(i).affine_inverse()
		peor = max(peor, (rest.origin - bind.origin).length())
		var giro := rest.basis.get_rotation_quaternion().angle_to(
				bind.basis.get_rotation_quaternion())
		peor = max(peor, giro * 0.02)      # 1 rad ~ 2 cm de punta
	return peor


func _caja_de_slot(montadas: Array, slots: Dictionary, slot: String) -> AABB:
	var pid := String(slots.get(slot, ""))
	var idx := SLOTS.find(slot)
	if idx < 0 or idx >= montadas.size():
		return AABB()
	for i in montadas.size():
		var mi: MeshInstance3D = montadas[i]
		if String(mi.name).contains(pid):
			return mi.get_aabb()
	return AABB()


func _dentro(caja: AABB, cuerpo: Dictionary, tol: float) -> bool:
	if not (cuerpo is Dictionary) or not (cuerpo.get("min") is Array):
		return false
	for k in 3:
		var lo := float(cuerpo["min"][k])
		var hi := float(cuerpo["max"][k])
		var margen := (hi - lo) * tol
		if caja.position[k] < lo - margen - 1e-6:
			return false
		if caja.end[k] > hi + margen + 1e-6:
			return false
	return true


func _sin_textura(mi: MeshInstance3D) -> bool:
	var nombres := []
	var con_textura := 0
	for s in mi.mesh.get_surface_count():
		var mat = mi.mesh.surface_get_material(s)
		if mat is StandardMaterial3D:
			var std := mat as StandardMaterial3D
			if std.albedo_texture != null:
				con_textura += 1
			nombres.append(String(mat.resource_name))
	var paleta := con_textura == 0 and not nombres.is_empty()
	for n in nombres:
		paleta = paleta and (n.begins_with("M0_") or n.begins_with("Fac_"))
	return paleta


func _triangulos(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			total += (idx as PackedInt32Array).size() / 3
		else:
			var v: Variant = arr[Mesh.ARRAY_VERTEX]
			if v is PackedVector3Array:
				total += (v as PackedVector3Array).size() / 3
	return total


func _primera_malla(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var hit := _primera_malla(c)
		if hit != null:
			return hit
	return null


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var hit := _find_skeleton(c)
		if hit != null:
			return hit
	return null
