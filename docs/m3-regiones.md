# M3 — regiones del mapa: las 6 regiones sobre coordenadas medidas

> Carril **BC** (regiones del mapa, 2026-11-29). Convierte las seis regiones del
> tema (`world_theme.json`) en una **partición del plano** de coordenadas
> medidas y asigna cada pueblo y cada zona a una región. No se inventan
> posiciones: los 73 pueblos sin posición quedan `ausente`.
>
> Reglas de la casa: no se copia contenido de Kenshi al repo (solo se leen las
> coordenadas ya exportadas), no se toca `game/scripts/`, y el nombre medido de
> un pueblo no se pinta nunca: la llave es el `id`.

## 0. Archivos y comandos

| archivo | qué es |
|---|---|
| `game/data/world_regions.json` | 6 regiones con polígono/caja, color, prioridad, solapes y fronteras |
| `game/data/town_regions.json` | 348 filas de pueblo + 624 filas de zona con su región |
| `scripts/assign_regions.py` | asigna y escribe `town_regions.json` (stdlib) |
| `scripts/validate_regions.py` | valida geometría, cobertura, solapes, fronteras y las filas |
| `docs/m3-regiones.md` | este documento |

```bat
python scripts\assign_regions.py
python scripts\validate_regions.py
re.cmd game -Test
```

Salida esperada:

```text
pueblos: 348  (172 medidos, 103 derivados, 73 ausentes)
zonas: 624   pueblos en solape: 66   pueblos de frontera (<= 5000 u): 57
== REGIONES OK ==
selftest: 17 negativos, 0 fallos
```

`re game -Test` sigue en **30 suites verdes**: este carril no toca `game/`.

## 1. Criterio geográfico

La capa de tema **no reescribe coordenadas**: usa las que ya midió el carril AN
en `world_positions.json` (403 colocaciones, 172 pueblos con posición propia,
103 heredadas por `override_town`, 73 sin dato en ningún mundo). La unidad es
**1 u = 0,1 m** y el plano mide ±150.000 u (unos 30 km de lado).

Lectura del plano, declarada en `world_regions.json#meta.axes`:

- **x = este (+)**;
- **z = norte (+)**.

Sobre ese plano se dibuja una Colombia esquemática: costa al norte, Pacífico al
oeste, sierra y valles en el centro, sabana al este y monte al sur. Las formas
son **cajas y una banda**, no la geografía real: lo que se está decidiendo es a
qué región de la biblia pertenece cada punto medido, no cómo se ve el terreno.
El mundo de referencia es `base`; los mods (`Newwworld`, `rebirth`, `Dialogue`)
son mapas alternativos que recolocan pueblos, así que **cada fila guarda su
`world`** y no se mezclan posiciones entre mundos.

Las seis regiones del tema ya estaban fijadas en `docs/m3-colombia.md §3`:

| id | nombre | color |
|---|---|---|
| `caribe` | Costa de la Sal | `#D9A441` |
| `andina` | Los Altos | `#5C7A4A` |
| `magdalena` | El Río Grande | `#2F6F8F` |
| `pacifico` | La Marisma | `#3E5C63` |
| `llanos` | La Sabana | `#B07A3C` |
| `amazonia` | El Bajo Monte | `#24492F` |

## 2. Cómo se dibujaron las cajas

Los bordes caen en múltiplos de 1.000 u. Las cinco regiones exteriores se
reparten la caja completa sin huecos; el río es una **banda que se superpone**
al centro en vez de recortarlo.

| región | forma | vértices (x, z) | área | prioridad |
|---|---|---|---:|---:|
| caribe | caja | `(-150000,78000) (150000,78000) (150000,150000) (-150000,150000)` | 216,00 km² | 2 |
| andina | caja | `(-88000,-82000) (72000,-82000) (72000,78000) (-88000,78000)` | 256,00 km² | 6 |
| magdalena | polígono de 12 vértices | banda de 48.000 u de ancho en x, del borde sur (z=−82.000) al delta (z=92.000) | 83,52 km² | 1 |
| pacifico | caja | `(-150000,78000) (-88000,78000) (-88000,-150000) (-150000,-150000)` | 141,36 km² | 3 |
| llanos | caja | `(72000,-82000) (150000,-82000) (150000,78000) (72000,78000)` | 124,80 km² | 4 |
| amazonia | caja | `(-88000,-150000) (150000,-150000) (150000,-82000) (-88000,-82000)` | 161,84 km² | 5 |

