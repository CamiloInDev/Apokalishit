extends Node3D
## Arena M0 con el MODELO low-poly propio (blender/make_m0_mannequin.py) y
## combate minimo con consecuencias (M2).
##
##   re game -Play -Model        (o: godot --path game scenes/arena_model.tscn)
##
## COMBATE SEMIAUTOMATICO (carril BR). P1 **pelea solo**, como en Kenshi: el
## jugador da ORDENES y el personaje se acerca, elige tecnica por pesos, bloquea
## por su skill, amaga por su cuenta y encadena golpes a su cadencia. El
## controlador es `game/scripts/player_controller.gd` (equivalente a `EnemyAI`
## pero para el jugador) y la arena solo APLICA su decision.
##
##   1..N / click : fijar objetivo            TAB : siguiente objetivo
##   ESPACIO      : ATACAR al objetivo (engancha; vuelve a enganchar tras retirar)
##   F            : mantener posicion (no avanza; si ataca y bloquea)
##   R            : retirarse (se aleja hasta 3 m y deja de atacar)
##   M            : modo MANUAL de depuracion (ESP ataca, C amaga, B bloqueo P2)
##   H : tratar a P1 (venda si sangra / botiquin en la parte mas danada)
##   G : recoger el botin pendiente (la recogida ya es automatica al caer)
##   T : saludar al objetivo (M3, carriles AW+BH): elige un DIALOGUE medido y
##       pinta la FRASE propia del pack (`world_text.json`) con el id del nodo y
##       las opciones. NO interrumpe nada y NO muestra texto del juego.
##   ESC : salir
##
## AMAGO: el controlador amaga con la probabilidad `feint` de la faccion
## (`FactionProfile`, la misma que `EnemyAI.feint_chance`) y siempre dentro de la
## ventana medida `[0, hesitate_s)`: ahi el arma aun no esta comprometida, no hay
## impacto ni dano y vuelve a idle con una recuperacion corta (FEINT_RECOVERY).
## En manual, `C` hace lo mismo a mano. Pasado `hesitate_s` la tecnica esta
## comprometida y no se aborta: el golpe sigue. Ver `docs/m2-control.md`.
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
##   p1     "idle" (pose de reposo) y "swing" (golpe de la tecnica en curso)
##   p2-N   "idle" y "swing" (golpe de la tecnica que le toque, ver IA)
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
##
## ESCUADRA (1 vs N): P2 no es un luchador suelto. Al arrancar se pide la
## composicion a `AIDirector.squad_for(faccion, rol, semilla)` (determinista) y se
## instancia un luchador por miembro; `AIDirector.attack_slots` fija cuantos
## pueden atacar/recibir a la vez (humanoides 1: el resto espera). Al caer el
## objetivo entra el siguiente; la ronda termina cuando no queda ninguno.
##
## IA DE ESCUADRA (carril AV): cada miembro tiene un `EnemyAI` propio
## (`game/scripts/enemy_ai.gd`) con semilla determinista. El objetivo actual se
## ACERCA hasta el alcance de su arma, ataca a P1 con su `AttackTimeline` y su
## `AnimationPlayer`, y bloquea si la tirada sale; los demas huecos de slot
## (`max_attackers`) se acercan y esperan su turno. Los que no son objetivo no
## atacan: se respeta `attack_slots`. La IA solo LEE el `Fighter`; el daño a P1
## se cobra con `Damage.hit()` + `Fighter.take_hit()` (misma via que P1 -> P2).
## Lo que NO hay: pathfinding (se mueve en linea recta), IK, ordenes de escuadra
## ni huida de grupo (docs/m2-ia.md §9).
##
## BOTIN: al caer un rival (KO o muerte) se tira su botin UNA vez con
## `Economy.loot_for(tier, semilla)` (los pools y el RNG medidos estan en
## `game/scripts/economy.gd`). El nivel sale del ROL de la escuadra
## (`LOOT_TIER_BY_ROLE`, hipotesis: el FCS no liga faccion/rol a botin) y la
## semilla es fija por rondas: mismo miembro y misma ronda dan el mismo botin,
## y al reiniciar cambia la ronda (no se repiten los drops).
##
## INVENTARIO (carril AQ): el botin NO se queda en el suelo. Al caer el rival se
## recoge **automaticamente** en el inventario de P1 (`pick_up_loot()` ->
## `Fighter.pick_up`, `auto_pickup = true`); la tecla `G` vuelve a intentarlo
## (idempotente: lo ya recogido no se duplica). El HUD anade la linea
## `P1 inv: id×n …  (kg)` y la linea de la caida, `recogido: id×n`. El inventario
## PERSISTE entre rondas (`Fighter.reset` no lo vacia); `loot_log` es el libro de
## la ronda y se limpia en el reset. No hay peso maximo ni caja de tendero
## (`docs/m2-combate.md` §1.10).

const TL := preload("res://scripts/attack_timeline.gd")
const DATA := preload("res://scripts/combat_data.gd")
const SEL := preload("res://scripts/technique_selector.gd")
const CS := preload("res://scripts/clip_selector.gd")
const DMG := preload("res://scripts/damage.gd")
const F := preload("res://scripts/fighter.gd")
const AI := preload("res://scripts/ai_director.gd")
const EAI := preload("res://scripts/enemy_ai.gd")
const PC := preload("res://scripts/player_controller.gd")
const WALK := preload("res://scripts/walk_clip.gd")
const ECON := preload("res://scripts/economy.gd")
const TALK := preload("res://scripts/npc_talk.gd")
const LIMB := preload("res://scripts/limb_visual.gd")   # BQ: desmembramiento visual
const WVIS := preload("res://scripts/weapon_visual.gd")  # CA: arma visible
const AVIS := preload("res://scripts/armor_visual.gd")   # CF: armadura visible
const GP := preload("res://scripts/guard_pose.gd")       # CG: guardia con arma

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

## Control de P1 (carril BR). La faccion del TEMA aporta la probabilidad de
## amago (`feint`) y la distancia de plantada (`standoff`); se elige
## `cortocircuito` porque su puente medido es `flotsam_ninjas`, el mismo perfil
## de ninja que el preset `ninja_40` de P1. Es una eleccion de DEMO (P1 no tiene
## faccion de partida: el modelo no tiene faccion de jugador) y esta marcada en
## `docs/m2-control.md`.
const P1_FACTION := "cortocircuito"
const P1_SEED := 4242

## EQUIPO DE LA DEMO: grada de arma y calidad de armadura FIJAS (deterministas,
## no se sortean). No es balance medido, es una eleccion de demo para que el HUD
## muestre `id@calidad` y la grada del arma; los numeros se pueden rehacer a mano
## con `game/data/weapon_grades.json` y `game/data/armor_grades.json`.
##   arma    : katana Ancient / Refitted Blade (nivel 25) -> corte x0.9,
##             peso x0.7 => 1.4 kg y 2.8 de fuerza (base: 2.0 kg / 4.0)
##   armadura: `DEFAULT_ARMOR_SET` (5 piezas reales) a calidad 70 de 0-100
## En el juego real la calidad la genera la fabricacion/el botin
## (`docs/m1-armor-grades.md` §8); aqui va clavada para que dos partidas de la
## demo empiecen igual.
const DEMO_WEAPON_TYPE := "katana"
const DEMO_WEAPON_MAKER := "ancient"
const DEMO_WEAPON_MODEL := "refitted_blade"
const DEMO_ARMOR_QUALITY := 70.0

## Escuadra de P2: faccion + rol REALES de `factions.json`/`squads.json`, tirada
## con `AIDirector.squad_for(faccion, rol, semilla)` (determinista).
## `berserkers`/`default`/semilla 2 = 4 miembros (3 + lider) de `berserker`.
const P2_FACTION := "berserkers"
const P2_ROLE := "default"
const P2_SEED := 2
## Raza de los miembros: decide cuantos atacan a la vez (`attack_slots`).
## Humanoide = 1 (base 1 + 0 extra); las bestias traen extra (beak 3, leviathan 4).
const P2_RACE := "human"
## Tope de la arena (demo): no se instancian mas de los que caben en pantalla.
const MAX_SQUAD := 6
## Separacion entre miembros: los que esperan van detras (z) y a los lados.
const UNIT_SPACING := 0.9
const WAIT_COLOR := Color(0.16, 0.38, 0.24)

## IA de la escuadra (carril AV). Las velocidades y el anillo de espera son
## PROVISIONALES (no hay dato de locomocion de PNJ en el FCS); el alcance y los
## tiempos de tecnica SI son medidos. El cooldown y los umbrales de retirada
## viven en `enemy_ai.gd`.
const ENEMY_APPROACH_SPEED := 1.6      # m/s, igual que EnemyAI.APPROACH_SPEED_MPS
const ENEMY_RETREAT_SPEED := 1.4       # m/s
const ENEMY_STANDOFF_FRACTION := 0.8   # se para a 0.8 x alcance del arma
const ENEMY_STANDOFF_MIN := 0.60       # m, para que no se peguen
const ENEMY_HOLD_DISTANCE := 2.20      # m desde P1: anillo de los que esperan
const ENEMY_BLOCK_INTENT_S := 0.60     # = EnemyAI.BLOCK_HOLD_S

## BOTIN por ROL de escuadra. **HIPOTESIS de demo**: el FCS no trae un campo que
## ligue faccion/rol a un nivel de botin; los niveles y sus pools SI son medidos
## (`loot_tiers` / `loot_groups` de `economy.json`). El rol manda y un rol
## desconocido cae a `low` (marcado en `loot_tier_source`).
const LOOT_TIER_BY_ROLE := {
	"default": "low",
	"residents": "low",
	"bar": "low",
	"roaming": "mid",
	"special": "high",
}
const LOOT_TIERS := ["low", "mid", "high"]
const LOOT_FALLBACK_TIER := "low"
## Base de la semilla del botin: miembro + ronda. Fija para que dos arenas den
## el mismo botin con la misma ronda (el RNG es propio, ver `economy.gd`).
const LOOT_SEED_BASE := 202
const LOOT_SEED_STEP := 17
const LOOT_SEED_ROUND := 101

