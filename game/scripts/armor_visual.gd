class_name ArmorVisual
extends RefCounted
## ARMADURA VISIBLE (carril CF): pone sobre el maniqui las mallas de la armadura
## que lleva el `Fighter`, en su sitio y sin duplicar nodos.
##
## QUE PROBLEMA ARREGLA
## --------------------
## `game/assets/models/armor/` ya tenia 37 piezas (5 slots x 3 calidades + ropa
## base x 6 facciones) y 3 cuerpos, `game/data/armor_meshes.json` decia cual es
## cual, y la suite `test_armor_meshes.gd` las montaba a mano. En el juego, en
## cambio, el maniqui `m0_mannequin.glb` seguia enseñando SU armadura modelada
## (peto de placas, hombreras, faldon y botas dentro de `M0_Body`): daba igual ir
## desnudo o con un jubon. Este script es el que consume el catalogo.
##
## COMO SE MONTA (el mismo contrato que `WeaponVisual`)
## ---------------------------------------------------
## Cada GLB de armadura es una pieza con su `armature` de 20 huesos. El truco de
## `docs/m1-armaduras-propias.md` §4: se saca el `MeshInstance3D` de su `M0_Rig`
## y se cuelga del `Skeleton3D` del maniqui con `skeleton = get_path_to(skel)`.
## Los huesos se llaman igual y los binds coinciden con los rests (deriva
## <= 2 mm), asi que la pieza cae en su sitio y sigue el clip de combate.
##
##   1. CUERPO: se oculta `M0_Body` del `.glb` (es el que trae la armadura
##      modelada) y se monta `body_<complexion>.glb` — desnudo y con calzon—, que
##      es la base sobre la que se apilan las cinco capas. Complexion: `medio`
##      por defecto; `delgado` / `robusto` por raza o a mano.
##   2. SLOT: por cada slot (`head`, `body`, `legs`, `feet`, `shirt`) se busca la
##      pieza equipada en `Fighter.armor_by_slot`, se resuelve su `tier` visual
##      (`armour_class` + nivel 0-100) y se instancia la malla de
##      `armor_meshes.json` de ese slot y tier dentro de un nodo
##      `ArmorSlot_<slot>` colgado del esqueleto.
##   3. CAPAS: la camisa acolchada es 1,5 cm mas profunda que el peto y se
##      atraviesa debajo; con algo en `body` (peto, chaleco, poncho) el slot
##      `shirt` usa la camisa de tela de la faccion, que si cabe.
##   4. SIN ARMADURA en un slot no se añade NADA: solo se ve el cuerpo base.
##   5. AMPUTACION: las piezas cuyos huesos caen **enteros** dentro del miembro
##      amputado desaparecen (`left_leg` -> botas y grebas); las mixtas (un peto
##      con hombreras, un pantalon con `hips`) se quedan y el skin colapsa solo la
##      parte cortada porque `LimbVisual` escala el hueso padre a ~0. Una
##      protesis vuelve a enseñar la pieza, igual que `WeaponVisual`.
##   6. `refresh(fighter)` es el UNICO punto a llamar por frame: compara una
##      clave (cuerpo + id por slot + miembros amputados) y solo reconstruye el
##      slot que cambio. Equipar otra armadura desde el inventario deja UN nodo
##      por slot, nunca dos.
##   7. `detach()` devuelve el maniqui a su aspecto base (quita todo y vuelve a
##      enseñar `M0_Body`).
##
## MAPEO SLOT -> HUESOS (lo dice `bones_used` de cada pieza del catalogo)
## ---------------------------------------------------------------------
##   head  -> `head` (la capucha baja a `chest`: esclavina)
##   body  -> `spine` + `chest` (+ `shoulder.L/R` en petos y placas soldadas)
##   shirt -> `spine` + `chest` + `upperarm.L/R` (manga)
##   legs  -> `hips` + `thigh.L/R` + `shin.L/R`
##   feet  -> `shin.L/R` + `foot.L/R` (la caña de la bota sube al tobillo)
##
## LIMITES: ropa de talla unica (contacto fino no medido, ver
## `docs/m1-armaduras-propias.md` §9), sin tela ni morphs, segmentos rigidos
## (un hueso por trozo), el poncho/ruana se pesa al `chest` y el brazo lo puede
## atravesar, y el cuerpo cambia de malla pero **no** de altura (1.784 m en las
## tres complexiones). Detalle en `docs/m1-armadura-visible.md`.

