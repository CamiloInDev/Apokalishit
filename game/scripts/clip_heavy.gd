class_name ClipHeavy
extends RefCounted
## Cuarto clip propio del M0: GOLPE PESADO (amago muy largo y muy atras,
## torso coilado, paso corto, impacto con sobrepaso y recuperacion larga).
##
## POR QUE EXISTE
## -------------
## Los tres clips anteriores (sagital, lateral, descendente) reparten las mismas
## cinco marcas con la misma politica de tiempo: el pico en `0.55 x hesitate` y
## el amago EN el `hesitate`. Eso vale para `chop down` (`Downward cut`), donde
## la referencia mide el pico de la mano al 33 % y el `hesitate` al 60 %. Pero la
## referencia de `heavy downcut` dice otra cosa (volcado local `medidas.json`,
## ignorado por git; `scripts/ogre_measure.py`):
##
##   * `hesitate_frac` **0.20** e `impact_frac` **0.755** de la animacion;
##   * **pico de la mano en el 52 %** de la animacion (`peak_frac`), o sea que
##     el arma sigue subiendo 0.32 de animacion DESPUES del `hesitate`;
##   * el impacto llega 0.33 s despues del pico (1.633 s de animacion / 1.4 de
##     velocidad): una caida lenta, de golpe pesado, no el latigazo del
##     descendente (0.147 s entre amago e impacto en `Downward cut`);
##   * `root_avance_m` 1.628 m (se descarta la raiz, como en los otros clips) y
##     paso medido de 0.25 m entre el `hesitate` y el impacto;
##   * hombro -108 grados y el torso ARQUEADO +6.3 grados en el pico, y -20.9
##     adelante en el impacto: el cuerpo carga atras y cae encima del golpe.
##
## Con la politica de 5 marcas el pico de `heavy downcut` caeria al 11 % del
## clip (0.55 x 0.20) y el amago en el 20 %: el arma subiria y bajaria en la
## quinta parte del gesto, que es exactamente lo contrario de lo que mide la
## referencia. Por eso este clip trae SU PROPIO mapa de tiempos (6 marcas,
## `build()`), construido sobre los dos numeros medidos: `peak_frac` y
## `impact_frac`. `retiming.gd` no se toca: `Retimer` ya acepta N marcas.
##
## QUE ES PROPIO (no viene del volcado)
## ------------------------------------
##   * las 6 poses y sus angulos, elegidos para este rig y su katana;
##   * el paso corto: en el impacto el pie derecho avanza ~0.3 m y el izquierdo
##     se queda plantado, con la cadera bajando exactamente lo que acorta cada
##     pierna (la familia de poses de `docs/m0-clip-downward.md` §8.1, resuelta
##     para dos piernas distintas);
##   * 13 tracks: los 12 del descendente MAS la clavicula (como el lateral) y el
##     yaw de la muneca que orienta la hoja;
##   * el sobrepaso: una sexta pose DESPUES del impacto en la que la hoja pasa
##     de largo y la cadera sigue bajando;
##   * la recuperacion vuelve a la guardia del reposo (el pie retrocede solo).
##
## POSES (6 marcas; el mapa de tiempos de `build()` las reubica por tecnica):
##
##     t=0.00  guardia    rodilla -57, cadera -0.104
##     t=0.30  subida     el brazo arranca, el torso empieza a enrollarse
##     t=0.52  amago      PUNTO MAS ALTO y MAS ATRAS; torso arqueado atras y
##                        coilado ~70 grados de linea de hombros
##     t=0.755 impacto    la hoja cae ~0.7 m; el pie derecho da el paso
##     t=0.88  sobrepaso  la hoja pasa de largo y la cadera sigue bajando (el
##                        punto mas bajo del clip)
##     t=1.00  recuperacion
##
## Convenio de signo (el mismo de `bone_clip.gd`, `clip_lateral.gd` y
## `docs/referencia-kenshi.md` §2.4): pitch positivo = el hueso va adelante. Para
## huesos que apuntan hacia arriba (`spine`, `chest`) el positivo los echa
## ATRAS. El yaw positivo gira el torso hacia su derecha (hombro derecho atras).
##
## LIMITES: sin IK. El paso se resuelve con dos piernas resueltas para que las
## dos plantas queden planas y los tobillos a su altura (el pie de paso gira a 0
## y el plantado contragira); la cadera solo se mueve en vertical. El agarre de
## la hoja es el fijo de `BoneAttachment3D`: el angulo de la hoja es el de la
## muneca, no el que mediria el mod.