## TRATAMIENTO con `H`. No hay inventario: se usan dos items REALES de
## `economy.json` (`function 1`) y los cargos se calculan, no se descuentan
## (`Fighter.apply_treatment`). No existe item "venda" en el FCS: el botiquin
## BASICO hace de venda (corta el sangrado) y el ESTANDAR de botiquin (cura una
## parte). Decision de demo, ver `docs/m2-combate.md` §1.8.
const TREATMENT_BANDAGE_ID := "basic_first_aid_kit"
const TREATMENT_MEDKIT_ID := "standard_first_aid_kit"

## SALUDO (M3, carriles AW+BH). La escuadra de P2 actua como hostil (`relation <
## 0` admite ademas los dialogos `for_enemies` de `dialogue.json`). **No hay
## faccion de P1 modelada**, asi que la relacion NO se deriva de `factions.json`:
## se deja clavada y marcada (`relation_source = "opts"`).
##
## `talk_faction` es la faccion MEDIDA del grafo (la escuadra de la demo); la
## frase sale del pack propio, que esta indexado por faccion del TEMA. `berserkers`
## no tiene puente declarado en `FactionProfile.MEASURED_FACTION`, asi que la
## arena elige una faccion del tema para la VOZ de la demo (`TALK_TEXT_FACTION`,
## decision de demo, no equivalencia medida). Con `talk_text_faction = ""` se
## usaria solo el puente medido->tema.
const TALK_FACTION := P2_FACTION
const TALK_PLAYER_FACTION := ""
const TALK_RELATION := -1
## Voz del pack para la demo: La Banda del Sur (`arco_quemado`), tribuna y
## territorio, la mas cercana al tono de una escuadra hostil de arena.
const TALK_TEXT_FACTION := "arco_quemado"
## Semilla del saludo: fija + miembro + ronda (determinista dentro de la partida).
const TALK_SEED := 7
const TALK_SEED_MEMBER := 13
const TALK_SEED_ROUND := 101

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
## Escuadra de P2: `AIDirector.squad_for(...)` tal cual (para el HUD y los tests).
var squad: Dictionary = {}
## Override de la escuadra para el MODO PARTIDA (carril BU): facción (medida del
## tema), rol y semilla. Vacío = la demo (`P2_FACTION`/`P2_ROLE`/`P2_SEED`). El
## campamento los fija ANTES de `add_child` (justo tras `instantiate()`), así que
## `_ready` monta la escuadra del destino sin reescribir la arena.
var enemy_faction := P2_FACTION
var enemy_role := P2_ROLE
var enemy_seed := P2_SEED
var enemy_preset := P2_PRESET
var enemy_weapon := P2_WEAPON
## Contadores de la pelea para la progresión por uso (carril BU). Solo suman:
## no cambian ni el daño ni la IA.
var combat_stats := {"swings": 0, "hits": 0, "blocked_hits": 0, "blocks": 0,
		"hits_taken": 0, "feints": 0, "treatments": 0}
## Unidades de P2: [{fighter, visual, index}]. `p2`/`f2` apuntan a la actual.
var enemy_units: Array = []
## Cuantos rivales pueden atacar/recibir a la vez (= `attack_slots` de la raza).
var max_attackers := 1
var p2_race := P2_RACE
## Indice en `enemy_units` del rival al que se pega ahora.
var target_index := 0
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
## Nivel de botin de la escuadra (sale del rol, ver `loot_tier_for`).
var loot_tier := LOOT_FALLBACK_TIER
## De donde salio el nivel: `role:<rol>` o `fallback`.
var loot_tier_source := ""
## Ronda actual: cambia en cada `_reset_round()` y mueve la semilla del botin.
var loot_round := 0
## Drops de la RONDA en curso: [{unit, tier, seed, drops:[...], value, price,
## picked}]. `picked` = ya esta en el inventario de P1 (no se vuelve a sumar).
var loot_log: Array = []
## Recogida automatica del botin al caer (carril AQ). Se puede apagar por
## instancia (tests / recogida manual con `G`); con `false`, `pick_up_loot()`
## sigue funcionando con la tecla `G`.
var auto_pickup := true
## Ultimo resultado de `pick_up_loot()` (para HUD y tests).
var last_pickup: Dictionary = {}
## Interruptor de la IA de la escuadra (por defecto encendida). Los tests que
## miden cajas ajenas a la IA pueden apagarla sin tocar el comportamiento normal.
var enemy_ai_enabled := true
## Controlador de P1 (carril BR): ordenes + pelea automatica. `null` solo si la
## arena se construye a mano en algun test.
var player_ai = null
## Fase del clip de caminar (vueltas 0..1) y si este frame se reproduce.
var p1_walk_phase := 0.0
var p1_walking := false
## Velocidad a la que anda P1 este frame (m/s): fija la cadencia del paso.
var p1_walk_speed := 0.0
## La tecnica en curso la lanzo el CONTROLADOR (`_new_attack(tech, true)`): su
## impacto solo cobra si el rival esta en alcance.
var p1_auto_swing := false
## SALUDO (`T`): faccion/relacion con las que se pide el dialogo del objetivo,
## la semilla base y la ultima linea pintada en el HUD. Se pueden cambiar por
## instancia (tests) sin tocar el combate.
var talk_faction := TALK_FACTION
var talk_player_faction := TALK_PLAYER_FACTION
var talk_relation := TALK_RELATION
## Faccion del TEMA que pone la voz del pack ("" = solo el puente medido->tema).
var talk_text_faction := TALK_TEXT_FACTION
var talk_seed := TALK_SEED
var talk_line := ""
## Ultimo saludo calculado (`NpcTalk.greeting`), para el HUD y los tests.
var last_greeting: Dictionary = {}
## Desmembramiento VISIBLE (carril BQ): oculta el miembro amputado y deja munon
## y resto en el suelo. Solo LEE `Fighter.part_severed` (ver `limb_visual.gd`).
var limbs = LIMB.new()   # BQ: desmembramiento visual


func _ready() -> void:
	techs = DATA.load_all()
	if techs.is_empty():
		push_error("arena_model: sin combat.json")
	selector = SEL.new(techs, 777)
	consts = DMG.load_constants()
	_build_scene()
	_new_attack()
	_build_player_controller()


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

	p1 = _spawn_fighter(Color(0.85, 0.35, 0.25), Vector3(-0.9, 0, 0), -PI / 2.0,
			true)

	var presets := F.load_presets()
	f1 = F.new("P1", P1_WEAPON, "", F.preset_values(P1_PRESET, presets),
			F.PROVISIONAL_MAX_HP, 101)
	# armadura POR PIEZAS + arma instanciada: equipo determinista de la demo
	# (calidad 70 en las 5 piezas y katana Ancient/Refitted Blade)
	_equip_demo(f1)
	# CARRL CA: la malla del arma equipada, en la mano (antes salia siempre la
	# katana integrada del `.glb`)
	_attach_weapon(f1, p1)
	# CARRL CF: la armadura equipada y el cuerpo base, encima del maniqui
	_attach_armor(f1, p1)
	# CARRL CG: con la katana equipada el idle es la guardia (antes colgaba la
	# hoja 50 grados abajo, con la punta a 1,4 cm del suelo).
	GP.install_idle(p1.ap, p1.skeleton, p1.skel_path, f1)

	# P2 es una ESCUADRA del arbitro de IA, no un luchador suelto
	_build_enemy_squad(presets)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 18)
	# La frase del pack es larga (hasta 190 caracteres): se envuelve en vez de
	# salirse de la pantalla. El id del nodo sigue al lado de la frase.
	hud.size = Vector2(1180, 700)
	hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(hud)
	_refresh_hud()


## Monta la escuadra de P2: pide la composicion a `AIDirector`, recorta al tope de
## la arena y instancia un luchador por miembro. Solo `max_attackers` estan
## "en liza" (los demas esperan detras); el primero es el objetivo actual.
func _build_enemy_squad(presets: Array) -> void:
	combat_stats = {"swings": 0, "hits": 0, "blocked_hits": 0, "blocks": 0,
			"hits_taken": 0, "feints": 0, "treatments": 0}
	squad = AI.squad_for(enemy_faction, enemy_role, enemy_seed)
	max_attackers = AI.attack_slots(enemy_faction, p2_race, consts)
	# Botin de la escuadra: nivel por rol (hipotesis) y semilla por ronda.
	loot_tier = loot_tier_for(enemy_role)
	loot_tier_source = "role:" + enemy_role if LOOT_TIER_BY_ROLE.has(enemy_role) else "fallback"
	if not LOOT_TIERS.has(loot_tier):
		loot_tier = LOOT_FALLBACK_TIER
		loot_tier_source = "fallback"
	loot_log.clear()
	enemy_units = []
	var size := clampi(int(squad.get("size", 0)), 1, MAX_SQUAD)
	if int(squad.get("size", 0)) > MAX_SQUAD:
		push_warning("arena_model: escuadra de %d recortada a %d (tope de la arena)"
				% [int(squad.get("size", 0)), MAX_SQUAD])
	# `enemy_preset` vacío = la plantilla de la demo (el modo partida la reparte
	# por unidad después; crear sin plantilla llenaría la salida de errores).
	var preset_id := enemy_preset if enemy_preset != "" else P2_PRESET
	for i in size:
		var fighter = F.new("P2-%d" % (i + 1), enemy_weapon, "",
				F.preset_values(preset_id, presets), F.PROVISIONAL_MAX_HP, 202 + i)
		_equip_demo(fighter)
		var visual := _spawn_fighter(WAIT_COLOR, Vector3(0.9, 0, 0), PI / 2.0)
		# cada miembro lleva SU arma (`Fighter.weapon`, la del viaje/arbitro); la
		# arena solo la pone en la mano
		_attach_weapon(fighter, visual)
		# y su armadura real (`Fighter.armor_by_slot`), con el cuerpo de su raza
		_attach_armor(fighter, visual)
		# y la guardia como idle (carril CG: su arma tambien va adelante)
		GP.install_idle(visual.ap, visual.skeleton, String(visual.skel_path), fighter)
		# IA determinista por miembro (semilla fija: misma escuadra = mismas
		# decisiones) y su propio estado de ataque/animacion.
		var ai = EAI.new(enemy_seed * 31 + i + 1, techs)
		enemy_units.append({
			"fighter": fighter, "visual": visual, "index": i,
			"looted": false, "ai": ai,
			"tl": null, "anim": null, "clip_kind": "",
			"decision": {}, "hit_index": 0, "attacks": 0,
			"block_intent": false, "block_timer": 0.0,
		})
	target_index = 0
	_sync_target()
	_layout_squad()
	# escuadra nueva: el saludo anterior no vale (era de otro rival)
	talk_line = ""
	last_greeting = {}


