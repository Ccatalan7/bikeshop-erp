# Master Schema del taller

Vigente desde el 2026-12-22. Lo rehicieron Claude y GPT a pedido del dueño: «que lo evalúen
por completo, son libres de cambiar, agregar, quitar, mejorar y alabar cosas que estén ahí. Es
muy importante el compatibility engine y el backbone completo que recorre catálogo,
diagnósticos, tech specs de productos».

Dice **cómo se guarda y cómo se usa lo que el taller sabe de una bici**: desde la foto con que
llega hasta el repuesto que se le ofrece un año después.

**Este documento no lleva diario.** Se edita sólo cuando cambia una capa, una regla o un
contrato de los que nombra, y se corrige la frase: no se le agrega una nota con fecha al lado.
El anterior llegó a casi 12.000 líneas porque cada tarea anotaba aquí su avance.
`test/unit/master_schema_contract_test.dart` falla si pasa de 1.000 líneas o si nombra un
archivo, una función o una prueba que no existe.

| Qué se busca | Dónde está |
|---|---|
| Qué falta, qué falla y qué se arregló | `docs/development/AGENT_ROOT_FIX_PLAN.md` |
| Qué pantalla hace qué | `docs/architecture/canonical-ui-surfaces.md` |
| Qué calza con qué, y por qué | `docs/wiki/compatibilidad/index.md` |
| Qué campo de la bici corresponde a cuál del producto | `docs/wiki/compatibilidad/paginas/modelo-vinabike.md` |
| Lo que antes estaba aquí | §12 |

---

## 1. Para qué existe

El taller aprende de cada bici y de cada reparación, y lo aprendido se usa solo en la siguiente.

Son tres resultados. Si un cambio no ayuda a ninguno, no va:

1. **Una reparación encuentra sus datos sin volver a preguntarlos.**
2. **Una bici que vuelve trae su configuración al día**, con lo que se le cambió la última vez.
3. **Un repuesto se recomienda con evidencia**, y si falta un dato, se dice cuál.

Lo que decidió el dueño y no se vuelve a discutir:

- **Todo unificado** (2026-09-27). «Tanto las bicicletas, como los servicios, el inventario
  (ficha técnica)… si hay cambios de partes de una bicicleta, su estado cambiará en la bicicleta
  que fue creada para ese cliente (por ejemplo si cambio de transmisión de 7 a 8, o si cambio
  llanta y ahora usa 28h en vez de 32h)». El modelo es Bike Matrix.
- **La compatibilidad no detiene trabajos** (2026-11-30). La apagó porque rechazaba cierres
  reales, y pidió «dejar la puerta abierta para retomar este tema». §6 es esa puerta.
- **Riguroso, nunca rígido** (2026-12-06). Una regla avisa, guarda y marca; no bloquea, no
  esconde y no borra lo que alguien escribió.
- **Un dato supuesto no es un dato** (2026-12-21). El formulario partía en MTB rígida atrás, y
  528 de 590 bicis quedaron con ese tipo sin que nadie lo hubiera elegido.
- **Cada bici enriquece el catálogo** (2026-12-22). «Todas estas bicicletas van a enriquecer el
  catálogo».

El cuello de botella no son los productos: 434 de los 467 con stock tienen ficha técnica. Es la
bici que está al frente. De 590, 90 tienen anotadas sus velocidades (2026-12-22).

---

## 2. Las capas

```text
  MODELO DE FÁBRICA                              FICHA DEL PRODUCTO
  bike_catalog                                   spec_facts + spec_templates
  qué traía al salir de la tienda                qué ofrece cada pieza
         │                                                │
         ▼                                                │
  ┌──────────────────────────────┐                        │
  │  LA BICI                     │                        │
  │  bikes + bike_profiles       │◄──── relaciones ───────┤
  │  cómo está hoy               │  bike_fact_spec_links  │
  └──────┬───────────────────────┘                        │
         │              ▲                                 │
         ▼              │ al terminar                     ▼
  LA VISITA             │ el trabajo              COMPATIBILIDAD (§6)
  mechanic_job_bikes    │                         juzga una propuesta
  .diagnosis_sheet_data │                         contra la bici
  cómo llegó            │                                 │
         │              │                                 │
         ▼              │                                 │
  EL TRABAJO ───────────┴─────────────────────────────────┘
  mechanic_job_items
  qué se hizo, en qué pieza y de qué lado
         │
         ▼
  LA MEMORIA (§9)
  bike_memory_v1
  qué tiene puesto y qué quedó sin resolver;
  se calcula al abrir la bici, no se guarda
```

| Capa | Qué guarda | Quién la escribe | Qué no hace nunca |
|---|---|---|---|
| `bike_catalog` | La ficha de fábrica de un modelo, versión y año. Es de todos los talleres | Sólo el servidor, al leer una foto e investigar | Decir qué tiene puesto hoy una bici |
| `bikes` | La identidad: de quién es, marca, modelo, serie, color, aro, tipo | Ingreso y edición | Guardar un dato técnico que ya tiene su lugar en la ficha |
| `bike_profiles` | La configuración de hoy: valor, origen y certeza de cada dato | Ingreso, mecánico y trabajo terminado | Guardar síntomas o desgaste |
| `spec_facts` | Las características de cada producto, con su origen | Investigación, proveedor y editor | Copiar datos de bicis o de visitas |
| `diagnosis_sheet_data` | Qué se encontró en esta visita | Revisión rápida, diagnóstico y «Configurar» | Decir qué se hizo o qué se recomienda |
| `mechanic_job_items` | Qué se propuso o se hizo, sobre qué pieza y de qué lado | Presupuesto y trabajo | Ser el único lugar de un dato de la bici |
| Memoria | Qué pieza está puesta, desde cuándo, y qué quedó sin resolver | Nadie: `bike_memory_v1` la calcula de las hojas y las líneas | Guardarse aparte, porque la copia envejece |

**La diferencia que ordena todo:** una cadena gastada describe *esta visita*; una transmisión 3×7
describe *la bici*. Lo primero va al diagnóstico y no viaja a la próxima visita como verdad. Lo
segundo va a la ficha y se queda hasta que un trabajo lo cambie.

### Dónde va un dato nuevo

1. ¿Es igual para todas las bicis de ese modelo y año? → `bike_catalog`.
2. ¿Sigue siendo cierto el próximo mes si nadie toca la bici? → la ficha, `bike_profiles`.
3. ¿Es cómo estaba hoy? → la hoja de diagnóstico.
4. ¿Sólo sirve para hacer este servicio (cuánto líquido, qué rayo)? → la línea,
   `service_configuration_data`.
5. ¿Es de la pieza y no de la bici? → la ficha del producto.

Antes de crear un campo se mira si las seis capas pueden decir lo mismo: catálogo, ficha,
diagnóstico, preguntas de servicio, línea y memoria. Un dato que entra por una sola y las demás no
entienden es deuda desde el primer día.

---

## 3. Qué es un dato

Un dato no es sólo un valor. Son cinco cosas: **de qué** es (concepto y posición), **cuánto** vale,
**de dónde** salió, **qué tan seguro** es y **hasta cuándo** vale.

### 3.1 Concepto y posición

La bici, el producto y el servicio comparten conceptos, no nombres de campo. «Perforaciones» es
`spoke_hole_count` en una llanta y `frontSpokeHoles` o `rearSpokeHoles` en la bici, según dónde se
instale. Esa equivalencia se escribe una sola vez, en `bike_fact_spec_links` (§5.2). Ningún módulo
tiene la suya.

Delantero y trasero son datos distintos siempre que la pieza exista en los dos lados.

### 3.2 De dónde salió

`technical_profile.sources` guarda un código por dato. La pantalla nunca muestra el código:
`bikeFactOriginLabel` (`lib/modules/bikeshop/models/bike_fact_origin.dart`) lo dice con palabras.

| Código | Se lee | Certeza de partida |
|---|---|---|
| `mechanic`, `manual`, `intake`, `service_wizard` | Anotado en el taller, a mano o al recibir | Verificado si la persona lo confirmó; declarado si no |
| `job_completion` | Instalado en un trabajo terminado | Declarado: vale lo que diga la ficha de la pieza |
| `catalog` | Del modelo en el catálogo | Declarado, de fábrica |
| `photo` | Leído en la foto | Sugerido |
| `record`, `history` | Según el nombre y el aro, o según sus trabajos | Sugerido |
| `bike_type` | Sugerido por el tipo de bici | Sugerido: puede mostrar una pieza, nunca esconderla |

