# Mods de animación del Workshop — inventario y medidas

> **Carril H (mods de animación).** Igual que el carril E: esto es una medición.
> Los `.skeleton` de los mods son de **terceros**, viven solo en la instalación
> del Workshop y los volcados van a `re/kenshi/reference/` (**ignorado por git**).
> Al juego solo llegan **números** (duraciones, ángulos, fracciones de tiempo,
> desplazamientos). No se copia ni un keyframe.
> Última pasada: 2026-11-29. Fuente: Workshop de Kenshi (app `233860`), 75 items.

## 1. Qué hay y qué se ha medido

| Cosa | Cifra |
|---|---|
| Items del Workshop recorridos | **75** |
| Items con `.mod` | **73** (74 `.mod`: `1975098793` lleva dos); 2 items sin mod (`3750141111` solo `.claims`, `3751904892` solo `markers.json`) |
| Items con `.skeleton` propio | **15** |
| `.skeleton` leídos | **42** |
| — humanos (rig Biped, 30 huesos) | **36** (18 male / 18 female) |
| — props de arco (38–48 huesos) | **6** |
| — animales | **0** (ninguno de los 75 items trae esqueleto animal) |
| Registros de animación medidos | **2.579** (2.573 humanos + 6 de arcos) |
| Nombres únicos de animación | **996** (la base del juego tiene 197) |
| Filas con nombre **nuevo** (no está en la base) | 2.217 (821 nombres únicos) |
| Filas que **reemplazan** un nombre de la base | 362 (175 nombres) |
| — con la misma duración | 204 filas (167 nombres) |
| — con **otra** duración | 158 filas (144 nombres) |
| Keyframes leídos | 2.322.302 |

Los 15 items con animación son 12 mods de animación y 3 que solo tocan una pose
o un arma (Crucifixion, sleepanim, BowMod). El resto son mods de juego
(facciones, XP, mapas…) y no aportan animación: la tabla §3.1 lo dice item por
item para que no haya que adivinarlo.

**No hay ningún `.skeleton` animal en el Workshop** (el mod *Aminals* — item
`1774930987` — no trae esqueletos: reutiliza los del juego). Los "animales" no
aparecen por ningún lado; todo lo demás es el rig humano de 30 huesos.

## 2. Método

### 2.1 Parser

Se reutiliza el del carril E (`scripts/ogre_keyframes.py`, formato OGRE con
keyframes como **deltas sobre el bind pose**; ver `docs/referencia-kenshi.md`
§2.2). No se ha tocado: el inventario de los mods se hace con el mismo código
que mide la base, así que las cifras son comparables.

Lo nuevo es `scripts/workshop_anim.py`:

| Subcomando | Qué hace |
|---|---|
| `inventory` | recorre el Workshop, identifica el mod de cada item (`.mod` + `.info`), mide todos los `.skeleton` y compara con `anim_all.csv` |
| `katana` | filtra ataques de espada y mide la **geometría del golpe** |
| `chains` | busca qué animación encadena con cuál (pose final ≈ pose inicial) |
| `profile` | perfil de una animación concreta |

### 2.2 Cómo se mide un golpe (y por qué es fiable)

Para cada animación se muestrea la mano derecha 33 veces y se mide **respecto a
la pelvis** (x = lateral, y = arriba, z = adelante):

- `pico` = instante en que la mano está más alta (el amago real, no el `hesitate`
  del FCS).
- `golpe` = instante de **máxima velocidad de la mano** (el latigazo).
- `golpe_u` = desplazamiento de la mano alrededor de ese instante: dice si el
  corte es **lateral**, **descendente** o **adelante** (estocada).

El clasificador se valida contra la base, cuyas poses ya están medidas en
`docs/referencia-kenshi.md`:

| animación vanilla | duración | pico | golpe | `golpe_u` (x,y,z) | clase |
|---|---|---|---|---|---|
| `chop left` | 1,07 s | 68,8 % | 65,6 % | +1,91 / −0,24 / +0,66 | **lateral** |
| `chop down` | 0,97 s | 37,5 % | 50,0 % | −0,01 / −5,28 / +4,67 | **descendente** |
| `chop down static` | 1,30 s | 28,1 % | 34,4 % | −0,14 / −6,25 / +4,55 | descendente |
| `heavy downcut` | 1,63 s | 56,2 % | 65,6 % | +2,67 / −6,85 / +7,46 | descendente |
| `bigchopv2` | 2,83 s | 31,2 % | 37,5 % | +4,65 / −8,48 / +8,71 | descendente |
| `downward combo` | 1,73 s | 75,0 % | 84,4 % | −0,19 / −6,67 / +5,88 | descendente |
| `desperate attack` | 1,67 s | 53,1 % | 56,2 % | +1,24 / −4,02 / +5,78 | adelante |

Coincide con lo ya publicado (pico del amago en 26–36 % en los cortes
descendentes, `chop left` lateral) y añade un dato nuevo: **el instante de
máxima velocidad de la mano está muy antes del `impact` del FCS**. En
`chop down` el FCS marca impacto al 77 % y la mano va más rápida al **50 %**; en
`downward combo` es al revés (FCS 53 %, mano **84 %**). Es la misma trampa del
`hesitate`, un paso más adelante: el dato de combate no marca ni el pico visual
del amago ni el latigazo del golpe.

### 2.3 Unidades y convenio

