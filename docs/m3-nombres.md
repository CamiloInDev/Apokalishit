# M3 — Topónimos propios: los 348 pueblos con nombre colombiano

> Carril **BB**. Cierra el pendiente n.º 1 de `docs/m3-colombia.md` §10.3:
> **nombres visibles**. El dato medido (`towns.json`) no se edita: se le pone
> encima una capa de lectura, y el **id es la llave**. La región no se discute
> aquí: se toma de `town_regions.json` (carril BC, `docs/m3-regiones.md`) y solo
> se deriva de la facción en los 73 pueblos que ese archivo deja `ausente`.
>
> | archivo | qué es |
> |---|---|
> | `game/data/world_names.json` | 348 pueblos + 34 topónimos en reserva |
> | `scripts/build_world_names.py` | generador determinista (reparte el pool) |
> | `scripts/world_names_pools.py` | los topónimos curados, con su glosa |
> | `scripts/world_names_rules.py` | `town_regions.json` + facción → región |
> | `scripts/validate_world_names.py` | validador stdlib + 15 casos negativos |
>
> ```bat
> python scripts\build_world_names.py
> python scripts\validate_world_names.py
> re.cmd game -Test
> ```

## 0. Qué quedó

- **348 / 348** pueblos de `towns.json` con nombre propio, región y nota del
  porqué. Ningún nombre se repite y ninguno pinta el nombre medido.
- **275** pueblos toman la región de `town_regions.json` (coordenada medida o
  heredada por `override_town`); **73** no tienen posición en ningún mundo,
  derivan la región de su facción y van marcados `derived_region: true`.
- **6 regiones** del tema con pueblo: caribe 61, andina 96, magdalena 70,
  pacifico 20, llanos 49, amazonia 52.
- **34 topónimos en reserva** para asentamientos que el dato medido no tiene
  (postas de Los Faros, hornos de Los Fundidores, plazas de La Guardia del
  Llano): no se inventan pueblos, se guardan los nombres.
- Nada de Kenshi se reutiliza: ni un nombre medido, ni una marca real.
- Misma partición de región que las zonas del mapa: nombre, zona y pueblo no
  pueden contradecirse.

## 1. El archivo

```json
{
  "meta": { "version": 1, "counts": { "...": 0 }, "regions": [ "..." ] },
  "names": [
    {
      "source_id": "stoat_override_half_destroyed",
      "name": "El Registro",
      "region": "andina",
      "derived_region": false,
      "theme_faction": "la_contaduria",
      "size": "ciudad",
      "note": "«El Registro» — registro de tierras, deudas y nombres; ciudad de Los Altos, con aduana de La Contaduría. Variante de mundo (override): el mismo paraje con otro estado."
    }
  ],
  "reserve": [
    { "name": "Casa de Humo", "region": "amazonia", "theme_faction": "casa_de_la_niebla",
      "note": "«Casa de Humo» — casa de humo, donde se seca la hoja sobre el fogón; en reserva para un asentamiento de El Bajo Monte." }
  ]
}
```

| campo | tipo | regla |
|---|---|---|
| `source_id` | string | id de `towns.json`; único; 348 valores |
| `name` | string | 3..40 letras y espacios, único sin distinguir mayúsculas ni acentos |
| `region` | string | `caribe`, `andina`, `magdalena`, `pacifico`, `llanos`, `amazonia` |
| `derived_region` | bool | `true` solo si `town_regions.json` lo deja `ausente` |
| `theme_faction` | string | id de `world_theme.json` + `sin_faccion` |
| `size` | string | `caserío`, `pueblo chico`, `pueblo`, `villa`, `villa grande`, `ciudad` (de `population.max`) |
| `note` | string | 40..320 caracteres: glosa del topónimo + tamaño + región + facción |

`reserve[]` usa las mismas reglas sin `source_id`, `derived_region` ni `size`, y
no puede pisar un nombre ya asignado.

Lo que **no** se copia del dato: el `name` medido, el `color` medido y el `type`
0..10 (sigue sin tabla). `size` sale de `population.max`, que ya es un rango
derivado, no un censo.

## 2. De dónde sale la región

Dos reglas, en este orden (`scripts/world_names_rules.py`):

