---
titulo: Cómo guarda y juzga Vinabike la compatibilidad
resumen: el mapa entre el oficio y el sistema — ficha de la bici, ficha técnica del producto, motor, reglas en la base y el Master Schema
fuentes: [bike-matrix, sheldon-brown, park-tool, fabricantes]
k: [K36, K51]
claves_bici: [drivetrainPlatform, drivetrainPlatformFamily, shiftActuationFamily, largestCogTeeth, rearLargestCogTeeth, chainWidthFamily, bikeType, wheelSize, brakeType, rimBrakeFamily, suspensionLayout, frontHubSpacingMm, rearHubSpacingMm, freehubType, drivetrainSpeeds, drivetrainConfig, frontSpokeHoles, rearSpokeHoles, valveType, bottomBracketFamily, bbShellWidthMm, bbShellDiameterMm, spindleInterface, frontAxleInterface, rearAxleInterface, frontBrakeFluidType, rearBrakeFluidType, frontRotorSizeMm, rearRotorSizeMm, steererFit, headsetUpperShis, headsetLowerShis, handlebarClampMm, controlsBarDiameterMm, seatpostDiameterMm, seatpostKind, frontWheelBsdMm, rearWheelBsdMm, frontRimBsdMm, rearRimBsdMm, frontTireBsdMm, rearTireBsdMm, frontRotorMount, rearRotorMount]
claves_producto: [bike_kind, bead_seat_diameter_mm, tire_etrto, tire_width_mm, rim_internal_width_mm, rim_bead_profile, rim_wall_type, tube_fit_rows, valve_standard, valve_length_mm_value, hub_old_mm, hub_axle_mount_kind, hub_axle_diameter_mm, axle_type, rear_axle_type, spoke_hole_count, hub_drive_receiver_kind, cassette_spline_standard, freewheel_thread_standard, sprocket_count, chain_speeds, drivetrain_speeds, front_chainring_count, chain_profile_family, shift_technology, shift_actuation_family, shifter_actuation_mode, front_derailleur_cable_pull, front_derailleur_tube_mm, largest_cog_teeth, rear_derailleur_max_teeth, chain_width_family, bb_shell_standard, includes_spindle, bb_shell_width_mm, spindle_interface, spindle_length_mm, bb_shell_widths_mm, spindle_interface_accepted, required_spindle_length_mm, chainline_mm, brake_actuation, rim_brake_family, lever_cable_pull, cable_pull_required, brake_mount, brake_mount_rear, caliper_mount_interface, rotor_diameter_mm_value, rotor_mount_type, rotor_wear_limit_mm, max_rotor_mm, max_rotor_rear_mm, fluid_type, fits_models, fork_kind, travel_mm, eye_to_eye_mm, stroke_mm, shock_mount_kind, steerer_fit, headset_upper_shis, headset_lower_shis, stem_steerer_clamp_diameter_mm, quill_diameter_mm, bar_clamp_diameter_mm, grip_area_diameter_mm, handlebar_clamp_mm, grip_bar_nominal_diameter_mm, seatpost_diameter_mm, seatpost_kind, seat_tube_outer_diameter_mm, rider_height_min_cm, rider_height_max_cm, frame_geometry_measurements, rim_brake_reach_mm, caliper_mount]
revisado: 2027-01-01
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
| **El motor del taller** | `BikeProductCompatibilityService` (`lib/modules/bikeshop/services/`) | compara bici y producto y devuelve *Compatible*, *Revisar* o *No compatible* con detalle. **Apagado en el taller desde el 2026-11-30** (ver abajo) |
| **Evidencia** | registro K01–K54 (`docs/architecture/bicycle-compatibility-knowledge.md`) | afirmaciones de un modelo concreto con su fuente |
| **Método y conceptos** | este wiki | el oficio y el mapa |

## Apagado en el taller desde el 2026-11-30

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

El cálculo nuevo compara por **uniones** (`fit_unions`, 2027-01-02): 84, de 33
tipos de pieza. Cada una dice qué dato de la ficha se compara con qué dato de la
bici, cuánto pesa que no coincida, qué lo resuelve, qué se pregunta y su fuente.
Cámaras y cadenas conservan su propio cálculo. Al resolver el diagnóstico ordena
repuestos sólo en cadenas; las demás familias se encienden de a una (Master
Schema §6.6).

