# M3 — texto propio: pack de diálogo colombiano

> Carril **BD** (texto, 2026-11-29) y carril **BH** (cableado al HUD,
> 2026-11-30). Este documento describe el **guion propio** que viste el grafo
> medido de `dialogue.json`; **no** cambia el grafo y **no** contiene texto de
> Kenshi. Desde el carril BH el pack ya se pinta en el juego.
>
> | archivo | qué es |
> |---|---|
> | `game/data/world_text.json` | 12 facciones × 6 contextos × 7 líneas = **504 líneas** |
> | `scripts/validate_text.py` | validador stdlib + **19 casos negativos** |
> | `game/scripts/text_pack.gd` | **nuevo (BH)**: carga el pack y elige la línea determinista |
> | `game/scripts/npc_talk.gd` | **BH**: `greeting.speech` y `summary` con la frase real |
> | `game/scripts/test_text_pack.gd` | **nuevo (BH, suite 32)**: 144 checks del cableado |
> | `docs/m3-texto.md` | este documento |
>
> ```bat
> python scripts\validate_text.py
> re.cmd game -Test
> ```

## 1. Qué hay y qué no

**Hay** texto propio en español colombiano, serio y oral, por facción y por
contexto. Cada línea es una frase completa que un PNJ puede decir en escena;
los cuatro huecos (`{player}`, `{town}`, `{faction}`, `{item}`) se rellenan con
el nombre del interlocutor, el pueblo, la facción rival y el objeto en mano.

**Ya está cableado** (carril BH, §9): `TextPack` lee el JSON, `NpcTalk.greeting`
devuelve la frase en `speech` y `NpcTalk.summary` la pinta con el id del nodo; la
tecla `T` de la arena muestra la frase y las opciones.

**No hay** (todavía):

- UI de opciones ni historia larga: el pack son **brotes de una línea**, no
  conversaciones ramificadas; la elección de respuesta no se puede pulsar;
- contexto automático medido: hoy lo decide `NpcTalk.text_context` con una regla
  declarada (relación y banderas del llamador), no las señales de `dialogue.json`;
- variantes por pueblo, por rol, por PNJ concreto o por hora del día;
- audio, voces ni localización a otro idioma.

El pack no es una traducción ni una paráfrasis de Kenshi: la estructura del
grafo se lee de `dialogue.json`, pero **ninguna frase sale de ahí**. Los
nombres de facciones y su tono vienen de [`m3-colombia.md`](m3-colombia.md).

## 2. Contrato del JSON

```text
meta
  version, id, name, fecha, generated_by, source, legal, language
  contexts[6]            greeting threat trade rumor surrender taunt
  placeholders[4]        {player} {town} {faction} {item}
  roles[]                vocabulario de roles (penitente, punki, …)
  counts                 factions 12, contexts 6, lines 504,
                         per_faction 42, per_context 7
  per_context            {min: 6, max: 8}
  line_length            {min: 20, max: 190}
  mapping                propuesta de cableado (ver §5)
  rules[], notes[]
factions
  <id de world_theme.json>
    name                 copia exacta del tema
    region               copia exacta del tema
    voice                registro en una frase (>= 30 caracteres)
    roles[1..3]          subconjunto de meta.roles
    lines
      greeting[6..8]  threat[6..8]  trade[6..8]
      rumor[6..8]     surrender[6..8]  taunt[6..8]
```

Reglas del contrato (las exige el validador):

1. **Mismas facciones que el tema, ni una más ni una menos**, y con el mismo
   `name` y la misma `region`. El `id` es la llave; el nombre medido de
   `factions.json` no aparece nunca.
2. Cada facción cubre **los seis contextos** y cada contexto trae **6–8
   líneas**. Hoy todas traen 7 (42 por facción).
3. **Cuatro placeholders y ninguno más.** Se usan al menos 8 veces cada uno en
   el pack: hoy `{player}` 55, `{town}` 38, `{faction}` 31, `{item}` 13.
4. Sin duplicados exactos (comparando sin mayúsculas ni tildes), sin
   casi-duplicados (8 palabras seguidas iguales en dos líneas) y sin fórmulas:
   **como máximo 3 líneas del mismo contexto** pueden abrir con las mismas tres
   palabras.
