# 01 — Marco legal (contexto colombiano)

> Esto es orientación práctica, **no asesoría jurídica**. Antes de publicar algo
> derivado del análisis, consulta a un abogado de propiedad intelectual.

## Lo que sí es el proyecto

- Estudiar **tu propia copia** de un juego para entender sus **mecánicas**.
- Documentar reglas, fórmulas, curvas y valores en texto propio.
- Reimplementar esas mecánicas desde cero, con arte, código y contenido propios.
- Citar capturas o cifras concretas con fines de análisis/crítica.

Las mecánicas de juego (reglas, sistemas, баланс) **no son objeto de derecho de
autor**. Lo protegido es la **expresión**: código, arte, música, textos, personajes,
niveles concretos. "Inspirarse en el bucle de un juego" es lo normal en la industria.

## Lo que el proyecto NO hace (y no se debe hacer)

| Acción | Por qué no |
|---|---|
| Distribuir assets, código o datos extraídos | Reproducción/comunicación pública de obra ajena |
| Publicar el juego desbloqueado o "crackeado" | Vulnera TPM y el contrato; delito en varios supuestos |
| Saltar DRM / anti-cheat | Colombia protege las medidas tecnológicas (Ley 1915/2018) |
| Usar el análisis para engañar anti-cheat en multijugador | Daño a terceros + términos de servicio |
| Vender un "clon" con los mismos assets/niveles | Infracción directa |

## Normas relevantes (Colombia)

- **Ley 23 de 1982** — régimen general de derecho de autor. El software se protege
  como obra literaria (ver también **Decisión Andina 351 de 1993**, art. 3).
- **Ley 1915 de 2018** — actualiza el régimen: amplía la protección de **medidas
  tecnológicas de protección (TPM)** y de la **información de gestión de derechos**.
  Circunvenir DRM sin autorización queda expresamente cubierto.
- **Ley 1273 de 2009** — delitos informáticos: acceso abusivo a sistemas
  (art. 269A), interceptación de datos, daño informático. Aplica si se accede a
  servidores ajenos, no a tu copia local.
- **Decreto 1360 de 2013** — registro de software ante la DNDA (relevante si vas a
  registrar tu reimplementación).
- **Cláusulas EULA/Steam SSA** — contractualmente suelen prohibir ingeniería inversa.
  Incumplir un contrato no es lo mismo que infringir copyright, pero sí expone a
  suspensión de cuenta y a reclamaciones civiles.

## Diferencia clave con la UE

La Directiva 2009/24/CE (art. 6) permite la descompilación para **interoperabilidad**
bajo condiciones. Colombia **no** tiene una excepción equivalente y específica para
software, así que aquí el margen es más estrecho: el análisis se apoya en el uso
privado/estudio y en que las mecánicas no son protegibles, no en una excepción legal
de descompilación.

## Reglas operativas del repo

1. Copia legal, local, solo lectura. Nada de cuentas ajenas ni de servidores.
2. Nunca subir binarios, dumps ni assets al repositorio (`.gitignore` ya lo bloquea).
3. Las fichas describen **comportamiento observable**, no transcriben código.
4. Si el juego tiene anti-cheat o DRM activo: se documenta la mecánica por
   observación (caja negra) y se para el análisis estático.
5. Antes de publicar: revisar que no haya nombres de personajes, arte ni textos
   reconocibles del original.

## Referencias

- Ley 23 de 1982 (texto consolidado, Secretaría del Senado).
- Ley 1915 de 2018.
- Decisión Andina 351 de 1993 (Régimen Común sobre Derecho de Autor).
- Ley 1273 de 2009 (Delitos informáticos).
- Steam Subscriber Agreement, sección de licencia de contenido.
