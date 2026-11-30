class_name Fighter
extends RefCounted
## Luchador del combate jugable (M2): vida, skills y equipo, y resolucion de un
## golpe. Es estado puro (RefCounted): no sabe de mallas ni de animaciones; la
## arena le pasa el `Damage.hit()` ya calculado.
##
## QUE ES DATO Y QUE ES PROVISIONAL
## --------------------------------
## Se consume TAL CUAL lo medido (no se reimplementa ni se reajusta aqui):
##   - dano por golpe .......... `Damage.hit()` (curva 1..99 = 20..100, x0.75,
##                               resistencia recortada a [-0.5, 0.5])
##   - probabilidad de bloqueo . `Damage.block_chance()` (base 70,
##                               +12 / -15 por 10 niveles)
##   - skills .................. plantillas `STATS` de `data/stat_presets.json`
##                               (carril G: 33 skills medidas por plantilla)
##   - arma y armadura ......... `data/weapons.json` / `data/armors.json`, y sus
##                               instancias (`equipment.gd`): arma tipo x
##                               fabricante x modelo y armadura con calidad 0-100
##                               por pieza (ver `equip_weapon_instance`,
##                               `equip_set` y §1.9 de `docs/m2-combate.md`)
##   - partes del cuerpo ....... `data/body_parts.json` (`type_16`): afecta a
##                               skills, a velocidad y `KO mult` por parte,
##                               banderas `death`/`severance`, `collapse`
##   - piernas y brazos ........ `collapse part` (bitmask) del carril X: una
##                               parte destruida DESHABILITA el miembro (prono /
##                               sin ataque), no penaliza un porcentaje
##   - duracion del KO ......... 75 s = `blunt damage 99` x `damage multiplier`
##                               (`0x1406447D0`), no `knockout time base`
##   - tratamientos ............ `heal rate mult` 0.25 y `medkit drain 1/99`
##                               20/0.5 (`type_27`), `function`/`charges` del
##                               item (`economy.json`); venda/botiquin, §1.8
##   - inventario y equipo ..... ids REALES de `economy.json`, `weapons.json` y
##                               `armors.json`; una pieza con calidad viaja como
##                               su id guardado (`id@nivel`) y se reconstruye con
##                               `Equipment` (§1.10, carril AQ)
##   - protesis de miembro ..... `data/prosthetics.json` (carril BP): una parte
##                               AMPUTADA puede llevar una protesis (chatarra /
##                               industrial / militar). Solo las 4 partes
##                               amputables; el catalogo NO esta medido (el
##                               volcado no trae miembros): `hp_bonus`,
##                               `strength_factor`, `move_factor`,
##                               `skill_penalty` y el precio son diseno y se
##                               marcan en `docs/m1-protesis.md`. Que una
##                               protesis destruida se pierda es comportamiento
##                               documentado de Kenshi, no medido (SUPUESTO).
##                               Ver `attach_prosthetic()` y `docs/m1-protesis.md`.
##   - aturdimiento ............ **PROTOTIPO**: `cut into stun` + `KO mult` +
##                               `knockout mult` + `stumble damage max`; el
##                               `MedicalSystem` no acumula stun ni aplica
##                               `cut into stun` (carril X §5). El stun
##                               **interrumpe** (tambaleo) pero su KO esta
##                               apagado (`ENABLE_STUN_KO`), porque con el
##                               encendido el 91,5 % de los duelos terminaban
##                               por stun con el rival a media vida (AE).
##
## PROVISIONAL (no hay dato en el volcado; ver docs/m2-combate.md):
##   - `PROVISIONAL_MAX_HP`: Kenshi no tiene una barra de vida global en ningun
##     CSV; lleva el dano por PARTE del cuerpo (`LOCATIONAL_DAMAGE`, type_16) y
##     sangre. Aqui, una barra unica repartida entre 7 partes.
##   - `PART_HP_FRACTION`: cuanto de esa vida lleva cada parte (suman 1.0). El
##     motor usa capacidad 100 x factor de anatomia de la raza (no exportada).
##   - `PROVISIONAL_BLOCK_DAMAGE_MULT`: cuanto dano ATRAVIESA un bloqueo. El
##     `GLOBAL CONSTANTS` no trae el factor; 0.25 deja pasar el 25 % y es una
##     suposicion hasta que Ghidra la confirme.
##   - `PROVISIONAL_KO_STUN_FACTOR` y `PROVISIONAL_STAGGER_SCALE`: el segundo
##     umbral de KO y la duracion del tambaleo son diseño (el stun no tiene
##     respaldo medido); `PROVISIONAL_LEG_MOVE` quedo a 0 por el carril X.
##   - `PROVISIONAL_SKILL`: skill de relleno (10) cuando no se pasa plantilla.
##
## Cuando Ghidra confirme la formula, se cambian `damage.gd` y estas constantes;
## los invariantes de `test_fighter.gd`/`test_body_parts.gd` siguen valiendo.

const DMG := preload("res://scripts/damage.gd")
const EQ := preload("res://scripts/equipment.gd")
const FP := preload("res://scripts/faction_profile.gd")
const PX := preload("res://scripts/prosthetics.gd")

const WEAPONS_PATH := "res://data/weapons.json"
const ARMORS_PATH := "res://data/armors.json"
const PRESETS_PATH := "res://data/stat_presets.json"
const BODY_PARTS_PATH := "res://data/body_parts.json"
const RACES_PATH := "res://data/race_stats.json"
## Catalogo de items (`economy.json`): de ahi salen `function` y `charges` de los
## botiquines. Se carga PEREZOSAMENTE (solo al primer tratamiento): 740 KB que
## no hacen falta para pelear.
const ECONOMY_PATH := "res://data/economy.json"
## Version del bloque de condicion de `serialize_combat()` (carril AR). Es
## independiente de la version del archivo de guardado (`GameState.VERSION`).
const COMBAT_STATE_VERSION := 1

## Vida inicial: PROVISIONAL, ver cabecera. Con la tabla clase x material
## medida (`damage.gd` v3) un golpe de katana a skill 50 hace 7-17 segun la
## pieza (antes 45 sin tabla); 500 de vida daba 30-70 golpes. 150 deja ~2-3
## golpes por parte y ~12 al total, con la misma proporcion entre partes.
const PROVISIONAL_MAX_HP := 150.0
## Fraccion del dano que pasa cuando el golpe se bloquea: PROVISIONAL.
const PROVISIONAL_BLOCK_DAMAGE_MULT := 0.25
## Skill de relleno para plantillas incompletas: PROVISIONAL.
const PROVISIONAL_SKILL := 10.0

## Partes humanas que modela el juego (las 7 de `type_16` con variante humana).
const PARTS := ["head", "chest", "stomach", "left_arm", "right_arm",
		"left_leg", "right_leg"]

## Partes que admiten protesis: las 4 amputables de `type_16` (sin cabeza,
## pecho ni estomago, que son mortales). Espejo de `Prosthetics.PARTS`; el test
## comprueba que las dos listas coinciden.
const PROSTHETIC_PARTS := ["left_arm", "right_arm", "left_leg", "right_leg"]

## Reparto de la vida total entre partes: PROVISIONAL. En el FCS no existe vida
## por parte (`type_16` solo trae banderas y coeficientes); suman exactamente 1.0
## para que `max_hp` se reparta sin perder nada.
const PART_HP_FRACTION := {
	"head": 0.12,
	"chest": 0.25,
	"stomach": 0.18,
	"left_arm": 0.10,
	"right_arm": 0.10,
	"left_leg": 0.125,
	"right_leg": 0.125,
}

## Brazo que empuna el arma (la katana va en `hand.R` del modelo).
const WEAPON_HAND := "right_arm"

## Slots de armadura que modela Kenshi (`armors.json` -> `slot`). El slot 8
## (`shirt`) es una capa y `Damage` le aplica su correctivo (0.8 / 0.8 / 0.5).
const ARMOR_SLOTS := ["head", "body", "legs", "feet", "shirt"]
## Orden de desempate al elegir pieza por parte: si dos cubren igual, gana la
## primera de esta lista (cuerpo antes que camisa, que es la capa de debajo).
const ARMOR_PRIORITY := ["body", "shirt", "head", "legs", "feet"]

## Set por defecto: 5 piezas REALES de `armors.json`, una por slot.
## Elegidas para que cada parte tenga su pieza y para que se vean los dos
## efectos medidos: la camisa (slot 8) gana el pecho/estomago por cobertura y su
## correctivo de slot se nota; las botas quedan por debajo del pantalon en la
## pierna (el modelo no apila capas, ver docs/m2-combate.md).
const DEFAULT_ARMOR_SET := [
	"armoured_hood",            # head  (medium plate, head 90, cut into stun 0.30)
	"armoured_rags",            # body  (medium plate, chest 90 / stomach 20 / arms 80)
	"drifter_s_leather_pants",  # legs  (light leather, legs 90, cut into stun 0.50)
	"drifter_s_boots",          # feet  (light leather, legs 40: por debajo del pantalon)
	"chain_shirt",              # shirt (medium chain, chest 100 / stomach 100 / arms 25)
]

## OBSOLETO desde el carril X: la pierna no penaliza velocidad, se
## **deshabilita** por el bitmask `collapse part` (0x10/0x20) y el personaje queda
## prono. Hoy `move_speed_factor()` devuelve 0 si alguna pierna no es usable. Se
## deja la constante a 0 por compatibilidad de datos.
const PROVISIONAL_LEG_MOVE := 0.0

## Umbral de KO por aturdimiento = 3 x el umbral de tambaleo: PROVISIONAL (no hay
## segunda constante de umbral en `type_27`).
const PROVISIONAL_KO_STUN_FACTOR := 3.0

## KO por el segundo umbral de aturdimiento: **DESACTIVADO por defecto**.
## El carril X cerro que el sistema medico **no** acumula stun (no hay umbral que
## medir) y el carril AE midio que, con esto activado, el **91,5 %** de los duelos
## terminaban por stun con el rival a ~77/150 de vida: la vida no decidia nada
## (`docs/m2-balance.md` §5.3). El stun queda como **interrupcion/tambaleo**; el
## KO tiene que venir de la vida, de una parte mortal (`death`) o —cuando se
## modele— del KO por sangre. Se puede reactivar por instancia con
## `stun_ko_enabled = true` (tests, experimentos); no es una constante de balance.
const ENABLE_STUN_KO := false

## --- Sangre: el KO medido de Kenshi (docs/m1-formula-ghidra-3.md §6) -------
## Todas las constantes de abajo son MEDIDAS (`type_27` / `RACE` /
## `0x1406447D0`) menos las marcadas PROVISIONAL. No estan en `constants.json`
## (el exportador no las saca) y `game/data/` no se toca desde este carril: van
## aqui con su campo de origen.
## Umbral de KO por sangre: `sangre <= -25` (literal de `0x140646140`).
const BLOOD_KO_THRESHOLD := -25.0
## Duracion base del KO: 75 s = `blunt damage 99` (100) x `damage multiplier`
## (0.75), medido en `0x1406447D0`.
const BLOOD_KO_BASE_S := 75.0
## Cada exceso de dano sobre una parte destruida ALARGA el KO; forma de
## `0x1406447D0`: `(|HP - desgaste| * factor * KO mult / capacidad) * 100 * 0.25`.
const BLOOD_WOUND_S_PER_EXCESS := 25.0
## Peso de sangrado por punto de dano de una parte destruida (`0x140644B00`:
## `0.002 * |HP + dano|`). Solo sangran las partes destruidas.
const BLEED_WEIGHT_PER_DAMAGE := 0.002
## Multiplicador global de la tasa de sangrado (1.2, literal de `0x140646140`).
const BLOOD_GLOBAL_MULT := 1.2
## PROVISIONAL: `k1 * k2 * bleed rate` de `0x140646140`. Los estaticos estan a
## cero en el fichero y no se leyeron, asi que se calibra a un objetivo: un
## miembro destruido pesa ~0.04 (0.002 x ~20 de dano) y con 50 sangra
## ~2.4 puntos/s, o sea un humano (150 de sangre) llega a -25 en ~70 s.
const BLOOD_LOSS_SCALE := 50.0
## `immediate blood loss` 0.2 (medido): perdida puntual al abrirse la herida,
## escalada por el corte (0.2 por cada 15 de corte, el minimo de la tabla).
const BLOOD_IMMEDIATE := 0.2
const BLOOD_CUT_UNIT := 15.0
## `blood recovery rate` 0.3 (medido): puntos/s que se recuperan cuando no hay
## ninguna herida abierta (asi las perdidas pequenas no matan).
const BLOOD_RECOVERY_RATE := 0.3

