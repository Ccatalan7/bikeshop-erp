---
titulo: Piolas y fundas
resumen: cómo elegir la piola, su cabeza y la funda para freno o cambio
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K27, K45]
claves_bici: []
claves_producto: [cable_diameter_mm, cable_head, cable_purpose, cable_length_mm, housing_construction, housing_application, housing_outer_diameter_mm, housing_length_m, control_part_kind, fits_cable_diameter_mm, fits_housing_diameter_mm]
revisado: 2027-01-01
---

# Piolas y fundas

## Lo esencial

- La **piola de freno** soporta más tensión y suele medir 1,5–1,6 mm de
  diámetro. La de cambio suele medir 1,1–1,2 mm [SB][Taller].
- **Para frenar usa sólo funda aprobada para freno.** La funda común de
  cambio indexado puede reventar bajo esa carga [SB][K27].
- La funda de freno suele ser de espiral. También hay fundas longitudinales
  reforzadas para freno, como la Jagwire KEB con Kevlar [SB][Fab].
- El diámetro exterior por sí solo no identifica el uso. La de cambio suele
  medir 4 mm y tanto la de cambio como la de freno pueden medir 5 mm [PT][Taller].

## Cabezas de la piola

| Cabeza | Dónde |
|---|---|
| Cilindro (barril) | freno de manillas de manubrio plano |
| Hongo / pera | freno de manillas de ruta |
| Cilindro chico alineado con la piola | cambio |

Revisa qué cabeza recibe la manilla. En una piola de freno con dos cabezas,
corta la que sobra después de verificar el largo útil [SB][Taller].

## Terminales y alcance

El tope se elige por el diámetro exterior de la funda. Para la punta que
aprieta la piola y el forro interior, revisa el diámetro de la piola [K45].

## Trampas frecuentes

- Usar funda de cambio en el freno trasero «porque sobraba».
- Terminal de 4 mm en funda de 5 mm.

## En Vinabike

- **Piola.** `cable_purpose`, `cable_head`, `cable_diameter_mm` y `cable_length_mm`.
- **Funda.** `housing_application`, `housing_construction`,
  `housing_outer_diameter_mm` y `housing_length_m`. Compara el uso declarado
  con el de la piola antes de revisar medidas.
- **Terminales.** `control_part_kind` distingue las piezas. Según el tipo,
  usa `fits_cable_diameter_mm` o `fits_housing_diameter_mm`.
- **Bici.** Sin campo propio. El freno y la transmisión orientan la búsqueda.
  La cabeza que recibe la manilla queda por confirmar en la pieza o su manual.
- **Al reponer** se cuentan aparte la punta de la piola y el tope de la funda. Ver
  [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- [Sheldon Brown](../fuentes/sheldon-brown.md) explica las cabezas y el riesgo de usar funda de cambio para frenar.
- [Park Tool](../fuentes/park-tool.md) cubre medidas de fundas y [Jagwire](../fuentes/fabricantes.md) la construcción reforzada de la KEB.