5. Longitud 20–190 caracteres, sin espacios dobles, con puntuación final y con
   `¿`/`¡` balanceados.
6. Nada de marcas, equipos, religiones, políticos, bandas, tópicos de narco,
   insultos ni topónimos reales (§6).

### 2.1 Los seis contextos

| contexto | cuándo se dice | quién lo dice |
|---|---|---|
| `greeting` | primer contacto, sin pelea | el PNJ que recibe |
| `threat` | advertencia antes del golpe | el que tiene el paso o el arma |
| `trade` | trueque, precio, flete, crédito | vendedor, arriero, oficial |
| `rumor` | noticia, chisme, pista de mundo | vecino, técnico, curandera |
| `surrender` | cuartel: pedirlo o concederlo | el que pierde o el que gana |
| `taunt` | provocación en combate, sin efectos | el que pelea |

`surrender` es el único contexto **mixto a propósito**: sirve para el que pide
cuartel y para el que lo concede. Cuando se cablee, el llamador decidirá cuál
de los dos papeles habla; el pack no lo adivina.

## 3. Tono: guía por región

La oralidad se imita **sin caricatura**: el costeño alarga y tutea, el andino
mide y desconfía del papel, el ribereño espera la junta, el marinero habla bajo,
el llanero sentencia, el del monte rodea. Ninguno es chiste ni adorno.

| región | registro | marcas | lo que se evita |
|---|---|---|---|
| `caribe` — Costa de la Sal | costeño de puerto y feria: alarga, tutea, negocia | «oíste», «a la orden», «mijo», «¿cierto?» | el acento de novela y el vendedor gritón |
| `andina` — Los Altos | medido, campesino y de oficina: cuenta, pesa, anota | «sumercé», «la libreta», «el plazo» | el boyacense de burla y el funcionario histriónico |
| `magdalena` — El Río Grande | junta y compuerta: plural, lento, vota | «la junta», «levanta la mano», «el acta» | el caudillo de tarima |
| `pacifico` — La Marisma | bajo y pausado: marea, veda, canto | «la marea», «el estero», «la veda» | el misticismo de utilería |
| `llanos` — La Sabana | corto y sentencioso: palabra, caballo, distancia | «la palabra», «montar», «el aguacero» | el llanero de joropo y sombrero |
| `amazonia` — El Bajo Monte | indirecto y suave: tratamiento, secreto, monte | «la mata», «la trocha», «la fiebre» | el chamán mágico y la selva decorativa |

Reglas de escritura que se aplicaron:

- **Nada de razas.** La identidad es la facción; ninguna línea describe cuerpos,
  rasgos ni etnias.
- **Oficio antes que arquetipo.** El herrero pesa, el técnico mide, el oficial
  anota; no «representan» un estereotipo.
- **Violencia corta y consecuente.** La amenaza es concreta (la cadena, el
  soplete, el paso cerrado), no grandilocuente.
- **Humor seco, no chiste.** «Mucho sello y ningún filo» vale; el remate cómico
  sobre un colectivo, no.
- **La creencia se discute, no se confirma.** La Mancha, la ciudad que no se
  apagó y la santidad son rumores de personajes, no verdades del mundo.
- **Economía concreta.** Sal, puñado, braza de cobre, tiro, cuenta: las unidades
  de [`m3-colombia.md`](m3-colombia.md) §7, usadas como precio y no como adorno.

## 4. Guía por facción

Una línea de muestra por facción (la primera de `greeting` en el JSON).