## --- Tratamientos: venda y botiquin (docs/m2-combate.md §1.8) --------------
## Valores MEDIDOS de `type_27` (`GLOBAL CONSTANTS`), con su campo del FCS:
##   `float.heal rate mult`          0.25
##   `float.medkit drain 1`         20.0
##   `float.medkit drain 99`         0.5
##   `float.resting heal rate mult`  2.0   (descanso: NO se usa todavia)
## `constants.json` v4 aun no los exporta, asi que se leen de `constants` si
## algun dia llegan (claves `healing.*` o en la raiz) y si no se usan estos
## literales. El ORIGEN de cada uno queda en `docs/m2-combate.md` §1.8.
const HEAL_RATE_MULT := 0.25
const MEDKIT_DRAIN_1 := 20.0
const MEDKIT_DRAIN_99 := 0.5
## `float.function` de ITEM: 1 = botiquin de primeros auxilios, 2 = entablillado.
## (3 comida, 8 drogas, 11 planos, 12 robotica, 13 documento...).
const ITEM_FUNCTION_MEDKIT := 1
const ITEM_FUNCTION_SPLINT := 2
## Tipos de tratamiento del modelo.
const TREATMENT_VENDA := "venda"
const TREATMENT_MEDKIT := "botiquin"
## Reparto de los items REALES de `economy.json`. **No existe un item "venda"
## en el FCS** (solo botiquines `function 1` y entablillados `function 2`), asi
## que el botiquin BASICO hace de venda (solo corta el sangrado) y el estandar /
## avanzado de botiquin (cura una parte). Es una decision de demo, marcada.
const TREATMENT_KIND_BY_ID := {
	"basic_first_aid_kit": TREATMENT_VENDA,
	"standard_first_aid_kit": TREATMENT_MEDKIT,
	"advanced_first_aid_kit": TREATMENT_MEDKIT,
}

## Duracion del tambaleo = `knockout time base` (30 s) x este factor:
## PROVISIONAL. Los 30 s medidos son la duracion de un KO, no de un tambaleo.
const PROVISIONAL_STAGGER_SCALE := 0.02

const KINDS := ["cut", "blunt", "pierce"]

## Categoria de arma (`weapons.json`) -> skill que la mide (`skills.json`).
## Las categorias `attack_<n>` son de animales/robots y no tienen skill propia.
const WEAPON_SKILL := {
	"katanas": "katana",
	"sabre": "sabres",
	"blunt": "blunt",
	"hackers": "hackers",
	"heavy": "heavy_weapons",
	"polearm": "poles",
	"unarmed": "unarmed",
}

static var _data_cache := {}
## Indice perezoso de `economy.json` (`id -> item`), solo para tratamientos.
static var _item_cache := {}

var label := "P1"
var max_hp := PROVISIONAL_MAX_HP
var hp := PROVISIONAL_MAX_HP
## Las 33 skills de la plantilla (o el diccionario que pase la arena).
var skills: Dictionary = {}
var weapon: Dictionary = {}
var armor: Dictionary = {}
var weapon_id := ""
var armor_id := ""
## Armadura por slot: `slot -> pieza de armors.json` (head/body/legs/feet/shirt).
var armor_by_slot: Dictionary = {}
## Inventario minimo del luchador: `id -> cantidad` (enteros >= 1). Los ids son
## los del catalogo (`economy.json`, `weapons.json`, `armors.json`); una pieza de
## armadura con calidad se guarda como su id de instancia (`id@nivel`). Ver
## `docs/m2-combate.md` §1.10. `reset()` NO lo vacia: es propiedad del personaje.
var inventory: Dictionary = {}
## Ultimo golpe recibido (el dict de `Damage.hit()` ya aplicado).
var last_damage: Dictionary = {}
## Ultima probabilidad usada por `block_roll()` (0..100).
var last_block_chance := 0.0
var rng := RandomNumberGenerator.new()

## Vida por parte: `part_max` (lo que aguanta) y `part_damage` (acumulado, puede
## pasar del maximo; los EFECTOS se recortan a 0..1 con `part_fraction()`).
var part_max: Dictionary = {}
var part_damage: Dictionary = {}
var part_severed: Dictionary = {}
## Protesis instaladas: `parte -> id` de `data/prosthetics.json` (carril BP).
## Solo hay entrada en partes amputadas. La capacidad de esa parte pasa a
## `part_max x (1 + hp_bonus)`; al destruirse la protesis se borra la entrada y
## la parte vuelve a ser un munon (no usable). Viaja en `serialize_combat()`.
var prosthetics: Dictionary = {}
## Aturdimiento acumulado y su recuperacion (`stun recovery rate` medido).
var stun := 0.0
## Acumulado de KO por aturdimiento (no se gasta al tambalear).
var ko_buildup := 0.0
## Temporizador del tambaleo en curso (0 = no aturdido).
var stagger_timer := 0.0
## KO por el segundo umbral de aturdimiento (no por vida).
var ko_by_stun := false
## Interruptor por instancia del KO por aturdimiento (por defecto apagado:
## `ENABLE_STUN_KO`). El tambaleo funciona igual; solo cambia si el acumulado
## puede tumbar. Sirve para tests y para medir el prototipo.
var stun_ko_enabled := ENABLE_STUN_KO
## Datos medidos de `body_parts.json` (partes + constantes de stun).
var body: Dictionary = {}

## --- Facción (carril BA): una sola especie humana --------------------------
## Identidad de combate de un humano: la faccion del tema (`world_theme.json`).
## Con `faction_id` NO vacio, `max_blood`, `attack_slots`, las skills (por
## `skill_preset`) y los multiplicadores +-10 % salen del PERFIL, no de la raza
## (`docs/m3-colombia.md` §4). Vacio = comportamiento medido de siempre: la
## raza decide (animales y maquinas) y no hay multiplicadores.
var faction_id := ""
## Plantilla `STATS` que trajo el perfil ("" si no hay faccion).
var skill_preset_id := ""

## --- Sangre (el KO medido de Kenshi) --------------------------------------
## Raza del luchador: de `race_stats.json` salen `max_blood` y el multiplicador
## racial de sangrado. "human" = 150 de sangre y x1.0. Para un humano CON
## faccion la sangre base sale del perfil (la especie humana, 150).
var race_id := "human"
## Bolsa de sangre: arranca en `blood_max()`, baja sangrando y puede pasar de 0
## (el KO es a -25, no a 0).
var blood := 0.0
## Puntos de sangre por segundo que pierde AHORA (0 si no hay heridas abiertas).
var bleed_rate := 0.0
## Total perdido en el combate (estadistica y HUD).
var blood_loss_accum := 0.0
## Cuenta atras del KO por sangre (75 s + heridas); >0 = inconsciente.
var blood_ko_timer := 0.0
var ko_by_blood := false
## `bleed mult` del arma que abrio la ultima herida (katana 1.2, maza 0.3).
## 0 = no hay ninguna herida abierta (y por tanto no se sangra).
var wound_bleed_mult := 0.0


func _init(p_label := "P1", p_weapon_id := "katana", p_armor_id := "",
		p_skills := {}, p_max_hp := PROVISIONAL_MAX_HP, p_seed := 0,
		p_faction_id := "") -> void:
	label = p_label
	max_hp = maxf(0.0, p_max_hp)
	hp = max_hp
	if p_skills is Dictionary:
		skills = p_skills.duplicate(true)
	else:
		skills = {}
	# La faccion se aplica ANTES de repartir la vida: `blood_max()` y los slots
	# ya salen del perfil. Si llega la plantilla vacia, se carga la del perfil.
	if p_faction_id != "":
		set_faction(p_faction_id, (skills as Dictionary).is_empty())
	seed_rng(p_seed)
	equip(p_weapon_id, p_armor_id)
	_init_parts()


## Reparte `max_hp` entre las partes y carga los datos medidos de `type_16`.
func _init_parts() -> void:
	body = data().body
	prosthetics = {}
	for part in PARTS:
		part_max[part] = max_hp * float(PART_HP_FRACTION.get(part, 0.0))
		part_damage[part] = 0.0
		part_severed[part] = false
	blood = blood_max()
	bleed_rate = 0.0
	blood_loss_accum = 0.0
	blood_ko_timer = 0.0
	ko_by_blood = false
	wound_bleed_mult = 0.0


## Semilla 0 = aleatoria; cualquier otra hace la tirada reproducible.
func seed_rng(p_seed: int) -> void:
	if p_seed == 0:
		rng.randomize()
	else:
		rng.seed = p_seed


# --- Facción (carril BA) -----------------------------------------------------

## Adopta la faccion del tema (`world_theme.json`): doctrina, equipo y
## `skill_preset` dejan de venir de la raza. `false` si el id no existe (no
## toca nada). `apply_preset` carga las 33 skills de la plantilla del perfil.
##
## Un humano SIEMPRE es de la especie `human` (150 de sangre): la faccion no
## cambia el cuerpo, solo la doctrina y +-10 % de stats EFECTIVAS.
func set_faction(p_faction_id: String, apply_preset := true) -> bool:
	if p_faction_id == "":
		clear_faction()
		return true
	var prof := FP.profile(p_faction_id)
	if prof.is_empty():
		return false
	faction_id = p_faction_id
	race_id = FP.HUMAN_RACE_ID
	skill_preset_id = String(prof.get("skill_preset", ""))
	if apply_preset and skill_preset_id != "":
		var values := FP.preset_values(skill_preset_id)
		if not values.is_empty():
			skills = values
	# La bolsa de sangre no puede superar el maximo de la especie.
	if blood > 0.0:
		blood = minf(blood, blood_max())
	return true


## Deja de tener faccion: vuelve al comportamiento por raza (animales/maquinas)
## y SIN multiplicadores. No toca las skills ya cargadas.
func clear_faction() -> void:
	faction_id = ""
	skill_preset_id = ""


func is_factional() -> bool:
	return faction_id != ""


## Perfil resuelto (copia) o `{}` sin faccion.
func faction_profile() -> Dictionary:
	return FP.profile(faction_id) if is_factional() else {}


## Doctrina de la faccion (`aggression/block/feint/morale/retreat/group`).
func doctrine() -> Dictionary:
	return FP.doctrine(faction_id) if is_factional() else {}


## Cambia la raza (SOLO animales y maquinas; los humanos ya no se distinguen por
## biologia). `false` si el id no esta en `race_stats.json` o es "human".
func set_race(p_race_id: String) -> bool:
	if p_race_id == "" or p_race_id == FP.HUMAN_RACE_ID:
		return false
	if not FP.has_creature_race(p_race_id):
		return false
	race_id = p_race_id
	faction_id = ""
	skill_preset_id = ""
	if blood > 0.0:
		blood = minf(blood, blood_max())
	return true


## Multiplicador de doctrina que toca a esa skill (1.0 sin faccion).
func stat_multiplier(skill_id: String) -> float:
	return FP.stat_multiplier(faction_id, skill_id) if is_factional() else 1.0


