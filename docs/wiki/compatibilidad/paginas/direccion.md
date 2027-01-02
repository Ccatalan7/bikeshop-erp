---
titulo: Dirección y tubo de dirección (SHIS)
resumen: diámetros de tubo de horquilla, cónico, códigos SHIS arriba y abajo, roscada o sin rosca
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K19, K38]
claves_bici: [steererFit, headsetUpperShis, headsetLowerShis]
claves_producto: [headset_upper_shis, headset_lower_shis, headset_standard, headset_part_scope, bearing_system, crown_race_included, headset_upper_stack_height_mm, steerer_fit, steerer_threaded, stem_steerer_clamp_diameter_mm, quill_diameter_mm]
revisado: 2027-01-01
---

# Dirección y tubo de dirección (SHIS)

## Lo esencial

- Lee el **SHIS** de arriba y abajo por separado. Antes de la barra van el tipo y
  el diámetro del alojamiento del cuadro. Después va el diámetro de la espiga
  arriba y el asiento de la pista de corona abajo [SB][PT][K19].
- Aun con los mismos códigos, comprueba la profundidad disponible para cada taza.
  Para una tee sin rosca, comprueba el largo útil de la espiga con el tubo del
  cuadro, las alturas instaladas de ambas tazas, los espaciadores y la altura
  de la abrazadera. Debe permitir el ajuste y el apriete que pide la tee [PT][Taller].
- Tipos: **EC** (taza externa, por fuera del tubo), **ZS** (taza prensada que
  queda a ras, «semi integrada»), **IS** (rodamiento apoyado directo en el cuadro,
  «integrada») [PT].

## Tubos de horquilla

| Tubo | Diámetro | Asiento de pista de corona |
|---|---|---|
| 1" ISO | 25,4 mm | 26,4 mm |
| 1" JIS | 25,4 mm | 27,0 mm |
| 1⅛" | 28,6 mm | 30,0 mm |
| 1¼" | 31,8 mm | 33,0 mm |
| 1,5" | 38,1 mm | 39,8 mm |
| Cónico | 1⅛" arriba, 1,5" abajo (también 1¼" abajo) | el de abajo |

[SB][PT] — En una espiga recta de 1⅛″ va **`/28.6` arriba y `/30` abajo**.
En la cónica de 1⅛″ a 1½″ va `/28.6` arriba y `/40` abajo [PT].

## Códigos SHIS que más se ven

| Código | Qué es |
|---|---|
| EC34/28.6 | 1⅛" de tazas externas clásica |
| ZS44/28.6 | 1⅛" semi integrada (arriba en cuadros cónicos) |
| ZS56/40 | abajo de un cuadro cónico semi integrado |
| IS41/28.6 | integrada 1⅛" superior |
| IS42/28.6 | integrada 1⅛" (estilo Campagnolo Hiddenset) |
| IS52/40 | abajo de un cuadro cónico integrado |
| EC49/40 | abajo cónico de tazas externas (1,5") |

[PT][Taller] — En IS, además del diámetro, cuenta el **ángulo del rodamiento**
(36° o 45°); un rodamiento puede ser MAX y de contacto angular a la vez ([K38]).

## Roscada o sin rosca

- **Roscada.** En ISO y JIS de 1″ la espiga de la horquilla mide 25,4 mm por
  fuera, con 24 hilos por pulgada. La espiga de la tee entra por dentro y suele
  medir 22,2 mm (⅞″). En BMX también hay de 21,15 mm [SB].
- **Sin rosca.** La tee abraza la espiga de la horquilla por fuera. Compara su
  diámetro superior con el de la abrazadera (28,6 mm para 1⅛″) [PT].

## Trampas frecuentes

- Pedir «dirección 1⅛» sin saber si el cuadro es EC, ZS o IS.
- Un `ZS56` solo deja la corona sin confirmar. Para la recta de 1⅛″, un juego
  reductor como el Cane Creek 40 usa `ZS44/28.6 | ZS56/30` en ese cuadro [PT][Fab].
- JIS e ISO de 1": la pista de corona es distinta (27,0 vs 26,4).

## En Vinabike

- **Dirección y cuadro.** Ambos guardan `headset_upper_shis` y
  `headset_lower_shis` como texto. El juego agrega `headset_standard`,
  `headset_part_scope`, `bearing_system`, `crown_race_included` y
  `headset_upper_stack_height_mm`. Faltan la altura inferior y las profundidades.
- **Horquilla y tee.** Juego y horquilla comparten `steerer_fit`. En la horquilla
  se indica `steerer_threaded`. En la tee se distingue la abrazadera exterior
  (`stem_steerer_clamp_diameter_mm`) de la espiga que entra (`quill_diameter_mm`).
- **Bici.** La horquilla instalada cambia `steererFit`. Los códigos
  `headsetUpperShis` y `headsetLowerShis` se confirman por separado. En el
  extracto de inventario del 2027-01-01, de 16 direcciones, 9 tienen dato superior
  y 6 inferior. Uno de los inferiores dice sólo `ZS56`.
- **Motor anterior.** `_assessHeadsetFamilyCompatibility` y
  `_assessBearingFamilyCompatibility` comparan dirección y rodamientos.
  `assessCockpitCompatibility` compara horquilla y tee con la espiga.
  El cierre del trabajo sigue sin bloqueo por compatibilidad.

## Fuentes

- Park Tool, «Headset Standards» y «Standardized Headset Identification System».
- Sheldon Brown, crib sheet «Headsets».
- Cane Creek 40, conjunto reductor publicado en BIKE24 ([ficha](../fuentes/fabricantes.md)).
