# 02 — Plan de desarrollo

Decisión cerrada el 2026-11-28.

## Stack

| Capa | Elección | Por qué |
|---|---|---|
| Motor | **Godot 4.x** | iteración rápida; `AnimationTree` encaja con las líneas de tiempo medidas; MIT |
| Gameplay | **GDScript** | velocidad de prototipado |
| Simulación pesada | **C#** (fase M2) | resolución de combate y IA por lotes |
| Tooling de extracción | **Python** (ya funciona) | `scripts/*` del proyecto |
| Datos de juego | **JSON data-driven** | copia la arquitectura de Kenshi: contenido = tablas |

No se reutilizan assets, modelos ni animaciones de Kenshi: lo que se copia es
**el diseño medido** (tiempos, ventanas, pesos, fórmulas) y las animaciones se
recrean con rigs propios siguiendo esas medidas.

## M0 — Feel del combate (2–4 semanas) ← ACTUAL

Objetivo: dos luchadores low-poly, una katana, y que "se sienta Kenshi".

### Especificación de una técnica (de `combat_timings.csv`)

```
ESTADO      fases del golpe, con los tiempos extraidos
windup      0 -> hesitate_s      (el arma sube)
hesitate    hesitate_s           (ventana de feint: aqui puede desistir)
swing       hesitate_s -> impact_s
impact      impact_s             (hit-stop ~80-120 ms, sangre, sonido)
clash       blocked_impact_s     (si el rival bloquea: chispa + retroceso)
recovery    -> playback_s
cancel      a partir de acceptable_end_s
eventos     al % exacto medido (Attack@55%, Footstep@...)
```

### Tareas

- [x] Proyecto Godot 4.7 + carpeta `game/` en el repo
- [x] `combat.json` cargado en runtime (generado desde el CSV)
- [x] Máquina de estados de golpe con las fases y ventanas medidas
- [x] Test headless: 12 comprobaciones contra los tiempos medidos (`re game -Test`)
- [x] Hit-stop en impacto (100 ms)
- [x] Bloqueo con `blocked frame` + retroceso de ambos
- [x] Combo de 2 golpes (`num techniques`, p. ej. `Downward combo`)
- [x] Rig articulado provisional (hombro–codo–mano) mueve el arma por las fases
- [x] Elección de técnica por pesos (`chance` + categoría de arma + skill)
- [x] Blender 5.2.5 LTS + addon MCP instalado y habilitado
- [x] **Retiming**: mapa de tiempos `src_marks → dst_marks` que remapea y recorta
      cualquier `Animation`; testeado con las 44 técnicas (`test_retiming.gd`)
- [x] **Modelo low-poly** propio por script: maniquí v2 de 1.848 tris, 20 huesos,
      katana y ropa, en `BoneAttachment3D` (`blender/make_m0_mannequin.py` → `.glb`)
- [x] Arena con el modelo (`arena_model.gd`, `re game -Play -Model`)
- [x] Ajuste visual del modelo en pantalla (ejes/signos resueltos; `test_arm.gd`)
- [x] **Clip de hueso propio** (12 tracks: brazo, torso, piernas, yaw y cadera)
      retimeado, con pico de amago al 55 % del hesitate y pies plantados
      (`bone_clip.gd`, 78 checks); autoría en Blender queda como opción
- [x] **Referencia medida**: 564 animaciones / 997k keyframes de Kenshi
      (`ogre_keyframes.py`), 14 clips de katana volcados y comparados
- [x] **Mods de animación**: 42 esqueletos, 2.579 filas, 821 nombres nuevos; el
      impacto visual real cae al 47–63 %, no al 77 % del FCS (`docs/anim-mods.md`)
- [x] **Retarget**: clip de MCA a nuestro rig (19/20 huesos, arcos y tiempos
      exactos); solo referencia, no se hornea (`docs/anim-retarget.md`)
- [x] **Segundo clip propio** lateral (`kiriharai`) a partir de las medidas, sin
      copiar la animación del mod (carril W; 75 checks, arco 0.75 m)
- [x] **Selector de clip** por técnica en arena y A/B: 14 laterales (AA, 89 checks)
- [x] **Tercer clip** descendente: 26/14/42 de 82 técnicas (AF, 90 checks)
- [x] **Mallas de referencia**: parser OGRE propio (554 mallas): katana real
      1.18–1.27 m, hoja 4.3–4.7 cm, guarda 10–11 cm (`docs/anim-mesh.md`)
