---
titulo: Frenos de disco y adaptadores
resumen: montajes IS, post mount y flat mount, tamaño de disco y adaptadores, 6 pernos o Centerlock, grosor y pastillas
fuentes: [park-tool]
k: [K09, K24, K25, K47]
claves_bici: [brakeType, frontRotorSizeMm, rearRotorSizeMm]
claves_producto: [pad_shape_code, caliper_mount, caliper_mount_interface, brake_mount_front, brake_mount_rear, rotor_diameter_mm, rotor_mount_type, rotor_thickness_mm, rotor_nominal_thickness_mm, rotor_adapter_fitments, rotor_from_mm, rotor_to_mm, brake_adapter_fitments, hub_brake_attachment_interfaces, max_rotor_mm, max_rotor_rear_mm, brake_pad_retainer_model]
revisado: 2026-12-20
---

# Frenos de disco y adaptadores

## Lo esencial

Un freno de disco calza cuando cada una de estas parejas coincide ([K24]):

1. **Cáliper ↔ montaje del cuadro/horquilla** (IS, post mount, flat mount), con
   el adaptador que corresponda.
2. **Disco ↔ maza**: 6 pernos o Centerlock.
3. **Disco ↔ cáliper**: diámetro (lo fija el montaje + adaptador) y grosor.
4. **Pastilla ↔ cáliper**: forma y retén de ese cáliper ([K25]).
5. **Manilla ↔ cáliper**: hidráulico del mismo sistema
   ([frenos-hidraulicos.md](frenos-hidraulicos.md)) o mecánico con el tiro
   correcto ([frenos-de-llanta.md](frenos-de-llanta.md)).

## Montajes del cáliper

| Montaje | Cómo se reconoce | Notas |
|---|---|---|
| **IS** (International Standard) | dos agujeros sin rosca con pernos transversales | antiguo; los cálipers actuales (post mount) necesitan adaptador IS→PM |
| **Post mount** (PM) | dos postes roscados; pernos en el sentido del cáliper | MTB actual; cada horquilla o cuadro declara su disco nativo (PM160, PM180…) |
| **Flat mount** (FM) | cáliper plano, pernos desde abajo | ruta y gravel; disco nativo 140 o 160 |

[PT][Taller]

## Tamaño de disco y adaptadores

- Tamaños comunes: **140, 160, 180, 203** mm (y 220 en descenso y e-bike) [PT].
- Un **adaptador** sube el disco desde el tamaño nativo del montaje: PM160 + 20
  = 180; +43 = 203. Es **direccional**: dice de qué montaje a qué cáliper y de
  qué disco a qué disco ([K09], [K47]).
- El fabricante del cuadro u horquilla fija el **disco máximo**; un adaptador no
  autoriza pasarlo [Fab][Taller].

## Disco y maza

| Unión | Detalle |
|---|---|
| 6 pernos | círculo de 44 mm, pernos T25 a 4–6 Nm [PT] |
| Centerlock | estriado con anillo; el anillo de estrías internas (herramienta de cassette) va con eje QR; el de muescas externas (herramienta de motor) con eje pasante [PT] |

Un disco de 6 pernos se monta en una maza Centerlock **con adaptador**; un disco
Centerlock **no** se monta en una maza de 6 pernos [PT].

## Grosor y compuesto

- Cada sistema declara el **grosor** del disco nuevo y el mínimo de desgaste
  (por ejemplo 1,8 mm nuevo en Shimano, 2,0 mm en algunos SRAM); un disco más
  grueso puede no entrar en el cáliper [Fab][Taller].
- Hay discos **sólo para pastilla orgánica (resina)**: una metálica los gasta
  rápido [Fab].
