---
titulo: Mazas, ejes y espaciado
resumen: ancho de maza (OLD), tipos de eje, Boost, rayos y calce con el cuadro y la llanta
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K17, K42, K53]
claves_bici: [frontHubSpacingMm, rearHubSpacingMm, frontAxleInterface, rearAxleInterface, frontSpokeHoles, rearSpokeHoles, frontHubSpokeHoles, rearHubSpokeHoles, frontBuildSpokeHoles, rearBuildSpokeHoles]
claves_producto: [hub_old_mm, hub_package_position, hub_axle_mount_kind, hub_axle_diameter_mm, axle_type, rear_axle_type, wheel_position, spoke_hole_count, hub_spoke_head_interface, flange_pcd_left_mm, flange_pcd_right_mm, center_to_flange_left_mm, center_to_flange_right_mm, hub_rotor_mount_present, rotor_mount_type, hub_drive_receiver_kind, cassette_spline_standard, rim_erd_mm, rim_asymmetric_offset_mm, spoke_length_mm, spoke_head_interface, spoke_thread_standard, nipple_thread, axle_diameter_thread, axle_length_mm, retention_kind, skewer_length_mm, thru_axle_thread, thru_axle_length_mm]
revisado: 2027-01-01
---

# Mazas, ejes y espaciado

## Lo esencial

Antes de elegir la maza revisa estas cuatro uniones.

1. **Ancho de la maza (OLD).** Mide entre las caras que apoyan en las
   punteras. Normalmente coincide con el espacio libre del cuadro u horquilla.
   Si el fabricante admite varios anchos, comprueba cada montaje por separado [SB][Fab].
   En la Surly Preamble, 138 mm entre punteras admiten **10 × 135 o 10 × 141**, sin anchos intermedios [Fab].
2. **Eje y punteras.** Comprueba tipo, diámetro y tapas de la maza. Si vas a
   cambiar el pasante, revisa también el largo útil y el paso de la rosca [K42][Taller].
3. **Enrayado.** En un armado convencional deben coincidir los hoyos de
   la maza y la llanta. Revisa también la cabeza del rayo [K17][Taller].
4. **Freno y transmisión.** Confirma el montaje y la posición del disco
   ([frenos-de-disco.md](frenos-de-disco.md)). Atrás revisa el núcleo o la
   rosca para el piñón ([nucleos-y-cassettes.md](nucleos-y-cassettes.md)) [Fab][Taller].

## Espaciado trasero (OLD)

| OLD (mm) | Dónde se usa |
|---|---|
| 110 | pista antigua, contrapedal, una velocidad |
| 114 | mazas de cambios internos 3-4 (antiguas) |
| 120 | 5 velocidades, pista moderna, una velocidad |
| 126 | ruta 6-7 velocidades |
| 130 | ruta 8-11 con freno de llanta y algunas MTB de 7 |
| 135 | MTB 7-11 con QR y ruta con disco y QR |
| 141 | algunas MTB con QR y cuadros que lo admiten expresamente |
| 142 | eje pasante 12 mm (MTB y ruta/gravel con disco) |
| 148 | Boost, eje pasante 12 mm |
| 150 / 157 | descenso (DH) y 157 «Super Boost» |
| 170–197 | fatbike |

[SB][Fab]

## Espaciado delantero (OLD)

| OLD (mm) | Dónde se usa |
|---|---|
| 74 | Brompton |
| 100 | QR 9 mm, ejes pasantes 12 o 15 mm |
| 110 | 15 × 110 (Boost o Predictive Steering) y 20 × 110 (DH clásico o Boost) |
| 135 / 150 | fatbike |

[SB][Fab] — los plegables usan medidas propias (70, 74, 79 mm).

## Ejes

| Eje | Delantero | Trasero |
|---|---|---|
| Eje con tuerca | 3/8" o M9 | 3/8" o M10 |
| Cierre rápido (QR) | 9 × 100 | 10 × 130, 10 × 135, 10 × 141 |
| Eje pasante | 12 × 100 (ruta/gravel), 15 × 100, 15 × 110, 20 × 110 | 12 × 142, 12 × 148 Boost, 12 × 157 |

En las medidas dobles se indica diámetro de eje × OLD, en mm. En QR el eje
hueco de la maza suele medir unos 11 mm más que el OLD. La aguja del bloqueo
se mide aparte [SB][PT][Taller].

- En **20 × 110**, comprueba el plano del disco. Cambia entre DH clásico y Boost [Fab].
- En **15 × 110**, la horquilla RS-1 con Predictive Steering requiere su maza específica. Una Boost común no calza [Fab].
- Para cambiar las tapas de la maza, verifica que el fabricante ofrezca la conversión para esa versión [Fab].

## Rayos y llanta

- Para el enrayado convencional combina, por ejemplo, 28H con 28H [K17].
- Con distinto número de hoyos hace falta un patrón especial comprobado para esa combinación [SB].
- Calcula el largo por lado con el diámetro efectivo de llanta (ERD), el
  desplazamiento de los hoyos si la llanta es asimétrica, la cantidad de
  rayos y los cruces. En cada ala mide la distancia al centro de la maza y el
  **diámetro del círculo de hoyos (PCD)** entre los centros de dos hoyos
  opuestos. El borde exterior del ala da otra medida [SB][K17].

