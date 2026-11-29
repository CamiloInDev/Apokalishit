class_name SwingClip
extends RefCounted
## Clip de golpe PROPIO (geometria/animacion nuestras, sin assets de Kenshi) y
## su version retimeada a los tiempos medidos.
##
## El clip de origen es un arco de katana en 4 poses:
##
##     t=0.00  rest    (arma abajo)
##     t=0.40  raised  (amago: aqui esta el `hesitate point` de Kenshi)
##     t=0.65  struck  (impacto: aqui esta el `anim stop frame`)
##     t=1.00  rest    (recuperacion)
##
## `Retimer` estira/comprime esos tramos para que `raised` caiga en
## `hesitate_s` y `struck` en `impact_s`. Si el clip medido termina en el golpe
## (playback_s == impact_s, como "Cut left"), la recuperacion se recorta.

const RT := preload("res://scripts/retiming.gd")

const REST_X := -0.35
const RAISED_X := -1.85
const STRUCK_X := 0.95
const ELBOW_REST := 0.50
const ELBOW_RAISED := 0.90
const ELBOW_STRIKE := 0.15

## Instantes del clip de origen (segundos, 1 s de clip).
const SRC_MARKS := [0.0, 0.40, 0.65, 1.00]

const TRACK_SHOULDER := 0
const TRACK_ELBOW := 1


## Clip original, sin retimear. Es el que se sustituira por el .glb del
## humanoide cuando exista; el retiming no cambia.
static func source_animation() -> Animation:
	var anim := Animation.new()
	anim.length = float(SRC_MARKS[3])
	_add_rot_track(anim, "Shoulder", [REST_X, RAISED_X, STRUCK_X, REST_X])
	_add_rot_track(anim, "Elbow", [ELBOW_REST, ELBOW_RAISED, ELBOW_STRIKE, ELBOW_REST])
	return anim


static func _add_rot_track(anim: Animation, path: String, angles: Array) -> void:
	var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(ti, NodePath(path))
	for i in angles.size():
		anim.track_insert_key(ti, float(SRC_MARKS[i]), Quaternion(Vector3.RIGHT, float(angles[i])))


## Clip retimeado para una tecnica concreta.
## Devuelve {anim, source, retimer, duration, valid}.
static func build(tech: Dictionary) -> Dictionary:
	var retimer := RT.from_technique(tech, SRC_MARKS)
	var source := source_animation()
	var anim := retimer.retime_animation(source)
	return {
		"anim": anim,
		"source": source,
		"retimer": retimer,
		"duration": retimer.duration(),
		"valid": retimer.is_valid(),
	}


## Muestrea el clip retimeado en el instante t (esquinas en radianes).
static func sample(anim: Animation, t: float) -> Dictionary:
	var out := {"shoulder_x": REST_X, "elbow_x": ELBOW_REST}
	if anim == null:
		return out
	var tt := clampf(t, 0.0, anim.length)
	if anim.get_track_count() > TRACK_SHOULDER:
		out.shoulder_x = _angle_at(anim, TRACK_SHOULDER, tt)
	if anim.get_track_count() > TRACK_ELBOW:
		out.elbow_x = _angle_at(anim, TRACK_ELBOW, tt)
	return out


static func _angle_at(anim: Animation, track: int, t: float) -> float:
	var n := anim.track_get_key_count(track)
	if n == 0:
		return 0.0
	if n == 1:
		return _quat_angle(anim.track_get_key_value(track, 0))
	for k in range(1, n):
		if anim.track_get_key_time(track, k) >= t:
			var t0 := anim.track_get_key_time(track, k - 1)
			var t1 := anim.track_get_key_time(track, k)
			var q0: Variant = anim.track_get_key_value(track, k - 1)
			var q1: Variant = anim.track_get_key_value(track, k)
			if not (q0 is Quaternion) or not (q1 is Quaternion):
				return 0.0
			var u := 0.0 if t1 <= t0 else (t - t0) / (t1 - t0)
			return _quat_angle((q0 as Quaternion).slerp(q1, u))
	return _quat_angle(anim.track_get_key_value(track, n - 1))


static func _quat_angle(q: Variant) -> float:
	if q is Quaternion:
		return (q as Quaternion).get_euler().x
	return 0.0
