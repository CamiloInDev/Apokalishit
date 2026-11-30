# M3 · La plaza jugable: un sitio 3D donde estar

> Carril **CB**. Estado: **jugable con teclado y con suite headless** (89 checks).
> Escena `game/scenes/plaza.tscn` + `game/scripts/plaza.gd`. No hay mundo
> abierto: es **un sitio pequeño** (64 × 64 m) con gente, una tienda y un
> encuentro. Lo que no está medido va marcado como **diseño**.
> Fecha: 2026-11-29.

![Llegada a la plaza](hojas/plaza-01-llegada.png)

## 1. Qué se ve

**Quebrada Verde** (El Bajo Monte, La Pausa año 61), un puesto de trueque de
**La Banda del Sur** en un cruce de trocha:

- **Terreno de 64 × 64 m** con tres materiales: **pasto** en el borde, **tierra
  apisonada** en la plaza y **arena** en el descampado del encuentro.
- **Dos casas** (una de una planta y otra de dos) con el **techo de zinc**
  galvanizado, la **tienda** (`mercado`) con **toldo a rayas** rojo y crema,
  postes y un cartel con el nombre del sitio.
- **Bidones**, **cajas de madera**, una **cerca** de tres tramos, dos faroles,
  un banco y arbustos.
- **P1** (el maniquí propio de 20 huesos) que **anda y corre** con el
  `WalkCycle`, con colisión de cápsula contra el suelo, las casas, la cerca y
  los NPC.
- **Tres NPC quietos**: Ña Rosa y El Tuerto (La Banda del Sur) y Marta de La
  Chagra (Los Tóxicos). Al acercarte y pulsar `T` saludan con el grafo medido y
  la frase del pack propio.
- Una **avanzada de Los Tóxicos** en la arena del borde: al entrar en el círculo
  se dispara **una vez** una pelea con la misma escuadra que usaría `Travel`.
  Al terminar se vuelve a la plaza con el botín en el baúl y las heridas en el
  cuerpo.

| Vista | Hoja |
|---|---|
| Llegada, con el HUD y el cartel | `docs/hojas/plaza-01-llegada.png` |
| La tienda y el toldo | `docs/hojas/plaza-02-tienda.png` |
| Las casas y la cerca | `docs/hojas/plaza-03-casas.png` |
| La arena del borde (bandera roja) | `docs/hojas/plaza-04-arena.png` |

Las capturas se regeneran con:

```bat
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --path game -s scripts/plaza_shots.gd
```

Escriben en `game/shots/` (ignorado); las hojas de `docs/hojas/` se copian de
ahí.

## 2. Teclas

| Tecla | Acción |
|---|---|
| `WASD` / flechas | mover a P1 (relativo a la cámara 3/4) |
| `Shift` | correr (perfil `run` de `WalkCycle`) |
| `T` | hablar con el NPC más cercano (radio 2,6 m) |
| `ESC` | salir de la plaza (o de la pelea, con las teclas de la arena) |

El HUD pinta nombre del sitio, región, facción, día, dinero, vida, sangre, la
ayuda de teclas, el aviso de `T`, la frase del saludo y el estado del encuentro.

## 3. Terreno: por qué NO se instaló Terrain3D

Se evaluó **Terrain3D** (MIT, GDExtension). Se descartó **para este carril**:

- es una **extensión nativa** (`.dll`/`.so`) que hay que compilar o bajar por
  plataforma, y la importación headless del proyecto (las 51 suites) no debe
  depender de que el binario cargue;
- el sitio es **plano y de 64 × 64 m**: un `PlaneMesh` con tres materiales
  resuelve el requisito sin coste de importación;
- el terreno con altura, splatmaps y colisión de altura queda para un carril
  propio.

El suelo es un `StaticBody3D` con una caja de 64 × 0,5 × 64 m (capa 1) y cuatro
paredes de borde invisibles. Las tres capas visuales son `PlaneMesh` con
materiales procedurales (`NoiseTexture2D` como textura de grano):

| Capa | Material | Tamaño | Centro |
|---|---|---|---|
| pasto | verde oliva | 64 × 64 m | (0, 0) |
| tierra | marrón | 24 × 24 m | (0, 0) |
| arena | ocre | 15 × 15 m | (14, 14) |

**Diseño**, no dato medido: los tamaños y el reparto.

## 4. Assets y licencia

Se usa el **Low Poly City Kit de kkyqr**, **CC0 1.0** (dominio público,
atribución opcional):

- Repositorio: <https://github.com/kayquer/kit-cidade-lowpoly>
- Licencia: <https://github.com/kayquer/kit-cidade-lowpoly/blob/main/LICENSE>
- Son 129 `.glb` low-poly, colores planos y sin texturas; el frente del modelo
  ya es **−Z** de glTF y la base está a `y = 0`.

Piezas copiadas a `game/assets/models/plaza/` (todas CC0, por eso se pueden
versionar; no se usa nada de Kenshi):