| facción | voz | roles | muestra |
|---|---|---|---|
| **Los Velados** (`procesion_del_clavo`) | litúrgica y vecinal: deuda, reliquia, peso | penitente, predicador | «Buen día, {player}. Aquí se entra despacio y se habla bajo: la reliquia está de luto.» |
| **Los Tóxicos** (`cortocircuito`) | rápida y de taller: cable, carga, asamblea | punki, técnico | «Baje la voz, que estamos soldando. ¿Qué se le ofrece, {player}?» |
| **La Banda del Sur** (`arco_quemado`) | tribuna y puerto: canto, trapo, territorio | barrista, cantor | «Oíste, {player}: aquí se entra por la puerta del frente y se saluda al arco primero.» |
| **Los Faros** (`los_faros`) | técnica y contractual: libreta, carga, servicio | mantenedor, técnico | «Buen día. Si viene por luz, muestre la libreta; si viene por frío, haga la fila.» |
| **Los Salineros** (`los_salineros`) | ruta y feria: flete, paso, crédito | comerciante, arriero | «A la orden, {player}. Aquí se compra, se vende y no se pregunta de dónde viene el peso.» |
| **El Consejo de Aguas** (`consejo_de_aguas`) | junta y compuerta: turno, voto, crecida | ribereño, pescador | «Buen día. Si viene por el paso, espere la junta; si viene por agua, haga la fila.» |
| **Los Terrazos** (`los_terrazos`) | terraza y semilla: comunidad, invierno | campesino, arriero | «Buenos días, {player}. Pase, pero no pise la era: ahí se seca el maíz.» |
| **La Contaduría** (`la_contaduria`) | burocrática y fría: plazo, recibo, sello | oficial, recaudador | «Buen día. ¿Trae el recibo? Sin recibo no hay trámite, {player}.» |
| **Los Fundidores** (`los_fundidores`) | horno y yunque: peso, temple, filo | herrero, técnico | «Entre, pero no se pare en la escoria. ¿Qué trae para pesar?» |
| **Los Consejos de Marea** (`consejos_de_marea`) | baja y pausada: marea, veda, canto | curandera, pescador | «Buen día. La marea está subiendo; si va a cruzar, cruce ahora.» |
| **La Casa de la Niebla** (`casa_de_la_niebla`) | indirecta y suave: tratamiento, secreto | botánico, mensajero | «Buen día. Entre despacio; el monte se cierra cuando uno corre.» |
| **La Guardia del Llano** (`guardia_del_llano`) | corta y sentenciosa: palabra, caballo | llanero, jinete | «Buen día, {player}. Baje del caballo y hable con la cara.» |

Lo que cada facción **nombra** y **evita**:

- **Velados**: nombra la reliquia, el ayuno, el diezmo, la penitencia; evita el
  sadismo de cartoon y el éxtasis. Purga, pero avisa.
- **Tóxicos**: nombra cable, batería, soplete, asamblea; evita el uniforme y el
  jefe. Su enemigo es el sello, no «el sistema».
- **Banda del Sur**: nombra el arco, la tribuna, la tanda, el trapo; evita el
  partido real y la camiseta con marca. No juega: canta.
- **Faros**: nombra carga, nodo, repuesto, contrato; evita el milagro y el
  sacerdocio. La luz es servicio, no milagro.
- **Salineros**: nombra sal, flete, puesto, crédito; evita la avaricia de
  caricatura. Neutrales por negocio, no por miedo.
- **Aguas**: nombra junta, compuerta, crecida, acta; evita el caudillo y la
  orden vertical.
- **Terrazos**: nombra semilla, terraza, invierno, cosecha; evita el papel y la
  limosna. Su poder es el hambre, y lo dicen sin épica.
- **Contaduría**: nombra cuenta, recibo, sello, plazo, escolta; evita la maldad
  gratuita. Cobra con cortesía.
- **Fundidores**: nombra horno, carbón, temple, peso; evita la poesía del fuego.
- **Marea**: nombra marea, veda, estero, canto; evita la magia y el éxtasis.
- **Niebla**: nombra tratamiento, mata, secreto, fiebre; evita nombrar la planta
  delante del enfermo (es su tabú y su seguro).
- **Llano**: nombra palabra, caballo, monta, res; evita el gobierno. Cobra por
  cuidar, no por mandar.

## 5. Cómo se cablea a `dialogue.json`

`dialogue.json` mide **1.904 diálogos, 22.828 líneas y 23.431 enlaces**, con
`text: {pages, chars, hash}` y **sin la frase**. El pack no reemplaza ese
archivo: le pone voz a los nodos.

