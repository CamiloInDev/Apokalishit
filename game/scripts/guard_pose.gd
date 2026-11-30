class_name GuardPose
extends RefCounted
## POSE DE GUARDIA / REPOSO CON ARMA sobre el rig de 20 huesos (carril CG).
##
## QUE PROBLEMA ARREGLA
## --------------------
## El reposo del rig deja la katana colgando: `grip_rotation_deg = -140` con la
## mano a 0,88 m apunta la hoja 50 grados abajo-adelante y la punta queda a
## **1,4 cm del suelo** (`docs/m1-armadura-visible.md` §5.1 y §10.9). En las
## capturas se lee como si el personaje arrastrara un palo. En Kenshi el que
## espera con el arma la lleva ADELANTE y ARRIBA, preparada.
##
## QUE HACE
## --------
## Construye una pose de guardia (un solo frame, sin IK ni curva medida) y el
## clip de reposo que la reproduce en bucle:
##
##   * brazo derecho flexionado con la mano a la altura del pecho
##     (0,95-1,15 m; medida aqui: 1,100 m con la katana);
##   * hoja adelante y arriba: direccion con +Y clara (35 grados sobre la
##     horizontal) y punta a 1,722 m del suelo, 1,22 m por delante del torso;
##   * torso girado 0,20 rad hacia su derecha y tronco 0,07 rad adelante;
##   * piernas en guardia: pie izquierdo adelantado (z -0,147), derecho atras
##     (+0,147), tobillos a 0,100 m y plantas planas a 4 mm del suelo.
##
## La pose NO depende de la malla del arma: mueve los huesos y el arma va
## colgada de `hand.R` (`weapon_visual.gd`). Con las 7 mallas (katana 1,246 m,
## espada 1,078, palo 0,76, machete 0,64, maza 0,60, cuchillo 0,298, navaja
## 0,22) ninguna punta toca el suelo.
##
## QUE ES MEDIDO Y QUE ES DISENO
## -----------------------------
## **Medido**: la geometria del rig (`blender/make_m0_mannequin.py`: femur 0,43,
## tibia 0,42, cadera 0,95, tobillo 0,10, hombro 1,45, codo 1,18, muneca 0,95,
## mano derecha en x -0,22) y la empunadura de `game/data/weapon_meshes.json`
## (`grip_rotation_deg`, `grip_offset`). **Diseno**: los angulos de la pose. No
## hay clip de reposo medido de Kenshi: el volcado de referencia solo mide
## ataques y bloqueos (`docs/referencia-kenshi.md`).
##
## CONVENCION DE SIGNO (la misma de `bone_clip.gd` y `bone_pose.gd`)
## ---------------------------------------------------------------
## Pitch positivo = el hueso va adelante (el modelo mira a -Z). Yaw positivo =
## giro del torso hacia su derecha; en el brazo solo mueve la mano cuando el
## pitch ya lo saco de la vertical. Pie planta plana con `FOOT = -(THIGH+SHIN)`
## (aqui THIGH+SHIN = 0, asi que el pie queda a 0).
##
## INTEGRACION (una sola puerta para los tres escenarios)
## ------------------------------------------------------
##     GuardPose.install_idle(ap, sk, skel_path, fighter)   # una vez
##     GuardPose.sync_idle(ap, sk, skel_path, fighter)      # cada frame (barato)
##     GuardPose.play_idle(ap)                              # al volver al reposo
##     GuardPose.play_walk(ap)                              # al empezar a andar
##
## Con arma el idle es esta guardia; SIN arma (`fists`, `unarmed`, sin Fighter)
## es el reposo de siempre (`ClipSelector.idle_animation`). `sync_idle` solo
## reconstruye cuando cambia el estado "armado" (equipar/desequipar).
##
## TRANSICIONES: `BLEND_S = 0.15 s`. Godot mezcla desde la pose que este
## sonando, asi que vale igual para volver del ataque (que acaba en el reposo
## viejo) y para entrar/salir del paso de `walk_cycle.gd`.
##
## LIMITES: una mano (el rig solo tiene dedos en la derecha), sin funda ni clip
## de desenvainar (el arma aparece montada), sin IK (los pies se plantan por
## construccion al ser la sentadilla simetrica) y sin respiracion medida (el
## vaiven de 1,4 cm del torso es DISENO para que el bucle no este muerto).

const BP := preload("res://scripts/bone_pose.gd")
const CS := preload("res://scripts/clip_selector.gd")
const WVIS := preload("res://scripts/weapon_visual.gd")

