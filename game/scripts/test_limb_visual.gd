extends SceneTree
## Test headless del DESMEMBRAMIENTO VISIBLE (`game/scripts/limb_visual.gd`).
##
##   godot --headless --path game -s scripts/test_limb_visual.gd
##
## Suite nueva (carril BQ). Comprueba:
##   1. MAPEO: cada parte amputable oculta SU hueso y SOLO ese (los otros 19
##      siguen a escala 1) y deja el miembro a escala ~0.
##   2. MUNON: existe, cuelga del hueso padre con `BoneAttachment3D`, trae su
##      cilindro y esta pegado a la articulacion.
##   3. CLIPS: con un clip de 5 poses y con uno denso (20 tracks, 20 claves)
##      reproduciendose, la escala sigue a 0 (los clips no traen
##      `TYPE_SCALE_3D`); `enforce()` la repara si alguien la pisa.
##   4. LIMPIEZA: `clear` devuelve la escala a 1 y retira el munon; la cabeza
##      amputada no rompe el esqueleto (ninguna pose deja de ser finita).
##   5. LOGICA INTACTA: `sync()` solo LEE `Fighter.is_severed`; la bandera y el
##      dano por parte no cambian. El reset de la ronda restaura y el resto del
##      suelo (que NO es botin) desaparece.
##
## No abre ventana ni usa el editor.
##
## NOTA sobre el clip denso: los volcados de `re/kenshi/reference/` estan en
## `.gitignore`, asi que en un worktree limpio no existen. El test usa SIEMPRE
## un denso SINTETICO con la forma del real (20 tracks de rotacion + posicion de
## cadera, 20 claves) y, si el volcado esta, ademas el denso de verdad
## (`clip_fit.gd`) para la animacion `chop left`.

const MODEL := "res://assets/models/m0_mannequin.glb"
const LV := preload("res://scripts/limb_visual.gd")
const BC := preload("res://scripts/bone_clip.gd")
const CF := preload("res://scripts/clip_fit.gd")
const CS := preload("res://scripts/clip_selector.gd")
const DATA := preload("res://scripts/combat_data.gd")
const F := preload("res://scripts/fighter.gd")

const BONES := [
	"root", "hips", "spine", "chest", "neck", "head",
	"shoulder.L", "upperarm.L", "forearm.L", "hand.L",
	"shoulder.R", "upperarm.R", "forearm.R", "hand.R",
	"thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R",
]
const PARTS := ["left_arm", "right_arm", "left_leg", "right_leg", "head"]
const EXPECTED_BONE := {
	"left_arm": "upperarm.L", "right_arm": "upperarm.R",
	"left_leg": "thigh.L", "right_leg": "thigh.R", "head": "head",
}
const PARENT_BONE := {
	"left_arm": "shoulder.L", "right_arm": "shoulder.R",
	"left_leg": "hips", "right_leg": "hips", "head": "neck",
}

var failures := 0
var checks := 0
var model_root: Node3D
var sk: Skeleton3D
var ap: AnimationPlayer
var holder: Node3D
var skel_path := ""


func _initialize() -> void:
	_run()


func _run() -> void:
	print("== desmembramiento visible (carril BQ) ==")
	var packed: PackedScene = load(MODEL)
	if packed == null:
		_fail("no carga " + MODEL)
		_end()
		return
	model_root = packed.instantiate()
	get_root().add_child(model_root)
	sk = _find_skel(model_root)
	if sk == null:
		_fail("falta el Skeleton3D del maniqui")
		_end()
		return
	skel_path = String(model_root.get_path_to(sk))
	ap = AnimationPlayer.new()
	model_root.add_child(ap)
	holder = Node3D.new()
	holder.name = "ArenaRoot"
	get_root().add_child(holder)
	# un frame para que el arbol valide los transforms globales del modelo
	await process_frame

	test_mapping()
	test_stump()
	test_collapse()
	test_ground_and_logic()
	await test_clips()
	await test_clear_and_head()
	test_enforce()
	test_multi()
	await test_arena()
	_end()


func _end() -> void:
	if failures == 0:
		print("\n== LIMB VISUAL OK == (%d checks)" % checks)
	else:
		print("\n== FALLOS LIMB VISUAL: %d (de %d checks) ==" % [failures, checks])
	quit(0 if failures == 0 else 1)


