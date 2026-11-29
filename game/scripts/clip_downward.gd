class_name ClipDownward
extends RefCounted
## Tercer clip propio del M0: CORTE DESCENDENTE (la hoja sube por encima de la
## cabeza y cae hacia adelante, diagonal de derecha a izquierda).
##
## POR QUE EXISTE
## -------------
## `bone_clip.gd` (sagital) sube y baja el brazo por el plano del cuerpo con un
## recorrido corto de la mano (~0.36 m de la mano respecto al hombro) y
## `clip_lateral.gd` barre CRUZANDO el eje del cuerpo. La referencia medida
## (`katana_zangeki1`, MCA Extended, ver `docs/anim-retarget.md` §4 y
## `docs/anim-mods.md` §5.3) ensena un tercer plano: un descendente DIAGONAL que
## sube la mano 0.86 m sobre la cadera (la hoja a 2.45 m, por encima de la
## cabeza), la deja caer 0.87 m en 0.4 s y termina con la mano adelante y
## cruzada a +X. Este archivo es ese tercer clip, escrito con poses y constantes
## propias: de la referencia solo se usan numeros medidos (fracciones de tiempo,
## arcos y angulos), nunca sus keyframes ni su volcado (regla 1 de `CLAUDE.md`).
##
## QUE SE MIDIO DE `katana_zangeki1` (volcado local, ignorado por git)
## ------------------------------------------------------------------
## Re-medido sobre NUESTRO rig con `reference_clip.gd` (46 muestras, el mismo
## camino que `docs/anim-retarget.md` §4):
##   * duracion 1.875 s (46 muestras a 24 fps); clase **descendente**
##     (`source_profile.stroke_class`), `stroke_u` = +1.85 / -5.25 / +5.88 u.
##   * mano rel. cadera: x -0.41..+0.31, y -0.01..+0.86, z -0.68..+0.10.
##     El pico de altura (y 0.86) cae al **52.2 %** de la duracion y la
##     velocidad maxima (12.5 m/s) al **60.9 %**: el latigazo llega justo
##     despues del pico, que es lo que separa un descendente de un barrido.
##   * recorrido de la mano 3.39 m; desplazamiento maximo **0.745 m**;
##     arco vertical (rango y) **0.87 m**, el doble que el del clip sagital.
##   * codo **40.9..169.6 grados**: la guardia lo cierra a 41 grados (la hoja
##     recogida al hombro) antes del pico y lo abre a 170 en el impacto.
##   * cadera baja 0.227 m (0.805 -> 0.578); pies y 0.049..0.147 (rest 0.10).
##   * punta de la hoja: y 2.45 en el pico (por encima de la cabeza) y y -0.31
##     con z -0.25 en el golpe (barriendo abajo-adelante).
##
## QUE ES PROPIO (no viene del volcado)
## ------------------------------------
##   * las 5 poses y sus angulos, elegidos para este rig y su katana: la subida
##     la hacen el hombro (pitch -1.55 en el pico, -1.50 en el amago), el codo
##     (2.50 -> -1.55, ver abajo) y el yaw del hombro (-1.80 -> -0.60), no la
##     curva del mod;
##   * 12 tracks (los mismos del clip sagital, SIN clavicula) y el mismo esquema
##     de `rest.basis * R` y de `BonePose`;
##   * el pie se contragira (`FOOT = -(THIGH + SHIN)`) para quedarse plano, que
##     el mod no hace (no hay IK en ninguno de los dos);
##   * la recuperacion vuelve a la guardia del reposo, no al ultimo frame del
##     volcado (que termina con la hoja a media altura).
##
## CALIBRACION CONTRA LA REFERENCIA (carril AP, `docs/m0-clip-downward.md` §8)
## --------------------------------------------------------------------------
## La primera version fallaba la guardia (rodilla 38-60 grados frente a 56-113)
## y el amago (swing 170 frente a 117). Medido con `scripts/compare_clips.py`
## sobre `katana_zangeki1` retargeteado al MISMO rig:
##   * guardia: la sentadilla es simetrica (`SHIN = -2 x THIGH`), que es la unica
##     familia de poses que deja el tobillo bajo la cadera sin IK; con `THIGH`
##     0.80 la rodilla mide -92 grados y la cadera baja lo que acorta la pierna
##     (0.258 m), asi que el tobillo NO se mueve (deriva 0.002 m);
##   * amago: el codo va NEGATIVO (-1.55), o sea el antebrazo se pliega hacia
##     ARRIBA por detras del hombro: el humero se queda a 118 grados (la
##     referencia 117) y la mano sube igual a 0.76 m sobre la cadera. Con el codo
##     positivo habia que poner el humero casi vertical (-3.00) para subir la
##     mano, y el swing se iba a 170;
##   * impacto: mano en (0.19, 0.01, -0.32) [lateral, alto, adelante] en la pose
##     del clip de origen frente a (0.26, 0.00, -0.28) de la referencia y el
##     torso a -31 grados de yaw frente a -23 (antes -60).
##
## POSES (mismas marcas que los otros dos clips: el `Retimer` pone el pico en
## 0.55 x hesitate y el impacto en el `impact_s` medido):
##
##     t=0.00  reposo   guardia de katana (rodilla -57, cadera -0.10)
##     t=0.28  pico     la mano arranca arriba y a la DERECHA, codo cerrado (37 grados)
##     t=0.50  amago    la mano llega a su punto mas alto; aqui cae el `hesitate`
##     t=0.72  impacto  la mano cae ~0.76 m, cruza a +X y la hoja va adelante-abajo
##     t=1.00  recuperacion
##
## Convenio de signo (el mismo de `bone_clip.gd`, `clip_lateral.gd` y
## `docs/referencia-kenshi.md` §2.4): pitch positivo = el hueso va adelante. Para
## huesos que apuntan hacia arriba (`spine`, `chest`) eso significa que el
## positivo los echa ATRAS. El yaw positivo gira el torso hacia su derecha.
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

