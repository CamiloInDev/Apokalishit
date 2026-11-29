# M2 — combate jugable (mínimo con consecuencias)

> Estado: **conectado y testeado, con varios números provisionales**. El golpe ya
> hace algo: aplica `Damage.hit()` (modelo `hipotesis`, `docs/m1-dano.md`) a **una
> parte del cuerpo**, la vida por zona baja, el bloqueo es una **tirada** de
> `Damage.block_chance` con las skills medidas, y a 0 de vida (o con una parte
> mortal destruida) hay KO con reinicio. El **amago** existe: `C` dentro de la
> ventana medida `[0, hesitate_s)` abandona la técnica sin golpe (estado `FEINT`),
> y fuera de ella no aborta nada. Y hay **aturdimiento**: `cut into stun` de la
> armadura acumula stun, al pasar el umbral el rival queda `STUN` (no puede
> bloquear) y al segundo umbral cae KO.
> Lo que **no** está medido —la vida, el reparto por parte, cuánto absorbe un
> bloqueo, la escala del tambaleo— va marcado como provisional en el código y
> aquí (ver §4).

## 1. Qué se conectó

| Pieza | Dónde | Dato que consume |
|---|---|---|
| Luchador (vida, skills, equipo) | `game/scripts/fighter.gd` | `weapons.json`, `armors.json`, `stat_presets.json`, `constants.json` |
| **Vida por zona** | `fighter.part_max` / `part_damage` / `take_hit(dmg, part)` | `body_parts.json` (`type_16`) |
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
                            → Damage.hit(katana, armadura_p2, parte, skill, consts)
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

| Parte | fracción (provisional) | vida con 500 | `KO mult` | `affects skills` | `affects move speed` | `death` | `severance` |
|---|---|---|---|---|---|---|---|
| `head` | 0,12 | 60 | **2,0** | **0,60** | 0,0 | sí | sí |
| `chest` | 0,25 | 125 | 1,0 | 0,0 | 0,0 | sí | no |
| `stomach` | 0,18 | 90 | 1,0 | 0,0 | **0,30** | sí | sí |
| `left_arm` | 0,10 | 50 | 0,5 | 0,25 | 0,0 | no | sí |
| `right_arm` | 0,10 | 50 | 0,5 | **1,00** | 0,0 | no | sí |
| `left_leg` | 0,125 | 62,5 | 0,5 | 0,0 | 0,0 (+0,5 prov.) | no | sí |
| `right_leg` | 0,125 | 62,5 | 0,5 | 0,0 | 0,0 (+0,5 prov.) | no | sí |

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
                        hp = max(0, 500 − Σ part_damage)    (la suma manda)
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

**Aturdimiento** (constantes de `type_27`, en el mismo JSON):

| Constante | Valor medido | Uso |
|---|---|---|
| `cut into stun` (armadura) | 0,0–1,0 (p. ej. 0,1 en `armoured_rags`) | fracción del corte que pasa a stun |
| `ko mult` (parte) | 0,5 / 1,0 / 2,0 | escala el stun de esa zona |
| `knockout mult 1 / 99` | 4,0 / 1,0 | escala por `toughness2` (lerp) |
| `stumble damage max` | 40 ( × 0,75 al cargar = **30** ) | umbral de tambaleo |
| `stun recovery rate` | 1,0 | puntos de stun recuperados por segundo |
| `knockout time base` | 30 s | duración del KO; el tambaleo usa 30 × 0,02 = **0,6 s** (provisional) |

```
stun_golpe = cut_final × cut_into_stun(armadura) × ko_mult(parte) × knockout_mult(toughness)
stun      += stun_golpe ;  ko_buildup += stun_golpe

stun >= 30        → STUN: staggered 0,6 s, el stun gastado (stun −= 30),
                     el rival no puede bloquear, y si fuera el atacante su técnica
                     se corta (`interrupt()` → estado `STAGGER`)
ko_buildup >= 90  → KO por aturdimiento (la vida que le queda NO se toca)
```

Ejemplo real de la demo (`retired_soldier`, toughness 25, `armoured_rags`):
`knockout_mult = 3,27`, pecho → **14,7** de stun por golpe (tambaleo al 3.º),
cabeza → **29,4** (tambaleo al 2.º). El contundente **no** entra todavía en el
stun: su vía va por `MedicalSystem` y no hay fórmula (`docs/m1-formula-ghidra.md`
§8).

## 2. Cómo se juega

```bat
re game -Play -Model
```

| Tecla | Acción |
|---|---|
| `ESP` | atacar (técnica de katana elegida por pesos `chance`) |
| `C` | **amagar**: solo dentro de `[0, hesitate_s)`; fuera no aborta y el HUD lo dice |
| `B` | forzar el bloqueo de P2 (al 100 %) para mirar el clash; por defecto **tira** |
| `ESC` | salir |

