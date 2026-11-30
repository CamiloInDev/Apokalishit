class_name LimbVisual
extends RefCounted
## Desmembramiento VISIBLE: oculta el miembro amputado del maniqui y deja un
## munon, sin tocar la logica (`Fighter.part_severed` manda, esto solo la sigue).
##
## POR QUE ESCALA Y NO ROTACION
## ----------------------------
## Regla 6 del proyecto: `Skeleton3D.set_bone_pose_rotation()` rompe la
## jerarquia en Godot 4.7.2 (huesos cuyo rest local no es identidad: hombros,
## caderas...). Aqui no se rota nada: se ESCALA el hueso que gobierna el miembro
## a `HIDDEN_SCALE` (0.001). El skin de la malla multiplica por esa escala y el
## miembro entero (hueso + hijos + geometria asignada) colapsa al punto de la
## articulacion, sin desplazar a los hermanos ni a los padres.
##
## `set_bone_pose_scale()` solo cambia la escala de la pose; la rotacion y la
## posicion que escriben los clips siguen intactas. Medido con
## `game/scripts/test_limb_visual.gd`: un clip de 5 poses y uno denso (20
## tracks, claves cada pocos frames) NO pisan la escala porque sus tracks son
## `TYPE_ROTATION_3D`/`TYPE_POSITION_3D` (ninguno es `TYPE_SCALE_3D`). Aun asi
## `sync()` revisa la escala de lo oculto cada frame y la reaplica si algo la
## moviera (`enforce()`): es la red de seguridad, no el mecanismo.
##
## QUE SE VE AL AMPUTAR
## --------------------
##   1. el miembro desaparece (escala ~0 del hueso que lo gobierna);
##   2. queda un MUNON: cilindro corto y troncoconico pegado al hueso PADRE con
##      `BoneAttachment3D` (sigue al cuerpo cuando el clip mueve el torso o al
##      caer KO), asi no queda un hueco limpio en la articulacion;
##   3. el miembro cae al suelo como RESTO visual (cilindro tumbado en la
##      posicion del hueso en el instante de la amputacion). **No es botin**:
##      `pick_up` no lo ve y desaparece al reiniciar la ronda.
##
## MAPEO parte -> hueso medido sobre el rig de 20 huesos
## (`blender/make_m0_mannequin.py`, `docs/anim-mesh.md`).

## Escala de la pose que oculta el miembro. No es 0 exacto para no dejar una
## matriz singular en el skin (normales/tangentes degeneradas): 0.001 deja el
## miembro en ~1 mm, invisible a la distancia de la arena.
const HIDDEN_SCALE := 0.001
## Tolerancia al comprobar que la escala sigue puesta.
const SCALE_TOL := 0.01

## parte de `Fighter` -> hueso que gobierna el miembro.
const PART_BONE := {
	"left_arm": "upperarm.L",
	"right_arm": "upperarm.R",
	"left_leg": "thigh.L",
	"right_leg": "thigh.R",
	"head": "head",
}

## Munon: alto (a lo largo del hueso), radio en la articulacion y radio en la
## punta. La punta queda mas fina para que se lea como corte, no como tubo.
const STUMP := {
	"left_arm": {"height": 0.13, "radius": 0.062, "tip": 0.046},
	"right_arm": {"height": 0.13, "radius": 0.062, "tip": 0.046},
	"left_leg": {"height": 0.15, "radius": 0.088, "tip": 0.066},
	"right_leg": {"height": 0.15, "radius": 0.088, "tip": 0.066},
	"head": {"height": 0.09, "radius": 0.080, "tip": 0.062},
}

## Resto en el suelo: largo y radio del cilindro tumbado y giro (grados) sobre
## la horizontal. Fijos por parte para que dos ejecuciones den el mismo resto
## (misma semilla visual, sin RNG).
const REST := {
	"left_arm": {"length": 0.42, "radius": 0.050, "yaw": 20.0},
	"right_arm": {"length": 0.42, "radius": 0.050, "yaw": -35.0},
	"left_leg": {"length": 0.55, "radius": 0.070, "yaw": 70.0},
	"right_leg": {"length": 0.55, "radius": 0.070, "yaw": -110.0},
	"head": {"length": 0.20, "radius": 0.090, "yaw": 0.0},
}

## Altura del resto sobre el suelo (el cilindro tumbado mide `2 * radius` de
## alto: medio radio lo deja apoyado).
const REST_Y := 0.05
## Cuanto se separa el resto del cuerpo, en metros, para que no quede debajo.
const REST_OFFSET := 0.35

## Estado de lo oculto POR ESQUELETO: `sk_instance_id -> {parte: {"sk","bone",
## "stump"}}`. Un mismo `LimbVisual` sirve a varios cuerpos (la arena comparte uno
## entre P1 y la escuadra) sin que el estado de uno pise el de otro.
var _by_skel: Dictionary = {}
## fighter instance id -> {parte: Node3D} (restos en el suelo de ESE luchador).
var _ground: Dictionary = {}


# --- API ---------------------------------------------------------------------

