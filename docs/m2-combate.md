# M2 — combate jugable (mínimo con consecuencias)

> Estado: **conectado y testeado, con varios números provisionales**. El golpe ya
> hace algo: aplica `Damage.hit()` (modelo de Ghidra, `docs/m1-dano.md`) a **una
> parte del cuerpo**, que elige el **`limb` de la técnica** (0..3; 4 = sin parte y
> cae a una rotación determinista), con **la pieza de armadura de esa parte** (set
> por slots: head/body/legs/feet/shirt), la vida por zona baja, el bloqueo es una
> **tirada** de `Damage.block_chance` con las skills medidas, y a 0 de vida (o con
> una parte mortal destruida) hay KO con reinicio. El **amago** existe: `C` dentro
> de la ventana medida `[0, hesitate_s)` abandona la técnica sin golpe (estado
> `FEINT`), y fuera de ella no aborta nada. Y hay **aturdimiento** (prototipo, el
> sistema médico real no acumula): `cut into stun` de la pieza que cubre la zona
> acumula stun (escalado con el daño: un bloqueo da el 25 %), al pasar el umbral
> el rival queda `STUN` (no puede bloquear) y **su KO está apagado por defecto**
> (`ENABLE_STUN_KO`): el stun interrumpe, no tumba. El KO medido es el de
> **sangre** (umbral −25, 75 s + heridas, con el `bleed mult` del arma), ya
> modelado: es el reloj que decide la mayoría de los duelos (§1.6). Y P2 ya no es uno solo: es una
> **escuadra** compuesta por el árbitro de IA (`AIDirector.squad_for`), con un
> máximo de atacantes a la vez según los **slots** medidos de la raza y rotación
> al caer cada rival (§1.5). Desde el carril AV cada miembro **se mueve y ataca**:
> la escuadra se acerca, pega a P1 con su propia línea de tiempo y bloquea
> (§1.5, `game/scripts/enemy_ai.gd`).
> Lo que **no** está medido —la vida, el reparto por parte, cuánto absorbe un
> bloqueo, la escala del tambaleo, el set por defecto, el apilado de capas, el
> mapeo `limb`→parte y la facción/semilla de la escuadra— va marcado como
> provisional en el código y aquí (ver §4).

## 1. Qué se conectó

| Pieza | Dónde | Dato que consume |
|---|---|---|
| Luchador (vida, skills, equipo) | `game/scripts/fighter.gd` | `weapons.json`, `armors.json`, `stat_presets.json`, `constants.json` |
| **Armadura por piezas** | `fighter.armor_by_slot` / `equip_set()` / `armor_for(part)` | `armors.json` (`slot`, `coverage_groups`, clase × material) |
| **Vida por zona** | `fighter.part_max` / `part_damage` / `take_hit(dmg, part)` | `body_parts.json` (`type_16`) |
| **Parte del golpe** | `arena_model._hit_part()` + `CombatData.limb_for_hit()` | `limb 1/2` de la técnica (`combat.json`), 4 = sin parte |
| **Escuadra de P2 (1 vs N)** | `arena_model._build_enemy_squad()`, `max_attackers`, `_target_down()` | `AIDirector.squad_for()` + `attack_slots()` (`factions.json`/`squads.json`/`race_stats.json`) |
| **IA de la escuadra** | `arena_model._process_enemy_ai()` + `game/scripts/enemy_ai.gd` | `Damage.reach_m()`, `Damage.block_chance()` (skills medidas), `technique_selector.gd` (`chance`), `attack_timeline.gd` |
| **Botín al caer** | `arena_model._target_down()` → `_roll_loot()` | `Economy.loot_for(tier, seed)` (`economy.json`: `loot_groups`/`loot_tiers`) |
| **Inventario y recogida** | `fighter.pick_up()` / `inventory_*` / `equip_from_inventory()`; `arena_model.pick_up_loot()` y `G` | ids de `economy.json`/`weapons.json`/`armors.json`; `weight_kg` |
| **Efectos de la parte** | `attack_skill_effective()`, `move_speed_factor()`, `is_dead()`, `is_severed()` | `affects skills`, `affects move speed`, `death`, `severance` |
| **Aturdimiento** | `fighter.take_hit → stun_for()`, `tick()`, `is_staggered()` | `cut into stun`, `KO mult`, `knockout mult`, `stumble damage max`, `stun recovery rate` |
| **Tambaleo (interrupción)** | `AttackTimeline.interrupt()` → estado `STAGGER` | `knockout time base` (escalado) |
| Daño al impacto | `fighter.take_hit(Damage.hit(..., part, ...), part)` | curva 1→99 = 20→100, ×0.75, resistencia recortada |
| Bloqueo como tirada | `fighter.block_roll(attacker_skill_effective, consts)` | base 70, +12 / −15 por 10 niveles |
| Daño que atraviesa un bloqueo | `Fighter.scale_damage()` | **provisional**: 25 % (no hay constante medida) |
| HUD con vida | `arena_model.gd` (`_refresh_hud`) | vida total + vida por zona + STUN |
| KO + reinicio | `arena_model.gd` (`_check_ko`, `_reset_round`) | — |
| **Amago** | `AttackTimeline.feint()` + `arena_model.try_feint()` | `hesitate_s` (amago medido) |
| **Cancelación (salida)** | `AttackTimeline.cancel()` | `cancel_after_s` (`acceptable end time`) |

Flujo por golpe (todo dentro de `arena_model.gd`, sin tocar `damage.gd`):

```
ESP → _new_attack()
        tirada: f2.block_roll(f1.attack_skill_effective(), consts)  # Damage.block_chance
        tl.blocked = resultado                      # (o B, forzado; un STUN no bloquea)

  C mientras t < hesitate_s → tl.feint() → FEINT: sin impacto, sin daño,
                              recuperación corta y vuelta a idle
  C después                → no aborta: el golpe sigue hasta su impacto

  si no bloquea:  impacto → parte = rotación determinista (PART_CYCLE)
                            → Damage.hit(katana, f2.armor_for(parte), parte, skill, consts)
                            → f2.take_hit(dict, parte)     # vida por parte + stun
  si bloquea:     clash    → mismo Damage.hit() escalado × 0.25
                            → f2.take_hit(dict, parte)     # idem, 25 %

  stun >= 30            → f2 STUN 0.6 s (no puede bloquear, la técnica del
                          atacante se cortaría si fuera él)
  stun acumulado >= 90  → KO por aturdimiento (sin perder la vida que le queda)
  vida total = 0        → KO
  cabeza/pecho/estómago destruidos (`death`) → MUERTO
  → KO: pose de caída, congelado y reinicio a los 2 s
```

Notas de diseño que se mantienen del M0:

- El bloqueo sigue siendo parte de la **línea de tiempo**: si bloquea, la
  técnica muere en `clash_s` y **no debería** emitir `impact`. Por eso el daño
  del bloqueo se aplica en `_on_clash`, con el mismo `Damage.hit()` escalado. La
  lógica de clash de `attack_timeline.gd` no cambió (solo se le añadieron los
  estados `FEINT`/`CANCELLED`, ver §1.1).
- Un combo (`combo_hits = 2`) aplica daño **dos veces**: son dos impactos
  medidos, no un golpe con el doble de daño.
- En 3 técnicas medidas (`ground attack L`, `ground attack R`, `ma headbutt`) el
  `impact_s` cae **antes** del `clash_s`. Para que un golpe bloqueado no cobre
  dos veces, `_on_impact` ignora el impacto cuando la técnica está bloqueada: el
  daño del bloqueo se cobra **solo** en `_on_clash`.
- El hit-stop (100 ms) sigue siendo diseño propio, no medición.

### 1.1 Amago: qué ventana y por qué

**Ventana elegida: `[0, hesitate_s)`** — el windup, hasta el amago medido.

- `hesitate_s` sale de `anim hesitate point` (`docs/kenshi-datos.md`): es el
  punto en el que el atacante **se compromete**. Antes, el arma aún sube y se
  puede renunciar; después, el golpe ya está lanzado. En `Cut left` son 0,344 s.
- **`cancel_after_s` no sirve para esto** y está comprobado en el test: en las
  44 técnicas es **posterior** a `hesitate_s` (en 15 de ellas incluso posterior
  al primer `impact_s`). Es el `acceptable end time` — la salida de la cola —, no
  una renuncia al golpe. Por eso el código tiene **dos** estados separados:
  `FEINT` (se decide antes del compromiso, no pega) y `CANCELLED` (se cobra en
  la ventana de `cancel_after_s`, después).
- La ventana es de ancho variable y sale del dato: 26 de las 44 técnicas tienen
  ≥ 0,10 s (jugable a mano); `ground attack L/R` tienen 7 ms (imposible a mano,
  posible por código). No se ha normalizado ni ampliado: es lo medido.

API en `attack_timeline.gd`:

| Miembro | Qué hace |
|---|---|
| `commit_s()` | el punto de compromiso = `hesitate_s` |
| `feint_window()` | `Vector2(0, commit_s())` |
| `can_feint()` | `state == WINDUP and t < commit_s()` |
| `feint() -> bool` | amaga; `false` si ya está comprometida (no cambia nada) |
| `can_cancel()` / `cancel() -> bool` | salida por `cancel_after_s` (estado `CANCELLED`) |
| señales `feinted`, `cancelled` | además de `phase_changed("feint"/"cancelled")` y `finished` |

`FEINT` y `CANCELLED` están en `advance()` como estados terminales: el reloj no
avanza más y no puede volver a haber impacto ni clash.

### 1.2 Vida por zona (`type_16`) y aturdimiento

Kenshi **no tiene barra de vida global**: acumula daño por parte. `type_16`
(`LOCATIONAL_DAMAGE`, 9 registros) trae banderas y coeficientes por parte, y de
ahí sale todo lo que aplica este carril. El reparto de vida entre partes **sí es
provisional** (no existe en el FCS).

| Parte | fracción (provisional) | vida con 150 | `KO mult` | `affects skills` | `affects move speed` | `death` | `severance` |
|---|---|---|---|---|---|---|---|
| `head` | 0,12 | 18 | **2,0** | **0,60** | 0,0 | sí | sí |
| `chest` | 0,25 | 37,5 | 1,0 | 0,0 | 0,0 | sí | no |
| `stomach` | 0,18 | 27 | 1,0 | 0,0 | **0,30** | sí | sí |
| `left_arm` | 0,10 | 15 | 0,5 | 0,25 | 0,0 | no | sí |
| `right_arm` | 0,10 | 15 | 0,5 | **1,00** | 0,0 | no | sí |
| `left_leg` | 0,125 | 18,75 | 0,5 | 0,0 | 0,0 (se deshabilita) | no | sí |
| `right_leg` | 0,125 | 18,75 | 0,5 | 0,0 | 0,0 (se deshabilita) | no | sí |

Todo lo de `KO mult`, `affects_*` y las banderas sale **tal cual** de
`re/kenshi/dumps/type_16.csv` (exportado por `scripts/export_body_parts.py` a
`game/data/body_parts.json`). Dos cosas que el volcado deja raras y **no se
normalizan**:

- el brazo derecho penaliza `1.0` y el izquierdo `0.25` (asimétrico en el dato);
- las piernas traen `affects move speed = 0.0`; el único distinto de cero es el
  estómago (`0.3`). El cojeo de Kenshi va por el estado del miembro / `collapse`,
  que el FCS no exporta → las piernas llevan un coeficiente **provisional 0,5**.

Cómo se aplica:

```
take_hit(dmg, part)  →  part_damage[part] += dmg.total      (sin recortar)
                        hp = max(0, 150 − Σ part_damage)    (la suma manda)
                        part_fraction = clamp(part_damage/part_max, 0, 1)

skill de ataque  = skill(arma) × (1 − affects_skills[brazo que empuña] × fracción)
velocidad        = Π (1 − (affects_move_speed[parte] + prov. piernas) × fracción)
muerte           = alguna parte con `death` a fracción 1 (cabeza, pecho, estómago)
amputación       = parte con `severance` a fracción 1 (bandera, sin gore)
```

La vida total (`hp`) sigue siendo **la suma**, así que un golpe que sobrepasa la
vida de una parte no se pierde: la parte queda a 0 (efecto recortado) y el total
baja lo que tocaba. El brazo que empuña es `right_arm` (la katana va en `hand.R`
del modelo), de ahí que la skill de ataque dependa del brazo derecho.

**Aturdimiento — PROTOTIPO, no medido** (el carril X encontró que el
`MedicalSystem` **no** tiene acumulador de stun ni usa `cut into stun`; ver §4):

| Constante | Valor medido | Uso (prototipo) |
|---|---|---|
| `cut into stun` (armadura) | 0,0–1,0 (p. ej. 0,1 en `armoured_rags`) | fracción del corte que pasa a stun |
| `ko mult` (parte) | 0,5 / 1,0 / 2,0 | escala el stun de esa zona |
| `knockout mult 1 / 99` | 4,0 / 1,0 | escala por `toughness2` (lerp) |
| `stumble damage max` | 40 ( × 0,75 al cargar = **30** ) | umbral de tambaleo |
| `stun recovery rate` | 1,0 | puntos de stun recuperados por segundo |
| `knockout time base` | 30 s | **sin lector confirmado**: no se usa para el KO |