const MESHES_JSON := "res://data/armor_meshes.json"
const ARMOR_DIR := "res://assets/models/armor/"

## Slots del catalogo, de dentro hacia fuera (el orden no cambia el resultado:
## cada pieza trae su propio desfase y las capas no se pisan).
const SLOTS := ["shirt", "legs", "feet", "body", "head"]
const TIERS := 3

## Cuerpo base: `M0_Body` del `.glb` trae la armadura modelada y se oculta; estas
## son las mallas propias que se montan encima del esqueleto.
const BUILTIN_BODY := "M0_Body"
const BODY_FILES := {
	"delgado": "body_delgado.glb",
	"medio": "body_medio.glb",
	"robusto": "body_robusto.glb",
}
const COMPLEXIONS := ["delgado", "medio", "robusto"]
const DEFAULT_COMPLEXION := "medio"

## Raza -> complexion. DISEÑO (no medido): los shek son anchos y las colmenas
## delgadas; el resto va con el cuerpo medio. Se puede forzar por `attach`.
const RACE_COMPLEXION := {
	"shek": "robusto",
	"hive": "delgado",
	"hive_prince_south_hive": "delgado",
	"hive_queen": "robusto",
	"hive_soldier_drone": "delgado",
	"hive_soldier_drone_south_hive": "delgado",
	"hive_tall_head": "delgado",
	"hive_worker_drone": "delgado",
	"hive_worker_drone_south_hive": "delgado",
	"deadhive": "delgado",
	"deadhive_soldier": "delgado",
	"deadhive_worker": "delgado",
	"skeleton": "delgado",
	"skeleton_log_head_mkii": "delgado",
	"skeleton_mkii_screamer": "delgado",
	"skeleton_no_head_mkii": "delgado",
	"skeleton_p4mkii": "delgado",
}

## Clase de armadura (`armors.json.armour_class`) -> tier visual. Es la regla
## principal: chatarra/cuero (0), placas (1), soldado pesado (2).
const CLASS_TIER := {"cloth": 0, "light": 0, "medium": 1, "heavy": 2}
## Respaldo por material cuando la pieza no trae clase.
const MATERIAL_TIER := {"cloth": 0, "leather": 0, "chain": 1, "plate": 2}
## El nivel 0-100 (`armor_grades.json`) afina el tier: una pieza de grado bajo se
## ve como chatarra aunque su clase sea media, y una obra maestra sube de tier.
const LEVEL_UP := 85
const LEVEL_DOWN := 15
## No hay malla de pies de tela barata: una bota de cuero (light) se lee como
## bota, no como sandalia. Solo la tela de verdad (`wooden_sandals`) baja a 0.
const FEET_MIN_TIER := 1

## Mapa parte amputable -> huesos que gobierna `LimbVisual` (el hueso padre y su
## cadena). Una pieza que solo pesa estos huesos desaparece al amputar.
const LIMB_CHAIN := {
	"left_arm": ["upperarm.L", "forearm.L", "hand.L"],
	"right_arm": ["upperarm.R", "forearm.R", "hand.R"],
	"left_leg": ["thigh.L", "shin.L", "foot.L"],
	"right_leg": ["thigh.R", "shin.R", "foot.R"],
}

## Nombre de los nodos que crea este visual (los tests y la arena los buscan).
const SLOT_NODE := "ArmorSlot_"
const BODY_NODE := "Body_"

## JSON cacheado (una vez por proceso).
static var _doc: Dictionary = {}
static var _by_slot: Dictionary = {}
static var _records: Dictionary = {}
static var _scene_cache: Dictionary = {}
## Cache corta de `mesh_id_for_slot` (clave: slot|clase|material|nivel|faccion).
static var _resolve_cache: Dictionary = {}

