# M3 — Colombia post-Pausa: biblia del mundo propio

> Carril **AZ** (mundo propio colombiano, 2026-11-29). Documento de dirección
> creativa, **no** contenido jugable todavía.
>
> Reglas de la casa que este documento respeta: nada de texto, nombres,
> iconografía, modelos ni código de Kenshi; nada de marcas, equipos, religiones
> o bandas reales; ninguna mecánica nueva (la doctrina es una **propuesta de
> diseño**, marcada como tal). Los JSON medidos (`towns.json`, `factions.json`,
> `squads.json`, `dialogue.json`…) no se tocan: se leen y se mapean.
>
> Archivos de este carril:
>
> | archivo | qué es |
> |---|---|
> | `docs/m3-colombia.md` | esta biblia |
> | `game/data/world_theme.json` | solo tema: regiones, facciones, asentamientos |
> | `scripts/validate_theme.py` | validador stdlib + 18 casos negativos |
>
> ```bat
> python scripts\validate_theme.py
> re.cmd game -Test
> ```

## 0. Resumen en una página

**La Pausa** fue una tormenta solar que quemó la red eléctrica y, con ella, la
cadena de frío, las bombas y el Estado. Sesenta y un años después, el país es
un archipiélago de asentamientos unidos por ríos, trochas y deudas. No hay
zombis ni mutantes: hay **mantenimiento**, y quien mantiene una turbina, una
compuerta o un horno cobra por ello. La identidad de una persona no es su
"raza": es su **facción** —a quién le paga el paso, qué jura, qué no toca y con
quién pelea.

- **Género**: post-apocalipsis de mantenimiento + western fluvial + crónica de
  barrio. Realismo sucio, humor seco, violencia corta y consecuente.
- **Regiones**: Costa de la Sal, Los Altos, El Río Grande, La Marisma, La
  Sabana, El Bajo Monte.
- **Facciones**: 12 ahora (techo de esquema: 32). Tres arquetipos pedidos
  —fanáticos, punkis y barristas— más comercio, río, Estado residual,
  chatarreros, llaneros, curanderas y herreros.
- **Conflicto central**: quién hereda el rito y quién paga la luz. La
  Contaduría cobra; la Procesión purga; la Barra canta; los Cortocircuito
  rompen; los Faros mantienen. Nadie puede ganar solo.

## 1. Tono y género

### 1.1 La promesa

El juego empieza donde termina la épica: no se trata de reconstruir la
civilización, sino de **que la nevera de la posta siga fría un día más**. La
escala es humana: un pueblo, una compuerta, una deuda, una cancha. Lo grande
—el Estado, la red, la República— existe como recuerdo, papeleo y promesa
incumplida.

Tres registros conviven:

1. **Crónica**: alguien cuenta lo que pasó, con nombres, fechas y rencores.
2. **Western fluvial**: el río es la carretera, el paso es el peaje, el arma
   está a la vista y la palabra empeñada vale más que la ley.
3. **Barrio**: la esquina, la tribuna, la procesión, el parche. La política
   empieza en la cuadra.

### 1.2 Lo que este mundo no es

- **No es Mad Max**: no hay desierto global ni gasolina infinita. Hay bicicleta,
  mula, canalete y riel oxidado.
- **No es zombi**: la amenaza es el hambre, la crecida, el moho y el vecino
  armado.
- **No es fantasía**: nada cura por magia; todo cura por higiene, tiempo y
  suerte.
- **No es un carnaval de clichés**: fuera el narco de telenovela, el sicario
  con cadena de oro, el campesino con machete y sombrero sonriente, el indígena
  místico de utilería y el "Latin America filter" amarillo. Los personajes
  tienen oficio, deuda y opinión.

### 1.3 Cómo se nombra

- Topónimos por **accidente geográfico + uso**: Alto Yermo, Brazo Muerto,
  Playón Solo, Paso del Viento. Nunca nombres de pueblos reales.
- Personas por **nombre de pila + oficio o apodo**: Anselmo el de la compuerta,
  Nubia la que cose, el Tuerto de la subida. Sin apellidos de marcas ni de
  políticos.
- Facciones por **lo que hacen o lo que creen**, no por lo que son: Los Faros,
  Los Velados, Los Tóxicos, La Banda del Sur (nombres de calle; sus nombres
  largos de rito/barra están en la tabla de §4).
- El habla imita la oralidad colombiana sin caricatura: "¿cierto?", "de una",
  "no sea bobo", "a la orden". El costeño alarga, el andino mide, el llanero
  sentencia; ninguno es chiste.

## 2. El evento: La Pausa

### 2.1 Cronología

| tiempo | qué pasa |
|---|---|
| **Día 0** | Una tormenta solar de clase extrema enciende auroras hasta el ecuador. La gente sale a ver el cielo. Es la última noche con luz de sobra. |
| **Horas 0–48** | Los transformadores de la red queman en cadena. Los satélites callan. Los teléfonos son pisapapeles. |
| **Semana 1** | Las hidroeléctricas se protegen y se apagan; las bombas de agua se detienen; los hospitales pasan a planta. La cadena de frío se rompe. |
| **Mes 1** | El combustible no llega. Los camiones se quedan quietos. Las ciudades empiezan a comer lo que había en las bodegas. |
| **Meses 2–6** | Falla la logística y aparece **la Mancha**: un moho gris que come cultivos y grano almacenado. Sin cuarentena ni fumigación, sube por los valles. |
| **Año 1** | El Estado se parte en oficinas que cobran y oficinas que huyen. Las policías locales se vuelven aduanas. Las cárceles se vacían o se convierten en fortalezas. |
| **Años 2–10** | Guerras por el agua, por la sal y por los repuestos. Se inventa **la cuenta**: el papel que convierte una deuda en obligación heredable. |
| **Año 61 (presente)** | Tercera generación. Nadie recuerda la red encendida; todos recuerdan el precio de la sal. |

### 2.2 Lo que se sabe y lo que se cree

- **Se sabe**: la Pausa fue eléctrica y alimentaria; hay archivos, manuales y
  testimonios. Los Faros conservan cuadernos de carga; la Contaduría conserva
  libros de deuda.
- **Se cree**: que la Mancha es un castigo, que el cielo "se abrió", que hay
  una ciudad donde la luz nunca se fue. Ninguna de las tres cosas se confirma
  en el juego.
- **Se discute**: si la Pausa fue el fin o el comienzo; si la deuda se hereda;
  si los muertos se pueden nombrar en la procesión.

### 2.3 Por qué es creíble (y en qué se diferencia de Kenshi)