```
stun_golpe = cut_final × cut_into_stun(PIEZA de esa parte) × ko_mult(parte)
             × knockout_mult(toughness)
stun      += stun_golpe ;  ko_buildup += stun_golpe

stun >= 30        → STUN: staggered 0,6 s, el stun gastado (stun −= 30),
                     el rival no puede bloquear, y si fuera el atacante su técnica
                     se corta (`interrupt()` → estado `STAGGER`)
ko_buildup >= 90  → KO por aturdimiento SOLO si `stun_ko_enabled` (apagado por
                     defecto, ver abajo)
```

El `cut_into_stun` es el de **la pieza que cubre esa parte** (§1.3): una zona sin
armadura no convierte corte en stun, así que un luchador sin piezas no acumula
aturdimiento.

**El stun escala con el daño que entra.** `cut_final` es el corte **después** de
armadura y, si el golpe se bloquea, después del ×0,25 del bloqueo: un golpe
bloqueado genera el **25 %** del stun de uno limpio (antes generaba el 100 %,
porque `scale_damage` copiaba el campo `stun` sin escalar y `stun_for` lo
prefería; fue el defecto que el carril AE midió en `docs/m2-balance.md` §5.1:
91,5 % de los KO por ese camino).

**El KO por aturdimiento está apagado por defecto** (`ENABLE_STUN_KO = false` en
`fighter.gd`). Con el encendido, el 91,5 % de los duelos del simulador terminaban
por stun con el rival a ~77/150 de vida: la barra no decidía nada. Ahora el stun
es **solo interrupción/tambaleo** y el KO viene de la vida o de una parte mortal;
`Fighter.stun_ko_enabled` permite encenderlo por instancia para medir el
prototipo (`test_body_parts.gd` lo hace).

> **Aviso del carril X (`docs/m1-formula-ghidra-3.md` §5):** el sistema médico
> **no** acumula stun, **no** aplica `cut into stun` (solo lo leen el loader de
> armadura y el tooltip) y `KO mult` **no** es un umbral de KO: alarga la caída
> de una parte destruida. Lo único medido es un `lerp` instantáneo y acotado por
> `stumble damage max` que resta de un campo (`+0x118`) cuya semántica no está
> cerrada. Por eso el bloque de arriba se queda **como interrupción de
> prototipo**: da ritmo a la arena, no pretende ser el motor. El KO medido de
> verdad es el de sangre (§1.4).

Ejemplo con el set por defecto (`retired_soldier`, toughness 25 →
`knockout_mult = 3,27`, katana a skill 50):

| zona | pieza | corte que llega | `cut into stun` | stun/golpe |
|---|---|---|---|---|
| pecho | `chain_shirt` | 16,0 | 0,40 | **20,9** (tambaleo al 2.º) |
| cabeza | `armoured_hood` | 7,0 | 0,30 | **13,7** (al 3.º) |
| pierna | `drifter_s_leather_pants` | 16,8 | 0,50 | **27,4** (al 2.º) |
| brazo | `armoured_rags` | 7,0 | 0,10 | **2,3** |

### 1.4 Hit location: `limb` de la técnica (y el KO de 75 s)

**No hay tirada de parte.** El carril X lo cerró: `MedicalSystem` recibe la parte
como argumento, no usa `rand()` y `LOCATIONAL_DAMAGE` no tiene pesos
(`docs/m1-formula-ghidra-3.md` §3). Lo que sí trae el dato es la **variante** de
la técnica: `limb 1` / `limb 2` (`COMBAT_TECHNIQUE`, registro de 20 bytes por
variante, +0x10), con **4 = sin parte concreta** como default del loader.

Exportado a `combat.json` y `combat_mods.json` como `limbs: [l1, l2]`:

| valor | parte | evidencia (nombres de las técnicas medidas) |
|---|---|---|
| 0 | `left_arm` | `ma shotei L` = 0, `ground attack L` = 0, puñetazos dobles 0 → |
| 1 | `right_arm` | `ground attack R` = 1, `ma Double punch/double strike` = 0 → 1 |
| 2 | `left_leg` | `ma kicklow` = 2, `ma jumpkick` = 2, `ma mega kick` = 2 → 3 |
| 3 | `right_leg` | `ma mega kick` = 2 → 3, `ma jump knee` = 3 → 1 |
| 4 | — (sin parte) | 33 de las 44 técnicas; default del loader |

**El mapeo es DERIVADO, no medido**: el resolutor `limb → HealthPartStatus` (la
virtual `+0x1F0` del golpeado) no se localizó. La lectura alternativa
(`0..3` = `body part type`: 0 torso, 1 pierna, 2 brazo, 3 cabeza) se descarta
porque mandaría **las patadas a los brazos** y `ma shotei L` (que dice L) al
torso. Está en `CombatData.LIMB_PARTS` con esa nota.

Uso en la arena:

```
parte = CombatData.part_for_limb(limb de la variante del golpe)   # 0..3
si es 4 o no hay dato → PART_CYCLE (rotación determinista, ya documentada)
```

El HUD dice de dónde salió: `IMPACTO brI [armoured_rags]  (limb 0)  -7.1` o
`IMPACTO pecho [chain_shirt]  (ciclo)  -16.0`. La rotación avanza siempre, así
que el fallback sigue siendo el mismo de antes.

**KO: 75 s.** El único tiempo de caída medido es el del **KO por sangre**
(`0x1406447D0`): arranca en **75 s** = `blunt damage 99` (100) × `damage
multiplier` (0,75) y se alarga con las heridas; `knockout time base` (30 s) no
tiene lector en `.text`. `Fighter.ko_duration()` devuelve 75 desde
`constants.json` (el tope ya viene escalado) y la arena lo muestra en la línea
de KO (`P2 KO  -  reinicio en 2 s (KO real 75 s)`); el reinicio de 2 s es de la
demo. **El sangrado ya está modelado** (§1.6): es el KO que decide la mayoría de
los duelos.

**Miembros deshabilitados, no penalizados.** Una parte con `HP < 0` (aquí, daño
acumulado ≥ capacidad) **no es usable** (`is_usable`): si es una pierna, el
luchador queda **derribado** (`is_collapsed()`, velocidad 0 por el bitmask
`collapse part` 0x10/0x20) y si es el brazo que empuña, su skill de ataque es 0.
Se retiró el 0,5 provisional de pierna: no era un multiplicador.

**Brazo inutilizado = no se ataca.** La arena comprueba `p1_can_attack()`
(`attack_skill_effective() > 0`) antes de arrancar una técnica: con el brazo del
arma destruido, `_new_attack()` no empieza y el HUD dice `brazo inutilizado`. Sin
esa puerta el ataque salía con skill 0 —daño de suelo de la curva y, peor, el
rival bloqueaba contra skill 0 (82–100 %)—, que es el artefacto que el carril AE
midió como «duelos eternos» (`docs/m2-balance.md` §5.2). En la arena de hoy no se
llega a ella porque P2 no ataca; en el simulador sí puede ocurrir.

### 1.3 Armadura por piezas (slots)

Kenshi equipa por slots y cada pieza cubre unas partes. `fighter.gd` tiene
`armor_by_slot` (`slot → pieza`), `equip_set(ids)` y `armor_for(part)`; `take_hit`
y `stun_for` usan la pieza **de esa parte**, y esa misma pieza se pasa a
`Damage.hit`.

**Set por defecto** (`Fighter.DEFAULT_ARMOR_SET`, 5 piezas reales de `armors.json`):

| slot | pieza | clase / material | cobertura (`coverage_groups`) | `cut into stun` | usa |
|---|---|---|---|---|---|
| `head` | `armoured_hood` | medium / plate | head 90 | 0,30 | cabeza |
| `body` | `armoured_rags` | medium / plate | chest 90 · stomach 20 · arms 80 | 0,10 | brazos |
| `legs` | `drifter_s_leather_pants` | light / leather | legs 90 | 0,50 | piernas |
| `feet` | `drifter_s_boots` | light / leather | legs 40 | 0,40 | — (pierde contra el pantalón) |
| `shirt` | `chain_shirt` | medium / chain (**slot 8**) | chest 100 · stomach 100 · arms 25 | 0,40 | pecho y estómago |

**Selección de pieza** (`armor_for(part)`):

```
grupo  = Damage.part_group(part)          # chest, stomach, arms, legs, head
mejor  = la pieza del set con MAS cobertura en ese grupo (estricta, > 0)
empate = gana el orden ARMOR_PRIORITY: body → shirt → head → legs → feet
ninguna cubre → {} (sin resistencia y sin cut into stun)
```

Consecuencias medidas que se ven en la demo:

- la **camisa** (`shirt`, slot 8) gana el pecho y el estómago por cobertura
  (100 > 90 / 20), y `Damage` le aplica su correctivo de slot **0,8 / 0,8 / 0,5**
  (por eso el pecho resiste 0,47 y no 0,58);
- el **cuerpo** sigue mandando en los brazos (80 > 25);
- las **botas** nunca ganan: cubren `legs` 40 y el pantalón 90. En Kenshi son
  capas; este modelo elige **una** pieza por parte (ver §5).

Números con el set puesto (katana a skill 50, `damage.gd` v3): cabeza 7,0 ·
pecho 16,0 · estómago 16,0 · brazos 7,0 · piernas 16,8 (−45 % a −77 % según la
zona). Sin armadura, 30. Por eso la vida provisional bajó de 500 a **150**: con
la tabla clase × material un golpe ya no hace 45, y 500 daba 30–70 golpes por
combate.

Esos números son con las piezas a **calidad 1,0** (id pelado). La arena equipa
las mismas piezas a calidad **70** y la katana con grada (§1.9), así que el daño
de la demo es algo mayor: el set y el arma se ven en el HUD con
`id@calidad` / `id@fabricante/modelo`.

### 1.5 1 vs N: la escuadra de P2 y los slots

P2 **no es un luchador suelto**: al arrancar la arena pide la composición al
árbitro de IA y monta una escuadra real.

```
squad        = AIDirector.squad_for("berserkers", "default", 2)   # determinista
tamaño       = min(squad.size, MAX_SQUAD = 6)      # tope de la arena (demo)
max_attackers= AIDirector.attack_slots(facción, raza, consts)
               # humanoides = 1 (base 1 + 0 extra de raza)
               # beak_thing = 3, leviathan = 4 (extra_attack_slots medido)
```

Con la semilla 2 la escuadra de `berserkers` son **4** miembros (`3 + líder`, de
`berserker`; plantilla `berserker_squad`). Cada miembro es un `Fighter` propio
(`P2-1`…`P2-4`) con el mismo preset `STATS` y el set de armadura por defecto.

Colocación y turnos (IA mínima, carril AV):

- al arrancar, el **objetivo** está delante (`x = 0.9`) y los demás detrás, como
  antes; a partir de ahí **la IA los mueve**: el objetivo se acerca en línea
  recta hasta el alcance de su arma (katana 1,05 m; se para a 0,8 × alcance) y
  los que no tienen hueco de slot se acercan al **anillo de espera** (2,2 m
  delante de P1) y se quedan ahí. Ya no hay teletransporte al pulsar `ESP`.
- **solo el objetivo recibe los golpes de P1** (el resto de la escuadra sigue
  intacta hasta que le toca) y **solo los `max_attackers` con hueco atacan**;
  con humanoides (1 slot) pega uno, cae y entra el siguiente.
- el objetivo ataca a P1 con su `AttackTimeline`, **su propio `AnimationPlayer`**
  y el clip que elige `ClipSelector`; el daño va por la misma vía que el de P1
  (`Damage.hit()` + `Fighter.take_hit()`, parte por `limb` o `PART_CYCLE`).
- el objetivo **bloquea** si P1 está en windup/swing y la tirada de
  `block_chance` sale (~32 % con los presets de la demo); el bloqueo se cobra
  como siempre: clash al 25 % del daño. `B` sigue forzando el bloqueo de P2.
- **retirada**: con vida ≤ 30 % o sangre ≤ 35 % el miembro se aleja hasta
  alcance + 1,2 m y deja de atacar (vuelve al pasar de 45 % / 50 %). Umbral
  **provisional**.
- al caer el objetivo (`KO` o `MUERTO`) **entra el siguiente** y su IA empieza
  de cero (sin heredar cooldown); la técnica en curso se corta.
- cuando **no queda nadie en pie**, la ronda termina
  (`escuadra P2 KO (0/4 en pie, KO real 75 s)`) y a los 2 s `reset` levanta a
  todos, vuelve al `#1`, recoloca la formación y limpia cooldowns.

Con `attack_slots = 1` (humanoides) el 1 contra N es una **cola**: pega uno, cae y
entra el siguiente. Con una raza de más slots (`arena.p2_race = "beak_thing"`) se
ponen 3 a atacar a la vez, que es lo que el dato mide; la suite lo comprueba.

Ejemplo (suite `test_enemy_ai.gd`, escuadra real `berserkers/default`, humana):

```
0,0 s   P2-1 a 1,80 m  -> approach
0,6 s   P2-1 a 0,84 m  -> attack [Cut left]      P1 bloquea 70 % (25 % del daño)
1,6 s   P2-1 en cooldown (playback + 0,20 s)     -> idle "recuperando"
4,0 s   3 ataques de la escuadra, P1 150 -> 143,2 vida, nadie KO
```

Límites (documentados, no bugs):

- **no hay pathfinding**: se mueve en línea recta, sin obstáculos ni navmesh.
- **no hay IK** ni paso animado: el clip solo mueve el torso/brazo; las piernas
  no acompañan el desplazamiento.
- todos los miembros comparten `STATS` (`P2_PRESET`): la escuadra da ids de rol
  (`berserker`), no plantillas de stats; falta el mapa rol → `STATS`.
