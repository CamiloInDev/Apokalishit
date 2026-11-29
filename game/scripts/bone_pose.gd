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
