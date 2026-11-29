class_name Retimer
extends RefCounted
## Remapeo temporal (retiming) de una animacion para que sus fases caigan en
## los tiempos MEDIDOS de Kenshi.
##
## El problema: un clip cualquiera (CC0, Mixamo, propio) tiene su propio ritmo.
## Kenshi define `hesitate point`, `anim stop frame` y `acceptable end time` como
## fracciones del clip. Si se reproduce tal cual, el impacto no cae donde debe y
## el feel se pierde.
##
## La solucion: un mapa piecewise-linear de tiempo
##
##     src_marks[0] -> dst_marks[0]
##     src_marks[1] -> dst_marks[1]
##     ...
##
## donde `src_marks` son los instantes del clip original (p. ej. donde esta
## levantado el arma y donde golpea) y `dst_marks` los tiempos medidos en
## segundos (0, hesitate_s, impact_s, playback_s). El mapa se aplica a TODAS las
## claves de la animacion, y las claves posteriores al ultimo src_mark se
## descartan: el clip se corta donde Kenshi corta.
##
## Nada de esto usa datos de Kenshi: solo los tiempos medidos en el CSV.

const MIN_EPS := 0.001

## Marcas de origen (segundos dentro del clip original), crecientes.
var src_marks := PackedFloat64Array()
## Marcas de destino (segundos absolutos medidos), crecientes.
var dst_marks := PackedFloat64Array()
var _valid := true


func _init(src: Array, dst: Array) -> void:
	src_marks = PackedFloat64Array()
	dst_marks = PackedFloat64Array()
	_valid = src.size() == dst.size() and src.size() >= 2
	if _valid:
		for i in src.size():
			var s := float(src[i])
			var d := float(dst[i])
			if not is_finite(s) or not is_finite(d) or d < 0.0:
				_valid = false
				break
			if i > 0 and (s <= float(src[i - 1]) or d <= float(dst[i - 1])):
				_valid = false
				break
			src_marks.append(s)
			dst_marks.append(d)
	if not _valid:
		# fallback identidad para no romper al llamador; is_valid() avisa
		src_marks = PackedFloat64Array([0.0, 1.0])
		dst_marks = PackedFloat64Array([0.0, 1.0])


func is_valid() -> bool:
	return _valid


## Duracion del clip ya retimeado (segundos).
func duration() -> float:
	return dst_marks[dst_marks.size() - 1] if not dst_marks.is_empty() else 0.0


## Tiempo de destino para un instante del clip original. Fuera de rango se
## sujeta a los extremos (el clip no existe antes de 0 ni despues del final).
func map(t: float) -> float:
	if dst_marks.size() < 2:
		return t
	if t <= src_marks[0]:
		return dst_marks[0]
	if t >= src_marks[src_marks.size() - 1]:
		return dst_marks[dst_marks.size() - 1]
	for i in range(1, src_marks.size()):
		if t <= src_marks[i]:
			var span := src_marks[i] - src_marks[i - 1]
			if span <= 0.0:
				return dst_marks[i]
			var u := (t - src_marks[i - 1]) / span
			return lerpf(dst_marks[i - 1], dst_marks[i], u)
	return dst_marks[dst_marks.size() - 1]


