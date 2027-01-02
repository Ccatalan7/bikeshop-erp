---
titulo: Frenos hidráulicos, líquidos y conexiones
resumen: DOT o mineral, cada freno es su sistema, mangueras, olivas e insertos, kits de purga
fuentes: [park-tool, fabricantes]
k: [K26, K35, K46]
claves_bici: [frontBrakeFluidType, rearBrakeFluidType]
claves_producto: [fluid_type, fits_models, hose_length_mm, hose_inner_diameter_mm, hose_outer_diameter_mm, hose_system_code, fittings_included, fitting_kind, brake_fitting_oem_code]
revisado: 2027-01-01
---

# Frenos hidráulicos, líquidos y conexiones

## Lo esencial

- **Identifica cada freno por separado.** Revisa la tapa del depósito y el
  manual del modelo antes de rellenar o purgar. Adelante y atrás pueden usar
  líquidos distintos incluso dentro de la misma marca [K26][Fab].
- **Nunca mezcles DOT con aceite mineral.** La contaminación puede dañar los
  sellos y dejarte sin freno [PT][Fab].
- Los frenos SRAM para **DOT** usan DOT 4 o 5.1, de base glicol. **DOT 5**
  es de silicona y daña esos frenos [Fab].
- En SRAM se encuentran Level, Code, Guide y G2 con DOT, y Maven, Motive,
  DB4, DB6 y DB8 con aceite mineral [PT][Fab].
- En Shimano **no mezcles el aceite mineral convencional con el de baja
  viscosidad**. Usa el especificado para el modelo [Fab].
- El líquido **no** define el accionamiento ni la superficie de frenado ([K35]).

## Mangueras y conexiones

- La manguera es del **sistema de ese fabricante**: diámetro exterior e interior,
  y la conexión en cada extremo (oliva + inserto, banjo, conexión rápida) ([K46]).
- Al cortar una manguera, identifica el extremo y cambia las piezas que pide
  el manual. Si lleva oliva e inserto, usa nuevos y confirma el código de
  inserto para esa manguera [Fab][Taller].
- En el corte indicado para Magura HS 2016 van tuerca y oliva, sin inserto separado [Fab].
- La identidad física (diámetros, rosca, largo del inserto) va antes que la lista
  de modelos donde sirve ([K46]).

## Purga

- Separa las herramientas **por líquido** para evitar contaminación. Park
  BKD es para DOT y BKM para mineral [PT].
- Verifica en el manual el procedimiento y los puertos de purga de la manilla
  y del cáliper [Fab].

## Trampas frecuentes

- Rellenar un Shimano con DOT «porque es líquido de freno».
- Purgar un Maven o un DB8 con DOT «porque es SRAM»: daña los sellos.
- Usar la misma jeringa para DOT y mineral.
- Vender un kit de insertos por «marca» sin el diámetro de la manguera.

## En Vinabike

- **Bici:** `frontBrakeFluidType` y `rearBrakeFluidType` con los códigos del
  registro `fluid_type` (migración 20260928040000).
- **Líquido.** El freno hidráulico, el cáliper, la manilla y el líquido
  declaran `fluid_type`. La ficha del líquido permite anotar en `fits_models`
  los modelos que lo aceptan. Si sólo dice «mineral», verifica la formulación.
- **Manguera.** `hose_length_mm`, `hose_inner_diameter_mm`,
  `hose_outer_diameter_mm`, `hose_system_code`, `fittings_included` y `fits_models`.
- **Conexión.** `fitting_kind`, `brake_fitting_oem_code`, `hose_system_code`,
  `hose_outer_diameter_mm` y `fits_models`. El largo del inserto y los puertos
  de purga quedan por verificar en el manual.
- **Motor anterior, apagado en el taller.** `_assessHydraulicDiscFamilyCompatibility` comparaba el líquido de
  cada freno de la bici con el del producto (bloque F.2).

## Fuentes

- [SRAM, Shimano y Magura](../fuentes/fabricantes.md) detallan líquidos y conexiones por modelo.
- Park Tool, fichas BKD-1.2 y BKM-1.2, «Brake Bleeding for SRAM Hydraulic
  Brakes» y «How to Bleed Shimano Flat Bar Hydraulic Brakes».