Lectura de los bordes:

- **z = 78.000** separa la costa (`caribe`) del resto; al oeste de −88.000 el
  vecino es `pacifico`, en el centro `andina` y al este `llanos`.
- **z = −82.000** separa el monte (`amazonia`) del centro y de la sabana.
- **x = −88.000** separa la marisma del centro y del monte.
- **x = 72.000** separa la sabana del centro.
- El corredor del río es una banda de 48.000 u en x: arranca en el borde sur
  (z = −82.000) con el tramo x −88.000…−40.000, cruza el centro y desemboca en
  el delta (z = 92.000) con el tramo x −49.000…−1.000.

El reparto de áreas cuadra: la suma de las seis regiones es 983,52 km², que son
los 900 km² de la caja más los 83,52 km² del corredor, que se superpone entero a
`andina` (76,80 km²) y a `caribe` (6,72 km²).

### 2.1 Solapes (`shared`)

Dos solapes declarados, ambos de río:

| id | regiones | área | por qué |
|---|---|---:|---|
| `valle_magdalena` | `andina` + `magdalena` | 76,80 km² | todo el tramo andino del corredor; la vega no se parte en dos |
| `delta_magdalena` | `caribe` + `magdalena` | 6,72 km² | desembocadura: puerto compartido entre sal y río |

Un punto puede caer en dos regiones. Manda la de **menor `priority`**:
`magdalena` (1) gana el corredor y el delta; después `caribe`, `pacifico`,
`llanos`, `amazonia` y `andina`. Los 66 pueblos del solape quedan contados en
`meta.counts.shared_towns`; no se pierden ni se duplican en `towns[]`.

### 2.2 Fronteras

`world_regions.json#borders` declara los 9 tramos interiores (878.000 u en
total), con sus extremos y longitud. El tramo `caribe`–`andina` está partido en
dos porque el delta del río lo interrumpe; no hay frontera entre regiones que
se solapan.

| frontera | tramo | longitud |
|---|---|---:|
| caribe–pacifico | z=78.000, x −150.000…−88.000 | 62.000 u |
| caribe–andina (oeste) | z=78.000, x −88.000…−52.000 | 36.000 u |
| caribe–andina (este) | z=78.000, x −4.000…72.000 | 76.000 u |
| caribe–llanos | z=78.000, x 72.000…150.000 | 78.000 u |
| pacifico–andina | x=−88.000, z −82.000…78.000 | 160.000 u |
| pacifico–amazonia | x=−88.000, z −150.000…−82.000 | 68.000 u |
| andina–amazonia | z=−82.000, x −88.000…72.000 | 160.000 u |
| llanos–amazonia | z=−82.000, x 72.000…150.000 | 78.000 u |
| andina–llanos | x=72.000, z −82.000…78.000 | 160.000 u |

### 2.3 Distancia a la frontera

Cada fila de `town_regions.json` trae `distance_to_border`: la distancia **con
signo** al borde de la región asignada, en unidades de mundo. Positiva dentro,
0 en el borde (nunca negativa en la asignación: si el punto cae fuera no se le
asigna esa región). Para pasarla a metros, multiplicar por 0,1.

Se considera **pueblo de frontera** el que está a ≤ 5.000 u (500 m) de su
borde; hoy son 57 de los 275 con posición. El dato es solo descriptivo: no
cambia la región, sirve para marcar puestos de paso, aduanas y ferias.

## 3. Cobertura

Resultado de `scripts/assign_regions.py` sobre los datos actuales:

| región | pueblos | medidos | derivados | zonas | frontera | área |
|---|---:|---:|---:|---:|---:|---:|
| `caribe` | 51 | 34 | 17 | 102 | 12 | 216,00 km² |
| `andina` | 70 | 44 | 26 | 181 | 10 | 256,00 km² |
| `magdalena` | 66 | 35 | 31 | 120 | 19 | 83,52 km² |
| `pacifico` | 19 | 16 | 3 | 61 | 6 | 141,36 km² |
| `llanos` | 28 | 17 | 11 | 78 | 3 | 124,80 km² |
| `amazonia` | 41 | 26 | 15 | 82 | 7 | 161,84 km² |
| **total** | **275** | **172** | **103** | **624** | **57** | 983,52 km² |

