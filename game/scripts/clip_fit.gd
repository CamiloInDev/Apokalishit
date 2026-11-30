class_name ClipFit
extends RefCounted
## Clip DENSO reconstruido a partir de la MEDIDA de una animacion de Kenshi.
##
## QUE ES ESTO
## -----------
## Los clips propios de M0 (`bone_clip.gd`, `clip_downward.gd`, `clip_lateral.gd`,
## `clip_heavy.gd`, `clip_bigchop.gd`, `clip_combo.gd`) son de 5-7 poses escritas
## a mano. Se parecen al gesto, pero el reparto temporal es el de una plantilla y
## el A/B ciego salio sin evidencia (18 pares -> 9/9, p = 1.0): al ojo son "la
## misma animacion". Este archivo cambia la fuente: en vez de elegir poses, MUESTREA
## la trayectoria medida y escribe 12-26 claves por hueso.
##
## LEGAL (regla 1 de `CLAUDE.md`)
## -----------------------------
## El volcado (`re/kenshi/reference/<clip>.json`) es material LOCAL de medida de
## la animacion base del juego; vive fuera del repo (ignorado por git) y **no se
## hornea en `game/assets` ni se commitea**. Aqui solo se leen NUMEROS (angulos,
## tiempos, alturas) y se reconstruye una animacion propia sobre nuestro rig de
## 20 huesos. Si el volcado no esta (maquina sin la referencia), el generador
## devuelve el clip de 5 poses de siempre: el juego nunca depende de este archivo.
##
## COMO
## ----
## 1. `_prepare()` lee el volcado crudo (30 huesos del Biped, keyframes LOCALES
##    de OGRE) y calcula, para cada instante candidato, la rotacion MUNDIAL de
##    cada hueso y su delta contra el bind; el delta se espeja a nuestro mundo
##    (`M = diag(1,1,-1)`, el origen mira a +Z y el M0 a -Z) igual que
##    `scripts/retarget_mca.py` y `reference_clip.gd`.
## 2. `_split_times()` elige los instantes de cada CADENA partiendo el intervalo
##    de mayor error (subdivision adaptativa): donde la interpolacion se separa
##    mas de la medida se mete otra clave. El cuello se queda en 12; el brazo y
##    la muneca del latigazo llegan al tope del clip (`max_keys` de `CLIPS`:
##    20 en casi todas, 26 en `bigchopv2`).
## 3. `_our_world()` convierte esos deltas mundiales en poses de NUESTRO rig:
##    `W = delta * W_rest` y `L = W(padre)^-1 * W`, la misma cadena que
##    `reference_clip.gd`, resuelta sobre el `Skeleton3D` vivo. El padre se lee
##    del clip YA construido (interpolado), no del volcado, para que el clip sea
##    autoconsistente al reproducirlo.
## 4. Se aplican DIFERENCIAS DELIBERADAS (reconstruccion propia, no calco):
##    muneca +-2 grados de twist, torso +-1 grado, claves interiores +-0.2 % del
##    tiempo (el encargo pedia <= 1 %), femur al 97 % (paso algo mas corto) y
##    cadera al 98 % de su descenso. Todas quedan por debajo de 5 grados / 5 cm
##    respecto de la medida.
##
## OPTIMIZACION
## ------------
## Claves, no callbacks por frame; el JSON se lee UNA vez por clip y el
## `Animation` construido se cachea por (esqueleto, nombre). En el juego, sin el
## volcado, no hay lectura: `available()` cachea el `file_exists` y `fitted()`
## devuelve el clip de 5 poses.
##
## Convenio de nombres: la clave es el nombre de la ANIMACION BASE de Kenshi
## (`chop down`, `chop left`, `bigchopv2`, `heavy downcut`, `downward combo`,
## `chop down static`, `heavy swing`, `desperate attack` y los seis bloqueos),
## no el de la tecnica del FCS. Las claves van en MINUSCULAS: es el campo
## `animation` de la tecnica.

const BP := preload("res://scripts/bone_pose.gd")
const RT := preload("res://scripts/retiming.gd")
const BC := preload("res://scripts/bone_clip.gd")
const CD := preload("res://scripts/clip_downward.gd")
const CL := preload("res://scripts/clip_lateral.gd")
const CB := preload("res://scripts/clip_bigchop.gd")
const CH := preload("res://scripts/clip_heavy.gd")
const CC := preload("res://scripts/clip_combo.gd")

const REFERENCE_DIR_ENV := "CLIP_FIT_REFERENCE_DIR"
const REFERENCE_DIR_ENV_ALT := "MCA_REFERENCE_DIR"

## Animacion base -> archivo del volcado, clip de 5 poses que hace de respaldo y
## TOPE DE CLAVES por track. El tope es por clip y esta medido (ver
## `docs/m0-clip-fit.md` §3.2): `chop down`/`chop left` ya bajan de 7° con 20 y
## no se inflan; `bigchopv2` (2.83 s de latigazo) pide 26 para bajar de 12°
## (17.4° con 20). `heavy swing` llega a 10.4° con 20; no se sube.
## `midpoints` anade un candidato entre fotogramas: solo lo piden los tres clips
## con latigazos que lo necesitan (bigchopv2, downward combo, heavy swing); el
## resto usa la rejilla de 24 fps y ahorra candidatos.
const CLIPS := {
	"chop down": {"file": "chop-down.json", "fallback": "downward", "max_keys": 20},
	# `chop left` deja la muneca a 3.4 cm del eje (el presupuesto de la auditoria
	# son 5). La hoja no cruza (46 cm); el problema es que nuestros brazos son un
	# 18 % mas cortos. Un giro pequeno de TODA la cadena del brazo sobre el hombro
	# (4 grados) aleja la mano 2-3 cm sin pasar de 5 grados en las marcas.
	"chop left": {"file": "chop-left.json", "fallback": "lateral", "max_keys": 20,
			"arm_roll": {"upperarm.R": 4.0, "forearm.R": 4.0}},
	"bigchopv2": {"file": "bigchopv2.json", "fallback": "bigchop", "max_keys": 26,
			"midpoints": true},
	"heavy downcut": {"file": "heavy-downcut.json", "fallback": "heavy", "max_keys": 20},
	"downward combo": {"file": "downward-combo.json", "fallback": "combo", "max_keys": 20,
			"midpoints": true},
	"chop down static": {"file": "chop-down-static.json", "fallback": "downward", "max_keys": 20},
	# `heavy swing` tiene un cambio medido de 64 grados por fotograma: el
	# desplazamiento deliberado de claves (0.2 % de 4 s = 8 ms) se notaba 7.6
	# grados en las marcas, asi que este clip usa 0.02 % (0.8 ms).
	"heavy swing": {"file": "heavy-swing.json", "fallback": "heavy", "max_keys": 20,
			"time_wobble": 0.0002, "midpoints": true, "torso_scale": 0.92},
	# `desperate attack` mide un tajo hacia adelante y abajo (mano 0.71 m sobre la
	# cadera en el pico, 0.09 m en el golpe): no es lateral y no sube como el
	# descendente de 0.86 m, asi que su respaldo se queda en el sagital.
	"desperate attack": {"file": "desperate-attack.json", "fallback": "sagital", "max_keys": 20},
	"blk front hi": {"file": "blk-front-hi.json", "fallback": "sagital", "max_keys": 20},
	"blk rear hi": {"file": "blk-rear-hi.json", "fallback": "sagital", "max_keys": 20},
	"blk rear left": {"file": "blk-rear-left.json", "fallback": "sagital", "max_keys": 20},
	"blk right": {"file": "blk-right.json", "fallback": "sagital", "max_keys": 20},
	"blk thrust": {"file": "blk-thrust.json", "fallback": "sagital", "max_keys": 20},
	"block left upper": {"file": "block-left-upper.json", "fallback": "sagital", "max_keys": 20},
}

const FALLBACKS := {
	"downward": CD,
	"lateral": CL,
	"bigchop": CB,
	"heavy": CH,
	"combo": CC,
	"sagital": BC,
}

## Nuestro rig (20 huesos) -> Biped del volcado (30 huesos). `root` no se mapea:
## su movimiento es la raiz horneada (avance de la pelvis) que se descarta para
## que el clip no patine. Los demas huesos del Biped (Spine1, dedos, mandibula,
## Props) no tienen pareja en el M0; el delta MUNDIAL conserva la inclinacion
## total del torso aunque Spine1 se pierda.
const MAPPING := {
	"hips": "Bip01 Pelvis",
	"spine": "Bip01 Spine",
	"chest": "Bip01 Spine2",
	"neck": "Bip01 Neck",
	"head": "Bip01 Head",
	"shoulder.L": "Bip01 L Clavicle",
	"upperarm.L": "Bip01 L UpperArm",
	"forearm.L": "Bip01 L Forearm",
	"hand.L": "Bip01 L Hand",
	"shoulder.R": "Bip01 R Clavicle",
	"upperarm.R": "Bip01 R UpperArm",
	"forearm.R": "Bip01 R Forearm",
	"hand.R": "Bip01 R Hand",
	"thigh.L": "Bip01 L Thigh",
	"shin.L": "Bip01 L Calf",
	"foot.L": "Bip01 L Foot",
	"thigh.R": "Bip01 R Thigh",
	"shin.R": "Bip01 R Calf",
	"foot.R": "Bip01 R Foot",
}