Los mismos que la referencia: 1 u ≈ 0,1 m, +Y arriba, +Z adelante, ángulos
positivos = hacia adelante. Los `golpe_u` se dan en unidades (×0,1 = metros).

## 3. Mapa item → mod y esqueletos

### 3.1 Item → mod (75 items)

| item | `.mod` | título | `.skeleton` | anims |
|---|---|---|---|---|
| 1358096888 | `Reactive World` | Reactive World | 0 | 0 |
| 1396056759 | `Peeler Machine` | Peeler Machine | 0 | 0 |
| 1408051707 | `MedicalBeds` | Medical Beds (faster healing new beds) | 0 | 0 |
| 1450242948 | `Hard labor uses strength` | Hard labor uses strength | 0 | 0 |
| 1527426384 | `The Ultimate Turret` | The Ultimate Turret | 0 | 0 |
| 1589668839 | `Crucifixion` | Crucifixion | 2 | 2 |
| 1592438009 | `Defensive Gates 10x HP & 50% quicker repair` | Defensive Gates 10x HP & 2x gate repair speed. | 0 | 0 |
| 1594139093 | `Breadnought's Facepaints` | Breadnought's Facepaints | 0 | 0 |
| 1597414408 | `Baleur Defence Buff` | Walls 2x HP - Doors 5x HP - Gates 10x HP | 0 | 0 |
| 1613829988 | `Nice Map [Zones + Zone names + Roads]` | Nice Map [Zones + Zone names + Roads] | 0 | 0 |
| 1615762959 | `Martial Arts Fast Dodger` | Martial Arts Fast Dodger | 0 | 0 |
| 1616003450 | `Weaklings give XP` | Weaklings Give XP | 0 | 0 |
| 1616499705 | `Weaklings Always Give XP` | Weaklings Always Give XP | 0 | 0 |
| 1630021836 | `Reduced Weather Effects` | Reduced Weather Effects | 0 | 0 |
| 1630760930 | `AnimationOverhaul` | Animation Overhaul Mod - Crafting | 4 | 28 |
| 1631820298 | `Better Crop Fences` | Better Crop Fences | 0 | 0 |
| 1654903438 | `Cannibal_Expansion` | Cannibals Expanded | 0 | 0 |
| 1691422256 | `More Combat Animation` | More Combat Animation | 2 | 232 |
| 1740462542 | `Slopeless` | Slopeless | 0 | 0 |
| 1774930987 | `Aminals` | Animals, Animals, All Kinds of Animals | 0 | 0 |
| 1785085767 | `NPCs Have Skeleton Repair Kits` | NPCs Have Skeleton Repair Kits / NPC はスケルトン応急処置キ | 0 | 0 |
| 1839158586 | `Little Better Farm Fences` | Little Better Farm Fences | 0 | 0 |
| 1883150676 | `Desert divers` | Desert Divers | 0 | 0 |
| 1889863101 | `Game_Starts_+` | Game Starts + | 0 | 0 |
| 1950231883 | `Fix Relation(Healing)EN` | Improve relationships by Healing | 0 | 0 |
| 1975098793 | `More Combat Animation`, `MCA Extended Edition patch` | More Combat Animation　（Extended edition） | 4 | 925 |
| 2456724002 | `megakick_anim_fix` | MegaKick Animation Fix | 0 | 0 |
| 2508412096 | `RadiantFaces` | Radiant Better Faces & Eyes | 0 | 0 |
| 2692142481 | `Immersive non-combat animations` | Immersive non-combat animation | 4 | 26 |
| 2725549481 | `Great Anims Mod` | Great Animations Mod | 2 | 118 |
| 2810262017 | `sleepanim` | Wakigawa's Animation Overhaul | 2 | 24 |
| 2922713981 | `DigCombatAnimation` | GROUNDED: Basic Attack Animations | 2 | 21 |
| 3033792471 | `ORA attack animation` | OraOraOraOraOra (Rush Beatdown Attack Animation) | 2 | 2 |
| 3042247461 | `MCA Battle Fury` | Better More Combat Animations | 0 | 0 |
| 3066628535 | `Animation - Collection Pack` | MEGA All-In-One Compatibility Pack | 0 | 0 |
| 3227496718 | `KnightsOfBD` | Iron Will Faction | 0 | 0 |
| 3289699139 | `GROUNDED2 Combat Animations` | GROUNDED 2: Combat Animations | 2 | 311 |
| 3404778105 | `GROUNDED 2 Remove Blowbacks` | GROUNDED 2: Remove Blowbacks | 0 | 0 |
| 3622978817 | `Yet More Idle Animations` | Yet More Idle Animations | 2 | 292 |
| 3623708350 | `Yet More Idle Animations AGO Edition` | Yet More Idle Animations AGO Edition | 2 | 50 |
| 3638161797 | `KenshiExtensionPlugin` | KenshiExtensionPlugin (RE_Kenshi) | 0 | 0 |
| 3657926994 | `New Aesthetic Idle Animations` | New Aesthetic Idle Animations | 2 | 392 |
| 3675880187 | `SentientSands` | SentientSands | 0 | 0 |
| 3703458265 | `Dust` | Dust - A Kenshi Rendering Framework | 0 | 0 |
| 3728608989 | `SpeedTweaks` | SpeedTweaks (RE_Kenshi) | 0 | 0 |
| 3730136323 | `GatePushFix` | Gate Push Fix (RE_Kenshi) | 0 | 0 |
| 3731036037 | `AttachmentOptimization` | Attachment Optimization (RE_Kenshi) | 0 | 0 |
| 3737815826 | `=Dead body=` | Dead bodies | 0 | 0 |
| 3744328951 | `KenshiAITweaks` | Kenshi AI Tweaks | 0 | 0 |
| 3750141111 | - |  | 0 | 0 |
| 3751904892 | - |  | 0 | 0 |
| 3771480738 | `MultiXPMining` | Multi XP - Mining | 0 | 0 |
| 3774745195 | `Proving Grounds` | Proving Grounds 1.3 — The Grand Arena | 0 | 0 |
| 3775632320 | `Live Streets ENG` | Live Streets ENG | 0 | 0 |
| 3778746024 | `HarvestOrgans` | Organ Harvesting | 0 | 0 |
| 3779464387 | `KillCounter` | Kill Counter | 0 | 0 |
| 3782553319 | `European Weapons Pack` | European Weapons Pack | 0 | 0 |
| 3786090885 | `Kenshi200Lvl` |  | 0 | 0 |
| 3791565594 | `FallDamage` | Realistic Falls | 0 | 0 |
| 3792126203 | `BetterPhysics` | Better Physics | 0 | 0 |
| 3797113265 | `CannibalismTask` | CannibalismTask | 0 | 0 |
| 3801938260 | `Cool Ragdolls` | [ReKenshi] Cool Ragdolls - Hit Reactions | 0 | 0 |
| 3802456502 | `KEO` | Kenshi Engine Optimizations | 0 | 0 |
| 3812165089 | `Nitoryu` | Nitoryu: Dual Wielding Combat System | 2 | 138 |
| 3828506872 | `Visceral Blood` | Visceral Blood (RE_KENSHI) | 0 | 0 |
| 3828708454 | `SlaverMod` | SlaverMod | 0 | 0 |
| 3836387765 | `Drifter's Wasteland Armor Pack` | Drifter's Wasteland Armor Pack | 0 | 0 |
| 3837720391 | `Gore Profundo` | Gore | 0 | 0 |
| 3838294517 | `BowMod` | BowMod[1.0] | 8 | 18 |
| 3838915159 | `Brutality` | [MeitouClient] Brutality - gore and dismembermen | 0 | 0 |
| 705119823 | `256 Squad Limit` | 256 Recruitment Limit | 0 | 0 |
| 775181254 | `Faction Caravans` | Faction Caravans | 0 | 0 |
| 801086218 | `Fast xp` | 5x xp | 0 | 0 |
| 897201090 | `shops have more blueprint +` | shops have more blueprints + | 0 | 0 |
| 937096807 | `shops have more items +` | shops have more items + | 0 | 0 |

