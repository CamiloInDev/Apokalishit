class_name WalkClip
extends RefCounted
## Paso PROCEDURAL de P1 (carril BR): ciclo de caminar propio sobre nuestro rig.
##
## NO HAY clip de caminar medido. Kenshi guarda 564 animaciones y el volcado solo
## tiene las de KATANA (ataques y bloqueos): no se midio ninguna de locomocion
## (ver `docs/anim-mods.md` y `docs/referencia-kenshi.md`). Por eso este paso es
## **PROVISIONAL Y DE DISENO**: muslos y rodillas en contrafase, brazos opuestos a
## la pierna y la cadera con un bob; se reproduce en bucle mientras el `root`
## avanza en linea recta. Es un paso, no una animacion de Kenshi.
##
## LA ZANCADA MANDA (para que no patine)
## ------------------------------------
## El clip esta en fase normalizada `[0, 1)`: una vuelta = un ciclo = DOS pasos.
## La geometria del paso fija cuanta distancia recorre el cuerpo por ciclo
## (`CYCLE_M`) y la amplitud del femur se calcula con esa misma distancia:
##
##     angulo_femur = asin(STEP_M / (2 * LEG_LEN_M))
##     CYCLE_M      = 2 * STEP_M
##
## Asi el pie barre exactamente la distancia que avanza la raiz, sea cual sea la
## velocidad: la arena avanza la fase `delta * speed / CYCLE_M` vueltas. Si la
## velocidad sube, el ciclo va mas rapido (misma zancada); no hay deslizamiento
## porque la zancada esta clavada en la pose. La alternativa (acortar la zancada
## al frenar) necesitaria un clip distinto por velocidad.
##
## Medidas del rig (blender/make_m0_mannequin.py): femur 0.43 m + tibia 0.42 m =
## 0.85 m de pierna; cadera a 0.95 m del suelo.

const BP := preload("res://scripts/bone_pose.gd")

## Longitud de la pierna (femur + tibia) del maniqui v2, en metros.
const FEMUR_M := 0.43
const SHIN_M := 0.42
const LEG_LEN_M := FEMUR_M + SHIN_M

## Un paso. PROVISIONAL: 0.70 m es un paso de caminata humano; con la pierna de
## 0.85 m da una apertura de femur de ~24 grados.
const STEP_M := 0.70
## Dos pasos por ciclo (el clip es simetrico).
const CYCLE_M := STEP_M * 2.0

## Claves por ciclo. 13 = una cada 30 grados, suficiente para una curva suave
## (y no una por frame: el clip es barato de construir y de muestrear).
const KEYS := 13

## Amplitudes del gesto (radianes). PROVISIONAL, a ojo sobre el maniqui.
const ARM_SWING := 0.32
const ELBOW_BEND := 0.18
const KNEE_BEND := 0.55
## Desfase de la rodilla respecto al femur. La rodilla SOLO se flexiona en la
## fase de vuelo (desde que el pie despega, 3pi/2, hasta que vuelve a apoyar):
## asi la pierna de apoyo va recta y el pie recorre exactamente `STEP_M` por
## paso, que es lo que evita el patinaje.
const KNEE_PHASE := 3.0 * PI / 2.0
## Balanceo vertical de la cadera (m): dos bobs por ciclo.
const HIP_BOB_M := 0.030
## Inclinacion del torso hacia delante (radianes).
const TORSO_LEAN := 0.05

const BONE_HIPS := "hips"
const BONE_SPINE := "spine"
const BONE_THIGH_L := "thigh.L"
const BONE_THIGH_R := "thigh.R"
const BONE_SHIN_L := "shin.L"
const BONE_SHIN_R := "shin.R"
const BONE_UPPERARM_L := "upperarm.L"
const BONE_UPPERARM_R := "upperarm.R"
const BONE_FOREARM_L := "forearm.L"
const BONE_FOREARM_R := "forearm.R"

## Huesos con track de ROTACION (el orden no importa).
const ROTATION_BONES := [
	BONE_SPINE,
	BONE_THIGH_L, BONE_SHIN_L,
	BONE_THIGH_R, BONE_SHIN_R,
	BONE_UPPERARM_L, BONE_FOREARM_L,
	BONE_UPPERARM_R, BONE_FOREARM_R,
]


## Apertura del femur que corresponde a la zancada, en radianes.
static func thigh_angle() -> float:
	return asin(clampf(STEP_M / (2.0 * LEG_LEN_M), 0.0, 1.0))