## Skill EFECTIVA = base de la plantilla x multiplicador del perfil x factor de
## las protesis. Es lo que consume el combate (ataque, defensa, toughness,
## velocidad); `skills` queda intacto para que el guardado y los tests sigan
## viendo el dato medido.
##
## Las protesis penalizan las skills FISICAS (`Prosthetics.PHYSICAL_SKILLS`) con
## `1 - skill_penalty` cada una; fuerza va aparte (`strength_stat()`) y
## toughness/medic/ingenieria no se tocan. Sin protesis el factor es 1.0 y esta
## funcion se comporta exactamente como antes del carril BP.
func effective_skill(skill_id: String) -> float:
	var value := skill(skill_id) * stat_multiplier(skill_id)
	if not prosthetics.is_empty():
		value *= PX.skill_factor_for(skill_id, prosthetics.values())
	return clampf(value, 0.0, 100.0)


## Fuerza EFECTIVA: es la que `Damage` usa para el dano contundente y para el
## minimo de corte. Ademas del multiplicador de faccion, las protesis de brazo
## aplican su `strength_factor` (chatarra 0.85, militar 1.15). Sin protesis vale
## lo mismo que `effective_skill("strength")`.
func strength_stat() -> float:
	var value := effective_skill("strength")
	if not prosthetics.is_empty():
		value *= PX.strength_multiplier(prosthetics.values())
	return maxf(0.0, value)


## Slots de ataque simultaneos del luchador. Con faccion manda la tactica de
## grupo del perfil (sobre la base medida 1); sin faccion, el `extra_attack_slots`
## de la raza (humano 0, beak_thing 3, leviathan 4).
func attack_slots() -> int:
	var base := base_attack_slots()
	if is_factional():
		return FP.attack_slots(faction_id, base)
	var extra := int(race_data().get("extra_attack_slots", 0))
	return clampi(base + extra, 1, FP.ATTACK_SLOTS_CAP)


## Base medida de slots (`combat.max_num_attack_slots` = 1) si esta en
## `constants.json`; 1 si el export no la trae.
func base_attack_slots() -> int:
	var combat = data().constants.get("combat", {})
	if combat is Dictionary and (combat as Dictionary).has("max_num_attack_slots"):
		var value = (combat as Dictionary)["max_num_attack_slots"]
		if (value is int or value is float) and float(value) >= 1.0:
			return int(value)
	return FP.BASE_ATTACK_SLOTS


## Constantes, armas y armaduras se cargan una vez por proceso.
static func data() -> Dictionary:
	if _data_cache.is_empty():
		_data_cache = {
			"constants": DMG.load_constants(),
			"weapons": DMG.load_weapons(WEAPONS_PATH),
			"armors": DMG.load_armors(ARMORS_PATH),
			"body": body_index(),
			"races": load_races(),
		}
	return _data_cache


## Razas por id (`race_stats.json`): de ahi salen `max_blood` y el multiplicador
## racial de sangrado (`bleed_rate` del FCS, que es un factor 0.1..1.0).
static func load_races(path := RACES_PATH) -> Dictionary:
	var raw = DMG.load_json(path)
	var by_id := {}
	if raw is Dictionary:
		for r in raw.get("races", []):
			if r is Dictionary:
				by_id[String(r.get("id", ""))] = r
	return by_id


## `body_parts.json` tal cual (lo genera `scripts/export_body_parts.py`).
static func load_body(path := BODY_PARTS_PATH) -> Dictionary:
	var raw = DMG.load_json(path)
	return raw if raw is Dictionary else {}


## Indice por id de parte, para no recorrer el array en cada golpe.
static func body_index() -> Dictionary:
	var raw := load_body()
	var by_id := {}
	for p in raw.get("parts", []):
		if p is Dictionary:
			by_id[String(p.get("id", ""))] = p
	return {"parts": by_id, "stun": raw.get("stun", {})}


static func load_presets(path := PRESETS_PATH) -> Array:
	var raw = DMG.load_json(path)
	if raw is Dictionary:
		var list = raw.get("presets", [])
		return list if list is Array else []
	return []


## Skills completas de una plantilla `STATS` medida (33 campos). Devuelve {} si
## el id no existe (y lo avisa), para que el llamador decida el relleno.
static func preset_values(preset_id: String, presets: Array = []) -> Dictionary:
	var src: Array = presets if not presets.is_empty() else load_presets()
	for p in src:
		if p is Dictionary and String(p.get("id", "")) == preset_id:
			var values = p.get("values", {})
			return values.duplicate(true) if values is Dictionary else {}
	push_error("Fighter: plantilla de skills no encontrada: " + preset_id)
	return {}


## Item de `economy.json` por id (`{}` si no existe). Perezoso: la primera vez
## indexa los 541 items y lo cachea por proceso. NO se muta: el tratamiento solo
## LEE `function` y `charges`; el inventario solo lo usa para saber que el id
## existe y para el peso (§1.10).
static func item_by_id(item_id: String) -> Dictionary:
	if _item_cache.is_empty():
		var raw = DMG.load_json(ECONOMY_PATH)
		if raw is Dictionary:
			for entry in raw.get("items", []):
				if entry is Dictionary and entry.has("id"):
					_item_cache[String(entry["id"])] = entry
	var item = _item_cache.get(item_id, {})
	return item if item is Dictionary else {}


## Arma del catalogo por id, SIN aviso si no existe (`{}`). `Damage.weapon_by_id`
## avisa con `push_error`; el inventario tiene que poder preguntar por ids que no
## son armas sin llenar la salida de errores.
static func weapon_record(weapon_id: String) -> Dictionary:
	if weapon_id == "":
		return {}
	for w in data().weapons:
		if w is Dictionary and String(w.get("id", "")) == weapon_id:
			return w
	return {}


## Registro de armadura del catalogo por id, SIN aviso (`{}` si no existe).
static func armor_record(armor_id: String) -> Dictionary:
	if armor_id == "":
		return {}
	for a in data().armors:
		if a is Dictionary and String(a.get("id", "")) == armor_id:
			return a
	return {}


## Resuelve un id de arma: instancia (`tipo@fabricante/modelo`) por
## `Equipment.instance_from_id`, o registro del catalogo. `{}` si no existe.
static func resolve_weapon(item_id: String) -> Dictionary:
	if is_instance_id(item_id):
		return EQ.instance_from_id(item_id)
	return weapon_record(item_id)


## Resuelve una pieza de armadura SIN tocar el equipo: `quality` numero ->
## `Equipment.armor_instance`, `id@nivel` -> `Equipment.armor_instance_from_id`,
## id pelado -> registro del catalogo. `{}` si no existe.
static func resolve_armor_piece(id: String, quality = null) -> Dictionary:
	if id == "":
		return {}
	if quality != null:
		return EQ.armor_instance(id, float(quality))
	if id.contains("@"):
		return EQ.armor_instance_from_id(id)
	return armor_record(id)


## Id que hay que mirar en las tablas para un id de inventario: quita el sufijo
## de instancia (`armoured_rags@70` -> `armoured_rags`,
## `katana@ancient/refitted_blade` -> `katana`).
static func base_item_id(item_id: String) -> String:
	var at := item_id.find("@")
	return item_id.substr(0, at) if at > 0 else item_id


## El id existe en alguna tabla REAL (item, arma o armadura), contando el sufijo
## de instancia. Se usa para rechazar basura en `pick_up()` sin llamar a
## `Equipment` (que avisa con `push_error`).
static func is_known_item(item_id: String) -> bool:
	if item_id == "":
		return false
	var base := base_item_id(item_id)
	if not weapon_record(base).is_empty():
		if base == item_id:
			return true
		if not is_instance_id(item_id):
			return false
		# `tipo@fabricante/modelo`: el tipo existe; el fabricante y el modelo
		# tienen que estar en las tablas de `weapon_grades.json`.
		var at := item_id.find("@")
		var slash := item_id.find("/")
		var d := EQ.data()
		if not d["manufacturers"].has(item_id.substr(at + 1, slash - at - 1)):
			return false
		return d["models"].has(item_id.substr(slash + 1))
	if not armor_record(base).is_empty():
		if base == item_id:
			return true
		# `armadura@nivel`: el nivel tiene que ser numerico (se recorta a 0..100)
		return item_id.substr(base.length() + 1).is_valid_float()
	if PX.has(item_id):
		return true
	return not item_by_id(item_id).is_empty()


## Resuelve los ids contra el JSON medido. Cadena vacia = sin arma / sin armadura.
## `p_armor_id` equipa UNA pieza en su slot (compatibilidad con el prototipo de
## una sola armadura); para un conjunto completo, `equip_set()`.
##
## El arma admite un id de catalogo (`"katana"`) o un id de INSTANCIA
## (`"katana@ancient/refitted_blade"`, ver `equip_weapon_instance`). Un id con
## arroba y barra se resuelve por `equipment.gd`; el resto, por `weapons.json`.
func equip(p_weapon_id: String, p_armor_id := "") -> void:
	var d := data()
	weapon_id = p_weapon_id
	weapon = {}
	if p_weapon_id != "":
		if is_instance_id(p_weapon_id):
			equip_weapon_instance(p_weapon_id)
		else:
			weapon = DMG.weapon_by_id(d.weapons, p_weapon_id)
	if p_armor_id == "":
		equip_set([])
	else:
		equip_set([p_armor_id])


## Un id de instancia guardado (`tipo@fabricante/modelo`), no un id de catalogo.
static func is_instance_id(id: String) -> bool:
	var at := id.find("@")
	return at > 0 and id.find("/") > at


## Equipa SOLO el arma, sin tocar el set de armadura (lo usa `load_state` y
## `equip_from_inventory`). `""` deja sin arma. Devuelve `false` si el id no
## existe, en cuyo caso el arma anterior NO se toca.
func equip_weapon(p_weapon_id: String) -> bool:
	if p_weapon_id == "":
		weapon = {}
		weapon_id = ""
		return true
	var w := resolve_weapon(p_weapon_id)
	if w.is_empty():
		return false
	return equip_weapon_instance(w)


## Equipa una INSTANCIA de arma (`docs/m1-instancias.md`): el `Dictionary` que
## devuelve `Equipment.instance(...)` o su id guardado
## (`"katana@ancient/refitted_blade"`). `weapon` queda con las mismas claves que
## un arma del catalogo (`damage.cut/blunt/pierce`, `weight_kg`,
## `strength_required`...), asi que `Damage` la consume tal cual; de propina
## lleva `grade`/`instance_id` para el HUD.
##
## `weapon_id` guarda el id de instancia (lo que hay que persistir). Si el id no
## existe (o la pareja fabricante/modelo no es posible), devuelve `false` y deja
## el equipo anterior intacto.
func equip_weapon_instance(instance) -> bool:
	var inst: Dictionary = {}
	if instance is Dictionary:
		inst = instance
	elif String(instance) != "":
		inst = EQ.instance_from_id(String(instance))
	if inst.is_empty():
		return false
	weapon = inst
	weapon_id = String(inst.get("instance_id", ""))
	if weapon_id == "":
		if instance is Dictionary:
			weapon_id = String(inst.get("id", ""))
		else:
			weapon_id = String(instance)
	return true


## Atajo: construye la instancia desde tipo x fabricante x modelo
## (`Equipment.instance`) y la equipa. Devuelve `false` si la pareja no existe
## (`docs/m1-grades.md` §6.1).
func equip_weapon_grade(weapon_type: String, manufacturer_id: String,
		model_id: String) -> bool:
	return equip_weapon_instance(EQ.instance(weapon_type, manufacturer_id, model_id))


## Equipa un conjunto. Acepta:
##   - un Array de ids o de `{id, quality}` (la calidad 0-100 es opcional);
##   - un Dictionary `slot -> id` o `slot -> {id, quality}`.
## Cada pieza va a su slot (`armors.json.slot`); una pieza por slot.
##
## Una pieza CON calidad se instancia (`Equipment.armor_instance(id, calidad)`):
## `armor_for(part)` y `Damage` reciben la pieza con `quality`/`level`, que es lo
## que mueve la resistencia. Un id pelado sigue siendo el registro del catalogo
## (calidad por defecto 1.0 = grado 100): el camino antiguo no cambia. Tambien
## se acepta el id guardado de una pieza (`"armoured_rags@50"`).
func equip_set(ids) -> void:
	armor_by_slot = {}
	if ids is Array:
		for entry in ids:
			_add_armor_entry(entry, "")
	elif ids is Dictionary:
		for slot in ids:
			_add_armor_entry(ids[slot], String(slot))
	_sync_armor_ref()