1. **`game/data/town_regions.json`** (carril BC). Si el pueblo tiene región ahí,
   esa manda. Es la partición medida del plano de ±150.000 u: costa al norte,
   marisma al oeste, sabana al este, monte al sur, altos en el centro y el
   corredor del río como banda que gana por prioridad. Incluye los 103 pueblos
   que heredan posición por `override_town`: su región es de coordenada, no de
   facción, y por eso **no** llevan `derived_region`.
2. **Facción**, solo para los **73** que `town_regions.json` deja `ausente`
   (sin posición en ningún mundo). Se traduce la facción medida a facción de
   tema (`docs/m3-colombia.md` §4.8) y la facción a su región de casa. Las
   bandas, la fauna y la ruina caen en la región de su contexto (monte, estero,
   sabana, capital vieja) y los pueblos sin facción en la Sabana, que es la
   tierra de nadie. Esos 73 van con `derived_region: true`.

Por eso `derived_region` no es un adorno: dice si la región la sostiene una
coordenada o una inferencia. Si el carril BC mide más pueblos, se regenera y
el número baja solo; el nombre no cambia.

Ejemplo de las dos ramas:

- `port_south` tiene posición en el delta y `town_regions.json` lo pone en
  magdalena: `Boca de Arena`, sin `derived_region`.
- `black_dragon_camp` está `ausente` y su facción es banda de río:
  `Boca del Brazo`, magdalena, `derived_region: true`.

## 3. Convenciones de nombre

La regla madre de `docs/m3-colombia.md` §1.3: **accidente geográfico + uso**, no
poesía ni chiste. En la práctica:

1. **Un solo accidente, un solo uso.** Punta, ciénaga, playón, compuerta, hoya,
   filo, morichal, chagra, esterón. El segundo término dice para qué sirve:
   `Punta de Cal` (se descarga cal), `La Atarraya` (se teje la red),
   `El Telar` (de oveja a ruana).
2. **Coherencia regional, sin caricatura.** El costeño tiene sal, pecio y
   huracán; el andino tiene páramo, terraza y derrumbe; el llanero tiene hato,
   rejón y jagüey; el pacífico tiene marea, conchal y guandal; el amazónico
   tiene caño, raudal y chagra; el ribereño tiene vega, brazo y compuerta. Nadie
   habla en diminutivo de utilería ni lleva sombrero por decreto.
3. **Oficio y facción, no adjetivo.** `Aduana Vieja`, `La Junta`, `La Chispa`,
   `El Clavo Viejo`, `La Tribuna Baja`: el nombre dice quién cobra, quién
   decide, quién suelda, quién reza o quién canta. Los nombres con facción
   marcada (pista en el pool) solo se asignan a pueblos de esa facción.
4. **Longitud y forma.** 3..40 caracteres, letras y espacios, mayúscula inicial,
   sin artículos sueltos, sin cifras, sin paréntesis, sin comillas. Se admiten
   acentos y `ñ`.
5. **Sin duplicados.** Ni exactos ni por acentos/mayúsculas. Tampoco contra los
   nombres medidos ni contra regiones y facciones del tema.
6. **Variantes de mundo.** Los 114 `*_override*` del dato son el mismo paraje en
   otro estado; reciben nombre propio y la nota lo aclara (`Variante de mundo
   (override)`). No se fuerza un nombre derivado del original: en el juego solo
   se carga un estado a la vez.
7. **Los retirados también.** `cannibal_village_2` y `port_south` están
   `removed` en el dato; conservan nombre y la nota lo dice. Si vuelven, ya
   están nombrados.

### 3.1 Diez por región

| región | nombres |
|---|---|
| **caribe** (Costa de la Sal) | La Salada · Punta Ceniza · El Boquerón · Muelle Viejo · El Pecio · La Tribuna Baja · Aduana Vieja · Ciénaga Prieta · El Sello del Puerto · La Vela Caída |
| **andina** (Los Altos) | Alto Yermo · La Escalera · Páramo Seco · El Clavo Viejo · La Penitencia · La Renta · El Telar · Peña del Cóndor · El Hielo · Media Cuesta |
| **magdalena** (El Río Grande) | Vega de Humo · Brazo Muerto · La Compuerta · La Junta · Puerto Barro · Madre Vieja · El Saladero · El Zancudero · Vuelta del Palo · El Muelle de Barro |
| **pacifico** (La Marisma) | Marea Baja · El Esterón · Conchal de Ana · La Piangua · El Guandal · Palafito · Lluvia Larga · Bocana Negra · Tambor Solo · Platanal |
| **llanos** (La Sabana) | Sabana Rala · Paso del Viento · Morichal Solo · El Rejón · Tierra de Nadie · El Jagüey · Costa de Res · La Sequía · Hato Viejo · Paso del Ganado |
| **amazonia** (El Bajo Monte) | Bajo Monte · Caño Oscuro · Raudal Callado · La Botica · Chagra Alta · Casa de Corteza · El Silencio · Raudal de Piedra · Sombra Larga · La Chagra |