## Claves por track: el encargo pide 12-30 (no una por frame; el volcado trae
## 26-101 por hueso a 24 fps). El minimo es comun; el maximo es por clip
## (`max_keys` en `CLIPS`) porque no todas las bases necesitan lo mismo.
const MIN_KEYS := 12
const MAX_KEYS := 20
## Tolerancia de la subdivision: por debajo de esto el hueso no pide mas claves.
const TOL_DEG := 3.0

## Diferencias deliberadas (reconstruccion propia, no calco).
const WRIST_TWIST_DEG := 2.0      # twist de la muneca sobre su propio eje
const TORSO_TWIST_DEG := 1.0      # twist del torso sobre el eje del hueso
const STEP_SCALE := 0.97          # femur: 3 % menos recorrido (paso mas corto)
const HIPS_HEIGHT_SCALE := 0.98   # cadera: 2 % menos descenso
const TIME_WOBBLE := 0.002        # claves interiores: +-0.2 % de la duracion

const WRISTS := ["hand.L", "hand.R"]
const TORSO := ["spine", "chest"]
const STEP_BONES := ["thigh.L", "thigh.R"]

## --- pies plantados (carril BS, calidad visual) -----------------------------
## El retarget deja los pies donde la ROTACION medida los lleva, y la medida de
## Kenshi los levanta 5-20 cm en muchas bases (su pie se apoya en la punta o el
## clip cuenta con el avance de la raiz, que el M0 descarta). Al mirar las hojas
## el resultado era un flamenco: un pie en el aire todo el clip y el otro
## patinando. Aqui se corrige SOLO la cadena de la pierna con IK analitico de dos
## huesos (cadera -> rodilla -> tobillo):
##   * el pie de APOYO se ancla a un punto fijo (su posicion en el primer instante
##     del apoyo, a la altura del tobillo en reposo) y se orienta plano;
##   * el pie que la medida levanta de verdad (un paso corto, <= 0.5 s) conserva
##     su pose medida y puede subir;
##   * nunca quedan los dos pies en el aire y el primer y ultimo instante van
##     plantados.
## El resto del cuerpo no se toca: torso, brazos, cuello y cabeza siguen siendo
## los medidos.
const SOLE_TOE := Vector3(0.0, -0.096, -0.088)   # suela delantera, mundo en reposo
const SOLE_HEEL := Vector3(0.0, -0.096, 0.024)  # suela trasera
const CONTACT_TOL := 0.015   # metros: por debajo, la suela toca el suelo
const SWING_MAX_S := 0.50    # segundos maximos con un pie en el aire
const PLANT_ALL := true      # una sola ancla por pie en todo el clip
const IK_EPS := 0.004        # metros: no estirar la pierna del todo (NaN)
const FOOT_PLANT_Y := 0.10   # metros: altura del tobillo en reposo (se mide del rig)
const LEG_BONES := ["thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R"]

## Cadenas que comparten rejilla de claves: el hueso hijo hereda la rotacion del
## padre, asi que si el padre se muestrea en otros instantes el error del padre
## se cuela en el mundo del hijo (medido: 23 grados en el humero de un barrido
## cuando el padre iba con otra rejilla). Con una rejilla por cadena el eslabon
## es coherente y el muestreo adaptativo sigue gastando claves donde hace falta.
const CHAINS := [
	["hips", "spine", "chest", "neck", "head"],
	["shoulder.R", "upperarm.R", "forearm.R", "hand.R"],
	["shoulder.L", "upperarm.L", "forearm.L", "hand.L"],
	["thigh.R", "shin.R", "foot.R"],
	["thigh.L", "shin.L", "foot.L"],
]

## Cache en memoria: el juego construye el clip una vez, no por frame.
static var _refs: Dictionary = {}        # nombre -> volcado preparado
static var _availability: Dictionary = {} # nombre -> bool
static var _rigs: Dictionary = {}        # instance_id del Skeleton3D -> rig
static var _fits: Dictionary = {}        # "<instance_id>|<nombre>|<claves>" -> fit
## Calibracion de la muneca (grados por hueso) que PISA el `wrist_roll` del clip.
## La usa la herramienta de busqueda del angulo que despeja la hoja; por defecto
## esta vacia y manda lo declarado en `CLIPS`.
static var wrist_roll_override: Dictionary = {}
## Reproduce el clip SIN las correcciones visuales (sin IK de pies, sin
## calentamiento/suavizado de pops y sin enderezar el torso). Solo lo usa
## `render_clip_sheet.gd` con `CLIP_FIT_LEGACY=1` para sacar las hojas de ANTES
## de `docs/hojas/`.
static var legacy_visual := false


# --- rutas y disponibilidad ------------------------------------------------

static func clips() -> Array:
	return CLIPS.keys()


## Carpeta de los volcados: `re/kenshi/reference` cuelga del repo, al lado de
## `game/`, asi que `res://` no llega. Se puede pisar con variable de entorno
## (el test lo usa para demostrar el respaldo).
static func reference_dir() -> String:
	for env_name in [REFERENCE_DIR_ENV, REFERENCE_DIR_ENV_ALT]:
		var env := OS.get_environment(String(env_name))
		if env != "":
			return env
	return ProjectSettings.globalize_path("res://") \
			.path_join("../re/kenshi/reference").simplify_path()


static func reference_path(animation_name: String) -> String:
	if not CLIPS.has(animation_name):
		return ""
	return reference_dir().path_join(String(CLIPS[animation_name]["file"]))


## Roll de muneca por hueso (grados sobre el eje del hueso) del clip, con la
## calibracion de `wrist_roll_override` encima (herramienta de busqueda).
static func _wrist_roll_for(animation_name: String) -> Dictionary:
	var out := {}
	var base: Dictionary = (CLIPS.get(animation_name, {}) as Dictionary).get(
			"wrist_roll", {})
	for bone in base:
		out[String(bone)] = float(base[bone])
	for bone in wrist_roll_override:
		out[String(bone)] = float(wrist_roll_override[bone])
	return out


static func available(animation_name: String) -> bool:
	if _availability.has(animation_name):
		return bool(_availability[animation_name])
	var path := reference_path(animation_name)
	var ok := path != "" and FileAccess.file_exists(path)
	_availability[animation_name] = ok
	return ok


static func clear_cache() -> void:
	_refs.clear()
	_availability.clear()
	_fits.clear()


# --- lectura del volcado ----------------------------------------------------

## Lee y prepara el volcado. {} si no esta o no se puede parsear (el llamador
## cae al clip de 5 poses).
static func load_reference(animation_name: String) -> Dictionary:
	if _refs.has(animation_name):
		return _refs[animation_name]
	var path := reference_path(animation_name)
	if path == "" or not FileAccess.file_exists(path):
		_refs[animation_name] = {}
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_refs[animation_name] = {}
		return {}
	var txt := f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("ClipFit: %s no es un volcado valido" % path)
		_refs[animation_name] = {}
		return {}
	var prepared := _prepare(data, path, animation_name)
	_refs[animation_name] = prepared
	return prepared


