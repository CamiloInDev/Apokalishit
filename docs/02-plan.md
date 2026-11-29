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
- [x] **Modelo low-poly** propio por script: 204 tris, 20 huesos, katana en
      `BoneAttachment3D` (`blender/make_m0_mannequin.py` → `.glb`)
- [x] Arena con el modelo (`arena_model.gd`, `re game -Play -Model`)
- [ ] Ajuste visual del modelo en pantalla (ejes/signos del brazo)
- [ ] Animación de hueso keyframeada propia en Blender (sustituir el arco de nodos)
- [ ] Test A/B ciego: ¿se siente Kenshi sin decirle al jugador qué es?

### Criterio de salida
Alguien que haya jugado Kenshi nota el feel sin que se lo digan. Si no,
ajustar con los datos, no a ojo.

## M1 — Fórmulas del motor (en paralelo a M0)

Lo que falta extraer, por orden de valor:

1. **Daño**: `cut/blunt/pierce` × armadura por zona × `power` × skill
   (`LOCATIONAL_DAMAGE`, `ARMOUR`, `STATS`, `CONSTANTS` ya están en CSV;
   falta la fórmula del exe)
2. **Bloqueo**: probabilidad y quién retrocede
3. **Selección de ataque**: pesos (`chance`), distancia (`attack distance`),
   skill gate (`min/max skill`)
4. **Escalado por stat**: `toughness`, `dexterity`, `strength`

Método: Ghidra MCP + validar los 771 símbolos candidatos; para lo que no
alcance, medición de caja negra (variando stats en juego y ajustando).

## M2 — Simulación sandbox

- Facciones, relaciones, escuadras (`factions.csv`, `AI_TASK`, `AI_PACKAGE`)
- Economía y comercio (`VENDOR_LIST`, precios)
- Heridas, KO, regeneración (`LOCATIONAL_DAMAGE`, `MedicalSystem`)

## M3 — Mundo propio

- Mapa colombiano post-apocalíptico (sin assets ni geometría de Kenshi)
- Población, spawns, eventos de mundo

## Riesgos conocidos

| Riesgo | Mitigación |
|---|---|
| Símbolos 1.0.65 no verificados | tratar como pistas; validar decompilando antes de usar |
| Fórmulas del motor lentas de extraer | caja negra: medir en juego y ajustar modelos |
| Feel ≠ datos | test A/B ciego en M0; iterar con números, no intuición |
| Scope explosivo (Kenshi es gigante) | M0 antes que cualquier mundo; matar M0 = matar el proyecto |
