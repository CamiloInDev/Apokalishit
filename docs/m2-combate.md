# M2 — combate jugable (mínimo con consecuencias)

> Estado: **conectado y testeado, con tres números provisionales**. El golpe ya
> hace algo: aplica `Damage.hit()` (modelo `hipotesis`, `docs/m1-dano.md`) al
> pecho del rival, la vida baja, el bloqueo es una **tirada** de
> `Damage.block_chance` con las skills medidas, y a 0 de vida hay KO con reinicio.
> Además **el amago ya existe**: `C` dentro de la ventana medida `[0, hesitate_s)`
> abandona la técnica sin golpe (estado `FEINT`), y fuera de ella no aborta nada.
> Lo que **no** está medido —la vida, cuánto absorbe un bloqueo y la recuperación
> del amago— va marcado como provisional en el código y aquí (ver §4).

## 1. Qué se conectó

| Pieza | Dónde | Dato que consume |
|---|---|---|
| Luchador (vida, skills, equipo) | `game/scripts/fighter.gd` | `weapons.json`, `armors.json`, `stat_presets.json`, `constants.json` |
| Daño al impacto | `fighter.take_hit(Damage.hit(...))` | curva 1→99 = 20→100, ×0.75, resistencia recortada |
| Bloqueo como tirada | `fighter.block_roll(attacker_skill, consts)` | base 70, +12 / −15 por 10 niveles |
| Daño que atraviesa un bloqueo | `Fighter.scale_damage()` | **provisional**: 25 % (no hay constante medida) |
| HUD con vida | `arena_model.gd` (`_refresh_hud`) | — |
| KO + reinicio | `arena_model.gd` (`_check_ko`, `_reset_round`) | — |
| **Amago** | `AttackTimeline.feint()` + `arena_model.try_feint()` | `hesitate_s` (amago medido) |
| **Cancelación (salida)** | `AttackTimeline.cancel()` | `cancel_after_s` (`acceptable end time`) |

Flujo por golpe (todo dentro de `arena_model.gd`, sin tocar `damage.gd`):

```
ESP → _new_attack()
        tirada: f2.block_roll(f1.attack_skill(), consts)      # Damage.block_chance
        tl.blocked = resultado                                # (o B, bloqueo forzado)

  C mientras t < hesitate_s → tl.feint() → FEINT: sin impacto, sin daño,
                              recuperación corta y vuelta a idle
  C después                → no aborta: el golpe sigue hasta su impacto

  si no bloquea:  impacto → Damage.hit(katana, armadura_p2, "chest", katana_p1)
                            → f2.take_hit(dict)               # vida −= total
  si bloquea:     clash    → mismo Damage.hit() escalado × 0.25
                            → f2.take_hit(dict)               # vida −= total × 0.25
                            → empujón visual (clash ya existía)

  vida <= 0 → KO (pose de caída), se congela y a los 2 s `reset()` de ambos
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

HUD (dos líneas):

```
P1 100/100     P2 55/100
Cut left | IMPACTO  -45.0  (P2 55/100)  t=0.551s
```

La segunda línea lleva la técnica, la fase (`windup`/`swing`/`recovery`/`clashed`/
`feint`), el daño aplicado, la vida resultante y la tirada de bloqueo de ese
golpe (`bloqueo rival 33%`). Al KO: `P2 KO  -  reinicio en 2 s` y después `reset`.

Amago en el HUD:

```
Cut left | AMAGO t=0.120s  (compromiso 0.344s, sin impacto ni dano)
Cut left | sin amago: comprometido en 0.344s (t=0.360s)      ← C llego tarde
amago recuperado  -  ESP para atacar                          ← al acabar la recuperacion
```

El amago suelta la pose a `idle` en el acto (no hay clip de amago propio, ver §5)
y bloquea el ataque siguiente durante `FEINT_RECOVERY` (0,25 s **provisional**).

Luchadores de la demo (skills de plantillas `STATS` **medidas**, no inventadas):

| | plantilla | katana | defence | bloqueo resultante |
|---|---|---|---|---|
| P1 (ataca) | `ninja_40` | 50 | 10 | — |
| P2 (defiende) | `retired_soldier` | 10 | 25 | 70 + (25 − 50)/10 × 15 = **32,5 %** |

Con la vida provisional de 100: katana a skill 50 → **45 de corte** por golpe sin
bloquear (3 golpes), **11,25** si bloquea (~9 golpes). La armadura
(`armoured_rags`, pecho 90 % de cobertura) está conectada pero **hoy no reduce
nada**, porque los bonus medidos son 0 y la tabla clase × material sigue en
Ghidra (`docs/m1-dano.md` §1).

## 3. Invariantes del test

`game/scripts/test_fighter.gd` (daño, bloqueo, vida, KO) y
`game/scripts/test_feint.gd` (amago), dentro de `re game -Test` (suites 7ª y 8ª):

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

```bat
re game -Test        :: 8 suites, exit 0
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_fighter.gd    :: == LUCHADOR OK ==
%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe ^
  --headless --path game -s scripts/test_feint.gd      :: == AMAGO OK ==
