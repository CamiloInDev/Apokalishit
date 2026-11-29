class_name ClipBigchop
extends RefCounted
## Cuarto clip propio del M0: GOLPE PESADO POR ENCIMA DE LA CABEZA
## (`bigchopv2`, la animacion de `heavy downcut v2`).
##
## POR QUE EXISTE
## -------------
## El A/B ciego de M0 salio sin evidencia (9/9, p = 1.0) porque las 82 tecnicas
## usaban tres clips que comparten el mismo reparto de fases y el mismo esqueleto
## de gesto: subir, amagar y bajar en 5 poses. La tecnica mas lenta y pesada de
## la base (`heavy downcut v2`, 2.024 s de playback) pide OTRO ritmo: el arma se
## echa ATRAS (el torso se arquea hacia atras, no hacia adelante), el pico de la
## mano llega al 30 % del clip, el impacto al 45 % y la recuperacion ocupa el
## 55 % restante. Ese es el gesto que este archivo escribe con poses propias: de
## la referencia solo se usan numeros medidos (fracciones de tiempo, angulos,
## arcos), nunca sus keyframes ni su volcado (regla 1 de `CLAUDE.md`).
##
## QUE SE MIDIO DE `bigchopv2` (volcado local, ignorado por git)
## -------------------------------------------------------------
## `re/kenshi/reference/bigchopv2.json` + `medidas.json` (`scripts/
## ogre_measure.py`), sobre el esqueleto de Kenshi y en unidades de 0.1 m:
##   * duracion 2.833 s; `heavy downcut v2` la juega a 1.4x -> playback 2.024 s.
##   * `hesitate` al **20 %** (t 0.567 s), pico de la mano al **30 %**
##     (`peak_frac` 0.30, t 0.85), **impacto al 45 %** (t 1.275) y `reach` al
##     74 %. La recuperacion es la mitad del clip (45 % -> 100 %).
##   * torso: **+6.1 grados de inclinacion en el amago (hacia ATRAS)** y
##     **-22.2 en el impacto** (hacia adelante): 28 grados de latigazo. Es el
##     unico corte medido que se arquea hacia atras antes de golpear.
##   * brazo derecho: humero de +21.7 (reposo) a **-108.7 grados en el pico**
##     (~130 de swing 3D) y +8.3 en el impacto; codo casi recto al golpear.
##   * muneca rel. hombro: **(-0.16, +0.32, -0.06) m en el pico** (las dos manos
##     por encima del hombro) y **(+0.10, -0.49, +0.17) en el impacto**: la
##     mano cae **0.81 m** y la hoja termina baja y adelante.
##   * pelvis: baja 0.13 m y **avanza 2.32 m** (raiz horneada, se descarta) con
##     el muslo derecho a +58 grados y el izquierdo a -11 en el impacto (lunge).
##
## QUE ES PROPIO (no viene del volcado)
## ------------------------------------
##   * **6 poses** (una mas que los otros tres clips): el asentamiento existe
##     porque el golpe pesado no vuelve a la guardia: se queda abajo medio clip.
##     El `Retimer` de este clip mapea las 6 marcas a
##     0 / 0.55 x hesitate / hesitate / impact / mitad de la recuperacion /
##     playback (ver `build`), asi que la subida es corta y la vuelta, lenta.
##   * **13 tracks** (los 12 del descendente + la clavicula, como el lateral):
##     la clavicula lleva el hombro derecho atras en la carga y adelante al
##     cruzar; sin ella el brazo no llega a la vertical.
##   * **cadera con avance** (no solo descenso): la pelvis se va 7 cm atras en
##     el amago y 5 cm adelante en el impacto, y las piernas se resuelven con la
##     cadena de 2 segmentos (`THIGH`/`SHIN`/`FOOT`) para que **el tobillo no se
##     mueva**: es un paso de peso en el sitio, no un paso de verdad (no hay IK
##     de punta).
##   * el pie se contragira para quedarse plano (`FOOT`), como en los otros tres.
##
## POSES (6 marcas; el `Retimer` pone el pico en 0.55 x hesitate, el amago en
## el hesitate, el impacto en el `impact_s` y el asentamiento a mitad de la
## recuperacion):
##
##     t=0.00  reposo        guardia de katana (rodilla -57, cadera -0.104)
##     t=0.22  carga         el arma sube por detras de la cabeza, torso recto
##     t=0.42  amago         manos sobre la cabeza, torso ARQUEADO ATRAS, cadera
##                           atras y abajo (rodilla -89): el amago profundo
##     t=0.62  impacto       la hoja cae 0.8 m y se clava adelante-abajo, torso
##                           adelante -24, cadera adelante y abajo (rodilla -99)
##     t=0.82  asentamiento  sigue abajo, la hoja clavada, el torso empieza a
##                           subir: la recuperacion lenta
##     t=1.00  recuperacion  vuelve a la guardia
##
## Convenio de signo (el mismo de `bone_clip.gd`, `clip_lateral.gd` y
## `clip_downward.gd`, `docs/referencia-kenshi.md` §2.4): pitch positivo = el
## hueso va adelante. Para huesos que apuntan hacia arriba (`spine`, `chest`)
## eso significa que el positivo los echa ATRAS. El yaw positivo gira el torso
## hacia su derecha.
##
## LIMITES: sin IK; el tobillo no se mueve porque la cadena se resuelve para
## eso, pero el pie se queda plano por contragiro (el tobillo mide hasta 55
## grados). El agarre de la hoja es el fijo de `BoneAttachment3D`: el angulo de
## la hoja es el de la muneca, no el que mediria el mod.