En los productos, `spec_facts.source`: `mechanic`, `research`, `supplier_text` e `import` son
declarados; `name_reading` e `inferred`, sugeridos.

### 3.3 Qué tan seguro es

Un sí o no («confirmado») no alcanza para decidir. Son cuatro estados:

| Estado | Qué significa | Qué permite |
|---|---|---|
| **Sugerido** | Lo dice una foto, un nombre o una regla general | Mostrarlo, ordenar y preguntar |
| **Declarado** | Lo dice una fuente responsable: el fabricante, el proveedor, la ficha de la pieza instalada | Proponer, comparar y ordenar |
| **Verificado** | Alguien lo vio o lo midió en esta bici, o es la ficha oficial de esa variante exacta | Sostener un veredicto |
| **En conflicto** | Dos fuentes que valen dicen cosas distintas | Mostrar las dos y pedir que alguien mire |

Hoy se guardan como `confirmed` (verdadero es verificado) más `sources`; el estado se deduce de los
dos y el conflicto se calcula al comparar. No hace falta otra columna.

Reglas que valen en todas partes:

- **Un valor por defecto no es un dato.** Se propone, no se escribe.
- **Un rango no es una medición.** «Entre 0,50 y 0,75» se guarda como rango. Convertirlo en 0,60
  inventa una medida: 22 de las 48 cadenas «medidas» que había eran inventadas así.
- **Un nombre comercial no es una ficha.** Marca, categoría, nombre y descripción de un producto
  no llenan ni juzgan un dato técnico.
- **«Desconocido» es revisado, no confirmado.** Alguien miró y no se supo. Es distinto de «nadie
  ha mirado», y el próximo servicio lo vuelve a preguntar.
- **Lo que falta no contradice.** Un dato ausente deja la respuesta *sin confirmar*, nunca
  *incompatible*.

### 3.4 Qué dato gana

1. Lo que una persona escribió, midió o confirmó en esta bici no lo pisa ninguna fuente
   automática **mientras la pieza sea la misma**.
2. Una pieza instalada en un trabajo terminado reemplaza lo que había en esa posición. Lo que se
   sabía de la retirada, también lo medido, deja de valer para la bici y queda en la historia.
3. La foto llena sólo lo vacío, o corrige lo que ella misma puso.
4. El modelo de fábrica llena sólo lo vacío.
5. Lo sugerido por el tipo de bici no decide nada: ni esconde una pregunta ni la contesta.

En un campo de la ficha, volver a elegir el mismo valor lo confirma. Lo que leyó la foto o trae el
modelo se confirma con «Confirmar» y se cambia con el lápiz (§4.4).

### 3.5 Hasta cuándo vale

Un dato de la ficha vale hasta que un trabajo cambia esa posición. Un hallazgo del diagnóstico
vale para su visita. Un dato de fábrica es cierto siempre, pero sobre la bici **nueva**: en una de
diez años es una pista.

La bici también cambia fuera del taller. Un dato viejo se muestra y se vuelve a mirar; para eso
necesita su fecha.

**Falta:** la fecha de cada dato. La tienen lo que leyó la foto (`observedAt`) y lo que instaló un
trabajo; el resto de la ficha, no.

### 3.6 Quién lo vio y quién lo escribió

No son la misma persona. La revisión rápida la hace alguien que no tiene cuenta y la registra la
cuenta del equipo. La tarea guarda a quién le toca (`shop_quick_reviewer`), la fila guarda quién la
escribió (`created_by`), y ninguna de las dos prueba quién miró la bici. Donde importe, se
pregunta y se guarda aparte.

---

## 4. La bici

### 4.1 El modelo de fábrica

`bike_catalog` tiene una fila por marca, versión y año. No lleva `tenant_id`. **Sólo la escribe el
servidor**: cuando se fotografía una bici, Claude lee la foto, busca el modelo, trae su ficha
completa con el enlace a la página y la guarda para la próxima. Al principio trae pocos modelos;
crece solo, con las bicis que de verdad llegan.

- Las columnas son lo que se compara. `full_specs_json` guarda la ficha entera (`facts`), sus
  páginas (`sources`) y lo que dos páginas dijeron distinto (`disputed`).
- **Dice cómo salió de fábrica, no cómo anda hoy la bici de un cliente.** Si el modelo trae
  neumáticos WTB y la bici llega con Maxxis, el catálogo sigue en WTB y los Maxxis quedan en la
  ficha de esa bici.
- `bike_profiles.catalog_bike_id` enlaza la bici con su versión de fábrica. Se escribe cuando la
  lectura la reconoció sin dudas o cuando una persona la eligió en «Versión de fábrica».
- Lo que trae el modelo entra declarado, sin confirmar, y se lee «De fábrica».

**Falta:** `disputed` compara ocho columnas. Dos páginas con horquillas distintas dejan la primera,
y ningún valor dice de qué página salió.

El contrato completo —qué aprende, cuándo no, cómo se deshace— está en
`docs/architecture/bike-photo-intake-contract.md`.

### 4.2 El nombre

Marca y modelo viven en `bike_brands` y `bike_models`, y toda bici queda enlazada: escribir un
nombre que no está lo agrega, y escribirlo de otra forma («trek», «TREK ») encuentra el que ya
está. Lo hace un disparador en `bikes` (`bike_name_in_lists_internal`), no la pantalla, para que
valga por cualquier camino.

El texto de la bici se respeta tal como se escribió. Otra marca suelta el modelo.

### 4.3 La identidad

- **Tipo.** Son trece y **ninguno viene puesto**. `bikeTypeHint` propone uno sólo por lo que ya
  está escrito: el nombre («Rutera») o un aro de 12 a 24. Un aro 26 o 29 no distingue una MTB de
  una de paseo: elige una persona. `bikeTypeDoubt` compara cada ficha consigo misma y muestra
  «Sugerido: Infantil» con un toque para aceptar y otro para dejarla igual.
- **Qué decide el tipo.** Qué campos se muestran, qué dibujo se usa y qué se sugiere. Cambiarlo
  borra lo que el tipo anterior había sugerido y nadie confirmó; nunca lo que alguien escribió.
  **Falta:** las dos pantallas que editan la ficha todavía guardan la suspensión que suponen por
  el tipo. Es el único dato así (259 fichas), y se lee como sugerido.
- **Color.** Texto con una sola paleta de 28 (`config/bike_colors.dart`), de uno a cuatro, el
  principal primero.
- **Imágenes.** La foto cruda del ingreso es privada. La imagen de la bici es la que genera el
  servidor o la que alguien agrega a mano. La de un modelo lleva «Imagen referencial» y no prueba
  nada de esta bici.
- **Lo que no es una bici** (una rueda suelta, una silla de ruedas) entra como componente, no
  como bici.

### 4.4 La ficha

`bike_profiles.technical_profile` es un JSON con un mapa por aspecto, y las piezas vistas aparte:

```json
{ "values":    { "brakeType": "hydraulic_disc" },
  "sources":   { "brakeType": "mechanic" },
  "confirmed": { "brakeType": true },
  "photoObservations": { "fork": "…", "tires": "…" },
  "sheetObservations": ["fork"],
  "confirmedObservations": ["tires"],
  "observedAt": { "fork": "…", "tires": "…" } }
```

- El espaciado de mazas, el aro, el tipo y el total de rayos son columnas de `bikes`, no llaves.
- Las piezas que todavía no tienen un campo propio (horquilla, cambio, bielas, piñón, neumáticos)
  van en `photoObservations`: qué son, si lo dijo la ficha de fábrica (`sheetObservations`), si
  una persona lo confirmó o lo escribió (`confirmedObservations`) y desde cuándo (`observedAt`).
  Sirven para buscar y para reconocer; no se comparan.
- La lista de llaves con su pareja en el producto está en el wiki, y
  `compatibility_wiki_contract_test.dart` falla si el motor lee una que el wiki no nombra.

