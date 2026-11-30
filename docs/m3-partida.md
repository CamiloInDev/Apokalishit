# M3 — modo partida: empezar solo y sin nada

> Carril **BO**. Estado: **jugable headless y con teclado**. La capa de partida va
> **por encima** de la arena: no reescribe `arena_model.gd` ni el combate.
> Todo lo que no está medido va marcado como **hipótesis** o **diseño** aquí y en
> el código. Fecha: 2026-11-30.

## 1. Qué es

Un bucle de partida mínimo para el mundo colombiano de La Pausa (año 61):

```
new_run.tscn (elige origen)
        │  RunState.pending
        ▼
camp.tscn  ── tecla 5 ──▶  arena_model.tscn (instanciada dentro del campamento)
   ▲                                    │
   └──── fin de pelea: botín al baúl, heridas, día +1, noche ────┘
```

- La **arena es la misma** (`game/scenes/arena_model.tscn`): escuadra del
  árbitro, slots, IA, botín, tratamiento, HUD. El campamento solo le pasa el
  equipo y la condición del activo y lee el resultado.
- La **partida** es nueva: `game/scripts/run_state.gd` (estado y guardado),
  `game/scripts/run_loop.gd` (acciones del bucle), `game/scripts/camp.gd` y
  `game/scripts/new_run.gd` (pantallas) y `game/data/origins.json` (datos).
- Los **luchadores no se duplican**: siguen siendo `Fighter` y se guardan con
  `GameState` (`run_v1` solo guarda el sobre de la partida).

## 2. Cómo se abre

Hoy, sin tocar `scripts/game.ps1`:

```bat
:: editor
re game
:: pantalla de origen (elige y empieza)
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64.exe" --path game scenes/new_run.tscn
:: campamento directo (crea "Sin nada")
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64.exe" --path game scenes/camp.tscn
:: campamento con un origen concreto
& "...\Godot_v4.7.2-stable_win64.exe" --path game scenes/camp.tscn -- --origin=deudor
```

**Lo que falta en el lanzador** (no se tocó por regla del carril): añadir
`[switch]$Camp` a `scripts/game.ps1` y, dentro de `if ($Play)`, una rama

```powershell
if ($Camp) {
    $list += "scenes/new_run.tscn"
} elseif ($AB) { ... }
```

para tener `re game -Camp` y `re game -Camp -- --origin=chatarrero`. Además hay
que añadir `test_run_state.gd` a la lista de suites de `re game -Test` (hoy la
suite `test_text_pack.gd` avisa de que hay una suite fuera del lanzador: es la
nueva, a propósito).

## 3. Los tres orígenes

Datos en `game/data/origins.json`; texto propio, sin nada de Kenshi.

| Origen | Dinero | Equipo | Reputación | Recluta de | Primera pelea |
|---|---|---|---|---|---|
| **Sin nada** | $0 | sin arma, sin armadura | — | La Banda del Sur (`arco_quemado`) | «Dos que cobran peaje en el paso» (`guardia_del_llano`, set 20) |
| **Deudor** | $50 | machete gastado (`flesh_cleaver`), sin armadura | La Contaduría −35, La Banda del Sur +10 | Los Salineros (`los_salineros`) | «El cobrador de La Contaduría» (`la_contaduria`, set 30) |
| **Chatarrero** | $120 | barra de hierro (`iron_stick`), pantalón gastado (`worn_out_shorts`) | — | Los Fundidores (`los_fundidores`) | «Los que defienden el derrumbe» (`los_fundidores`, set 25) |

- **Sin nada** es el inicio que pidió el usuario: solo, sin arma, sin armadura y
  con $0. Los tres orígenes comparten la plantilla medida `30` (katana/blunt/
  defensa 30); lo que cambia es lo que traen encima y a quién deben. Con los
  puños el daño desnudo del motor es un suelo de ~2.7 bruto, así que **la
  primera pelea se pierde casi siempre**: por eso la arena paga una **bolsa**
  aunque se pierda (§5) y con ella se compra la primera barra
  (`iron_stick`, $50).
- **Deudor** y **Chatarrero** ya salen con un arma que pega y ganan su primer
  1 contra 1; la diferencia es la reputación, el dinero y el recluta de otra
  facción.