## Set por defecto: las 5 piezas de `DEFAULT_ARMOR_SET`.
func equip_default_set() -> void:
	equip_set(DEFAULT_ARMOR_SET)


func _add_armor_entry(entry, slot_hint: String) -> void:
	if entry is Dictionary:
		var id := String(entry.get("id", ""))
		if id == "":
			return
		if entry.has("quality"):
			_add_armor_piece(id, slot_hint, entry.get("quality"))
		else:
			_add_armor_piece(id, slot_hint)
	else:
		_add_armor_piece(String(entry), slot_hint)


## `quality` = null -> pieza del catalogo (calidad por defecto 1.0, camino
## antiguo). Un numero (aunque sea 0 o negativo) -> `Equipment.armor_instance`
## (recorta a 0..100).
func _add_armor_piece(id: String, slot_hint: String, quality = null) -> void:
	equip_armor_piece(resolve_armor_piece(id, quality), slot_hint)


## Mete una pieza YA resuelta en su slot (o en `slot_hint` si se fuerza) y
## refresca `armor`/`armor_id` (atajo del slot `body`). Devuelve si entro.
func equip_armor_piece(piece: Dictionary, slot_hint := "") -> bool:
	if piece.is_empty():
		return false
	var slot := slot_hint if slot_hint != "" else String(piece.get("slot", ""))
	if slot == "":
		return false
	armor_by_slot[slot] = piece
	_sync_armor_ref()
	return true


## `armor`/`armor_id` siguen existiendo como atajo del slot `body` (o de la
## primera pieza del set) para el codigo y los tests antiguos. `armor_id` guarda
## el id de instancia (`"armoured_rags@50"`) cuando la pieza tiene calidad.
func _sync_armor_ref() -> void:
	armor = {}
	armor_id = ""
	if armor_by_slot.has("body"):
		armor = armor_by_slot["body"]
	elif not armor_by_slot.is_empty():
		armor = armor_by_slot[armor_by_slot.keys()[0]]
	armor_id = String(armor.get("instance_id", armor.get("id", "")))


## Slot cuya pieza cubre esa parte con MAS cobertura (`coverage_groups`). Si
## ninguna la cubre, "". En empate gana `ARMOR_PRIORITY`.
func armor_slot_for(part: String) -> String:
	var group := DMG.part_group(part)
	var best_slot := ""
	var best_cov := 0.0
	for slot in ARMOR_PRIORITY:
		var piece = armor_by_slot.get(slot, {})
		if not (piece is Dictionary) or (piece as Dictionary).is_empty():
			continue
		var groups: Dictionary = piece.get("coverage_groups", {})
		var cov := float(groups.get(group, 0.0))
		if cov > best_cov:
			best_cov = cov
			best_slot = String(slot)
	return best_slot


## Pieza que cubre esa parte (o `{}` si ninguna). Es la que se pasa a
## `Damage.hit(..., part, ...)` y la que da `cut into stun`.
func armor_for(part: String) -> Dictionary:
	var slot := armor_slot_for(part)
	if slot == "":
		return {}
	return armor_by_slot.get(slot, {})


## Id corto de la pieza que cubre la parte, para el HUD ("-" si no hay).
## Con una pieza instanciada devuelve `id@calidad` (`"chain_shirt@70"`).
func armor_id_for(part: String) -> String:
	var piece := armor_for(part)
	return piece_label(piece) if not piece.is_empty() else "-"


## Etiqueta de una pieza: `id@calidad` si es una instancia con `level`, el id
## pelado si es el registro del catalogo.
static func piece_label(piece: Dictionary) -> String:
	if piece.has("level"):
		return "%s@%d" % [String(piece.get("id", "")), int(piece.get("level", 0))]
	return String(piece.get("id", ""))


## Resumen del set para el HUD: piezas en orden de slot (`id@calidad` cuando
## llevan calidad), unidas por " · " ("sin armadura" si no hay ninguna).
func armor_set_text() -> String:
	var bits := []
	for slot in ARMOR_SLOTS:
		var piece = armor_by_slot.get(slot, {})
		if piece is Dictionary and not piece.is_empty():
			bits.append(piece_label(piece))
	return " · ".join(bits) if not bits.is_empty() else "sin armadura"


## Resumen del arma para el HUD: `id@fabricante/modelo  Nombre (Fabricante,
## Modelo, nivel N)` si es una instancia, o el nombre del catalogo si no lo es
## ("sin arma" sin arma). La parte de la grada la compone `Equipment.display_name`.
func weapon_text() -> String:
	if weapon.is_empty():
		return "sin arma"
	var name := EQ.display_name(weapon)
	var iid := String(weapon.get("instance_id", ""))
	return "%s  %s" % [iid, name] if iid != "" else name


func skill(skill_id: String) -> float:
	return float(skills.get(skill_id, PROVISIONAL_SKILL))


## `toughness2` es el campo del FCS de toughness (`skills.json`). El `ko_skill_factor`
## usa su valor EFECTIVO (con el multiplicador de aguante de la faccion).
func toughness() -> float:
	return skill("toughness2")


func toughness_effective() -> float:
	return effective_skill("toughness2")


## Skill de arma que se usa para pegar ("" si el arma no tiene categoria propia).
func weapon_skill_id() -> String:
	var cat := "unarmed" if weapon.is_empty() else String(weapon.get("category", "unarmed"))
	return String(WEAPON_SKILL[cat]) if WEAPON_SKILL.has(cat) else ""


## Skill que se usa para pegar: la de la categoria del arma (katana 50, ...).
func attack_skill() -> float:
	var id := weapon_skill_id()
	return skill(id) if id != "" else skill("attack")


func defence_skill() -> float:
	return skill("defence")


## Defensa EFECTIVA (con el multiplicador de aguante del perfil): es la que
## entra en la tirada de bloqueo. Sin faccion vale lo mismo que la base.
func defence_skill_effective() -> float:
	return effective_skill("defence")


func dodge_skill() -> float:
	return skill("dodge")


# --- vida por parte y efectos de `type_16` -----------------------------------


func part_data(part: String) -> Dictionary:
	var parts: Dictionary = body.get("parts", {})
	var p = parts.get(part, {})
	return p if p is Dictionary else {}


## Coeficiente medido de esa parte (0 si la parte no esta en el JSON).
func part_coef(part: String, key: String, fallback := 0.0) -> float:
	return float(part_data(part).get(key, fallback))


func part_flag(part: String, key: String) -> bool:
	return bool(part_data(part).get(key, false))


func part_hp(part: String) -> float:
	return maxf(0.0, float(part_max.get(part, 0.0)) - float(part_damage.get(part, 0.0)))


## Dano acumulado en la parte como fraccion 0..1. Los EFECTOS se recortan aqui:
## pasarse del maximo ya no penaliza mas (pero si cuenta para la vida total).
func part_fraction(part: String) -> float:
	var mx := float(part_max.get(part, 0.0))
	if mx <= 0.0:
		return 0.0
	return clampf(float(part_damage.get(part, 0.0)) / mx, 0.0, 1.0)


func is_severed(part: String) -> bool:
	return bool(part_severed.get(part, false))


## Parte destruida = HP < 0 en el motor (`formula-ghidra-3` §4.3); aqui, daño
## acumulado >= capacidad. Una parte no usable no sirve para atacar ni andar.
func is_usable(part: String) -> bool:
	return part_fraction(part) < 1.0


## Derribo/prono: alguna pierna no usable (`collapse part` bits 0x10/0x20).
## Una pierna con protesis intacta SI es usable (la protesis sostiene).
func is_collapsed() -> bool:
	return not is_usable("left_leg") or not is_usable("right_leg")


# --- protesis de miembro (carril BP, docs/m1-protesis.md) --------------------
## Estado: `prosthetics` = parte -> id del catalogo. La capacidad de la parte
## pasa a `part_max x (1 + hp_bonus)` y su dano a 0 al instalar (un miembro
## nuevo); la parte sigue marcada como amputada (`is_severed`), que es la
## anatomia real. Al destruirse la protesis se borra la entrada y el miembro
## vuelve a ser un munon no usable (regla documentada de Kenshi, SUPUESTO en
## este modelo porque el volcado no trae protesis).
##
## Solo se instala en una parte AMPUTADA y con la skill `engineer` suficiente.
## No ocupa slot de armadura (`armor_by_slot` no se toca).


## Capacidad BASE de la parte (sin protesis), la de `PART_HP_FRACTION`.
func _base_part_capacity(part: String) -> float:
	return max_hp * float(PART_HP_FRACTION.get(part, 0.0))


## Capacidad de la parte con la protesis `id` ("" = sin protesis).
func _capacity_with(part: String, id: String) -> float:
	var base := _base_part_capacity(part)
	if id == "":
		return base
	return base * PX.capacity_multiplier(id)


func has_prosthetic(part: String) -> bool:
	return prosthetics.has(part)


## Id de la protesis de esa parte ("" si no lleva).
func prosthetic_of(part: String) -> String:
	return String(prosthetics.get(part, ""))


## Ids instalados en orden de parte (determinista para HUD y tests).
func prosthetic_ids() -> Array:
	var out: Array = []
	for part in PROSTHETIC_PARTS:
		if prosthetics.has(part):
			out.append(String(prosthetics[part]))
	return out


## Resumen para HUD/tests: "brD scrap_right_arm · piI scrap_left_leg" ("-" si no
## hay ninguna).
func prosthetic_text() -> String:
	return PX.text(prosthetics, PART_SHORT)


## Ingenieria suficiente para instalar `id` (`requires_skill`, SUPUESTO).
func can_attach_prosthetic(part: String, id: String) -> bool:
	if not PROSTHETIC_PARTS.has(part) or PX.by_id(id).is_empty():
		return false
	if String(PX.part_of(id)) != part:
		return false
	if not is_severed(part) or prosthetics.has(part):
		return false
	return skill(PX.requires_skill_id(id)) >= float(PX.requires_skill_level(id))


## Instala una protesis en una parte AMPUTADA. Devuelve
## `{ok, part, id, name, part_max_before/after, hp_before/after, requires_skill,
## skill_level, error}`. `false` (sin tocar nada) si:
##   - la parte no admite protesis (solo las 4 amputables);
##   - el id no existe o es de otra parte (izquierda/derecha);
##   - la parte esta SANA (no se protetiza un miembro que existe);
##   - la parte ya lleva una protesis (primero `detach_prosthetic`);
##   - la ingenieria no llega a `requires_skill.level`.
##
## El item NO se consume aqui: eso lo hace `install_prosthetic_from_inventory()`
## (o `equip_from_inventory`). Esta es la API de estado.
func attach_prosthetic(part: String, id: String) -> Dictionary:
	var out := {"ok": false, "part": part, "id": id, "error": ""}
	if not PROSTHETIC_PARTS.has(part):
		out["error"] = "parte sin protesis: " + part
		return out
	var rec := PX.by_id(id)
	if rec.is_empty():
		out["error"] = "protesis desconocida: " + id
		return out
	if String(rec.get("part", "")) != part:
		out["error"] = "la protesis %s es para %s, no para %s" % [
				id, String(rec.get("part", "")), part]
		return out
	if not is_severed(part):
		out["error"] = "parte sana: no se instala una protesis en " + part
		return out
	if prosthetics.has(part):
		out["error"] = "la parte %s ya lleva protesis (%s)" % [
				part, String(prosthetics[part])]
		return out
	var need := PX.requires_skill_level(id)
	var have := skill(PX.requires_skill_id(id))
	if have < float(need):
		out["error"] = "ingenieria insuficiente: %s pide %d y hay %d" % [
				id, need, roundi(have)]
		return out
	var hp_before := hp
	var before := float(part_max.get(part, 0.0))
	prosthetics[part] = id
	part_max[part] = _capacity_with(part, id)
	part_damage[part] = 0.0   # el miembro nuevo llega entero
	hp = clampf(max_hp - _total_part_damage(), 0.0, max_hp)
	out["ok"] = true
	out["name"] = PX.label(id)
	out["part_max_before"] = before
	out["part_max_after"] = float(part_max[part])
	out["hp_before"] = hp_before
	out["hp_after"] = hp
	out["requires_skill"] = PX.requires_skill_id(id)
	out["skill_level"] = have
	out["skill_required"] = need
	return out


