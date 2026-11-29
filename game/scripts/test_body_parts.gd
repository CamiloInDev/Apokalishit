extends SceneTree
## Test headless de la vida por zona (`type_16`), sus efectos y el aturdimiento.
##
##   godot --headless --path game -s scripts/test_body_parts.gd
##
## Comprueba INVARIANTES sobre lo MEDIDO y marca aparte lo PROVISIONAL:
##   - la vida total se reparte entre 7 partes y la suma manda (nunca negativa)
##   - `affects skills` y `affects move speed` de `type_16` penalizan de verdad
##   - `KO mult` de la parte escala el aturdimiento; la cabeza pega el doble
##   - banderas `death` y `severance` sin gore
##   - el aturdimiento acumula, se recupera, tambalea (bloquea accion) y al
##     segundo umbral cae KO
##   - `interrupt()` de la linea de tiempo corta la tecnica sin impacto
##   - la arena rota partes, no deja bloquear a un aturdido y corta al atacante

const F := preload("res://scripts/fighter.gd")
const DMG := preload("res://scripts/damage.gd")
const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const ARENA := preload("res://scenes/arena_model.tscn")

const STEP := 1.0 / 240.0
const TOL := 1e-4
const ARMOR := "armoured_rags"


class FixedSelector:
	var tech: Dictionary

	func _init(t: Dictionary) -> void:
		tech = t

	func pick(_weapon: String, _distance: float, _skill: float) -> Dictionary:
		return tech


var failures := 0
var techs: Array
var consts: Dictionary
var weapons: Array
var body: Dictionary


func _initialize() -> void:
	print("== vida por zona y aturdimiento ==")
	techs = DATA.load_all()
	consts = DMG.load_constants()
	weapons = DMG.load_weapons()
	body = F.load_body()
	if techs.is_empty() or consts.is_empty() or weapons.is_empty() or body.is_empty():
		_fail("no cargan combat.json / constants.json / weapons.json / body_parts.json")
		quit(1)
		return
	await process_frame
	_test_data()
	_test_part_damage()
	_test_effects()
	_test_severance_death()
	_test_stun()
	_test_reset()
	_test_timeline_stagger()
	_test_limb()
	_test_blood()
	await _test_arena()
	if failures == 0:
		print("\n== ZONAS OK ==")
	else:
		print("\n== FALLOS ZONAS: %d ==" % failures)
	quit(0 if failures == 0 else 1)


func _fighter(preset := "retired_soldier", max_hp := F.PROVISIONAL_MAX_HP, seed := 5):
	var presets := F.load_presets()
	return F.new(preset, "katana", ARMOR, F.preset_values(preset, presets), max_hp, seed)


## El mismo golpe que hace la arena, a una parte concreta.
func _hit(f, part: String) -> Dictionary:
	var katana := DMG.weapon_by_id(weapons, "katana")
	return DMG.hit(katana, f.armor_for(part), part, f.attack_skill(), consts)


func _sum_parts(f) -> float:
	var total := 0.0
	for part in F.PARTS:
		total += f.part_hp(part)
	return total


func _test_data() -> void:
	print("\n-- datos medidos (type_16 / type_27) --")
	_check(body.get("parts", []).size() == 9, "9 partes en el volcado (%d)"
			% body.get("parts", []).size())
	var ids := []
	for p in body.parts:
		ids.append(String(p.get("id", "")))
	for part in F.PARTS:
		_check(ids.has(part), "la parte humana '%s' esta en el JSON" % part)
	_check(not ids.has("tail"), "no se inventan partes que el FCS no trae")

	var total := 0.0
	for part in F.PARTS:
		total += float(F.PART_HP_FRACTION.get(part, 0.0))
	_check(absf(total - 1.0) <= TOL, "las fracciones provisionales suman 1.0 (%.3f)" % total)

	var f = _fighter()
	var sum_max := 0.0
	for part in F.PARTS:
		sum_max += float(f.part_max[part])
	_check(absf(sum_max - f.max_hp) <= TOL, "la vida por parte suma max_hp (%.1f)" % sum_max)
	_check(absf(float(f.part_max["chest"]) - 0.25 * f.max_hp) <= TOL,
			"pecho = 25 % de la vida (fraccion provisional)")

	# coeficientes medidos, tal cual el CSV
	_check(absf(f.part_coef("head", "ko_mult") - 2.0) <= TOL, "cabeza KO mult 2.0")
	_check(absf(f.part_coef("chest", "ko_mult") - 1.0) <= TOL, "pecho KO mult 1.0")
	_check(absf(f.part_coef("left_leg", "ko_mult") - 0.5) <= TOL, "pierna KO mult 0.5")
	_check(absf(f.part_coef("head", "affects_skills") - 0.6) <= TOL, "cabeza -0.6 skill")
	_check(absf(f.part_coef("right_arm", "affects_skills") - 1.0) <= TOL,
			"brazo derecho -1.0 skill (medido)")
	_check(absf(f.part_coef("left_arm", "affects_skills") - 0.25) <= TOL,
			"brazo izquierdo -0.25 skill (medido, asimetrico)")
	_check(absf(f.part_coef("stomach", "affects_move_speed") - 0.3) <= TOL,
			"estomago -0.3 velocidad (el unico del volcado)")
	_check(absf(f.part_coef("left_leg", "affects_move_speed")) <= TOL,
			"las piernas traen affects move speed 0.0 en el volcado")
	_check(f.part_flag("head", "death") and f.part_flag("head", "severance"),
			"cabeza: death y severance")
	_check(f.part_flag("chest", "death") and not f.part_flag("chest", "severance"),
			"pecho: death si, severance no")
	_check(not f.part_flag("left_arm", "death"), "un brazo no mata")

	# constantes de stun medidas
	_check(absf(f.stun_const("knockout_mult_1") - 4.0) <= TOL, "knockout mult 1 = 4")
	_check(absf(f.stun_const("knockout_mult_99") - 1.0) <= TOL, "knockout mult 99 = 1")
	_check(absf(f.stun_const("knockout_time_base") - 30.0) <= TOL, "knockout time base = 30")
	_check(absf(f.stun_const("stun_recovery_rate") - 1.0) <= TOL, "stun recovery = 1.0/s")
	_check(absf(f.stagger_threshold() - 30.0) <= TOL,
			"umbral de tambaleo = 40 x 0.75 = 30 (medido)")
	_check(absf(f.stagger_duration() - 0.6) <= TOL,
			"duracion del tambaleo = 30 s x 0.02 (provisional)")
	_check(f.ko_stun_threshold() > f.stagger_threshold(),
			"el umbral de KO por stun es mayor que el de tambaleo")