Una tormenta geomagnética de tipo Carrington es un riesgo documentado; su
efecto sobre transformadores, satélites y cadena de frío es físico, no mágico.
La Mancha no es un virus fantástico: es una plaga agrícola que se aprovecha
del colapso sanitario. La deuda heredable es una tecnología social que ya
existe; aquí solo se vuelve ley.

Kenshi no explica su colapso: lo deja como ruina antigua y mito. Aquí hay
**fecha, causa, archivo y responsabilidad**. Eso cambia el tono: no se
explora un misterio, se administra una herencia.

## 3. Geografía: seis regiones

| id | nombre | color | clima | recurso que manda | peligro que manda |
|---|---|---|---|---|---|
| `caribe` | Costa de la Sal | `#D9A441` | calor seco, huracanes | sal, pesca, cascos varados | huracán, salitre |
| `andina` | Los Altos | `#5C7A4A` | dos inviernos, páramo | agua, papa, carbón | derrumbe, niebla |
| `magdalena` | El Río Grande | `#2F6F8F` | calor húmedo, crecientes | pesca, transporte, madera | crecida, caimán |
| `pacifico` | La Marisma | `#3E5C63` | lluvia diaria, marea | concha, mangle, madera dura | marea, paludismo |
| `llanos` | La Sabana | `#B07A3C` | seis aguas / seis polvos | ganado, caballo, cuero | sequía, incendio |
| `amazonia` | El Bajo Monte | `#24492F` | calor y lluvia constante | medicina, resina, fibra | monte cerrado, fiebre |

### 3.1 Costa de la Sal (`caribe`)

Playas largas, ciénagas salobres, un rosario de cascos varados que nadie
termina de desguazar. El agua dulce es más cara que el pescado. Los huracanes
reescriben el mapa cada año y el salitre se come el cobre de cualquier motor.

- **Se vive de**: salinas, pesca, cal, salvamento de pecios, coco.
- **Se teme**: la leva del mar, la fiebre de ciénaga, el banco de arena que
  aparece donde ayer había canal.
- **Quién manda**: Los Salineros controlan la ruta y la feria; la Barra del
  Arco Quemado controla el casco urbano del puerto viejo.
- **Asentamiento típico**: salina, puerto, mercado de paso.

### 3.2 Los Altos (`andina`)

Tres cordilleras comprimidas en un día de camino: páramo arriba, hoya templada
abajo. El agua baja con fuerza y con piedra. Las terrazas viejas se remiendan
cada invierno; las que se abandonan se llevan el pueblo con ellas.

- **Se vive de**: agua, papa, maíz, frijol, lana, carbón vegetal, microturbinas.
- **Se teme**: el derrumbe, la quebrada crecida, la Mancha en el monocultivo,
  la altura que enferma al foráneo.
- **Quién manda**: La Contaduría en la capital vieja; Los Faros en las postas
  de luz; Los Terrazos en las terrazas altas; La Procesión en los santuarios.
- **Asentamiento típico**: batería, hacienda, mirador.

### 3.3 El Río Grande (`magdalena`)

Un río ancho, sucio y puntual. Las vegas se inundan, fertilizan y se vuelven a
inundar. Cada compuerta es una frontera política. El transporte fluvial es más
barato que cualquier camino, y por eso el que cobra el paso cobra el país.

- **Se vive de**: pesca, madera de ribera, arena, oro de río, flete, barro.
- **Se teme**: la crecida, el caimán, el mosquito, el banco de lodo que traga
  la canoa.
- **Quién manda**: El Consejo de Aguas en las juntas de compuerta; Los
  Fundidores en los hornos de la orilla.
- **Asentamiento típico**: vega, puerto, ruina habitada.

### 3.4 La Marisma (`pacifico`)

Llueve casi todos los días. La marea entra dos veces y decide qué se puede
sembrar, pescar y cruzar. El mangle es despensa, leña, curtiente y muro. Los
caminos son esteros; el que no sabe leer la marea se ahoga con mapa en mano.

- **Se vive de**: concha, cangrejo, corteza de mangle, plátano, coco, madera
  dura.
- **Se teme**: la marea de leva, el paludismo, el aislamiento, la serpiente.
- **Quién manda**: Los Consejos de Marea; La Casa de la Niebla tiene botica
  aquí, pero no manda.
- **Asentamiento típico**: puerto de estero, vega, mercado de paso.

### 3.5 La Sabana (`llanos`)

Horizontal hasta el vértigo. Seis meses de agua y seis de polvo; el horizonte
solo se rompe por un morichal o un pozo de petróleo muerto. El caballo no es
transporte: es rango, moneda y entierro.

- **Se vive de**: ganado, caballo, cuero, sal de banco, pesca de estero.
- **Se teme**: la sequía, el incendio de sabana, la crecida repentina, el
  rayo, la distancia.
- **Quién manda**: La Guardia del Llano; los Salineros cruzan con permiso.
- **Asentamiento típico**: hacienda, mirador, mercado de paso.

### 3.6 El Bajo Monte (`amazonia`)

El monte no se abre: se negocia. Hay caños que cambian de nombre y de orilla.
La medicina más cara del país sale de aquí, y por eso el que la tiene no dice
dónde está la mata. La frontera no es una línea: es una promesa que se rompe.

- **Se vive de**: resina, fibra, tinte, medicina, pescado, fruta, madera.
- **Se teme**: perderse, la fiebre, el raudal, la serpiente, el silencio.
- **Quién manda**: La Casa de la Niebla en la botica y el herbario; nadie
  manda en el resto.
- **Asentamiento típico**: caserío de claro, mercado de paso, ruina habitada.

## 4. Facciones > razas

### 4.1 La regla

**Una sola especie humana.** No hay elfos, ni colmenas, ni hombres-lagarto. La
identidad de un personaje es su **facción**: cultura, doctrina de combate,
equipo, territorio, economía y relaciones. Dos personas de la misma región y
distinta facción se parecen menos que dos de la misma facción en regiones
distintas.

Consecuencias en datos:

- `race_stats.json` (54 razas medidas) se usa **solo para animales y
  máquinas**: perro, caballo, res, caimán, jaguar, serpiente, y los restos
  automáticos de la Pausa. Ningún humano consume una raza.
- `factions.json` sigue siendo la tabla de facciones medidas: sus porcentajes
  de raza no se usan para humanos; su `flags`, `color`, `relations` y `towns`
  sí, como se describe en §4.7.
