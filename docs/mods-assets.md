# Assets de los mods del Workshop — índice medido

> **Carril CC.** Recorre las **75 carpetas** del Workshop de Kenshi
> (`app 233860`), mide cada `.mesh` con `scripts/ogre_mesh.py` y cada
> `.skeleton` con `scripts/ogre_keyframes.py`, y clasifica las mallas por
> uso probable. Las mallas y animaciones son de **terceros**: se miden en
> local y **no se copian ni se convierten** al juego (regla 1 de
> `CLAUDE.md`). Lo que se versiona es este informe y el índice de
> números `game/data/mod_assets_index.json`.
>
> Generado por `scripts/mod_assets_index.py`. No editar a mano.

## 1. Totales

| Cosa | Cifra |
|---|---:|
| mods recorridos | **75** |
| mallas `.mesh` | **394** |
| — leídas por el parser | 394 |
| — con fallo | 0 |
| triángulos medidos | 2.025.183 |
| texturas `.dds` | **483** |
| `.xml` (colisión/trigger) | 27 |
| esqueletos `.skeleton` | **42** |
| clips de animación | **2.579** |
| keyframes | 2.322.302 |

**Ninguna malla ha fallado**: las 394 se han parseado y medido.

## 2. Clasificación de las mallas

Reglas en orden de prioridad (la carpeta manda sobre el nombre, el
nombre sobre la etiqueta del mod y la etiqueta sobre la proporción
medida). Cada malla lleva en el JSON su `category`, su `confidence` y el
`reason` con la evidencia exacta; aquí va el resumen.

| categoría | mallas | de dónde sale la regla |
|---|---:|---|
| `armadura` | 156 | carpeta armour(s) \| pieza de RE_ARMOUR en mod Clothing/Armour \| pieza de RE_ARMOUR eskinada |
| `prenda` | 32 | RE_CLOTH en el nombre (ropa o accesorio sin placa) |
| `arma` | 70 | carpeta weapons \| RE_WEAPON (carpeta de armas = alta) |
| `criatura` | 9 | RE_ANIMAL en el nombre; alta si el mod es de animales |
| `prop` | 74 | carpeta de edificios/props \| RE_PROP \| >3 m sin esqueleto \| accesorio de arma o de animal |
| `cabeza/pelo` | 0 | RE_HEAD en el nombre (sin 'headset') |
| `cuerpo` | 52 | malla eskinada de 1.6-2.2 m de un esqueleto \| parte de cuerpo de un mod de gore o de 'character' |
| `desconocido` | 1 | sin regla o malla vacia |

| confianza | mallas |
|---|---:|
| alta | 284 |
| media | 110 |
| baja | 0 |

La lista del carril pedía siete categorías; se añade `cuerpo` porque
las mallas de cuerpo humano que acompañan a cada `.skeleton` de
animación (y los trozos del mod de gore) no son ni prenda ni criatura.
Sin esa categoría caerían en `desconocido` y taparían lo que de verdad
no se reconoce.

