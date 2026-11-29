extends SceneTree
## Simulador de duelos para medir el BALANCE con el motor real (carril AE).
##
##   godot --headless --path game -s scripts/sim_combat.gd -- --fights=200
##   godot --headless --path game -s scripts/sim_combat.gd -- --fights=200 --seed=7
##   godot --headless --path game -s scripts/sim_combat.gd -- --weapon=fists --armor=none
##   godot --headless --path game -s scripts/sim_combat.gd -- --skills=ninja_40,retired_soldier
##
## Flag                    default                   significado
##   --fights=N            200                       duelos a simular
##   --seed=N              20261129                  semilla maestra (determinista)
##   --weapon=ID           katana                    id de `weapons.json` (los DOS luchadores)
##   --armor=default|none|ID  default                set por defecto / sin armadura / una pieza
##   --skills=A,B          ninja_40,retired_soldier  plantillas `STATS` (P1, P2)
##   --no-stun-ko          (desactivado)              contrafactual: sin KO por stun;
##
## QUE ES DATO Y QUE ES DECISION
## -----------------------------
## Dato (se consume tal cual, por el MISMO camino que la arena):
##   - dano por golpe ......... `Damage.hit()` (tabla clase x material, slot 8, reach)
##   - vida, partes y stun .... `Fighter.take_hit()` / `tick()` (`fighter.gd`, body_parts.json)
##   - bloqueo ................ `Fighter.block_roll()` -> `Damage.block_chance()`
##                              (base 70, +1,2 / -1,5 por nivel de diferencia)
##   - dano que atraviesa .... `Fighter.scale_damage(0,25)` (PROVISIONAL en fighter.gd)
##   - parte del golpe ........ `limb` de la tecnica (`combat_data.gd`); 4 = sin parte ->
##                              rotacion `PART_CYCLE` (igual que `arena_model.gd`)
##   - tecnicas y tiempos ..... `combat.json` (`playback_s`, `chance`, `combo_hits`)
##   - skills ................. `stat_presets.json` (plantillas `STATS` medidas)
##   - armas y armaduras ...... `weapons.json` / `armors.json`
##   - KO ..................... `Fighter.is_ko()` (vida 0, stun acumulado o parte mortal)
##
## Decision de la simulacion (NO es dato; esta marcado aqui y en docs/m2-balance.md):
##   - los dos luchadores atacan y alternan turnos; quien empieza cambia por duelo
##     (par/impar) para no sesgar el resultado hacia un lado;
##   - un turno = UNA tecnica; un `combo_hits = 2` son dos impactos de la MISMA
##     tecnica (como en la arena), no dos turnos;
##   - el reloj suma el `playback_s` medido de cada tecnica lanzada; no hay idle
##     ni recuperacion modelados (Kenshi no los expone en el volcado);
##   - el duelo termina con el PRIMER KO; no hay sangrado ni heridas que alarguen
##     el KO de 75 s (`docs/m1-formula-ghidra-3.md` §6.2);
##   - `TTK en golpes` = tecnicas lanzadas por el GANADOR hasta el KO;
##     `TTK en segundos` = reloj del duelo (suma de los dos lados).
##
## Los numeros que imprime NO son de balance por si mismos: son la foto del
## modelo actual (`PROVISIONAL_MAX_HP` 150, bloqueo x0,25 provisional, etc.).

const DEFAULT_FIGHTS := 200
const DEFAULT_SEED := 20261129
const DEFAULT_WEAPON := "katana"
const DEFAULT_ARMOR := "default"
const DEFAULT_SKILLS := "ninja_40,retired_soldier"