Lectura de tres, para que se vea el criterio:

- **La Leva** (caribe): la playa donde el mar de leva saca lo que había
  enterrado. No es "Paraíso Tropical": es el riesgo que también es negocio.
- **La Renta** (andina, Contaduría): la oficina donde se cobra y se firma. Un
  pueblo llamado así ya cuenta quién manda antes de que hables con nadie.
- **Tierra de Nadie** (llanos, sin facción): el paraje donde nadie cobra el
  paso. Lo que en el mapa es un hueco de facción, en el nombre es una promesa.

### 3.2 Reserva

`reserve` guarda los topónimos curados **con facción marcada** que no
encontraron pueblo medido porque esa facción no tiene plazas en las seis
regiones hoy: **postas de Los Faros** (`La Batería`, `Posta de Luz`,
`El Faro Chico`, `La Carga`, `El Salto Chico`), **hornos de Los Fundidores**
(`El Horno Madre`, `La Fundición`, `El Yunque`, `La Herrería`), **plazas de
La Guardia del Llano** (`Media Luna`, `El Remontadero`, `La Palabra`…),
**esteros de Los Consejos de Marea** (`Casa de Marea`, `La Veda`,
`Canto de Marea`), **talleres de Los Tóxicos** (`El Taller`, `La Chispa`,
`El Cable Suelto`, `Taller de Arriba`) y **boticas de La Casa de la Niebla**
(`Casa de Humo`, `El Herbario`, `El Secreto`…). Los genéricos que sobran no se
publican: siguen en el pool para cuando el mundo crezca.

**Nunca se asigna un nombre de facción a un pueblo de otra**: preferir un
genérico es correcto; un nombre reservado espera. No se inventa el pueblo.

## 4. Cómo cambiar un nombre

**No se edita el JSON a mano.** Se edita el pool y se regenera; así la nota, la
región y la reserva quedan coherentes.

1. Abrir `scripts/world_names_pools.py` y buscar el nombre en su región
   (`CARIBE`, `ANDINA`, `LLANOS`, `AMAZONIA`, `MAGDALENA`, `PACIFICO`).
2. Cambiar la tupla `('Nombre Viejo', 'glosa de por qué', pista_de_faccion)`.
   La glosa entra en la nota; la pista (`None` o id de facción) decide a qué
   pueblos se ofrece primero.
3. Regenerar y validar:

```bat
python scripts\build_world_names.py            :: reescribe world_names.json
python scripts\build_world_names.py --check    :: solo dice si está al día
python scripts\validate_world_names.py         :: cobertura, duplicados, regiones
```

Notas:

- Cambiar **una glosa** no mueve el nombre de pueblo; cambiar **la posición en
  la lista** sí: el reparto va de pueblo grande a pueblo chico.
- Renombrar en el pool y olvidar el validador deja el JSON viejo:
  `build --check` devuelve 1 si hay delta.
- Cambiar una **región** no es renombrar: se toca `game/data/town_regions.json`
  (carril BC, con `scripts/assign_regions.py`) o, para los 73 `ausente`, las
  tablas de facción de `world_names_rules.py`. Después se regenera; el
  validador exige que la región del JSON cuadre con esas reglas.
- Un topónimo nuevo debe respetar §3 y no estar en la lista de §5.

## 5. Nombres reales prohibidos

El validador compara **palabra completa, sin acentos ni mayúsculas**, contra una
lista propia (`FORBIDDEN` y `REAL_TOWNS` en `scripts/validate_world_names.py`).
Si una palabra aparece en el nombre o en la nota, falla.

