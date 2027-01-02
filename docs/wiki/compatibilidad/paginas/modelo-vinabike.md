---
titulo: Cómo guarda y juzga Vinabike la compatibilidad
resumen: el mapa entre el oficio y el sistema — ficha de la bici, ficha técnica del producto, motor, reglas en la base y el Master Schema
fuentes: [bike-matrix]
k: [K36, K51]
claves_bici: [drivetrainPlatform, drivetrainPlatformFamily, shiftActuationFamily, largestCogTeeth, rearLargestCogTeeth, chainWidthFamily, bikeType, wheelSize, brakeType, rimBrakeFamily, suspensionLayout, frontHubSpacingMm, rearHubSpacingMm, freehubType, drivetrainSpeeds, drivetrainConfig, frontSpokeHoles, rearSpokeHoles, valveType, bottomBracketFamily, bbShellWidthMm, bbShellDiameterMm, spindleInterface, frontAxleInterface, rearAxleInterface, frontBrakeFluidType, rearBrakeFluidType, frontRotorSizeMm, rearRotorSizeMm, steererFit, headsetUpperShis, headsetLowerShis, handlebarClampMm, controlsBarDiameterMm, seatpostDiameterMm, seatpostKind]
claves_producto: [bead_seat_diameter_mm, hub_old_mm, axle_type, spoke_hole_count, freehub_type, cassette_spline_standard, chain_speeds, shift_actuation_family, bb_shell_standard, crank_axle_interface_declarations, brake_type, rotor_diameter_mm, fluid_type, valve_type, steerer_fit, bar_clamp_diameter_mm, grip_area_diameter_mm, handlebar_clamp_mm, grip_bar_nominal_diameter_mm, stem_steerer_clamp_diameter_mm, seatpost_diameter_mm, seatpost_kind, rider_height_min_cm, rider_height_max_cm, frame_geometry_measurements]
revisado: 2026-12-22
---

# Cómo guarda y juzga Vinabike la compatibilidad

Esta es la página «maestra»: une el oficio (las demás páginas) con dónde vive
cada cosa en el sistema. Cuando el Master Schema y esta página no coincidan,
manda el código y la base viva; se corrige la que esté atrasada.

## Dónde vive la verdad

| Pieza | Dónde | Qué guarda |
|---|---|---|
| **Ficha de la bici** | `bikes` + `bike_profiles.technical_profile` | el estado real de esa bici (kernel V1 y detalle); cambia cuando un trabajo cambia partes |
| **Catálogo de bicis** | `bike_catalog` | la ficha de fábrica por versión y año; punto de partida. Desde el 2026-12-22 la aprende cada bici fotografiada; lo que trae va sin confirmar |
| **Ficha técnica del producto** | `spec_facts` sobre `spec_definitions` y `spec_templates` por familia. Desde el 2026-12-23 cada ficha es corta: lo principal, que decide si calza, y otros datos | cada dato del producto con su origen (`mechanic`, `supplier_text`, `research`, `inferred`…). Claude la llena al crear el producto con lo que es seguro |
| **Reglas que la base hace cumplir** | `form_contract` de cada plantilla, `field_applicability`, `row_conditions`, funciones `spec_*_internal_v1` | qué opciones valen, qué campo aplica cuando otro tiene cierto valor, filas válidas |
| **El motor del taller** | `BikeProductCompatibilityService` (`lib/modules/bikeshop/services/`) | compara bici y producto en 26 familias; devuelve *Compatible*, *Revisar* o *No compatible* con detalle. **Apagado en el taller desde el 2026-11-30** (ver abajo) |
| **Evidencia** | registro K01–K53 (`docs/architecture/bicycle-compatibility-knowledge.md`) | afirmaciones de un modelo concreto con su fuente |
| **Método y conceptos** | este wiki | el oficio y el mapa |

## Apagado en el taller desde el 2026-11-30

El dueño apagó la compatibilidad en el taller: «no más chequeo de
compatibilidad por ahora». Dijo que el motor «está super mal hecho, por
agentes antiguos». El freno del cierre había rechazado 31 cierres en 45 días.
Un trabajo de trece líneas terminó cancelado porque no se pudo cerrar. Además,
el buscador del trabajo escondía los repuestos que el motor juzgaba
incompatibles.

