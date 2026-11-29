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
	"chop left": {"file": "chop-left.json", "fallback": "lateral", "max_keys": 20},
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
			"time_wobble": 0.0002, "midpoints": true},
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
			var w: Basis = Basis(d) * (w_rest[i] as Basis)
			if WRISTS.has(name):
				w = w * Basis(Vector3.UP, deg_to_rad(WRIST_TWIST_DEG))
			elif TORSO.has(name):
				w = w * Basis(Vector3.UP, deg_to_rad(TORSO_TWIST_DEG))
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
	var cache_key := "%d|%s|%d|%d" % [sk.get_instance_id(), animation_name,
			min_keys, max_keys]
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
	}
	_fits[cache_key] = out2
	return out2


## Atajo: solo el `Animation` (lo que cablea el selector).
static func build(sk: Skeleton3D, skeleton_path: String, animation_name: String,
		opts: Dictionary = {}) -> Animation:
	return fitted(sk, skeleton_path, animation_name, opts)["anim"] as Animation


## Duracion medida de la animacion base (0 si no hay volcado).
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
