# Kenshi — workspace de análisis

Ruta del juego registrada en `meta.json`. Binarios **no** copiados aquí.

## Build

| Campo | Valor |
|---|---|
| Ruta | `C:\Program Files (x86)\Steam\steamapps\common\Kenshi` |
| Ejecutable | `kenshi_x64.exe` (35 MB, PE32+ x64) |
| sha256 | `A596AB4E407C67B58599C54FFB32DC1BF2B64510CDEBD3FA9359EF05A576AEB1` |
| Motor | propio: OGRE (`OgreMain_x64.dll`) + PhysX + MyGUI |
| Compilador | MSVC 2010 (v16.00.40219), MFC 10 |
| `.text` | 22 MB (rva 0x1000–0x1672600) |
| PDB | no incluido (hay CodeView, pero sin símbolos) |

## Lo que trae la instalación (y cambia la estrategia)

1. **`forgotten construction set.exe`** — el editor oficial (FCS). Abre
   `data\gamedata.base` y todos los `.mod`; permite *ver* cada registro del juego
   con sus campos. Es la vía más rápida para entender mecánicas basadas en datos.
2. **`fcs.def`** (150 KB) — **esquema completo** de los tipos de registro, con
   nombres de campo, tipos, rangos y descripciones del propio autor. Prácticamente
   un diccionario de mecánicas: `AI_PACKAGE`, `AI_TASK`, stats, items, facciones…
3. **`fcs_enums.def`** — enums del juego (`InventorySound`, `BuildingSound`, …).
4. **`data\gamedata.base`** (4,4 MB) + `Dialogue.mod`, `rebirth.mod`,
   `Newwworld.mod` — datos serializados. Cabecera: tabla de strings + registros.
5. **`RE_Kenshi\RVAs\Steam_1.0.65.br`** — **no** está comprimido: 30.520 bytes =
   **7.630 RVAs `uint32`** de funciones del build 1.0.65, en orden fijo. Los
   nombres están en el código de RE_Kenshi; si se consigue esa lista, se pueden
   renombrar 7.630 funciones en Ghidra de golpe.
6. **`RE_Kenshi\`** — framework de mods con hooks; su código público documenta
   firmas de funciones internas del juego.

## Plan de ataque (por costo/beneficio)

### Vía A — Datos (empezar aquí)
La mayoría de mecánicas de Kenshi (stats, combate, economía, facciones, IA,
diálogo) son **datos**, no código.

1. Abrir `forgotten construction set.exe` → cargar `gamedata.base` (sin mods).
2. Cruzar cada registro con `fcs.def` para saber qué significa cada campo.
3. Exportar/parsear `gamedata.base` para tener tablas propias:
   - formato: string table + registros; escribir parser en `dumps/`
   - objetivo: `items.csv`, `stats.csv`, `factions.csv`, `ai_packages.csv`
4. Ficha de mecánica a partir de la tabla + prueba en juego.

### Vía B — Símbolos de RE_Kenshi
1. Obtener la lista ordenada de nombres de RE_Kenshi (repo público).
2. Emparejar índice → RVA de `Steam_1.0.65.br`.
3. Generar script Ghidra (`scripts/ghidra/ApplySymbols.java`) que lea
   `nombres.tsv` y renombre funciones + cree labels.
4. Re-analizar y volcar con `DumpDecomp.java`: el pseudocódigo pasa de
   `FUN_1408f3760` a `Character::getStat`-style.

### Vía C — Ghidra / MCP (para lo que no esté en datos ni en RVAs)
- MCP `ghidra` ya apunta a `kenshi_x64.exe` (ver README del proyecto).
- Punto de entrada típico: buscar strings de UI/errores y seguir XREFs.
- Para comportamiento en vivo: x64dbg + Frida; el build no tiene anti-cheat.

## Preguntas candidatas (fichas a producir)

- [ ] Daño: fórmula de `cut` / `blunt` / `pierce` vs armadura por zona
- [ ] `toughness` / `strength` / `dexterity`: efecto real en combate
- [ ] Velocidad de ataque y recuperación (attack/block/dex)
- [ ] Heridas: umbrales de KO, sangrado, pérdida de miembros
- [ ] Economía: precios por facción/región, márgenes de venta
- [ ] IA: cómo se elige un `AI_TASK` (pesos, horas, señales)
- [ ] Pathfinding y "regiones" (`.path`, `globalPathing.path`)
- [ ] Carga de mundo: `.zone`, streaming, niveles

## Checklist

- [x] Triage de motor y binario
- [x] Workspace creado
- [x] MCP Ghidra conectado al ejecutable
- [x] `gamedata.base` parseado → tablas (9.399 registros, 67 tipos)
- [x] Animaciones OGRE → 564 con duración real
- [x] Combate → 44 técnicas con tiempos en segundos y eventos
- [x] RVAs → 771 de 7.630 con nombre (resto: otro build, requiere diff)
- [ ] Ficha de mecánica de daño vs armadura (siguiente)
- [ ] Prototipo que valide la ficha

Resultados: [`docs/kenshi-datos.md`](../../docs/kenshi-datos.md) y
[`docs/kenshi-combate.md`](../../docs/kenshi-combate.md).

## Notas

- `SentientSands_SDK.log` (318 MB) en la raíz no es del juego base: viene de un
  mod/SDK de terceros. Ignorar.
- `RE_Kenshi\Kenshi_x64.exe` es una copia parcheada por el mod; **no** analizar
  esa para mecánicas base.
