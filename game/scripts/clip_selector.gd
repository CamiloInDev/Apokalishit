class_name ClipSelector
extends RefCounted
## SELECTOR DE CLIP por tecnica: elige entre el clip SAGITAL (`bone_clip.gd`), el
## DESCENDENTE (`clip_downward.gd`) y el LATERAL (`clip_lateral.gd`) y expone la
## MISMA API que `BoneClip`, para que la arena y el test A/B no sepan de que
## modulo viene el clip.
##
## POR QUE EXISTE
## -------------
## La arena y el A/B construian siempre `BoneClip`: un golpe casi sagital (el
## brazo sube y baja por el plano del cuerpo). Los otros dos clips propios
## existen porque la referencia medida ensena dos planos mas:
##   * `clip_downward.gd` (ver `docs/m0-clip-downward.md`): la hoja sube por
##     encima de la cabeza y cae adelante (diagonal), como `katana_zangeki1`
##     (clase **descendente**, mano 0.86 m sobre la cadera y caida de 0.87 m).
##   * `clip_lateral.gd` (ver `docs/m0-clip-lateral.md`): la mano barre
##     CRUZANDO el eje del cuerpo, como `katana_kiriharai` (clase **lateral**).
## Un solo clip para 82 tecnicas mezcla tres planos de golpe; este archivo elige
## el que corresponde.
##
## REGLA (por `animation` y `id`, en minusculas). PRIORIDAD: lateral -> combo ->
## bigchop -> pesado -> descendente -> sagital.
##
## 1. LATERAL si `animation` o `id` contiene alguna de `LATERAL_KEYS`:
##
##     "chop left"   la base de Kenshi llama asi al corte lateral (yaw 98 grados)
##     "cross"       cortes cruzados (`nitoryu_cross_slash`)
##     "x cut"/"x_cut"  la X de dos espadas (`nitoryu_x_cut`)
##     "kiriharai"   el barrido lateral medido en MCA Extended
##     "spin"        giro con la hoja barriendo (`nitoryu_spin`)
##     "sweep"       barridos (`nitoryu_twin_sweep`)
##     "fan"         abanico (`nitoryu_fan_sweep`)
##     "figure eight"/"figure_eight"  el 8 cruza el cuerpo dos veces
##
## 2. COMBO si contiene "combo" (`downward combo`, `nitoryu_off_hand_combo`,
##    `nitoryu_two_step`): gesto de dos tiempos con dos picos de hoja.
##
## 3. BIGCHOP si contiene "bigchop"/"big chop" (`heavy downcut v2` anima
##    `bigchopv2`, y `nitoryu_big_chop`/`_2`/`nitoryu_our_rengeki`): hacha por
##    encima de la cabeza, punta a 2.62 m en el amago.
##
## 4. PESADO si contiene "heavy downcut"/"heavy swing"/"heavy": amago largo y
##    atras con sobrepaso (`heavy downcut`, `heavy swing`).
##
## 5. DESCENDENTE si contiene alguna de `DOWNWARD_KEYS`:
##
##     "chop"        "chop down"/"chop down static": el corte descendente de la
##                   base (`Downward cut`, y casi todas las de Nitoryu)
##     "downward"    el nombre explicito (`nitoryu_off_hand_downward_cut`)
##     "down"        por si la animacion se llama solo "down"
##     "zangeki"     el nombre japones del corte descendente (`katana_zangeki1`)
##     "overhead"    tajos por encima de la cabeza (`nitoryu_twin_overhead`)
##
## 6. Cualquier otra tecnica va al clip SAGITAL (bloqueos, patadas, mordiscos,
##    `ma chudan`...). El prefijo `nitoryu_` NO basta: `nitoryu_spin` es lateral
##    y `nitoryu_beat_and_cut` se queda en el sagital. La lista exacta que sale
##    de esta regla esta en `docs/m0-clips.md`.
##
## Uso (identico a `BoneClip` mas `clip`):
##
##     var clip := ClipSelector.build(sk, skel_path, tech)
##     # {anim, source, retimer, duration, valid, skeleton_path, clip}
##     var uni := ClipSelector.uniform_variant(clip)   # control del A/B
##     var idle := ClipSelector.idle_animation(sk, skel_path)
##
## `clip` vale "sagital", "descendente", "lateral", "pesado", "bigchop" o
## "combo" y es lo que anotan el HUD y el CSV del A/B.