## Quita la protesis: el miembro vuelve a ser un MUNON no usable (`part_damage`
## se queda al menos en la capacidad base y la bandera `severed` sigue). La vida
## total baja lo que corresponda. La protesis NO vuelve al inventario (se
## retira/rompe; el botin no esta modelado).
func detach_prosthetic(part: String) -> Dictionary:
	var out := {"ok": false, "part": part, "id": "", "error": ""}
	if not prosthetics.has(part):
		out["error"] = "no hay protesis en " + part
		return out
	var hp_before := hp
	var before := float(part_max.get(part, 0.0))
	var id := String(prosthetics[part])
	prosthetics.erase(part)
	part_max[part] = _base_part_capacity(part)
	part_damage[part] = maxf(float(part_damage.get(part, 0.0)),
			float(part_max[part]))
	part_severed[part] = true
	hp = clampf(max_hp - _total_part_damage(), 0.0, max_hp)
	out["ok"] = true
	out["id"] = id
	out["name"] = PX.label(id)
	out["part_max_before"] = before
	out["part_max_after"] = float(part_max[part])
	out["hp_before"] = hp_before
	out["hp_after"] = hp
	return out


## Instala desde el INVENTARIO: consume UNA unidad solo si `attach_prosthetic`
## tuvo exito. `part` vacio = la parte que declara el catalogo. Devuelve el
## mismo dict de `attach_prosthetic()` con `consumed` e `inventory_left`.
func install_prosthetic_from_inventory(part: String, item_id: String) -> Dictionary:
	var out := {"ok": false, "part": part, "id": item_id, "error": ""}
	if inventory_count(item_id) <= 0:
		out["error"] = "no esta en el inventario: " + item_id
		return out
	var rec := PX.by_id(item_id)
	if rec.is_empty():
		out["error"] = "protesis desconocida: " + item_id
		return out
	var target := part if part != "" else String(rec.get("part", ""))
	var res := attach_prosthetic(target, item_id)
	if not bool(res.get("ok", false)):
		return res
	_take_one(item_id)
	res["consumed"] = 1
	res["inventory_left"] = inventory_count(item_id)
	return res


## Pierde la protesis (la destruyo un golpe): el miembro vuelve a estar
## amputado. El dano NO se recorta (la vida ya lo conto); solo se restaura la
## capacidad base para que `is_usable()` sea false.
func _lose_prosthetic(part: String) -> void:
	prosthetics.erase(part)
	part_max[part] = _base_part_capacity(part)
	part_severed[part] = true
	if float(part_damage.get(part, 0.0)) < float(part_max[part]):
		part_damage[part] = float(part_max[part])



## Factor 0..1 de la skill de un brazo (medido: right_arm 1.0, left_arm 0.25).
func arm_skill_factor(part: String) -> float:
	return clampf(1.0 - part_coef(part, "affects_skills") * part_fraction(part),
			0.0, 1.0)


## Skill de ataque ya penalizada por el brazo que empuna (`WEAPON_HAND`) y por el
## multiplicador de fuerza del perfil de faccion. Un brazo destruido
## **deshabilita** el ataque (no es un multiplicador: es el bitmask
## `collapse part`, carril X §4.4).
func attack_skill_effective() -> float:
	if not is_usable(WEAPON_HAND):
		return 0.0
	var id := weapon_skill_id()
	var base := effective_skill(id) if id != "" else effective_skill("attack")
	return base * arm_skill_factor(WEAPON_HAND)


## Factor 0..1 de velocidad. Con una pierna no usable el personaje esta **prono**
## (velocidad 0, medido por `collapse part`); si esta entero, solo el estomago
## aporta su coeficiente medido de `type_16` (0.3). Con faccion se multiplica
## ademas por la velocidad EFECTIVA del perfil (feint, +-10 %: PROVISIONAL).
## Las protesis de pierna aplican su `move_factor` (chatarra 0.85, militar 1.10;
## SUPUESTO) y, al ser usables, levantan el derribo.
func move_speed_factor() -> float:
	if is_collapsed():
		return 0.0
	var factor := 1.0
	for part in PARTS:
		var coef := part_coef(part, "affects_move_speed")
		factor *= 1.0 - clampf(coef, 0.0, 1.0) * part_fraction(part)
	factor = clampf(factor, 0.0, 1.0) * stat_multiplier("athletics")
	if not prosthetics.is_empty():
		factor *= PX.move_multiplier(prosthetics.values())
	return factor


## `knockout mult` por toughness (medido: 4.0 a skill 1 -> 1.0 a 99). Un
## personaje con poca toughness acumula mas aturdimiento. Usa la toughness
## EFECTIVA (multiplicador de aguante del perfil de faccion).
func ko_skill_factor() -> float:
	var lo := stun_const("knockout_mult_1", 4.0)
	var hi := stun_const("knockout_mult_99", 1.0)
	return lerpf(lo, hi, clampf((toughness_effective() - 1.0) / 98.0, 0.0, 1.0))


func stun_const(key: String, fallback := 0.0) -> float:
	return float(body.get("stun", {}).get(key, fallback))


## Umbral de tambaleo: `stumble damage max` x `damage multiplier` (los dos
## medidos; el loader de Ghidra aplica el 0.75 en memoria -> 30).
func stagger_threshold() -> float:
	return stun_const("stumble_damage_max", 40.0) * stun_const("damage_multiplier", 0.75)


## Segundo umbral (KO por aturdimiento): PROVISIONAL, 3 x el de tambaleo.
func ko_stun_threshold() -> float:
	return stagger_threshold() * PROVISIONAL_KO_STUN_FACTOR


## Duracion del tambaleo: `knockout time base` (30 s medidos) escalado a 0.6 s
## (PROVISIONAL: 30 s es la duracion de un KO, no de un tambaleo).
func stagger_duration() -> float:
	return stun_const("knockout_time_base", 30.0) * PROVISIONAL_STAGGER_SCALE


## Duracion de un KO: **75 s** que fija `0x1406447D0` cuando la sangre cruza
## −25 (`blunt damage 99` 100 x `damage multiplier` 0.75, medido por el carril X)
## y que se alarga con las heridas. `knockout time base` (30 s) no tiene lector
## confirmado en `.text`, asi que NO se usa. Las heridas que alargan el KO
## todavia no se modelan (docs/m1-formula-ghidra-3.md §6.2).
func ko_duration() -> float:
	var d: Dictionary = data().constants.get("damage", {})
	# `constants.json` v3 ya trae el tope escalado (`blunt_damage_99` = 75); en el
	# esquema viejo habia que aplicar el 0.75 a mano.
	var effective := float(d.get("blunt_damage_99", 0.0))
	if effective > 0.0:
		return effective
	return float(d.get("blunt_damage_99_fcs", 100.0)) \
			* float(d.get("damage_multiplier", 0.75))


func is_staggered() -> bool:
	return stagger_timer > 0.0


## Stun de un golpe. **PROTOTIPO, no medido**: el carril X no encontró acumulador
## de stun en `MedicalSystem` (no hay campo que suba con los golpes y baje con el
## tiempo) y `cut into stun` **no lo aplica el sistema médico**: solo lo leen el
## loader de armadura y el tooltip (`docs/m1-formula-ghidra-3.md` §5).
##
## La base se calcula SIEMPRE desde el corte que llega de verdad
## (`cut x cut_into_stun`), no desde un campo `stun` heredado: asi un golpe
## bloqueado (que solo deja pasar el 25 % del dano) tambien da el 25 % del stun.
## El carril AE midio que, copiando `stun` sin escalar, un bloqueo generaba el
## **100 %** del stun y el 91,5 % de los KO venian de ahi (docs/m2-balance.md).
## El campo `stun` solo se usa si el corte es 0 (arma sin corte).
func stun_for(damage: Dictionary, part: String) -> float:
	var cut := maxf(0.0, float(damage.get("cut", 0.0)))
	var piece := armor_for(part)
	var cis := DMG.cut_into_stun(piece, part)
	var base := cut * cis
	if base <= 0.0:
		base = float(damage.get("stun", 0.0))
	return maxf(0.0, base * part_coef(part, "ko_mult", 1.0) * ko_skill_factor())


## Bandera `death` de `type_16`: destruir esa parte mata (cabeza, pecho,
## estomago). Sin gore: es un flag.
func is_dead() -> bool:
	for part in PARTS:
		if part_flag(part, "death") and part_fraction(part) >= 1.0:
			return true
	return false


## Avanza aturdimiento, tambaleo y sangre. La arena lo llama cada frame.
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	if stagger_timer > 0.0:
		stagger_timer = maxf(0.0, stagger_timer - delta)
	stun = maxf(0.0, stun - stun_const("stun_recovery_rate", 1.0) * delta)
	# Sangre: se pierde si hay miembros destruidos; si no, se recupera
	# (`blood recovery rate`, medido). El KO por sangre no toca la vida.
	bleed_rate = compute_bleed_rate()
	if bleed_rate > 0.0:
		_bleed(bleed_rate * delta)
	else:
		blood = minf(blood_max(), blood + BLOOD_RECOVERY_RATE * delta)
	if ko_by_blood:
		blood_ko_timer = maxf(0.0, blood_ko_timer - delta)
		if blood_ko_timer <= 0.0:
			ko_by_blood = false
			# se despierta estabilizado JUSTO POR ENCIMA del umbral, para no
			# re-caer en el acto. El motor re-arma con rand(0.25,2)*lerp(t,60,10);
			# aqui el KO dura el temporizador y luego se estabiliza (provisional).
			blood = maxf(blood, BLOOD_KO_THRESHOLD + 0.5)
	_check_blood_ko()


# --- sangre: lectura de la raza, tasa y umbral -------------------------------


func race_data() -> Dictionary:
	var races: Dictionary = data().get("races", {})
	var race = races.get(race_id, {})
	return race if race is Dictionary else {}


## Sangre maxima de la raza (`RACE.max blood`). El motor interpola entre
## `min_blood` y `max_blood` con un `t` de stats que no esta en el volcado; aqui
## se usa el maximo (documentado: es el extremo favorable).
## Un humano CON faccion toma la sangre de la ESPECIE (perfil, 150): la faccion
## no cambia el cuerpo (`docs/m3-colombia.md` §4.1).
func blood_max() -> float:
	if is_factional():
		return FP.human_max_blood()
	return maxf(1.0, float(race_data().get("max_blood", 150.0)))


## `bleed rate` de la raza: en el FCS es un MULTIPLICADOR (0.1..1.0), no puntos/s.
## Con faccion, el de la especie humana (1.0); la doctrina no cambia la sangre.
func race_bleed_mult() -> float:
	if is_factional():
		return FP.human_bleed_rate()
	return maxf(0.0, float(race_data().get("bleed_rate", 1.0)))


## Peso de sangrado por la forma medida (`0x140644B00`): solo las partes
## destruidas cuentan, `0.002 * |dano acumulado|`.
func bleed_weight() -> float:
	var weight := 0.0
	for part in PARTS:
		if part_fraction(part) >= 1.0:
			weight += BLEED_WEIGHT_PER_DAMAGE * float(part_damage.get(part, 0.0))
	return weight


