class_name BonePose
extends RefCounted
## Utilidades para posar huesos de un Skeleton3D importado de glTF.
##
## POR QUE EXISTE ESTE ARCHIVO
## ---------------------------
## `Skeleton3D.set_bone_pose_rotation()` NO sirve con huesos cuyo rest local no
## es la identidad (todos los que cambian de direccion respecto a su padre en
## un glTF: hombros, caderas, ...). Medido en Godot 4.7.2: fijar el hueso con
## ese setter desplaza a sus hijos incluso pasando la rotacion IDENTIDAD
## (hombro: 0.85 m de salto; humero: 0.71 m). Es decir, rompe la jerarquia.
##
## `set_bone_pose(bone, rest * R)` si respeta la jerarquia: con R identidad el
## esqueleto no se mueve y el desplazamiento crece lineal con el angulo.
## Lo verifica `game/scripts/test_arm.gd`.

## Eje (en espacio local del hueso) que en el MUNDO es +X. Girar sobre el X del
## mundo es flexion sagital: angulo positivo lleva el brazo adelante (-Z del
## modelo), negativo lo lleva atras.
static func sagittal_axis(sk: Skeleton3D, bone: int) -> Vector3:
	if sk == null or bone < 0:
		return Vector3.RIGHT
	var g: Basis = sk.get_bone_global_rest(bone).basis
	var axis := g.inverse() * Vector3.RIGHT
	if axis.length() < 0.001:
		return Vector3.RIGHT
	return axis.normalized()


## Eje (en espacio local del hueso) que en el MUNDO es +Y: giro lateral (yaw).
## Se pasa por el mismo camino que el sagital (`rest.basis * Basis(axis, ang)`)
## para que el giro sea sobre el vertical del mundo y no sobre el del hueso: en
## el torso, que esta inclinado, no es lo mismo.
static func vertical_axis(sk: Skeleton3D, bone: int) -> Vector3:
	if sk == null or bone < 0:
		return Vector3.UP
	var g: Basis = sk.get_bone_global_rest(bone).basis
	var axis := g.inverse() * Vector3.UP
	if axis.length() < 0.001:
		return Vector3.UP
	return axis.normalized()


## Rotacion local completa del hueso para un giro sagital (`pitch`, + = adelante)
## y opcionalmente lateral (`yaw`, + = hacia la izquierda del modelo). Es la
## MISMA composicion que usa `bone_clip.gd` para el value de sus claves, asi el
## clip y este setter no pueden divergir.
static func local_basis(sk: Skeleton3D, bone: int, pitch: float,
		yaw: float = 0.0) -> Basis:
	var rest := sk.get_bone_rest(bone).basis
	var b := Basis(Quaternion(sagittal_axis(sk, bone), pitch))
	if absf(yaw) > 1e-9:
		b = Basis(Quaternion(vertical_axis(sk, bone), yaw)) * b
	return rest * b


## Aplica pitch + yaw a un hueso conservando la traslacion de reposo.
static func set_angles(sk: Skeleton3D, bone: int, pitch: float,
		yaw: float = 0.0) -> void:
	if sk == null or bone < 0:
		return
	var rest := sk.get_bone_rest(bone)
	sk.set_bone_pose(bone, Transform3D(local_basis(sk, bone, pitch, yaw), rest.origin))


## Posicion local (la que va en un track `TYPE_POSITION_3D`) del hueso
## desplazado `world_offset` metros en el mundo respecto a su rest. El pose de un
## hueso es local respecto al PADRE, asi que el desplazamiento se lleva al espacio
## del rest global del padre (con `root` en la identidad coincide con el mundo).
static func local_position(sk: Skeleton3D, bone: int, world_offset: Vector3) -> Vector3:
	if sk == null or bone < 0:
		return world_offset
	var parent := sk.get_bone_parent(bone)
	var pb := Basis()
	if parent >= 0:
		pb = sk.get_bone_global_rest(parent).basis
	return sk.get_bone_rest(bone).origin + pb.inverse() * world_offset


## Aplica un desplazamiento en metros del mundo a la posicion de un hueso.
static func translate_bone(sk: Skeleton3D, bone: int, world_offset: Vector3) -> void:
	if sk == null or bone < 0:
		return
	var rest := sk.get_bone_rest(bone)
	sk.set_bone_pose(bone, Transform3D(rest.basis, local_position(sk, bone, world_offset)))


## Rota `bone` `angle` radianes sobre `axis_local` (por defecto, el eje sagital)
## conservando la traslacion de reposo del hueso.
static func rotate_bone(sk: Skeleton3D, bone: int, angle: float,
		axis_local: Vector3 = Vector3.ZERO) -> void:
	if sk == null or bone < 0:
		return
	var axis := axis_local if axis_local.length() > 0.001 else sagittal_axis(sk, bone)
	var rest := sk.get_bone_rest(bone)
	var basis := rest.basis * Basis(Quaternion(axis.normalized(), angle))
	sk.set_bone_pose(bone, Transform3D(basis, rest.origin))


## Deja el hueso en reposo (equivale a angle = 0).
static func reset_bone(sk: Skeleton3D, bone: int) -> void:
	if sk == null or bone < 0:
		return
	sk.set_bone_pose(bone, sk.get_bone_rest(bone))
