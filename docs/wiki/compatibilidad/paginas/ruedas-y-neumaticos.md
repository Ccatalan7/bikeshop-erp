---
titulo: Ruedas, llantas y neumáticos
resumen: diámetro de asiento (BSD), cómo se escriben las medidas, qué ancho de neumático va en qué llanta y tubeless
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K14, K15, K16, K37]
claves_bici: [wheelSize, frontWheelBsdMm, rearWheelBsdMm, frontRimBsdMm, rearRimBsdMm, frontTireBsdMm, rearTireBsdMm]
claves_producto: [bead_seat_diameter_mm, front_bead_seat_diameter_mm, rear_bead_seat_diameter_mm, wheel_size, tire_etrto, rim_internal_width_mm, rim_external_width_mm, tire_width_mm, max_tire_width_mm, rim_tubeless_ready, tire_tubeless_ready, rim_wall_type, rim_bead_profile, tire_bead_type, tire_max_pressure_psi, strip_width_mm, tape_width_mm, tube_fit_rows]
revisado: 2027-01-01
---

# Ruedas, llantas y neumáticos

## Lo esencial

- **El diámetro de asiento del talón (BSD) debe coincidir.** En el neumático
  `54-622`, 54 es el ancho nominal y 622 el BSD, ambos en mm. En la llanta
  `622×19`, 622 es el BSD y 19 el ancho interior [SB][PT][K14].
- Con el mismo BSD, revisa también el ancho interior admitido, el perfil del
  borde, el talón, la presión y el espacio real en la bici. Si va sin cámara,
  comprueba cómo sella el conjunto [K15][K16][Fab].
- Pide el código ISO/ETRTO del costado. El aro comercial es ambiguo
  (26 × 1.75 y 26 × 1¾ suelen ser distintos) y convertir pulgadas a mm
  tampoco da el ancho nominal. Schwalbe rotula 2,25″ en medidas como
  `57-406`, `57-507` y `57-559` [SB][Fab].

## Diámetros (BSD) que más se ven

| BSD | Nombres | Uso típico |
|---|---|---|
| 203 | 12½" | infantil, scooters |
| 254 | 14" | infantil |
| 305 | 16" decimal | infantil, BMX chico, remolques |
| 349 | 16" fraccionario (16 × 1⅜) | plegables (Brompton) |
| 355 | 18" | plegables Birdy, BMX |
| 406 | 20" decimal | BMX, infantil, plegables, reclinadas |
| 451 | 20" fraccionario (20 × 1⅛) y OS20 decimal | BMX de carrera, plegables, reclinadas |
| 507 | 24" decimal | MTB infantil |
| 520 | 24 × 1 / 1⅛ | ruta pequeña (Terry) |
| 540 | 24 × 1⅜ (E-5) | paseo antiguo, sillas de ruedas |
| 559 | 26" decimal | MTB, cruiser, fatbike |
| 571 | 26 × 1¾ / 650C | triatlón y ruta talla chica |
| 584 | 27.5" / 650B / 26 × 1½ | MTB moderna, gravel, ciudad francesa |
| 590 | 26 × 1⅜ (650A) | paseo inglés antiguo |
| 597 | 26 × 1¼ / 1⅜ (S-6) | Schwinn, inglesas antiguas |
| 622 | 700C / 28" / 29" | ruta, gravel, híbrida, MTB 29 |
| 630 | 27" | ruta antigua |
| 635 | 28 × 1½ (700B) | bicis de varilla, carga |

[SB][PT]

Son ejemplos. «26 × 1⅜» puede ser 590 o 597 y «24 × 1⅜» puede ser, entre
otros, 540 o 547. «27″» (630) y 700C (622) tienen distinto BSD [SB][PT].

## Ancho de neumático según ancho interior de llanta

Para orientarte, Park Tool estima un ancho de neumático de **1,5 a 2 veces**
el ancho interior de la llanta [PT]. La tabla de Georg Boeger en el sitio de
Sheldon Brown también es orientativa [SB].

| Ancho interior (mm) | Neumático (mm) |
|---|---|
| 13 | 18–25 |
| 15 | 20–32 |
| 17 | 23–37 |
| 19 | 25–44 |
| 21 | 32–50 |
| 23 | 40–54 |
| 25 | 44–57 |

Para confirmar el montaje usa los anchos que aprueban los fabricantes de
ambas piezas para esos modelos y versiones [Fab][Taller].

## Tubeless y llantas sin gancho (hookless)

- Para ir sin cámara, ambas piezas deben admitir tubeless. La válvula debe
  sellar en el canal ([camaras-y-valvulas.md](camaras-y-valvulas.md)) y la
  cinta tubeless debe tapar los hoyos del fondo [PT][K15].
