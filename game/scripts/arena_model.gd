extends Node3D
## Arena M0 con el MODELO low-poly propio (blender/make_m0_mannequin.py) y
## combate minimo con consecuencias (M2).
##
##   re game -Play -Model        (o: godot --path game scenes/arena_model.tscn)
##
##   ESP : atacar (tecnica por pesos)    C : AMAGAR    B : bloquear a mano
##   ESC : salir
##
## AMAGO: `C` solo aborta dentro de la ventana medida `[0, hesitate_s)`. Ahi el
## arma aun no esta comprometida: no hay impacto, no hay dano y vuelve a idle con
## una recuperacion corta (FEINT_RECOVERY). Pasado `hesitate_s` la tecnica esta
## comprometida y `C` NO aborta: el golpe sigue. Ver `docs/m2-combate.md`.
##
## La pose sale de un CLIP DE HUESO real (`bone_clip.gd` sagital o
## `clip_lateral.gd` lateral) reproducido por un AnimationPlayer, ya retimeado a
## los tiempos medidos de la tecnica. `ClipSelector` elige el clip por tecnica
## (los cortes laterales/cruzados usan el de barrido; el resto el sagital) y el
## HUD anota cual se esta viendo. Antes se muestreaban angulos y se aplicaban a
## mano con `BonePose` mas dos constantes de signo (ARM_SIGN / ELBOW_SIGN) que
## habia que ajustar a ojo; ya no hacen falta: los clips se validan en
## `test_bone_clip.gd`, `test_clip_lateral.gd` y `test_clip_selector.gd`.
##
## Cada luchador tiene su propio AnimationPlayer:
##   p1  "idle" (pose de reposo) y "swing" (golpe de la tecnica en curso)
##   p2  "idle" siempre (todavia no ataca)
##
## COMBATE (M2): el golpe ya no es solo hit-stop. Al iniciar la tecnica se tira
## el bloqueo del rival con `Damage.block_chance` (skills medidas de
## `stat_presets.json`); si no bloquea, en el impacto se aplica `Damage.hit()` a
## UNA PARTE del cuerpo (vida por zona, `type_16`) y baja su vida; si bloquea, en
## el clash entra el mismo golpe escalado por el factor PROVISIONAL de
## `fighter.gd`. La parte la manda el `limb` de la variante de la tecnica (0..3,
## medido por el carril X); con 4 (sin parte) se cae a `PART_CYCLE`.
## Cada golpe puede acumular aturdimiento (PROTOTIPO): al pasar el umbral el
## rival queda STUN (no puede bloquear) y al segundo umbral cae KO. A 0 de vida
## (o cabeza/pecho destruidos) hay KO/muerte, pose de caida y reinicio a los
## ~2 s (el KO real medido son 75 s). Lo que sigue siendo provisional esta en
## `docs/m2-combate.md`.

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const SEL := preload("res://scripts/technique_selector.gd")
const CS := preload("res://scripts/clip_selector.gd")
const DMG := preload("res://scripts/damage.gd")
const F := preload("res://scripts/fighter.gd")

const MODEL_PATH := "res://assets/models/m0_mannequin.glb"
const HIT_STOP := 0.10
const KO_RESET_DELAY := 2.0
## Recuperacion tras un amago: PROVISIONAL. Kenshi no expone cuanto cuesta
## amagar; 0.25 s es mas corto que cualquier tecnica de katana (playback 0.69 s
## en `Cut left`) y deja volver a atacar antes que si el golpe hubiera salido.
const FEINT_RECOVERY := 0.25

## Fallback de parte cuando la tecnica no la restringe: `limb` de la variante
## manda cuando es 0..3 (medido, carril X); con 4 (sin parte concreta, 33 de las
## 44) se rota por esta lista, determinista y documentada. No hay tirada de parte
## en el motor (`docs/m1-formula-ghidra-3.md` §3.1).
const PART_CYCLE := ["chest", "head", "right_arm", "stomach", "left_leg",
		"left_arm", "right_leg"]