- La doctrina, el equipo y el `skill_preset` de cada facción son **tema**. La
  doctrina es una propuesta de diseño (0..100); no es una fórmula extraída.
- La pertenencia no es genética ni inmutable: se puede nacer en una facción,
  desertar, pagar el paso o ser adoptado. El juego debería permitirlo sin
  cambiar el cuerpo del personaje.

### 4.2 Las doce facciones

| id | nombre | región | arquetipo | economía | tabú | símbolo |
|---|---|---|---|---|---|---|
| `procesion_del_clavo` | **Los Velados** (La Procesión del Clavo) | andina | fanáticos religiosos | diezmo, cera, incienso, reliquias | no tocar la reliquia sin guante | clavo de tres puntas |
| `cortocircuito` | **Los Tóxicos** (Los Cortocircuito) | andina | punkis | chatarra, baterías, reparación, contrabando | no jurar lealtad a un jefe | rayo partido |
| `arco_quemado` | **La Banda del Sur** (La Barra del Arco Quemado) | caribe | barristas | cobro de tribuna, cerveza, camisetas, seguridad | no pisar el arco ajeno sin cántico | arco tachado por una llama |
| `los_faros` | Los Faros | andina | mantenedores | electricidad, frío, baterías, reparación | no cortar la luz de un hospital | farol de tres aspas |
| `los_salineros` | Los Salineros | caribe | comerciantes | sal, flete, crédito, guía | no robar en feria | rombo de sal |
| `consejo_de_aguas` | El Consejo de Aguas | magdalena | río | agua, pesca, transporte, madera | no mover compuerta sin junta | tres ondas y compuerta |
| `los_terrazos` | Los Terrazos | andina | campesinos | semilla, papa, maíz, lana | no vender la última semilla | terrazas escalonadas |
| `la_contaduria` | La Contaduría | andina | Estado residual | renta, aduana, préstamo, registro | no perdonar deuda sin recibo | balanza sobre libro |
| `los_fundidores` | Los Fundidores | magdalena | chatarreros | metal, herramienta, arma, carbón | no tirar metal al río | yunque sobre llamas |
| `consejos_de_marea` | Los Consejos de Marea | pacifico | curanderas y pescadores | concha, mangle, pesca, medicina | no cortar mangle en veda | luna y ola |
| `casa_de_la_niebla` | La Casa de la Niebla | amazonia | botánicos | medicina, resina, fibra, tinte | no nombrar la planta ante el enfermo | hoja en espiral de humo |
| `guardia_del_llano` | La Guardia del Llano | llanos | llaneros | ganado, caballo, cuero, guía | no negar la palabra empeñada | media luna y lanzas |

### 4.3 Doctrina y equipo (números de diseño)

`aggression`, `block`, `feint`, `morale` y `retreat` son enteros 0..100;
`group` es una de las tácticas del esquema. **No son medidas**: son la
propuesta para que el contenido se pueda probar y ajustar con datos cuando el
motor lo consuma.

| facción | agg | blo | feint | mor | ret | grupo | preset | armas | armadura |
|---|---:|---:|---:|---:|---:|---|---|---|---|
| procesión | 70 | 50 | 25 | 90 | 10 | `line` | `40` | machete de penitencia, cadena con clavo, cayado | túnica acolchada, capirote, guantes |
| cortocircuito | 60 | 30 | 60 | 50 | 55 | `swarm` | `20` | molotov, tubo con clavos, soplete | peto de llanta, careta, parches |
| arco quemado | 80 | 45 | 35 | 75 | 15 | `wall` | `30` | machete corto, cadena, candado | casco, peto de lámina, cinta |
| faros | 40 | 65 | 30 | 65 | 35 | `squad` | `30` | bastón de cobre, llave de tubo, cuchilla | delantal dieléctrico, gafas |
| salineros | 30 | 55 | 40 | 60 | 40 | `squad` | `20` | machete de monte, garrote, honda | ruana de cuero, sombrero |
| aguas | 35 | 65 | 25 | 70 | 30 | `line` | `20` | chuzo de vega, pala, arpón | peto de canoa, lona, canilleras |
| terrazos | 30 | 70 | 20 | 75 | 25 | `wall` | `15` | azadón, honda de piedra, machete | ruana de fique, jipa |
| contaduría | 55 | 65 | 40 | 60 | 30 | `siege` | `retired_soldier` | fusil de cerrojo, bastón, sable | coraza, casco de aduana |
| fundidores | 60 | 60 | 25 | 55 | 25 | `squad` | `30` | martillo, barra de acero, gancho | mandil, careta de malla |
| marea | 25 | 50 | 55 | 70 | 45 | `ambush` | `20` | machete de mangle, arpón, dardo | peto de concha, tela encerada |
| niebla | 20 | 40 | 60 | 65 | 55 | `ambush` | `doctor_2` | macana, cerbatana, dardo | manto de corteza, bolsas |
| llano | 65 | 45 | 35 | 75 | 20 | `charge` | `40` | lanza de res, machete, rejón | chaleco, sombrero, polainas |

Lectura rápida: la Procesión no retrocede y no amaga; los Cortocircuito amagan
y huyen; la Barra aguanta como muro y no se retira; los Faros bloquean y
sostienen; la Contaduría asedia; la Marea y la Niebla emboscan; el Llano carga.

Cómo se jugaría sin código nuevo (cuando toque):

| campo | consumidor natural | significado |
|---|---|---|
| `aggression` | `enemy_ai.gd` | peso de `attack` frente a `approach` |
| `block` | `enemy_ai.gd` / `fighter.gd` | sesgo a bloquear en vez de tragar |
| `feint` | `enemy_ai.gd` | probabilidad de usar la ventana de amago |
| `morale` | `fighter.gd` | umbral de huida por stun/sangre |
| `retreat` | `enemy_ai.gd` | peso de `retreat` con vida baja |
| `group` | `ai_director.gd` | formación y reparto de `attack_slots` |

Nada de esto se implementa en este carril: se deja el dato y el contrato. El
carril **BA** los cableó al motor; ver §11 y `docs/m2-ia.md` §10.

### 4.4 Las tres pedidas

#### 4.4.1 La Procesión del Clavo (fanáticos)

Nació en los santuarios de Los Altos cuando la Mancha llegó a las faldas. Su
respuesta no fue cuarentena: fue **penitencia**. Creen que la Pausa fue un
castigo por haber dejado de mirar al cielo y que la única vacuna es el dolor
ofrecido. No son zombis ni sádicos de cartoon: son vecinos que lavan, ayunan,
cuidan a sus enfermos y, cuando el miedo gana, purgan.

