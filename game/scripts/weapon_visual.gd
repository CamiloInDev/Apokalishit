class_name WeaponVisual
extends RefCounted
## ARMA VISIBLE (carril CA): pone en la mano del maniqui la malla del arma que
## lleva el `Fighter` y quita de en medio la katana integrada del `.glb`.
##
## QUE PROBLEMA ARREGLA
## --------------------
## `m0_mannequin.glb` trae SIEMPRE una katana colgada de `hand.R`
## (`M0_Katana`, hija del `BoneAttachment3D` `hand_R`): daba igual ir desarmado,
## con un palo o con una maza, en la mano salia la katana. Las 7 mallas propias
## (`game/assets/models/weapons/weapon_<id>.glb`, carril BY) ya existen y
## `game/data/weapon_meshes.json` dice cual le toca a cada tipo jugable; este
## script es el que las consume.
##
## QUE HACE
## --------
##   1. resuelve la malla del arma EQUIPADA (`Fighter.weapon`, tambien cuando es
##      una INSTANCIA `tipo@fabricante/modelo`) con la tabla `assignments`;
##   2. la instancia en un `BoneAttachment3D` propio sobre `hand.R` y le aplica
##      `grip_offset` (punto de agarre) y `grip_rotation_deg` (orientacion);
##   3. oculta la katana integrada del modelo mientras el visual esta montado
##      (si no, se verian dos armas) y la restaura al soltarlo (`detach`);
##   4. sin arma (`fists`/`fists_robo`, categoria `unarmed` o `weapon` vacio)
##      deja la mano VACIA: puños, ningun nodo de arma;
##   5. si `right_arm` esta amputado el arma se SUELTA (no se ve) y vuelve al
##      instalar la protesis: el arma la sostiene la mano, no el munon;
##   6. `refresh(fighter)` es el UNICO punto que hay que llamar por frame: si el
##      arma y el estado del brazo no cambiaron, sale sin tocar el arbol
##      (comparacion de una clave), asi que un cambio de arma (equipar desde el
##      inventario) reconstruye sin duplicar nodos.
##
## EMPUNADURA (la cuenta, medida sobre el rig real)
## ------------------------------------------------
## La convencion del arma (BL/BY) es: origen en la culata, `+Y` a la punta, `+Z`
## al filo, metros. `grip_offset` es el punto de agarre en ese espacio y
## `grip_rotation_deg` la orientacion del arma en el espacio del MODELO (la
## misma convencion con la que se modelo la katana del maniqui: `-140` deja la
## hoja colgando abajo/adelante en reposo). El arma cuelga de `hand.R`, que en
## este rig esta girado 180 grados respecto al modelo, asi que el giro que se
## guarda en el `BoneAttachment3D` es `rest^-1 * R_json`; aplicarlo tal cual
## (`-140` en el espacio del hueso) dejaria la hoja apuntando al cielo.
##
## La mano se agarra 7 cm por debajo de la muneca (centro de la palma) y 2 cm
## hacia fuera, que es donde `blender/make_m0_mannequin.py` puso el mango de la
## katana; con eso la malla nueva cae sobre la vieja al milimetro (ver
## `docs/m1-arma-visible.md`).
##
## LIMITES: no hay funda ni animacion de desenvainar (el arma aparece en la
## mano), no se reorienta el clip de ataque al arma (todos los clips son de
## katana) y la navaja se muestra abierta (su pivote `hoja` existe pero no hay
## clip de apertura).

const MESHES_JSON := "res://data/weapon_meshes.json"
const WEAPON_DIR := "res://assets/models/weapons/"
## Hueso que empuna. El rig M0 solo tiene mano derecha con dedos.
const BONE := "hand.R"
## Nodo del arma INTEGRADA en el `.glb` del maniqui (se oculta siempre).
const BUILTIN := "M0_Katana"
## Nombre del `BoneAttachment3D` que crea este script (distinto del `hand_R` del
## `.glb`, que es el que lleva la katana integrada).
const ATTACHMENT_NAME := "WeaponGrip"
## Punto de agarre en la mano: a lo largo del hueso (muneca -> palma) y
## lateral. Medidos del mango de la katana del maniqui (mano en (-0.24, 0.88)
## del espacio del modelo con la muneca en (-0.22, 0.95)).
const GRIP_ALONG_M := 0.07
const GRIP_LATERAL_M := -0.02