- el daño de la demo es bajo (los miembros usan `P2_PRESET` = `retired_soldier`,
  katana 10, y P1 bloquea el 70 % con `ninja_40`): la escuadra hace ~2 puntos por
  ataque. Es el dato de los presets, no un bug.
- `MAX_SQUAD = 6` recorta la escuadra de la demo si el árbitro da más (el tope
  medido del motor es 10 por escuadra).
- `squad_for` avisa `rol_sin_plantillas` en facciones sin rol `default`
  (p. ej. `shek_kingdom` cae a `default_resident`); la arena usa `berserkers`,
  que sí lo tiene.
- el interruptor `arena.enemy_ai_enabled = false` apaga la IA entera (pruebas
  que miden otras cajas); con él apagado vuelve el comportamiento antiguo: P2
  quieto y solo el objetivo recibe.

### 1.6 Sangre: el KO medido (y el que decide)

Kenshi no muere por una barra: se desangra. El carril X cerró la fórmula
(`docs/m1-formula-ghidra-3.md` §6) y ahora está en `fighter.gd`:

```
blood        = RACE.max blood                  (humano 150, hive 50, shek 150, esqueleto 100)
bleed_rate   = Σ(0.002 · |daño| de partes DESTRUIDAS)
               · BLOOD_LOSS_SCALE · 1.2 · race.bleed_rate · arma.bleed_mult
blood       -= bleed_rate · dt                  (cada tick)
blood       += blood recovery rate (0.3) · dt    si NO hay ninguna herida abierta
golpe       → blood -= immediate blood loss (0.2 por cada 15 de corte) × bleed_mult
blood <= -25 → KO por sangre: blood_ko_timer = 75 s + Σ heridas (no toca la vida)
```

Lo que es dato:

| Pieza | Origen |
|---|---|
| umbral **−25** | literal de `0x140646140` |
| **75 s** de KO | `blunt damage 99` × `damage multiplier` (`0x1406447D0`) |
| `0.002 · |daño|` por parte destruida | `0x140644B00` (solo sangran las destruidas) |
| × **1.2** | literal de `0x140646140` |
| `race.bleed_rate` | `race_stats.json` (humano 1.0, shek 0.9, esqueleto 0.1) |
| `blood recovery rate` 0.3 · `immediate blood loss` 0.2 | `type_27` (no están en `constants.json`; van en `fighter.gd` con su campo) |
| `bleed mult` del arma | `weapons.json` (katana **1.2**, maza 0.3, puños 0.05) |
| heridas que alargan el KO | forma de `0x1406447D0`: exceso de daño sobre la capacidad × `KO mult` × 25 |

Lo **PROVISIONAL** es un solo número, `BLOOD_LOSS_SCALE = 50`: es el `k1·k2·bleed
rate` de `0x140646140`, que no se pudo leer (los estáticos están a cero en el
fichero). Está calibrado a un objetivo explícito: un miembro destruido pesa
~0,04 y debe sacar a un humano de 150 a −25 en ~70 s, o sea **unos 2,4 puntos de
sangre por segundo**. Con dos miembros destruidos, ~35 s.

Consecuencias en juego:

- **la sangre es el reloj principal**: en el simulador (200 duelos) el **56 %**
  de los KO son por sangre, el 40 % por parte mortal y el 4 % por vida; la vida
  se queda en ~37/150 de media (`docs/m2-balance.md` §10).
- el arma importa: la katana (1.2) desangra **cuatro veces** más rápido que una
  maza (0.3) con la misma herida.
- al despertar (temporizador agotado) la sangre se estabiliza justo por encima
  del umbral; si la herida sigue abierta, vuelve a caer (el motor re-arma con
  `rand(0.25,2)·lerp(t,60,10)`; aquí el KO dura el temporizador).

La vida, la parte mortal y la sangre pueden tumbar; el KO por stun está apagado
(§1.2). El HUD del objetivo muestra `sangre 138/150  -2.4/s` y, al caer,
`DESANGRADO`.
### 1.7 Botín al caer (KO o muerte)

Cuando el objetivo cae, `_target_down()` tira su botín **una vez** con
`Economy.loot_for(tier, seed)` (pools y niveles medidos; ver
`docs/m2-economia.md` §5.1). No hay tirada por golpe: un golpe que no tumba no
suelta nada, y un rival que ya cayó no vuelve a tirar (`unit.looted`).

```
tier  = LOOT_TIER_BY_ROLE[rol]        # hipótesis de demo, no campo del FCS
seed  = 202 + índice·17 + ronda·101   # determinista: miembro + ronda
drops = Economy.loot_for(tier, seed)  # 1..3 tipos, qty 1..3 cada uno
```

| rol de escuadra | nivel | semilla (miembro 0) |
|---|---|---|
| `default` / `residents` / `bar` | `low` (1..250) | ronda 0 → 202, ronda 1 → 303 |
| `roaming` | `mid` (251..1000) | idem |
| `special` | `high` (1001+) | idem |
| desconocido / vacío | `low` (fallback marcado) | idem |

La escuadra de la demo (`berserkers`/`default`, §1.5) cae en **`low`**: con la
semilla 202 su primer miembro suelta, por ejemplo,
`mercenary_leather_armour×2` (200 de valor). Cada miembro usa su índice, así
que la escuadra de 4 da 4 tiradas con semillas distintas.

El HUD lo resume en la línea `botin (tier): id×n (miembro) · …` y la línea de la
caída añade `botin: id×n` y `recogido: id×n`. **Hay inventario** (carril AQ,
§1.10): al caer se recoge automáticamente en el de P1 y `G` recoge lo pendiente;
el valor se calcula y se pinta (`value` = Σ valor×qty, `price` = Σ precio×qty),
pero **no hay caja** para venderlo (`vendor money` no está en el volcado,
`docs/m2-economia.md` §8). `reset` vacía `loot_log` y avanza `loot_round`, de
modo que la ronda siguiente no repite el botín; el inventario de P1 **persiste**.
El botín no cambia vida, skills ni equipo hasta que se equipa algo a propósito
con `equip_from_inventory` (§1.10).

### 1.8 Tratamientos: venda y botiquín (carril AM)

El sangrado es el reloj que decide la mayoría de los duelos (§1.6); sin poder
pararlo, toda derrota es una cuenta atrás. `Fighter.apply_treatment(item_id,
part)` aplica un **item real** de `economy.json` y devuelve lo que hizo (o
`ok=false` con `error`). La arena lo dispara con **`H`**.

| item id | `function` | `charges` | valor | uso en el modelo |
|---|---|---|---|---|
| `basic_first_aid_kit` | 1 (botiquín) | 150 | 200 | **venda**: corta el sangrado |
| `standard_first_aid_kit` | 1 (botiquín) | 400 | 500 | **botiquín**: cura una parte |
| `advanced_first_aid_kit` | 1 (botiquín) | 1.000 | 1.000 | botiquín (más cargos) |
| `splint_kit` / `advanced_splint_kit` | 2 (entablillado) | 100 | 600 / 1.500 | **no modelado** (no hay fractura) |

**No existe un item «venda» en el FCS**: solo botiquines (`item function 1`) y
entablillados (`2`). El modelo usa el botiquín **básico** como venda y el
estándar como botiquín; es una decisión de demo, marcada abajo.

Qué hace cada uno:

```
VENDA (botiquín básico)
  wound_bleed_mult = 0 ; bleed_rate = 0        # cierra TODAS las heridas abiertas
  la sangre NO sube en el acto: `tick()` la recupera a
  `blood recovery rate` (0.3/s, medido) mientras no haya herida abierta

BOTIQUÍN (estándar / avanzado)
  cura    = part_max × `heal rate mult` (0.25, medido)   # un "pase"
  gasto   = lerp(`medkit drain 1` 20 → `medkit drain 99` 0.5, medic 1..99)
  part_damage -= cura ; hp = max_hp − Σ part_damage       # la suma manda
  una parte destruida NO amputada vuelve a ser usable (`is_usable`)
```

Los dos números salen de `type_27` (`GLOBAL CONSTANTS`): `float.heal rate mult`
**0.25**, `float.medkit drain 1` **20.0**, `float.medkit drain 99` **0.5**; los
cargos y el valor son del `ITEM` (`float.charges`, `long.value`). `constants.json`
v4 todavía no los exporta, así que `fighter.gd` los lleva con su campo de origen
y los lee de `constants` si algún día llegan (`healing.*`).

**El inventario no lo cobra** (desde §1.10 hay inventario, pero el tratamiento
sigue leyendo el catálogo): el `charges` del catálogo no se descuenta ni se muta;
el resultado informa de `charges` (lo que costaría) y `charges_available` (lo
que trae el item). Con `medic` 10 (las plantillas de la demo) un pase cuesta
**18.2** cargos, así que un básico da ~8 vendas y un avanzado ~55 pases.

Lo que **no** hace, a propósito:

| estado | resultado |
|---|---|
| muerto (bandera `death`) | `ok=false`, «muerto: el tratamiento no revive» |
| KO por sangre (`blood ≤ −25`) | `ok=false`; el temporizador de 75 s sigue (no se despierta) |
| KO por vida (`hp = 0`) | `ok=false`, «KO por vida: el tratamiento no revive» |
| item desconocido | `ok=false`, «item desconocido: …» |
| entablillado (`function 2`) | `ok=false`, «entablillado no modelado: …» |
| item que no cura (comida, planos…) | `ok=false`, «no es un item de tratamiento: …» |
| parte desconocida | `ok=false`, «parte desconocida: …» |
| parte amputada (`severance`) | `ok=false`, no se reimplanta |
| parte sin daño | `ok=false`, «sin daño en la parte: …» |

API y resultado:

| campo | qué |
|---|---|
| `apply_treatment(id)` | si el item es botiquín, cura la **parte más dañada** (`worst_damaged_part()`) |
| `apply_treatment(id, "chest")` | cura esa parte |
| `kind` | `venda` o `botiquin` |
| `healed`, `part_before/after` | puntos curados y daño de la parte antes/después |
| `usable_before/after` | si la parte pasa de no usable a usable |
| `bleed_before/after` | sangrado antes/después (la venda lo deja a 0) |
| `hp_before/after`, `blood_before/after` | vida y sangre |
| `charges`, `charges_available` | gasto calculado y cargos del item (no se descuentan) |

En la arena, **`H`** elige por prioridad:

```
si P1 sangra (bleed_rate > 0)      -> venda  (basic_first_aid_kit)
si no, parte más dañada tratable   -> botiquín (standard_first_aid_kit)
si no hay nada                     -> "nada que tratar" (no gasta)
P1 KO/muerto                       -> "P1 fuera de combate"
```

y el HUD lo cuenta en la línea de estado, que es la misma que usa el combate:

```
VENDA basic_first_aid_kit  -  sangrado detenido (sangre 121/150, -18 cargos)
BOTIQUIN standard_first_aid_kit en pecho  -  +9.4 vida (P1 149/150, sangre 150/150, -18 cargos)
BOTIQUIN … (parte usable de nuevo)          <- si la parte estaba destruida sin amputar
nada que tratar  -  P1 sin heridas abiertas ni partes danadas
P1 fuera de combate  -  no se puede tratar
```

`try_treatment()` **no toca `tl`**: tratar no ataca, no interrumpe la técnica en
curso y no consume la ventana del amago.

**Provisional / límites (ver §4):** que un pase sea instantáneo y cure el 25 %
de la capacidad; que la venda use el mismo `medkit drain` (no hay campo de
venda); el reparto básico→venda; que una venda cierre todas las heridas; y que
no haya skill/tiempo: el motor cura por tiempo con `medic speed mult` y vende
miembro a miembro.

### 1.9 Equipo instanciado: arma por grada y armadura por calidad (carril AO)

`Equipment` (`game/scripts/equipment.gd`) ya sabía construir instancias — arma
tipo × fabricante × modelo (`docs/m1-instancias.md`) y pieza de armadura con
calidad 0–100 (`docs/m1-armor-grades.md`) — pero `Fighter` seguía equipando los
registros del catálogo. Ya está cableado, y **`damage.gd` no cambió**: recibe
exactamente las mismas claves.

**Armadura con calidad.** `equip_set()` acepta estas tres formas:

```gdscript
f.equip_set({"head": {"id": "armoured_hood", "quality": 70},
             "body": {"id": "armoured_rags"}})          # id pelado = base
f.equip_set([{"id": "chain_shirt", "quality": 40}, "drifter_s_boots"])
f.equip_set(["armoured_hood@70"])                        # id guardado
```

- `{id, quality}` → `Equipment.armor_instance(id, calidad)`: copia en profundidad
  del registro con `quality` = calidad/100, `level` y `instance_id = "id@nivel"`;
  el `level_bonus` se conserva (es de la plantilla). `Damage.quality_t` da
  `clamp(0,01·level_bonus + nivel/100, 0, 1)`; fuera de 0–100 se recorta.
- **id pelado** → registro del catálogo (sin `level`, calidad por defecto 1,0 =
  grado 100): el camino antiguo no cambia.
- `armor_for(part)` sigue eligiendo por cobertura (`armor_slot_for`) y devuelve
  **esa** pieza, ya instanciada; `take_hit`, `stun_for`, `armor_id_for` y
  `Damage.hit` la consumen sin tocar nada más.
- HUD: `armor_set_text()` y `armor_id_for(part)` muestran `id@calidad`
  (`chain_shirt@70`); con ids pelados, el id a secas.

**Arma por grada.**

