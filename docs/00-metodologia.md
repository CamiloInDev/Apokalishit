# 00 — Metodología

Objetivo: pasar de "no sé cómo funciona este juego" a "tengo fichas de sus mecánicas
que puedo reimplementar". El binario es la fuente de verdad; la ficha es el entregable.

---

## Fase 0 — Preparación

1. Copia legal del juego instalada (Steam). **No** se copia a este repo.
2. Anotar build: `meta.json` guarda ruta, fecha y, si se puede, App ID / depot.
3. Ejecutarlo un rato y **anotar a mano** lo que se quiere entender:
   - ¿Qué mecánica? (ej. "el daño por caída", "la economía de munición")
   - ¿Qué se observa? (números, tiempos, comportamientos)
   - ¿Qué hipótesis hay? (lineal, exponencial, con tope)

> La observación previa ahorra horas de desensamblado. Sin pregunta concreta,
> no hay punto de entrada.

## Fase 1 — Triage

```powershell
.\scripts\detect.ps1 "C:\...\Juego" -RunDIE
```

Determina motor y **superficie** disponible:

| Motor | Qué se puede recuperar | Herramienta |
|---|---|---|
| Unity + Mono | Nombres de clases/campos y casi todo el C# (`Assembly-CSharp.dll`) | dnSpy / dnfile |
| Unity + IL2CPP | Tipos, campos y firmas (sin cuerpo); cuerpos en `GameAssembly.dll` | Il2CppDumper + Ghidra |
| Unreal | Reflection: nombres de clases/funciones/propiedades; Blueprints en assets | FModel + Ghidra |
| GameMaker | Todo el GML compilado y las variables globales | UndertaleModTool |
| Godot | `.pck` con escenas y scripts (GDScript compilado) | gdsdecomp |
| Ren'Py | Scripts `.rpyc` → `.rpy` casi literal | unrpa + decompiler |
| Propio / nativo | Strings, imports, RTTI, y comportamiento en vivo | Ghidra + x64dbg + FLOSS |

Si el ejecutable está empaquetado (VMProtect, Themida, Enigma): DIE lo dice.
Ahí conviene atacar **datos** (configs, saves, assets) en vez de código.

## Fase 2 — Superficie de símbolos

Objetivo: conseguir **nombres**. Un símbolo llamado `ApplyFallDamage` vale más que
10 horas de lectura de ensamblador.

- **Unity IL2CPP**
  ```powershell
  .\tools\Il2CppDumper\Il2CppDumper.exe .\GameAssembly.dll .\Juego_Data\il2cpp_data\Metadata\global-metadata.dat .\re\<slug>\dumps
  ```
  Salida: `dump.cs` (todas las clases y firmas), `script.json` (direcciones RVA),
  `il2cpp.h`. `dump.cs` se lee como documentación del juego.

- **Unity Mono**: abrir `*_Data\Managed\Assembly-CSharp.dll` con dnSpy/dnfile.

- **Unreal**: FModel → `AES key` si el `.pak` está cifrado (se obtiene del propio
  binario o de la config, nunca de terceros). Nombres de clases y `Blueprint` dan
  el mapa del gameplay.

- **Nativo**: FLOSS para strings; luego Ghidra con `-import` y búsqueda de
  referencias a esos strings (`Ctrl+Shift+F`).

## Fase 3 — Localizar la mecánica

Rutas típicas, de más barata a más cara:

1. **Strings y UI**: textos de la interfaz ("Fall Damage", "Reload", "Stamina")
   apuntan directo al sistema. En Ghidra: buscar el string → XREFs → función.
2. **Nombres de símbolos** (fase 2): filtrar `dump.cs` por palabras clave
   (`Damage`, `Speed`, `Cost`, `Cooldown`, `Tick`, `Clamp`, `Lerp`).
3. **Datos**: `ScriptableObject`/`DataTable`/JSON con los valores de tuning.
   Muchas mecánicas son solo una tabla; no hace falta descompilar nada.
4. **Vivo**: cambiar un valor en memoria y ver el efecto (ver fase 4).

## Fase 4 — Medir

Tres formas de obtener el número real:

### a) Estático (preferido si hay símbolos)
Leer la constante o la tabla. En Ghidra, `Decompile` de la función y anotar:
- constantes flotantes (`0x3F800000` = 1.0f, `0x42C80000` = 100.0f)
- estructuras de config (`g_config` + offset)
- curvas (`AnimationCurve`, `UCurveFloat`) → exportar los keyframes

### b) Dinámico (x64dbg / Frida)
- Breakpoint en la función (RVA del `script.json` + base del módulo).
- Leer argumentos y `this`; anotar fórmula.
- Frida para hooks repetibles y logging:
  ```js
  const base = Module.getBaseAddress('GameAssembly.dll');
  Interceptor.attach(base.add(0x1A2B3C), {
    onEnter(args) { console.log('dmg args', args[0].toInt32(), args[1].toInt32()); }
  });
  ```
  (Las direcciones cambian con cada build: siempre RVA + base en runtime.)

### c) Experimental (caja negra)
Cuando el código está protegido: variar una entrada, medir la salida, ajustar.
- 10–20 muestras por variable.
- Ajustar modelo (lineal, potencial, logístico) en una hoja de cálculo o Python.
- Documentar el error residual: una mecánica "aproximada" sigue siendo útil.

## Fase 5 — Ficha (el entregable)

Cada mecánica se documenta en `re/<slug>/MECANICAS.md` con la plantilla de
`docs/plantilla-mecanicas.md`. Regla: **la ficha no debe citar direcciones ni
código del juego como receta**, solo como evidencia. Si alguien sin el binario
puede reimplementar la mecánica leyendo la ficha, está bien hecha.

## Fase 6 — Validar reimplementando

Prototipo mínimo (1–2 días) que reproduzca la mecánica con los valores medidos.
Si el comportamiento coincide con el original en los casos límite, la ficha es
correcta. Si no, volver a fase 4 con una hipótesis mejor.

---

## Reglas de trabajo

- **Una pregunta por sesión.** Escribirla en `notes/BITACORA.md` antes de abrir Ghidra.
- **Anotar todo con dirección relativa (RVA), no absoluta**: el build cambia.
- **Nunca editar el juego instalado**: analizar copia de trabajo o solo lectura.
- **Versionar fichas, no binarios.**
- Si algo huele a DRM/anti-cheat: parar. No es parte del objetivo y cambia el
  terreno legal (ver `01-marco-legal.md`).

## Anti-patrones

- Empezar por Ghidra sin haber jugado y sin pregunta concreta.
- Confundir "no encuentro la función" con "está ofuscado".
- Documentar offsets sin build ID.
- Copiar bloques de pseudocódigo a la ficha: envejece mal y sobra.