func _test_part_damage() -> void:
	print("\n-- vida por parte --")
	var f = _fighter()
	_check(absf(f.hp - f.max_hp) <= TOL, "empieza con la vida llena")
	_check(absf(_sum_parts(f) - f.hp) <= TOL, "hp = suma de las partes")

	var before_chest: float = f.part_hp("chest")
	var before_head: float = f.part_hp("head")
	var dmg := _hit(f, "chest")
	var res: Dictionary = f.take_hit(dmg, "chest")
	_check(absf(float(res.applied) - float(dmg.total)) <= TOL,
			"el pecho recibe el total del golpe")
	_check(absf(f.part_hp("chest") - (before_chest - float(dmg.total))) <= TOL,
			"la parte baja exactamente ese total")
	_check(absf(f.part_hp("head") - before_head) <= TOL, "el golpe al pecho no toca la cabeza")
	_check(String(res.part) == "chest", "el resumen dice que parte se golpeo")
	_check(absf(_sum_parts(f) - f.hp) <= TOL, "hp sigue siendo la suma")

	# una parte puede pasarse del maximo: la vida total SI baja el total exacto
	var g = _fighter()
	var head_max: float = g.part_max["head"]
	var big := _hit(g, "head")
	big["total"] = head_max + 10.0   # sobrecarga forzada de la parte
	_check(float(big.total) > head_max, "el golpe de prueba supera la vida de la cabeza")
	var res2: Dictionary = g.take_hit(big, "head")
	_check(absf(g.part_hp("head")) <= TOL, "la cabeza se queda a 0 (no negativa)")
	_check(absf(g.part_fraction("head") - 1.0) <= TOL, "la fraccion de efecto se recorta a 1")
	_check(absf(float(res2.applied) - float(big.total)) <= TOL,
			"la vida total baja el total exacto (sin recortar por parte)")

	# vida nunca negativa
	var h = _fighter()
	var lethal := _hit(h, "chest")
	lethal["total"] = 500.0
	var res3: Dictionary = h.take_hit(lethal, "chest")
	_check(absf(h.hp) <= TOL, "un golpe enorme deja la vida en 0")
	_check(absf(float(res3.applied) - F.PROVISIONAL_MAX_HP) <= TOL,
			"lo aplicado no supera la vida que habia")
	_check(not (h.hp < 0.0), "la vida nunca es negativa")

	# una parte desconocida no revienta: cae al pecho
	var k = _fighter()
	var res4: Dictionary = k.take_hit(_hit(k, "chest"), "tentaculo")
	_check(String(res4.part) == "chest", "parte desconocida -> pecho")