static func _prepare(data: Dictionary, path: String,
		animation_name: String = "") -> Dictionary:
	var raw_bones: Array = data.get("bones", [])
	var raw_tracks: Dictionary = data.get("tracks", {})
	if raw_bones.is_empty() or raw_tracks.is_empty():
		push_warning("ClipFit: %s sin huesos o sin tracks" % path)
		return {}

	var count := raw_bones.size()
	var names: Array[String] = []
	var parent: Array[int] = []
	var bind_rot: Array[Quaternion] = []
	var bind_pos: Array[Vector3] = []
	for b in raw_bones:
		var bone: Dictionary = b
		names.append(String(bone.get("name", "")))
		var p: Variant = bone.get("parent", null)
		parent.append(-1 if p == null else int(p))
		bind_rot.append(_quat(bone.get("rotation_xyzw", [0, 0, 0, 1])))
		bind_pos.append(_vec(bone.get("position", [0, 0, 0])))

	# tracks: nombres -> tiempos, cuaterniones locales (delta sobre el bind) y
	# traslacion local (delta sobre el bind).
	var tracks := {}
	var keyframe_count := 0
	for bone_name in raw_tracks.keys():
		var track: Dictionary = raw_tracks[bone_name]
		var keys: Array = track.get("keys", [])
		if keys.is_empty():
			continue
		var ts: Array[float] = []
		var qs: Array[Quaternion] = []
		var ps: Array[Vector3] = []
		for k in keys:
			var key: Array = k
			ts.append(float(key[0]))
			qs.append(_quat(key[1]))
			ps.append(_vec(key[2]))
		tracks[String(bone_name)] = {"t": ts, "q": qs, "p": ps}
		keyframe_count += keys.size()

	var order := _topological_order(names, parent)

	var mapped := {}
	for our_name in MAPPING:
		var idx := names.find(String(MAPPING[our_name]))
		if idx >= 0:
			mapped[our_name] = idx
	# Solo hacen falta los 19 huesos mapeados y sus ANCESTROS: los dedos,
	# mandibula y Props del Biped no son ancestros de nada que usemos y se
	# ahorran en cada cadena mundial (11 de 30 huesos).
	var needed := {}
	for our_name in mapped:
		var i: int = mapped[our_name]
		while i >= 0 and not needed.has(i):
			needed[i] = true
			i = int(parent[i])

	# bind mundial (sin tracks): la referencia de los deltas
	var bind_world := _world_core(names, parent, order, bind_rot, bind_pos,
			tracks, -1.0, needed)

	var ref := {
		"path": path,
		"duration": float(data.get("duration_s", 0.0)),
		"fps": int(data.get("fps", 24)),
		"clip": String(data.get("animation", "")),
		"bone_names": names,
		"parent": parent,
		"order": order,
		"bind_rot": bind_rot,
		"bind_pos": bind_pos,
		"tracks": tracks,
		"mapped": mapped,
		"source_bones": count,
		"source_keys": keyframe_count,
		"bind_world_rot": bind_world["rot"],
		"bind_world_pos": bind_world["pos"],
		"needed": needed,
		"midpoints": bool((CLIPS.get(animation_name, {}) as Dictionary).get("midpoints", false)),
		"wrist_roll": _wrist_roll_for(animation_name),
		"arm_roll": (CLIPS.get(animation_name, {}) as Dictionary).get("arm_roll", {}),
		"torso_scale": float((CLIPS.get(animation_name, {}) as Dictionary)
				.get("torso_scale", 1.0)),
	}
	ref["candidates"] = _candidates(ref)
	# Una sola pasada por candidato: de la misma cadena mundial salen la pose
	# (para el muestreo) y la mano relativa a la cadera (para las marcas). Antes
	# se recalculaba la cadena entera tres veces por candidato.
	var poses: Array = []
	var hand_heights: Array[float] = []
	var hand_rels: Array[Vector3] = []
	var hand_i: int = mapped["hand.R"]
	var hips_i: int = mapped["hips"]
	for t in ref["candidates"]:
		var w := _world_at(ref, float(t))
		poses.append(_pose_from_world(ref, w))
		var hand: Vector3 = w["pos"][hand_i]
		var hips_p: Vector3 = w["pos"][hips_i]
		hand_heights.append((hand.y - hips_p.y) * 0.1)
		hand_rels.append(_mirror_v(hand - hips_p) * 0.1)
	ref["poses"] = poses
	ref["marks"] = _marks(ref, hand_heights, hand_rels)
	return ref


## Instantes candidatos: las claves del volcado (24 fps es la rejilla real) mas
## los extremos. La rejilla de fotogramas ya trae el pico y el golpe de un
## latigazo de dos fotogramas. Solo los clips con `midpoints` en `CLIPS` anaden
## un punto entre fotogramas: triplicar los candidatos en TODAS las bases
## costaba ~450 ms de subdivisión sin mejorar la fidelidad medida.
static func _candidates(ref: Dictionary) -> Array[float]:
	var seen := {}
	var names: Array = ref["bone_names"]
	for our_name in ref["mapped"]:
		var bone_index: int = ref["mapped"][our_name]
		var tr: Dictionary = ref["tracks"][names[bone_index]]
		for t in tr["t"]:
			seen[roundi(float(t) * 10000.0)] = true
	seen[0] = true
	seen[roundi(float(ref["duration"]) * 10000.0)] = true
	var keys := seen.keys()
	keys.sort()
	var out: Array[float] = []
	var midpoints := bool(ref.get("midpoints", false))
	for i in keys.size():
		out.append(float(keys[i]) / 10000.0)
		if midpoints and i + 1 < keys.size():
			var a := float(keys[i]) / 10000.0
			var b := float(keys[i + 1]) / 10000.0
			if b - a > 1e-5:
				out.append(snappedf(a + (b - a) * 0.5, 0.0001))
	# El ultimo instante tiene que ser la duracion EXACTA: una clave un pelo mas
	# alla del `length` deja el ultimo tramo en constante y el clip se queda en
	# la penultima pose (medido: 26 grados de error en el ultimo fotograma).
	var duration := float(ref["duration"])
	for i in out.size():
		out[i] = minf(out[i], duration)
	out[out.size() - 1] = duration
	# sin duplicados ni desorden
	var clean: Array[float] = []
	for t in out:
		if clean.is_empty() or t > clean[clean.size() - 1] + 1e-6:
			clean.append(t)
	if clean[clean.size() - 1] < duration:
		clean.append(duration)
	return clean


## Marcas del gesto medidas en el volcado (normalizadas): pico de la mano
## (instante mas alto) y golpe (velocidad maxima DESPUES del pico, para no
## confundirlo con el salto bind -> guardia de los primeros fotogramas).
static func _marks(ref: Dictionary, hand_heights: Array[float],
		hand_rels: Array[Vector3]) -> Dictionary:
	var durs: float = maxf(float(ref["duration"]), 1e-6)
	var cands: Array = ref["candidates"]
	var peak_i := 0
	var peak_y := -INF
	for i in hand_heights.size():
		var y := hand_heights[i]
		if y > peak_y:
			peak_y = y
			peak_i = i
	var best := 0.0
	var impact_i := peak_i
	for i in range(mini(peak_i + 1, cands.size() - 1), cands.size()):
		var dt: float = float(cands[i]) - float(cands[i - 1])
		if dt <= 0.0:
			continue
		var speed := hand_rels[i - 1].distance_to(hand_rels[i]) / dt
		if speed > best:
			best = speed
			impact_i = i
	return {
		"peak_frac": float(cands[peak_i]) / durs,
		"impact_frac": float(cands[impact_i]) / durs,
		"peak_s": float(cands[peak_i]),
		"impact_s": float(cands[impact_i]),
		"peak_height_m": peak_y,
		"impact_speed_m_s": best,
	}


# --- cinematica del volcado ------------------------------------------------

static func _topological_order(names: Array, parent: Array) -> Array[int]:
	var out: Array[int] = []
	var done := {}
	var pending: Array[int] = []
	for i in names.size():
		pending.append(i)
	var guard := 0
	while not pending.is_empty() and guard < 1000:
		guard += 1
		var left: Array[int] = []
		for i in pending:
			var p: int = parent[i]
			if p < 0 or done.has(p):
				out.append(i)
				done[i] = true
			else:
				left.append(i)
		pending = left
	return out


static func _world_core(names: Array, parent: Array, order: Array,
		bind_rot: Array, bind_pos: Array, tracks: Dictionary, t: float,
		needed: Dictionary = {}) -> Dictionary:
	var n := names.size()
	var rot: Array[Quaternion] = []
	var pos: Array[Vector3] = []
	rot.resize(n)
	pos.resize(n)
	for i in order:
		if not needed.is_empty() and not needed.has(i):
			continue
		var local_q: Quaternion = bind_rot[i]
		var local_p: Vector3 = bind_pos[i]
		if t >= 0.0:
			var tr: Variant = tracks.get(String(names[i]))
			if tr != null:
				var sampled := _sample_track(tr, t)
				local_q = local_q * (sampled[0] as Quaternion)
				local_p = local_p + (sampled[1] as Vector3)
		var p: int = parent[i]
		if p < 0:
			rot[i] = local_q.normalized()
			pos[i] = local_p
		else:
			pos[i] = pos[p] + (Basis(rot[p]) * local_p)
			rot[i] = (rot[p] * local_q).normalized()
	return {"rot": rot, "pos": pos}


static func _world_at(ref: Dictionary, t: float) -> Dictionary:
	return _world_core(ref["bone_names"], ref["parent"], ref["order"],
			ref["bind_rot"], ref["bind_pos"], ref["tracks"], t, ref["needed"])


## Interpola un track del volcado: cuaternion (slerp) y traslacion (lerp).
static func _sample_track(tr: Dictionary, t: float) -> Array:
	var ts: Array = tr["t"]
	var qs: Array = tr["q"]
	var ps: Array = tr["p"]
	var n := ts.size()
	if t <= float(ts[0]):
		return [qs[0], ps[0]]
	if t >= float(ts[n - 1]):
		return [qs[n - 1], ps[n - 1]]
	var lo := 0
	var hi := n - 1
	while lo + 1 < hi:
		var mid := (lo + hi) >> 1
		if float(ts[mid]) <= t:
			lo = mid
		else:
			hi = mid
	var span: float = float(ts[hi]) - float(ts[lo])
	var u := 0.0 if span <= 0.0 else (t - float(ts[lo])) / span
	return [(qs[lo] as Quaternion).slerp(qs[hi], u), (ps[lo] as Vector3).lerp(ps[hi], u)]


## Delta de cada hueso del M0 respecto al bind, en el MUNDO de nuestro rig y ya
## espejado. `hips_y` es el descenso VERTICAL de la pelvis en metros (el avance
## horizontal es la raiz horneada y se descarta).
static func reference_pose(ref: Dictionary, t: float) -> Dictionary:
	return _pose_from_world(ref, _world_at(ref, t))


