---
titulo: Frenos de disco y adaptadores
resumen: montajes IS, post mount y flat mount, diámetro y grosor del disco, unión con la maza, adaptadores y pastillas
fuentes: [park-tool, fabricantes]
k: [K09, K24, K25, K47]
claves_bici: [brakeType, frontRotorSizeMm, rearRotorSizeMm, frontRotorMount, rearRotorMount]
claves_producto: [brake_mount, max_rotor_mm, brake_mount_rear, max_rotor_rear_mm, caliper_mount_interface, pad_shape_code, brake_position, cable_pull_required, lever_cable_pull, fluid_type, rotor_diameter_mm_value, rotor_mount_type, rotor_nominal_thickness_mm, rotor_wear_limit_mm, pad_compound_restriction, hub_rotor_mount_present, frame_mount, caliper_mount, rotor_from_mm, adapter_front_rotor_mm, adapter_rear_rotor_mm, hub_interface, rotor_mount_out, adapter_max_rotor_mm, fit_note, compound_type, fits_models, pad_finned]
revisado: 2027-01-01
---

# Frenos de disco y adaptadores

## Lo esencial

Para confirmar el freno de disco revisa estas cinco uniones [K24].

1. **Cáliper ↔ montaje del cuadro/horquilla** (IS, post mount, flat mount), con
   el adaptador que corresponda.
2. **Disco ↔ maza** por su fijación, generalmente 6 pernos o Centerlock.
3. **Disco ↔ cáliper** por el diámetro que admite el montaje con su adaptador y el grosor.
4. **Pastilla ↔ cáliper y disco** por forma, retén, espacio para las aletas
   y compuesto admitido por el disco [K25][Fab].
5. **Manilla ↔ cáliper** del mismo sistema hidráulico
   ([frenos-hidraulicos.md](frenos-hidraulicos.md)) o mecánico con el tiro
   correcto ([frenos-de-llanta.md](frenos-de-llanta.md)).

## Montajes del cáliper

| Montaje | Cómo se reconoce | Notas |
|---|---|---|
| **IS** (International Standard) | dos agujeros sin rosca con pernos transversales | para un cáliper post mount necesitas adaptador IS→PM |
| **Post mount** (PM) | dos postes con hilo en el cuadro o la horquilla; los hoyos del cáliper dejan centrarlo | común en MTB. Confirma el disco nativo del cuadro o la horquilla (PM160, PM180…) |
| **Flat mount** (FM) | apoyo plano del cáliper | común en ruta y gravel. Revisa montaje delantero o trasero y diámetro de disco admitido |

[PT][Taller]

## Tamaño de disco y adaptadores

- Tamaños comunes: **140, 160, 180, 203** mm (y 220 en descenso y e-bike) [PT].
- Para elegir **adaptador de cáliper**, revisa si va adelante o atrás, qué
  montaje recibe, qué cáliper admite y de qué diámetro a cuál permite pasar.
  En PM160, +20 da 180 mm y +43 da 203 mm [K09][K47].
- El fabricante del cuadro u horquilla fija el **disco máximo**; un adaptador no
  autoriza pasarlo [Fab][Taller].

## Disco y maza

| Unión | Detalle |
|---|---|
| 6 pernos | Círculo de hoyos de 44 mm. Confirma la cabeza de los pernos (suele ser T25) y el torque indicado para el conjunto. [PT][Fab] |
| Centerlock | Estriado con anillo. Elige la herramienta por las estrías internas o muescas externas del anillo y el espacio libre junto al eje ([herramientas.md](herramientas.md)). [PT] |
| Fijaciones específicas | Rohloff SPEEDHUB de disco lleva 4 pernos y Tektro TR160-47 lleva 5. [Fab] |

- En Shimano C-612, el anillo sólo de estrías internas sirve adelante con
  cierre rápido o pasante de 12 mm. Para 15 o 20 mm usa las muescas externas.
  Atrás revisa el modelo de maza en la tabla [Fab].
- Un **adaptador de disco** permite montar ciertos discos de 6 pernos en una
  maza Centerlock. Ese adaptador no permite el montaje inverso [PT][Fab].
- El Shimano SM-RTAD05 admite hasta 203 mm y excluye SM-RT86 y SM-RT76 [Fab].

## Grosor y compuesto

- Revisa el **grosor** nuevo del disco y el admitido por el cáliper. Un disco
  más grueso puede rozar o quedar fuera de medida [Fab][Taller].