- **Liturgia**: procesión mensual con reliquias de la Pausa (un transformador
  quemado, una prótesis, un reloj detenido). El clavo de tres puntas se lleva
  al pecho; la cadena se arrastra para "recordar el peso".
- **Doctrina de combate**: línea cerrada, paso lento, cadenas para enredar y
  cayados para empujar. No amagan: anuncian. No huyen: se arrodillan.
- **Tabú**: nadie toca la reliquia sin guante; el que la toca en vano se purga
  delante de todos —eso es una escena, no una regla de daño.
- **Economía**: diezmo en grano, cera, incienso; venden reliquias menores y
  cobran por oficiar entierros.
- **Relaciones**: enemigos de la Barra (la cancha es un ídolo) y de los
  Cortocircuito (la chispa es blasfemia). Rivales de la Contaduría (dos
  legalidades), del Consejo de Aguas (el río no se bautiza), de la Marea y de
  la Niebla (sus ritos son "impuros"). Comercian con Salineros, Terrazos y
  Fundidores: necesitan sal, pan y clavos.
- **Estética**: morado, hueso y rojo seco; túnica acolchada, capirote alto,
  guantes de reliquia. Silueta vertical, lenta, con cadenas.
- **Gancho de conflicto**: quieren declarar santa a una niña que sobrevivió a
  la Mancha; la Contaduría quiere cobrar la santidad como registro.

#### 4.4.2 Los Cortocircuito (punkis)

Hijos de los talleres de la capital vieja. Aprendieron que todo se puede abrir
y que ningún jefe dura. Reparan lo que encuentran, venden lo que sobra y
queman lo que cobra demasiado. Su enemigo no es "el sistema": es **la
aduana**, el sello, la fila.

- **Liturgia**: asamblea de la chispa, sin orden del día; se habla mientras se
  suelda. La decisión vale hasta que alguien demuestra que no funciona.
- **Doctrina de combate**: enjambre. Molotov para abrir, tubo con clavos para
  cerrar, soplete para el que se acerca. Amagan, provocan, huyen y vuelven.
- **Tabú**: nadie jura lealtad a un jefe ni usa uniforme completo. El que se
  pone el uniforme entero "ya es aduana".
- **Economía**: chatarra, baterías recicladas, reparación de radio, contrabando
  de munición y de repuestos.
- **Relaciones**: aliados de la Barra (misma calle, distinto rito). Enemigos de
  la Contaduría y de la Procesión. Rivales de los Faros (monopolio de la luz).
  Comercian con Salineros y Fundidores.
- **Estética**: amarillo ácido, negro y magenta; cresta de alambre, careta de
  soldar, chaqueta de parches, cables al hombro.
- **Gancho de conflicto**: tienen la única radio que alcanza la ciudad donde
  "la luz nunca se fue"; no la encienden porque la Contaduría escucha.

#### 4.4.3 La Barra del Arco Quemado (barristas)

El estadio de la ciudad portuaria se quemó el año 12 y nunca se reconstruyó
entero. La barra lo adoptó como catedral: un arco de portería negro, una
tribuna de concreto, un territorio que se defiende cantando. No juegan: **se
disputan el derecho a cantar primero**.

- **Liturgia**: la tanda. Cada mes, dos parches se paran frente al arco y
  cantan hasta que uno se calla. El que se va pierde la tribuna. La quema del
  trapo rival cierra la disputa.
- **Doctrina de combate**: muro. Aguantan la línea, empujan con el cuerpo,
  usan cadena y candado de nudillos; no persiguen lejos de la tribuna.
- **Tabú**: no se pisa el arco ajeno sin cántico y no se abandona la tribuna en
  la tanda. Desertar es peor que perder.
- **Economía**: cobro de tribuna a los vendedores, cerveza de maíz, camisetas
  pintadas a mano, seguridad de eventos.
- **Relaciones**: aliada de los Cortocircuito. Enemiga de la Procesión (ídolo)
  y de la Contaduría (orden público). Comercia con Salineros; neutral con el
  resto.
- **Estética**: naranja quemado, negro y hueso; casco de obra, camiseta de
  rayas, cadena cruzada, trapo anudado al brazo.
- **Gancho de conflicto**: la Contaduría quiere derribar el arco para hacer
  aduana; la Barra prefiere quemar la aduana.

### 4.5 Las otras nueve, en corto

- **Los Faros** (andina). Gremio de mantenedores de microturbinas, bancos de
  baterías y postas de frío. Su contrato es sagrado y su precio es la mitad de
  la cosecha. No son sacerdotes: son técnicos con libreta. Quieren que la luz
  sea un servicio, no un milagro.
- **Los Salineros** (caribe). La ruta de la sal y la feria de paso. Neutrales
  por negocio y por ética: si roban en feria, pierden el paso. Transportan
  todo, incluso gente, y cobran el flete en sal.
- **El Consejo de Aguas** (magdalena). Federación de juntas de compuerta.
  Democracia lenta y eficaz: nadie abre una compuerta solo. Controla el agua
  potable, el pescado y la única flota que navega de noche.
- **Los Terrazos** (andina). Bancos de semilla y terrazas altas. Aislacionistas,
  comunales, desconfiados del papel. Su poder es el hambre: si no siembran,
  nadie come.
- **La Contaduría** (andina). El Estado residual: renta, aduana, préstamo y
  registro. Cobra el paso, hereda la deuda y ofrece la única legalidad escrita.
  No es malvada: es un libro con fusiles.
- **Los Fundidores** (magdalena). Funden la chatarra de la Pausa en herramientas
  y armas. El horno madre nunca se apaga. Compran metal, venden filo.
- **Los Consejos de Marea** (pacifico). Comunidades de estero que leen la marea
  y guardan la memoria en canto. Curan, pescan y cierran el paso a quien no
  respeta la veda.
- **La Casa de la Niebla** (amazonia). Botica, herbario y mensajeros del monte.
  No venden la planta: venden el tratamiento y el secreto. Su taboo es su
  seguro de vida.
- **La Guardia del Llano** (llanos). Remonta, vaquería y palabra empeñada.
  Jinetes que cobran por escoltar, no por gobernar. Odiaban a la Contaduría
  antes de que la Contaduría existiera.

### 4.6 Matriz de relaciones

Leyenda: **A** aliado, **T** comercio, **N** neutral, **R** rival, **E**
enemigo. La matriz es completa y simétrica (66 pares); el validador la exige.

