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
## `Skeleton3D`, que un `AnimationPlayer` reproduce tal cual, mas un track
## `TYPE_POSITION_3D` en `hips` para bajar la cadera.
##
## El value de cada clave es la ROTACION LOCAL COMPLETA del hueso, es decir
## `rest.basis * Basis(eje, angulo)`. No basta con `Basis(eje, angulo)`: el pose
## de un hueso es un transform local absoluto, no relativo al rest (ver
## `bone_pose.gd` y `test_arm.gd`). Lo comprueba `test_bone_clip.gd`.
##
## Clip de origen (1 s, 5 poses), medido contra Kenshi en
## `docs/referencia-kenshi.md` §8:
##
##     t=0.00  rest     (arma abajo)
##     t=0.30  peak     (PICO del amago: el arma ya esta arriba)
##     t=0.50  coast    (el arma empieza a bajar; aqui cae el `hesitate point`)
##     t=0.72  struck   (impacto: aqui el `anim stop frame`)
##     t=1.00  rest     (recuperacion)
##
## Por que 5 poses y no 4: en Kenshi el pico visual del amago NO cae en el
## `hesitate point` del FCS (26-36 % en los cortes descendentes, 70 % en
## `chop left`, frente a 20-60 % del dato). Con el pico en el `hesitate` el golpe
## salia "sin recorrido": el arma llegaba arriba y golpeaba casi en el mismo
## frame. `Retimer.from_technique` coloca `peak` en `0.55 x hesitate_s` para que
## el arma llegue arriba antes y empiece a caer antes del impacto.
##
## Que cambio respecto a la primera pasada (medido, ver §6 del doc):
##   * amago: el brazo ya no sube a -117 grados (casi vertical atras); el hombro
##     queda en -0.80 rad y la mano ~0.36 m POR DEBAJO del hombro, como en
##     `chop left` (-48 grados, mano -0.45 m).
##   * el torso se inclina ADELANTE desde el amago (-0.30 rad) en vez de echarse
##     atras (+0.12 rad): era la diferencia de pose mas grande (34.5 grados).
##   * giro lateral del pecho (yaw) para que el corte cruce a la izquierda, como
##     el azimut de 98 grados de `chop left`; antes el clip solo se movia en el
##     plano sagital.
##   * postura: cadera -0.15 m y rodillas flexionadas 60 grados (antes -10), paso
##     de 0.48 m con los pies planos (los tobillos quedan a 0.08-0.10 m).
##
## El cuerpo acompana (torso + piernas). El pie se contragira para quedarse plano
## (`FOOT_R` = -(THIGH_R + SHIN_R)): sin eso, con la rodilla a -1.05 rad la punta
## del pie se hunde. Ojo con el signo: los huesos que apuntan hacia arriba
## (`spine`, `chest`) inclinan hacia ADELANTE con angulo NEGATIVO; los que apuntan
## hacia abajo (brazos, piernas) van adelante con angulo POSITIVO. Ver
## `_local_rotation`.
##
## `Retimer` estira/comprime los tramos para que `peak` caiga en
## `0.55 x hesitate_s`, `coast` en `hesitate_s` y `struck` en `impact_s`; si el
## clip medido termina en el golpe, la recuperacion se recorta.

const RT := preload("res://scripts/retiming.gd")
const BP := preload("res://scripts/bone_pose.gd")

const SRC_MARKS := [0.0, 0.30, 0.50, 0.72, 1.00]

const BONE_SHOULDER := "upperarm.R"
const BONE_ELBOW := "forearm.R"
const BONE_WRIST := "hand.R"
const BONE_HIPS := "hips"

## Angulos (radianes) por pose: rest, peak, coast, struck, rest.
##
## Hombro/codo salen de `chop left` en el amago (hombro -48.2 grados, codo 9.9) y
## de `chop down` en el impacto (hombro 0.8, codo 76.6): con el hombro casi
## vertical y el codo a ~90 grados la mano queda 0.24 m adelante y 0.27 m debajo
## del hombro, frente a (2.84, -3.14) u medidos = (0.28, -0.31) m.
const SHOULDER := [0.0, -0.80, -0.25, 0.40, 0.0]
const ELBOW := [0.0, 0.17, 0.60, 1.50, 0.0]
## Muneca: NO se usa para mover la mano (eso lo hacen hombro y codo), sino para
## orientar la HOJA. La katana cuelga del hueso de la mano y en el rest apunta
## 40 grados por delante de la vertical hacia abajo (medido en el rig, eje +Y del
## `BoneAttachment3D`); el angulo de la hoja (0 = abajo, + = adelante) es
## `40 + SHOULDER + ELBOW + WRIST + SPINE + CHEST`, todo en grados. Con el pico se
## busca ~115 grados (punta arriba-adelante, por encima de la cabeza) y en el
## impacto ~100 (punta adelante, casi horizontal, a la altura del pecho): es lo
## que se lee como corte y no como "la hoja siempre colgando". Medido en
## `test_bone_clip.gd`.
const WRIST := [0.0, 2.20, 1.40, -0.42, 0.0]