### 3.2 Los 42 `.skeleton` del workshop

| item | ruta | huesos | versión | tipo | anims |
|---|---|---|---|---|---|
| 1589668839 | `Animations\female_crucifix.skeleton` | 30 | v1.80 | humano (female) | 1 |
| 1589668839 | `Animations\male_crucifix.skeleton` | 30 | v1.80 | humano (male) | 1 |
| 1630760930 | `animations\AOM_ANIMATION_female.skeleton` | 30 | v1.80 | humano (female) | 3 |
| 1630760930 | `animations\AOM_ANIMATION_male.skeleton` | 30 | v1.80 | humano (male) | 3 |
| 1630760930 | `animations\AOM_ANIMATIONV2_female.skeleton` | 30 | v1.80 | humano (female) | 11 |
| 1630760930 | `animations\AOM_ANIMATIONV2_male.skeleton` | 30 | v1.80 | humano (male) | 11 |
| 1691422256 | `character\meshes\female_skeleton\COMBAT_animation_female.skeleton` | 30 | v1.80 | humano (female) | 116 |
| 1691422256 | `character\meshes\male_skeleton\COMBAT_animation_male.skeleton` | 30 | v1.80 | humano (male) | 116 |
| 1975098793 | `Extended editon\More Combat Animation\character\meshes\female_skeleton\COMBAT_animation_female.skeleton` | 30 | v1.80 | humano (female) | 230 |
| 1975098793 | `Extended editon\More Combat Animation\character\meshes\female_skeleton\COMBAT_animation_female_Savage.skeleton` | 30 | v1.80 | humano (female) | 230 |
| 1975098793 | `Extended editon\More Combat Animation\character\meshes\male_skeleton\COMBAT_animation_male.skeleton` | 30 | v1.80 | humano (male) | 233 |
| 1975098793 | `Extended editon\More Combat Animation\character\meshes\male_skeleton\COMBAT_animation_male_Savage.skeleton` | 30 | v1.80 | humano (male) | 232 |
| 2692142481 | `character\female animations set 1 v10.skeleton` | 30 | v1.80 | humano (female) | 6 |
| 2692142481 | `character\female animations set 2 v3.skeleton` | 30 | v1.80 | humano (female) | 8 |
| 2692142481 | `character\male Animations set 1 v7.skeleton` | 30 | v1.80 | humano (male) | 6 |
| 2692142481 | `character\male animations set 2 v5.skeleton` | 30 | v1.80 | humano (male) | 6 |
| 2725549481 | `character\meshes\female_skeleton\FEMALE_Great_animation_mod.skeleton` | 30 | v1.80 | humano (female) | 54 |
| 2725549481 | `character\meshes\male_skeleton\MALE_Great_animation_mod.skeleton` | 30 | v1.80 | humano (male) | 64 |
| 2810262017 | `character\meshes\female_skeleton\female_waki_patched.skeleton` | 30 | v1.10 | humano (female) | 12 |
| 2810262017 | `character\meshes\male_skeleton\3.skeleton` | 30 | v1.10 | humano (male) | 12 |
| 2922713981 | `character\meshes\female_skeleton\CombatAnimFemale.skeleton` | 30 | v1.10 | humano (female) | 7 |
| 2922713981 | `character\meshes\male_skeleton\CombatAnimMALE.skeleton` | 30 | v1.10 | humano (male) | 14 |
| 3033792471 | `character\meshes\female_skeleton\ORA_female_skeleton.skeleton` | 30 | v1.80 | humano (female) | 1 |
| 3033792471 | `character\meshes\male_skeleton\ORA_male_skeleton.skeleton` | 30 | v1.80 | humano (male) | 1 |
| 3289699139 | `character\meshes\female_skeleton\GROUNDED_Attack_Female.skeleton` | 30 | v1.10 | humano (female) | 109 |
| 3289699139 | `character\meshes\male_skeleton\GROUNDED_Attack_Male.skeleton` | 30 | v1.10 | humano (male) | 202 |
| 3622978817 | `character\meshes\female_skeleton\mm_YMIA_Momayo_00_main_F.skeleton` | 30 | v1.80 | humano (female) | 146 |
| 3622978817 | `character\meshes\male_skeleton\mm_YMIA_Momayo_00_main_M.skeleton` | 30 | v1.80 | humano (male) | 146 |
| 3623708350 | `character\meshes\female_skeleton\mm_YMIA_AGO_main_F.skeleton` | 30 | v1.80 | humano (female) | 25 |
| 3623708350 | `character\meshes\male_skeleton\mm_YMIA_AGO_main_M.skeleton` | 30 | v1.80 | humano (male) | 25 |
| 3657926994 | `character\meshes\female_skeleton\female_skeleton.skeleton` | 30 | v1.80 | humano (female) | 192 |
| 3657926994 | `character\meshes\male_skeleton\male_skeleton.skeleton` | 30 | v1.80 | humano (male) | 200 |
| 3812165089 | `character\meshes\female_skeleton\Nitoryu_L3_female.skeleton` | 30 | v1.80 | humano (female) | 69 |
| 3812165089 | `character\meshes\male_skeleton\Nitoryu_L3_male.skeleton` | 30 | v1.80 | humano (male) | 69 |
| 3838294517 | `character\female\bowmod_female.skeleton` | 30 | v1.80 | humano (female) | 6 |
| 3838294517 | `character\male\bowmod_male.skeleton` | 30 | v1.80 | humano (male) | 6 |
| 3838294517 | `meshes\bowmod_english_long_bow.skeleton` | 38 | v1.80 | arco (prop) | 1 |
| 3838294517 | `meshes\bowmod_horn_bow.skeleton` | 46 | v1.80 | arco (prop) | 1 |
| 3838294517 | `meshes\bowmod_recurve_bow.skeleton` | 42 | v1.80 | arco (prop) | 1 |
| 3838294517 | `meshes\bowmod_recurve_bow_2.skeleton` | 44 | v1.80 | arco (prop) | 1 |
| 3838294517 | `meshes\bowmod_short_bow.skeleton` | 40 | v1.80 | arco (prop) | 1 |
| 3838294517 | `meshes\bowmod_yumi.skeleton` | 48 | v1.80 | arco (prop) | 1 |

