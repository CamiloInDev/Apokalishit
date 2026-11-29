class_name ClipCombo
extends RefCounted
## Cuarto clip propio del M0: COMBO DESCENDENTE DE DOS TIEMPOS (`downward combo`).
##
## POR QUE EXISTE
## -------------
## El A/B ciego salio sin evidencia (9/9, p = 1.0) porque las 82 tecnicas se
## reparten entre TRES clips y solo cambia el tiempo: `Downward combo` usaba el
## mismo clip descendente que `Downward cut`. La referencia medida
## (`downward-combo.json`, volcado OGRE local e ignorado por git) ensena dos
## golpes encadenados en 1.733 s: la mano sube (pico al 29 %), CAE (primer corte
## al ~53 %), VUELVE a subir (pico al 76 %) y cae otra vez (segundo corte al
## ~89 %). Este archivo es ese cuarto clip, escrito con poses y constantes
## propias: de la referencia solo se usan numeros medidos (fracciones de tiempo,
## arcos y angulos), nunca sus keyframes ni su volcado (regla 1 de `CLAUDE.md`).
##
## QUE SE MIDIO DE `downward combo`
## --------------------------------
## 45 muestras de cinematica directa sobre el volcado (unidades Kenshi a 0.1 m,
## ya pasadas al convenio del rig M0: x derecha negativa, +y arriba, -z
## adelante). La mano va relativa a la cadera:
##   * altura: 0.14 (0 %) -> **0.92 (29 %)** -> 0.22 (56 %) -> **1.00 (76 %)**
##     -> 0.17 (89 %) -> 0.15; arco de **0.86 m**, recorrido 5.53 m.
##   * lateral: -0.67..+0.14 (barrido 0.80 m); el primer corte es el que cruza
##     (de -0.33 a +0.13) y el segundo cae casi centrado (-0.15).
##   * avance: +0.58 al empezar (la referencia arranca con la hoja adelante, al
##     final de otro tajo), ~0.00 en los dos picos y +0.52 / +0.62 en los cortes.
##   * codo 25..133 grados, humero 14..131 de swing; rodilla -1..-75 y cadera
##     -0.07..+0.01 (la referencia se agacha y se levanta, no baja como un
##     descendente normal); ancho de pies 0.11..0.30 (da un paso).
##   * yaw de hombros +44 en el primer corte y -24 en el primer pico (68 de
##     giro); el segundo golpe va casi recto (de 0 a +1): es un tajo vertical,
##     no un cruce.
##   * `Downward combo` en el CSV: hesitate 0.578 s, **impact_s 0.762**,
##     **impact2_s 1.222**, playback 1.444, `combo_hits = 2`, eventos `Attack`
##     (0.578) y `Attack 2` (0.939). La linea de tiempo del juego cobra UN
##     impacto (0.762) y el segundo es visual: el clip se autolimita a
##     `impact2_s` para que la segunda hoja caiga donde el FCS la mide.
##
## QUE ES PROPIO (no viene del volcado)
## ------------------------------------
##   * las 7 poses distintas (la guardia se repite al final, 8 claves) y sus
##     angulos, elegidos para este rig y su katana: el combo lo hacen el hombro,
##     el codo y el yaw del torso, no la curva del mod;
##   * **13 tracks** (los 12 del descendente + la clavicula, como el lateral),
##     con el mismo esquema de `rest.basis * R` y de `BonePose`;
##   * el pie se contragira (`FOOT = -(THIGH + SHIN)`) para quedarse plano, que
##     el mod no hace (no hay IK en ninguno de los dos);
##   * **el ritmo del combo lo pone `retimer_for`, no `Retimer.from_technique`**:
##     con 8 marcas, el retimer de la familia solo mapearia las 4 primeras y
##     recortaria el segundo golpe. Ver `retimer_for`.
##
## POSES (8 claves, 7 poses distintas; el `Retimer` reubica las marcas):
##
##     t=0.00  reposo     guardia de katana (rodilla -57, cadera -0.10)
##     t=0.24  pico uno   la mano arriba y a la DERECHA, codo cerrado, hoja al cielo
##     t=0.40  amago      la mano en su punto mas alto del PRIMER tiempo (hesitate)
##     t=0.56  corte uno  la mano cae, cruza a +X y va adelante (impact_s)
##     t=0.68  rebote     recogida: la hoja sube por delante (punta 1.94 m) con
##                        el codo plegado y la rodilla absorbe (la cadera toca
##                        fondo aqui); el torso empieza a reenrollarse
##     t=0.82  pico dos   segundo amague, mas alto y mas centrado; la hoja al cielo
##     t=0.94  corte dos  segundo tajo, casi vertical y centrado (impact2_s)
##     t=1.00  recuperacion (la misma guardia del reposo)
##
## Convenio de signo (el mismo de `bone_clip.gd`, `clip_lateral.gd` y
## `docs/referencia-kenshi.md` §2.4): pitch positivo = el hueso va adelante. Para
## huesos que apuntan hacia arriba (`spine`, `chest`) eso significa que el
## positivo los echa ATRAS. El yaw positivo gira el torso hacia su derecha.
##
## LIMITES: sin IK; el pie se queda plano por contragiro y la cadera solo baja.
## El agarre de la hoja es el fijo de `BoneAttachment3D`: el angulo de la hoja es
## el de la muneca, no el que mediria el mod. La interpretacion de la referencia
## (cinematica directa sobre el volcado OGRE, sin malla) mide la MANO, no la
## punta de la hoja.