## Mezcla de entrada/salida del reposo (s): dentro de la ventana 0,10-0,20.
const BLEND_S := 0.15
## Duracion del bucle de reposo (s). Dos segundos = respiracion lenta.
const LOOP_S := 2.0
## Nombre del clip en el AnimationPlayer de los tres escenarios.
const IDLE := "idle"
const WALK := "walk"
## Clave del `Animation` que dice si es la guardia (para `sync_idle`).
const META := "guard_pose"

## Pitch base (radianes) de cada hueso posado. Los que no estan quedan en su
## reposo. Brazo derecho: 0,40 de hombro y 1,00 de codo (57 grados de flexion)
## llevan la mano al pecho; 0,20 de muneca sube la hoja de 50 grados abajo a 35
## arriba. El izquierdo acompana relajado. Piernas: sentadilla simetrica de
## 0,35 rad (los dos tobillos a la misma altura), con el pie izquierdo adelantado
## porque el femur izquierdo va adelante y el derecho atras.
const PITCH := {
	"spine": -0.05,
	"chest": -0.07,
	"upperarm.R": 0.40,
	"forearm.R": 1.00,
	"hand.R": 0.20,
	"upperarm.L": 0.18,
	"forearm.L": 0.30,
	"hand.L": 0.05,
	"thigh.L": 0.35,
	"shin.L": -0.35,
	"foot.L": 0.0,
	"thigh.R": -0.35,
	"shin.R": 0.35,
	"foot.R": 0.0,
}

## Yaw base (radianes): torso girado a la derecha (hombro derecho atras), y el
## brazo del arma abierto un poco hacia fuera para que la hoja no cruce la cara.
const YAW := {
	"spine": 0.08,
	"chest": 0.20,
	"upperarm.R": -0.12,
}

## Desplazamiento vertical de la cadera (m) que planta los dos tobillos a
## 0,100 m: con la tibia vertical el femur inclinado 0,35 rad acorta la pierna
## 0,43 x (1 - cos 0,35) = 0,0261 m, asi que la cadera baja exactamente eso.
const HIPS_DROP_M := -0.026

## Vaiven de respiracion (radianes) en la mitad del bucle. DISENO: amplitud
## pequena para que la punta no baje de 1,1 m ni se note como un tic.
const BREATH_PITCH := {
	"chest": 0.014,
	"spine": 0.006,
	"upperarm.R": -0.006,
	"hand.R": 0.010,
	"forearm.R": 0.006,
}
## Vaiven vertical de la cadera en la mitad del bucle (m).
const BREATH_HIPS_M := -0.004


# --- Pose base ---------------------------------------------------------------

## Pitch de un hueso en la pose base (0 si no se posa).
static func pitch_of(bone_name: String) -> float:
	return float(PITCH.get(bone_name, 0.0))


## Yaw de un hueso en la pose base (0 si no se posa).
static func yaw_of(bone_name: String) -> float:
	return float(YAW.get(bone_name, 0.0))


## Aplica la pose base al esqueleto (renders, tests y depuracion). No toca la
## cadena del hueso `root` ni escala nada.
static func apply_base(sk: Skeleton3D) -> void:
	if sk == null:
		return
	for bone_name in PITCH:
		var bone := sk.find_bone(String(bone_name))
		if bone < 0:
			continue
		BP.set_angles(sk, bone, pitch_of(String(bone_name)),
				yaw_of(String(bone_name)))
	var hips := sk.find_bone("hips")
	if hips >= 0:
		BP.translate_bone(sk, hips, Vector3(0.0, HIPS_DROP_M, 0.0))


# --- Clip de reposo ----------------------------------------------------------

## `true` si el luchador empuna algo que tiene malla propia (katana, machete,
## palo...). Los punos, `unarmed` y el Fighter nulo devuelven `false`.
static func is_armed(p_fighter) -> bool:
	return WVIS.mesh_id_for(p_fighter) != ""


