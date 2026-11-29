class_name ClipLateral
extends RefCounted
## Segundo clip propio del M0: CORTE LATERAL (barrido de derecha a izquierda).
##
## POR QUE EXISTE
## -------------
## `bone_clip.gd` es un golpe casi sagital: el brazo sube y baja por el plano del
## cuerpo y el unico eje lateral es un yaw de pecho de +-0.35 rad. La referencia
## medida dice que ese no es el unico corte: `katana_kiriharai` (MCA Extended,
## ver `docs/anim-mods.md` §5.3 y `docs/anim-retarget.md` §4.2) barre la mano de
## x = -0.70 a +0.19 m respecto a la cadera en 1.667 s, o sea CRUZA el eje del
## cuerpo. Este archivo es ese segundo clip, escrito con poses y constantes
## propias: de la referencia solo se usan numeros (fracciones de tiempo, arcos y
## angulos medidos), nunca sus keyframes ni su volcado (regla 1 de `CLAUDE.md`).
##
## QUE SE MIDIO DE `katana_kiriharai` (volcado local, ignorado por git)
## -------------------------------------------------------------------
##   * duracion 1.667 s; pico de la mano al 59.4 % y latigazo al 46.9 %
##     (`workshop_katana.csv`), es decir el barrido empieza ANTES del pico.
##   * `golpe_u` = +7.48 / -2.02 / +4.26 u (+x lateral, -y abajo, +z adelante en
##     Kenshi): el eje dominante es el lateral, no el descendente.
##   * medido sobre NUESTRO rig (40 muestras, el mismo camino de
##     `reference_clip.gd`): la mano va de x +0.19 a -0.70 m relativa a la cadera
##     (barrido 0.89 m, recorrido 3.04 m, velocidad maxima 10.6 m/s al 47.5 %);
##     el pico mas alto (y +0.67) cae al 59-60 %; el codo se queda en
##     69.4-158.1 grados y la cadera baja 0.24 m.
##   * la direccion del volcado es IZQUIERDA -> DERECHA (empieza con la mano
##     cruzada y el latigazo la lleva al lado derecho). Aqui se elige la
##     contraria, DERECHA -> IZQUIERDA, que es el corte cruzado natural de un
##     guerrero con katana en la derecha y la que ya insinua el yaw de
##     `bone_clip.gd` (+0.35 -> -0.35). Se conservan magnitud, reparto temporal y
##     angulos; se invierte el sentido, no se copia la curva.
##
## QUE ES PROPIO (no viene del volcado)
## ------------------------------------
##   * las 5 poses y sus angulos, elegidos para este rig: el barrido lo hacen
##     el yaw de `chest`/`spine`, el yaw de la clavicula y el del hombro, no una
##     copia de la curva del mod;
##   * el pie se contragira (`FOOT = -(THIGH + SHIN)`) para quedarse plano, que
##     el mod no hace (no hay IK en ninguno de los dos);
##   * 13 tracks (12 de `bone_clip.gd` + la clavicula) y el mismo esquema de
##     `rest.basis * R` y de `BonePose`.
##
## POSES (mismas marcas que el clip sagital: el `Retimer` pone el pico en
## 0.55 x hesitate y el impacto en el `impact_s` medido):
##
##     t=0.00  reposo
##     t=0.28  pico     la mano arriba y a la DERECHA (x < 0), hoja al cielo
##     t=0.50  amago    el cuerpo sigue coilado; aqui cae el `hesitate`
##     t=0.72  impacto  la mano ha CRUZADO a +X y va adelante
##     t=1.00  recuperacion
##
## Convenio de signo (el mismo de `bone_clip.gd` y de `docs/referencia-kenshi.md`
## §2.4): pitch positivo = el hueso va adelante. Para huesos que apuntan hacia
## arriba (`spine`, `chest`) eso significa que el positivo los echa ATRAS. El yaw
## positivo gira el torso hacia su derecha (el hombro derecho va atras), y en el
## brazo solo mueve la mano cuando el pitch ya lo ha sacado de la vertical.
##
## LIMITES: sin IK; el pie se queda plano por contragiro y la cadera solo baja.
## El agarre de la hoja es el fijo de `BoneAttachment3D`: el angulo de la hoja es
## el de la muneca, no el que mediria el mod.

const RT := preload("res://scripts/retiming.gd")
const BP := preload("res://scripts/bone_pose.gd")