## Plantillas `STATS` medidas (data/stat_presets.json). p1 pega con katana 50 y
## defiende 10; p2 defiende 25: la tirada de bloqueo sale ~32 %.
const P1_PRESET := "ninja_40"
const P2_PRESET := "retired_soldier"
const P1_WEAPON := "katana"
const P2_WEAPON := "katana"

var techs: Array = []
var selector
var tl
var anim: Animation
## Clip que se esta reproduciendo: "sagital" o "lateral" (lo elige el selector).
var clip_kind := "sagital"
var p1: Dictionary
var p2: Dictionary
var f1
var f2
var consts: Dictionary
var hud: Label
var hit_stop := 0.0
var p2_block := false
var ko_timer := 0.0
var feint_timer := 0.0
## Indice de la rotacion de partes (`PART_CYCLE`), por golpe que se cobra.
var hit_index := 0
## De donde salio la ultima parte golpeada: `limb` de la tecnica o el ciclo.
var last_part_from_limb := false
var last_limb := -1
var status := ""


func _ready() -> void:
	techs = DATA.load_all()
	if techs.is_empty():
		push_error("arena_model: sin combat.json")
	selector = SEL.new(techs, 777)
	consts = DMG.load_constants()
	_build_scene()
	_new_attack()


func _build_scene() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	light.light_energy = 1.2
	add_child(light)

	var ground := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(20, 0.2, 20)
	ground.mesh = box
	ground.position = Vector3(0, -0.1, 0)
	add_child(ground)

	var cam := Camera3D.new()
	cam.position = Vector3(2.2, 2.0, 3.4)
	add_child(cam)
	cam.look_at(Vector3(0, 1.1, 0))
	cam.make_current()

	p1 = _spawn_fighter(Color(0.85, 0.35, 0.25), Vector3(-0.9, 0, 0), -PI / 2.0)
	p2 = _spawn_fighter(Color(0.25, 0.65, 0.35), Vector3(0.9, 0, 0), PI / 2.0)

	var presets := F.load_presets()
	f1 = F.new("P1", P1_WEAPON, "", F.preset_values(P1_PRESET, presets),
			F.PROVISIONAL_MAX_HP, 101)
	# el rival conserva su propio dado: la tirada de bloqueo es reproducible
	f2 = F.new("P2", P2_WEAPON, "", F.preset_values(P2_PRESET, presets),
			F.PROVISIONAL_MAX_HP, 202)
	# armadura POR PIEZAS: set por defecto (head/body/legs/feet/shirt), 5 piezas
	# reales de armors.json; cada parte usa la que la cubre (`armor_for`)
	f1.equip_default_set()
	f2.equip_default_set()

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 18)
	layer.add_child(hud)
	_refresh_hud()


func _spawn_fighter(color: Color, pos: Vector3, yaw: float) -> Dictionary:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	add_child(root)

	var scene: PackedScene = load(MODEL_PATH)
	var model: Node3D = scene.instantiate()
	root.add_child(model)

	var sk := _find_skeleton(model)
	var ap := AnimationPlayer.new()
	model.add_child(ap)

	var f := {
		"root": root,
		"model": model,
		"skeleton": sk,
		"ap": ap,
		"skel_path": String(model.get_path_to(sk)) if sk else "",
	}
	if sk:
		var idle := CS.idle_animation(sk, f.skel_path)
		_install(ap, "idle", idle)
		_install(ap, "swing", idle)
		ap.play("idle")

	# aro de color a los pies para distinguir p1/p2
	var ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.38
	cyl.bottom_radius = 0.38
	cyl.height = 0.02
	ring.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	ring.material_override = mat
	ring.position.y = 0.01
	root.add_child(ring)
	return f


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for c in node.get_children():
		var hit := _find_skeleton(c)
		if hit != null:
			return hit
	return null