func _check(label: String, cond: bool) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if cond else "XX", label])
	if not cond:
		failures += 1


func _fail(label: String) -> void:
	_check(label, false)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var hit := _find_skel(c)
		if hit != null:
			return hit
	return null


func _fresh() -> Object:
	return LV.new()


## Escala actual del hueso de `part`.
func _scale_of(part: String) -> Vector3:
	var b := sk.find_bone(String(EXPECTED_BONE[part]))
	return sk.get_bone_pose_scale(b) if b >= 0 else Vector3.ONE


func _is_hiddenish(part: String) -> bool:
	return _scale_of(part).x <= LV.SCALE_TOL


## Todos los huesos menos `skip` estan a escala 1 (dentro de tolerancia).
func _others_at_rest(skip: String, tol := 0.001) -> bool:
	for name in BONES:
		if name == skip:
			continue
		var b := sk.find_bone(name)
		if b < 0:
			continue
		var s := sk.get_bone_pose_scale(b)
		if absf(s.x - 1.0) > tol or absf(s.y - 1.0) > tol or absf(s.z - 1.0) > tol:
			print("      desvio en %s: %s" % [name, str(s)])
			return false
	return true


func _finites() -> bool:
	for name in BONES:
		var b := sk.find_bone(name)
		if b < 0:
			continue
		var t := sk.get_bone_global_pose(b)
		if not (is_finite(t.origin.x) and is_finite(t.origin.y)
				and is_finite(t.origin.z)):
			return false
	return true


# --- 1. mapeo parte -> hueso ------------------------------------------------
func test_mapping() -> void:
	print("\n-- 1. cada parte oculta su hueso y solo ese --")
	_check("el rig trae los 20 huesos", sk.get_bone_count() == 20)
	var lv: Object = _fresh()
	for part in PARTS:
		var key := String(EXPECTED_BONE[part])
		_check("%s -> hueso %s" % [part, key], sk.find_bone(key) >= 0)
		_check("%s esta a escala 1 antes" % part,
				absf(_scale_of(part).x - 1.0) < 0.001)
		var ok: bool = lv.apply(sk, part)
		_check("%s: apply() ok" % part, ok)
		_check("%s: is_hidden() true" % part, lv.is_hidden(part))
		_check("%s: escala del hueso ~0 (%.4f)" % [part, _scale_of(part).x],
				_is_hiddenish(part))
		_check("%s: ningun otro hueso se mueve" % part, _others_at_rest(key))
		var other := "right_leg" if part != "right_leg" else "left_leg"
		_check("%s: solo esa parte se marca oculta" % part,
				not lv.is_hidden(other))
		_check("%s: solo esa parte tiene munon" % part,
				lv.stump_for(part) != null and lv.stump_for(other) == null)
		_check("%s: clear() restaura" % part, lv.clear(sk, part))
		_check("%s: escala 1 despues de clear" % part,
				absf(_scale_of(part).x - 1.0) < 0.001)
		_check("%s: is_hidden false despues de clear" % part,
				not lv.is_hidden(part))
		_check("%s: clear de lo que no estaba oculto = false" % part,
				not lv.clear(sk, part))
	_check("parte no amputable (chest): apply false",
			not _fresh().apply(sk, "chest"))
	_check("bone_for(chest) = \"\"", LV.bone_for("chest") == "")
	_check("bone_for(left_arm) = upperarm.L",
			LV.bone_for("left_arm") == "upperarm.L")
	_check("apply con esqueleto nulo = false",
			not _fresh().apply(null, "left_arm"))