- **Lo que se saca es la mejor pista de lo que va.** La pieza anterior del mismo
  lugar dice cómo es ese lugar, como dato declarado. La que se está evaluando no
  se confirma sola.
- **Coincidir no es confirmar.** Si nadie verificó los dos lados, la respuesta es
  «coincide», no «calza». Una coincidencia ordena; no autoriza el montaje.

## Qué le sirve a una bici (2027-01-02)

`bike_fit_board_v1` responde por tipo de pieza: qué lleva la bici, cuántos
productos coinciden, cuántos hay y qué falta medir. Lo usan la pestaña
«Repuestos» de la ficha de la bici y el asistente, con `what_fits`. Sirve para una
bici registrada y para una contada con palabras: modelo, aro, neumático y lo que
la persona haya medido.

- **Cada respuesta dice de dónde salió**: lo puesto en un trabajo, la ficha, el
  modelo, la foto o lo que contó la persona. Lo supuesto ordena y no confirma.
- **Para coincidir, la pieza declara su propia medida.** Una cámara de carretilla
  «coincidía» sólo por la válvula.
- **El diámetro solo no basta en un neumático.** Un 700x25 y uno de 29 comparten
  el 622. Se compara también el ancho con el que usa la bici, con 10 mm de
  holgura, y avisa sin descartar.
- **Lo que cuenta sólo si se sabe** (`if_known` en la unión) nunca se pregunta ni
  deja una pieza sin confirmar.
- **Se pregunta lo que decide**: de lo que falta, el dato que más separa a los
  productos que hay. Un motor de caja 68 puede traer el eje de 118, 122,5 o
  127,5 mm: se pregunta el largo del que sale, no la caja.
- **Un modelo que no se reconoce entero no se adivina.** Si al nombre le sobra un
  número que no es año ni aro, es otra versión y quedan las posibles.
- **Lo normal en una bici así** (`bike_norms`, 2027-01-02) entra donde nadie midió:
  una de cerro lleva los mandos en 22,2 mm y el pedal de 9/16. Cada norma se probó
  con las versiones de fábrica de los modelos del taller y se queda sólo si
  acierta en nueve de cada diez. Ordena repuestos y nunca confirma, y lo que se
  sabe de verdad siempre manda. Cada madrugada se compara con lo que el taller
  midió, y la que baja de 90 % deja de usarse sola: el núcleo HG de una de 8
  piñones acertó 17 de 19 y quedó fuera.
- **No se supone lo que entra igual y frena mal**: el líquido, el diámetro del
  disco y el tiro de un disco mecánico. Esos se leen en la pieza. Un supuesto
  equivocado tiene que notarse al poner la pieza.
- **Los componentes de fábrica dicen sus medidas.** De «trae un BR-MT200» sale la
  forma de la pastilla, del cassette 12-32 el piñón más grande, y de los platos y
  piñones de la misma versión, la capacidad.
- **Un rayo se busca por su largo**, el de uno sano del mismo lado, y una tija por
  la medida de la que sale.
- **Lo que falta se anota ahí mismo** y va a la ficha de la bici como medido por
  el taller. La ficha guarda 31 medidas más desde ese día, entre ellas el largo
  del eje del motor, el círculo de pernos del volante, cómo se fija la pata de
  cambio, la forma de la pastilla, el ancho del neumático y el diámetro del tubo
  del asiento.

## Qué comprobar antes de decir que calza

- **Piezas que quedan.** Compara cada pieza con las que seguirán instaladas
  al terminar el trabajo. En un juego o kit identifica cada lado por separado.
  Si falta el detalle de una pieza, queda sin confirmar [K36][K51].
- **Piñón.** Mira primero qué recibe la maza. En cassette HG distingue S, M,
  L y L2 y revisa el código y el separador. L admite ruta 11 y 12, L2 sólo ruta
  12. En rueda libre compara diámetro y paso de la rosca [SB][Fab].
- **Pata de cambio y desviador.** Comprueba montaje, tiro de la piola y
  capacidad. Revisa el piñón mayor atrás y los platos adelante [Taller].
- **Mandos.** En un par revisa cada lado. SRAM 1:1, Exact Actuation,
  X-Actuation y T-Type mecánico se verifican por sistema. Con fricción
  comprueba recorrido, esfuerzo y que mantenga la marcha [Fab][Taller].