| familia | ejemplos vetados | por qué |
|---|---|---|
| **Equipos de fútbol** | Millonarios, Nacional, Junior, América, Deportivo Cali, Santa Fe, Once Caldas, Pereira, Tolima, Bucaramanga, Cúcuta, Quindío, Cortuluá | son marcas con dueño y con hinchada real; la Barra del Arco Quemado es propia |
| **Empresas y marcas** | Ecopetrol, Bavaria, Postobón, Bancolombia, Nutresa, Avianca, Coca-Cola, Samsung, Google | publicidad gratis y riesgo legal |
| **Religiones** | Cristo, Jesús, Dios, Virgen, Santo, Santa, Iglesia, Capilla, Misa, Biblia, Jehová, Alá, Torá, Corán, Ramadán | el rito del juego es La Procesión del Clavo, ficción propia; nada de cultos reales |
| **Violencia de telenovela** | narco, sicario, cocaína, marihuana, guerrilla, paramilitar, cartel | el tono es mantenimiento y deuda, no narcoserie |
| **Kenshi** | Kenshi, Okran, Narko, Shek, Hive, Beak, Leviathan | regla dura del proyecto: ni nombres ni texto de Kenshi al juego |
| **Pueblos reales** | Cartagena, Barranquilla, Santa Marta, Bogotá, Medellín, Cali, Popayán, Tunja, Pasto, Quibdó, Leticia… | el mapa es propio; un topónimo real arrastra geografía e historia ajenas |

Lo que **sí** se permite: palabras comunes de geografía y oficio (sal, mangle,
páramo, jagüey, conchal, chagra, compuerta, pecio, atarraya), nombres de
animales y plantas (caimán, piangua, morichal, yarumo) y el habla regional sin
caricatura.

## 6. Validación

```bat
python scripts\validate_world_names.py
:: archivo: ...\game\data\world_names.json
:: pueblos con nombre: 348 / 348
:: por region: caribe=61, andina=96, magdalena=70, pacifico=20, llanos=49, amazonia=52
:: derived_region: 73   region de posicion: 275
:: nombres unicos: 348   reserva: 34
:: selftest: 15 negativos, 0 fallos
:: == NOMBRES OK == world_names.json valido
```

Qué comprueba (exit 1 si algo falla, 2 si falta un archivo o el JSON no parsea):

- cobertura 348/348, sin ids sobrantes ni repetidos;
- nombres únicos (sin acentos/mayúsculas), forma, longitud y vocabulario;
- región válida **y** coherente con `town_regions.json` + la regla de facción;
  `derived_region` coherente con la fila `ausente`/con-región;
- `theme_faction` y `size` dentro de su tabla;
- nota de 40..320 caracteres, sin saltos, con el topónimo y con su región;
- cero choques con nombres medidos, con el tema y con la lista prohibida;
- reserva válida y disjunta; `meta.counts` cuadra; ≥ 12 pueblos por región.

15 casos negativos (`--selftest`): falta un pueblo, nombre duplicado, región
invalida, `source_id` desconocido, nota vacía, `derived_region` incoherente,
marca/equipo real, nombre medido repetido, dígito en el nombre, `counts`
desactualizado, facción de tema inválida, región cambiada a mano, reserva que
pisa un nombre, `size` inválida y nota sin el topónimo.

`re.cmd game -Test` sigue verde: este carril **no toca** `game/scripts/` ni
ningún JSON existente.

## 7. Qué falta

1. **Consumo en el juego.** `world_map.gd` y `npc_talk.gd` todavía muestran el
   nombre medido; falta un lector de `world_names.json` por `source_id` (fuera
   de este carril).
2. **Pueblos `ausente` con región de facción.** Los 73 que derivan región no
   tienen coordenada: si el carril BC mide más, bajan solos al regenerar.
3. **Estado de mundo.** Los 34 de reserva no se colocan hasta que existan
   asentamientos de Los Faros, Los Fundidores, La Guardia del Llano y los
   talleres de Los Tóxicos.
4. **Guion.** El nombre visible es el primer texto propio; el segundo es la
   línea de diálogo (`world_text.json`, pendiente).
5. **Aprobación humana.** Los nombres son propuesta: se revisan con el dueño
   del proyecto antes de darlos por contenido final.
