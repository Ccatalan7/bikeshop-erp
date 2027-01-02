---
titulo: Manubrio, tee, puños y tija
resumen: dónde medir el manubrio para la tee, los puños y los mandos, y cómo elegir tija y collarín
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K20, K21]
claves_bici: [handlebarClampMm, controlsBarDiameterMm, seatpostDiameterMm, seatpostKind]
claves_producto: [bar_clamp_diameter_mm, grip_area_diameter_mm, handlebar_clamp_mm, grip_bar_nominal_diameter_mm, stem_kind, stem_steerer_clamp_diameter_mm, quill_diameter_mm, quill_adapter_output_diameter_mm, seatpost_diameter_mm, seatpost_length_mm, seatpost_kind, seat_tube_outer_diameter_mm, shim_inner_diameter_mm, shim_outer_diameter_mm, seatpost_shim_length_mm, saddle_rail_geometry, dropper_travel_mm]
revisado: 2027-01-01
---

# Manubrio, tee, puños y tija

## Lo esencial

- Mide el **centro** donde aprieta la tee, el **tubo bajo el puño** y el
  **apoyo de cada mando o manilla**, incluida su laina si la lleva [SB][Fab].
- En el SDG Slater de niño son 31,8 mm al centro, 19 mm para el puño y 22,2 mm en las lainas de los mandos [Fab].
- Una laina aprobada puede adaptar un manubrio más delgado a una tee mayor.
  Comprueba las dos medidas y el ancho de apoyo [Taller].
- Para la tija importa el interior del tubo del asiento. Para el collarín se
  mide el exterior del cuadro a la altura del apriete [K20][Fab].

## Abrazadera del manubrio

| Diámetro | Dónde |
|---|---|
| 22,2 mm (⅞″) | BMX y MTB antiguas de acero |
| 25,4 mm (1″) | paseo, MTB y ruta antiguas |
| 26,0 mm | ruta clásica |
| 31,8 mm | MTB y ruta actuales |
| 35,0 mm | MTB actual (enduro, trail) |

[SB][PT][Taller]

## Zona de mandos (puños, manillas, cambios)

| Diámetro habitual | Dónde medir |
|---|---|
| 22,2 mm | en la zona recta de un manubrio plano de MTB, BMX o paseo |
| 23,8 mm | donde aprieta la manilla de ruta en el manubrio curvo |

[SB] — Una manilla de 22,2 mm montada sobre una laina sólo acredita esos
22,2 mm en su apoyo. Para vender el puño, revisa el tubo desnudo [Fab][Taller].

## Tee a la espiga de la horquilla

- **Sin rosca.** Compara la abrazadera con el exterior de la espiga arriba.
  Son habituales 28,6 mm (1⅛″), 31,8 mm (1¼″) y 25,4 mm (1″) [PT][Taller].
- **Roscada.** En una horquilla de 1″ exterior suele entrar una tee con espiga
  de 22,2 mm (⅞″). Hay BMX de 21,15 mm [SB]. Ver [direccion.md](direccion.md).

## Tija y asiento

- **Diámetro.** Antes de guiarte por el grabado de la tija vieja, revisa si hay
  casquillo en la boca del cuadro. Mide por dentro sin él o consulta la medida
  que pide el cuadro. Si se admite casquillo, su interior recibe la tija y su
  exterior debe calzar en el cuadro. Verifica también el largo [K20][PT][Taller].
- **Inserción.** A la altura de pedaleo, cumple tanto el mínimo del cuadro como
  el de la tija. Mide el fondo útil hasta la primera curva, perno o tope interno.
  Descuenta el espacio que ocupan el actuador, la válvula u otras salientes que
  sobresalgan del largo declarado [Fab][Taller].
- **Telescópica.** Comprueba recorrido, largo total y altura mínima que queda
  afuera hasta los rieles. Verifica el accionamiento y por dónde pasa la piola
  o la manguera, si corresponde [K21][Fab].
- **Rieles del asiento.** Revisa si la cabeza de la tija acepta riel redondo
  de 7 mm u ovalado, por ejemplo de 7 × 9 mm [Taller].

## Trampas frecuentes

- Vender un manubrio de 35 mm para una tee de 31,8 mm [Taller].
- Pedir el collarín por la medida grabada en la tija [Fab].
- Redondear el diámetro nominal para hacerlo coincidir con otra medida.
  Conserva las centésimas que indique el fabricante [Taller].

## En Vinabike

- **Manubrio y tee.** Ambos usan `bar_clamp_diameter_mm` en el centro. En la tee,
  `stem_kind` distingue el montaje. La abrazadera usa `stem_steerer_clamp_diameter_mm`,
  la espiga `quill_diameter_mm` y la salida del adaptador `quill_adapter_output_diameter_mm`.
  Sólo el manubrio aporta el centro a `handlebarClampMm`.
- **Puño y mando.** El manubrio declara `grip_area_diameter_mm`, el puño
  `grip_bar_nominal_diameter_mm` y la manilla, el mando o el combinado
  `handlebar_clamp_mm`. Los enlaces de manubrio, puño, manilla y mando reúnen
  tubo y apoyo en `controlsBarDiameterMm` y admiten de 20 a 30 mm. El tubo de
  19 mm queda fuera. Si hay laina, confirma los dos diámetros por separado.
  El mando y el combinado ofrecen una lista de diámetros para su abrazadera.
  La manilla de freno suelta admite un número positivo.
- **Tija y cuadro.** Ambos usan `seatpost_diameter_mm`. La tija agrega
  `seatpost_kind`, `seatpost_length_mm` y, si corresponde, `dropper_travel_mm`.
  La bici guarda `seatpostKind` y `seatpostDiameterMm`. El enlace admite una
  décima de mm. Para centésimas conserva el nominal en la ficha del producto
  y compruébalo antes de elegir. Faltan los mínimos y el fondo útil.
- **Casquillo, collarín y asiento.** El casquillo tiene ficha propia con
  `shim_inner_diameter_mm`, `shim_outer_diameter_mm` y `seatpost_shim_length_mm`.
  El collarín usa `seat_tube_outer_diameter_mm` y el asiento `saddle_rail_geometry`.
- **Motor.** El tipo de bici sólo sugiere la zona de mandos.
  `assessCockpitCompatibility` pertenece al motor anterior. Una diferencia
  puede dejar un aviso en la historia de la bici. El trabajo se puede cerrar.

## Fuentes

- Sheldon Brown, medidas de manubrio y dirección. Park Tool, SHIS.
- [SDG Slater, Wolf Tooth y SRAM Reverb AXS](../fuentes/fabricantes.md).
