class_name TechniqueSelector
extends RefCounted
## Elige tecnica de combate como Kenshi: filtra por arma/distancia/skill y
## sortea por el campo `chance` (pesos extraidos de gamedata.base).

var _techs: Array
var _rng := RandomNumberGenerator.new()


func _init(techniques: Array, rng_seed: int = 0) -> void:
	_techs = techniques
	if rng_seed != 0:
		_rng.seed = rng_seed


## Candidatas validas para el contexto dado.
func candidates(weapon: String, distance: float, skill: float,
		kind: String = "attack") -> Array:
	var out: Array = []
	for t in _techs:
		if t.get("kind", "") != kind:
			continue
		if weapon != "" and not Array(t.get("weapons", [])).has(weapon):
			continue
		var d := float(t.get("distance", -999.0))
		if d > 0.0 and distance > d:
			continue
		if skill < float(t.get("min_skill", -100.0)):
			continue
		if skill > float(t.get("max_skill", 999.0)):
			continue
		out.append(t)
	return out


## Sortea una candidata por peso `chance`.
func pick(weapon: String, distance: float, skill: float,
		kind: String = "attack") -> Dictionary:
	var cands := candidates(weapon, distance, skill, kind)
	if cands.is_empty():
		return {}
	var total := 0.0
	for t in cands:
		total += maxf(float(t.get("chance", 1.0)), 0.0)
	if total <= 0.0:
		return cands[0]
	var roll := _rng.randf() * total
	for t in cands:
		roll -= maxf(float(t.get("chance", 1.0)), 0.0)
		if roll <= 0.0:
			return t
	return cands[cands.size() - 1]


## Bloqueo disponible para esa arma.
func pick_block(weapon: String, skill: float = 50.0) -> Dictionary:
	return pick(weapon, 0.0, skill, "block")