## Pose (deltas espejados + descenso de cadera) a partir de una cadena mundial
## ya calculada. Se separa de `reference_pose` para reutilizar la MISMA cadena en
## las marcas y en el muestreo.
static func _pose_from_world(ref: Dictionary, w: Dictionary) -> Dictionary:
	var out := {}
	for our_name in ref["mapped"]:
		var i: int = ref["mapped"][our_name]
		var delta: Quaternion = (w["rot"][i] as Quaternion) * (ref["bind_world_rot"][i] as Quaternion).inverse()
		out[our_name] = _mirror_q(delta).normalized()
	var hips_i: int = ref["mapped"]["hips"]
	var dy := ((w["pos"][hips_i] as Vector3).y
			- (ref["bind_world_pos"][hips_i] as Vector3).y) * 0.1
	return {"bones": out, "hips_y": dy}


# --- muestreo adaptativo ---------------------------------------------------

## Instantes de una CADENA por SUBDIVISION ADAPTATIVA: se parte el intervalo cuyo
## error de interpolacion es mayor, por el instante que mas se desvia. Para
## cuando la cadena ya lleva `min_keys` claves y su error baja de `tol_deg`, o
## cuando llega a `max_keys`.
static func _split_times(ref: Dictionary, chain: Array, min_keys: int, max_keys: int,
		tol_deg: float) -> Array[float]:
	var cands: Array = ref["candidates"]
	var poses: Array = ref["poses"]
	var n := cands.size()
	if n <= 2:
		var few: Array[float] = []
		for t in cands:
			few.append(float(t))
		return few
	var qs: Array = []
	for bone in chain:
		var track: Array[Quaternion] = []
		for p in poses:
			track.append((p["bones"] as Dictionary)[bone])
		qs.append(track)

	var sel: Array[int] = [0, n - 1]
	var floor_keys := clampi(min_keys, 3, max_keys)
	# Coste y peor instante de cada intervalo se calculan UNA vez y se cachean:
	# el bucle recorreba todos los intervalos en cada subdivisión (O(n²) real).
	var stats := {}
	while sel.size() < max_keys:
		var pick := -1
		var pick_cost := -1.0
		for a in range(sel.size() - 1):
			var i: int = sel[a]
			var j: int = sel[a + 1]
			if j - i < 2:
				continue
			var key := i * 100000 + j
			var st: Dictionary = stats.get(key, {})
			if st.is_empty():
				st = _interval_stats(qs, cands, i, j)
				stats[key] = st
			var cost := float(st["cost"])
			if cost > pick_cost:
				pick_cost = cost
				pick = a
		if pick < 0:
			break
		var lo: int = sel[pick]
		var hi: int = sel[pick + 1]
		var worst_k := int((stats[lo * 100000 + hi] as Dictionary)["worst_k"])
		if worst_k < 0:
			break
		sel.insert(pick + 1, worst_k)
		# Los dos hijos se cachean YA: la comprobacion de tolerancia necesita su
		# error real; si faltaran, `_cached_max_error` los tomaria por 0 y podria
		# parar antes de tiempo.
		var lk := lo * 100000 + worst_k
		if not stats.has(lk):
			stats[lk] = _interval_stats(qs, cands, lo, worst_k)
		var rk := worst_k * 100000 + hi
		if not stats.has(rk):
			stats[rk] = _interval_stats(qs, cands, worst_k, hi)
		if sel.size() >= floor_keys and _cached_max_error(stats, sel) <= tol_deg:
			break

	var out: Array[float] = []
	for i in sel:
		out.append(float(cands[i]))
	return out


## Coste (media de errores al cuadrado), peor error y peor instante de un
## intervalo, en UNA pasada por los candidatos y huesos. Se usa para elegir el
## intervalo a partir y para decidir si ya se alcanzo la tolerancia.
static func _interval_stats(qs: Array, cands: Array, i: int, j: int) -> Dictionary:
	var span: float = float(cands[j]) - float(cands[i])
	var total := 0.0
	var count := 0
	var worst := -1.0
	var worst_k := -1
	for k in range(i + 1, j):
		var u := 0.0 if span <= 0.0 else (float(cands[k]) - float(cands[i])) / span
		u = clampf(u, 0.0, 1.0)
		var point_worst := -1.0
		for track in qs:
			var mid: Quaternion = (track[i] as Quaternion).slerp(track[j], u)
			var e := angle_deg(mid, track[k])
			total += e * e
			count += 1
			if e > point_worst:
				point_worst = e
		if point_worst > worst:
			worst = point_worst
			worst_k = k
	return {"cost": total / float(count) if count > 0 else 0.0,
			"max": worst, "worst_k": worst_k}


## Peor error de los intervalos actuales, leido de la cache (no reescanea los
## candidatos).
static func _cached_max_error(stats: Dictionary, sel: Array[int]) -> float:
	var worst := 0.0
	for a in range(sel.size() - 1):
		var st: Dictionary = stats.get(sel[a] * 100000 + sel[a + 1], {})
		if not st.is_empty():
			worst = maxf(worst, float(st["max"]))
	return worst


## Claves interiores desplazadas hasta +-`wobble` de la duracion, con una funcion
## SUAVE del tiempo (no por indice): dos huesos de cadenas distintas con claves
## casi simultaneas reciben casi el mismo desplazamiento y no se descentran. La
## amplitud se acota para no reordenar claves. El clip puede pedir una amplitud
## menor (`time_wobble` en `CLIPS`): en un latigazo de 64 grados por fotograma el
## 0.2 % se nota demasiado.
static func _wobble_times(times: Array[float], duration: float,
		wobble: float = TIME_WOBBLE) -> Array[float]:
	var out: Array[float] = []
	var n := times.size()
	for k in n:
		var t: float = times[k]
		if k == 0 or k == n - 1:
			out.append(t)
			continue
		var gap_prev: float = t - float(times[k - 1])
		var gap_next: float = float(times[k + 1]) - t
		var amp := minf(wobble * duration, 0.25 * minf(gap_prev, gap_next))
		var phase := TAU * 3.0 * t / maxf(duration, 1e-6)
		out.append(t + amp * sin(phase))
	return out


# --- construccion sobre nuestro rig ---------------------------------------

static func _quat(a: Variant) -> Quaternion:
	var arr: Array = a
	return Quaternion(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))


static func _vec(a: Variant) -> Vector3:
	var arr: Array = a
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))


static func _mirror_q(q: Quaternion) -> Quaternion:
	return Quaternion(-q.x, -q.y, q.z, q.w)


## Escala la INCLINACION de un giro (swing-twist: se queda el giro alrededor
## del vertical y se lleva el resto hacia la identidad). Se usa para enderezar
## el torso de un clip sin cambiar el plano del corte.
static func _scale_tilt(q: Quaternion, scale: float) -> Quaternion:
	var twist := Quaternion(0.0, q.y, 0.0, q.w)
	if twist.length() < 1e-5:
		return Quaternion.IDENTITY.slerp(q, scale)
	twist = twist.normalized()
	var swing := q * twist.inverse()
	return Quaternion.IDENTITY.slerp(swing, scale) * twist


static func _mirror_v(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)


## Angulo entre dos rotaciones, en grados (0..180), sin importar el signo del
## cuaternion (q y -q son el mismo giro). Para cuaterniones UNITARIOS el angulo
## sale del producto escalar: `w(a * b^-1) = dot(a, b)`, asi que no hace falta
## construir el producto, invertir ni normalizar (esto se llama millones de
## veces en `_split_times`).
static func angle_deg(a: Quaternion, b: Quaternion) -> float:
	var dot := absf(a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w)
	return rad_to_deg(2.0 * acos(clampf(dot, 0.0, 1.0)))


## Rig de 20 huesos: orden padre->hijo, rests locales y mundiales y el indice de
## cada hueso mapeado. Se cachea por instancia de `Skeleton3D`.
static func rig_for(sk: Skeleton3D) -> Dictionary:
	var key := sk.get_instance_id()
	if _rigs.has(key):
		return _rigs[key]
	var count := sk.get_bone_count()
	var names: Array[String] = []
	var parent: Array[int] = []
	var rest_local: Array[Basis] = []
	var rest_origin: Array[Vector3] = []
	var index := {}
	for i in count:
		names.append(sk.get_bone_name(i))
		parent.append(sk.get_bone_parent(i))
		rest_local.append(sk.get_bone_rest(i).basis)
		rest_origin.append(sk.get_bone_rest(i).origin)
		index[names[i]] = i
	var order: Array[int] = []
	var done := {}
	var pending: Array[int] = []
	for i in count:
		pending.append(i)
	var guard := 0
	while not pending.is_empty() and guard < 1000:
		guard += 1
		var left: Array[int] = []
		for i in pending:
			var p := parent[i]
			if p < 0 or done.has(p):
				order.append(i)
				done[i] = true
			else:
				left.append(i)
		pending = left
	var w_rest: Array[Basis] = []
	w_rest.resize(count)
	for i in order:
		w_rest[i] = rest_local[i] if parent[i] < 0 else w_rest[parent[i]] * rest_local[i]
	var rig := {
		"names": names,
		"parent": parent,
		"order": order,
		"rest_local": rest_local,
		"rest_origin": rest_origin,
		"w_rest": w_rest,
		"index": index,
		"mapped": [],
	}
	var mapped: Array[int] = []
	for our_name in MAPPING:
		if index.has(String(our_name)):
			mapped.append(int(index[our_name]))
	rig["mapped"] = mapped
	rig["hips"] = int(index.get("hips", -1))
	# pies: altura del tobillo en reposo y puntos de la suela en el espacio LOCAL
	# del hueso (los mismos dos puntos para las dos piernas).
	var feet := {}
	for side in ["L", "R"]:
		var fb: int = int(index.get("foot." + String(side), -1))
		if fb >= 0:
			var fw: Basis = w_rest[fb]
			feet[side] = {
				"basis": fw,
				"y": float((sk.get_bone_global_rest(fb).origin).y),
				"toe": fw.inverse() * SOLE_TOE,
				"heel": fw.inverse() * SOLE_HEEL,
			}
	rig["feet"] = feet
	rig["ankle_y"] = float((feet["L"] as Dictionary).get("y", FOOT_PLANT_Y)) \
			if feet.has("L") else FOOT_PLANT_Y
	_rigs[key] = rig
	return rig