### 3.3 Lectura rápida del mapa

- **Los mods de combate** son cuatro: `1691422256` (More Combat Animation),
  `1975098793` (MCA Extended Edition, que **incluye** al anterior + 118
  animaciones nuevas), `3289699139` (GROUNDED2) y `3812165089` (Nitoryu).
- **Los mods de idle/social** son `2692142481`, `2725549481`, `3622978817`,
  `3623708350` y `3657926994`. Este último es especial (§4.3).
- **`3838294517` (BowMod)** trae 6 `.skeleton` de arco con 38–48 huesos: son los
  únicos esqueletos no humanos del Workshop y **no sirven para el rig Biped**.
- **`3066628535` (Animation - Collection Pack)** es el `.mod` más grande
  (50 MB) y **no trae ni una animación**: es un parche de compatibilidad con una
  descripción enorme. Verificado: 0 apariciones de `[Serializer_v1.80]`.
- Los `.img` del Workshop (69 ficheros, 16–970 KB) son contenedores de datos FCS,
  no de mallas ni esqueletos.

## 4. Comparación con la base (`anim_all.csv`)

### 4.1 Animaciones nuevas

**2.217 de 2.579 filas (86 %) son nombres que la base no tiene**: 821 nombres
únicos. No es que los mods "añadan 821 ataques": la mayoría son variantes
male/female del mismo nombre y duplicados entre `COMBAT_animation_*` y
`*_Savage`.

Ojo con la palabra "nueva": aquí significa **respecto a la base del juego**. Un
mod puede reutilizar un nombre de *otro mod* (MCA Extended reusa 116 de MCA
base) y eso no se ve en esta columna; se trata en §4.4.

