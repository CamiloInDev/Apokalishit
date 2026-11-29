class_name ClipSelector
extends RefCounted
## SELECTOR DE CLIP por tecnica: elige entre el clip SAGITAL (`bone_clip.gd`) y
## el LATERAL (`clip_lateral.gd`) y expone la MISMA API que `BoneClip`, para que
## la arena y el test A/B no sepan de que modulo viene el clip.
##
## POR QUE EXISTE
## -------------
## Hasta ahora la arena y el A/B construian siempre `BoneClip`: un golpe casi
## sagital (el brazo sube y baja por el plano del cuerpo). El segundo clip propio
## (`ClipLateral`, ver `docs/m0-clip-lateral.md`) barre la mano CRUZANDO el eje
## del cuerpo, que es lo que hacen los cortes laterales medidos (`chop left`,
## `kiriharai`, `nitoryu_cross_slash`...). Un solo clip para 82 tecnicas mezcla
## dos planos de golpe; este archivo elige el que corresponde.
##
## REGLA (por `animation` y `id`, en minusculas)
## ---------------------------------------------
## LATERAL si `animation` o `id` contiene alguna de `LATERAL_KEYS`:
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
## Cualquier otra tecnica (incluidos los `nitoryu_` descendentes: `chop down`,
## `bigchopv2`, `ma chudan`...) va al clip SAGITAL. El prefijo `nitoryu_` NO
## basta: `nitoryu_off_hand_downward_cut` es un corte descendente y se queda en
## el sagital. La lista exacta que sale de esta regla esta en `docs/m0-clips.md`.
##
## Uso (identico a `BoneClip` mas `clip`):
##
##     var clip := ClipSelector.build(sk, skel_path, tech)
##     # {anim, source, retimer, duration, valid, skeleton_path, clip}
##     var uni := ClipSelector.uniform_variant(clip)   # control del A/B
##     var idle := ClipSelector.idle_animation(sk, skel_path)
##
## `clip` vale "sagital" o "lateral" y es lo que anotan el HUD y el CSV del A/B.

const BC := preload("res://scripts/bone_clip.gd")
const CL := preload("res://scripts/clip_lateral.gd")

const CLIP_SAGITAL := "sagital"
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

const CLIP_KINDS := [CLIP_SAGITAL, CLIP_LATERAL]


## Clip que le toca a una tecnica: "lateral" o "sagital".
static func kind_of(tech: Dictionary) -> String:
	return CLIP_LATERAL if is_lateral(tech) else CLIP_SAGITAL


## `true` si la tecnica es lateral/cruzada segun `LATERAL_KEYS`.
static func is_lateral(tech: Dictionary) -> bool:
	var haystack := (String(tech.get("id", "")) + " " \
			+ String(tech.get("animation", ""))).to_lower()
	for key in LATERAL_KEYS:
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
	else:
		clip = BC.build(sk, skeleton_path, tech)
	clip["clip"] = kind
	return clip


## Control del A/B ciego: las MISMAS poses repartidas por igual. Despacha al
## modulo que construyo el clip (`clip`), asi el lateral se compara contra el
## lateral y el sagital contra el sagital. Si el diccionario no trae `clip`
## (p. ej. el de `BoneClip.build` a secas) se asume sagital.
static func uniform_variant(measured: Dictionary) -> Animation:
	if String(measured.get("clip", CLIP_SAGITAL)) == CLIP_LATERAL:
		return CL.uniform_variant(measured)
	return BC.uniform_variant(measured)


## Clip de reposo con el juego de tracks del clip pedido. Por defecto el
## sagital (12 tracks); `CLIP_LATERAL` devuelve el del barrido (13, con la
## clavicula).
static func rest_animation(sk: Skeleton3D, skeleton_path: String,
		kind: String = CLIP_SAGITAL) -> Animation:
	if kind == CLIP_LATERAL:
		return CL.rest_animation(sk, skeleton_path)
	return BC.rest_animation(sk, skeleton_path)


## Reposo SEGURO para el AnimationPlayer de la arena y del A/B: el clip lateral
## es un superconjunto del sagital (13 tracks; los 12 + la clavicula), asi que
## sirve de idle para los dos y no deja la clavicula pegada cuando termina un
## barrido (el AnimationPlayer no toca los tracks que la animacion no trae).
static func idle_animation(sk: Skeleton3D, skeleton_path: String) -> Animation:
	return CL.rest_animation(sk, skeleton_path)
