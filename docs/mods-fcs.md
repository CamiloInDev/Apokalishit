# Mods del workshop de Kenshi — datos FCS

> Carril K (datos de mods), 2026-11-29. Fuente: los **74 `.mod`** de
> `steamapps\workshop\content\233860` de la copia local, leídos con
> `kenshi-modkit` y cruzados con `gamedata.base` + `rebirth` + `Newwworld` +
> `Dialogue`. Los volcados viven en `re/kenshi/dumps/mods_workshop/<id>/`
> (**ignorado por git**); este documento y los scripts sí se versionan.
>
> No se copia contenido de los mods: solo **nombres de registro, `strid`,
> números y conteos**. Las animaciones que traen esos mods las mide el carril H
> desde los `.skeleton`; aquí solo se usan las duraciones de la base
> (`anim_all.csv`), por eso las técnicas con animación propia salen como «anim.
> propia» sin tiempo.

## 1. Cómo se regenera

```bat
:: 1) volcar cada .mod del workshop (74; si uno falla, sigue)
python scripts\mods_workshop_extract.py

:: 2) comparar con la base y sacar el informe de trabajo
python scripts\mods_workshop_diff.py

:: 3) opcional: indice ligero para el juego (solo id, nombre y conteos)
python scripts\mods_workshop_diff.py --index game\data\mods_index.json
```

| Script | Qué hace | Salida |
|---|---|---|
| `scripts/mods_workshop_extract.py` | barre el workshop, extrae cada `.mod` con `kenshi_extract.py` en un subproceso (un mod corrupto no tumba la tanda) | `dumps/mods_workshop/<id>/` + `manifest.json` |
| `scripts/mods_workshop_diff.py` | clasifica cada registro por `strid`, resuelve tiempos de las técnicas nuevas y lista equipo, razas, animaciones y renombrados | `dumps/mods_workshop/summary.json` + `report.txt` |
| `game/data/mods_index.json` | índice versionable: `{mod_id, name, counts}` por mod | sí se versiona (solo números) |

Rutas: workshop por defecto
`C:\Program Files (x86)\Steam\steamapps\workshop\content\233860`
(`--workshop` para cambiarla); salida `re/kenshi/dumps/mods_workshop`
(`--out`). Consola de Windows en cp1252 y algunos nombres traen kanji: usar
`$env:PYTHONIOENCODING="utf-8"` antes de `mods_workshop_diff.py`.

## 2. Cobertura

| | |
|---|---|
| `.mod` en el workshop | **74** (73 ids de taller; el `1975098793` trae dos ficheros) |
| extraídos | **74** |
| fallidos | **0** |
| con registros FCS | **54** (18.867 registros) |
| sin registros FCS | **20** (16 plugins de RE_Kenshi `.dll`, 3 solo assets, 1 parche vacío) |
| registros nuevos (solo de ese mod) | **15.036** |
| registros compartidos entre mods del taller | **497 apariciones de 200 `strid`** |
| registros que parchean base o mods conocidos | **3.322** |
| copias redundantes (mismo dato que el merge, sin cambios) | **12** |

Los 20 sin registros: `1613829988` Nice Map, `1630021836` Reduced Weather
Effects, `1839158586` Little Better Farm Fences, `1975098793` MCA Extended
Edition patch, `3638161797` KenshiExtensionPlugin, `3675880187` SentientSands,
`3703458265` Dust, `3728608989` SpeedTweaks, `3730136323` GatePushFix,
`3731036037` AttachmentOptimization, `3771480738` MultiXPMining, `3779464387`
KillCounter, `3786090885` Kenshi200Lvl, `3791565594` FallDamage, `3792126203`
BetterPhysics, `3797113265` CannibalismTask, `3801938260` Cool Ragdolls,
`3802456502` KEO, `3828506872` Visceral Blood, `3838915159` Brutality.
Son `[filetype 16]` con el `.mod` de 36–7777 B: llevan autor/descripción y
cero registros; su carga real son `.dll` (RE_Kenshi), `.mesh`, `.dds` o `.pu`
(partículas).

### Cómo se clasifica un registro

Un `.mod` guarda **solo los campos no vacíos** (merge campo a campo, nunca
reemplazo). La clave es el `strid` (`<n>-<fichero de origen>`):

| clase | regla | qué significa |
|---|---|---|
| nuevo | `strid` que solo declara ese mod | contenido propio |
| compartido | `strid` que declaran ≥2 mods del taller | se parchean entre ellos (MCA y sus variantes) |
| parche | `strid` de `gamedata.base` o de `rebirth`/`Newwworld`/`Dialogue` | toca un registro existente |
| redundante | parche sin ningún campo distinto | copia sin efecto |

Sin la clase «compartido» el conteo se infla: las 96 técnicas de
`1691422256` (More Combat Animation) reaparecen en `1975098793` y en
`3042247461` con el mismo `strid` (`1535343-More Combat Animation.mod`).

## 3. Tipos nuevos (agregado de los 74 mods)

| tipo | nuevos | tipo | nuevos |
|---|---:|---|---:|
| `ARMOUR` | 6.309 | `HEAD` | 119 |
| `DIALOGUE_LINE` | 2.689 | `BUILDING` | 93 |
| `RACE` | 1.874 | `FACTION` | 84 |
| `DIALOG_ACTION` | 768 | `MATERIAL_SPECS_CLOTHING` | 79 |
| `SQUAD_TEMPLATE` | 390 | `DIALOGUE_PACKAGE` | 71 |
| `TOWN` | 329 | `BUILDING_PART` | 53 |
| `COMBAT_TECHNIQUE` | **288** | `LIMB_REPLACEMENT` | 48 |
| `ANIMATION` | **287** | `BUILDINGS_SWAP` | 43 |
| `CHARACTER` | 210 | `WEAPON` | **42** |
| `AI_PACKAGE` | 173 | `ANIMATION_FILE` | **134** |
| `CONTAINER` | 160 | `STATS` | **40** |
| `ITEM` | 149 | `ANIMATION_EVENT` | 1 |
| `DIALOGUE` | 145 | `WORLD_EVENT_STATE` | 132 |

