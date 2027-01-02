---
titulo: Frenos de llanta y manillas
resumen: tiro de manilla, montaje, alcance de la herradura y elección de patines según la pista
fuentes: [sheldon-brown, fabricantes]
k: [K23, K25]
claves_bici: [brakeType, rimBrakeFamily]
claves_producto: [rim_brake_family, brake_position, cable_pull_required, rim_brake_reach_mm, fit_note, brake_actuation, lever_cable_pull, braking_surface, rim_pad_stud_type, rim_pad_length_mm, rim_pad_construction, rim_material_intended, rim_material, brake_track]
revisado: 2027-01-01
---

# Frenos de llanta y manillas

## Lo esencial

- Si el freno usa piola, **la manilla y el freno deben ser del mismo tiro**.
  Una manilla de **tiro largo** para V-brake convencional recoge cerca del
  doble de piola que una de **tiro corto** [SB][K23].
- Con tiro corto en una V-brake convencional, la manilla puede tocar el
  manubrio antes de frenar bien. Con tiro largo en una herradura de tiro
  corto cuesta lograr la fuerza de frenado necesaria [SB].

## Familias de freno de llanta

| Familia | Montaje | Manilla |
|---|---|---|
| V-brake | pernos (bosses) en el cuadro/horquilla | tiro largo |
| Cantilever | pernos (bosses) | tiro corto |
| Mini-V | pernos | verificar el tiro de la manilla de ruta admitida por el modelo [Fab] |
| U-brake | pernos sobre el tirante (BMX) | tiro corto [SB] |
| Herradura de ruta | perno central | generalmente tiro corto [SB] |
| Herradura de ruta Direct Mount | dos anclajes específicos, como en la delantera Shimano BR-R8010-F | verificar la manilla de ruta aprobada [Fab] |

Hay adaptadores de recorrido (Travel Agent y similares) que dejan usar manillas
de ruta con V-brake [SB][Taller].

## Alcance de la herradura

En una herradura de **perno central**, mide en diagonal desde el centro del
perno hasta el centro del patín apoyado en la pista de la llanta. Compara
esa distancia con el **intervalo de ajuste**. Para 45 mm sirve una herradura
de 39–49 mm, pero una de 47–57 mm queda larga [SB].

En Direct Mount verifica los anclajes del cuadro o la horquilla, la posición
del freno y que los dos patines se puedan centrar sobre la pista [Fab][Taller].

## Patines

- Revisa la **fijación**. Son comunes el perno roscado en V-brake, el poste
  liso en cantilever y el cartucho en ruta. Para cartucho confirma el perfil
  del portapatín [K25][Taller].
- Elige el compuesto aprobado para la **pista** de aluminio o carbono. Un patín
  para aluminio puede dañar una llanta de carbono [Taller][Fab].

## Trampas frecuentes

- Cambiar la manilla de una MTB con V-brake por una «de 3 dedos» de tiro corto.
- Patín de V-brake de perno roscado para un cantilever de poste liso.

## En Vinabike

- **Bici:** `brakeType` (llanta, disco mecánico, hidráulico, contrapedal,
  tambor…) y, si es de llanta, `rimBrakeFamily` (`v_brake`, `cantilever`,
  `road_caliper_short_reach`, `road_caliper_long_reach`). Kernel V1: no se
  aplana todo en «llanta».
- **Freno y manilla.** El freno declara `rim_brake_family`, `brake_position`
  y `cable_pull_required`. La manilla simple o combinada declara
  `brake_actuation` y `lever_cable_pull`. El alcance `rim_brake_reach_mm`
  admite un número. Revisa `fit_note` y el manual para confirmar el intervalo
  completo y el montaje.
- **Patín y llanta.** En el patín figuran `braking_surface`, `rim_pad_stud_type`,
  `rim_pad_length_mm`, `rim_pad_construction` y la lista de materiales admitidos
  `rim_material_intended`. En la llanta comprueba `brake_track` y `rim_material`.
- **Motor anterior, apagado en el taller.** `_assessRimBrakeFamilyCompatibility`, `_assessBrakePadFamilyCompatibility`
  y `_assessBrakeLeverFamilyCompatibility`.
- **Al reponer** (2026-12-29): V-brake, tiro lateral y U-brake son tres piezas, y la manilla de
  tiro corto va aparte de la de tiro largo. Ver
  [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- [Sheldon Brown](../fuentes/sheldon-brown.md) explica el tiro de manilla y cómo medir el alcance.
- [Shimano BR-R8010-F](../fuentes/fabricantes.md) muestra la herradura Direct Mount delantera.