## Hueso que gobierna `part` ("" si la parte no es amputable).
static func bone_for(part: String) -> String:
	return String(PART_BONE.get(part, ""))


## Oculta el miembro de `part` en `sk`. Idempotente. `false` si la parte no es
## amputable, el esqueleto es nulo o el rig no tiene el hueso.
func apply(sk: Skeleton3D, part: String) -> bool:
	if not PART_BONE.has(part):
		return false
	if is_hidden_on(sk, part):
		enforce()
		return true
	if sk == null:
		return false
	var bone := sk.find_bone(bone_for(part))
	if bone < 0:
		return false
	var bucket := _bucket(sk, true)
	bucket[part] = {"sk": sk, "bone": bone,
			"stump": _make_stump(sk, part, bone)}
	sk.set_bone_pose_scale(bone, Vector3.ONE * HIDDEN_SCALE)
	return true


## Restaura el miembro de `part` en `sk` (escala 1 y fuera el munon). `false` si
## esa parte no estaba oculta (en ESE esqueleto).
func clear(_sk: Skeleton3D, part: String) -> bool:
	var bucket := _bucket(_sk, false)
	if not bucket.has(part):
		return false
	var rec: Dictionary = bucket[part]
	var sk: Skeleton3D = rec.sk
	var bone := int(rec.bone)
	if is_instance_valid(sk) and bone >= 0:
		sk.set_bone_pose_scale(bone, Vector3.ONE)
	var stump: Node3D = rec.stump
	if is_instance_valid(stump):
		stump.queue_free()
	bucket.erase(part)
	if bucket.is_empty() and _sk != null:
		_by_skel.erase(_sk.get_instance_id())
	return true


## True si el miembro de `part` esta oculto en `sk`.
func is_hidden_on(sk: Skeleton3D, part: String) -> bool:
	if sk == null:
		return false
	return _bucket(sk, false).has(part)


## True si el miembro de `part` esta oculto en ALGUN esqueleto.
func is_hidden(part: String) -> bool:
	for key in _by_skel:
		if (_by_skel[key] as Dictionary).has(part):
			return true
	return false


## Munon creado para `part` (null si no esta oculto). Es un `BoneAttachment3D`
## con un hijo `MeshInstance3D`: se puede leer `.bone_name` y su malla.
func stump_for(part: String) -> Node3D:
	for key in _by_skel:
		var bucket: Dictionary = _by_skel[key]
		if bucket.has(part):
			return bucket[part].stump
	return null


## Resto en el suelo de `part` para el luchador `fighter` (null si no hay).
func ground_for(part: String, fighter = null) -> Node3D:
	if fighter == null:
		for key in _ground:
			var table: Dictionary = _ground[key]
			if table.has(part) and is_instance_valid(table[part]):
				return table[part]
		return null
	var table: Dictionary = _ground.get(fighter.get_instance_id(), {})
	var node: Node3D = table.get(part, null)
	return node if is_instance_valid(node) else null


## Todas las partes ocultas (en cualquier esqueleto, ordenadas).
func hidden_parts() -> Array:
	var seen := {}
	for key in _by_skel:
		for part in (_by_skel[key] as Dictionary).keys():
			seen[part] = true
	var out := seen.keys()
	out.sort()
	return out


## Reaplica la escala de lo oculto (red de seguridad si un clip la pisara) y
## devuelve cuantas partes se han reaplicado.
func enforce() -> int:
	var n := 0
	for key in _by_skel:
		for part in (_by_skel[key] as Dictionary).keys():
			var rec: Dictionary = _by_skel[key][part]
			var sk: Skeleton3D = rec.sk
			if not is_instance_valid(sk):
				continue
			var bone := int(rec.bone)
			if bone < 0:
				continue
			if absf(sk.get_bone_pose_scale(bone).x - HIDDEN_SCALE) > SCALE_TOL * HIDDEN_SCALE:
				sk.set_bone_pose_scale(bone, Vector3.ONE * HIDDEN_SCALE)
				n += 1
	return n


## Quita todos los miembros ocultos y todos los restos (inicio/reinicio).
func clear_all() -> void:
	for key in _by_skel.keys():
		for part in (_by_skel[key] as Dictionary).keys():
			clear(_by_skel[key][part].sk, part)
	_by_skel.clear()
	for key in _ground.keys():
		for part in _ground[key].keys():
			var node: Node3D = _ground[key][part]
			if is_instance_valid(node):
				node.queue_free()
	_ground.clear()