| item | mod | anims | nuevas | re-timadas | iguales |
|---|---|---|---|---|---|
| 1975098793 | More Combat Animation (Extended) | 925 | 925 | 0 | 0 |
| 3657926994 | New Aesthetic Idle Animations | 392 | 52 | 144 | 196 |
| 3289699139 | GROUNDED2 Combat Animations | 311 | 311 | 0 | 0 |
| 3622978817 | Yet More Idle Animations | 292 | 292 | 0 | 0 |
| 1691422256 | More Combat Animation | 232 | 232 | 0 | 0 |
| 3812165089 | Nitoryu | 138 | 138 | 0 | 0 |
| 2725549481 | Great Anims Mod | 118 | 118 | 0 | 0 |
| 3623708350 | Yet More Idle Animations AGO | 50 | 50 | 0 | 0 |
| 1630760930 | AnimationOverhaul (AOM) | 28 | 28 | 0 | 0 |
| 2692142481 | Immersive non-combat animations | 26 | 6 | 12 | 8 |
| 2810262017 | sleepanim | 24 | 22 | 2 | 0 |
| 2922713981 | DigCombatAnimation | 21 | 21 | 0 | 0 |
| 3838294517 | BowMod | 18 | 18 | 0 | 0 |
| 1589668839 | Crucifixion | 2 | 2 | 0 | 0 |
| 3033792471 | ORA attack animation | 2 | 2 | 0 | 0 |

Reparto por categoría (todas las filas, 2.579): ataque 1.179, idle 356,
bloqueo 123, locomoción 79, esquiva 36, trabajo 36, otro 770. El "otro" son
casi todos los `-ymia.000…145` (poses numeradas sin nombre descriptivo, items
`3622978817`/`3623708350`) y algún nombre propio suelto.

**Ningún mod reutiliza la nomenclatura vanilla para las espadas.** Kenshi llama
a los cortes `chop left`, `chop down`, `heavy downcut`…; los mods usan términos
japoneses (`zangeki`, `rengeki`, `tuki`, `kiriharai`, `issen`, `yoroinuki`) o
nombres propios (`OrochiCutLeft`, `Great sword slash`). Consecuencia práctica:
un mod **no puede** "mejorar" `chop left` sin reescribir el `.mod`; aporta
animaciones nuevas que el FCS tiene que referenciar.

### 4.2 Nombres de la base que el mod sí reemplaza

Solo tres items tocan nombres vanilla:

| item | qué hace | evidencia |
|---|---|---|
| `3657926994` | **re-exporta** el esqueleto masculino y femenino completos (200 / 192 anims) | §4.3 |
| `2692142481` | pone contenido real en huecos vanilla: `sleepinbed` 0,03 s → **2,0 / 2,67 s**, `sitting chair` 0,03 s → **3,5 s** | el hueco de 0,03 s = un frame, no era animación |
| `2810262017` | acorta `gotobed` 4,23 s → **3,20 s** (−24 %) | mano idéntica (Δ 0,03 u): es el mismo gesto acelerado |

Además `2692142481` re-tima `sitting idle` (10,90 → 10,37 s en el set 2, 9,07 s
en el set 1) y `sleeponfloor` (1,67 → 1,40 s) sin cambiar la pose (Δ mano
≤ 0,12 m).

### 4.3 El caso `3657926994`: no son animaciones nuevas, es un re-export

Es el hallazgo que más afecta a nuestras medidas. El mod sustituye **el mismo
fichero** (`character/meshes/male_skeleton/male_skeleton.skeleton`) por una
copia con 200 animaciones (174 vanilla + 26 idles) y **todas las duraciones
cambian**. No es un rediseño:

- Las poses son **idénticas** a la base: `chop left`, `idle_stand_normal`,
  `walk upper`, `heavy swing` dan Δ de mano **0,00 u** contra el vanilla.
- Todas las duraciones nuevas son **múltiplos de 0,02 s**; las vanilla son
  múltiplos de 1/30 s (0,0333). Es una re-exportación a **50 fps**.
- El cambio va de −4,0 % a **+20 %** (las animaciones de un solo frame pasan de
  0,0333 a 0,04 s: +20 %), con mediana +1,0 %.

Consecuencia: si algún día se usa este esqueleto como fuente, los tiempos de
`combat_timings.csv` (medidos sobre la base) quedan desviados hasta un 4 %.
No rompe nada, pero hay que saberlo antes de mezclar.

### 4.4 `1975098793` (MCA Extended) es `1691422256` estirado ×25/24

La Extended Edition **contiene** a la base (116 nombres, uno solo no aparece:
`hatchet_rengeki5`) y añade 118 nombres nuevos. De los 116 comunes, **115 tienen
otra duración** y el factor es constante:

| animación | base | Extended | ratio |
|---|---|---|---|
| `New_katana_zangeki1..7` | 1,600 s | 1,667 s | 1,0417 |
| `New_katana_tuki1` | 2,000 s | 2,083 s | 1,0417 |
| `New_katana_rengeki1` | 2,200 s | 2,292 s | 1,0417 |
| `New_katana_rengeki3` | 2,400 s | 2,500 s | 1,0417 |
| `New_katana_rengeki4` | 2,800 s | 2,917 s | 1,0417 |

Es decir **×1,04167 (25/24)**: otro re-export a distinto frame rate. Las dos
versiones del mod son mutuamente excluyentes por ruta (§6.5): instalar las dos
deja la que cargue última.

## 5. Foco katana: qué aporta cada mod

### 5.1 Quién aporta ataques de espada (male, nombres únicos)