const RT := preload("res://scripts/retiming.gd")
const BP := preload("res://scripts/bone_pose.gd")

## Instantes de las 8 claves dentro del clip de origen (segundos). El retiming
## las reubica; aqui solo definen la forma del clip sin retimear.
const SRC_MARKS := [0.0, 0.24, 0.40, 0.56, 0.68, 0.82, 0.94, 1.00]

## Corte del clip para una tecnica de UN solo golpe: se conserva el primer tajo
## mas 40 ms de seguimiento y se descarta el segundo tiempo (el `Retimer` corta
## en la ultima marca de origen). Asi una tecnica de `combo_hits = 1` no gana un
## segundo golpe por usar este clip.
const SINGLE_END := 0.60

const POSE_NAMES := ["reposo", "pico_uno", "amago", "corte_uno", "rebote",
		"pico_dos", "corte_dos", "recuperacion"]

## Indices de las dos claves que son los golpes (los usa el test y el encaje con
## `combo_hits = 2`).
const BEAT_ONE := 3
const BEAT_TWO := 6

const BONE_CLAVICLE := "shoulder.R"
const BONE_SHOULDER := "upperarm.R"
const BONE_ELBOW := "forearm.R"
const BONE_WRIST := "hand.R"
const BONE_HIPS := "hips"

## Clavicula: solo lleva yaw. Acompana al hombro en el coilado (+0.12 en el
## pico uno) y vuelve casi a cero en los cortes (-0.05), como en
## `clip_lateral.gd` (una clavicula que subiera pediria un eje que `BonePose`
## no compone).
const CLAVICLE_YAW := [0.0, 0.12, 0.06, -0.05, -0.05, 0.10, -0.05, 0.0]

## Brazo del combo. El primer tiempo copia la geometria medida del descendente
## (pico 0.92 sobre la cadera con el codo cerrado; amago 0.76 m en nuestro rig,
## que tiene 0.11 m menos de brazo que Kenshi). El **rebote** recoge el golpe
## SUBIENDO la hoja por delante (mano a 0.25 m sobre la cadera,
## punta a 1.94 m) con el codo plegado 2.20: es la recogida hacia el segundo
## amague, y la rodilla absorbe (es el punto mas bajo de la cadera). El segundo
## pico sube MAS que el primero (la referencia mide 1.00 frente a 0.92) con el
## hombro mas atras (-1.58), el codo plegado -1.50 y la muneca -0.55: la punta
## llega a 2.66 m. El segundo corte es mas vertical: el hombro cae a 1.10, el
## torso cruza solo -0.08 rad y la punta barre adelante hasta z -1.27.
const SHOULDER := [0.0, -1.52, -1.48, 1.02, -1.00, -1.58, 1.10, 0.0]
const ELBOW := [0.0, 2.45, -1.55, 0.20, 2.20, -1.50, 0.15, 0.0]
const WRIST := [0.40, 1.50, 0.35, -0.30, 1.20, -0.55, -0.20, 0.40]