## Mete una animacion en la libreria por defecto del AnimationPlayer
## (en Godot 4 `AnimationPlayer.add_animation` ya no existe).
func _install(ap: AnimationPlayer, anim_name: String, a: Animation) -> void:
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(anim_name):
		lib.remove_animation(anim_name)
	lib.add_animation(anim_name, a)


func _new_attack() -> void:
	var tech: Dictionary = selector.pick("katanas", 1.8, 50.0)
	if tech.is_empty():
		push_error("arena_model: ninguna tecnica valida para katanas")
		return
	var clip := CS.build(p1.skeleton, p1.skel_path, tech)
	anim = clip.anim
	clip_kind = String(clip.clip)
	if not bool(clip.valid):
		push_warning("arena_model: retimer invalido para " + String(tech.get("id", "?")))
	_install(p1.ap, "swing", anim)
	p1.ap.play("swing")
	p1.ap.seek(0.0, true)

	# Tirada de bloqueo del rival con las skills medidas. B (block_p2) la fuerza
	# al 100 % para poder mirar el clash a mano. Un rival aturdido no bloquea.
	var blocked := false
	if f2.is_staggered():
		blocked = false
		f2.last_block_chance = 0.0
	elif p2_block:
		blocked = true
		f2.last_block_chance = 100.0
	else:
		blocked = f2.block_roll(f1.attack_skill_effective(), consts)

	tl = TL.new(tech)
	tl.blocked = blocked
	tl.impact.connect(_on_impact)
	tl.clash.connect(_on_clash)
	tl.phase_changed.connect(_on_phase)
	tl.start()


func _on_phase(ph: String) -> void:
	if tl == null:
		return
	status = "%s [%s] | %s  t=%.3fs  (bloqueo rival %.0f%%)" % [
		tl.tech.id, clip_kind, ph, tl.t, f2.last_block_chance]
	_refresh_hud()


func _on_impact(_hit: int) -> void:
	hit_stop = HIT_STOP
	# Si el golpe esta bloqueado el dano lo cobra el clash, no el impacto: en 3
	# tecnicas medidas el impacto cae ANTES del clash (`ground attack L/R`,
	# `ma headbutt`) y sin esta guarda el mismo golpe pegaba dos veces.
	# Un amago (o una cancelacion/aturdimiento) tampoco hace dano.
	if tl == null or tl.state in [TL.State.FEINT, TL.State.CANCELLED,
			TL.State.STAGGER] or tl.blocked or not _round_live():
		return
	var part := _hit_part(_hit)
	var dmg: Dictionary = DMG.hit(f1.weapon, f2.armor_for(part), part,
			f1.attack_skill_effective(), consts)
	var res: Dictionary = f2.take_hit(dmg, part)
	status = "%s [%s] | IMPACTO %s [%s]%s  -%.1f  (P2 %s)  t=%.3fs%s" % [
		tl.tech.id, clip_kind, _part_label(part), f2.armor_id_for(part),
		_part_source(), float(res.applied), f2.hp_text(), tl.t, _hit_notes(res)]
	_check_ko()


func _on_clash() -> void:
	hit_stop = HIT_STOP
	var dir: Vector3 = (p1.root.position - p2.root.position).normalized()
	p1.root.position += dir * 0.25
	p2.root.position -= dir * 0.25
	if tl == null or not _round_live():
		return
	# El bloqueo no anula el golpe: entra el mismo `Damage.hit()` escalado por el
	# factor PROVISIONAL de fighter.gd, en la parte que tocaba.
	var part := _hit_part(1)
	var dmg: Dictionary = DMG.hit(f1.weapon, f2.armor_for(part), part,
			f1.attack_skill_effective(), consts)
	var reduced: Dictionary = F.scale_damage(dmg, F.PROVISIONAL_BLOCK_DAMAGE_MULT)
	var res: Dictionary = f2.take_hit(reduced, part)
	status = "%s [%s] | CLASH %s [%s]%s  -%.1f  (bloqueo, P2 %s)  t=%.3fs%s" % [
		tl.tech.id, clip_kind, _part_label(part), f2.armor_id_for(part),
		_part_source(), float(res.applied), f2.hp_text(), tl.t, _hit_notes(res)]
	_check_ko()