- **El mínimo de desgaste depende del disco**, y el que manda es el que trae
  grabado (consultado el 2026-12-18) [Fab]:
  - Shimano: se cambia con 1,5 mm o menos, o cuando asoma el aluminio.
  - SRAM: 1,55 mm en los de 1,85 mm (CenterLine, Paceline) y 1,7 mm en los de
    2 mm (HS2).
  - Magura usa 1,8 mm según una referencia secundaria (Bike Gremlin); sin
    confirmar en su manual.
  - Consecuencia: 1,6 mm está bien en un Shimano y es para cambiar en un HS2.
    Una medida sola no dice si el disco está gastado.

## La forma de la pastilla

La pastilla calza por su forma, no por la marca ni por «2 pistones» ([K25]). La
guía de SRAM separa [Fab]:

| Forma | Cálipers |
|---|---|
| Chica | Level de 2 pistones (T, TL, TLM, Ultimate) y los de ruta de dos piezas (RED, Force, Rival, Apex). Los fabricantes de repuesto venden la misma para DB1, DB3, DB5 y Avid Elixir |
| Chica asimétrica | monobloque de ruta (RED, Force), Level TLM y Ultimate monobloque, HydroR |
| Mediana | Guide, G2, Trail, Level Stealth de 4 pistones |
| Grande | Code (2011 en adelante), DB4, DB6, DB8, Guide RE, G2 RE |
| Extra grande | Maven |
| Avid antiguas | BB7 y Juicy comparten una; BB5 tiene la suya |

- Un Level puede llevar tres formas distintas según el cáliper: el nombre de la
  línea no alcanza. «DB» tampoco: DB5 va con la chica y DB8 con la grande.
- Cambiar de compuesto (orgánico a metálico o al revés) pide disco nuevo, según SRAM.

Shimano nombra la forma con la primera letra del código, y la misma silueta con
disipador lleva otra letra [Fab]:

| Letra | Con disipador | Pistones | Cálipers |
|---|---|---|---|
| B (B01S, B03S, B05S) | | 2 | M315 a M575 (la mayoría), MT200, MT400, MT410, MT500, T615, T675 |
| G (G03S, G05S) | J (J04C) | 2 | M615, M666, M675, M785, M985, M987, M6000 a M8100, M9000, S700, R785 |
| D (D01S, D03S) | H (H03C) | 4 | M640, M810, M820, M8020, M6120, M7120, M8120, MT420, MT520, MT620 |
| N (N03A) | | 4 | M7120, M8120, M9120 |
| A (A01S) | | 2 | antiguos: M535, M545, M585, M665, M765, M775, M800, M965 a M975 |

Las marcas de repuesto tienen numeración propia, y **el mismo número no es la misma
pastilla**: la DS-02S de DUST es la A01S y la MS-02D de ZTTO es la de Elixir. La
letra final del código de ZTTO es la que separa formas.

| Forma | DUST | ZTTO (MS semimetálica, MJ metálica) |
|---|---|---|
| Shimano B | DS-01S | 01B |
| Shimano A | DS-02S | 01D |
| Shimano G | DS-03S | 01F |
| Shimano D | | 01E |
| Avid BB7 y Juicy | DS-05S | 02A |
| Avid BB5 | | 02B |
| Elixir, DB1, DB3, DB5 y Level | DS-06S | 02D |
| SRAM Guide, G2 y Trail | DS-15S | 02F |
| Magura MT2, MT4, MT6 y MT8 | DS-09S | 03F |
| Zoom de piola (redonda de 18 mm con lengüeta) | DS-11S | 11C |
| Redonda de 23,5 mm (JAK-5, B777) | DS-19S | |

La columna de DUST sale de su publicación (01 a 03) y de la foto de cada código; la
de ZTTO, de comparar la silueta de cada código. La MJ-944 (26 × 16 mm) sigue sin cáliper
confirmado.

## Trampas frecuentes

- Vender un adaptador «+20» sin saber si el montaje es PM160 o PM180.
- Un cáliper post mount en un cuadro IS sin el adaptador IS→PM.
- Disco de otro grosor: roza o la pastilla no alcanza.

## En Vinabike