## Nucleo reutilizable por `test_sim_combat.gd` (no instancia un SceneTree).
## Todo lo aleatorio sale de semillas derivadas de `seed_value`, asi que la
## misma semilla da exactamente el mismo resumen.
class DuelSim:
	extends RefCounted

	const F := preload("res://scripts/fighter.gd")
	const DMG := preload("res://scripts/damage.gd")
	const DATA := preload("res://scripts/combat_data.gd")
	const TSEL := preload("res://scripts/technique_selector.gd")

	## Rotacion de respaldo de la parte golpeada (identica a
	## `arena_model.PART_CYCLE`): se usa cuando la tecnica trae `limb = 4`.
	const PART_CYCLE := ["chest", "head", "right_arm", "stomach",
			"left_leg", "left_arm", "right_leg"]
	## Partes en el orden en que se imprimen (las 7 de `type_16`).
	const PRINT_PARTS := ["head", "chest", "stomach", "left_arm", "right_arm",
			"left_leg", "right_leg"]

	## Distancia de la arena (`arena_model._new_attack`): filtra tecnicas.
	const DISTANCE := 1.8
	## Tope de seguridad: un duelo sin dano (p. ej. brazo que empuna destruido)
	## no puede colgar la simulacion.
	const MAX_ATTACKS := 400

	var consts: Dictionary = {}
	var techniques: Array = []
	var presets: Array = []
	var weapons: Array = []
	var armors: Array = []

	var weapon_id := "katana"
	var armor_spec := "default"
	var skill_ids: Array = ["ninja_40", "retired_soldier"]
	var seed_value := DEFAULT_SEED
	var fights := DEFAULT_FIGHTS
	## Si es `false`, el duelo NO termina por el segundo umbral de stun
	## (`--no-stun-ko`). Es un escenario CONTRAFACTUAL para medir el TTK con el
	## KO medido (sangre, hoy sin modelar) en vez del prototipo de stun.
	var stun_ko := true

	## Agregados del run en curso (se reinician en `run()`).
	var _st: Dictionary = {}
	## Rotacion de partes dentro del duelo en curso.
	var _cycle := 0


	func _init(p_seed := 20261129, p_weapon := "katana", p_armor := "default",
			p_skills := ["ninja_40", "retired_soldier"]) -> void:
		seed_value = p_seed
		weapon_id = p_weapon
		armor_spec = p_armor
		skill_ids = (p_skills as Array).duplicate()
		consts = DMG.load_constants()
		techniques = DATA.attacks(DATA.load_all())
		presets = F.load_presets()
		weapons = DMG.load_weapons()
		armors = DMG.load_armors()


	## "" si todo esta bien; si no, el motivo (sin lanzar `push_error`).
	func validate() -> String:
		if consts.is_empty():
			return "no carga constants.json"
		if techniques.is_empty():
			return "no carga combat.json (tecnicas kind=attack)"
		if presets.is_empty():
			return "no carga stat_presets.json"
		if _find_id(weapons, weapon_id).is_empty():
			return "arma desconocida: " + weapon_id
		if armor_spec != "default" and armor_spec != "none":
			if _find_id(armors, armor_spec).is_empty():
				return "armadura desconocida: " + armor_spec
		if skill_ids.is_empty():
			return "falta al menos una plantilla de skills"
		for preset in skill_ids:
			if not _preset_exists(String(preset)):
				return "plantilla de skills desconocida: " + String(preset)
		return ""


	## Corre `count` duelos y devuelve el resumen agregado (Dictionary plano).
	func run(count := 200) -> Dictionary:
		fights = maxi(0, count)
		_reset_stats()
		for i in range(fights):
			_duel(i)
		return summary()


	# --- configuracion -----------------------------------------------------

	func _preset_exists(preset_id: String) -> bool:
		for p in presets:
			if p is Dictionary and String(p.get("id", "")) == preset_id:
				return true
		return false


	static func _find_id(list: Array, id: String) -> Dictionary:
		for item in list:
			if item is Dictionary and String(item.get("id", "")) == id:
				return item
		return {}


	func armor_set_ids() -> Array:
		match armor_spec:
			"none":
				return []
			"default":
				return F.DEFAULT_ARMOR_SET.duplicate()
			_:
				return [armor_spec]


	func weapon() -> Dictionary:
		return _find_id(weapons, weapon_id)


	func _make_fighter(label: String, preset_id: String, rng_seed: int):
		var skills: Dictionary = F.preset_values(preset_id, presets)
		var f = F.new(label, weapon_id, "", skills, F.PROVISIONAL_MAX_HP, rng_seed)
		var ids := armor_set_ids()
		if ids.is_empty():
			f.equip_set([])
		elif armor_spec == "default":
			f.equip_default_set()
		else:
			f.equip_set(ids)
		return f


	# --- duelo -------------------------------------------------------------

	func _reset_stats() -> void:
		_st = {
			"fights": 0,
			"attacks": 0,
			"blocks": 0,
			"impacts": 0,
			"damage_total": 0.0,
			"damage_values": [],
			"targets": {},
			"events": {},
			"part_damage": {},
			"wins": [0, 0],
			"attacks_by_side": [0, 0],
			"blocks_by_side": [0, 0],
			"damage_by_side": [0.0, 0.0],
			"stun_by_side": [0.0, 0.0],
			"kos_by_side": [0, 0],
			"ko_hp": 0,
			"ko_stun": 0,
			"ko_death": 0,
			"ko_blood": 0,
			"blood_left": [],
			"blood_lost": 0.0,
			"unfinished": 0,
			"no_technique": 0,
			"ttk_hits": [],
			"ttk_attacks": [],
			"ttk_seconds": [],
			"hp_left": [],
			"nonfinite": 0,
			"negative_damage": 0,
			"zero_damage": 0,
			"negative_hp": 0,
			"block_out_of_range": 0,
			"min_hp": INF,
		}


	func _duel(index: int) -> void:
		# Semillas derivadas: mismas para el mismo (semilla, indice).
		var ds := maxi(1, seed_value + index * 7919)
		var p1 = _make_fighter("P1", String(skill_ids[0]), ds * 2 + 1)
		var second_id := String(skill_ids[1]) if skill_ids.size() > 1 else String(skill_ids[0])
		var p2 = _make_fighter("P2", second_id, ds * 2 + 2)
		var selector = TSEL.new(techniques, ds * 2 + 3)
		var fighters := [p1, p2]
		var first := index % 2   # alterna el que empieza: sin sesgo de lado
		var thrown := [0, 0]
		var attacks := 0
		var seconds := 0.0
		var winner := -1
		var cause := ""
		_cycle = 0

		while attacks < MAX_ATTACKS:
			var atk_i := (first + attacks) % 2
			var def_i := 1 - atk_i
			var attacker = fighters[atk_i]
			var defender = fighters[def_i]
			var tech := _pick_technique(selector, attacker)
			if tech.is_empty():
				_st["no_technique"] += 1
				break
			var skill: float = attacker.attack_skill_effective()
			var blocked: bool = defender.block_roll(skill, consts)
			var chance: float = defender.last_block_chance
			if not is_finite(chance) or chance < 0.0 or chance > 100.0:
				_st["block_out_of_range"] += 1

			var duration := float(tech.get("playback_s", 0.0))
			if not is_finite(duration) or duration < 0.0:
				_st["nonfinite"] += 1
				duration = 0.0

			_st["attacks"] += 1
			attacks += 1
			thrown[atk_i] += 1
			_st["attacks_by_side"][atk_i] = int(_st["attacks_by_side"][atk_i]) + 1
			seconds += duration
			if blocked:
				_st["blocks"] += 1
				_st["blocks_by_side"][atk_i] = int(_st["blocks_by_side"][atk_i]) + 1

			var hits := 1 if blocked else maxi(1, int(tech.get("combo_hits", 1)))
			var weapon_bleed := float(attacker.weapon.get("bleed_mult", 1.0))
			for hit_index in range(1, hits + 1):
				var part := _part_for(tech, hit_index)
				var dmg: Dictionary = DMG.hit(attacker.weapon, defender.armor_for(part),
						part, skill, consts)
				if blocked:
					dmg = F.scale_damage(dmg, F.PROVISIONAL_BLOCK_DAMAGE_MULT)
				var res: Dictionary = defender.take_hit(dmg, part, weapon_bleed)
				_note_impact(part, res, atk_i)
				cause = _ko_cause(defender, res)
				if cause != "":
					break

			# El reloj corre para los dos: stun, tambaleo y SANGRADO se actualizan
			# (el KO por sangre puede llegar aqui, no en el golpe).
			attacker.tick(duration)
			defender.tick(duration)
			if cause == "":
				cause = _ko_cause(defender, {})
				if cause != "":
					winner = atk_i
			if cause == "":
				var own := _ko_cause(attacker, {})
				if own != "":
					cause = own
					winner = def_i

			if cause != "":
				if winner < 0:
					winner = atk_i
				break

		_st["fights"] += 1
		if winner >= 0:
			_st["wins"][winner] = int(_st["wins"][winner]) + 1
			_st["kos_by_side"][1 - winner] = int(_st["kos_by_side"][1 - winner]) + 1
			_st["ttk_hits"].append(thrown[winner])
			_st["ttk_attacks"].append(attacks)
			_st["ttk_seconds"].append(snappedf(seconds, 0.001))
			_st["hp_left"].append(snappedf(fighters[1 - winner].hp, 0.01))
			_st["blood_left"].append(snappedf(fighters[1 - winner].blood, 0.01))
			_st["blood_lost"] = float(_st["blood_lost"]) \
					+ float(fighters[1 - winner].blood_loss_accum)
			match cause:
				"hp": _st["ko_hp"] += 1
				"stun": _st["ko_stun"] += 1
				"death": _st["ko_death"] += 1
				"blood": _st["ko_blood"] += 1
		else:
			_st["unfinished"] += 1


	## Tecnica por el selector medido (filtra arma/distancia/skill y sortea por
	## `chance`). Sin candidatas devuelve {} y el duelo se corta.
	func _pick_technique(selector, attacker) -> Dictionary:
		var cat := "unarmed"
		if not attacker.weapon.is_empty():
			cat = String(attacker.weapon.get("category", "unarmed"))
		return selector.pick(cat, DISTANCE, attacker.attack_skill_effective())


	## Parte del impacto `hit_index`: manda el `limb` medido; si trae 4 se cae a
	## la rotacion determinista (que avanza SIEMPRE, como en la arena).
	func _part_for(tech: Dictionary, hit_index: int) -> String:
		var limb := DATA.limb_for_hit(tech, hit_index)
		var part := DATA.part_for_limb(limb)
		var fallback := String(PART_CYCLE[_cycle % PART_CYCLE.size()])
		_cycle += 1
		return part if part != "" else fallback


	func _note_impact(part: String, res: Dictionary, attacker_idx := -1) -> void:
		var applied := float(res.get("applied", 0.0))
		if not is_finite(applied):
			_st["nonfinite"] += 1
			applied = 0.0
		if applied < 0.0:
			_st["negative_damage"] += 1
			applied = 0.0
		if applied == 0.0:
			_st["zero_damage"] += 1
		_st["impacts"] += 1
		_st["damage_total"] = float(_st["damage_total"]) + applied
		_st["damage_values"].append(applied)
		if attacker_idx >= 0:
			_st["damage_by_side"][attacker_idx] = \
					float(_st["damage_by_side"][attacker_idx]) + applied
			_st["stun_by_side"][attacker_idx] = float(_st["stun_by_side"][attacker_idx]) \
					+ maxf(0.0, float(res.get("stun_gain", 0.0)))
		_st["targets"][part] = int(_st["targets"].get(part, 0)) + 1
		_st["events"][part] = int(_st["events"].get(part, 0)) + 1
		_st["part_damage"][part] = float(_st["part_damage"].get(part, 0.0)) + applied
		_st["min_hp"] = minf(float(_st["min_hp"]), float(res.get("after", 0.0)))
		if float(res.get("after", 0.0)) < 0.0:
			_st["negative_hp"] += 1


	## "" mientras siga en pie; si no, el motivo del KO. Se revisa primero la
	## parte mortal (`death`), luego la vida total, la sangre (-25) y el stun.
	func _ko_cause(defender, res: Dictionary) -> String:
		if bool(res.get("dead", false)) or defender.is_dead():
			return "death"
		if defender.hp <= 0.0:
			return "hp"
		if bool(res.get("ko_blood", false)) or defender.ko_by_blood:
			return "blood"
		if stun_ko and bool(defender.ko_by_stun):
			return "stun"
		return ""


	# --- resumen -----------------------------------------------------------

	func summary() -> Dictionary:
		var hit_list: Array = (_st["ttk_hits"] as Array).duplicate()
		var atk_list: Array = (_st["ttk_attacks"] as Array).duplicate()
		var sec_list: Array = (_st["ttk_seconds"] as Array).duplicate()
		var dmg_list: Array = (_st["damage_values"] as Array).duplicate()
		var hp_list: Array = (_st["hp_left"] as Array).duplicate()
		hit_list.sort()
		atk_list.sort()
		sec_list.sort()
		dmg_list.sort()
		hp_list.sort()

		var attacks := int(_st["attacks"])
		var impacts := int(_st["impacts"])
		var parts := {}
		for part in PRINT_PARTS:
			parts[part] = {
				"targets": int(_st["targets"].get(part, 0)),
				"events": int(_st["events"].get(part, 0)),
				"damage": float(_st["part_damage"].get(part, 0.0)),
				"pct_events": 100.0 * float(_st["events"].get(part, 0)) / float(maxi(1, impacts)),
			}

		var w: Dictionary = weapon()
		return {
			"seed": seed_value,
			"weapon": weapon_id,
			"weapon_name": String(w.get("name", "")),
			"weapon_category": String(w.get("category", "")),
			"weapon_reach_m": DMG.reach_m(w, consts),
			"armor": armor_spec,
			"armor_set": armor_set_ids(),
			"skills": skill_ids.duplicate(),
			"fights": int(_st["fights"]),
			"attacks": attacks,
			"impacts": impacts,
			"attacks_per_fight": float(attacks) / float(maxi(1, fights)),
			"impacts_per_attack": float(impacts) / float(maxi(1, attacks)),
			"blocks": int(_st["blocks"]),
			"block_pct": 100.0 * float(_st["blocks"]) / float(maxi(1, attacks)),
			"block_pct_by_side": [
				100.0 * float(_st["blocks_by_side"][0])
						/ float(maxi(1, int(_st["attacks_by_side"][0]))),
				100.0 * float(_st["blocks_by_side"][1])
						/ float(maxi(1, int(_st["attacks_by_side"][1]))),
			],
			"hp_left_mean": _mean(hp_list),
			"hp_left_median": _pct(hp_list, 50.0),
			"damage_total": float(_st["damage_total"]),
			"damage_mean": _mean(dmg_list),
			"damage_median": _pct(dmg_list, 50.0),
			"damage_max": _max(dmg_list),
			"damage_min": _min(dmg_list),
			"ttk_hits_mean": _mean(hit_list),
			"ttk_hits_median": _pct(hit_list, 50.0),
			"ttk_hits_p10": _pct(hit_list, 10.0),
			"ttk_hits_p90": _pct(hit_list, 90.0),
			"ttk_attacks_mean": _mean(atk_list),
			"ttk_attacks_median": _pct(atk_list, 50.0),
			"ttk_attacks_p10": _pct(atk_list, 10.0),
			"ttk_attacks_p90": _pct(atk_list, 90.0),
			"ttk_seconds_mean": _mean(sec_list),
			"ttk_seconds_median": _pct(sec_list, 50.0),
			"ttk_seconds_p10": _pct(sec_list, 10.0),
			"ttk_seconds_p90": _pct(sec_list, 90.0),
			"wins": [int(_st["wins"][0]), int(_st["wins"][1])],
			"kos_by_side": [int(_st["kos_by_side"][0]), int(_st["kos_by_side"][1])],
			"damage_by_side": [float(_st["damage_by_side"][0]),
					float(_st["damage_by_side"][1])],
			"stun_by_side": [float(_st["stun_by_side"][0]),
					float(_st["stun_by_side"][1])],
			"ko_hp": int(_st["ko_hp"]),
			"ko_stun": int(_st["ko_stun"]),
			"ko_death": int(_st["ko_death"]),
			"ko_blood": int(_st["ko_blood"]),
			"blood_left_mean": _mean(_st["blood_left"]),
			"blood_left_median": _pct(_st["blood_left"], 50.0),
			"blood_lost_total": float(_st["blood_lost"]),
			"unfinished": int(_st["unfinished"]),
			"no_technique": int(_st["no_technique"]),
			"parts": parts,
			"nonfinite": int(_st["nonfinite"]),
			"negative_damage": int(_st["negative_damage"]),
			"zero_damage": int(_st["zero_damage"]),
			"negative_hp": int(_st["negative_hp"]),
			"block_out_of_range": int(_st["block_out_of_range"]),
			"min_hp": float(_st["min_hp"]),
			"constants": {
				"max_hp": F.PROVISIONAL_MAX_HP,
				"block_damage_mult": F.PROVISIONAL_BLOCK_DAMAGE_MULT,
				"ko_seconds": 75.0,
			},
			"stun_ko": stun_ko,
		}


	static func _mean(values: Array) -> float:
		if values.is_empty():
			return 0.0
		var total := 0.0
		for v in values:
			total += float(v)
		return total / float(values.size())


	static func _max(values: Array) -> float:
		return float(values[values.size() - 1]) if not values.is_empty() else 0.0


	static func _min(values: Array) -> float:
		return float(values[0]) if not values.is_empty() else 0.0


	## Percentil con interpolacion lineal sobre un array YA ordenado.
	static func _pct(sorted_values: Array, p: float) -> float:
		if sorted_values.is_empty():
			return 0.0
		var idx := clampf(p / 100.0, 0.0, 1.0) * float(sorted_values.size() - 1)
		var lo := int(floor(idx))
		var hi := int(ceil(idx))
		return lerpf(float(sorted_values[lo]), float(sorted_values[hi]),
				idx - float(lo))


	# --- texto -------------------------------------------------------------

	func format_summary(s: Dictionary) -> String:
		var lines := []
		lines.append("duelos       %d   semilla %d   (alternan quien empieza)" % [
				int(s["fights"]), int(s["seed"])])
		if not bool(s["stun_ko"]):
			lines.append("ESCENARIO    contrafactual: SIN KO por stun (no es el motor actual)")
		lines.append("arma         %s (%s)  reach %.2f m   en los dos luchadores" % [
				String(s["weapon_name"]), String(s["weapon_category"]),
				float(s["weapon_reach_m"])])
		var set_ids: Array = s["armor_set"]
		lines.append("armadura     %s" % (" · ".join(set_ids) if not set_ids.is_empty()
				else "sin armadura"))
		lines.append("skills       P1 %s   vs   P2 %s" % [
				String(s["skills"][0]), String(s["skills"][s["skills"].size() - 1])])
		lines.append("")

		lines.append("-- tiempo hasta el KO (TTK) --")
		lines.append("golpes del ganador   media %5.2f   mediana %5.1f   p10 %5.1f   p90 %5.1f"
				% [float(s["ttk_hits_mean"]), float(s["ttk_hits_median"]),
				float(s["ttk_hits_p10"]), float(s["ttk_hits_p90"])])
		lines.append("ataques del duelo    media %5.2f   mediana %5.1f   p10 %5.1f   p90 %5.1f"
				% [float(s["ttk_attacks_mean"]), float(s["ttk_attacks_median"]),
				float(s["ttk_attacks_p10"]), float(s["ttk_attacks_p90"])])
		lines.append("segundos             media %5.2f   mediana %5.1f   p10 %5.2f   p90 %5.2f"
				% [float(s["ttk_seconds_mean"]), float(s["ttk_seconds_median"]),
				float(s["ttk_seconds_p10"]), float(s["ttk_seconds_p90"])])
		lines.append("")

		lines.append("-- golpes --")
		lines.append("victorias            P1 %d   P2 %d   (sin KO %d)" % [
				int(s["wins"][0]), int(s["wins"][1]), int(s["unfinished"])])
		lines.append("bloqueo              %5.1f %%   (%d de %d tiradas)" % [
				float(s["block_pct"]), int(s["blocks"]), int(s["attacks"])])
		lines.append("bloqueo por lado     ataca P1 -> P2 bloquea %5.1f %%   ataca P2 -> P1 bloquea %5.1f %%"
				% [float(s["block_pct_by_side"][0]), float(s["block_pct_by_side"][1])])
		lines.append("impactos por tecnica %5.2f   (un combo de 2 suma 2)" % [
				float(s["impacts_per_attack"])])
		lines.append("dano por impacto     media %5.2f   mediana %5.2f   min %5.2f   max %5.2f"
				% [float(s["damage_mean"]), float(s["damage_median"]),
				float(s["damage_min"]), float(s["damage_max"])])
		lines.append("total por lado       P1 %6.1f dano / %6.1f stun   P2 %6.1f dano / %6.1f stun"
				% [float(s["damage_by_side"][0]), float(s["stun_by_side"][0]),
				float(s["damage_by_side"][1]), float(s["stun_by_side"][1])])
		var total_ko := maxi(1, int(s["ko_hp"]) + int(s["ko_stun"]) + int(s["ko_death"])
				+ int(s["ko_blood"]))
		lines.append("KO por               vida %5.1f %%   sangre %5.1f %%   parte mortal %5.1f %%   stun %5.1f %%"
				% [100.0 * float(s["ko_hp"]) / float(total_ko),
				100.0 * float(s["ko_blood"]) / float(total_ko),
				100.0 * float(s["ko_death"]) / float(total_ko),
				100.0 * float(s["ko_stun"]) / float(total_ko)])
		lines.append("vida al KO           media %5.1f   mediana %5.1f  (de %.0f)" % [
				float(s["hp_left_mean"]), float(s["hp_left_median"]),
				float(s["constants"]["max_hp"])])
		lines.append("sangre al KO         media %6.1f   mediana %6.1f   (perdida total %.0f)"
				% [float(s["blood_left_mean"]), float(s["blood_left_median"]),
					float(s["blood_lost_total"])])
		lines.append("")

		lines.append("-- impactos por parte --")
		var parts: Dictionary = s["parts"]
		for part in PRINT_PARTS:
			var row: Dictionary = parts.get(part, {})
			var events := int(row.get("events", 0))
			var avg := float(row.get("damage", 0.0)) / float(maxi(1, events))
			lines.append("  %-10s %6.1f %%  (%d impactos)  dano medio %5.2f" % [
					part, float(row.get("pct_events", 0.0)), events, avg])
		lines.append("")

		lines.append("-- avisos (todo debe ser 0) --")
		lines.append("NaN/inf %d   vida negativa %d   dano negativo %d   bloqueo fuera de 0..100 %d"
				% [int(s["nonfinite"]), int(s["negative_hp"]),
				int(s["negative_damage"]), int(s["block_out_of_range"])])
		lines.append("dano cero %d   impacto minimo %.4f" % [
				int(s["zero_damage"]), float(s["damage_min"])])
		lines.append("sin tecnica %d   duelos sin KO %d   vida minima %5.1f" % [
				int(s["no_technique"]), int(s["unfinished"]), float(s["min_hp"])])
		lines.append("")
		lines.append("(HP %.0f provisional · bloqueo deja pasar %.0f %% · KO medido 75 s)" % [
				float(s["constants"]["max_hp"]),
				100.0 * float(s["constants"]["block_damage_mult"])])
		return "\n".join(lines)