Apagado quiere decir esto:
- Nada del taller se detiene por compatibilidad: ni el cierre, ni la línea
  de un trabajo terminado, ni «Configurar».
- El buscador muestra todo, en su orden.
- La línea ya no dice si la pieza calza.
- La ficha de la bici sigue tomando lo instalado cuando calza limpio. Lo
  demás queda como aviso en la historia de la bici.
- Qué pieza tiene puesta la bici se calcula al abrirla (`bike_memory_v1`), con la
  ficha técnica de cada repuesto y no con su nombre. Borrar un trabajo devuelve la
  pieza anterior; lo que ya pasó a la ficha técnica se queda.
- Horquilla, cambio, bielas, piñón y neumáticos se leen de la foto o de la ficha de
  fábrica y se confirman o se cambian a mano (`confirmedObservations`). Todavía son
  texto: el motor no los compara.

Hay dos interruptores, uno en la base y otro en la app.
`workshop_compatibility_checks_enabled()` está en la base
(`20261130210000_workshop_compatibility_checks_off.sql`) y
`kWorkshopCompatibilityChecks` en la app. Las pruebas del motor lo encienden en
su transacción.

**No se vuelve a encender ese motor: se hace uno nuevo**, por familia, empezando
por cámaras. Qué recibe, qué contesta, con qué certeza puede hablar,
su examen (con los cuatro trabajos reales que el anterior frenó) y cuándo se
enciende una familia están en el Master Schema §6.

## Lo que el motor anterior ya sabía

Para que el nuevo no lo vuelva a aprender:

- **El orden.** Primero lo que parte aguas (rosca o cassette, disco o herradura),
  después la familia, después la medida. Sólo la interfaz real resuelta da un
  «calza».
- **Piñones.** Núcleo y cantidad no bastan: quedan el rango, el separador y la
  generación del cuerpo. HG, HG Road 11, Micro Spline, XD, XDR, Campagnolo y N3W
  son cuerpos distintos ([núcleos](nucleos-y-cassettes.md)).
- **Qué recibe la maza.** `hub_drive_receiver_kind` dice núcleo de cassette, rosca
  para rueda libre, rosca fija o driver BMX; no dice el estriado. Un núcleo de
  cassette descarta una bici de rueda libre; frente a una de cassette, el estriado
  sigue sin confirmar.
- **Juegos y kits.** Un juego de mazas describe cada una en su fila, y un kit se
  juzga pieza por pieza. Uno que no dice qué trae queda sin confirmar.
- **Cambio trasero.** Además de las velocidades: tiro, piñón mayor, capacidad, largo
  de la caja y montaje. **Desviador:** montaje, sentido del tiro y tamaño del plato,
  y sólo en 2× o 3×.
- **Mandos.** El lado dice si su número son platos (2 o 3) o piñones (5 a 13). Un par
  se mira por los dos lados. Uno de fricción acepta cualquier tiro
  ([cambios](cambios-y-mandos.md)).
- **Las tablas del fabricante.** Si trae configuraciones y ninguna calza, es una duda
  con su lista, no una aprobación. Una negación escrita («Incompatible declarado»)
  descarta aunque las medidas coincidan.
- **Diámetros.** 29" y 700c son 622; 27,5" es 584. Las etiquetas 26", 24", 20" y 16"
  cubren varios: un producto fuera del conjunto no calza, y uno dentro falta
  confirmarlo ([ruedas](ruedas-y-neumaticos.md)).
- **Motor y bielas.** Con familia, ancho y eje iguales todavía faltan la línea de
  cadena, el montaje y el largo de biela.
- **Un nombre en el campo equivocado** («Shimano» en la familia de tiro) no es la
  plataforma exacta.

**Al consultar la ficha de la bici en la base:** cada dato vive en
`technical_profile -> 'values'`, su origen en `-> 'sources'` y si está
confirmado en `-> 'confirmed'`. Preguntar `technical_profile ? 'rearWheelBsdMm'`
devuelve cero aunque haya datos. El 2026-11-25 eso casi deja escrito en la
guía que ninguna ficha tenía la llanta: tenían 12.

## El kernel de la bici y su pareja en el producto

