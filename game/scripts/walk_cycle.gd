class_name WalkCycle
extends RefCounted
## CICLO DE CAMINAR PROPIO sobre el rig de 20 huesos (carril BX).
##
## QUE ES MEDIDO Y QUE ES DISENO
## -----------------------------
## **NO HAY CLIP DE CAMINAR MEDIDO.** Kenshi guarda 564 animaciones y el volcado
## de este proyecto solo midio las de KATANA (ataques y bloqueos): no hay ninguna
## de locomocion (`docs/referencia-kenshi.md`, `docs/anim-mods.md`). Todo lo que
## hay aqui es **DISENO**, no una animacion de Kenshi. Lo unico "medido" es la
## GEOMETRIA del rig, que sale de `blender/make_m0_mannequin.py` y se comprueba
## contra el `.glb`: femur 0.43 m + tibia 0.42 m (pierna 0.85 m), tobillo en
## reposo a 0.10 m del suelo y cadera a 0.95 m.
##
## LA ZANCADA MANDA (para que no patine)
## -------------------------------------
## El clip es IN-PLACE: una vuelta = un ciclo = DOS pasos y el cuerpo no avanza.
## Quien avanza es el `Node3D` de la arena. Para que el pie de apoyo no patine,
## dentro del esqueleto el tobillo de apoyo retrocede EXACTAMENTE a la velocidad
## del cuerpo. Como el cuerpo avanza `CYCLE_M` por ciclo y la fase avanza
## `delta * speed / CYCLE_M` vueltas, el pie queda clavado en el mundo:
##
##     velocidad_fase (vueltas/s) = speed / CYCLE_M
##     velocidad del pie en el esqueleto = CYCLE_M * velocidad_fase = speed
##
## El apoyo es un tramo LINEAL de `stance_frac` de ciclo (por eso no hay
## aceleraciones falsas que se lean como patinaje); el vuelo lleva el pie de
## atras a delante con un arco y una altura de paso. La pierna se resuelve con IK
## analitico de 2 huesos (misma idea que `clip_fit._solve_leg`: plano de flexion
## con `pole` al frente) y el pie va plano, con la base de reposo.
##
## DOS CADENCIAS, LA MISMA LOGICA
## ------------------------------
## `PROFILES` tiene `walk` (andar) y `run` (correr). Son las mismas formulas con
## constantes de diseno distintas (zancada, fraccion de apoyo, altura de paso,
## braceo, inclinacion). `correr` usa `stance_frac < 0.5`: hay un breve vuelo
## con los dos pies en el aire, como debe ser. El juego usa hoy `walk` porque la
## velocidad de acercamiento es 1.6 m/s (`PlayerController.APPROACH_SPEED_MPS`);
## `profile_for_speed()` elige `run` a partir de `RUN_THRESHOLD_MPS`.
##
## CADENCIAS DE DISENO (constantes, no medidas):
##   walk: paso 0.70 m, ciclo 1.40 m, apoyo 50 %, paso libre 0.09 m, referencia
##         1.45 m/s -> 1.04 ciclos/s (2.07 pasos/s);
##   run:  paso 1.05 m, ciclo 2.10 m, apoyo 40 %, paso libre 0.17 m, referencia
##         3.60 m/s -> 1.71 ciclos/s (3.43 pasos/s).
##
## LIMITES: sin IK de punta/talon (el pie va plano, sin rodadura), sin terreno
## irregular (el tobillo se planta a 0.10 m del suelo), y en giros cerrados el
## pie pivota (no se resuelve la curva). Ver `docs/m0-caminar.md`.

const BP := preload("res://scripts/bone_pose.gd")

# --- Geometria MEDIDA del rig (make_m0_mannequin.py + .glb) -------------------
const FEMUR_M := 0.43
const SHIN_M := 0.42
const LEG_LEN_M := FEMUR_M + SHIN_M
## Tobillo en reposo (origen de `foot.L/R`) y cadera (origen de `hips`).
const ANKLE_Y := 0.10
const HIP_Y := 0.95

## Margen anti-NaN del IK: la pierna no se estira del todo (en la practica deja
## una rodilla de <0.1 grados, invisible). clip_fit usa 4 mm para sus clips
## medidos; aqui 1e-6 porque el apoyo debe leerse recto.
const IK_EPS := 0.000001