```gdscript
f.equip_weapon_instance("katana@ancient/refitted_blade")      # id guardado
f.equip_weapon_instance(Equipment.instance("katana", "ancient", "refitted_blade"))
f.equip_weapon_grade("katana", "ancient", "refitted_blade")   # atajo
f.equip("katana@ancient/refitted_blade", "")                  # equip() lo detecta
```

`weapon` queda con las claves de un arma del catálogo (`damage.cut/blunt/pierce`,
`weight_kg`, `strength_required`) más `grade`/`instance_id` para el HUD, y
`weapon_id` guarda el **id de instancia** (lo que hay que persistir).
`Damage.cut_damage`, `Damage.strength_required` y `Damage.hit` la usan tal cual;
`bleed_mult`, `category` y `reach` vienen intactos del tipo. HUD: `weapon_text()`
= `id@fabricante/modelo` + `Equipment.display_name()`
(`katana@ancient/refitted_blade  Katana (Ancient, Refitted Blade, nivel 25)`).

**Equipo de la demo (determinista).** En `arena_model.gd` (`_equip_demo`):
katana `katana@ancient/refitted_blade` (nivel 25: corte ×0,9, peso ×0,7 → 1,4 kg
y 2,8 de fuerza) y las 5 piezas de `DEFAULT_ARMOR_SET` a calidad **70**. P1 y
cada miembro de la escuadra llevan lo mismo. Es una **elección de demo** (el
juego real sortea la calidad al fabricar/comprar, §4); las teclas no cambian.
El HUD añade una línea `P1: <arma>` y el set de P2 sale con `@70`.

**Números** (katana a skill 50, sin bloqueo, contra `armoured_rags` en el brazo):

| equipo | corte bruto | resistencia | daño |
|---|---|---|---|
| katana base, `armoured_rags` grado 100 | 30,0 | 0,765 | **7,05** |
| katana base, `armoured_rags` grado 0 | 30,0 | 0,090 | **27,30** |
| katana Ancient/Refitted Blade, grado 70 | 28,5 | 0,5625 | **12,47** |

La resistencia de grado 70 sale de la fórmula medida: `0,9 · lerp(0,10; 0,85;
0,70) = 0,5625` (plate medium sin bonus). Cambiar la grada del arma y la calidad
de la pieza mueve el golpe en las dos direcciones, que es lo que vigila la suite
24.

### 1.10 Inventario mínimo y recogida del botín (carril AQ)

`Fighter` lleva un **inventario mínimo** (`id -> cantidad`) con los ids **reales**
de `economy.json`, `weapons.json` y `armors.json`. No es una caja de tendero ni
un sistema de peso: es lo justo para que el botín de la arena (§1.7) se pueda
recoger y equipar, y para guardar/cargar una partida.

**API (`game/scripts/fighter.gd`).**

```gdscript
f.pick_up({"id": "steel_bars", "qty": 2})            # forma propia
f.pick_up({"item_id": "steel_bars", "qty": 2})       # forma de Economy.loot_for
f.pick_up({"id": "bread"})                           # qty por defecto 1
f.pick_up([{"id": "bread", "qty": 2}, {"id": "water", "qty": 4}])   # lista

f.inventory_count("steel_bars")      # 2
f.inventory_text()                   # "bread×2 · steel_bars×2"  ("-" si vacío)
f.inventory_weight()                 # Σ qty × weight_kg de la tabla (kg)
f.equip_from_inventory("wakizashi")  # true: gasta 1 y la pone en la mano
f.equip_from_inventory("armoured_hood@40")   # pieza con calidad 40 en su slot

var state := f.serialize()           # {version, label, weapon_id, armor_id,
                                     #  armor_set: {slot: "id@calidad"}, inventory}
f.load_state(state)                  # true si todo cargó (arma, set e inventario)
```

- **`pick_up` no revienta**: devuelve `{ok, added, rejected, count, items}`. Un
  id vacío o que no está en ninguna tabla, `qty` 0 / negativa / no entera y lo que
  no sea `Dictionary`/`Array` se **rechaza sin sumar** y va en `rejected` con su
  `reason`. Los ids de instancia se validan contra `weapon_grades.json`
  (`katana@ancient/refitted_blade`) o con nivel numérico (`armoured_hood@70`).
- **`equip_from_inventory` cambia, no pierde**: gasta la unidad equipada y lo que
  llevaba antes vuelve al inventario (el arma por su `weapon_id`, la pieza por su
  `id@calidad`). Un id que no es arma ni armadura devuelve `false` y **no se
  consume**. Un id pelado de armadura entra como registro del catálogo (calidad
  por defecto 1,0 = grado 100, §1.9); con `id@nivel` conserva la calidad.
- **`serialize`/`load_state`** guardan **equipo e inventario**, no el combate
  (vida, sangre, stun y heridas son del estado de partida). `armor_id` es el
  atajo del slot `body` que ya usaba el HUD; el set completo va en `armor_set`.
  `load_state` devuelve `false` si algún id no existe, **sigue cargando el resto**
  y no toca la vida. Un estado viejo sin `armor_set` usa `armor_id`; sin
  `inventory`, queda vacío. El inventario de un guardado acepta ids que hoy no
  estén en el catálogo (es estado del jugador); `pick_up` (botín **nuevo**) no.
- El inventario es **pasivo**: no cambia `hp`, `tick()` ni `take_hit()`, y
  `reset()` **no lo vacía** (es del personaje, no de la ronda).

**Arena: recogida del botín de AK.** Al caer un rival, `_target_down()` tira el
botín (§1.7) y **lo recoge automáticamente** en el inventario de P1
(`auto_pickup = true`; `pick_up_loot()` → `Fighter.pick_up`). La tecla `G`
(`pick_up`) vuelve a intentarlo: es **idempotente**, lo ya recogido no se suma
dos veces, así que sirve para recoger lo que quedara pendiente si se apaga la
recogida automática. Cada entrada de `loot_log` se marca `picked` y el estado de
la caída añade `recogido: mercenary_leather_armour×2`.

```
P1 inv: mercenary_leather_armour×2  (10.0 kg)          ← línea nueva del HUD
al caer: … botin: mercenary_leather_armour×2  recogido: mercenary_leather_armour×2
al pulsar G sin nada pendiente: "recoger: no hay botin pendiente  -  inv: …"
```

El **inventario persiste entre rondas**: `reset` vacía `loot_log` (el libro de la
ronda) y avanza `loot_round`, pero no toca lo recogido. El botín real de la demo
(`low`, semilla 202) trae `mercenary_leather_armour×2` (10 kg) y, en otras
rondas, piezas como `karuta_zukin`, que se pueden equipar con
`equip_from_inventory`.

**Límites (a propósito, y marcados).**

- **Sin peso máximo ni penalización de carga**: Kenshi tiene `encumbrance` y
  velocidad por peso; esos campos no están exportados. El peso se **calcula y se
  muestra** (`inventory_weight`, kg del catálogo), no limita nada.
- **Sin caja de tendero ni monedas**: `vendor money` no está en el volcado
  (`docs/m2-economia.md` §8). No hay comprar/vender; el precio se sigue
  calculando con `Economy.price`.
- **Sin contenedores, suelo ni soltar**: el botín pasa del libro de la ronda al
  inventario en un paso; no hay objetos del mundo, ni `drop`, ni capacidad.
- **Sin calidad ni grada en el botín**: `Economy.loot_for` da ids pelados, así
  que una armadura recogida se equipa como catálogo (grado 100). El sorteo de
  calidad/grada al fabricar o saquear sigue sin localizarse (§4).
- **Los tratamientos NO gastan inventario**: `apply_treatment` sigue leyendo
  `charges` del catálogo y **no descuenta**; tener el botiquín en el inventario
  no cambia el resultado (`docs/m2-economia.md` §5.2).
- **Una UI no existe**: equipar es API (`equip_from_inventory`); en la arena no
  hay tecla de equipar ni pantalla de inventario.

### 1.11 Saludo del objetivo: `T` (carriles AW + BH)

La tecla `T` pide un saludo del rival actual al grafo de diálogo medido
(`game/scripts/dialogue.gd`, `docs/m3-dialogo.md`) y le pone la FRASE propia del
pack colombiano (`game/scripts/text_pack.gd`, `docs/m3-texto.md`). Es **solo
lectura**: no corta `tl`, no mueve a nadie, no tira dados de combate, no toca la
vida ni el botín y no interrumpe la técnica en curso.

```
P2-1 [berserkers]: «Si vuelves con el casco de otra barra, vuelves sin casco.»  [linea 95674 · 1 cajas · 0 condiciones] -> opciones: 95675
```

- `P2-1` = `Fighter.label` del objetivo; `[berserkers]` = `P2_FACTION` (la
  escuadra de la demo). Se pinta **una línea más** al final del HUD; la línea de
  estado del combate (`status`) no se pisa a propósito. El HUD envuelve el texto
  (la frase puede llegar a 190 caracteres).
- Entre comillas, la **frase real** del pack: `NpcTalk.greeting().speech`. Sale de
  `game/data/world_text.json` (504 líneas propias), elegida de forma
  determinista por facción + contexto + semilla; los cuatro huecos (`{player}`,
  `{town}`, `{faction}`, `{item}`) se rellenan y el HUD nunca pinta llaves.
- `linea N` = `strid` corto de la **línea de entrada** del `DIALOGUE` elegido por
  `Dialogue.pick`, al lado de la frase; tras el punto, **cajas de texto** y
  **condiciones** de esa línea (metadatos; la frase de Kenshi no existe en el
  repo).
- `opciones:` = ids cortos de las salidas (`Dialogue.choices`), en el orden del
  FCS. Sin salidas: `opciones: -`. **No** se pueden pulsar todavía: se listan.
- Contexto de la frase: `NpcTalk.text_context` → `opts.text_context`, luego
  `trade`/`rumor`/`surrender`/`taunt`, y si no `relacion < 0` = `threat`, resto
  = `greeting`. La arena va con relación `-1`, así que saluda con una amenaza.
- Facción de la voz: la del TEMA. `talk_faction = "berserkers"` es la facción
  MEDIDA del grafo y no tiene puente declarado a una facción del tema; la demo
  pone voz con `talk_text_faction = "arco_quemado"` (La Banda del Sur, decisión
  de demo). Con `talk_text_faction = ""` solo se usa el puente
  `FactionProfile.MEASURED_FACTION`. Sin facción del tema no hay frase: el HUD
  cae al formato de ids y no inventa comillas.
- La elección es **determinista** por miembro: semilla `TALK_SEED` + índice del
  objetivo + ronda (`loot_round`), así que el mismo rival de la misma ronda
  saluda igual y al avanzar la ronda cambia. El saludo se **borra** cuando cae el
  objetivo (entra otro) y al hacer `reset`.
- `talk_faction` / `talk_relation` / `talk_seed` son variables de instancia: los
  tests las cambian sin tocar el combate. La relación se deja en `-1` (hostil:
  admite también los `for_enemies`) porque **no hay facción de P1 modelada**; con
  `talk_player_faction` puesta la relación se derivaría de `factions.json`
  (`Faction.relation`), y el saludo lo diría en `relation_source`.
- Sin **estado de mundo** (`WORLD_EVENT_STATE` tiene 0 registros en el juego
  base), `available` **avisa y deja pasar**: el HUD no finge que las condiciones
  se cumplen.

Qué falta para que esto sea un diálogo jugable: **estado de mundo** (las
condiciones avisan y dejan pasar), **UI de opciones** (elegir respuesta, avanzar
por el grafo y aplicar efectos) y **conversaciones de varias líneas** (el pack
son brotes de una). El texto propio **ya existe y está cableado** (§1.11,
`docs/m3-texto.md` §9). Ver `docs/m3-dialogo.md` §8 y §10.

## 2. Cómo se juega

```bat
re game -Play -Model
```

| Tecla | Acción |
|---|---|
| `1`…`9` / click | **fijar objetivo** (el rival en pie de ese índice / el más cercano al puntero) |
| `TAB` | siguiente objetivo |
| `ESP` | **atacar** al objetivo: da la orden de enganchar y, a partir de ahí, P1 pelea solo |
| `F` | **mantener posición** (no avanza; ataca en alcance y bloquea) |
| `R` | **retirarse** hasta 3 m (deja de atacar; `ESP` vuelve) |
| `M` | **modo manual** de depuración (`ESP` ataca, `C` amaga, `B` fuerza el bloqueo de P2). Apagado por defecto |
| `H` | **tratar a P1**: venda si sangra, botiquín en la parte más dañada (§1.8) |
| `G` | **recoger** el botín pendiente del suelo (§1.10); al caer ya se recoge solo |
| `T` | **saludar** al objetivo: pinta la frase propia del pack, el id del nodo y las opciones (§1.11). No interrumpe el combate |
| `ESC` | salir |

> El combate es **semiautomático** (carril BR): el jugador da órdenes y P1 se
> acerca, elige técnica por pesos, bloquea por su skill, amaga por su cuenta y
> encadena golpes. El modelo completo —órdenes, cadencia medida, paso
> procedural, qué es diseño y qué falta— está en **`docs/m2-control.md`**.

HUD (once líneas; la primera es el control de P1, la última el saludo de `T`,
solo cuando se pide):