## Luchador al que se sigue (`Fighter`).
var fighter = null
## Raiz del modelo instanciado (el `.glb` completo).
var model_root: Node3D = null
## Esqueleto del maniqui (el de 20 huesos).
var skeleton: Skeleton3D = null
## Complexion montada (`delgado` / `medio` / `robusto`).
var complexion := DEFAULT_COMPLEXION
## `MeshInstance3D` del cuerpo base montado.
var body_node: MeshInstance3D = null
## `slot -> {"holder": Node3D, "mesh": MeshInstance3D, "id": String}`.
var slots: Dictionary = {}
## Mallas de armadura instanciadas desde `attach` (test de no duplicar).
var built := 0
## Cuerpos instanciados desde `attach`.
var built_bodies := 0
## Nodos del `.glb` que este visual oculto: [{node, visible}].
var _builtin: Array = []
## True si la complexion la fijo `attach` (no la manda la raza del luchador).
var _complexion_locked := false
## Clave de lo montado (cuerpo | id por slot | amputaciones): corta el `refresh`.
var _key := ""
var _mounted := false


# --- Catalogo (estatico) ------------------------------------------------------

## JSON completo (`armor_meshes.json`), cacheado.
static func doc() -> Dictionary:
	if _doc.is_empty():
		var f := FileAccess.open(MESHES_JSON, FileAccess.READ)
		if f == null:
			push_error("ArmorVisual: no se puede abrir " + MESHES_JSON)
			return {}
		var parsed = JSON.parse_string(f.get_as_text())
		_doc = parsed if parsed is Dictionary else {}
	return _doc


## Todas las piezas del catalogo (37: 13 de armadura, 6 camisas, 6 pantalones,
## 12 de torso).
static func pieces() -> Array:
	var out: Array = doc().get("pieces", [])
	return out.duplicate() if out is Array else []


## `id -> pieza` del catalogo.
static func records() -> Dictionary:
	if _records.is_empty():
		for p in pieces():
			if p is Dictionary:
				_records[String(p.get("id", ""))] = p
	return _records


## Pieza del catalogo (`{}` si el id no existe).
static func piece(mesh_id: String) -> Dictionary:
	return records().get(mesh_id, {})


## Piezas de un slot (`[]` si el slot no existe).
static func pieces_for(slot: String) -> Array:
	if _by_slot.is_empty():
		for s in SLOTS:
			_by_slot[s] = []
		for p in pieces():
			if p is Dictionary:
				var s := String(p.get("slot", ""))
				if _by_slot.has(s):
					(_by_slot[s] as Array).append(p)
	return _by_slot.get(slot, [])


## Cuerpos del catalogo (`meta` no los lista; se leen de `bodies`).
static func bodies() -> Array:
	var out: Array = doc().get("bodies", [])
	return out.duplicate() if out is Array else []


## Conjuntos completos de `meta.sets` (4: harapiento, aduanero, penitente,
## llanero) — los usa la doc y el test de "conjunto completo".
static func sets() -> Array:
	var out: Array = doc().get("meta", {}).get("sets", [])
	return out.duplicate() if out is Array else []


## Nivel 0-100 de una pieza (`-1` si el registro no trae calidad).
static func level_of(p_piece: Dictionary) -> int:
	if p_piece.has("level"):
		return int(p_piece.get("level", 0))
	if p_piece.has("quality"):
		return int(round(float(p_piece.get("quality", 1.0)) * 100.0))
	return -1


## True si la pieza es de tela: no tiene malla de armadura propia y se resuelve
## con la ropa base de la faccion.
static func is_cloth(p_piece: Dictionary) -> bool:
	return String(p_piece.get("material_type", "")) == "cloth" \
			or String(p_piece.get("armour_class", "")) == "cloth"


## Tier visual (0 chatarra / 1 placas / 2 soldado) de una pieza de
## `armors.json` o de una instancia de `Equipment.armor_instance`.
##
## Regla: `armour_class` (cloth/light -> 0, medium -> 1, heavy -> 2); si falta,
## `material_type`. Despues el nivel 0-100 mueve un tier: >= 85 sube y <= 15 baja
## (una pieza de grado bajo se ve como chatarra aunque su clase sea media).
static func tier_for(p_piece: Dictionary) -> int:
	if p_piece.is_empty():
		return 0
	var cls := String(p_piece.get("armour_class", ""))
	var t := -1
	if CLASS_TIER.has(cls):
		t = int(CLASS_TIER[cls])
	if t < 0:
		t = int(MATERIAL_TIER.get(String(p_piece.get("material_type", "")), 0))
	var level := level_of(p_piece)
	if level >= 0:
		if level >= LEVEL_UP:
			t += 1
		elif level <= LEVEL_DOWN:
			t -= 1
	t = clampi(t, 0, TIERS - 1)
	if not is_cloth(p_piece) and t < FEET_MIN_TIER and _is_feet(p_piece):
		t = FEET_MIN_TIER
	return t


