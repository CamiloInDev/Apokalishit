extends SceneTree
## Test headless de las mallas de arma propias (carril BY).
##
##   godot --headless --path game -s scripts/test_weapon_meshes.gd
##
## Cruza `game/data/weapon_meshes.json` con los GLB importados de
## `game/assets/models/weapons/`:
##   - las 7 armas cargan como PackedScene y su AABB mide lo declarado (+-2 cm)
##   - el origen esta en la empunadura: la base en y=0 y la punta en +Y
##   - el arma es plana en X y ancha en Z (el filo mira a +Z)
##   - los triangulos del GLB coinciden con el JSON y no pasan de 300
##   - materiales planos (sin textura) y paleta M0_*
##   - la navaja trae los nodos `hoja` y `cachas` y la hoja pivota en la bisagra
##   - cada arma jugable de `weapons.json` que lleva malla tiene asignacion; las
##     de `no_mesh` (cuerpo a cuerpo) no la tienen y caen a la malla por defecto
##
## Sale con codigo != 0 si algo falla (lo usa `re game -Test`).

const MESHES_JSON := "res://data/weapon_meshes.json"
const WEAPONS_JSON := "res://data/weapons.json"
const DIR := "res://assets/models/weapons/"
const KATANA := {"total": 1.246, "tris": 152}
const TOL_M := 0.02

var failures := 0
var checks := 0
var ids := []
var mallas := {}


func _initialize() -> void:
	print("== mallas de arma propias ==")
	var doc = _leer_json(MESHES_JSON)
	if doc == null:
		_end()
		return
	_test_meta(doc)
	_test_armas(doc)
	_test_asignaciones(doc)
	_end()