```
P1 control: AUTO · orden ATACAR · objetivo P2-2 · distancia 0.84 m · accion: golpea Cut left [lateral] · cadencia 1.05 s
P1 150/150     P2 3/4  slots 1  STUN 0.6s
P2 objetivo: P2-2  sangre 138/150  -2.4/s
P2: cab 18 · pecho 38 · est 27 · brI 15 · brD 15 · piI 19 · piD 19
esc: P2-1 KO · > P2-2 150/150 · P2-3 150/150 · P2-4 150/150
P2 arm: armoured_hood@70 · armoured_rags@70 · drifter_s_leather_pants@70 · drifter_s_boots@70 · chain_shirt@70
P1: katana@ancient/refitted_blade  Katana (Ancient, Refitted Blade, nivel 25)
P1 inv: mercenary_leather_armour×2  (10.0 kg)
botin (low): mercenary_leather_armour×2 (P2-1) · meat×1 (P2-2)
Cut left [lateral] | IMPACTO pecho [chain_shirt@70]  (ciclo)  -16.0  (P2 134/150, sangre 138/150)  t=0.688s
ma Double punch high | IMPACTO brI [armoured_rags@70]  (limb 0)  -7.1  (P2 127/150, sangre 134/150)  t=0.762s
P2-1 [berserkers]: «Si vuelves con el casco de otra barra, vuelves sin casco.»  [linea 95674 · 1 cajas · 0 condiciones] -> opciones: 95675   ← tras pulsar T (§1.11)
```

- Línea 1: **control de P1** (carril BR): modo `AUTO`/`MANUAL`, orden
  (`ATACAR`/`MANTENER`/`RETIRAR`), objetivo, distancia, **qué está haciendo P1**
  (técnica, amago, bloqueo, paso) y cadencia media. Ver `docs/m2-control.md`.
- Línea 2: vida de P1, **`P2 vivos/total`**, **`slots N`** (cuántos atacan a la
  vez) y el estado de aturdimiento (`STUN 0.6s` o `stun 12/30`).
- Línea 3: el rival al que se está pegando (cambia con la rotación, §1.5) y su
  **sangre**: `-2.4/s` mientras sangra, `DESANGRADO 76s` si ha caído por sangre.
- Línea 4: vida por zona de ese rival (`·sev` marca una parte amputada).
- Línea 5: **lista corta de la escuadra** (`>` = objetivo; los caídos se marcan
  `KO`/`MUERTO`).
- Línea 6: el **set de armadura** del rival con su calidad (`id@calidad`, §1.9).
- Línea 7: **arma de P1** con su grada (`id@fabricante/modelo`, §1.9).
- Línea 8: **inventario de P1** con el peso del catálogo (`P1 inv: id×n … (kg)`,
  `P1 inv: -` al empezar; §1.10).
- Línea 9: **botín de la ronda** (`botin: -` al empezar, §1.6).
- Línea 10: técnica (y clip `[sagital]`/`[lateral]`), fase
  (`windup`/`swing`/`recovery`/`clashed`/`feint`/`stagger`), **parte golpeada**,
  **pieza que la cubre** (`[armoured_hood@70]`) y **de dónde sale la parte**
  (`(limb 0)` = la manda la técnica, `(ciclo)` = fallback), daño aplicado, vida y
  sangre resultantes y la tirada de bloqueo (`bloqueo rival 33%`). Cuando cae el
  último: `P2-2 DESANGRADO cae  -  escuadra P2 KO (0/4 en pie, KO real 75 s)` y
  reinicio; si cae P1: `P1 KO  -  reinicio en 2 s (KO real 75 s)`.
- Esa misma línea 10 es la de los **tratamientos de `H`** (§1.8) y la de la
  **recogida de `G`** (`RECOGIDO …` / `recoger: no hay botin pendiente`, §1.10):
  `VENDA … sangrado detenido` o `BOTIQUIN … +X vida`, con los cargos calculados.
- Línea 11 (opcional): el **saludo de `T`** (§1.11), con la **frase real** del
  pack entre comillas, el id corto del nodo, cajas, condiciones y opciones. Solo
  aparece después de pulsar `T`; el combate no se entera y el texto se envuelve
  si no cabe.

**Qué parte se golpea**: manda el `limb` de la variante de la técnica (§1.4,
medido); con `limb = 4` (33 de las 44) cae al `PART_CYCLE = [chest, head,
right_arm, stomach, left_leg, left_arm, right_leg]`, rotando un paso por golpe
cobrado. El ciclo es determinista **a propósito**: el motor tampoco tira dados y
el resolutor real no está localizado. Así se ven todas las zonas.

Amago en el HUD:

```
Cut left | AMAGO t=0.120s  (compromiso 0.344s, sin impacto ni dano)
Cut left | sin amago: comprometido en 0.344s (t=0.360s)      ← C llego tarde
amago recuperado  -  el controlador vuelve a enganchar        ← al acabar la recuperacion
P1 ATURDIDO 1.0s  -  tecnica interrumpida                     ← si el atacante queda STUN
```

En **AUTO** el amago lo suelta el controlador con la probabilidad de la facción
(§`docs/m2-control.md`), siempre dentro de `[0, hesitate_s)`; `C` sigue
funcionando como orden puntual en AUTO y como amago a mano en manual. El amago
suelta la pose a `idle` en el acto (no hay clip de amago propio, ver §5) y
bloquea el ataque siguiente durante `FEINT_RECOVERY` (0,25 s **provisional**).
Un P1 aturdido tampoco puede atacar.

Luchadores de la demo (skills de plantillas `STATS` **medidas**, no inventadas):

| | plantilla | katana | defence | toughness | bloqueo resultante |
|---|---|---|---|---|---|
| P1 (ataca) | `ninja_40` | 50 | 10 | 35 | — |
| P2 (defiende) | `retired_soldier` | 10 | 25 | 25 | 70 + (25 − 50)/10 × 15 = **32,5 %** |

Con la vida provisional de **150** (pecho 37,5 · cabeza 18): katana a skill 50
contra el set por defecto → **7,0–16,8 de corte** por golpe según la pieza
(§1.3), **3,5–8,4** si bloquea; sin armadura, 30. Cada parte aguanta 2–4 golpes y
el total ~12. El pecho acumula 20,9 de stun por golpe (tambaleo al 2.º), la
cabeza 13,7 (al 3.º) y la pierna 27,4 (al 2.º).

## 3. Invariantes del test

`game/scripts/test_fighter.gd` (daño, bloqueo, vida, KO),
`game/scripts/test_feint.gd` (amago) y `game/scripts/test_body_parts.gd` (zonas
y stun), dentro de `re game -Test` (suites 7ª, 8ª y 9ª; la de zonas creció con
el `limb` y el KO de 75 s):

| Invariante | Qué comprueba |
|---|---|
| vida = `Damage.hit().total` | sin bloqueo, `before − after` es **exactamente** el total del modelo |
| golpe vacío | `take_hit({})` no cambia la vida |
| vida nunca negativa | un golpe de 1000 deja `hp = 0`; `applied` no supera la vida que había |
| bloqueo perfecto (×0.0) | la vida **no** baja |
| bloqueo provisional (×0.25) | baja **menos** que sin bloquear, pero **más** que 0 |
| `scale_damage` no muta | el dict de `Damage.hit()` original conserva su `total` y su `model_status` |
| KO a 0 | `is_ko()` a 0, `reset()` devuelve la vida y limpia último golpe y tirada |
| `block_roll` en 0..100 | 0 % nunca bloquea (200 tiradas), 100 % siempre; delegación exacta a `Damage.block_chance` (70 / 82 / 55) |
| frecuencia | 4.000 tiradas con semilla fija dan ~70 % (±0,05) |
| reproducibilidad | misma semilla = misma secuencia de bloqueos |
| datos, no constantes | skills (katana 50, defence 10) y equipo salen del JSON por `id` |

Amago (`test_feint.gd`):

| Invariante | Qué comprueba |
|---|---|
| ventana = dato | en las 44 técnicas `feint_window().y == phases.hesitate_s` y empieza en 0 |
| `cancel_after_s` ≠ amago | en las 44, `cancel_after_s > hesitate_s` (por eso `CANCELLED` es otro estado) |
| ventana jugable | 26 de 44 técnicas tienen ≥ 0,10 s de ventana (el resto son más cortas: es el dato) |
| amago no pega | dentro de la ventana: 0 `impact`, 0 `clash`, `finished` una vez, fase `"feint"` |
| reloj congelado | tras amagar, 2,5 s de `advance()` no mueven `t` ni disparan impacto |
| comprometido | pasado `hesitate_s`, `feint()` devuelve `false`, el estado sigue en `SWING` y el golpe **sí** emite su impacto y llega a `DONE` |
| no se repite | 20 `feint()` más devuelven `false`; un solo `feinted` |
| `CANCELLED` distinto | `cancel()` solo dentro de `cancel_after_s`, deja `CANCELLED`, y tras amagar/cancelar no se puede amagar |
| daño 0 | con el mismo cableado de la arena (`impact` → `Damage.hit` → `take_hit`), la vida del rival queda intacta; control sin amagar **sí** baja |
| integración | la arena: `try_feint()` deja `FEINT`, HUD `AMAGO`, 60 frames sin daño; al agotar `FEINT_RECOVERY` libera `tl`; fuera de la ventana devuelve `false` y avisa `sin amago` |

Zonas y aturdimiento (`test_body_parts.gd`, 112 checks):

| Invariante | Qué comprueba |
|---|---|
| reparto | las fracciones provisionales suman 1,0 y `Σ part_max == max_hp` |
| datos medidos | `KO mult` 2,0/1,0/0,5, `affects skills` 0,6/0,25/1,0, `affects move speed` 0,3 (estómago), banderas `death`/`severance` salen del JSON |
| vida por parte | el golpe baja **esa** parte y no las demás; `hp` sigue siendo la suma |
| exceso | una parte puede pasarse del máximo (queda a 0 y la fracción se recorta a 1) pero la vida total baja el total exacto |
| vida nunca negativa | un golpe de 500 deja `hp = 0` y `applied` no supera lo que había |
| brazo | el brazo que empuña destruido deja la skill de ataque a 0 y **no es usable** (deshabilitado, no un multiplicador); el izquierdo, factor 0,75 y **no** toca el ataque |
| velocidad | estómago 0,7 (medido); una pierna destruida **derriba** (`is_collapsed`) y deja la velocidad a **0** (no hay 0,5) |
| KO | `ko_duration()` = **75 s** (`blunt damage 99` × 0,75), no `knockout time base` |
| KO mult | la cabeza acumula el doble de stun que el pecho con el mismo golpe |
| toughness | `knockout mult` 1,0 a toughness 99 y 4,0 a toughness 1 (medido) |
| banderas | cabeza destruida → `severance` + `death` + fuera de combate; pierna/brazo → solo `severance`; pecho → `death` sin `severance` |
| stun | el stun del golpe es `cut × cut_into_stun × KO mult × knockout mult`; acumula, cruza el umbral y tambalea |
| tambaleo | dura 0,6 s (30 s × 0,02), gasta el stun que lo provoca; un aturdido **no puede bloquear** (chance 0) y al acabar vuelve a poder |
| recuperación | `tick()` baja el stun (`stun recovery rate`) y acaba a 0 |
| KO por stun | con vida de sobra, el segundo umbral deja `ko_by_stun` y `is_ko()`, **sin** vaciar la vida |
| reset | limpia daño por parte, banderas, stun, acumulado, tambaleo y KO |
| `STAGGER` | `interrupt()` corta la técnica en swing, no emite impacto, no se repite y cierra amago/cancelación |
| **`limb`** | las 44 técnicas traen `limbs [1,2]` en 0..4; **11** restringen parte; el mapa derivado 0..3 y el 4 = sin parte |
| **evidencia del mapa** | `ma shotei L`→brazo izquierdo, `ground attack R`→brazo derecho, `ma kicklow`→pierna izquierda |
| **variantes** | `ma Double punch high` = 0 → 1 (brazo izq. → der.); un índice fuera de rango se recorta |
| **arena** | rotación determinista como fallback, `Damage.hit` de esa parte aplicado, HUD con parte y zonas, aturdido no bloquea ni con `B`, el atacante aturdido ve su técnica interrumpida, **`limb` manda** (`(limb 0)` → brazo izquierdo) y `limb 4` cae al **ciclo** (`(ciclo)` → pecho) |
| **stun del bloqueo** | `scale_damage(×0,25)` escala el campo `stun` y `stun_for` da exactamente el **25 %** del limpio (antes el 100 %) |
| **KO por stun apagado** | por defecto `stun_ko_enabled == false`: el acumulado pasa el umbral y **no** tumba; con el interruptor encendido sí (y sin vaciar la vida) |
| **brazo inutilizado** | con `right_arm` destruido `p1_can_attack()` es `false`, `_new_attack()` no arranca la técnica y el HUD dice `brazo inutilizado`; curado vuelve a atacar |

Armadura por piezas (`test_armor_slots.gd`, 94 checks):