Lo que sigue es la propuesta del carril BD con el **estado del cableado (BH)**
anotado en cada punto. `meta.mapping.status` del JSON sigue diciendo
`propuesta_no_cableada` a propósito: el dato no se reescribe, el código nuevo
está en `game/scripts/text_pack.gd` y `npc_talk.gd` (§9).

1. **Llave estable — implementado.** `TextPack` elige
   `hash(faccion|contexto|semilla) % 7` (FNV-1a propio, no `String.hash()`): el
   mismo PNJ con la misma semilla dice siempre lo mismo y no se guarda estado de
   conversación. El hash del *nodo* concreto no se usa: la semilla del saludo ya
   viene de `Dialogue.pick`, así que nodo y frase avanzan juntos.
2. **Contexto por señales medidas — solo la parte declarada.** Hoy manda
   `NpcTalk.text_context`: `opts.text_context` explícito, luego las banderas
   `trade`/`rumor`/`surrender`/`taunt`, y si no `relation < 0` → `threat`, el
   resto → `greeting`. Las señales automáticas de la tabla de abajo siguen
   **propuestas**: no se leen de `dialogue.json` todavía (ver §8).

   | contexto | señal propuesta |
   |---|---|
   | `greeting` | primer contacto; relación ≥ 0; nodo sin efectos |
   | `threat` | relación < 0 antes del golpe; condición de enemistad o efecto de agresión |
   | `trade` | rol de vendedor o `refs.give_item` / `target_has_item` |
   | `rumor` | `world_state[]` o `refs.in_town_of`, sin efectos aplicables |
   | `surrender` | efecto de rendición o retirada; también vida baja del que habla |
   | `taunt` | combate en curso, sin efectos |

3. **Nombres de enums primero — pendiente.** Los nombres de efectos y
   condiciones ya se leen de `game/data/dialogue_enums.json` en el HUD, pero el
   pack **no afirma** ninguno (ver `meta.mapping.caveat`); el contexto no se
   deriva de ellos.
4. **Capa de presentación — implementado.** `NpcTalk.greeting` sigue devolviendo
   los metadatos (`text` = `pages/chars/hash`) y **añade** `speech` (la frase),
   `speech_context`, `speech_faction`, `speech_id` y `speech_note`. `summary` y
   la tecla `T` de la arena la pintan con el id del nodo al lado. El grafo no se
   toca.
5. **Pruebas — implementado.** `game/scripts/test_text_pack.gd` (suite 32, 144
   checks): llave estable, línea dentro de longitud, contexto válido, cero
   placeholders sin rellenar y HUD con la frase real.

Lo que **no** se hará: escribir en `dialogue.json`, inventar condiciones,
traducir texto de Kenshi o usar el hash para reconstruir la frase original.

## 6. Registros prohibidos

El validador bloquea, como palabra completa y sin distinguir tildes:

| bloque | ejemplos de la lista | por qué |
|---|---|---|
| Kenshi | `kenshi`, `shek`, `okran`, `holy nation`, `flotsam` | regla de la casa: nada del juego original |
| marcas | `coca-cola`, `postobón`, `bavaria`, `rappi`, `toyota` | marcas reales |
| equipos | `atlético nacional`, `millonarios`, `santa fe`, `barcelona` | equipos reales |
| personas | `escobar`, `uribe`, `petro`, `shakira`, `falcao` | políticos y famosos reales |
| bandas | `aterciopelados`, `bomba estéreo`, `systema solar` | agrupaciones reales |
| religiones | `católico`, `cristo`, `jesús`, `virgen`, `misa`, `iglesia` | religiones reales |
| narco | `narco`, `sicario`, `cartel`, `capo`, `cocaína`, `plata o plomo` | cliché de telenovela |
| insultos | `marica`, `hijueputa`, `gonorrea`, `malparido` | violencia verbal gratuita |
| estereotipos | `indio` | el indígena de utilería |
| topónimos | `colombia`, `medellín`, `bogotá`, `magdalena`, `mompox` | topónimos reales |