Parches sobre registros existentes, por tipo: `SQUAD_TEMPLATE` 919,
`BUILDING` 590, `RACE` 406, `CHARACTER` 247, `TOWN` 200, `DIALOGUE_LINE` 164,
`VENDOR_LIST` 132, `BIOME_GROUP` 115, `ARMOUR` 93, **`COMBAT_TECHNIQUE` 73**.

## 4. Conteos por mod

Mods con registros (54), por registros nuevos. «comp.» = compartidos con otro
mod del taller; «parches» = registros del merge que el mod modifica.

| mod | id | regs | nuevos | comp. | parches | tipos nuevos (top) |
|---|---|---:|---:|---:|---:|---|
| Animation - Collection Pack | `3066628535` | 8775 | 8555 | 98 | 122 | `ARMOUR` 6257, `RACE` 1873, `CONTAINER` 157, `ANIMATION_FILE` 130, `ITEM` 73 |
| Reactive World | `1358096888` | 3347 | 2970 | 0 | 375 | `DIALOGUE_LINE` 1478, `DIALOG_ACTION` 459, `TOWN` 320, `SQUAD_TEMPLATE` 206, `WORLD_EVENT_STATE` 128 |
| Live Streets ENG | `3775632320` | 822 | 735 | 0 | 87 | `DIALOGUE_LINE` 501, `DIALOG_ACTION` 117, `DIALOGUE` 42, `SQUAD_TEMPLATE` 28, `DIALOGUE_PACKAGE` 27 |
| Proving Grounds | `3774745195` | 600 | 590 | 0 | 10 | `DIALOGUE_LINE` 211, `SQUAD_TEMPLATE` 61, `CHARACTER` 59, `STATS` 29, `DIALOGUE` 28 |
| KnightsOfBD | `3227496718` | 414 | 347 | 43 | 24 | `DIALOGUE_LINE` 102, `DIALOG_ACTION` 97, `CHARACTER` 25, `SQUAD_TEMPLATE` 23, `DIALOGUE` 14 |
| Fix Relation(Healing)EN | `1950231883` | 336 | 317 | 0 | 19 | `DIALOGUE_LINE` 286, `DIALOG_ACTION` 29, `DIALOGUE` 2 |
| RadiantFaces | `2508412096` | 301 | 203 | 3 | 87 | `DIALOGUE_LINE` 87, `HEAD` 77, `DIALOG_ACTION` 25, `DIALOGUE` 11, `CHARACTER` 1 |
| KenshiAITweaks | `3744328951` | 949 | 167 | 0 | 782 | `AI_PACKAGE` 140, `DIALOG_ACTION` 14, `AI_TASK` 5, `DIALOGUE_LINE` 5, `DIALOGUE` 2 |
| More Combat Animation (anidado) | `1975098793` | 300 | 151 | 97 | 52 | `COMBAT_TECHNIQUE` 95, `ANIMATION` 54, `ANIMATION_EVENT` 1, `ANIMATION_FILE` 1 |
| Yet More Idle Animations | `3622978817` | 176 | 146 | 1 | 29 | `ANIMATION` 146 |
| GROUNDED2 Combat Animations | `3289699139` | 141 | 105 | 2 | 34 | `COMBAT_TECHNIQUE` 92, `ANIMATION` 13 |
| Aminals | `1774930987` | 105 | 77 | 12 | 16 | `DIALOGUE_LINE` 19, `ANIMAL_CHARACTER` 14, `DIALOG_ACTION` 13, `SQUAD_TEMPLATE` 7, `MATERIAL_SPECS_CLOTHING` 4 |
| Game_Starts_+ | `1889863101` | 67 | 61 | 0 | 4 | `CHARACTER` 20, `SQUAD_TEMPLATE` 19, `NEW_GAME_STARTOFF` 17, `WEAPON` 2, `TOWN` 2 |
| European Weapons Pack | `3782553319` | 148 | 58 | 0 | 90 | `WEAPON` 22, `RESEARCH` 16, `CHARACTER` 8, `SQUAD_TEMPLATE` 7, `WORLD_EVENT_STATE` 3 |
| Great Anims Mod | `2725549481` | 100 | 56 | 1 | 43 | `COMBAT_TECHNIQUE` 55, `ANIMATION` 1 |
| Nitoryu | `3812165089` | 53 | 52 | 0 | 1 | `COMBAT_TECHNIQUE` 38, `SQUAD_TEMPLATE` 5, `BUILDING` 3, `RESEARCH` 3, `VENDOR_LIST` 2 |
| Faction Caravans | `775181254` | 79 | 43 | 0 | 36 | `SQUAD_TEMPLATE` 21, `ITEM` 17, `CHARACTER` 2, `ANIMAL_CHARACTER` 1, `WORLD_EVENT_STATE` 1 |
| Breadnought's Facepaints | `1594139093` | 44 | 42 | 0 | 2 | `HEAD` 42 |
| Cannibal_Expansion | `1654903438` | 90 | 42 | 22 | 26 | `STATS` 8, `COLOR_DATA` 6, `MATERIAL_SPECS_WEAPON` 6, `MATERIAL_SPECS_CLOTHING` 5, `CHARACTER` 4 |
| AnimationOverhaul | `1630760930` | 106 | 38 | 2 | 66 | `ITEM` 15, `MATERIAL_SPECS_CLOTHING` 11, `ANIMATION` 11, `BUILDING_FUNCTIONALITY` 1 |
| =Dead body= | `3737815826` | 44 | 38 | 0 | 6 | `BUILDING` 18, `BUILDING_PART` 18, `MATERIAL_SPEC` 1, `RESEARCH` 1 |
| Drifter's Wasteland Armor Pack | `3836387765` | 49 | 38 | 0 | 11 | `ARMOUR` 32, `MATERIAL_SPECS_CLOTHING` 6 |
| BowMod | `3838294517` | 75 | 33 | 0 | 42 | `ANIMATION` 6, `MATERIAL_SPECS_WEAPON` 6, `CROSSBOW` 6, `CHARACTER` 6, `RESEARCH` 3 |
| Gore Profundo | `3837720391` | 44 | 29 | 0 | 15 | `ITEM` 20, `MATERIAL_SPECS_CLOTHING` 9 |
| Yet More Idle Animations AGO Edition | `3623708350` | 55 | 26 | 0 | 29 | `ANIMATION` 25, `ANIMATION_FILE` 1 |
| New Aesthetic Idle Animations | `3657926994` | 26 | 26 | 0 | 0 | `ANIMATION` 26 |
| MedicalBeds | `1408051707` | 25 | 18 | 0 | 7 | `BUILDING` 4, `RESEARCH` 4, `BUILDING_PART` 4, `MATERIAL_SPEC` 2, `ITEM` 2 |
| Desert divers | `1883150676` | 77 | 17 | 6 | 54 | `SQUAD_TEMPLATE` 4, `MATERIAL_SPECS_CLOTHING` 3, `VENDOR_LIST` 2, `RESEARCH` 2, `CONTAINER` 1 |
| SlaverMod | `3828708454` | 12 | 10 | 0 | 2 | `SQUAD_TEMPLATE` 3, `CHARACTER` 2, `NEW_GAME_STARTOFF` 1, `AI_PACKAGE` 1, `MATERIAL_SPECS_CLOTHING` 1 |
| Crucifixion | `1589668839` | 36 | 9 | 1 | 26 | `BUILDING_PART` 3, `MATERIAL_SPEC` 3, `BUILDING_FUNCTIONALITY` 1, `ANIMATION` 1, `BUILDING` 1 |
| DigCombatAnimation | `2922713981` | 34 | 7 | 1 | 26 | `COMBAT_TECHNIQUE` 7 |
| Better Crop Fences | `1631820298` | 27 | 6 | 0 | 21 | `BUILDING_PART` 4, `MATERIAL_SPEC` 2 |
| Slopeless | `1740462542` | 542 | 6 | 0 | 536 | `BUILDING` 6 |
| sleepanim | `2810262017` | 39 | 5 | 1 | 33 | `ANIMATION` 3, `ITEM` 1, `MATERIAL_SPECS_CLOTHING` 1 |
| HarvestOrgans | `3778746024` | 4 | 4 | 0 | 0 | `ITEM` 4 |
| Hard labor uses strength | `1450242948` | 17 | 3 | 0 | 14 | `BUILDING_FUNCTIONALITY` 3 |
| The Ultimate Turret | `1527426384` | 4 | 3 | 0 | 1 | `BUILDING` 1, `GUN_DATA` 1, `RESEARCH` 1 |
| Peeler Machine | `1396056759` | 3 | 1 | 0 | 2 | `RESEARCH` 1 |
| Immersive non-combat animations | `2692142481` | 32 | 1 | 2 | 29 | `ANIMATION` 1 |
| ORA attack animation | `3033792471` | 17 | 1 | 1 | 15 | `COMBAT_TECHNIQUE` 1 |
| Defensive Gates 10x HP & 50% quicker repair | `1592438009` | 5 | 0 | 0 | 5 | — |
| Baleur Defence Buff | `1597414408` | 78 | 0 | 0 | 78 | — |
| Martial Arts Fast Dodger | `1615762959` | 2 | 0 | 0 | 2 | — |
| Weaklings give XP | `1616003450` | 1 | 0 | 0 | 1 | — |
| Weaklings Always Give XP | `1616499705` | 1 | 0 | 0 | 1 | — |
| More Combat Animation (v1) | `1691422256` | 129 | 0 | 97 | 32 | — |
| NPCs Have Skeleton Repair Kits | `1785085767` | 138 | 0 | 0 | 138 | — |
| megakick_anim_fix | `2456724002` | 2 | 0 | 0 | 2 | — |
| MCA Battle Fury | `3042247461` | 138 | 0 | 96 | 42 | — |
| GROUNDED 2 Remove Blowbacks | `3404778105` | 1 | 0 | 1 | 0 | — |
| 256 Squad Limit | `705119823` | 1 | 0 | 0 | 1 | — |
| Fast xp | `801086218` | 1 | 0 | 0 | 1 | — |
| shops have more blueprint + | `897201090` | 70 | 0 | 5 | 65 | — |
| shops have more items + | `937096807` | 185 | 0 | 5 | 180 | — |