static func _is_feet(p_piece: Dictionary) -> bool:
	return String(p_piece.get("slot", "")) == "feet"


## Mallas de armadura (kind `armor`) de un slot, ordenadas por tier y id.
static func armor_meshes(slot: String) -> Array:
	var out: Array = []
	for p in pieces_for(slot):
		if String(p.get("kind", "")) == "armor":
			out.append(p)
	out.sort_custom(func(a, b):
		if int(a.get("tier", 0)) != int(b.get("tier", 0)):
			return int(a.get("tier", 0)) < int(b.get("tier", 0))
		return String(a.get("id", "")) < String(b.get("id", "")))
	return out


## Malla (id del catalogo) que le toca a una pieza equipada de `slot`.
##
## `faction` solo se usa para la ropa base de tela (poncho/ruana/camisa/
## pantalon): se prefiere la paleta de su faccion. Sin ropa base para el slot, se
## cae a la armadura de ese tier; sin ese tier, a la armadura mas cercana.
##
## `under_body_armor` = hay una capa en el slot `body` (peto, chaleco, poncho).
## La camisa acolchada mide 1,5 cm mas por delante y por detras que el peto
## (AABB del catalogo) y **se atraviesa** debajo de una armadura de torso: en ese
## caso se lleva la camisa de tela de la faccion, que si cabe (2-5 mm de holgura).
static func mesh_id_for_slot(slot: String, p_piece: Dictionary,
		faction := "", under_body_armor := false) -> String:
	if p_piece.is_empty() or not SLOTS.has(slot):
		return ""
	var ckey := "%s|%s|%s|%s|%d|%s|%d" % [slot,
			String(p_piece.get("armour_class", "")),
			String(p_piece.get("material_type", "")), String(p_piece.get("slot", "")),
			level_of(p_piece), faction, 1 if under_body_armor else 0]
	if _resolve_cache.has(ckey):
		return String(_resolve_cache[ckey])
	var out := _resolve_uncached(slot, p_piece, faction, under_body_armor)
	_resolve_cache[ckey] = out
	return out


static func _resolve_uncached(slot: String, p_piece: Dictionary,
		faction: String, under_body_armor: bool) -> String:
	var want_tier := tier_for(p_piece)
	if is_cloth(p_piece) or (slot == "shirt" and under_body_armor):
		var cloth := _cloth_candidates(slot)
		if not cloth.is_empty():
			return String(_prefer_faction(cloth, faction).get("id", ""))
	for p in armor_meshes(slot):
		if int(p.get("tier", 0)) == want_tier:
			return String(p.get("id", ""))
	# sin malla de ese tier: la mas cercana (menor distancia, luego la baja)
	var best: Dictionary = {}
	var best_d := 99
	for p in armor_meshes(slot):
		var d: int = absi(int(p.get("tier", 0)) - want_tier)
		if d < best_d:
			best_d = d
			best = p
	return String(best.get("id", ""))


## Ropa base (kind `cloth`) de un slot, ordenada por faccion e id.
static func _cloth_candidates(slot: String) -> Array:
	var out: Array = []
	for p in pieces_for(slot):
		if String(p.get("kind", "")) == "cloth":
			out.append(p)
	out.sort_custom(func(a, b):
		return String(a.get("id", "")) < String(b.get("id", "")))
	return out


## Pieza de ropa base de la faccion pedida (o la primera en orden alfabetico).
static func _prefer_faction(cands: Array, faction: String) -> Dictionary:
	if faction != "":
		for p in cands:
			if String(p.get("faction_palette", "")) == faction:
				return p
	return cands[0] if not cands.is_empty() else {}