const BONE_SHOULDER := "upperarm.R"
const BONE_ELBOW := "forearm.R"
const BONE_WRIST := "hand.R"
const BONE_HIPS := "hips"

## Brazo que sube y cae. Los angulos salen de la geometria medida en la
## referencia (mano 0.86 m sobre la cadera en el pico, codo 41-170 grados):
##   * pico: el hombro va arriba-atras (pitch -1.55) y el codo se cierra 2.50 rad
##     (143 grados de flexion -> el medido queda en 37 grados), la guardia de
##     katana con la hoja recogida al hombro que mide la referencia.
##   * amago: el hombro se queda en -1.50 (swing medido 118: la referencia 117) y
##     el codo pasa a -1.55, que pliega el antebrazo hacia arriba por detras: la
##     mano sube a 0.76 m sobre la cadera y la hoja queda sobre la cabeza (punta
##     2.55 m). El codo recorre de +2.50 a -1.55 pasando por el brazo estirado en
##     el 40 % del clip (el latigazo de la subida), no girando por delante.
##   * impacto: el hombro cae a 1.02 y el codo se abre a 0.20 (el medido,
##     ~169 grados): la mano baja 0.76 m y queda adelante y cruzada.
const SHOULDER := [0.0, -1.55, -1.50, 1.02, 0.0]
const ELBOW := [0.0, 2.50, -1.55, 0.20, 0.0]
## Muneca: orienta la HOJA sin mover la mano. En el pico devuelve la hoja al
## plano vertical (si no, la flexion del codo la deja apuntando atras); en el
## amago el 0.00 (antes 3.60, con el codo positivo) la deja sobre la cabeza; en
## el impacto la lleva adelante-abajo, que es el plano del corte.
const WRIST := [0.40, 1.50, 0.00, -0.20, 0.40]

## Torso: se inclina adelante durante el gesto (Kenshi mantiene -22 grados) y
## deshace el coilado al golpear. `spine`/`chest` apuntan hacia arriba -> el
## pitch NEGATIVO los inclina adelante. Medido: -9 grados en la guardia, -25 en
## el amago y -27 en el impacto (referencia -10 / -25 / -29).
const SPINE := [-0.16, -0.14, -0.45, -0.50, -0.16]
const CHEST := [-0.08, -0.08, -0.22, -0.24, -0.08]

