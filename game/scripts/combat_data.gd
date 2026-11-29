class_name CombatData
extends RefCounted
## Carga las tecnicas extraidas de Kenshi (game/data/combat.json).

## `limb` sin parte concreta: el loader de `COMBAT_TECHNIQUE` deja 4 por defecto
## y el motor devuelve 0 (no aplica dano) cuando la variante trae 4.
const NO_LIMB := 4

## `limb` (0..3) -> parte del golpeado. **DERIVADO, no medido**: el resolutor
## `limb -> HealthPartStatus` del motor no se localizo (docs/m1-formula-ghidra-3
## §3.2/§8). Evidencia del mapeo, sacada de los nombres de las 11 tecnicas que
## NO traen 4 en `combat_timings.csv`:
##   - `ma shotei L` = 0 y `ground attack L` = 0 / `ground attack R` = 1
##     (el nombre dice L/R y el valor 0 cae siempre en el lado izquierdo);
##   - los puñetazos son 0 y 1 (`ma Double punch high/mid`, `ma Double strike`
##     = 0 y luego 1) y las patadas son 2 y 3 (`ma kicklow`/`ma jumpkick` = 2,
##     `ma mega kick` = 2 y 3, `ma jump knee` = 3 y luego 1).
## La lectura alternativa (0..3 = `body part type`: 0 torso, 1 pierna, 2 brazo,
## 3 cabeza) se descarta porque mandaria las patadas a los brazos.
const LIMB_PARTS := {
	0: "left_arm",
	1: "right_arm",
	2: "left_leg",
	3: "right_leg",
}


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


## `limb` crudo de la variante `hit_index` (1 = primera, 2 = segunda). Devuelve
## `NO_LIMB` si la tecnica no trae el campo.
static func limb_for_hit(tech: Dictionary, hit_index: int) -> int:
	var limbs = tech.get("limbs", [])
	if not (limbs is Array) or (limbs as Array).is_empty():
		return NO_LIMB
	var idx := clampi(hit_index - 1, 0, (limbs as Array).size() - 1)
	var value = limbs[idx]
	if value is int or value is float:
		return int(value)
	return NO_LIMB


## Parte que pide el `limb` ("" si es 4 o no esta mapeado).
static func part_for_limb(limb: int) -> String:
	return String(LIMB_PARTS[limb]) if LIMB_PARTS.has(limb) else ""


## Parte de la variante `hit_index`: "" cuando la tecnica no restringe parte y el
## llamador tiene que decidir (la arena rota entonces por `PART_CYCLE`).
static func part_for_hit(tech: Dictionary, hit_index: int) -> String:
	return part_for_limb(limb_for_hit(tech, hit_index))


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