## Duracion de un ciclo a `speed` m/s (s). 0 si no se anda.
static func cycle_duration(speed: float) -> float:
	if speed <= 0.0:
		return 0.0
	return CYCLE_M / speed


## Avance de fase (vueltas, 0..1) al andar `delta` s a `speed` m/s. La arena lo
## suma a su fase acumulada y la envuelve en `[0, 1)`.
static func phase_advance(speed: float, delta: float) -> float:
	if speed <= 0.0 or delta <= 0.0:
		return 0.0
	return speed * delta / CYCLE_M


## Poses del ciclo en `phase` (0..1): nombre de hueso -> pitch (radianes, + =
## adelante). Funcion pura para poder probarla sin esqueleto.
static func pose_at(phase: float) -> Dictionary:
	var th := TAU * fposmod(phase, 1.0)
	var a := thigh_angle()
	var swing_l := sin(th)
	var swing_r := sin(th + PI)
	var knee_l := maxf(0.0, sin(th - KNEE_PHASE))
	var knee_r := maxf(0.0, sin(th + PI - KNEE_PHASE))
	return {
		BONE_SPINE: TORSO_LEAN,
		BONE_THIGH_L: a * swing_l,
		BONE_SHIN_L: -KNEE_BEND * knee_l,
		BONE_THIGH_R: a * swing_r,
		BONE_SHIN_R: -KNEE_BEND * knee_r,
		# los brazos van en contrafase con la pierna del mismo lado
		BONE_UPPERARM_L: -ARM_SWING * swing_l,
		BONE_FOREARM_L: ELBOW_BEND,
		BONE_UPPERARM_R: -ARM_SWING * swing_r,
		BONE_FOREARM_R: ELBOW_BEND,
	}


## Desplazamiento horizontal (m, + = adelante) del PIE respecto a la cadera en
## `phase`. Sirve para comprobar que la zancada del paso cuadra con la distancia
## que avanza la raiz (test_auto_combat). La rodilla de la pierna de apoyo va
## recta, asi que el pie barre exactamente `STEP_M` por paso.
static func foot_forward(phase: float, left := true) -> float:
	var p := pose_at(phase)
	var thigh := float(p[BONE_THIGH_L if left else BONE_THIGH_R])
	var shin := float(p[BONE_SHIN_L if left else BONE_SHIN_R])
	return FEMUR_M * sin(thigh) + SHIN_M * sin(thigh + shin)


## Desplazamiento vertical de la cadera en `phase` (m). Dos bobs por ciclo.
static func hips_bob(phase: float) -> float:
	return -HIP_BOB_M * cos(2.0 * TAU * fposmod(phase, 1.0))


## Clip de caminar de 1 s de duracion nominal con `KEYS` claves y bucle lineal.
## Devuelve `{anim, length, keys, cycle_m, step_m, thigh_angle, tracks}`.
static func build(sk: Skeleton3D, skeleton_path: String) -> Dictionary:
	var anim := Animation.new()
	anim.length = 1.0
	anim.loop_mode = Animation.LOOP_LINEAR
	var tracks := 0
	if sk == null:
		return _info(anim, tracks)
	for bone_name in ROTATION_BONES:
		var bone := sk.find_bone(String(bone_name))
		if bone < 0:
			push_warning("WalkClip: no existe el hueso " + String(bone_name))
			continue
		var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
		anim.track_set_interpolation_type(ti, Animation.INTERPOLATION_LINEAR)
		for k in KEYS:
			var phase := float(k) / float(KEYS - 1)
			var pitch := float(pose_at(phase).get(bone_name, 0.0))
			anim.track_insert_key(ti, phase,
					BP.local_basis(sk, bone, pitch).get_rotation_quaternion())
		tracks += 1
	var hips := sk.find_bone(BONE_HIPS)
	if hips >= 0:
		var thi := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(thi, NodePath("%s:%s" % [skeleton_path, BONE_HIPS]))
		anim.track_set_interpolation_type(thi, Animation.INTERPOLATION_LINEAR)
		for k in KEYS:
			var phase := float(k) / float(KEYS - 1)
			anim.track_insert_key(thi, phase,
					BP.local_position(sk, hips, Vector3(0.0, hips_bob(phase), 0.0)))
		tracks += 1
	return _info(anim, tracks)


static func _info(anim: Animation, tracks: int) -> Dictionary:
	return {
		"anim": anim,
		"length": anim.length,
		"keys": KEYS,
		"tracks": tracks,
		"cycle_m": CYCLE_M,
		"step_m": STEP_M,
		"thigh_angle": thigh_angle(),
	}