- En una llanta con fondo estanco de fábrica, como la Mavic Ksyrium S, se prescinde de cinta [Fab].
- El neumático Tubeless Ready (TLR) necesita sellante. En uno ya estanco, sigue la indicación del fabricante [Fab].
- En **hookless** exige un neumático aprobado para ese borde y ancho **incluso con cámara**. Respeta el menor de los máximos de presión de la llanta y el neumático [Fab].

## Trampas frecuentes

- Vender por «27.5 × 2.2» sin comprobar la medida grabada [Taller].
- Suponer que cualquier neumático 29″ va en una llanta 700C porque ambos son 622 [SB][PT].
- Usar el ancho exterior de la llanta para elegir el neumático [PT].
- Olvidar la holgura del neumático inflado en el cuadro, la horquilla y el
  freno de llanta. El ancho real depende también de la llanta [SB][PT].

## En Vinabike

- **Bici.** `wheelSize` es el aro comercial. Los BSD se comparan por rueda
  (`frontWheelBsdMm`, `rearWheelBsdMm`) y se distinguen por pieza
  (`frontRimBsdMm`, `rearRimBsdMm`, `frontTireBsdMm`, `rearTireBsdMm`).
  Cambiar la llanta puede cambiar el BSD de ese lado. Cambiar el disco conserva el BSD.
- **Elección de llanta.** La ficha de la bici ofrece nueve BSD habituales
  (`kWorkshopWheelBsdOptions`, 622, 584, 559, 507, 406, 355, 305, 254 y 203).
  Las otras 37 opciones de `kIsoWheelBsdOptions` aparecen con «Otra medida…»
  y al buscar en «Editar ficha» (`wheel_canonical_data.dart`).
- **Producto.** Llanta, neumático, rueda y horquilla llevan `bead_seat_diameter_mm`.
  El cuadro usa `rear_bead_seat_diameter_mm` y la bicicleta del catálogo,
  `front_bead_seat_diameter_mm`. Cuadro y horquilla tienen `max_tire_width_mm`.
  Llanta, neumático, rueda y fondo protector eligen un BSD de la misma lista
  de 20 opciones. En la horquilla el BSD es un entero positivo.
- **Neumático.** `tire_etrto` es texto (`54-622`). En `tire_width_mm` anota
  el ancho nominal del código y en `wheel_size` el aro comercial. Revisa
  `tire_bead_type`, `tire_tubeless_ready` y `tire_max_pressure_psi`. El
  formulario admite 20 BSD en el código. Si el grabado queda fuera de esa
  lista, conserva la medida original y pide revisar la ficha.
- **Llanta.** `rim_internal_width_mm` y `rim_external_width_mm` distinguen
  los anchos. `rim_wall_type` indica el número de paredes y `rim_bead_profile`
  distingue con gancho, sin gancho, tubular y otro. `rim_tubeless_ready` indica si admite tubeless.
  El ancho del fondo protector se elige en `strip_width_mm` y el de la cinta
  tubeless en `tape_width_mm`. Cada ficha tiene su lista de anchos.
- **La tienda** muestra el BSD como el cliente lo pide («29" / 700c») con
  `wheelSizeLabelForBsd` y el ancho en pulgadas y milímetros con
  `tireWidthLabel` (`packages/vinabike_public_core/lib/public_store/utils/public_spec_display.dart`).
- **Motor anterior, apagado en el taller.** `_assessRimFamilyCompatibility`
  y `_assessRimStripFamilyCompatibility` revisaban llanta y fondo. El motor
  sólo cotejaba el ancho de llanta y neumático si ambas fichas lo tenían.
- **La tienda pública** (2026-10-23) ofrece en la ficha de un neumático las
  cámaras en stock con una fila de `tube_fit_rows` de su mismo BSD y un rango
  de ancho que incluye su `tire_width_mm`, y en la de una cámara los
  neumáticos del rango (`get_public_product_fits_v1`). Para confirmar el montaje
  revisa también la válvula, el freno y si lleva inserto.
- **Falta** comparar el neumático con la holgura del cuadro instalado.
  Las fichas de producto tampoco detallan todas las combinaciones de llanta,
  neumático y presión aprobadas para hookless.

## Fuentes

- Sheldon Brown, «Tire Sizing Systems» y «Tire Sizes» (crib sheet).
- Park Tool, «Tire, Wheel and Inner Tube Fit Standards» y «Tubeless Tire
  Compatibility».
- [Schwalbe y Mavic](../fuentes/fabricantes.md) para rotulación, hookless y sellado.