## Torso: se inclina en el primer amague (-0.45 en `spine`) y deshace el coilado
## en el primer corte (-0.50). En el rebote vuelve a erguirse un poco (-0.30)
## porque la hoja se recoge arriba, y en el segundo corte se inclina otra vez
## (-0.52) pero con menos giro: el segundo tajo es un hachazo vertical.
const SPINE := [-0.16, -0.14, -0.45, -0.50, -0.30, -0.12, -0.52, -0.16]
const CHEST := [-0.08, -0.08, -0.22, -0.24, -0.14, -0.06, -0.26, -0.08]

## Yaw: DOS coilados y DOS desenrollos, que es lo que hace que se lea como
## combo. El primero gira fuerte (+0.85 en el pico) y cruza a -0.50; el segundo
## es mas corto (+0.40) y el tajo cae casi centrado (-0.08), como la referencia
## (68 grados de hombros en el primero, 1 en el segundo).
const CHEST_YAW := [0.0, 0.85, 0.05, -0.50, -0.22, 0.40, -0.08, 0.0]
const SPINE_YAW := [0.0, 0.28, 0.02, -0.18, -0.08, 0.14, -0.03, 0.0]
## El hombro lleva el brazo a la derecha en los amagos (yaw negativo) y lo abre
## al cruzar en el primer corte; en el segundo el yaw del hombro solo acompana.
const SHOULDER_YAW := [0.0, -1.75, -0.60, -0.45, -0.15, -1.10, -0.35, 0.0]
## Muneca: orienta la hoja. En los picos la devuelve al plano vertical; en los
## cortes la lleva adelante-abajo (el agarre es fijo, ver los limites).
const WRIST_YAW := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]

## Piernas: guardia de katana, sin paso, sentadilla SIMETRICA (`SHIN = -2 x
## THIGH`) y `HIPS_DROP` = 0.85 x (1 - cos THIGH), que es lo que acorta la
## pierna: el tobillo no se mueve y el pie se queda plano con `FOOT = THIGH`.
## El rebote es el punto mas bajo (THIGH 0.86 -> rodilla -98 grados, cadera
## -0.296 m): el cuerpo absorbe el primer golpe antes de volver a subir.
const THIGH_R := [0.50, 0.80, 0.80, 0.70, 0.86, 0.74, 0.68, 0.50]
const SHIN_R := [-1.00, -1.60, -1.60, -1.40, -1.72, -1.48, -1.36, -1.00]
const THIGH_L := [0.50, 0.80, 0.80, 0.70, 0.86, 0.74, 0.68, 0.50]
const SHIN_L := [-1.00, -1.60, -1.60, -1.40, -1.72, -1.48, -1.36, -1.00]
const FOOT_R := [0.50, 0.80, 0.80, 0.70, 0.86, 0.74, 0.68, 0.50]
const FOOT_L := [0.50, 0.80, 0.80, 0.70, 0.86, 0.74, 0.68, 0.50]

## Hueso -> pitch (radianes) por clave. El orden fija el de los tracks.
const ANGLES := {
	BONE_CLAVICLE: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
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

## Hueso -> yaw por clave. Cinco huesos giran lateralmente: el torso (2), la
## clavicula, el hombro y la muneca.
const YAW := {
	BONE_CLAVICLE: CLAVICLE_YAW,
	"chest": CHEST_YAW,
	"spine": SPINE_YAW,
	BONE_SHOULDER: SHOULDER_YAW,
	BONE_WRIST: WRIST_YAW,
}

## Desplazamiento vertical de la cadera (metros) por clave: exactamente lo que
## acorta la pierna al doblar la rodilla (0.85 x (1 - cos THIGH)). Sin componente
## horizontal: el clip esta en el sitio (la raiz horneada del mod se descarta,
## `docs/anim-retarget.md` §3.3).
const HIPS_DROP := [-0.104, -0.258, -0.258, -0.185, -0.296, -0.222, -0.189, -0.104]


## Clip de origen (sin retimear) sobre `sk`. `skeleton_path` es la ruta del
## Skeleton3D relativa al AnimationPlayer.
static func source_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[SRC_MARKS.size() - 1])
	if sk == null:
		push_error("ClipCombo: skeleton nulo")
		return anim
	for bone_name in ANGLES:
		_add_bone_track(anim, sk, skeleton_path, String(bone_name), ANGLES[bone_name])
	_add_hips_track(anim, sk, skeleton_path)
	return anim