| item | mod | ataques espada | lateral | descendente | adelante | bloqueos | stances katana | mediana dur. | raíz mediana |
|---|---|---|---|---|---|---|---|---|---|
| 1975098793 | MCA Extended | **121** | 25 | 65 | 31 | 7 | 4 | 2,08 s | 16,5 u (1,65 m) |
| 1691422256 | More Combat Animation | 82 | 19 | 45 | 18 | 0 | 0 | 2,00 s | 14,7 u (1,47 m) |
| 3812165089 | Nitoryu | 37 | 6 | 18 | 13 | **21** | 0 | 1,30 s | **0,0 u** |
| 3289699139 | GROUNDED2 | 25 | 5 | 15 | 5 | 13 | 0 | 1,27 s | 10,5 u (1,05 m) |
| 2725549481 | Great Anims Mod | 12 | 3 | 4 | 5 | 2 | 0 | 1,97 s | 0,0 u |
| 2922713981 | DigCombatAnimation | 4 | 0 | 3 | 1 | 0 | 0 | 2,28 s | 2,4 u (0,24 m) |

(todo en nombres únicos por item; MCA Extended trae además la variante `_Savage`
de cada sexo y MCA base las dos versiones de sexo, que no se cuentan aparte)

Frente a la base: los 7 ataques de katana vanilla que medimos tienen mediana
**1,63 s** (0,97–2,83 s). Los mods de combate van **más lentos** (MCA 2,00–2,08 s,
+23–28 %); Nitoryu y GROUNDED2 van más rápidos (1,27–1,30 s) y **sin raíz
horneada**, que es lo que nos interesa para un clip en el sitio.

### 5.2 Top 3 para nuestro clip (humano, espada, combate)

**1. `1975098793` — More Combat Animation Extended Edition.**
La biblioteca de katana más completa del Workshop: 121 ataques (25 laterales,
65 descendentes, 31 estocadas), 7 bloqueos con nombre de katana, 4 guardias
(`stand 1 katana MCA 1…4`), male + female + variantes `_Savage`, bind vanilla
salvo cuello/cabeza (§6.3). Es el único mod con guardia, corte, estocada y
bloqueo del mismo autor y estilo (GROUNDED2 también tiene `guard_katana_high` y
bloqueos, pero solo 25 ataques y de otro estilo).

**2. `1691422256` — More Combat Animation (base).**
Mismo autor y misma biblioteca sin la capa extendida: 82 ataques, **bind
exactamente vanilla** (Δ 0,000 u / 0,04°), útil como plan B si el desplazamiento
de cuello/cabeza de la Extended molesta, y como origen de los nombres que la
Extended re-timó.

**3. `3812165089` — Nitoryu.**
Aunque el mod sea de dos katanas, trae lo que a los otros les falta: **desenvainar
/ envainar / chiburi** (`nitoryu dual draw`, `dual sheathe`, `chiburi`), 21
bloqueos (incluidos `main overhead block` y sus variantes de impacto) y
**raíz = 0,0 u**: se puede retargetear sin quitar desplazamiento. Bind idéntico al
vanilla. De sus 37 ataques, 4 son de mano principal (`nitoryu main chop`,
`main level cut`, `main short cut`, `main hand cut`), 6 `off` y 5 `dual`; los
otros 22 son cortes con nombre propio (`double chop`, `twin sweep`, `three cuts`,
`one two`, `x cut`…) que también sirven con una sola espada.

*(Cuarto, por si hace falta más material de bloqueo y guardia: `3289699139`
GROUNDED2, 25 ataques y 13 bloqueos, raíz 1,05 m.)*

### 5.3 La secuencia concreta (MCA Extended, male)

Orden propuesto, con las cifras medidas. `pico`/`golpe` son fracción de la
duración; `golpe_u` en unidades (×0,1 = m); `raíz` es el avance de pelvis
horneado que **hay que quitar**.

| # | animación | dur. | pico | golpe | `golpe_u` (x,y,z) | clase | raíz | papel |
|---|---|---|---|---|---|---|---|---|
| 1 | `stand 1 katana MCA 1` | 1,67 s | — | — | — | guardia (23 tracks) | 0 | espera con la hoja arriba a la izquierda (mano a −0,38 / +0,63 / +0,32 m de la pelvis) |
| 2 | `katana_kiriharai` | 1,67 s | 59,4 % | 46,9 % | +7,48 / −2,02 / +4,26 | **lateral** | −7,3 u | barrido horizontal: la mano cruza de +0,26 a −0,67 m en ~0,17 s |
| 3 | `New_katana_tuki1` | 2,08 s | 65,6 % | 62,5 % | +0,66 / −1,37 / **+9,22** | **estocada** | −1,1 u | 0,92 m de extensión adelante |
| 4 | `katana_zangeki1` | 1,88 s | 53,1 % | 62,5 % | +1,85 / −5,25 / +5,88 | **descendente** | +18,2 u | el más rápido de los katana: **138 u/s** (13,8 m/s) de mano — el máximo absoluto de la biblioteca es `katana_zangeki2` con 145 u/s |
| 5 | `blk front hi katana` | 0,42 s | — | — | — | bloqueo (26 tracks) | 0 | cierre corto; alternativa `blk thrust katana` (0,42 s) |

Por qué ese orden:

- Los tres cortes van **lateral → estocada → descendente**: es el orden que
  cubre los tres planos sin repetir arco, y el descendente (`zangeki1`) es el
  que más rápido mueve la mano de los tres, así que cierra.