## JSON cacheado (se lee una vez por proceso).
static var _doc: Dictionary = {}
static var _records: Dictionary = {}
static var _scenes: Dictionary = {}

## Luchador al que se sigue (`Fighter`).
var fighter = null
## Raiz del modelo instanciado (el `.glb` completo).
var model_root: Node3D = null
## Esqueleto del maniqui.
var skeleton: Skeleton3D = null
## Anclaje al hueso `hand.R` (nuestro, no el del `.glb`).
var attachment: BoneAttachment3D = null
## Nodo que lleva la transformada de empunadura (padre de la malla).
var holder: Node3D = null
## Malla instanciada (`weapon_<id>`) o `null` con los puños.
var weapon_node: Node3D = null
## Id de malla montada ("katana", "mazo"...); "" = puños.
var current_id := ""
## True si el arma se VE en la mano (arma equipada y brazo util).
var has_weapon := false
## Cuantas mallas se han instanciado desde `attach` (test de no duplicar).
var built := 0
## Nodos del `.glb` que este visual oculto: [{node, visible}].
var _builtin: Array = []
## Transformada de reposo del hueso en el espacio del esqueleto.
var _rest := Transform3D.IDENTITY
## Clave de lo montado (`weapon_id|malla|brazo`): corta el `refresh` barato.
var _mount_key := ""
var _mounted := false


# --- Tabla de mallas (estatica) ----------------------------------------------

## JSON completo (`weapon_meshes.json`), cacheado.
static func doc() -> Dictionary:
	if _doc.is_empty():
		var f := FileAccess.open(MESHES_JSON, FileAccess.READ)
		if f == null:
			push_error("WeaponVisual: no se puede abrir " + MESHES_JSON)
			return {}
		var parsed = JSON.parse_string(f.get_as_text())
		_doc = parsed if parsed is Dictionary else {}
	return _doc


## `id de malla -> registro` del JSON.
static func records() -> Dictionary:
	if _records.is_empty():
		for rec in doc().get("weapons", []):
			if rec is Dictionary:
				_records[String(rec.get("id", ""))] = rec
	return _records


## Registro de una malla (`{}` si el id no existe).
static func record(mesh_id: String) -> Dictionary:
	return records().get(mesh_id, {})


## `tipo jugable (weapons.json) -> id de malla`.
static func assignments() -> Dictionary:
	return doc().get("assignments", {})


## Tipos sin malla (cuerpo a cuerpo).
static func no_mesh() -> Array:
	return doc().get("meta", {}).get("no_mesh", [])


## Malla de reserva para un tipo sin asignacion propia.
static func default_mesh() -> String:
	return String(doc().get("meta", {}).get("default_mesh", "katana"))


## Id de malla que le toca a un `Fighter`, o "" si va con los puños.
##
## El tipo sale de `weapon["id"]` (el registro de `weapons.json` viaja dentro de
## la instancia `Equipment.instance`, que es una copia del base). Con un id de
## instancia roto se cae al `tipo@...` del `weapon_id`. Orden de resolucion:
## asignacion del tipo -> id que YA es una malla (`cuchillo`, `navaja`: no tienen
## tipo de catalogo pero si malla) -> malla de reserva.
static func mesh_id_for(p_fighter) -> String:
	if p_fighter == null:
		return ""
	var w: Dictionary = p_fighter.weapon
	if w.is_empty():
		return ""
	var type_id := String(w.get("id", ""))
	if type_id == "":
		type_id = type_from_weapon_id(String(p_fighter.weapon_id))
	if type_id == "":
		return ""
	if String(w.get("category", "")) == "unarmed" or no_mesh().has(type_id):
		return ""
	var table := assignments()
	if table.has(type_id):
		return String(table[type_id])
	if records().has(type_id):
		return type_id
	return default_mesh()