| Invariante | Qué comprueba |
|---|---|
| set por defecto | 5 piezas reales, una por slot (`head/body/legs/feet/shirt`), y las 7 partes tienen pieza |
| resolución | cada parte va a **su** pieza por mayor cobertura: cabeza→`armoured_hood`, pecho/estómago→`chain_shirt`, brazos→`armoured_rags`, piernas→`drifter_s_leather_pants` |
| desempate | a igual cobertura gana `body` (orden `ARMOR_PRIORITY`), y el orden del array no cambia el resultado |
| sin cobertura | `armor_for` = `{}`, resistencia 0, `cut into stun` 0 y **sin stun** |
| resistencia por pieza | cada pieza da su resistencia (0,47–0,77 con corte) y al menos 3 valores distintos |
| slot 8 | la camisa es `slot_raw = 8` y su corte se multiplica por 0,8 (correctivo medido) |
| stun por pieza | `stun_for` usa el `cut into_stun` de la pieza de esa parte (0,30 / 0,40 / 0,50 / 0,10) |
| equipar | `equip_set` acepta Array y Dictionary, una pieza por slot (la última gana), `[]` deja sin armadura y `equip(id)` sigue equipando una sola |
| reset | `reset()` **no** toca el set ni la resolución por parte |
| arena | P1/P2 llevan el set, el HUD lista el set y el status nombra la pieza del pecho; el daño del pecho coincide con `Damage.hit` de **esa** pieza |

Escuadra 1 vs N (`test_squad_arena.gd`, 51 checks):

| Invariante | Qué comprueba |
|---|---|
| composición | `squad_for(berserkers, default, 2)` da `ok`, tamaño 4 = suma de miembros, plantilla `berserker_squad` y respeta el tope medido (≤ 10) |
| determinismo | misma facción/rol/semilla → misma composición; otra semilla cambia la tirada (1 → 8, 2 → 4); dos arenas → misma plantilla y tamaño |
| slots | `max_attackers == attack_slots(facción, raza)`: humanoide 1 (sin extra), `beak_thing` 3, `leviathan` ≥ 4 (medido) |
| instanciación | un `Fighter` por miembro, etiquetas `P2-1…P2-N` únicas, todos en pie al empezar |
| formación | como mucho `slots+1` rivales delante; con 3 slots se colocan 3 delante |
| un solo objetivo | un golpe baja **solo** la vida del objetivo; el resto de la escuadra queda intacto y nadie cae de un golpe |
| rotación | al caer el objetivo entra otro (`target_index` cambia, `f2` cambia, el caído queda con la pose de KO), se corta la técnica y la ronda sigue |
| fin de ronda | con la escuadra entera KO la ronda termina (`escuadra P2 KO`, temporizador) |
| reset | levanta a todos, vuelve al `#1`, deja la formación y la vida llena |
| HUD | `P2 vivos/total`, `slots N`, lista `esc:` con `>` en el objetivo y `P2 objetivo:` |

IA de la escuadra (`test_enemy_ai.gd`, suite 27):

| Invariante | Qué comprueba |
|---|---|
| estados | las cinco acciones (`approach/attack/block/retreat/idle`) existen y las cinco se ejercen |
| alcance | fuera de `Damage.reach_m` + margen → `approach`; dentro → `attack` con técnica de `combat.json` válida para el arma |
| cooldown | tras lanzar, `idle` «recuperando» durante `playback_s + 0,20 s`; pasado el tiempo vuelve a atacar |
| bloqueo | sale con la `block_chance` medida (~32,5 % con los presets de la demo), sin atacar no bloquea, con probabilidad 0 nunca, y fuera de alcance no bloquea |
| retirada | vida ≤ 30 % o sangre ≤ 35 % → `retreat`, con histeresis (a 40 % sigue retirándose; al 90 % vuelve) |
| determinismo | dos IA con la misma semilla dan la misma secuencia de 20 decisiones; otra semilla cambia técnicas |
| sin mutar | `serialize_combat()` del enemigo y del rival idéntico antes/después de 30 decisiones; no escribe `last_block_chance` |
| ataque real | en la arena el objetivo se acerca, ataca con su `AttackTimeline` y **P1 pierde vida**; el clip es uno de los tres propios |
| slots | con humanoides ataca **1** aunque los 4 estén a tiro; con `beak_thing` atacan 3 y nunca más |
| bloqueo en arena | la intención de bloqueo de la IA se consume en el golpe de P1 y el golpe entra bloqueado |
| humo 240 frames | la escuadra pelea, P1 pierde vida, nadie se autodestruye, el HUD anota `IA P2:` y dos arenas acaban con la misma vida y los mismos ataques |

Sangre (`test_body_parts.gd`, dentro de la suite de zonas; 190 checks en total):

| Invariante | Qué comprueba |
|---|---|
| arranque | `blood == blood_max()` (humano **150**, de `race_stats.json`) y `bleed_rate` 0 |
| sin heridas | 10 s de reloj no bajan la sangre; la pérdida puntual de un golpe se recupera |
| parte destruida | `bleed_weight > 0`, `bleed_rate > 0` y 10 s bajan la sangre **a la tasa medida** |
| `bleed_mult` | la katana (1,2) sangra **4×** más que la maza (0,3) con la misma herida |
| más heridas | una segunda parte destruida acelera el sangrado |
| umbral | cruzar **−25** deja `ko_by_blood` y `is_ko()`, sin tocar la vida |
| duración | `blood_ko_timer = 75 s + heridas` (≥ 75) y al agotarse se despierta estabilizado |
| sin NaN | `blood` y `bleed_rate` finitos; un KO por vida no se confunde con sangre |
| reset | devuelve la sangre, limpia la pérdida y el KO por sangre |

Botín de la arena (`test_arena_loot.gd`, 68 checks):

| Invariante | Qué comprueba |
|---|---|
| tier por rol | `default/residents/bar → low`, `roaming → mid`, `special → high`; rol desconocido o vacío → `low` (fallback) y siempre dentro de los niveles medidos |
| nivel de la demo | la arena de `berserkers`/`default` usa `low` y lo marca `loot_tier_source = role:default` |
| determinismo | misma semilla → mismo botín en los 3 niveles; 12 semillas dan ≥ 3 resultados distintos; los drops son items reales con qty 1..3 |
| solo al caer | un golpe que deja vivo **no** tira botín; al caer (KO o muerte) hay **exactamente una** tirada y es la de `loot_for(tier, seed)` |
| una vez por caída | `_roll_loot()` sobre un miembro ya caído devuelve `{}` y no duplica la entrada |
| semilla | `202 + índice·17 + ronda·101`; la del miembro 0 en ronda 0 es 202 |
| valor/precio | `value == Σ valor×qty` y `price == Σ precio×qty`, sin NaN ni infinitos, y el botín `low` vale > 0 |
| HUD | línea `botin (tier)` con **todos** los ids y su `id×qty`; `botin: -` al empezar y tras el reset; la línea de la caída menciona el botín |
| escuadra entera | 4 rivales → 4 tiradas, una por miembro, ids de unidad y semillas únicos, ninguna vacía |
| reset | avanza `loot_round`, vacía `loot_log`, deja a todos `looted = false`, cambia la semilla y vuelve a tirar sin repetir la anterior |
| entre arenas | dos arenas con la misma ronda y el mismo miembro dan la misma semilla y el mismo botín |

Tratamientos (`test_treatment.gd`, 121 checks):

| Invariante | Qué comprueba |
|---|---|
| items medidos | los 3 botiquines existen, son `function 1`, traen `charges` y se clasifican; el splint es `function 2` |
| constante medida | `heal rate mult` = **0.25** y el gasto va de **20** (medic 1) a **0.5** (medic 99) |
| venda | corta el sangrado (`bleed_rate` y `wound_bleed_mult` a 0), no sube la sangre en el acto y `tick()` la recupera a `blood recovery rate` (0.3/s) |
| botiquín | cura `part_max × 0.25` de la parte, baja `part_damage`, sube `hp` exactamente lo curado, no pasa del daño que había |
| parte no usable | una parte destruida **no amputada** vuelve a `is_usable` y el derribo se levanta; una amputada se rechaza y no cambia |
| cargos | `charges` y `charges_available` se informan; el item del catálogo **no se muta**; más `medic` = menos cargos por el mismo pase |
| no revive | muerto, KO por vida y KO por sangre devuelven `ok=false` y no tocan daño, sangre ni temporizador |
| errores | id desconocido, entablillado, comida, parte desconocida y parte sin daño dan error claro y no tocan la vida |
| sin NaN | vida, sangre y las 7 partes siguen finitas tras tratar |
| arena | con sangrado `H` usa la venda; sin sangrado, el botiquín en la parte más dañada; «nada que tratar» no gasta; P1 fuera de combate no se trata; el HUD contiene `VENDA`/`BOTIQUIN`, la parte y el efecto |
| sin mutar | la arena tampoco descuenta cargos del catálogo |

Equipo instanciado en el luchador (`test_fighter_equipment.gd`, 124 checks, suite 24):

| Invariante | Qué comprueba |
|---|---|
| set con calidad | `{slot: {id, quality}}` y `[{id, quality}]` pasan por `Equipment.armor_instance`; `armor_for` devuelve la copia (`level`, `instance_id`) y el catálogo no gana `level` |
| resistencia | grado 0 < base y el daño de `armoured_rags` pasa de 7,05 a 27,30; 0 < 50 < 100; fuera de rango se recorta a 0/100 |
| id guardado | `"armoured_rags@50"` se reconstruye con `armor_instance_from_id` |
| camino base | ids pelados siguen sin `level`, sin `@` en el HUD y con la misma resolución por parte |
| arma | Ancient/Refitted Blade: corte 0,9 · 1,4 kg · 2,8 de fuerza · 28,5 de corte a skill 50; Edgewalkers (1,1) sube; multiplicadores 1,0 dan **exactamente** el arma base |
| `equip()` | `equip("katana@ancient/refitted_blade")` resuelve la instancia y `weapon_id` la guarda |
| golpe | `take_hit` baja exactamente el `Damage.hit` de la instancia |
| ids malos | instancia/fabricante/modelo/tipo/armadura desconocidos → `false`/`{}`, sin pisar el equipo bueno |
| no muta | `weapons.json`/`armors.json` idénticos (stringify) y `Equipment.data()` sigue pelado |
| HUD | `armor_set_text()` con `id@calidad` (`chain_shirt@0`), `weapon_text()` con id + fabricante + modelo + nivel |
| arena | P1 y los 4 miembros llevan la grada/calidad de demo; el impacto aplica el número de la instancia y **no** el de la katana del catálogo |

```bat
re game -Test        :: 32 suites, exit 0
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_fighter.gd     :: == LUCHADOR OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_feint.gd       :: == AMAGO OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_body_parts.gd  :: == ZONAS OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_armor_slots.gd :: == ARMADURA OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_squad_arena.gd :: == ESCUADRA OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_arena_loot.gd  :: == BOTIN OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_treatment.gd   :: == TRATAMIENTO OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_fighter_equipment.gd :: == EQUIPO LUCHADOR OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_inventory.gd   :: == INVENTARIO OK (155 checks) ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_enemy_ai.gd    :: == IA ENEMIGA OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_npc_talk.gd    :: == SALUDO OK (130 checks) ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_text_pack.gd   :: == TEXTO OK (144 checks) ==
```

Inventario (`test_inventory.gd`, suite 25):

| Invariante | Qué comprueba |
|---|---|
| `pick_up` suma | `{id, qty}`, `{item_id, qty}` (forma de `Economy.loot_for`), `qty` por defecto 1 y listas; `inventory_count` e `inventory_text` ordenado |
| rechazos | id vacío/desconocido, `qty` 0/negativa/no entera, string suelto y `null`: `ok=false`, nada entra |
| peso | `inventory_weight` = Σ qty × `weight_kg` del catálogo; `id@calidad` pesa como su tipo |
| equipar | arma del catálogo e instancia, armadura pelada y `id@calidad`; gasta 1 y devuelve la anterior; un material no se equipa |
| persistencia | `serialize`/`load_state` conservan arma, 5 slots e inventario; un id malo → `false` sin romper; no tocan la vida |
| combate | `Damage.hit()` da lo mismo antes y después de recoger; `take_hit`/`tick`/`reset` no tocan el inventario |
| arena | recogida automática al caer y con `G`, idempotente, persistente tras `reset`, línea `P1 inv:` con id×n y kg |

Saludo del objetivo (`test_npc_talk.gd`, suite 28, 130 checks):

| Invariante | Qué comprueba |
|---|---|
| determinista | misma semilla → mismo saludo entero; 24 semillas dan ≥2 líneas y ≥2 diálogos distintos; el saludo de la arena no cambia dentro de la misma ronda |
| relación | `opts.relation` manda; con `player_faction` sale de `Faction.relation` (medido); facción desconocida → `relation_source = faccion_desconocida` y universales |
| línea con condición | `6071` tiene 3 condiciones: sin estado avisa `world_state_ausente` y deja pasar; con flags evalúa 3; un flag `false` o `strict` bloquea |
| opciones | `6071 → 13806` resuelve (`Dialogue.node`/`next`), con recuento de condiciones y cajas; en 24 saludos, toda opción resuelve y pasa sin estado |
| ley | `text` solo `pages`/`chars`/`hash` (12 hex); ni `name` ni `string.*`; ningún string largo fuera de nuestros avisos; el HUD usa ids cortos |
| desconocidos | PNJ nulo/sin `label`, `choices("")`, `available("no-existe")` → `{}`/`ok=false`, sin reventar |
| arena (`T`) | existe `talk_npc` en 84 y ESP/C/B/H/G siguen en 32/67/66/72/71; `T` pinta la línea del HUD, no toca `tl` ni su reloj, ni la vida, ni `status`, ni la ronda; 60 frames después la pelea sigue; al rotar el rival y en `reset` se borra |

Pack de texto propio (`test_text_pack.gd`, suite 32, 144 checks):

