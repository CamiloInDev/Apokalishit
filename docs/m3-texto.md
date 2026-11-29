# M3 — texto propio: pack de diálogo colombiano

> Carril **BD** (texto colombiano, 2026-11-29). Este documento describe el
> **guion propio** que viste el grafo medido de `dialogue.json`; **no** cambia
> el grafo, **no** toca `game/scripts/` y **no** contiene texto de Kenshi.
>
> | archivo | qué es |
> |---|---|
> | `game/data/world_text.json` | 12 facciones × 6 contextos × 7 líneas = **504 líneas** |
> | `scripts/validate_text.py` | validador stdlib + **19 casos negativos** |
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

**No hay** (todavía):

- cableado: `NpcTalk` sigue devolviendo ids, condiciones y conteos, y no lee este
  archivo;
- UI de opciones ni historia larga: el pack son **brotes de una línea**, no
  conversaciones ramificadas;
- variantes por pueblo, por PNJ concreto o por hora del día;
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

## 5. Cómo se mapeará a `dialogue.json` (más adelante)

`dialogue.json` mide **1.904 diálogos, 22.828 líneas y 23.431 enlaces**, con
`text: {pages, chars, hash}` y **sin la frase**. El pack no reemplaza ese
archivo: le pone voz a los nodos.

Propuesta de cableado (marcada como **no implementada** en
`meta.mapping.status`):

1. **Llave estable.** `faccion + contexto + hash_corto(line_id) % 7` elige una
   de las 7 líneas. El mismo nodo, con la misma facción, dice siempre lo mismo;
   no hace falta guardar estado de conversación.
2. **Contexto por señales medidas**, no por adivinanza:

   | contexto | señal propuesta |
   |---|---|
   | `greeting` | primer contacto; relación ≥ 0; nodo sin efectos |
   | `threat` | relación < 0 antes del golpe; condición de enemistad o efecto de agresión |
   | `trade` | rol de vendedor o `refs.give_item` / `target_has_item` |
   | `rumor` | `world_state[]` o `refs.in_town_of`, sin efectos aplicables |
   | `surrender` | efecto de rendición o retirada; también vida baja del que habla |
   | `taunt` | combate en curso, sin efectos |

3. **Nombres de enums primero.** Antes de cablear hay que confirmar los nombres
   de efectos y condiciones en `game/data/dialogue_enums.json`; el pack **no
   afirma** ninguno (ver `meta.mapping.caveat`).
4. **Capa de presentación.** `NpcTalk.greeting` seguirá devolviendo metadatos; un
   `TextPack` (GDScript, carril futuro) sustituirá la línea por la frase y el
   HUD la pintará. El grafo no se toca.
5. **Pruebas.** Un test headless nuevo debería comprobar: llave estable, línea
   dentro de longitud, contexto válido y cero placeholders sin rellenar.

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

1. **Cableado real**: un `TextPack` en GDScript que lea el JSON y que
   `NpcTalk`/HUD pidan la frase; hoy no existe.
2. **Contexto automático**: las señales de §5 están propuestas, no medidas; hay
   que confirmarlas contra `dialogue_enums.json` y el estado de mundo.
3. **Conversaciones largas**: el pack es de una línea; los nodos con 3–5
   intervenciones necesitan un guion por nodo, no por facción.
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