| | PROC | CORTO | ARCO | FAROS | SAL | AGUAS | TERRAZ | CONTAD | FUND | MAREA | NIEBLA | LLANO |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **PROC** | — | E | E | N | T | R | T | R | T | R | R | N |
| **CORTO** | E | — | A | R | T | N | N | E | T | N | N | N |
| **ARCO** | E | A | — | N | T | N | N | E | N | N | N | N |
| **FAROS** | N | R | N | — | T | A | A | R | R | N | N | T |
| **SAL** | T | T | T | T | — | T | T | R | T | N | T | T |
| **AGUAS** | R | N | N | A | T | — | T | T | R | A | N | N |
| **TERRAZ** | T | N | N | A | T | T | — | R | N | N | T | T |
| **CONTAD** | R | E | E | R | R | T | R | — | A | N | R | E |
| **FUND** | T | T | N | R | T | R | N | A | — | R | R | T |
| **MAREA** | R | N | N | N | N | A | N | N | R | — | A | N |
| **NIEBLA** | R | N | N | N | T | N | T | R | R | A | — | N |
| **LLANO** | N | N | N | T | T | N | T | E | T | N | N | — |

Lo que dice la matriz:

- **Todos comercian con los Salineros** menos la Contaduría (rival) y la Marea
  (neutral): la sal es la moneda y la feria es el único lugar donde se puede
  estar desarmado.
- **La Contaduría está sola**: un aliado (Fundidores), un socio comercial
  (Aguas) y ocho rivales o enemigos. Es el precio de cobrar el paso.
- **El eje Faros–Aguas–Terrazos** es el único bloque que produce comida, agua y
  luz a la vez; si se rompe, el país se apaga en un invierno.
- **Procesión y Barra** compiten por el mismo rito (la procesión y la tanda);
  **Procesión y Cortocircuito**, por la misma calle. No hay paz posible entre
  esos tres sin cambiar de liturgia.

### 4.7 Esquema para 20+ facciones

El JSON es la fuente; el validador es el contrato. Cada facción nueva debe
traer exactamente:

| campo | tipo | regla |
|---|---|---|
| `id` | string | `snake_case` ASCII, único |
| `name` | string | único, ≥ 4 caracteres |
| `region` | string | id existente en `regions[]` |
| `colors` | array | 2..4 `#RRGGBB`, el primero es el primario, sin repetir en todo el tema |
| `ethos` | string | credo en una frase, ≥ 20 caracteres |
| `taboo` | string | una prohibición que se pueda romper en escena, ≥ 20 |
| `economy` | array | 1..5 oficios/bienes |
| `gear.weapons` | array | 1..5 etiquetas propias |
| `gear.armor` | array | 1..5 etiquetas propias |
| `doctrine.aggression/block/feint/morale/retreat` | int | 0..100 |
| `doctrine.group` | string | `solo`, `pair`, `squad`, `line`, `wall`, `swarm`, `charge`, `siege`, `ambush` |
| `skill_preset` | string | id existente en `stat_presets.json` |
| `relations` | object | 2..N, recíprocas, vocabulario `ally/trade/neutral/rival/enemy` |
| `tags` | array | 2..6 etiquetas de tema |
| `silhouette` | string | cómo se reconoce a 30 m, ≥ 25 |
| `symbol` | string | emblema descrito en palabras, ≥ 10 |

Cupo: **8..32** (hoy 12; el techo deja aire para 20+ sin tocar el esquema).
Regiones: al menos una facción por región; ninguna región puede quedar vacía.
Colores: 48 hex únicos hoy (6 regiones × 2 + 12 facciones × 3); el validador
falla si se repite uno.

Ocho facciones en cartera para llegar a 20 (no están en el JSON todavía):

| id propuesto | región | arquetipo | gancho |
|---|---|---|---|
| `los_muelles_libres` | caribe | puerto y salvamento | gremio de estiba que cobra por amarrar y rescata pecios |
| `las_parteras_del_camino` | todas | curanderas itinerantes | red de postas; no preguntan quién eres antes de atender |
| `los_reengaches` | pacifico/magdalena | barequeros | oro de río y de playa; chocan con Marea por el estero |
| `la_liga_muerta` | caribe | árbitros y apostadores | culto al fútbol viejo; enemigos íntimos de la Barra |
| `los_ahogados` | caribe | buzos de pecio | bajan a lo que nadie quiere subir; cobran por miedo |
| `los_serrucho` | amazonia | cortadores de monte | madera y tala; enemigos de la Niebla |
| `la_guardia_de_sal` | todas | mercenarios | escolta a sueldo; venden la única neutralidad armada |
| `los_del_turno` | magdalena | obreros de represa | operan una turbina vieja; quieren que Faros los reconozca |

### 4.8 Mapeo de facciones a los datos medidos

**Invariante**: `factions.json`, `towns.json`, `squads.json` y `dialogue.json`
no se editan. El tema es una **capa de lectura** por `id`; el nombre medido no
se muestra nunca.

`factions.json` trae 103 facciones, 326 enlaces a pueblo, 202 aristas de
relación (60 facciones con relación declarada) y 31 con color. La tabla asigna
las 29 con al menos tres pueblos; las otras 41 tienen una o dos plazas, y las
33 restantes no tienen pueblo. Todas caen en la regla de cierre.

| id medido | pueblos | etiqueta de rol | facción propia |
|---|---:|---|---|
| `united_cities` | 49 | estado, renta, aduana | La Contaduría |
| `the_holy_nation` | 26 | doctrina, purga, diezmo | La Procesión del Clavo |
| `slave_traders` | 25 | deuda, enganche | La Contaduría (oficio de enganche) |
| `second_empire` | 17 | ruina, Estado viejo | sin facción: Ruina habitada |
| `ancient_ruins` | 14 | ruina | sin facción: Ruina habitada |
| `empire_peasants` | 13 | campo, terraza | Los Terrazos (o Aguas si es vega) |
| `shek_kingdom` | 12 | honor, monta | La Guardia del Llano |
| `adventurers_guild` | 10 | postas, guía | Los Salineros |
| `cannibals` | 10 | monte, rapiña | banda: monte adentro |
| `fogmen` | 8 | monte, niebla | banda: monte adentro |
| `swampers` | 8 | mangle, marea | Los Consejos de Marea |
| `kral_s_chosen` | 6 | culto, purga | La Procesión del Clavo (cisma) |
| `reavers` | 6 | salteo | banda: salteadores |
| `southern_hive` | 6 | comuna cerrada | La Casa de la Niebla |
| `dead_cat` | 5 | calle, barrio | La Barra del Arco Quemado |
| `fishmen` | 5 | costa, rapiña | banda: mariscadores |
| `flotsam_ninjas` | 5 | contrabando | Los Cortocircuito |
| `traders_guild` | 5 | feria, crédito | Los Salineros |
| `crab_raiders` | 4 | costa, rapiña | banda: mariscadores |
| `holy_nation_outlaws` | 4 | cisma | La Procesión del Clavo (cisma) |
| `nomads` | 4 | caravana | Los Salineros |
| `skeletons` | 4 | máquina | sin facción: máquina de la Pausa |
| `wildlife` | 4 | fauna | sin facción: fauna |
| `berserkers` | 3 | salteo | banda: salteadores |
| `mercenary_guild` | 3 | contrato, escolta | Los Salineros (casa de contratos) |
| `anti_slavers` | 3 | rescate | El Consejo de Aguas |
| `spiders` | 3 | fauna | sin facción: fauna |
| `floodland_ruins` | 3 | ruina inundada | sin facción: Ruina habitada |
| `western_hive` | 3 | comuna cerrada | La Casa de la Niebla |