## Reconcilia la LOGICA (`Fighter.is_severed`) con lo que se ve. Es el UNICO
## punto que la arena tiene que llamar cada frame, por luchador:
##   - parte amputada y no oculta  -> ocultar + munon + resto en el suelo;
##   - parte ya no amputada (reset)-> restaurar + retirar el resto;
##   - escala pisada               -> reaplicar.
## NO escribe en el `Fighter` (ni `part_severed` ni nada): solo lee.
## Devuelve `{applied, cleared, repaired}` (listas / contador) para tests y HUD.
func sync(fighter, visual: Dictionary, holder: Node3D) -> Dictionary:
	var out := {"applied": [], "cleared": [], "repaired": 0}
	if fighter == null:
		return out
	var sk: Skeleton3D = visual.get("skeleton", null) if visual != null else null
	if sk == null:
		return out
	for part in PART_BONE.keys():
		var severed := bool(fighter.is_severed(part))
		if severed and not is_hidden_on(sk, part):
			if apply(sk, part):
				out.applied.append(part)
				_spawn_ground(sk, part, fighter, holder)
		elif not severed and is_hidden_on(sk, part):
			if clear(sk, part):
				out.cleared.append(part)
				_remove_ground(part, fighter)
	out.repaired = enforce()
	return out


## Bucket de `sk` (lo crea si `create`). Un esqueleto ya liberado no tiene
## bucket: no se puede consultar su id.
func _bucket(sk: Skeleton3D, create: bool) -> Dictionary:
	if sk == null or not is_instance_valid(sk):
		return {}
	var key := sk.get_instance_id()
	if _by_skel.has(key):
		return _by_skel[key]
	if not create:
		return {}
	var bucket := {}
	_by_skel[key] = bucket
	return bucket


# --- Munon y resto -----------------------------------------------------------

## Cilindro corto colgando del hueso PADRE, colocado en la articulacion con la
## orientacion de reposo del hueso oculto: el munon se queda pegado al hombro /
## cadera / cuello y acompana al cuerpo (el hueso oculto esta escalado a ~0 y no
## sirve de anclaje).
func _make_stump(sk: Skeleton3D, part: String, bone: int) -> Node3D:
	var spec: Dictionary = STUMP[part]
	var parent := sk.get_bone_parent(bone)
	if parent < 0:
		return null
	var att := BoneAttachment3D.new()
	att.name = "LimbStump_%s" % part
	att.bone_name = sk.get_bone_name(parent)
	sk.add_child(att)
	var holder := Node3D.new()
	# traslacion/rotacion de reposo del hueso oculto DENTRO del padre: el munon
	# nace en la articulacion y apunta hacia donde apuntaba el miembro.
	holder.transform = sk.get_bone_rest(bone)
	att.add_child(holder)
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	var h := float(spec.height)
	cyl.height = h
	cyl.top_radius = float(spec.tip)
	cyl.bottom_radius = float(spec.radius)
	cyl.radial_segments = 12
	cyl.rings = 1
	mi.mesh = cyl
	mi.name = "LimbStumpMesh_%s" % part
	mi.material_override = _flesh_material()
	# el cilindro esta centrado: se sube medio alto para que arranque en la
	# articulacion y crezca a lo largo del hueso (Y local del hueso = su eje).
	mi.position = Vector3(0.0, h * 0.5, 0.0)
	holder.add_child(mi)
	return att


## Cilindro tumbado en el suelo, en la posicion del hueso en el instante de la
## amputacion y separado del cuerpo. Hijo del contenedor de la arena: NO cae con
## el cuerpo (que se tumba al caer KO) y NO es botin.
func _spawn_ground(sk: Skeleton3D, part: String, fighter, holder: Node3D) -> void:
	if holder == null or not is_instance_valid(sk):
		return
	var bone := sk.find_bone(bone_for(part))
	if bone < 0:
		return
	var spec: Dictionary = REST[part]
	var at := sk.global_transform * sk.get_bone_global_pose(bone).origin
	# se aleja del centro del cuerpo en la horizontal (eje XZ) para que no quede
	# escondido debajo del maniqui
	var away := Vector2(at.x, at.z) - Vector2(sk.global_position.x, sk.global_position.z)
	if away.length() < 0.01:
		away = Vector2.RIGHT
	away = away.normalized() * REST_OFFSET
	var mi := MeshInstance3D.new()
	mi.name = "LimbRest_%s" % part
	var cyl := CylinderMesh.new()
	cyl.height = float(spec.length)
	cyl.top_radius = float(spec.radius)
	cyl.bottom_radius = float(spec.radius)
	cyl.radial_segments = 10
	cyl.rings = 1
	mi.mesh = cyl
	mi.material_override = _flesh_material()
	mi.position = Vector3(at.x + away.x, REST_Y, at.z + away.y)
	# el eje del cilindro es Y: 90 grados sobre Z lo tumba en el suelo
	mi.rotation_degrees = Vector3(0.0, float(spec.yaw), 90.0)
	holder.add_child(mi)
	if not _ground.has(fighter.get_instance_id()):
		_ground[fighter.get_instance_id()] = {}
	_ground[fighter.get_instance_id()][part] = mi


func _remove_ground(part: String, fighter) -> void:
	var key: int = fighter.get_instance_id()
	if not _ground.has(key):
		return
	var table: Dictionary = _ground[key]
	if table.has(part):
		var node: Node3D = table[part]
		if is_instance_valid(node):
			node.queue_free()
		table.erase(part)
	if table.is_empty():
		_ground.erase(key)


func _flesh_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.29, 0.26)
	mat.roughness = 0.92
	return mat
