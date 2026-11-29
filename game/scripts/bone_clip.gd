class_name BoneClip
extends RefCounted
## Clip de golpe con CLAVES DE HUESO REALES (no un arco de nodos) y su version
## retimeada a los tiempos medidos de Kenshi.
##
## POR QUE EXISTE
## -------------
## `swing_clip.gd` guarda angulos y la arena los aplica a mano cada frame
## (`sample()` + `BonePose.rotate_bone`). Eso no es una animacion: no se puede
## mezclar, ni previsualizar en el editor, ni exportar. Este archivo produce una
## `Animation` de verdad con tracks `TYPE_ROTATION_3D` sobre los huesos del
## `Skeleton3D`, que un `AnimationPlayer` reproduce tal cual.
##
## El value de cada clave es la ROTACION LOCAL COMPLETA del hueso, es decir
## `rest.basis * Basis(eje_sagital, angulo)`. No basta con `Basis(eje, angulo)`:
## el pose de un hueso es un transform local absoluto, no relativo al rest (ver
## `bone_pose.gd` y `test_arm.gd`). Lo comprueba `test_bone_clip.gd`.
##
## Clip de origen (1 s, 4 poses), igual que el arco de `swing_clip.gd`:
##
##     t=0.00  rest    (arma abajo)
##     t=0.40  raised  (amago: aqui cae el `hesitate point`)
##     t=0.65  struck  (impacto: aqui el `anim stop frame`)
##     t=1.00  rest    (recuperacion)
##
## Ademas del hombro y el codo se anima la MUNECA (`hand.R`): sin ella la hoja
## cuelga hacia abajo en el amago y no hay golpe que se lea.
##
## `Retimer` estira/comprime los tramos para que `raised` caiga en `hesitate_s`
## y `struck` en `impact_s`; si el clip medido termina en el golpe, la
## recuperacion se recorta.

const RT := preload("res://scripts/retiming.gd")
const BP := preload("res://scripts/bone_pose.gd")

const SRC_MARKS := [0.0, 0.40, 0.65, 1.00]

const BONE_SHOULDER := "upperarm.R"
const BONE_ELBOW := "forearm.R"
const BONE_WRIST := "hand.R"

## Angulos (radianes) por pose: rest, raised, struck, rest.
const SHOULDER := [-0.35, -1.85, 0.95, -0.35]
const ELBOW := [0.50, 0.90, 0.15, 0.50]
## Muneca: en el amago sube la hoja (+), en el impacto la adelanta (-).
## Calibrado midiendo la punta de la katana (ver test_bone_clip.gd).
const WRIST := [0.0, 1.15, -0.35, 0.0]


## `skeleton_path` es la ruta del Skeleton3D RELATIVA a la raiz del
## AnimationPlayer (p. ej. "Skeleton3D" si el player cuelga del mismo nodo).
static func source_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[SRC_MARKS.size() - 1])
	if sk == null:
		push_error("BoneClip: skeleton nulo")
		return anim
	_add_bone_track(anim, sk, skeleton_path, BONE_SHOULDER, SHOULDER)
	_add_bone_track(anim, sk, skeleton_path, BONE_ELBOW, ELBOW)
	_add_bone_track(anim, sk, skeleton_path, BONE_WRIST, WRIST)
	return anim


static func _add_bone_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		bone_name: String, angles: Array) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		push_warning("BoneClip: no existe el hueso " + bone_name)
		return
	var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
	for i in angles.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]),
				_local_rotation(sk, bone, float(angles[i])))


## Rotacion local completa del hueso para un angulo sagital dado: `rest * R`.
static func _local_rotation(sk: Skeleton3D, bone: int, angle: float) -> Quaternion:
	var axis := BP.sagittal_axis(sk, bone)
	var rest := sk.get_bone_rest(bone).basis
	return (rest * Basis(Quaternion(axis, angle))).get_rotation_quaternion()


## Clip estatico de reposo (una sola clave por hueso, pose 0 del clip). Sirve
## para los luchadores que no atacan: asi todos usan el mismo camino (claves de
## hueso + AnimationPlayer) en vez de mezclar poses a mano.
static func rest_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = 1.0
	if sk == null:
		return anim
	var p := source_pose(0)
	for spec in [
		[BONE_SHOULDER, p.shoulder],
		[BONE_ELBOW, p.elbow],
		[BONE_WRIST, p.wrist],
	]:
		var bone := sk.find_bone(String(spec[0]))
		if bone < 0:
			continue
		var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, spec[0]]))
		anim.track_insert_key(ti, 0.0, _local_rotation(sk, bone, float(spec[1])))
	return anim


## Clip retimeado para una tecnica concreta.
## Devuelve {anim, source, retimer, duration, valid, skeleton_path}.
static func build(sk: Skeleton3D, skeleton_path: String, tech: Dictionary) -> Dictionary:
	var retimer := RT.from_technique(tech, SRC_MARKS)
	var source := source_animation(sk, skeleton_path)
	var anim := retimer.retime_animation(source)
	return {
		"anim": anim,
		"source": source,
		"retimer": retimer,
		"duration": retimer.duration(),
		"valid": retimer.is_valid(),
		"skeleton_path": skeleton_path,
	}


## Angulos de una pose del clip de origen (sin retimear), por si otra herramienta
## necesita los mismos numeros sin pasar por el AnimationPlayer.
static func source_pose(index: int) -> Dictionary:
	var i := clampi(index, 0, SRC_MARKS.size() - 1)
	return {
		"shoulder": float(SHOULDER[i]),
		"elbow": float(ELBOW[i]),
		"wrist": float(WRIST[i]),
	}


## Control del test A/B ciego: LAS MISMAS POSES, en el MISMO numero de marcas,
## repartidas por igual sobre la duracion medida. Sirve para aislar el efecto del
## retiming: si `measured` no se siente mejor que esto, el problema no es el
## reparto temporal.
##
## El numero de marcas se toma del retimer medido y no se fija a 4: cuando el
## clip medido termina en el impacto (`playback_s == impact_s`), el retimer tiene
## 3 marcas y el control tambien. Si el control llevara la recuperacion, el A/B
## compararia contenido (clip recortado vs clip completo) ademas de tiempo.
static func uniform_variant(measured: Dictionary) -> Animation:
	var src: Animation = measured.source
	var retimer = measured.retimer
	var dur := float(measured.duration)
	var n: int = retimer.src_marks.size()
	var src_marks := []
	var dst := []
	for i in n:
		src_marks.append(float(retimer.src_marks[i]))
		dst.append(dur * float(i) / float(n - 1))
	var rt := RT.new(src_marks, dst)
	return rt.retime_animation(src)