## Equipo determinista de la demo (ver `DEMO_*`): arma instanciada y las 5
## piezas del set por defecto con `DEMO_ARMOR_QUALITY`. No cambia teclas ni
## reglas; solo el equipo de P1 y de cada miembro de la escuadra.
func _equip_demo(fighter) -> void:
	fighter.equip_weapon_grade(DEMO_WEAPON_TYPE, DEMO_WEAPON_MAKER,
			DEMO_WEAPON_MODEL)
	fighter.equip_set(demo_armor_set())


## CARRL CA: cuelga de `hand.R` la malla del arma EQUIPADA (`weapon_visual.gd`)
## y oculta la katana integrada del `.glb`. Sin arma = puños. Si el modelo no
## trae esqueleto, se queda sin visual (no rompe la arena).
func _attach_weapon(fighter, visual: Dictionary) -> void:
	var wv = WVIS.new()
	var model: Node3D = visual.get("model")
	if not wv.attach(fighter, model, String(visual.get("skel_path", ""))):
		return
	visual["weapon_visual"] = wv


## Un frame de la capa de arma: `refresh` solo reconstruye si cambio el arma
## (equipar desde el inventario) o el brazo (amputacion / protesis). No duplica.
func _sync_weapons() -> void:
	if p1 != null and p1.has("weapon_visual"):
		p1["weapon_visual"].refresh(f1)
		# CG: si equipa/desequipa desde el inventario, el idle cambia solo
		# (guardia con arma, reposo de siempre sin arma). Barato si nada cambia.
		GP.sync_idle(p1.ap, p1.skeleton, p1.skel_path, f1)
	for unit in enemy_units:
		var visual: Dictionary = unit.visual
		if visual.has("weapon_visual"):
			visual["weapon_visual"].refresh(unit.fighter)
			GP.sync_idle(visual.ap, visual.skeleton,
					String(visual.skel_path), unit.fighter)


## CARRL CF: monta encima del maniqui el CUERPO base (`body_<complexion>`) y una
## malla por slot con la armadura que lleva el `Fighter` (`armor_visual.gd`).
## Oculta el `M0_Body` del `.glb`, que trae armadura modelada. Si el modelo no
## trae esqueleto, se queda sin visual (no rompe la arena).
func _attach_armor(fighter, visual: Dictionary) -> void:
	var av = AVIS.new()
	var model: Node3D = visual.get("model")
	if not av.attach(fighter, model, String(visual.get("skel_path", ""))):
		return
	visual["armor_visual"] = av


## Un frame de la capa de armadura: `refresh` solo reconstruye el slot que cambio
## (equipar desde el inventario), el cuerpo si cambio la complexion, o la
## visibilidad si amputaron. No duplica nodos.
func _sync_armor() -> void:
	if p1 != null and p1.has("armor_visual"):
		p1["armor_visual"].refresh(f1)
	for unit in enemy_units:
		var visual: Dictionary = unit.visual
		if visual.has("armor_visual"):
			visual["armor_visual"].refresh(unit.fighter)


## Las 5 piezas de `Fighter.DEFAULT_ARMOR_SET` con la calidad de la demo, en el
## formato `[{id, quality}]` que acepta `Fighter.equip_set`.
static func demo_armor_set() -> Array:
	var out := []
	for id in F.DEFAULT_ARMOR_SET:
		out.append({"id": String(id), "quality": DEMO_ARMOR_QUALITY})
	return out


## Apunta `f2`/`p2` al objetivo actual (lo demas del codigo sigue igual: un solo
## rival "activo" por golpe, como en el motor con `attack_slots`). Si el
## controlador de P1 ya existe, se le pasa el objetivo nuevo (carril BR).
func _sync_target() -> void:
	var unit: Dictionary = enemy_units[clampi(target_index, 0, enemy_units.size() - 1)]
	f2 = unit.fighter
	p2 = unit.visual
	if player_ai != null:
		player_ai.set_target(f2, p2.root)


# --- Control de P1 (carril BR): ordenes + pelea automatica -------------------
## Construye el controlador de P1. La orden de partida es ATACAR, asi que P1
## engancha solo (modelo de Kenshi): el jugador no pulsa "atacar" en cada golpe.
## La faccion solo aporta `feint` y `standoff` (doctrina del tema).
func _build_player_controller() -> void:
	player_ai = PC.new(P1_SEED, techs)
	player_ai.set_faction(P1_FACTION)
	player_ai.set_actors(f1, p1.root, f2, p2.root, consts)
	p1_walk_phase = 0.0
	p1_walking = false


## Tecnica de P1 cerrada (o ninguna): se puede lanzar otra. Un amago (FEINT)
## NO cuenta: durante su recuperacion corta el controlador no debe encadenar
## otra tecnica (la libera `_process` al acabar `feint_timer`).
func _p1_free() -> bool:
	if tl == null:
		return true
	return tl.state in [TL.State.DONE, TL.State.CLASHED,
			TL.State.CANCELLED, TL.State.STAGGER]


## Distancia en el plano XZ entre P1 y el objetivo actual (m).
func p1_target_distance() -> float:
	if p1 == null or p2 == null:
		return 0.0
	var a: Vector3 = p1.root.global_position
	var b: Vector3 = p2.root.global_position
	return Vector2(b.x - a.x, b.z - a.z).length()


## True si el arma de P1 llega al objetivo (`Damage.reach_m` + el margen
## PROVISIONAL de `EnemyAI`). Un golpe automatico fuera de alcance es un FALLO.
func p1_in_reach() -> bool:
	if f1 == null:
		return false
	return p1_target_distance() <= DMG.reach_m(f1.weapon, consts) \
			+ EAI.REACH_MARGIN_M


## Un frame del controlador: decide, mueve a P1 y lanza su tecnica si toca.
## La orden y la decision las pone `player_controller.gd`; aqui solo se APLICAN.
func _process_player(delta: float) -> void:
	p1_walking = false
	if player_ai == null or player_ai.manual or delta <= 0.0:
		return
	if ko_timer > 0.0 or not _round_live():
		return
	var decision: Dictionary = player_ai.tick(delta)
	var action := String(decision.get("action", ""))
	var factor := clampf(f1.move_speed_factor(), 0.0, 1.0)
	if action == "acercarse":
		# paso de cierre: si la tecnica sigue viva se avanza SIN cambiar el clip
		# (el golpe manda en la pose); si esta cerrada, se reproduce el paso.
		_move_towards(p1.root, p2.root.global_position,
				PC.APPROACH_SPEED_MPS * factor, delta,
				float(decision.get("standoff_m", PC.MIN_SEPARATION_M)))
		_face(p1.root, p2.root.global_position)
		p1_walk_speed = PC.APPROACH_SPEED_MPS * factor
		p1_walking = bool(decision.get("walk", true)) and _p1_free() \
				and p1_walk_speed > 0.0
	elif action == "retirar":
		_move_away(p1.root, p2.root.global_position,
				PC.RETREAT_SPEED_MPS * factor, delta, PC.RETREAT_DISTANCE_M)
		p1_walk_speed = PC.RETREAT_SPEED_MPS * factor
		p1_walking = bool(decision.get("walk", true)) and _p1_free() \
				and p1_walk_speed > 0.0
	elif action == "atacar":
		_face(p1.root, p2.root.global_position)
		var tech: Dictionary = decision.get("tech", {})
		if _p1_free() and _new_attack(tech, true):
			player_ai.attack_started(f1, tech)


## Reproduce el paso en la fase actual y la avanza. La zancada fija la velocidad
## del ciclo (`walk_clip.phase_advance`), asi que el pie no patina.
func _play_walk(delta: float) -> void:
	var ap: AnimationPlayer = p1.ap
	var walk: Animation = ap.get_animation("walk")
	if walk == null or p1_walk_speed <= 0.0:
		GP.play_idle(ap)
		p1_walking = false
		return
	p1_walk_phase = fposmod(p1_walk_phase \
			+ WALK.phase_advance(p1_walk_speed, delta), 1.0)
	if ap.current_animation != "walk":
		GP.play_walk(ap)
	ap.seek(p1_walk_phase * walk.length, true)


# --- Ordenes del jugador (carril BR) -----------------------------------------
## ESPACIO: atacar al objetivo (enganchar). Devuelve la orden resultante.
func engage() -> String:
	if player_ai == null:
		return ""
	player_ai.set_manual(false)
	player_ai.set_order(PC.ORDER_ATTACK)
	status = "orden: ATACAR %s  (la pelea sigue sola)" % f2.label
	_refresh_hud()
	return player_ai.order


## F: mantener posicion (no avanza; ataca si el rival entra en alcance).
func hold_position() -> String:
	if player_ai == null:
		return ""
	player_ai.set_manual(false)
	player_ai.set_order(PC.ORDER_HOLD)
	status = "orden: MANTENER posicion  (ataca en alcance, no avanza)"
	_refresh_hud()
	return player_ai.order


## R: retirarse hasta `PlayerController.RETREAT_DISTANCE_M` y dejar de atacar.
func retreat() -> String:
	if player_ai == null:
		return ""
	player_ai.set_manual(false)
	player_ai.set_order(PC.ORDER_RETREAT)
	status = "orden: RETIRARSE a %.0f m  (ESPACIO para volver)" \
			% PC.RETREAT_DISTANCE_M
	_refresh_hud()
	return player_ai.order