## Claves por ciclo. 41 = una cada 8.8 grados de fase (40 intervalos); los
## instantes de contacto (0.25 y 0.75) y el fin de apoyo de correr (0.65) caen
## EXACTOS en clave, y la interpolacion del tobillo entre claves es <1 cm.
const KEYS := 41
## Duracion nominal del clip (s). La cadencia real la pone la FASE, no el
## `speed_scale`: el clip se reproduce con `seek(phase * length)`.
const LENGTH_S := 1.0

const GAIT_WALK := "walk"
const GAIT_RUN := "run"
const GAITS := [GAIT_WALK, GAIT_RUN]

## A partir de esta velocidad se elige `run` (m/s). DISENO: no hay dato de
## locomocion en el FCS; 2.4 m/s separa andar rapido de trotar.
const RUN_THRESHOLD_MPS := 2.4

## Perfiles. Todo DISENO salvo la geometria (constantes de arriba).
const PROFILES := {
	"walk": {
		"id": "walk",
		"step_m": 0.70,          # un paso (talon a talon) -> ciclo 1.40 m
		"stance_frac": 0.50,     # apoyo 50 %: sin fase de vuelo (andar)
		"lift_m": 0.09,          # altura del pie libre (sole clearance 9 cm)
		"arm_swing": 0.32,       # rad, hombro
		"elbow_bend": 0.18,      # rad, codo constante
		"weapon_elbow": 0.75,    # rad extra en el codo del arma (mano derecha)
		"weapon_lift": 0.12,     # rad de hombro del arma (levanta la hoja)
		"torso_lean": 0.05,      # rad hacia delante
		"hip_sway_m": 0.018,     # desplazamiento lateral de la cadera
		"hip_cap_m": 0.95,       # tope de altura de cadera (0.95 = pierna recta)
		"flight_rise_m": 0.0,    # sin vuelo
		"speed_mps": 1.45,       # velocidad de referencia del perfil
	},
	"run": {
		"id": "run",
		"step_m": 1.05,          # ciclo 2.10 m
		"stance_frac": 0.40,     # 10 % de vuelo por paso
		"lift_m": 0.17,          # sole clearance 17 cm
		"arm_swing": 0.62,
		"elbow_bend": 0.75,
		"weapon_elbow": 0.45,
		"weapon_lift": 0.10,
		"torso_lean": 0.14,
		"hip_sway_m": 0.010,
		"hip_cap_m": 0.92,       # rodilla algo flexionada en el apoyo
		"flight_rise_m": 0.030,
		"speed_mps": 3.60,
	},
}

const BONE_HIPS := "hips"
const BONE_SPINE := "spine"
const BONE_CHEST := "chest"
const BONE_THIGH_L := "thigh.L"
const BONE_THIGH_R := "thigh.R"
const BONE_SHIN_L := "shin.L"
const BONE_SHIN_R := "shin.R"
const BONE_FOOT_L := "foot.L"
const BONE_FOOT_R := "foot.R"
const BONE_UPPERARM_L := "upperarm.L"
const BONE_UPPERARM_R := "upperarm.R"
const BONE_FOREARM_L := "forearm.L"
const BONE_FOREARM_R := "forearm.R"

## Huesos con track de ROTACION girados por `pose_at` (torso y brazos). Las
## piernas se resuelven con IK y no se leen de `pose_at` para construir.
const ROTATION_BONES := [
	BONE_SPINE,
	BONE_UPPERARM_L, BONE_FOREARM_L,
	BONE_UPPERARM_R, BONE_FOREARM_R,
]
const LEG_BONES := [BONE_THIGH_L, BONE_SHIN_L, BONE_FOOT_L,
		BONE_THIGH_R, BONE_SHIN_R, BONE_FOOT_R]

## Desfase de cada pierna: la izquierda apoya en [0.25, 0.25 + stance_frac].
const STANCE_START_L := 0.25
const STANCE_START_R := 0.75


# --- Perfiles ----------------------------------------------------------------

## Copia del perfil `gait` (nunca se devuelve el diccionario constante para que
## nadie lo mute por accidente).
static func profile(gait: String = GAIT_WALK) -> Dictionary:
	return (PROFILES.get(gait, PROFILES[GAIT_WALK]) as Dictionary).duplicate()