## Tipo de arma de un id de catalogo o de instancia (`katana@ancient/x`).
static func type_from_weapon_id(weapon_id: String) -> String:
	if weapon_id == "":
		return ""
	var cut := weapon_id.find("@")
	if cut > 0:
		return weapon_id.substr(0, cut)
	return weapon_id


## `PackedScene` de una malla, cacheada (`null` si no existe).
static func scene_for(mesh_id: String) -> PackedScene:
	if mesh_id == "":
		return null
	if _scenes.has(mesh_id):
		return _scenes[mesh_id]
	var rec := record(mesh_id)
	if rec.is_empty():
		_scenes[mesh_id] = null
		return null
	var packed := load(WEAPON_DIR + String(rec.get("file", ""))) as PackedScene
	_scenes[mesh_id] = packed
	if packed == null:
		push_warning("WeaponVisual: no carga " + WEAPON_DIR + String(rec.get("file", "")))
	return packed


## True si la mano que empuna puede sostener el arma: brazo entero o protesis
## instalada. Regla del motor: una parte amputada no existe; la protesis la
## sustituye (ver `docs/m1-protesis.md`).
static func arm_usable(p_fighter) -> bool:
	if p_fighter == null:
		return false
	if not p_fighter.is_severed("right_arm"):
		return true
	return p_fighter.has_prosthetic("right_arm")


# --- Montaje -----------------------------------------------------------------

## Monta el visual sobre el modelo de un luchador. `skel_path` es la ruta del
## `Skeleton3D` dentro de `model_root` (la misma que usa la arena); vacia = se
## busca. Devuelve `false` si no hay esqueleto, hueso `hand.R` o anclaje.
func attach(p_fighter, p_model_root: Node3D, skel_path := "") -> bool:
	detach()
	fighter = p_fighter
	model_root = p_model_root
	skeleton = _resolve_skeleton(model_root, skel_path)
	if skeleton == null:
		push_warning("WeaponVisual: el modelo no trae Skeleton3D")
		return false
	var bone := skeleton.find_bone(BONE)
	if bone < 0:
		push_warning("WeaponVisual: el rig no tiene el hueso " + BONE)
		return false
	_rest = skeleton.get_bone_global_rest(bone)
	_hide_builtin()
	attachment = BoneAttachment3D.new()
	attachment.name = ATTACHMENT_NAME
	attachment.bone_name = BONE
	skeleton.add_child(attachment)
	holder = Node3D.new()
	holder.name = "WeaponHolder"
	attachment.add_child(holder)
	_mounted = false
	_mount_key = ""
	refresh()
	return true


## Revisa el arma equipada y el estado del brazo. Reconstruye SOLO si cambio
## algo (`true` cuando reconstruyo). Es lo que se llama cada frame.
func refresh(p_fighter = null) -> bool:
	if p_fighter != null:
		fighter = p_fighter
	if fighter == null or not is_instance_valid(attachment) or holder == null:
		return false
	var want := mesh_id_for(fighter)
	var usable := arm_usable(fighter)
	var key := "%s|%s|%d" % [String(fighter.weapon_id), want, 1 if usable else 0]
	if _mounted and key == _mount_key:
		return false
	_mount_key = key
	_mounted = true
	_apply(want, usable)
	return true


## Suelta el arma y restaura la katana integrada del `.glb`.
func detach() -> void:
	_free_weapon()
	if is_instance_valid(holder):
		_drop(holder)
	holder = null
	if is_instance_valid(attachment):
		_drop(attachment)
	attachment = null
	_restore_builtin()
	skeleton = null
	model_root = null
	fighter = null
	current_id = ""
	has_weapon = false
	_mounted = false
	_mount_key = ""


## Punta de la hoja en el mundo (ZERO si no hay malla montada). Con el arma
## equipada queda a `total_length_m - grip_offset.y` del punto de agarre.
func blade_tip_world() -> Vector3:
	if not is_instance_valid(weapon_node):
		return Vector3.ZERO
	return weapon_node.global_transform * Vector3(0.0, total_length_m(), 0.0)


