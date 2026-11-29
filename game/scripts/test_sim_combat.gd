extends SceneTree
## Test headless del simulador de balance (`game/scripts/sim_combat.gd`).
##
##   godot --headless --path game -s scripts/test_sim_combat.gd
##
## NO entra en `game.ps1`: es una suite aparte del carril AE (balance), no del
## motor. Comprueba INVARIANTES del simulador, no numeros de balance:
##   - la semilla manda: mismo seed = mismo resumen, y el resumen cambia con otro;
##   - TTK > 0 y todos los agregados finitos (sin NaN/inf);
##   - el bloqueo agregado se queda en 0..100;
##   - 100 duelos terminan sin excepciones ni duelos sin KO;
##   - la vida nunca queda negativa y `applied` nunca supera la vida que habia;
##   - los motivos de KO reparten exactamente los duelos;
##   - los porcentajes por parte suman 100;
##   - la armadura reduce el dano medio por impacto (la tabla se aplica);
##   - el escenario contrafactual sin KO por stun no cuenta KOs de stun.
##
## Los numeros concretos (TTK, % de bloqueo) viven en `docs/m2-balance.md` y
## cambian si cambia el balance: aqui no se clavan.

const SIM := preload("res://scripts/sim_combat.gd")
const F := preload("res://scripts/fighter.gd")
const DMG := preload("res://scripts/damage.gd")

const SEED := 4242
const TOL := 1e-6

var failures := 0
var checks := 0