static func _add_bone_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		bone_name: String, pitches: Array) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		push_warning("ClipCombo: no existe el hueso " + bone_name)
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
		push_warning("ClipCombo: no existe el hueso " + BONE_HIPS)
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


## Retimer del combo: 8 marcas, DOS golpes.
##
## `Retimer.from_technique` solo mapea las 4 primeras marcas de un clip de 5+ y
## recorta el resto, que en este clip seria tirar el segundo golpe. Aqui:
##
##     origen   destino
##     0.00  -> 0
##     0.24  -> 0.55 x hesitate       (pico del primer amague, politica del FCS)
##     0.40  -> hesitate
##     0.56  -> impact_s              (PRIMER corte: el que cobra el juego)
##     0.68  -> impact + 0.30 x hueco (rebote / recogida)
##     0.82  -> impact + 0.70 x hueco (pico del segundo amague)
##     0.94  -> impact2_s             (SEGUNDO corte)
##     1.00  -> playback_s
##
## con `hueco = impact2_s - impact_s`. Solo se usa si la tecnica declara
## `combo_hits >= 2` y su `impact2_s` cae de verdad entre el impacto y el final
## (`is_combo`): el segundo golpe es un dato del FCS, no un adorno.
##
## Si no, el clip se recorta a su PRIMER tiempo (`SINGLE_END`): 5 marcas con el
## corte en `impact_s` y el seguimiento en `playback_s`, sin segundo golpe. Y si
## la tecnica se acaba en el impacto (`playback_s == impact_s`, como `Cut left`)
## quedan 4 marcas y el clip dura lo que el impacto.
static func is_combo(tech: Dictionary) -> bool:
	var p: Dictionary = tech.get("phases", {})
	var impact := float(p.get("impact_s", 0.0))
	var impact2 := float(p.get("impact2_s", 0.0))
	var playback := float(tech.get("playback_s", 0.0))
	return int(tech.get("combo_hits", 1)) >= 2 \
			and impact2 > impact + 0.02 and impact2 < playback - 0.001


static func retimer_for(tech: Dictionary) -> Retimer:
	var p: Dictionary = tech.get("phases", {})
	var hesitate := maxf(float(p.get("hesitate_s", 0.0)), 0.001)
	var impact := float(p.get("impact_s", hesitate + 0.001))
	if impact <= hesitate + 0.001:
		impact = hesitate + 0.001
	var playback := float(tech.get("playback_s", impact))
	if playback <= impact + 0.001:
		playback = impact
	if not is_combo(tech):
		var src := [SRC_MARKS[0], SRC_MARKS[1], SRC_MARKS[2], SRC_MARKS[3]]
		var dst := [0.0, hesitate * RT.PEAK_OF_HESITATE, hesitate, impact]
		if playback > impact + 0.002:
			src.append(SINGLE_END)
			dst.append(playback)
		return RT.new(src, dst)
	var impact2 := float(p.get("impact2_s", impact))
	var gap := impact2 - impact
	return RT.new(SRC_MARKS, [
		0.0,
		hesitate * RT.PEAK_OF_HESITATE,
		hesitate,
		impact,
		impact + 0.30 * gap,
		impact + 0.70 * gap,
		impact2,
		playback,
	])


## Clip retimeado a una tecnica. Devuelve {anim, source, retimer, duration,
## valid, skeleton_path}: la misma forma que `BoneClip.build` y `ClipLateral.build`
## para que el selector y el A/B puedan tratar los cuatro clips igual.
static func build(sk: Skeleton3D, skeleton_path: String, tech: Dictionary) -> Dictionary:
	var retimer := retimer_for(tech)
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
