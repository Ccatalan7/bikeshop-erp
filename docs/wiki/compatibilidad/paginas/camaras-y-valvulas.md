---
titulo: Cámaras y válvulas
resumen: qué cámara va en qué neumático, tipos de válvula, agujero de la llanta y largo de válvula
fuentes: [sheldon-brown, park-tool, fabricantes]
k: [K14, K15]
claves_bici: [valveType, frontTireBsdMm, rearTireBsdMm]
claves_producto: [tube_fit_rows, bead_seat_diameter_mm, valve_standard, valve_length_mm_value, valve_base_shape, valve_core_removable, tube_has_sealant, tube_material, rim_profile_height_mm, rim_external_width_mm]
revisado: 2027-01-01
---

# Cámaras y válvulas

## Lo esencial

- Lee el código del neumático ([ruedas-y-neumaticos.md](ruedas-y-neumaticos.md)).
  Busca en la cámara **el mismo BSD y un rango que incluya ese ancho**.
  Algunas cubren 630 y 622 cuando el fabricante declara ambas medidas [SB][PT].
- Una cámara chica puede estirarse demasiado y pincharse. Una grande puede
  plegarse o estorbar el asiento del talón [SB][PT]. El rango no es un filo:
  en el taller se han puesto 3 y 4 mm bajo el ancho del neumático, mejor atrás
  que adelante [Taller]. Más lejos que eso se busca la que corresponde.
- **Con inserto**, sigue su tabla. Tannus Armour para neumáticos de 50–63 mm en BSD 584 recomienda cámara de 44–54 mm en BSD 584 [Fab].
- **Revisa el freno.** La cámara Tubolito S-Tubo-ROAD sólo admite freno de disco [Fab].
- Comprueba que la válvula pase por la llanta y que quede suficiente vástago
  libre para conectar el bombín [PT][Fab].

## Tipos de válvula

| Válvula | Diámetro del vástago | Agujero de llanta | Notas |
|---|---|---|---|
| Presta (francesa, «fina») | ~6 mm | ~6,5 mm | ruta, MTB media y alta, tuerca de cierre |
| Schrader (americana, «de auto») | ~8 mm | ~8,5 mm | bicis de paseo, infantiles, BMX |
| Dunlop / Woods | cuerpo ancho, se infla como Presta | agujero de Schrader | bicis holandesas y asiáticas |

[PT][SB][Fab]

- Mide el paso por **ambas paredes** si la llanta es doble. Puede tener 6,5 mm
  por fuera y 8,5 mm por dentro, donde el borde puede cortar la base de la
  Presta. Apretar más la tuerca agrava el riesgo [Fab].
- Prefiere una cámara con la válvula correcta. No perfores carbono ni llantas de
  menos de 15 mm de ancho exterior. En las demás, confirma que el fabricante
  de la llanta permita agrandar el hoyo antes de intervenir [PT][Taller].
- Para Presta en un hoyo de Schrader, comprueba que cámara y llanta admitan el buje reductor [PT][Fab].
- **Aerothan.** El instructivo limita el hoyo a 6,5 mm y la guía de preguntas admite 8,5 mm con buje. Si la versión no aclara cuál rige, deja el montaje sin confirmar [Fab].

## Largo de válvula

- Mide el alto del perfil y suma lo que necesita agarrar el cabezal del
  bombín. En una llanta alta puede hacer falta una válvula de 60 u 80 mm o un
  extensor compatible con el tipo de obús [PT][Fab].
- Para sellar con válvula tubeless, la **forma de la base** (redonda, cónica)
  debe calzar con el canal de la llanta [PT][Taller].

## Trampas frecuentes

- Vender por «27.5 × 2.1» sin confirmar el ancho nominal y el BSD [PT].
- Usar una cámara para montar un neumático sin aprobación para llanta
  hookless. La exigencia sigue vigente con cámara [Fab].
- Confundir una cámara con líquido antipinchazos con un sistema tubeless [Taller].

## En Vinabike

- **Bici.** `valveType` indica la familia de válvula para la bici completa.
  Verifica el hoyo de cada llanta. Los BSD de neumático van en
  `frontTireBsdMm` y `rearTireBsdMm`.
- **Cámara.** Cada fila de `tube_fit_rows` reúne `bead_seat_diameter_mm`,
  `width_min_mm` y `width_max_mm`. Hay una fila por BSD declarado. La cámara
  también registra `tube_material` y `tube_has_sealant`.
- **Válvula.** Cámara y válvula tubeless usan `valve_standard`,
  `valve_length_mm_value` (un largo en mm elegido de la lista) y
  `valve_core_removable`. La segunda añade
  `valve_base_shape`. En la llanta, `valve_standard` describe el hoyo,
  `rim_profile_height_mm` el alto y `rim_external_width_mm` el ancho exterior.
  Faltan las medidas de ambos pasos y las restricciones de la cámara por
  freno o inserto. Compruébalas en la pieza y su manual.
- **Anchos observados en el taller** (`fit_tire_widths_internal`, 2026-12-22).
  En 29″ se observaron 56 y 57 mm, en 27,5″ de 53 a 57, en 26″ de 44 a 60 y
  en 700C de 25 a 38. Sirven para ordenar la búsqueda. Pide el código antes
  de decidir: en 95 cámaras puestas en un año, con sólo el aro la elegida no se
  distinguía de otras 57; con el ancho del neumático, de 14.
- **Solicitud de repuesto.** «Pinchado» en el Diagnóstico rápido o «Estado de la
  cámara» en la hoja (`tube_condition` de esa rueda) piden la cámara
  (`tube:tubes`). Ofrece primero las de su aro que hay en la bodega, por nombre.
  Elige una persona.
- **Motor nuevo.** `fit_tube_internal` coteja diámetro y ancho por fila.
  Para el ancho nominal, hasta 5 mm sobre el máximo o 3 mm bajo el mínimo
  dejan el calce sin confirmar. Las conversiones aproximadas tienen un margen
  de 1 mm en el cálculo. Ningún margen amplía el rango del fabricante.
  Si el cálculo propone un reductor para Presta, confirma
  ambos pasos y el permiso del fabricante para ese montaje. El cálculo
  sólo revisa el largo cuando tiene tanto el mínimo como el largo de válvula.
- **Motor anterior, apagado en el taller.** `_assessTubeFamilyCompatibility`,
  `_assessTubelessValveFamilyCompatibility` y `_assessTubelessConsumableFamilyCompatibility`.
- **Inventario del asistente** (`assistant_search_inventory_v8`, 2026-12-19).
  Para 700 × 28 o 28-622 busca una misma fila de `tube_fit_rows` con BSD 622
  y un intervalo que incluya 28 mm. Si se pide válvula, contrasta
  `valve_standard` y el largo numérico `valve_length_mm_value` cuando se
  especifica. La ficha vigente prevalece sobre un nombre contradictorio.
  Una medida que depende del rótulo se distingue de una confirmada por ficha.
  A falta de medida suficiente queda por comprobar. El ancho por sí solo
  tampoco determina la válvula [PT].
- La tienda publica como dato deducido (`inferred`) que una cámara es de butilo
  y sin líquido cuando el nombre no dice otra cosa (229 datos, 2026-10-01).

## Fuentes

- Park Tool, «Tire, Wheel and Inner Tube Fit Standards».
- Sheldon Brown, «Inner Tubes», glosario y «Tire Sizing Systems».
- [Schwalbe, Continental, Tannus y Tubolito](../fuentes/fabricantes.md) para
  válvulas, insertos y restricciones por modelo.