func _test_effects() -> void:
	print("\n-- efectos de la parte (skills y velocidad) --")
	var f = _fighter()
	_check(absf(f.attack_skill_effective() - f.attack_skill()) <= TOL,
			"sano: la skill de ataque no cambia")
	_check(absf(f.move_speed_factor() - 1.0) <= TOL, "sano: velocidad 1.0")

	# brazo que empuna (derecho) al 100 %: skill de ataque 0
	var katana := DMG.weapon_by_id(weapons, "katana")
	var arm_dmg := DMG.hit(katana, f.armor_for("right_arm"), "right_arm", 10.0, consts)
	arm_dmg["total"] = float(f.part_max["right_arm"])
	f.take_hit(arm_dmg, "right_arm")
	_check(absf(f.part_fraction("right_arm") - 1.0) <= TOL, "brazo derecho destruido")
	_check(not f.is_usable("right_arm"), "brazo que empuna: no usable (HP < 0)")
	_check(absf(f.attack_skill_effective()) <= TOL,
			"brazo que empuna deshabilitado: skill de ataque 0 (no ataca)")
	_check(not f.is_collapsed(), "un brazo no derriba (solo las piernas)")
	_check(absf(f.arm_skill_factor("left_arm") - 1.0) <= TOL,
			"el otro brazo no penaliza al que empuna")

	# brazo izquierdo al 100 %: -25 % (medido), pero no toca la skill del ataque
	var g = _fighter()
	var left_dmg := _hit(g, "left_arm")
	left_dmg["total"] = float(g.part_max["left_arm"])
	g.take_hit(left_dmg, "left_arm")
	_check(absf(g.arm_skill_factor("left_arm") - 0.75) <= TOL,
			"brazo izquierdo destruido: factor 0.75 (x0.25 medido)")
	_check(absf(g.attack_skill_effective() - g.attack_skill()) <= TOL,
			"el brazo izquierdo no cambia la skill del ataque (empuna el derecho)")

	# velocidad: estomago medido; la pierna no penaliza, se DESHABILITA (prono)
	var h = _fighter()
	_check(h.is_usable("left_leg") and not h.is_collapsed(),
			"sano: las piernas son usables y no hay derribo")
	var stomach := _hit(h, "stomach")
	stomach["total"] = float(h.part_max["stomach"])
	h.take_hit(stomach, "stomach")
	_check(absf(h.move_speed_factor() - 0.7) <= TOL,
			"estomago destruido: velocidad 0.7 (x0.3 medido)")

	var i = _fighter()
	var leg := _hit(i, "left_leg")
	leg["total"] = float(i.part_max["left_leg"])
	i.take_hit(leg, "left_leg")
	_check(not i.is_usable("left_leg"), "pierna destruida: no usable (HP < 0)")
	_check(i.is_collapsed(), "una pierna destruida derriba (collapse part)")
	_check(absf(i.move_speed_factor()) <= TOL,
			"derribado: velocidad 0.0 (no es un 0.5: el miembro se deshabilita)")
	var leg2 := _hit(i, "right_leg")
	leg2["total"] = float(i.part_max["right_leg"])
	i.take_hit(leg2, "right_leg")
	_check(absf(i.move_speed_factor()) <= TOL, "las dos piernas: sigue a 0")
	var arm_ok = _fighter()
	_check(absf(arm_ok.move_speed_factor() - 1.0) <= TOL,
			"control: sin heridas la velocidad es 1.0")

	# KO mult: la cabeza acumula el doble de aturdimiento que el pecho.
	# Las dos partes con la MISMA pieza (`armour_shek` cubre cabeza y pecho con
	# la misma clase, material y `cut into stun`), asi el corte que llega es el
	# mismo y solo cambia el `KO mult` de la parte.
	var a = _fighter()
	var b = _fighter()
	a.equip_set(["armour_shek"])
	b.equip_set(["armour_shek"])
	var da := _hit(a, "head")
	var db := _hit(b, "chest")
	_check(absf(float(da.get("cut", 0.0)) - float(db.get("cut", 0.0))) <= TOL,
			"control: cabeza y pecho reciben el mismo corte con la misma pieza")
	_check(absf(a.stun_for(da, "head") - 2.0 * b.stun_for(db, "chest")) <= TOL,
			"KO mult: la cabeza aturde el doble que el pecho")

	# knockout mult por toughness (medido 4 -> 1)
	var tough = F.new("T", "katana", "", {"toughness2": 99.0}, 100.0, 1)
	var soft = F.new("S", "katana", "", {"toughness2": 1.0}, 100.0, 1)
	_check(absf(tough.ko_skill_factor() - 1.0) <= TOL, "toughness 99: knockout mult 1.0")
	_check(absf(soft.ko_skill_factor() - 4.0) <= TOL, "toughness 1: knockout mult 4.0")
	_check(_fighter().ko_skill_factor() > 1.0, "toughness media: entre 1 y 4")