## Perfil que toca a una velocidad (m/s): `run` a partir de RUN_THRESHOLD_MPS.
static func profile_for_speed(speed: float) -> Dictionary:
	return profile(GAIT_RUN if speed >= RUN_THRESHOLD_MPS else GAIT_WALK)


static func step_m(gait: String = GAIT_WALK) -> float:
	return float(profile(gait)["step_m"])


static func cycle_m(gait: String = GAIT_WALK) -> float:
	return 2.0 * step_m(gait)


## Distancia que recorre el pie de apoyo EN EL SUELO por paso (m). Con
## `stance_frac = 0.5` es un paso entero; con menos, el resto se cubre en vuelo.
static func ground_travel_m(gait: String = GAIT_WALK) -> float:
	var p := profile(gait)
	return cycle_m(gait) * float(p["stance_frac"])


## Media apertura del femur coherente con la zancada (rad). Para el perfil de
## andar es `asin(STEP / (2 * LEG_LEN))` (lo que fija la geometria del paso).
static func thigh_angle(gait: String = GAIT_WALK) -> float:
	return asin(clampf(ground_travel_m(gait) * 0.5 / LEG_LEN_M, 0.0, 1.0))


## Altura de la cadera en reposo de la animacion: centro de la oscilacion del
## perfil, `HIP_Y - drop/2`, con `drop` la caida necesaria en el contacto para
## que la pierna de apoyo llegue con el tobillo a ANKLE_Y.
static func hips_base_y(gait: String = GAIT_WALK) -> float:
	var half := ground_travel_m(gait) * 0.5
	var drop := LEG_LEN_M - sqrt(maxf(LEG_LEN_M * LEG_LEN_M - half * half, 0.0))
	return HIP_Y - drop * 0.5


# --- Fase de una pierna ------------------------------------------------------

## True si la pierna `left` esta en apoyo en `phase`. En los instantes de
## contacto (0.25 y 0.75) las DOS estan en apoyo (doble apoyo / transicion).
static func in_stance(phase: float, left: bool = true,
		gait: String = GAIT_WALK) -> bool:
	var start := STANCE_START_L if left else STANCE_START_R
	var local := fposmod(phase - start, 1.0)
	return local <= float(profile(gait)["stance_frac"]) + 1e-9


## Posicion (m, + = adelante del cuerpo) del tobillo de `left` en `phase`.
## Apoyo: lineal de +D/2 a -D/2 (el pie queda clavado en el mundo). Vuelo:
## smoothstep de -D/2 a +D/2 (sin saltos en los extremos).
static func leg_offset(phase: float, left: bool = true,
		gait: String = GAIT_WALK) -> float:
	var p := profile(gait)
	var s := float(p["stance_frac"])
	var half := ground_travel_m(gait) * 0.5
	var start := STANCE_START_L if left else STANCE_START_R
	var local := fposmod(phase - start, 1.0)
	if local <= s + 1e-9:
		var u := clampf(local / s, 0.0, 1.0)
		return half - 2.0 * half * u
	var v := clampf((local - s) / maxf(1.0 - s, 1e-9), 0.0, 1.0)
	return -half + 2.0 * half * smoothstep(0.0, 1.0, v)


## Altura (m) que sube el tobillo de `left` sobre ANKLE_Y en `phase` (0 en
## apoyo). Arco de medio seno en el vuelo.
static func leg_lift(phase: float, left: bool = true,
		gait: String = GAIT_WALK) -> float:
	if in_stance(phase, left, gait):
		return 0.0
	var p := profile(gait)
	var s := float(p["stance_frac"])
	var start := STANCE_START_L if left else STANCE_START_R
	var local := fposmod(phase - start, 1.0)
	var v := clampf((local - s) / maxf(1.0 - s, 1e-9), 0.0, 1.0)
	return float(p["lift_m"]) * sin(PI * v)