func _initialize() -> void:
	print("== simulacion de combate (invariantes) ==")
	await process_frame
	if not _test_validate():
		print("\n== FALLOS SIM COMBATE: %d ==" % failures)
		quit(1)
		return
	_test_determinism()
	_test_ttk_and_finite()
	_test_hundred_fights()
	_test_parts_and_ko()
	_test_armor_effect()
	_test_counterfactual()
	_test_hp_floor()
	print("")
	if failures == 0:
		print("== SIM COMBATE TEST OK == (%d checks)" % checks)
	else:
		print("== FALLOS SIM COMBATE: %d de %d ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


	# --- casos ---------------------------------------------------------------

func _test_validate() -> bool:
	print("\n-- configuracion y validacion --")
	var sim = SIM.DuelSim.new(SEED, "katana", "default", ["ninja_40", "retired_soldier"])
	_check_eq(String(sim.validate()), "", "configuracion por defecto valida")
	_check_eq(sim.armor_set_ids().size(), 5, "set por defecto = 5 piezas")
	_check(sim.armor_set_ids().has("chain_shirt"), "el set por defecto trae la camisa (slot 8)")
	_check(sim.weapon().has("damage"), "la katana se resuelve en weapons.json")

	var no_armor = SIM.DuelSim.new(SEED, "katana", "none", ["ninja_40"])
	_check_eq(String(no_armor.validate()), "", "--armor=none valida")
	_check_eq(no_armor.armor_set_ids().size(), 0, "--armor=none no equipa nada")

	var one_piece = SIM.DuelSim.new(SEED, "katana", "armoured_hood", ["ninja_40"])
	_check_eq(String(one_piece.validate()), "", "una pieza suelta valida")
	_check_eq(one_piece.armor_set_ids().size(), 1, "una pieza suelta = 1 pieza")

	var bad_weapon = SIM.DuelSim.new(SEED, "no_existe", "default", ["ninja_40"])
	_check(String(bad_weapon.validate()).begins_with("arma desconocida"),
			"arma desconocida se detecta sin romper la carga")
	var bad_armor = SIM.DuelSim.new(SEED, "katana", "no_existe", ["ninja_40"])
	_check(String(bad_armor.validate()).begins_with("armadura desconocida"),
			"armadura desconocida se detecta")
	var bad_skill = SIM.DuelSim.new(SEED, "katana", "default", ["no_existe"])
	_check(String(bad_skill.validate()).begins_with("plantilla"),
			"plantilla de skills desconocida se detecta")
	return true


func _test_determinism() -> void:
	print("\n-- determinismo por semilla --")
	var a: Dictionary = _run(SEED, "katana", "default", ["ninja_40", "retired_soldier"], 40)
	var b: Dictionary = _run(SEED, "katana", "default", ["ninja_40", "retired_soldier"], 40)
	_check(JSON.stringify(a) == JSON.stringify(b), "misma semilla = mismo resumen")
	_check_eq(int(a["fights"]), 40, "40 duelos simulados")

	var c: Dictionary = _run(SEED + 1, "katana", "default", ["ninja_40", "retired_soldier"], 40)
	_check(JSON.stringify(a) != JSON.stringify(c), "otra semilla = otro resumen")
	_check_eq(float(c["damage_total"]) > 0.0, true, "el resumen lleva el dano agregado")


func _test_ttk_and_finite() -> void:
	print("\n-- TTK y valores finitos --")
	var s: Dictionary = _run(SEED, "katana", "default", ["ninja_40", "retired_soldier"], 60)
	_check(float(s["ttk_hits_median"]) >= 1.0, "TTK en golpes >= 1")
	_check(float(s["ttk_seconds_median"]) > 0.0, "TTK en segundos > 0")
	_check(float(s["attacks_per_fight"]) >= 1.0, "al menos un ataque por duelo")
	var keys := ["ttk_hits_mean", "ttk_hits_median", "ttk_hits_p10", "ttk_hits_p90",
			"ttk_attacks_mean", "ttk_attacks_median", "ttk_seconds_mean",
			"ttk_seconds_median", "ttk_seconds_p10", "ttk_seconds_p90",
			"damage_mean", "damage_median", "damage_min", "damage_max",
			"block_pct", "hp_left_mean"]
	var all_finite := true
	for key in keys:
		if not is_finite(float(s[key])):
			all_finite = false
			_check(false, "valor finito: " + key)
	_check(all_finite, "todos los agregados son finitos (sin NaN/inf)")
	_check(float(s["ttk_hits_p10"]) <= float(s["ttk_hits_median"]), "p10 <= mediana (golpes)")
	_check(float(s["ttk_hits_median"]) <= float(s["ttk_hits_p90"]), "mediana <= p90 (golpes)")
	_check(float(s["ttk_seconds_p10"]) <= float(s["ttk_seconds_p90"]), "p10 <= p90 (segundos)")


func _test_hundred_fights() -> void:
	print("\n-- 100 duelos sin excepciones --")
	var s: Dictionary = _run(SEED, "katana", "default", ["ninja_40", "retired_soldier"], 100)
	_check_eq(int(s["fights"]), 100, "100 duelos completados")
	_check_eq(int(s["unfinished"]), 0, "ningun duelo se queda sin KO")
	_check_eq(int(s["no_technique"]), 0, "siempre hay tecnica valida para la katana")
	_check_eq(int(s["nonfinite"]), 0, "sin NaN/inf")
	_check_eq(int(s["negative_hp"]), 0, "sin vida negativa")
	_check_eq(int(s["negative_damage"]), 0, "sin dano negativo")
	_check_eq(int(s["zero_damage"]), 0, "sin impactos de dano nulo")
	_check_eq(int(s["block_out_of_range"]), 0, "bloqueo siempre en 0..100")
	_check(float(s["min_hp"]) >= 0.0, "vida minima nunca negativa")
	_check(int(s["wins"][0]) + int(s["wins"][1]) + int(s["unfinished"]) == 100,
			"victorias + sin KO = duelos")


func _test_parts_and_ko() -> void:
	print("\n-- partes y motivos de KO --")
	var s: Dictionary = _run(SEED, "katana", "default", ["ninja_40", "retired_soldier"], 60)
	var total_pct := 0.0
	var parts: Dictionary = s["parts"]
	for part in SIM.DuelSim.PRINT_PARTS:
		_check(parts.has(part), "la parte %s aparece en el reparto" % part)
		total_pct += float((parts[part] as Dictionary)["pct_events"])
	_check(absf(total_pct - 100.0) < 0.5, "los %% por parte suman 100 (%.2f)" % total_pct)
	_check(int(s["impacts"]) > 0, "hubo impactos")
	_check_eq(float(s["impacts_per_attack"]) >= 1.0, true,
			"cada tecnica deja al menos un impacto (el bloqueo tambien golpea)")

	var ko_total := int(s["ko_hp"]) + int(s["ko_stun"]) + int(s["ko_death"]) \
			+ int(s["ko_blood"])
	_check_eq(ko_total, int(s["fights"]), "vida + sangre + stun + parte mortal = duelos")
	_check(float(s["blood_lost_total"]) > 0.0,
			"se pierde sangre en los duelos (%.0f puntos)" % float(s["blood_lost_total"]))
	_check(is_finite(float(s["blood_left_mean"])),
			"la sangre al KO es finita (media %.1f)" % float(s["blood_left_mean"]))
	_check(float(s["block_pct"]) >= 0.0 and float(s["block_pct"]) <= 100.0,
			"bloqueo agregado en 0..100")
	var by_side: Array = s["block_pct_by_side"]
	_check(float(by_side[0]) >= 0.0 and float(by_side[0]) <= 100.0,
			"bloqueo por lado (P1 ataca) en 0..100")
	_check(float(by_side[1]) >= 0.0 and float(by_side[1]) <= 100.0,
			"bloqueo por lado (P2 ataca) en 0..100")


func _test_armor_effect() -> void:
	print("\n-- la armadura entra por la tabla medida --")
	var sin: Dictionary = _run(SEED + 7, "katana", "none", ["ninja_40", "retired_soldier"], 40)
	var con: Dictionary = _run(SEED + 7, "katana", "default", ["ninja_40", "retired_soldier"], 40)
	_check(float(con["damage_mean"]) < float(sin["damage_mean"]),
			"con set por defecto el dano medio por impacto baja (%.2f < %.2f)"
			% [float(con["damage_mean"]), float(sin["damage_mean"])])
	_check(float(sin["damage_mean"]) > 0.0, "sin armadura tambien hay dano")
	_check_eq((sin["armor_set"] as Array).size(), 0, "sin armadura no hay piezas")


func _test_counterfactual() -> void:
	print("\n-- contrafactual sin KO por stun --")
	var real: Dictionary = _run(SEED, "katana", "default", ["ninja_40", "retired_soldier"], 40)
	var no_stun: Dictionary = _run(SEED, "katana", "default", ["ninja_40", "retired_soldier"],
			40, false)
	_check_eq(bool(real["stun_ko"]), true, "por defecto el KO por stun esta activo")
	_check_eq(bool(no_stun["stun_ko"]), false, "--no-stun-ko lo desactiva")
	_check_eq(int(no_stun["ko_stun"]), 0, "sin KO por stun no se cuenta ninguno")
	_check_eq(int(no_stun["ko_hp"]) + int(no_stun["ko_death"]) + int(no_stun["ko_blood"]), 40,
			"sin stun, todos los KO son por vida, sangre o parte mortal")
	_check(float(no_stun["ttk_seconds_mean"]) >= float(real["ttk_seconds_mean"]),
			"quitar el KO por stun no acorta el duelo")


func _test_hp_floor() -> void:
	print("\n-- la vida nunca queda negativa (camino real) --")
	var skills: Dictionary = F.preset_values("retired_soldier")
	var victim = F.new("X", "katana", "", skills, F.PROVISIONAL_MAX_HP, 5)
	var consts: Dictionary = DMG.load_constants()
	var weapon: Dictionary = DMG.weapon_by_id(DMG.load_weapons(), "katana")
	var dmg: Dictionary = DMG.hit(weapon, {}, "chest", 100.0, consts)
	dmg["cut"] = 1000.0
	dmg["total"] = 1000.0
	var before: float = victim.hp
	var res: Dictionary = victim.take_hit(dmg, "chest")
	_check_eq(victim.hp, 0.0, "un golpe de 1000 deja la vida a 0")
	_check(float(res["applied"]) <= before + TOL, "applied no supera la vida que habia")
	_check(victim.is_ko(), "con 0 de vida esta KO")


	# --- utilidades ----------------------------------------------------------

func _run(seed: int, weapon: String, armor: String, skills: Array, fights: int,
		stun_ko := true) -> Dictionary:
	var sim = SIM.DuelSim.new(seed, weapon, armor, skills)
	sim.stun_ko = stun_ko
	var problem: String = sim.validate()
	if problem != "":
		_check(false, "simulacion valida: " + problem)
		return sim.summary()
	return sim.run(fights)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("  [OK] " + label)
	else:
		failures += 1
		print("  [FALLO] " + label)


func _check_eq(got: Variant, expected: Variant, label: String) -> void:
	var ok := false
	if got is float or expected is float:
		ok = absf(float(got) - float(expected)) <= 1e-4
	else:
		ok = got == expected
	_check(ok, "%s (%s)" % [label, str(got)])