func _test_severance_death() -> void:
	print("\n-- banderas severance / death (sin gore) --")
	var f = _fighter()
	var head := _hit(f, "head")
	head["total"] = float(f.part_max["head"]) + 1.0   # destruye la cabeza
	f.take_hit(head, "head")
	_check(f.is_severed("head"), "cabeza destruida: bandera severance")
	_check(f.is_dead(), "cabeza destruida: bandera death -> muerto")
	_check(f.is_ko(), "un muerto esta fuera de combate")

	var g = _fighter()
	var leg := _hit(g, "right_leg")
	leg["total"] = float(g.part_max["right_leg"])
	var res: Dictionary = g.take_hit(leg, "right_leg")
	_check(bool(res.severed), "pierna destruida: severance")
	_check(not g.is_dead(), "una pierna no mata")
	_check(not g.is_ko(), "una pierna no deja KO por si sola")

	var h = _fighter()
	var chest := _hit(h, "chest")
	chest["total"] = float(h.part_max["chest"])
	h.take_hit(chest, "chest")
	_check(h.is_dead(), "pecho destruido: death")
	_check(not h.is_severed("chest"), "el pecho no tiene severance (medido)")

	var i = _fighter()
	var arm := _hit(i, "left_arm")
	arm["total"] = float(i.part_max["left_arm"])
	i.take_hit(arm, "left_arm")
	_check(not i.is_dead(), "un brazo amputado no mata")


func _test_stun() -> void:
	print("\n-- aturdimiento, tambaleo y KO --")
	var f = _fighter()
	_check(absf(f.stun) <= TOL and not f.is_staggered(), "empieza sin aturdimiento")

	var dmg := _hit(f, "chest")
	var cis := DMG.cut_into_stun(f.armor_for("chest"), "chest")
	var base := float(dmg.get("stun", float(dmg.cut) * cis))
	_check(cis > 0.0, "el pecho lo cubre una pieza con cut into stun > 0 (%.2f)" % cis)
	var expected := base * f.part_coef("chest", "ko_mult") * f.ko_skill_factor()
	var res: Dictionary = f.take_hit(dmg, "chest")
	_check(absf(float(res.stun_gain) - expected) <= TOL,
			"stun del golpe = cut_into_stun x KO mult x knockout mult (%.2f)" % expected)
	_check(absf(f.stun - expected) <= TOL, "el aturdimiento se acumula")

	# repetir hasta cruzar el umbral
	var hits := 1
	var staggered_at := -1
	while not f.is_staggered() and hits < 50:
		var r: Dictionary = f.take_hit(_hit(f, "chest"), "chest")
		hits += 1
		if bool(r.staggered):
			staggered_at = hits
	_check(staggered_at > 0, "el aturdimiento cruza el umbral y tambalea (golpe %d)"
			% staggered_at)
	_check(f.is_staggered(), "queda aturdido")
	_check(absf(f.stagger_timer - f.stagger_duration()) <= TOL,
			"el tambaleo dura knockout_time_base x escala (%.2fs)" % f.stagger_duration())
	_check(f.stun < f.stagger_threshold(), "el golpe gasta el tambaleo que provoca")

	# aturdido no puede bloquear
	_check(not f.block_roll(10.0, consts), "aturdido: la tirada de bloqueo falla")
	_check(absf(f.last_block_chance) <= TOL, "aturdido: probabilidad de bloqueo 0")

	# se recupera con el tiempo (stun recovery rate medido)
	var stun_before: float = f.stun
	f.tick(0.1)
	_check(f.stun < stun_before, "tick recupera aturdimiento (stun recovery rate)")
	f.tick(f.stagger_duration())
	_check(not f.is_staggered(), "tras la duracion ya no esta aturdido")
	f.tick(100.0)
	_check(absf(f.stun) <= TOL, "el aturdimiento se recupera del todo")

	# KO por el segundo umbral: vida de sobra para que no caiga por dano ni por
	# la bandera `death` antes de que el acumulado llegue al umbral de KO, y una
	# pieza de cabeza (sin `cut into stun` no hay stun: es la via de la armadura).
	# El KO por stun esta APAGADO por defecto (`ENABLE_STUN_KO`, carril AE): para
	# medir el prototipo hay que encenderlo en la instancia.
	var g = _fighter("retired_soldier", 2000.0)
	g.equip_set(["armoured_hood"])
	_check(not g.armor_for("head").is_empty(), "control: la cabeza tiene pieza")
	g.stun_ko_enabled = true
	var ko_hit := 0
	while not g.is_ko() and ko_hit < 100:
		g.take_hit(_hit(g, "head"), "head")
		ko_hit += 1
	_check(g.ko_by_stun, "con `stun_ko_enabled` el 2.º umbral deja KO")
	_check(g.is_ko(), "is_ko() cierto por aturdimiento")
	_check(g.hp > 0.0, "el KO por aturdimiento NO vacia la vida (queda cuerpo)")
	_check(g.ko_buildup >= g.ko_stun_threshold() - TOL, "el acumulado paso el umbral de KO")
	_check(g.ko_duration() > g.stagger_duration(),
			"el KO dura mas que un tambaleo")
	_check(absf(g.ko_duration() - 75.0) <= TOL,
			"el KO mide 75 s (blunt damage 99 x 0.75), no knockout time base")

	# ... y con el interruptor por defecto (apagado) el mismo acumulado NO tumba:
	# la derrota tiene que venir de la vida o de una parte mortal
	var h = _fighter("retired_soldier", 2000.0)
	h.equip_set(["armoured_hood"])
	_check(not h.stun_ko_enabled, "por defecto el KO por stun esta apagado")
	var hits_off := 0
	while h.ko_buildup < h.ko_stun_threshold() and hits_off < 100:
		h.take_hit(_hit(h, "head"), "head")
		hits_off += 1
	_check(h.ko_buildup >= h.ko_stun_threshold(), "el acumulado pasa el umbral igual")
	_check(not h.ko_by_stun, "pero no hay KO por stun")
	_check(not h.is_ko(), "sigue en pie con vida de sobra")
	_check(h.is_staggered() or h.stun < h.stagger_threshold(),
			"el tambaleo (interrupcion) sigue funcionando")

	# el stun de un golpe bloqueado escala con el dano que se aplica (AE §5.1)
	var fb = _fighter()
	var clean := _hit(fb, "chest")
	var blocked: Dictionary = F.scale_damage(clean, F.PROVISIONAL_BLOCK_DAMAGE_MULT)
	var s_clean: float = fb.stun_for(clean, "chest")
	var s_blocked: float = fb.stun_for(blocked, "chest")
	_check(s_clean > 0.0, "control: el golpe limpio acumula stun (%.2f)" % s_clean)
	_check(s_blocked <= s_clean * F.PROVISIONAL_BLOCK_DAMAGE_MULT + TOL,
			"el stun del bloqueo es <= el 25 %% del limpio (%.3f <= %.3f)" % [
				s_blocked, s_clean * F.PROVISIONAL_BLOCK_DAMAGE_MULT])
	_check(absf(float(blocked.get("stun", 0.0))
			- float(clean.get("stun", 0.0)) * F.PROVISIONAL_BLOCK_DAMAGE_MULT) <= TOL,
			"`scale_damage` escala tambien el campo `stun`")
	_check(absf(s_blocked - s_clean * F.PROVISIONAL_BLOCK_DAMAGE_MULT) <= TOL,
			"y `stun_for` da exactamente el 25 % (no el 100 % de antes)")