| Invariante | Qué comprueba |
|---|---|
| carga | 12 facciones × 6 contextos × 7 = 504 líneas; cada contexto 6–8; las 12 facciones son las del tema, con nombre y región |
| determinismo | misma facción+contexto+semilla → misma línea; 64 semillas cubren las 7 líneas de cada contexto; FNV-1a con valores fijos (`_hash("")`, `_hash("a")`) |
| placeholders | las 504 quedan sin llaves con `ctx` y sin `ctx` (relleno neutro); un token desconocido se deja y se informa; `{player}` se usa 55 veces |
| desconocidos | facción/contexto/ids vacíos → `ok=false` con nota y sin texto; el puente medido→tema cubre las 12 (`dead_cat → arco_quemado`, `berserkers → ""`) |
| saludo | `greeting.speech` trae la frase del pack, `speech_context` = threat/greeting/trade/rumor, `speech_id` cuadra con `TextPack.line`, `{player}` se rellena; sin puente no inventa frase |
| HUD | `summary` pinta la frase y el id del nodo en una línea, sin llaves; la arena con `T` la deja en el HUD sin tocar vida, `status`, ronda ni `tl`; `reset` la borra |
| ley | 504 frases de 20–190 caracteres, sin dobles espacios, sin marcas ni palabras vetadas, sin duplicados |
| suites | `game.ps1` lista 32 suites, sin repetidas, y cada fichero existe |

> **Si `damage.gd` cambia**: los invariantes de vida/daño siguen valiendo sin
> tocar nada (comparan contra `Damage.hit().total`, no contra números). Lo único
> clavado a la fórmula son los tres checks de `block_chance` (70 / 82 / 55), los
> mismos que ya tiene `test_damage.gd`. Este carril llama a
> `Damage.hit(weapon, armor_de_la_parte, part, skill, consts)` (y lee
> `damage.cut`/`damage.stun`): si la firma o esos campos cambian, hay que adaptar
> `fighter.gd` y sus tests.

## 4. Qué es provisional

| Provisional | Valor | Por qué no está medido | Qué lo cierra |
|---|---|---|---|
| `Fighter.PROVISIONAL_MAX_HP` | 150 | no hay HP global ni por parte en ningún CSV: Kenshi acumula daño por **parte** (`LOCATIONAL_DAMAGE`) y sangre. 150 se recalibró al aterrizar la tabla clase × material (un golpe de katana pasó de 45 a 7–17) para que un combate dure ~12 golpes | Ghidra/`MedicalSystem`: cómo se acumula el daño por parte y cuándo se cae |
| `Fighter.PART_HP_FRACTION` | cabeza 0,12 · pecho 0,25 · estómago 0,18 · brazos 0,10 · piernas 0,125 | reparto entre partes: el motor usa **capacidad 100 × factor de `RACE.combat anatomy`** (no exportada), así que el reparto relativo no está medido | Ghidra/dumps: `RACE.combat anatomy` (factor por parte y raza) |
| `Fighter.PROVISIONAL_LEG_MOVE` | 0 | **obsoleto**: el carril X cerró que la pierna se **deshabilita** por `collapse part`, no penaliza un porcentaje (`move_speed_factor()` = 0 si hay derribo) | cerrado por X; la constante queda a 0 por compatibilidad |
| `Fighter.PROVISIONAL_KO_STUN_FACTOR` | 3 × (umbral 90) | no hay segunda constante de umbral; el stun acumulado es **prototipo** (X: no existe acumulador) | Ghidra: semántica de `+0x118` y del `lerp` de `0x140644250` |
| **`Fighter.ENABLE_STUN_KO`** | **`false`** | el stun no es un KO en el motor (X) y, encendido, decidía el 91,5 % de los duelos con el rival a media vida (AE, `docs/m2-balance.md` §10). El interruptor por instancia es `stun_ko_enabled` | cerrar la semántica de `+0x118`; el KO medido (sangre) ya está modelado |
| **`Fighter.BLOOD_LOSS_SCALE`** | **50** | `k1·k2·bleed rate` de `0x140646140` no se pudo leer (estáticos a cero en el fichero). Calibrado para que un miembro destruido sangre ~2,4 puntos/s (150 → −25 en ~70 s) | Ghidra: los estáticos del bloque `0x142133Dxx` en caliente, o medir la tasa real con el juego en marcha |
| sangre máxima de la raza | `max_blood` (humano 150) | el motor interpola `lerp(t, min_blood, max_blood)` con un `t` de stats que no está en el volcado; aquí se usa el extremo alto (el favorable) | el `t` real (dureza/stats) y `min_blood` |
| re-armado del KO por sangre | despierta estabilizado a −24,5 | el motor re-arma `rand(0.25,2)·lerp(t,60,10)`; aquí el KO dura el temporizador y luego se estabiliza (provisional) | fórmula del re-arme y su `t` |
| **pase de botiquín** | instantáneo, cura `part_max × 0.25` | `heal rate mult` 0.25 está medido, pero el motor cura **por tiempo** (`medic speed mult` 3.0, `resting heal rate mult` 2.0) y reparte entre bolsas HP/desgaste/curación; el modelo no tiene reloj de curación | Ghidra: `0x140649D50` (primeros auxilios, bolsa `+0x4C`) y el ritmo real de curación |
| **venda = botiquín básico** | `basic_first_aid_kit` corta el sangrado | **no existe item «venda»** en el FCS (solo `function 1` botiquín y `2` entablillado); el reparto por id es de demo | exportar/decidir un item de venda, o un campo de «tipo de uso» |
| **`medkit drain` de la venda** | mismo gasto que un pase (20 → 0.5) | no hay `bandage drain`; la venda usa el campo del botiquín | Ghidra: coste real de vender una herida |
| **una venda cierra todo** | `wound_bleed_mult = 0` global | Kenshi venda **miembro a miembro**; aquí no hay estado de vendaje por parte | modelo de heridas por parte + tiempo de venda |
| **sin skill ni tiempo** | `medic` solo abarata cargos | el motor usa `medic speed mult` (3.0 robots), `medic` y `resting heal rate mult`; no se modela el tiempo ni la XP (`XP rate medic 1/99` 15/150) | Ghidra: fórmula de curación por tick y reparto de XP |
| **entablillado fuera** | `splint_kit` → error | `function 2` (entablillado) necesita un modelo de **fractura** que no existe (`collapse part` es otra cosa) | modelo de fractura/entablillado |
| `Fighter.PROVISIONAL_STAGGER_SCALE` | 0,02 (30 s → 0,6 s) | `knockout time base` = 30 s es la duración de un **KO**, no de un tambaleo | `MedicalSystem`: duración del tambaleo |
| `Fighter.PROVISIONAL_BLOCK_DAMAGE_MULT` | 0.25 (pasa el 25 %) | `GLOBAL CONSTANTS` no trae el factor de absorción del bloqueo | Ghidra: qué hace el motor al bloquear (¿reduce, anula, convierte en aturdimiento?) |
| `Fighter.PROVISIONAL_SKILL` | 10 | relleno para plantillas incompletas; no es un personaje medido | usar siempre una plantilla `STATS` (la arena ya lo hace) |
| luchadores de la demo | `ninja_40` vs `retired_soldier` | las skills son medidas; **elegir esos dos** es decisión de demo | tablas de personajes por facción (`CHARACTER` + `STATS`) |
| rotación de partes | `PART_CYCLE` de 7 zonas | el motor **tampoco** tira dados (X): la parte la pide el `limb` de la técnica o la resuelve una virtual no localizada | Ghidra: resolutor `limb → HealthPartStatus` (`+0x1F0`) |
| **mapeo `limb` → parte** | 0 brazo izq. · 1 brazo der. · 2 pierna izq. · 3 pierna der. | **derivado, no medido**: sale de los nombres (`ma shotei L`=0, `ground attack L/R`, patadas 2/3); el resolutor no está localizado | Ghidra: la virtual `+0x1F0` del golpeado |
| **stun (todo el bloque)** | `cut into stun × KO mult × knockout mult`, umbrales 30/90 | X: el `MedicalSystem` **no** acumula stun, **no** aplica `cut into stun` y `KO mult` alarga el KO, no lo provoca; es una **interrupción de prototipo** | Ghidra: semántica de `+0x118`; o quitar el bloque y dejar solo el KO por sangre |
| stun del contundente | no entra (solo corte × `cut into stun`) | tras X se sabe que `cut into stun` no lo aplica el sistema médico: menos motivo aún para inventar la vía del contundente | igual que la fila anterior |
| hit-stop | 100 ms | constante de diseño del M0 | nada: Kenshi no lo expone |
| `arena_model.FEINT_RECOVERY` | 0.25 s | Kenshi no expone cuánto cuesta amagar; 0.25 s es más corto que cualquier técnica de katana (0,69 s de `Cut left`) | Ghidra: si el amago consume la ventana de `hesitate`/`acceptable end time` o penaliza la siguiente técnica |
| pose del amago | vuelve a `idle` en el acto | no hay clip de amago: `bone_clip.gd` solo genera windup→impacto y las 44 técnicas son ataques/bloqueos/esquivas | un clip propio de amago (carril A / Blender), retimeado a la ventana |
| **una capa por parte** | la pieza de mayor cobertura gana | Kenshi **apila** capas (camisa debajo del cuerpo) y suma/resiste por capas; aquí se elige una sola pieza por parte | Ghidra: cómo combina el motor varias piezas en la misma zona |
| **set por defecto** | `DEFAULT_ARMOR_SET` (5 piezas) a calidad 70 | elegir las piezas **y la calidad** es decisión de demo; las piezas son reales y cubren las 7 zonas | equipo por facción/personaje (`CHARACTER` + `ARMOUR`) y la calidad que genere el botín/fabricación |
| **calidad de la pieza** | 70 en la demo; un id pelado vale 1,0 (= grado 100) | la calidad **por instancia** ya se aplica (`Equipment.armor_instance`, suite 24), pero **qué** calidad lleva un personaje no está medido: Kenshi la sortea al fabricar/comprar y ese sorteo no se localizó | Ghidra: setter de `Armour+0x220`/`+0x224` y fórmula de fabricación (skill → nivel); botín que asigne la calidad |
| **grada del arma de la demo** | `katana@ancient/refitted_blade` (nivel 25) | elegir marca y modelo es decisión de demo; los multiplicadores son medidos (`weapon_grades.json`) y `weapon_grades` no se toca | botín/fabricación que elija `(fabricante, modelo)` con `models_for()` + `chance` |
| **escuadra de la demo** | `berserkers`/`default`/semilla 2 (4 miembros) | la facción y la semilla son decisión de demo (la composición es del árbitro); `MAX_SQUAD = 6` es un tope de pantalla, no del motor (el medido es 10) | un mapa rol → `STATS`/`CHARACTER` y el estado de mundo (`can_spawn`) |
| **miembros con la misma plantilla** | `P2_PRESET` para todos | la escuadra da ids de rol (`berserker`), no plantillas de stats; no hay `CHARACTER` en `game/data` | exportar `CHARACTER` (stats por personaje) y ligarlo a los miembros |
| **IA de la escuadra** | `EnemyAI.decide()`: approach/attack/block/retreat/idle | los estados y umbrales son de diseño: Kenshi no expone moral, cooldown de PNJ ni radio de combate en el FCS (ver `docs/m2-ia.md` §9) | ordenes de escuadra (`AI_TASK`, sin tabla) y estado de mundo; parámetros de comportamiento de Ghidra si existen |
| **margen de alcance** | `REACH_MARGIN_M = 0.35` | no hay dato: es un paso corto para que no oscile en el borde del alcance | radio de decisión del motor (si existe) |
| **cooldown de la IA** | `playback_s` de la técnica + `0.20 s` | el `playback_s` es medido; el margen no | cómo encadena técnicas el motor |
| **retirada** | vida ≤ 30 % o sangre ≤ 35 %; vuelve a 45 % / 50 % | no hay campo de moral ni de huida por PNJ en el FCS | `AI_TASK` y paquetes de IA (`goals`) ejecutables |
| **velocidad de la IA** | 1,6 m/s (acerca), 1,4 m/s (retirada), escaladas por `move_speed_factor()` | no hay dato de locomoción por raza/skill en el volcado | `athletics`/`encumbrance` medidos y atados a la velocidad real |
| **anillo de espera** | 2,2 m delante de P1 | decisión de demo: los slots que esperan se colocan, no se esconden | formación/órdenes de escuadra |
| **sin IA táctica** | el objetivo es el que recibe; no hay cambio de objetivo ni flanqueo | el targeting del motor no está localizado | Ghidra: selección de objetivo y `AI_TASK` |
| **tier de botín por rol** | `default/residents/bar → low`, `roaming → mid`, `special → high` | el FCS no liga facción/rol a botín y `SQUAD_TEMPLATE` no guarda `loot group`; los niveles y pools sí son medidos (`docs/m2-economia.md` §5.1) | exportar el `loot group` por escuadra/plantilla y asignarlo por facción |
| **semilla de botín** | `202 + índice·17 + ronda·101` | el motor no expone con qué semilla tira el botín de un contenedor | Ghidra: RNG y momento de la tirada |
| **sin peso máximo** | el peso se calcula y se pinta (`inventory_weight`) | Kenshi tiene `encumbrance` y velocidad por peso; esos campos no están exportados | exportar las constantes de carga y ligarlas a `move_speed_factor()` |
| **botín sin calidad ni grada** | una armadura recogida se equipa como grado 100 | `Economy.loot_for` da ids pelados; el sorteo de calidad/grada al fabricar o saquear no está localizado | Ghidra: setter de `Armour+0x220` y sorteo de grada (`models_for()` + `chance`) |
| **tratamientos no gastan inventario** | `charges` se calculan, no se descuentan | no hay consumo por pase localizado en `MedicalSystem` | Ghidra: descuento de cargos al vendar/curar |
| **recogida automática** | `auto_pickup = true` | el motor exige abrir el cuerpo/contenedor; aquí no hay contenedores | objetos del mundo + UI de saqueo |