- **Chatarrero** trae una **prótesis de chatarra** (`left_arm`) pendiente de
  instalar: se guarda en `RunState.prosthetics`, el HUD la lista con la tecla
  `9` y, al instalarla (§4.1), el brazo amputado pasa a llevar
  `scrap_left_arm` con su capacidad y su penalización. El `id` del origen
  (`scrap_prosthetic`) **no está en `prosthetics.json`**: se resuelve a la pieza
  de chatarra de su parte y el HUD pinta el id resuelto.

Cada origen fija `start_money`, `gear`, `reputation`, `roster`, `prosthetics` y
`first_fight`. `first_fight.enemy_quality` (0–100) es la calidad del set de la
escuadra en el primer combate; **sube 4 por día** (diseño de progresión).

## 4. Teclas del campamento

| Tecla | Acción |
|---|---|
| `1` | **vender** todo el botín del baúl con el precio de venta de `Economy` |
| `2` | **comprar**: abre la tienda (puesto propio + listas medidas del pueblo); `1..9` compra, `ESC` vuelve |
| `3` | **tratar** al activo: venda si sangra, botiquín en la parte más dañada (`Fighter.apply_treatment`) |
| `4` | **reclutar**: abre la oferta del NPC neutral; `1` paga y entra, `ESC` cancela |
| `5` | **pelear**: instancia la arena con tu equipo y tu condición |
| `6` | **guardar** (`user://run.json` + un archivo por luchador) |
| `7` | **cargar** la última partida |
| `8` | **viajar**: 4..6 destinos medidos; gasta días y tira encuentro |
| `9` | **prótesis**: instala una del origen o del baúl en el miembro amputado (§4.1) |
| `T` | **hablar** con la facción del pueblo (diálogo medido, opciones filtradas) |
| `ESC` | cierra el modo abierto; en el campamento, sale |

En la pelea mandan las teclas de la arena (`ESP` atacar, `C` amagar, `B`
bloqueo forzado, `H` tratar, `G` recoger, `T` saludar, `ESC` no sale: la pelea
la cierra el resultado).

### 4.1 Prótesis: tecla `9`

La tecla `9` abre la lista de prótesis **instalables**: las que el origen dejó
pendientes (`RunState.prosthetics`) y las que están en el **baúl**. `1..N` la
instala en el activo; `ESC` vuelve.

Reglas (las aplica `Fighter.attach_prosthetic`, no se reimplementan):

- **solo en un miembro amputado** (`is_severed`): en una parte sana se rechaza
  con `parte sana: no se instala una prótesis en …`;
- **`engineer` mínimo** de la pieza (`requires_skill.level`); si no llega, el
  mensaje dice `ingenieria insuficiente: <id> pide 25 y hay 10`;
- **una por parte**: si ya lleva, hay que quitarla antes (`detach_prosthetic`);
- **lado correcto**: una prótesis de `right_arm` no entra en `left_arm`.

Al instalarla, la pieza **sale** de la lista del origen o del baúl (una unidad),
el miembro gana capacidad (`hp_bonus`: chatarra ×1.5), su daño vuelve a 0 y la
penalización entra en `effective_skill` (`skill_penalty`, solo skills físicas),
`strength_stat` y `move_speed_factor` (`move_factor`; la chatarra de pierna es
×0.85, así que con ella se puede andar). El HUD pinta las **prótesis activas por
parte** con su penalización y, aparte, las pendientes.

La instalación **viaja en el guardado** (va en `combat.prosthetics` de
`GameState` v2): al cargar sigue puesta, con su capacidad y su penalización. Si
un golpe destruye la prótesis, la pieza se pierde y el miembro vuelve a muñón
(regla ya existente de `fighter.gd`).

Nota de datos: el origen guarda `scrap_prosthetic`, que **no existe** en
`game/data/prosthetics.json`; `RunLoop.prosthetic_id_for` lo resuelve a la pieza
de chatarra de su `slot` (puente de código, no de dato). El validador de
orígenes solo exige `slot`, `id`, `name`, `bonus == 0` y `pending`.

## 5. Qué pasa al terminar una pelea

1. Se traslada **todo** el inventario de **todos** los luchadores al baúl común
   (la arena recoge el botín automáticamente en el activo).
2. Se cuenta la pelea (`battles`, `won`/`lost`) y se paga la **bolsa**: $120 por
   ganar y $50 por perder (diseño; sin ella, "Sin nada" no podría comprar su
   primera arma).