- Si el disco indica **sólo pastilla orgánica (resina)**, descarta la metálica [Fab].
- Compara el espesor medido en la pista con **el mínimo grabado en ese disco**
  o el del manual del modelo. Si falta, confirma el modelo antes de decidir [Fab][Taller].
  - Shimano DM-MDBR001 pide cambiar con 1,5 mm o menos, o si asoma el aluminio [Fab].
  - SRAM indica 1,55 mm para discos de 1,85 mm y 1,7 mm para los de 2 mm.
    Un HS2 de 1,6 mm ya está bajo el mínimo [Fab].
  - En Magura, el mínimo del MDR-P de 2 mm es 1,8 mm y el del MDR-S CORE 2.5 es 2,1 mm [Fab].

## La forma de la pastilla

Confirma la forma y la retención para el cáliper exacto. La marca y el número
de pistones por sí solos dejan la elección sin confirmar [K25]. La guía de
SRAM distingue estas formas [Fab].

| Forma | Cálipers |
|---|---|
| Chica | Level de 2 pistones y cáliper de dos piezas (T, TL, TLM, Ultimate) y los de ruta de dos piezas (RED, Force, Rival, Apex). Los fabricantes de repuesto venden la misma para DB1, DB3, DB5 y Avid Elixir |
| Chica asimétrica | monobloque de ruta (RED, Force), Level TLM y Ultimate monobloque, HydroR |
| Mediana | Guide, G2, Trail, Level Stealth de 4 pistones |
| Grande | Code (2011 en adelante), DB4, DB6, DB8, Guide RE, G2 RE |
| Extra grande | Maven |
| Avid antiguas | BB7 y Juicy comparten una; BB5 tiene la suya |

- Revisa el cáliper exacto. En Level hay tres formas. DB5 va con la chica y
  DB8 con la grande [Fab][Taller].
- Al pasar de orgánico a metálico o al revés, SRAM pide disco nuevo [Fab].

En Shimano, cruza **el código completo del cáliper y el de la pastilla**.
La primera letra orienta sobre la forma. Los códigos de cáliper son modelos
individuales. Para cambiar a una pastilla con aletas, confirma que figure
para ese cáliper [Fab].

| Pastilla | Aletas | Ejemplos de cálipers admitidos [Fab] |
|---|---|---|
| B05S | Sin | BR-M315, BR-M375, BR-MT200, BR-MT400, BR-MT410, BR-MT500, BR-TX805 |
| G05S | Sin | BR-M6000, BR-M6100, BR-M7100, BR-M8100, BR-CX77 |
| J04C | Con | BR-M6000, BR-M6100, BR-M7100, BR-M8100 |
| D03S | Sin | BR-MT420, BR-MT520, BR-M6120, BR-M7120, BR-M8020, BR-M8120 |
| H03C | Con | BR-M8020, BR-M820, BR-M640 |
| N03A | Con | BR-M7120, BR-M8120, BR-M9120, BR-U8020 |

**D y H no son intercambiables por regla general.** Para BR-M8120, Shimano
admite D03S sin aletas y N03A con aletas. H03C no figura para ese cáliper [Fab].

Los repuestos se siguen vendiendo con los códigos de antes. Son la misma forma
de otra generación, sin aletas [Fab]:

| Forma | Códigos | Cálipers de generaciones anteriores |
|---|---|---|
| B | B01S, B03S, B05S | M315 a M575 (la mayoría), T615, T675 |
| G | G03S, G05S | M615, M666, M675, M785, M985, M987, M9000, S700, R785 |
| D | D01S, D03S | M640, M810, M820, MT620 |
| A | A01S | M535, M545, M585, M665, M765, M775, M800, M965 a M975 |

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
| Elixir, DB1, DB3, DB5 y Level de forma chica simétrica | DS-06S | 02D |
| SRAM Guide, G2 y Trail | DS-15S | 02F |
| Magura MT2, MT4, MT6 y MT8 | DS-09S | 03F |
| Zoom de piola (redonda con lengüeta, 18,5 × 23,1 mm) | DS-11S | 11C |
| Redonda de 23,5 mm (JAK-5, B777) | DS-19S | |

Otras formas que traen de fábrica las bicis que llegan [Fab]:

| Forma | Cálipers | Repuesto |
|---|---|---|
| K de Shimano (con aletas, L) | BR-RX400, R7070, RS505, RS805, M9100 | K05S, K04S |
| Tektro antigua | IO y Novela de antes de 2010 | N11.11 |
| Tektro nueva | Novela desde 2010, IOX y Lyra | IOX.11, L10.11 |
| Hayes CX, MX y Sole | CX Expert, CX Comp, MX-2 a MX-4, Bengal MB606 | Kool-Stop D220, PH02 |
| Hayes HFX-9 | HFX-Mag, MX-1, Promax DSK-908 | EBC CFA277 |
| Hayes Ryde | Dyno, Radar, Stroker Ryde, Prime | EBC CFA466 |

La K y la G de Shimano son formas distintas. Un Novela se pide con foto: según el
año lleva una u otra.

Las referencias de DUST y ZTTO orientan la búsqueda por publicación y silueta.
Antes de instalar verifica el cáliper, el retén y la forma completa. La MJ-944
(26 × 16 mm) sigue sin cáliper confirmado [Taller].

## Trampas frecuentes

- Vender un adaptador «+20» sin saber si el montaje es PM160 o PM180.
- Un cáliper post mount en un cuadro IS sin el adaptador IS→PM.
- Disco de otro grosor: roza o la pastilla no alcanza.

## En Vinabike

- **Bici.** `brakeType` distingue disco mecánico e hidráulico. Al cambiar el
  disco, `rotor_diameter_mm_value` actualiza sólo el diámetro del disco de
  esa rueda (`frontRotorSizeMm` o `rearRotorSizeMm`). Se conserva el BSD de la llanta.
  La maza aporta la fijación (`frontRotorMount` o `rearRotorMount`). El enlace
  reconoce 6 pernos y Centerlock. Los otros montajes requieren revisión.
- **Soportes y cáliper.** La horquilla declara `brake_mount` y `max_rotor_mm`,
  el cuadro `brake_mount_rear` y `max_rotor_rear_mm`. El cáliper y el freno
  de disco declaran `caliper_mount_interface`, `brake_position` y `pad_shape_code`.
  En el mecánico compara `cable_pull_required` con `lever_cable_pull` de la
  manilla. En el hidráulico confirma `fluid_type` y el sistema exacto.
- **Disco.** Además del diámetro, declara `rotor_nominal_thickness_mm`,
  `rotor_wear_limit_mm` y `pad_compound_restriction`. Compara `rotor_mount_type`
  con la maza o rueda, donde `hub_rotor_mount_present` indica si tiene fijación.
- **Adaptador de cáliper.** De `frame_mount` a `caliper_mount`, desde
  `rotor_from_mm` al diámetro por lado (`adapter_front_rotor_mm` o
  `adapter_rear_rotor_mm`).
- **Adaptador de disco.** De `hub_interface` a `rotor_mount_out`, con límite
  `adapter_max_rotor_mm`. Ambos adaptadores admiten `fit_note`. Las tablas
  de combinaciones no figuran en las 107 fichas. Confirma las exclusiones
  en el manual.
- **Pastilla.** `pad_shape_code` agrupa la reposición por forma. Revisa además
  `compound_type`, `pad_finned` y `fits_models`. El retén se verifica aparte.
- **Motor anterior, apagado en el taller.** `_assessRotorFamilyCompatibility`, `_assessDiscBrakeFamilyCompatibility`,
  `_assessHydraulicDiscFamilyCompatibility`,
  `_assessMechanicalDiscFamilyCompatibility` y
  `_assessBrakePadFamilyCompatibility`.
- **Diagnóstico.** El espesor medido en la hoja es distinto del nominal y del
  límite del producto. El umbral documentado para «Delgado» (1,55 mm o menos,
  `20261217140000`) deja fuera un HS2 de 1,6 mm. Verifica el límite del modelo
  aunque la hoja no lo marque.
- **Al reponer** (2026-12-29): el disco de 2,3 mm va aparte del de 1,8, porque roza en un
  cáliper corriente. El de 160 se cuenta en dos gamas. Ver
  [con qué se agrupa lo que se repone](modelo-vinabike.md#con-qué-se-agrupa-lo-que-se-repone-2026-12-29).

## Fuentes

- [Fabricantes](../fuentes/fabricantes.md) reúne la tabla C-612 de Shimano,
  el manual DM-MDBR001, las fichas de pastillas y los ejemplos de fijaciones y desgaste.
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