## Parte del golpe `hit_index` (1 = primer impacto, 2 = segundo). Manda la
## tecnica: `limb` de esa variante (medido, carril X) restringe la parte. Si trae
## 4 (sin parte concreta, 33 de las 44 tecnicas) o no trae nada, se cae a la
## rotacion determinista `PART_CYCLE` (fallback documentado: el motor resuelve la
## parte con una virtual que no se localizo).
func _hit_part(hit_index: int) -> String:
	var limb := DATA.NO_LIMB
	var part := ""
	if tl != null:
		limb = DATA.limb_for_hit(tl.tech, hit_index)
		part = DATA.part_for_limb(limb)
	var fallback := _next_part()   # la rotacion avanza siempre, use o no `limb`
	last_part_from_limb = part != ""
	if last_part_from_limb:
		last_limb = limb
		return part
	last_limb = -1
	return fallback


## Sufijo del HUD: de donde salio la parte ("(limb 0)" o "(ciclo)").
func _part_source() -> String:
	if last_part_from_limb:
		return "  (limb %d)" % last_limb
	return "  (ciclo)"


## Parte del golpe en curso: rotacion determinista (no hay tirada en el motor).
func _next_part() -> String:
	var part := String(PART_CYCLE[hit_index % PART_CYCLE.size()])
	hit_index += 1
	return part


func _part_label(part: String) -> String:
	return String(F.PART_SHORT.get(part, part))


## Cola para el HUD: amputacion o muerte que haya provocado el golpe.
func _hit_notes(res: Dictionary) -> String:
	var notes := ""
	if bool(res.get("severed", false)):
		notes += "  SEVERED"
	if bool(res.get("dead", false)):
		notes += "  MUERTO"
	return notes


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("block_p2"):
		p2_block = not p2_block
		status = "bloqueo forzado de P2: %s" % ("si" if p2_block else "no (tirada)")
		_refresh_hud()
	elif event.is_action_pressed("cancel_p1"):
		# C = amagar. Fuera de la ventana NO aborta: la tecnica sigue y golpea.
		try_feint()
	elif event.is_action_pressed("attack_p1") and ko_timer <= 0.0 \
			and feint_timer <= 0.0 and not f1.is_staggered() \
			and (tl == null or tl.state in [TL.State.DONE, TL.State.CLASHED,
			TL.State.STAGGER]):
		p1.root.position.x = -0.9
		p2.root.position.x = 0.9
		_new_attack()


## Amago del jugador. Devuelve true solo si la tecnica estaba en la ventana
## medida `[0, hesitate_s)`; en ese caso no habra impacto ni dano. Fuera de la
## ventana NO aborta: deja el aviso en el HUD y la tecnica sigue.
func try_feint() -> bool:
	if tl == null or ko_timer > 0.0 or f1.is_staggered() or not _round_live():
		return false
	# ya resuelta (amagada, cancelada, interrumpida, bloqueada o terminada)
	if tl.state in [TL.State.FEINT, TL.State.CANCELLED, TL.State.STAGGER,
			TL.State.DONE, TL.State.CLASHED]:
		return false
	if not tl.feint():
		status = "%s | sin amago: comprometido en %.3fs (t=%.3fs)" % [
			tl.tech.id, tl.commit_s(), tl.t]
		_refresh_hud()
		return false
	feint_timer = FEINT_RECOVERY
	p1.ap.play("idle")
	status = "%s | AMAGO t=%.3fs  (compromiso %.3fs, sin impacto ni dano)" % [
		tl.tech.id, tl.t, tl.commit_s()]
	_refresh_hud()
	return true