const RT := preload("res://scripts/retiming.gd")
const BP := preload("res://scripts/bone_pose.gd")

## Instantes de las 6 poses dentro del clip de origen (segundos). NO son las
## mismas marcas que los otros clips: aqui la tercera marca es el AMAGO (el pico
## de la mano) y la cuarta el impacto, porque la referencia mide el pico en el
## 52 % y el impacto en el 75.5 %.
const SRC_MARKS := [0.0, 0.30, 0.52, 0.755, 0.88, 1.00]

const POSE_NAMES := ["guardia", "subida", "amago", "impacto", "sobrepaso", "recuperacion"]

const BONE_CLAVICLE := "shoulder.R"
const BONE_SHOULDER := "upperarm.R"
const BONE_ELBOW := "forearm.R"
const BONE_WRIST := "hand.R"
const BONE_HIPS := "hips"

## Brazo: sube MUY arriba y MUY atras (hombro -1.85 y yaw -1.30 con el torso ya
## coilado, codo -1.60 que pliega el antebrazo hacia arriba por detras), y cae a
## 1.05 en el impacto y 1.25 en el sobrepaso: la mano pasa de ~0.8 m sobre la
## cadera y 0.5 m por detras a la altura de la cadera y por delante.
const CLAVICLE := [0.0, -0.05, -0.12, 0.05, 0.08, 0.0]
const SHOULDER := [0.0, -0.95, -1.85, 1.05, 1.25, 0.0]
const ELBOW := [0.0, -0.50, -1.60, 0.15, 0.05, 0.0]
## Muneca: orienta la HOJA sin mover la mano. 0.40 en la guardia (la punta no
## atraviesa el suelo), 0.05 en el amago (hoja sobre la cabeza) y 0.40 en el
## impacto y el sobrepaso, que es donde el barrido de muneca deja la hoja
## adelante-abajo (medido en el rig, ver `docs/m0-clip-heavy.md` §3).
const WRIST := [0.40, 1.40, 0.05, 0.70, 0.60, 0.40]
## Yaw de la muneca: con el yaw acumulado del torso y del brazo (-1.6 rad en el
## impacto) la hoja apuntaria hacia atras; +1.35 la devuelve adelante-abajo, el
## plano del corte (misma trampa que el +1.25 del clip lateral).
const WRIST_YAW := [0.0, 0.55, -0.25, 1.15, 0.95, 0.0]

## Torso: la guardia se inclina -9 grados; el amago ARQUEA la espalda hacia
## atras (+0.10 rad = +6 grados, la referencia +6.3 en su pico) y el impacto
## inclina -29 grados adelante (la referencia -20.9). Ese cambio de signo entre
## amago e impacto es la firma del golpe pesado: el cuerpo carga atras y cae
## encima del golpe.
const SPINE := [-0.16, -0.06, 0.10, -0.55, -0.62, -0.16]
const CHEST := [-0.08, -0.03, 0.06, -0.26, -0.30, -0.08]

## Yaw: el torso se enrola a la derecha durante la subida (medido ~73 grados de
## linea de hombros en el amago, frente a los 4 del descendente) y desenrolla
## con sobrepaso a la izquierda (medido -47 en el impacto, -61 en el sobrepaso).
const CHEST_YAW := [0.0, 0.55, 0.95, -0.70, -0.90, 0.0]
const SPINE_YAW := [0.0, 0.18, 0.32, -0.20, -0.26, 0.0]
const CLAVICLE_YAW := [0.0, 0.08, 0.18, -0.20, -0.26, 0.0]
const SHOULDER_YAW := [0.0, -0.55, -1.30, -0.35, -0.30, 0.0]