| Concepto | Ficha de la bici | Ficha del producto | Página |
|---|---|---|---|
| Tipo de bici | `bikeType` | — | [principios](principios.md) |
| Diámetro de rueda | `wheelSize`, `front/rearWheelBsdMm`, `front/rearRimBsdMm`, `front/rearTireBsdMm` | `bead_seat_diameter_mm`, `rim_etrto`, `tire_etrto`, `tube_fit_rows` | [ruedas](ruedas-y-neumaticos.md) |
| Válvula | `valveType` | `valve_type`, `rim_valve_bore_mm`, `valve_length_mm` | [cámaras](camaras-y-valvulas.md) |
| Espaciado de maza | `frontHubSpacingMm`, `rearHubSpacingMm` | `hub_old_mm`, `front_hub_old_mm`, `rear_hub_old_mm` | [mazas](mazas-ejes-y-espaciado.md) |
| Eje | `frontAxleInterface`, `rearAxleInterface` | `axle_type`, `hub_axle_diameter_mm` | [mazas](mazas-ejes-y-espaciado.md) |
| Rayos | `frontSpokeHoles`, `rearSpokeHoles` | `spoke_hole_count` | [mazas](mazas-ejes-y-espaciado.md) |
| Núcleo | `freehubType` | `freehub_type`, `cassette_spline_standard`, `rear_drive_interface`, `freehub_bodies_accepted` | [núcleos](nucleos-y-cassettes.md) |
| Velocidades y configuración | `drivetrainConfig` (piñones de atrás = segundo número), `drivetrainSpeeds` (marchas totales) | `chain_speeds`, `sprocket_count`, `*_application_configurations` | [cadenas](cadenas.md), [cambios](cambios-y-mandos.md) |
| Plataforma de transmisión | `drivetrainPlatform`, `drivetrainPlatformFamily` (Eagle, T-Type, Flattop, LINKGLIDE, CUES, Dyna-Sys…) | `chain_profile_family`, `rear_derailleur_compatibility_claims` | [cambios](cambios-y-mandos.md), [cadenas](cadenas.md) |
| Familia de tiro | `shiftActuationFamily` | `shift_actuation_family`, `rear_derailleur_actuation_ratio_declaration` | [cambios](cambios-y-mandos.md) |
| Piñón mayor instalado | `largestCogTeeth`, `rearLargestCogTeeth` | `largest_cog_teeth`, `rear_derailleur_max_teeth` | [cambios](cambios-y-mandos.md) |
| Ancho de cadena | `chainWidthFamily` | `chain_width_family` | [cadenas](cadenas.md) |
| Motor | `bottomBracketFamily`, `bbShellWidthMm`, `bbShellDiameterMm`, `spindleInterface` | `bb_shell_standard`, `bb_accepted_spindles`, `crank_axle_interface_declarations` | [motor](pedalier.md), [bielas](bielas-y-platos.md) |
| Freno | `brakeType`, `rimBrakeFamily` | `brake_type`, `caliper_mount`, `lever_cable_pull` | [disco](frenos-de-disco.md), [llanta](frenos-de-llanta.md) |
| Disco | `frontRotorSizeMm`, `rearRotorSizeMm` | `rotor_diameter_mm`, `max_rotor_mm`, `rotor_adapter_fitments` | [disco](frenos-de-disco.md) |
| Líquido de freno | `frontBrakeFluidType`, `rearBrakeFluidType` | `fluid_type`, `brake_fluid_declarations` | [hidráulicos](frenos-hidraulicos.md) |
| Suspensión | `suspensionLayout` | `fork_kind`, `eye_to_eye_mm`, `stroke_mm` | [suspensión](suspension.md) |
| Dirección | `steererFit`, `headsetUpperShis`, `headsetLowerShis` | `steerer_fit`, `headset_upper_shis`, `headset_lower_shis`, `stem_steerer_clamp_diameter_mm` | [dirección](direccion.md) |
| Manubrio y tee | `handlebarClampMm` (la abrazadera del manubrio), `controlsBarDiameterMm` (zona de mandos) | `bar_clamp_diameter_mm` (manubrio; el tee sólo en la matriz de la app), `grip_area_diameter_mm`, `handlebar_clamp_mm` (manillas y mandos), `grip_bar_nominal_diameter_mm` (puños) | [manubrio](manubrio-potencia-y-tija.md) |
| Tija | `seatpostDiameterMm`, `seatpostKind` | `seatpost_diameter_mm`, `seatpost_kind` | [manubrio](manubrio-potencia-y-tija.md) |

