class_name WalkClip
extends RefCounted
## COMPATIBILIDAD del paso procedural (carril BR) -> ciclo propio (carril BX).
##
## El ciclo de caminar vive ahora en `walk_cycle.gd` (dos cadencias, contacto
## real con IK de 2 huesos, bucle sin costura). Este archivo se conserva como
## ENVOLTORIO con la API que ya usaban `arena_model.gd` y `test_auto_combat.gd`
## (`build`, `phase_advance`, `pose_at`, `foot_forward`, `hips_bob`, constantes
## del perfil de andar), para no tocar la arena ni romper esas suites.
##
## Lo que devuelve es el perfil `walk` de `WalkCycle`; `run` se construye con
## `WalkCycle.build(sk, path, "run")`. Ver `docs/m0-caminar.md`.

const WC := preload("res://scripts/walk_cycle.gd")

## Geometria del rig (medida) y zancada del perfil de ANDAR.
const FEMUR_M := WC.FEMUR_M
const SHIN_M := WC.SHIN_M
const LEG_LEN_M := WC.LEG_LEN_M
const STEP_M := 0.70
const CYCLE_M := STEP_M * 2.0
const KEYS := WC.KEYS

const BONE_HIPS := WC.BONE_HIPS
const BONE_SPINE := WC.BONE_SPINE
const BONE_THIGH_L := WC.BONE_THIGH_L
const BONE_THIGH_R := WC.BONE_THIGH_R
const BONE_SHIN_L := WC.BONE_SHIN_L
const BONE_SHIN_R := WC.BONE_SHIN_R
const BONE_FOOT_L := WC.BONE_FOOT_L
const BONE_FOOT_R := WC.BONE_FOOT_R
const BONE_UPPERARM_L := WC.BONE_UPPERARM_L
const BONE_UPPERARM_R := WC.BONE_UPPERARM_R
const BONE_FOREARM_L := WC.BONE_FOREARM_L
const BONE_FOREARM_R := WC.BONE_FOREARM_R
const ROTATION_BONES := WC.ROTATION_BONES


## Apertura del femur del perfil de andar (rad).
static func thigh_angle() -> float:
	return WC.thigh_angle(WC.GAIT_WALK)


## Duracion de un ciclo de andar a `speed` (s).
static func cycle_duration(speed: float) -> float:
	return WC.cycle_duration(speed, WC.GAIT_WALK)


## Avance de fase de andar al andar `delta` s a `speed` m/s.
static func phase_advance(speed: float, delta: float) -> float:
	return WC.phase_advance(speed, delta, WC.GAIT_WALK)


## Angulos sagitales de la pose de diseno (rad, + = adelante).
static func pose_at(phase: float) -> Dictionary:
	return WC.pose_at(phase, WC.GAIT_WALK)


## Desplazamiento horizontal del pie (+ = adelante) en `phase`.
static func foot_forward(phase: float, left := true) -> float:
	return WC.foot_forward(phase, left, WC.GAIT_WALK)


## Oscilacion vertical de la cadera (m) alrededor de su base.
static func hips_bob(phase: float) -> float:
	return WC.hips_bob(phase, WC.GAIT_WALK)


## Clip de andar (perfil `walk`) para `sk`.
static func build(sk: Skeleton3D, skeleton_path: String) -> Dictionary:
	return WC.build(sk, skeleton_path, WC.GAIT_WALK)