## Piernas. Las tres primeras poses son una sentadilla SIMETRICA (`SHIN = -2 x
## THIGH`, `FOOT = THIGH`); las del impacto y el sobrepaso son un PASO CORTO:
## el pie derecho avanza y su pantorrilla queda vertical (`SHIN = -THIGH`,
## `FOOT = 0`), el izquierdo se queda plantado con la sentadilla simetrica de
## OTRO angulo. Los dos angulos se resuelven para acortar la pierna lo MISMO
## (0.42 x (1 - cos t_step) = 0.85 x (1 - cos t_plant)), que es la unica forma
## de que las dos plantas queden planas sin IK:
##     impacto   t_step 0.841 -> paso 0.312 m, cadera -0.140
##     sobrepaso t_step 0.948 -> paso 0.341 m, cadera -0.175 (el punto mas bajo)
const THIGH_R := [0.50, 0.514, 0.530, 0.841, 0.948, 0.50]
const SHIN_R := [-1.00, -1.028, -1.060, -0.841, -0.948, -1.00]
const FOOT_R := [0.50, 0.514, 0.530, 0.0, 0.0, 0.50]
const THIGH_L := [0.50, 0.514, 0.530, 0.583, 0.652, 0.50]
const SHIN_L := [-1.00, -1.028, -1.060, -1.166, -1.304, -1.00]
const FOOT_L := [0.50, 0.514, 0.530, 0.583, 0.652, 0.50]

## Hueso -> pitch (radianes) por pose. El orden fija el de los tracks (12 de
## rotacion + el de posicion de la cadera).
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
## clavicula y el hombro que enrolan el golpe, y la muneca que orienta la hoja.
const YAW := {
	"chest": CHEST_YAW,
	"spine": SPINE_YAW,
	BONE_CLAVICLE: CLAVICLE_YAW,
	BONE_SHOULDER: SHOULDER_YAW,
	BONE_WRIST: WRIST_YAW,
}

## Desplazamiento vertical de la cadera (metros) por pose: exactamente lo que
## acorta la pierna (0.85 x (1 - cos(THIGH)) en la sentadilla simetrica;
## 0.42 x (1 - cos(t_step)) en el paso, que coincide con el plantado). Sin
## componente horizontal: el clip esta en el sitio (la raiz horneada del mod se
## descarta, `docs/anim-retarget.md` §3.3). El punto mas bajo cae en el
## SOBREPASO (-0.175), no en el impacto: el cuerpo sigue hundiendose tras el
## golpe, que es lo que le da peso.
const HIPS_DROP := [-0.104, -0.110, -0.115, -0.140, -0.175, -0.104]

## Politica de tiempo del clip (medida, no elegida): el pico de la mano cae al
## 52 % de la animacion en `heavy downcut` (`peak_frac`) y el sobrepaso se
## reparte al 55 % del tramo impacto -> playback.
const PEAK_OF_PLAYBACK := 0.52
const OVERSHOOT_OF_TAIL := 0.55


## Clip de origen (sin retimear) sobre `sk`. `skeleton_path` es la ruta del
## Skeleton3D relativa al AnimationPlayer.
static func source_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[SRC_MARKS.size() - 1])
	if sk == null:
		push_error("ClipHeavy: skeleton nulo")
		return anim
	for bone_name in ANGLES:
		_add_bone_track(anim, sk, skeleton_path, String(bone_name), ANGLES[bone_name])
	_add_hips_track(anim, sk, skeleton_path)
	return anim