## Clip de reposo. Con `armed = true` es la guardia completa: los 19 huesos del
## rig y la cadera, para que al cambiar desde un clip denso no quede ningun
## hueso congelado con la ultima pose (mismo motivo que `ClipSelector.idle_animation`).
static func idle_animation(sk: Skeleton3D, skeleton_path: String,
		armed: bool = true) -> Animation:
	if sk == null or not armed:
		return CS.idle_animation(sk, skeleton_path)
	var base := CS.idle_animation(sk, skeleton_path)
	var out := Animation.new()
	out.length = LOOP_S
	out.loop_mode = Animation.LOOP_LINEAR
	var hips := sk.find_bone("hips")
	for ti in base.get_track_count():
		var tr_type := base.track_get_type(ti)
		var tr_path := base.track_get_path(ti)
		var path_str := String(tr_path)
		var bone_name := path_str.substr(path_str.rfind(":") + 1)
		var dst := out.add_track(tr_type)
		out.track_set_path(dst, tr_path)
		out.track_set_interpolation_type(dst,
				base.track_get_interpolation_type(ti))
		if tr_type == Animation.TYPE_ROTATION_3D and PITCH.has(bone_name):
			_add_guard_rotation(out, dst, sk, bone_name)
		elif tr_type == Animation.TYPE_POSITION_3D and bone_name == "hips" and hips >= 0:
			_add_guard_hips(out, dst, sk, hips)
		else:
			_copy_track_keys(base, ti, out, dst)
	out.set_meta(META, true)
	return out


static func _add_guard_rotation(anim: Animation, track: int, sk: Skeleton3D,
		bone_name: String) -> void:
	var bone := sk.find_bone(bone_name)
	if bone < 0:
		return
	for key in _keys():
		var half: bool = bool(key[1])
		var pitch := pitch_of(bone_name)
		var yaw := yaw_of(bone_name)
		if half:
			pitch += float(BREATH_PITCH.get(bone_name, 0.0))
		anim.track_insert_key(track, float(key[0]),
				BP.local_basis(sk, bone, pitch, yaw).get_rotation_quaternion())


static func _add_guard_hips(anim: Animation, track: int, sk: Skeleton3D,
		bone: int) -> void:
	for key in _keys():
		var drop := HIPS_DROP_M + (BREATH_HIPS_M if bool(key[1]) else 0.0)
		anim.track_insert_key(track, float(key[0]),
				BP.local_position(sk, bone, Vector3(0.0, drop, 0.0)))


## Tres claves (inicio, mitad, fin) -> clave, es mitad. Inicio y fin tienen el
## MISMO valor: el bucle no tiene costura.
static func _keys() -> Array:
	return [[0.0, false], [LOOP_S * 0.5, true], [LOOP_S, false]]


static func _copy_track_keys(src: Animation, src_track: int, dst: Animation,
		dst_track: int) -> void:
	var n := src.track_get_key_count(src_track)
	for k in n:
		dst.track_insert_key(dst_track, src.track_get_key_time(src_track, k),
				src.track_get_key_value(src_track, k))


# --- Instalacion en un AnimationPlayer ---------------------------------------

## Instala el idle que toca (guardia o reposo base) en la libreria por defecto.
## Devuelve el estado armado resultante.
static func install_idle(ap: AnimationPlayer, sk: Skeleton3D, skeleton_path: String,
		p_fighter) -> bool:
	var armed := is_armed(p_fighter)
	_put(ap, IDLE, idle_animation(sk, skeleton_path, armed))
	return armed


## Reinstala el idle SOLO si cambio el estado armado. Pensado para el tick
## (equipar/desequipar desde el inventario): sin cambio no toca el arbol.
## Devuelve `true` si reconstruyo. Si el AnimationPlayer no estaba en `idle`
## (p. ej. a media tecnica) NO lo interrumpe: el siguiente `play_idle` lo usa.
static func sync_idle(ap: AnimationPlayer, sk: Skeleton3D, skeleton_path: String,
		p_fighter) -> bool:
	if ap == null or sk == null:
		return false
	var armed := is_armed(p_fighter)
	var current: Animation = ap.get_animation(IDLE) if ap.has_animation(IDLE) else null
	if current != null and bool(current.get_meta(META, false)) == armed:
		return false
	_put(ap, IDLE, idle_animation(sk, skeleton_path, armed))
	if ap.current_animation == IDLE or ap.current_animation == "":
		play_idle(ap)
	return true


## Vuelve al reposo mezclando `BLEND_S` desde lo que este sonando (paso o
## cola del ataque).
static func play_idle(ap: AnimationPlayer) -> void:
	if ap == null:
		return
	ap.play(IDLE, BLEND_S)


## Empieza/continua el paso mezclando `BLEND_S` desde el reposo.
static func play_walk(ap: AnimationPlayer) -> void:
	if ap == null:
		return
	ap.play(WALK, BLEND_S)


static func _put(ap: AnimationPlayer, anim_name: String, a: Animation) -> void:
	if ap == null:
		return
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, a)