## 5. Técnicas de combate (foco M0)

**288 técnicas nuevas + 96 registros que comparten 3 mods (288 apariciones) =
384 `strid` de técnica distintos.** Además, **73 técnicas de la base** reciben
parches (de ellas, 56 tocan tiempos). Los campos que se
leen son los de siempre: `string.anim name`, `float.anim hesitate point`,
`float.anim stop frame 1/2`, `float.anim blocked frame 1/2`,
`float.acceptable end time`, `float.anim speed mult`, `float.num frames`,
`long.num techniques`, `long.power 1/2`, `float.chance`,
`long.attack direction 1/2` y los `bool.<categoría de arma>`.

Tiempos: `fraccion = valor` (si `num frames` ≤ 1) o `valor / num frames`;
`hesitate_s = fraccion × duracion_anim / anim_speed_mult`. Las animaciones que
solo existen en el mod no tienen duración aquí: las mide el carril H.

### 5.1 Por mod

| mod | id | nuevas | ataque | bloqueo | anim. propia | anim. de la base |
|---|---|---:|---:|---:|---:|---:|
| More Combat Animation (extendida) | `1975098793` | 95 | 84 | 11 | 93 | 2 |
| GROUNDED2 Combat Animations | `3289699139` | 92 | 76 | 16 | 92 | 0 |
| Great Anims Mod | `2725549481` | 55 | 48 | 7 | 55 | 0 |
| Nitoryu | `3812165089` | 38 | 38 | 0 | 0 | **38** |
| DigCombatAnimation | `2922713981` | 7 | 7 | 0 | 7 | 0 |
| ORA attack animation | `3033792471` | 1 | 1 | 0 | 1 | 0 |
| More Combat Animation (mismo `strid` en v1, extendida y Battle Fury) | `1691422256`, `1975098793`, `3042247461` | 96 | 87 | 9 | 95 | 1 |