## Instantes de las 5 poses dentro del clip de origen (segundos). El retiming
## los reubica; aqui solo definen la forma del clip sin retimear.
const SRC_MARKS := [0.0, 0.28, 0.50, 0.72, 1.00]

const POSE_NAMES := ["reposo", "pico", "amago", "impacto", "recuperacion"]

const BONE_CLAVICLE := "shoulder.R"
const BONE_SHOULDER := "upperarm.R"
const BONE_ELBOW := "forearm.R"
const BONE_WRIST := "hand.R"
const BONE_HIPS := "hips"

## Brazo que barre. Los angulos salen de la geometria medida en la referencia
## (la mano recorre 0.89 m en x y el codo se queda entre 69 y 158 grados):
##   * pico: el hombro va atras (pitch -0.70) y la mano a la DERECHA por dos
##     yaw (hombro -1.30 y antebrazo +0.90); el codo dobla 1.80 rad (103 grados)
##     y la muneca 1.50 pone la hoja vertical sobre la cabeza (punta y=2.08 m).
##   * amago: el mismo gesto con menos yaw (el barrido ya ha empezado); la hoja
##     sigue arriba (punta 2.11 m).
##   * impacto: pitch 1.10 y yaw -0.30 abren el brazo al otro lado (codo 151
##     grados) y la muneca 0.20 deja la hoja barriendo adelante-abajo.
const CLAVICLE := [0.0, 0.0, 0.0, 0.0, 0.0]
const SHOULDER := [0.0, -0.70, -0.40, 1.10, 0.0]
const ELBOW := [0.0, 1.80, 1.50, 0.50, 0.0]
const WRIST := [0.0, 1.50, 1.40, 0.20, 0.0]

## Torso: inclinacion adelante constante durante el gesto (Kenshi mantiene -22
## grados) y giro lateral grande, que es lo que hace el corte.
const SPINE := [0.0, -0.12, -0.16, -0.26, 0.0]
const CHEST := [0.0, -0.06, -0.08, -0.12, 0.0]

## Yaw (radianes) por hueso. El pecho y la espina dorsal giran el torso; la
## clavicula y el hombro suman alcance al cruzar. Signos: + coilado a la derecha
## (hombro derecho atras), - cruzando a la izquierda (hombro derecho adelante).
const CHEST_YAW := [0.0, 0.70, 0.45, -0.70, 0.0]
const SPINE_YAW := [0.0, 0.22, 0.14, -0.24, 0.0]
const CLAVICLE_YAW := [0.0, 0.10, 0.06, -0.40, 0.0]
## Yaw del antebrazo: con el codo muy doblado (1.8 rad en el pico) es lo que
## lleva la mano al lado derecho sin echarla atras; en el impacto solo acompana.
const ELBOW_YAW := [0.0, 0.90, 0.60, 0.30, 0.0]
const SHOULDER_YAW := [0.0, -1.30, -1.10, -0.30, 0.0]
## Yaw de la muneca: orienta la HOJA sin mover la mano. Sin el, el yaw acumulado
## del brazo en el impacto (chest -0.70 + spine -0.24 + clavicula -0.40 +
## hombro -0.30 = -1.64 rad) deja la hoja apuntando a la izquierda y ATRAS;
## +1.25 la devuelve adelante-izquierda, que es el plano del corte.
const WRIST_YAW := [0.0, -0.10, -0.05, 1.25, 0.0]

## Piernas: flexion ligera y constante, sin paso. Los tobillos se quedan a la
## altura del reposo y la planta plana por contragiro del pie.
const THIGH_R := [0.0, 0.24, 0.28, 0.34, 0.0]
const SHIN_R := [0.0, -0.48, -0.56, -0.68, 0.0]
const THIGH_L := [0.0, 0.20, 0.24, 0.28, 0.0]
const SHIN_L := [0.0, -0.48, -0.56, -0.64, 0.0]
## FOOT = -(THIGH + SHIN): misma receta que `bone_clip.gd` (planta plana).
const FOOT_R := [0.0, 0.24, 0.28, 0.34, 0.0]
const FOOT_L := [0.0, 0.28, 0.32, 0.36, 0.0]