const RT := preload("res://scripts/retiming.gd")
const BP := preload("res://scripts/bone_pose.gd")

## Instantes de las 6 poses dentro del clip de origen (segundos). El retiming
## los reubica; aqui solo definen la forma del clip sin retimear.
const SRC_MARKS := [0.0, 0.22, 0.42, 0.62, 0.82, 1.00]

const POSE_NAMES := ["reposo", "carga", "amago", "impacto", "asentamiento",
		"recuperacion"]

const BONE_CLAVICLE := "shoulder.R"
const BONE_SHOULDER := "upperarm.R"
const BONE_ELBOW := "forearm.R"
const BONE_WRIST := "hand.R"
const BONE_HIPS := "hips"

## Donde cae el pico dentro del `hesitate` (la misma politica del FCS que los
## otros clips: marca de pico a 0.55 x hesitate). El pico MEDIDO de `bigchopv2`
## esta al 30 % del clip y aqui cae al 11 %; el pico de la MANO cae en el amago
## (20 %), a 10 puntos del mod (ver `docs/m0-clip-bigchop.md` §4).
const PEAK_OF_HESITATE := 0.55

## El asentamiento cae a mitad de camino entre el impacto y el final: es lo que
## hace lenta la recuperacion (el tramo final del clip).
const SETTLE_OF_RECOVERY := 0.5

## Brazo. El gesto es un hachazo de dos manos: el humero sube por detras hasta
## -1.90 rad (109 grados, la referencia -108.7) y cae a 0.74 al golpear, con el
## codo casi recto (0.20). El codo va NEGATIVO en la subida (-1.50 en el amago):
## es lo que pliega el antebrazo hacia arriba por detras del hombro y lo que
## deja la hoja apuntando al cielo con el agarre fijo de `BoneAttachment3D`
## (misma receta que el descendente, `docs/m0-clip-downward.md` §3.1).
##   * carga: el hombro ya esta alto (-1.55) y el codo pliega -0.80: la hoja
##     sube por detras (punta 1.79 m de alto y 1.6 m detras de la cadera).
##   * amago: el hombro llega al maximo (-1.90) y el codo a -1.50: la mano pasa
##     por encima de la cabeza (0.77 m sobre la cadera) y la punta de la hoja a
##     2.62 m, casi en la vertical.
##   * impacto: el hombro baja a 0.74 y el codo se estira (0.20): el brazo
##     cuelga adelante-abajo, como el +8.3 de la referencia.
##   * asentamiento: se queda bajo (0.55) mientras el cuerpo sube.
const CLAVICLE_YAW := [0.0, -0.15, -0.08, 0.12, 0.06, 0.0]
const SHOULDER := [0.0, -1.55, -1.90, 0.74, 0.55, 0.0]
const SHOULDER_YAW := [0.0, -0.20, -0.20, -0.10, -0.10, 0.0]
const ELBOW := [0.0, -0.80, -1.50, 0.20, 0.25, 0.0]
## Muneca: orienta la HOJA sin mover la mano. 0.40 en la guardia (la punta no
## atraviesa el suelo con la cadera baja), -0.20 en la carga y -0.60 en el amago
## (con el codo plegado, la hoja sube por detras hasta 2.62 m), +0.30 al clavar
## (la hoja barre adelante-abajo, punta y 0.21 / z -1.43) y +0.30 en el
## asentamiento.
const WRIST := [0.40, -0.20, -0.60, 0.30, 0.30, 0.40]

