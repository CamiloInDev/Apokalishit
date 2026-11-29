extends RefCounted
## Medidas de un clip sobre el rig del M0, compartidas por `dump_our_clips.gd`
## (que las escribe a JSON) y `test_compare_clips.gd` (que las comprueba). Al
## vivir en un solo sitio, el volcado y su test no pueden medir cosas distintas.
##
## CONVENIO (el de `scripts/ogre_measure.py`, adaptado al rig M0)
## -------------------------------------------------------------
##   * x = derecha NEGATIVA (mano derecha en -X), y = arriba, z = ATRAS; por eso
##     "adelante" es -z.
##   * pitch positivo = el hueso va ADELANTE. Para los huesos que apuntan hacia
##     arriba (`spine`, `chest`) el positivo los echa ATRAS, igual que
##     `bone_clip.gd`; el torso se publica con ese signo (adelante = negativo).
##   * hombro: `shoulder_swing_deg` es el angulo 3D entre el humero y su rest
##     (0..180, estable, el que usa el veredicto); `shoulder_pitch_deg` es el
##     pitch sagital firmado, que se vuelve ambiguo cuando el brazo barre en el
##     plano lateral (ahi la proyeccion salta de signo).
##   * codo y rodilla = giro del segmento hijo respecto al padre, menos el mismo
##     giro en el rest (0 = recto, negativo = flexionado como en
##     `docs/referencia-kenshi.md` §5), medido en 3D.
##   * mano y paso en metros relativos a la cadera (ni el clip propio ni el
##     volcado animan la raiz). `stance_width_m` es la separacion LATERAL de los
##     tobillos (no depende de la raiz); `step_m` es el avance del pie derecho
##     respecto al izquierdo y hereda el patinaje del volcado (su raiz horneada
##     se descarto, `docs/anim-retarget.md` §3.3), asi que se informa con cuidado.

const JOINTS := [
	"hips", "spine", "chest", "neck", "head",
	"shoulder.R", "upperarm.R", "forearm.R", "hand.R",
	"thigh.R", "shin.R", "foot.R",
	"shoulder.L", "upperarm.L", "forearm.L", "hand.L",
	"thigh.L", "shin.L", "foot.L",
]

## Columnas que escribe el volcado y comprueba el comparador. El orden es el de
## la tabla de `scripts/compare_clips.py` (que solo usa un subconjunto).
const METRICS := [
	"shoulder_swing_deg", "shoulder_pitch_deg", "elbow_deg",
	"torso_pitch_deg", "torso_yaw_deg", "knee_R_deg", "knee_L_deg",
	"hip_pitch_R_deg", "hand_height_m", "hand_forward_m", "hand_lateral_m",
	"stance_width_m", "step_m", "hips_drop_m",
]


## Posiciones del bind (globales) y los segmentos de reposo que hacen falta para
## medir giros relativos: {pos: {hueso: Vector3}, uparm, forearm, thigh_R, ...}.
static func rest_positions(sk: Skeleton3D) -> Dictionary:
	var pos := {}
	for name in JOINTS:
		var b := sk.find_bone(String(name))
		pos[name] = sk.get_bone_global_rest(b).origin if b >= 0 else Vector3.ZERO
	return {
		"pos": pos,
		"uparm": pos["forearm.R"] - pos["upperarm.R"],
		"forearm": pos["hand.R"] - pos["forearm.R"],
		"thigh_R": pos["shin.R"] - pos["thigh.R"],
		"shin_R": pos["foot.R"] - pos["shin.R"],
		"thigh_L": pos["shin.L"] - pos["thigh.L"],
		"shin_L": pos["foot.L"] - pos["shin.L"],
		"torso": pos["neck"] - pos["hips"],
		"shoulders": pos["shoulder.R"] - pos["shoulder.L"],
	}


## Medidas de la pose actual; incluye `_hand_rel` (mano menos cadera) para el
## volcado, que no se publica como metrica.
static func measure(sk: Skeleton3D, rest: Dictionary) -> Dictionary:
	var p: Dictionary = rest["pos"]
	var j := {}
	for name in JOINTS:
		var b := sk.find_bone(String(name))
		j[name] = sk.get_bone_global_pose(b).origin if b >= 0 else Vector3.ZERO

	var up_arm: Vector3 = j["forearm.R"] - j["upperarm.R"]
	var fore_arm: Vector3 = j["hand.R"] - j["forearm.R"]
	var thigh: Vector3 = j["shin.R"] - j["thigh.R"]
	var shin: Vector3 = j["foot.R"] - j["shin.R"]
	var thigh_l: Vector3 = j["shin.L"] - j["thigh.L"]
	var shin_l: Vector3 = j["foot.L"] - j["shin.L"]
	var torso: Vector3 = j["neck"] - j["hips"]
	var shoulder_line: Vector3 = j["shoulder.R"] - j["shoulder.L"]
	var hand_rel: Vector3 = j["hand.R"] - j["hips"]

	return {
		"shoulder_swing_deg": rad_to_deg(up_arm.angle_to(rest["uparm"])),
		"shoulder_pitch_deg": rad_to_deg(sagittal(rest["uparm"], up_arm)),
		"elbow_deg": rad_to_deg(bend(up_arm, fore_arm)
				- bend(rest["uparm"], rest["forearm"])),
		"torso_pitch_deg": rad_to_deg(sagittal(rest["torso"], torso)),
		"torso_yaw_deg": rad_to_deg(yaw(rest["shoulders"], shoulder_line)),
		"knee_R_deg": -rad_to_deg(bend(thigh, shin)
				- bend(rest["thigh_R"], rest["shin_R"])),
		"knee_L_deg": -rad_to_deg(bend(thigh_l, shin_l)
				- bend(rest["thigh_L"], rest["shin_L"])),
		"hip_pitch_R_deg": rad_to_deg(sagittal(rest["thigh_R"], thigh)),
		"hand_height_m": hand_rel.y,
		"hand_forward_m": -hand_rel.z,
		"hand_lateral_m": hand_rel.x,
		"stance_width_m": absf(j["foot.R"].x - j["foot.L"].x),
		"step_m": j["foot.R"].z - j["foot.L"].z,
		"hips_drop_m": j["hips"].y - p["hips"].y,
		"_hand_rel": hand_rel,
	}