Regla de cierre, en orden:

1. Si el `id` está en la tabla, esa es la facción.
2. Si la facción medida trae `flags.offers_bounties`, va a La Contaduría.
3. Si trae `flags.anti_slavery` y `flags.heals_strangers`, va al Consejo de
   Aguas (o a Niebla si el pueblo tiene tag de monte).
4. Si `flags.not_real` y no tiene pueblos, va a "sin facción" (ruina o fauna).
5. Si `is_trader`/`sells_home`, va a Los Salineros.
6. Si no hay regla, queda **sin facción** y se marca para revisión. Nunca se
   inventa una facción por cercanía sin posición medida.

Las tres facciones nuevas no tienen análogo medido y no se fuerzan: la
Procesión se apoya en `the_holy_nation` y `kral_s_chosen`; los Cortocircuito y
la Barra se construyen desde cero (a lo sumo `flotsam_ninjas` y `dead_cat`
sirven de pista de calle). Sus escuadras reutilizan plantillas de `squads.json`
con otro reparto de roles; no se añaden plantillas nuevas.

Los **22 pueblos sin facción** de `towns.json` no son un error: son tierra de
nadie. Se juegan como banda (salteadores, mariscadores, monte adentro) o como
ruina, no como una facción propia.

`squads.json` (967 plantillas) no se reescribe: la facción aporta el **sesgo**
de composición. La lectura propuesta:

| campo medido | uso temático |
|---|---|
| `size.min/max` | tamaño de la partida frente a `attack_slots` del árbitro |
| `members[].role` | `leader` = el que lleva la voz; `squad` = tropa |
| `members[].character_id` | se sustituye por un arquetipo de la facción (soldado, penitente, punki, barrista…) |
| `flags.roaming_military` | patrulla de la facción, no del pueblo |
| `flags.is_trader` | caravana de Los Salineros |
| `ai_packages` | paquete de IA medido; la doctrina solo sesga, no reemplaza |
| `links.prisoners/slaves` | **no se usa como esclavitud**: se relee como enganche por deuda |

`towns.json` (348 pueblos): el `faction` se traduce con la tabla; la `population`
derivada (rango, no número exacto) da la clase de tamaño; `garrison` dice quién
cobra el paso; `shops`/`vendors` dan los tags de mercado; `conditions` quedan
crudas hasta que exista el estado de mundo propio; `color` medido **no se
muestra** (manda la paleta del tema). El `type` 0..10 sigue sin tabla: no se
interpreta.

`dialogue.json` (1.904 diálogos, 22.828 líneas, 293 paquetes): el texto no
existe en el repo y no se va a inventar aquí. El mapeo es de **arquetipos**:

| paquete medido | arquetipo de tema |
|---|---|
| transeúnte, vecino | `vecino` |
| guardia, aduana | `guardia` de la facción del pueblo |
| vendedor, caravana | `comerciante` (Salineros) |
| salteador, banda | `bandido` (sin facción o banda) |
| médico, botica | `sanador` (Marea / Niebla) |
| oficial, recaudador | `oficial` (Contaduría) |
| penitente, predicador | `fanatico` (Procesión) |
| barrista, cantor | `barrista` (Arco Quemado) |
| punk, técnico | `punki` (Cortocircuito) |

`target_is_type` (11 valores medidos) se relee como **rol social**, no como
raza: `libre`, `endeudado`, `foráneo`, `máquina`, `fauna`. `speaker` (8
valores) se queda como está: es estructura, no contenido. Las 81 condiciones
(49 evaluables) se conectarán al estado de mundo propio (§9.3); hoy no se
finge que se cumplen.

## 5. Tecnología: lo que queda y lo que se fue

| capa | conservado | perdido | escaso |
|---|---|---|---|
| energía | microturbina, solar 12/24 V, batería de plomo, dinamo de bicicleta | red nacional, transformadores nuevos, satélites | cobre, imanes, reguladores |
| transporte | bicicleta, mula, caballo, canoa, canalete, carreta | avión, camión diésel, llanta nueva | munición, repuestos, grasa |
| salud | cirugía básica, venda, botiquín, herbolaria, partería | antibióticos industriales, vacunas, imagen | analgésicos, hilo, alcohol |
| comida | salazón, ahumado, panela, fermento, semilla guardada | cadena de frío, conservantes, fertilizante | sal limpia, frasco, gas |
| información | radio HF, imprenta de tipos, cuaderno, archivo oral | internet, televisión, teléfono | papel, tinta, batería de radio |
| metal | forja, fundición de chatarra, remache | acero nuevo, torno de precisión | hierro dulce, carbón, yunque |
| guerra | machete, lanza, cadena, honda, ballesta de caza | fusil automático, artillería | pólvora, fulminante, cañón |

La regla cultural: **el que mantiene, manda**. No hay magia técnica; hay
manuales heredados, repuestos canibalizados y gente que sabe leer un medidor.
Los Faros son el extremo de esa ética; los Cortocircuito, su caricatura
libertaria; la Contaduría, su burocracia.

Las armas cuentan la historia: el machete es herramienta y arma; la lanza
come caballo y hombre; la cadena no necesita filo; el fusil es un objeto de
prestigio con tres balas y un cerrojo que se traba. Nadie desperdicia un tiro.

## 6. Vida cotidiana

- **Casa**: bahareque y bloque de ruina; zinc recuperado; piso de tierra
  apisonada; una sola pieza con hamaca y fogón. En el puerto, palafito; en el
  llano, rancho de bahareque con corral.
