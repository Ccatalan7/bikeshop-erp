---
titulo: Postizas y montajes de la pata de cambio
resumen: postiza propia de cada cuadro, UDH, direct mount y extensores
fuentes: [park-tool, fabricantes]
k: [K05, K09, K13]
claves_bici: []
claves_producto: [hanger_model_code, fits_models, hanger_frame_interface, hanger_derailleur_interface, rear_derailleur_hanger_interface, rear_derailleur_mount_type, hanger_interface, claimed_max_cog_teeth]
revisado: 2027-01-01
---

# Postizas y montajes de la pata de cambio

## Lo esencial

- La postiza (hanger) une el **cuadro** con la **pata de cambio**.
  Del lado del cuadro, cada modelo tiene su forma, sus pernos y su posición; del
  lado de la pata de cambio casi todas tienen la rosca estándar (10 × 1 mm) [Taller][K13].
- Por eso una postiza se vende **por cuadro** (marca, modelo, año y a veces
  talla), con el código del fabricante [Taller].
- **UDH** es una postiza común a varios cuadros. La pata de cambio SRAM
  Eagle Transmission (T-Type) se fija al cuadro compatible con UDH tras
  retirar la postiza [K05].
- **Direct mount** de Shimano requiere el soporte correspondiente y prescinde
  del eslabón B. «Para apernar» en una pata de cambio corriente significa
  que va a la postiza, sin uña propia [Fab][Taller].
- Antes de instalar una pata de cambio, comprueba la **alineación de la
  postiza** con la herramienta [PT].

## Extensores

Un extensor de postiza alarga el brazo para piñones grandes; cada fabricante
declara hasta qué piñón sirve. Es una condición del veredicto, no una solución
general [Fab][K09].

## Trampas frecuentes

- Vender una postiza «parecida» por foto: dos postizas casi iguales pueden tener
  distinta altura de rosca y dejar la pata de cambio fuera de línea [Taller].
- Instalar una pata de cambio T-Type en un cuadro sin anclaje UDH [K05].

## En Vinabike

- **Postiza.** `hanger_model_code`, `fits_models`, `hanger_frame_interface`
  y `hanger_derailleur_interface` describen el repuesto y sus dos uniones.
  En el cuadro se usa `rear_derailleur_hanger_interface`. La pata de cambio
  indica la fijación en `rear_derailleur_mount_type`.
- **Extensor.** `hanger_interface` y `claimed_max_cog_teeth` indican montaje
  y piñón máximo declarado, elegido de una lista. Comprueba aparte la
  capacidad de la pata de cambio.
- **Bici.** La ficha de la bici no identifica la postiza. Verifica la
  referencia por marca, modelo y año del cuadro antes de ofrecerla.

## Fuentes

- Park Tool, «Rear Derailleur Hanger Alignment».