## Boost y la línea de cadena

Pasar de 100 a 110 mm adelante o de 142 a 148 mm atrás no determina cuánto
se mueve cada ala. En las versiones Boost de SRAM, el cambio es de 3,2 mm
por lado en la MTH 716. En la MTH 746 aumenta 1,6 mm del lado del disco
y 1,2 mm del lado del piñón [Fab][K53].

Comprueba la línea de cadena que pide el cuadro ([bielas-y-platos.md](bielas-y-platos.md)).
Con 148 mm atrás, SRAM DUB MTB admite 52 o 55 mm según el desplazamiento del plato [Fab].

## Trampas frecuentes

- Ensanchar un cuadro de acero de 126 a 130 («cold setting») es un trabajo de
  taller con riesgo. En aluminio y carbono no se hace [SB][Taller].
- Confundir 12 × 142 con 12 × 148 porque los dos son «12 mm» [Taller].
- Copiar el peso o las medidas de otra variante del mismo modelo.
  Comprueba el ancho antes de calcular el largo de rayo [K53].
- Ofrecer una maza Centerlock para un disco de 6 pernos sin comprobar que
  haya un adaptador aprobado para ese disco y diámetro [PT][Fab].

## En Vinabike

- **Bici.** Los anchos van en `frontHubSpacingMm` y `rearHubSpacingMm`.
  El eje va en `frontAxleInterface` y `rearAxleInterface`. Se distinguen los
  hoyos por rueda (`frontSpokeHoles`, `rearSpokeHoles`), de la maza
  (`frontHubSpokeHoles`, `rearHubSpokeHoles`) y del armado
  (`frontBuildSpokeHoles`, `rearBuildSpokeHoles`).
- **Maza.** `hub_package_position`, `hub_old_mm`, `hub_axle_mount_kind` y
  `hub_axle_diameter_mm` indican posición, ancho, montaje y diámetro. En la maza se
  elige un ancho y un diámetro de las listas. Maza y rueda usan `hub_rotor_mount_present` y `rotor_mount_type` para el disco,
  `hub_drive_receiver_kind` y `cassette_spline_standard` para el piñón.
- **Rueda y horquilla.** Ambas usan `axle_type` y `hub_old_mm`. La rueda
  indica `wheel_position`. El cuadro tiene `rear_axle_type`. Falta registrar
  por montaje la lista de anchos de maza autorizados, separada del espacio físico.
- **Eje de maza.** `axle_diameter_thread` y `axle_length_mm`. Para el bloqueo
  o pasante, `retention_kind`, `skewer_length_mm` si lleva aguja, o
  `thru_axle_thread` y `thru_axle_length_mm` si es pasante. La rosca incluye
  diámetro nominal y paso (por ejemplo `M12 x 1.5`). El diámetro del pasante
  no se anota en un campo aparte.
- **Enrayado.** Maza, llanta y rueda eligen un número de hoyos de la
  misma lista en `spoke_hole_count`.
  La maza añade `hub_spoke_head_interface`, `flange_pcd_left_mm`,
  `flange_pcd_right_mm`, `center_to_flange_left_mm` y `center_to_flange_right_mm`.
  La llanta aporta `rim_erd_mm` y `rim_asymmetric_offset_mm`. El rayo indica
  `spoke_length_mm`, `spoke_head_interface` y `spoke_thread_standard`.
  Contrasta la rosca con `nipple_thread` del niple.
- **Motor anterior, apagado en el taller.** `_assessHubFamilyCompatibility`,
  `_assessRimFamilyCompatibility` y `_assessSpokeFamilyCompatibility`
  revisaban las piezas de la rueda, incluido el eje de la maza frente al de la bici.
- **Qué servicio va con cada pieza** (medido en un año, 2026-12-23): las mazas y llantas
  nuevas llevaron enrayado en 29 de 29 y 9 de 9 trabajos. En 19 de 22 cambios
  de eje se hizo la mantención de la maza. «Lo que pidió» lo suma solo
  (`job_request_asks_internal`). «Eje de motor» es el de la biela, no el de la rueda [Taller].
- Master Schema: §5.2 (qué pieza cambia la bici y cuál tiene que calzar) y §8.2 (cambiar
  una llanta de 32H por una de 28H cambia la ficha al terminar el trabajo).
- **Al reponer** se separan las mazas por anclaje de disco, receptor de piñón,
  hoyos y eje. Una maza de disco puede servir con freno de llanta si hay pista
  de frenado y espacio suficiente. Una sin anclaje no recibe el disco. Ver
  [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- Sheldon Brown, «Spacing» (crib sheet) y «Frame spacing».
- Park Tool, «Determining Spoke Length for Wheel Building» y «Hub Overhaul».
- SRAM, hoja de armado de mazas de 2018, y e*thirteen, ficha de las Race: [K53].
- [Sheldon Brown](../fuentes/sheldon-brown.md) para enrayado y medición.
- [Surly, Chris King y SRAM](../fuentes/fabricantes.md) para punteras, disco,
  tapas de maza y línea de cadena.
