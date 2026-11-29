# Colombian Post-Apocalñlipse

Proyecto de **R.E.A. (Reverse Engineering Anything)** orientado a un objetivo concreto:
**entender y extraer las mecánicas** de un juego de Steam para reimplementarlas por
diseño propio — no copiar código, assets ni contenido.

> Regla del proyecto: lo que se lleva al final no son binarios ni assets del juego,
> son **fichas de mecánicas** (variables, fórmulas, curvas, estados) que cualquiera
> pueda reimplementar sin tocar el original.

---

## Estructura

```
colombian postaapocalñlipse/
├── scripts/
│   ├── Get-Tools.ps1      # descarga/instala el toolkit (idempotente)
│   ├── Invoke-Env.ps1     # activa PATH + JAVA_HOME + venv en la sesión
│   ├── detect.ps1         # triage: ¿qué motor usa este juego?
│   ├── peinfo.py          # cabeceras PE sin dependencias
│   ├── New-Target.ps1     # crea el workspace de un juego nuevo
│   └── ghidra/            # scripts de Ghidra (volcado de pseudocódigo)
├── tools/                 # binarios de terceros (no versionado)
├── re/                    # un workspace por juego analizado
│   └── _template/
├── game/                 # proyecto Godot 4 (M0: feel del combate; M1: equipo/dano)
│   ├── data/combat.json  # 44 tecnicas con fases en segundos
│   ├── data/weapons.json # 19 armas (15 jugables)
│   ├── data/armors.json  # 94 armaduras/ropa
│   ├── data/constants.json # constantes de combate medidas (type_27)
│   └── scripts/          # bone_clip, retiming, damage, arena, tests
├── blender/              # generador del maniqui + .blend
├── docs/
│   ├── 00-metodologia.md  # pipeline de 6 fases
│   ├── 01-marco-legal.md  # qué se puede y qué no (contexto CO)
│   ├── 02-plan.md         # motor, lenguajes, hitos M0-M3
│   ├── agentes.md         # contrato de carriles entre agentes
│   ├── m1-equipo.md       # armas y armaduras: esquema y regeneracion
│   ├── m1-dano.md         # modelo de dano (constantes medidas + hipotesis)
│   ├── plantilla-mecanicas.md
│   ├── kenshi-datos.md
│   └── kenshi-combate.md
├── notes/                 # bitácora, ideas, hallazgos sueltos
├── requirements.txt
└── .venv/                 # entorno Python (no versionado)
```

## Quickstart

```bat
cd "%USERPROFILE%\Desktop\colombian postaapocalñlipse"

re env                                  :: PowerShell con entorno (JAVA_HOME, PATH, venv)
re detect "C:\...\steamapps\common\MI JUEGO"
re new-target -Name "MiJuego" -GamePath "C:\...\MiJuego"
re get-tools                            :: verificar / reinstalar toolkit
```

`re` es un lanzador `.cmd` que evita la política de ejecución de PowerShell
sin cambiar ninguna configuración del equipo.

> **Ghidra y el JDK 25 viven en `%USERPROFILE%\rea-tools`** (ruta ASCII), porque
> Ghidra no funciona desde rutas con `ñ`: Java corrompe el classpath. Dentro de
> `tools/` quedan *junctions* para que todo siga visible desde el proyecto.

## Pipeline (resumen)

1. **Triage** — motor, arquitectura, protección (`detect.ps1` + DIE).
2. **Superficie** — símbolos disponibles: `.NET`/Mono, IL2CPP, UE reflection, PDB.
3. **Mecánicas** — localizar sistemas jugables (movimiento, combate, economía).
4. **Medición** — valores y fórmulas (memoria en vivo, breakpoints, data files).
5. **Ficha** — documentar cada mecánica de forma independiente del binario.
6. **Reimplementación** — prototipo propio que valide la ficha.

Detalle en [`docs/00-metodologia.md`](docs/00-metodologia.md).

## Toolkit