## Torso. `spine`/`chest` apuntan hacia arriba -> su angulo positivo inclina
## hacia atras; Kenshi ataca con el torso -22 grados desde el amago, asi que aqui
## van negativos en todo el gesto (antes iban +0.14/+0.07 en el amago: 34.5
## grados de diferencia).
const SPINE := [0.0, -0.20, -0.24, -0.30, 0.0]
const CHEST := [0.0, -0.10, -0.12, -0.12, 0.0]
## Giro lateral (yaw, radianes) del pecho: +0.35 en el amago (el hombro derecho
## va atras) y -0.35 en el impacto (el corte cruza hacia +X, el lado contrario
## al brazo que golpea; `chop left` mide 0.24 m de lateral en el impacto). El
## signo es el que cruza hacia +X en este rig: `rig.R` vive en -X.
const CHEST_YAW := [0.0, 0.35, 0.15, -0.35, 0.0]

## Piernas. Apuntan hacia abajo -> positivo las adelanta; la rodilla dobla con
## `shin` negativo. Kenshi ataca con la rodilla a 47-61 grados DURANTE TODO el
## gesto (no solo en el impacto), asi que aqui la flexion crece 45 -> 55 -> 60
## grados; en el impacto (medido en `chop left`: muslo 47 grados, rodilla -60.6)
## quedan muslo 0.85 rad / rodilla -1.05 rad. La cadera baja lo justo para que
## los tobillos no se muevan de su altura de reposo (0.10 m).
const THIGH_R := [0.0, 0.55, 0.70, 0.85, 0.0]
const SHIN_R := [0.0, -0.786, -0.957, -1.05, 0.0]
const THIGH_L := [0.0, -0.10, 0.05, 0.15, 0.0]
const SHIN_L := [0.0, -0.495, -0.807, -1.023, 0.0]
## Contragiro del pie = -(muslo + pantorrilla): mantiene la planta con la
## orientacion del rest (plana, "pies plantados") aunque la rodilla doble. Sin
## el, con la rodilla a -1.05 rad la punta del pie se hunde 2 cm.
const FOOT_R := [0.0, 0.236, 0.257, 0.20, 0.0]
const FOOT_L := [0.0, 0.595, 0.757, 0.873, 0.0]

## Hueso -> angulos sagitales. El orden del diccionario fija el de los tracks.
const ANGLES := {
	BONE_SHOULDER: SHOULDER,
	BONE_ELBOW: ELBOW,
	BONE_WRIST: WRIST,
	"spine": SPINE,
	"chest": CHEST,
	"thigh.R": THIGH_R,
	"shin.R": SHIN_R,
	"foot.R": FOOT_R,
	"thigh.L": THIGH_L,
	"shin.L": SHIN_L,
	"foot.L": FOOT_L,
}

## Hueso -> yaw (giro lateral). Solo el pecho; el resto va en el plano sagital.
const YAW := {
	"chest": CHEST_YAW,
}

## Desplazamiento de la cadera en metros del mundo por pose (Kenshi baja
## 0.10-0.15 m respecto al bind durante el gesto).
const HIPS_DROP := [0.0, -0.075, -0.115, -0.145, 0.0]


## `skeleton_path` es la ruta del Skeleton3D RELATIVA a la raiz del
## AnimationPlayer (p. ej. "Skeleton3D" si el player cuelga del mismo nodo).
static func source_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[SRC_MARKS.size() - 1])
	if sk == null:
		push_error("BoneClip: skeleton nulo")
		return anim
	for bone_name in ANGLES:
		_add_bone_track(anim, sk, skeleton_path, String(bone_name), ANGLES[bone_name])
	_add_hips_track(anim, sk, skeleton_path)
	return anim