- **Comida**: plátano, yuca, maíz, frijol, arroz de vega, pescado salado,
  panela, queso de cuajo, gallina. La carne es fiesta. El agua se hierve o se
  compra.
- **Salud**: la partera sabe más que el médico que no hay. Se cura con limpieza,
  reposo, venda, botiquín y hierbas; la infección es la verdadera muerte.
- **Muerte**: se entierra con nombre si se puede; si no, con una piedra y una
  fecha aproximada. La Procesión cobra por rezar; la Contaduría cobra por
  registrar.
- **Infancia**: se trabaja temprano; se juega a la barra, a la procesión o a la
  aduana, según la cuadra.
- **Calendario**: la marea, la creciente, la cosecha y la feria. El año 0 es la
  Pausa; el presente es el año 61.
- **Lengua**: español con regionalismos; el que escribe tiene poder; el que
  solo habla, memoria.
- **Música**: tambora, tiple, flauta de caña, canto de trabajo. La Barra canta
  para marcar territorio; la Procesión, para marcar duelo; la Marea, para
  recordar la marea.
- **Deuda**: el enganche es la institución más temida. Se hereda, se compra, se
  paga con trabajo. La Contaduría lo llama "cuenta"; los demás, "cadena".

## 7. Comercio y trueque

### 7.1 Unidades

| unidad | qué es | equivalencia de diseño |
|---|---|---|
| **sal** | pan de sal de 1 kg | unidad de cuenta; 1 sal = jornal de un día |
| **puñado** | 1/10 de sal | compra una comida, un clavo, un favor pequeño |
| **braza de cobre** | cable de 1,8 m | moneda de los talleres; 3 brazas = 1 machete |
| **tiro** | cartucho útil | moneda del llano y de la aduana; no se da en vueltas |
| **cuenta** | papel de la Contaduría | crédito con recargo; se hereda; sin recibo no existe |

Precios relativos (propuesta, no medida): gallina 3 sal; machete 12 sal;
mula 60 sal; caballo 90 sal; fusil 300 sal + 5 tiros; botiquín 8 sal; día de
bodega 1 sal. El flete sube con la crecida y con el paso.

### 7.2 La feria de paso

Cada cuarenta días, en un mercado neutral, se suspende el conflicto por
costumbre: se entra sin arma larga, se compra, se arregla deuda y se concierta
matrimonio. Los Salineros cobran el puesto; la Contaduría cobra el sello; la
Procesión cobra la bendición. El que roba en feria no pierde la mano: pierde el
paso, que es peor.

### 7.3 Quién compra qué

| facción | vende | compra |
|---|---|---|
| Procesión | reliquias, oficios, cera | grano, sal, clavos, tela morada |
| Cortocircuito | reparación, batería, alcohol | chatarra, cable, azufre |
| Barra | seguridad, cerveza, camisetas | tela, pintura, comida |
| Faros | luz, frío, carga | cobre, carbón, repuestos |
| Salineros | sal, flete, crédito | todo lo que se pueda mover |
| Aguas | agua, pescado, flete | madera, sal, hierro |
| Terrazos | semilla, papa, lana | sal, herramienta, medicina |
| Contaduría | legalidad, registro, escolta | grano, papel, pólvora |
| Fundidores | herramienta, filo, remache | chatarra, carbón, cuero |
| Marea | concha, madera, medicina | sal, hierro, tela |
| Niebla | tratamiento, resina, tinte | sal, hierro, papel |
| Llano | ganado, caballo, cuero | sal, herramienta, medicina |

## 8. Conflicto central y asentamientos

### 8.1 La guerra de los ritos

Hay dos peleas y una está dentro de la otra.

1. **Quién paga la luz**: los Faros mantienen los nodos; la Contaduría los
   declara deuda pública; las comunidades dicen que el agua y el sol no se
   cobran. Es la pelea por la infraestructura.
2. **Quién hereda el rito**: la Procesión y la Barra se disputan el mismo gesto
   —la procesión, el cántico, la tribuna— sobre las ruinas de la misma ciudad.
   La Contaduría quiere convertir el rito en registro; los Cortocircuito quieren
   quemar el registro.

La Mancha es el reloj: sube por los valles y obliga a elegir entre cuarentena
(Contaduría), penitencia (Procesión), aislamiento (Terrazos) o huida (todos).
Nadie sabe si se detiene.

### 8.2 Tipos de asentamiento

| id | nombre | qué es | quién lo construye |
|---|---|---|---|
| `bateria` | Batería | posta de luz y frío con banco de baterías y defensa | Faros |
| `puerto` | Puerto | muelle, aduana, flete, taberna | Salineros, Aguas, Marea |
| `hacienda` | Hacienda | casa grande con corral, cerca y patrón | Terrazos, Llano, Contaduría |
| `vega` | Vega | caserío de ribera con compuerta y cultivo | Aguas |
| `mercado_de_paso` | Mercado de paso | feria neutral de trueque y arreglo | Salineros |
| `salina` | Salina | evaporación de sal, almacén y guardia | Salineros |
| `mirador` | Mirador | puesto de vigía y señal en altura | Terrazos, Llano, Contaduría |
| `ruina_habitada` | Ruina habitada | infraestructura vieja okupada, con riesgo | Fundidores, Contaduría, bandas |

## 9. Cómo se conecta el resto del mundo con los datos medidos

### 9.1 Regiones y coordenadas

`world_positions.json` trae 403 colocaciones, 172 pueblos con posición medida
(275 con posición de referencia, 73 sin ninguna), 624 zonas y 15.580 edificios.
La unidad es **0,1 m** y el mapa mide ±150.000 u (≈30 km de lado). El mundo
`base` es la referencia coherente; los mods son mapas alternativos y no se
mezclan.

La capa de tema no reescribe coordenadas: asigna a cada región una **caja** del
mapa (pendiente) para que un pueblo medido caiga en la región correcta. La
asignación debe ser una tabla explícita y auditable, no una heurística de
distancia: si un pueblo no cae en ninguna caja, queda "frontera" y se revisa.

### 9.2 Topónimos y renombrado

`towns.json` conserva `id`, `strid` y `name` medidos. El nombre visible sale de
una tabla futura (`game/data/world_names.json`, no creada aquí) que se indexa
por `id`. Regla: **el id es la llave; el nombre medido nunca se pinta**.

Ejemplos de generación por región (revisar colisiones antes de fijarlos):