- **Ruedas.** 29″ y 700C suelen corresponder a 622, y 27,5″ a 584.
  Para «26» hay, entre otros, 559, 571, 584 y 590. Para «20», por ejemplo,
  406 y 451. Las listas de opciones son parciales. Pide el grabado antes
  de confirmar o descartar y verifica también ancho y perfil de llanta [SB][PT].
- **Motor y volante.** En los cuadrados JIS, ISO y JIS de perfil bajo el ángulo
  es 2° por cara. Revisa sección, largo útil, asiento y orientación por separado.
  El largo total del eje por sí solo no da la línea de cadena [SB].
- **Tablas del fabricante.** Consulta la fila de la variante y configuración.
  Una exclusión expresa descarta el montaje. Si la tabla no cubre el caso,
  déjalo sin confirmar [K36].

## Qué campo de la bici se compara con cada dato del producto

En las 107 fichas del 2027-01-01 distingue tres formas de guardar medidas.

- **Un número elegido de una lista.** Una maza tiene un ancho entre los
  ofrecidos. Las demás opciones del formulario no son medidas de esa maza.
- **Selección múltiple.** Un motor sin eje puede declarar varios anchos de
  caja y varias interfaces. Verifica la combinación en la variante exacta.
- **Filas.** En la cámara toma juntos el BSD y el intervalo de ancho de su
  misma fila. Un rango declarado para otro BSD no sirve para esa comparación.

| Concepto | Ficha de la bici | Ficha del producto | Página |
|---|---|---|---|
| Tipo de bici | `bikeType` | `bike_kind` en bicicleta | [principios](principios.md) |
| Rueda, llanta y neumático | `wheelSize`, `frontWheelBsdMm`, `rearWheelBsdMm`, `frontRimBsdMm`, `rearRimBsdMm`, `frontTireBsdMm`, `rearTireBsdMm` | `bead_seat_diameter_mm`, `tire_etrto` (texto, `54-622`), `tire_width_mm`, `rim_internal_width_mm`, `rim_bead_profile` (gancho), `rim_wall_type` (paredes) | [ruedas](ruedas-y-neumaticos.md) |
| Cámara y válvula | `valveType` y BSD de ese lado | `tube_fit_rows` por BSD, `valve_standard` en cámara y llanta, `valve_length_mm_value` en cámara | [cámaras](camaras-y-valvulas.md) |
| Espaciado de maza | `frontHubSpacingMm`, `rearHubSpacingMm` | `hub_old_mm` en maza, rueda y horquilla | [mazas](mazas-ejes-y-espaciado.md) |
| Eje | `frontAxleInterface`, `rearAxleInterface` | `hub_axle_mount_kind` y `hub_axle_diameter_mm` en maza, `axle_type` en rueda y horquilla, `rear_axle_type` en cuadro | [mazas](mazas-ejes-y-espaciado.md) |
| Hoyos | `frontSpokeHoles`, `rearSpokeHoles` | `spoke_hole_count` en maza, llanta y rueda | [mazas](mazas-ejes-y-espaciado.md) |
| Núcleo o rosca | `freehubType` | `hub_drive_receiver_kind`, `cassette_spline_standard` y, en rueda libre, `freewheel_thread_standard` | [núcleos](nucleos-y-cassettes.md) |
| Velocidades y configuración | `drivetrainConfig` (platos × piñones), `drivetrainSpeeds` (marchas totales) | `sprocket_count` en piñón. Listas `chain_speeds` en cadena y unión, `drivetrain_speeds` en pata de cambio, desviador y kit, `front_chainring_count` en pata y desviador | [cadenas](cadenas.md), [cambios](cambios-y-mandos.md) |
| Plataforma | `drivetrainPlatform`, `drivetrainPlatformFamily` | `chain_profile_family` (lista en cadena, incluye HG+ y T-Type), `shift_technology` en cassette | [cadenas](cadenas.md) |
| Tiro y montaje | `shiftActuationFamily` | `shift_actuation_family`, `shifter_actuation_mode` y, en el desviador, `front_derailleur_cable_pull` y `front_derailleur_tube_mm` (lista) | [mandos](cambios-y-mandos.md), [desviador](desviador-delantero.md) |
| Piñón mayor instalado | `largestCogTeeth`, `rearLargestCogTeeth` | `largest_cog_teeth` en piñón y límite `rear_derailleur_max_teeth` en pata de cambio | [cambios](cambios-y-mandos.md) |
| Ancho de cadena | `chainWidthFamily` | `chain_width_family` | [cadenas](cadenas.md) |
| Motor | `bottomBracketFamily`, `bbShellWidthMm`, `bbShellDiameterMm`, `spindleInterface` | `bb_shell_standard` e `includes_spindle`. Con eje, `bb_shell_width_mm`, `spindle_interface` y `spindle_length_mm`. Sin eje, listas `bb_shell_widths_mm` y `spindle_interface_accepted` | [motor](pedalier.md) |
| Volante | `spindleInterface` | `spindle_interface`, `required_spindle_length_mm` para eje separado, `chainline_mm` | [volante](bielas-y-platos.md) |
| Freno | `brakeType`, `rimBrakeFamily` | `brake_actuation`, `rim_brake_family`, `lever_cable_pull`, `cable_pull_required`. Soportes `brake_mount` en horquilla, `brake_mount_rear` en cuadro y `caliper_mount_interface` en cáliper | [disco](frenos-de-disco.md), [llanta](frenos-de-llanta.md) |
| Disco | `frontRotorSizeMm`, `rearRotorSizeMm`, `frontRotorMount`, `rearRotorMount` | `rotor_diameter_mm_value`, `rotor_mount_type`, `rotor_wear_limit_mm`. Límites `max_rotor_mm` en horquilla y `max_rotor_rear_mm` en cuadro | [disco](frenos-de-disco.md) |
| Líquido | `frontBrakeFluidType`, `rearBrakeFluidType` | `fluid_type`, `fits_models` | [hidráulicos](frenos-hidraulicos.md) |
| Suspensión | `suspensionLayout` | `fork_kind`, `travel_mm`, `eye_to_eye_mm`, `stroke_mm`, `shock_mount_kind` | [suspensión](suspension.md) |
| Dirección | `steererFit`, `headsetUpperShis`, `headsetLowerShis` | `steerer_fit`, `headset_upper_shis`, `headset_lower_shis`, `stem_steerer_clamp_diameter_mm`, `quill_diameter_mm` | [dirección](direccion.md) |
| Manubrio y tee | `handlebarClampMm` (centro), `controlsBarDiameterMm` (puños y mandos) | `bar_clamp_diameter_mm` en manubrio y tee, `grip_area_diameter_mm` bajo el puño, `handlebar_clamp_mm` en manillas y mandos, `grip_bar_nominal_diameter_mm` en puños | [manubrio](manubrio-potencia-y-tija.md) |
| Tija | `seatpostDiameterMm`, `seatpostKind` | `seatpost_diameter_mm`, `seatpost_kind` y en el collarín `seat_tube_outer_diameter_mm` | [tija](manubrio-potencia-y-tija.md) |