## Altura ABSOLUTA de la cadera en `phase` (m sobre el suelo). En apoyo manda
## la pierna de apoyo (recta, o el tope `hip_cap_m`); en vuelo, un arco corto
## entre el despegue y el aterrizaje.
static func hips_height(phase: float, gait: String = GAIT_WALK) -> float:
	var p := profile(gait)
	var cap := float(p["hip_cap_m"])
	var s := float(p["stance_frac"])
	var half := ground_travel_m(gait) * 0.5
	var support := 0.0
	var has_support := false
	if in_stance(phase, true, gait):
		support = leg_offset(phase, true, gait)
		has_support = true
	elif in_stance(phase, false, gait):
		support = leg_offset(phase, false, gait)
		has_support = true
	if has_support:
		# sqrt(L^2 - dz^2): la cadera baja cuanto mas separado va el pie. El
		# tope deja una rodilla flexionada en perfiles que no van a pierna recta.
		var off := absf(support)
		return minf(cap, ANKLE_Y + sqrt(maxf(LEG_LEN_M * LEG_LEN_M
				- off * off, 0.0)))
	# Vuelo (solo perfiles con stance_frac < 0.5). Dos tramos por ciclo:
	# (0.25 + s, 0.75) y (0.75 + s, 1.25). h0 en los extremos, apex en medio.
	var h0 := ANKLE_Y + sqrt(maxf(LEG_LEN_M * LEG_LEN_M - half * half, 0.0))
	var span := 0.5 - s
	var end_l := STANCE_START_L + s
	var end_r := STANCE_START_R + s
	var pos := fposmod(phase, 1.0)
	var u := 0.0
	if pos >= end_l and pos < STANCE_START_R:
		u = (pos - end_l) / span
	elif pos >= fposmod(end_r, 1.0) or pos < STANCE_START_L:
		var pp := pos if pos >= end_r else pos + 1.0
		u = (pp - end_r) / span
	u = clampf(u, 0.0, 1.0)
	return h0 + float(p["flight_rise_m"]) * sin(PI * u)


## Oscilacion de la cadera alrededor de `hips_base_y` (m). Es lo que se compone
## en el track de posicion. Cero en el centro, dos bobs por ciclo.
static func hips_bob(phase: float, gait: String = GAIT_WALK) -> float:
	return hips_height(phase, gait) - hips_base_y(gait)


## Desplazamiento lateral de la cadera (m, + = lado izquierdo del modelo) hacia
## la pierna de apoyo. Coseno: 0 en los contactos, maximo a mitad de apoyo.
static func hips_sway(phase: float, gait: String = GAIT_WALK) -> float:
	return -float(profile(gait)["hip_sway_m"]) * cos(TAU * fposmod(phase, 1.0))


# --- Pose analitica (para tests, HUD y documentacion) ------------------------

## Angulos sagitales (rad, + = adelante) de la pose de diseno en `phase`.
## Funcion PURA: no toca esqueleto. Para la pierna de apoyo devuelve la rodilla
## recta (0) y el femur = asin(offset / LEG_LEN); el clip real la resuelve con IK
## y la misma geometria.
static func pose_at(phase: float, gait: String = GAIT_WALK) -> Dictionary:
	var p := profile(gait)
	var hip := hips_height(phase, gait)
	var legs := {}
	for side in [true, false]:
		var suffix := "L" if side else "R"
		var off := leg_offset(phase, side, gait)
		var lift := leg_lift(phase, side, gait)
		var straight := ANKLE_Y + sqrt(maxf(LEG_LEN_M * LEG_LEN_M
				- off * off, 0.0))
		if hip >= straight - 1e-9:
			# pierna de apoyo recta: la geometria del paso manda
			legs["thigh." + suffix] = asin(clampf(off / LEG_LEN_M, -1.0, 1.0))
			legs["shin." + suffix] = 0.0
			continue
		var dy := hip - (ANKLE_Y + lift)
		var d := clampf(sqrt(off * off + dy * dy), 0.02, LEG_LEN_M - IK_EPS)
		var theta := atan2(off, maxf(dy, 1e-6))
		var alpha := acos(clampf((FEMUR_M * FEMUR_M + d * d - SHIN_M * SHIN_M)
				/ (2.0 * FEMUR_M * d), -1.0, 1.0))
		var beta := PI - acos(clampf((FEMUR_M * FEMUR_M + SHIN_M * SHIN_M - d * d)
				/ (2.0 * FEMUR_M * SHIN_M), -1.0, 1.0))
		legs["thigh." + suffix] = theta + alpha
		legs["shin." + suffix] = -beta
	var swing_l := sin(TAU * fposmod(phase, 1.0))
	var swing_r := -swing_l
	return {
		BONE_SPINE: float(p["torso_lean"]),
		BONE_THIGH_L: float(legs[BONE_THIGH_L]),
		BONE_SHIN_L: float(legs[BONE_SHIN_L]),
		BONE_THIGH_R: float(legs[BONE_THIGH_R]),
		BONE_SHIN_R: float(legs[BONE_SHIN_R]),
		# el brazo va en contrafase con la pierna del MISMO lado
		BONE_UPPERARM_L: -float(p["arm_swing"]) * swing_l,
		BONE_FOREARM_L: float(p["elbow_bend"]),
		# la mano DERECHA lleva la katana: el codo va mas doblado y el hombro
		# algo levantado para que la hoja no arrastre por el suelo
		BONE_UPPERARM_R: -float(p["arm_swing"]) * swing_r \
				+ float(p["weapon_lift"]),
		BONE_FOREARM_R: float(p["elbow_bend"]) + float(p["weapon_elbow"]),
	}