func _process(delta: float) -> void:
	# Aturdimiento y recuperacion corren siempre (tambien durante el hit-stop).
	f1.tick(delta)
	f2.tick(delta)

	# KO: se congela la pelea y se reinicia cuando pasa el temporizador.
	if ko_timer > 0.0:
		ko_timer -= delta
		if ko_timer <= 0.0:
			_reset_round()
		return

	if hit_stop > 0.0:
		hit_stop -= delta
		delta = 0.0

	# Amago: el reloj de la tecnica esta congelado (state FEINT). Se cuenta la
	# recuperacion corta y, al acabar, se libera la tecnica.
	if tl and tl.state == TL.State.FEINT:
		feint_timer -= delta
		p1.ap.play("idle")
		if feint_timer <= 0.0:
			feint_timer = 0.0
			tl = null
			status = "amago recuperado  -  ESP para atacar"
			_refresh_hud()
		return

	# Atacante aturdido (hoy P2 no ataca, pero el estado existe): su tecnica se
	# corta en seco y no llega a golpear.
	if tl and f1.is_staggered() and tl.state in [TL.State.WINDUP, TL.State.SWING,
			TL.State.RECOVERY]:
		if tl.interrupt():
			p1.ap.play("idle")
			status = "P1 ATURDIDO %.1fs  -  tecnica interrumpida" % f1.stagger_timer
			_refresh_hud()

	if tl and anim:
		if tl.state == TL.State.STAGGER:
			p1.ap.play("idle")
			return
		if delta > 0.0:
			tl.advance(delta)
		if tl == null:
			# KO durante el avance: no hay linea de tiempo que muestrear
			return
		# el clip se reproduce por tiempo (seek) para que el hit-stop congele
		# exactamente el frame del impacto, sin acumular deriva
		p1.ap.seek(minf(tl.t, anim.length), true)
		if tl.state in [TL.State.DONE, TL.State.CLASHED]:
			p1.ap.play("idle")
	elif tl == null:
		p1.ap.play("idle")


## Hay pelea mientras nadie este KO ni muerto.
func _round_live() -> bool:
	return not f1.is_ko() and not f2.is_ko() and not f2.is_dead() and not f1.is_dead()


func _check_ko() -> void:
	if _round_live() and not f2.is_staggered():
		_refresh_hud()
		return
	if _round_live():
		# solo quedo aturdido: se avisa y la pelea sigue
		status += "  STUN %.1fs" % f2.stagger_timer
		_refresh_hud()
		return
	var dead: bool = f1.is_dead() or f2.is_dead()
	var loser = f2 if (f2.is_ko() or f2.is_dead()) else f1
	var visual = p2 if (f2.is_ko() or f2.is_dead()) else p1
	ko_timer = KO_RESET_DELAY
	tl = null
	visual.model.rotation_degrees.z = 75.0
	visual.ap.play("idle")
	status = "%s %s  -  reinicio en %.0f s (KO real %.0f s)" % [
		loser.label, "MUERTO" if dead else "KO", KO_RESET_DELAY, loser.ko_duration()]
	_refresh_hud()


func _reset_round() -> void:
	f1.reset()
	f2.reset()
	tl = null
	ko_timer = 0.0
	feint_timer = 0.0
	hit_index = 0
	last_part_from_limb = false
	last_limb = -1
	status = "reset  -  ESP para atacar"
	p1.root.position.x = -0.9
	p2.root.position.x = 0.9
	p1.model.rotation_degrees.z = 0.0
	p2.model.rotation_degrees.z = 0.0
	p1.ap.play("idle")
	_refresh_hud()


func _refresh_hud() -> void:
	if hud == null or f1 == null or f2 == null:
		return
	var stun := ""
	if f2.is_staggered():
		stun = "  STUN %.1fs" % f2.stagger_timer
	elif f2.stun > 0.0:
		stun = "  stun %d/%d" % [roundi(f2.stun), roundi(f2.stagger_threshold())]
	hud.text = "%s %s     %s %s%s\nP2: %s\nP2 arm: %s\n%s" % [
		f1.label, f1.hp_text(), f2.label, f2.hp_text(), stun,
		f2.parts_text(), f2.armor_set_text(), status]