## Pose de referencia cacheada por tiempo redondeado (1e-4 s). Dentro de una
## construccion el mismo instante se pide una vez por hueso (19 veces): sin esta
## cache se recalculaba la cadena mundial de 30 huesos en cada llamada.
static func _reference_cached(ref: Dictionary, t: float,
		cache: Dictionary) -> Dictionary:
	var key := roundi(t * 10000.0)
	var hit: Variant = cache.get(key)
	if hit != null:
		return hit
	var pose := reference_pose(ref, t)
	cache[key] = pose
	return pose


## Bases MUNDIALES de nuestro rig en el instante `t` del volcado, con las
## diferencias deliberadas aplicadas. Devuelve {nombre: Basis}.
static func _our_world(rig: Dictionary, ref: Dictionary, t: float,
		pose_cache: Dictionary, wanted: Dictionary = {}) -> Dictionary:
	var deltas: Dictionary = _reference_cached(ref, t, pose_cache)["bones"]
	var names: Array = rig["names"]
	var parent: Array = rig["parent"]
	var w_rest: Array = rig["w_rest"]
	var rest_local: Array = rig["rest_local"]
	var out := {}
	for i in rig["order"]:
		var name: String = names[i]
		if not wanted.is_empty() and not wanted.has(name):
			continue
		var p: int = parent[i]
		if deltas.has(name):
			var d: Quaternion = deltas[name]
			if STEP_BONES.has(name):
				# paso algo mas corto: 97 % del giro medido
				d = Quaternion.IDENTITY.slerp(d, STEP_SCALE)
			elif TORSO.has(name) and not legacy_visual \
					and float(ref.get("torso_scale", 1.0)) < 1.0:
				# correccion de POSTURA: se endereza solo la INCLINACION (swing),
				# no el giro (yaw) del torso, para no tocar el plano del corte
				d = _scale_tilt(d, float(ref.get("torso_scale", 1.0)))
			var w: Basis = Basis(d) * (w_rest[i] as Basis)
			if WRISTS.has(name):
				var roll := WRIST_TWIST_DEG + float((ref.get("wrist_roll", {}) as Dictionary)
						.get(name, 0.0))
				w = w * Basis(Vector3.UP, deg_to_rad(roll))
			elif TORSO.has(name):
				w = w * Basis(Vector3.UP, deg_to_rad(TORSO_TWIST_DEG))
			var arm_roll: Dictionary = ref.get("arm_roll", {})
			if not legacy_visual and arm_roll.has(name):
				# eje que aleja la mano del eje del torso en `chop left` (el
				# brazo baja y cruza: girar sobre Z movia menos por grado)
				w = Basis(Vector3(0.0, 0.43, 0.90).normalized(),
						deg_to_rad(float(arm_roll[name]))) * w
			out[name] = w
		elif p < 0:
			out[name] = w_rest[i]
		else:
			out[name] = (out[names[p]] as Basis) * (rest_local[i] as Basis)
	return out


## Mundo de un hueso tal como lo deja el clip YA construido en `t` (los tracks de
## sus ancestros existen; los que no, se quedan en su rest). Es el mundo contra
## el que se resuelve la pose LOCAL del hijo: asi el clip es autoconsistente.
## `cache` guarda (hueso, instante): el hijo y el nieto piden los mismos
## ancestros en la misma rejilla y antes se recalculaba la recursion entera.
static func _created_world(rig: Dictionary, anim: Animation, created: Dictionary,
		name: String, t: float, cache: Dictionary = {}) -> Basis:
	var key := "%s|%d" % [name, roundi(t * 10000.0)]
	var hit: Variant = cache.get(key)
	if hit != null:
		return hit as Basis
	var i: int = rig["index"][name]
	var p: int = rig["parent"][i]
	var local: Basis
	if created.has(name):
		var q: Quaternion = anim.rotation_track_interpolate(int(created[name]),
				clampf(t, 0.0, maxf(0.0, anim.length)))
		local = Basis(q)
	else:
		local = rig["rest_local"][i]
	var world := local
	if p >= 0:
		world = _created_world(rig, anim, created, String(rig["names"][p]), t, cache) * local
	cache[key] = world
	return world


## Clip denso. Devuelve el diccionario del ajuste (con `anim`, `tracks`,
## `duration`...). Si falta el volcado devuelve el clip de 5 poses y
## `fitted = false`.
static func fitted(sk: Skeleton3D, skeleton_path: String, animation_name: String,
		opts: Dictionary = {}) -> Dictionary:
	var min_keys := int(opts.get("min_keys", MIN_KEYS))
	var entry: Dictionary = CLIPS.get(animation_name, {})
	var max_keys := int(opts.get("max_keys", entry.get("max_keys", MAX_KEYS)))
	var forced := int(opts.get("keys", 0))
	if forced > 0:
		min_keys = clampi(forced, 3, MAX_KEYS)
		max_keys = min_keys
	var cache_key := "%d|%s|%d|%d|%s" % [sk.get_instance_id(), animation_name,
			min_keys, max_keys, str(legacy_visual)]
	if _fits.has(cache_key):
		return _fits[cache_key]

	var ref := load_reference(animation_name)
	if ref.is_empty():
		var fallback_name := String((CLIPS.get(animation_name, {}) as Dictionary)
				.get("fallback", "downward"))
		var script = FALLBACKS[fallback_name]
		var anim: Animation = script.source_animation(sk, skeleton_path)
		var out := {
			"clip": animation_name,
			"fitted": false,
			"reason": "referencia no disponible: %s" % reference_path(animation_name),
			"anim": anim,
			"duration": float(anim.length),
			"tracks": {},
			"keys_total": 0,
			"source_keys": 0,
			"mark": {},
			"fallback": fallback_name,
		}
		_fits[cache_key] = out
		return out

	var rig := rig_for(sk)
	var anim := Animation.new()
	anim.length = float(ref["duration"])
	var tracks := {}
	var keys_total := 0

	# Una rejilla por cadena, compartida por sus huesos (ver `CHAINS`).
	var wobble := float(entry.get("time_wobble", TIME_WOBBLE))
	var pose_cache := {}
	var grids := {}
	var chain_of := {}
	for chain in CHAINS:
		var leader: String = chain[0]
		var times := _split_times(ref, chain, min_keys, max_keys, TOL_DEG)
		grids[leader] = times
		for bone_name in chain:
			chain_of[String(bone_name)] = leader

	# Las cadenas se generan de la raiz hacia fuera (torso -> piernas -> brazos):
	# el hueso hijo necesita el mundo INTERPOLADO de su padre, no el exacto del
	# volcado, para que el clip sea autoconsistente (si no, en las claves del
	# brazo el error de interpolacion del torso se cuela en el hombro: medido
	# 25 grados en el barrido lateral).
	var created := {}
	var created_cache := {}
	for chain_index in [0, 3, 4, 1, 2]:
		var chain: Array = CHAINS[chain_index]
		var times: Array[float] = grids[String(chain[0])]
		var key_times := _wobble_times(times, float(ref["duration"]), wobble)
		# La cadena mundial se calcula UNA vez por instante y la comparten todos
		# los huesos de la cadena (antes se recalculaba por hueso: 19 veces).
		# Solo se resuelven los huesos de la cadena y sus ancestros.
		var wanted := {}
		for bone_name_v in chain:
			var idx := int(rig["index"].get(String(bone_name_v), -1))
			while idx >= 0 and not wanted.has(rig["names"][idx]):
				wanted[rig["names"][idx]] = true
				idx = int(rig["parent"][idx])
		var worlds: Array = []
		for t in times:
			worlds.append(_our_world(rig, ref, float(t), pose_cache, wanted))
		for our_name_v in chain:
			var our_name := String(our_name_v)
			if not rig["index"].has(our_name):
				continue
			var ti := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(ti, NodePath("%s:%s" % [skeleton_path, our_name]))
			anim.track_set_interpolation_type(ti, Animation.INTERPOLATION_LINEAR)
			var bone: int = rig["index"][our_name]
			var parent: int = rig["parent"][bone]
			var parent_name := String(rig["names"][parent]) if parent >= 0 else ""
			for k in times.size():
				var own := (worlds[k] as Dictionary)[our_name] as Basis
				var local := own
				if parent >= 0:
					var pw := _created_world(rig, anim, created, parent_name,
							float(times[k]), created_cache)
					local = pw.inverse() * own
				anim.track_insert_key(ti, float(key_times[k]),
						local.get_rotation_quaternion())
			created[our_name] = ti
			tracks[our_name] = {
				"track": ti,
				"count": times.size(),
				"ref_times": times.duplicate(),
				"key_times": key_times.duplicate(),
			}
			keys_total += times.size()

	# cadera: el mismo muestreo para el descenso (POSITION_3D). El value es la
	# posicion LOCAL (rest + desplazamiento vertical), no el desplazamiento.
	var hips := int(rig["hips"])
	if hips >= 0:
		var hips_times: Array[float] = grids["hips"]
		var hips_keys := _wobble_times(hips_times, float(ref["duration"]), wobble)
		var ti := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(ti, NodePath("%s:hips" % skeleton_path))
		anim.track_set_interpolation_type(ti, Animation.INTERPOLATION_LINEAR)
		for k in hips_times.size():
			var dy := float(_reference_cached(ref, float(hips_times[k]),
					pose_cache)["hips_y"]) * HIPS_HEIGHT_SCALE
			anim.track_insert_key(ti, float(hips_keys[k]),
					BP.local_position(sk, hips, Vector3(0.0, dy, 0.0)))
		tracks["hips.position"] = {
			"track": ti,
			"count": hips_times.size(),
			"ref_times": hips_times.duplicate(),
			"key_times": hips_keys.duplicate(),
		}
		keys_total += hips_times.size()

	# POPS: el primer fotograma de chop down/static salta del bind a la guardia
	# (~52 grados) y block left upper tiene un cambio de 35 grados en una clave
	# de 39 ms. Se arranca en la guardia y se parte el tramo rapido, sin tocar el
	# hueso (solo el valor de la clave de calentamiento y una clave interpolada).
	# Va ANTES del IK: el IK de las piernas tiene que ver la cadera definitiva.
	var pops := {}
	var ik := {}
	if not legacy_visual:
		pops = _fix_pops(rig, anim, tracks, float(ref["duration"]), pose_cache)
		# PIES PLANTADOS: se corrige la cadena de cada pierna DESPUES de tener el
		# clip entero (el IK necesita la cadera posada, con su descenso vertical).
		ik = _plant_feet(rig, ref, anim, tracks, pose_cache)
	keys_total = 0
	for bone_name in tracks:
		keys_total += int((tracks[bone_name] as Dictionary)["count"])

	var out2 := {
		"clip": animation_name,
		"fitted": true,
		"anim": anim,
		"duration": float(ref["duration"]),
		"tracks": tracks,
		"keys_total": keys_total,
		"source_keys": int(ref["source_keys"]),
		"source_bones": int(ref["source_bones"]),
		"marks": ref["marks"].duplicate(),
		"reference": String(ref["path"]),
		"mapping": MAPPING.size(),
		"ik": ik,
		"pops": pops,
		"feet_planted": true,
	}
	_fits[cache_key] = out2
	return out2


