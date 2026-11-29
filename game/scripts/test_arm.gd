extends SceneTree
## Test headless del RIG del modelo M0 (game/scripts/bone_pose.gd).
##
##   godot --headless --path game -s scripts/test_arm.gd
##
## Valida tres cosas que no se ven en una captura estatica:
##   1. el setter de poses respeta la jerarquia (con pose identidad el brazo no
##      se mueve) — `set_bone_pose_rotation()` lo rompia en 4.7.2;
##   2. la flexion es sagital: amago arriba/atras, impacto adelante (-Z);
##   3. el eslabon es rigido (la mano queda a distancia fija del hombro).
##
## Requiere el arbol real (Skeleton3D con huesos actualizados), por eso es un
## SceneTree con awaits y no un MainLoop sincrono.

const MODEL := "res://assets/models/m0_mannequin.glb"
const BP := preload("res://scripts/bone_pose.gd")
const SWING := preload("res://scripts/swing_clip.gd")

const TOL := 0.02

var failures := 0
var sk: Skeleton3D
var model_root: Node3D
var katana: MeshInstance3D
var upper := -1
var fore := -1
var hand := -1


func _initialize() -> void:
	print("== brazo M0 ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		quit(1)
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	katana = _find_katana(model_root)
	if sk == null:
		_fail("sin Skeleton3D")
		quit(1)
		return
	upper = sk.find_bone("upperarm.R")
	fore = sk.find_bone("forearm.R")
	hand = sk.find_bone("hand.R")
	_run()


func _run() -> void:
	await process_frame
	await _test_setter()
	await _test_sagital()
	await _test_katana()
	await process_frame
	if failures == 0:
		print("\n== BRAZO OK ==")
	else:
		print("\n== FALLOS BRAZO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _test_setter() -> void:
	print("\n-- setter de poses --")
	var rest_local: Quaternion = sk.get_bone_rest(upper).basis.get_rotation_quaternion()
	_check(not rest_local.is_equal_approx(Quaternion()),
			"el rest local del hombro NO es identidad (el caso que fallaba)")

	BP.reset_bone(sk, upper)
	await process_frame
	var h0 := _hand_pos()
	BP.rotate_bone(sk, upper, 0.0)
	await process_frame
	var d0 := _hand_pos() - h0
	_check(d0.length() < TOL, "pose identidad no mueve la mano (d=%.3f m)" % d0.length())

	BP.rotate_bone(sk, upper, 0.3)
	await process_frame
	var d1 := (_hand_pos() - h0).length()
	# 0.5 m de brazo * 0.3 rad -> ~0.15 m
	_check(absf(d1 - 0.15) < 0.03, "0.30 rad mdv la mano ~0.15 m (d=%.3f m)" % d1)

	BP.rotate_bone(sk, upper, 0.6)
	await process_frame
	var d2 := (_hand_pos() - h0).length()
	_check(d2 > d1, "el desplazamiento crece con el angulo (%.3f > %.3f)" % [d2, d1])
	BP.reset_bone(sk, upper)


func _test_sagital() -> void:
	print("\n-- flexion sagital (X del mundo) --")
	var shoulder := sk.get_bone_global_pose(upper).origin
	BP.reset_bone(sk, upper)
	BP.reset_bone(sk, fore)
	await process_frame
	var h_rest := _hand_pos()
	_check(h_rest.y < shoulder.y - 0.2, "reposo: la mano cuelga (dy=%+.2f)" % (h_rest.y - shoulder.y))
	_check(absf(h_rest.z - shoulder.z) < 0.1, "reposo: el brazo queda en el plano del cuerpo (dz=%+.2f)"
			% (h_rest.z - shoulder.z))

	await _pose(SWING.RAISED_X, SWING.ELBOW_RAISED)
	var h_up := _hand_pos()
	_check(h_up.y > shoulder.y - 0.1, "amago: la mano queda a la altura del hombro o mas arriba (dy=%+.2f)"
			% (h_up.y - shoulder.y))
	_check(h_up.z > shoulder.z, "amago: la mano va atras (+Z) (dz=%+.2f)" % (h_up.z - shoulder.z))

	await _pose(SWING.STRUCK_X, SWING.ELBOW_STRIKE)
	var h_hit := _hand_pos()
	_check(h_hit.z < shoulder.z - 0.15, "impacto: la mano va adelante (dz=%+.2f)"
			% (h_hit.z - shoulder.z))
	_check(h_hit.y < shoulder.y, "impacto: la mano baja (dy=%+.2f)" % (h_hit.y - shoulder.y))

	# rigidez: con el codo en reposo la mano queda siempre a la misma distancia
	var r0 := h_rest.distance_to(shoulder)
	await _pose(SWING.RAISED_X, SWING.ELBOW_REST)
	var r1 := _hand_pos().distance_to(shoulder)
	await _pose(SWING.STRUCK_X, SWING.ELBOW_REST)
	var r2 := _hand_pos().distance_to(shoulder)
	_check(absf(r1 - r0) < TOL and absf(r2 - r0) < TOL,
			"el brazo no se estira (r: %.3f / %.3f / %.3f)" % [r0, r1, r2])


func _test_katana() -> void:
	print("\n-- katana en la mano --")
	await _pose(SWING.REST_X, SWING.ELBOW_REST)
	await process_frame
	var h := _hand_pos()
	var box: AABB = katana.global_transform * katana.mesh.get_aabb()
	_check(box.has_point(h), "en reposo la mano esta dentro del puño del arma (dist=%.3f m)"
			% h.distance_to(box.get_center()))
	await _pose(SWING.STRUCK_X, SWING.ELBOW_STRIKE)
	await process_frame
	var box2: AABB = katana.global_transform * katana.mesh.get_aabb()
	var punta := _punta(box2, sk.get_bone_global_pose(upper).origin)
	_check(punta.z < -0.4, "en el impacto la punta va adelante (z=%+.2f)" % punta.z)
	_check(punta.y > 0.8 and punta.y < 1.8, "en el impacto la punta queda a altura de golpe (y=%.2f)"
			% punta.y)


## Punto de la caja mas alejado del hombro = punta de la hoja.
func _punta(box: AABB, ref: Vector3) -> Vector3:
	var best := box.position
	for i in 8:
		var p := Vector3(
			box.position.x if (i & 1) == 0 else box.end.x,
			box.position.y if (i & 2) == 0 else box.end.y,
			box.position.z if (i & 4) == 0 else box.end.z)
		if p.distance_to(ref) > best.distance_to(ref):
			best = p
	return best


func _pose(shoulder_x: float, elbow_x: float) -> void:
	BP.rotate_bone(sk, upper, shoulder_x)
	BP.rotate_bone(sk, fore, elbow_x)
	await process_frame


func _hand_pos() -> Vector3:
	return sk.get_bone_global_pose(hand).origin


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var h := _find_skel(c)
		if h != null:
			return h
	return null


func _find_katana(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D and String(n.name).to_lower().contains("katana"):
		return n
	for c in n.get_children():
		var h := _find_katana(c)
		if h != null:
			return h
	return null