## Desplazamiento horizontal (m, + = adelante) del pie `left` respecto a la
## cadera en `phase`. En apoyo lineal; `foot_forward(0.25) - foot_forward(0.75)`
## es exactamente un paso.
static func foot_forward(phase: float, left: bool = true,
		gait: String = GAIT_WALK) -> float:
	return leg_offset(phase, left, gait)


## Altura del punto mas bajo de la suela (m sobre el suelo) en `phase`.
static func sole_clearance(phase: float, left: bool = true,
		gait: String = GAIT_WALK) -> float:
	# La suela del maniqui esta 0.096 m bajo el tobillo (SOLE_TOE/HEEL de
	# clip_fit: -0.096) y el pie va plano en todo el ciclo.
	return ANKLE_Y + leg_lift(phase, left, gait) - 0.096


# --- Tiempo ------------------------------------------------------------------

## Duracion de un ciclo a `speed` (s). 0 si no se anda.
static func cycle_duration(speed: float, gait: String = GAIT_WALK) -> float:
	if speed <= 0.0:
		return 0.0
	return cycle_m(gait) / speed


## Cadencia (ciclos/s) a `speed`. 0 si no se anda.
static func cadence_hz(speed: float, gait: String = GAIT_WALK) -> float:
	if speed <= 0.0:
		return 0.0
	return speed / cycle_m(gait)


## Avance de fase (vueltas, 0..1) al andar `delta` s a `speed` m/s. Es la UNICA
## formula que usan la arena y el controlador: velocidad = speed / zancada.
static func phase_advance(speed: float, delta: float,
		gait: String = GAIT_WALK) -> float:
	if speed <= 0.0 or delta <= 0.0:
		return 0.0
	return speed * delta / cycle_m(gait)


# --- Construccion del clip ---------------------------------------------------