HUD (tres líneas):

```
P1 500/500     P2 410/500  STUN 0.6s
P2: cab 15 · pecho 80 · est 90 · brI 50 · brD 5 · piI 63 · piD 63
Cut left | IMPACTO cab  -45.0  (P2 410/500)  t=0.688s
```

- Línea 1: vida total de los dos y, si toca, `STUN 0.6s` (aturdido) o
  `stun 12/30` (acumulando).
- Línea 2: vida por zona de P2 (`·sev` marca una parte amputada).
- Línea 3: técnica, fase (`windup`/`swing`/`recovery`/`clashed`/`feint`/`stagger`),
  **parte golpeada**, daño aplicado, vida resultante y la tirada de bloqueo
  (`bloqueo rival 33%`). Al KO: `P2 KO  -  reinicio en 2 s`; si una parte mortal
  se destruyó: `P2 MUERTO  -  reinicio en 2 s`.

**Qué parte se golpea**: `PART_CYCLE = [chest, head, right_arm, stomach,
left_leg, left_arm, right_leg]`, rotando un paso por golpe cobrado. Es
determinista **a propósito**: el FCS no trae pesos de probabilidad de impacto
(`docs/m1-formula-ghidra.md` §8) y no se inventan. Así se ven todas las zonas.

Amago en el HUD:

```
Cut left | AMAGO t=0.120s  (compromiso 0.344s, sin impacto ni dano)
Cut left | sin amago: comprometido en 0.344s (t=0.360s)      ← C llego tarde
amago recuperado  -  ESP para atacar                          ← al acabar la recuperacion
P1 ATURDIDO 1.0s  -  tecnica interrumpida                     ← si el atacante queda STUN
```

El amago suelta la pose a `idle` en el acto (no hay clip de amago propio, ver §5)
y bloquea el ataque siguiente durante `FEINT_RECOVERY` (0,25 s **provisional**).
Un P1 aturdido tampoco puede atacar (`ESP` bloqueado).

Luchadores de la demo (skills de plantillas `STATS` **medidas**, no inventadas):

| | plantilla | katana | defence | toughness | bloqueo resultante |
|---|---|---|---|---|---|
| P1 (ataca) | `ninja_40` | 50 | 10 | 35 | — |
| P2 (defiende) | `retired_soldier` | 10 | 25 | 25 | 70 + (25 − 50)/10 × 15 = **32,5 %** |

Con la vida provisional de 500 (125 en el pecho, 60 en la cabeza): katana a
skill 50 → **45 de corte** por golpe sin bloquear, **11,25** si bloquea. Cada
parte aguanta ~2 golpes; el total, ~12. El pecho acumula 14,7 de stun por golpe
(tambaleo al 3.º) y la cabeza 29,4 (al 2.º). La armadura (`armoured_rags`, pecho
90 % de cobertura) aporta su `cut into stun` de 0,1 al aturdimiento, pero **hoy no
reduce el daño**: los bonus medidos son 0 y la tabla clase × material sigue en
Ghidra (`docs/m1-dano.md` §1).

## 3. Invariantes del test

`game/scripts/test_fighter.gd` (daño, bloqueo, vida, KO),
`game/scripts/test_feint.gd` (amago) y `game/scripts/test_body_parts.gd` (zonas
y stun), dentro de `re game -Test` (suites 7ª, 8ª y 9ª):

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
| brazo | el brazo que empuña destruido deja la skill de ataque a 0 (×1,0 medido); el izquierdo, factor 0,75 y **no** toca el ataque |
| velocidad | estómago 0,7 (medido), pierna 0,5 (provisional), las dos piernas se multiplican (0,25) |
| KO mult | la cabeza acumula el doble de stun que el pecho con el mismo golpe |
| toughness | `knockout mult` 1,0 a toughness 99 y 4,0 a toughness 1 (medido) |
| banderas | cabeza destruida → `severance` + `death` + fuera de combate; pierna/brazo → solo `severance`; pecho → `death` sin `severance` |
| stun | el stun del golpe es `cut × cut_into_stun × KO mult × knockout mult`; acumula, cruza el umbral y tambalea |
| tambaleo | dura 0,6 s (30 s × 0,02), gasta el stun que lo provoca; un aturdido **no puede bloquear** (chance 0) y al acabar vuelve a poder |
| recuperación | `tick()` baja el stun (`stun recovery rate`) y acaba a 0 |
| KO por stun | con vida de sobra, el segundo umbral deja `ko_by_stun` y `is_ko()`, **sin** vaciar la vida |
| reset | limpia daño por parte, banderas, stun, acumulado, tambaleo y KO |
| `STAGGER` | `interrupt()` corta la técnica en swing, no emite impacto, no se repite y cierra amago/cancelación |
| arena | rotación determinista de partes, `Damage.hit` de esa parte aplicado, HUD con parte y zonas, aturdido no bloquea ni con `B`, y el atacante aturdido ve su técnica interrumpida |