## Puntos de sangre por segundo que pierde ahora. 0 si no hay ninguna parte
## destruida (las heridas sin destruir no sangran, medido por X).
func compute_bleed_rate() -> float:
	if wound_bleed_mult <= 0.0:
		return 0.0
	return bleed_weight() * BLOOD_LOSS_SCALE * BLOOD_GLOBAL_MULT \
			* race_bleed_mult() * wound_bleed_mult


## Segundos que las heridas anaden al KO de 75 s (formula de `0x1406447D0`).
func blood_wounds_s() -> float:
	var extra := 0.0
	for part in PARTS:
		var mx := float(part_max.get(part, 0.0))
		if mx <= 0.0 or part_fraction(part) < 1.0:
			continue
		var excess := maxf(0.0, float(part_damage.get(part, 0.0)) - mx) / mx
		extra += excess * part_coef(part, "ko_mult", 1.0) * BLOOD_WOUND_S_PER_EXCESS
	return extra


## Duracion del KO por sangre: 75 s medidos + lo que sumen las heridas.
func blood_ko_duration() -> float:
	return BLOOD_KO_BASE_S + blood_wounds_s()


func _bleed(amount: float) -> void:
	if amount <= 0.0 or not is_finite(amount):
		return
	blood -= amount
	blood_loss_accum += amount


## Cruza el umbral de -25 -> KO por sangre (sin tocar la vida).
func _check_blood_ko() -> void:
	if ko_by_blood or blood > BLOOD_KO_THRESHOLD:
		return
	ko_by_blood = true
	blood_ko_timer = blood_ko_duration()


func blood_text() -> String:
	return "%d/%d" % [roundi(blood), roundi(blood_max())]


## Resumen compacto de la vida por zona para el HUD.
const PART_SHORT := {
	"head": "cab", "chest": "pecho", "stomach": "est",
	"left_arm": "brI", "right_arm": "brD", "left_leg": "piI", "right_leg": "piD",
}


func parts_text() -> String:
	var bits := []
	for part in PARTS:
		var txt := "%s %d" % [String(PART_SHORT.get(part, part)), roundi(part_hp(part))]
		if is_severed(part):
			txt += "·sev"
		if prosthetics.has(part):
			txt += "·pro"
		bits.append(txt)
	return " · ".join(bits)


## Probabilidad (0..100) de bloquear un golpe de `attacker_skill_value`.
## Delega entero en `Damage.block_chance`: aqui no hay formula propia. La
## defensa que entra es la EFECTIVA (multiplicador de aguante de la faccion).
func block_chance(attacker_skill_value: float, consts: Dictionary) -> float:
	return DMG.block_chance(attacker_skill_value, defence_skill_effective(), consts)


## Tirada de bloqueo del golpe en curso. Deja la probabilidad usada en
## `last_block_chance`; con `chance = 0` nunca bloquea y con `100` siempre.
## Un luchador aturdido no puede bloquear (el tambaleo es la consecuencia).
func block_roll(attacker_skill_value: float, consts: Dictionary) -> bool:
	if is_staggered():
		last_block_chance = 0.0
		return false
	last_block_chance = block_chance(attacker_skill_value, consts)
	return rng.randf_range(0.0, 100.0) < last_block_chance


## Escala un `Damage.hit()` (bloqueo, futuras reducciones). No toca `damage`.
## El `stun` se escala igual que el dano: si un bloqueo deja pasar el 25 %, el
## stun que genera tambien es el 25 % (antes se copiaba entero y el bloqueo no
## protegia del reloj de stun; ver docs/m2-balance.md §5.1).
static func scale_damage(damage: Dictionary, mult: float) -> Dictionary:
	var out: Dictionary = damage.duplicate(true)
	var total := 0.0
	for kind in KINDS:
		out[kind] = maxf(0.0, float(damage.get(kind, 0.0)) * mult)
		total += float(out[kind])
	out["total"] = total
	if damage.has("stun"):
		out["stun"] = maxf(0.0, float(damage.get("stun", 0.0)) * mult)
	out["hit_mult"] = mult
	return out


## Aplica un `Damage.hit()` ya calculado (o escalado) a UNA parte. Devuelve el
## resumen: `{applied, before, after, ko, part, part_hp, stun, stun_gain,
## staggered, severed, dead, blood, blood_loss, ko_blood, prosthetic_lost}`.
## `applied` es lo que
## bajo la vida de verdad (nunca mas que la vida restante); `hp` sigue siendo la
## suma de las partes. `bleed_mult` es el `bleed mult` del ARMA que pega (katana
## 1.2, maza 0.3): se aplica a la sangre, no al dano. `prosthetic_lost` es el id
## de la protesis destruida por ESTE golpe ("" si no habia o aguanto): la parte
## vuelve a estar amputada y no usable.
func take_hit(damage: Dictionary, part := "chest", bleed_mult := 1.0) -> Dictionary:
	var before := hp
	var amount := maxf(0.0, float(damage.get("total", 0.0)))
	var p := part if part_max.has(part) else "chest"
	# El acumulado de la parte NO se recorta: `hp` es la suma y tiene que bajar el
	# total exacto. Los EFECTOS se recortan con `part_fraction()` (0..1).
	part_damage[p] = float(part_damage.get(p, 0.0)) + amount
	hp = clampf(max_hp - _total_part_damage(), 0.0, max_hp)
	last_damage = damage.duplicate(true)

	var severed := false
	if not is_severed(p) and float(part_max.get(p, 0.0)) > 0.0 \
			and float(part_damage[p]) >= float(part_max[p]) and part_flag(p, "severance"):
		part_severed[p] = true
		severed = true

	# Protesis: aguanta como si fuera la parte (capacidad con `hp_bonus`). Al
	# llegar a su capacidad se PIERDE y el miembro vuelve a estar amputado
	# (`_lose_prosthetic`), que es la regla documentada de Kenshi (SUPUESTO en
	# este modelo: el volcado no trae protesis).
	var prosthetic_lost := ""
	if prosthetics.has(p) and float(part_max.get(p, 0.0)) > 0.0 \
			and float(part_damage[p]) >= float(part_max[p]):
		prosthetic_lost = String(prosthetics[p])
		_lose_prosthetic(p)

	# Sangre: perdida inmediata al abrirse la herida (`immediate blood loss`,
	# medido) escalada por el corte y el `bleed mult` del arma. El sangrado
	# CONTINUO solo llega con una parte destruida; ahi manda el arma que la abrio.
	var cut := maxf(0.0, float(damage.get("cut", 0.0)))
	var weapon_bleed := maxf(0.0, bleed_mult)
	_bleed(BLOOD_IMMEDIATE * (cut / BLOOD_CUT_UNIT) * weapon_bleed)
	if severed or part_fraction(p) >= 1.0:
		wound_bleed_mult = maxf(wound_bleed_mult, weapon_bleed)
	bleed_rate = compute_bleed_rate()
	_check_blood_ko()

	# Aturdimiento: umbral de tambaleo medido y segundo umbral (KO) provisional.
	var gain := stun_for(damage, p)
	stun += gain
	ko_buildup += gain
	var staggered := false
	var th := stagger_threshold()
	if th > 0.0 and stun >= th:
		stun = maxf(0.0, stun - th)   # el golpe gasta el tambaleo que provoca
		stagger_timer = maxf(stagger_timer, stagger_duration())
		staggered = true
	if stun_ko_enabled and ko_buildup >= ko_stun_threshold():
		# KO por aturdimiento (APAGADO por defecto, ver `ENABLE_STUN_KO`): cae
		# inconsciente SIN perder la vida que le queda.
		# (en Kenshi uno se queda KO con el cuerpo entero).
		ko_by_stun = true

	return {"applied": before - hp, "before": before, "after": hp, "ko": is_ko(),
			"part": p, "part_hp": part_hp(p), "stun": stun, "stun_gain": gain,
			"staggered": staggered, "severed": severed, "dead": is_dead(),
			"blood": blood, "blood_loss": blood_loss_accum,
			"ko_blood": ko_by_blood, "prosthetic_lost": prosthetic_lost}


# --- Tratamientos: venda y botiquin (docs/m2-combate.md §1.8) ----------------
## Aplica un item de curacion a UNA parte (o a lo que toque).
##
##   apply_treatment("basic_first_aid_kit")            -> venda: corta el sangrado
##   apply_treatment("standard_first_aid_kit", "chest") -> botiquin: cura el pecho
##   apply_treatment("standard_first_aid_kit")          -> cura la parte mas danada
##
## QUE HACE (y que NO)
##   - **venda** (botiquin basico): cierra TODAS las heridas abiertas
##     (`wound_bleed_mult = 0`, `bleed_rate = 0`); la sangre se recupera con el
##     tiempo con `blood recovery rate` (0.3/s, medido) en `tick()`.
##   - **botiquin**: quita `part_max x heal rate mult` (0.25, medido) de
##     `part_damage` y gasta `medkit drain` cargos (20 a medic 1 -> 0.5 a 99,
##     interpolado; medido). Una parte destruida pero NO amputada vuelve a ser
##     usable al bajar de su capacidad.
##   - **NO revive**: muerto, KO por vida o KO por sangre -> error y nada cambia.
##   - **NO muta el item**: no hay inventario; `charges` se calcula y se informa.
##
## PROVISIONAL (marcado, ver docs/m2-combate.md §4): que un "pase" sea
## instantaneo y cure 25 % de la capacidad; que la venda use el mismo `medkit
## drain`; el reparto de botiquines por id (no existe item "venda" en el FCS).
func apply_treatment(item_id: String, part := "") -> Dictionary:
	var item := item_by_id(item_id)
	if item.is_empty():
		return _treatment_fail("item desconocido: " + item_id)
	var kind := treatment_kind(item_id, item)
	if kind == "":
		if int(item.get("function", -1)) == ITEM_FUNCTION_SPLINT:
			return _treatment_fail("entablillado no modelado: " + item_id)
		return _treatment_fail("no es un item de tratamiento: " + item_id)
	if is_dead():
		return _treatment_fail("muerto: el tratamiento no revive")
	if ko_by_blood or blood <= BLOOD_KO_THRESHOLD:
		return _treatment_fail(
				"KO por sangre: no se revierte con tratamiento (temporizador medido)")
	if hp <= 0.0:
		return _treatment_fail("KO por vida: el tratamiento no revive")

	var charges := medkit_drain()
	var available := float(item.get("charges", 0.0))
	if not is_finite(charges) or charges < 0.0:
		return _treatment_fail("cargos invalidos para " + item_id)
	if available <= 0.0:
		return _treatment_fail("sin cargos: " + item_id)
	if charges > available:
		return _treatment_fail("sin cargos: %s necesita %.1f y tiene %.1f"
				% [item_id, charges, available])

	var out := {
		"ok": true, "item_id": item_id, "kind": kind, "part": "",
		"charges": charges, "charges_available": available,
		"hp_before": hp, "hp_after": hp,
		"blood_before": blood, "blood_after": blood,
		"bleed_before": bleed_rate, "bleed_after": bleed_rate,
		"healed": 0.0, "part_before": 0.0, "part_after": 0.0,
		"usable_before": true, "usable_after": true,
	}

	if kind == TREATMENT_VENDA:
		# La venda cierra TODAS las heridas abiertas: el modelo no lleva un
		# vendaje por parte (Kenshi venda miembro a miembro; aqui una accion).
		wound_bleed_mult = 0.0
		bleed_rate = compute_bleed_rate()
		var resumed := BLOOD_RECOVERY_RATE   # puntos/s que recuperara en `tick`
		out["bleed_after"] = bleed_rate
		out["blood_after"] = blood
		out["hp_after"] = hp
		out["recovery_rate"] = resumed
		return out

	# Botiquin: una parte (la mas danada si no se indica).
	var p := part if part != "" else worst_damaged_part()
	if p == "":
		return _treatment_fail("sin partes danadas que curar")
	if not part_max.has(p):
		return _treatment_fail("parte desconocida: " + p)
	if is_severed(p):
		return _treatment_fail("parte amputada: no se cura con botiquin (%s)" % p)
	var before := float(part_damage.get(p, 0.0))
	if before <= 0.0:
		return _treatment_fail("sin dano en la parte: " + p)
	var usable_before := is_usable(p)
	var healed := _heal_part(p, medkit_heal_points(p))
	out["part"] = p
	out["part_before"] = before
	out["part_after"] = float(part_damage.get(p, 0.0))
	out["usable_before"] = usable_before
	out["usable_after"] = is_usable(p)
	out["healed"] = healed
	out["hp_after"] = hp
	out["blood_after"] = blood
	out["bleed_after"] = bleed_rate
	return out