Lo que **sí** se usa tal cual y no se tocó: `game/scripts/damage.gd` (ni su API),
`constants.json`, `weapons.json`, `armors.json`, `skills.json`,
`stat_presets.json`.

## 5. Qué falta

**De Ghidra (carril F/X):**
1. Orden de operaciones del daño y la tabla clase × material × calidad: **ya
   implementado** en `damage.gd` v3 (topes 15/75, corte por skill, contundente por
   fuerza, armadura 0..0.9 / 0..0.8, perforante multiplica, slot 8, reach). Este
   carril lo hereda sin cambios porque solo llama a `Damage.hit()`; la **calidad
   por instancia** ya está cableada (§1.9) y lo que falta es el **apilado de
   capas** (ver §4).
2. Qué hace exactamente un bloqueo: si resta daño, lo anula o lo convierte en
   aturdimiento (el `cut into stun` **no lo aplica el sistema médico**: X lo
   descartó como vía; solo lo leen el loader de armadura y el tooltip).
3. **Capacidad por parte**: el motor **no** reparte una barra: cada parte tiene
   `capacidad = 100 × factor(RACE.combat anatomy, parte) × virtual(personaje)`
   (X §4.1). Falta `RACE.combat anatomy` en los volcados y el `virtual` del
   personaje; hoy usamos fracciones provisionales sobre 150 de vida total.
4. **Las tres bolsas** (`HP` +0x40, desgaste +0x44, curación +0x4C) y el `k` que
   reparte el daño entre HP y desgaste: X cerró la aritmética pero el estático
   está a cero en el fichero. Hoy solo hay una bolsa.
5. **KO por sangre**: **implementado** (§1.6). `sangre ≤ −25` dispara un KO de
   **75 s + Σ heridas**, con la tasa `(Σ 0.002·|daño| de partes destruidas) ·
   BLOOD_LOSS_SCALE · 1.2 · raza.bleed_rate · arma.bleed_mult` y sin sangrado de
   heridas no destruidas. Lo que falta del sangrado: los **estáticos `k1/k2`**
   (hoy un `BLOOD_LOSS_SCALE` calibrado, §4), la interpolación
   `lerp(t, min_blood, max_blood)`, los **efectos temporales** (decalcos,
   hemorragias), el **tratamiento** (venda/botiquín ya modelados en §1.8;
   entablillado y curación por tiempo siguen fuera) y el **re-armado** del KO.
   El `bleed mult` del arma ya se usa (katana 1.2, maza 0.3).
6. **`KO mult`**: alarga la caída de una parte destruida (X §6.2), **no** es un
   umbral de KO. Nuestro uso como multiplicador de stun es del prototipo (§4).
7. **Resolutor `limb → parte`** (virtual `+0x1F0` del golpeado): sin él, el mapa
   0..3 → brazos/piernas es derivado (§1.4).
8. `low strike` (0 en las 16 filas base) como sesgo hacia piernas cuando se
   exporten las técnicas de los mods.
9. `attack_slots` (`max num attack slots`, `extra attack slots`) para el 1 vs N.

**De `MedicalSystem` (bloque `0x140643xxx`–`0x140652xxx`, carril X):** ya está
mapeado (`applyDamage` `0x140644A70`, `updateDamageState` `0x140649320`,
`updateBlood` `0x140646140`, “stun” `0x140644250`). De ahí falta cerrar: la
semántica de `+0x118` (el “stun” real), el `k` del reparto HP/desgaste, el
resolutor de `limb` y la tabla de anatomía por raza.

**De otros carriles:**
- Carril A: clip de amago (hoy la pose cae a `idle` en el acto) y, en la arena
  procedural (`arena.gd`, sin modelo), `C` sigue llamando a `can_cancel()`: allí
  no se conectó el amago porque esa arena es del carril A.
- Carril B (equipo): la armadura ya consume la **calidad por instancia** y el
  arma su **grada** (§1.9, suite 24). El **inventario mínimo** ya existe
  (§1.10, suite 25): recoger, contar, pesar, equipar y guardar/cargar. Lo que
  falta es de juego, no de cableado: **límite y penalización de carga**,
  **contenedores** (abrir un cuerpo en vez de recoger automático), **UI de
  inventario/equipar** (hoy solo API) y que los tratamientos **gasten cargos**
  del inventario. La fabricación/botín que sortee la calidad del botín sigue
  pendiente (hoy la demo clava 70 y Ancient/Refitted Blade).
- Carril G: un selector de plantilla por personaje/facción en vez de dos ids
  fijos en `arena_model.gd`.
- Carriles AW + BH: el **saludo del objetivo** ya se pinta con `T` (§1.11) y
  lleva la **frase propia** del pack colombiano (`TextPack`, `docs/m3-texto.md`
  §9). Sigue faltando **estado de mundo** para las condiciones y **UI de
  opciones** (elegir respuesta, avanzar y aplicar efectos); ver
  `docs/m3-dialogo.md` §10.

**Pendiente del amago (lo que hoy no existe):**
- **Castigar el amago**: la mecánica de Kenshi es que el rival *reacciona* al
  amago (abre guardia, se echa atrás) y eso se paga. La IA nueva bloquea
  **ataques** (`EnemyAI`, §1.5), pero no reacciona a un amago: este solo cuesta
  0,25 s de recuperación provisional. Necesita reacción al amago y, si existe, el
  dato.
- Penalización real del amago (¿consume ventana? ¿retrasa la siguiente técnica?):
  no hay constante medida; ver §4.

**Fuera de alcance a propósito:** IA **táctica** (elegir objetivo, flanquear,
pedir refuerzos; la escuadra ya se mueve y ataca, §1.5), esquivas (`is dodge`),
derribos (`is prone`), heridas
visuales/animaciones de dolor (`ref.injury anims` / `ref.pain anim` de `type_16`),
el **entablillado** (`function 2`: falta modelo de fractura) y la curación **por
tiempo** con skill médica/XP (la venda y el botiquín ya existen, §1.8).

## 6. Archivos

| Archivo | Cambio |
|---|---|
| `game/scripts/fighter.gd` | vida por parte, efectos de `type_16`, **sangre** (`blood`, `bleed_rate`, `blood_loss_accum`, `blood_ko_timer`, KO a −25 de 75 s + heridas, `bleed_mult` del arma), aturdimiento (prototipo, **escala con el daño** y **sin KO por defecto**: `ENABLE_STUN_KO`), `tick()`, **armadura por slots**, **`is_usable`/`is_collapsed`**, `take_hit(dmg, part, bleed_mult)`, **tratamientos** (`apply_treatment`, `treatment_kind`, `worst_damaged_part`, `medkit_drain`, `heal_rate_mult`, `_heal_part`, `item_by_id`), **equipo instanciado** (`equip_weapon_instance`, `equip_weapon_grade`, `is_instance_id`, `equip_set` con `{id, quality}`, `piece_label`, `weapon_text`), **inventario** (`inventory`, `pick_up`, `inventory_count/text/weight/ids`, `equip_from_inventory`, `equip_weapon`, `equip_armor_piece`, `serialize`/`load_state`, `resolve_weapon`, `resolve_armor_piece`, `is_known_item`) |
| `game/scripts/combat_data.gd` | **`limbs`**: `LIMB_PARTS` (mapa derivado), `limb_for_hit`, `part_for_limb`, `part_for_hit`, `NO_LIMB` |
| `game/scripts/attack_timeline.gd` | estado `STAGGER` + `interrupt()` (además de `FEINT`/`CANCELLED`) |
| `game/scripts/arena_model.gd` | **escuadra de P2** (`_build_enemy_squad`, `max_attackers`, rotación al KO, HUD de escuadra), **`p1_can_attack()`** (brazo inutilizado = sin ataque), partes por **`limb`** con `PART_CYCLE` de respaldo, pieza de la parte en el HUD, KO real de 75 s, **botín al caer** (`_roll_loot`, tier por rol, semilla por miembro+ronda, línea `botin` en el HUD), **recogida en el inventario de P1** (`auto_pickup`, `pick_up_loot`, `try_pick_up`/`G`, `picked` por entrada, línea `P1 inv:` y `recogido:` en el estado), **tratamiento con `H`** (`try_treatment`, prioridad venda→botiquín, `_treatment_text`), **equipo de demo determinista** (`DEMO_*`, `_equip_demo`, `demo_armor_set`: katana Ancient/Refitted Blade y calidad 70; línea `P1:` en el HUD), **IA de escuadra** (`_process_enemy_ai`, `_start_enemy_attack`, `_on_enemy_impact`/`_on_enemy_clash`, movimiento y anillo de espera, `_ai_text`, `enemy_ai_enabled`) |
| `game/scripts/enemy_ai.gd` | **nuevo (carril AV)**: `EnemyAI.decide()` con approach/attack/block/retreat/idle, cooldown por unidad, retirada con histeresis, sin mutar `Fighter` |
| `game/scripts/npc_talk.gd` | **nuevo (carril AW)**: `greeting`/`choices`/`available`/`summary` sobre `dialogue.gd`; ids y recuentos. **BH**: `speech` (frase del pack), `text_context()`, `summary` con la frase real |
| `game/scripts/text_pack.gd` | **nuevo (carril BH)**: `TextPack.line/fill/factions/contexts/lines/resolve_faction/totals` sobre `world_text.json` (504 líneas, 4 placeholders, hash FNV-1a determinista) |
| `game/scripts/test_text_pack.gd` | **nuevo (carril BH, suite 32)**: **144 checks** de carga, determinismo, placeholders, desconocidos, puente medido→tema, frase real en saludo/HUD, ley y suites |
| `game/scripts/arena_model.gd` | **BH**: `talk_text_faction` (voz del pack), `talk_to_target` la pasa, HUD con autowrap y la frase de `T` |
| `game/project.godot` | acciones **`treat_p1`** (`H`), **`pick_up`** (`G`) y **`talk_npc`** (`T`); las teclas existentes no cambian |
| `game/data/body_parts.json` | partes y constantes de stun medidas (`type_16` + `type_27`) |
| `game/data/combat.json` | **`limbs: [limb 1, limb 2]`** por técnica (44) |
| `game/data/combat_mods.json` | **`limbs`** (38; `[4,4]` con nota en `derived` porque el volcado del taller no está en este worktree) |
| `scripts/export_combat_json.py` | exporta `limbs` + `--dumps` |
| `scripts/export_combat_mods.py` | exporta `limbs` (default 4 + `derived` si el volcado no trae la columna) |
| `scripts/validate_combat_mods.py` | valida `limbs`: lista de 2 enteros en 0..4 |
| `scripts/export_body_parts.py` | exportador reproducible (`--dumps` para worktrees sin volcado) |
| `game/scripts/test_body_parts.gd` | **190 checks** de zonas, efectos, stun (bloqueo al 25 %, KO apagado por defecto), **sangre (umbral −25, 75 s + heridas, `bleed_mult`)**, **KO 75 s, piernas/brazos deshabilitados, `limb` y brazo inutilizado** |
| `game/scripts/test_armor_slots.gd` | 94 checks de set, resolución por parte, slot 8 y stun por pieza |
| `game/scripts/test_squad_arena.gd` | **nuevo**: 51 checks de escuadra, slots, rotación, daño a un solo objetivo y HUD |
| `game/scripts/test_enemy_ai.gd` | **nuevo (carril AV, suite 27)**: decisiones, cooldown, bloqueo, retirada, determinismo, no mutación, ataque real a P1, slots y humo de 240 frames |
| `game/scripts/test_npc_talk.gd` | **nuevo (carril AW, suite 28)**: 130 checks del saludo (determinismo, relación, línea con condición, opciones, ley, desconocidos y `T` en la arena); **BH** añade `speech` a la ley sin romper el formato sin frase |
| `game/scripts/test_arena_loot.gd` | **nuevo (carril AK)**: 68 checks de botín (tier por rol, determinismo, solo al caer, una vez, HUD, reset sin repetición, sin NaN) |
| `game/scripts/test_treatment.gd` | **nuevo (carril AM)**: 121 checks de venda/botiquín (sangrado, curación por parte, cargos por `medic`, no revivir, errores, sin NaN, items sin mutar, `H` en la arena) |
| `game/scripts/test_fighter_equipment.gd` | **nuevo (carril AO)**: 124 checks de equipo instanciado (set con calidad, arma por grada, camino base, ids malos, catálogo sin mutar, HUD y arena) |
| `game/scripts/test_inventory.gd` | **nuevo (carril AQ)**: 155 checks de inventario y recogida (pick_up y rechazos, texto/peso, equipar arma/armadura, serialize/load, combate intacto, arena con `G` y HUD) |
| `game/scripts/test_fighter.gd` | 48 checks (KO por total pegando a extremidades para no caer por `death`) |
| `game/scripts/test_feint.gd` | 51 checks del amago (ventana, estados, 0 daño, integración con la arena) |
| `game/scripts/*.uid` | generados con `--headless --editor --quit` (como el resto) |
| `scripts/game.ps1` | **`-Test` incluye 32 suites** (`test_text_pack.gd` es la última, carril BH) |
| `docs/m2-combate.md` | este documento |