| Pieza | Uso | Altura normalizada |
|---|---|---|
| `casa_simples_norm.glb` | casa de una planta | 4,4 m |
| `casa_sobrado_norm.glb` | casa de dos plantas | 6,0 m |
| `mercado_norm.glb` | tienda | 3,6 m |
| `cerca_madeira_norm.glb` | cerca (3 tramos) | 1,15 m |
| `barril_chuva_norm.glb` | bidones (3) | 0,95 m |
| `placa_educativa_norm.glb` | cartel | 1,9 m |
| `banco_praca_norm.glb` | banco | 0,90 m |
| `poste_luz_norm.glb` | faroles (2) | 4,2 m |
| `arbustos_norm.glb` | arbustos (3) | 1,0 m |

Fuentes originales en `assets_local/kkyqr_sources/` (ignorado por git). El
detalle está en `game/assets/models/plaza/README.md`.

### Cómo se normalizaron

Se pasaron por `blender/kit_normalize.py` con
`blender/kits/plaza_targets.json`:

```bat
blender -b -P blender\kit_normalize.py -- ^
  --input assets_local\kkyqr_sources ^
  --targets blender\kits\plaza_targets.json ^
  --out game\assets\models\plaza ^
  --manifest blender\kits\plaza_manifest.json
```

- **1 unidad = 1 metro**: escala uniforme calculada desde la altura declarada
  de cada pieza (nunca por ejes).
- **Pivote en la base**: el centro del AABB de la base queda en el origen.
- **Frente a −Z de Godot**: los modelos ya miraban a `+Y` de Blender (`facing
  +y`, giro 0°); el script lo verifica y exporta `*_norm.glb`.
- El manifest `blender/kits/plaza_manifest.json` guarda hash, AABB antes y
  después, escala, triángulos y error de objetivo. Las 9 piezas cierran con
  `target_error_m = 0`.

Los **techos de zinc** y la losa de pasto de las casas no son mallas nuevas: se
sustituyen los materiales del kit (`telhado_vermelho` → zinc metálico y `grama`
→ verde apagado). El **toldo a rayas**, las **cajas** y la **bandera roja** del
encuentro son volúmenes simples creados en `plaza.gd`.

## 5. Movimiento, cámara y colisión

- P1 es un `CharacterBody3D` (cápsula r=0,30 m, alto 1,70 m, capa 2) con el
  maniquí `m0_mannequin.glb` dentro. Colisiona con la capa 1 (suelo, edificios,
  cerca) y la 4 (NPC).
- La velocidad es la del perfil **`walk` = 1,45 m/s** de `walk_cycle.gd`;
  `Shift` usa **`run` = 3,60 m/s**. Son **diseño**: no hay locomoción medida en
  el FCS.
- La fase del paso avanza con la **misma fórmula** que la arena
  (`WalkCycle.phase_advance`) y el clip se busca con `seek`, así que el pie de
  apoyo no patina; idle ↔ walk usan las mezclas de 0,12/0,15 s.
- Cámara **3/4** detrás y arriba de P1 (desplazamiento 5,6 / 4,6 / 7,0 m) que
  sigue con suavizado y mira al torso. Las casas y la cerca tienen
  `StaticBody3D` con caja; el suelo y los bordes también.

## 6. NPC y saludo

Tres NPC quietos, sin pathfinding ni rutina. Cada uno declara su **facción del
tema** en `game/data/plaza.json`:

| NPC | Facción del tema | Medida | Pack |
|---|---|---|---|
| Ña Rosa | `arco_quemado` (La Banda del Sur) | `dead_cat` | `world_text.json` |
| El Tuerto | `arco_quemado` (La Banda del Sur) | `dead_cat` | `world_text.json` |
| Marta de La Chagra | `cortocircuito` (Los Tóxicos) | `flotsam_ninjas` | `world_text.json` |

`NpcTalk.greeting` elige el nodo del grafo medido (`dead_cat` /
`flotsam_ninjas`) y `TextPack` pone la frase **propia** en contexto `greeting`.
No se añadió diálogo nuevo ni se copia texto de Kenshi. El radio de habla
(2,6 m) es **diseño**.

## 7. Encuentro: el mismo camino que `travel.gd`

La arena del borde tiene una **bandera roja** y un maniquí hostil. Al entrar en
el radio de 2,8 m (o al pisar la zona de arena) se llama a:

```
Travel.destination(run, "scout_post")  -> La Chagra (Los Tóxicos)
Travel.squad_for(run, dest)            -> AIDirector.squad_for(facción, rol, semilla)
```

Es decir, **el mismo destino medido y la misma escuadra** que el viaje del
campamento: facción `cortocircuito` (medida `flotsam_ninjas`), rol del pueblo y
tope de rivales por día (día 1 = 1). El encuentro se guarda en
`run.pending_encounter` y `RunLoop.battle_setup` monta la arena con esa
escuadra, su doctrina, su arma y su tier de botín.

- **Se dispara UNA vez por visita** (`encounter_armed` → `false`,
  `encounter_used` → `true`, contador `encounter_triggers`). Volver a entrar no
  lo repite: no hay bucle ni granja de botín.