## M: modo manual de depuracion (ESP ataca, C amaga, B bloqueo de P2).
func toggle_manual() -> bool:
	if player_ai == null:
		return false
	player_ai.set_manual(not player_ai.manual)
	p1_walking = false
	if player_ai.manual:
		status = "MODO MANUAL  (ESP ataca, C amaga, B bloqueo de P2; M vuelve a AUTO)"
	else:
		status = "MODO AUTO  (ordenes: ESPACIO atacar, F mantener, R retirar)"
	_refresh_hud()
	return player_ai.manual


## Fija el objetivo `index` si esta en pie. Devuelve true si cambio.
func select_target(index: int) -> bool:
	if enemy_units.is_empty():
		return false
	var i := clampi(index, 0, enemy_units.size() - 1)
	var fighter = enemy_units[i].fighter
	if fighter.is_ko() or fighter.is_dead():
		return false
	if i == target_index:
		return false
	_switch_target(i)
	return true


## TAB: siguiente rival en pie (rotacion). False si no hay otro.
func next_target() -> bool:
	if enemy_units.size() <= 1:
		return false
	for step in range(1, enemy_units.size() + 1):
		var i := (target_index + step) % enemy_units.size()
		var fighter = enemy_units[i].fighter
		if fighter.is_ko() or fighter.is_dead():
			continue
		if i == target_index:
			return false
		_switch_target(i)
		return true
	return false


## Cambio de objetivo por orden del jugador: corta la tecnica de P1 (no se pega
## a un rival que ya no es el objetivo) y resincroniza el controlador.
func _switch_target(index: int) -> void:
	tl = null
	GP.play_idle(p1.ap)
	p1_walking = false
	_clear_enemy_attacks()
	target_index = index
	_sync_target()
	_layout_squad()
	talk_line = ""
	status = "objetivo: %s  (%d/%d en pie)  orden %s" % [
		f2.label, alive_enemies(), enemy_units.size(), _order_text()]
	_refresh_hud()


## Coloca la escuadra: los `max_attackers` primeros vivos delante y el resto
## esperando detras. Es la posicion de partida; luego la IA mueve a los vivos
## (`_process_enemy_ai`): el objetivo se acerca a P1 y los demas al anillo de
## espera.
func _layout_squad() -> void:
	var front := 0
	for i in enemy_units.size():
		var unit: Dictionary = enemy_units[i]
		var visual: Dictionary = unit.visual
		var fighter = unit.fighter
		var down: bool = fighter.is_ko() or fighter.is_dead()
		if i == target_index:
			visual.root.position = Vector3(0.9, 0, 0)
		elif not down and front < max_attackers:
			front += 1
			visual.root.position = Vector3(0.9, 0, -UNIT_SPACING * front)
		else:
			visual.root.position = Vector3(1.9, 0, UNIT_SPACING * (i - max_attackers + 1))
		visual.root.rotation.y = PI / 2.0


# --- IA de la escuadra (carril AV) -------------------------------------------
## P1 esta en windup/swing: la IA puede intentar bloquear ese golpe.
func p1_attacking() -> bool:
	return tl != null and tl.state in [TL.State.WINDUP, TL.State.SWING] \
			and not f1.is_staggered()


## Indices de las unidades con hueco de ataque AHORA: el objetivo y los
## siguientes vivos hasta `max_attackers` (los slots medidos de la raza). El
## resto espera su turno y no ataca.
func _attacker_indices() -> Array:
	var out: Array = []
	for i in enemy_units.size():
		var fighter = enemy_units[i].fighter
		if fighter.is_ko() or fighter.is_dead():
			continue
		if i == target_index:
			out.push_front(i)
		elif out.size() < max_attackers:
			out.append(i)
	out.sort()
	return out


## True si la unidad `index` ocupa un hueco de ataque.
func is_attacker(index: int) -> bool:
	return _attacker_indices().has(index)


## Consume la intencion de bloqueo de la unidad `index` (una por golpe de P1).
## La tirada ya la hizo `EnemyAI`; aqui solo se aplica y se limpia.
func consume_block_intent(index: int) -> bool:
	if index < 0 or index >= enemy_units.size():
		return false
	var unit: Dictionary = enemy_units[index]
	if not bool(unit.get("block_intent", false)):
		return false
	unit["block_intent"] = false
	unit["block_timer"] = 0.0
	return true


## Un frame de la escuadra: decide con `EnemyAI`, mueve hacia el objetivo o el
## anillo de espera y avanza las lineas de tiempo de sus ataques.
func _process_enemy_ai(delta: float) -> void:
	if enemy_units.is_empty() or f1 == null or delta <= 0.0:
		return
	var p1pos: Vector3 = p1.root.global_position
	var attackers: Array = _attacker_indices()
	var attacking := p1_attacking()
	for i in enemy_units.size():
		var unit: Dictionary = enemy_units[i]
		var fighter = unit.fighter
		var ai = unit.get("ai")
		if ai != null:
			ai.tick(delta)
		unit["block_timer"] = maxf(0.0,
				float(unit.get("block_timer", 0.0)) - delta)
		if float(unit["block_timer"]) <= 0.0:
			unit["block_intent"] = false
		if fighter.is_ko() or fighter.is_dead():
			continue
		var visual: Dictionary = unit.visual
		var pos: Vector3 = visual.root.global_position
		var distance := Vector2(p1pos.x - pos.x, p1pos.z - pos.z).length()
		var decision: Dictionary = {}
		if ai != null:
			decision = ai.decide(fighter, f1, distance, consts,
					{"target_attacking": attacking})
			unit["decision"] = decision
		if i == target_index and String(decision.get("action", "")) == "block":
			unit["block_intent"] = true
			unit["block_timer"] = ENEMY_BLOCK_INTENT_S
		if attackers.has(i):
			_step_engaged(unit, p1pos, delta, decision)
		else:
			_step_waiting(unit, p1pos, delta)
		_advance_enemy_timeline(unit, delta)
		if ko_timer > 0.0:
			return
	_refresh_hud()


## Unidad con hueco de ataque: se acerca, ataca, bloquea o se retira.
func _step_engaged(unit: Dictionary, p1pos: Vector3, delta: float,
		decision: Dictionary) -> void:
	var fighter = unit.fighter
	var visual: Dictionary = unit.visual
	var action := String(decision.get("action", "idle"))
	var move_factor := clampf(fighter.move_speed_factor(), 0.0, 1.0)
	var reach: float = DMG.reach_m(fighter.weapon, consts)
	if action == "retreat":
		_move_away(visual.root, p1pos, ENEMY_RETREAT_SPEED * move_factor, delta,
				reach + 1.2)
	elif action == "approach":
		var standoff: float = maxf(ENEMY_STANDOFF_MIN,
				reach * ENEMY_STANDOFF_FRACTION)
		_move_towards(visual.root, p1pos, ENEMY_APPROACH_SPEED * move_factor,
				delta, standoff)
		_face(visual.root, p1pos)
	elif action == "attack":
		_face(visual.root, p1pos)
		if _enemy_free(unit):
			_start_enemy_attack(int(unit.index), decision.get("tech", {}))


## Unidad sin hueco: se acerca al anillo de espera y se queda ahi (no ataca).
func _step_waiting(unit: Dictionary, p1pos: Vector3, delta: float) -> void:
	var fighter = unit.fighter
	var visual: Dictionary = unit.visual
	var slot := Vector3(p1pos.x + ENEMY_HOLD_DISTANCE, 0.0,
			UNIT_SPACING * float(int(unit.index) + 1))
	_move_towards(visual.root, slot,
			ENEMY_APPROACH_SPEED * clampf(fighter.move_speed_factor(), 0.0, 1.0),
			delta, 0.05)


## Mueve en linea recta hacia `to` sin pasar de `stop_distance` (en el plano XZ).
func _move_towards(root: Node3D, to: Vector3, speed: float, delta: float,
		stop_distance: float) -> void:
	var pos: Vector3 = root.global_position
	var flat := Vector3(to.x - pos.x, 0.0, to.z - pos.z)
	var dist := flat.length()
	if dist <= stop_distance or dist <= 0.001 or speed <= 0.0:
		return
	var step := minf(speed * delta, dist - stop_distance)
	root.global_position = pos + flat / dist * step


## Se aleja de `from` hasta `keep_distance` (retirada).
func _move_away(root: Node3D, from: Vector3, speed: float, delta: float,
		keep_distance: float) -> void:
	var pos: Vector3 = root.global_position
	var flat := Vector3(pos.x - from.x, 0.0, pos.z - from.z)
	var dist := flat.length()
	if dist >= keep_distance or dist <= 0.001 or speed <= 0.0:
		return
	var step := minf(speed * delta, keep_distance - dist)
	root.global_position = pos + flat / dist * step


## Gira el cuerpo hacia `to` (el modelo mira a -Z; ver `_spawn_fighter`).
func _face(root: Node3D, to: Vector3) -> void:
	var flat := Vector3(to.x - root.global_position.x, 0.0,
			to.z - root.global_position.z)
	if flat.length() <= 0.001:
		return
	root.rotation.y = atan2(-flat.x, -flat.z)


## La unidad puede empezar una tecnica nueva (no tiene una viva).
func _enemy_free(unit: Dictionary) -> bool:
	var etl = unit.get("tl")
	if etl == null:
		return true
	return etl.state in [TL.State.DONE, TL.State.CLASHED, TL.State.FEINT,
			TL.State.CANCELLED, TL.State.STAGGER]