func _treatment_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}


## Tipo de tratamiento del item: `venda`, `botiquin` o "" (no sirve). Los
## botiquines de mods (`function 1`) caen a `botiquin`; los entablillados
## (`function 2`) quedan fuera: no hay modelo de fractura todavia.
func treatment_kind(item_id: String, item: Dictionary) -> String:
	if TREATMENT_KIND_BY_ID.has(item_id):
		return String(TREATMENT_KIND_BY_ID[item_id])
	if int(item.get("function", -1)) == ITEM_FUNCTION_MEDKIT:
		return TREATMENT_MEDKIT
	return ""


## Parte con mas dano que se puede tratar (no amputada); "" si no hay ninguna.
func worst_damaged_part() -> String:
	var best := ""
	var best_fraction := 0.0
	for part in PARTS:
		if is_severed(part):
			continue
		var fraction := part_fraction(part)
		if fraction > best_fraction:
			best_fraction = fraction
			best = part
	return best


## Factor 0..1 de la skill `medic` (1 -> 0, 99 -> 1), el mismo tramo que usan
## `medkit drain 1/99` (medidos).
func medic_factor() -> float:
	return clampf((skill("medic") - 1.0) / 98.0, 0.0, 1.0)


## Cargos que gasta un tratamiento: `medkit drain` interpolado por `medic`
## (20.0 a skill 1 -> 0.5 a skill 99, medido). PROVISIONAL: que sea por "pase"
## y que la venda use el mismo campo (no hay `bandage drain` en el FCS).
func medkit_drain() -> float:
	var lo := heal_const("medkit_drain_1", MEDKIT_DRAIN_1)
	var hi := heal_const("medkit_drain_99", MEDKIT_DRAIN_99)
	return lerpf(lo, hi, medic_factor())


## Fraccion de la capacidad de la parte que cura UN pase de botiquin
## (`heal rate mult` 0.25, medido). PROVISIONAL: el motor cura por tiempo (con
## `medic speed mult`); aqui un pase es instantaneo y cura ese 25 %.
func heal_rate_mult() -> float:
	return maxf(0.0, heal_const("heal_rate_mult", HEAL_RATE_MULT))


func medkit_heal_points(part: String) -> float:
	return maxf(0.0, float(part_max.get(part, 0.0))) * heal_rate_mult()


## Constante de curacion: primero `constants.healing.<key>`, luego la raiz de
## `constants.json` y, si el exportador aun no la trae, el literal medido.
func heal_const(key: String, fallback := 0.0) -> float:
	var c: Dictionary = data().constants
	var healing = c.get("healing", {})
	if healing is Dictionary and (healing as Dictionary).has(key):
		return float(healing[key])
	if c.has(key):
		return float(c[key])
	return fallback


## Quita `points` de dano de la parte y recalcula la vida total (la suma manda).
## Devuelve los puntos curados de verdad (nunca mas que el dano que habia).
func _heal_part(part: String, points: float) -> float:
	if points <= 0.0 or not is_finite(points):
		return 0.0
	var before := float(part_damage.get(part, 0.0))
	var after := maxf(0.0, before - points)
	part_damage[part] = after
	hp = clampf(max_hp - _total_part_damage(), 0.0, max_hp)
	bleed_rate = compute_bleed_rate()
	_check_blood_ko()
	return before - after


func _total_part_damage() -> float:
	var total := 0.0
	for part in PARTS:
		total += float(part_damage.get(part, 0.0))
	return total


# --- Inventario minimo y persistencia (carril AQ, docs/m2-combate.md §1.10) --
## `inventory` = `id -> cantidad`. Es PASIVO: no pesa en el combate (no hay
## maximo de carga medido, ver §1.10), no cambia la vida y `reset()` no lo toca.
## Todas las cantidades son enteros >= 1; una clave que llega a 0 se borra.


## Cantidad de un id (0 si no esta). No muta nada.
func inventory_count(item_id: String) -> int:
	return maxi(0, int(inventory.get(item_id, 0)))


## Suma `qty` unidades de un id YA validado (helper interno). `qty <= 0` no
## hace nada; nunca deja una clave a 0.
func _add_to_inventory(item_id: String, qty: int) -> void:
	if item_id == "" or qty <= 0:
		return
	inventory[item_id] = inventory_count(item_id) + qty


## Gasta UNA unidad (helper interno). `false` si no habia.
func _take_one(item_id: String) -> bool:
	var count := inventory_count(item_id)
	if count <= 0:
		return false
	if count == 1:
		inventory.erase(item_id)
	else:
		inventory[item_id] = count - 1
	return true


## Recoge uno o varios drops y los suma al inventario. Acepta:
##
##   pick_up({"id": "meat", "qty": 2})
##   pick_up({"item_id": "meat", "qty": 2})      # la forma de `Economy.loot_for`
##   pick_up({"id": "meat"})                    # qty por defecto 1
##   pick_up([{...}, {...}, ...])
##
## Devuelve `{ok, added: {id: qty}, rejected: [{id, qty, reason}], count, items}`:
## `ok` = todo entro, `count` = unidades sumadas, `items` = ids distintos.
##
## Rechaza SIN sumar (y lo informa, sin romper): lo que no es Dictionary/Array,
## ids vacios o que no existen en `economy.json`/`weapons.json`/`armors.json`,
## `qty` no numerica, no entera o < 1. Los ids de instancia se aceptan si su tipo
## existe (`armoured_rags@70`, `katana@ancient/refitted_blade`).
func pick_up(drop) -> Dictionary:
	var out := {"ok": true, "added": {}, "rejected": [], "count": 0, "items": 0}
	var entries: Array = []
	if drop is Array:
		entries = drop
	elif drop is Dictionary:
		entries = [drop]
	else:
		out["rejected"].append({"id": str(drop), "qty": 0,
				"reason": "no es Dictionary ni Array"})
		out["ok"] = false
		return out
	for entry in entries:
		if not (entry is Dictionary):
			out["rejected"].append({"id": str(entry), "qty": 0,
					"reason": "drop no es Dictionary"})
			out["ok"] = false
			continue
		var item_id := String(entry.get("id", entry.get("item_id", "")))
		var raw_qty = entry.get("qty", 1)
		var qty := -1
		if (raw_qty is int or raw_qty is float) and is_finite(float(raw_qty)):
			var as_float := float(raw_qty)
			if as_float == floorf(as_float):
				qty = int(as_float)
		if item_id == "":
			out["rejected"].append({"id": "", "qty": qty, "reason": "id vacio"})
			out["ok"] = false
			continue
		if qty < 1:
			out["rejected"].append({"id": item_id, "qty": qty,
					"reason": "qty no entera o < 1"})
			out["ok"] = false
			continue
		if not is_known_item(item_id):
			out["rejected"].append({"id": item_id, "qty": qty,
					"reason": "id desconocido"})
			out["ok"] = false
			continue
		_add_to_inventory(item_id, qty)
		out["added"][item_id] = int(out["added"].get(item_id, 0)) + qty
		out["count"] += qty
		out["items"] = out["added"].size()
	return out


## Peso de una unidad de ese id en kg (`weight_kg` de su tabla; 0 si no hay).
## Acepta ids de instancia: se mira el tipo base (`armoured_rags@70`).
func item_weight(item_id: String) -> float:
	var base := base_item_id(item_id)
	var rec := armor_record(base)
	if rec.is_empty():
		rec = weapon_record(base)
	if rec.is_empty():
		rec = item_by_id(item_id)
	if rec.is_empty():
		rec = item_by_id(base)
	if rec.is_empty():
		rec = PX.by_id(item_id)
	return maxf(0.0, float(rec.get("weight_kg", 0.0)))


## Peso total del inventario. NO incluye lo equipado (se lleva puesto). No hay
## limite de carga: Kenshi lo tiene, pero no esta en el volcado (§1.10).
func inventory_weight() -> float:
	var total := 0.0
	for item_id in inventory:
		total += item_weight(String(item_id)) * inventory_count(String(item_id))
	return total


## Ids del inventario ordenados (determinista, para HUD y tests).
func inventory_ids() -> Array:
	var ids := inventory.keys()
	ids.sort()
	return ids


## Resumen para HUD/tests: `meat×3 · steel_bars×2` ("-" si esta vacio).
func inventory_text() -> String:
	if inventory.is_empty():
		return "-"
	var bits: Array = []
	for item_id in inventory_ids():
		var qty := inventory_count(String(item_id))
		if qty > 0:
			bits.append("%s×%d" % [String(item_id), qty])
	return " · ".join(bits)


## Equipa un id DEL INVENTARIO (arma, protesis o armadura) y gasta esa unidad.
## Lo que llevaba antes vuelve al inventario (cambio, no perdida): un arma por su
## `weapon_id`, una pieza por su `id@calidad`. `false` (sin tocar nada) si el id
## no esta en el inventario o no es un arma/protesis/armadura real.
##
##   f.pick_up({"id": "wakizashi"})
##   f.equip_from_inventory("wakizashi")
##   f.pick_up({"id": "armoured_hood@40"})
##   f.equip_from_inventory("armoured_hood@40")   # conserva la calidad 40
##   f.pick_up({"id": "scrap_left_arm"})
##   f.equip_from_inventory("scrap_left_arm")     # solo si el brazo esta amputado
##
## Una armadura con id pelado entra como registro del catalogo (calidad por
## defecto 1.0 = grado 100, §1.9); con `id@nivel` conserva el nivel.
##
## Una protesis NO ocupa slot de armadura: va a la PARTE (`prosthetics`) y solo
## se instala si esa parte esta amputada; si la instalacion falla, el item NO se
## consume. Sin devolucion de la protesis anterior (no hay protesis previa: una
## parte con protesis rechaza otra).
func equip_from_inventory(item_id: String) -> bool:
	if inventory_count(item_id) <= 0:
		return false
	var w := resolve_weapon(item_id)
	if not w.is_empty():
		var prev_weapon := weapon_id
		if not equip_weapon_instance(w):
			return false
		_take_one(item_id)
		if prev_weapon != "" and prev_weapon != item_id:
			_add_to_inventory(prev_weapon, 1)
		return true
	if PX.has(item_id):
		var res := install_prosthetic_from_inventory(String(PX.part_of(item_id)), item_id)
		return bool(res.get("ok", false))
	var piece := resolve_armor_piece(item_id)
	if piece.is_empty():
		return false
	var slot := String(piece.get("slot", ""))
	if slot == "":
		return false
	var previous = armor_by_slot.get(slot, {})
	var prev_id := ""
	if previous is Dictionary and not previous.is_empty():
		prev_id = piece_label(previous)
	if not equip_armor_piece(piece):
		return false
	_take_one(item_id)
	if prev_id != "" and prev_id != item_id:
		_add_to_inventory(prev_id, 1)
	return true