- **275 = 172 medidos + 103 derivados.** Los derivados heredan la posición de
  otro pueblo por la cadena `override_town`; se asignan con esa coordenada y
  `derived: true`, sin fingir una colocación propia.
- **73 quedan `ausente`**, con `world` y `distance_to_border` en `null`. No se
  les inventa región por cercanía: no hay coordenada que lo respalde.
- **624 zonas** (centroides medidos) caen todas en alguna región; 241 de ellas
  no tienen pueblo enlazado y aun así reciben región geométrica, no dueño.
- Cada región del tema tiene pueblos y zonas: ninguna queda vacía.

Los 348 pueblos están en `towns[]` y las 624 zonas en `zones[]`, ordenados para
que el archivo sea reproducible byte a byte.

## 4. Ejemplos (3 por región)

Pueblos **medidos** (no derivados). Coordenadas en u (1 u = 0,1 m); `d` es la
distancia al borde de su región.

| región | pueblo (`id`) | mundo | x | z | d (u) | lectura |
|---|---|---|---:|---:|---:|---|
| caribe | `bark` | base | 69.313,9 | 78.760,7 | 760,7 | pegado a la costa: puesto de paso |
| caribe | `eyesocket` | base | 17.426,2 | 81.043,2 | 3.043,2 | franja costera, a 3 km del borde |
| caribe | `heft` | base | 64.413,4 | 95.894,8 | 17.894,8 | costa adentro, lejos de frontera |
| andina | `telbooze` | base | 17.135,2 | 64.110,9 | 13.889,1 | hoya templada del centro |
| andina | `brink` | base | −4.827,3 | 46.069,0 | 31.931,0 | centro del bloque andino |
| andina | `cannibal_village` | base | 34.149,3 | 29.895,3 | 37.850,7 | ladera oriental, lejos del río |
| magdalena | `catun` | base | −31.719,8 | 50.154,3 | 19.416,4 | vega del corredor |
| magdalena | `mercenary_base` | base | −22.037,2 | 63.749,0 | 13.652,0 | ribera norte |
| magdalena | `shark` | base | −23.292,8 | 14.479,1 | 2.367,5 | casi en el borde del valle |
| pacifico | `admag` | rebirth | −89.274,6 | 15.300,6 | 1.274,6 | 1,3 km dentro de la marisma |
| pacifico | `fallen_tower` | rebirth | −114.335,9 | 60.708,5 | 17.291,5 | estero del norte |
| pacifico | `gatherer_village` | Newwworld | −106.335,9 | −41.801,7 | 18.335,9 | estero del sur |
| llanos | `black_dog_hq` | Dialogue | 73.299,4 | 2.819,2 | 1.299,4 | pegado al borde de la sabana |
| llanos | `crab_town` | rebirth | 141.393,4 | 54.120,8 | 8.606,6 | extremo este del plano |
| llanos | `archive_town` | Newwworld | 97.548,6 | −25.350,9 | 25.548,6 | sabana abierta |
| amazonia | `bast` | rebirth | 12.475,1 | −87.292,5 | 5.292,5 | borde del monte |
| amazonia | `burn_s_tower` | rebirth | −57.812,3 | −86.466,5 | 4.466,5 | caño del noroeste |
| amazonia | `cannibal_capital` | rebirth | −61.996,9 | −110.806,7 | 26.003,1 | monte adentro |

`port_south` (base, −12.201,6 / 84.839,0) es un buen ejemplo de **solape**: cae
en el delta y queda en `magdalena`, compartido con `caribe`, a 7.161 u del borde
del corredor.

## 5. Límites (lo que no hay)

1. **73 pueblos sin posición en ningún mundo.** Quedan `ausente`; asignarlos
   por proximidad sería inventar. Se resolverán si aparece una colocación o una
   decisión de diseño explícita.
2. **103 derivados.** Su región sale de la coordenada heredada (`from`), no de
   una colocación propia; `derived: true` lo dice. Si el origen cambia, hay que
   regenerar.
3. **La rejilla de zonas no es afín.** La zona se asigna por su **centroide**
   medido, nunca por el índice `(i, j)`; el ajuste lineal deja residuos de
   ~2.300 u en `base` y ~25.000 u en los mods. 241 zonas no tienen pueblo
   enlazado: reciben región, no dueño.