## Punto de agarre en el mundo (centro de la palma).
func grip_world() -> Vector3:
	if not is_instance_valid(holder):
		return Vector3.ZERO
	var rec := record(current_id)
	var off: Array = rec.get("grip_offset", [0.0, 0.0, 0.0])
	return holder.global_transform * Vector3(float(off[0]), float(off[1]), float(off[2]))


## Largo total de la malla montada (m).
func total_length_m() -> float:
	return float(record(current_id).get("total_length_m", 0.0))


## Transformada de la empunadura DENTRO del hueso. Publica para tests: el origen
## es la culata y `grip_offset` cae en la palma.
func grip_transform(mesh_id := "") -> Transform3D:
	var rec := record(mesh_id if mesh_id != "" else current_id)
	if rec.is_empty():
		return Transform3D.IDENTITY
	var euler: Array = rec.get("grip_rotation_deg", [0.0, 0.0, 0.0])
	var rot := Basis.from_euler(Vector3(
			deg_to_rad(float(euler[0])), deg_to_rad(float(euler[1])),
			deg_to_rad(float(euler[2]))), EULER_ORDER_XYZ)
	var off: Array = rec.get("grip_offset", [0.0, 0.0, 0.0])
	var grip := Vector3(float(off[0]), float(off[1]), float(off[2]))
	# punto de agarre en el espacio del modelo (reposo del hueso)
	var anchor := _rest.origin + _rest.basis * Vector3(GRIP_LATERAL_M, GRIP_ALONG_M, 0.0)
	# la culata va donde el agarre caiga en el ancla, con la orientacion del JSON
	var origin := anchor - rot * grip
	var inv := _rest.basis.inverse()
	return Transform3D(inv * rot, inv * (origin - _rest.origin))


# --- Interno -----------------------------------------------------------------

## Aplica una malla. Si es la misma que ya esta montada, solo ajusta la
## visibilidad (amputacion / protesis) sin tocar el arbol.
func _apply(want: String, usable: bool) -> void:
	if want == current_id and is_instance_valid(weapon_node):
		weapon_node.visible = usable
		has_weapon = usable
		return
	_free_weapon()
	current_id = want
	has_weapon = false
	holder.transform = grip_transform(want) if want != "" else Transform3D.IDENTITY
	if want == "":
		return
	var scene := scene_for(want)
	if scene == null:
		current_id = ""
		return
	var inst: Node3D = scene.instantiate()
	inst.name = "Weapon_" + want
	holder.add_child(inst)
	weapon_node = inst
	built += 1
	weapon_node.visible = usable
	has_weapon = usable


func _free_weapon() -> void:
	if is_instance_valid(weapon_node):
		_drop(weapon_node)
	weapon_node = null
	has_weapon = false


## Saca el nodo del arbol en el acto (para que no convivan dos armas ni un frame)
## y lo libera al final del frame.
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


## Oculta la katana integrada del `.glb` (y su `BoneAttachment3D` si solo la
## lleva a ella). Guarda la visibilidad previa para restaurarla.
func _hide_builtin() -> void:
	_builtin.clear()
	if model_root == null:
		return
	for n in _find_all(model_root, BUILTIN):
		_builtin.append({"node": n, "visible": n.visible})
		n.visible = false
		var parent: Node = n.get_parent()
		if parent is BoneAttachment3D and _only_hidden(parent):
			_builtin.append({"node": parent, "visible": parent.visible})
			parent.visible = false


## True si todos los hijos del nodo son katana integrada ya oculta.
func _only_hidden(node: Node) -> bool:
	var any := false
	for c in node.get_children():
		if c is Node3D and not bool((c as Node3D).visible):
			any = true
		elif c is MeshInstance3D:
			return false
	return any


func _restore_builtin() -> void:
	for entry in _builtin:
		var n = entry.get("node")
		if is_instance_valid(n):
			n.visible = bool(entry.get("visible", true))
	_builtin.clear()


func _find_all(node: Node, nm: String) -> Array:
	var out: Array = []
	if node.name == nm:
		out.append(node)
	for c in node.get_children():
		out.append_array(_find_all(c, nm))
	return out