# --- 2. munon ---------------------------------------------------------------
func test_stump() -> void:
	print("\n-- 2. el munon existe y cuelga del hueso padre --")
	var lv: Object = _fresh()
	for part in PARTS:
		lv.apply(sk, part)
		var stump: Node3D = lv.stump_for(part)
		_check("%s: munon creado" % part, stump != null)
		if stump == null:
			continue
		_check("%s: el munon es BoneAttachment3D" % part, stump is BoneAttachment3D)
		_check("%s: cuelga de %s" % [part, PARENT_BONE[part]],
				String((stump as BoneAttachment3D).bone_name) == String(PARENT_BONE[part]))
		_check("%s: esta dentro del esqueleto" % part, stump.get_parent() == sk)
		var mesh_node: MeshInstance3D = _find_mesh(stump)
		_check("%s: trae su cilindro" % part,
				mesh_node != null and mesh_node.mesh is CylinderMesh)
		# posicion: la articulacion (rest global del hueso oculto). El
		# BoneAttachment3D sigue al hueso PADRE; el holder interno es el que
		# lleva la traslacion de reposo del hueso amputado.
		var bone := sk.find_bone(String(EXPECTED_BONE[part]))
		var joint := (sk.global_transform * sk.get_bone_global_rest(bone).origin)
		var holder_node: Node3D = stump.get_child(0) if stump.get_child_count() > 0 else stump
		_check("%s: el munon nace en la articulacion (d=%.3f m)"
				% [part, holder_node.global_position.distance_to(joint)],
				holder_node.global_position.distance_to(joint) < 0.05)
		lv.clear(sk, part)


func _find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var hit := _find_mesh(c)
		if hit != null:
			return hit
	return null


# --- 2b. el miembro colapsa de verdad ---------------------------------------
func test_collapse() -> void:
	print("\n-- 2b. el miembro colapsa al escalar el hueso --")
	var lv: Object = _fresh()
	var hand := sk.find_bone("hand.L")
	var shoulder := sk.get_bone_global_pose(sk.find_bone("upperarm.L")).origin
	var before := sk.get_bone_global_pose(hand).origin.distance_to(shoulder)
	_check("antes: la mano cuelga del hombro (%.2f m)" % before, before > 0.35)
	lv.apply(sk, "left_arm")
	var after := sk.get_bone_global_pose(hand).origin.distance_to(shoulder)
	_check("brazo amputado: la mano colapsa al hombro (%.3f m)" % after, after < 0.01)
	lv.clear(sk, "left_arm")
	_check("clear: la mano vuelve a su sitio (%.2f m)"
			% sk.get_bone_global_pose(hand).origin.distance_to(shoulder),
			sk.get_bone_global_pose(hand).origin.distance_to(shoulder) > 0.35)

	var foot := sk.find_bone("foot.L")
	var hip := sk.get_bone_global_pose(sk.find_bone("thigh.L")).origin
	var leg_before := sk.get_bone_global_pose(foot).origin.distance_to(hip)
	_check("antes: el pie cuelga de la cadera (%.2f m)" % leg_before, leg_before > 0.6)
	lv.apply(sk, "left_leg")
	_check("pierna amputada: el pie colapsa a la cadera (%.3f m)"
			% sk.get_bone_global_pose(foot).origin.distance_to(hip),
			sk.get_bone_global_pose(foot).origin.distance_to(hip) < 0.01)
	lv.clear(sk, "left_leg")

	var head := sk.find_bone("head")
	var head_rest_y := sk.get_bone_global_rest(head).origin.y
	lv.apply(sk, "head")
	_check("cabeza amputada: la escala global del hueso es ~0",
			sk.get_bone_global_pose(head).basis.get_scale().x < 0.01)
	_check("cabeza amputada: el cuello no se mueve (y=%.2f)" % sk.get_bone_global_pose(head).origin.y,
			absf(sk.get_bone_global_pose(head).origin.y - head_rest_y) < 0.06)
	lv.clear(sk, "head")
	_check("clear: la cabeza vuelve a escala 1",
			absf(sk.get_bone_global_pose(head).basis.get_scale().x - 1.0) < 0.01)