**Las piezas que tiene puestas** se arman en un solo lugar, `bikePartsToday`: lo que el taller puso
después manda sobre lo que se había visto; si no, lo que confirmó una persona, lo que leyó la foto
y lo de fábrica, en ese orden. Mientras nadie lo confirme, cada pieza dice de dónde salió: «Foto» o
«De fábrica». Se confirman o se cambian al recibir la bici, en el celular y en «Editar».

**No hay un mínimo técnico.** Con marca y modelo la bici se guarda, por cualquiera de las puertas.
Un dato técnico se pide cuando una reparación lo necesita y ahí mismo queda guardado. Antes se
intentaba llenar un núcleo de catorce datos en el mesón: nadie lo llenaba.

**Se llena sola con lo que ya se sabe** (`20270102150000`, `20270102160000`; dueño, 2027-01-01). Cada madrugada
`fill_bike_sheets_internal` junta, para cada dato, la fuente más directa: la pieza puesta (`history`), el servicio
que se le hizo, el aro anotado (`record`) y lo que su modelo trae en todas sus versiones (`bike_model_sheets`).

- Llena lo vacío y corrige lo que ella misma puso; lo que dijo una persona, la foto o un trabajo no se toca. Si dos
  piezas se contradicen o una no calza con el aro, no escribe. `bike_fact_reasons` dice de dónde salió cada dato.
- `bike_fact_valid_internal` es la lista de valores que existen: una llanta de 585 no entra por ningún lado.
- **El año casi nunca se sabe y no hace falta:** lo que ya se sabe de la bici descarta versiones de su modelo
  (`bike_version_internal`). Un Marlin 5 con dos platos es el de 2022, y con eso se saben su piñón y su maza.
- **Su examen:** 266 de 289 datos iguales a lo que una persona ya había confirmado. El aro, siempre; los hoyos de las
  ruedas, lo más flojo: se cambian ruedas.

### 4.5 Las puertas de entrada

Una bici se escribe por tres pantallas y **un solo comando**, `save_bike_aggregate`, que guarda
identidad y ficha juntas o no guarda nada:

| Pantalla | Qué edita | Modelo |
|---|---|---|
| `BikeFormDialog` | Bici nueva y edición en el ingreso | el formulario |
| «Editar ficha» en `BikeRecordPanel` | Los datos técnicos | `bike_spec_draft.dart` |
| «Editar» en `BikeRecordPanel` | Identidad, piezas, notas y garantía | `bike_identity_draft.dart` |

Las tres mandan la versión que vieron y una llave de operación. Una ficha que cambió entretanto se
vuelve a leer; no se pisa. Una lectura que falló no es una ficha vacía: se ofrece reintentar y no
se deja editar.

**Falta:** los dos editores de la ficha mandan sólo lo que cambió; el formulario todavía rehace
juntas todas las llaves que administra.

Un servicio o un trabajo escriben datos sueltos por otra puerta,
`patch_bike_technical_facts_v1`: dato por dato, con el valor que se esperaba encontrar, un recibo
con el trabajo que lo originó y un evento en la historia. Tampoco escribe `unknown`.

### 4.6 El ingreso con foto

En el teléfono o en el computador con un celular vinculado, la cámara guía las tomas y los datos
aparecen solos en su campo. La foto llena; la persona confirma o corrige, en el celular o en el
computador, y lo dicho en uno aparece en el otro. La lectura no crea productos.
Contrato: `docs/architecture/bike-photo-intake-contract.md`.

---

## 5. Las piezas

### 5.1 La ficha del producto

- `spec_definitions` es el vocabulario: qué se puede decir de una pieza, con su tipo, unidad y
  opciones. `spec_templates` dice qué campos usa cada familia y bajo qué condición.
- `spec_facts` guarda los datos: producto, definición, valor, origen y certeza. Producto y datos se
  guardan juntos con `save_product_with_specs_v1`.
- Lo que leen los demás sale de `get_product_spec_contexts_v1`: familia resuelta, datos vigentes y
  observaciones. Nadie arma la familia por su cuenta desde la categoría.
- `category_tech_mappings` dice a qué familia técnica pertenece una categoría comercial. Sirve para
  lo grueso (un disco no va en una bici de herraduras); lo fino lo dice la ficha. Una categoría junta
  cosas distintas, y el producto pasa solo a la ficha de lo que es cuando la lectura lo ve
  (`product_sheet_follows_reading_internal`).
- **La ficha es corta.** Lo principal, que decide si calza, y otros datos. Un campo entra si alguien
  lo lee para decidir algo.
- **La llena Claude al crear el producto**, con el nombre, la descripción y la foto: escribe sólo lo
  seguro, nunca pisa a una persona ni frena un guardado, y avisa lo que no calza. Los que están en la
  bodega se juntan en «Mirar en la bodega» (`ProductSheetDoubtsPage`).
- Un campo de texto libre nunca es requisito de otro.
- Un dato que falta no es una contradicción: la ficha incompleta se puede publicar y usar. Lo que no
  se sabe queda vacío; lo que se saca de una ficha queda en `spec_facts_archive`.
- El código ETRTO da el ancho nominal. En `54-622` son 54 mm. Las siete fichas observadas reunían
  57,1 mm por conversión y 54 mm por código. No es una equivalencia general. Hay neumáticos de 2,25″ rotulados 57 mm.

**Falta:** `get_product_spec_contexts_v1` entrega los valores sin su origen ni su certeza. Sin eso el
motor de §6 no puede saber cuánto creerles; es lo primero que se construye.

El contrato es `docs/architecture/product-technical-specifications-contract.md`: qué merece un campo,
qué dato manda, cómo lee Claude y cómo se cambia una ficha. Los campos de cada familia los dice
`spec_templates`, no un documento.

**Se guardan en tres almacenes y se comparan con un solo lenguaje.** Se evaluó llevar bicis y
visitas a `spec_facts` y se descartó: una bici, una visita y un producto tienen vidas distintas, y
el catálogo es de todos los talleres. Las 849 copias de bicis y visitas que quedaron ahí del
2026-08-21 no las lee nadie. No se actualizan ni se usan.

### 5.2 Las relaciones

`bike_fact_spec_links` es el registro de **qué característica de una pieza se mira contra qué dato
de la bici**. Lo leen el servidor al terminar un trabajo y la app al mostrar el cambio en la línea
(`lib/modules/bikeshop/services/part_bike_fact_change.dart`).

Cada fila dice:

| Campo | Qué responde |
|---|---|
| `template_key`, `spec_key` | Qué pieza y qué característica |
| `position`, `bike_fact_key` | De qué lado y qué dato de la bici |
| `on_mismatch` | Qué pasa si no coinciden (abajo) |
| `value_map`, `constant_value` | Cómo se traduce el valor del producto al de la ficha |
| `fits` | Con qué otros valores calza igual, y en qué sentido |
| `requires_fact_key`, `product_condition` | Cuándo aplica |
| `min_value`, `max_value` | Entre qué valores tiene sentido |

Y `on_mismatch` separa tres cosas que antes se confundían:

- **`change`** actualiza un dato de la bici. Un disco de 180 mm en lugar de uno de 160 mm cambia el diámetro del disco de ese lado.
- **`conflict`: la pieza tiene que calzar.** Un neumático 584 no entra en una rueda 622.
- **`check`: sólo se compara y se avisa.** Los piñones de un cassette contra la transmisión.

Las que hay hoy:

| Pieza | Cambia | Tiene que calzar | Sólo se revisa |
|---|---|---|---|
| Disco | diámetro del disco de esa rueda (`frontRotorSizeMm` o `rearRotorSizeMm`) | | anclaje |
| Neumático | | diámetro de asiento (BSD) de su rueda | |
| Llanta | BSD y número de hoyos de esa rueda | | |
| Maza | receptor trasero y anclaje del disco de ese lado | | número de hoyos |
| Cassette | | familia de núcleo según `cassette_spline_standard`. HG S y M se agrupan en `shimano_hg`, L se distingue y L2 queda sin traducir | piñones |
| Piñón de rosca | | de 2 a 14 coronas, `freewheel._family` sólo comprueba que la maza reciba rueda libre. Falta cotejar diámetro y paso del hilo | piñones |
| Horquilla | espiga | | |
| Manubrio | centro (`handlebarClampMm`) y tubo bajo el puño (`controlsBarDiameterMm`) | | |
| Manilla, mando, puño | | el enlace compara los tres con `controlsBarDiameterMm`. Una manilla con laina sólo acredita su apoyo efectivo. Verificar el tubo desnudo para el puño | |
| Tija | diámetro y tipo. El enlace admite una décima de mm. Conservar las centésimas del nominal en el producto | | |