- **La única unión exacta que existe en los datos** es `New_katana_tuki1` →
  `katana_zangeki1`/`katana_zangeki2`: la pose final de la estocada es la inicial
  del descendente con **0,00 u** de diferencia (quitando la raíz). El resto de
  pares están a 5–8 u (0,5–0,8 m) porque cada ataque empieza y acaba en la
  guardia del autor, no en la pose del golpe anterior. O sea: el mod **no trae
  combos ya encadenados**; el encadenado lo hace nuestro `Retimer`.
- Los `rengeki`/`master_strike` **sí** son multigolpe de verdad
  (`katana_rengeki1`, 2,62 s, 3 golpes; `legendary katana master_strike`, 3,38 s).

Si solo se toca **un** golpe del clip (lo que pide el M0 ahora):

- descendente: **`katana_zangeki1`** (1,88 s, amago 53 %, golpe 63 %) o
  `katana_zangeki4` (1,67 s, amago 53 %, golpe 63 %, más vertical: −0,61 m).
- lateral: **`katana_kiriharai`** (1,67 s, amago 59 %, golpe 47 %).
- estocada: **`New_katana_tuki1`** (2,08 s, amago 66 %, golpe 63 %).

Y el dato que cambia el retiming: el tramo amago→golpe es **corto**. En el
descendente `katana_zangeki1` son **9,4 %** de la animación (0,18 s); en el
lateral y la estocada el pico de la mano y el latigazo caen casi juntos
(`kiriharai` 59 %/47 %, `tuki1` 66 %/63 %, o sea el golpe *antes* del pico más
alto). El clip de `main` en la base de esta pasada (`3563a6a`) pone `raised` en
40 % y `struck` en 65 % (25 % del total, 0,27 s) y el FCS marca el impacto de
`chop down` al 77 %. Base y mods coinciden en que **el golpe real cae antes**:
47–63 % del total, no 77 %.

## 6. Limitaciones e incompatibilidades

### 6.1 Huesos

- 36 esqueletos humanos, todos de **30 huesos** con nombres `Bip01 …` (Biped de
  3ds Max), los mismos que `male_skeleton`. El rig femenino lleva además
  `L Boob` / `R Boob` (28 de 30 son `Bip01`), así que un chequeo con `all()`
  clasifica mal a las hembras — está documentado en el código.
- 6 esqueletos de arco con **38–48 huesos** (props). Inservibles para el Biped.
- **Ninguno trae huesos nuevos en el cuerpo**: no hay dedos, ni cadenas de IK, ni
  huesos de arma distintos de `Bip01 Prop1/Prop2`.

### 6.2 Versiones

36 de 42 son `[Serializer_v1.80]`; 6 son `[Serializer_v1.10]`: los dos de
`2810262017` (sleepanim), los dos de `2922713981` (DigCombatAnimation) y los dos
de `3289699139` (GROUNDED2). El parser los lee igual (el layout del keyframe se
deduce de su longitud).

### 6.3 Bind pose: no todos son vanilla

Comparado con `male_skeleton` / `female_skeleton` de la base:

| item | desviación máxima del bind | qué huesos |
|---|---|---|
| `1975098793` MCA Ext | **1,07 u (0,107 m) y 7,9°** | `Neck`, `Head`, `HeadNub`, `Jaw`, `Spine2`, clavículas |
| `1630760930` AOM | 3,72 u (0,37 m) en `Prop1` (giro 135° en female) | solo el hueso del arma |
| `2725549481` Great Anims | 0,26 u (0,026 m) / 4,1° en `Pelvis` | re-export con deriva |
| `2810262017` sleepanim | 0,26 u / 4,1° en `Pelvis` | ídem |
| `2692142481` Immersive | 0,18 u / 2,8° en `Pelvis` | ídem |
| `1691422256`, `3289699139`, `3812165089`, `3657926994`, `3622978817`, `3623708350`, `2922713981`, `3033792471`, `1589668839`, `3838294517` | **0,000 u / 0,04°** | idéntico al vanilla |

Consecuencia: en MCA Extended **los brazos, piernas y torso se transponen sin
error** (bind idéntico), pero si se aplican sus keyframes de cuello/cabeza sobre
el bind vanilla la cabeza sale **~8° girada**. Sus bloqueos tienen 25–26 tracks
de 30: los 4–5 restantes caen al bind, y eso solo funciona porque el bind
coincide.

### 6.4 Tracks parciales y keyframes que no llegan al final

- El 64 % de las animaciones humanas (male) animan **25–26 tracks de 30** y el
  89 % entre 24 y 27; el máximo son 29. No es un fallo: Kenshi deja al bind los
  huesos que no se mueven.
- `1691422256` tiene **26 de 2.884 tracks** cuyo último keyframe no llega a la
  duración (se quedan congelados). Es ruido de autoría, pero conviene saberlo
  antes de interpolar el final.

### 6.5 Colisiones de ruta (esto sí rompe)

Los mods de animación **sustituyen ficheros completos**, no fusionan:

| fichero | quién lo ocupa |
|---|---|
| `character/meshes/male_skeleton/male_skeleton.skeleton` | `3657926994` (re-export completo) |
| `character/meshes/male_skeleton/COMBAT_animation_male.skeleton` | `1691422256` **y** `1975098793` |
| `character/meshes/female_skeleton/COMBAT_animation_female.skeleton` | `1691422256` **y** `1975098793` |