## Construye el `Animation` del ciclo. `gait` = `walk` (defecto) o `run`.
## Devuelve `{anim, length, keys, tracks, cycle_m, step_m, stride_m, thigh_angle,
## gait, profile, hip_base_y}`. NO crea tracks de ESCALA (el desmembramiento de
## `limb_visual.gd` escala huesos y un track de escala lo pisaria).
static func build(sk: Skeleton3D, skeleton_path: String,
		gait: String = GAIT_WALK) -> Dictionary:
	var anim := Animation.new()
	anim.length = LENGTH_S
	anim.loop_mode = Animation.LOOP_LINEAR
	if sk == null:
		return _info(anim, 0, gait)
	var hips := sk.find_bone(BONE_HIPS)
	if hips < 0:
		return _info(anim, 0, gait)
	var hips_rest := sk.get_bone_global_rest(hips)
	var hip_rest_y := hips_rest.origin.y
	var foot_bone := {}
	for side in ["L", "R"]:
		var fb := sk.find_bone("foot." + String(side))
		if fb < 0:
			return _info(anim, 0, gait)
		foot_bone[side] = fb

	# Torso y brazos: rotacion local directa (BonePose, regla 6 del proyecto).
	for bone_name in ROTATION_BONES:
		var bone := sk.find_bone(String(bone_name))
		if bone < 0:
			push_warning("WalkCycle: no existe el hueso " + String(bone_name))
			continue
		var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
		anim.track_set_interpolation_type(ti, Animation.INTERPOLATION_LINEAR)
		for k in KEYS:
			var phase := float(k) / float(KEYS - 1)
			var pitch := float(pose_at(phase, gait).get(bone_name, 0.0))
			anim.track_insert_key(ti, phase,
					BP.local_basis(sk, bone, pitch).get_rotation_quaternion())

	# Piernas: IK de 2 huesos por clave. La base del pie es la de reposo (pie
	# plano) en TODO el ciclo: sin rodadura de talon ni punta.
	for side in ["L", "R"]:
		var is_left := String(side) == "L"
		var thigh := sk.find_bone("thigh." + String(side))
		var shin := sk.find_bone("shin." + String(side))
		var foot: int = int(foot_bone[side])
		if thigh < 0 or shin < 0:
			return _info(anim, anim.get_track_count(), gait)
		var thigh_rest := sk.get_bone_global_rest(thigh)
		var shin_rest := sk.get_bone_global_rest(shin)
		var foot_rest := sk.get_bone_global_rest(foot)
		var ankle_rest := foot_rest.origin
		var tracks := {}
		for bone_name in ["thigh." + String(side), "shin." + String(side),
				"foot." + String(side)]:
			var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, bone_name]))
			anim.track_set_interpolation_type(ti, Animation.INTERPOLATION_LINEAR)
			tracks[bone_name] = ti
		for k in KEYS:
			var phase := float(k) / float(KEYS - 1)
			var hips_y := hips_height(phase, gait)
			var sway := hips_sway(phase, gait)
			var hip_pos := Vector3(thigh_rest.origin.x + sway, hips_y,
					thigh_rest.origin.z)
			var target := Vector3(ankle_rest.x,
					ANKLE_Y + leg_lift(phase, is_left, gait),
					ankle_rest.z - leg_offset(phase, is_left, gait))
			var worlds := _solve_leg(hip_pos, thigh_rest, shin_rest, ankle_rest,
					target, foot_rest.basis)
			var hips_basis: Basis = hips_rest.basis
			var thigh_local: Basis = hips_basis.inverse() \
					* (worlds["thigh"] as Basis)
			var shin_local: Basis = (worlds["thigh"] as Basis).inverse() \
					* (worlds["shin"] as Basis)
			var foot_local: Basis = (worlds["shin"] as Basis).inverse() \
					* (worlds["foot"] as Basis)
			anim.track_insert_key(int(tracks["thigh." + String(side)]), phase,
					thigh_local.get_rotation_quaternion())
			anim.track_insert_key(int(tracks["shin." + String(side)]), phase,
					shin_local.get_rotation_quaternion())
			anim.track_insert_key(int(tracks["foot." + String(side)]), phase,
					foot_local.get_rotation_quaternion())

	# Cadera: posicion con bob + sway. Rotacion quieta (el torso se inclina en
	# `spine`, no en la pelvis: asi el pie no tiene que compensar un giro).
	var thi := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(thi, NodePath("%s:%s" % [skeleton_path, BONE_HIPS]))
	anim.track_set_interpolation_type(thi, Animation.INTERPOLATION_LINEAR)
	for k in KEYS:
		var phase := float(k) / float(KEYS - 1)
		var offset := Vector3(hips_sway(phase, gait),
				hips_height(phase, gait) - hip_rest_y, 0.0)
		anim.track_insert_key(thi, phase, BP.local_position(sk, hips, offset))

	_ensure_blend_times(sk, anim, gait)
	return _info(anim, anim.get_track_count(), gait)