**Actualizar la ficha y comprobar el montaje son pasos distintos.** `rotor_diameter_mm_value` cambia
el diámetro del disco de esa rueda y conserva el BSD de la llanta. El disco puede exceder el máximo
de la horquilla. Para resolver el montaje, §6 considera intervalos, piezas que se conservan o cambian
y combinaciones aprobadas por el fabricante.

**Falta:** que cada fila diga su evidencia (`K##` o página del wiki) y qué otra pieza resuelve la
diferencia: un separador, un adaptador.

### 5.3 Cómo se agrega una relación

1. Leer la página del wiki y la tabla del fabricante. Una medida nunca identifica un modelo.
2. Mirar en producción cómo están escritos los dos datos y cuántos hay.
3. Escribir la fila con su prueba: el caso que calza, el que no, el que falta y el de la excepción.
4. Actualizar la tabla de arriba, la página del wiki y `modelo-vinabike.md`.

---

## 6. La compatibilidad

### 6.1 Cómo está hoy

**Apagada en el taller desde el 2026-11-30.** Dos interruptores, y los dos quedan apagados:
`workshop_compatibility_checks_enabled()` en la base y `kWorkshopCompatibilityChecks`
(`lib/modules/bikeshop/config/workshop_compatibility.dart`) en la app.

Apagada quiere decir que ningún cierre, línea o guardado se detiene, que el buscador muestra todo y
que la línea no dice si la pieza calza. Sigue vivo lo que no juzga: la ficha toma lo instalado
cuando calza limpio, y lo que no, queda anotado en la historia de la bici.

**Encender el motor anterior no es una opción.** Lo que se enciende es el nuevo, por familia, y sólo
para ordenar lo que se ofrece cuando el diagnóstico pide un repuesto (§6.6). Al 2026-12-22, cadenas.

### 6.2 Por qué falló el anterior

Rechazó 31 cierres de 4 trabajos en 45 días, y el rechazo deshacía todo, también su detalle. Las causas:

1. **Tomó por seguro lo que sólo estaba escrito**, viniera de donde viniera.
2. **Son varios motores** (Dart, base, buscador del asistente, compras) que leen distinto la misma ficha.
3. **Mezcló aconsejar con autorizar.** Un trabajo hecho no se puede rechazar: la bici ya salió con la pieza.
4. **Miró la pieza contra la bici de antes.** Al pasar de rueda libre a cassette, importa el núcleo
   de la maza que queda instalada. Verifica el código del cassette y los separadores que requiere.

### 6.3 El motor nuevo

Un solo cálculo, en el servidor, con versión. La misma respuesta para el buscador del trabajo, el
presupuesto, el asistente, las compras y la tienda. La app muestra; no calcula.

Son dos funciones. La de adentro es **pura**: recibe los hechos y devuelve el resultado, sin leer
nada, para poder probarla con cualquier caso. La de afuera junta los hechos de una bici y unos
productos y llama a la primera.

**Recibe tres cosas, separadas:** cómo estaba la bici, qué se propone y qué se conserva. Cada hecho
dice de qué pieza y de qué lado es, cuánto vale y en qué unidad, qué tan seguro es, y de qué
evidencia salió. Un dato puede tener varias. Así se juzga un cassette con la maza nueva del mismo
trabajo, y una pieza no se confirma a sí misma.

**Contesta una de cinco**, las del wiki (`paginas/principios.md`):

| Resultado | Cuándo | Qué se lee |
|---|---|---|
| **Compatible** | Todo lo que importa coincide | «El CS-HG700 de 11 va directo en ese núcleo HG M» |
| **Con condiciones** | El fabricante aprueba el montaje con una pieza o paso adicional | «En HG L, el CS-HG700 de 11 lleva separador de 1,85 mm» |
| **Sin confirmar** | Falta un dato o su verificación | «Sólo sabemos los aros comerciales. ¿Qué medidas están grabadas en el neumático y la llanta?» |
| **En conflicto** | Dos fuentes aplicables discrepan sobre el mismo dato | «La ficha indica 28 hoyos y el diagnóstico indica 32 para esa llanta» |
| **Incompatible** | Una interfaz verificada impide el montaje | «Neumático 559 y llanta 622 verificados. Se conserva la llanta» |

Cada respuesta trae los datos que usó con su origen, la relación que aplicó, la evidencia, lo que
falta y la versión del cálculo. Una respuesta sin explicación no se muestra.

**Con qué certeza puede hablar:**

| Qué se sabe de los dos lados | Qué puede contestar |
|---|---|
| Los dos verificados | Cualquiera de los cinco |
| Bici verificada; producto declarado, de la variante exacta y con el dato escrito | Que esa medida coincide. Ayuda a recomendar; sola no dice «compatible» ni «incompatible» |
| Lo que dejó instalado un trabajo, sin medir | Ordena, explica y pide que lo confirmen |
| Un nombre, una deducción o nada | Sin confirmar, con la pregunta |

- *Incompatible* pide que una interfaz física verificada lo impida y que ninguna pieza del mismo
  trabajo lo resuelva.
- Se miran **todas** las interfaces de la pieza, no la primera que no coincide.
- Un dato no se prueba a sí mismo: si un neumático dejó anotado que la rueda es 622, eso no aprueba
  el neumático siguiente.
- Un nombre comercial de aro puede corresponder a varios BSD. «26» incluye 559, 571, 584 y 590 mm, entre otros. En «20» son habituales 406 y 451 mm.
  Pide el grabado. Esas listas parciales no confirman ni descartan. Sólo una lista completa y verificada permite excluir.
- Una medida pasada de pulgadas a milímetros es aproximada: guarda su rótulo, y una diferencia de
  décimas contra el límite no rechaza nada.
- Un dato de producto queda **verificado sin que nadie lo mida** cuando viene de la página oficial
  de esa variante exacta. Hoy hay 0 de 8.261: pedirle a un mecánico que los mire uno por uno no es
  el camino, y rebajar la exigencia tampoco.

**Una buena pregunta vale más que un veredicto tibio.** Cuando falta un dato, la respuesta es la
pregunta que más resuelve, hecha en la línea, con dibujo si ayuda. Lo contestado queda en la ficha
y no se vuelve a preguntar. En ruedas, pregunta **«¿Qué código dice el costado del neumático
y en cuál rueda va?»**. El código ETRTO da ancho nominal y BSD. La posición se indica aparte.

### 6.4 Lo que no hace nunca

- No detiene un guardado, una línea ni un cierre.
- No esconde un producto. Ordena y marca; todo se puede ver.
- No borra ni cambia la ficha.
- No aprueba algo que sólo funciona con maña. Posible no es aprobado.
- No deduce velocidad por el ancho de una cadena, ni el modelo por una medida.
- No usa a Claude para el veredicto. Claude investiga fuentes, llena fichas y explica.

### 6.5 El examen

Antes de que alguien vea un veredicto, el motor rinde. Cuatro grupos:

1. **La historia real.** Los trabajos cerrados de los últimos 180 días, con la bici reconstruida
   **como estaba antes del trabajo**. Con la ficha de hoy haría trampa: ya dice lo que se instaló.
2. **Los casos conocidos.** Los de abajo, toda falla anotada y cada excepción que un mecánico
   resuelva: cambiar la maza para poder poner el piñón, reconocer un núcleo a ojo. Se guarda el caso
   con su trabajo; no se le pide escribir un manual.
3. **Las contrapruebas.** Montajes imposibles, condicionales y con datos de menos, con su fuente.
4. **En silencio.** Varias semanas juzgando lo que se elige de verdad, sin mostrar nada.

Que una pieza se haya instalado y entregado pesa mucho, pero no la certifica: hay adaptaciones, errores de
registro y piezas vendidas aparte. Lo que se eligió y después se sacó (`mechanic_job_declined_items`) es el
ejemplo que más enseña. Un caso cuya bici de antes no se puede reconstruir se cuenta aparte: no suma ni resta.