**Nitoryu es el único que se puede consumir hoy en `combat.json` sin esperar al
carril H**: sus 38 técnicas usan animaciones de la base ya medidas
(`chop left`, `chop down`, `chop down static`, `downward combo`, `bigchopv2`,
`flyknee`, `ma chudan`, `ma 2strike`). Ojo: **no marcan ninguna categoría de
arma** (`bool.katanas`… a 0), así que en el selector quedarían disponibles para
cualquier arma salvo que se filtren por nombre.

### 5.2 Las 40 con animación de la base medida (usables ya)

| técnica | mod | animación | dur | speed | hesitate | impacto | fin | power | chance | arma |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| Cut left katana | `1975098793` | chop left | 1.067 | 1.55 | 0.344 | 0.688 | 0.654 | 100 | 1.0 | katanas |
| heavy downcut v2 katana | `1975098793` | bigchopv2 | 2.833 | 1.4 | 0.405 | 0.911 | 1.72 | 100 | 1.0 | katanas |
| Nitoryu X cut | `3812165089` | chop down static | 1.3 | 1.1 | 0.473 | 0.532 | 1.123 | 80 | 0.8 | — |
| Nitoryu advancing three | `3812165089` | flyknee | 2.667 | 1.15 | 0.464 | 1.113 | 1.971 | 80 | 0.8 | — |
| Nitoryu beat and cut | `3812165089` | ma chudan | 1.6 | 1.2 | 0.8 | 0.96 | 1.267 | 100 | 1.0 | — |
| Nitoryu big chop | `3812165089` | bigchopv2 | 2.833 | 1.3 | 0.436 | 1.003 | 1.853 | 100 | 1.0 | — |
| Nitoryu big chop 2 | `3812165089` | bigchopv2 | 2.833 | 1.3 | 0.436 | 1.046 | 1.853 | 70 | 1.0 | — |
| Nitoryu cross slash | `3812165089` | chop left | 1.067 | 1.55 | 0.344 | 0.688 | 0.654 | 70 | 0.8 | — |
| Nitoryu dash slash | `3812165089` | flyknee | 2.667 | 1.5 | 0.356 | 1.316 | 1.511 | 90 | 3.0 | — |
| Nitoryu double chop | `3812165089` | chop down static | 1.3 | 1.0 | 0.78 | 0.871 | 1.235 | 100 | 1.0 | — |
| Nitoryu dual cut | `3812165089` | ma chudan | 1.6 | 1.2 | 0.8 | 0.96 | 1.267 | 100 | 1.0 | — |
| Nitoryu fan sweep | `3812165089` | ma chudan | 1.6 | 1.2 | 0.8 | 0.933 | 1.267 | 70 | 0.8 | — |
| Nitoryu figure eight | `3812165089` | ma 2strike | 1.9 | 1.2 | 0.633 | 0.792 | 1.504 | 70 | 0.8 | — |
| Nitoryu head wrap | `3812165089` | ma 2strike | 1.9 | 1.2 | 0.633 | 0.792 | 1.504 | 75 | 0.8 | — |
| Nitoryu leg cut | `3812165089` | chop down static | 1.3 | 1.3 | 0.6 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu main-hand backhand | `3812165089` | chop down static | 1.3 | 1.3 | 0.5 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu main-hand chest cut | `3812165089` | chop left | 1.067 | 1.1 | 0.485 | 0.97 | 0.921 | 100 | 1.0 | — |
| Nitoryu main-hand chop | `3812165089` | chop down static | 1.3 | 1.3 | 0.5 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu main-hand level cut | `3812165089` | chop down static | 1.3 | 1.3 | 0.5 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu off-hand backhand | `3812165089` | chop down static | 1.3 | 1.3 | 0.5 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu off-hand belly cut | `3812165089` | chop down static | 1.3 | 1.3 | 0.5 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu off-hand chest cut | `3812165089` | chop left | 1.067 | 1.1 | 0.485 | 0.97 | 0.921 | 100 | 1.0 | — |
| Nitoryu off-hand combo | `3812165089` | downward combo | 1.733 | 1.2 | 0.578 | 0.762 | 1.372 | 80 | 0.8 | — |
| Nitoryu off-hand cut | `3812165089` | chop left | 1.067 | 1.55 | 0.344 | 0.688 | 0.654 | 100 | 1.0 | — |
| Nitoryu off-hand cut static | `3812165089` | chop left | 1.067 | 1.45 | 0.368 | 0.736 | 0.699 | 80 | 1.0 | — |
| Nitoryu off-hand downward cut | `3812165089` | chop down | 0.967 | 1.12 | 0.518 | 0.665 | 0.82 | 100 | 1.0 | — |
| Nitoryu off-hand downward cut static | `3812165089` | chop down static | 1.3 | 1.2 | 0.217 | 0.834 | 1.029 | 100 | 1.0 | — |
| Nitoryu off-hand high cut | `3812165089` | chop down static | 1.3 | 1.3 | 0.5 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu off-hand rising cut | `3812165089` | chop left | 1.067 | 1.1 | 0.485 | 0.97 | 0.921 | 100 | 1.0 | — |
| Nitoryu off-hand shoulder cut | `3812165089` | chop down static | 1.3 | 1.3 | 0.5 | 0.66 | 0.95 | 100 | 1.0 | — |
| Nitoryu one-two | `3812165089` | chop down static | 1.3 | 1.0 | 0.52 | 0.585 | 1.235 | 70 | 0.8 | — |
| Nitoryu our rengeki | `3812165089` | bigchopv2 | 2.833 | 1.1 | 0.515 | 1.005 | 2.189 | 70 | 0.8 | — |
| Nitoryu spin | `3812165089` | flyknee | 2.667 | 1.15 | 0.464 | 0.835 | 1.971 | 80 | 4.0 | — |
| Nitoryu step cut | `3812165089` | ma chudan | 1.6 | 0.784 | 0.816 | 1.0 | 1.939 | 80 | 1.0 | — |
| Nitoryu three cuts | `3812165089` | chop down static | 1.3 | 0.75 | 0.693 | 0.659 | 1.647 | 70 | 0.8 | — |
| Nitoryu twin body cut | `3812165089` | chop left | 1.067 | 1.1 | 0.485 | 0.698 | 0.921 | 70 | 1.0 | — |
| Nitoryu twin overhead | `3812165089` | chop down | 0.967 | 1.12 | 0.518 | 0.665 | 0.82 | 70 | 0.8 | — |
| Nitoryu twin shear | `3812165089` | chop down static | 1.3 | 1.2 | 0.65 | 0.715 | 1.029 | 70 | 0.8 | — |
| Nitoryu twin sweep | `3812165089` | chop down static | 1.3 | 1.2 | 0.65 | 0.715 | 1.029 | 70 | 0.8 | — |
| Nitoryu two step | `3812165089` | downward combo | 1.733 | 1.2 | 0.578 | 0.722 | 1.372 | 70 | 0.8 | — |

