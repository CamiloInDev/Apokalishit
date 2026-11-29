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
## `docs/referencia-kenshi.md` §8 y recalibrado en `docs/m0-clip-sagital.md`:
##
##     t=0.00  rest     (guardia de katana: rodilla -57, cadera -0.104)
##     t=0.30  peak     (PICO del coilado: el arma ya esta arriba, swing 89)
##     t=0.50  coast    (la mano ya baja adelante; aqui cae el `hesitate point`)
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
## Que cambio en la segunda pasada (historial, doc §6 de la referencia):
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
## La tercera pasada (carril AU) rehace pose y postura con las mismas recetas del
## descendente y del lateral; los numeros y el porque estan abajo.
##
## CALIBRACION CONTRA LA REFERENCIA (carril AU, `docs/m0-clip-sagital.md`)
## ----------------------------------------------------------------------
## Misma receta que funciono en el descendente (`docs/m0-clip-downward.md` §8) y
## en el lateral (`docs/m0-clip-lateral.md` §6), medida con
## `scripts/compare_clips.py` sobre `katana_zangeki1` retargeteado al MISMO rig:
##   * guardia: sentadilla SIMETRICA (`SHIN = -2 x THIGH`, `FOOT = THIGH`,
##     `HIPS_DROP = 0.85 x (1 - cos THIGH)`): la rodilla mide -57 grados (la
##     referencia -56) y la cadera baja 0.104 m (antes 0.000) sin mover el
##     tobillo (deriva 0 m);
##   * pico: el hombro va a +1.72 con el codo plegado 2.60 y yaw -0.80 -> swing
##     89 grados (la referencia 89 en su punto equivalente, el 33 % del clip) y
##     la mano sube 0.63 m sobre la cadera; antes el pico se quedaba en swing 62.
##     El humero apunta ADELANTE en todo el gesto (+1.72 -> +1.40 -> +1.10): el
##     brazo no pasa por el reposo, asi que el swing no hace un pozo a mitad de
##     clip (con el pico "arriba-atras" caia a 4.8 grados en el 50 % y el p95 se
##     iba a 92.85; asi se queda en 53.30);
##   * amago (aqui cae el `hesitate`): la mano ya esta ADELANTE y bajando
##     (0.31 m de alto, 0.59 m por delante, swing 49) porque la referencia en su
##     `hesitate` ya va por la mitad de la bajada: su mano esta a 0.26 m de alto
##     y 0.68 m por delante. Antes la mano estaba ATRAS (z +0.08);
##   * torso: se inclina -6 grados en el pico y -25/-29 en el amago y el impacto
##     (referencia -6.0/-25.2/-28.9) y el yaw se recorta: +65 en el pico y
##     -18/-23 en el amago y el impacto (referencia +67.9/-17.9/-22.9). Antes el
##     yaw del impacto era -19 pero el del amago +8 (se desenrollaba tarde);
##   * impacto: el codo se EXTIENDE (-0.20 -> 11.5 grados medidos, referencia 15)
##     y el hombro va a 1.10 con yaw -0.75: la mano queda 0.05 m sobre la cadera,
##     0.23 por delante y 0.17 a la izquierda (referencia 0.00/0.16/0.26) con
##     swing 47 (referencia 49).
## Los limites (paso, ancho de pies, brazo corto) siguen donde estaban: la
## referencia patina al quitarle la raiz y el ancho pide rotacion sobre el eje de
## avance, que `BonePose` no tiene.
##
## El cuerpo acompana (torso + piernas). El pie se contragira para quedarse plano
## (`FOOT = -(THIGH + SHIN)`): sin eso, con la rodilla a -1.05 rad la punta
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
## Hombro/codo salen de la referencia en cada marca (carril AU): el pico sube el
## humero ADELANTE (+1.72, swing 89) con el codo plegado 2.60; el amago (aqui cae
## el `hesitate`) ya va bajando con el hombro a 1.40 y el codo a 1.00 (swing 49,
## codo 57: la referencia 49/54); el impacto extiende el codo (-0.20 -> 11.5
## grados, la referencia 15) con el hombro a 1.10 (swing 47, la referencia 49).
const SHOULDER := [0.0, 1.72, 1.40, 1.10, 0.0]
const ELBOW := [0.0, 2.60, 1.00, -0.20, 0.0]
## Muneca: NO se usa para mover la mano (eso lo hacen hombro y codo), sino para
## orientar la HOJA. La katana cuelga del hueso de la mano y en el rest apunta
## 40 grados por delante de la vertical hacia abajo (medido en el rig, eje +Y del
## `BoneAttachment3D`). Medido en `test_bone_clip.gd`: con 3.25 la punta queda en
## y 1.65 en el pico (por encima de la cabeza), con 0.50 en y 0.63 / z -0.91 en
## el impacto (barriendo adelante) y con 0.40 en la guardia la punta no atraviesa
## el suelo aunque la cadera baje 0.104 m.
const WRIST := [0.40, 3.25, 0.90, 0.50, 0.40]