**Que lo instalado calce prueba poco.** De 91 cámaras puestas en un año en bicis con el aro escrito, 86
calzan con ese aro. Para saber si el motor recomienda bien se juzgan también las demás que había ese
día: en qué puesto quedó la elegida, cuántas supo distinguir y qué dato habría cambiado más el orden.

| Trabajo | Línea | Qué tiene que hacer bien |
|---|---|---|
| PG-00646 | Piñón CS-HG200-7 12/32 | No confundir 7 piñones con las 21 velocidades de la bici; ver si el trabajo cambia la maza |
| PG-00704 | Enrayado y centrado | Reconocer rueda, llanta y maza; una diferencia por aclarar no impide nada |
| PG-00642 | Piñón de rosca FW-71 14-28 | Separar rueda libre de cassette; si contradice una ficha vieja, pedir que miren |
| PG-00716 | Manilla con mando ST-EF500-7R | Juzgar el mando y el freno por separado |
| (otro HG200-7) | Cassette y maza en el mismo trabajo | La ficha decía rueda libre, pero la maza también cambiaba: calza |

### 6.6 Cuándo se enciende una familia

| Se mide | Exigencia |
|---|---:|
| Casos conocidos y contrapruebas correctos | 100 % |
| «Incompatible» en una instalación comprobada | 0 |
| «Compatible» en una contraprueba | 0 |
| Respuestas con su explicación | 100 % |
| Casos reales mirados | 30 o más |
| Casos en que ayudó a decidir o hizo una pregunta útil | 70 % o más |
| Trabajos detenidos o productos escondidos | 0 |

Se enciende por familia y se apaga con un interruptor en la base, sin publicar la app:
`company_settings` `fit_families`, una lista («chain»). Treinta casos alcanzan para ayudar a elegir;
no para certificar un montaje ni bloquear una venta.

**Y tiene que quedar igual o mejor que el juicio que reemplaza.** Se mide en qué lugar deja la pieza
que el taller puso de verdad. En 180 días, al 2026-12-22:

| Familia | Entre las cinco primeras, con la ficha | Con el nombre, como antes | Queda |
|---|---:|---:|---|
| Cadenas | 37 de 41, y además recomienda en 21 | 37 de 41 | Encendida |
| Cámaras | 27 de 49 | 33 de 49 | Por nombre, hasta que se anote la medida del neumático |

**El orden** sigue lo que más se pone (líneas en los trabajos de 180 días, al 2026-12-22):

1. **Cámaras** (63). Obligan a mirar tres piezas a la vez: la cámara, el neumático y la llanta.
2. **Cadenas** (61), y después **piñón y cassette** (36). Tres de los casos de arriba son de aquí.
3. **Neumáticos** (20). De paso queda guardada la medida de cada rueda.
4. **Pastillas** (45), **frenos y ruedas armadas.** Piden el modelo del freno, que casi nunca está.
5. **Sustituciones en compras.**
6. **La tienda**, con la bici del cliente, sólo con datos verificados.

Al encender una familia se reemplaza en la misma tarea su juicio técnico viejo: en
`BikeProductCompatibilityService`, en el buscador del asistente (`assistant_tube_match_internal_v1`)
y donde esté. Mientras existan dos, contestan distinto. Reconocer lo que alguien busca y ordenar los
resultados se queda como está: no es un juicio de si calza.

### 6.7 Lo que ya calcula

**Una tabla de uniones, no una función por repuesto** (`fit_unions`, `20270102200000`): 84 uniones de 33
tipos de pieza. Cada fila dice qué dato de la ficha se compara con qué dato de la bici, cómo (igual, en la
lista, al menos, a lo más), cuánto pesa que no coincida (`stops`, `limits`, `warns`), qué lo resuelve, qué
se pregunta y de qué fuente sale; `if_known` cuenta sólo si los dos lados lo saben. Agregar una pieza es
agregar filas. Cámaras y cadenas conservan su cálculo: miran un intervalo y un grupo. Pruebas
`where_two_parts_meet.sql`, `does_it_fit.sql` y `what_fits_this_bike.sql`.

| Función | Qué hace |
|---|---|
| `fit_judge_internal(caso)` | La pura: `fit_by_union_internal`, `fit_tube_internal`, `fit_chain_internal` |
| `fit_answer_internal(regla, comparaciones, pregunta)` | De las comparaciones a una de las cinco respuestas |
| `fit_sources_internal(taller, bici, trabajo, fecha, piezas)` | Lo que se sabe de la bici, en orden: lo nuevo del trabajo, lo puesto, la ficha, la foto, el aro escrito |
| `fit_usual_internal(tipo, fuentes)` | Al final y sólo donde nadie midió, lo normal en una bici así (`bike_norms`): supuesto, nunca confirma. `bike_norms_exam_internal()` la apaga sola si lo medido le da la razón en menos de nueve de cada diez. No se supone lo que entra igual y frena mal: líquido, diámetro del disco, tiro del disco mecánico |
| `fit_pick_internal(familia, lado, uniones, fuentes)` | Con qué se juzga: nada se confirma solo, y **lo que se saca es la mejor pista de lo que va**, como declarado |
| `fit_parts_internal(taller, familia, productos)` | Lo que dice la ficha de esos productos, con el origen y la certeza de cada dato |
| `bike_fit_board_v1(bici, familia, lo contado, productos)` | Qué le sirve a una bici registrada o contada: por tipo de pieza, qué lleva y de dónde se sabe, cuántos coinciden, cuántos hay y el dato que falta y decide. La usan «Repuestos» de la ficha de la bici y `what_fits` del asistente |
| `fit_exam_internal(taller, familia, desde)` | El examen con lo ya hecho |
| `job_part_options_internal(taller, pregunta, …)` | Con qué se resuelve lo que pide el diagnóstico, lo mejor primero |

**Qué dijo el examen** (un año de trabajos, al 2027-01-02): ninguna pieza puesta sale «no calza», y 18 no
coinciden con la ficha, que es lo que hay que mirar. Los exámenes de antes daban mejor de lo que era:
la ficha ya traía la válvula de la misma cámara que se evaluaba (89 de 89). Ahora se descarta lo que dejó
ese mismo trabajo. **Lo que más falta saber:** la medida del neumático, los piñones de atrás y la forma de la
pastilla.

**Coincidir no es recomendar.** Que una medida coincida ordena; para ofrecer un producto («`offer`»)
tiene que coincidir todo lo que importa y haberlo dicho alguien de los dos lados. Lo supuesto sólo
descarta. **Nada se elige solo:** la recomendada va a la vista con su precio y su stock, y las demás a un
toque. Lo que una persona ya confirmó no se vuelve a preguntar.

**Lo que se elige queda como examen** (`quick_review_origin.picked`): qué lugar tenía y qué dijo el cálculo.
Vale más que mirar hacia atrás, que usa la ficha y el catálogo **de hoy**.

**Cámaras.** El cálculo compara BSD y ancho en una misma fila, válvula y, si constan, largo y mínimo para el bombín.
Los ejemplos suponen datos verificados, freno admitido y montaje sin inserto. Comprueba el freno y el inserto aparte.
La S-Tubo-ROAD exige disco. Con Tannus Armour para 50–63 mm en BSD 584 se recomienda cámara de 44–54 mm en 584.

| Caso | Contesta |
|---|---|
| Cámara 622/25–32 con neumático 28-622 | Compatible |
| La misma con 32-622 | Compatible: el límite entra |
| Cámara 622/25–32 y 584/40–50 con neumático 45-622 | Incompatible: no se mezclan filas |
| Cámara 622/25–32 y sólo se sabe «aro 29» | Sin confirmar: falta el ancho |
| Hasta 5 mm por encima o 3 mm por debajo del ancho de la fila | Sin confirmar. Es un margen de revisión del cálculo, no una autorización para montar |
| Presta en hoyo de Schrader | El cálculo propone un reductor. Confirma ambos pasos de la llanta y la versión de la cámara. Con condiciones si ambas lo admiten, sin confirmar si falta ese dato. No agrandes el hoyo por defecto |
| Válvula de 40 mm donde hacen falta 60 para agarrar el bombín, sin extensión compatible | Incompatible |
| Dos fuentes que valen: 54-622 y 57-622, misma variante | En conflicto: se guardan las dos |