| Herramienta | Uso en este proyecto |
|---|---|
| **Ghidra 12.2** | Decompilar el ejecutable y las libs nativas |
| **Detect It Easy** | Saber si es Unity/UE/custom, empaquetado, ofuscado |
| **Il2CppDumper** | Recuperar tipos y métodos de Unity IL2CPP |
| **AssetRipper** | Ver la estructura de datos de un juego Unity |
| **FModel** | Navegar `.pak`/`.utoc` de Unreal Engine |
| **x64dbg** | Depurar en vivo, breakpoints, leer memoria |
| **Cutter/Rizin** | Análisis rápido y scripting |
| **FLOSS** | Strings ofuscados (nombres de sistemas, claves de config) |
| **Godot 4.7** | Motor del juego (M0: combate) |
| **Blender 5.2 + MCP** | Modelado/rig del humanoide low-poly, controlado por el agente |

## Retomar en otro cliente (Claude Code, etc.)

El proyecto es portable: `.mcp.json` (Blender + Ghidra) y `CLAUDE.md` (contexto
completo) viven en la raíz. Checklist detallado en
[`docs/03-retomar.md`](docs/03-retomar.md).

## Legal — leer antes de tocar nada

Analizar tu propia copia para estudiar mecánicas es distinto de saltarse DRM,
piratear o redistribuir contenido. El proyecto **no** cubre: crackear, evadir
anti-cheat, ni publicar assets/código extraídos. Ver
[`docs/01-marco-legal.md`](docs/01-marco-legal.md).

## MCP de Ghidra (servidor compartido)

`pyghidra-mcp` corre **una sola vez** como servidor HTTP en
`http://127.0.0.1:8765/mcp` sobre el proyecto de **Kenshi**; los clientes
(OpenCode, Claude Code) se conectan a esa URL. No se lanza uno por sesión: el
proyecto usa lock exclusivo y dos procesos se mataban entre sí.

| | |
|---|---|
| Binario | `C:\Program Files (x86)\Steam\steamapps\common\Kenshi\kenshi_x64.exe` |
| Proyecto | `%USERPROFILE%\rea-tools\ghidra-projects\kenshi` |
| Endpoint | `http://127.0.0.1:8765/mcp` |
| Arranque | `re ghidra-up` (y solo al iniciar sesión: `Startup\ghidra-mcp.vbs`) |
| Herramientas | `decompile_function`, `search_strings`, `list_imports`, `gen_callgraph`, `disassemble`, `import_binary`… |

Con eso el agente decompila y busca dentro del juego sin abrir la GUI.
Cambiar de binario = `import_binary` sobre el servidor vivo (o borrar el
proyecto y reiniciar). Verificar con `re ghidra-status`.

## Estado

- [x] Carpeta y estructura del proyecto
- [x] Toolkit descargado y verificado
- [x] Entorno Python
- [x] Juego objetivo: **Kenshi** (motor propio OGRE, `kenshi_x64.exe`)
- [x] Triage del motor y del binario
- [x] MCP Ghidra conectado
- [x] Parser de datos: 9.399 registros, 67 tipos → CSV/JSONL
- [x] Animaciones: 564 con duración real (`.skeleton`)
- [x] Combate: 44 técnicas con tiempos en segundos y eventos
- [x] Símbolos: 771 candidatos de 7.630 RVAs (resto exige diff de builds)
- [x] M0: máquina de estados, selector por pesos, arena, retiming medido
- [x] M0: clip de hueso propio (9 tracks) y test A/B ciego
- [x] M1: equipo (19 armas, 94 armaduras) con exportador y validador
- [x] M1: esqueleto de daño con constantes medidas (fórmula por confirmar)
- [x] M1: skills, plantillas de stats y razas extraídas (sin conectar aún)
- [ ] M1: tabla clase×material, escala de reach y fórmula confirmada en Ghidra
- [ ] M0: pasar el test A/B ciego (necesita ojos humanos)

Detalle en [`docs/kenshi-datos.md`](docs/kenshi-datos.md) y
[`docs/kenshi-combate.md`](docs/kenshi-combate.md).

Detalle del objetivo en [`re/kenshi/README.md`](re/kenshi/README.md).