Además hay una lista de **formas sin tilde** que en este registro siempre son
error (`aqui`, `asi`, `manana`, `ano`, `nino`, `procesion`, `cauce` escrito
`cause`, etc.). Las formas ambiguas (`esta`, `mas`, `si`, `mi`, `solo`, `aun`,
`rio`, `frio`) **no** se bloquean: ahí decide el contexto y el validador no
adivina.

Prohibiciones de estilo que no se pueden automatizar (revisión humana):

- **No** caricatura regional: ni el costeño gritón, ni el boyacense de burla, ni
  el llanero de tarima.
- **No** cuerpo, raza ni género como explicación de conducta.
- **No** cura mágica: se cura con higiene, tiempo y suerte.
- **No** épica de reconstrucción: la escala es la nevera, la compuerta y la
  deuda.
- **No** marcas, camisetas, bandas ni religiones reales, ni siquiera de pasada.
- **No** texto de Kenshi, ni citas, ni paráfrasis reconocibles.

## 7. Validación

```bat
python scripts\validate_text.py
:: facciones: 12   contextos: 6   lineas: 504   por faccion: 42
:: por contexto: greeting=84, threat=84, trade=84, rumor=84, surrender=84, taunt=84
:: placeholders: {player}=55, {town}=38, {faction}=31, {item}=13
:: longitud: min 25   media 67.1   max 111
:: selftest: 19 negativos, 0 fallos
:: == TEXTO OK == world_text.json valido
```

Casos negativos (cada uno debe producir al menos un error y exit 1):

| # | caso | qué rompe |
|---|---|---|
| 1 | `contexto_faltante` | una facción sin `rumor` |
| 2 | `cinco_lineas` | contexto con 5 líneas |
| 3 | `nueve_lineas` | contexto con 9 |
| 4 | `placeholder_desconocido` | `{pueblo}` en vez de `{town}` |
| 5 | `llave_suelta` | `{` sin cerrar |
| 6 | `linea_duplicada` | misma frase dos veces |
| 7 | `casi_duplicada` | misma frase con una palabra extra |
| 8 | `linea_larga` | 200 caracteres |
| 9 | `linea_corta` | «Corto.» |
| 10 | `marca_real` | «Coca-Cola» |
| 11 | `sin_tilde` | «Aqui» |
| 12 | `region_cambiada` | Velados en `caribe` |
| 13 | `rol_desconocido` | rol `rey` |
| 14 | `sin_punto_final` | frase sin cierre |
| 15 | `pregunta_sin_abrir` | `?` sin `¿` |
| 16 | `conteo_mentido` | `meta.counts.lines` +1 |
| 17 | `faccion_inventada` | bloque `faccion_fantasma` |
| 18 | `linea_vacia` | cadena vacía |
| 19 | `voice_corta` | «seco» |

El validador cruza con `world_theme.json`, así que **no** se puede añadir una
facción al texto sin añadirla al tema (ni al revés: el pack debe cubrir las 12).
También falla si `name` o `region` no coinciden con el tema, que es la forma de
detectar un renombrado a medias.

## 8. Qué falta

1. **Cableado real — hecho (BH)**: `TextPack` lee el JSON, `NpcTalk` pide la
   frase y el HUD la pinta (§9).
2. **Contexto automático**: las señales de §5 están propuestas, no medidas; el
   cableado solo usa relación + banderas del llamador. Hay que confirmarlas
   contra `dialogue_enums.json` y el estado de mundo.
3. **Conversaciones largas**: el pack es de una línea; los nodos con 3–5
   intervenciones necesitan un guion por nodo, no por facción. Tampoco hay UI
   para **elegir** una de las opciones del grafo (hoy solo se listan).
4. **Variantes**: por pueblo, por rol (`roles` está declarado pero sin uso), por
   hora y por relación (aliado/rival/enemigo).
5. **Ocho facciones de la cartera**: `los_muelles_libres`, `las_parteras_del_camino`,
   `los_reengaches`, `la_liga_muerta`, `los_ahogados`, `los_serrucho`,
   `la_guardia_de_sal`, `los_del_turno` (§4.7 de la biblia). El esquema ya las
   admite; hoy el pack cubre las 12 del tema.
6. **Revisión humana del tono**: la biblia sigue siendo una propuesta; el
   propietario del proyecto debe validar nombres, registros y límites antes de
   que esto sea contenido jugable.