## Torso. `spine`/`chest` apuntan hacia arriba -> el pitch NEGATIVO inclina
## adelante y el POSITIVO arquea atras. El clip se arquea en el amago (+0.16
## rad medidos ~+6 grados, la referencia +6.1) y cae a ~-24 en el impacto
## (referencia -22.2): 30 grados de latigazo, el doble que el descendente.
const SPINE := [-0.16, 0.00, 0.10, -0.42, -0.36, -0.16]
const CHEST := [-0.08, 0.02, 0.06, -0.22, -0.20, -0.08]

## Yaw (radianes). Coilado suave: el hachazo pesado es casi sagital, no un
## barrido. + = coilado a la derecha (hombro derecho atras).
const CHEST_YAW := [0.0, 0.35, 0.28, -0.32, -0.22, 0.0]
const SPINE_YAW := [0.0, 0.10, 0.08, -0.10, -0.07, 0.0]

## Piernas: resueltas con la cadena de 2 segmentos para que el tobillo no se
## mueva cuando la cadera se desplaza. `THIGH` es el angulo del muslo en el
## mundo, `SHIN` el de la pantorrilla respecto al muslo (la rodilla medida es
## `SHIN` en radianes) y `FOOT = -(THIGH + SHIN)` deja la planta plana.
## Repositorio del calculo: `docs/m0-clip-bigchop.md` §3.2; el test comprueba
## que los tobillos no se mueven mas de 5 cm.
const THIGH_R := [0.493, 0.764, 0.885, 0.759, 0.769, 0.493]
const SHIN_R := [-1.000, -1.394, -1.561, -1.727, -1.669, -1.000]
const THIGH_L := [0.493, 0.764, 0.885, 0.759, 0.769, 0.493]
const SHIN_L := [-1.000, -1.394, -1.561, -1.727, -1.669, -1.000]
const FOOT_R := [0.506, 0.630, 0.676, 0.968, 0.900, 0.506]
const FOOT_L := [0.506, 0.630, 0.676, 0.968, 0.900, 0.506]

## Hueso -> pitch (radianes) por pose. El orden fija el de los tracks.
const ANGLES := {
	BONE_CLAVICLE: [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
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

## Hueso -> yaw por pose. La clavicula, el hombro y el torso giran; el resto
## solo tiene pitch.
const YAW := {
	"chest": CHEST_YAW,
	"spine": SPINE_YAW,
	BONE_CLAVICLE: CLAVICLE_YAW,
	BONE_SHOULDER: SHOULDER_YAW,
}

## Desplazamiento de la cadera (metros del MUNDO) por pose: y = descenso
## (negativo baja) y z = avance con el signo del mundo (negativo = adelante,
## porque el M0 mira a -Z). Los valores salen de resolver las piernas para ese
## desplazamiento: la cadera se va 5-7 cm ATRAS en la carga y el amago y 5 cm
## ADELANTE en el impacto, y aun asi los tobillos no se mueven.
const HIPS_OFFSET := [
	Vector3(0.0, -0.104, 0.0),
	Vector3(0.0, -0.200, 0.050),
	Vector3(0.0, -0.250, 0.070),
	Vector3(0.0, -0.300, -0.050),
	Vector3(0.0, -0.280, -0.030),
	Vector3(0.0, -0.104, 0.0),
]


## Clip de origen (sin retimear) sobre `sk`. `skeleton_path` es la ruta del
## Skeleton3D relativa al AnimationPlayer.
static func source_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[SRC_MARKS.size() - 1])
	if sk == null:
		push_error("ClipBigchop: skeleton nulo")
		return anim
	for bone_name in ANGLES:
		_add_bone_track(anim, sk, skeleton_path, String(bone_name), ANGLES[bone_name])
	_add_hips_track(anim, sk, skeleton_path)
	return anim


static func _add_bone_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		bone_name: String, pitches: Array) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		push_warning("ClipBigchop: no existe el hueso " + bone_name)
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
## `bone_clip.gd`; lo resuelve `BonePose.local_position`). Aqui el
## desplazamiento lleva y y z.
static func _add_hips_track(anim: Animation, sk: Skeleton3D, skeleton_path: String) -> void:
	var bone := sk.find_bone(BONE_HIPS)
	if bone < 0:
		push_warning("ClipBigchop: no existe el hueso " + BONE_HIPS)
		return
	var ti := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, BONE_HIPS]))
	for i in HIPS_OFFSET.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]),
				BP.local_position(sk, bone, HIPS_OFFSET[i]))