const BC := preload("res://scripts/bone_clip.gd")
const CD := preload("res://scripts/clip_downward.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const CH := preload("res://scripts/clip_heavy.gd")
const CB := preload("res://scripts/clip_bigchop.gd")
const CC := preload("res://scripts/clip_combo.gd")
const CF := preload("res://scripts/clip_fit.gd")

const CLIP_SAGITAL := "sagital"
const CLIP_DESCENDENTE := "descendente"
const CLIP_LATERAL := "lateral"
const CLIP_PESADO := "pesado"
const CLIP_BIGCHOP := "bigchop"
const CLIP_COMBO := "combo"

## Palabras que marcan un golpe lateral/cruzado. Se buscan en `id` + `animation`
## en minusculas; el orden no importa. Ver la cabecera para el porque de cada una.
const LATERAL_KEYS := [
	"chop left",
	"cross",
	"x cut",
	"x_cut",
	"kiriharai",
	"spin",
	"sweep",
	"fan",
	"figure eight",
	"figure_eight",
]

## Palabras que marcan un golpe descendente (la hoja sube y cae adelante). Se
## miran DESPUES de las laterales: "chop left" tambien lleva "chop".
const DOWNWARD_KEYS := [
	"chop",
	"downward",
	"down",
	"zangeki",
	"overhead",
	"heavy",
]

## Palabras que marcan un combo de dos tiempos (`downward combo`). Se miran
## ANTES que las descendentes porque "downward combo" tambien lleva "downward".
const COMBO_KEYS := [
	"combo",
]

## Palabras que marcan el gesto de `bigchopv2` (hacha por encima de la cabeza,
## 6 poses, punta a 2.62 m en el amago). Se mira el campo `animation`, que es el
## que trae el mod; el id `nitoryu_big_chop` tambien cae aqui.
const BIGCHOP_KEYS := [
	"bigchop",
	"big chop",
	"big_chop",
]

## Palabras que marcan el `heavy downcut`/`heavy swing` (amago largo y atras,
## sobrepaso). `heavy downcut v2` ya se lo lleva `BIGCHOP_KEYS` (su animacion es
## `bigchopv2`), asi que la prioridad bigchop -> pesado importa.
const HEAVY_KEYS := [
	"heavy downcut",
	"heavy swing",
	"heavy",
]

const CLIP_KINDS := [CLIP_SAGITAL, CLIP_DESCENDENTE, CLIP_LATERAL,
		CLIP_PESADO, CLIP_BIGCHOP, CLIP_COMBO]


## Clip que le toca a una tecnica, por orden de prioridad: lateral -> combo ->
## bigchop -> pesado -> descendente -> sagital.
static func kind_of(tech: Dictionary) -> String:
	if is_lateral(tech):
		return CLIP_LATERAL
	if _matches(tech, COMBO_KEYS):
		return CLIP_COMBO
	if _matches(tech, BIGCHOP_KEYS):
		return CLIP_BIGCHOP
	if _matches(tech, HEAVY_KEYS):
		return CLIP_PESADO
	if is_downward(tech):
		return CLIP_DESCENDENTE
	return CLIP_SAGITAL


## `true` si la tecnica es lateral/cruzada segun `LATERAL_KEYS`.
static func is_lateral(tech: Dictionary) -> bool:
	return _matches(tech, LATERAL_KEYS)


## `true` si la tecnica es descendente segun `DOWNWARD_KEYS`. Ojo: no descarta
## las laterales; `kind_of` aplica la prioridad.
static func is_downward(tech: Dictionary) -> bool:
	return _matches(tech, DOWNWARD_KEYS)


static func _matches(tech: Dictionary, keys: Array) -> bool:
	var haystack := (String(tech.get("id", "")) + " " \
			+ String(tech.get("animation", ""))).to_lower()
	for key in keys:
		if haystack.contains(String(key)):
			return true
	return false


## Clip retimeado a la tecnica, con la forma de `BoneClip.build` mas `clip`.
## El `clip` se guarda en el diccionario para que `uniform_variant()` sepa a que
## modulo despachar sin volver a mirar la tecnica.
##
## Si el volcado local de la animacion base existe (`re/kenshi/reference/`,
## ignorado por git), se devuelve el clip DENSO de `clip_fit.gd` (12-26 claves
## por hueso, error <= 4.2 grados en las marcas) y `dense = true`. Si no existe
## (maquina sin la referencia, CI), cae al clip de 5-7 poses de siempre: el
## juego nunca depende del volcado.
static func build(sk: Skeleton3D, skeleton_path: String, tech: Dictionary) -> Dictionary:
	var kind := kind_of(tech)
	var dense := dense_clip(sk, skeleton_path, tech, kind)
	if not dense.is_empty():
		return dense
	var clip: Dictionary
	if kind == CLIP_LATERAL:
		clip = CL.build(sk, skeleton_path, tech)
	elif kind == CLIP_COMBO:
		clip = CC.build(sk, skeleton_path, tech)
	elif kind == CLIP_BIGCHOP:
		clip = CB.build(sk, skeleton_path, tech)
	elif kind == CLIP_PESADO:
		clip = CH.build(sk, skeleton_path, tech)
	elif kind == CLIP_DESCENDENTE:
		clip = CD.build(sk, skeleton_path, tech)
	else:
		clip = BC.build(sk, skeleton_path, tech)
	clip["clip"] = kind
	return clip


## Clip denso para la animacion base de la tecnica, o `{}` si no hay volcado.
## `kind` se recibe ya calculado para no repetir la regla.
static func dense_clip(sk: Skeleton3D, skeleton_path: String, tech: Dictionary,
		kind: String = "") -> Dictionary:
	var name := String(tech.get("animation", "")).to_lower()
	if name.is_empty() or not CF.available(name):
		return {}
	var fit: Dictionary = CF.fitted(sk, skeleton_path, name)
	if not bool(fit.get("fitted", false)):
		return {}
	var retimer := CF.retimer_for(fit, tech)
	var anim: Animation = retimer.retime_animation(fit["anim"] as Animation)
	return {
		"anim": anim,
		"source": fit["anim"],
		"retimer": retimer,
		"duration": retimer.duration(),
		"valid": retimer.is_valid(),
		"skeleton_path": skeleton_path,
		"clip": kind_of(tech) if kind.is_empty() else kind,
		"dense": true,
		"animation": name,
		"keys_total": int(fit.get("keys_total", 0)),
	}


## Control del A/B ciego: las MISMAS poses repartidas por igual. Despacha al
## modulo que construyo el clip (`clip`), asi cada plano se compara contra si
## mismo. Si el diccionario no trae `clip` (p. ej. el de `BoneClip.build` a
## secas) se asume sagital.
static func uniform_variant(measured: Dictionary) -> Animation:
	var kind := String(measured.get("clip", CLIP_SAGITAL))
	# un clip denso no tiene modulo propio: se reparte por igual respetando el
	# numero de claves y las poses de cada track (mismo contrato del A/B)
	if bool(measured.get("dense", false)):
		return uniform_times(measured["source"] as Animation,
				float(measured.get("duration", 0.0)))
	if kind == CLIP_LATERAL:
		return CL.uniform_variant(measured)
	if kind == CLIP_COMBO:
		return CC.uniform_variant(measured)
	if kind == CLIP_BIGCHOP:
		return CB.uniform_variant(measured)
	if kind == CLIP_PESADO:
		return CH.uniform_variant(measured)
	if kind == CLIP_DESCENDENTE:
		return CD.uniform_variant(measured)
	return BC.uniform_variant(measured)


## Clip de reposo con el juego de tracks del clip pedido. Por defecto el
## sagital (12 tracks); `CLIP_DESCENDENTE` devuelve el suyo (los mismos 12) y
## `CLIP_LATERAL` el del barrido (13, con la clavicula).
static func rest_animation(sk: Skeleton3D, skeleton_path: String,
		kind: String = CLIP_SAGITAL) -> Animation:
	if kind == CLIP_LATERAL:
		return CL.rest_animation(sk, skeleton_path)
	if kind == CLIP_COMBO:
		return CC.rest_animation(sk, skeleton_path)
	if kind == CLIP_BIGCHOP:
		return CB.rest_animation(sk, skeleton_path)
	if kind == CLIP_PESADO:
		return CH.rest_animation(sk, skeleton_path)
	if kind == CLIP_DESCENDENTE:
		return CD.rest_animation(sk, skeleton_path)
	return BC.rest_animation(sk, skeleton_path)


## Control uniforme generico: las MISMAS poses y el MISMO numero de claves, con
## los tiempos repartidos por igual hasta `duration`. Es el control que usa el
## A/B para un clip denso (no hay modulo `uniform_variant` por base).
static func uniform_times(src: Animation, duration: float) -> Animation:
	var out := Animation.new()
	out.length = duration
	if src == null:
		return out
	for ti in src.get_track_count():
		var dst := out.add_track(src.track_get_type(ti))
		out.track_set_path(dst, src.track_get_path(ti))
		out.track_set_interpolation_type(dst, src.track_get_interpolation_type(ti))
		var n := src.track_get_key_count(ti)
		for k in n:
			var t := 0.0 if n <= 1 else duration * float(k) / float(n - 1)
			out.track_insert_key(dst, t, src.track_get_key_value(ti, k))
	return out


## Reposo SEGURO para el AnimationPlayer de la arena y del A/B: el clip lateral
## es un superconjunto de los otros dos (13 tracks; los 12 + la clavicula), asi
## que sirve de idle para los tres y no deja la clavicula pegada cuando termina
## un barrido (el AnimationPlayer no toca los tracks que la animacion no trae).
## Los clips DENSOS animan 20 huesos (19 + cadera), asi que el idle se completa
## con el resto del rig en su pose de reposo: al cambiar de un clip denso a uno
## de 5 poses no queda ningun hueso congelado con la ultima pose.
static func idle_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	var anim := CL.rest_animation(sk, skeleton_path)
	return _complete_rest(anim, sk, skeleton_path)


## Anade al reposo los huesos del rig de `clip_fit` que falten (cuello, cabeza,
## brazo izquierdo, muneca izquierda...). Los valores son la pose de reposo del
## hueso (`rest * identidad`), la misma convencion que `BonePose.local_basis`.
static func _complete_rest(anim: Animation, sk: Skeleton3D,
		skeleton_path: String) -> Animation:
	if sk == null:
		return anim
	var have := {}
	for ti in anim.get_track_count():
		have["%d|%s" % [anim.track_get_type(ti), String(anim.track_get_path(ti))]] = true
	var rig: Dictionary = CF.rig_for(sk)
	var index: Dictionary = rig["index"]
	for bone_name in CF.MAPPING:
		var name := String(bone_name)
		if not index.has(name):
			continue
		var path := "%s:%s" % [skeleton_path, name]
		if have.has("%d|%s" % [Animation.TYPE_ROTATION_3D, path]):
			continue
		var bone := int(index[name])
		var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(ti, NodePath(path))
		var rest := sk.get_bone_rest(bone).basis.get_rotation_quaternion()
		anim.track_insert_key(ti, 0.0, rest)
		anim.track_insert_key(ti, anim.length, rest)
	return anim