## Hueso -> pitch (radianes) por pose. El orden fija el de los tracks.
const ANGLES := {
	BONE_CLAVICLE: CLAVICLE,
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

## Hueso -> yaw por pose. Cinco huesos giran lateralmente: el torso, la
## clavicula, el hombro y el antebrazo que barren, y la muneca (que orienta la
## hoja). El resto solo tiene pitch.
const YAW := {
	"chest": CHEST_YAW,
	"spine": SPINE_YAW,
	BONE_CLAVICLE: CLAVICLE_YAW,
	BONE_SHOULDER: SHOULDER_YAW,
	BONE_WRIST: WRIST_YAW,
	BONE_ELBOW: ELBOW_YAW,
}

## Desplazamiento vertical de la cadera (metros) por pose: una sentadilla corta
## para que el barrido tenga base. Sin componente horizontal: el clip esta en el
## sitio (la raiz horneada del mod se descarta, `docs/anim-retarget.md` §3.3).
const HIPS_DROP := [0.0, -0.05, -0.06, -0.08, 0.0]


## Clip de origen (sin retimear) sobre `sk`. `skeleton_path` es la ruta del
## Skeleton3D relativa al AnimationPlayer.
static func source_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[SRC_MARKS.size() - 1])
	if sk == null:
		push_error("ClipLateral: skeleton nulo")
		return anim
	for bone_name in ANGLES:
		_add_bone_track(anim, sk, skeleton_path, String(bone_name), ANGLES[bone_name])
	_add_hips_track(anim, sk, skeleton_path)
	return anim


static func _add_bone_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		bone_name: String, pitches: Array) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		push_warning("ClipLateral: no existe el hueso " + bone_name)
		return
	var yaws: Array = YAW.get(bone_name, [])
	var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
	for i in pitches.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]),
				_local_rotation(sk, bone, float(pitches[i]),
						float(yaws[i]) if i < yaws.size() else 0.0))


## Track de POSICION de la cadera: el value es la posicion LOCAL del hueso
## (rest + desplazamiento), no el desplazamiento (misma trampa que en
## `bone_clip.gd`; lo resuelve `BonePose.local_position`).
static func _add_hips_track(anim: Animation, sk: Skeleton3D, skeleton_path: String) -> void:
	var bone := sk.find_bone(BONE_HIPS)
	if bone < 0:
		push_warning("ClipLateral: no existe el hueso " + BONE_HIPS)
		return
	var ti := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, BONE_HIPS]))
	for i in HIPS_DROP.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]),
				BP.local_position(sk, bone, Vector3(0.0, float(HIPS_DROP[i]), 0.0)))


## Rotacion local completa del hueso: `rest * R` (pitch sagital + yaw vertical),
## exactamente la misma composicion que `BonePose.local_basis`. Nunca se usa
## `set_bone_pose_rotation` (rompe la jerarquia, ver `bone_pose.gd`).
static func _local_rotation(sk: Skeleton3D, bone: int, pitch: float,
		yaw: float = 0.0) -> Quaternion:
	return BP.local_basis(sk, bone, pitch, yaw).get_rotation_quaternion()


## Clip de reposo con los mismos 13 tracks (para quien no ataca; sin el track de
## cadera la pelvis se quedaria a la altura del ultimo clip).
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
				_local_rotation(sk, bone, float(p[bone_name]),
						float(y.get(bone_name, 0.0))))
	_add_hips_track(anim, sk, skeleton_path)
	var hips := sk.find_bone(BONE_HIPS)
	if hips >= 0:
		var ti2 := anim.get_track_count() - 1
		anim.track_insert_key(ti2, 1.0, BP.local_position(sk, hips, Vector3.ZERO))
	return anim


## Clip retimeado a una tecnica. Devuelve {anim, source, retimer, duration,
## valid, skeleton_path}: la misma forma que `BoneClip.build` para que el
## selector y el A/B puedan tratar los dos clips igual.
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


## Pitch de una pose del clip de origen: {hueso: radianes}.
static func source_pose(index: int) -> Dictionary:
	var i := clampi(index, 0, SRC_MARKS.size() - 1)
	var out := {}
	for bone_name in ANGLES:
		out[bone_name] = float(ANGLES[bone_name][i])
	return out


## Yaw de una pose del clip de origen: {hueso: radianes}.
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


## Control del A/B ciego: las MISMAS poses repartidas por igual sobre la
## duracion medida. Aisla el efecto del retiming, igual que
## `BoneClip.uniform_variant`.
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