7. **Política de vulgaridad**: hoy no hay insultos ni blasfemias; si el juego
   las quiere, se decide aparte y se documenta.

## 9. Cableado al HUD (carril BH)

### 9.1 API de `TextPack`

| función | devuelve |
|---|---|
| `line(faccion, contexto, semilla, ctx)` | `{ok, faction, faction_name, context, seed, index, id, template, text, missing, note}`; `ok = false` con nota si la facción o el contexto no existen |
| `fill(plantilla, ctx)` | `{text, missing}`: sustituye los cuatro huecos y lista los tokens que quedaron |
| `factions()` / `contexts()` | los 12 ids del pack y los 6 contextos del contrato |
| `lines(faccion, contexto)` | las 7 plantillas crudas (copia) |
| `resolve_faction(id_medido)` | facción del **tema** por el puente `FactionProfile.MEASURED_FACTION` (`dead_cat → arco_quemado`); `""` si no hay puente |
| `totals()` | `{factions: 12, contexts: 6, lines: 504, per_faction: {...}}` |

La elección es `index = FNV1a("faccion|contexto|semilla") % n`. FNV-1a es propio
(no `String.hash()`) para que el valor no dependa de la versión ni del proceso:
`_hash("") = 2166136261`, `_hash("a") = 3826002220`, comprobados en el test.

### 9.2 Los cuatro huecos

`{player}`, `{town}`, `{faction}`, `{item}` se rellenan desde `ctx`
(`{"player": "Ana"}`) o desde los atajos de `greeting`: `player_name`, `town`,
`rival_name`, `item`, `text_ctx`. Si falta uno se usa un relleno neutro
(`DEFAULTS`: `forastero`, `un pueblo`, `la otra banda`, `lo que trae`) para que
el HUD nunca pinte llaves. Un token desconocido (`{pueblo}`) **no** se toca y se
informa en `missing`; el pack medido no trae ninguno.

### 9.3 Contexto y facción de la voz

- `NpcTalk.text_context(faccion, relacion, opts)`: `opts.text_context` manda;
  luego las banderas `trade`/`rumor`/`surrender`/`taunt`; si no, `relacion < 0`
  → `threat` y el resto → `greeting`.
- La facción del pack es la del TEMA. Se resuelve con `opts.text_faction` o con
  el puente medido→tema. `berserkers` (la escuadra de la demo) **no** tiene
  puente declarado: la arena pone voz con `talk_text_faction = "arco_quemado"`
  (La Banda del Sur), decisión de demo, no equivalencia medida. Sin facción del
  tema no se inventa frase: `speech = ""` y `speech_note = "sin_faccion_del_tema"`.

### 9.4 Qué se pinta

`NpcTalk.greeting` añade a su diccionario `speech` (la frase), `speech_context`,
`speech_faction`, `speech_id`, `speech_ok`, `speech_missing` y `speech_note`.
`text` **sigue siendo** `{pages, chars, hash}`: la ley de la suite 28 (nada de
frases en `text`) se mantiene, la frase va en `speech`.

`summary` pinta la frase real y el id del nodo al lado, en una línea:

```
P2-1 [dead_cat]: «Vete de un pueblo antes de la tanda. Después ya no respondo por los muchachos.»  [linea 1532521 · 0 cajas · 0 condiciones] -> opciones: -
```

Sin frase (facción sin puente) cae al formato anterior de ids y el HUD no
inventa comillas. En la arena, `T` deja esa línea al final del HUD; la línea de
estado del combate no se pisa, la técnica en curso no se corta y `ESP/C/B/H/G/ESC`
siguen igual. La etiqueta del HUD envuelve el texto (hasta 190 caracteres) en vez
de salirse de pantalla.

### 9.5 Verificación

`game/scripts/test_text_pack.gd` (suite 32, **144 checks**): carga de las 504
líneas, determinismo y cobertura del hash, los cuatro placeholders (incluido el
token desconocido), facción/contexto desconocidos, puente medido→tema, frase real
en el saludo y en el HUD, ley del texto propio y las 32 suites de `game.ps1`.