**Qué actualiza una pieza instalada** (`bike_fact_spec_links`, 2027-01-01).

- Al instalar un disco, `rotor_diameter_mm_value` actualiza **el diámetro del
  disco de esa rueda** en `frontRotorSizeMm` o `rearRotorSizeMm`. El anclaje se
  revisa contra la maza. El BSD se conserva. La llanta instalada aporta el
  BSD y los hoyos de su lado. El neumático debe calzar con ese BSD.
- La ficha distingue HG S, M, L y L2. El enlace de cassette reúne S y M en
  `shimano_hg` y carece de traducción para L2. Para rueda libre de 2 a 14
  coronas, `freewheel._family` sólo contrasta el receptor de rosca. Falta comprobar el hilo exacto.
- El centro lo aporta el manubrio. El enlace junta el tubo bajo el puño y
  el apoyo del mando. Una manilla con laina sólo acredita su propio apoyo.
  El enlace de tija admite una décima de mm. Conserva las centésimas del
  nominal en el producto.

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

**De dónde sale el lado de la bici** (`20270102150000`, 2027-01-01).
La ficha completa vacíos con piezas instaladas, servicios, aro anotado y
datos comunes a todas las versiones del modelo. Para una MTB de 26″ puede
sugerir 559. Queda sin confirmar y `bike_fact_reasons` indica el origen.
Los valores, fuentes y confirmaciones están en `technical_profile`, bajo
`values`, `sources` y `confirmed`.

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