`fin` = `acceptable end time` (cancelación). `—` en `arma` = el mod no marca
ninguna categoría.

### 5.3 Nombres por mod y categoría de arma

More Combat Animation (`1975098793`), 95:

| categoría | n | nombres |
|---|---:|---|
| katanas | 28 | `legendary katana zangeki1…7`, `legendary katana rengeki1…4`, `legendary katana yoroinuki`, `heavy downcut v2 katana`, `Block left/right/thrust/up katana`, `Cut left katana`, `kengou_katana_1…5` |
| heavy weapons | 19 | `heavy_zangeki1…8`, `heavy_rengeki3…8`, `heavy_zangeki3/4_OLD`, `heavy_master_strike`, `heavy_master_strike2`, `Block thrust heavy` |
| hackers | 13 | `hatchet_zangeki1_1/5/6`, `hatchet_zangeki1/2/3_OLD`, `hatchet_rengeki2_OLD/3…6`, `hatchet_master_strike`, `hatchet_master_strike2` |
| unarmed | 12 | `unarmed_Bs1…4`, `unarmed_BsS`, `unarmed_SP1`, `unarmed_D1_left_new`, `unarmed_D1_right_new`, `unarmed_D1_Back_step*`, `unarmed_Bs4_SP`, `ma mega kick_MCA` |
| polearm | 10 | `pole_zangeki4…6`, `pole_rengeki3…7`, `pole_master_strike`, `pole_master_strike2` |
| sabre | 7 | `saber_zangeki6`, `saber_rengeki3…5`, `saber_zangeki4_OLD`, `saber_master_strike`, `saber_master_strike2` |
| blunt | 4 | `blunt_rengeki4`, `blunt_rengeki5`, `blunt_master_strike`, `blunt_master_strike2` |
| todas | 2 | `Block down (generic)`, `Block pierced (generic)` |

GROUNDED2 Combat Animations (`3289699139`), 92: 15 `GROUNDED_ MA Attack 1…15`
(unarmed), 14 blunt, 14 polearm, 13 heavy, 10 katanas (`GROUNDED_Katana_Attack_1…10`),
10 hackers, 10 sabre, 12 bloqueos `Block <arma> left/right/top/bottom` y 4
`GROUNDED_Dodge Left/Right 1-2` (el mod los marca como bloqueo, no como esquiva).

Great Anims Mod (`2725549481`), 55: 18 unarmed (`Armada`, `Chapa giratoria`,
`Dodge kick`, `Elbow punch`, `Hook`, `High kick`, `Knee kick`, `Lead jab`,
`Middle kick`, `Pontera kick`, `Powerful kick with run`, `Spin kick`,
`Vertushka`, `Surprise uppercut`, `Roll dodge`, `Fast dodge`, `Taunt unarmed`,
`Chapa giratoria 2`), 7 katana/sabre/blunt (`Jump slash`, `One hand jump
attack`, `Handle attack bad/good`, `Spin fast attack close dist`, `Two hand
single slash`), 6 hackers/heavy, 6 sabre/blunt, 4 hackers/heavy/astada
(`Heavy swing bad`, `Heavy low attack`, `Unexpected kick`, `Heavy charged double
swing`), 4 polearm, 2 katana, y los taunts/`Bad dodge`.