static func _add_bone_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		bone_name: String, angles: Array) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		push_warning("BoneClip: no existe el hueso " + bone_name)
		return
	var yaws: Array = YAW.get(bone_name, [])
	var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
	for i in angles.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]),
				_local_rotation(sk, bone, float(angles[i]), float(yaws[i]) if i < yaws.size() else 0.0))


## Track de POSICION de la cadera: sin el, la cadera no puede bajar (el resto de
## huesos solo giran). El value es la posicion LOCAL del hueso (respecto al
## padre), no el desplazamiento; lo calcula `BonePose.local_position`.
static func _add_hips_track(anim: Animation, sk: Skeleton3D, skeleton_path: String) -> void:
	var bone := sk.find_bone(BONE_HIPS)
	if bone < 0:
		push_warning("BoneClip: no existe el hueso " + BONE_HIPS)
		return
	var ti := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, BONE_HIPS]))
	for i in HIPS_DROP.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]),
				BP.local_position(sk, bone, Vector3(0.0, float(HIPS_DROP[i]), 0.0)))


## Rotacion local completa del hueso para un angulo sagital (y yaw) dado:
## `rest * R`. Es la misma composicion que `BonePose.local_basis`, asi el clip y
## el setter de referencia no pueden divergir.
static func _local_rotation(sk: Skeleton3D, bone: int, angle: float,
		yaw: float = 0.0) -> Quaternion:
	return BP.local_basis(sk, bone, angle, yaw).get_rotation_quaternion()


## Clip estatico de reposo (una sola clave por hueso, pose 0 del clip). Sirve
## para los luchadores que no atacan: asi todos usan el mismo camino (claves de
## hueso + AnimationPlayer) en vez de mezclar poses a mano.
##
## Lleva TAMBIEN el track de posicion de la cadera: si faltara, al volver del
## golpe al reposo la cadera se quedaria en la altura del ultimo clip (el
## AnimationPlayer no toca los tracks que la animacion no tiene).
static func rest_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = 1.0
	if sk == null:
		return anim
	var p := source_pose(0)
	var y := source_yaw(0)
	for bone_name in ANGLES:
		var bone := sk.find_bone(String(bone_name))
		if bone < 0:
			continue
		var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
		anim.track_insert_key(ti, 0.0,
				_local_rotation(sk, bone, float(p[bone_name]), float(y.get(bone_name, 0.0))))
	_add_hips_track(anim, sk, skeleton_path)
	# la clave 0 del track de cadera ya es la del reposo (HIPS_DROP[0] == 0),
	# pero se inserta una segunda al final para que la animacion sea continua
	var hips := sk.find_bone(BONE_HIPS)
	if hips >= 0:
		var ti2 := anim.get_track_count() - 1
		anim.track_insert_key(ti2, 1.0, BP.local_position(sk, hips, Vector3.ZERO))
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


## Angulos sagitales de una pose del clip de origen (sin retimear), por si otra
## herramienta necesita los mismos numeros sin pasar por el AnimationPlayer.
## Devuelve {nombre_de_hueso: angulo}.
static func source_pose(index: int) -> Dictionary:
	var i := clampi(index, 0, SRC_MARKS.size() - 1)
	var out := {}
	for bone_name in ANGLES:
		out[bone_name] = float(ANGLES[bone_name][i])
	return out


## Yaw de una pose del clip de origen. Devuelve {nombre_de_hueso: yaw}; los
## huesos que no giran lateralmente no aparecen.
static func source_yaw(index: int) -> Dictionary:
	var i := clampi(index, 0, SRC_MARKS.size() - 1)
	var out := {}
	for bone_name in YAW:
		out[bone_name] = float(YAW[bone_name][i])
	return out


## Desplazamiento de la cadera (metros del mundo) de una pose del clip de origen.
static func source_hips_drop(index: int) -> Vector3:
	var i := clampi(index, 0, SRC_MARKS.size() - 1)
	return Vector3(0.0, float(HIPS_DROP[i]), 0.0)


## Control del test A/B ciego: LAS MISMAS POSES, en el MISMO numero de marcas,
## repartidas por igual sobre la duracion medida. Sirve para aislar el efecto del
## retiming: si `measured` no se siente mejor que esto, el problema no es el
## reparto temporal.
##
## El numero de marcas se toma del retimer medido y no se fija a 5: cuando el
## clip medido termina en el impacto (`playback_s == impact_s`), el retimer tiene
## una marca menos y el control tambien. Si el control llevara la recuperacion, el
## A/B compararia contenido (clip recortado vs clip completo) ademas de tiempo.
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
