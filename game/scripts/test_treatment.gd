extends SceneTree
## Test headless de TRATAMIENTOS (suite 23, carril AM).
##
##   godot --headless --path game -s scripts/test_treatment.gd
##
## `Fighter.apply_treatment(item_id, part)` usa items REALES de `economy.json`
## (`function 1` = botiquin) y constantes medidas de `type_27`:
##   `heal rate mult` 0.25 · `medkit drain 1/99` 20.0 / 0.5 · `charges` del item.
## Aqui se comprueba:
##   - la venda (botiquin basico) corta el sangrado y la sangre recupera con el
##     tiempo (`blood recovery rate` 0.3/s)
##   - el botiquin (estandar/avanzado) cura `part_max x 0.25` de la parte y
##     gasta `medkit drain` cargos interpolados por la skill `medic`
##   - una parte destruida NO amputada vuelve a ser usable
##   - NO revive muertos, ni KO por vida, ni KO por sangre
##   - ids desconocidos / items que no curan / partes invalidas -> error claro
##   - el item NO se muta (no hay inventario: los cargos se informan)
##   - sin NaN/infinitos
##   - la arena: `H` elige venda si sangra y botiquin si hay parte danada, y el
##     HUD dice que se uso y su efecto

const F := preload("res://scripts/fighter.gd")
const ARENA := preload("res://scenes/arena_model.tscn")
const ARENA_SCRIPT := preload("res://scripts/arena_model.gd")

const TOL := 1e-4

var failures := 0