DigCombatAnimation (`2922713981`), 7: `Arc Of Deliverance` (heavy),
`FastCutLowHigh`, `Cut Right`, `Down Slice`, `Polearm Thrust`,
`Polearm Thrust Top`, `Polearm Thrust Var 1`.
ORA (`3033792471`), 1: `oraora` (unarmed).

## 6. Retiming de técnicas de la base (lo que ya usa `combat.json`)

Estos mods **no añaden** técnicas: cambian los tiempos de las existentes. Es lo
más delicado del lote, porque mueven justo los números que M0 usa.

| mod | id | retimeadas | ejemplo (hesitate / impacto / fin; s) |
|---|---|---:|---|
| MCA Battle Fury | `3042247461` | 42 | `Cut left static` 0.368→**0.0** / 0.736→0.708 / 0.699→**0.0** |
| Great Anims Mod | `2725549481` | 10 | `Cut left static` 0.368→0.344 / 0.736→**0.64** / 0.699→0.64 |
| megakick_anim_fix | `2456724002` | 2 | `ma jump knee` 0.012 / 0.879→0.725 / 2.273→2.174 |
| Martial Arts Fast Dodger | `1615762959` | 2 | `Dodge back` 0.206→0.137 / 1.03→0.687 / 0.979→0.653 |

- **Great Anims Mod** acelera el golpe y sube `anim speed mult`:
  `Downward combo` 0.578→0.478 / 0.762→**0.63** / 1.372→1.136 (speed 1.2→1.45);
  `Cut left` impacto 0.688→0.64. Es la fuente de un *feel* más rápido.
- **MCA Battle Fury** pone `anim hesitate point` y `acceptable end time` a 0 en
  todas: **elimina el amago y la ventana de cancelación**. No es una mejora de
  datos, es un cambio de diseño; no usarlo como referencia.
- **Martial Arts Fast Dodger** acelera solo las dos huidas (`Dodge back`,
  `Dodge back fall`, speed 1.1→1.65).
- Los demás parches de `COMBAT_TECHNIQUE` son de categoría (`bool.katanas`,
  `bool.polearm`, `bool.disabled`) o de `min/max skill`, sin tocar tiempos.

## 7. Armas nuevas: 42 (41 jugables)

`WEAPON`, campo `long.skill category` con el mismo mapeo que
`docs/m1-equipo.md` (0 katanas, 1 sabre, 2 blunt, 3 heavy, 4 hackers, 5 unarmed,
8 polearm; 9+ ataques de animales).

| mod | id | n | categorías | nombres |
|---|---|---:|---|---|
| European Weapons Pack | `3782553319` | 22 | sabre 8, polearm 6, hackers 5, heavy 2, blunt 1 | Falchion, Bearded Axe, Billhook, Casted Mace, Bastard Sword, Great Bastard, Arming Axe, Light Poleaxe, Poleaxe, Boarding Axe, Halberd, Sword Staff, Awl Pike, Messer, Kriegsmesser, Bauernwehr, Grand Falchion, Arming Sword, Bardiche, Dane Axe, Hand Axe, Flamesser |
| Proving Grounds | `3774745195` | 8 | katanas 2, sabre 2, blunt 1, heavy 1, hackers 1, polearm 1 | Warlord Greatsword, Warlord Nodachi, Warlord Polearm, Warlord Mace, Warlord Sabre, Warlord Cleaver, Warlord Katana, Warlord Longsword |
| Cannibal_Expansion | `1654903438` | 4 | heavy 2, blunt 1, polearm 1 | Spiked mace, Head Lopper, Grand Meat Hammer, Meat Hook |
| KnightsOfBD | `3227496718` | 4 | katanas 1, blunt 1, heavy 1, polearm 1 | Glaive, Great Purpose, Hex Club, Ninja Cleaver |
| Game_Starts_+ | `1889863101` | 2 | katanas 1, polearm 1 | Foreign Sword, Staff copy |
| Desert divers | `1883150676` | 1 | heavy | The Anchor |
| Reactive World | `1358096888` | 1 | attack_12 | `_robot spider type giant` |

Rangos del lote: `cut` 0–1.2, `blunt` 0–2.0, `weight_kg` 1–18, `reach` 12–33
en las 41 jugables (el `attack_12` `_robot spider type giant` de Reactive World
llega a 100).
European Weapons Pack es el que más aporta a M1 (8 sabres y 6 armas de asta
nuevas con stats completos); `Warlord *` de Proving Grounds es un set coherente
de 8 armas.

## 8. Armaduras nuevas: 6.309

| mod | id | n | por slot |
|---|---|---:|---|
| Animation - Collection Pack | `3066628535` | 6257 | body 1643, head 1626, legs 1563, feet 391, shirt 364, `slot 14` 654, `slot 12` 16 |
| Drifter's Wasteland Armor Pack | `3836387765` | 32 | body 8, head 8, legs 8, feet 4, `slot 14` 4 |
| Proving Grounds | `3774745195` | 18 | body 4, head 4, legs 4, feet 4, `slot 11` 1, `slot 14` 1 |
| KnightsOfBD | `3227496718` | 1 | legs 1 |
| SlaverMod | `3828708454` | 1 | `slot 11` 1 |

- El 99 % es **Animation - Collection Pack**, que es una compilación (contiene
  armaduras, razas, contenedores y 130 `ANIMATION_FILE` de otros mods). No es
  una fuente limpia: mejor no mergearla entera.