## --- pies plantados: IK de dos huesos -------------------------------------

## Mundos de TODOS los huesos del rig en el instante `t` del clip YA construido:
## reproduce el Animation sin AnimationPlayer (rotaciones por track, la cadera
## con su track de posicion y el resto en su rest local). Cachea por tiempo.
static func _anim_worlds(rig: Dictionary, anim: Animation, track_of: Dictionary,
		t: float, cache: Dictionary, wanted: Dictionary = {}) -> Dictionary:
	var key := roundi(t * 10000.0)
	if cache.has(key):
		return cache[key]
	var out := {}
	var names: Array = rig["names"]
	var parent: Array = rig["parent"]
	var rest_local: Array = rig["rest_local"]
	var rest_origin: Array = rig["rest_origin"]
	for i in rig["order"]:
		var name: String = names[i]
		if not wanted.is_empty() and not wanted.has(name):
			continue
		var local := Transform3D(rest_local[i] as Basis, rest_origin[i] as Vector3)
		var tracks: Dictionary = track_of.get(name, {})
		var rot_ti := int(tracks.get("rot", -1))
		var pos_ti := int(tracks.get("pos", -1))
		if rot_ti >= 0:
			local.basis = Basis(anim.rotation_track_interpolate(rot_ti, t))
		if pos_ti >= 0:
			local.origin = anim.position_track_interpolate(pos_ti, t)
		var p: int = parent[i]
		out[name] = local if p < 0 else (out[names[p]] as Transform3D) * local
	cache[key] = out
	return out


## Altura del punto mas bajo de la suela (toe o heel) con el pie en `foot_xf`.
static func _sole_min_y(rig: Dictionary, side: String, foot_xf: Transform3D) -> float:
	var info: Dictionary = rig["feet"][side]
	return minf((foot_xf * (info["toe"] as Vector3)).y,
			(foot_xf * (info["heel"] as Vector3)).y)


## Tramos consecutivos de la misma bandera: [[inicio, fin, bandera], ...].
static func _runs(flags: Array) -> Array:
	var out := []
	var n := flags.size()
	if n == 0:
		return out
	var start := 0
	for k in range(1, n + 1):
		if k == n or bool(flags[k]) != bool(flags[start]):
			out.append([start, k - 1, bool(flags[start])])
			start = k
	return out


## Altura minima de la suela en un tramo [inicio, fin, ...].
static func _run_min_sole(soles: Array, run: Array) -> float:
	var low := INF
	for k in range(int(run[2]), int(run[3]) + 1):
		low = minf(low, float(soles[k]))
	return low


## IK analitico de dos huesos (cadera -> rodilla -> tobillo). Mantiene el plano
## de flexion actual (la rodilla no gira de lado) y devuelve las bases MUNDIALES
## nuevas del femur, la tibia y el pie. `foot_basis` es la orientacion plana que
## se quiere para el pie; el tobillo se queda en `target` salvo que la pierna no
## llegue (`short` > 0).
static func _solve_leg(thigh_xf: Transform3D, shin_xf: Transform3D,
		foot_xf: Transform3D, target: Vector3, foot_basis: Basis,
		pole_hint: Vector3 = Vector3.ZERO) -> Dictionary:
	var hip := thigh_xf.origin
	var knee := shin_xf.origin
	var ankle := foot_xf.origin
	var l1 := hip.distance_to(knee)
	var l2 := knee.distance_to(ankle)
	var to_target := target - hip
	var dist := to_target.length()
	var max_reach := l1 + l2 - IK_EPS
	var short := maxf(0.0, dist - max_reach)
	var reach := clampf(dist, 0.02, max_reach)
	var u := Vector3.DOWN
	if dist > 1e-6:
		u = to_target / dist
	# plano de flexion: el que ya tenia la rodilla; si esta casi recta, adelante.
	# `pole_hint` lo fija el llamador para TODO un tramo de apoyo: si cada clave
	# eligiera su plano, la rodilla podia girar de lado entre dos claves y el
	# tobillo interpolado se iba 50 cm.
	var pole := pole_hint
	if pole.length() < 0.05:
		pole = (knee - hip) - u * (knee - hip).dot(u)
	if pole.length() < 0.03:
		var forward := Vector3(0.0, 0.0, -1.0)
		pole = forward - u * forward.dot(u)
		if pole.length() < 0.03:
			pole = Vector3.RIGHT - u * u.x
	pole = (pole - u * pole.dot(u)).normalized()
	var along := (l1 * l1 - l2 * l2 + reach * reach) / (2.0 * reach)
	var out := sqrt(maxf(l1 * l1 - along * along, 0.0))
	var new_knee := hip + u * along + pole * out
	var new_ankle := hip + u * reach
	var q1 := Quaternion((knee - hip).normalized(), (new_knee - hip).normalized())
	var q2 := Quaternion((ankle - knee).normalized(), (new_ankle - new_knee).normalized())
	return {
		"thigh": Basis(q1) * thigh_xf.basis,
		"shin": Basis(q2) * shin_xf.basis,
		"foot": foot_basis,
		"pole": pole,
		"short": short,
	}