**Para quién es una talla no es compatibilidad de partes** (2026-12-15). La
estatura recomendada de un cuadro o una bici y su reach viven en la ficha del
producto (`rider_height_min_cm`, `rider_height_max_cm` y la fila «Alcance
(reach)» de `frame_geometry_measurements`), y el motor no las juzga. Son un
consejo para elegir talla, con medidas del fabricante: una persona fuera del
rango no hace incompatible nada. Se escriben una vez por talla en «Modelo y
variantes» › «Guía de tallas», quedan en todos los colores y la tienda arma con
ellas su guía
([sitio web](../../sitio-web/paginas/catalogo-y-fichas.md#la-guía-de-tallas-2026-12-15)).
Las otras medidas de la geometría se siguen escribiendo en la ficha técnica.

**De dónde sale el lado de la bici** (`20270102150000`, 2027-01-01). Cada madrugada la ficha se llena con lo
que llevan puesto sus ruedas, su transmisión y sus frenos según las fichas de esas piezas, con los servicios
que se le hicieron, con el aro anotado (29 y 700c son 622; 27,5 es 584; una MTB de 26 es 559) y con lo que su
modelo trae en todas sus versiones. Sólo llena lo vacío, queda sin confirmar y `bike_fact_reasons` dice de
dónde salió. Un «26» que no es de montaña no se convierte: puede ser 559, 571 o 590.

La bici y el producto comparten **conceptos y posiciones, no nombres de campo**:
`spoke_hole_count` de una llanta trasera corresponde a `rearSpokeHoles` (visión
del dueño, 2026-09-27, «matriz de compatibilidad unificada»).

## Qué medidas buscar al reponer (2026-12-20)

En Compras, `stock_need_fit_internal` resume los datos escritos en las fichas
vigentes de la misma necesidad. Cada ficha vota una vez por campo, con sus
opciones y configuraciones completas. Debe haber dato en la mitad de las
fichas y coincidencia en tres de cada cuatro respuestas. Si falta, queda
sin confirmar. El rol `compatibility` de `form_contract.semantic_roles`
marca los datos decisivos. Sin rol manda `is_compatibility_relevant`.
El resumen orienta la reposición. No juzga una publicación ni el montaje
en una bici y deja apagado el motor del taller.

### Con qué se agrupa lo que se repone (2026-12-29)

`stock_need_internal` junta los productos que se reemplazan entre sí: marca y proveedor no
separan. Lee la ficha y, si no lo dice, el nombre. Sin la medida que decide, el producto no
entra en ningún grupo.

| Pieza | Se separa por | Queda junto a propósito |
|---|---|---|
| Cámara, neumático | aro, clase de ancho, válvula; el 1 3/8 aparte del ancho en decimales ([ruedas](ruedas-y-neumaticos.md)) | válvula de 48 y de 60 mm |
| Cadena, unión | velocidades; T-Type aparte ([cadenas](cadenas.md)) | 6, 7 y 8 v |
| Cassette, piñón | velocidades y núcleo (HG, Micro Spline, XD, ruta); de 8 a 10 v, 40 dientes o más aparte ([núcleos](nucleos-y-cassettes.md)) | hasta 36 dientes |
| Cambio trasero | velocidades; en 6 y 7 v, directo o con pata; CUES y ruta de 9 v aparte ([cambios](cambios-y-mandos.md)) | los que suben a 28 y a 34 dientes |
| Cambio delantero | abrazadera y por dónde llega el cable; ruta aparte ([desviador delantero](desviador-delantero.md)) | tiro por arriba y doble |
| Manilla de cambio | velocidades, izquierda, par, CUES, integrada de ruta | derecha suelta o de un juego |
| Maza | delantera o trasera, hoyos, lo que recibe atrás (hilo, cada núcleo, BMX, piñón fijo), si lleva disco y cómo, eje pasante con su medida ([mazas](mazas-ejes-y-espaciado.md)) | rodamientos y color |
| Disco | diámetro, centerlock, grosor de 2,3 mm; el de 160, en dos gamas ([disco](frenos-de-disco.md)) | el resto de los modelos |
| Freno de llanta | V-brake, tiro lateral, U-brake; la manilla, tiro largo o corto; el patín, V-brake, ruta o poste liso ([llanta](frenos-de-llanta.md)) | alcance |
| Motor y dirección | ancho de caja y largo del eje; la semi integrada, por la taza de abajo ([motor](pedalier.md), [dirección](direccion.md)) | marca del eje cuadrado |
| Volante, biela izquierda | platos; eje incorporado aparte ([bielas](bielas-y-platos.md)) | largo |
| Fundas y piolas | freno o cambio; la punta de la piola aparte del tope de la funda ([cables](cables-y-fundas.md)) | color |
| Accesorios | bombín de mano, de pie o de suspensión; candado de cable o en U; pedal de 1/2; de niño aparte en puños y asiento | modelo |

Lo que las fichas no guardan no separa: paso de rosca de un eje, orientación del cuadrado
(JIS o ISO), línea de cadena, alcance de una herradura. Quien compra lo mira en `differs`.

### La publicación que se está mirando (2026-12-20)

`AliListingAdvisor` compara contra esos campos decisivos con el comparador de
portales. Lee hasta tres fotos de la opción, título y propiedades. La fuente
es obligatoria y se guarda con la línea. Una lista de diámetros en un título
no identifica el seleccionado. Una contradicción explícita da «No calza».
Si falta un dato decisivo, dice «Falta saber». El modelo no vota.
Para las [pastillas](frenos-de-disco.md), los códigos se interpretan
junto con la marca de la pastilla y la forma completa. La marca del freno
anunciado como compatible no identifica al fabricante de la pastilla.
En cámaras y neumáticos se contrasta además la clave del grupo con
el aro y la clase de ancho que lee `stock_need_internal`. No basta con
que coincida la válvula. Una opción aún sin elegir queda pendiente.
`differs` presenta hasta cinco valores por campo y permite señalar
medidas por confirmar sin descartar la pieza.
Ver `test/unit/ali_listing_advisor_test.dart`.

## Huecos conocidos (2026-10-02)

- La bici no guarda: postiza del cuadro, neumático más ancho que admite el
  cuadro, disco máximo del cuadro. (Dirección, manubrio y tija sí desde
  20261002170000.)
- Ninguna dirección del inventario dice su SHIS (2026-10-02): los dos datos de
  dirección de la bici se eligen a mano hasta que el inventario los diga.
- El motor de compatibilidad no tiene familia para amortiguadores; horquilla, tee, manubrio,
  tija, manillas, mandos y puños se juzgan contra la ficha con
  `assessCockpitCompatibility` (`cockpit_compatibility.dart`).
- *Revisar* mezcla «con condiciones», «sin confirmar» y «en conflicto»; el
  contrato tiene los cinco veredictos.
- La tienda no puede todavía decir «calza con tu bici» usando la ficha real del
  cliente, aunque el taller la tenga ([bike-matrix-vs-vinabike.md](bike-matrix-vs-vinabike.md)).
- Tablas de fabricante sin vista de tienda: `freehub_bodies_accepted`,
  `bottom_bracket_required`, `bb_installation_claims`, `bb_shell_ports`,
  `chain_quick_links_supplied`, conectores hidráulicos y adaptadores de freno.

## Antes de cambiar el motor o una ficha

El Master Schema (§10.3) pide mirar los datos vivos de producción, este wiki, y
después Sheldon Brown, Park Tool y la tabla del fabricante. Lo nuevo que se aprenda
se escribe aquí antes de cerrar la tarea.

## Fuentes

- `BIKE_WORKSHOP_MASTER_SCHEMA.md` (§3 certeza, §5.2 relaciones, §6 motor, §8.2
  confirmar y cambiar).
- `docs/architecture/product-technical-specifications-contract.md`.
- `lib/modules/bikeshop/services/bike_product_compatibility_service.dart` y
  `lib/shared/models/product_compatibility.dart`.
- Lectura de `spec_definitions` en producción, 2026-10-02.