- La pelea es la **arena real** (`arena_model.tscn`): mismas teclas, misma IA,
  mismo botín. Al acabar, `RunLoop.finish_battle` mueve el botín al baúl,
  conserva las heridas del `Fighter`, sube el día y paga la bolsa; la plaza
  vuelve a mostrarse con el HUD.
- Si P1 muere, la partida queda cerrada (`run.over`) y el HUD lo dice.

Diseño declarado: el radio del gatillo, la etiqueta «avanzada», que el
encuentro sea de un pueblo vecino y que no se rearme.

## 8. Datos

`game/data/plaza.json` (nuevo, solo lectura) declara:

- `site`: `trade_outpost` / Quebrada Verde / `amazonia` / `arco_quemado`,
  tamaños del terreno y punto de aparición.
- `npcs`: los tres PNJ con facción, posición, orientación y color de aro.
- `encounter`: pueblo destino (`scout_post`), zona, radio y etiqueta.
- `buildings` y `props`: pieza, posición, giro, si lleva zinc y su caja de
  colisión.

No se modificó ningún JSON existente.

## 9. Tests

Suite nueva: **`game/scripts/test_plaza.gd`** (`89 checks`). Nombre para añadir
a la lista de `scripts/game.ps1`: **`test_plaza.gd`** (el lanzador no se tocó).

```bat
& "%USERPROFILE%\rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe" ^
  --headless --path game -s scripts/test_plaza.gd
```

Cubre:

1. **Datos**: el sitio coincide con `world_names.json` / `world_theme.json`;
   3 NPC con facción válida; destino `scout_post`; terreno de 64 m.
2. **Escena**: carga, `StaticBody3D` de suelo con caja 64 × 0,5 × 64, 3
   materiales (pasto/tierra/arena), 14 cuerpos estáticos (suelo, bordes,
   edificios, cerca y NPC), P1 con cápsula, esqueleto, idle y walk de
   `WalkCycle` (longitud y bucle), cámara activa y HUD con nombre, región,
   facción, teclas y día.
3. **Movimiento**: P1 avanza con la entrada, calcula velocidad, reproduce
   `walk`, está apoyado en el suelo, la fase avanza y al soltar vuelve a
   `idle`.
4. **NPC**: 3 válidos, los 3 encuentran nodo, los 3 traen frase del pack, la
   frase es de su facción/contexto, el HUD la muestra y el aviso de `T`
   aparece al acercarse.
5. **Gatillo**: la escuadra sale del árbitro (`flotsam_ninjas`, 1..4), el
   destino es `scout_post`, el tier es válido, entrar en la zona dispara una
   vez, deja el pending, desarma el gatillo y no se repite.
6. **Vuelta**: el botín pasa al baúl, el luchador es el mismo, conserva vida y
   heridas, el pending se consume, sube el día, paga la bolsa, la plaza y el
   HUD vuelven y no se rearma.

También se comprobó a mano el camino real de la arena (montar, matar la
escuadra y cerrar) antes de dejar el carril.

## 10. Límites (a propósito)

- **Sin interior** de las casas ni de la tienda: son volúmenes con colisión.
- **Sin misiones, trueque jugable ni audio.** La tienda es decorado; la compra
  sigue en el campamento (`camp.tscn`).
- **Sin terreno con altura** ni Terrain3D (ver §3); el suelo es plano.
- **NPC quietos**, sin patrulla, sin schedule y sin pathfinding.
- **Una sola pelea por visita**; no hay rearme, ni oleadas, ni respawn.
- **Sin guardado del sitio**: la plaza crea una partida «Sin nada» al abrirse
  (semilla 61) y no escribe `user://`. El guardado de partida sigue siendo el
  del campamento (`game_state.gd` / `run_state.gd`).
- **Sin mundo**: no hay viaje ni mapa 3D; los destinos se siguen eligiendo en
  el campamento.
- La cámara no rota con el ratón y no hay salto: es un sitio para caminar,
  hablar y pelear una vez.
- El **cartel** usa `Label3D` (fuente por defecto) y billboard; no es arte
  final.

## 11. Archivos del carril

| Ruta | Qué |
|---|---|
| `game/scenes/plaza.tscn` | escena mínima; todo se monta en `_ready` |
| `game/scripts/plaza.gd` | terreno, props, P1, NPC, HUD, encuentro y arena |
| `game/data/plaza.json` | datos del sitio (nuevo; no toca los existentes) |
| `game/scripts/test_plaza.gd` | suite headless de 89 checks |
| `game/scripts/plaza_shots.gd` | capturas de la plaza para revisión |
| `game/assets/models/plaza/*.glb` | 9 piezas CC0 normalizadas + README |
| `blender/kits/plaza_targets.json` | alturas y frente para `kit_normalize.py` |
| `blender/kits/plaza_manifest.json` | medida y verificación del lote |
| `docs/hojas/plaza-0*.png` | capturas de la escena |