func _test_reset() -> void:
	print("\n-- reset limpia partes y stun --")
	var f = _fighter()
	f.take_hit(_hit(f, "right_arm"), "right_arm")
	f.take_hit(_hit(f, "left_leg"), "left_leg")
	while not f.is_staggered():
		f.take_hit(_hit(f, "chest"), "chest")
	_check(f.hp < f.max_hp and f.is_staggered(), "estado sucio antes del reset")

	f.reset()
	_check(absf(f.hp - f.max_hp) <= TOL, "reset devuelve la vida")
	_check(absf(f.stun) <= TOL and absf(f.ko_buildup) <= TOL, "reset limpia el aturdimiento")
	_check(not f.is_staggered() and absf(f.stagger_timer) <= TOL, "reset quita el tambaleo")
	_check(not f.ko_by_stun and not f.is_ko(), "reset quita el KO por stun")
	var clean := true
	for part in F.PARTS:
		if float(f.part_damage[part]) > TOL or f.is_severed(part):
			clean = false
	_check(clean, "reset limpia el dano y las banderas de todas las partes")
	_check(absf(_sum_parts(f) - f.max_hp) <= TOL, "tras reset cada parte esta llena")


func _test_timeline_stagger() -> void:
	print("\n-- STAGGER en la linea de tiempo --")
	var tech := DATA.by_id(techs, "Cut left")
	var tl = TL.new(tech)
	var counter := {"impacts": 0}
	tl.impact.connect(func(_i): counter.impacts += 1)
	tl.start()
	var guard := 0
	while tl.t < float(tech.phases.hesitate_s) + 0.05 and guard < 10000:
		tl.advance(STEP)
		guard += 1
	_check(tl.state == TL.State.SWING, "la tecnica estaba en swing")
	_check(tl.interrupt(), "interrupt() corta la tecnica")
	_check(tl.state == TL.State.STAGGER, "el estado pasa a STAGGER")
	for i in 600:
		tl.advance(STEP)
	_check_eq(float(counter.impacts), 0.0, "una tecnica interrumpida no emite impacto")
	_check(not tl.interrupt(), "interrumpir dos veces devuelve false")
	_check(not tl.feint(), "interrumpido: tampoco se puede amagar")
	_check(not tl.cancel(), "interrumpido: tampoco se puede cancelar")