- **Slots 11, 12 y 14** no están en el mapa de `docs/m1-equipo.md` (3 head,
  5 body, 6 legs, 8 shirt, 9 feet). Son **677 registros** (`slot 14` 659,
  `slot 12` 16, `slot 11` 2) con un `long.slot` que nuestro exportador marcaría
  como `unknown_<n>`; si algún día entran, hay que abrir el enum `AttachSlot`
  antes.

## 9. Razas y plantillas `STATS`

- **1.874 `RACE` nuevas**: 1.873 de Animation - Collection Pack (razas de
  criaturas y variantes: `Mountain Dog`, `Beak Thing`, `Leviathan`,
  `Swamp Turtle`, `Skeleton MkII (black)`…) y 1 de Reactive World
  (`Robot Guard Spider Mega`). Son razas de una compilación, no de Kenshi base;
  no sirven para `race_stats.json` sin filtrar.
- **40 `STATS` nuevas**: 29 de Proving Grounds (`Grand Wizard`, `Meat lord
  stats`, `CanheadStats`, `Tenderizer Stats`, `Punisher Stats`, `Mancatcher
  stats`, `WingedBeakStats`, `SennTorka`, `Skarn`, `Veyr the Gilded`…), 8 de
  Cannibal_Expansion (`Cannibal Cheif`, `50 supertough`, `Martial Artist`,
  `Medic`…), 1 de Reactive World, 1 de Aminals, 1 de Game_Starts_+; una viene
  con `name` vacío.
- Parches de `RACE`: 406 (casi todos el rename de abajo).

## 10. Animaciones

**287 `ANIMATION` + 134 `ANIMATION_FILE` + 1 `ANIMATION_EVENT`.** Solo 4
`ANIMATION_FILE` llevan ruta de esqueleto; el resto son registros con nombre y
`bool.preprocess` (el mod carga el `.skeleton` por convención de carpeta).

| mod | id | ANIMATION | ANIMATION_FILE | contenido |
|---|---|---:|---:|---|
| Yet More Idle Animations | `3622978817` | 146 | 0 | idles (`-ymia.*`) |
| More Combat Animation | `1975098793` | 54 | 1 | reacciones de impacto (`mid chest/head/stomack/arm/leg low/hi`) + esqueleto propio |
| New Aesthetic Idle Animations | `3657926994` | 26 | 0 | idles (`hm_idle_stand*`) |
| Yet More Idle Animations AGO Edition | `3623708350` | 25 | 1 | idles (`-ymia_ago.*`), esqueleto propio |
| GROUNDED2 Combat Animations | `3289699139` | 13 | 0 | `GROUNDED_BlowBack_*`, `GROUNDED_BackBlow_High`, `GROUNDED_BlowBack_Stumble*`, `guard katana high` |
| AnimationOverhaul | `1630760930` | 11 | 0 | oficios (`AOM_ANIM_cooking`, `smithing_v2`, `crafting_v2`…) |
| BowMod | `3838294517` | 6 | 1 | arco (`bowmod_nock`, `bowmod_aim_hold`, `bowmod_release`, `bowmod_reload`, sprint) |
| sleepanim | `2810262017` | 3 | 0 | `campfire_new`, `sitting idle default`, `sit on floor new` |
| Crucifixion | `1589668839` | 1 | 0 | `hanging` |
| Immersive non-combat animations | `2692142481` | 1 | 0 | `sitting throne` |
| Great Anims Mod | `2725549481` | 1 | 0 | `back blow fly` |

Esqueletos declarados (`filename.male animation`):

| mod | id | `.skeleton` |
|---|---|---|
| Nitoryu | `3812165089` | `mods/Nitoryu/character/meshes/male_skeleton/Nitoryu_L3_male.skeleton` |
| More Combat Animation | `1975098793` | `mods/More Combat Animation/character/meshes/male_skeleton/COMBAT_animation_male_Savage.skeleton` |
| BowMod | `3838294517` | `mods/BowMod/character/male/bowmod_male.skeleton` |
| Yet More Idle Animations AGO Edition | `3623708350` | `mods/.../male_skeleton/mm_YMIA_AGO_main_M.skeleton` |

**Quién añade animaciones de katana/espada:**

1. **Nitoryu** (`3812165089`): 38 técnicas de katana cuyos `string.anim name`
   son **animaciones de la base** (`chop left`, `chop down static`, `bigchopv2`…)
   → lo único consumible por M0 hoy. Su `.skeleton` propio
   (`Nitoryu_L3_male.skeleton`) lo mide el carril H.
2. **More Combat Animation** (`1975098793`): 28 técnicas de katana con clips
   propios (`New_katana_harai1`, `New_katana_rengeki1…4`, `New_katana_tuki1/2`,
   `New_katana_zangeki1…4`, `kengou_katana_*`) + 54 `ANIMATION` de reacción.
   Requiere medir su `.skeleton` (carril H).
3. **GROUNDED2** (`3289699139`): 10 ataques de katana, 13 `ANIMATION` de
   *blowback* y `guard katana high`.
4. **Animation - Collection Pack** (`3066628535`): 130 `ANIMATION_FILE` con
   `*01 Katana`, `01 Katana`, `00 cut left`, `00 downward combo`,
   `00 heavy downcut`, `00 heavy swing`… es una compilación de otros mods, sin
   ruta de esqueleto en el registro.
5. **Great Anims Mod** (`2725549481`) y **DigCombatAnimation**
   (`2922713981`): técnicas nuevas con clips propios, pocas por mod.

## 11. Renombrados, colisiones y artefactos