## Yaw (radianes) por hueso. + = coilado a la derecha (hombro derecho atras).
## El descendente diagonal sale de aqui: coilado en el pico/amago y cruzando en
## el impacto, como el giro medido del pecho en la referencia (-74 -> +62
## grados entre el 26 y el 65 % de la clip). En el impacto NO se pasa de -0.45:
## la referencia ya ha desenrollado a -23 grados de yaw de hombros y pasarse
## (antes -0.85) era el delta duro mas grande despues del paso.
const CHEST_YAW := [0.0, 0.95, 0.05, -0.45, 0.0]
const SPINE_YAW := [0.0, 0.30, 0.02, -0.16, 0.0]
## Yaw del hombro: con el torso coilado, es lo que deja la mano a la DERECHA
## (x < 0) en el pico sin bajar la hoja, y lo que la abre al cruzar en el
## impacto. Equivale a la rotacion interna del humero (~100 grados), que es lo
## que hace una guardia de katana. En el impacto va NEGATIVO (-0.45): con el
## brazo ya bajo, el yaw positivo devolvia la mano al lado derecho.
const SHOULDER_YAW := [0.0, -1.80, -0.60, -0.45, 0.0]

## Piernas: guardia de katana, sin paso. Sentadilla SIMETRICA (`SHIN = -2 x
## THIGH`) porque es la unica familia de poses que deja el tobillo debajo de la
## cadera sin IK: al doblar la rodilla la pierna se acorta y la cadera baja
## exactamente eso (`HIPS_DROP`), asi que el tobillo se queda a su altura de
## reposo y la planta plana por contragiro del pie. La referencia mide rodilla
## -56 (guardia) / -91 (amago) / -79 (impacto) y cadera -0.14 / -0.31 / -0.35;
## aqui -57 / -92 / -80 y -0.10 / -0.26 / -0.19 (el resto lo pide el pie).
const THIGH_R := [0.50, 0.80, 0.80, 0.70, 0.50]
const SHIN_R := [-1.00, -1.60, -1.60, -1.40, -1.00]
const THIGH_L := [0.50, 0.80, 0.80, 0.70, 0.50]
const SHIN_L := [-1.00, -1.60, -1.60, -1.40, -1.00]
## FOOT = -(THIGH + SHIN): misma receta que `bone_clip.gd` (planta plana).
const FOOT_R := [0.50, 0.80, 0.80, 0.70, 0.50]
const FOOT_L := [0.50, 0.80, 0.80, 0.70, 0.50]

## Hueso -> pitch (radianes) por pose. El orden fija el de los tracks.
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

## Hueso -> yaw por pose. El torso se enrola/desenrolla y el hombro lleva el
## brazo a la derecha; el resto solo tiene pitch.
const YAW := {
	"chest": CHEST_YAW,
	"spine": SPINE_YAW,
	BONE_SHOULDER: SHOULDER_YAW,
}

## Desplazamiento vertical de la cadera (metros) por pose: es exactamente lo que
## acorta la pierna al doblar la rodilla (0.85 x (1 - cos(THIGH))), asi que el
## tobillo no sube ni baja; sin componente horizontal (el clip esta en el sitio;
## la raiz horneada del mod se descarta, `docs/anim-retarget.md` §3.3).
const HIPS_DROP := [-0.104, -0.258, -0.258, -0.185, -0.104]


## Clip de origen (sin retimear) sobre `sk`. `skeleton_path` es la ruta del
## Skeleton3D relativa al AnimationPlayer.
static func source_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[SRC_MARKS.size() - 1])
	if sk == null:
		push_error("ClipDownward: skeleton nulo")
		return anim
	for bone_name in ANGLES:
		_add_bone_track(anim, sk, skeleton_path, String(bone_name), ANGLES[bone_name])
	_add_hips_track(anim, sk, skeleton_path)
	return anim


static func _add_bone_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		bone_name: String, pitches: Array) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		push_warning("ClipDownward: no existe el hueso " + bone_name)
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
		push_warning("ClipDownward: no existe el hueso " + BONE_HIPS)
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


## Clip de reposo con los mismos 12 tracks (para quien no ataca; sin el track de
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
## selector y el A/B puedan tratar los tres clips igual.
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
## `BoneClip.uniform_variant` y `ClipLateral.uniform_variant`.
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