func _test_limb() -> void:
	print("\n-- limb de la tecnica (dato del carril X, mapeo derivado) --")
	var bad := []
	var not4 := []
	for t in techs:
		var limbs = t.get("limbs", null)
		if not (limbs is Array) or (limbs as Array).size() != 2:
			bad.append(String(t.get("id", "?")))
			continue
		for v in limbs:
			if not (v is int or v is float) or int(v) < 0 or int(v) > DATA.NO_LIMB:
				bad.append(String(t.get("id", "?")))
		if DATA.limb_for_hit(t, 1) != DATA.NO_LIMB \
				or DATA.limb_for_hit(t, 2) != DATA.NO_LIMB:
			not4.append(String(t.get("id", "")))
	_check(bad.is_empty(), "las %d tecnicas traen limbs [1,2] en 0..4: %s" % [
			techs.size(), "todas" if bad.is_empty() else ", ".join(bad)])
	_check(not4.size() == 11,
			"11 tecnicas restringen parte (limb != 4): %d" % not4.size())
	_check(DATA.LIMB_PARTS.size() == 4, "el mapa derivado limb->parte tiene 4 entradas")
	_check(DATA.part_for_limb(0) == "left_arm", "limb 0 -> brazo izquierdo")
	_check(DATA.part_for_limb(1) == "right_arm", "limb 1 -> brazo derecho")
	_check(DATA.part_for_limb(2) == "left_leg", "limb 2 -> pierna izquierda")
	_check(DATA.part_for_limb(3) == "right_leg", "limb 3 -> pierna derecha")
	_check(DATA.part_for_limb(DATA.NO_LIMB) == "",
			"limb 4 -> sin parte (default medido del loader)")
	_check(DATA.part_for_limb(-1) == "" and DATA.part_for_limb(9) == "",
			"limb fuera de 0..4 -> sin parte")

	# evidencia del mapeo, sacada de los nombres medidos
	_check(DATA.part_for_hit(DATA.by_id(techs, "ma shotei L"), 1) == "left_arm",
			"'ma shotei L' -> brazo izquierdo (el nombre dice L)")
	_check(DATA.part_for_hit(DATA.by_id(techs, "ground attack R"), 1) == "right_arm",
			"'ground attack R' -> brazo derecho")
	_check(DATA.part_for_hit(DATA.by_id(techs, "ma kicklow"), 1) == "left_leg",
			"'ma kicklow' -> pierna izquierda (es una patada, no un brazo)")

	# variantes: la 1 y la 2 pueden pedir partes distintas
	var dp := DATA.by_id(techs, "ma Double punch high")
	_check(DATA.limb_for_hit(dp, 1) == 0 and DATA.limb_for_hit(dp, 2) == 1,
			"'ma Double punch high': variante 1 = 0, variante 2 = 1")
	_check(DATA.limb_for_hit(dp, 3) == 1,
			"un hit_index fuera de rango se recorta a la ultima variante")
	_check(DATA.part_for_hit(DATA.by_id(techs, "Cut left"), 1) == "",
			"'Cut left' no restringe parte (limb 4)")