- [x] **Comparación numérica** de los 3 clips vs la referencia (78 checks);
      sagital 1.39 marcas / 4.53 curva y 6 deltas duros en total
      (`docs/m0-comparacion.md`)
- [x] **Clips distintos**: sagital, lateral, descendente, pesado, `bigchop` y
      combo (6 animaciones propias, 13 tracks, 2 picos en el combo),
      **cableados al selector** por técnica (42/17/14/2/4/3 de 82)
- [x] **Clips densos**: 5 bases reconstruidas desde la medida (12-20 claves,
      ≤4.5° en las marcas, 60-81 % menos claves que el volcado) y cableadas al
      selector; sin volcado local cae al clip de 5 poses
- [x] **Katana del maniquí** a escala real: 1.246 m, hoja 0.968 m, guarda
      0.110 m, 152 tris (carril AH)
- **Arnés del test A/B ciego v2** (etiqueta/orden desacoplados, "eran
      iguales", análisis binomial)
- [x] **A/B ciego ejecutado**: 18 pares, 9/9, p=1.0; el tiempo solo no se
      percibe con un clip genérico → biblioteca de clips distintos
- [x] **A/B autoexplicativo**: instrucciones, progreso, repetir y resumen con
      p-valor en pantalla (`docs/m0-ab-como-votar.md`)
- [x] **Pruebas de aceptación** con presupuesto: fidelidad ≤5°, soak de 90 s y
      CPU de los clips (`docs/testing-aceptacion.md`)
- [ ] **Biblioteca de clips** por animación base (BE/BF/BG) y repetir el A/B
      con clips distintos: falta el voto humano
- [ ] Pasar el test A/B ciego con el clip v2 (desvíos ya en 2.4°/5.3°/9.5°)

### Criterio de salida

Alguien que haya jugado Kenshi nota el feel sin que se lo digan. Si no,
ajustar con los datos, no a ojo.

## M1 — Fórmulas del motor (en paralelo a M0)

Lo que falta extraer, por orden de valor:

1. **Daño**: `cut/blunt/pierce` × armadura por zona × `power` × skill.
   - [x] Constantes medidas (`type_27`) y esqueleto `damage.gd`.
   - [x] Equipo volcado: 48 armas y 144 armaduras con mods, exportador y
         validador (`game/data/weapons.json`, `armors.json`).
   - [x] Estructura confirmada en Ghidra (`docs/m1-formula-ghidra.md`): 0.75 al
         cargar (topes 15/75), corte por skill, contundente por fuerza,
         armadura 0..0.9/0..0.8, perforante multiplica.
   - [x] Tabla clase × material y `reach = 0.05 × length` integradas
         (`docs/m1-formula-ghidra-2.md`); katana 15 → 3.5 contra plate.
   - [x] Gradas de arma: 10 fabricantes y 29 modelos/materiales con mods de
         precio, peso y daño (`game/data/weapon_grades.json`).
   - [x] Instancias tipo × fabricante × modelo, con `strength_required`
         recalculado y consumidas por `Damage` (`game/scripts/equipment.gd`).
   - [x] Calidad de armadura 0–100 por instancia (`armor_grades.json`, 133 checks).
  - [x] Equipo instanciado en el luchador (arma con grada, armadura con calidad;
        124 checks).
   - [x] Mods del workshop: 74 `.mod`, 288 técnicas, 42 armas y 6.309 armaduras
         extraídas (`docs/mods-fcs.md`); Nitoryu aporta 38 técnicas usables ya.
   - [ ] Tabla clase × material → resistencia (Ghidra, segunda pasada), escala
         de `reach` y `weapon_base`/`mul_char` medidos.
2. **Bloqueo**: probabilidad y quién retrocede (hoy `damage.gd` tiene una
   hipótesis; el carril F busca la fórmula).
3. **Selección de ataque**: pesos (`chance`), distancia (`attack distance`),
   skill gate (`min/max skill`); el catálogo `docs/mecanicas-catalogo.md` marca
   `chance=1.0` en 37/44 técnicas, así que el selector real usa más factores.
4. **Escalado por stat**: `toughness`, `dexterity`, `strength`; el carril G
   extrae las 62 plantillas `STATS` y las 33 skills.

Método: Ghidra MCP + validar los 771 símbolos candidatos; para lo que no
alcance, medición de caja negra (variando stats en juego y ajustando).

## M2 — Simulación sandbox

- Facciones, relaciones, escuadras (`factions.csv`, `AI_TASK`, `AI_PACKAGE`)
  - [x] Volcado completo: 103 facciones, 967 escuadras, 220 paquetes y 202
        relaciones, con validador y modelo `faction.gd` (`docs/m2-facciones.md`).
  - [x] Árbitro de IA: composición, líder, `attack_slots` medidos (1 + racial)
        y topes 10/30 (`game/scripts/ai_director.gd`, 133 checks).
  - [x] IA de enemigo: approach/attack/block/retreat (`enemy_ai.gd`, 94 checks).
  - [ ] Tabla de enums de `AI_TASK`, estado de mundo y árbitro de ataque.
- Economía y comercio (`VENDOR_LIST`, precios)
  - [x] Volcado: 541 items, 159 listas, 327 tiendas y 21 grupos de loot; precio
        con margen medido y supuestos marcados (`docs/m2-economia.md`).
  - [x] Botín al caer en la arena: tier por rol, una tirada, HUD y reset (68 checks).
  - [x] Inventario y recogida: botín a inventario, equipar y serializar (155 checks).
  - [x] Guardado/carga v2: equipo, inventario, mundo y estado de combate, con
        migración v1→v2 (351 checks).
- Heridas, KO, regeneración (`LOCATIONAL_DAMAGE`, `MedicalSystem`)
  - [x] Vida por zona, efectos y stun/KO en el prototipo (provisional).
  - [x] Armadura por piezas: 5 slots, una pieza por parte por cobertura (94 checks).
  - [x] Arena 1 vs N: escuadra del árbitro, slots y rotación al KO (51 checks).
  - [x] Simulador de balance: TTK 17 golpes / 45 s; KO 56 % sangre / 40 % órgano
        / 4 % vida / 0 % stun (`docs/m2-balance.md`).
  - [x] KO por sangre: 150 humano, umbral −25, 75 s + heridas (`fighter.gd`).
  - [x] Tratamientos: venda/botiquín (sangrado y partes), tecla `H` (121 checks).

## M3 — Mundo propio

- Mapa colombiano post-apocalíptico (sin assets ni geometría de Kenshi)
- Población, spawns, eventos de mundo
  - [x] Pueblos y guarniciones medidos: 348 pueblos, 151 con guarnición
        (`docs/m3-mundo.md`, 139 checks). Faltan coordenadas y estado de mundo.
  - [x] Diálogo/acciones: 1.904 diálogos y 22.828 líneas sin texto
        (`docs/m3-dialogo.md`, 135 checks).
  - [x] Coordenadas: 403 colocaciones y 15.580 edificios (`docs/m3-mapa.md`).
  - [x] Regiones: 6 regiones, 275 pueblos y 624 zonas asignados
        (`docs/m3-regiones.md`).
  - [x] Texto colombiano: 504 líneas originales por facción y contexto
        (`docs/m3-texto.md`); falta cablearlo.
  - [x] Topónimos: 348/348 pueblos + 34 en reserva (`docs/m3-nombres.md`).
  - [x] Saludo NPC con el grafo medido y opciones en HUD, sin texto (130 checks).
  - [x] Enums de diálogo: 81 condiciones y 60 acciones (151/151 con nombre);
        49/81 evaluables con `world_state`.
  - [x] Efectos de diálogo: relación, dinero, items, lock y fin (131 checks).
  - [x] Mundo colombiano serio: La Pausa, 6 regiones y 12 facciones
        (`docs/m3-colombia.md`); **facciones > razas**.
  - [x] Facciones en combate: doctrina + ±10 % (Velados no retroceden,
        Tóxicos huyen; 186 checks).

## Riesgos conocidos

| Riesgo | Mitigación |
|---|---|
| Símbolos 1.0.65 no verificados | tratar como pistas; validar decompilando antes de usar |
| Fórmulas del motor lentas de extraer | caja negra: medir en juego y ajustar modelos |
| Feel ≠ datos | test A/B ciego en M0; iterar con números, no intuición |
| Scope explosivo (Kenshi es gigante) | M0 antes que cualquier mundo; matar M0 = matar el proyecto |