```

> **Si `damage.gd` cambia (v2 de Ghidra)**: los invariantes de vida/dano siguen
> valiendo sin tocar nada (comparan contra `Damage.hit().total`, no contra
> números). Lo único clavado a la fórmula actual de bloqueo son tres checks de
> `block_chance` (70 / 82 / 55), los mismos que ya tiene `test_damage.gd`: si el
> carril F cambia `block_chance`, hay que actualizar los dos ficheros.

## 4. Qué es provisional

| Provisional | Valor | Por qué no está medido | Qué lo cierra |
|---|---|---|---|
| `Fighter.PROVISIONAL_MAX_HP` | 100 | no hay HP global en ningún CSV: Kenshi lleva el daño por **parte** (`LOCATIONAL_DAMAGE`, `type_16`) y sangre | Ghidra: cómo se acumula el daño por parte y cuándo se cae; o usar la suma de partes como barra |
| `Fighter.PROVISIONAL_BLOCK_DAMAGE_MULT` | 0.25 (pasa el 25 %) | `GLOBAL CONSTANTS` no trae el factor de absorción del bloqueo | Ghidra: qué hace el motor al bloquear (¿reduce, anula, convierte en aturdimiento?) |
| `Fighter.PROVISIONAL_SKILL` | 10 | relleno para plantillas incompletas; no es un personaje medido | usar siempre una plantilla `STATS` (la arena ya lo hace) |
| luchadores de la demo | `ninja_40` vs `retired_soldier` | las skills son medidas; **elegir esos dos** es decisión de demo | tablas de personajes por facción (`CHARACTER` + `STATS`) |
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
   `cut into stun` (el campo `cut_into_stun` de `armors.json` está sin usar).
3. Vida/partes: cómo se combina `LOCATIONAL_DAMAGE` (11 partes, KO mult, muerte,
   afecta skills/movimiento) para sustituir la barra única.
4. `stagger_ko`: `knockout mult 1→99 = 4→1`, `knockout time base`,
   `stun recovery rate` → hoy el KO es binario y sin aturdimiento.
5. `attack_slots` (`max num attack slots`, `extra attack slots`) para el 1 vs N.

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
(`is dodge`), derribos (`is prone`) y muerte/amputación.

## 6. Archivos

| Archivo | Cambio |
|---|---|
| `game/scripts/fighter.gd` | **nuevo**: vida, skills, equipo, `take_hit`, `is_ko`, `reset`, `block_roll`, `scale_damage` |
| `game/scripts/test_fighter.gd` | **nuevo**: 48 checks de invariantes |
| `game/scripts/test_feint.gd` | **nuevo**: 51 checks del amago (ventana, estados, 0 daño, integración con la arena) |
| `game/scripts/fighter.gd.uid`, `test_fighter.gd.uid`, `test_feint.gd.uid` | **nuevos**: generados con `--headless --editor --quit` (como el resto de scripts) |
| `game/scripts/attack_timeline.gd` | estados `FEINT`/`CANCELLED`, señales `feinted`/`cancelled`, `commit_s()`, `feint_window()`, `can_feint()`, `feint()`, `cancel()` |
| `game/scripts/arena_model.gd` | impacto/clash con daño, tirada de bloqueo, HUD con vida, KO + reset, **amago con `C`** (`try_feint`, `FEINT_RECOVERY`) |
| `scripts/game.ps1` | `-Test` incluye `test_fighter.gd` y `test_feint.gd` (8 suites) |
| `docs/m2-combate.md` | este documento |
