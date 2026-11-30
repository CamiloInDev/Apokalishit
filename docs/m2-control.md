# M2 — control de P1: combate semiautomático (carril BR)

> Estado: **conectado y testeado** (suite `test_auto_combat.gd`, **99 checks**).
> P1 ya **pelea solo**, como en Kenshi: el jugador da **órdenes** (a quién
> atacar, dónde colocarse, retirarse) y el personaje se acerca, elige técnica
> por pesos, bloquea por su skill, amaga por su cuenta y encadena golpes a su
> cadencia. Antes la arena era un **banco de pruebas**: `ESP` = atacar, `C` =
> amagar, `B` = forzar el bloqueo del rival y P1 bloqueaba a mano. Eso no era el
> juego; el propio catálogo lo tenía anotado (`docs/mecanicas-catalogo.md`: "hoy
> el bloqueo es un interruptor del jugador; Kenshi lo tira por skill").
>
> Implementación: `game/scripts/player_controller.gd` (decisiones de P1, el
> equivalente de `enemy_ai.gd` para el jugador) y `game/scripts/walk_cycle.gd`
> (ciclo de caminar, carril BX; `walk_clip.gd` queda como envoltorio). La arena
> (`arena_model.gd`) solo **aplica** la decisión: mueve el `Node3D`, lanza el
> `AttackTimeline` y reproduce el clip.
> Lo que es **medido** y lo que es **diseño** va marcado en §3.

## 1. El modelo: órdenes, no golpes

```
jugador                          personaje (player_controller.gd)
───────                          ────────────────────────────────
1..N / click  fijar objetivo ──▶  apunta al rival y, al caer, rota al siguiente
TAB           siguiente      ──▶  (idem)
ESPACIO       atacar         ──▶  orden ATACAR: se acerca, golpea y encadena
F             mantener       ──▶  no avanza; ataca si el rival entra en alcance
R             retirarse      ──▶  se aleja hasta 3 m y deja de atacar
M             modo manual    ──▶  apaga el controlador (banco de pruebas)
```

La orden de partida es **ATACAR**: por eso, **sin pulsar nada**, P1 se acerca y
pelea. El jugador no pulsa "atacar" en cada golpe; solo cambia de objetivo o de
posición. La tecla `ESPACIO` sirve para **reenganchar** después de `F`/`R` (y en
el modo manual, para atacar a mano).

Lo que hace el controlador cada frame (`tick()`), en orden:

1. **manual** → no decide nada (modo depuración);
2. sin objetivo, KO, muerto, aturdido, brazo inutilizado → **guardia** / aviso;
3. orden `retirar` → se aleja hasta `RETREAT_DISTANCE_M` (no ataca);
4. orden `mantener` → no se mueve; ataca solo si el rival está en alcance;
5. orden `atacar`:
   - `distancia > alcance` → **acercarse** (paso) hasta el `standoff`;
   - `distancia ≤ alcance` y cooldown/retardo listos → **elegir técnica**
     (`TechniqueSelector` con los pesos `chance` medidos) y atacar;
   - si no, `espera` (recuperando).

Y en paralelo:

| Reacción | Cuándo | Cómo |
|---|---|---|
| **Bloqueo** | la escuadra arranca una técnica contra P1 | `Fighter.block_chance` × tirada del RNG del controlador (`resolve_block`) |
| **Amago** | decisión tomada al arrancar la técnica | `feint` de la facción; se suelta en `[0, hesitate_s)` |
| **Movimiento** | fuera de alcance, o retirada | línea recta, clip de paso (`walk_clip.gd`) |

El **bloqueo** ya no es una tecla ni el `block_roll` suelto de la arena: la
tirada la hace el controlador cuando `EnemyAI` decide atacar a P1 (antes se
tiraba siempre, sin dueño). La probabilidad es la **medida**
(`Damage.block_chance`: base 70, +12/−15 por 10 niveles); con las plantillas de
la demo P1 (defence 10) contra la escuadra (katana 10) sale **70 %**. Un P1
aturdido, KO o muerto no bloquea. `B` solo funciona en modo manual.

El **amago** usa el `feint` de la **doctrina de facción** (`world_theme.json` vía
`FactionProfile`, la misma cifra que expone `EnemyAI.feint_chance()`): P1 lleva
`cortocircuito` (60 %), elegida de demo porque su puente medido es
`flotsam_ninjas`, el mismo perfil de ninja del preset `ninja_40`. La decisión se
toma al **arrancar** la técnica y se ejecuta dentro de la ventana medida
`[0, hesitate_s)`; nunca después (pasado el compromiso el golpe sigue, §1.1 de
`docs/m2-combate.md`). Un amago hace **0 de daño** y tiene su recuperación corta
(`FEINT_RECOVERY` = 0,25 s, provisional): el controlador **no** encadena otra
técnica durante ella.

## 2. Teclas

| Tecla | Acción |
|---|---|
| `1`…`9` / **click** | fijar objetivo (el rival en pie de ese índice; el click elige el más cercano al puntero) |
| `TAB` | siguiente objetivo en pie |
| `ESPACIO` | **atacar** al objetivo (enganchar; también sale del modo manual) |
| `F` | **mantener posición** (no avanza; ataca en alcance y bloquea) |
| `R` | **retirarse** hasta 3 m (deja de atacar; `ESPACIO` vuelve) |
| `M` | **modo manual** de depuración (`ESP` ataca, `C` amaga, `B` fuerza el bloqueo de P2). Apagado por defecto; el HUD lo anuncia |
| `H` | tratar a P1 (venda si sangra / botiquín en la parte más dañada) — **sin cambios** |
| `G` | recoger el botín pendiente — **sin cambios** |
| `T` | saludar al objetivo (diálogo) — **sin cambios** |
| `ESC` | salir |

`F`, `R`, `M` y `TAB` son acciones nuevas del `InputMap` (`hold_position`,
`retreat_p1`, `manual_mode`, `next_target`) en `game/project.godot`; los dígitos
se leen como teclas crudas. `ESPACIO` sigue siendo `attack_p1` y `C`
`cancel_p1`, así que el modo manual y los tests antiguos siguen funcionando.

`click`: no hay rayos ni colisión; se proyecta la posición de cada rival a
pantalla y se elige el más cercano al puntero (radio 140 px). Es lo que se
espera al pinchar un muñeco, y no añade física.

## 3. Qué es medido y qué es diseño

**MEDIDO** (sale de las tablas, no de este carril):

| Pieza | Dato |
|---|---|
| alcance | `Damage.reach_m` = `0.05 × length` → katana 21 = **1,05 m** |
| bloqueo | `Damage.block_chance` (base 70, +12 / −15 por 10 niveles) |
| ventana de amago | `[0, hesitate_s)` (`anim hesitate point`) |
| técnica | `TechniqueSelector`: filtros de arma/distancia/skill y pesos `chance` del FCS |
| duración del golpe | `playback_s` de la técnica (duración real de la animación) |
| probabilidad de amago | `feint` de la doctrina de facción (`world_theme.json`) |
| cadencia base | `playback_s` + margen (abajo, diseño) |

**DISEÑO / PROVISIONAL** (marcado en el código):

| Constante | Valor | Por qué |
|---|---|---|
| `DECISION_DELAY_MIN_S` / `MAX` | 0,15–0,35 s **con semilla** | retardo de decisión entre golpes: el motor encadena por su propia línea de tiempo y no expone un tiempo de reacción de PNJ. Es lo que se añade sobre el `playback_s` |
| `COOLDOWN_MARGIN_S` | 0,20 s | mismo margen que `EnemyAI` |
| `APPROACH_SPEED_MPS` | 1,6 m/s | no hay locomoción de PNJ en el FCS; se escala por `move_speed_factor()` |
| `RETREAT_SPEED_MPS` | 1,9 m/s | mayor que la de la escuadra (1,6) para poder **desengancharse** |
| `RETREAT_DISTANCE_M` | 3,0 m | radio de retirada |
| `MIN_SEPARATION_M` | 0,55 m | que el jugador no atraviese al rival (no hay colisión física) |
| `standoff` | `0,8 × alcance` (0,84 m) | misma fracción que la escuadra (`ENEMY_STANDOFF_FRACTION`); la técnica golpea con el alcance medido |
| facción de P1 | `cortocircuito` | elección de demo (no hay facción de jugador en el modelo) |
| `FEINT_AT_LO` / `HI` | 0,10–0,90 de `hesitate_s` | dónde se suelta el amago dentro de la ventana |
| `FEINT_RECOVERY` | 0,25 s | recuperación corta tras amagar (ya existía) |

### 3.1 Cadencia medida (suite)

Con la katana de la demo, sin input y con el objetivo en alcance
(`test_auto_combat.gd`):

```
10 s de juego a 1/60 s -> 6 ataques, 5 bloqueos, 2 amagos, 64.1 de daño al objetivo
cadencia media entre golpes: 1.513 s   (rango aceptado por la suite: 0.70-2.50)
```

Es decir **~0,66 golpes/s** por luchador: `playback_s` (0,69–0,80 s) + 0,20 de
margen + 0,15–0,35 de retardo + la recuperación de los amagos y el hit-stop. Con
el amago forzado al 100 %: 7 ataques y 5 amagos en 12 s, **todos** dentro de la
ventana (`fuera: 0`). El rango 0,70–2,50 es ancho a propósito para no atar la
suite a un clip concreto.

## 4. Ciclo de caminar (`walk_cycle.gd`, carril BX)

**No hay clip de caminar medido.** Kenshi guarda 564 animaciones y el volcado
solo mide las de katana (ataques y bloqueos): no hay ninguna de locomoción
(`docs/referencia-kenshi.md`, `docs/anim-mods.md`). El ciclo es **DISEÑO**; lo
único medido es la geometría del rig (fémur 0.43 + tibia 0.42 = 0.85 m, tobillo
0.10 m, cadera 0.95 m). Detalle completo y números: **`docs/m0-caminar.md`**.

Para que **no patine**, la zancada fija la velocidad de la fase y el pie de
apoyo retrocede en el esqueleto exactamente lo que avanza el cuerpo:

```
CYCLE_M = 2 × STEP_M = 1.40 m  (andar; 2.10 m al correr)
fase   += delta × velocidad / CYCLE_M
pie de apoyo: +paso/2 → −paso/2, LINEAL durante el apoyo
```

La arena reproduce el clip por **fase** (`seek`), no por `speed_scale`; el
`PlayerController` decide cuándo se anda y expone la cadencia
(`velocidad / zancada`). Al pararse vuelve a `idle` con mezcla de 0.15 s y la
fase se congela. Medido en la suite nueva: **deriva 0.1 mm** (tope 3 cm),
**pie libre 0.094 m**, **bucle 0.000°**, **pop 1.9 °/frame**.

La pierna se resuelve con IK analítico de 2 huesos (la idea de
`clip_fit._solve_leg`), el pie va plano y el brazo derecho (la katana) lleva el
codo más doblado para que la hoja no arrastre. Dos perfiles con la misma lógica:
`walk` (paso 0.70 m, apoyo 50 %) y `run` (paso 1.05 m, apoyo 40 %, con 10 % de
vuelo por paso). El juego usa `walk` porque se acerca a 1.6 m/s (1.14 ciclos/s).

Límites: sin IK de punta/talón (pie plano), sin terreno irregular, sin giros
resueltos (el pie pivota) y solo P1 (la escuadra sigue moviéndose sin clip).

## 5. HUD

La primera línea es nueva y resume el control; el resto es el HUD de siempre
(`docs/m2-combate.md` §2):

```
P1 control: AUTO  ·  orden ATACAR  ·  objetivo P2-1  ·  distancia 0.84 m  ·  accion: golpea Cut left [lateral]  ·  cadencia 1.05 s
P1 150/150     P2 4/4  slots 1
P2 objetivo: P2-1  sangre 138/150  -2.4/s
...
```

- **modo**: `AUTO` / `MANUAL`;
- **orden**: `ATACAR` / `MANTENER` / `RETIRAR`;
- **objetivo**: la etiqueta del rival actual (cambia con `TAB`, `1..N`, click o
  al caer);
- **distancia** al objetivo (solo en AUTO);
- **acción**: lo que está haciendo P1 *ahora* — `prepara/golpea/recupera
  <técnica> [clip]`, `AMAGO <técnica>`, `clash`, `bloqueo (70 %)`, `andando
  (fase 43 %)`, `acercarse fuera de alcance (…)`, `mantener posición`,
  `retirarse a 3.0 m (…)`, `aturdido 0.6 s` o `libre (ESP ataca, C amaga…)` en
  manual;
- **cadencia**: media entre golpes lanzados desde que empezó la ronda;
- la línea de estado (`status`) sigue contando impactos, bloqueos, tratamientos,
  botín y el saludo de `T`.

## 6. Verificación

```bat
re.cmd game -Test
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" `
  --headless --path game -s scripts/test_auto_combat.gd
:: == CONTROL AUTOMATICO OK ==  (99 checks)

& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" `
  --headless --path game -s scripts/test_walk_cycle.gd
:: == CAMINAR OK ==  (138 checks; ver docs/m0-caminar.md)
```

`test_auto_combat.gd` cubre, con el reloj a 1/60 s y **sin teclas** salvo cuando
una prueba pulsa una:

| Bloque | Qué comprueba |
|---|---|
| controlador suelto | orden por defecto ATACAR, manual apagado, selector y RNG propios; sin objetivo → guardia y 0 ataques; fuera de alcance → acercarse con el alcance medido; en alcance → técnica; bloqueo ~70 % y 0 % contra skill 99; aturdido no bloquea; amago de facción y dentro de la ventana |
| pelea automática | sin input: ≥ 3 golpes en 10 s (**6**), daño real (**64.1**), bloqueos sin pulsar (**5**), distancia mínima > 0,5 m (0,90), cadencia en rango (**1,51 s**), solo acciones conocidas; se acerca desde lejos; amagos dentro de la ventana y ninguno con probabilidad 0 |
| órdenes | `F` no avanza; `R` aumenta la distancia hasta 3 m y no ataca; `ESPACIO` reengancha y vuelve a atacar |
| objetivos | `TAB`, tecla `1`, rotación al caer, el controlador hereda el objetivo, no se puede fijar un caído, HUD vivos/total |
| manual | `M` enciende/apaga; en manual no hay ataques automáticos y `ESP` ataca a mano; al volver a AUTO vuelve a pelear |
| paso | 12 tracks, bucle lineal, dos pasos por ciclo, amplitud = zancada, pierna de apoyo recta, un ciclo = `CYCLE_M`, fase de vuelta, contrafase de piernas/brazos, bob simétrico, el `AnimationPlayer` reproduce `walk` |

Suites que se adaptaron al modelo nuevo: **ninguna hizo falta**. `test_feint`
necesitó que `_p1_free()` **no** contara `FEINT` (el controlador encadenaba otra
técnica durante la recuperación del amago y había daño); `test_squad_arena`,
`test_clip_selector` y `test_soak_arena` siguen pasando sin cambios. El golpe
automático se marca con `p1_auto_swing` y solo cobra si el rival está **en
alcance** en el impacto: así P1 no pega desde 1,8 m (las llamadas manuales de
los tests no cambian, a propósito).

> **Para `scripts/game.ps1`** (no se edita desde este carril): añadir
> `'test_auto_combat.gd'` a la lista de suites. La suite 35 (`test_text_pack`)
> comprueba que no falte ninguna, así que hasta entonces esa comprobación falla.

## 7. Qué falta

- **Pathfinding / navmesh**: se mueve en línea recta; sin obstáculos, esquinas ni
  formación. Una orden de "ve a X" (punto del suelo) no existe todavía.
- **Órdenes de escuadra**: P1 manda sobre sí mismo; no hay "atacad ese", "en
  formación", "cubridme" ni huida de grupo (necesita el enum `AI_TASK`, sin
  tabla, y estado de mundo: `docs/m2-ia.md` §9.5).
- **Objetivo táctico**: no elige al rival más peligroso ni flanquea; el objetivo
  es el que fija el jugador y el que entra al caer.
- **Esquiva y cambio de arma**: el catálogo tiene 4 técnicas de esquiva y el
  equipo está instanciado, pero el controlador no las usa ni cambia de arma.
- **La escuadra no amaga ni camina con clip**: `EnemyAI.feint_chance()` se
  expone pero `EnemyAI` no ejecuta amagos, y los miembros se deslizan (no hay
  clip de caminar para ellos). Este carril solo lo cableó en P1.
- **IK de pies**: el ciclo de caminar no se adapta al terreno (pie plano; ver
  `docs/m0-caminar.md` §5).
- **`attack_slots` de P1**: el modelo tiene un solo jugador, así que no se
  aplica; los slots se respetan en la escuadra (`attack_slots` de la raza).
- **HUD/UI de órdenes**: no hay botones ni selección con el ratón sobre un panel;
  las órdenes son teclas y el click fija objetivo.