4. **Los mods son mapas alternativos.** La misma caja se aplica al plano, pero
   un pueblo de `rebirth` se asigna con su posición de `rebirth`, no con la de
   `base`. El campo `world` permite filtrar; no se debe sumar pueblos de dos
   mundos como si fueran el mismo lugar.
5. **Las cajas son esquemáticas.** No siguen ríos, cordilleras ni carreteras
   reales: son una decisión de tema para que el contenido tenga territorio. El
   corredor del río es una banda recta de ancho constante.
6. **La prioridad es una decisión de diseño.** `magdalena` gana el corredor
   porque la vega es una unidad económica; si el contenido pide lo contrario,
   se cambia `priority` y se regenera.
7. **Solo x/z.** La altura (`y`) no se usa: en el mundo base casi todo es el
   centinela −99 y en los edificios es relativa. Un pueblo de montaña no se
   distingue de uno de vega por altura.
8. **Dos pueblos retirados** (`cannibal_village_2`, `port_south`) siguen
   colocados en el `townlist`; reciben región, pero `towns.json` conserva su
   bandera `removed`.
9. **No hay nombre visible.** La región es un id; los topónimos colombianos
   (`world_names.json`) siguen pendientes. El nombre medido no se pinta.

## 6. Validación

`scripts/validate_regions.py` comprueba, con la librería estándar:

- que las 6 regiones son exactamente las del tema, con su nombre, color y
  acento, y que cada una tiene `meta` con fuente, mundo y resolución;
- polígonos con ≥ 3 vértices, dentro de ±150.000 u, simples (sin cruzarse),
  con área > 0; las cajas con 4 lados paralelos a los ejes;
- prioridades únicas 1..6 y `meta.priority` ordenado;
- **cobertura**: rejilla de 200×200 centros de celda (1.500 u por celda) sin
  ninguna celda sin región;
- **solapes**: los pares muestreados son exactamente los declarados, el área
  declarada cuadra con la de sus vértices y `shared_with` es recíproco;
- **fronteras**: longitud correcta y los puntos del tramo caen en el borde de
  las dos regiones; no hay frontera entre regiones solapadas;
- `town_regions.json`: 348 filas completas y únicas, 172 / 103 / 73, región y
  distancia **recalculadas** con la misma geometría, `world` y `derived`
  coherentes con `world_positions.json`;
- 624 zonas únicas y asignadas; cada región del tema con pueblos y zonas;
- conteos de `meta` y resumen por región contra las filas.

Casos negativos (17, sobre copias en memoria; cada uno debe fallar):

| # | mutación |
|---:|---|
| 1 | color de región distinto al tema |
| 2 | región duplicada |
| 3 | vértice fuera de la caja |
| 4 | hueco de cobertura |
| 5 | solape sin declarar |
| 6 | frontera con longitud mala |
| 7 | área de solape mala |
| 8 | prioridad duplicada |
| 9 | `shared_with` no recíproco |
| 10 | pueblo en región equivocada |
| 11 | distancia de pueblo mala |
| 12 | ausente con región |
| 13 | pueblo que falta |
| 14 | `derived` cambiado |
| 15 | conteos del `meta` |
| 16 | zona en región equivocada |
| 17 | resumen por región descuadrado |

## 7. Qué falta

1. **Topónimos visibles**: `world_names.json` con 348 nombres propios y revisión
   de colisiones; hoy solo hay ids.
2. **Consumidor en el juego**: exponer `region_of(x, z)` y la región de un
   pueblo desde `world_map.gd` (o un lector propio) para que la arena, el
   diálogo y la economía sepan dónde están. Este carril deja los datos y el
   validador, no toca `game/scripts/`.
3. **Geometría fina**: sustituir cajas por polígonos que sigan ríos y
   cordilleras cuando exista el mapa visual; hoy el criterio es auditable, no
   bonito.
4. **Edificios y caminos**: las 15.580 edificaciones y los 2.109 tramos de
   carretera no se asignan aquí; se pueden colgar de la zona, que ya tiene
   región.
5. **Estado de mundo**: las condiciones (`mancha_en_la_vega`,
   `compuerta_abierta`…) podrán filtrarse por región cuando exista el estado.
6. **Decisión de escala**: si el mapa propio no reutiliza el plano de ±150.000
   u, hay que reproyectar las cajas y regenerar; la unidad y los ejes están
   declarados para poder hacerlo sin tocar el esquema.