**Lo que más ordena es el ancho del neumático:** con sólo el aro, la elegida se confunde con 57; con él, con 14.

**Cadenas.** Recibe los piñones de atrás (los del cassette nuevo del trabajo; si no, el puesto o los
que contó una persona) y las velocidades que declara la cadena. El perfil (`chain_profile_family`) no lo
coteja: el SRAM XG-795 de siete pide Powerchain de 11, y los LINKGLIDE de nueve, cadena LINKGLIDE o HG de 11:

| Caso | Contesta |
|---|---|
| Cadena de 6 en 7 u 8 piñones | Compatible: de 4 a 8 es la misma |
| Un paso más angosta: de 9 en 8 | Sin confirmar: anda, sin darla por buena |
| Más ancha: de 8 en 9, o de 1/8 en una bici con cambios | Incompatible |
| De 3/32 en una bici de un piñón | Sin confirmar: depende del ancho del piñón |
| De 12 en 12 | Sin confirmar por cantidad. Contrasta el perfil declarado con el sistema de la bici (Eagle, T-Type, Flattop o HG+) |

Entre dos que coinciden va primero **la que declara justo esos piñones** (`20261223150000`): la HV408,
económica, sirve en 6, 7 y 8, pero una bici de 8 parte con la de 8.

**La pregunta que falta es «¿cuántos piñones atrás?»**: se contesta en el Diagnóstico rápido y queda en la
ficha (`say_bike_drivetrain_v1`). Si no se sabe, lo dice la cadena que se saca: de 4 a 8 es la misma.

**Lo que sigue:** el tablero en la ficha de la bici, que el asistente conteste con él, y encender lo que pase §6.6.

---

## 7. El diagnóstico y las preguntas

### 7.1 Una hoja, tres entradas

Hay **una sola hoja por bici y por visita**: `mechanic_job_bikes.diagnosis_sheet_data`
(`MechanicJobDiagnosisSheet`). Tres momentos escriben en ella:

| Momento | Qué pregunta | Dueño |
|---|---|---|
| Revisión rápida | Qué está mal: siete toques, sin sentarse | `QuickReviewController`, `quick_review_sheet.dart` |
| Pestaña Diagnóstico | La hoja completa, para verla o corregirla | `mechanic_job_form_page.dart` |
| «Configurar» un servicio | Lo que falta para hacer *esa* reparación | `service_question_contract.dart`; cómo se lee en la línea y en el papel, `service_answer_copy.dart` |

El ingreso con foto no escribe aquí: dice qué bici es y qué trae puesto, y eso va a la ficha (§4.6).

**Lo que ya se contestó no se vuelve a preguntar.** Un desgaste anotado en el teléfono aparece
puesto en «Configurar» del computador, y una respuesta más gruesa nunca degrada una medida:
«gastada» no borra un 0,75 medido.

Orden para resolver una pregunta: lo que dice la línea (rueda, lado) → la hoja de esta visita → la
ficha → el modelo de fábrica, como propuesta → preguntar.

### 7.2 Qué puede decir un hallazgo

Tres cosas distintas, que no se mezclan:

- **Una medición:** 0,75 en la cadena, 1,6 mm de rotor. Con número y unidad.
- **Una apreciación:** «Entre 0,50 y 0,75», «Roza», «Descentrada». Con palabras de una lista.
- **Una recomendación:** «Cambiar». No va en la hoja: es una línea del presupuesto.

La hoja dice **cómo está**. No dice qué se hizo («reemplazados»), qué se hará, ni un juicio sin
ancla («ok», «normal»), salvo que la lista de ese campo defina qué significa.

Las listas viven en los `*_canonical_data.dart` de `lib/modules/bikeshop/config/`, y la revisión,
la pestaña y «Configurar» usan la misma.

**El desgaste de cadena** es el ejemplo. `chain_wear_percent` guarda sólo una medición hecha.
`chain_wear_band` guarda la apreciación: `below_50`, `50_to_75` u `over_75`. Si hay medición, manda
ella.

### 7.3 Qué partes se muestran

La hoja tiene ocho sistemas: transmisión, freno delantero y trasero, rueda delantera y trasera,
pedalier, dirección y suspensión. La ficha decide qué se ve: sin rotor en una bici de herraduras,
sin desviador delantero en una 1×, sin amortiguador en una rígida. Lo que no se sabe se muestra: con
el freno sin anotar aparece el rotor, y una suspensión sólo supuesta no esconde la horquilla.

**Falta:** con la suspensión sin anotar todavía no se ofrece el amortiguador trasero.

El dibujo de la bici con sus zonas es un solo control compartido, `BikeSystemController`. El
padre sólo le dice qué zona destacar; el acercamiento y el paso del mouse los maneja él.

### 7.4 El destino de cada pregunta

Cada pregunta de un servicio tiene **un solo destino**, escrito en
`lib/modules/bikeshop/config/service_question_contract.dart`:

| Destino | Ejemplo | Dónde queda |
|---|---|---|
| La línea | ¿Qué rueda? | `mechanic_job_items.location_key` |
| La ficha | ¿Cuántos piñones? | `bike_profiles`, al guardar o al terminar (§8.2) |
| El diagnóstico | ¿Cómo está la piola? | la hoja de la visita |
| El servicio | ¿Cuánto sellante? | `service_configuration_data` |

`service_question_contract_test.dart` falla si aparece una pregunta viva sin destino. Un servicio
no puede ser el primer ni el único lugar de un dato de la bici.

### 7.5 Del hallazgo al presupuesto

La revisión propone, la persona decide. Con lo encontrado se arma la propuesta de servicios
(`quick_review_to_quote_v1`); se quita o se agrega antes de guardarla. La línea recuerda de qué
hallazgo salió (`quick_review_origin`), para no ofrecer dos veces lo mismo y saber después si el
hallazgo se resolvió. Un repuesto se elige ahí mismo (`quick_review_quotes.chosen`, por pregunta y
lado): cambiar otra respuesta de la hoja no lo pierde, y sin elegir queda «Por cotizar».

La nota escrita del diagnóstico es una redacción para leer: sale de lo estructurado, se puede
editar y nunca se lee de vuelta como dato.

### 7.6 Cuánto se hace ahora: esencial, recomendado o completo

Lo marcado es uno solo; el presupuesto puede ser más corto o más largo. Son **tres preguntas que no se
mezclan**: qué tan necesario es cada hallazgo, cuánto trabajo se le hace y qué repuesto lleva (§6).

| Necesidad | Qué es | Va en |
|---|---|---|
| Lo pidió | Lo que trajo a la bici, sea lo que sea | Los tres |
| No puede esperar (`vital`) | No se puede andar, o es andar con algo peligroso | Los tres |
| Muy recomendable (`soon`) | Se puede andar, y dejarlo gasta otra pieza o termina costando más | Recomendado y completo |
| Puede esperar (`later`) | Se nota poco o es preventivo | Completo |
| Se sabe al probar (`only_if`) | El piñón gastado con una cadena nueva: se cambia si salta | Completo, salvo que lo haya pedido |

`finding_work_internal` es el único dueño de la escala. Dice la necesidad según lo medido: una cadena
en 1 % que salta no espera, la misma sin queja es recomendable, y desde once piñones se cambia en 0,5.
Unas pastillas gastadas convienen; si ese freno además frena poco, no esperan. Una cámara pinchada no
espera nunca, y su neumático gastado sí: por eso la hoja los anota aparte (`tube_condition`).
También dice **qué trabajo alcanza**: un freno que frena poco se regula en el esencial y se le hace
mantención en el completo. Frenar poco no espera nunca.

- **Parte por lo que pidió** (`quote_kind_asked_internal`): «operativa», «lo crítico» o «para vender»
  es el esencial; «mantención completa», el completo; lo demás, el recomendado. «Diagnóstico completo»
  es mirar todo, no hacer todo. Nunca se deduce cuánto puede pagar alguien por su nombre, su barrio,
  su bici o lo que gastó antes: si dijo un monto, se usa ese monto.
