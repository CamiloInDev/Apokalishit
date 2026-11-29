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
## REGLA (por `animation` y `id`, en minusculas). PRIORIDAD: lateral ->
## descendente -> sagital.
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
## 2. DESCENDENTE si contiene alguna de `DOWNWARD_KEYS`:
##
##     "chop"        "chop down"/"chop down static": el corte descendente de la
##                   base (`Downward cut`, y casi todas las de Nitoryu)
##     "downward"    el nombre explicito (`downward combo`,
##                   `nitoryu_off_hand_downward_cut`)
##     "down"        por si la animacion se llama solo "down"
##     "zangeki"     el nombre japones del corte descendente (`katana_zangeki1`)
##     "overhead"    tajos por encima de la cabeza (`nitoryu_twin_overhead`)
##     "heavy"       los "heavy downcut"/"heavy swing" (corte pesado de arriba)
##
## 3. Cualquier otra tecnica va al clip SAGITAL (bloqueos, patadas, mordiscos,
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
## `clip` vale "sagital", "descendente" o "lateral" y es lo que anotan el HUD y
## el CSV del A/B.

const BC := preload("res://scripts/bone_clip.gd")
const CD := preload("res://scripts/clip_downward.gd")
const CL := preload("res://scripts/clip_lateral.gd")

const CLIP_SAGITAL := "sagital"
const CLIP_DESCENDENTE := "descendente"
const CLIP_LATERAL := "lateral"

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

const CLIP_KINDS := [CLIP_SAGITAL, CLIP_DESCENDENTE, CLIP_LATERAL]


## Clip que le toca a una tecnica: "lateral", "descendente" o "sagital".
static func kind_of(tech: Dictionary) -> String:
	if is_lateral(tech):
		return CLIP_LATERAL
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
static func build(sk: Skeleton3D, skeleton_path: String, tech: Dictionary) -> Dictionary:
	var kind := kind_of(tech)
	var clip: Dictionary
	if kind == CLIP_LATERAL:
		clip = CL.build(sk, skeleton_path, tech)
	elif kind == CLIP_DESCENDENTE:
		clip = CD.build(sk, skeleton_path, tech)
	else:
		clip = BC.build(sk, skeleton_path, tech)
	clip["clip"] = kind
	return clip


## Control del A/B ciego: las MISMAS poses repartidas por igual. Despacha al
## modulo que construyo el clip (`clip`), asi cada plano se compara contra si
## mismo. Si el diccionario no trae `clip` (p. ej. el de `BoneClip.build` a
## secas) se asume sagital.
static func uniform_variant(measured: Dictionary) -> Animation:
	var kind := String(measured.get("clip", CLIP_SAGITAL))
	if kind == CLIP_LATERAL:
		return CL.uniform_variant(measured)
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
	if kind == CLIP_DESCENDENTE:
		return CD.rest_animation(sk, skeleton_path)
	return BC.rest_animation(sk, skeleton_path)


## Reposo SEGURO para el AnimationPlayer de la arena y del A/B: el clip lateral
## es un superconjunto de los otros dos (13 tracks; los 12 + la clavicula), asi
## que sirve de idle para los tres y no deja la clavicula pegada cuando termina
## un barrido (el AnimationPlayer no toca los tracks que la animacion no trae).
static func idle_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	return CL.rest_animation(sk, skeleton_path)
