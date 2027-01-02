---
titulo: Suspensión (horquillas y amortiguadores)
resumen: horquilla por tubo, eje, rueda, recorrido y freno; amortiguador por largo entre ojos, carrera y montaje; repuestos por modelo y año
fuentes: [park-tool, fabricantes]
k: [K28, K29]
claves_bici: [suspensionLayout, bikeType, steererFit, frontWheelBsdMm, frontHubSpacingMm, frontAxleInterface, frontRotorSizeMm]
claves_producto: [fork_kind, travel_mm, axle_to_crown_mm, fork_offset_mm, fork_crown_layout, steerer_fit, steerer_threaded, bead_seat_diameter_mm, max_tire_width_mm, axle_type, hub_old_mm, brake_mount, max_rotor_mm, eye_to_eye_mm, stroke_mm, shock_mount_kind, spring_kind, mounting_hardware_included]
revisado: 2027-01-01
---

# Suspensión (horquillas y amortiguadores)

## Lo esencial

- **Horquilla** ↔ bici: espiga y dirección ([direccion.md](direccion.md)), eje y
  ancho ([mazas-ejes-y-espaciado.md](mazas-ejes-y-espaciado.md)), diámetro de
  rueda y neumático más ancho ([ruedas-y-neumaticos.md](ruedas-y-neumaticos.md)),
  montaje de freno y disco máximo ([frenos-de-disco.md](frenos-de-disco.md)) y
  recorrido y distancia del eje a la corona que admite el cuadro [Taller].
- En 20 × 110 revisa el plano del disco (DH clásico o Boost). En 15 × 110 verifica si la horquilla exige Predictive Steering y sus terminales [Fab].
- **Amortiguador** ↔ cuadro: **largo entre ojos × carrera** (210 × 50, 230 × 60;
  o en pulgadas 7,875 × 2,0), tipo de montaje (ojo estándar o *trunnion*) y
  bujes/pernos de cada ojo con su ancho [Taller][Fab].
- **Recorrido de rueda ≠ carrera del amortiguador**: la relación de palanca del
  cuadro los conecta ([K29]).
- **Repuestos de servicio** (sellos, retenes, cartuchos) van por **modelo, año y
  revisión**, no por «horquilla de 32 mm» ([K28]).

## Trampas frecuentes

- Poner más recorrido del que el cuadro aprueba: cambia la geometría y la
  garantía [Fab].
- Comprar un amortiguador «210 × 50» sin mirar si el cuadro es trunnion.
- Kit de sellos por diámetro de barra solamente.

## En Vinabike

- **Bici.** `suspensionLayout` y `bikeType` guían qué se muestra. Para la
  horquilla revisa `steererFit`, `frontWheelBsdMm`, `frontHubSpacingMm`,
  `frontAxleInterface` y `frontRotorSizeMm`.
- **Horquilla.** `fork_kind`, `fork_crown_layout`, `travel_mm`, `axle_to_crown_mm`
  y `fork_offset_mm` describen tipo y geometría. La espiga usa `steerer_fit` y
  `steerer_threaded`. Para la rueda se comparan `axle_type`, `hub_old_mm`,
  `bead_seat_diameter_mm` y `max_tire_width_mm`. El freno usa `brake_mount`
  y `max_rotor_mm`. Falta confirmar el espacio real y los terminales.
- **Amortiguador.** `eye_to_eye_mm`, `stroke_mm`, `shock_mount_kind` y
  `spring_kind`. Que traiga pernos o bujes (`mounting_hardware_included`)
  deja pendiente la medida de cada extremo.
- **Motor anterior.** `assessCockpitCompatibility` revisa la espiga de la
  horquilla. No resuelve el montaje completo ni el del amortiguador.
  La compatibilidad no bloquea el cierre del trabajo.

## Fuentes

- [Chris King y SRAM](../fuentes/fabricantes.md), posición del disco y terminales de maza.
- Park Tool, procedimientos de servicio. Criterio de taller y registros [K28] y [K29].