func _test_blood() -> void:
	print("\n-- sangre (KO medido de Kenshi) --")
	var f = _fighter()
	_check(absf(f.blood - f.blood_max()) <= TOL, "arranca con la sangre llena (%.0f)"
			% f.blood_max())
	_check(absf(f.blood_max() - 150.0) <= TOL, "humano: 150 de sangre (RACE.max blood)")
	_check(absf(f.race_bleed_mult() - 1.0) <= TOL, "humano: bleed rate racial x1.0")
	_check(absf(f.bleed_rate) <= TOL, "sin heridas no sangra")
	_check(absf(f.blood_loss_accum) <= TOL, "sin heridas no ha perdido sangre")
	_check(not f.ko_by_blood, "no empieza desangrado")

	# el reloj sin heridas: no sangra y se queda en el maximo
	f.tick(10.0)
	_check(absf(f.blood - f.blood_max()) <= TOL, "10 s sin heridas: la sangre no baja")

	# un golpe normal pierde un poco (immediate blood loss) y se recupera
	var dmg := _hit(f, "chest")
	var before: float = f.blood
	var res: Dictionary = f.take_hit(dmg, "chest", 1.2)
	_check(float(res.blood_loss) > 0.0, "un golpe pierde algo de sangre (%.2f)"
			% float(res.blood_loss))
	_check(f.blood < before, "la sangre baja con el golpe")
	f.tick(20.0)
	_check(f.blood >= before - TOL or absf(f.blood - f.blood_max()) <= TOL,
			"sin miembros destruidos la sangre se recupera")

	# miembro destruido: sangrado continuo
	var g = _fighter()
	var leg := _hit(g, "left_leg")
	leg["total"] = float(g.part_max["left_leg"]) + 1.0
	g.take_hit(leg, "left_leg")
	_check(g.is_severed("left_leg"), "control: la pierna queda destruida")
	_check(g.bleed_weight() > 0.0, "una parte destruida pesa para el sangrado (%.4f)"
			% g.bleed_weight())
	_check(g.bleed_rate > 0.0, "y el luchador sangra (%.2f/s)" % g.bleed_rate)
	var blood_before: float = g.blood
	var rate: float = g.bleed_rate
	g.tick(10.0)
	_check(g.blood < blood_before, "10 s sangrando bajan la sangre")
	_check(absf((blood_before - g.blood) - rate * 10.0) <= 0.15,
			"baja a la tasa medida (%.2f esperado, %.2f real)" % [
				rate * 10.0, blood_before - g.blood])

	# `bleed mult` del arma: katana 1.2 > maza 0.3
	var kat = _fighter()
	var club = _fighter()
	var kd := _hit(kat, "left_leg")
	kd["total"] = float(kat.part_max["left_leg"]) + 1.0
	kat.take_hit(kd, "left_leg", 1.2)
	club.take_hit(kd, "left_leg", 0.3)
	_check(kat.bleed_rate > club.bleed_rate,
			"la katana (1.2) sangra mas que la maza (0.3): %.2f > %.2f" % [
				kat.bleed_rate, club.bleed_rate])
	_check(absf(kat.bleed_rate / maxf(0.0001, club.bleed_rate) - 4.0) <= 0.05,
			"la tasa escala con `bleed mult` (1.2 / 0.3 = 4)")

	# mas heridas = mas sangrado
	var h = _fighter()
	h.take_hit(leg, "left_leg", 1.2)
	var one_wound: float = h.bleed_rate
	var leg2 := _hit(h, "right_leg")
	leg2["total"] = float(h.part_max["right_leg"]) + 1.0
	h.take_hit(leg2, "right_leg", 1.2)
	_check(h.bleed_rate > one_wound, "la segunda herida acelera el sangrado (%.2f > %.2f)"
			% [h.bleed_rate, one_wound])

	# umbral -25 -> KO por sangre de 75 s + heridas, sin tocar la vida
	var k = _fighter()
	k.take_hit(leg, "left_leg", 1.2)
	var hp_before: float = k.hp
	var dur: float = k.blood_ko_duration()
	_check(dur >= 75.0, "la duracion del KO es 75 s + heridas (%.1f)" % dur)
	k.blood = -24.9
	k.tick(0.5)
	_check(k.ko_by_blood, "cruzar -25 deja KO por sangre")
	_check(k.is_ko(), "is_ko() cierto por sangre")
	_check(absf(k.hp - hp_before) <= TOL, "el KO por sangre NO toca la vida (%.1f)" % k.hp)
	_check(absf(k.blood_ko_timer - dur) <= 1.0, "el temporizador es 75 s + heridas (%.1f)"
			% k.blood_ko_timer)
	_check(k.blood <= -25.0, "la sangre esta por debajo del umbral (%.1f)" % k.blood)
	_check(is_finite(k.blood) and is_finite(k.bleed_rate), "sin NaN/inf")
	# se despierta al agotarse el temporizador (con la herida cerrada: si sigue
	# sangrando, el motor volveria a tumbarle, y aqui tambien)
	k.part_damage["left_leg"] = 0.0
	k.bleed_rate = 0.0
	k.tick(k.blood_ko_timer + 0.1)
	_check(not k.ko_by_blood, "al agotarse el temporizador se despierta")
	_check(k.blood >= -25.0 + 0.4, "se despierta estabilizado por encima del umbral")

	# un golpe que mata por vida no se confunde con sangre
	var m = _fighter()
	var lethal := _hit(m, "chest")
	lethal["total"] = 500.0
	m.take_hit(lethal, "chest", 1.2)
	_check(m.is_ko() and not m.ko_by_blood, "KO por vida != KO por sangre")

	# reset limpia la sangre
	var n = _fighter()
	n.take_hit(leg, "left_leg", 1.2)
	n.tick(30.0)
	n.reset()
	_check(absf(n.blood - n.blood_max()) <= TOL, "reset devuelve la sangre")
	_check(absf(n.blood_loss_accum) <= TOL, "reset limpia la sangre perdida")
	_check(not n.ko_by_blood and absf(n.blood_ko_timer) <= TOL,
			"reset quita el KO por sangre")
	_check(absf(n.bleed_rate) <= TOL, "reset corta el sangrado")