## Rotacion local completa del hueso: `rest * R` (pitch sagital + yaw vertical),
## exactamente la misma composicion que `BonePose.local_basis`. Nunca se usa
## `set_bone_pose_rotation` (rompe la jerarquia, ver `bone_pose.gd`).
static func _local_rotation(sk: Skeleton3D, bone: int, pitch: float,
		yaw: float = 0.0) -> Quaternion:
	return BP.local_basis(sk, bone, pitch, yaw).get_rotation_quaternion()


## Clip de reposo con los mismos 13 tracks: la GUARDIA de la pose 0 se mantiene
## los 1 s (rotaciones y cadera constantes). Sin el track de cadera la pelvis se
## quedaria a la altura del ultimo clip.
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
		var q := _local_rotation(sk, bone, float(p[bone_name]),
				float(y.get(bone_name, 0.0)))
		anim.track_insert_key(ti, 0.0, q)
		anim.track_insert_key(ti, 1.0, q)
	var hips := sk.find_bone(BONE_HIPS)
	if hips >= 0:
		var hp := BP.local_position(sk, hips, HIPS_OFFSET[0])
		var ti2 := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(ti2, NodePath("%s:%s" % [skeleton_path, BONE_HIPS]))
		anim.track_insert_key(ti2, 0.0, hp)
		anim.track_insert_key(ti2, 1.0, hp)
	return anim


## Clip retimeado a una tecnica. Devuelve {anim, source, retimer, duration,
## valid, skeleton_path}: la misma forma que `BoneClip.build` para que el
## selector y el A/B puedan tratar los clips igual.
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


## Retimer propio de este clip: 6 marcas si la tecnica tiene recuperacion
## (0 -> 0.55 x hesitate -> hesitate -> impact -> mitad de la recuperacion ->
## playback) y 4 si termina en el impacto (el clip se corta ahi, como
## `Cut left`). Con 6 marcas el asentamiento cae a mitad de camino entre el
## impacto y el final: eso es lo que hace lenta la vuelta.
static func retimer_for(tech: Dictionary) -> Retimer:
	var p: Dictionary = tech.get("phases", {})
	var hesitate := maxf(float(p.get("hesitate_s", 0.0)), RT.MIN_EPS)
	var impact := float(p.get("impact_s", hesitate + RT.MIN_EPS))
	if impact <= hesitate + RT.MIN_EPS:
		impact = hesitate + RT.MIN_EPS
	var playback := float(tech.get("playback_s", impact))
	if playback <= impact + RT.MIN_EPS:
		playback = impact
	var src := [SRC_MARKS[0], SRC_MARKS[1], SRC_MARKS[2], SRC_MARKS[3]]
	var dst := [0.0, hesitate * PEAK_OF_HESITATE, hesitate, impact]
	if playback > impact + RT.MIN_EPS:
		src.append(SRC_MARKS[4])
		dst.append(impact + SETTLE_OF_RECOVERY * (playback - impact))
		src.append(SRC_MARKS[5])
		dst.append(playback)
	return RT.new(src, dst)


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


## Desplazamiento de la cadera (metros del mundo) de una pose del clip de
## origen. Se conserva el nombre de los otros clips; aqui lleva y (descenso) y
## z (avance: negativo = adelante).
static func source_hips_drop(index: int) -> Vector3:
	var i := clampi(index, 0, SRC_MARKS.size() - 1)
	return HIPS_OFFSET[i]


## Control del A/B ciego: las MISMAS 6 poses repartidas por igual sobre la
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