## Reproduce `anim` en `ap` y muestrea `samples` tiempos NORMALIZADOS (0..1).
## Devuelve {measures: {nombre: [n numeros]}, hand: [[t,x,y,z]...],
## bones: {hueso: [{t,q}]}}. `q` es el delta de rotacion en el mundo del rig
## respecto al rest: el mismo convenio que el volcado de MCA, para que los dos
## JSON se puedan mirar con las mismas herramientas.
static func sample(tree: SceneTree, sk: Skeleton3D, ap: AnimationPlayer,
		anim: Animation, rest: Dictionary, samples: int,
		name: String = "measured") -> Dictionary:
	reset(sk)
	ap.get_animation_library("").add_animation(name, anim)
	ap.play(name)
	ap.pause()
	var duration := float(anim.length)
	var cols := {}
	for key in METRICS:
		cols[key] = []
	var hand := []
	var bones := {}
	for b in sk.get_bone_count():
		bones[sk.get_bone_name(b)] = []
	for i in samples:
		var tn := 1.0 if samples <= 1 else float(i) / float(samples - 1)
		ap.seek(duration * tn, true)
		await tree.process_frame
		var m := measure(sk, rest)
		for key in METRICS:
			(cols[key] as Array).append(float(m[key]))
		var h: Vector3 = m["_hand_rel"]
		hand.append([tn, h.x, h.y, h.z])
		for b in sk.get_bone_count():
			var delta: Basis = sk.get_bone_global_pose(b).basis \
					* sk.get_bone_global_rest(b).basis.inverse()
			var q := delta.get_rotation_quaternion()
			(bones[sk.get_bone_name(b)] as Array).append(
					{"t": tn, "q": [q.x, q.y, q.z, q.w]})
	ap.get_animation_library("").remove_animation(name)
	reset(sk)
	return {"measures": cols, "hand": hand, "bones": bones}


## Marcas normalizadas del clip retimeado (0..1), para mirar el gesto en el
## mismo punto relativo. El retimer de 5 marcas deja pico / hesitate / impacto /
## recuperacion en dst[1..3]; si el clip medido termina en el golpe, no hay
## recuperacion y el impacto es el final.
static func marks(retimer, duration: float) -> Dictionary:
	var out := {"end": 1.0}
	if duration <= 0.0 or retimer == null:
		return out
	var src: PackedFloat64Array = retimer.src_marks
	var dst: PackedFloat64Array = retimer.dst_marks
	if dst.size() >= 4:
		out["peak"] = dst[1] / duration
		out["hesitate"] = dst[2] / duration
		out["impact"] = dst[3] / duration
	elif dst.size() >= 2:
		out["hesitate"] = dst[dst.size() - 2] / duration
		out["impact"] = 1.0
	if src.size() >= 1:
		out["src_end"] = src[src.size() - 1]
	return out


static func reset(sk: Skeleton3D) -> void:
	for b in sk.get_bone_count():
		sk.set_bone_pose(b, sk.get_bone_rest(b))


## Giro de `rest_v` a `pose_v` en el plano sagital. Positivo = ADELANTE.
## Es `ogre_measure.sagittal_delta` con el eje de avance espejado (el M0 mira a
## -Z): un brazo que sube adelante da positivo; el torso que se inclina adelante,
## negativo.
static func sagittal(rest_v: Vector3, pose_v: Vector3) -> float:
	var dot := rest_v.y * pose_v.y + rest_v.z * pose_v.z
	var cross := rest_v.y * pose_v.z - rest_v.z * pose_v.y
	return atan2(cross, dot)


## Angulo en 3D entre los dos segmentos (0 = alineados). Se resta el valor del
## rest: codo/rodilla en 0 = recto.
static func bend(v1: Vector3, v2: Vector3) -> float:
	if v1.length() < 1e-6 or v2.length() < 1e-6:
		return 0.0
	return v1.angle_to(v2)


## Giro lateral (yaw) en el plano horizontal. Positivo = el hombro derecho va
## ATRAS (gira hacia su derecha), el convenio de `bone_clip.gd`.
static func yaw(rest_v: Vector3, pose_v: Vector3) -> float:
	var dot := rest_v.x * pose_v.x + rest_v.z * pose_v.z
	var cross := rest_v.z * pose_v.x - rest_v.x * pose_v.z
	return atan2(cross, dot)
