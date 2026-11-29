extends SceneTree
## Test headless del modelo low-poly propio (blender/make_m0_mannequin.py).
##
##   godot --headless --path game -s scripts/test_model.gd
##
## Valida el .glb importado, sin abrir el editor:
##   - carga como PackedScene
##   - Skeleton3D con los 20 huesos esperados
##   - malla con skin y presupuesto de triangulos (maniqui v2: < 4000)
##   - katana como BoneAttachment3D del hueso hand.R
##   - el arma es rigida (sin skin) y el rig respeta la escala humana
##
## Sale con codigo != 0 si algo falla (antes era un MainLoop y no propagaba).

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const BONES_ESPERADOS := [
	"root", "hips", "spine", "chest", "neck", "head",
	"shoulder.L", "upperarm.L", "forearm.L", "hand.L",
	"shoulder.R", "upperarm.R", "forearm.R", "hand.R",
	"thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R",
]

var failures := 0


func _initialize() -> void:
	print("== modelo M0 ==")
	var ps := load(MODEL_PATH)
	if ps == null or not (ps is PackedScene):
		_fail("no carga " + MODEL_PATH)
		_end()
		return
	print("  carga OK")
	var root: Node = (ps as PackedScene).instantiate()
	test_skeleton(root)
	test_body(root)
	test_katana(root)
	root.free()
	_end()


func _end() -> void:
	if failures == 0:
		print("\n== MODELO OK ==")
	else:
		print("\n== FALLOS MODELO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _check_true(label: String, cond: bool) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1


func _find(node: Node, cls: String, name_prefix := "") -> Node:
	if node.is_class(cls) and (name_prefix == "" or String(node.name).begins_with(name_prefix)):
		return node
	for c in node.get_children():
		var hit := _find(c, cls, name_prefix)
		if hit != null:
			return hit
	return null


func test_skeleton(root: Node) -> void:
	print("\n-- esqueleto --")
	var sk := _find(root, "Skeleton3D") as Skeleton3D
	if sk == null:
		_fail("no hay Skeleton3D")
		return
	_check_true("20 huesos (hay %d)" % sk.get_bone_count(), sk.get_bone_count() == BONES_ESPERADOS.size())
	var faltan := []
	for b in BONES_ESPERADOS:
		if sk.find_bone(b) < 0:
			faltan.append(b)
	_check_true("estan todos los huesos esperados (faltan %s)" % str(faltan), faltan.is_empty())
	var hips := sk.find_bone("hips")
	if hips >= 0:
		var y := sk.get_bone_global_rest(hips).origin.y
		_check_true("hips a altura humana (y=%.2f)" % y, y > 0.8 and y < 1.2)


func test_body(root: Node) -> void:
	print("\n-- malla del cuerpo --")
	var body := _find(root, "MeshInstance3D", "M0_Body") as MeshInstance3D
	if body == null:
		_fail("no hay MeshInstance3D M0_Body")
		return
	_check_true("tiene skin (esqueleto)", body.skin != null)
	if body.skin != null:
		_check_true("el skin apunta al esqueleto (bind %d huesos)" % body.skin.get_bind_count(),
				body.skin.get_bind_count() >= BONES_ESPERADOS.size())
	var tris := _triangulos(body.mesh)
	print("  triangulos=%d" % tris)
	_check_true("triangulos de cuerpo < 4000 (presupuesto v2)", tris > 0 and tris < 4000)


func test_katana(root: Node) -> void:
	print("\n-- katana --")
	var att := _find(root, "BoneAttachment3D", "hand_R") as BoneAttachment3D
	if att == null:
		_fail("no hay BoneAttachment3D hand_R")
		return
	_check_true("colgada del hueso hand.R (bone_name=%s)" % att.bone_name, att.bone_name == "hand.R")
	var katana: Node = null
	for c in att.get_children():
		if c is MeshInstance3D:
			katana = c
	if katana == null:
		_fail("la katana no es hija del BoneAttachment3D")
		return
	_check_true("el arma es rigida (sin skin)", (katana as MeshInstance3D).skin == null)
	var tris := _triangulos(katana.mesh)
	print("  triangulos del arma=%d" % tris)
	_check_true("arma low-poly (< 200 tris)", tris > 0 and tris < 200)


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