## Fichero GLB de una malla del catalogo ("" si no existe).
static func file_for(mesh_id: String) -> String:
	return String(piece(mesh_id).get("file", ""))


## `PackedScene` de una malla, cacheada (`null` si no existe).
static func scene_for(mesh_id: String) -> PackedScene:
	var file := file_for(mesh_id)
	if file == "":
		return null
	if _scene_cache.has(file):
		return _scene_cache[file]
	var packed := load(ARMOR_DIR + file) as PackedScene
	_scene_cache[file] = packed
	if packed == null:
		push_warning("ArmorVisual: no carga " + ARMOR_DIR + file)
	return packed


## `PackedScene` del cuerpo de una complexion (`null` si no existe).
static func body_scene(complexion_id: String) -> PackedScene:
	var file := String(BODY_FILES.get(complexion_id, ""))
	if file == "":
		return null
	if _scene_cache.has(file):
		return _scene_cache[file]
	var packed := load(ARMOR_DIR + file) as PackedScene
	_scene_cache[file] = packed
	if packed == null:
		push_warning("ArmorVisual: no carga " + ARMOR_DIR + file)
	return packed


## Complexion de un luchador: `fighter.complexion` si la trae, si no por raza
## (`RACE_COMPLEXION`), y `medio` por defecto.
static func complexion_for(p_fighter) -> String:
	if p_fighter == null:
		return DEFAULT_COMPLEXION
	var forced = p_fighter.get("complexion") if p_fighter.has_method("get") else null
	if forced is String and COMPLEXIONS.has(String(forced)):
		return String(forced)
	var race := ""
	if p_fighter.has_method("get"):
		var raw = p_fighter.get("race_id")
		if raw is String:
			race = String(raw)
	return String(RACE_COMPLEXION.get(race, DEFAULT_COMPLEXION))


## True si la pieza se apoya SOLO en huesos de un miembro amputado (sin
## protesis): entonces no se ve. Una pieza mixta (peto con hombreras, pantalon
## con `hips`) se queda y el skin colapsa la parte cortada.
static func piece_on_severed_limb(p_piece: Dictionary, p_fighter) -> bool:
	if p_fighter == null or not p_fighter.has_method("is_severed"):
		return false
	var bones: Array = p_piece.get("bones_used", [])
	if bones.is_empty():
		return false
	for part in LIMB_CHAIN:
		if not bool(p_fighter.is_severed(part)):
			continue
		if p_fighter.has_method("has_prosthetic") and bool(p_fighter.has_prosthetic(part)):
			continue
		var all := true
		for b in bones:
			if not (LIMB_CHAIN[part] as Array).has(String(b)):
				all = false
				break
		if all:
			return true
	return false


# --- Montaje -----------------------------------------------------------------

## Monta el visual sobre el modelo de un luchador. `skel_path` es la ruta del
## `Skeleton3D` dentro de `model_root` (vacia = se busca). `complexion` vacia =
## la del luchador. Devuelve `false` si no hay esqueleto.
func attach(p_fighter, p_model_root: Node3D, skel_path := "",
		complexion_id := "") -> bool:
	detach()
	fighter = p_fighter
	model_root = p_model_root
	skeleton = _resolve_skeleton(model_root, skel_path)
	if skeleton == null:
		push_warning("ArmorVisual: el modelo no trae Skeleton3D")
		return false
	_hide_builtin_body()
	if COMPLEXIONS.has(complexion_id):
		complexion = complexion_id
		_complexion_locked = true
	else:
		complexion = complexion_for(fighter)
		_complexion_locked = false
	_build_body()
	_mounted = false
	_key = ""
	refresh()
	return true