func _end() -> void:
	if failures == 0:
		print("\n== MALLAS DE ARMAS OK == (%d checks)" % checks)
	else:
		print("\n== FALLOS MALLAS DE ARMAS: %d de %d ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _leer_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_fail("no se puede abrir " + path)
		return null
	var data = JSON.parse_string(f.get_as_text())
	if not (data is Dictionary):
		_fail("JSON invalido en " + path)
		return null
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


func _test_meta(doc: Dictionary) -> void:
	print("\n-- metadatos --")
	var meta = doc.get("meta")
	_check("hay meta", meta is Dictionary)
	if not (meta is Dictionary):
		return
	_check("version 1", int(meta.get("version", 0)) == 1)
	_check("generado por blender/make_weapons.py",
			String(meta.get("generated_by", "")) == "blender/make_weapons.py")
	var conv := String(meta.get("convention", ""))
	_check("convencion: origen en la empunadura, +Y punta, +Z filo",
			conv.contains("origen") and conv.contains("+Y") and conv.contains("+Z"))
	_check("unidades en metros", String(meta.get("units", "")) == "metros")
	var armas = doc.get("weapons")
	_check("7 armas declaradas (hay %d)" % (armas.size() if armas is Array else -1),
			armas is Array and armas.size() == 7)
	if armas is Array:
		for a in armas:
			if a is Dictionary:
				ids.append(String(a.get("id", "")))


func _test_armas(doc: Dictionary) -> void:
	print("\n-- mallas --")
	for arma in doc.get("weapons", []):
		if not (arma is Dictionary):
			_fail("arma que no es objeto")
			continue
		_una_arma(arma)


func _una_arma(arma: Dictionary) -> void:
	var wid := String(arma.get("id", "?"))
	var ruta := DIR + String(arma.get("file", ""))
	var total := float(arma.get("total_length_m", 0.0))
	var ancho := float(arma.get("blade_width_m", 0.0))
	var tris_json := int(arma.get("tris", -1))

	var ps = load(ruta)
	if not (ps is PackedScene):
		_fail("%s: no carga %s" % [wid, ruta])
		return
	var root: Node = (ps as PackedScene).instantiate()
	var hojas := []
	_mallas(root, Transform3D.IDENTITY, hojas)
	_check("%s: tiene malla" % wid, hojas.size() > 0)
	if hojas.is_empty():
		root.free()
		return

	var caja := AABB()
	var tris := 0
	var con_textura := 0
	var materiales := []
	for h in hojas:
		var mi: MeshInstance3D = h["node"]
		var xf: Transform3D = h["xf"]
		var local := mi.get_aabb()
		for i in 8:
			var p := xf * local.get_endpoint(i)
			if caja.size == Vector3.ZERO and i == 0:
				caja = AABB(p, Vector3.ZERO)
			else:
				caja = caja.expand(p)
		tris += _triangulos(mi.mesh)
		for s in mi.mesh.get_surface_count():
			var mat = mi.mesh.surface_get_material(s)
			if mat is StandardMaterial3D:
				if (mat as StandardMaterial3D).albedo_texture != null:
					con_textura += 1
				if not materiales.has(mat.resource_name):
					materiales.append(mat.resource_name)

	_check("%s: %.3f m de largo (declarado %.3f, +-%.2f)"
			% [wid, caja.size.y, total, TOL_M], _cerca(caja.size.y, total))
	_check("%s: origen en la empunadura (min y=%.3f)"
			% [wid, caja.position.y], _cerca(caja.position.y, 0.0))
	_check("%s: la punta cae en +Y (max y=%.3f, se espera %.3f)"
			% [wid, caja.end.y, total], _cerca(caja.end.y, total))

	var largo_hoja := float(arma.get("blade_length_m", 0.0))
	if largo_hoja > 0.0:
		var ancho_max := _ancho_max(hojas)
		_check("%s: ancho maximo de hoja %.3f m (declarado %.3f)"
				% [wid, ancho_max, ancho],
				_cerca(ancho_max, ancho, 0.01))
		var banda := _anillo(hojas, "M0_Edge")
		var ancho_z := banda.size.z
		_check("%s: hoja plana: %.3f m de ancho en la base y %.3f m de grosor en X"
				% [wid, ancho_z, banda.size.x],
				banda.size.z > 0.004 and banda.size.x < ancho_z * 0.5)
		_check("%s: el filo mira a +Z (hoja en z %.3f..%.3f)"
				% [wid, banda.position.z, banda.end.z],
				banda.end.z > 0.40 * ancho_z)
	else:
		var banda := _tope(hojas)
		_check("%s: seccion redonda en la cabeza (%.3f x %.3f m)"
				% [wid, banda.size.x, banda.size.z],
				banda.size.x > 0.004
				and abs(banda.size.x - banda.size.z) <= 0.25 * banda.size.z)
	_check("%s: %d tris (declarados %d, tope 300)"
			% [wid, tris, tris_json], tris == tris_json and tris <= 300 and tris > 0)
	_check("%s: materiales planos, sin textura" % wid, con_textura == 0)
	_check("%s: paleta M0_* (%d materiales)" % [wid, materiales.size()],
			materiales.size() > 0 and _paleta(materiales))

	if wid == "katana":
		_check("katana: coherencia con el maniqui (%.3f m, %d tris)"
				% [caja.size.y, tris],
				_cerca(caja.size.y, KATANA["total"]) and tris == KATANA["tris"])

	if wid == "navaja":
		_test_navaja(root, arma, caja)

	if not (arma.get("materials") is Array) or arma["materials"].is_empty():
		_fail("%s: el JSON no declara materiales" % wid)
	mallas[wid] = arma
	root.free()


func _test_navaja(root: Node, arma: Dictionary, caja: AABB) -> void:
	print("  -- navaja plegable --")
	var hoja := _buscar(root, "hoja") as MeshInstance3D
	var cachas := _buscar(root, "cachas") as MeshInstance3D
	_check("navaja: nodos 'hoja' y 'cachas'", hoja != null and cachas != null)
	if hoja == null or cachas == null:
		return
	var parte: Variant = _parte(arma, "hoja")
	_check("navaja: el JSON trae la parte 'hoja'", parte is Dictionary)
	var bisagra := float(arma.get("total_length_m", 0.0)) - float(arma.get("blade_length_m", 0.0))
	_check("navaja: la hoja pivota en la bisagra (y=%.3f, se espera %.3f)"
			% [hoja.position.y, bisagra], _cerca(hoja.position.y, bisagra, 0.006))
	var pivote := -1.0
	if parte is Dictionary:
		pivote = float(parte["pivot"][1])
	_check("navaja: el pivote declarado coincide (%.3f)" % pivote,
			_cerca(pivote, hoja.position.y, 0.002))
	_check("navaja: abierta mide mas que las cachas (%.3f > %.3f)"
			% [caja.size.y, _largo_malla(cachas)], caja.size.y > _largo_malla(cachas))


func _test_asignaciones(doc: Dictionary) -> void:
	print("\n-- asignaciones a weapons.json --")
	var armas = _leer_json(WEAPONS_JSON)
	if armas == null:
		return
	var assign = doc.get("assignments")
	_check("hay assignments", assign is Dictionary and not assign.is_empty())
	if not (assign is Dictionary):
		return
	var meta = doc.get("meta", {})
	var por_defecto := String(meta.get("default_mesh", ""))
	_check("malla por defecto declarada (%s)" % por_defecto, mallas.has(por_defecto))
	var sin_malla: Array = meta.get("no_mesh", [])

	for wid in assign.keys():
		_check("assignment de %s -> malla existente" % wid, mallas.has(String(assign[wid])))

	var jugables := 0
	var con_malla := 0
	for w in armas.get("weapons", []):
		if not (w is Dictionary):
			continue
		var wid := String(w.get("id", ""))
		if sin_malla.has(wid):
			_check("%s esta en no_mesh y no tiene malla" % wid,
					not assign.has(wid) and String(w.get("category", "")) == "unarmed")
			continue
		if not bool(w.get("playable", false)):
			continue
		jugables += 1
		if assign.has(wid):
			con_malla += 1
		_check("arma jugable %s (%s) tiene malla" % [wid, w.get("category", "")],
				assign.has(wid))

	_check("armas jugables con malla: %d de %d" % [con_malla, jugables],
			con_malla == jugables and jugables >= 30)
	_check("asignaciones sin sobrantes (%d)" % assign.size(),
			assign.size() == con_malla)


# --------------------------------------------------------------------------


func _vertices(hojas: Array, solo: String = "") -> Array:
	"""Vertices de la malla en espacio del arma, opcionalmente de un material."""
	var out := []
	for h in hojas:
		var mi: MeshInstance3D = h["node"]
		var xf: Transform3D = h["xf"]
		for s in mi.mesh.get_surface_count():
			if solo != "":
				var mat = mi.mesh.surface_get_material(s)
				if not (mat is StandardMaterial3D) or String(mat.resource_name) != solo:
					continue
			var arr := mi.mesh.surface_get_arrays(s)
			var verts: Variant = arr[Mesh.ARRAY_VERTEX]
			if verts is PackedVector3Array:
				for v in verts:
					out.append(xf * (v as Vector3))
	return out


func _caja_de(puntos: Array) -> AABB:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for p in puntos:
		lo = lo.min(p)
		hi = hi.max(p)
	return AABB(lo, hi - lo)


func _anillo(hojas: Array, solo: String) -> AABB:
	"""Caja del PRIMER anillo de la hoja (su base, justo sobre la guarda)."""
	var puntos := _vertices(hojas, solo)
	if puntos.is_empty():
		return AABB()
	var y0 := INF
	for p in puntos:
		y0 = min(y0, p.y)
	var anillo := []
	for p in puntos:
		if p.y <= y0 + 0.0015:
			anillo.append(p)
	return _caja_de(anillo)


func _ancho_max(hojas: Array) -> float:
	"""Ancho de hoja mas grande de todos los anillos (el vientre)."""
	var puntos := _vertices(hojas, "M0_Edge")
	var bandas := {}
	for p in puntos:
		var clave := int(round(p.y * 1000.0))
		if not bandas.has(clave):
			bandas[clave] = [p.z, p.z]
		else:
			bandas[clave][0] = min(bandas[clave][0], p.z)
			bandas[clave][1] = max(bandas[clave][1], p.z)
	var ancho := 0.0
	for v in bandas.values():
		ancho = max(ancho, v[1] - v[0])
	return ancho


func _tope(hojas: Array) -> AABB:
	"""Caja del ultimo anillo: cabeza de la maza, punta del palo."""
	var puntos := _vertices(hojas)
	if puntos.is_empty():
		return AABB()
	var y1 := -INF
	for p in puntos:
		y1 = max(y1, p.y)
	var tope := []
	for p in puntos:
		if p.y >= y1 - 0.0015:
			tope.append(p)
	return _caja_de(tope)


func _paleta(nombres: Array) -> bool:
	for n in nombres:
		if not String(n).begins_with("M0_"):
			return false
	return true


func _parte(arma: Dictionary, nombre: String) -> Variant:
	for p in arma.get("parts", []):
		if p is Dictionary and String(p.get("name", "")) == nombre:
			return p
	return null


func _largo_malla(mi: MeshInstance3D) -> float:
	return mi.get_aabb().size.y


func _buscar(n: Node, nombre: String) -> Node:
	if String(n.name) == nombre:
		return n
	for c in n.get_children():
		var hit := _buscar(c, nombre)
		if hit != null:
			return hit
	return null


func _mallas(n: Node, xf: Transform3D, out: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		out.append({"node": n, "xf": t})
	for c in n.get_children():
		_mallas(c, t, out)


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