```bat
re game -Test        :: 9 suites, exit 0
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_fighter.gd    :: == LUCHADOR OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_feint.gd      :: == AMAGO OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_body_parts.gd :: == ZONAS OK ==
```

> **Si `damage.gd` cambia (v2 de Ghidra)**: los invariantes de vida/daño siguen
> valiendo sin tocar nada (comparan contra `Damage.hit().total`, no contra
> números). Lo único clavado a la fórmula actual de bloqueo son tres checks de
> `block_chance` (70 / 82 / 55), los mismos que ya tiene `test_damage.gd`: si el
> carril F cambia `block_chance`, hay que actualizar los dos ficheros. Ojo: este
> carril llama a `Damage.hit(weapon, armor, part, skill, consts)` y lee
> `damage.cut`; si v2 cambia la firma o esos campos, hay que adaptar
> `fighter.gd`/`test_body_parts.gd`.

## 4. Qué es provisional

| Provisional | Valor | Por qué no está medido | Qué lo cierra |
|---|---|---|---|
| `Fighter.PROVISIONAL_MAX_HP` | 500 | no hay HP global ni por parte en ningún CSV: Kenshi acumula daño por **parte** (`LOCATIONAL_DAMAGE`) y sangre. 500 se elige para que un golpe de katana (45 medido) no destruya el pecho y dispare `death` en el acto | Ghidra/`MedicalSystem`: cómo se acumula el daño por parte y cuándo se cae |
| `Fighter.PART_HP_FRACTION` | cabeza 0,12 · pecho 0,25 · estómago 0,18 · brazos 0,10 · piernas 0,125 | reparto entre partes: el FCS no lo trae (solo `bodypart degeneration rate`) | Ghidra: capacidad de daño por parte |
| `Fighter.PROVISIONAL_LEG_MOVE` | 0,5 | `type_16` da `affects move speed` = 0,0 en las piernas; el cojeo va por el estado del miembro / `collapse` | `MedicalSystem`: efecto real de una pierna herida en la velocidad |
| `Fighter.PROVISIONAL_KO_STUN_FACTOR` | 3 × (umbral 90) | no hay segunda constante de umbral en `type_27`; solo `stumble damage max` (40 × 0,75 = 30) | Ghidra: umbral real de KO por aturdimiento |
| `Fighter.PROVISIONAL_STAGGER_SCALE` | 0,02 (30 s → 0,6 s) | `knockout time base` = 30 s es la duración de un **KO**, no de un tambaleo | `MedicalSystem`: duración del tambaleo |
| `Fighter.PROVISIONAL_BLOCK_DAMAGE_MULT` | 0.25 (pasa el 25 %) | `GLOBAL CONSTANTS` no trae el factor de absorción del bloqueo | Ghidra: qué hace el motor al bloquear (¿reduce, anula, convierte en aturdimiento?) |
| `Fighter.PROVISIONAL_SKILL` | 10 | relleno para plantillas incompletas; no es un personaje medido | usar siempre una plantilla `STATS` (la arena ya lo hace) |
| luchadores de la demo | `ninja_40` vs `retired_soldier` | las skills son medidas; **elegir esos dos** es decisión de demo | tablas de personajes por facción (`CHARACTER` + `STATS`) |
| rotación de partes | `PART_CYCLE` de 7 zonas | no hay pesos de probabilidad de impacto en el FCS **ni** se localizó la elección de parte en el binario | Ghidra: `hit location` (formula-ghidra §8, top-10 #5) |
| stun del contundente | no entra (solo corte × `cut into stun`) | su vía parece ir por `knockout mult` pero no hay fórmula | `MedicalSystem`: `applyDamage` / `updateDamageState` |
| hit-stop | 100 ms | constante de diseño del M0 | nada: Kenshi no lo expone |
| `arena_model.FEINT_RECOVERY` | 0.25 s | Kenshi no expone cuánto cuesta amagar; 0.25 s es más corto que cualquier técnica de katana (0,69 s de `Cut left`) | Ghidra: si el amago consume la ventana de `hesitate`/`acceptable end time` o penaliza la siguiente técnica |
| pose del amago | vuelve a `idle` en el acto | no hay clip de amago: `bone_clip.gd` solo genera windup→impacto y las 44 técnicas son ataques/bloqueos/esquivas | un clip propio de amago (carril A / Blender), retimeado a la ventana |
| armadura sin efecto | resistencia 0 | bonus medidos 0 + tabla clase × material ausente | carril F: ya confirmó la estructura (armadura 0..0.9 / 0..0.8) y está aterrizando en `damage.gd` v2 |

Lo que **sí** se usa tal cual y no se tocó: `game/scripts/damage.gd` (ni su API),
`constants.json`, `weapons.json`, `armors.json`, `skills.json`,
`stat_presets.json`.

## 5. Qué falta

**De Ghidra (carril F):**
1. Orden de operaciones del daño y la tabla clase × material × calidad. La
   estructura **ya está confirmada** (topes efectivos 15/75, corte por skill,
   contundente por fuerza, armadura 0..0.9 / 0..0.8, perforante multiplica) y
   está aterrizando en `damage.gd` v2; este carril la hereda sin cambios porque
   solo llama a `Damage.hit()`.
2. Qué hace exactamente un bloqueo: si resta daño, lo anula o lo convierte en
   `cut into stun` (el `cut into stun` **ya se usa** para el aturdimiento; falta
   saber si el bloqueo también lo toca).
3. Vida/partes: cómo se acumula el daño por parte, cuánta aguanta cada una y
   cuándo se cae. `LOCATIONAL_DAMAGE` (9 partes exportadas: KO mult, muerte,
   amputación, afecta skills/movimiento) ya se consume, pero **la capacidad de
   daño por parte no está en el FCS**.
4. `stagger_ko`: el stun ya se acumula con `cut into stun` + `knockout mult` +
   `stumble damage max` + `stun recovery rate`, pero faltan **el umbral de KO por
   aturdimiento** y **la duración del tambaleo** (hoy escalados a mano, §4), y el
   stun del contundente.
5. `hit location`: qué parte se elige y con qué peso (no encontrado; hoy rota
   determinista).
6. `attack_slots` (`max num attack slots`, `extra attack slots`) para el 1 vs N.

**De `MedicalSystem` (bloque `0x140643xxx`–`0x140646xxx` en Ghidra):** es donde
están `applyDamage`, `updateDamageState` y `applyWearDamage`. De ahí tienen que
salir: la capacidad de daño por parte, el umbral y la duración del aturdimiento,
la elección de parte y la vía del contundente hacia el stun. Es el siguiente
paso exacto de `docs/m1-formula-ghidra.md` §10.4.

**De otros carriles:**
- Carril A: clip de amago (hoy la pose cae a `idle` en el acto) y, en la arena
  procedural (`arena.gd`, sin modelo), `C` sigue llamando a `can_cancel()`: allí
  no se conectó el amago porque esa arena es del carril A.
- Carril B: armaduras por slot con su cobertura real por parte; hoy el luchador
  lleva **una** pieza y se consulta su `coverage_groups`.
- Carril G: un selector de plantilla por personaje/facción en vez de dos ids
  fijos en `arena_model.gd`.

**Pendiente del amago (lo que hoy no existe):**
- **Castigar el amago**: la mecánica de Kenshi es que el rival *reacciona* al
  amago (abre guardia, se echa atrás) y eso se paga. Aquí P2 no reacciona: el
  amago solo cuesta 0,25 s de recuperación provisional. Necesita IA (carril
  futuro) y, si existe, el dato de reacción.
- Penalización real del amago (¿consume ventana? ¿retrasa la siguiente técnica?):
  no hay constante medida; ver §4.

**Fuera de alcance a propósito:** IA que ataque (P2 solo defiende), esquivas
(`is dodge`), derribos (`is prone`), heridas visuales/animaciones de dolor
(`ref.injury anims` / `ref.pain anim` de `type_16`) y sangrado
(`bleed rate`, sin fórmula).

## 6. Archivos

| Archivo | Cambio |
|---|---|
| `game/scripts/fighter.gd` | vida por parte, efectos de `type_16`, aturdimiento, `tick()`, `interrupt` de efectos, `take_hit(dmg, part)` |
| `game/scripts/attack_timeline.gd` | estado `STAGGER` + `interrupt()` (además de `FEINT`/`CANCELLED`) |
| `game/scripts/arena_model.gd` | partes en impacto/clash, rotación determinista, HUD de zonas y STUN, corte del atacante aturdido |
| `game/data/body_parts.json` | **nuevo**: partes y constantes de stun medidas (`type_16` + `type_27`) |
| `scripts/export_body_parts.py` | **nuevo**: exportador reproducible (`--dumps` para worktrees sin volcado) |
| `game/scripts/test_body_parts.gd` | **nuevo**: 112 checks de zonas, efectos y stun |
| `game/scripts/test_fighter.gd` | 48 checks (el KO por total ahora pega a extremidades para no caer por `death`) |
| `game/scripts/test_feint.gd` | 51 checks del amago (ventana, estados, 0 daño, integración con la arena) |
| `game/scripts/*.uid` | generados con `--headless --editor --quit` (como el resto) |
| `scripts/game.ps1` | `-Test` incluye `test_fighter.gd`, `test_feint.gd` y `test_body_parts.gd` (9 suites) |
| `docs/m2-combate.md` | este documento |