## Revisa la armadura equipada, la complexion y las amputaciones. Reconstruye
## SOLO el slot que cambio (`true` cuando toco el arbol). Es lo que se llama
## cada frame; con todo igual sale sin coste.
func refresh(p_fighter = null) -> bool:
	if p_fighter != null:
		fighter = p_fighter
	if fighter == null or not is_instance_valid(skeleton):
		return false
	var want_body := complexion if _complexion_locked else complexion_for(fighter)
	var want := wanted_meshes()
	var key := _mount_key(want_body, want)
	if _mounted and key == _key:
		return false
	_key = key
	_mounted = true
	var changed := false
	if want_body != complexion and COMPLEXIONS.has(want_body):
		complexion = want_body
		_build_body()
		changed = true
	for slot in SLOTS:
		var want_id := String(want.get(slot, ""))
		var cur: Dictionary = slots.get(slot, {})
		if String(cur.get("id", "")) == want_id and is_instance_valid(cur.get("holder")):
			var holder: Node3D = cur.get("holder")
			var vis := not piece_on_severed_limb(piece(want_id), fighter)
			if holder.visible != vis:
				holder.visible = vis
				changed = true
			continue
		_free_slot(slot)
		if want_id != "":
			_build_slot(slot, want_id)
			changed = true
		elif not cur.is_empty():
			changed = true
	return changed


## Quita todo y devuelve el maniqui a su aspecto base (vuelve a enseñar
## `M0_Body`).
func detach() -> void:
	for slot in slots.keys():
		_free_slot(String(slot))
	slots.clear()
	_free_body()
	_restore_builtin_body()
	skeleton = null
	model_root = null
	fighter = null
	complexion = DEFAULT_COMPLEXION
	_complexion_locked = false
	_mounted = false
	_key = ""


## Piezas montadas: `slot -> id del catalogo` (los slots vacios no aparecen).
func equipped_mesh_ids() -> Dictionary:
	var out := {}
	for slot in slots:
		var rec: Dictionary = slots[slot]
		if is_instance_valid(rec.get("mesh")):
			out[String(slot)] = String(rec.get("id", ""))
	return out


## Nodo `ArmorSlot_<slot>` (`null` si el slot esta vacio).
func slot_node(slot: String) -> Node3D:
	var rec: Dictionary = slots.get(slot, {})
	return rec.get("holder") if is_instance_valid(rec.get("holder")) else null


## `MeshInstance3D` de la pieza de un slot (`null` si esta vacio).
func slot_mesh(slot: String) -> MeshInstance3D:
	var rec: Dictionary = slots.get(slot, {})
	return rec.get("mesh") if is_instance_valid(rec.get("mesh")) else null


## Cuantas mallas de armadura hay montadas (sin contar el cuerpo).
func piece_count() -> int:
	var n := 0
	for slot in slots:
		if is_instance_valid((slots[slot] as Dictionary).get("mesh")):
			n += 1
	return n


## True si el cuerpo base esta montado (y `M0_Body` oculto).
func has_body() -> bool:
	return is_instance_valid(body_node)


# --- Interno -----------------------------------------------------------------

## Mallas que tocan AHORA: `slot -> id` (los slots vacios no aparecen).
##
## El torso se resuelve primero porque la camisa depende de el: debajo de una
## armadura de torso se lleva la camisa de tela (la acolchada se atraviesa).
func wanted_meshes() -> Dictionary:
	var out := {}
	var faction := _faction()
	var body_piece := _equipped_piece("body")
	var body_id := ""
	if not body_piece.is_empty():
		body_id = mesh_id_for_slot("body", body_piece, faction)
	if body_id != "":
		out["body"] = body_id
	for slot in SLOTS:
		if slot == "body":
			continue
		var p_piece := _equipped_piece(slot)
		if p_piece.is_empty():
			continue
		var mesh_id := mesh_id_for_slot(slot, p_piece, faction, body_id != "")
		if mesh_id != "":
			out[slot] = mesh_id
	return out


func _mount_key(want_body: String, want: Dictionary) -> String:
	var bits := PackedStringArray([want_body])
	for slot in SLOTS:
		bits.append(String(want.get(slot, "")))
	for part in LIMB_CHAIN:
		var hid := 0
		if fighter != null and fighter.has_method("is_severed"):
			if bool(fighter.is_severed(part)) and not (fighter.has_method("has_prosthetic") \
					and bool(fighter.has_prosthetic(part))):
				hid = 1
		bits.append(str(hid))
	return "|".join(bits)


func _equipped_piece(slot: String) -> Dictionary:
	if fighter == null or not fighter.has_method("get"):
		return {}
	var bag = fighter.get("armor_by_slot")
	if not (bag is Dictionary):
		return {}
	var p = (bag as Dictionary).get(slot, {})
	return p if p is Dictionary else {}