`stock_need_internal` agrupa candidatos para reponer, sin separar marca ni proveedor.
Para agrupar usa la ficha y, si falta información, el nombre. Sin la medida que
decide, el producto no entra a ningún grupo. Compartir grupo no garantiza el montaje.

| Pieza | Se separa por | Queda junto a propósito |
|---|---|---|
| Cámara, neumático | aro, clase de ancho, válvula; el 1 3/8 aparte del ancho en decimales ([ruedas](ruedas-y-neumaticos.md)) | válvula de 48 y de 60 mm |
| Cadena, unión | velocidades; T-Type aparte ([cadenas](cadenas.md)) | 6, 7 y 8 v |
| Cassette, piñón | velocidades y núcleo (HG, Micro Spline, XD, ruta); de 8 a 10 v, 40 dientes o más aparte ([núcleos](nucleos-y-cassettes.md)) | hasta 36 dientes |
| Pata de cambio | velocidades; en 6 y 7 v, directo o con pata; CUES y ruta de 9 v aparte ([cambios](cambios-y-mandos.md)) | los que suben a 28 y a 34 dientes |
| Desviador | abrazadera y por dónde llega la piola, ruta aparte ([desviador delantero](desviador-delantero.md)) | tiro por arriba y doble |
| Manilla de cambio | velocidades, izquierda, par, CUES, integrada de ruta | derecha suelta o de un juego |
| Maza | delantera o trasera, hoyos, lo que recibe atrás (hilo, cada núcleo, BMX, piñón fijo), si lleva disco y cómo, eje pasante con su medida ([mazas](mazas-ejes-y-espaciado.md)) | rodamientos y color |
| Disco | diámetro, centerlock, grosor de 2,3 mm; el de 160, en dos gamas ([disco](frenos-de-disco.md)) | el resto de los modelos |
| Freno de llanta | V-brake, tiro lateral, U-brake; la manilla, tiro largo o corto; el patín, V-brake, ruta o poste liso ([llanta](frenos-de-llanta.md)) | alcance |
| Motor y dirección | ancho de caja y largo del eje; la semi integrada, por la taza de abajo ([motor](pedalier.md), [dirección](direccion.md)) | marca del eje cuadrado |
| Volante, biela izquierda | platos; eje incorporado aparte ([bielas](bielas-y-platos.md)) | largo |
| Fundas y piolas | freno o cambio; la punta de la piola aparte del tope de la funda ([piolas](cables-y-fundas.md)) | color |
| Accesorios | bombín de mano, de pie o de suspensión; candado flexible o en U; pedal de 1/2; de niño aparte en puños y asiento | modelo |

Al comprar revisa lo que el grupo no distingue. El cono (JIS, ISO o JIS de
perfil bajo) y la orientación del cuadrado son datos distintos. La ficha del
volante tiene `chainline_mm` con valores de lista y la de herradura admite una medida
`rim_brake_reach_mm`. Verifica el intervalo útil en la pieza [SB][Taller].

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

## Qué queda por comprobar

- Cuántos platos y piñones tiene: es lo que más separa los repuestos de la
  transmisión y falta en casi la mitad de las bicis que llegan.
- El cuadro puede declarar la interfaz de postiza, el ancho máximo de neumático
  y el disco máximo trasero. Confirma que corresponda a la bici del cliente.
- En 16 direcciones del extracto de inventario del 2027-01-01 hay 9 datos SHIS
  superiores y 6 inferiores. Uno de abajo, `ZS56`, deja pendiente la corona.
- Las opciones de tiro no identifican SRAM 1:1 por separado ni la entrada de
  piola desde adelante del desviador. Revisa el modelo.
- Hay fichas de adaptador de cáliper y de adaptador de disco. Sus campos
  describen los extremos y medidas, sin tablas completas de combinaciones
  aprobadas. En el primero `caliper_mount` es el lado del cáliper.
- `assessCockpitCompatibility` compara la espiga en el motor anterior.
  El montaje del amortiguador requiere comprobar los dos extremos.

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
- Extractos del 2027-01-01. Las 107 plantillas de `fichas-de-hoy.json` dan las
  claves y condiciones. Los recuentos vienen del inventario de direcciones y
  las relaciones de la exportación de `bike_fact_spec_links`.
- [Sheldon Brown](../fuentes/sheldon-brown.md), [Park Tool](../fuentes/park-tool.md)
  y [fabricantes](../fuentes/fabricantes.md) en las páginas de cada unión.