## Arranca una tecnica del miembro: su clip, su `AnimationPlayer`, su linea de
## tiempo y la tirada de bloqueo de P1 (con las skills medidas).
func _start_enemy_attack(index: int, tech: Dictionary) -> void:
	if tech.is_empty() or index < 0 or index >= enemy_units.size():
		return
	var unit: Dictionary = enemy_units[index]
	var fighter = unit.fighter
	var visual: Dictionary = unit.visual
	var clip := CS.build(visual.skeleton, visual.skel_path, tech)
	unit["anim"] = clip.anim
	unit["clip_kind"] = String(clip.clip)
	if not bool(clip.valid):
		push_warning("arena_model: retimer invalido para "
				+ String(tech.get("id", "?")))
	_install(visual.ap, "swing", clip.anim)
	visual.ap.play("swing")
	visual.ap.seek(0.0, true)
	var etl := TL.new(tech)
	# El bloqueo de P1 lo tira su CONTROLADOR (carril BR): misma probabilidad
	# medida (`Damage.block_chance` via `Fighter.block_chance`) pero sin tecla.
	# En modo manual vuelve `Fighter.block_roll`, como antes.
	if player_ai != null and not player_ai.manual:
		etl.blocked = player_ai.resolve_block(fighter)
	else:
		etl.blocked = f1.block_roll(fighter.attack_skill_effective(), consts)
	etl.impact.connect(_on_enemy_impact.bind(index))
	etl.clash.connect(_on_enemy_clash.bind(index))
	etl.start()
	unit["tl"] = etl
	unit["attacks"] = int(unit.get("attacks", 0)) + 1
	var ai = unit.get("ai")
	if ai != null:
		ai.attack_started(fighter, tech)
	status = "%s ataca a P1  [%s]  %s  (bloqueo de P1 %.0f%%)" % [
		fighter.label, String(clip.clip), String(tech.get("id", "?")),
		f1.last_block_chance]
	_refresh_hud()


## Avanza la tecnica del miembro y mueve su clip por tiempo (igual que P1).
func _advance_enemy_timeline(unit: Dictionary, delta: float) -> void:
	var etl = unit.get("tl")
	if etl == null:
		return
	var visual: Dictionary = unit.visual
	if etl.state == TL.State.STAGGER:
		GP.play_idle(visual.ap)
		return
	if delta > 0.0:
		etl.advance(delta)
	if unit.get("tl") != etl:
		return          # la tecnica murio dentro de `advance()` (KO/rotacion)
	if etl.state in [TL.State.DONE, TL.State.CLASHED]:
		GP.play_idle(visual.ap)
		return
	var anim = unit.get("anim")
	if anim != null:
		visual.ap.seek(minf(etl.t, anim.length), true)


## Impacto de una tecnica de la escuadra sobre P1: vida por zona, sangre y stun.
func _on_enemy_impact(hit: int, index: int) -> void:
	hit_stop = HIT_STOP
	if index < 0 or index >= enemy_units.size():
		return
	var unit: Dictionary = enemy_units[index]
	var etl = unit.get("tl")
	if etl == null or not _round_live():
		return
	# mismo criterio que P1: un golpe bloqueado lo cobra el clash, no el impacto
	if etl.blocked or etl.state in [TL.State.FEINT, TL.State.CANCELLED,
			TL.State.STAGGER]:
		return
	var fighter = unit.fighter
	var part := _enemy_part(unit, hit)
	var dmg: Dictionary = DMG.hit(fighter.weapon, f1.armor_for(part), part,
			fighter.attack_skill_effective(), consts)
	var res: Dictionary = f1.take_hit(dmg, part,
			float(fighter.weapon.get("bleed_mult", 1.0)))
	combat_stats["hits_taken"] = int(combat_stats.get("hits_taken", 0)) + 1
	status = "%s [%s] | IMPACTO a P1 %s [%s]  -%.1f  (P1 %s, sangre %s)  t=%.3fs" % [
		fighter.label, String(unit.get("clip_kind", "")), _part_label(part),
		f1.armor_id_for(part), float(res.applied), f1.hp_text(), f1.blood_text(),
		etl.t]
	_refresh_hud()
	_check_ko()


## P1 bloqueo el golpe de la escuadra: entra el mismo `Damage.hit()` escalado
## por el factor PROVISIONAL de `fighter.gd` en la parte que tocaba.
func _on_enemy_clash(index: int) -> void:
	hit_stop = HIT_STOP
	if index < 0 or index >= enemy_units.size():
		return
	var unit: Dictionary = enemy_units[index]
	var etl = unit.get("tl")
	if etl == null or not _round_live():
		return
	var fighter = unit.fighter
	var part := _enemy_part(unit, 1)
	var dmg: Dictionary = DMG.hit(fighter.weapon, f1.armor_for(part), part,
			fighter.attack_skill_effective(), consts)
	var reduced: Dictionary = F.scale_damage(dmg, F.PROVISIONAL_BLOCK_DAMAGE_MULT)
	var res: Dictionary = f1.take_hit(reduced, part,
			float(fighter.weapon.get("bleed_mult", 1.0)))
	combat_stats["blocks"] = int(combat_stats.get("blocks", 0)) + 1
	status = "%s [%s] | P1 BLOQUEA %s  -%.1f  (P1 %s, sangre %s)  t=%.3fs" % [
		fighter.label, String(unit.get("clip_kind", "")), _part_label(part),
		float(res.applied), f1.hp_text(), f1.blood_text(), etl.t]
	_refresh_hud()
	_check_ko()


## Parte del golpe de un miembro: `limb` de la tecnica (medido) o la rotacion
## determinista `PART_CYCLE` si trae 4. El contador es propio de cada unidad.
func _enemy_part(unit: Dictionary, hit: int) -> String:
	var limb := DATA.NO_LIMB
	var part := ""
	var etl = unit.get("tl")
	if etl != null:
		limb = DATA.limb_for_hit(etl.tech, hit)
		part = DATA.part_for_limb(limb)
	if part != "":
		return part
	var idx := int(unit.get("hit_index", 0))
	unit["hit_index"] = idx + 1
	return String(PART_CYCLE[idx % PART_CYCLE.size()])


## Corta todas las tecnicas de la escuadra (cambio de objetivo, KO o reset).
func _clear_enemy_attacks() -> void:
	for unit in enemy_units:
		unit["tl"] = null
		unit["block_intent"] = false
		unit["block_timer"] = 0.0
		unit["decision"] = {}
		if unit.get("visual") != null:
			GP.play_idle(unit.visual.ap)


## Linea de HUD con el estado de cada miembro (`> P2-1 attack Cut left`).
func _ai_text() -> String:
	if enemy_units.is_empty():
		return "IA P2: -"
	var bits := []
	for unit in enemy_units:
		var fighter = unit.fighter
		if fighter.is_ko() or fighter.is_dead():
			bits.append("%s caido" % fighter.label)
			continue
		var mark := "> " if int(unit.get("index", -1)) == target_index else ""
		bits.append("%s%s %s" % [mark, fighter.label,
				EAI.decision_text(unit.get("decision", {}))])
	return "IA P2: " + " · ".join(bits)


# --- Botin -------------------------------------------------------------------
## Nivel de botin de un ROL de escuadra (`default/bar/residents/roaming/special`).
## Desconocido -> `low` (el que llama lo marca en `loot_tier_source`). Los
## niveles son medidos (`loot_tiers`); la asignacion rol -> nivel es HIPOTESIS.
static func loot_tier_for(role: String) -> String:
	return String(LOOT_TIER_BY_ROLE.get(role, LOOT_FALLBACK_TIER))


## Semilla del botin de un miembro en la ronda actual. Determinista y sin
## depender del orden de los golpes: mismo miembro + misma ronda = mismo botin.
func loot_seed_for(index: int) -> int:
	return LOOT_SEED_BASE + index * LOOT_SEED_STEP + loot_round * LOOT_SEED_ROUND


## Tira el botin de la unidad `index` UNA vez (marca `looted`). Devuelve `{}` si
## ya se tiro. No toca al luchador: esto no es equipo, es lo que suelta al caer.
func _roll_loot(index: int) -> Dictionary:
	if index < 0 or index >= enemy_units.size():
		return {}
	var unit: Dictionary = enemy_units[index]
	if bool(unit.get("looted", false)):
		return {}
	var seed := loot_seed_for(index)
	var drops: Array = ECON.loot_for(loot_tier, seed)
	var value := 0
	var price := 0
	for drop in drops:
		var qty := int(drop.get("qty", 0))
		value += int(drop.get("value", 0)) * qty
		price += int(drop.get("unit_price", 0)) * qty
	var entry := {
		"unit": String(unit.fighter.label),
		"tier": loot_tier,
		"seed": seed,
		"drops": drops,
		"value": value,
		"price": price,
		"picked": false,
	}
	unit["looted"] = true
	loot_log.append(entry)
	return entry


## Recoge en el inventario de P1 el botin de la ronda que aun no se haya
## recogido (`picked == false`). Automatico al caer (`auto_pickup`) y manual con
## `G`; es idempotente: lo ya recogido no se suma dos veces.
##
## Devuelve `{ok, added: {id: qty}, rejected: [...], count, weight, dropped}`:
## `dropped` = unidades que ya estaban recogidas (no se tocan). Si algun id se
## rechaza (no existe en las tablas), la entrada queda sin marcar para poder
## revisarla y el HUD lo dice.
func pick_up_loot() -> Dictionary:
	var out := {"ok": true, "added": {}, "rejected": [], "count": 0,
			"weight": 0.0, "dropped": 0}
	if f1 == null:
		out["ok"] = false
		last_pickup = out
		return out
	for entry in loot_log:
		if bool(entry.get("picked", false)):
			for drop in entry.get("drops", []):
				out["dropped"] += int(drop.get("qty", 0))
			continue
		var res: Dictionary = f1.pick_up(entry.get("drops", []))
		for item_id in res.get("added", {}):
			out["added"][item_id] = int(out["added"].get(item_id, 0)) \
					+ int(res["added"][item_id])
		out["count"] += int(res.get("count", 0))
		out["rejected"].append_array(res.get("rejected", []))
		if not bool(res.get("ok", true)):
			out["ok"] = false
		if (res.get("rejected", []) as Array).is_empty():
			entry["picked"] = true
	out["weight"] = f1.inventory_weight()
	last_pickup = out
	return out


## Resumen de una recogida para el HUD/estado: `meat×2 · steel_bars×1` ("-" si
## no entro nada).
static func pickup_text(added: Dictionary) -> String:
	if added.is_empty():
		return "-"
	var ids := added.keys()
	ids.sort()
	var bits: Array = []
	for item_id in ids:
		bits.append("%s×%d" % [String(item_id), int(added[item_id])])
	return " · ".join(bits)


## Linea del HUD del inventario de P1: `meat×2 · steel_bars×1  (12.0 kg)`, o
## `-` si esta vacio.
func inventory_hud_text() -> String:
	if f1 == null or f1.inventory.is_empty():
		return "-"
	return "%s  (%.1f kg)" % [f1.inventory_text(), f1.inventory_weight()]