- **Lo que pidió tiene precio antes de revisar la bici.** «Recibir» lo muestra mientras se escribe el
  pedido (`asked_offer_internal`): el servicio que nombra su verbo, listo para agregar, y el repuesto
  por lo que cuesta puesto el del medio, hasta que alguien lo elige. Lo que no se cambia solo trae
  su servicio: la maza y la llanta, el enrayado; el eje, la mantención de maza. Lo que pidió «revisar»
  espera al diagnóstico. En los tres va como «Lo pidió», aunque la hoja esté vacía.
- **Al cliente le llega uno**, y lo que espera va debajo, en «Para más adelante», con cómo está y
  cuánto cuesta (`quote_waiting_paper_internal`). Los otros dos quedan a un toque de quien atiende.
- **Nada se esconde.** Lo que espera sigue en la lista con su precio, y se agrega de a uno. Queda en
  `quick_review_quotes.waits`: el trabajo no lo reclama como olvidado, y al entregar la bici se dice
  que quedó sin hacer. Si alcanzó a estar una hora o a enviarse, queda en «Quedó fuera».
- **Lo que alguien quitó sigue quitado** con cualquiera de los tres, y el servicio que alguien eligió
  para una pieza se respeta.
- **Un trabajo que ya tiene líneas** se reparte con la misma escala (`job_quote_works_internal`). Una
  línea sin motivo en la hoja se queda si son frenos o no se sabe qué es; una mantención puede esperar.
- **«Tiene $40.000»**: primero lo que pidió y lo que no espera; de eso, lo peligroso; y a igualdad,
  lo que gasta otra pieza si se deja. El orden es de `quote_work_order_internal`. Se escribe en
  «Tope», en «Ajustar presupuesto», y el asistente lo contesta con `job_quote_kinds_v1`.
- **El mismo repuesto, más barato o mejor**: en «Ajustar presupuesto» cada repuesto trae los otros con
  que se hace lo mismo, si están en la bodega, con lo que costaría la línea
  (`same_part_options_internal`). La familia es la de «Lo que no puede faltar»: ordena por uso, no
  certifica que calce, y por eso elige una persona. Lo que la línea cobra sobre el catálogo se
  conserva: es la instalación. Lo reemplazado no queda «fuera». El asistente
  ve el más barato y el más caro; en una bici de supermercado ofrece el primero, y en una buena nunca
  uno inferior al que trae. No hay lista de marcas económicas: en una misma tienda van de $129.000 a
  $700.000, y ordenar por marca acierta lo mismo que por uso (279 contra 277 de 516 repuestos).
- **Un repuesto se propone puesto.** Lo que se suma por ponerlo es un monto por pregunta
  (`install_price_internal`), va dentro de su precio y no toca el catálogo. Las pastillas no lo llevan
  si en ese mismo presupuesto, o en una línea del trabajo, ese freno se regula, ni la cámara si en esa
  rueda se cambia el neumático (`fitted_elsewhere_internal`); por eso cambia entre un presupuesto y
  otro (`quote_kind_applied_internal`). La línea guarda cuánto fue
  (`quick_review_origin.installed`).
- **Quien lee los chats sigue con su propia regla**, a propósito: con tres casos reales la escala
  dejaba fuera más de lo que el taller terminó haciendo, y la regla de hoy pasa su examen completo.

Interruptor: `company_settings` `quote_kinds`.

---

## 8. El trabajo

### 8.1 Una línea dice sobre qué

`mechanic_job_items` guarda, además del producto y su precio: el sistema (`system_key`), la pieza
(`component_slot_key`), el lado (`location_key`), qué se hizo (`intervention_type`) y la bici
(`job_bike_id`). Es el mismo vocabulario del diagnóstico y de la memoria. No se inventan otros
campos para apuntar a una pieza.

Una línea de **General** no es de ninguna bici, tampoco cuando el trabajo tiene una sola: es lo que
el cliente compró aparte. No toca la ficha ni la memoria. Lo que se escribe antes de elegir la bici
se reparte al elegirla: servicios y componentes van a la bici, lo demás a General.

Los servicios se agrupan por sistema, pieza y operación (`service_profiles`). El nombre comercial
del servicio no decide nada técnico. Detalle: `docs/architecture/servicios-del-taller.md`.

### 8.2 Confirmar, cambiar e instalar

La distinción más valiosa de todo el sistema:

- **Confirmar** es decir lo que la bici ya tiene: «la miré, es de 32». Se escribe en la ficha al
  guardar el trabajo.
- **Cambiar** es dejarla distinta: una llanta de 28. Queda pendiente en la línea y pasa a la ficha
  **al terminar el trabajo**. Un presupuesto rechazado o una línea borrada nunca cambian una bici.
- **Declarar** es lo que dice la ficha de la pieza instalada. Entra sin confirmar hasta que alguien
  lo mida.

En la línea se ve antes de que pase: «Cambia la ficha: 32H → 28H».

### 8.3 Al terminar

El disparador es el estado FINALIZADO o ENTREGADO. En la misma transacción, el servidor
(`transition_mechanic_job_status` → `apply_job_installed_bike_facts_internal`) deduce de las líneas
guardadas qué quedó instalado, lo compara con la bici y lo escribe con su recibo.

- **Se mira el conjunto.** Maza y cassette del mismo trabajo se miden entre sí, no contra la bici
  de antes. Guardar varias líneas de un trabajo terminado es un solo cambio.
- **Lo que no entra limpio no frena nada.** Queda como aviso en la historia de la bici
  (`bike_events`, `installed_fact_*`).
- **Se puede repetir.** La llave es la línea y lo que instala: reintentar no escribe dos veces, y
  una corrección hecha después no se pisa.
- **Corregir un trabajo terminado también corrige la ficha**: la línea y su efecto se guardan
  juntos.
- **Borrar la línea no deshace la ficha.** Deja un aviso: no se sabe cuál de las dos era el error.

Pieza por pieza: `docs/architecture/cambios-de-partes.md`.

### 8.4 Lo que quedó pendiente

Un repuesto que no alcanzó a llegar puede quedar pendiente en un trabajo que igual se entrega. No
está en la bici. `job_part_left_pending_v1` responde si una línea quedó así, y **la ficha y la
memoria le preguntan a la misma función**. Antes sólo le hacía caso la ficha, y la memoria daba por
instalada una pieza que seguía en camino.

**Falta:** contesta por producto y por bici. Con dos neumáticos iguales y uno pendiente, saca los dos.

### 8.5 Qué se instaló, contestado dos veces

La ficha lo deduce de la relación técnica (`apply_job_installed_bike_facts_internal`) y la memoria, de
la familia técnica del producto (`bike_part_of_family_internal`). Las dos corren en el servidor y leen
las mismas líneas. El nombre no decide qué pieza es: sólo ayuda a saber de qué lado va y qué arregló
un servicio.

**Falta:** que las dos partan de una misma lista, y que el cambio se lea como cambio:
«Transmisión · 3×7 → 1×8 · PG-00812 · 22 dic», con lo que salió y lo que entró.

---

## 9. La memoria

**Se calcula cada vez que se abre la bici** (`bike_memory_v1`), con las hojas y las líneas de todos sus
trabajos. Nadie la escribe y no hay una copia que envejezca: corregir en abril un trabajo de enero no
saca lo que se instaló en marzo, porque manda la fecha del trabajo y no la del guardado.

| Qué contesta | De dónde sale |
|---|---|
| Qué pieza está puesta, de qué lado, desde cuándo y con qué trabajo | Las líneas de los trabajos terminados, en orden de fecha |
| Qué quedó sin resolver | Lo malo que anotó cada hoja, menos lo que arregló un trabajo posterior |
| Cómo quedó cada sistema | Lo anterior, y la nota del mecánico cuando dijo algo peor |
| Qué se midió o se miró, y cuándo | Cadena, rotores, pastillas, horquilla |

- **Una pieza nueva saca a la anterior** de esa posición. Si el trabajo se borra, la anterior vuelve.
- **Un problema se cierra con lo que lo arregla**: un aro doblado con un enrayado, no con un centrado.
  La tabla de qué arregla qué está en `bike_findings_internal`, una fila por problema. Un crítico
  siempre dice por qué lo es.
