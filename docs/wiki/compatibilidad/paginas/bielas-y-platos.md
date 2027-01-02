---
titulo: Bielas, platos y línea de cadena
resumen: BCD, montaje directo, plato mínimo, línea de cadena y la interfaz del eje de la biela
fuentes: [sheldon-brown, fabricantes]
k: [K12, K18, K22]
claves_bici: [spindleInterface, drivetrainConfig]
claves_producto: [chainring_teeth, chainring_mounting, chainline_mm, required_bottom_bracket, required_spindle_length_mm, spindle_length_mm, spindle_interface, crank_arm_length_mm, pedal_thread, chainring_mount_type, chainring_bcd_mm, chainring_bolt_pattern_symmetric, teeth_count, chainring_position, chain_width_family, fits_models]
revisado: 2027-01-01
---

# Bielas, platos y línea de cadena

## Lo esencial

- Para un plato apernado compara **círculo de hoyos (BCD)**, cantidad de
  pernos y distribución de los hoyos. Revisa también la posición del plato,
  su desplazamiento y la cadena que admite [K12][SB].
- El plato mínimo depende del patrón. El de turismo de 110 mm y cinco
  pernos admite 33 dientes [SB].
- Los platos de **montaje directo** (SRAM, Shimano 12 MTB, Race Face…) son de la
  generación y el estándar de esa biela; no hay BCD que comparar ([K12]).
- Comprueba también cómo se une el volante al eje del motor [K18].

## BCD más comunes

| BCD / pernos | Plato mínimo | Dónde |
|---|---|---|
| 130 / 5 | 38 | ruta doble y triple (exterior) |
| 135 / 5 | 39 | Campagnolo |
| 110 / 5 | 33 | patrón de turismo, cinco pernos equidistantes |
| 110 / 4 asimétrico | 34 | Shimano ruta 9000 / R8000 (platos pareados) |
| 144 / 5 | 41 | pista |
| 104 / 4 | 30 | MTB triple (exterior y medio), una velocidad |
| 64 / 4 | 22 | MTB triple (interior) |
| 96 / 4 asimétrico | 30 | Shimano MTB XT/SLX 11 |
| 94 / 4 y 120 / 4 | 30 / 36 | SRAM (X1, GX, NX; 2×10) |
| 94 / 5 | 29 | triple compacta (exterior) |
| 74 / 5 | 24 | triple de paseo (interior) |
| 58 / 5 | 20 | triple compacta (interior) |

[SB] — Confirma el patrón completo en la biela. Dos platos de 110 mm y cuatro
pernos asimétricos pueden tener los hoyos en posiciones distintas.

## Línea de cadena

| Uso | Línea de cadena (mm) |
|---|---|
| Pista, una velocidad, contrapedal | 40,5–42 |
| Ruta doble (Shimano) | 43,5 |
| Ruta triple (Shimano) | 45 |
| MTB triple / una velocidad MTB | 47,5–50 |
| MTB Boost 148, SRAM DUB MTB y MTB Wide | 52 o 55 según volante y plato [Fab] |
| Rohloff | 54–58 |
| Descenso (150) | 55 |
| Fatbike | 66–76 |

Las medidas de referencia [SB] se confirman con el cuadro y el volante.
En maza de 148 mm, para obtener una línea de 52 o 55 mm, respectivamente,
DUB MTB usa platos de 3 o 0 mm de desplazamiento y DUB MTB Wide de 6 o 3 mm [Fab].

## Otras medidas de la biela

- **Largo de biela.** Al reponer una sola, iguala el largo de la otra y
  revisa la orientación del cuadrado si corresponde. Al cambiar el par,
  comprueba la distancia al suelo y al pie [Taller].
- **Rosca del pedal**: 9/16" en bielas de tres piezas, 1/2" en bielas de una
  pieza (paseo y algunas infantiles) ([pedales-y-calas.md](pedales-y-calas.md)) [SB].
- **Protector de plato / cubrecadena**: va al BCD o a los pernos de esa biela.

## Trampas frecuentes

- Comprar un plato 110/5 para una biela 110/4 asimétrica de Shimano.
- Elegir un plato sólo porque dice «12» o «Boost» sin comprobar el
  desplazamiento que pide esa línea de cadena [Fab].
- Confundir 104/4 (exterior) con 64/4 (interior) en una biela triple MTB.

## En Vinabike

- **Volante** (`crankset`). `chainring_teeth` es texto, por ejemplo `42/34/24`.
  `chainring_mounting` indica la fijación y `required_bottom_bracket` el
  motor recomendado. Elige la línea de cadena de la lista de `chainline_mm`.
  Para cuadrado JIS, ISO o JIS de perfil bajo, Octalink e ISIS, compara
  `required_spindle_length_mm`
  con `spindle_length_mm` del motor con eje o del eje suelto.
- **Biela suelta y volante** comparten `spindle_interface`, `crank_arm_length_mm`
  y `pedal_thread`. El largo de biela se mide del centro del eje al centro
  del pedal. Tanto éste como el largo de eje se eligen de listas distintas.
- **Plato** (`chainring`). `chainring_mount_type` distingue cuatro o cinco
  pernos y los tipos de montaje directo. Con pernos revisa `chainring_bcd_mm`
  y `chainring_bolt_pattern_symmetric`. También figuran `teeth_count`,
  `chainring_position`, `chain_width_family` y `fits_models`. El BCD y la
  cantidad de dientes se eligen de listas de números. El desplazamiento
  y la generación del montaje directo se confirman por modelo.
- **Bici.** `spindleInterface` y `drivetrainConfig`. El motor anterior,
  apagado en el taller, usaba `_assessCrankDriveFamilyCompatibility` y
  `_assessBottomBracketFamilyCompatibility`. Ver [motor](pedalier.md).

## Fuentes

- Sheldon Brown, crib sheets «Cranks/Chainrings» (BCD) y «Bottom Brackets,
  Threaded» (línea de cadena).
- SRAM, tabla DUB MTB, rev. K, p. 1 [Fab].