## Resumen de una tirada para el HUD / la linea de estado: `steel_bars×2 · meat×1`.
static func drops_text(drops: Array) -> String:
	var bits: Array = []
	for drop in drops:
		bits.append("%s×%d" % [String(drop.get("item_id", "")), int(drop.get("qty", 0))])
	return " · ".join(bits)


## Linea del HUD con TODO el botin de la ronda (`botin: id×n, ...`).
func loot_text() -> String:
	if loot_log.is_empty():
		return "botin: -"
	var bits: Array = []
	for entry in loot_log:
		var txt := String(drops_text(entry.get("drops", [])))
		if txt != "":
			bits.append("%s (%s)" % [txt, String(entry.get("unit", ""))])
	return "botin (%s): %s" % [loot_tier, " · ".join(bits)]


## Monta un luchador visual. `with_walk` instala ademas el paso procedural de
## `walk_clip.gd` (solo P1: la escuadra se mueve sin clip, ver `docs/m2-ia.md`).
func _spawn_fighter(color: Color, pos: Vector3, yaw: float,
		with_walk := false) -> Dictionary:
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
		if with_walk:
			_install(ap, "walk", WALK.build(sk, f.skel_path).anim)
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


## P1 puede atacar si el brazo que empuna sigue usable (skill efectiva > 0).
func p1_can_attack() -> bool:
	return f1.attack_skill_effective() > 0.0


## Arranca una tecnica de P1. `tech` vacio = la elige el selector con los datos
## MEDIDOS (categoria del arma, distancia al objetivo y skill efectiva), que es
## lo que hace el controlador. `auto = true` marca el golpe como lanzado por el
## controlador: ese golpe solo cobra si el rival esta en alcance (`_on_impact`),
## porque P1 lo decidio desde lejos. Las llamadas manuales (depuracion) no
## cambian de comportamiento. Devuelve true si arranco.
func _new_attack(tech: Dictionary = {}, auto := false) -> bool:
	# Brazo que empuna destruido = no puede atacar (`collapse part` deshabilita el
	# miembro; X §4.4). Sin esto el ataque sale con skill 0: dano de suelo y el
	# rival bloquea contra skill 0, que es lo que el carril AE midio como el
	# artefacto de los duelos eternos (docs/m2-balance.md §5.2).
	if not p1_can_attack():
		tl = null
		GP.play_idle(p1.ap)
		status = "%s brazo inutilizado  -  no puede atacar" % f1.label
		_refresh_hud()
		return false
	if tech.is_empty():
		tech = selector.pick(String(f1.weapon.get("category", "unarmed")),
				p1_target_distance(), f1.attack_skill_effective())
	if tech.is_empty():
		push_error("arena_model: ninguna tecnica valida para "
				+ String(f1.weapon.get("category", "?")))
		return false
	p1_auto_swing = auto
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
	# Si la IA del objetivo decidio bloquear este frame, manda su intencion (la
	# tirada ya la hizo `EnemyAI` sin tocar el Fighter); se consume aqui.
	var blocked := false
	if f2.is_staggered():
		blocked = false
		f2.last_block_chance = 0.0
	elif p2_block:
		blocked = true
		f2.last_block_chance = 100.0
	elif consume_block_intent(target_index):
		blocked = true
		f2.last_block_chance = f2.block_chance(f1.attack_skill_effective(), consts)
	else:
		blocked = f2.block_roll(f1.attack_skill_effective(), consts)

	tl = TL.new(tech)
	tl.blocked = blocked
	tl.impact.connect(_on_impact)
	tl.clash.connect(_on_clash)
	tl.phase_changed.connect(_on_phase)
	tl.start()
	combat_stats["swings"] = int(combat_stats.get("swings", 0)) + 1
	return true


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
	# Un golpe lanzado por el CONTROLADOR solo cobra si el rival esta en alcance
	# AHORA: P1 decide atacar al entrar en alcance, pero el objetivo puede
	# retroceder durante el windup. Las llamadas manuales (depuracion, tests) no
	# se filtran: se comportan como antes.
	if p1_auto_swing and not p1_in_reach():
		status = "%s [%s] | FALLO  fuera de alcance (%.2f m > %.2f m)  t=%.3fs" % [
			tl.tech.id, clip_kind, p1_target_distance(),
			DMG.reach_m(f1.weapon, consts) + EAI.REACH_MARGIN_M, tl.t]
		_refresh_hud()
		return
	var part := _hit_part(_hit)
	var dmg: Dictionary = DMG.hit(f1.weapon, f2.armor_for(part), part,
			f1.attack_skill_effective(), consts)
	var res: Dictionary = f2.take_hit(dmg, part, _attacker_bleed_mult())
	combat_stats["hits"] = int(combat_stats.get("hits", 0)) + 1
	status = "%s [%s] | IMPACTO %s [%s]%s  -%.1f  (P2 %s, sangre %s)  t=%.3fs%s" % [
		tl.tech.id, clip_kind, _part_label(part), f2.armor_id_for(part),
		_part_source(), float(res.applied), f2.hp_text(), f2.blood_text(), tl.t,
		_hit_notes(res)]
	_check_ko()


func _on_clash() -> void:
	hit_stop = HIT_STOP
	if tl == null or not _round_live():
		return
	if p1_auto_swing and not p1_in_reach():
		status = "%s [%s] | FALLO  fuera de alcance (%.2f m)  t=%.3fs" % [
			tl.tech.id, clip_kind, p1_target_distance(), tl.t]
		_refresh_hud()
		return
	var dir: Vector3 = (p1.root.position - p2.root.position).normalized()
	p1.root.position += dir * 0.25
	p2.root.position -= dir * 0.25
	# El bloqueo no anula el golpe: entra el mismo `Damage.hit()` escalado por el
	# factor PROVISIONAL de fighter.gd, en la parte que tocaba.
	var part := _hit_part(1)
	var dmg: Dictionary = DMG.hit(f1.weapon, f2.armor_for(part), part,
			f1.attack_skill_effective(), consts)
	var reduced: Dictionary = F.scale_damage(dmg, F.PROVISIONAL_BLOCK_DAMAGE_MULT)
	var res: Dictionary = f2.take_hit(reduced, part, _attacker_bleed_mult())
	combat_stats["blocked_hits"] = int(combat_stats.get("blocked_hits", 0)) + 1
	status = "%s [%s] | CLASH %s [%s]%s  -%.1f  (bloqueo, P2 %s, sangre %s)  t=%.3fs%s" % [
		tl.tech.id, clip_kind, _part_label(part), f2.armor_id_for(part),
		_part_source(), float(res.applied), f2.hp_text(), f2.blood_text(), tl.t,
		_hit_notes(res)]
	_check_ko()


## `bleed mult` del arma de P1 (katana 1.2, maza 0.3): es dato de `weapons.json`
## y solo afecta a la sangre, no al dano.
func _attacker_bleed_mult() -> float:
	return float(f1.weapon.get("bleed_mult", 1.0))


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


## Cola para el HUD: amputacion, muerte o desangrado que haya provocado el golpe.
func _hit_notes(res: Dictionary) -> String:
	var notes := ""
	if bool(res.get("severed", false)):
		notes += "  SEVERED"
	if bool(res.get("dead", false)):
		notes += "  MUERTO"
	if bool(res.get("ko_blood", false)):
		notes += "  DESANGRADO %.0fs" % f2.blood_ko_timer
	return notes


## Tratamiento de P1 con `H`. Prioridad: si sangra, **venda**; si no, **botiquin**
## en la parte mas danada que se pueda tratar. Devuelve el dict de
## `Fighter.apply_treatment` (con `ok=false` y `error` si no habia nada que
## hacer). No toca `tl`: tratar no ataca ni interrumpe la tecnica en curso.
func try_treatment() -> Dictionary:
	if f1 == null:
		return {"ok": false, "error": "sin luchador"}
	if ko_timer > 0.0 or f1.is_ko() or f1.is_dead():
		status = "P1 fuera de combate  -  no se puede tratar"
		_refresh_hud()
		return {"ok": false, "error": "P1 fuera de combate"}
	var res: Dictionary
	if f1.bleed_rate > 0.0:
		res = f1.apply_treatment(TREATMENT_BANDAGE_ID)
	else:
		var part: String = f1.worst_damaged_part()
		if part == "":
			status = "nada que tratar  -  P1 sin heridas abiertas ni partes danadas"
			_refresh_hud()
			return {"ok": false, "error": "nada que tratar"}
		res = f1.apply_treatment(TREATMENT_MEDKIT_ID, part)
	if bool(res.get("ok", false)):
		combat_stats["treatments"] = int(combat_stats.get("treatments", 0)) + 1
	status = _treatment_text(res)
	_refresh_hud()
	return res


## Pone a cero los contadores de progresión (el campamento lo llama al montar la
## arena, porque `_ready` lanza una técnica de demo que no es del jugador).
func reset_combat_stats() -> void:
	combat_stats = {"swings": 0, "hits": 0, "blocked_hits": 0, "blocks": 0,
			"hits_taken": 0, "feints": 0, "treatments": 0}


## Linea del HUD para un tratamiento: que se uso y que efecto tuvo.
func _treatment_text(res: Dictionary) -> String:
	if not bool(res.get("ok", false)):
		return "tratamiento: " + String(res.get("error", "?"))
	var charges := float(res.get("charges", 0.0))
	if String(res.get("kind", "")) == F.TREATMENT_VENDA:
		return "VENDA %s  -  sangrado detenido (sangre %s, -%.0f cargos)" % [
			String(res.get("item_id", "")), f1.blood_text(), charges]
	var part := String(res.get("part", ""))
	var note := ""
	if not bool(res.get("usable_before", true)) and bool(res.get("usable_after", false)):
		note = "  (parte usable de nuevo)"
	return "BOTIQUIN %s en %s  -  +%.1f vida (P1 %s, sangre %s, -%.0f cargos)%s" % [
		String(res.get("item_id", "")), _part_label(part),
		float(res.get("healed", 0.0)), f1.hp_text(), f1.blood_text(), charges, note]