- **Un trabajo cancelado también cuenta lo que vio.** El problema sigue abierto: nadie lo arregló.
- **Lo de General no entra**, tampoco lo pendiente (§8.1, §8.4).
- **Una apreciación no se guarda como medida.** `chain_wear_band` es una apreciación, sin número.
- **Lo que el cliente no aceptó** se lee con lo pendiente de la bici (`bike_pending_work.dart`), y la
  próxima visita lo ofrece.
- La pieza puede ser un producto del inventario o la original de fábrica. No se crea un producto para
  poder nombrar una pieza que ya venía puesta.
- Las pantallas leen la memoria. Ninguna arma su propia historia.

`bike_events` es otra cosa: la historia de lo que pasó con la ficha, con su fecha, su autor y su
trabajo. Ésa sí se escribe, y no se corrige.

`bike_observations`, `bike_interventions`, `bike_component_lifecycles` y `bike_system_states` están
**retiradas**: nadie las lee, y sólo las escriben las versiones de la app anteriores a la 1.4.0.

---

## 10. Guardar y probar

### 10.1 Cómo se guarda

- **Un comando por cosa.** La bici con su ficha: `save_bike_aggregate`. Las líneas con lo que
  «Configurar» confirmó: `save_mechanic_job_lines_v1`. El estado con lo instalado:
  `transition_mechanic_job_status`. No se separan en varias llamadas.
- **Con llave y versión.** Reintentar después de un corte no duplica, y una versión vieja no pisa
  una nueva.
- **Con respaldo en el equipo.** El comando se guarda antes de enviarse (`WorkshopCommandOutbox`) y
  se reenvía solo si se cortó internet.
- **Por taller.** Todo lo de un taller filtra `tenant_id`. `bike_catalog` y las definiciones
  técnicas son de todos y sólo las escribe el servidor.

Detalle: `docs/architecture/guardado-del-taller.md` y `docs/architecture/write-durability-contract.md`.

### 10.2 Lo que no se rompe

| Regla | La cuida |
|---|---|
| Cada pregunta de servicio tiene un destino | `service_question_contract_test.dart` |
| La bici y su ficha se guardan juntas | `bike_aggregate_persistence_architecture_test.dart`, `atomic_bike_aggregate_save.sql` |
| Un dato suelto lleva el valor esperado y su recibo | `bike_technical_fact_patch.sql` |
| Lo instalado entra al terminar, una sola vez | `job_installed_bike_facts.sql`, `job_line_installed_bike_facts.sql` |
| Cada pieza cambia, calza o se revisa según su fila | `part_change_bike_facts.sql`, `part_change_hub.sql`, `part_change_rear_cogs.sql`, `part_change_rim.sql`, `part_change_tire_bsd.sql`, `part_change_cockpit.sql` |
| Un repuesto pendiente no está en la bici | `a_pending_part_is_not_on_the_bike.sql` |
| La misma historia da la misma memoria, y cada problema se cierra con lo suyo | `the_bike_remembers_its_parts.sql`, `bike_memory_test.dart` |
| Lo confirmado de una pieza vale hasta que el taller la cambie | `bike_parts_today_test.dart` |
| Lo dicho en el celular llega al computador | `continue_on_the_phone.sql`, `bike_form_on_the_phone_test.dart` |
| Un rango no es una medición | `a_wear_range_is_not_a_measurement.sql`, `bikeshop_diagnosis_sheet_test.dart` |
| Una bici fotografiada enseña su modelo | `bike_catalog_learns.sql`, `bike_model_link_test.dart` |
| Un nombre escrito vive en las listas | `bike_name_in_lists.sql` |
| El tipo de bici no se supone | `bike_type_review_test.dart` |
| La compatibilidad no detiene nada | `workshop_compatibility_checks_off.sql`, `workshop_compatibility_off_test.dart` |
| El motor no lee nada que el wiki no explique | `compatibility_wiki_contract_test.dart` |
| Este documento no vuelve a crecer | `master_schema_contract_test.dart` |

### 10.3 Antes de cambiar algo

1. Mirar los datos reales de producción, no lo que dice el código que debería haber.
2. Si es técnico, el wiki primero; después Sheldon Brown, Park Tool y la tabla del fabricante.
   Se abre la fuente, no el resumen de un buscador.
3. Revisar las seis capas (§2). Un concepto que entra en una y las otras no pueden decir está a
   medias.
4. Ensayar con datos reales en `begin … rollback`.
5. Borrar lo que se reemplazó. Dos dueños para la misma regla es la causa de casi todo lo que se
   arregló aquí.

---

## 11. Cómo se sabe si sirve

No por cuántos datos hay guardados. Por cuántas veces sirvieron. Se mira una vez al mes:

| Indicador | Cómo estaba el 2026-12-22 |
|---|---|
| Preguntas de «Configurar» que ya venían contestadas | sin medir |
| Bicis que volvieron con su ficha al día | sin medir |
| Bicis con aro y tipo elegidos por una persona o por la foto | sin medir |
| Bicis con sus velocidades anotadas | 90 de 590 |
| Productos con stock y ficha técnica | 434 de 467 |
| Recomendaciones equivocadas | sin medir: el motor está apagado |
| **El dato que, de haber estado, habría resuelto más consultas** | sin medir |

El último manda. Es el que dice qué preguntar en el taller y qué investigar primero.

---

## 12. Dónde quedó lo demás

### Contratos vecinos

| Tema | Documento |
|---|---|
| Foto de ingreso, cámara guiada, celular vinculado, catálogo de modelos | `docs/architecture/bike-photo-intake-contract.md` |
| Fichas de productos | `docs/architecture/product-technical-specifications-contract.md` |
| «¿Ya existe este producto?» | `docs/architecture/product-identity-matching-contract.md` |
| El oficio y las fuentes | `docs/wiki/compatibilidad/index.md`, `docs/architecture/bicycle-compatibility-knowledge.md` |
| Etapas del trabajo, presupuesto y factura | `docs/architecture/flujo-del-trabajo.md`, `docs/architecture/ciclo-del-trabajo-por-etapas.md` |
| El repuesto que espera un trabajo | `docs/architecture/job-parts-contract.md` |
| Claude en la operación | `docs/architecture/claude-en-la-operacion.md` |

### Lo que salió de este documento el 2026-12-22

El texto se movió completo. Un comentario o un documento que diga «Master Schema, «X»» se busca
aquí por el nombre de la sección:

| Sección anterior | Ahora en |
|---|---|
| Visit Workspace Layer, In-product Jobs Table guide, Executed Work Layer, Work Tray Layer, Orthogonal job modes, buscar en los trabajos, listas por página, Borrar un cliente | `docs/architecture/trabajos-del-taller.md` |
| Guided Service Layer, Service Taxonomy Direction | `docs/architecture/servicios-del-taller.md` |
| Atomic bicycle aggregate, La bandeja de comandos, Líneas y ficha en un solo comando, Sync and Orchestration Pipeline (hoy «La memoria de la bici no se guarda») | `docs/architecture/guardado-del-taller.md` |
| Lo instalado lo escribe la transición, Checkpoint: fotos, cierre con ficha pendiente y partes, General y la factura | `docs/architecture/cambios-de-partes.md` |
| Avisos del taller al cliente, El aviso de mantención, El correo de un trabajo, Pedido de reseña, La historia del trabajo no anota los «leído» | `docs/architecture/avisos-del-taller.md` |
| Claude en los chats, Claude responde fuera de horario, Claude revisa los chats | `docs/architecture/claude-en-los-chats.md` |
| Hoy, El cierre del día, El manual del taller, Lo que no puede faltar, Contar la bodega, Llegó la caja, Precios de servicios, Supply needs, Purchase custody | `docs/architecture/hoy-stock-y-precios.md` |
| Delivery and service-warranty ledger, Comprobante de entrega y garantía | `docs/architecture/entrega-y-garantia.md` |
| Strategic workshop KPI read model | `docs/architecture/metricas-de-operacion-del-taller.md` |
| Ficha del motor | `docs/wiki/compatibilidad/paginas/pedalier.md` |
| El buscador traduce la frase del operador, opciones en el chat, costo del asistente y lo demás del asistente | `docs/architecture/asistente-y-buscador.md` |
| Colas de trabajo, notas de continuidad, plan V1, reglas de abril y evidencia de publicaciones | `docs/archive/2026-12/BIKE_WORKSHOP_MASTER_SCHEMA_hasta_2026-12-22.md` |