Por eso MCA y MCA Extended **no se suman**: gana el que cargue último (orden de
`mods.cfg`). Y `3657926994` no añade idles "encima" de la base: la reemplaza
entera, así que mezclarlo con cualquier otro mod que toque el esqueleto humano
es una lotería.

### 6.6 Raíz horneada

Los ataques de MCA avanzan la pelvis **1,5–1,7 m** de mediana (hasta 9,5 m en
`heavy_zangeki7`). Nuestro clip no tiene track de posición y el rig M0 no tiene
raíz animada: **hay que quitar el track de `Bip01`** o el personaje patina. Los
de Nitoryu y Great Anims están en el sitio (0,0 u de mediana); GROUNDED2 mezcla
(1,05 m de mediana).

### 6.7 Nomenclatura

Como se dijo en §4.1: cero solapamiento con los nombres vanilla de espada. Las
animaciones nuevas solo se usan si el `.mod` las referencia en el FCS (tipos de
ataque) — cosa que ya hacen los mods, pero que **no** hereda nuestro juego.

## 7. Qué NO se puede usar

- **No se copia nada al juego.** Ni `.skeleton`, ni keyframes, ni las mallas
  `.mesh` de los mods, ni sus texturas `.dds`. Los mods son de terceros y su
  licencia es la del Workshop (no redistribuible); además el proyecto prohíbe
  reutilizar assets de Kenshi (regla 1 de `CLAUDE.md`).
- **No se versiona nada de esto.** `re/kenshi/reference/` y `re/kenshi/dumps/`
  están en `.gitignore`; los CSV de este informe se regeneran, no se publican.
- **No se usan sus `.mod` como dependencia**: el juego propio no lee FCS.
- Lo que **sí** se usa: números. Duraciones, fracciones de tiempo (pico/golpe),
  ángulos, desplazamientos en metros y la estructura de la secuencia. Eso entra
  en `game/scripts/bone_clip.gd` como constantes propias, igual que se hizo con
  la base (§5.3 de `docs/referencia-kenshi.md`).

## 8. Mallas (hecho: `scripts/ogre_mesh.py`)

El parser de mallas OGRE (`scripts/ogre_mesh.py`, carril AC) lee el
`MeshSerializer` y exporta OBJ+JSON a `re/kenshi/reference/mesh/` (ignorado).
Verificado con **554/554** mallas (base + Workshop), 75 checks
(`scripts/test_ogre_mesh.py`): la katana mide 1.18–1.27 m, hoja 4.3–4.7 cm y
guarda 10–11 cm, y el AABB cuadra con el chunk de bounds del fichero. Sigue
siendo **referencia local: se mide, no se importa al juego**.

## 9. Cómo regenerar

```bat
:: 0. (una vez) inventario de la base, si no esta
python scripts\ogre_keyframes.py "%K%\data" re\kenshi\dumps\anim_keyframes.csv

:: 1. inventario + medida + comparacion (2.579 animaciones)
python scripts\workshop_anim.py inventory

:: 2. ataques de espada con geometria del golpe (798 filas, ~4 min)
python scripts\workshop_anim.py katana --profile

:: 3. cadenas pose final -> pose inicial
python scripts\workshop_anim.py chains --mods 1975098793 --tol 0.5

:: 4. perfil de una animacion concreta
python scripts\workshop_anim.py profile ^
  --skeleton "%W%\1975098793\Extended editon\More Combat Animation\character\meshes\male_skeleton\COMBAT_animation_male.skeleton" ^
  --anim katana_zangeki1 --anim katana_kiriharai
```

`%K%` = carpeta de Kenshi; `%W%` = `steamapps\workshop\content\233860`.

Salidas (todas ignoradas por git):

| fichero | contenido |
|---|---|
| `re/kenshi/reference/workshop_anim.csv` | `item,mod,skeleton,animation,duration_s,keyframes,tracks` + `bones,version,family,sex,category,weapon,direction,status,base_duration_s` |
| `re/kenshi/reference/workshop_skeletons.csv` | un renglón por `.skeleton`: huesos, versión, familia, sexo, tamaño |
| `re/kenshi/reference/workshop_katana.csv` | ataques de espada + `pico,golpe,vmax,golpe_u,clase,raíz` |
| `re/kenshi/reference/workshop_chains.csv` | enlaces `from → to` con su distancia máxima |
| `re/kenshi/reference/workshop_summary.json` | conteos, nombres nuevos/re-timados, por item, por categoría |
| `re/kenshi/reference/vanilla_strokes.json` | los 7 ataques vanilla medidos con el mismo perfil (control) |

## 10. Límites de esta pasada

- Se miden **duraciones, poses y desplazamientos**, no se juzga el "feel". El
  juicio sigue siendo el A/B ciego.
- No se han volcado keyframes a JSON (serían cientos de MB). Los CSV llevan los
  agregados; `profile` vuelca lo que se pida.
- La clasificación lateral/descendente/adelante es **geométrica** (eje dominante
  del golpe con umbral 0,7) y está validada contra la base; en animaciones muy
  cortas o con la mano quieta puede quedar en `retroceso` o `lateral` por ruido.
- El `impact` medido aquí es el de la **mano**, no el de la hoja: la punta va más
  lejos y más rápido. Sirve para ordenar y retimar, no como frame exacto de daño.
- No se ha tocado `game/`, `MEMORIA.md`, `CLAUDE.md`, `docs/agentes.md` ni
  ficheros de otros carriles. Los scripts de referencia (`ogre_*.py`) son del
  carril E y no se han modificado.