3. Las **heridas son persistentes**: la condición vive en el `Fighter` (vida por
   parte, sangre, amputaciones) y viaja al guardado por `GameState` v2.
4. **Si el activo MUERE** (bandera `death` de pecho/cabeza/estómago): fin de
   partida con resumen de días, peleas y muertes. No hay relevo para un muerto.
5. Si solo quedó **KO**: sube el día y se descansa la noche. Si hay un recluta
   sano, antes de cerrar la pelea **entra como relevo** (ver §7).
6. **Noche**: cada parte dañada cura un pase de botiquín (`heal rate mult` 0.25
   de su capacidad), se cierra el sangrado, se despierta el KO y la sangre sube
   al umbral. Un muerto no se toca. Un miembro **amputado en la pelea** se
   **cose** en el campamento: vuelve al servicio con el 99 % de su capacidad
   dañada (un golpe lo rompe otra vez). Es un apaño mientras no se instale una
   prótesis (tecla `9`, §4.1).

El dinero del **botín** no se cobra solo al ganar: el botín entra al baúl y se
convierte en dinero con la tecla `1` del campamento (precio de venta de
`Economy`). Así se ve el valor de cada drop y se puede elegir qué llevar. La
**bolsa** sí entra en el acto.

## 6. Medido vs. supuesto

| Pieza | Origen | Estado |
|---|---|---|
| Daño, bloqueo, vida por parte, sangre, KO, stun, tratamientos | `damage.gd` / `fighter.gd` | **medido** (M1/M2, ver `docs/m1-dano.md`, `docs/m2-combate.md`) |
| Equipo inicial y precios base | `weapons.json`, `armors.json`, `economy.json` | **medido** |
| Precio de compra/venta del campamento | `Economy.price` | medido con **supuestos marcados** en `economy.gd` (spread, jitter, relación) |
| Skills de P1 y reclutas | `stat_presets.json` | **medido** |
| Facciones, roles y voz del recluta | `world_theme.json`, `world_text.json` | propio (M3) |
| Calidad del set enemigo por día (+4) | — | **diseño** (no hay progresión en el volcado) |
| Rivales por día (1 → 2 → 3 → 4) y plantilla (`15` → `30` → `retired_soldier`) | `stat_presets.json` | plantillas **medidas**, reparto por día **diseño** |
| Bolsa por pelear ($120 / $50) | — | **diseño**: la arena de La Pausa es un invento del modo partida |
| Comprar un arma/armadura la equipa | `Fighter.equip_from_inventory` | comportamiento de demo (no hay tecla de equipar) |
| Precio de recluta | base del rol | **hipótesis**: no hay campo de contratación en el FCS; se suma el valor de compra del equipo, que sí es de `Economy` |
| Una noche = un pase de botiquín por parte | `heal rate mult` 0.25 medido; la duración es **diseño** |
| Cosido de campaña de un miembro amputado | — | **diseño**: si no hay prótesis instalada, el miembro vuelve al 99 % de daño |
| Relevo al caer el activo | — | **diseño**, porque la arena no tiene aliados simultáneos |
| Prótesis: catálogo, capacidad, penalización y skill | `prosthetics.json` | **medido/derivado** (carril BP); instalarlas en campaña es de este carril |
| Id del origen `scrap_prosthetic` | — | **puente**: no está en el catálogo; se resuelve a la chatarra de su parte |

## 7. Roster, relevos y límites

- Tope de roster: **4** (P1 + 3 reclutas), `RunState.ROSTER_CAP`. Es un tope de
  demo, no un dato.
- Los reclutas son `Fighter` reales con preset medido, arma/armadura del rol y
  facción del tema (`set_faction` **sin** pisar el preset del rol).
- En la arena **no hay aliados simultáneos**: pelea el activo y, si cae KO, entra
  un recluta sano ocupando el slot `p1` (el caído queda en el roster como
  reserva herida). Si el activo muere, la partida se cierra aunque queden
  reclutas.
- La **escuadra enemiga** sale de `arena_model.tscn`
  (`berserkers`/`default`), pero el modo partida **la recorta y la escala**:
  día 1 pelea **1** rival con plantilla `15` y set 20; cada 2 días entra uno más
  (tope 4) y la plantilla sube a `30` y luego a `retired_soldier`. El origen
  propone `first_fight.faction`, pero la arena no expone un hook para cambiar de
  facción: la etiqueta se muestra y el resto es diseño.