| región | ejemplos |
|---|---|
| caribe | Salobre, Punta Ceniza, El Boquerón, La Leva, Muelle Viejo |
| andina | Alto Yermo, La Escalera, Media Cuesta, El Derrumbe, Páramo Seco |
| magdalena | Vega de Humo, Brazo Muerto, Puerto Barro, La Compuerta, Playón Solo |
| pacifico | Marea Baja, El Esterón, Conchal de Ana, Lluvia Larga |
| llanos | Sabana Rala, El Rejón, Paso del Viento, Costa de Res |
| amazonia | Bajo Monte, Caño Oscuro, La Botica, Raudal Callado |

Ninguno de estos nombres está en el JSON todavía: son muestras de la regla.

### 9.3 Estado de mundo

`towns.json` guarda 297 condiciones crudas y `dialogue.json` referencia 152
`WORLD_EVENT_STATE` que solo existen en mods (0 en el juego base). El mundo
propio necesita su propio estado, con llaves de tema:

`luz_encendida`, `renta_pagada`, `paso_comprado`, `deuda_viva`,
`mancha_en_la_vega`, `tregua_de_feria`, `arco_quemado`, `procesion_en_curso`,
`turbina_en_marcha`, `compuerta_abierta`.

Son **temas**, no mecánicas: cuando exista el estado, las 49 condiciones
evaluables se conectarán por `needs` (`relation`, `player_money`, `town_level`,
`tag_mask`) sin tocar `dialogue.gd`.

### 9.4 Diálogo y texto

El repo no tiene texto de Kenshi y no lo va a tener. El grafo medido
(`dialogue.json`) aporta estructura; el guion colombiano vivirá en un fichero
aparte (`game/data/world_text.json`, no creado aquí) con una línea por nodo y
su variante por facción. `NpcTalk` seguirá devolviendo metadatos y será esa capa
la que ponga la frase.

## 10. Validación y qué falta

### 10.1 Comandos

```bat
python scripts\validate_theme.py
:: regiones: 6   facciones: 12   tipos de asentamiento: 8
:: colores: 48 (48 unicos)
:: relaciones: 66 pares
:: selftest: 18 negativos, 0 fallos
:: == TEMA OK == world_theme.json valido

re.cmd game -Test
:: 28 suites en verde (no se toca game/)
```

### 10.2 Qué está cerrado

- Tono, evento, calendario y las seis regiones con clima, recursos y peligros.
- 12 facciones con ethos, taboo, economía, equipo, doctrina, preset, relaciones,
  tags, silueta y símbolo; matriz completa y simétrica.
- Esquema validable para 32 facciones y cartera de 8 más para llegar a 20.
- Regla "facciones > razas" con `RACE` limitado a animales y máquinas.
- Tipos de asentamiento y reglas de comercio/trueque.
- Mapeo declarado a `factions.json`, `towns.json`, `squads.json` y
  `dialogue.json` sin tocar esos ficheros.

### 10.3 Qué falta

1. **Nombres visibles**: la tabla de 348 topónimos (`world_names.json`) y la
   revisión de colisiones.
2. **Cajas de región**: asignar coordenadas medidas a cada región y marcar las
   fronteras; sin eso no hay mapa propio.
3. **Estado de mundo**: llaves de §9.3 y su evaluación con `Dialogue.evaluate`.
4. **Guion**: texto propio por nodo y por facción; hoy solo hay arquetipos.
5. **Doctrina a motor**: llevada por el carril BA (§11): `aggression/block/feint/
   morale/retreat/group` sesgan `enemy_ai.gd`, `fighter.gd` y `ai_director.gd`.
   Falta el amago ejecutado, la moral de grupo y el gear a instancias.
6. **Equipo a instancias**: las clases y slots ya se declaran por etiqueta
   (`gear.weapon_classes` / `gear.armor_slots`, carril BA); falta elegir el id
   real de `weapons.json`/`armors.json` y su grada/calidad sin inventar stats.
7. **Animales y máquinas**: usar `race_stats.json` solo para ellos y decidir
   qué queda de la Pausa (perro, caballo, caimán, jaguar, autómata de servicio).
8. **Aprobación humana**: esta biblia es una propuesta; los nombres, los
   símbolos y el tono se validan con el dueño del proyecto antes de convertirse
   en contenido.

## 11. La doctrina en el motor (carril BA)

> `game/scripts/faction_profile.gd` (nuevo) + cambios en `fighter.gd`,
> `enemy_ai.gd` y `ai_director.gd`. Suite 31 (`test_faction_profile.gd`, 186
> checks) y detalle completo en `docs/m2-ia.md` §10. `world_theme.json` sigue
> siendo de SOLO LECTURA: el perfil es una capa de lectura por `id`.

Lo que ya está cerrado:

- **Una sola especie**: `Fighter.faction_id` manda sobre `race_id`. La sangre,
  los slots y el `skill_preset` salen del perfil; `race_stats.json` queda para
  animales y máquinas (`FactionProfile.creature_race`, 53 criaturas).
- **Doctrina aplicada**: agresividad → distancia de plantada; bloqueo → sesgo
  de la tirada; moral+retirada → umbrales de huida con histéresis; táctica de
  grupo → slots simultáneos, `standoff` y cooldown; amago → se publica en la
  decisión (todavía no se ejecuta).
- **Multiplicadores +-10 %**: fuerza = agresión, aguante = moral, velocidad =
  amago, sobre las stats EFECTIVAS. Las base de la plantilla no se tocan.
- **Slots por perfil**: 1 (medido) + extra del grupo: enjambre 3, línea/muro/
  carga 2, escuadra/asedio/emboscada 1. Un humano con facción ignora la raza.
- **Escuadras**: `AIDirector` acepta el id del tema y pide la plantilla a su
  homónima medida (§4.8); las tres aproximadas van marcadas `exact = false`.
- **Gear con clase**: cada etiqueta de arma/armadura declara su clase medida y
  su slot (`gear.weapon_classes` / `gear.armor_slots`), por nombre y PROVISIONAL.
- **Compatibilidad**: sin `faction_id` todo se comporta como antes (lo prueba
  la suite 31 y siguen verdes las 30 anteriores).

Qué falta (resumen; detalle en `docs/m2-ia.md` §10.6): cablear la arena a una
facción del tema, ejecutar el amago, moral de grupo con estado de mundo, elegir
los ids reales de `weapons.json`/`armors.json` para el gear, pasar la fuerza
efectiva a `Damage.hit` y persistir `faction_id` en el guardado.

Tabla de las 12 con su efecto mecánico (slots, umbral de retirada, sesgo de
bloqueo, amago, plantada y multiplicadores): `docs/m2-ia.md` §10.3.