**No hay ni una malla de cabeza/pelo en el Workshop.** La categoría
queda a 0 y no es un fallo de la regla: los mods de caras y ojos
traen solo texturas (Radiant Better Faces & Eyes `2508412096` con 179 `.dds`, Breadnought's Facepaints `1594139093` con 69 `.dds`). Si algún día hace falta una cabeza, hay que modelarla.

### 2.1 Mallas de confianza baja o desconocidas (1)

Se listan para que no parezcan un olvido: son las que ninguna regla
reconoce con seguridad.

| mod | malla | tris | medidas (m) | motivo |
|---|---|---:|---|---|
| 1358096888 | `Empty Mesh.mesh` | 12 | 0.00x0.00x0.00 | malla vacia (12 tris, AABB 0.00x0.00x0.00 m): marcador |

## 3. Qué trae cada mod

«mallas» y «texturas» son ficheros; «leídas» es cuántas mallas midió el
parser. La última columna dice **para qué sirve de referencia** (vacía =
no aporta geometría ni animación propia).

| mod | id | mallas | leídas | texturas | `.skeleton` | clips | referencia |
|---|---|---:|---:|---:|---:|---:|---|
| Iron Will Faction | 3227496718 | 68 | 68 | 29 | 0 | 0 | 43 armaduras; 5 armas; 16 cuerpos; 4 props |
| Drifter's Wasteland Armor Pack | 3836387765 | 63 | 63 | 11 | 0 | 0 | 39 armaduras; 24 prendas |
| Proving Grounds 1.3 — The Grand Arena | 3774745195 | 54 | 54 | 74 | 0 | 0 | 38 armaduras; 8 armas; 8 props |
| Cannibals Expanded | 1654903438 | 36 | 36 | 24 | 0 | 0 | 32 armaduras; 4 armas |
| European Weapons Pack | 3782553319 | 35 | 35 | 0 | 0 | 0 | 29 armas; 6 props |
| Animals, Animals, All Kinds of Animals | 1774930987 | 22 | 22 | 5 | 0 | 0 | 9 criaturas; 13 props |
| BowMod[1.0] | 3838294517 | 21 | 21 | 0 | 8 | 18 | 18 armas; 3 props; 18 clips |
| Dead bodies | 3737815826 | 18 | 18 | 3 | 0 | 0 | 18 props |
| Gore | 3837720391 | 18 | 18 | 40 | 0 | 0 | 18 cuerpos |
| Animation Overhaul Mod - Crafting | 1630760930 | 15 | 15 | 12 | 4 | 28 | 4 prendas; 2 armas; 9 props; 28 clips |
| Desert Divers | 1883150676 | 8 | 8 | 4 | 0 | 0 | 4 armaduras; 2 prendas; 2 armas |
| More Combat Animation Extended Edition | 1975098793 | 4 | 4 | 0 | 4 | 925 | 4 cuerpos; 925 clips |
| Better Crop Fences | 1631820298 | 4 | 4 | 3 | 0 | 0 | 4 props |
| Little Better Farm Fences | 1839158586 | 4 | 4 | 0 | 0 | 0 | 4 props |
| Crucifixion | 1589668839 | 3 | 3 | 6 | 2 | 2 | 3 props; 2 clips |
| Wakigawa's Animation Overhaul | 2810262017 | 3 | 3 | 2 | 2 | 24 | 1 armas; 2 cuerpos; 24 clips |
| Game Starts + | 1889863101 | 3 | 3 | 0 | 0 | 0 | 1 armas; 2 props |
| More Combat Animation | 1691422256 | 2 | 2 | 0 | 2 | 232 | 2 cuerpos; 232 clips |
| Great Animations Mod | 2725549481 | 2 | 2 | 0 | 2 | 118 | 2 cuerpos; 118 clips |
| GROUNDED: Basic Attack Animations | 2922713981 | 2 | 2 | 0 | 2 | 21 | 2 cuerpos; 21 clips |
| OraOraOraOraOra (Rush Beatdown Attack Animation) | 3033792471 | 2 | 2 | 0 | 2 | 2 | 2 cuerpos; 2 clips |
| GROUNDED 2: Combat Animations | 3289699139 | 2 | 2 | 0 | 2 | 311 | 2 cuerpos; 311 clips |
| New Aesthetic Idle Animations | 3657926994 | 2 | 2 | 0 | 2 | 392 | 2 cuerpos; 392 clips |
| SlaverMod | 3828708454 | 2 | 2 | 2 | 0 | 0 | 2 prendas |
| Reactive World | 1358096888 | 1 | 1 | 0 | 0 | 0 |  |
| Immersive non-combat animation | 2692142481 | 0 | 0 | 0 | 4 | 26 | 26 clips |
| Yet More Idle Animations | 3622978817 | 0 | 0 | 0 | 2 | 292 | 292 clips |
| Yet More Idle Animations AGO Edition | 3623708350 | 0 | 0 | 0 | 2 | 50 | 50 clips |
| Nitoryu: Dual Wielding Combat System | 3812165089 | 0 | 0 | 0 | 2 | 138 | 138 clips |
| Peeler Machine | 1396056759 | 0 | 0 | 0 | 0 | 0 |  |
| Medical Beds (faster healing new beds) | 1408051707 | 0 | 0 | 2 | 0 | 0 | 2 texturas (sin geometría) |
| Hard labor uses strength | 1450242948 | 0 | 0 | 0 | 0 | 0 |  |
| The Ultimate Turret | 1527426384 | 0 | 0 | 0 | 0 | 0 |  |
| Defensive Gates 10x HP & 2x gate repair speed. | 1592438009 | 0 | 0 | 0 | 0 | 0 |  |
| Breadnought's Facepaints | 1594139093 | 0 | 0 | 69 | 0 | 0 | 69 texturas (sin geometría) |
| Walls 2x HP - Doors 5x HP - Gates 10x HP | 1597414408 | 0 | 0 | 0 | 0 | 0 |  |
| Nice Map [Zones + Zone names + Roads] | 1613829988 | 0 | 0 | 1 | 0 | 0 | 1 texturas (sin geometría) |
| Martial Arts Fast Dodger | 1615762959 | 0 | 0 | 0 | 0 | 0 |  |
| Weaklings Give XP | 1616003450 | 0 | 0 | 0 | 0 | 0 |  |
| Weaklings Always Give XP | 1616499705 | 0 | 0 | 0 | 0 | 0 |  |
| Reduced Weather Effects | 1630021836 | 0 | 0 | 0 | 0 | 0 |  |
| Slopeless | 1740462542 | 0 | 0 | 0 | 0 | 0 |  |
| NPCs Have Skeleton Repair Kits / NPC はスケルトン応急処置キットを持つ | 1785085767 | 0 | 0 | 0 | 0 | 0 |  |
| Improve relationships by Healing | 1950231883 | 0 | 0 | 0 | 0 | 0 |  |
| MegaKick Animation Fix | 2456724002 | 0 | 0 | 0 | 0 | 0 |  |
| Radiant Better Faces & Eyes | 2508412096 | 0 | 0 | 179 | 0 | 0 | 179 texturas (sin geometría) |
| Better More Combat Animations | 3042247461 | 0 | 0 | 0 | 0 | 0 |  |
| MEGA All-In-One Compatibility Pack | 3066628535 | 0 | 0 | 0 | 0 | 0 |  |
| GROUNDED 2: Remove Blowbacks | 3404778105 | 0 | 0 | 0 | 0 | 0 |  |
| KenshiExtensionPlugin (RE_Kenshi) | 3638161797 | 0 | 0 | 0 | 0 | 0 |  |
| SentientSands | 3675880187 | 0 | 0 | 0 | 0 | 0 |  |
| Dust - A Kenshi Rendering Framework | 3703458265 | 0 | 0 | 0 | 0 | 0 |  |
| SpeedTweaks (RE_Kenshi) | 3728608989 | 0 | 0 | 0 | 0 | 0 |  |
| Gate Push Fix (RE_Kenshi) | 3730136323 | 0 | 0 | 0 | 0 | 0 |  |
| Attachment Optimization (RE_Kenshi) | 3731036037 | 0 | 0 | 0 | 0 | 0 |  |
| Kenshi AI Tweaks | 3744328951 | 0 | 0 | 0 | 0 | 0 |  |
|  | 3750141111 | 0 | 0 | 0 | 0 | 0 |  |
|  | 3751904892 | 0 | 0 | 0 | 0 | 0 |  |
| Multi XP - Mining | 3771480738 | 0 | 0 | 0 | 0 | 0 |  |
| Live Streets ENG | 3775632320 | 0 | 0 | 0 | 0 | 0 |  |
| Organ Harvesting | 3778746024 | 0 | 0 | 0 | 0 | 0 |  |
| Kill Counter | 3779464387 | 0 | 0 | 0 | 0 | 0 |  |
| Kenshi200Lvl | 3786090885 | 0 | 0 | 0 | 0 | 0 |  |
| Realistic Falls | 3791565594 | 0 | 0 | 0 | 0 | 0 |  |
| Better Physics | 3792126203 | 0 | 0 | 0 | 0 | 0 |  |
| CannibalismTask | 3797113265 | 0 | 0 | 0 | 0 | 0 |  |
| [ReKenshi] Cool Ragdolls - Hit Reactions | 3801938260 | 0 | 0 | 0 | 0 | 0 |  |
| Kenshi Engine Optimizations | 3802456502 | 0 | 0 | 0 | 0 | 0 |  |
| Visceral Blood (RE_KENSHI) | 3828506872 | 0 | 0 | 17 | 0 | 0 | 17 texturas (sin geometría) |
| [MeitouClient] Brutality - gore and dismemberment | 3838915159 | 0 | 0 | 0 | 0 | 0 |  |
| 256 Recruitment Limit | 705119823 | 0 | 0 | 0 | 0 | 0 |  |
| Faction Caravans | 775181254 | 0 | 0 | 0 | 0 | 0 |  |
| 5x xp | 801086218 | 0 | 0 | 0 | 0 | 0 |  |
| shops have more blueprints + | 897201090 | 0 | 0 | 0 | 0 | 0 |  |
| shops have more items + | 937096807 | 0 | 0 | 0 | 0 | 0 |  |

Los items sin `.info` ni `.mod` (`3750141111`, `3751904892`) no declaran título: son restos de suscripción, no mods.

## 4. Top 20 mallas por triángulos

Medidas en metros (1 u = 0.1 m). El AABB es el del espacio local de la
malla, sin la transformación de la pieza en el personaje.

| # | malla | mod | tris | vértices | AABB (m) | categoría |
|---:|---|---|---:|---:|---|---|
| 1 | `meshes\armour\warlord_cloak_f.mesh` | 3774745195 | 147384 | 359406 | 0.55x1.48x0.41 | armadura |
| 2 | `meshes\armour\warlord_cloak_m.mesh` | 3774745195 | 147104 | 362214 | 0.60x1.48x0.43 | armadura |
| 3 | `meshes\buildings\arena.mesh` | 3774745195 | 108942 | 280288 | 4.85x2.78x6.53 | prop |
| 4 | `meshes\armour\warlord_boots_f.mesh` | 3774745195 | 43521 | 33634 | 0.37x0.35x0.35 | armadura |
| 5 | `meshes\armour\warlord_boots_m.mesh` | 3774745195 | 43521 | 33623 | 0.37x0.35x0.39 | armadura |
| 6 | `meshes\armour\plate_enforcer_chest_m.mesh` | 3774745195 | 31537 | 36146 | 0.58x0.80x0.45 | armadura |
| 7 | `meshes\buildings\leaderboard.mesh` | 3774745195 | 31483 | 83048 | 4.20x3.88x2.75 | prop |
| 8 | `meshes\armour\plate_enforcer_chest_f.mesh` | 3774745195 | 30619 | 35524 | 0.50x0.78x0.40 | armadura |
| 9 | `meshes\armour\pitfighter_chest_f.mesh` | 3774745195 | 28442 | 33338 | 0.54x0.78x0.35 | armadura |
| 10 | `meshes\armour\pitfighter_chest_m.mesh` | 3774745195 | 28442 | 33338 | 0.54x0.78x0.34 | armadura |
| 11 | `meshes\armour\warlord_skirt_f.mesh` | 3774745195 | 28122 | 32582 | 0.70x1.00x0.50 | armadura |
| 12 | `meshes\armour\warlord_skirt_f_overlap.mesh` | 3774745195 | 28122 | 32582 | 0.70x1.00x0.41 | armadura |
| 13 | `meshes\armour\warlord_skirt_m.mesh` | 3774745195 | 28122 | 32582 | 0.70x1.00x0.52 | armadura |
| 14 | `meshes\armour\warlord_skirt_m_overlap.mesh` | 3774745195 | 28122 | 32582 | 0.70x1.00x0.40 | armadura |
| 15 | `meshes\buildings\registry.mesh` | 3774745195 | 27040 | 68880 | 4.20x3.88x2.75 | prop |
| 16 | `meshes\armour\pitfighter_legs_f.mesh` | 3774745195 | 23777 | 25218 | 0.57x0.92x0.38 | armadura |
| 17 | `meshes\armour\pitfighter_legs_m.mesh` | 3774745195 | 23777 | 25218 | 0.56x0.92x0.37 | armadura |
| 18 | `meshes\armour\warlord_plate_f.mesh` | 3774745195 | 21810 | 14207 | 0.61x0.80x0.36 | armadura |
| 19 | `meshes\armour\warlord_plate_m.mesh` | 3774745195 | 21696 | 14395 | 0.70x0.76x0.35 | armadura |
| 20 | `Samurai Light Armour\samurai_light_armor.mesh` | 3836387765 | 18328 | 10790 | 0.61x0.79x0.35 | armadura |

El techo son **147.384 triángulos** en `meshes\armour\warlord_cloak_f.mesh` (3774745195): una capa de armadura esquinada y eskinada. No es un presupuesto a seguir — el maniquí propio de M0 mide 1.848 tris —, sino el dato de lo que hace un mod; sirve para saber qué se puede pedir a una pieza de referencia y qué no.

## 5. Animaciones de combate por mod

Duración en segundos, medida del chunk de la animación (la misma cifra
que publica `docs/anim-mods.md`). Un clip cuenta una vez por esqueleto:
los mods suelen traer la versión male y female del mismo nombre.

Los 42 esqueletos y los 2.579 clips cuadran con el inventario del carril H (`docs/anim-mods.md`: 2.579 filas, 2.322.302 keyframes).

| mod | id | esqueletos | clips de combate | nombres únicos | duración mín | mediana | máx |
|---|---|---:|---:|---:|---:|---:|---:|
| More Combat Animation Extended Edition | 1975098793 | 4 | 657 | 167 | 0.40 s | 2.00 s | 5.38 s |
| GROUNDED 2: Combat Animations | 3289699139 | 2 | 230 | 132 | 0.03 s | 1.30 s | 5.30 s |
| More Combat Animation | 1691422256 | 2 | 170 | 85 | 1.08 s | 2.00 s | 4.40 s |
| Nitoryu: Dual Wielding Combat System | 3812165089 | 2 | 102 | 51 | 0.57 s | 1.07 s | 2.83 s |
| New Aesthetic Idle Animations | 3657926994 | 2 | 89 | 46 | 0.03 s | 1.07 s | 6.57 s |
| Great Animations Mod | 2725549481 | 2 | 71 | 38 | 0.50 s | 1.80 s | 4.07 s |
| GROUNDED: Basic Attack Animations | 2922713981 | 2 | 10 | 6 | 0.76 s | 2.14 s | 5.12 s |

Reparto de los 2.579 clips por tipo (regex en `meta.anim_kinds`):

| tipo | clips |
|---|---:|
| ataque | 1035 |
| otro | 1032 |
| guardia | 141 |
| idle | 124 |
| bloqueo | 121 |
| locomocion | 54 |
| trabajo | 40 |
| esquiva | 32 |

Dos avisos de los datos, no del parser: hay **8 clips con duración 0,0 s** (`hm_idle_stand6`, `hm_idle_stand6L/R`, `hm_idle_stand_ground3` en `3657926994`: son huecos de un frame, no animación) y las poses más largas son `-ymia.135` (31.67 s, `3622978817`), `-ymia.141` (13.33 s, `3622978817`), `sitting idle` (10.90 s, `3657926994`). Ninguna de las dos cosas afecta a los clips de combate.

### 5.1 Clips de espada medidos (muestra para el pipeline)

Los clips cuyo nombre casa con espada/katana y sus familiares, uno por
nombre (se queda la primera versión medida). El detalle completo, clip a
clip, está en el JSON.

| clip | mod | dur. | tracks | keyframes | tipo |
|---|---|---:|---:|---:|---|
| `blk  left katana` | 1975098793 | 0.40 s | 25 | 205 | bloqueo |
| `blk front down katana` | 1975098793 | 0.40 s | 25 | 191 | bloqueo |
| `blk front hi katana` | 1975098793 | 0.40 s | 25 | 198 | bloqueo |
| `blk pierced katana` | 1975098793 | 0.56 s | 25 | 254 | bloqueo |
| `blk right katana` | 1975098793 | 0.40 s | 25 | 191 | bloqueo |
| `blk thrust katana` | 1975098793 | 0.40 s | 25 | 191 | bloqueo |
| `blunt_rengeki1` | 1691422256 | 1.60 s | 25 | 751 | ataque |
| `blunt_rengeki2` | 1691422256 | 2.00 s | 25 | 935 | ataque |
| `blunt_rengeki3` | 1691422256 | 2.12 s | 25 | 1073 | ataque |
| `blunt_rengeki4` | 1975098793 | 2.80 s | 25 | 1499 | ataque |
| `blunt_rengeki5` | 1975098793 | 2.40 s | 25 | 1275 | ataque |
| `chop down` | 3657926994 | 0.97 s | 25 | 707 | ataque |
| `chop down static` | 3657926994 | 1.30 s | 25 | 941 | ataque |
| `chop left` | 3657926994 | 1.07 s | 25 | 769 | ataque |
| `flying big chop 3` | 3657926994 | 3.80 s | 25 | 211 | ataque |
| `Great sword high spin attack` | 2725549481 | 1.97 s | 25 | 1356 | ataque |
| `Great sword low slash` | 2725549481 | 1.53 s | 25 | 1089 | ataque |
| `Great sword slash` | 2725549481 | 1.97 s | 25 | 1332 | ataque |
| `guard_katana_high` | 3289699139 | 0.03 s | 25 | 50 | bloqueo |
| `hatchet_kiriharai` | 1691422256 | 2.00 s | 25 | 1042 | ataque |
| `hatchet_rengeki1` | 1691422256 | 2.40 s | 25 | 1461 | ataque |
| `hatchet_rengeki2` | 1691422256 | 3.20 s | 25 | 1840 | ataque |
| `hatchet_rengeki2_OLD` | 1975098793 | 3.20 s | 25 | 1840 | ataque |
| `hatchet_rengeki3` | 1691422256 | 3.00 s | 25 | 1675 | ataque |
| `hatchet_rengeki4` | 1691422256 | 2.60 s | 25 | 1423 | ataque |
| `hatchet_rengeki5` | 1691422256 | 2.40 s | 25 | 1335 | ataque |
| `hatchet_rengeki6` | 1975098793 | 2.40 s | 25 | 1387 | ataque |
| `hatchet_zangeki1` | 1691422256 | 1.60 s | 25 | 837 | ataque |
| `hatchet_zangeki1_1` | 1975098793 | 2.00 s | 25 | 1091 | ataque |
| `hatchet_zangeki1_OLD` | 1975098793 | 1.60 s | 25 | 837 | ataque |
| `hatchet_zangeki2` | 1691422256 | 1.60 s | 25 | 852 | ataque |
| `hatchet_zangeki2_OLD` | 1975098793 | 1.60 s | 25 | 852 | ataque |
| `hatchet_zangeki3` | 1691422256 | 1.84 s | 25 | 1081 | ataque |
| `hatchet_zangeki3_OLD` | 1975098793 | 1.84 s | 25 | 1081 | ataque |
| `hatchet_zangeki4` | 1691422256 | 1.60 s | 25 | 927 | ataque |
| `hatchet_zangeki5` | 1691422256 | 1.60 s | 25 | 903 | ataque |
| `hatchet_zangeki6` | 1691422256 | 2.04 s | 25 | 1168 | ataque |
| `Heavy fast double slash` | 2725549481 | 2.73 s | 25 | 1768 | ataque |
| `Heavy slash` | 2725549481 | 2.07 s | 25 | 1435 | ataque |
| `heavy_kiriharai` | 1691422256 | 1.60 s | 25 | 873 | ataque |
| `heavy_rengeki1` | 1691422256 | 3.04 s | 25 | 1623 | ataque |
| `heavy_rengeki2` | 1691422256 | 4.00 s | 25 | 2084 | ataque |
| `heavy_rengeki3` | 1691422256 | 2.60 s | 25 | 1488 | ataque |
| `heavy_rengeki4` | 1691422256 | 3.48 s | 25 | 1776 | ataque |
| `heavy_rengeki5` | 1691422256 | 4.40 s | 25 | 2331 | ataque |
| `heavy_rengeki6` | 1975098793 | 3.00 s | 25 | 1701 | ataque |
| `heavy_rengeki6_2` | 1975098793 | 3.00 s | 25 | 1732 | ataque |
| `heavy_rengeki7` | 1975098793 | 4.40 s | 25 | 2279 | ataque |
| `heavy_rengeki8` | 1975098793 | 2.80 s | 25 | 1614 | ataque |
| `heavy_zangeki1` | 1691422256 | 1.80 s | 25 | 873 | ataque |
| `heavy_zangeki1_OLD` | 1975098793 | 1.80 s | 25 | 873 | ataque |
| `heavy_zangeki2` | 1691422256 | 1.80 s | 25 | 998 | ataque |
| `heavy_zangeki2_OLD` | 1975098793 | 1.80 s | 25 | 998 | ataque |
| `heavy_zangeki3` | 1691422256 | 1.80 s | 25 | 1059 | ataque |
| `heavy_zangeki3_OLD` | 1975098793 | 1.80 s | 25 | 1059 | ataque |
| `heavy_zangeki4` | 1691422256 | 3.60 s | 25 | 1903 | ataque |
| `heavy_zangeki4_OLD` | 1975098793 | 3.60 s | 25 | 1903 | ataque |
| `heavy_zangeki5` | 1691422256 | 2.40 s | 25 | 1308 | ataque |
| `heavy_zangeki6` | 1691422256 | 2.00 s | 25 | 1050 | ataque |
| `heavy_zangeki7` | 1691422256 | 4.00 s | 25 | 2128 | ataque |
| `heavy_zangeki8` | 1975098793 | 2.20 s | 25 | 1267 | ataque |
| `Jump slash` | 2725549481 | 2.17 s | 25 | 1515 | ataque |
| `Katana slash` | 2725549481 | 1.20 s | 25 | 826 | ataque |
| `katana_2x_cut_down` | 3289699139 | 1.27 s | 25 | 763 | ataque |
| `Katana_Attack_1` | 3289699139 | 1.23 s | 25 | 779 | ataque |
| `Katana_Attack_2_1` | 3289699139 | 0.77 s | 25 | 453 | ataque |
| `Katana_Attack_2_2` | 3289699139 | 2.10 s | 25 | 1145 | ataque |
| `Katana_Attk10` | 3289699139 | 1.63 s | 25 | 922 | ataque |
| `Katana_Attk4` | 3289699139 | 0.70 s | 25 | 427 | ataque |
| `Katana_Attk5` | 3289699139 | 1.73 s | 25 | 962 | ataque |
| `Katana_Attk6` | 3289699139 | 1.00 s | 25 | 565 | ataque |
| `Katana_Attk7` | 3289699139 | 1.67 s | 25 | 972 | ataque |
| `Katana_Attk8` | 3289699139 | 2.07 s | 25 | 1138 | ataque |
| `Katana_Attk9` | 3289699139 | 1.73 s | 25 | 953 | ataque |
| `katana_issen` | 1691422256 | 1.08 s | 25 | 641 | ataque |
| `katana_kiriharai` | 1691422256 | 1.60 s | 24 | 860 | ataque |
| `katana_kiriharai2` | 1691422256 | 2.00 s | 24 | 1122 | ataque |
| `katana_rengeki1` | 1691422256 | 2.52 s | 24 | 1453 | ataque |
| `katana_rengeki2` | 1691422256 | 2.52 s | 24 | 1396 | ataque |
| `katana_rengeki3` | 1691422256 | 2.00 s | 24 | 1132 | ataque |

(hay 176 nombres de espada en total; la tabla corta en 80)

## 6. Para qué sirve cada familia (referencia, no contenido)

**Armaduras** — mods ordenados por número de mallas de esa clase

| mod | id | mallas | tris mín | tris mediana | tris máx |
|---|---|---:|---:|---:|---:|
| Iron Will Faction | 3227496718 | 43 | 168 | 766 | 5085 |
| Drifter's Wasteland Armor Pack | 3836387765 | 39 | 508 | 3120 | 18328 |
| Proving Grounds 1.3 — The Grand Arena | 3774745195 | 38 | 3599 | 13964 | 147384 |
| Cannibals Expanded | 1654903438 | 32 | 204 | 790 | 2330 |
| Desert Divers | 1883150676 | 4 | 2862 | 3414 | 3966 |

**Prendas** — mods ordenados por número de mallas de esa clase

| mod | id | mallas | tris mín | tris mediana | tris máx |
|---|---|---:|---:|---:|---:|
| Drifter's Wasteland Armor Pack | 3836387765 | 24 | 704 | 3526 | 9348 |
| Animation Overhaul Mod - Crafting | 1630760930 | 4 | 490 | 1022 | 1206 |
| Desert Divers | 1883150676 | 2 | 2634 | 2634 | 2634 |
| SlaverMod | 3828708454 | 2 | 348 | 348 | 348 |

**Armas** — mods ordenados por número de mallas de esa clase

| mod | id | mallas | tris mín | tris mediana | tris máx |
|---|---|---:|---:|---:|---:|
| European Weapons Pack | 3782553319 | 29 | 124 | 557 | 1148 |
| BowMod[1.0] | 3838294517 | 18 | 340 | 1074 | 2220 |
| Proving Grounds 1.3 — The Grand Arena | 3774745195 | 8 | 4960 | 7865 | 9294 |
| Iron Will Faction | 3227496718 | 5 | 152 | 170 | 471 |
| Cannibals Expanded | 1654903438 | 4 | 185 | 213 | 405 |
| Animation Overhaul Mod - Crafting | 1630760930 | 2 | 76 | 88 | 100 |
| Desert Divers | 1883150676 | 2 | 3312 | 3312 | 3312 |
| Game Starts + | 1889863101 | 1 | 3152 | 3152 | 3152 |

**Criaturas** — mods ordenados por número de mallas de esa clase

| mod | id | mallas | tris mín | tris mediana | tris máx |
|---|---|---:|---:|---:|---:|
| Animals, Animals, All Kinds of Animals | 1774930987 | 9 | 292 | 3706 | 14220 |

**Props y edificios** — mods ordenados por número de mallas de esa clase

| mod | id | mallas | tris mín | tris mediana | tris máx |
|---|---|---:|---:|---:|---:|
| Dead bodies | 3737815826 | 18 | 5142 | 5296 | 5808 |
| Animals, Animals, All Kinds of Animals | 1774930987 | 13 | 578 | 2320 | 13952 |
| Animation Overhaul Mod - Crafting | 1630760930 | 9 | 92 | 564 | 1948 |
| Proving Grounds 1.3 — The Grand Arena | 3774745195 | 8 | 1813 | 10296 | 108942 |
| European Weapons Pack | 3782553319 | 6 | 254 | 462 | 462 |
| Better Crop Fences | 1631820298 | 4 | 140 | 220 | 672 |
| Little Better Farm Fences | 1839158586 | 4 | 2000 | 2000 | 2000 |
| Iron Will Faction | 3227496718 | 4 | 183 | 908 | 15011 |

## 7. Qué NO se copia

- **Ninguna malla, textura ni animación** de un mod entra en `game/`.
  Ni el `.mesh`, ni el `.dds`, ni el OBJ/JSON derivado, ni un keyframe.
  Son de terceros (licencia del Workshop, no redistribuible) y la regla 1
  de `CLAUDE.md` prohíbe reutilizar assets del juego de origen.
- Los volcados de medida, si se hacen, viven en `re/kenshi/reference/`
  (ignorado por git) y se borran: no se publican.
- Lo que **sí** se usa son **números**: triángulos, AABB en metros,
  duraciones, tracks, keyframes y la clasificación de uso. Con eso se
  decide qué mide una pieza de referencia y qué presupuesto tiene un
  clip propio, igual que se hizo con `docs/anim-mesh.md`.
- Este índice **no** es una dependencia del juego: `game/` no lo lee; es
  documentación de referencia para decidir qué modelar.

## 8. Cómo se regenera

```bat
:: índice + informe (necesita el Workshop instalado)
python scripts\mod_assets_index.py

:: validar el índice versionado
python scripts\validate_mod_assets.py

:: otra instalación
python scripts\mod_assets_index.py --workshop "D:\Steam\...\233860"
```

El JSON guarda **versión de formato, reglas, totales y una entrada por
mod** con sus mallas y esqueletos. Sin el Workshop, el validador
comprueba el JSON pero se salta las rutas (no hay nada que abrir).

_Fecha de esta pasada: 2026-11-29._