- **Equipo comprado = equipo puesto**: al comprar un arma mejor (o la primera)
  o una armadura de un slot vacío, el activo se la queda
  (`Fighter.equip_from_inventory`). No hay tecla de equipar; el baúl es para
  vender. `RunLoop.equip_from_stash()` queda como API para el siguiente carril.
- **Sin movimiento libre ni mapa**: el "mundo" es el campamento y la arena.
- **Sin hambre, XP, sed ni moral**. Las **prótesis sí se juegan**: se instalan
  con la tecla `9` en un miembro amputado (§4.1) y su penalización entra en las
  skills y en el movimiento.
- Sin peso máximo en el baúl: Kenshi tiene `encumbrance` y no está en el volcado;
  el peso se calcula y se muestra (`Fighter.item_weight`) pero no limita.
- El maniquí lleva la katana del `.glb` aunque vayas desarmado: el modelo no
  cambia el arma por código.
- La pantalla de campamento usa el rig de la arena (misma cámara y luz) y una
  "fogata" geométrica; no es arte final.

## 8. Guardado `run_v1`

```
user://run.json          sobre de la partida (versión "run_v1")
user://run.p1.json       luchador del slot p1   (GameState v2: personaje + combate)
user://run.r1.json       luchador del slot r1   (idem)
```

- El sobre guarda: versión, `created`, semilla, origen, día, dinero, cuentas de
  pelea, reputación, baúl, prótesis, roster (slot, nombre, rol, facción, preset,
  día de alta, precio pagado), diario y última pelea.
- **Cada luchador** va en su archivo por `GameState.save()` (v2: equipo,
  inventario y condición de combate). No se duplica la lógica de `game_state.gd`.
- **Validación entera antes de construir nada**: JSON corrupto o vacío, versión
  distinta de `run_v1`, roster vacío o sin `p1` primero, dinero/día/cantidades
  fuera de rango, prótesis con parte desconocida o falta el archivo de un
  luchador → `{ok:false, error, message}` y **no se devuelve partida**.
- `created` se conserva al re-guardar. `RunState.clear()` borra el sobre y los
  archivos de los luchadores.

## 9. Tests

```bat
:: suite nueva (252 checks)
& "%USERPROFILE%\rea-tools\godot\...console.exe" --headless --path game -s scripts/test_run_state.gd

:: campamento headless (sin errores, exit 0)
& "...\...console.exe" --headless --path game --quit-after 240 scenes/camp.tscn

:: pantalla de origen
& "...\...console.exe" --headless --path game --quit-after 120 scenes/new_run.tscn
```

Cubre: los 3 orígenes y su validación contra las tablas; dinero/gear/roster
inicial; prótesis pendiente (y la instalación con `9`, en `test_integration`);
ida/vuelta del guardado y doble pasada; siete
casos de JSON corrupto/ inválido; venta y compra con precios de `Economy`
(incluido el autoequipado y `equip_from_stash`); reclutamiento (paga/no paga,
determinista, tope, relevo al caer el activo); tratamiento venda/botiquín; fin de pelea (botín al baúl,
bolsa, día +1, heridas persistentes, noche); muerte de P1 con resumen;
`battle_setup` (rivales, plantilla y set por día); y la escena del campamento
montando la arena, recortando la escuadra y cerrando la partida al morir el
activo.

**Nombre para el lanzador:** `test_run_state.gd` (suite 40). La instalación de
prótesis en campaña se cubre en `test_integration.gd` (50 checks del bloque de
prótesis: éxito, parte sana, `engineer` corto, pieza que desaparece del baúl,
penalización en `effective_skill`/`move_speed_factor`, HUD del campamento y
round-trip de guardado).

## 10. Siguiente

1. **Facciones y escuadras**: composición por miembro de `squads.json` en la
   arena (hoy los rivales son clones del rol).
2. **Aliados simultáneos** en la arena (hoy son relevos) y facción enemiga
   elegible por origen/día.
3. **Consumir comida/hambre** y que la reputación mueva precios y
   disponibilidad del campamento.
4. **Mundo**: mover el campamento por las 403 colocaciones medidas
   (`world_positions.json`) y que las peleas salgan de la zona.