func _initialize() -> void:
	print("== tratamientos ==")
	await process_frame
	_test_items()
	_test_bandage()
	_test_medkit()
	_test_medkit_unusable()
	_test_medic_skill()
	_test_no_revive()
	_test_errors()
	await _test_arena()
	if failures == 0:
		print("\n== TRATAMIENTO OK ==")
	else:
		print("\n== FALLOS TRATAMIENTO: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _fighter(medic := 10.0):
	var f = F.new("T", "katana", "",
			{"medic": medic, "defence": 10.0, "toughness2": 25.0, "katana": 50.0},
			F.PROVISIONAL_MAX_HP, 7)
	f.equip_default_set()
	return f


## Deja a `f` sangrando: destruye la pierna izquierda con un arma `bleed_mult`
## 1.2 (katana). La parte queda amputada en este modelo (ver docs), pero el
## sangrado es el que mide el tratamiento.
func _make_bleeding(f) -> void:
	var leg := {"total": float(f.part_max["left_leg"]) + 1.0, "cut": 20.0}
	f.take_hit(leg, "left_leg", 1.2)


func _test_items() -> void:
	print("\n-- items de curacion medidos (economy.json) --")
	for id in F.TREATMENT_KIND_BY_ID:
		var item: Dictionary = F.item_by_id(id)
		_check(not item.is_empty(), "el item %s existe en economy.json" % id)
		_check(int(item.get("function", -1)) == F.ITEM_FUNCTION_MEDKIT,
				"%s es botiquin (item function 1)" % id)
		_check(float(item.get("charges", 0.0)) > 0.0,
				"%s trae charges (%.0f)" % [id, float(item.get("charges", 0.0))])
		_check(F.TREATMENT_KIND_BY_ID[id] in [F.TREATMENT_VENDA, F.TREATMENT_MEDKIT],
				"%s se clasifica como venda o botiquin" % id)
	var f = _fighter()
	_check(absf(f.heal_rate_mult() - 0.25) <= TOL,
			"heal rate mult = 0.25 (medido, type_27)")
	_check(F.item_by_id("splint_kit").get("function", -1) == F.ITEM_FUNCTION_SPLINT,
			"el splint kit es function 2 (fuera del modelo)")


func _test_bandage() -> void:
	print("\n-- venda: corta el sangrado y la sangre sube con el tiempo --")
	var f = _fighter()
	_make_bleeding(f)
	_check(f.bleed_rate > 0.0, "control: la herida sangra (%.2f/s)" % f.bleed_rate)
	_check(f.wound_bleed_mult > 0.0, "control: hay una herida abierta")
	var blood0: float = f.blood
	f.tick(10.0)
	_check(f.blood < blood0, "control: 10 s de sangrado bajan la sangre (%.1f -> %.1f)"
			% [blood0, f.blood])
	_check(not f.is_ko(), "la pierna no deja KO")

	var before: float = f.blood
	var res: Dictionary = f.apply_treatment("basic_first_aid_kit")
	_check(bool(res.get("ok", false)), "la venda se aplica")
	_check(String(res.get("kind", "")) == F.TREATMENT_VENDA, "se clasifica como venda")
	_check(absf(float(res.get("bleed_after", -1.0))) <= TOL,
			"la venda deja el sangrado a 0")
	_check(absf(f.bleed_rate) <= TOL, "bleed_rate = 0 tras la venda")
	_check(absf(f.wound_bleed_mult) <= TOL, "la herida queda cerrada")
	_check(absf(f.blood - before) <= TOL, "la venda NO sube la sangre en el acto")
	_check(absf(float(res.get("recovery_rate", -1.0)) - F.BLOOD_RECOVERY_RATE) <= TOL,
			"informa de la recuperacion medida (%.2f/s)" % F.BLOOD_RECOVERY_RATE)

	var blood1: float = f.blood
	f.tick(10.0)
	_check(f.blood > blood1, "tras la venda la sangre se recupera con el tiempo")
	_check(absf(f.blood - minf(f.blood_max(), blood1 + F.BLOOD_RECOVERY_RATE * 10.0)) <= TOL,
			"recupera a blood recovery rate (0.3/s)")
	_check(absf(f.bleed_rate) <= TOL, "no vuelve a sangrar sin una herida nueva")

	var item: Dictionary = F.item_by_id("basic_first_aid_kit")
	_check(absf(float(item.get("charges", 0.0)) - 150.0) <= TOL,
			"el item sigue con sus 150 cargos (no se muta)")
	_check(absf(float(res.get("charges", 0.0)) - f.medkit_drain()) <= TOL,
			"informa de los cargos que costaria (%.1f)" % f.medkit_drain())
	_check(float(res.get("charges_available", 0.0)) == 150.0,
			"y de los cargos disponibles del item")


func _test_medkit() -> void:
	print("\n-- botiquin: cura la parte y recalcula la vida --")
	var f = _fighter()
	var hit := {"total": 10.0, "cut": 10.0}
	f.take_hit(hit, "chest", 1.0)
	var hp_before: float = f.hp
	var dmg_before: float = float(f.part_damage["chest"])
	var max_chest: float = float(f.part_max["chest"])
	_check(absf(dmg_before - 10.0) <= TOL, "control: el pecho acumula 10 de dano")

	var res: Dictionary = f.apply_treatment("standard_first_aid_kit", "chest")
	_check(bool(res.get("ok", false)), "el botiquin se aplica")
	_check(String(res.get("kind", "")) == F.TREATMENT_MEDKIT, "se clasifica como botiquin")
	_check(String(res.get("part", "")) == "chest", "cura la parte indicada")
	var expected: float = minf(dmg_before, max_chest * 0.25)
	_check(absf(float(res.get("healed", 0.0)) - expected) <= TOL,
			"cura part_max x 0.25 = %.3f" % expected)
	_check(absf(float(f.part_damage["chest"]) - (dmg_before - expected)) <= TOL,
			"el dano del pecho baja lo curado")
	_check(absf(f.hp - (hp_before + expected)) <= TOL,
			"la vida total sube exactamente lo curado")
	_check(f.part_fraction("chest") < dmg_before / max_chest, "la fraccion de dano baja")
	_check(f.is_usable("chest"), "el pecho sigue usable")
	_check(absf(float(f.part_damage["chest"]) - 0.625) <= TOL,
			"de 10 quedan 0.625 en el pecho (25 % de 37.5)")

	# un segundo pase solo cura lo que queda
	var res2: Dictionary = f.apply_treatment("standard_first_aid_kit", "chest")
	_check(bool(res2.get("ok", false)), "segundo pase")
	_check(absf(float(f.part_damage["chest"])) <= TOL, "el pecho queda sin dano")
	_check(absf(f.hp - f.max_hp) <= TOL, "la vida vuelve al maximo")
	var res3: Dictionary = f.apply_treatment("standard_first_aid_kit", "chest")
	_check(not bool(res3.get("ok", true)), "un tercer pase no cura nada")
	_check(String(res3.get("error", "")).contains("sin dano"), "y lo dice claro")

	# sin parte indicada: la mas danada
	var g = _fighter()
	g.take_hit({"total": 5.0, "cut": 5.0}, "chest", 1.0)
	g.take_hit({"total": 8.0, "cut": 8.0}, "head", 1.0)
	var worst := g.worst_damaged_part()
	_check(worst == "head", "la parte mas danada es la cabeza (%.2f)"
			% g.part_fraction("head"))
	var res4: Dictionary = g.apply_treatment("advanced_first_aid_kit")
	_check(bool(res4.get("ok", false)), "sin parte, aplica a la peor")
	_check(String(res4.get("part", "")) == worst, "y el resultado lo anota")

	# cargos y no mutacion
	var std: Dictionary = F.item_by_id("standard_first_aid_kit")
	_check(absf(float(std.get("charges", 0.0)) - 400.0) <= TOL,
			"el botiquin estandar sigue con 400 cargos (no se muta)")
	_check(absf(float(std.get("base_value", 0.0)) - 500.0) <= TOL,
			"y con su valor de dato (500)")
	_check(absf(float(res.get("charges", 0.0)) - f.medkit_drain()) <= TOL,
			"los cargos informados son medkit drain (%.1f)" % f.medkit_drain())


func _test_medkit_unusable() -> void:
	print("\n-- el botiquin saca una parte de 'no usable' --")
	var f = _fighter()
	# Estado del motor: HP < 0 (parte destruida) pero NO amputada (la
	# amputacion medida es HP < -capacidad; el modelo de dano marca la bandera
	# antes, asi que aqui se simula el estado fiel al motor).
	f.part_damage["left_leg"] = float(f.part_max["left_leg"])
	f.part_severed["left_leg"] = false
	f.hp = f.max_hp - f._total_part_damage()
	_check(not f.is_usable("left_leg"), "control: la pierna izquierda no es usable")
	_check(f.is_collapsed(), "control: pierna no usable -> derribado")

	var res: Dictionary = f.apply_treatment("standard_first_aid_kit", "left_leg")
	_check(bool(res.get("ok", false)), "el botiquin cura la parte destruida")
	_check(not bool(res.get("usable_before", true)), "el resultado anota que no era usable")
	_check(bool(res.get("usable_after", false)), "y que vuelve a serlo")
	_check(f.is_usable("left_leg"), "la pierna vuelve a ser usable")
	_check(not f.is_collapsed(), "y el luchador se levanta")

	# una parte amputada no se cura
	var g = _fighter()
	var leg := {"total": float(g.part_max["right_leg"]) + 1.0, "cut": 20.0}
	g.take_hit(leg, "right_leg", 1.2)
	_check(g.is_severed("right_leg"), "control: la pierna queda amputada")
	var dmg_before: float = float(g.part_damage["right_leg"])
	var res2: Dictionary = g.apply_treatment("standard_first_aid_kit", "right_leg")
	_check(not bool(res2.get("ok", true)), "el botiquin no cura una amputacion")
	_check(String(res2.get("error", "")).contains("amputada"), "y lo dice claro")
	_check(absf(float(g.part_damage["right_leg"]) - dmg_before) <= TOL,
			"la parte amputada no cambia")


func _test_medic_skill() -> void:
	print("\n-- medkit drain por skill medic (medido: 20 a 1 -> 0.5 a 99) --")
	var lo = _fighter(1.0)
	var mid = _fighter(50.0)
	var hi = _fighter(99.0)
	_check(absf(lo.medkit_drain() - F.MEDKIT_DRAIN_1) <= TOL,
			"medic 1 gasta 20 cargos")
	_check(absf(hi.medkit_drain() - F.MEDKIT_DRAIN_99) <= TOL,
			"medic 99 gasta 0.5 cargos")
	_check(mid.medkit_drain() < lo.medkit_drain() and mid.medkit_drain() > hi.medkit_drain(),
			"interpola entre los dos extremos (%.2f)" % mid.medkit_drain())
	var dmg := {"total": 10.0, "cut": 10.0}
	lo.take_hit(dmg, "chest", 1.0)
	hi.take_hit(dmg, "chest", 1.0)
	var r_lo: Dictionary = lo.apply_treatment("standard_first_aid_kit", "chest")
	var r_hi: Dictionary = hi.apply_treatment("standard_first_aid_kit", "chest")
	_check(float(r_hi.get("charges", 0.0)) < float(r_lo.get("charges", 0.0)),
			"mas skill = menos cargos por el mismo pase")
	_check(absf(float(r_lo.get("healed", 0.0)) - float(r_hi.get("healed", 0.0))) <= TOL,
			"la skill no cambia lo que cura UN pase (provisional)")


func _test_no_revive() -> void:
	print("\n-- no revive: ni muerto, ni KO por vida, ni KO por sangre --")
	# muerto (cabeza destruida)
	var dead = _fighter()
	dead.take_hit({"total": float(dead.part_max["head"]) + 1.0, "cut": 20.0}, "head", 1.2)
	_check(dead.is_dead(), "control: la cabeza destruida mata")
	var sum_before := _damage_sum(dead)
	var r1: Dictionary = dead.apply_treatment("basic_first_aid_kit")
	var r2: Dictionary = dead.apply_treatment("standard_first_aid_kit", "chest")
	_check(not bool(r1.get("ok", true)), "la venda no revive a un muerto")
	_check(not bool(r2.get("ok", true)), "el botiquin no revive a un muerto")
	_check(String(r1.get("error", "")).contains("muerto"), "el error dice 'muerto'")
	_check(absf(_damage_sum(dead) - sum_before) <= TOL, "el muerto no cambia de dano")

	# KO por vida
	var hp_ko = _fighter()
	hp_ko.take_hit({"total": hp_ko.max_hp + 10.0, "cut": 20.0}, "left_arm", 1.0)
	_check(hp_ko.hp <= 0.0 and hp_ko.is_ko(), "control: KO por vida (hp 0)")
	_check(not hp_ko.is_dead(), "control: un brazo no mata")
	var r3: Dictionary = hp_ko.apply_treatment("standard_first_aid_kit", "left_arm")
	_check(not bool(r3.get("ok", true)), "el botiquin no revive un KO por vida")
	_check(String(r3.get("error", "")).contains("KO por vida"), "y lo dice claro")

	# KO por sangre
	var blood_ko = _fighter()
	_make_bleeding(blood_ko)
	blood_ko.blood = F.BLOOD_KO_THRESHOLD - 5.0
	blood_ko._check_blood_ko()
	_check(blood_ko.ko_by_blood, "control: sangre <= -25 -> KO por sangre")
	var timer_before: float = blood_ko.blood_ko_timer
	var r4: Dictionary = blood_ko.apply_treatment("basic_first_aid_kit")
	var r5: Dictionary = blood_ko.apply_treatment("standard_first_aid_kit", "left_leg")
	_check(not bool(r4.get("ok", true)), "la venda no trata un KO por sangre")
	_check(not bool(r5.get("ok", true)), "el botiquin no trata un KO por sangre")
	_check(String(r4.get("error", "")).contains("sangre"), "el error lo dice")
	_check(blood_ko.ko_by_blood and absf(blood_ko.blood_ko_timer - timer_before) <= TOL,
			"el KO por sangre sigue su temporizador")


func _test_errors() -> void:
	print("\n-- ids desconocidos y estados sin sentido --")
	var f = _fighter()
	var hp: float = f.hp
	var r1: Dictionary = f.apply_treatment("no_existe")
	_check(not bool(r1.get("ok", true)), "item desconocido -> error")
	_check(String(r1.get("error", "")).contains("desconocido"), "el error nombra el id")
	_check(absf(f.hp - hp) <= TOL, "un error no toca la vida")

	var r2: Dictionary = f.apply_treatment("splint_kit", "left_leg")
	_check(not bool(r2.get("ok", true)), "el entablillado no esta modelado")
	_check(String(r2.get("error", "")).contains("entablillado"), "y lo dice claro")

	var r3: Dictionary = f.apply_treatment("bread")
	_check(not bool(r3.get("ok", true)), "la comida no es un tratamiento")
	_check(String(r3.get("error", "")).contains("no es un item"), "y lo dice claro")

	var r4: Dictionary = f.apply_treatment("standard_first_aid_kit", "tail")
	_check(not bool(r4.get("ok", true)), "parte desconocida -> error")
	_check(String(r4.get("error", "")).contains("parte desconocida"), "y lo dice claro")

	var r5: Dictionary = f.apply_treatment("standard_first_aid_kit", "chest")
	_check(not bool(r5.get("ok", true)), "parte sin dano -> error")
	_check(String(r5.get("error", "")).contains("sin dano"), "y lo dice claro")

	# el item no se muta ni con ids raros
	var basic: Dictionary = F.item_by_id("basic_first_aid_kit")
	var charges_before := float(basic.get("charges", -1.0))
	f.apply_treatment("basic_first_aid_kit")
	_check(absf(float(F.item_by_id("basic_first_aid_kit").get("charges", -1.0))
			- charges_before) <= TOL, "el catalogo de items no se muta")


func _test_arena() -> void:
	print("\n-- arena: H elige venda / botiquin y el HUD lo cuenta --")
	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	_check(arena.f1 != null, "la arena tiene P1")
	_check(arena.has_method("try_treatment"), "la arena expone try_treatment()")
	var f = arena.f1
	var dmg := {"total": 10.0, "cut": 10.0}

	# 1) sangra -> venda
	_make_bleeding(f)
	_check(f.bleed_rate > 0.0, "control: P1 sangra")
	var r1: Dictionary = arena.try_treatment()
	_check(bool(r1.get("ok", false)), "H aplica un tratamiento")
	_check(String(r1.get("kind", "")) == F.TREATMENT_VENDA, "con sangrado elige la venda")
	_check(String(r1.get("item_id", "")) == ARENA_SCRIPT.TREATMENT_BANDAGE_ID,
			"usa el item de venda configurado")
	_check(absf(f.bleed_rate) <= TOL, "y corta el sangrado")
	_check(arena.status.contains("VENDA"), "el HUD/estado dice VENDA")
	_check(arena.status.contains("sangrado detenido"), "y el efecto")
	arena._refresh_hud()
	_check(arena.hud.text.contains("VENDA"), "el HUD contiene la linea del tratamiento")

	# 2) parte danada sin sangrado -> botiquin
	f.reset()
	f.take_hit(dmg, "chest", 1.0)
	_check(absf(f.bleed_rate) <= TOL, "control: sin herida abierta")
	var before: float = float(f.part_damage["chest"])
	var r2: Dictionary = arena.try_treatment()
	_check(bool(r2.get("ok", false)), "H aplica el botiquin")
	_check(String(r2.get("kind", "")) == F.TREATMENT_MEDKIT, "sin sangrado elige botiquin")
	_check(String(r2.get("item_id", "")) == ARENA_SCRIPT.TREATMENT_MEDKIT_ID,
			"usa el item de botiquin configurado")
	_check(String(r2.get("part", "")) == "chest", "cura la parte danada (pecho)")
	_check(float(f.part_damage["chest"]) < before, "el dano del pecho baja")
	_check(arena.status.contains("BOTIQUIN"), "el HUD/estado dice BOTIQUIN")
	_check(arena.status.contains("pecho"), "y la parte")
	_check(arena.status.contains("vida"), "y el efecto (vida)")
	arena._refresh_hud()
	_check(arena.hud.text.contains("BOTIQUIN"), "el HUD contiene la linea del botiquin")

	# 3) nada que tratar
	f.reset()
	var r3: Dictionary = arena.try_treatment()
	_check(not bool(r3.get("ok", true)), "sin heridas, H no gasta nada")
	_check(arena.status.contains("nada que tratar"), "y lo dice en el HUD")

	# 4) fuera de combate
	f.take_hit({"total": float(f.part_max["head"]) + 1.0, "cut": 20.0}, "head", 1.2)
	_check(f.is_dead(), "control: P1 muerto")
	var r4: Dictionary = arena.try_treatment()
	_check(not bool(r4.get("ok", true)), "no se trata a un P1 fuera de combate")
	_check(arena.status.contains("fuera de combate"), "y lo dice en el HUD")

	# 5) sin NaN en el estado del luchador
	var finite := is_finite(f.hp) and is_finite(f.blood) and is_finite(f.bleed_rate)
	for part in F.PARTS:
		if not is_finite(float(f.part_damage.get(part, 0.0))):
			finite = false
	_check(finite, "vida, sangre y partes siguen siendo finitas (sin NaN)")

	# 6) tratar no muta los items del catalogo
	var charges := {}
	for id in F.TREATMENT_KIND_BY_ID:
		charges[id] = float(F.item_by_id(id).get("charges", -1.0))
	arena.try_treatment()
	var intact := true
	for id in charges:
		if absf(float(F.item_by_id(id).get("charges", -2.0)) - float(charges[id])) > TOL:
			intact = false
	_check(intact, "la arena no muta los botiquines del catalogo")


func _damage_sum(f) -> float:
	var total := 0.0
	for part in F.PARTS:
		total += float(f.part_damage.get(part, 0.0))
	return total


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1