- **`Human` → `Greenlander`** y `Sundemon` → `Scorchlander`, `Hive` → `Hive
  Prince`, `Deadhive` → `Deadhive Prince`: aparecen en **17 mods** distintos con
  los mismos `strid` (`17-gamedata.quack`, `18019-gamedata.base`,
  `5346-stick_people.mod`, `18915-small_changes_otto.mod`). No es un cambio de
  cada mod: es una **dependencia común** que arrastran al guardar. Si algún día
  se mergea el taller, `race_stats.json` cambiaría de nombres por esto, no por
  datos nuevos.
- Cambios de nombre propios (1 caso de arma): Reactive World renombra
  `elephant type` → `_elephant type` (`3968-gamedata.base`).
- Collection Pack renombra armaduras a la convención `(color)`: `Mask 1` → `Fog
  Mask`, `Mask 3` → `Mask Type III`, `Ninja Zukin` → `Ninja Mask`,
  `Red Bandana` → `Bandana (red)`, `Blackened Chainmail` → `Chainmail
  (blackened)`, `Rusty Chainmail` → `Chainmail (rusty)` (mismos `strid` que
  `docs/m1-equipo.md` ya documenta para rebirth).
- **39 colisiones de nombre visible** en tipos de interés: **35 razas** del
  Collection Pack con el mismo nombre que una raza base pero `strid` distinto
  (`Beak Thing`, `Bull`, `Garru`, `Leviathan`, `Swamp Turtle`…, variantes de
  `Wildlife_Diversity.mod`), más `Ninja Zukin` (2 `ARMOUR`), `guard katana high`
  (1 `ANIMATION`, GROUNDED) y `Medic` (1 `STATS`, Proving Grounds).
- El mod **`1975098793`** trae dos `.mod`: `MCA Extended Edition patch.mod`
  (0 registros) y `Extended editon\More Combat Animation\More Combat
  Animation.mod` (300 registros). El segundo es el que manda; el parche vacío se
  extrae como `1975098793__root`.

## 12. Fallos y rarezas

- **0 fallos de extracción**: los 74 `.mod` se leyeron con `kenshimod.ler`
  (filetype 16 y 17). Ninguno necesitó timeout ni reintento.
- Los 20 `.mod` con 0 registros no son un fallo del lector: se comprobó que el
  contador del fichero es 0 y que su carga está en `.dll` (RE_Kenshi), `.mesh`,
  `.dds` o `.pu`.
- 22 mods llevan `.dll`/`RE_Kenshi.json`; 6 de ellos **además** traen datos FCS
  (`3774745195` Proving Grounds, `3778746024` HarvestOrgans, `3812165089`
  Nitoryu, `3828708454` SlaverMod, `3837720391` Gore Profundo, `3838294517`
  BowMod). El `.dll` no se analiza aquí (fuera del encargo y del repo).
- 12 registros «redundantes» (Reactive World 2, Game_Starts_+ 2, RadiantFaces
  8): reescriben el registro sin cambiar ningún campo.
- Codificación: los nombres traen kanji (`legendary katana zangeki3_1 ボツ`) y
  la consola de Windows es cp1252 → poner `PYTHONIOENCODING=utf-8`.

## 13. Qué merece la pena

**Para M0 (combate, hoy):**

| mod | id | por qué |
|---|---|---|
| Nitoryu | `3812165089` | 38 técnicas nuevas con los **tiempos ya resueltos** sobre animaciones de la base; se pueden meter en `combat.json` y probar con el clip actual. Sin categoría de arma marcada → filtrar por nombre |
| More Combat Animation | `1975098793` | 95 técnicas (28 de katana) + 54 animaciones de reacción + esqueleto propio: el mejor material *después* de que el carril H mida sus clips |
| GROUNDED2 Combat Animations | `3289699139` | 92 técnicas y *blowbacks*/stumble: material para el estado «recibir golpe» |
| Great Anims Mod | `2725549481` | alternativa medida de retiming de 10 técnicas base (más rápidas); sirve como segundo punto del A/B, no como verdad |
| MCA Battle Fury | `3042247461` | **no** usarlo: anula `hesitate` y `acceptable end time` en 42 técnicas base |

**Para M1 (equipo):** European Weapons Pack (`3782553319`, 22 armas con stats
completos, 8 sables y 6 de asta), Proving Grounds (`3774745195`, set Warlord de
8 armas + 18 armaduras + 29 `STATS`), Drifter's Wasteland Armor Pack
(`3836387765`, 32 armaduras), Cannibal_Expansion (`1654903438`, 4 armas + 8
`STATS`), KnightsOfBD (`3227496718`, 4 armas + 1 armadura).

**No aportan datos al proyecto:** los 20 `.mod` vacíos, los de mapa/clima/UI
(`1613829988`, `1630021836`, `3703458265`), los de XP/tienda/límites de escuadra
(`801086218`, `705119823`, `897201090`, `937096807`, `1616003450`,
`1616499705`), y Animation - Collection Pack (`3066628535`) más allá de
consultarlo a mano: es una compilación y su merge ensucia razas y armaduras.

## 14. Fuera de alcance (para quien siga)

1. **Duraciones de las animaciones de los mods**: `anim_all.csv` solo tiene los
   `.skeleton` de `Kenshi\data`. Hay 42 `.skeleton` en el workshop (carril H);
   con ellos se pueden resolver las 248 técnicas que hoy salen sin tiempo.
2. **Emparejar técnica → `.skeleton`**: los `ANIMATION_FILE` de los mods no
   siempre declaran la ruta; el vínculo real está en el `string.anim name` y en
   la convención de carpetas del mod.
3. **Exportar estos datos a `combat.json`/`weapons.json`**: no se hizo aquí.
   `scripts/export_combat_json.py` lee `combat_timings.csv`, que hoy genera
   `kenshi_combat.py` con base + rebirth; habría que darle una lista de fuentes
   (o volcar un CSV aparte) para incluir las técnicas del taller.