## Corrige la cadena de cada pierna para que el pie de apoyo quede plantado y
## sin patinar. Ver el bloque de constantes `SOLE_*`. Devuelve un resumen medido.
static func _plant_feet(rig: Dictionary, ref: Dictionary, anim: Animation,
		tracks: Dictionary, pose_cache: Dictionary) -> Dictionary:
	var track_of := {}
	for ti in anim.get_track_count():
		var path := String(anim.track_get_path(ti))
		var bone := path.substr(path.rfind(":") + 1)
		if not track_of.has(bone):
			track_of[bone] = {}
		if anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D:
			track_of[bone]["rot"] = ti
		elif anim.track_get_type(ti) == Animation.TYPE_POSITION_3D:
			track_of[bone]["pos"] = ti
	if rig["feet"].is_empty() or not tracks.has("thigh.L"):
		return {"planted": false}

	var sides := ["L", "R"]
	var leg_wanted := {}
	for n in ["root", "hips", "thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R",
			"foot.R"]:
		leg_wanted[n] = true
	var key_times := {}
	var base_ankle := {}
	var soles := {}
	var support := {}
	var cache := {}
	# 1. medir la suela del clip base en cada clave de la cadena de la pierna
	for side in sides:
		var info: Dictionary = tracks["thigh." + side]
		var kt: Array = info.key_times
		key_times[side] = kt
		var sup: Array[bool] = []
		var sole: Array[float] = []
		var ank: Array[Vector3] = []
		for k in kt.size():
			var w := _anim_worlds(rig, anim, track_of, float(kt[k]), cache, leg_wanted)
			var fx: Transform3D = w["foot." + side]
			sole.append(_sole_min_y(rig, side, fx))
			ank.append(fx.origin)
			sup.append(sole[k] <= CONTACT_TOL)
		soles[side] = sole
		base_ankle[side] = ank
		support[side] = sup

	# 2. los pies que la medida deja en el aire demasiado tiempo se plantan
	#    (un paso de verdad dura menos de SWING_MAX_S); primero y ultimo, plantados
	for side in sides:
		var kt: Array = key_times[side]
		var sup: Array = support[side]
		for run in _runs(sup):
			if not bool(run[2]) and float(kt[int(run[1])]) - float(kt[int(run[0])]) > SWING_MAX_S:
				for k in range(int(run[0]), int(run[1]) + 1):
					sup[k] = true
		sup[0] = true
		sup[sup.size() - 1] = true
	# 2b. ancla UNICA por pie: el pie no se mueve del sitio en todo el clip. Un
	#     paso medido que no llega a despegar del suelo (la interpolacion entre
	#     claves se queda por debajo de 0.11 m) se veia como un arrastre de 50 cm;
	#     con ancla unica la deriva es cero por construccion. El pie pivotara
	#     sobre si mismo si el cuerpo gira, que es lo natural en un giro.
	if PLANT_ALL:
		for side in sides:
			var sup: Array = support[side]
			for k in sup.size():
				sup[k] = true

	# 3. nunca los dos pies en el aire a la vez: si dos tramos de vuelo se solapan
	#    en el tiempo, se planta el que va mas bajo (el otro sigue siendo el paso)
	var changed := true
	var guard := 0
	while changed and guard < 10:
		changed = false
		guard += 1
		var swing := {}
		for side in sides:
			var kt: Array = key_times[side]
			var sup: Array = support[side]
			var list := []
			for run in _runs(sup):
				if not bool(run[2]):
					list.append([float(kt[int(run[0])]), float(kt[int(run[1])]),
							int(run[0]), int(run[1])])
			swing[side] = list
		for a in (swing["L"] as Array):
			for b in (swing["R"] as Array):
				if float(a[1]) <= float(b[0]) + 1e-6 or float(b[1]) <= float(a[0]) + 1e-6:
					continue
				var low := "L" if _run_min_sole(soles["L"], a) <= _run_min_sole(soles["R"], b) else "R"
				var run: Array = a if low == "L" else b
				var sup: Array = support[low]
				for q in range(int(run[2]), int(run[3]) + 1):
					sup[q] = true
				changed = true

	# 4. anclar y resolver: el tobillo de apoyo va a la altura del reposo y a un
	#    punto fijo por tramo; el pie plano, mirando hacia donde mira el medido
	var stats := {"planted": true, "support": 0, "swing": 0, "short_max": 0.0,
			"ik_max_deg": 0.0}
	var ankle_rest: float = float(rig["ankle_y"])
	for side in sides:
		var info: Dictionary = tracks["thigh." + side]
		var kt: Array = info.key_times
		var rt: Array = info.ref_times
		var sup: Array = support[side]
		var ank: Array = base_ankle[side]
		var anchor := Vector3.ZERO
		var prev_sup := false
		var run_pole := Vector3.ZERO
		var foot_name := "foot." + String(side)
		for k in kt.size():
			if bool(sup[k]):
				if not prev_sup:
					var a: Vector3 = ank[k]
					anchor = Vector3(a.x, ankle_rest, a.z)
					run_pole = Vector3.ZERO
				var w := _anim_worlds(rig, anim, track_of, float(kt[k]), cache, leg_wanted)
				var thigh_xf: Transform3D = w["thigh." + side]
				var shin_xf: Transform3D = w["shin." + side]
				var foot_xf: Transform3D = w[foot_name]
				# yaw del pie medido (ya espejado a nuestro mundo): el pie plano
				# mira hacia donde miraba el de la referencia, no siempre a -Z
				var delta: Quaternion = ((_reference_cached(ref, float(rt[k]),
						pose_cache)["bones"] as Dictionary)[foot_name] as Quaternion)
				var fwd := Basis(delta) * Vector3(0.0, 0.0, -1.0)
				fwd.y = 0.0
				var yaw := 0.0
				if fwd.length() > 0.01:
					fwd = fwd.normalized()
					yaw = atan2(-fwd.x, -fwd.z)
				var foot_basis: Basis = Basis(Vector3.UP, yaw) \
						* (rig["feet"][side]["basis"] as Basis)
				var res := _solve_leg(thigh_xf, shin_xf, foot_xf, anchor, foot_basis,
						run_pole)
				run_pole = res["pole"] as Vector3
				var hips_xf: Transform3D = w["hips"]
				var thigh_local: Basis = hips_xf.basis.inverse() * (res["thigh"] as Basis)
				var shin_local: Basis = (res["thigh"] as Basis).inverse() * (res["shin"] as Basis)
				var foot_local: Basis = (res["shin"] as Basis).inverse() * (res["foot"] as Basis)
				anim.track_set_key_value(int((track_of["thigh." + side] as Dictionary)["rot"]), k,
						thigh_local.get_rotation_quaternion())
				anim.track_set_key_value(int((track_of["shin." + side] as Dictionary)["rot"]), k,
						shin_local.get_rotation_quaternion())
				anim.track_set_key_value(int((track_of[foot_name] as Dictionary)["rot"]), k,
						foot_local.get_rotation_quaternion())
				stats["support"] = int(stats["support"]) + 1
				stats["short_max"] = maxf(float(stats["short_max"]),
						float(res["short"]))
				var d_thigh := angle_deg((res["thigh"] as Basis).get_rotation_quaternion(),
						thigh_xf.basis.get_rotation_quaternion())
				var d_shin := angle_deg((res["shin"] as Basis).get_rotation_quaternion(),
						shin_xf.basis.get_rotation_quaternion())
				stats["ik_max_deg"] = maxf(float(stats["ik_max_deg"]),
						maxf(d_thigh, d_shin))
			else:
				stats["swing"] = int(stats["swing"]) + 1
			prev_sup = bool(sup[k])
		stats["support_" + side] = sup.duplicate()
	return stats


## Mapa hueso -> {"rot": track, "pos": track} de un Animation (la cadera tiene
## los dos; por eso no basta un indice por hueso).
static func _track_map(anim: Animation) -> Dictionary:
	var out := {}
	for ti in anim.get_track_count():
		var path := String(anim.track_get_path(ti))
		var bone := path.substr(path.rfind(":") + 1)
		if not out.has(bone):
			out[bone] = {}
		if anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D:
			out[bone]["rot"] = ti
		elif anim.track_get_type(ti) == Animation.TYPE_POSITION_3D:
			out[bone]["pos"] = ti
	return out