- **Bici:** `brakeType` (disco mecánico o hidráulico) y `frontRotorSizeMm`,
  `rearRotorSizeMm` con valores estándar (el kernel V1 prohíbe texto libre y
  esconde el disco si el freno no es de disco).
- **Producto:** en cálipers `caliper_mount`/`caliper_mount_interface`; en cuadros
  y horquillas `brake_mount_front`/`brake_mount_rear`, `max_rotor_mm`,
  `max_rotor_rear_mm`; en discos `rotor_diameter_mm`, `rotor_mount_type`,
  `rotor_thickness_mm`, `rotor_nominal_thickness_mm`; en adaptadores
  `rotor_adapter_fitments`, `rotor_from_mm`, `rotor_to_mm`,
  `brake_adapter_fitments`; en mazas `hub_brake_attachment_interfaces`; en
  pastillas `pad_shape_code` (la forma, que desde el 2026-12-20 es lo que agrupa
  «Lo que no puede faltar», `20261220090000`; manda sobre el código del nombre desde
  `20261220095000`) y `brake_pad_retainer_model`.
- **Motor:** `_assessRotorFamilyCompatibility`, `_assessDiscBrakeFamilyCompatibility`,
  `_assessHydraulicDiscFamilyCompatibility`,
  `_assessMechanicalDiscFamilyCompatibility` y
  `_assessBrakePadFamilyCompatibility`.
- **Diagnóstico (2026-12-18):** la hoja guarda sólo el espesor medido
  (`rotor_thickness_mm`). El motivo «Delgado», que cuenta como seguridad en el
  presupuesto, sale con 1,55 mm o menos (`20261217140000`), y el formulario pinta
  crítico hasta 1,5 y atención hasta 1,7. Así un HS2 de 1,6 mm no queda como
  peligro. Pendiente: usar el mínimo del disco cuando se sepa (el producto ya
  tiene `rotor_nominal_thickness_mm`) y, si no, pedir mirar el grabado. Hasta esa
  fecha había sólo 6 discos medidos en total (uno entre 1,56 y 1,69 mm).
- **Residuo conocido (2026-10-02):** 4 adaptadores de freno publicados no
  muestran datos en la tienda: su información está en tablas que aún no tienen
  vista de tienda.
- **Al reponer** (2026-12-29): el disco de 2,3 mm va aparte del de 1,8, porque roza en un
  cáliper corriente. El de 160 se cuenta en dos gamas. Ver
  [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- SRAM, «Disc Brake Pad Identification», GEN.0000000006519 Rev J, 2025 (el PDF que
  enlaza sram.com/en/learn/brake-welcome-guide/brake-pads), leído el 2026-12-20: las
  formas y sus cálipers. Elixir y DB1/DB3/DB5 ya no salen en esa revisión; que usan la
  chica lo dicen las publicaciones de dos fabricantes de repuesto, vistas ese día.
- Shimano, fichas de BP-B05S-RX, BP-G05S-RX, BP-J04C-MF, BP-D03S-RX, BP-H03C-MF y
  BP-N03A-RF (bike.shimano.com, «Service & Upgrade Parts»), leídas el 2026-12-20: letra,
  pistones y lista de cálipers. La A sale de las publicaciones de DUST y ZTTO.
- DUST y ZTTO, publicaciones en waybiker.com y fotos del catálogo, vistas el 2026-12-20:
  códigos DS, MS y MJ.
- SRAM, «Brake Service Guide» (sram.com/en/learn/brake-welcome-guide/brake-service-guide),
  leído el 2026-12-18: mínimos de 1,55 y 1,7 mm según el grosor nuevo.
- Shimano, «Service tips» y «Tune-up guide — MTB disc brakes» (bike.shimano.com),
  vistos el 2026-12-18 en resumen del buscador: cambiar con 1,5 mm o menos.
- Park Tool, «Disc Brake Rotor Removal & Installation», «Mechanical Disc Brake
  Alignment» y la ficha DT-5.2 (IS, post mount y flat mount).