# --- 3. resto en el suelo + logica intacta ----------------------------------
func test_ground_and_logic() -> void:
	print("\n-- 3. resto en el suelo y logica intacta --")
	var fighter = F.new("P1", "katana", "", {}, F.PROVISIONAL_MAX_HP, 101)
	var visual := {"skeleton": sk, "root": model_root, "ap": ap}
	var lv: Object = _fresh()
	var before_damage: Dictionary = fighter.part_damage.duplicate(true)
	var before_hp: float = fighter.hp

	_check("sin amputacion sync() no hace nada",
			lv.sync(fighter, visual, holder).applied.is_empty())
	fighter.part_severed["right_arm"] = true
	var res: Dictionary = lv.sync(fighter, visual, holder)
	_check("sync detecta la amputacion", res.applied.has("right_arm"))
	_check("sync oculta el hueso", lv.is_hidden("right_arm"))
	_check("sync crea el munon", lv.stump_for("right_arm") != null)
	var ground: Node3D = lv.ground_for("right_arm", fighter)
	_check("sync deja un resto en el suelo", ground != null)
	_check("el resto es un cilindro", ground != null
			and (ground as MeshInstance3D).mesh is CylinderMesh)
	_check("el resto esta apoyado (y=%.3f)" % (ground.position.y if ground else -1.0),
			ground != null and absf(ground.position.y - LV.REST_Y) < 0.001)
	_check("el resto es hijo de la arena, no del cuerpo",
			ground != null and ground.get_parent() == holder)
	_check("el resto NO es botin (nada en el inventario)",
			fighter.inventory.is_empty())

	# la logica no se toca: solo se LEE
	_check("is_severed sigue true", fighter.is_severed("right_arm"))
	_check("part_damage no cambia", fighter.part_damage == before_damage)
	_check("hp no cambia", is_equal_approx(fighter.hp, before_hp))
	var again: Dictionary = lv.sync(fighter, visual, holder)
	_check("sync es idempotente (no reaplica)", again.applied.is_empty())
	_check("sync no crea un segundo resto",
			lv.ground_for("right_arm", fighter) == ground)

	# reset de ronda: la bandera baja y el visual se limpia
	fighter.reset()
	_check("reset baja la bandera", not fighter.is_severed("right_arm"))
	var cleared: Dictionary = lv.sync(fighter, visual, holder)
	_check("sync limpia la amputacion al reiniciar", cleared.cleared.has("right_arm"))
	_check("escala restaurada tras el reset",
			absf(_scale_of("right_arm").x - 1.0) < 0.001)
	_check("munon retirado tras el reset", lv.stump_for("right_arm") == null)
	_check("resto retirado tras el reset", lv.ground_for("right_arm", fighter) == null)


# --- 4. clips ---------------------------------------------------------------
func test_clips() -> void:
	print("\n-- 4. la escala sobrevive a los clips --")
	var lv: Object = _fresh()
	lv.apply(sk, "left_arm")
	lv.apply(sk, "head")

	# clip de 5 poses del sagital (el que construye `bone_clip.gd`)
	var techs: Array = DATA.load_all()
	_check("combat.json trae tecnicas", not techs.is_empty())
	var tech: Dictionary = {}
	for t in techs:
		if String(t.get("id", "")) == "Cut left":
			tech = t
	if tech.is_empty() and not techs.is_empty():
		tech = techs[0]
	_check("hay una tecnica para el clip de 5 poses", not tech.is_empty())
	var five: Animation = null
	if not tech.is_empty():
		five = BC.build(sk, skel_path, tech).anim
	_install("five", five)
	_check("el clip de 5 poses no trae tracks de escala", _no_scale_tracks(five))
	_check("el clip de 5 poses anima huesos", five != null and five.get_track_count() > 5)
	ap.play("five")
	await process_frame
	await process_frame
	ap.seek(0.35 * five.length, true)
	await process_frame
	_check("5 poses: left_arm sigue oculto", _is_hiddenish("left_arm"))
	_check("5 poses: head sigue oculta", _is_hiddenish("head"))
	_check("5 poses: el munon sigue en su sitio", lv.stump_for("left_arm") != null
			and lv.stump_for("left_arm").get_parent() == sk)

	# clip denso sintetico con la FORMA del denso real: 20 tracks de rotacion
	# (19 huesos + cadera en posicion), 20 claves
	var dense := _synthetic_dense()
	_install("dense", dense)
	_check("el denso sintetico tiene 20 tracks", dense.get_track_count() == 20)
	_check("el denso sintetico no trae tracks de escala", _no_scale_tracks(dense))
	ap.play("dense")
	for i in 4:
		await process_frame
		ap.seek(float(i) * 0.1, true)
		await process_frame
		_check("denso: escala de left_arm sigue a 0 (frame %d)" % i,
				_is_hiddenish("left_arm"))
		_check("denso: escala de head sigue a 0 (frame %d)" % i,
				_is_hiddenish("head"))

	# denso REAL, si el volcado local existe (esta en .gitignore)
	if CF.available("chop left"):
		var real: Animation = CF.build(sk, skel_path, "chop left")
		_install("dense_real", real)
		_check("denso real: existe y no trae tracks de escala",
				real != null and _no_scale_tracks(real))
		ap.play("dense_real")
		await process_frame
		ap.seek(0.5 * real.length, true)
		await process_frame
		_check("denso real: left_arm sigue oculto", _is_hiddenish("left_arm"))
		_check("denso real: head sigue oculta", _is_hiddenish("head"))
	else:
		print("  (sin volcado de `chop left`: solo el denso sintetico)")

	# volver al idle no resucita el miembro
	_install("idle", CS.idle_animation(sk, skel_path))
	ap.play("idle")
	await process_frame
	_check("idle: left_arm sigue oculto", _is_hiddenish("left_arm"))
	_check("idle: head sigue oculta", _is_hiddenish("head"))
	lv.clear_all()


