class_name CombatData
extends RefCounted
## Carga las tecnicas extraidas de Kenshi (game/data/combat.json).


static func load_all(path: String = "res://data/combat.json") -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("CombatData: no se pudo abrir " + path)
		return []
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Array:
		return parsed
	push_error("CombatData: JSON invalido en " + path)
	return []


static func by_id(techs: Array, id: String) -> Dictionary:
	for t in techs:
		if t is Dictionary and t.get("id", "") == id:
			return t
	push_error("CombatData: tecnica no encontrada: " + id)
	return {}


static func attacks(techs: Array) -> Array:
	return techs.filter(func(t): return t.get("kind", "") == "attack")


static func blocks(techs: Array) -> Array:
	return techs.filter(func(t): return t.get("kind", "") == "block")