## IK analitico de 2 huesos en 3D: cadera -> rodilla -> tobillo. Misma idea que
## `clip_fit._solve_leg`: el plano de flexion lo fija `pole` (aqui, adelante) y
## las bases que devuelve son MUNDIALES. `foot_basis` es la orientacion plana
## del pie (la de reposo).
static func _solve_leg(hip: Vector3, thigh_rest: Transform3D,
		shin_rest: Transform3D, ankle_rest_pos: Vector3, target: Vector3,
		foot_basis: Basis) -> Dictionary:
	var l1 := thigh_rest.origin.distance_to(shin_rest.origin)
	var l2 := shin_rest.origin.distance_to(ankle_rest_pos)
	var to_target := target - hip
	var dist := to_target.length()
	var max_reach := l1 + l2 - IK_EPS
	var reach := clampf(dist, 0.02, max_reach)
	var u := Vector3.DOWN
	if dist > 1e-6:
		u = to_target / dist
	# plano de flexion: adelante (-Z), perpendicular al hueso
	var pole := Vector3(0.0, 0.0, -1.0)
	pole = pole - u * pole.dot(u)
	if pole.length() < 0.03:
		pole = Vector3.RIGHT - u * u.x
	pole = pole.normalized()
	var along := (l1 * l1 - l2 * l2 + reach * reach) / (2.0 * reach)
	var out := sqrt(maxf(l1 * l1 - along * along, 0.0))
	var knee := hip + u * along + pole * out
	var ankle := hip + u * reach
	var q1 := Quaternion((shin_rest.origin - thigh_rest.origin).normalized(),
			(knee - hip).normalized())
	var q2 := Quaternion((ankle_rest_pos - shin_rest.origin).normalized(),
			(ankle - knee).normalized())
	return {
		"thigh": Basis(q1) * thigh_rest.basis,
		"shin": Basis(q2) * shin_rest.basis,
		"foot": foot_basis,
		"pole": pole,
		"short": maxf(0.0, dist - max_reach),
	}


## Instala los tiempos de mezcla idle <-> walk/run en el `AnimationPlayer` del
## esqueleto. `set_blend_time` exige que las animaciones existan, y la arena
## instala el "walk" DESPUES de llamar a `build()`: por eso aqui se deja la
## animacion tambien en la libreria (la arena la reemplaza por la misma) y luego
## se configuran las mezclas. Devuelve true si habia AnimationPlayer e idle.
static func _ensure_blend_times(sk: Skeleton3D, anim: Animation,
		gait: String) -> bool:
	var ap := _find_animation_player(sk)
	if ap == null:
		return false
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib == null:
		return false
	if not lib.has_animation(gait):
		lib.add_animation(gait, anim)
	if not lib.has_animation("idle"):
		return false
	return install_blend_times(sk)


## Instala los tiempos de mezcla entre las animaciones que EXISTAN en el
## `AnimationPlayer` del esqueleto. Devuelve true si habia AnimationPlayer.
## Mezclar idle<->walk (y walk<->run si estan) es lo que evita el POP al
## arrancar/parar: la arena hace `play("idle")` / `play("walk")` sin mezcla
## propia y Godot interpola durante `BLEND_*` segundos.
static func install_blend_times(sk: Skeleton3D) -> bool:
	if sk == null:
		return false
	var ap := _find_animation_player(sk)
	if ap == null or not ap.has_animation_library(""):
		return false
	var lib := ap.get_animation_library("")
	if lib == null:
		return false
	var pairs := [
		["idle", "walk", BLEND_IN_S],
		["walk", "idle", BLEND_OUT_S],
		["idle", "run", BLEND_IN_S],
		["run", "idle", BLEND_OUT_S],
		["walk", "run", BLEND_IN_S],
		["run", "walk", BLEND_OUT_S],
	]
	for pair in pairs:
		if lib.has_animation(String(pair[0])) and lib.has_animation(String(pair[1])):
			ap.set_blend_time(String(pair[0]), String(pair[1]), float(pair[2]))
	return true


## Mezcla al arrancar el paso (s) y al pararlo. DISENO: 0.12 s es menos de un
## paso y suficiente para que no se vea el salto de pose.
const BLEND_IN_S := 0.12
const BLEND_OUT_S := 0.15


static func _find_animation_player(sk: Skeleton3D) -> AnimationPlayer:
	var node: Node = sk
	while node != null:
		for child in node.get_children():
			if child is AnimationPlayer:
				return child as AnimationPlayer
		node = node.get_parent()
	return null


static func _info(anim: Animation, tracks: int, gait: String) -> Dictionary:
	return {
		"anim": anim,
		"length": anim.length,
		"keys": KEYS,
		"tracks": tracks,
		"cycle_m": cycle_m(gait),
		"step_m": step_m(gait),
		"stride_m": cycle_m(gait),
		"thigh_angle": thigh_angle(gait),
		"gait": gait,
		"profile": profile(gait),
		"hip_base_y": hips_base_y(gait),
	}