func _faction() -> String:
	if fighter == null or not fighter.has_method("get"):
		return ""
	var f = fighter.get("faction_id")
	return String(f) if f is String else ""


## Oculta `M0_Body` del `.glb` (trae la armadura modelada). Guarda la visibilidad
## previa para restaurarla en `detach`.
func _hide_builtin_body() -> void:
	_builtin.clear()
	if model_root == null:
		return
	for n in _find_all(model_root, BUILTIN_BODY):
		_builtin.append({"node": n, "visible": n.visible})
		n.visible = false


func _restore_builtin_body() -> void:
	for entry in _builtin:
		var n = entry.get("node")
		if is_instance_valid(n):
			n.visible = bool(entry.get("visible", true))
	_builtin.clear()


## Monta (o remonta) el cuerpo base de la complexion actual.
func _build_body() -> void:
	_free_body()
	if not COMPLEXIONS.has(complexion):
		complexion = DEFAULT_COMPLEXION
	var packed := body_scene(complexion)
	if packed == null:
		return
	var mesh := _extract_mesh(packed)
	if mesh == null:
		return
	mesh.owner = null
	mesh.name = BODY_NODE + complexion
	skeleton.add_child(mesh)
	mesh.transform = Transform3D.IDENTITY
	mesh.skeleton = mesh.get_path_to(skeleton)
	body_node = mesh
	built_bodies += 1


func _free_body() -> void:
	if is_instance_valid(body_node):
		_drop(body_node)
	body_node = null


## Monta la malla `mesh_id` en su slot (una sola, sin duplicar).
func _build_slot(slot: String, mesh_id: String) -> void:
	var packed := scene_for(mesh_id)
	if packed == null:
		return
	var mesh := _extract_mesh(packed)
	if mesh == null:
		return
	var holder := Node3D.new()
	holder.name = SLOT_NODE + slot
	skeleton.add_child(holder)
	mesh.owner = null
	holder.add_child(mesh)
	mesh.transform = Transform3D.IDENTITY
	mesh.skeleton = mesh.get_path_to(skeleton)
	holder.visible = not piece_on_severed_limb(piece(mesh_id), fighter)
	slots[slot] = {"holder": holder, "mesh": mesh, "id": mesh_id}
	built += 1


func _free_slot(slot: String) -> void:
	var rec: Dictionary = slots.get(slot, {})
	if rec.is_empty():
		return
	if is_instance_valid(rec.get("holder")):
		_drop(rec.get("holder"))
	slots.erase(slot)


## Instancia un GLB de pieza/cuerpo y devuelve su `MeshInstance3D` YA sacado de
## su arbol (el `M0_Rig` de la pieza se libera).
func _extract_mesh(packed: PackedScene) -> MeshInstance3D:
	var inst: Node = packed.instantiate()
	var mesh := _find_mesh(inst)
	if mesh == null:
		inst.free()
		return null
	# el importador deja el nodo con `owner` de su escena: se limpia para poder
	# colgarlo del esqueleto del maniqui sin avisos de "owner inconsistente"
	mesh.owner = null
	var parent := mesh.get_parent()
	if parent != null:
		parent.remove_child(mesh)
	inst.free()
	return mesh


## Saca el nodo del arbol en el acto (para que no convivan dos piezas ni un
## frame) y lo libera al final del frame.
func _drop(node: Node) -> void:
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.queue_free()


func _resolve_skeleton(root: Node3D, skel_path: String) -> Skeleton3D:
	if root == null:
		return null
	if skel_path != "":
		var node := root.get_node_or_null(skel_path)
		if node is Skeleton3D:
			return node
	return _find_skeleton(root)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var hit := _find_skeleton(c)
		if hit != null:
			return hit
	return null


func _find_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node
	for c in node.get_children():
		var hit := _find_mesh(c)
		if hit != null:
			return hit
	return null


func _find_all(node: Node, nm: String) -> Array:
	var out: Array = []
	if String(node.name) == nm:
		out.append(node)
	for c in node.get_children():
		out.append_array(_find_all(c, nm))
	return out