func _test_arena() -> void:
	print("\n-- arena: partes, STUN y corte del atacante --")
	var arena = ARENA.instantiate()
	root.add_child(arena)
	await process_frame
	if arena.tl == null:
		_fail("la arena no arranco su tecnica")
		return
	var tech := DATA.by_id(techs, "Cut left")
	arena.selector = FixedSelector.new(tech)
	arena.p2_block = false
	arena.f2.reset()
	arena.f1.reset()
	arena.f2.skills["defence"] = 1.0        # 0 % de bloqueo
	arena.hit_index = 0
	arena._new_attack()
	_check(String(arena.PART_CYCLE[0]) == "chest",
			"la rotacion empieza por el pecho (determinista)")
	_check(arena.f2.last_block_chance == 0.0, "con defence 1 no bloquea")

	var hp_before: float = arena.f2.hp
	arena.tl.advance(float(tech.phases.impact_s) + 0.01)
	_check(arena.hit_index == 1, "un impacto consume una parte de la rotacion")
	var katana: Dictionary = arena.f1.weapon   # la arena equipa una INSTANCIA (grada de demo)
	var expected := DMG.hit(katana, arena.f2.armor_for("chest"), "chest",
			arena.f1.attack_skill_effective(), arena.consts)
	_check(absf((hp_before - arena.f2.hp) - float(expected.total)) <= TOL,
			"el impacto aplica el Damage.hit de esa parte")
	_check(arena.f2.part_damage["chest"] > 0.0, "el dano quedo en el pecho")
	_check(absf(arena.f2.part_damage["head"]) <= TOL, "la cabeza sigue intacta")
	_check(arena.hud.text.contains("P2:"), "el HUD muestra la vida por zona")

	# la rotacion pasa a la cabeza, y el HUD la nombra
	arena._new_attack()
	arena._on_impact(1)
	_check(arena.f2.part_damage["head"] > 0.0, "el segundo golpe va a la cabeza")
	_check(arena.status.contains("cab"), "el HUD nombra la parte golpeada (%s)"
			% arena.status)

	# un aturdido no puede bloquear aunque el jugador fuerce B
	arena.p2_block = true
	arena.f2.stagger_timer = arena.f2.stagger_duration()
	arena._new_attack()
	_check(not bool(arena.tl.blocked), "aturdido: no bloquea ni con B forzado")
	_check(arena.f2.last_block_chance == 0.0, "aturdido: el HUD vera bloqueo 0 %")
	arena.p2_block = false

	# atacante aturdido: su tecnica se interrumpe en seco
	arena.f2.reset()
	arena.ko_timer = 0.0
	arena.hit_index = 0
	arena._new_attack()
	arena.f1.stagger_timer = 1.0
	arena._process(0.01)
	_check(arena.tl != null and arena.tl.state == TL.State.STAGGER,
			"el atacante aturdido ve su tecnica interrumpida")
	_check(arena.status.contains("ATURDIDO"), "el HUD avisa del aturdimiento (%s)"
			% arena.status)
	arena.f1.reset()

	# `limb` de la tecnica manda: `ma Double punch high` = [0, 1]
	var dp := DATA.by_id(techs, "ma Double punch high")
	arena.selector = FixedSelector.new(dp)
	arena.f2.reset()
	arena.f1.reset()
	arena.ko_timer = 0.0
	arena.hit_index = 0
	arena._new_attack()
	arena._on_impact(1)
	_check(arena.last_part_from_limb and arena.last_limb == 0,
			"el primer impacto usa el `limb` 0 de la tecnica")
	_check(arena.f2.part_damage["left_arm"] > 0.0,
			"con limb 0 el golpe cae en el brazo izquierdo")
	_check(arena.status.contains("(limb 0)"), "el HUD dice de donde sale la parte (%s)"
			% arena.status)
	arena._on_impact(2)
	_check(arena.last_limb == 1 and arena.f2.part_damage["right_arm"] > 0.0,
			"el segundo impacto usa la variante 2 (limb 1 -> brazo derecho)")

	# `limb` 4 (sin parte concreta) vuelve al ciclo, documentado
	arena.selector = FixedSelector.new(tech)
	arena.f2.reset()
	arena.ko_timer = 0.0
	arena.hit_index = 0
	arena._new_attack()
	arena._on_impact(1)
	_check(not arena.last_part_from_limb, "limb 4 no restringe la parte")
	_check(arena.status.contains("(ciclo)"), "el HUD marca el fallback al ciclo (%s)"
			% arena.status)
	_check(arena.f2.part_damage["chest"] > 0.0, "el fallback empieza por el pecho")

	# brazo del arma destruido: el ataque NO arranca (AE §5.2)
	arena.f1.reset()
	arena.f2.reset()
	arena.ko_timer = 0.0
	_check(arena.p1_can_attack(), "control: con el brazo sano P1 puede atacar")
	var arm := DMG.hit(katana, arena.f1.armor_for("right_arm"), "right_arm",
			50.0, arena.consts)
	arm["total"] = float(arena.f1.part_max["right_arm"])
	arena.f1.take_hit(arm, "right_arm")
	_check(not arena.p1_can_attack(), "brazo que empuna destruido: no puede atacar")
	arena.tl = null
	arena._new_attack()
	_check(arena.tl == null, "`_new_attack` no arranca la tecnica")
	_check(arena.status.contains("brazo inutilizado"),
			"el HUD lo dice (%s)" % arena.status)
	arena.f1.reset()
	_check(arena.p1_can_attack(), "curado, vuelve a poder atacar")


func _check(cond: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _check_eq(got: float, want: float, label: String) -> void:
	_check(absf(got - want) <= TOL, "%s (%.3f)" % [label, got])


func _fail(label: String) -> void:
	print("  [XX] " + label)
	failures += 1