func _install(name: String, anim: Animation) -> void:
	if anim == null:
		return
	if not ap.has_animation_library(""):
		ap.add_animation_library("", AnimationLibrary.new())
	var lib := ap.get_animation_library("")
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, anim)


func _no_scale_tracks(anim: Animation) -> bool:
	if anim == null:
		return false
	for ti in anim.get_track_count():
		if anim.track_get_type(ti) == Animation.TYPE_SCALE_3D:
			return false
	return true


## Denso SINTETICO: misma forma que `clip_fit.gd` (19 huesos con rotacion +
## cadera con posicion, 20 claves => 20 tracks). No mide nada: solo reproduce el
## tipo de tracks que un clip denso escribe sobre el esqueleto.
func _synthetic_dense() -> Animation:
	var anim := Animation.new()
	anim.length = 2.0
	var keys := 20
	for name in BONES:
		if name == "root":
			continue
		var bone := sk.find_bone(name)
		if bone < 0:
			continue
		var tr := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(tr, NodePath("%s:%s" % [skel_path, name]))
		var q := sk.get_bone_rest(bone).basis.get_rotation_quaternion()
		for k in keys:
			var ang := 0.12 * sin(float(k) * 0.7)
			anim.track_insert_key(tr, 2.0 * float(k) / float(keys - 1),
					q * Quaternion(Vector3.RIGHT, ang))
		if name != "hips":
			continue
		var ti := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(ti, NodePath("%s:hips" % skel_path))
		var rest := sk.get_bone_rest(bone).origin
		for k in keys:
			anim.track_insert_key(ti, 2.0 * float(k) / float(keys - 1),
					rest + Vector3(0.0, 0.01 * sin(float(k)), 0.0))
	return anim


# --- 5. clear, cabeza y red de seguridad ------------------------------------
func test_clear_and_head() -> void:
	print("\n-- 5. clear y cabeza amputada --")
	var lv: Object = _fresh()
	lv.apply(sk, "head")
	var stump: Node3D = lv.stump_for("head")
	_check("cabeza: escala ~0", _is_hiddenish("head"))
	_check("cabeza: munon en el cuello",
			stump != null and String((stump as BoneAttachment3D).bone_name) == "neck")
	_check("cabeza: el resto del cuerpo en pie (todas las poses finitas)", _finites())
	_check("cabeza: el brazo derecho no se toca",
			absf(_scale_of("right_arm").x - 1.0) < 0.001)
	_check("cabeza: los pies siguen en el suelo",
			absf(sk.get_bone_global_pose(sk.find_bone("foot.L")).origin.y) < 0.30)
	_check("clear de la cabeza la restaura", lv.clear(sk, "head"))
	_check("cabeza: escala 1 tras clear",
			absf(_scale_of("head").x - 1.0) < 0.001)
	_check("cabeza: munon en cola de borrado",
			stump != null and stump.is_queued_for_deletion())
	await process_frame
	_check("cabeza: munon liberado", not is_instance_valid(stump))
	_check("clear_all no falla sin nada oculto", _clear_all_ok(lv))


func _clear_all_ok(lv: Object) -> bool:
	lv.clear_all()
	return lv.hidden_parts().is_empty()