# --- punto de entrada (SceneTree) -----------------------------------------

func _initialize() -> void:
	var opts := _parse_args(OS.get_cmdline_user_args())
	print("== simulacion de combate (balance) ==")
	var sim = DuelSim.new(int(opts["seed"]), String(opts["weapon"]),
			String(opts["armor"]), opts["skills"])
	sim.stun_ko = bool(opts["stun_ko"])
	var problem: String = sim.validate()
	if problem != "":
		print("ERROR: " + problem)
		print("  uso: --fights=N --seed=N --weapon=ID --armor=default|none|ID --skills=A,B")
		quit(1)
		return
	var summary: Dictionary = sim.run(int(opts["fights"]))
	print(sim.format_summary(summary))
	print("")
	print("== SIM COMBATE OK ==")
	quit(0)


## Flags `--clave=valor` (Godot los pasa tras `--`).
func _parse_args(args: PackedStringArray) -> Dictionary:
	var opts := {
		"fights": DEFAULT_FIGHTS,
		"seed": DEFAULT_SEED,
		"weapon": DEFAULT_WEAPON,
		"armor": DEFAULT_ARMOR,
		"skills": DEFAULT_SKILLS.split(","),
		"stun_ko": true,
	}
	for raw in args:
		var arg := String(raw)
		if not arg.begins_with("--"):
			continue
		var body := arg.substr(2)
		var eq := body.find("=")
		if eq <= 0:
			if body == "no-stun-ko":
				opts["stun_ko"] = false
			else:
				push_warning("sim_combat: flag sin valor: " + arg)
			continue
		var key := body.substr(0, eq)
		var value := body.substr(eq + 1)
		match key:
			"fights":
				opts["fights"] = maxi(0, int(value))
			"seed":
				opts["seed"] = int(value)
			"weapon":
				opts["weapon"] = value
			"armor":
				opts["armor"] = value
			"skills":
				var parts := value.split(",", false)
				if parts.is_empty():
					push_warning("sim_combat: --skills vacio")
				else:
					opts["skills"] = parts
			_:
				push_warning("sim_combat: flag desconocido: " + arg)
	return opts