## Torso. `spine`/`chest` apuntan hacia arriba -> su angulo positivo inclina
## hacia atras; Kenshi ataca con el torso -22 grados desde el amago, asi que aqui
## van negativos en todo el gesto. Medido: -9 grados en la guardia (referencia
## -10.7), -6 en el pico (referencia -6.0), -25 en el amago (referencia -25.2) y
## -29 en el impacto (referencia -28.9); antes eran 0 / -11 / -14 / -16.
const SPINE := [-0.16, -0.11, -0.42, -0.48, -0.16]
const CHEST := [-0.08, -0.05, -0.21, -0.24, -0.08]
## Giro lateral (yaw, radianes) del pecho: +0.85 en el pico (el hombro derecho va
## atras, como la referencia +68 grados) pasa a -0.24 en el amago y -0.30 en el
## impacto (referencia -17.9/-22.9): el torso se desenrolla ENTRE el pico y el
## `hesitate`, que es lo que hace el mod. Antes el amago iba +0.15 y el impacto
## -0.35: el desenrollo llegaba tarde (delta +26 en el `hesitate`).
const CHEST_YAW := [0.0, 0.85, -0.24, -0.30, 0.0]
const SPINE_YAW := [0.0, 0.28, -0.08, -0.10, 0.0]
## Yaw del hombro: equivale a la rotacion interna del humero. En el pico (-0.80)
## deja la mano a la derecha (x -0.14); en el amago y el impacto la abre al cruzar
## (-0.30 / -0.75), que es lo que deja la hoja barriendo a +X en el golpe (punta
## x +1.18).
const SHOULDER_YAW := [0.0, -0.80, -0.30, -0.75, 0.0]

## Piernas. Guardia de katana, sin paso. Sentadilla SIMETRICA (`SHIN = -2 x
## THIGH`, `FOOT = THIGH`) en la guardia y, en el gesto, la misma receta pero con
## el paso: el muslo y la pantorrilla se resuelven para que las DOS piernas
## acorten lo mismo (si no, el pie que menos flexiona se hunde). La referencia
## mide rodilla -56 (guardia) / -92 (pico) / -91 (amago) / -79 (impacto) y cadera
## -0.15 / -0.37 / -0.31 / -0.35; aqui -57 / -86 / -88 / -79 y -0.104 / -0.241 /
## -0.269 / -0.240 (el resto lo pide el pie y el paso).
const THIGH_R := [0.494, 0.945, 1.073, 1.054, 0.494]
const SHIN_R := [-1.000, -1.500, -1.536, -1.379, -1.000]
const THIGH_L := [0.494, 0.227, 0.272, 0.267, 0.494]
const SHIN_L := [-1.000, -1.328, -1.434, -1.354, -1.000]
## FOOT = -(THIGH + SHIN): mantiene la planta plana (la punta no se hunde).
## Medido: la punta queda a 0.044 m en las cinco poses.
const FOOT_R := [0.506, 0.555, 0.463, 0.325, 0.506]
const FOOT_L := [0.506, 1.102, 1.162, 1.086, 0.506]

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

## Hueso -> yaw (giro lateral): el torso se enrola y desenrolla y el hombro lleva
## el brazo; las piernas y el codo van solo en el plano sagital.
const YAW := {
	"chest": CHEST_YAW,
	"spine": SPINE_YAW,
	BONE_SHOULDER: SHOULDER_YAW,
}

## Desplazamiento vertical de la cadera en metros del mundo por pose: es
## exactamente lo que acortan las dos piernas (0.85 x (1 - cos) de cada tramo),
## asi que los tobillos se quedan a 0.10 m (su altura de reposo). Sin componente
## horizontal (la raiz horneada del mod se descarta, `docs/anim-retarget.md`
## §3.3): el paso lo dan los muslos, no la cadera.
const HIPS_DROP := [-0.104, -0.241, -0.269, -0.240, -0.104]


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