## Estado persistible (guardar/cargar): equipo e inventario, NO el combate
## (vida, sangre, stun y heridas son de la partida, no del personaje). `armor_id`
## es el atajo del slot `body` que ya usa el HUD (§1.9); el set completo va en
## `armor_set` (`slot -> id@calidad`).
func serialize() -> Dictionary:
	var set := {}
	for slot in armor_by_slot:
		var piece = armor_by_slot[slot]
		if piece is Dictionary and not piece.is_empty():
			set[String(slot)] = piece_label(piece)
	return {
		"version": 1,
		"label": label,
		"weapon_id": weapon_id,
		"armor_id": armor_id,
		"armor_set": set,
		"inventory": inventory.duplicate(true),
	}


## Restaura lo que devuelve `serialize()`. Devuelve `false` si algun id no
## existe (y sigue cargando el resto: lo malo se descarta, no rompe). No toca
## vida, sangre, stun ni heridas. Acepta estados viejos sin `armor_set` (usa
## `armor_id`) y sin `inventory` (queda vacio).
func load_state(state: Dictionary) -> bool:
	var ok := true
	inventory = {}
	var raw_inv = state.get("inventory", {})
	if raw_inv is Dictionary:
		for key in raw_inv:
			var value = raw_inv[key]
			if not (value is int or value is float):
				ok = false
				continue
			var qty := int(value)
			if qty <= 0 or String(key) == "":
				ok = false
				continue
			inventory[String(key)] = qty
	var wid := String(state.get("weapon_id", ""))
	if wid != "" and not equip_weapon(wid):
		ok = false
		weapon = {}
		weapon_id = ""
	elif wid == "":
		weapon = {}
		weapon_id = ""
	var raw_set = state.get("armor_set", {})
	if raw_set is Dictionary and not raw_set.is_empty():
		armor_by_slot = {}
		for slot in raw_set:
			var piece := resolve_armor_piece(String(raw_set[slot]))
			if piece.is_empty():
				ok = false
				continue
			if not equip_armor_piece(piece, String(slot)):
				ok = false
		_sync_armor_ref()
	elif String(state.get("armor_id", "")) != "":
		if not equip_armor_piece(resolve_armor_piece(String(state["armor_id"]))):
			ok = false
	else:
		equip_set([])
	return ok


# --- Estado de COMBATE persistible (guardado de partida, carril AR) ---------
## `serialize()` es el PERSONAJE (equipo e inventario); esto es la PARTIDA: lo
## que le ha pasado al cuerpo. Va en un bloque aparte (`player.combat` del
## guardado, `docs/m2-guardado.md` §2) para que el personaje se pueda reutilizar
## intacto en otra partida o en la arena.
##
##   var cond := f.serialize_combat()   # Dictionary: copia, sin referencias vivas
##   f.load_combat(cond)                # true si TODO se pudo aplicar
##
## QUE VIAJA: vida por parte (`part_damage`/`part_severed`), `hp`, `max_hp`
## (necesario para que el dano por parte signifique lo mismo), `race_id` (de ahi
## sale la sangre maxima), `blood`, `bleed_rate`, `blood_loss_accum`,
## `blood_ko_timer` (el UNICO reloj de KO del modelo: 75 s + heridas; no existe
## un `ko_timer` aparte), `ko_by_blood`, `ko_by_stun`, `stun`, `ko_buildup`,
## `stagger_timer` (tambaleo), `wound_bleed_mult` (sin el, el sangrado en curso
## se cortaria al cargar) y `prosthetics` (carril BP: `parte -> id`).
## `last_damage`/`last_block_chance` NO: describen el ultimo golpe, no la
## condicion.
##
## DECISION DE ESQUEMA (carril BP): `prosthetics` es una CLAVE NUEVA del bloque
## `combat` y **no sube `COMBAT_STATE_VERSION`**. Un guardado v1 anterior al
## carril no la trae y se carga igual (sin protesis): la ausencia es valida y
## `load_combat` la trata como `{}`. Asi los 351 checks de `test_game_state.gd`
## siguen valiendo sin migracion y un archivo viejo no se rechaza. Si la clave
## viene, se valida ENTERA (parte amputable, protesis conocida de esa parte y
## parte amputada en el propio bloque) antes de aplicar nada.
func serialize_combat() -> Dictionary:
	return {
		"version": COMBAT_STATE_VERSION,
		"max_hp": max_hp,
		"hp": hp,
		"race_id": race_id,
		"part_damage": part_damage.duplicate(true),
		"part_severed": part_severed.duplicate(true),
		"prosthetics": prosthetics.duplicate(true),
		"blood": blood,
		"bleed_rate": bleed_rate,
		"blood_loss_accum": blood_loss_accum,
		"blood_ko_timer": blood_ko_timer,
		"ko_by_blood": ko_by_blood,
		"ko_by_stun": ko_by_stun,
		"stun": stun,
		"ko_buildup": ko_buildup,
		"stagger_timer": stagger_timer,
		"wound_bleed_mult": wound_bleed_mult,
	}


## Restaura lo que devuelve `serialize_combat()`.
##
## **Valida ENTERO antes de tocar nada**: si falta un campo, un tipo no es el
## esperado, `max_hp <= 0` o un dano por parte es negativo, devuelve `false` y el
## luchador queda **exactamente** como estaba. Asi un bloque de combate corrupto
## no deja media condicion aplicada.
##
## `prosthetics` es OPCIONAL (decision del carril BP, ver `serialize_combat()`):
## si falta o es `null`, se carga sin protesis; si viene, cada entrada tiene que
## ser `parte amputable -> id conocido de ESA parte` y la parte tiene que venir
## marcada como amputada en `part_severed`. Cualquier otra cosa -> `false` sin
## tocar nada.
##
## Al aplicar, las invariantes del motor mandan: `hp` se RECALCULA siempre como
## `max_hp - suma(part_damage)` (el `hp` guardado solo tiene que ser numerico),
## `bleed_rate` se recalcula desde `wound_bleed_mult` y las partes destruidas, y
## `part_max` se rehace desde `PART_HP_FRACTION` (con el `hp_bonus` de la
## protesis si la parte lleva una). Una `race_id`
## desconocida se descarta (se conserva la del luchador) y devuelve `false`.
##
## Devuelve `false` tambien si algun escalar llegaba negativo y hubo que
## recortarlo (el resto del estado SI se aplica: es "lo malo se descarta").
func load_combat(state) -> bool:
	if not (state is Dictionary):
		return false
	var block: Dictionary = state

	# --- validacion completa en locales: nada se aplica si algo no cuadra ----
	var version = block.get("version", null)
	if not _is_number(version) or float(version) != float(int(version)):
		return false
	if int(version) != COMBAT_STATE_VERSION:
		return false
	var new_max_hp = block.get("max_hp", null)
	if not _is_number(new_max_hp) or float(new_max_hp) <= 0.0:
		return false
	var new_hp = block.get("hp", null)
	if not _is_number(new_hp) or float(new_hp) < 0.0:
		return false
	var new_race = block.get("race_id", null)
	if not (new_race is String):
		return false
	var raw_damage = block.get("part_damage", null)
	var raw_severed = block.get("part_severed", null)
	if not (raw_damage is Dictionary) or not (raw_severed is Dictionary):
		return false
	var clean_damage := {}
	var clean_severed := {}
	for part in PARTS:
		if not (raw_damage as Dictionary).has(part) \
				or not (raw_severed as Dictionary).has(part):
			return false
		var damage = (raw_damage as Dictionary)[part]
		if not _is_number(damage) or float(damage) < 0.0:
			return false
		if not ((raw_severed as Dictionary)[part] is bool):
			return false
		clean_damage[part] = float(damage)
		clean_severed[part] = bool((raw_severed as Dictionary)[part])
	var scalars := {}
	for key in ["blood", "bleed_rate", "blood_loss_accum", "blood_ko_timer",
			"stun", "ko_buildup", "stagger_timer", "wound_bleed_mult"]:
		var value = block.get(key, null)
		if not _is_number(value):
			return false
		scalars[key] = float(value)
	var flags := {}
	for key in ["ko_by_blood", "ko_by_stun"]:
		var value = block.get(key, null)
		if not (value is bool):
			return false
		flags[key] = bool(value)
	var raw_prosthetics = block.get("prosthetics", {})
	var clean_prosthetics := {}
	if raw_prosthetics != null:
		if not (raw_prosthetics is Dictionary):
			return false
		for key in raw_prosthetics:
			var p := String(key)
			if not PROSTHETIC_PARTS.has(p):
				return false
			var pid = (raw_prosthetics as Dictionary)[key]
			if not (pid is String) or String(pid) == "":
				return false
			var rec := PX.by_id(String(pid))
			if rec.is_empty() or String(rec.get("part", "")) != p:
				return false
			if not bool(clean_severed[p]):
				return false   # protesis en una parte sana: incoherente
			clean_prosthetics[p] = String(pid)

	# --- commit (ya validado) -------------------------------------------------
	var ok := true
	var target_max := maxf(0.0, float(new_max_hp))
	max_hp = target_max
	prosthetics = clean_prosthetics
	for part in PARTS:
		part_max[part] = _capacity_with(part, prosthetic_of(part))
	part_damage = clean_damage
	part_severed = clean_severed
	hp = clampf(max_hp - _total_part_damage(), 0.0, max_hp)

	var race_text := String(new_race)
	if race_text != race_id:
		if race_text != "" and data().get("races", {}).has(race_text):
			race_id = race_text
		else:
			ok = false   # raza desconocida: se conserva la que tenia
	blood = float(scalars["blood"])
	if float(scalars["bleed_rate"]) < 0.0:
		ok = false
	if float(scalars["blood_loss_accum"]) < 0.0:
		ok = false
	blood_loss_accum = maxf(0.0, float(scalars["blood_loss_accum"]))
	if float(scalars["blood_ko_timer"]) < 0.0:
		ok = false
	blood_ko_timer = maxf(0.0, float(scalars["blood_ko_timer"]))
	ko_by_blood = bool(flags["ko_by_blood"])
	ko_by_stun = bool(flags["ko_by_stun"])
	if float(scalars["stun"]) < 0.0:
		ok = false
	stun = maxf(0.0, float(scalars["stun"]))
	if float(scalars["ko_buildup"]) < 0.0:
		ok = false
	ko_buildup = maxf(0.0, float(scalars["ko_buildup"]))
	if float(scalars["stagger_timer"]) < 0.0:
		ok = false
	stagger_timer = maxf(0.0, float(scalars["stagger_timer"]))
	if float(scalars["wound_bleed_mult"]) < 0.0:
		ok = false
	wound_bleed_mult = maxf(0.0, float(scalars["wound_bleed_mult"]))
	bleed_rate = compute_bleed_rate()

	last_damage = {}
	last_block_chance = 0.0
	return ok


## Numero utilizable (int o float finito). `is_finite` revienta con no-numeros,
## asi que el tipo se comprueba antes.
static func _is_number(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))


## KO = vida total a 0, segundo umbral de aturdimiento o una parte con bandera
## `death` destruida (cabeza, pecho, estomago). `is_dead()` distingue la muerte.
func is_ko() -> bool:
	return hp <= 0.0 or ko_by_stun or is_dead() or ko_by_blood


## Vuelve al cuerpo SANO: vida, heridas, sangre, stun y KO a cero. Tambien quita
## las protesis (un miembro intacto no lleva protesis y `attach_prosthetic` la
## rechazaria). El equipo y el inventario NO se tocan (`serialize()`).
func reset() -> void:
	hp = max_hp
	prosthetics = {}
	for part in PARTS:
		part_damage[part] = 0.0
		part_severed[part] = false
		part_max[part] = _base_part_capacity(part)
	stun = 0.0
	ko_buildup = 0.0
	stagger_timer = 0.0
	ko_by_stun = false
	blood = blood_max()
	bleed_rate = 0.0
	blood_loss_accum = 0.0
	blood_ko_timer = 0.0
	ko_by_blood = false
	wound_bleed_mult = 0.0

	last_damage = {}
	last_block_chance = 0.0


func hp_text() -> String:
	return "%d/%d" % [roundi(hp), roundi(max_hp)]