func test_enforce() -> void:
	print("\n-- 6. red de seguridad: escala pisada --")
	var lv: Object = _fresh()
	lv.apply(sk, "left_leg")
	var bone := sk.find_bone("thigh.L")
	_check("arranca oculto", _is_hiddenish("left_leg"))
	sk.set_bone_pose_scale(bone, Vector3.ONE)   # alguien la pisa a mano
	_check("tras pisarla, la escala esta a 1",
			absf(sk.get_bone_pose_scale(bone).x - 1.0) < 0.001)
	var repaired: int = lv.enforce()
	_check("enforce la repara (n=%d)" % repaired, repaired == 1)
	_check("la escala vuelve a 0", _is_hiddenish("left_leg"))
	_check("enforce sin cambios no repara nada", lv.enforce() == 0)
	var fighter = F.new("P1", "katana", "", {}, F.PROVISIONAL_MAX_HP, 101)
	fighter.part_severed["left_leg"] = true
	sk.set_bone_pose_scale(bone, Vector3.ONE)
	var res: Dictionary = lv.sync(fighter, {"skeleton": sk}, holder)
	_check("sync tambien repara (repaired=%d)" % int(res.repaired),
			int(res.repaired) == 1 and _is_hiddenish("left_leg"))
	lv.clear_all()


func test_multi() -> void:
	print("\n-- 7. varias amputaciones a la vez --")
	var fighter = F.new("P2-1", "katana", "", {}, F.PROVISIONAL_MAX_HP, 202)
	var visual := {"skeleton": sk}
	var lv: Object = _fresh()
	fighter.part_severed["left_arm"] = true
	fighter.part_severed["right_leg"] = true
	fighter.part_severed["head"] = true
	var res: Dictionary = lv.sync(fighter, visual, holder)
	_check("las tres partes se ocultan", res.applied.size() == 3)
	_check("hidden_parts() = 3", lv.hidden_parts().size() == 3)
	_check("cada munon es independiente",
			lv.stump_for("left_arm") != null and lv.stump_for("right_leg") != null
			and lv.stump_for("head") != null)
	_check("tres restos en el suelo",
			lv.ground_for("left_arm", fighter) != null
			and lv.ground_for("right_leg", fighter) != null
			and lv.ground_for("head", fighter) != null)
	_check("el esqueleto sigue finito con 3 amputaciones", _finites())
	_check("clear_all deja el rig entero",
			_clear_all_and_rest(lv))
	fighter.reset()
	_check("la logica del fighter no la toca el visual", not fighter.is_severed("head"))


func _clear_all_and_rest(lv: Object) -> bool:
	lv.clear_all()
	var ok := true
	for part in PARTS:
		if lv.is_hidden(part):
			return false
		if absf(_scale_of(part).x - 1.0) > 0.001:
			ok = false
	return ok


# --- 8. la arena de verdad --------------------------------------------------
func test_arena() -> void:
	print("\n-- 8. arena: se ve la amputacion y el reinicio la limpia --")
	var scene: PackedScene = load("res://scenes/arena_model.tscn")
	if scene == null:
		_fail("no carga arena_model.tscn")
		return
	var arena = scene.instantiate()
	get_root().add_child(arena)
	arena.set_process(false)   # el motor no debe llamar _process: lo hacemos nosotros
	await process_frame
	arena._process(0.016)
	_check("arena: arranca sin miembros ocultos", arena.limbs.hidden_parts().is_empty())
	var target = arena.f2
	target.part_severed["left_arm"] = true
	arena._process(0.016)
	_check("arena: el objetivo amputado pierde el brazo de la malla",
			arena.limbs.is_hidden("left_arm"))
	var stump: Node3D = arena.limbs.stump_for("left_arm")
	_check("arena: el munon cuelga del esqueleto del objetivo",
			stump != null and stump.get_parent() == arena.p2.skeleton)
	var ground: Node3D = arena.limbs.ground_for("left_arm", target)
	_check("arena: el resto cae al suelo de la arena",
			ground != null and ground.get_parent() == arena)
	_check("arena: sync no cambia la logica", target.is_severed("left_arm"))
	arena._reset_round()
	_check("arena: el reinicio de ronda restaura el brazo",
			arena.limbs.hidden_parts().is_empty())
	_check("arena: y retira el resto del suelo",
			arena.limbs.ground_for("left_arm", target) == null)
	_check("arena: la bandera de logica sigue intacta en el reset",
			not target.is_severed("left_arm"))
	arena.queue_free()
	await process_frame