static func _add_bone_track(anim: Animation, sk: Skeleton3D, skeleton_path: String,
		bone_name: String, pitches: Array) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		push_warning("ClipHeavy: no existe el hueso " + bone_name)
		return
	var yaws: Array = YAW.get(bone_name, [])
	var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
	for i in pitches.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]),
				_local_rotation(sk, bone, float(pitches[i]),
						float(yaws[i]) if i < yaws.size() else 0.0))


## Track de POSICION de la cadera: el value es la posicion LOCAL del hueso
## (rest + desplazamiento), no el desplazamiento (lo resuelve
## `BonePose.local_position`).
static func _add_hips_track(anim: Animation, sk: Skeleton3D, skeleton_path: String) -> void:
	var bone := sk.find_bone(BONE_HIPS)
	if bone < 0:
		push_warning("ClipHeavy: no existe el hueso " + BONE_HIPS)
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


## Clip de reposo con los mismos 13 tracks (para quien no ataca).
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


## Mapa de tiempos PROPIO del golpe pesado (6 marcas, no 5). La diferencia con
## `Retimer.from_technique` es de DATO, no de gusto:
##   0            -> 0                       guardia
##   SRC[1]=0.30  -> hesitate                el arma arranca (la referencia en
##                                           su `hesitate` tiene la mano BAJO
##                                           el hombro: aun no ha subido)
##   SRC[2]=0.52  -> 0.52 x playback         AMAGO: el pico medido de la mano
##   SRC[3]=0.755 -> impact_s                el golpe (frac 0.755 medida)
##   SRC[4]=0.88  -> impacto + 0.55 x (playback - impacto)   sobrepaso
##   SRC[5]=1.00  -> playback_s              recuperacion
## Una tecnica que termina en el impacto (playback == impact) usa 4 marcas y se
## queda en el golpe, igual que en los otros clips.
static func build(sk: Skeleton3D, skeleton_path: String, tech: Dictionary) -> Dictionary:
	var retimer := _retimer_for(tech)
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


## Construye el `Retimer` de 6 (o 4) marcas de una tecnica. Separado de `build`
## para que el test y `uniform_variant` miren las marcas sin repetir la cuenta.
static func _retimer_for(tech: Dictionary) -> Retimer:
	var p: Dictionary = tech.get("phases", {})
	var hesitate := maxf(float(p.get("hesitate_s", 0.0)), RT.MIN_EPS)
	var impact := float(p.get("impact_s", hesitate + RT.MIN_EPS))
	if impact <= hesitate + RT.MIN_EPS:
		impact = hesitate + RT.MIN_EPS
	var playback := float(tech.get("playback_s", impact))
	if playback <= impact + RT.MIN_EPS:
		playback = impact
	# pico medido, sujeto a que quepa entre el `hesitate` y el impacto
	var peak := PEAK_OF_PLAYBACK * playback
	peak = minf(peak, impact - RT.MIN_EPS)
	peak = maxf(peak, hesitate + RT.MIN_EPS)
	if peak <= hesitate or peak >= impact:
		peak = 0.5 * (hesitate + impact)
	var src := [0.0, float(SRC_MARKS[1]), float(SRC_MARKS[2]), float(SRC_MARKS[3])]
	var dst := [0.0, hesitate, peak, impact]
	if playback > impact + RT.MIN_EPS:
		src.append(float(SRC_MARKS[4]))
		dst.append(impact + OVERSHOOT_OF_TAIL * (playback - impact))
		src.append(float(SRC_MARKS[5]))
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


## Desplazamiento de la cadera (metros del mundo) de una pose del clip de origen.
static func source_hips_drop(index: int) -> Vector3:
	var i := clampi(index, 0, SRC_MARKS.size() - 1)
	return Vector3(0.0, float(HIPS_DROP[i]), 0.0)


## Control del A/B ciego: las MISMAS poses repartidas por igual sobre la
## duracion. Aisla el efecto del reparto temporal, igual que en los otros tres
## clips. Con 6 poses las claves quedan en 0 / 20 / 40 / 60 / 80 / 100 %.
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