## Saludo del objetivo con `T` (carriles AW+BH). Pide un DIALOGUE a
## `NpcTalk.greeting` (determinista por miembro y ronda) y la FRASE al pack
## propio; deja en el HUD la frase, el id del nodo, las cajas, las condiciones y
## las opciones. No toca `tl`, la vida, la IA ni el botin: la pelea sigue
## exactamente igual. El texto de Kenshi no se copia ni se guarda.
func talk_to_target() -> Dictionary:
	if f2 == null:
		return {}
	var opts := {"faction": talk_faction, "relation": talk_relation}
	if talk_text_faction != "":
		opts["text_faction"] = talk_text_faction
	if talk_player_faction != "":
		# la relacion sale del dato medido (`Faction.relation`), no de la constante
		opts.erase("relation")
		opts["player_faction"] = talk_player_faction
	var seed_value := talk_seed + target_index * TALK_SEED_MEMBER \
			+ loot_round * TALK_SEED_ROUND
	last_greeting = TALK.greeting(f2, seed_value, opts)
	talk_line = TALK.summary(last_greeting)
	_refresh_hud()
	return last_greeting


## Recogida manual con `G` (la automatica ya lo hace al caer). Idempotente: lo
## que ya esta en el inventario no se suma dos veces. Deja el resultado en la
## linea de estado y lo devuelve.
func try_pick_up() -> Dictionary:
	if f1 == null:
		return {"ok": false, "error": "sin luchador"}
	var res := pick_up_loot()
	var rejected: Array = res.get("rejected", [])
	var added: Dictionary = res.get("added", {})
	if not rejected.is_empty():
		status = "recoger: %d id(s) rechazado(s)  -  entro: %s  (inv: %s)" % [
			rejected.size(), pickup_text(added), f1.inventory_text()]
	elif int(res.get("count", 0)) > 0:
		status = "RECOGIDO %s  -  inv: %s  (%.1f kg)" % [
			pickup_text(added), f1.inventory_text(), f1.inventory_weight()]
	else:
		status = "recoger: no hay botin pendiente  -  inv: %s" % f1.inventory_text()
	_refresh_hud()
	return res


func _unhandled_input(event: InputEvent) -> void:
	# --- ORDENES del jugador (carril BR) -----------------------------------
	if event.is_action_pressed("attack_p1"):
		# ESPACIO: en AUTO da la orden de ATACAR (engancha; la pelea sigue
		# sola). En MANUAL ataca a mano, como el banco de pruebas de antes.
		if player_ai != null and not player_ai.manual:
			engage()
		else:
			_manual_attack()
		return
	if event.is_action_pressed("hold_position"):
		hold_position()
		return
	if event.is_action_pressed("retreat_p1"):
		retreat()
		return
	if event.is_action_pressed("manual_mode"):
		toggle_manual()
		return
	if event.is_action_pressed("next_target"):
		if not next_target():
			status = "no hay otro objetivo en pie"
			_refresh_hud()
		return
	# `1..N`: fijar objetivo directo (teclas crudas: no son acciones del mapa).
	if event is InputEventKey and event.pressed and not event.echo:
		var digit := _digit_target(event as InputEventKey)
		if digit >= 0:
			if not select_target(digit):
				status = "objetivo %d no disponible (caido o ya es el actual)" % [
					digit + 1]
				_refresh_hud()
			return
	# click: fijar el rival mas cercano al puntero
	if event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var picked := target_at_screen((event as InputEventMouseButton).position)
		if picked >= 0:
			select_target(picked)
		return
	if event.is_action_pressed("block_p2"):
		# B ya no forma parte del combate: solo depura en modo manual.
		if player_ai == null or player_ai.manual:
			p2_block = not p2_block
			status = "bloqueo forzado de P2: %s" % ("si" if p2_block else "no (tirada)")
			_refresh_hud()
		return
	if event.is_action_pressed("treat_p1"):
		try_treatment()
	elif event.is_action_pressed("pick_up"):
		try_pick_up()
	elif event.is_action_pressed("talk_npc"):
		# T = saludar al objetivo (M3). Solo lee el grafo de dialogo: no toca el
		# combate, el botin ni la IA, y no interrumpe la tecnica en curso.
		talk_to_target()
	elif event.is_action_pressed("cancel_p1"):
		# C = amagar a mano (tambien en AUTO: es una orden puntual). Fuera de la
		# ventana NO aborta: la tecnica sigue y golpea.
		try_feint()


## Ataque manual (modo MANUAL o sin controlador): la tecla ESP de siempre.
func _manual_attack() -> void:
	if ko_timer > 0.0 or feint_timer > 0.0 or f1.is_staggered():
		return
	if not _p1_free():
		return
	_new_attack()


## Indice de objetivo de una tecla `1..9`, o -1 si no es una de ellas o no hay
## ese rival. No comprueba si esta en pie: eso lo hace `select_target`.
func _digit_target(event: InputEventKey) -> int:
	var code := event.keycode if event.keycode != 0 else event.physical_keycode
	var idx := int(code) - int(KEY_1)
	if idx < 0 or idx >= mini(9, enemy_units.size()):
		return -1
	return idx


## Rival mas cercano al puntero en pantalla (radio 140 px), o -1. No usa rayos:
## proyecta la posicion de cada rival y se queda con el mas cercano al click, que
## es lo que se espera al pinchar un muñeco.
func target_at_screen(pos: Vector2) -> int:
	var cam := get_viewport().get_camera_3d()
	if cam == null or enemy_units.is_empty():
		return -1
	var best := -1
	var best_d := 140.0
	for i in enemy_units.size():
		var fighter = enemy_units[i].fighter
		if fighter.is_ko() or fighter.is_dead():
			continue
		var p: Vector3 = enemy_units[i].visual.root.global_position \
				+ Vector3(0.0, 0.9, 0.0)
		if cam.is_position_behind(p):
			continue
		var d := cam.unproject_position(p).distance_to(pos)
		if d < best_d:
			best_d = d
			best = i
	return best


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
	GP.play_idle(p1.ap)
	combat_stats["feints"] = int(combat_stats.get("feints", 0)) + 1
	status = "%s | AMAGO t=%.3fs  (compromiso %.3fs, sin impacto ni dano)" % [
		tl.tech.id, tl.t, tl.commit_s()]
	_refresh_hud()
	return true


func _process(delta: float) -> void:
	# Aturdimiento y recuperacion corren siempre (tambien durante el hit-stop).
	# Se tickea la escuadra entera: un aturdido que espera turno tambien se
	# recupera (si no, entraria al combate con el stun congelado).
	f1.tick(delta)
	limbs.sync(f1, p1, self)   # BQ: desmembramiento visual
	for unit in enemy_units:
		unit.fighter.tick(delta)
		limbs.sync(unit.fighter, unit.visual, self)   # BQ: desmembramiento visual
	# CARRL CA: el arma en la mano. Barato: `refresh` sale sin tocar el arbol si
	# el arma y el estado del brazo no cambiaron.
	_sync_weapons()
	# CARRL CF: la armadura puesta. Igual de barato: si nada cambio, sale sin
	# tocar el arbol (clave cuerpo + id por slot + amputaciones).
	_sync_armor()

	# KO: se congela la pelea y se reinicia cuando pasa el temporizador.
	if ko_timer > 0.0:
		ko_timer -= delta
		if ko_timer <= 0.0:
			_reset_round()
		return

	if hit_stop > 0.0:
		hit_stop -= delta
		delta = 0.0

	# IA de la escuadra (carril AV): decidir, moverse y pegar a P1. Va antes del
	# reloj de P1 para que un KO de P1 corte el frame; con hit-stop `delta = 0`
	# no se mueve ni se tira nada (igual que P1).
	if enemy_ai_enabled and delta > 0.0:
		_process_enemy_ai(delta)
		if ko_timer > 0.0:
			return

	# CONTROLADOR DE P1 (carril BR): decide con las distancias ya movidas por la
	# escuadra, mueve a P1 y lanza su tecnica. La orden la manda el jugador.
	if delta > 0.0:
		_process_player(delta)

	# Amago AUTOMATICO: el controlador lo decidio al arrancar la tecnica y lo
	# suelta dentro de la ventana medida `[0, hesitate_s)`. Nunca despues.
	if tl != null and player_ai != null and not player_ai.manual \
			and player_ai.take_feint_due(tl):
		if try_feint():
			player_ai.note_feint()
			return

	# Amago: el reloj de la tecnica esta congelado (state FEINT). Se cuenta la
	# recuperacion corta y, al acabar, se libera la tecnica.
	if tl and tl.state == TL.State.FEINT:
		feint_timer -= delta
		GP.play_idle(p1.ap)
		if feint_timer <= 0.0:
			feint_timer = 0.0
			tl = null
			status = "amago recuperado  -  el controlador vuelve a enganchar"
			_refresh_hud()
		return

	# Atacante aturdido (hoy P2 no ataca, pero el estado existe): su tecnica se
	# corta en seco y no llega a golpear.
	if tl and f1.is_staggered() and tl.state in [TL.State.WINDUP, TL.State.SWING,
			TL.State.RECOVERY]:
		if tl.interrupt():
			GP.play_idle(p1.ap)
			status = "P1 ATURDIDO %.1fs  -  tecnica interrumpida" % f1.stagger_timer
			_refresh_hud()

	# CAMINAR manda sobre la pose cuando la tecnica ya esta cerrada: el paso se
	# reproduce en bucle a la cadencia que fija la velocidad (ver `walk_clip.gd`).
	if p1_walking:
		_play_walk(delta)
		return

	if tl and anim:
		if tl.state == TL.State.STAGGER:
			GP.play_idle(p1.ap)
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
			GP.play_idle(p1.ap)
	elif tl == null:
		GP.play_idle(p1.ap)


## Hay pelea mientras P1 y el objetivo actual sigan en pie.
func _round_live() -> bool:
	return not f1.is_ko() and not f2.is_ko() and not f2.is_dead() and not f1.is_dead()


## Unidades de la escuadra que siguen en pie.
func alive_enemies() -> int:
	var count := 0
	for unit in enemy_units:
		var fighter = unit.fighter
		if not fighter.is_ko() and not fighter.is_dead():
			count += 1
	return count