## Devuelve una COPIA de `anim` con todas las claves remapeadas, recortada al
## ultimo src_mark y con `length` igual a duration(). El original no se toca.
##
## IMPORTANTE: las claves NO se remapean en el sitio con `track_set_key_time`.
## Ese setter REORDENA el track para mantenerlo ordenado por tiempo, asi que al
## mover una clave a un instante posterior al de la siguiente clave aun sin
## procesar, los indices se desplazan y se corrompe el clip (medido: un impacto
## de 1.133 s dejaba las claves en 0 / 0.013 / 1.0 / 1.5 en vez de
## 0 / 0.013 / 1.133 / 1.5).
##
## Tampoco existe `track_clear_keys` en Godot 4.7 (no hay forma de vaciar un
## track). Por eso el resultado se CONSTRUYE desde cero: se crea un `Animation`
## nuevo, se recrea cada track con su ruta, tipo e interpolacion, y se insertan
## las claves ya remapeadas y ordenadas con `track_insert_key`.
func retime_animation(anim: Animation) -> Animation:
	if anim == null:
		push_error("Retimer: animacion nula")
		return null
	var out := Animation.new()
	out.step = anim.step
	var src_end := src_marks[src_marks.size() - 1]
	var last_time := 0.0
	for ti in anim.get_track_count():
		# recoger claves dentro del tramo de origen, ya remapeadas
		var keys: Array = []
		for k in anim.track_get_key_count(ti):
			var t := anim.track_get_key_time(ti, k)
			if t > src_end + 1e-6:
				continue
			keys.append([map(t), anim.track_get_key_value(ti, k)])
		if keys.is_empty():
			continue

		var ttype := anim.track_get_type(ti)
		var nti := out.add_track(ttype)
		out.track_set_path(nti, anim.track_get_path(ti))
		out.track_set_interpolation_type(nti, anim.track_get_interpolation_type(ti))
		out.track_set_interpolation_loop_wrap(nti, anim.track_get_interpolation_loop_wrap(ti))
		if ttype == Animation.TYPE_VALUE:
			out.value_track_set_update_mode(nti, anim.value_track_get_update_mode(ti))

		var prev := -INF
		for item in keys:
			var nt: float = item[0]
			# monotonico estricto: dos claves en el mismo instante rompen el
			# interpolado de tramos de Godot
			if nt <= prev:
				nt = prev + 1e-6
			out.track_insert_key(nti, nt, item[1])
			prev = nt
			last_time = maxf(last_time, nt)

	out.length = maxf(duration(), last_time)
	out.loop_mode = Animation.LOOP_NONE
	return out


## Donde cae el PICO del amago, como fraccion del `hesitate point` medido, en los
## clips que traen una marca de pico (5 marcas). En Kenshi el pico visual no esta
## en el `hesitate` (26-36 % de la animacion en los cortes descendentes, 70 % en
## `chop left`, frente a 20-60 % del dato): el arma llega arriba antes y empieza a
## caer antes del impacto. Ver `docs/referencia-kenshi.md` §5 y §8.1.
const PEAK_OF_HESITATE := 0.55

## Construye el Retimer de una tecnica a partir de las marcas del clip de
## origen. Si el playback medido coincide con el impacto (el clip termina en el
## golpe, como "Cut left"), se omiten las marcas de recuperacion y el clip se
## recorta en el impacto.
##
## Dos perfiles, segun cuantas marcas traiga el clip:
##   * 4 marcas (`swing_clip.gd`): rest -> raised -> struck -> rest, que caen en
##     0 / hesitate / impact / playback. Comportamiento historico, no cambia.
##   * 5 o mas marcas (`bone_clip.gd`): ademas del amago hay una marca de PICO
##     entre el reposo y el `hesitate` y una marca intermedia (el arma bajando)
##     justo en el `hesitate`, asi que el pico va a `PEAK_OF_HESITATE x hesitate`.
static func from_technique(tech: Dictionary, src_marks_in: Array) -> Retimer:
	var p: Dictionary = tech.get("phases", {})
	var hesitate := maxf(float(p.get("hesitate_s", 0.0)), MIN_EPS)
	var impact := float(p.get("impact_s", hesitate + MIN_EPS))
	if impact <= hesitate + MIN_EPS:
		impact = hesitate + MIN_EPS
	var playback := float(tech.get("playback_s", impact))
	if playback <= impact + MIN_EPS:
		playback = impact

	var src: Array = []
	var dst: Array = []
	if src_marks_in.size() >= 5:
		# rest -> peak -> coast(=hesitate) -> struck(=impact) [-> rest(=playback)]
		for i in 4:
			src.append(float(src_marks_in[i]))
		dst = [0.0, hesitate * PEAK_OF_HESITATE, hesitate, impact]
		if playback > impact + MIN_EPS:
			src.append(float(src_marks_in[4]))
			dst.append(playback)
		return Retimer.new(src, dst)

	var n := mini(src_marks_in.size(), 3)
	for i in n:
		src.append(float(src_marks_in[i]))
	dst = [0.0, hesitate, impact]
	if playback > impact + MIN_EPS and src_marks_in.size() > 3:
		src.append(float(src_marks_in[3]))
		dst.append(playback)
	return Retimer.new(src, dst)
