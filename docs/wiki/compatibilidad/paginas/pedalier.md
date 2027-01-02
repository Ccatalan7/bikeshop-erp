---
titulo: Motor (caja y eje)
resumen: cajas roscadas y press-fit, ancho de caja, ejes de biela y qué motor une cada combinación
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K18, K33, K38, K50]
claves_bici: [bottomBracketFamily, bbShellWidthMm, bbShellDiameterMm, spindleInterface]
claves_producto: [bb_shell_standard, includes_spindle, bb_shell_width_mm, spindle_interface, spindle_length_mm, required_spindle_length_mm, bb_shell_widths_mm, spindle_interface_accepted, spindle_designation]
revisado: 2027-01-01
---

# Motor (caja y eje)

## Lo esencial

- El motor debe calzar con la **caja del cuadro** (rosca o diámetro de
  prensa y ancho) y con el **volante**. Si trae eje, revisa la punta y el
  largo que pide el volante. Si no lo trae, revisa qué eje recibe [K18].
- Las muescas para herramienta orientan, pero también hay tazas que se
  enroscan entre sí en una caja lisa. Confirma la caja del cuadro [PT].
- La rosca inglesa (BSA) tiene el lado de la cadena con **rosca izquierda**; la
  italiana tiene los dos lados con rosca derecha [SB][PT].

## Cajas roscadas

| Estándar | Rosca | Ancho de caja | Notas |
|---|---|---|---|
| Inglesa / BSA / ISO | 1,37" × 24 TPI | 68, 73 (MTB), 83 (DH), 100 (fat) | la más común; lado cadena rosca izquierda |
| T47 | M47 × 1 mm | 68, 77 (ruta), 86 (ruta), 85,5 | lado cadena rosca izquierda |
| Italiana | 36 mm × 24 TPI | 70 | los dos lados rosca derecha |

[SB][PT][Taller para los anchos T47]

## Cajas press-fit (por diámetro, nombres de Park)

| Grupo | Diámetro de caja | Nombres comerciales | Ejes que admite |
|---|---|---|---|
| PF41 | 41 mm | BB86, BB89.5, BB92, BB107, BB121, BB132, Shimano Press-Fit | 24, 28,99, 30 mm, 22/24 |
| PF42 | 42 mm | BB30, BB30A, BBright Direct Fit | 24, 28,99, 30 mm |
| PF46 | 46 mm | PF30, PF30A, BB386EVO, OSBB, BBright Press Fit | 24, 28,99, 30 mm |
| 37 mm | 37 mm | BB90/BB95 (Trek), «española» (BMX) | según caja |
| Mid (BMX) | 41,2 mm | rodamiento directo | 19, 22 o 24 mm según versión [Fab] |
| Americana (Ashtabula) | 51,5 mm | bielas de una pieza | adaptadores para reducir |

[PT][SB] — Los ejes que admite son con el motor adecuado; el press-fit por sí
solo no define el eje.

## Ejes de biela

| Eje | Diámetro | Quién |
|---|---|---|
| Cuadrado JIS | cónico, 2° por cara | Shimano y la mayoría de bielas cuadradas |
| Cuadrado ISO | el mismo ángulo, termina más angosto | Campagnolo, europeas y pista NJS |
| Cuadrado JIS de perfil bajo | el mismo ángulo, cono más corto | algunos Dura-Ace antiguos |
| Octalink / ISIS | estriado | Shimano antiguo / varios |
| Hollowtech II | 24 mm | Shimano y muchas otras |
| GXP | 24 mm lado cadena, 22 mm el otro | SRAM antiguo |
| DUB | 28,99 mm | SRAM actual |
| BB30 / 30 mm | 30 mm | Cannondale, Race Face Cinch 30… |

Los tres cuadrados tienen **2° por cara**. Compara la sección de la punta, el
largo útil del cono y dónde asienta la biela. Al mezclarlos puede cambiar la
línea de cadena o topar el perno sin apretar la biela [SB]. En el taller
respetamos el perfil que pide el volante. Para cambiar una sola biela, revisa
aparte la orientación del cuadrado (cara o punta hacia el pedal) y que ambas
bielas queden opuestas [Taller].

## Trampas frecuentes

- Comprar «motor BB92» para una biela DUB: existe, pero hay que pedir **BB92
  para DUB**, no cualquiera.
- Dos ejes de igual largo pueden dejar el plato en distinta posición. El 3S y el
  3U miden 124,5 mm. El tramo derecho mide 37,5 y 40,5 mm respectivamente [SB].
- Si el motor sirve para cajas de 68 y 73 mm, usa los separadores que
  corresponden al ancho y al volante de esa bici [Fab].

## En Vinabike

- **Bici:** `bottomBracketFamily` (kernel V1); al confirmarla, `bbShellWidthMm`,
  `bbShellDiameterMm` (si es press-fit) y `spindleInterface`.
- **Motor** (`bottom_bracket`). `bb_shell_standard` identifica la caja.
  `includes_spindle` determina qué comparar. El ancho de caja y el largo de
  eje se eligen de sus respectivas listas de medidas.
  - **Con eje**, un ancho de caja (`bb_shell_width_mm`), la punta
    (`spindle_interface`) y el largo (`spindle_length_mm`). Contrasta estos dos
    últimos con `spindle_interface` y `required_spindle_length_mm` del volante.
  - **Sin eje**, las listas de anchos de caja (`bb_shell_widths_mm`) y de ejes
    admitidos (`spindle_interface_accepted`). Confirma la combinación y sus
    separadores en el manual. Dos listas no aprueban todos los cruces.
- **Eje suelto** (`bottom_bracket_axle`). Además de punta, largo y ancho de caja,
  `spindle_designation` identifica el eje. El saliente de cada lado y la
  orientación del cuadrado se verifican aparte.
- **Motor anterior**, apagado en taller. `_assessBottomBracketFamilyCompatibility`
  y `_assessBearingFamilyCompatibility` (rodamientos sueltos).

## Fuentes

- Park Tool, «Bottom Bracket Standards and Terminology» y «Bottom Bracket
  Identification».
- Sheldon Brown, crib sheets «Bottom Brackets, Threaded» y «Unthreaded Bottom
  Brackets», «Square Taper» y tabla de ejes.
- Éclat Mid y tabla SRAM DUB MTB, rev. K [Fab].