func _check_ko() -> void:
	if _round_live() and not f2.is_staggered():
		_refresh_hud()
		return
	if _round_live():
		# solo quedo aturdido: se avisa y la pelea sigue
		status += "  STUN %.1fs" % f2.stagger_timer
		_refresh_hud()
		return
	if f1.is_ko() or f1.is_dead():
		_round_over("P1", f1.is_dead())
		return
	_target_down()


## Como acabo el luchador, para el HUD: MUERTO (bandera `death`), DESANGRADO
## (sangre <= -25) o KO (vida a 0 / cualquiera de los otros caminos).
func _down_label(fighter) -> String:
	if fighter.is_dead():
		return "MUERTO"
	if fighter.ko_by_blood:
		return "DESANGRADO"
	return "KO"


## Cae el objetivo actual: si queda escuadra, entra el siguiente (rotacion); si
## no, la ronda termina. No hay IA: el que entra tampoco se mueve ni ataca.
func _target_down() -> void:
	var unit: Dictionary = enemy_units[target_index]
	var fighter = unit.fighter
	var visual: Dictionary = unit.visual
	visual.model.rotation_degrees.z = 75.0
	GP.play_idle(visual.ap)
	# Botin: se tira UNA vez al caer (KO o muerte), nunca por golpe.
	var drop := _roll_loot(target_index)
	var loot_bit := ""
	if not drop.is_empty():
		loot_bit = "  botin: " + drops_text(drop.get("drops", []))
	# Recogida (carril AQ): automatica en el inventario de P1.
	var pick_bit := ""
	if auto_pickup:
		var pick := pick_up_loot()
		var rejected: Array = pick.get("rejected", [])
		if not rejected.is_empty():
			pick_bit = "  recogida parcial: " + pickup_text(pick.get("added", {}))
		elif int(pick.get("count", 0)) > 0:
			pick_bit = "  recogido: " + pickup_text(pick.get("added", {}))
	var fallen := "%s %s" % [fighter.label, _down_label(fighter)]
	var next := _next_alive_index()
	if next < 0:
		ko_timer = KO_RESET_DELAY
		tl = null
		status = "%s cae  -  escuadra P2 KO (0/%d en pie, KO real %.0f s)%s%s" % [
			fallen, enemy_units.size(), f1.ko_duration(), loot_bit, pick_bit]
		_refresh_hud()
		return
	# la tecnica en curso se corta: el siguiente rival no estaba a tiro
	tl = null
	GP.play_idle(p1.ap)
	p1_walking = false
	_clear_enemy_attacks()
	target_index = next
	_sync_target()
	_layout_squad()
	# el saludo era del rival que cayo: no se arrastra al siguiente
	talk_line = ""
	status = "%s cae  -  entra %s (%d/%d, slots %d)%s%s" % [
		fallen, f2.label, alive_enemies(), enemy_units.size(), max_attackers,
		loot_bit, pick_bit]
	_refresh_hud()


## Siguiente unidad viva (sin contar la actual); -1 si no queda ninguna.
func _next_alive_index() -> int:
	for step in range(1, enemy_units.size() + 1):
		var i := (target_index + step) % enemy_units.size()
		var fighter = enemy_units[i].fighter
		if not fighter.is_ko() and not fighter.is_dead():
			return i
	return -1


func _round_over(winner: String, dead: bool) -> void:
	ko_timer = KO_RESET_DELAY
	tl = null
	p1_walking = false
	_clear_enemy_attacks()
	var visual = p1 if winner == "P1" else p2
	var loser = f1 if winner == "P1" else f2
	visual.model.rotation_degrees.z = 75.0
	GP.play_idle(visual.ap)
	var label := "MUERTO" if dead else ("DESANGRADO" if loser.ko_by_blood else "KO")
	var dur: float = loser.blood_ko_duration() if loser.ko_by_blood else loser.ko_duration()
	status = "%s %s  -  reinicio en %.0f s (KO real %.0f s)" % [
		winner, label, KO_RESET_DELAY, dur]
	_refresh_hud()


func _reset_round() -> void:
	f1.reset()
	for unit in enemy_units:
		unit.fighter.reset()
		unit.looted = false
		unit.visual.model.rotation_degrees.z = 0.0
		unit.visual.ap.play("idle")
		unit["hit_index"] = 0
		unit["attacks"] = 0
		var ai = unit.get("ai")
		if ai != null:
			ai.reset()
	_clear_enemy_attacks()
	limbs.clear_all()   # BQ: desmembramiento visual (ronda nueva, cuerpo entero)
	# El botin no se repite: la ronda avanza (nueva semilla) y el libro de la
	# ronda se descarta. El INVENTARIO de P1 NO se toca: lo recogido es suyo
	# (persistente, ver `docs/m2-combate.md` §1.10).
	loot_round += 1
	loot_log.clear()
	last_pickup = {}
	target_index = 0
	_sync_target()
	_layout_squad()
	tl = null
	p1_walking = false
	p1_walk_phase = 0.0
	p1_auto_swing = false
	if player_ai != null:
		player_ai.set_actors(f1, p1.root, f2, p2.root, consts)
		player_ai.reset()
	ko_timer = 0.0
	feint_timer = 0.0
	hit_index = 0
	last_part_from_limb = false
	last_limb = -1
	talk_line = ""
	last_greeting = {}
	status = "reset  -  orden ATACAR (P1 pelea solo)  -  ESPACIO reengancha"
	p1.root.position.x = -0.9
	p1.model.rotation_degrees.z = 0.0
	GP.play_idle(p1.ap)
	_refresh_hud()


func _refresh_hud() -> void:
	if hud == null or f1 == null or f2 == null:
		return
	var stun := ""
	if f2.is_staggered():
		stun = "  STUN %.1fs" % f2.stagger_timer
	elif f2.stun > 0.0:
		stun = "  stun %d/%d" % [roundi(f2.stun), roundi(f2.stagger_threshold())]
	hud.text = "%s\n%s %s     P2 %d/%d  slots %d%s\nP2 objetivo: %s  sangre %s%s\nP2: %s\n%s\n%s\nP2 arm: %s\nP1: %s\nP1 inv: %s\n%s\n%s" % [
		_control_text(), f1.label, f1.hp_text(), alive_enemies(),
		enemy_units.size(), max_attackers, stun, f2.label, f2.blood_text(),
		_blood_text(), f2.parts_text(), _squad_text(), _ai_text(),
		f2.armor_set_text(), f1.weapon_text(), inventory_hud_text(), loot_text(),
		status]
	if talk_line != "":
		hud.text += "\n" + talk_line


## Linea 1 del HUD (carril BR): modo, orden, objetivo y que esta haciendo P1.
## Se lee sin explicacion: `P1 control: AUTO · orden ATACAR · objetivo P2-1 ·
## distancia 0.84 m · accion: golpea Cut left [lateral] · cadencia 1.05 s`.
func _control_text() -> String:
	if player_ai == null:
		return "P1 control: -  (sin controlador)"
	var bits := [
		"P1 control: " + ("MANUAL" if player_ai.manual else "AUTO"),
		"orden " + PC.order_label(player_ai.order),
		"objetivo " + f2.label,
	]
	if not player_ai.manual:
		bits.append("distancia %.2f m" % p1_target_distance())
	bits.append("accion: " + _p1_action_text())
	if not player_ai.manual and player_ai.attack_times.size() >= 2:
		bits.append("cadencia %.2f s" % player_ai.mean_cadence())
	return "  ·  ".join(bits)


## Que esta haciendo P1 AHORA: tecnica en curso, bloqueo, amago o la decision
## del controlador. Es lo que se pinta en la linea de control.
func _p1_action_text() -> String:
	if player_ai != null and player_ai.manual:
		return "libre (ESP ataca, C amaga, B bloqueo de P2)"
	if f1.is_dead() or f1.is_ko():
		return "fuera de combate"
	if f1.is_staggered():
		return "aturdido %.1fs" % f1.stagger_timer
	if tl != null:
		var tech := String(tl.tech.get("id", "?"))
		if tl.state == TL.State.WINDUP:
			return "prepara %s [%s]" % [tech, clip_kind]
		if tl.state == TL.State.SWING:
			return "golpea %s [%s]" % [tech, clip_kind]
		if tl.state == TL.State.RECOVERY:
			return "recupera %s" % tech
		if tl.state == TL.State.FEINT:
			return "AMAGO %s" % tech
		if tl.state == TL.State.CLASHED:
			return "clash %s" % tech
		if tl.state == TL.State.CANCELLED:
			return "cancelada %s" % tech
	if player_ai != null and player_ai.blocking:
		return "bloqueo (%.0f %%)" % player_ai.last_block_chance
	if p1_walking:
		return "andando (fase %.0f %%)" % (p1_walk_phase * 100.0)
	if player_ai != null and not player_ai.last.is_empty():
		return PC.decision_text(player_ai.last)
	return "guardia"


## Texto de la orden actual (`atacar`/`mantener`/`retirar`), o "-" sin
## controlador.
func _order_text() -> String:
	return PC.order_label(player_ai.order) if player_ai != null else "-"


## Sangrado del objetivo para el HUD: "(-2.4/s)" si pierde sangre, "(KO 76 s)"
## si esta desangrado, "" si no.
func _blood_text() -> String:
	if f2.ko_by_blood:
		return "  DESANGRADO %.0fs" % f2.blood_ko_timer
	if f2.bleed_rate > 0.0:
		return "  -%.1f/s" % f2.bleed_rate
	return ""


## Lista corta de la escuadra: `#1 47/150 · #2 150/150 · #3 KO`.
func _squad_text() -> String:
	var bits := []
	for unit in enemy_units:
		var fighter = unit.fighter
		var txt := "%s %s" % [fighter.label, fighter.hp_text()]
		if fighter.is_ko() or fighter.is_dead():
			txt = "%s %s" % [fighter.label, "MUERTO" if fighter.is_dead() else "KO"]
		elif unit.index == target_index:
			txt = "> " + txt
		bits.append(txt)
	return "esc: " + " · ".join(bits)