## Corrige los saltos de mas de ~28 grados por 1/60 s que se ven como tiron:
##   * en el PRIMER intervalo, arranca en la pose del segundo fotograma (la
##     guardia) en vez del bind: la clave 0 toma el valor de la clave 1;
##   * a mitad del clip, parte el intervalo por la mitad con un slerp (una clave
##     interpolada entre las dos; no se toca la pose de las claves medidas).
## Las claves tocadas se marcan (`warmup` / `smooth_times`) para que el test de
## fidelidad no las compare contra la medida: son una decision de continuidad.
static func _fix_pops(rig: Dictionary, anim: Animation, tracks: Dictionary,
		duration: float, pose_cache: Dictionary) -> Dictionary:
	var track_of := _track_map(anim)
	var dt := 1.0 / 60.0
	var warmup: Array[String] = []
	# 1. primer fotograma: iterar porque calentar un padre cambia el mundo del hijo.
	#    Antes se hacian las dos cadenas mundiales de TODOS los clips; ahora una
	#    comprobacion barata de la primera clave evita el trabajo en los que no
	#    tienen pop de arranque.
	var first_suspect := false
	for bone_name in tracks:
		var bone0 := String(bone_name)
		if bone0 == "hips.position" or LEG_BONES.has(bone0):
			continue
		var info0: Dictionary = tracks[bone0]
		var ti0 := int(info0["track"])
		if anim.track_get_type(ti0) != Animation.TYPE_ROTATION_3D:
			continue
		var kt0: Array = info0["key_times"]
		if kt0.size() < 2:
			continue
		var gap0 := float(kt0[1]) - float(kt0[0])
		if gap0 <= 1e-6:
			continue
		var qa0: Quaternion = anim.track_get_key_value(ti0, 0)
		var qb0: Quaternion = anim.track_get_key_value(ti0, 1)
		if angle_deg(qa0, qb0) / gap0 / 60.0 > 20.0:
			first_suspect = true
			break
	if first_suspect:
		warmup = _warm_up(rig, anim, track_of, tracks, dt, duration)
	# 2. tramos rapidos a mitad del clip: insertar una clave interpolada. Solo se
	#    escanea a 60 Hz si una comprobacion BARATA de las claves (velocidad
	#    local) encuentra un tramo sospechoso: el barrido completo de los 14
	#    clips costaba ~150 ms de construccion (presupuesto de `test_budget_perf`).
	var suspicious := false
	for bone_name in tracks:
		var bone := String(bone_name)
		if bone == "hips.position" or LEG_BONES.has(bone):
			continue
		var info0: Dictionary = tracks[bone]
		var ti0 := int(info0["track"])
		if anim.track_get_type(ti0) != Animation.TYPE_ROTATION_3D:
			continue
		var kt0: Array = info0["key_times"]
		for k in range(1, kt0.size()):
			if float(kt0[k]) < 0.10:
				continue
			var gap0 := float(kt0[k]) - float(kt0[k - 1])
			if gap0 <= 1e-6:
				continue
			var qa0: Quaternion = anim.track_get_key_value(ti0, k - 1)
			var qb0: Quaternion = anim.track_get_key_value(ti0, k)
			if angle_deg(qa0, qb0) / gap0 / 60.0 > 24.0:
				suspicious = true
				break
		if suspicious:
			break
	var smooth := {}
	if not suspicious:
		return {"warmup": warmup, "smooth": smooth}
	for _iter in 4:
		var samples := maxi(61, int(ceil(duration * 60.0)) + 1)
		var prev := {}
		var worst := 0.0
		var worst_bone := ""
		var worst_t := 0.0
		var cache := {}
		for i in samples:
			var t := duration * float(i) / float(samples - 1)
			var w := _anim_worlds(rig, anim, track_of, t, cache)
			if i > 0:
				for bone_name in tracks:
					var bone := String(bone_name)
					if bone == "hips.position" or LEG_BONES.has(bone):
						continue
					if not prev.has(bone):
						continue
					var q: Quaternion = (w[bone] as Transform3D).basis.get_rotation_quaternion()
					var d := angle_deg(prev[bone] as Quaternion, q)
					if d > worst:
						worst = d
						worst_bone = bone
						worst_t = t
			for bone_name in tracks:
				var bone := String(bone_name)
				if bone != "hips.position":
					prev[bone] = (w[bone] as Transform3D).basis.get_rotation_quaternion()
		if worst <= 28.0 or worst_bone == "":
			break
		var info: Dictionary = tracks[worst_bone]
		if bool(info.has("warmup")) and worst_t <= dt * 1.5:
			break
		var mid := clampf(worst_t - 0.5 * dt, 0.0, duration)
		# El salto lo produce la CADENA entera: se parte el mismo instante en el
		# hueso peor y en sus ancestros. Insertar solo en el peor no bajaba el
		# pico (el padre seguia girando 35 grados por fotograma).
		var inserted := false
		for bone in _chain_to_root(rig, worst_bone):
			if LEG_BONES.has(bone) or bone == "hips.position":
				continue
			if not tracks.has(bone):
				continue
			var binfo: Dictionary = tracks[bone]
			var bti := int(binfo["track"])
			if anim.track_get_type(bti) != Animation.TYPE_ROTATION_3D:
				continue
			if _has_time_near(binfo["key_times"], mid, 0.002):
				continue
			var qa: Quaternion = anim.rotation_track_interpolate(bti, mid - 0.0015)
			var qb: Quaternion = anim.rotation_track_interpolate(bti, mid + 0.0015)
			anim.track_insert_key(bti, mid, qa.slerp(qb, 0.5))
			_insert_time(binfo, mid)
			binfo["count"] = int(binfo["count"]) + 1
			if not smooth.has(bone):
				smooth[bone] = []
			(smooth[bone] as Array).append(mid)
			inserted = true
		if not inserted:
			break
	return {"warmup": warmup, "smooth": smooth}


## Calienta la clave 0 de los huesos que saltan entre el primer y el segundo
## fotograma (bind -> guardia): la clave 0 toma el valor de la clave 1. Itera
## porque calentar un padre cambia el mundo del hijo.
static func _warm_up(rig: Dictionary, anim: Animation, track_of: Dictionary,
		tracks: Dictionary, dt: float, duration: float) -> Array[String]:
	var warmup: Array[String] = []
	for _iter in 6:
		var w0 := _anim_worlds(rig, anim, track_of, 0.0, {})
		var w1 := _anim_worlds(rig, anim, track_of, minf(dt, duration * 0.5), {})
		var changed := false
		for bone_name in tracks:
			var bone := String(bone_name)
			if bone == "hips.position" or LEG_BONES.has(bone):
				continue
			var info: Dictionary = tracks[bone]
			var ti := int(info["track"])
			if anim.track_get_type(ti) != Animation.TYPE_ROTATION_3D:
				continue
			var q0 := (w0[bone] as Transform3D).basis.get_rotation_quaternion()
			var q1 := (w1[bone] as Transform3D).basis.get_rotation_quaternion()
			if angle_deg(q0, q1) > 28.0:
				anim.track_set_key_value(ti, 0, anim.track_get_key_value(ti, 1))
				info["warmup"] = true
				if not warmup.has(bone):
					warmup.append(bone)
				changed = true
		if not changed:
			break
	return warmup


## Cadena de `bone` hacia la raiz (el hueso y sus ancestros).
static func _chain_to_root(rig: Dictionary, bone: String) -> Array[String]:
	var out: Array[String] = []
	var idx := int((rig["index"] as Dictionary).get(bone, -1))
	var guard := 0
	while idx >= 0 and guard < 50:
		guard += 1
		out.append(String((rig["names"] as Array)[idx]))
		idx = int((rig["parent"] as Array)[idx])
	return out


static func _has_time_near(times: Array, t: float, tol: float) -> bool:
	for v in times:
		if absf(float(v) - t) <= tol:
			return true
	return false


## Inserta `t` en las rejillas `key_times` y `ref_times` del track, alineadas.
static func _insert_time(info: Dictionary, t: float) -> void:
	for field in ["key_times", "ref_times"]:
		var arr: Array = info[field]
		var at := arr.size()
		for k in arr.size():
			if float(arr[k]) > t:
				at = k
				break
		arr.insert(at, t)
	var smooth_times: Array = info.get("smooth_times", [])
	smooth_times.append(t)
	info["smooth_times"] = smooth_times


## Atajo: solo el `Animation` (lo que cablea el selector).
static func build(sk: Skeleton3D, skeleton_path: String, animation_name: String,
		opts: Dictionary = {}) -> Animation:
	return fitted(sk, skeleton_path, animation_name, opts)["anim"] as Animation## Duracion medida de la animacion base (0 si no hay volcado).
static func reference_duration(animation_name: String) -> float:
	var ref := load_reference(animation_name)
	return float(ref.get("duration", 0.0)) if not ref.is_empty() else 0.0


## Retimer de una TECNICA para un clip ajustado. El clip esta a la velocidad
## nativa del volcado, asi que las marcas de origen son las fases del FCS
## escaladas por `duracion / playback_s` (la tecnica reproduce el clip a esa
## velocidad). El selector del coordinador solo tiene que hacer
## `CF.retimer_for(fit, tech).retime_animation(fit.anim)`.
static func retimer_for(fit: Dictionary, tech: Dictionary) -> Retimer:
	var duration := float(fit.get("duration", 0.0))
	var playback := float(tech.get("playback_s", 0.0))
	if duration <= 0.0 or playback <= 0.0:
		return RT.new([0.0, maxf(duration, 0.001)], [0.0, maxf(duration, 0.001)])
	var scale := duration / playback
	var phases: Dictionary = tech.get("phases", {})
	var hesitate := float(phases.get("hesitate_s", 0.0))
	var impact := float(phases.get("impact_s", hesitate))
	var impact2 := float(phases.get("impact2_s", impact))
	var src := [0.0]
	var dst := [0.0]
	if hesitate > 0.0 and hesitate < playback:
		src.append(hesitate * scale)
		dst.append(hesitate)
	if impact > hesitate and impact < playback:
		src.append(impact * scale)
		dst.append(impact)
	if impact2 > impact and impact2 < playback:
		src.append(impact2 * scale)
		dst.append(impact2)
	var last_dst: float = float(dst[dst.size() - 1])
	if playback > last_dst + 1e-6:
		src.append(duration)
		dst.append(playback)
	return RT.new(src, dst)
