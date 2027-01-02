# Inspección del ERP, módulo por módulo

«Hace poco te dije que fueras inspeccionando de a poco toda la aplicación,
sobre todo el módulo de trabajos completo, en busca de inconsistencias, cosas
para agregar, cambiar, mejorar, eliminar… cambiar arquitecturas que estén
malas, cambiar bases que estén malas… si yo no me hubiese dado cuenta… tú no
hubieses hecho nada» — el dueño, 2026-12-06.

Ese día el asistente contó 17 trabajos con 14 en la tabla «Trabajos
activos». La causa fue una segunda regla de «activo» escrita aparte. La
revisión semanal de `AGENT_ROOT_FIX_PLAN.md` §5 no la vio: mira salud, gasto,
la tienda y la plata. No compara si una misma cosa se decide igual en todas
partes.

Esta inspección es la que sí compara. Corre cada noche fuera del horario del
taller, por la tarea programada `vinabike-inspeccion-del-erp`. Cada noche
toma **un área** de la lista, en orden, y deja anotado aquí lo que encontró y
lo que arregló.

## Qué busca en cada área

1. **Una misma idea decidida en más de un lugar.** Ejemplos: entregado,
   terminado, activo, pagado, facturado, por cobrar, en el taller, vencido.
   - Se buscan todas sus definiciones: en `lib/` (`git grep`) y en las
     funciones de la base (`pg_get_functiondef` que nombran el estado o la
     columna).
   - Se comparan entre sí y con la regla que el dueño ve en pantalla.
   - Dos definiciones que difieren son un hallazgo aunque hoy den lo mismo.
2. **Datos que contradicen sus propias reglas,** medidos en producción con
   pocas lecturas, siempre con `tenant_id`. Ejemplos:
   - un estado viejo que dice entregado y un estado propio que no;
   - una marca de pagado o facturado que no calza con su factura;
   - una fecha que falta donde la regla la exige.
3. **Lo que una pantalla, el asistente o Inicio muestran distinto** de lo que
   muestra otra pantalla para lo mismo. Se calcula con datos reales y se
   compara cifra por cifra.
4. **Lo que quedó vivo sin uso:** funciones viejas, columnas que nadie llena,
   pantallas o servicios sin consumidores.
5. **Arquitectura mal armada:** escrituras de varios pasos desde la app sin
   transacción, listas que se releen enteras, la misma consulta en varios
   servicios. Lo de rendimiento va a `AGENT_ROOT_FIX_PLAN.md`.
6. **Lo que falta o sobra,** nacido de un dato real del área: hasta dos
   propuestas.

## Qué hace con lo que encuentra

- **Lo anota abajo**, en el registro de esta noche, con su cifra y su fecha.
  Lo que es de raíz va también a `AGENT_ROOT_FIX_PLAN.md` §4.
- **Lo arregla si cabe esa misma noche**, con las reglas de `CLAUDE.md`:
  - Datos y base: se reproduce, se ensaya en `begin … rollback` contra
    producción, se aplica con `scripts/db/deploy_migration.sh` y su
    `--verify`, y se relee. Si cambia una regla, antes se corren también
    las pruebas que siembran el valor que cambia de sentido, no sólo las
    que la nombran (`AGENT_DATABASE_CONTRACT.md`, 2026-12-18).
  - Servidor (funciones de Supabase): se prueba y se despliega.
  - App: directo en `main`, en el checkout principal, con su prueba y su
    registro, y sale en la tanda de esa noche sin esperar la palabra del dueño
    (2026-12-22). Antes iba a una rama `inspeccion-<fecha>` que esperaba su
    «sí» en un chat que nadie abría: «Garantías» estuvo once días afuera, y el
    arreglo de Facturas llevaba tres cuando esa lista pasó al servidor, que
    copió la regla vieja de `main`. Una regla que también vive en la base se
    arregla ahí la misma noche.
- **No toca lo que le llega al cliente** (avisos, correos, WhatsApp), ni
  plata de verdad, ni borra sin vuelta atrás. Eso se propone.
- **Avisa al teléfono del dueño** con dos o tres líneas: qué encontró, qué
  arregló y la única decisión que necesite su palabra.

## Todas las noches, antes del área: los archivos de los proveedores al día

Lo que se vende a pedido sale de la lectura del archivo del proveedor
(`docs/architecture/supplier-relationship-domain.md` §9). Si el archivo deja de
renovarse, todo lo suyo sale de la venta sin que ninguna pantalla lo diga. Se
corre `scripts/db/query.sh production --file supabase/manual_checks/diagnostics/supplier_feeds_are_fresh.sql`:

- `vende` en `false` o `fallas_seguidas` sobre 3: se anota y se le avisa al
  dueño con el proveedor y las horas. El archivo lo arregla el proveedor; nunca
  se sube el tope para que siga vendiendo con un stock viejo.
- `listados` o `con_stock` a menos de la mitad de la noche anterior: se mira qué
  falta antes de creerlo.

## Todas las noches, antes del área: los precios de lo que se vende a pedido

El proveedor cambia sus precios y sus ofertas sin avisar (65 productos en los
20 días anteriores al 2026-12-14). Desde ese día el costo se actualiza solo en
cada lectura, y un producto que queda bajo su costo con IVA sale de la venta
solo. Lo que falta es ponerle un precio, y eso necesita mirar el mercado:

1. Se corre
   `scripts/db/query.sh production --file supabase/manual_checks/diagnostics/on_order_prices_against_cost.sql`.
   Trae lo que se vende a pedido con menos de 15 % entre el precio y el costo
   de hoy con IVA, lo que está bajo el costo primero. Sin filas, se sigue con
   el área.
2. A cada uno se le busca el precio de ese día en las otras tiendas, por su
   código de barras: Rideshop lo muestra en `/products/<handle>.js`; después
   Better Bike y Tienda Ride.
3. El precio nuevo va bajo el de la competencia, termina en 990 y deja cerca de
   20 % sobre el costo de hoy con IVA. Las tallas y colores de un mismo modelo
   llevan un solo precio. Si el mercado no deja ni recuperar el costo, se deja
   fuera de la venta: se puede cotizar.
4. Se ensaya en `begin … rollback`, se escribe, se abre la ficha en la tienda y
   se anota en el registro de esa noche: producto, precio de antes y de ahora,
   costo y contra quién se comparó.
5. No se toca un precio que esté en una historia o una promoción vigente sin
   avisarle a la sesión que la lleva.

## Todas las noches, antes del área: las facturas que no siguieron al trabajo

Desde el 2026-12-15 la factura sigue al trabajo (flujo del trabajo, bloque 4,
tramos 1 a 3): nace confirmada al pasar a Terminado o a Entregado y se anula al
pasar a Cancelado. Si no puede, el trabajo pasa igual y nadie lo dice fuera de
«Revisar». Se corre
`scripts/db/query.sh production --file supabase/manual_checks/diagnostics/jobs_finished_without_invoice.sql`;
cada fila es un trabajo terminado o entregado en los últimos tres días que
sigue sin factura confirmada, o uno cancelado con la factura viva.

- **`error` o `borrador`.** Se anota con su motivo. El arreglo es el comando
  que ya existe: completar el componente, resolver la garantía o «Facturar
  presupuesto». Si el mismo motivo se repite en dos trabajos, la puerta tiene
  una falla y va a `AGENT_ROOT_FIX_PLAN.md`.
- **`sin_si`.** El taller terminó sin la aprobación: lo muestra «Revisar: sin
  el sí» y no se toca de noche.
- **`con_pagos`, en un cancelado.** Hay dinero que devolver o dejar a favor:
  lo decide el dueño, que es quien mueve la plata. Se anota y no se toca.
- **`sin puerta`.** El cambio no pasó por el comando, o el modo estaba en
  sombra. Se mira `company_settings.job_accounting_gates_mode` antes de
  creerlo.

## Todas las noches, antes del área: las pruebas de la base, enteras

No hay CI que corra las pruebas de la base (pgTAP). El 2026-12-18 había diez
archivos rojos en `main`. Varios ya estaban anotados el 2026-12-09, y nadie
volvió a correrlos (R-126):
- uno encontró una falla real: un aviso automático marcaba como leído el chat
  del cliente (R-127);
- otro llevaba rojo desde agosto, porque probaba una firma que ya era sólo un
  aviso para la app vieja.

Con la plantilla local al día se corre la suite entera antes de revisar el
área. El procedimiento está en `AGENT_DATABASE_CONTRACT.md`, «Todas las pruebas
de la base en la copia local».

```bash
bash scripts/db/test_production_shape.sh --offline --all
```

- Si responde «There is no finished template», una corrida con `--reuse` y cualquier prueba la
  rehace. El volcado tarda unos diez minutos y lee todas las tablas: mientras dura, ensayar una
  migración con `alter table` o un disparador nuevo cae por espera (2026-12-28).
- Se anota la salida final por reloj, duración, fallas y candidatas aisladas.
  Si el comando falló, se abre el registro completo que indica. No hay una
  lista de rojos aceptados.
- Se mira cada rojo esa noche. Si la regla cambió a propósito, se corrige la
  prueba conservando la protección y anotando qué cambió y cuándo. Si encontró
  una falla real, se registra con su reproducción en `AGENT_ROOT_FIX_PLAN.md`
  y se arregla si cabe.
- La prueba de una migración en evaluación se corre en una copia aparte
  del mismo comando. Su falla también deja la suite roja.

## Orden de las áreas

El taller primero, porque es lo que más usa el negocio.

1. Taller · estados y ciclo del trabajo (entregado, terminado, activo,
   cancelado, fechas).
2. Taller · plata del trabajo (factura, pagos, por cobrar, presupuestado).
3. Taller · bicicletas del trabajo (`mechanic_job_bikes`, la bici de la
   cabecera, la ficha y la memoria de la bici).
4. Taller · presupuestos y cotizaciones (aprobación, vencimiento,
   conversión).
5. Taller · garantías y ventas sueltas.
6. Taller · tareas y bandeja (`smart_tasks`, servicios encargados).
7. Taller · avisos al cliente y comprobantes.
8. Asistente IA contra las pantallas (cada cifra que da, contra la pantalla
   que la muestra).
9. Inicio contra los datos (cada cifra del tablero, contra su fuente).
10. Ventas y facturas.
11. Compras y proveedores.
12. Inventario y catálogo.
13. Contabilidad (libro, IVA, conciliación).
14. Clientes y portal.
15. Mensajería y correo.
16. Recursos humanos y sueldos.
17. Sitio web y tienda (con `docs/wiki/sitio-web/`).

Terminada la lista, vuelve a empezar por el taller.

## Registro

### 2026-12-14 · Precios de lo que se vende a pedido (a mano, la primera pasada)

Salió al publicar las mazas SRAM: antes de ponerles precio se comparó todo lo
a pedido con el costo de ese día.
- **Dos se vendían bajo el costo** desde el 9 de diciembre: el motor SRAM GXP
  (SR00129) pasó de $31.990 a $51.990 y las pastillas SRAM metálicas de cuatro
  pistones (SR00314) de $24.990 a $34.990. Rideshop los tiene a $52.990 y
  $35.990 con el mismo código de barras. No se había vendido ninguno.
- **Cuatro dejaban entre 3 % y 12 %**: rodilleras Leatt AirFlex Pro XL y XXL de
  $68.990 a $79.990 (Rideshop $86.990 y $81.990; Tienda Ride no las tiene en
  esas tallas), extractor Topeak Ninja C de $28.990 a $31.990 ($32.990) y bolso
  Topeak Aero Wedge DX de $30.990 a $33.990 ($34.990).
- **Queda como está** la rodillera Leatt 3DF 5.0 a $65.990: la XXL deja 9,8 %,
  pero las cuatro tallas llevan un solo precio y Rideshop vende la S/M a
  $67.990.
- La causa quedó cerrada ese día: el costo se actualiza en cada lectura del
  proveedor (`20261214100000`).

### 2026-12-06 · Taller · estados y ciclo (a mano, la noche del reclamo)

Hecho ese día:
- «Activo» tenía tres versiones. Quedan dos copias: la de la app y la de la
  base (`workshop_active_jobs_internal_v1`), fijadas por pruebas. El
  asistente ya cuenta con la de la base: R-24.
- 154 trabajos entregados sin fecha de entrega tomaron la fecha de pago de
  su factura (`20261206233000`).

Encontrado y medido (2026-12-06):
- **«Entregado» se decide en 13 archivos de la app y en 30 funciones de la
  base,** cada una con su versión. Hay un dueño en cada lado:
  `isMechanicJobCurrentlyDelivered` en la app y
  `mechanic_job_resolves_delivery` en la base, pero la mayoría de los lugares
  no los usan.
- **PG-00658 sigue en «Trabajos activos» y nadie sabe si la bici sigue en el
  local.** Está en «Retiro sin servicio» desde el 3 de noviembre. Ese estado
  es de fase terminada, pero no marca entrega, así que la tabla, el
  directorio de bicicletas y el asistente creen que la bici sigue en el
  taller. Aunque se marcara como entrega, la regla de activos lo dejaría
  igual: sólo saca un entregado si está facturado y pagado, y un presupuesto
  de $0 nunca se factura.
  **Corregido el mismo día por el dueño:** al principio escribí que la bici
  ya estaba retirada y propuse que «Retiro sin servicio» marcara entrega. El
  coworker marca ese estado cuando el cliente avisa que la va a retirar
  porque no aprobó el presupuesto, no cuando se la lleva («no necesariamente
  que ya la entregó»). Marcar entrega la daría por ida sin saberlo: el
  arreglo quedó descartado. Lo reemplaza el rediseño del ciclo del trabajo
  (abajo): «No aprobó» deja la bici «lista para retiro» hasta que alguien
  aprieta «La vinieron a buscar».
- **2 trabajos con sus dos estados contradiciéndose:**
  - PG-00005: el estado viejo dice ENTREGADO y el propio, «Terminado».
  - PG-00265: el viejo dice FINALIZADO y el propio, «Entregado».
- **195 trabajos entregados entre diciembre de 2025 y julio de 2026 no
  tienen fecha de término.** Esa fecha se empezó a completar sola después.
  Las métricas de tiempo de trabajo de Inicio de esos meses no los cuentan.
- **53 trabajos de bici (diciembre de 2025 a mayo de 2026) no tienen su bici
  en la lista de bicis del trabajo,** sólo en la cabecera. La franja
  «Bicicletas» y la historia de la bici leen la lista.
- **24 trabajos cancelados siguen marcados «facturado»** aunque su factura
  está anulada. Hoy no cambian ninguna cifra, porque el cancelado ya sale de
  todo, pero la marca contradice a la factura.
- **Dos lecturas viejas del asistente siguen vivas sin uso**
  (`assistant_query_workshop_jobs_v2`, `assistant_search_workshop_jobs_v1`):
  R-24.

### 2026-12-06 · Taller · aprobación y diagnóstico (al preparar el rediseño)

El dueño pidió ese día un rediseño entero del ciclo del trabajo, no parches:
«cómo están definidas cada una de las cosas… cómo están interconectadas…
como con cinta adhesiva pegada». La propuesta está en el lienzo de Claude
Design «Ciclo del trabajo, rediseñado»: tres carriles (la bici, el trabajo y
la contabilidad), un comando por botón con sus puertas y seis etapas. El
tercero se llamaba «la plata» hasta que el dueño lo corrigió ese mismo día:
«no es estrictamente temas de plata… sobre todo temas de descuento de
stock». Espera su
opinión. Al prepararla, con los 14 trabajos activos, salió esto:

- **La aprobación del cliente vive en cuatro lugares y cada camino escribe
  uno distinto:** R-25.
  - PG-00743: la revisión de WhatsApp anotó en el historial «el cliente
    aprobó por escrito» y movió el estado, pero el trabajo quedó con el
    presupuesto pendiente y la marca de aprobado en falso. Después se marcó
    «Terminado» sin factura. Es el caso del dueño: «trabajos terminados con
    la factura recién como presupuesto».
  - PG-00731: el cliente aprobó con el botón de WhatsApp el 1-dic, y diez
    minutos después una persona reabrió el presupuesto, con «1» como
    motivo, para cambiar una línea. Aprobar congela las líneas, y reabrir
    pone la marca en falso: sólo el historial guarda el sí. Desde julio, el
    botón aprobó 10 presupuestos y 3 hubo que reabrirlos. (Corrige el mismo
    día «la causa no está confirmada».)
  - La marca de aprobado por bici no la escribe ninguna pantalla: está en
    falso en las 617 bicis que han pasado por trabajos, no sólo en las siete
    activas que se miraron primero.
- **El diagnóstico no está conectado con el presupuesto.** La ficha de
  diagnóstico de PG-00743 dice «sin revisar» en 7 de sus 8 sistemas, frenos
  incluidos, aunque el presupuesto le cambia las pastillas. Ninguna de las
  siete bicis tiene texto de diagnóstico. Propuesta del rediseño: cada línea
  del presupuesto cae en un sistema de la bici, y el diagnóstico y la
  memoria de la bici se escriben solos desde ahí.
- **La tabla de trabajos tiene 28 disparadores,** cada uno con una regla
  pegada encima. El rediseño los reemplaza por comandos en la base.

### 2026-12-07 · Taller · plata del trabajo (tarea nocturna)

Medido de madrugada, con 667 trabajos vivos y 625 con factura.

Lo que calza:
- Las marcas «facturado» y «pagado» del trabajo calzan con su factura en
  todos los casos.
- El total del trabajo es igual al total de su factura en todos los casos.
- Ninguna factura anulada tiene asiento vivo ni pagos.

Encontrado:
- **«Sin pagar» de Trabajos mostraba 32 trabajos reales y sólo 3 debían
  algo.** 24 eran trabajos anulados, porque su factura anulada cuenta como
  «facturada y no pagada»; 5 eran garantías en $0. El filtro «Sin pagar» del
  diálogo de asignar una conversación tenía la misma regla.
- **«Por cobrar» de los totales de Trabajos era 7,5 veces lo debido** en ese
  filtro. Restaba lo pagado del total de todo el alcance, así que:
  - sumaba las facturas de los trabajos anulados;
  - un pago de más en un trabajo descontaba la deuda de otro.

  La tarjeta del teléfono hacía la misma cuenta por trabajo.
- **«Activo» seguía copiado en dos lugares más de la app,** después de R-24:
  - El resumen rápido del asistente (`_isActiveJob` en `ai_service.dart`),
    que contesta «dame un resumen de los trabajos activos» con los trabajos
    que tiene la app. Con los datos de esa noche contaba 27 contra 14 de la
    tabla: no cierra los presupuestos sueltos rechazados o vencidos ni las
    ventas pagadas, y cuenta los de prueba si nadie los filtró antes.
  - El filtro «Activos» del diálogo de asignar una conversación.
- **«Pagado» se decide de tres formas en la app:**
  - por el estado de la factura;
  - por lo abonado contra el total, en las ventas;
  - por la marca del trabajo, en el asistente.

  Hoy dan lo mismo.
- **«Facturado» incluye un borrador.** Un trabajo con su presupuesto como
  borrador de factura cuenta como «facturado», y la tabla de activos lo
  muestra como cobrado a medias. Lo es en lo operativo: PG-00747 se entregó
  el domingo con la factura en borrador y nadie la emitió ni la cobró. Pero
  no está en la contabilidad: un borrador no se asienta, así que no aparece
  en las cuentas por cobrar.
- **Dos facturas emitidas con saldo:**
  - PG-00414 está terminada y sin retirar desde junio, sin un pago.
  - PG-00688 tiene un abono de la mitad desde noviembre.

  Las dos están en «Trabajos activos».
- **FV-00326 y FV-00391** (PG-00196 y PG-00236) tienen pagos mayores que su
  total. Ya esperan la respuesta del coworker (las cuatro preguntas del
  2026-12-06): no se tocaron.
- **Ya registrado en R-26:** los dos nombres para un mismo estado de factura
  (`cancelado`/`cancelled`, `enviado`/`sent`) y el asiento que se borra en vez
  de reversarse. Esta noche se midió quién lee cada nombre:
  - `create_sales_invoice_journal_entry` sólo reconoce `cancelled`;
  - `chat_review_job_card_internal` sólo traduce `paid` y `draft`.

  Hoy no causan daño, porque ningún camino le pasa una factura `cancelado` a
  la primera.

Arreglado esa noche, en la rama local `inspeccion-2026-12-07` (dos commits,
sin publicar: espera la palabra del dueño):
- `mechanicJobAmountOwed` e `isMechanicJobAwaitingPayment` son la única
  regla de lo que debe un trabajo. La usan:
  - «Sin pagar» y su chip;
  - «Por cobrar» de los totales;
  - la tarjeta del teléfono;
  - el diálogo de asignar.

  No deben nada un trabajo o una factura anulados, una propuesta, lo ya
  pagado ni una garantía en $0. Un pago de más no descuenta la deuda de otro.
- El resumen del asistente y el «Activos» del diálogo usan
  `isMechanicJobOperationallyActive`, la misma regla que la tabla y la base.
- Las pruebas nuevas pasan, junto con las 306 que leen esos archivos. La
  nota de versión es `workshop-unpaid-and-active-one-rule`. Falta la captura
  en la app, al publicar.

Propuestas:
1. **Que «Entregado» pida la factura emitida o un «se cobra después»
   explícito.** PG-00747 se entregó con un borrador, y el borrador no entra en
   la contabilidad. Va con la puerta de Terminado del rediseño (R-25/R-26).
2. **Una vista «Por cobrar del taller»** que muestre, junto a cada trabajo que
   debe, desde cuándo. PG-00414 lleva seis meses debiendo y sólo se ve
   mezclada en «Activos». Sale de `mechanicJobAmountOwed`, sin regla nueva.

### 2026-12-09 · Taller · bicicletas del trabajo (tarea nocturna)

Medido de madrugada, con 669 trabajos vivos, 605 filas de bici por trabajo
y la memoria de las bicis (1.393 observaciones, 1.044 estados de sistema,
623 intervenciones, 213 partes registradas).

Lo que calza:
- Ninguna bici de un trabajo es de otro cliente ni de otro taller, ninguna
  línea apunta a la bici de otro trabajo y no hay filas repetidas.
- Cuando un trabajo tiene filas por bici, la bici de la cabecera siempre está
  entre ellas (eran 50 que no el 2026-10-02).
- El subtotal de cada bici calza con sus líneas en las 556 filas con líneas.
- La memoria no tiene huérfanos: cada fila apunta a un trabajo, una bici y
  una línea que existen.
- «La bici sigue en el taller» del directorio de bicicletas y «Trabajos
  activos» dan los mismos 6 trabajos reales. La regla del directorio deja
  otros 8, todos de prueba, y los dos lados los descartan.

Encontrado:
- **La ficha de 9 bicis mostraba lo que dejaron 9 trabajos borrados:** 4
  intervenciones, una parte «instalada», 48 observaciones y 18 estados, en 21
  sistemas. La lista de visitas de la misma ficha ya los sacaba. Dos casos:
  - un presupuesto «solo informativo», borrado al día siguiente, dejó en su
    bici un freno delantero «instalado» que nunca se instaló;
  - un trabajo borrado porque «la bicicleta no es la correcta» dejó en esta
    bici 16 observaciones y 4 estados del diagnóstico de otra.

  La raíz: borrar un trabajo no tocaba lo que el trabajo había escrito en la
  memoria. **Arreglado esa noche** (abajo).
- **Cada bici de un trabajo tiene un segundo estado, que se escribe sin el
  comando de estado:** R-43.
  - En un trabajo de varias bicis, la fila de cada bici trae su propio menú
    de estado. Escribe `mechanic_job_bikes.status_id` directo, sin las
    puertas, la entrega, los avisos ni la memoria del cambio de estado.
  - El estado del trabajo nunca lo mueve. Lo tienen 9 filas, y 7
    contradicen a su trabajo: un trabajo entregado con sus dos bicis en
    «Comenzar», otro con su bici en «Esperando aprobación».
  - «Bicicletas por estado» de la tabla las cuenta con ese estado. Se usó por
    última vez el 2026-11-24.
- **«Cuántas bicis tiene el trabajo» se cuenta de tres formas en la base:**
  R-44.
  - La lista de activos (`workshop_active_jobs_internal_v1`), de la que sale
    «bicis en el taller» del asistente, cuenta sólo las filas.
  - La búsqueda del asistente cuenta las filas o, sin filas, la cabecera,
    igual que la app (`bikeIdsOfJob`).
  - Las conversaciones toman la mayor de las dos.

  Hoy dan lo mismo: ningún trabajo activo depende de la cabecera. La causa
  son 53 trabajos con la bici sólo en la cabecera:
  - 50 son de noviembre de 2025 a mayo de 2026, y 47 están entregados y
    pagados;
  - 3 son presupuestos del 2 y 3 de diciembre, creados por un
    administrador y anulados. `create_mechanic_job_v1`, el único comando que
    crea trabajos, no crea la fila: llega con el guardado de líneas si quien
    llama la manda.

  Esos 53 nunca llegaron a la memoria de su bici (0 intervenciones, 0
  observaciones), porque la memoria sólo recorre las filas. La lista de
  visitas de la ficha sí los muestra.
- **Columnas por bici sin uso:** `image_urls` está vacía en las 605 filas.
  `requires_approval` y `approved_by_customer` ya están en R-25, y
  `status_id` es el segundo estado de arriba.

Arreglado esa noche:
- Base, `20261209093000_archived_job_forgets_bike_memory` (aplicada con su
  `--verify`, fuera de horario):
  - Borrar un trabajo llama, antes de marcar el borrado y en la misma
    transacción, a `apply_job_bike_memory_v1` con un plan sin bicis: la misma
    regla con que un guardado reemplaza lo suyo. Se va lo derivado, vuelve la
    parte reemplazada y cada sistema se recalcula.
  - No frena el borrado. Se quedan el historial de la bici, la ficha técnica
    confirmada y lo «no aceptó».
  - Lo de los 9 trabajos ya borrados se olvidó una vez, con los pasos 2 y 5
    de esa función copiados en una función temporal.
  - Ensayado en `begin … rollback` contra producción y releído después: 48
    observaciones, 17 estados (uno se recalculó desde otro trabajo), 4
    intervenciones y una parte menos. El historial no cambió (1.469 eventos),
    y los estados y observaciones de los demás trabajos dieron la misma huella
    antes y después.
  - `mechanic_job_archive.sql` 25/25 en la forma de producción, más las tres
    suites que también borran trabajos.
- App, en la rama local `inspeccion-2026-12-09` (sin publicar: espera la
  palabra del dueño):
  - restaurar un trabajo vuelve a escribir su memoria, porque el plan es de
    la app;
  - el comentario de las bicis del trabajo trae los conteos de hoy.

  La prueba nueva pasa junto con las 36 que leen esos archivos (372). Nota
  de versión: `workshop-restored-job-rebuilds-bike-memory`.

Propuestas:
1. **Que el estado por bici deje de ser un segundo escritor.** La fila de cada
   bici mostraría el estado del trabajo, y su menú pasaría por el comando de
   estado del trabajo. Nace de las 7 filas de 9 que contradicen a su trabajo.
2. **Completar las filas por bici de los 50 trabajos viejos, y que el alta
   cree la fila de la bici de la cabecera en su misma transacción.** Así «las
   bicis del trabajo» queda en una sola regla y esos seis meses entran a la
   memoria de sus bicis. Pasa por la guardia de trabajos pagados (47 de 53):
   fuera de horario y ensayado. Es el arreglo de R-44.

### 2026-12-10 · Taller · presupuestos y cotizaciones (tarea nocturna)

Medido entre las 03:00 y las 03:40 de Chile, con 38 trabajos en modo
presupuesto, 208 conversiones a servicio y 17 aprobaciones anotadas (16
vigentes). De los 38, 9 son de prueba según la regla de la base (R-47).

Lo que calza:
- Cada presupuesto `approved` tiene su aprobación vigente, y ningún
  `pending` tiene una. Ningún presupuesto quedó en `expired`: el vencido se
  calcula al leer, en todas partes.
- «Vencido» se decide en 8 lugares (la app, «Trabajos activos», la bandeja
  de cotizaciones, el envío, el botón, el enlace del cliente, los avisos y
  `whatsapp-send`) con la misma idea: pendiente y con la fecha pasada. Sólo
  difieren en el instante exacto del vencimiento (`<` o `<=`).
- Desde el botón de WhatsApp, el taller tarda de 2 min a 2 h 25 min en
  mover el trabajo a COMENZAR (8 casos reales).

Encontrado:
- **«Este presupuesto sigue vivo» se decide en 6 lugares, y sólo los avisos
  miran si el trabajo se canceló.** Cancelar un trabajo no cierra su
  presupuesto: 20 cancelados siguen `pending` y uno `approved`.
  - El envío (`send_job_quote_v1`), el botón de WhatsApp
    (`apply_whatsapp_job_action`) y el enlace del cliente
    (`respond_to_action_request`) sólo miran el presupuesto y la fecha.
  - Así, **3 trabajos reales cancelados (17-nov, 30-nov y 2-dic) tienen en el
    WhatsApp de su cliente una tarjeta vigente hasta el 12, el 26 y el 30 de
    diciembre.** Si el cliente toca «Revisar y aprobar», recibe el resumen;
    con «Sí, apruebo», el sí queda anotado y el presupuesto aprobado en un
    trabajo cancelado.
  - Las tarjetas salieron antes de cancelar y nadie las tocó después: hoy es
    un hueco, no un daño.
  - Raíz: no hay una regla de «presupuesto vivo». Cada camino copia la suya.
    El arreglo sería una función de la base que digan los seis (cancelado,
    entregado, retiro sin servicio, aprobado, rechazado, vencido). El toque
    rechazado ya llega a la campana del taller
    (`whatsapp_job_action_refused`) y al cliente no le sale nada. Queda
    propuesto, no aplicado: cambia lo que le pasa al cliente cuando toca su
    tarjeta. Es R-54.
- **La bandeja de cotizaciones no miraba el estado del trabajo**
  (`customer_quote_inbox_v1`). Un presupuesto suelto cancelado salía
  «Ofrecida» o «Vencida», y uno convertido y después cancelado, «Aceptada».
  Hoy son 0 de sus 5 filas del taller. **Arreglado esa noche** (abajo).
- **Cuando el cliente aprueba, el ERP no avisa a nadie.** En 60 días hay
  avisos de pagos (235), trabajos nuevos (134) y toques rechazados (2), pero
  ninguno de un sí. El taller se entera leyendo el chat. PG-00750 se aprobó
  con el botón el 9-dic a las 17:43 y al cierre seguía en «Esperando
  aprobación». La cola «Revisar una vez» tampoco lo marca: busca el trabajo
  avanzado sin el sí, no el sí sin avanzar.
- **PG-00455, presupuesto suelto rechazado el 29 de julio, sigue en el
  estado «Presupuesto».** No sale en «Trabajos activos» (la regla saca lo
  rechazado), pero su estado dice que espera.
- **Columna sin uso:** `mechanic_jobs.converted_from_id` está vacía en los
  671 trabajos; la lee el modelo de la app y nadie la escribe. La
  conversión vive en `mechanic_job_mode_events` (208) y `converted_at`.
- **14 conversiones de abril a octubre no tienen `approved_at`**, y 2 de
  ellas tampoco su evento de conversión. Son entregadas y de antes de B1:
  quedan como historia, sin arreglo.

Arreglado esa noche:
- Base, `20261210063000_quote_inbox_closes_cancelled_jobs`: la bandeja
  decide «cancelado» con la regla de «Trabajos activos» (el estado viejo
  `CANCELADO`), lo muestra «Anulada» y sin vencimiento. Ensayado en
  `begin … rollback` contra producción: la bandeja dio la misma respuesta
  antes y después. La prueba `customer_quote_inbox_workshop.sql` suma un
  presupuesto cancelado y uno convertido y cancelado.
  Aplicada a las 03:39 de Chile con su `--verify` y releída; las cinco
  suites de cotizaciones pasan en la forma de producción (194 de 194).

Propuestas:
1. **Una regla de «presupuesto vivo» en la base**, usada por el envío, el
   botón, el enlace, los avisos, la bandeja y la app. Un trabajo cancelado,
   entregado o en retiro sin servicio deja de aceptar el sí por WhatsApp; el
   toque llega a la campana como los vencidos. Nace de las 3 tarjetas
   vigentes de trabajos cancelados.
2. **Avisar en la campana cuando el cliente aprueba** (botón, enlace o sí
   escrito), con el trabajo y el monto, y que la cola «Revisar una vez»
   marque el sí que lleva más de una hora sin pasar a COMENZAR. Nace de
   PG-00750 y de los 8 casos que dependieron de leer el chat.

### 2026-12-11 · Taller · garantías y ventas sueltas (tarea nocturna)

Medido de madrugada, con 9 trabajos de garantía (6 cubiertos, 2 rechazados y
uno sin decidir), una venta suelta y 79 comprobantes de entrega.

Lo que calza:
- Las 9 garantías tienen su trabajo original registrado, y las 8 decididas
  guardan la decisión con su marca en el trabajo.
- Las 6 cubiertas tienen su factura en $0, sin pagos y sin asiento. Ninguna
  llevó repuestos con costo, así que la cuenta `5115` no tiene movimientos.
- Todo trabajo entregado tiene su ventana de garantía.
- La regla de la venta suelta es la misma en la app y en la base.

Encontrado:
- **Una garantía aceptada con el trabajo ya Terminado no se podía entregar.**
  PG-00749: el 9 de diciembre a las 18:55 de Chile, alguien la pasó a
  Entregado y la base lo rechazó («tiene evidencia de pago»). Nadie pagó
  nada. El recálculo de la factura la da por pagada si su crédito alcanza el
  total, y con total $0 eso se cumple siempre. La guardia de garantías lee
  ese «pagada» como un pago. **Arreglado esa noche** (abajo). R-65.
- **El comprobante promete 2 meses por los repuestos, pero el reclamo sólo
  mira los 14 días del servicio.** `register_mechanic_job_warranty_claim`
  anota «fuera de plazo» desde el día 15 y aceptar pide justificar. Hoy 35
  entregas con repuestos están en ese caso: dentro de lo que dice el papel
  del cliente y «fuera de plazo» para el ERP.
- **«Garantías» se contaba distinto en el teléfono.** El escritorio y la base
  miran el tipo del trabajo; el teléfono miraba `is_warranty_job`, que queda
  en falso al rechazar. Hoy dan lo mismo: las 2 rechazadas están entregadas.
  **Arreglado en la app**, sin publicar.
- **`warranty_outcome = 'pending'` en 36 trabajos que no son garantía,** casi
  todos presupuestos. No cambia ninguna cifra: lo que lo lee mira antes el
  tipo del trabajo.
- **Tres garantías cubiertas y entregadas en marzo tienen su factura interna
  en borrador o enviada** (PG-00060, PG-00265, PG-00274). Son de $0 y de antes
  del registro de garantías.
- **PG-00248 se cobró y pagó en marzo con la garantía «por decidir».**
- **Vivo sin uso:**
  - la extensión de garantía (`extend_mechanic_job_service_warranty`): nadie
    la llama desde la app y hay 0 extensiones;
  - `mechanic_jobs.warranty_notes`, `sales_invoices.is_warranty`,
    `products.warranty_months` y `bikes.warranty_until`: vacías en todas las
    filas;
  - la venta suelta: una en toda la historia (julio).
- **PG-00344 espera desde abril que alguien diga si dejó bici o componente.**
  Está entregado y pagado: no detiene nada.

Arreglado esa noche:
- Base, `20261211055500_covered_warranty_invoice_is_not_paid`: el respaldo en
  $0 de una garantía cubierta ya no queda «pagado», y el de PG-00749 volvió a
  «confirmada». Su estado no se tocó: desde aquí no
  se sabe si la bici ya salió.
  Ensayado en `begin … rollback`: las demás facturas, los
  3.297 asientos y el stock dieron lo mismo. Aplicada a las 02:56 de Chile
  con su `--verify`. La prueba `mechanic_job_covered_warranty_delivery.sql`
  falla 5 de 9 sin el arreglo y pasa entera con él, junto con las dos suites
  de garantía y estados (178).
- App, en la rama local `inspeccion-2026-12-11` (sin publicar: espera la
  palabra del dueño): `isMechanicJobOpenWarranty` es la única cuenta de
  garantías abiertas. Las 189 pruebas que leen esos archivos pasan. Nota de
  versión: `workshop-open-warranty-one-count`.

Propuestas:
1. **Que el reclamo mire también los 2 meses de repuestos** y diga «servicio
   vencido, repuestos hasta tal día» en vez de «fuera de plazo». Nace de las
   35 entregas. Pide la palabra del dueño: es su política de garantía.
2. **Avisar al crear un trabajo si esa bici se entregó hace menos de 14
   días,** con un toque para registrarlo como garantía. Sin frenar nada. En
   los últimos 90 días, 6 trabajos de servicio y 3 presupuestos entraron así
   y sólo 2 se anotaron como garantía; cuántos de los otros eran reclamos no
   se sabe.

### 2026-12-12 · Taller · tareas y bandeja (tarea nocturna)

Medido entre las 02:40 y las 03:00 de Chile, con 87 tareas (20 pendientes,
66 completadas, una cancelada; todas de equipo, ninguna privada), 354
tareas viejas de línea (`mechanic_job_tasks`), 6 servicios encargados
(`smart_task_job_items`) y 13 tareas propuestas por la revisión de chats.

Lo que calza:
- «Tarea abierta» se decide igual en la app (`TaskModel.isDone`), el
  asistente y la base (`smart_task_active_overlaps`,
  `transfer_open_employee_tasks_v1`): lo que no está completado ni cancelado.
  Con la restricción de estados, «no completada ni cancelada» y «pendiente,
  en curso o bloqueada» son lo mismo.
- «Vencida» es la misma idea en la app y el asistente: su día ya pasó; el día
  del plazo todavía no. Hoy dan la misma cifra: 14 vencidas.

Encontrado:
- **El asistente mostraba tareas privadas ajenas.** Una tarea privada la ven
  sólo quien la creó y su asignado (la política de `smart_tasks` y
  `smart_task_can_view_v1`). Las cuatro lecturas de tareas del asistente son
  `security definer` y se saltaban esa regla: el resumen, la lista de
  atención, la consulta filtrada y la búsqueda las contaban y devolvían por
  título. Hoy no hay ninguna privada, así que no se filtró nada. **Arreglado
  esa noche** (abajo).
- **Las tareas no se cierran cuando su trabajo termina.** De las 10 tareas
  abiertas con trabajo, 5 son de trabajos ya entregados y 3 de terminados.
  De las 10 tareas que dejó la revisión de chats desde el 3 de diciembre, 8
  siguen pendientes, y en 7 de esas el taller ya contestó el chat (de 2 min a
  21 h después de crearse). Nada las marca: la bandeja «Equipo» las junta.
- **Las tareas casi no se usan desde agosto.** Desde el 27 de agosto las
  personas crearon 6 tareas; la revisión de chats, 10. 17 de las 20
  pendientes no tienen a nadie asignado, y 9 son de junio a agosto, con el
  plazo vencido y sin un solo movimiento.
- **El plazo se guarda de tres maneras:** 69 a las 00:00 UTC (la app de antes
  de agosto), 5 a las 21:00 UTC (la revisión de chats, «18:00 de Chile») y
  una a las 14:00. El asistente lee las de 00:00 como del día anterior; la
  app, por sus campos, como del día correcto. Hoy no cambia ninguna cifra:
  las 8 abiertas así vencieron hace meses. La app de hoy manda la medianoche
  local en UTC y lee bien; el comentario de `TaskModel.dueDay` que dice «se
  guarda como las 00:00 UTC» quedó viejo.
- **Vivo sin uso:**
  - la lista de tareas por línea del trabajo (`mechanic_job_tasks`, la
    pestaña `TasksTabView` montada en la tabla, el detalle y el calendario, y
    su servicio `SmartTaskService` de `bikeshop`): 354 filas, todas
    automáticas de antes del 29 de septiembre, ninguna marcada hecha nunca y
    ninguna creada por una persona; R-74;
  - `assistant_search_tasks_v1`: nadie la llama (el asistente usa
    `assistant_query_tasks_v2`), pero sigue abierta a los usuarios;
  - `mechanic_job_task_preferences`: 0 filas.
- **Dos copias de la bandeja:** `quick_task_panel.dart` y
  `pegas_tasks_widget.dart` deciden cada una «Mi bandeja», «Equipo»,
  «Personales» y «Vencidas» con su propio código. Hoy dan lo mismo.
- **La regla de tarea privada vive en tres textos:** la política de la tabla,
  `smart_task_can_view_v1` y, desde esta noche, la función interna del
  asistente. Juntarlas toca la política de una tabla viva.
- La consulta filtrada del asistente no sabe pedir tareas bloqueadas (su
  lista de estados no trae `blocked`). Hoy hay 0.
- 63 de las 66 completadas no tienen fecha de término: son de antes del
  núcleo de agosto, sin eventos. Quedan como historia.

Arreglado esa noche:
- Base, `20261212054612_assistant_respects_private_tasks`: la regla de
  visibilidad queda en `smart_task_visible_to_internal_v1` y la usan las
  cuatro lecturas. Ensayado en `begin … rollback` contra producción: las 87
  tareas siguen visibles para todos y ninguna cifra cambia. Aplicada a las
  02:47 de Chile con su `--verify`. La prueba
  `ai_assistant_filtered_operational_reads.sql` suma una nota privada ajena y
  una propia: falla 3 de 31 sin el arreglo y pasa entera con él, junto con
  las suites de lecturas y del resumen del asistente (147 en la forma de
  producción).

Propuestas:
1. **Marcar en la bandeja la tarea cuyo trabajo ya se entregó o cuyo chat ya
   se contestó**, con «Hecha» a un toque, sin cerrarla sola. Nace de las 8
   tareas abiertas de trabajos entregados o terminados y de los 7 chats ya
   contestados.
2. **Sacar la pestaña de tareas por línea** (`TasksTabView` y su tabla
   heredada), que nadie ha usado nunca. Las tareas de un trabajo ya son las
   de la bandeja con el trabajo enlazado. Es un cambio visible: va con lienzo
   y con la palabra del dueño.

### 2026-12-14 · Taller · avisos al cliente y comprobantes (tarea nocturna)

Medido entre las 02:40 y las 03:03 de Chile, con 514 avisos desde el 5 de
noviembre (218 enviados por WhatsApp, 24 por correo, el resto omitidos con su
motivo) y 81 comprobantes de entrega.

Lo que calza:
- Los 73 trabajos entregados desde el 6 de noviembre tienen su aviso de
  entrega, y los 78 entregados desde el 5 (sin contar ventas) tienen su
  comprobante. Ningún comprobante es de un trabajo cancelado y todas las
  garantías vencen a los días que dicen.
- De los 87 trabajos creados desde el 6 de noviembre, 81 tienen su aviso de
  recibida; los 6 sin aviso son 4 cancelados en el acto y 2 presupuestos sin
  bici ni componente (`intake_kind` sin decir), como manda la regla.
- Los 29 avisos omitidos por «sin celular» son de 12 clientes con el
  teléfono vacío en su ficha: ninguno tenía un número que la regla no viera.
- PG-00505 tiene el comprobante con la primera entrega (11-nov) y el trabajo
  con la segunda (12-nov): se reabrió, y el comprobante conserva el suyo a
  propósito.

Encontrado:
- **«Enviado» quería decir «entró a la cola», no «llegó».** Un aviso por
  WhatsApp queda enviado al entrar a la cola de salida. Si después Meta lo
  rechaza o el envío muere antes de salir, el mensaje queda fallido y el
  aviso sigue enviado para siempre. 6 de los 218 nunca llegaron: 5 con
  «Message undeliverable» (131026, el número no tiene WhatsApp; del 6 al 13
  de noviembre) y la entrega de PG-00708 (27-nov), que murió porque su
  comprobante no estaba. Taller › Avisos y garantía los contaba como
  enviados. Otros 7 siguen sin confirmación de Meta. **Arreglado esa noche**
  en la cuenta de la pantalla (abajo). La raíz va a R-87.
- **Los correos de los avisos no saben si llegaron.** De los 24 enviados,
  ninguno tiene un evento de Resend: el receptor
  (`record_transactional_email_provider_event`) sólo reconoce los correos de
  pedidos (`transactional_email_outbox`), que sí tienen sus 19 entregas
  registradas. Un rebote de un aviso del taller no queda en ninguna parte.
  R-87.
- **Nada marca un número sin WhatsApp.** Los 5 rechazos 131026 son de
  números que siguen en sus fichas igual; el próximo aviso a ese cliente
  volverá a salir y a fallar, y nadie en el mesón se entera para pedirle
  otro número.
- La lista «Recientes» de la misma pantalla lee el estado del aviso directo
  de la tabla, así que ahí PG-00708 sigue apareciendo como enviado. Es app;
  va con R-87.

Arreglado esa noche:
- Base, `20261214060000_workshop_notice_overview_counts_undelivered`: la
  cuenta de Taller › Avisos y garantía pasa a «fallido» (motivo
  `not_delivered`) el aviso cuyo mensaje Meta dio por fallido. El estado del
  aviso no se toca: 23 funciones leen `state = 'sent'` como «el taller lo
  mandó» (métricas, chat, recordatorios, presupuesto en dos toques), y para
  ellas sigue siendo cierto. Nada se reenvía ni cambia lo que recibe el
  cliente. La prueba `workshop_notice_overview_counts_undelivered.sql` falla 2
  de 4 sin el arreglo y pasa entera con él, junto con las suites de avisos
  (77 y 42) en la forma de producción. Ensayada en `begin … rollback`: en la
  ventana de 30 días sólo la entrega de PG-00708 pasa a fallida. Aplicada a
  las 03:03 de Chile con su `--verify`.

Propuestas:
1. **Avisar en el trabajo y en la ficha cuando Meta rechaza un aviso**
   («WhatsApp no llegó · número sin WhatsApp»), con un toque para corregir el
   teléfono, y mandar ese mismo aviso por correo si hay. Nace de los 5
   rechazos 131026 y de la entrega de PG-00708. Mandar por otro canal es algo
   que recibe el cliente: pide la palabra del dueño.
2. **Que el receptor de Resend registre también los correos de los avisos**
   del taller, para que un rebote se vea igual que en WhatsApp. Nace de los 24
   correos sin un solo evento. No cambia lo que recibe el cliente.

### 2026-12-15 · Asistente IA contra las pantallas (tarea nocturna)

Medido entre las 02:40 y las 03:30 de Chile. Se llamaron las lecturas que el
asistente usa, con una cuenta del taller, y se compararon con la pantalla, los
reportes y la base.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sólo queda la rodillera Leatt 3DF XXL (dos
  colores, 9,8 %), que ya se había decidido dejar así el 2026-12-14.
- Un terminado sin factura: PG-00756, «sin puerta», porque se terminó el 12 de
  diciembre, tres días antes de que la puerta existiera.

Lo que calza:
- Taller: el resumen del asistente y «Trabajos activos» salen de la misma
  función (15).
- Tareas abiertas y vencidas: la misma regla de la bandeja (24 y 16).
- Stock bajo: 109 en los dos lados. Los agotados difieren en 3: el asistente
  cuenta los juegos incompletos y la pantalla, sólo las piezas.
- Por cobrar: el mismo conjunto que las tarjetas de Ventas › Facturas (14
  facturas).

Encontrado:
- **«Qué hay que reponer» sumaba dos veces la misma pieza.** La demanda de 90
  días juntaba las facturas y las líneas de los trabajos, pero la línea de un
  trabajo facturado es la misma línea de su factura. Además contaba
  presupuestos anulados (7, con 56 unidades), borrados o sin facturar, y
  borradores. Daba 1.180 unidades contra 779 facturadas.
  El producto más urgente salía con 49 vendidas y «pide 17»; son 18 y 6. La
  misma suma estaba copiada en el buscador de inventario («qué tengo que nunca
  se vende»). Las líneas de trabajo se leían además sin filtrar el taller: no
  se filtró nada, porque el producto sí se filtraba. **Arreglado esa noche.**
- **Lo cobrado con tarjeta y no depositado salía como plata disponible.** El
  «saldo de fondos líquidos» sumaba la cuenta puente de la máquina de
  tarjetas, que era el 60 % de la cifra. **Arreglado esa noche:** va aparte.
  La causa de que pese tanto es otra: el último depósito de Transbank
  registrado es de septiembre, y desde entonces los cobros con tarjeta entran
  y nunca salen. Es del área 13: R-98.
- **«Cuánto debo a proveedores» contaba borradores y anuladas.** Todo el saldo
  que daba era de 4 borradores y una anulada: las facturas vigentes no deben
  nada. El total comprado del año salía 5,6 % más alto. **Arreglado.**
- **«Cuánto vendimos», sin decir estado, sumaba las facturas anuladas:** 36 en
  el año, 3 % de más. Los reportes de ventas las sacan, y la descripción de la
  herramienta también decía que sólo contaba las válidas. Lo cobrado siempre
  estuvo bien. **Arreglado.**
- **Al preguntar por mañana, lo que vence hoy salía «vencido».** La lista de
  atención comparaba con el día pedido y no con hoy. **Arreglado.**
- **«Carga actual» de Inicio cuenta 20 «trabajos abiertos» y la tabla 15.** Es
  otra regla de «activo» más, dentro de `get_strategic_dashboard_metrics`: cuenta 9 que
  la tabla no muestra (de prueba, vencidos o rechazados) y le faltan 4
  terminados que siguen en el local. Va con el área 9, la siguiente, y con
  R-24.
- **PG-00006 está «pagada» sin ningún pago** y suma a «por cobrar» en el
  asistente y en Facturas. Ya lo marca `just db-accounting`; va con el área 10.
- **18 funciones del asistente sin quien las llame:** R-97.

Arreglado esa noche:
- Base, `20261215080000_assistant_figures_match_the_screens`:
  `product_units_sold_internal_v1` es la única definición de demanda del
  asistente, y las otras lecturas quedan como arriba. La caja es una función
  nueva (`…_receivables_v3`), porque el gateway exige los campos exactos.
- Gateway `ai-agent-gateway`: usa la v3 y le dice al modelo que no sume lo no
  depositado como plata disponible.

Propuestas:
1. **Que «qué hay que reponer» mire lo apartado.** Las líneas de presupuestos
   aprobados y sin facturar ya no cuentan como vendidas, y está bien, pero son
   la mejor señal de lo que se va a necesitar esta semana. Irían en su propia
   cifra («comprometido»), no mezcladas. Nace de los presupuestos que se
   colaban en la demanda.
2. **Que el asistente diga desde cuándo no se registra un depósito de la
   máquina** cuando se le pregunta por la plata. Nace de los casi tres meses
   sin uno.

### 2026-12-17 · Inicio contra los datos (tarea nocturna)

Medido desde las 02:41 de Chile. Se llamaron las lecturas de los cuatro
paneles de Inicio con una cuenta del taller y se compararon con el libro, la
tabla de trabajos y «Métricas», con 90 días, noviembre y diciembre.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sigue sólo la rodillera Leatt 3DF XXL (dos
  colores, 9,8 %), que se dejó así el 2026-12-14.
- Dos terminados sin factura, PG-00753 y PG-00754, «sin el sí»: los muestra
  «Revisar» y no se tocan de noche.

Lo que calza:
- Caja: las barras y su detalle suman lo mismo en los 12 meses, en ingresos y
  en gastos. Los gastos devengados también.
- Las dos columnas de stock son iguales en los 1.748 productos activos.

Encontrado:
- **«Carga actual» contaba 18 trabajos y la tabla 15.** Otra regla de «activo»:
  sumaba 9 que la tabla no muestra (de prueba, vencidos o rechazados) y le
  faltaban 6 terminados sin retirar. Con «Mes anterior» medía la antigüedad al
  fin de ese mes, y el panel dice «a esta hora». **Arreglado.**
- **«Entregas por semana» mostraba semanas en cero.** Dibuja ocho semanas y las
  recortaba al período: con «Este mes», cinco de las ocho salían vacías, y
  habían tenido entre 12 y 18 entregas. La semana partía además el domingo a
  las 21:00, porque se cortaba en UTC. **Arreglado.**
- **El detalle de las ventas devengadas sumaba con IVA.** Su título dice «neto
  sin IVA» y la barra que lo abre va sin IVA: no cuadraban en ninguno de los 12
  meses (11 % de más en septiembre y noviembre). Tampoco traía las notas de
  crédito ni los ajustes de bodega, que sí están en la barra. **Arreglado:** los
  dos leen las cuentas de ingreso del libro y la diferencia es cero en los 12.
- **Los borradores contaban como venta:** 2 facturas en 90 días, 3 % de más en
  productos y en servicios. **Arreglado.**
- **Tres entregas de prueba** contaban como del taller (168 contra las 165 de
  Métricas). **Arreglado.**
- **«Negocio abierto» contaba los feriados:** 609 h contra 578,5. Era lo que
  quedaba de R-48 en Inicio. **Arreglado.**
- **Seis lecturas contables no pedían autoridad contable en la base:** el
  detalle de gastos (trae los anticipos con el nombre del trabajador), el
  balance, el balance de comprobación, el desglose de gastos, la ecuación
  contable y el resultado neto. La pantalla sí la pide. Hoy no se filtró nada:
  las tres cuentas activas son administradoras. Se abría con la primera cuenta
  sin contabilidad. **Arreglado.**
- **«Ciclo del trabajo» sigue con la regla vieja** que la auditoría del
  2026-12-09 dio por mala. Dice 98 % de presupuestos aprobados; Métricas, 20 de
  24 decididos (83 %), porque la marca la pone también el cierre. «Espera a
  taller» y «Ejecución» salen de un inicio que en 88 de 128 terminados se
  inventó al terminar, y cuentan noches y domingos. No se cambió: son otras
  definiciones, y `metricas-de-operacion-del-taller.md` manda avisarle antes al
  dueño.
- **Los gastos de Inicio van sin sueldos desde el 14 de septiembre:** 13
  nóminas semanales seguidas en borrador. El gráfico muestra octubre y
  noviembre con mucho menos gasto del real, y nada en Inicio lo dice (el
  asistente sí, desde el 2026-12-16). Confirmarlas es del dueño.
- **Junio aplasta el gráfico del año:** gastó cinco veces un mes normal en el
  libro, por las conversiones de mercadería a consumibles del 19 de junio. Es
  correcto como asiento; no es plata que salió ese mes.
- **«Entregas a tiempo» tiene 4 muestras de 165 entregas:** casi ningún trabajo
  lleva plazo.
- **«Mecánicos» es quien tiene ese cargo escrito:** 2 de las 6 fichas activas.
  Las horas y el costo del panel 3 dependen de ese texto.
- **Vivo sin uso:** `accounting_dashboard_section.dart.backup`,
  `getExpenseBreakdown` y la tarjeta «Workspace Demo» de Inicio («Test
  TradingView-style tabs»), que es una prueba de desarrollo. El `.backup` y la
  tarjeta se fueron con el Inicio nuevo del 2026-12-18.

Arreglado esa noche (base; la app no cambia):
- `20261217210000_home_figures_match_their_source`: las cifras de arriba, con
  las mismas etiquetas. La carga sale de `workshop_active_jobs_internal_v1`.
- `20261217211000_accounting_reads_ask_for_authority`: las seis piden
  `can_manage_tenant_payroll`, como las lecturas de ingresos, y se cerraron
  tres versiones viejas sin uso.

Esa misma madrugada el dueño pidió arreglarlo de raíz: una sola regla de venta,
entrega y ciclo, con una guardia que impide otra copia (R-111, cerrado). La
propuesta 1 quedó hecha.

Propuestas:
1. **Que «Ciclo del trabajo» lea los hitos de Métricas:** horas de taller
   abierto, sin inicios inventados, y la aprobación sólo de presupuestos
   enviados. Nace del 98 % contra 83 %. Cambia lo que el dueño ve en su Inicio.
2. **Sacar «Imputadas a trabajos» del panel de capacidad,** con los dos avisos
   que la explican: en 90 días ningún trabajo tiene horas anotadas (0 de 165).

### 2026-12-18 · Ventas y facturas (tarea nocturna)

Medido desde las 02:41 de Chile, con 1.222 facturas de venta (1.130 pagadas, 42
anuladas, 29 borradores, 16 confirmadas y 5 enviadas), 1.214 pagos vivos y 8
notas de crédito.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sigue sólo la rodillera Leatt 3DF XXL (dos
  colores, 9,8 %), que se dejó así el 2026-12-14.
- Ningún terminado sin factura.

Lo que calza:
- `just db-accounting` no trae ningún descuadre.
- Lo abonado de cada factura es la suma de sus pagos en las 1.222, y ninguna
  tiene pagos sobre su total (FV-00326 y FV-00391, de la noche del 2026-12-07,
  ya no están en ese caso).
- Cada pago vivo tiene su medio de pago y su asiento.
- Ninguna anulada conserva pagos ni stock descontado.
- Neto más IVA da el total en las 1.151 facturas asentadas, y lo acreditado de
  cada una es la suma de sus notas de crédito.
- El estado se guarda con un solo nombre desde `a00_sales_invoices_status_one_name`:
  de R-26 ya no quedan `cancelado` ni `enviado` en la tabla.

Encontrado:
- **La regla única de venta contaba las facturas «enviadas», que no están en el
  libro.** `sales_invoice_state_internal` (R-111, del día anterior) daba por
  venta todo lo que no fuera borrador ni anulada. El disparador que asienta
  dice otra cosa: «enviada» está en su lista `v_non_posted`, junto al borrador,
  y no tiene asiento ni descuenta stock. Hay cinco, tres con monto (febrero,
  abril y junio), sin un pago y sin tocarse desde el 3 de julio. Las sumaban
  como venta de su mes y como deuda el asistente, el resultado del mes, la
  demanda de productos y lo por cobrar: 16 facturas «por cobrar» contra 13 en
  la cuenta 1130. **Arreglado esa noche:** la regla lee la misma lista que el
  disparador, y lo por cobrar queda igual al saldo de la 1130, salvo el saldo
  a favor de ocho pedidos web de prueba.
- **«Comprados juntos» de la tienda tenía su propia lista de estados**
  (`catalog_related_signals_refresh_v1`): contaba las enviadas y no conocía
  «vencida» ni la anulación por `voided_at`. El guardia de
  `deploy_invariants.sql` no la vio, porque su lista no nombra borrador ni
  anulada. Era la única lectura que quedaba fuera; las otras 32 funciones que
  comparan estados son comandos que confirman, cobran o anulan. **Arreglado.**
- **La app decide «se debe» en dos lugares, y los dos contaban las enviadas:**
  las tarjetas «Por cobrar», «Vencidos hoy» y «Vencidas» de Ventas › Facturas y
  la deuda de cada cliente (`invoiceIsOwed`). **Arreglado en la app,** sin
  publicar. Hasta que salga, Facturas muestra 16 y el asistente 13.
- **Ocho facturas confirmadas llevan entre 3 y 12 meses vencidas sin un solo
  pago:** FV-00167, FV-00193, FV-00376, FV-00375, FV-00575, FV-00669, FV-00739
  y FV-01003. Son casi todo lo vencido de la cuenta por cobrar. Nadie las
  cobró ni las anuló; desde aquí no se sabe si el cliente pagó y no se
  registró.
- **Tres números de factura repetidos,** del 8 y 9 de abril: FV-00356, FV-00376
  y FV-00459 los usa cada uno una factura antigua y la de un trabajo creado
  esos días. Hoy lo impide un disparador
  (`guard_sales_invoice_number_uniqueness`), no un índice único.
- **Una devolución o un reembolso aceptan una factura enviada**
  (`create_sales_return`, `authorize_online_order_refund_execution`), que
  nunca movió stock. No ha pasado: hay 0 devoluciones y 0 reembolsos.
- **15 borradores de noviembre de 2025 a marzo de 2026 sin trabajo ni origen,**
  5 de ellos del tipo viejo `pega`. No cuentan en ninguna cifra.
- **Cuatro facturas en $0 confirmadas o pagadas sin asiento** (FV-00441,
  FV-01072, FV-01263 y FV-01311): correcto, un asiento en cero no existe.
- **Vivo sin uso:**
  - `lib/shared/models/invoice.dart`, una segunda clase `Invoice` que nadie
    importa, y `invoice_list_page.dart.backup`;
  - las tablas `sales_orders` y `payments`, con 0 filas;
  - devoluciones y reembolsos a clientes: 0 en toda la historia;
  - el estado «vencida»: nadie lo escribe (0 filas); lo vencido se calcula con
    la fecha;
  - el punto de venta (`source = pos`): su última venta es del 25 de agosto;
    desde entonces todo entra por la venta rápida.
- **La tabla de facturas tiene 34 disparadores,** nueve sólo para el rastro de
  inventario. Va con R-26.
- **El arreglo de la app del 2026-12-11 nunca salió** (`inspeccion-2026-12-11`,
  «Garantías» en el teléfono). Va en la rama de esta noche, con su huella al
  día.

Arreglado esa noche:
- Base, `20261218040000_a_sent_invoice_is_not_a_sale`: una enviada es «sin
  asentar», como el borrador. Ensayado en `begin … rollback`: cambian sólo las
  cinco enviadas; la regla y el libro coinciden factura por factura (toda
  venta con monto tiene su asiento vivo y ninguna otra lo tiene).
- Base, `20261218041000_bought_together_uses_the_sale_rule`: «comprados
  juntos» llama a la regla. Ensayado con su recálculo: los mismos 203 pares y
  478 productos.
- Las dos se aplicaron a las 02:58 de Chile con su `--verify` y se releyeron:
  13 facturas por cobrar, ninguna enviada cuenta y `just db-accounting` sigue
  sin filas. Las pruebas `strategic_dashboard_metrics.sql`,
  `job_invoice_at_finish.sql` e `invoice_status_one_name.sql` pasan en la forma
  de producción (99 de 99). **Corrección del mismo día, 17:10:** otras cuatro
  pruebas armaban una enviada como venta o como deuda y quedaron rojas
  (`bank_reconciliation_candidates_v2`, `month_review`, `business_cuts` y
  `ai_assistant_figures_match_the_screens`). Sus fixtures pasaron a
  `'confirmed'` y las cuatro pasan.
- App, en la rama local `inspeccion-2026-12-18` (sin publicar):
  `invoiceIsOwed` vive en `sales_models.dart` y es la única regla de «se debe»;
  las tarjetas de Facturas la usan. Pasan las 162 pruebas que leen esos
  archivos. Nota de versión: `sales-owed-is-what-is-posted`.

Propuestas:
1. **Decidir las ocho confirmadas vencidas y las tres enviadas con monto:** se
   cobran o se descartan con «Correcciones › Descartar factura». Nace de que
   son casi toda la cuenta por cobrar vencida. Es del dueño: descartar una
   confirmada devuelve su stock y reversa su venta.
2. **Sacar «Enviar» de la factura de venta.** Se usó cinco veces en un año, la
   última en junio, y es el estado que deja un documento a medio camino entre
   presupuesto y venta. Lo que se le manda al cliente antes de vender ya es la
   cotización. Cambia un botón que se ve: va con lienzo.

### 2026-12-19 · Compras y proveedores (tarea nocturna)

Medido desde las 02:41 de Chile: 99 compras (72 recibidas, 22 pagadas, 4
borradores y 1 anulada), 92 proveedores, 16 pedidos a proveedor abiertos y 344
gastos.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sigue sólo la rodillera Leatt 3DF XXL (dos
  colores, 9,8 %), que se dejó así el 2026-12-14.
- Ningún terminado sin factura.
- La suite de la base: 502 archivos en verde y 2 rojos, los dos conocidos
  (`google_oauth_tenant_scope` y `restore_backup_legacy_columns`). Después de
  la migración de la noche, las afectadas se corrieron otra vez y pasan.

Lo que calza:
- Las 22 compras «pagadas» sin fecha de recepción tienen su recepción
  registrada y su stock (817 de 818 unidades). Es el diseño: lo financiero y lo
  físico se leen por separado.
- El saldo de la 2101 se explica entero: una nota de crédito de octubre que
  quedó como saldo a favor y un peso de redondeo de febrero.
- De 1.096 movimientos de salida decididos del banco, sólo 3 siguen
  pendientes; toda transferencia a un proveedor desde julio está conciliada o
  decidida.
- Los pedidos a proveedor pasan a «recibido» solos.

Encontrado:
- **La compra «enviada» se contaba como deuda y como comprada.**
  `handle_purchase_invoice_change` asienta sólo `confirmed`, `received` y
  `paid`; lo por pagar (`bills_ahead_internal`), lo comprado
  (`business_cut_internal`) y el saldo del asistente daban por deuda todo lo que
  no fuera borrador ni anulada. No había ninguna enviada esa noche, pero el
  envío automático de pedidos deja ese estado. **Arreglado:** las tres leen
  `purchase_invoice_is_posted_internal`.
- **86 de 126 gastos con proveedor salían «revisar»** en la ficha de 19
  proveedores, todos bien pagados y asentados: la vista sólo aceptaba como pago
  las filas de `expense_payments`, que el gasto pagado al registrarlo no tiene.
  **Arreglado:** su asiento contra la cuenta de pago vale como pago. Quedan 0.
- **Facturas de compra contaba como «Vencidas» borradores y una anulada,** con
  lo que se debe en cero. **Arreglado en la app,** rama `inspeccion-2026-12-19`,
  sin publicar.
- **Un pedido pagado el 30-09 y entregado el 01-10 sigue sin su compra** (Andes
  834718): su stock y su IVA no están. Ya estaba anotado como «pendiente» en
  Cuentas; el dato nuevo es la entrega firmada por el taller.
- **El saldo a favor con un proveedor no se ve en ninguna pantalla:**
  `supplier_credit_balance` se guarda y nadie lo muestra. Hay uno abierto desde
  el 27-10 y ese proveedor se pagó completo dos veces después.
- **Vivo sin uso:** `settle_prepaid_inventory_on_order` (nadie la llama, y lee
  las cuentas 1150 y 1155 sin `tenant_id`), `received_tax_documents`,
  `purchase_orders` y `purchase_order_items`, las tres con 0 filas.

Arreglado esa noche:
- Base, `20261219030000_a_sent_purchase_is_not_a_debt`: ensayado en
  `begin … rollback` (un borrador pasado a enviada contaba como deuda antes y
  no después; 86 gastos «revisar» → 0), aplicado a las 02:48 con su `--verify`.
  Prueba: `supabase/tests/a_sent_purchase_is_not_a_debt.sql`.
- App, rama local `inspeccion-2026-12-19`, que incluye la de la noche anterior:
  `purchaseInvoiceIsOwed` en `purchase_invoice.dart`, con su prueba. Pasan las
  190 pruebas que leen esos archivos. Nota de versión:
  `purchases-overdue-is-what-is-owed`.

Propuestas:
1. **Mostrar el saldo a favor en el proveedor y al pagarle.** Nace del abierto
   desde octubre. Cambia algo que se ve: va con lienzo.
2. **Que Abastecimiento marque el pedido entregado que lleva más de una semana
   sin compra.** Nace del de Andes: la entrega estaba en el correo desde el
   01-10 y la compra nunca se registró.

### 2026-12-21 · Inventario y catálogo (tarea nocturna)

Medido desde las 02:41 de Chile: 1.889 fichas (1.815 activas, 74 archivadas, 19
unidas a otra), 458 con stock, 3.473 movimientos de stock, 1.281 ajustes y 151
categorías.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sigue sólo la rodillera Leatt 3DF XXL (dos
  colores, 9,8 %), que se dejó así el 2026-12-14.
- Ningún terminado sin factura.
- La suite de la base: 556 archivos en los tres relojes (19.800 aserciones),
  0 rojos y la candidata aislada de siempre (`google_oauth_tenant_scope`). El
  contenedor local estaba apagado desde el reinicio del Mac del 12-20; la
  corrida lo enciende sola con `scripts/db/ensure_local.sh` primero.

Lo que calza:
- Las dos columnas de stock son iguales en las 1.889 fichas, ninguna archivada
  tiene stock, ningún servicio ni insumo lo tiene y ninguna con stock está sin
  costo.
- `just db-accounting` no trae ningún descuadre: la bodega y la cuenta de
  inventario siguen juntas.
- Cada movimiento con foto (1.005, todos los de octubre en adelante) cuadra su
  antes y su después con la cantidad. Las cuatro fichas cuyo último movimiento
  no calza con la ficha son una factura corregida: su reversa y su venta nueva
  llevan la misma hora.
- «Stock bajo» y «agotado» dan lo mismo en la lista de Inventario y en el
  asistente: 98 y 1.130. Las reglas difieren en el mínimo que suponen cuando
  falta (1 la lista, 0 el asistente), pero ninguna ficha lo tiene vacío.
- Marcas, categorías y proveedores: ninguna ficha apunta a uno que no exista,
  y ningún nombre de marca está repetido entre el directorio común y el propio.
- Ningún código ni código de barras repetido entre fichas activas.

Encontrado:
- **«Lo que no se ha vendido en un año» se decidía en dos lugares.** El
  resultado del negocio mira la última venta. La memoria del negocio daba por
  vendido cualquier movimiento con cantidad negativa: la devolución de una
  compra (83 fichas en el año), el ajuste del 12-12 contra el libro (26), el
  traspaso al unir fichas o armar un juego (16). Daban 256 y 249 fichas; las 7
  de diferencia eran el 5,4 % de la plata parada. **Arreglado esa noche:**
  `idle_stock_internal`, y las dos la leen.
- **Las listas de Facturas y de Clientes volvieron a contar las «enviadas» como
  deuda.** El 2026-12-20 pasaron a leerse del servidor
  (`sales_invoice_page_v1`, `customer_directory_page_v1`) con la lista de
  estados que traía la app. El arreglo de la noche del 12-18 estaba en una rama
  sin publicar, así que se copió la regla vieja: 16 facturas por cobrar y 12
  clientes con deuda, contra 12 y 9 en el libro; el 41 % del monto mostrado no
  era deuda. La guardia de `deploy_invariants.sql` no lo vio, porque esa lista
  no nombra borrador ni anulada. **Arreglado esa noche,** con una guardia nueva
  que rechaza una lectura que junte «enviada» con lo asentado.
- **«Stock bajo» de la edición masiva traía todo lo agotado.** La ficha
  (`Product.isLowStock`) no pedía que quedara algo: unas 1.228 fichas donde la lista
  cuenta 98. **Arreglado en la app,** sin publicar.
- **El punto de venta decide «bajo» con un 5 fijo** (`product_tile.dart`), sin
  mirar el mínimo de la ficha. Su última venta es de agosto.
- **34 fichas activas siguen bajo cero** (R-88). «Contar» está desde el 12-17:
  desde entonces hubo 31 ajustes y un solo conteo guardado.
- **18 fichas con stock se venden bajo su costo con IVA.** La revisión de cada
  noche mira sólo lo que se vende a pedido.
- **El mínimo está en cero en 1.511 de 1.794 fichas:** «stock bajo» sólo puede
  avisar de 283. Y «agotado» son 1.130, el 72 % de lo que lleva stock: la cifra
  no distingue lo que se acabó de lo que nunca se tuvo.
- **El código de un producto es único entre todos los talleres**
  (`products_sku_key`, sin `tenant_id`). Va a `AGENT_ROOT_FIX_PLAN.md`, R-157.
- **15 fichas llevan la marca escrita y sin enlazar** (9 marcas). El filtro por
  marca las encuentra por el nombre.
- **Vivo sin uso:**
  - nueve versiones del buscador de inventario del asistente (`_v1` a `_v9`;
    corre la `_v10`) y `assistant_find_inventory_risks_v1` y `_v2`, abiertas a
    cualquier sesión. Van con R-97;
  - `InventoryListPage`, una pantalla que nadie abría, con su propia cuenta de
    bajo y agotado, y `getInventoryAnalytics`, sin llamador;
  - cuatro scripts de Python y dos respaldos (`.bak`, `.backup`) dentro de
    `lib/`;
  - las tablas `inventory_adjustments` y `warehouses`, con 0 filas;
  - columnas de la ficha que nadie llena: ubicación en bodega, cantidad de
    reposición, serie, lote, vencimiento, aduana, material y etiquetas, en 0
    fichas; el peso, en 3. `lifecycle_status` dice «active» en 73 de las 74
    archivadas y `category` dice «other» en las 1.815.

Arreglado esa noche:
- Base, `20261221030000_one_rule_for_idle_stock`: ensayado en
  `begin … rollback` (el resultado del negocio no cambia en nada; de los nueve
  datos de la memoria cambia sólo «parado»). Prueba:
  `supabase/tests/one_rule_for_idle_stock.sql`.
- Base, `20261221031000_lists_owe_what_is_posted`: ensayado con la sesión de
  la app (16 → 12 facturas, 12 → 9 clientes, 11 → 8 vencidas; lo mismo que el
  libro). Sus dos pruebas quedaron al día.
- Las dos se aplicaron a las 03:02 de Chile con su `--verify` y se releyeron:
  256 fichas paradas en la regla y en el resultado, 12 facturas y 9 clientes
  en las dos listas, y `just db-accounting` sin filas.
- App, rama local `inspeccion-2026-12-21`, hecha sobre el `main` de hoy:
  `Product.isLowStock` con la regla de la base, y fuera la pantalla y los
  scripts muertos. Lleva también «Garantías» (12-11) y «Vencidas» de Compras
  (12-19), que seguían sin salir. El arreglo de Facturas del 12-18 ya no hace
  falta: la lista se lee del servidor. Pasan las 806 pruebas de los 77 archivos
  que leen lo cambiado. Nota de versión:
  `inventory-low-stock-is-not-out-of-stock`. **En `main` desde el 2026-12-22**, sin
  la rama: sale en la próxima versión.

Propuestas:
1. **Que «agotado» cuente sólo lo que alguna vez se tuvo o se vendió,** y lo
   demás quede como «a pedido» o «sin stock nunca». Nace de las 1.130. Cambia
   una cifra que se ve: va con lienzo.
2. **Que la revisión de precios de cada noche mire también lo que hay en el
   estante.** Nace de las 18 fichas con stock bajo su costo con IVA.

### 2026-12-22 · Contabilidad: libro, IVA y conciliación (tarea nocturna)

Medido desde las 02:42 de Chile: 4.125 asientos, 59 cuentas activas (13 sin un
movimiento), 1.096 filas de cartola, 346 gastos y 12 meses cerrados.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sigue sólo la rodillera Leatt 3DF XXL (dos
  colores, 9,8 %), que se dejó así el 2026-12-14.
- Ningún terminado sin factura.
- La suite de la base: 570 archivos en tres relojes, con un rojo
  (`claude_models_in_one_place`). Era la prueba: comparaba fechas fijas del 22 y
  23 de diciembre contra el reloj, y dejó de pasar esa misma noche. **Corregida.**

Lo que calza:
- `just db-accounting` sin filas; ningún asiento sin líneas, con número repetido
  ni con fecha futura; cada línea lleva el código de su cuenta.
- Los 12 asientos revertidos y sus 12 reversos siguen contabilizados los dos:
  los saldos se anulan solos.
- Toda fila de la cartola tiene su decisión o su documento; quedan 2 apartadas
  para después, y ninguna apunta a un pago borrado.
- El IVA de un mes da lo mismo mirando 3, 6 o 12 meses atrás, que es lo que
  piden «Disponible», el F29 y el resultado del mes.
- Las ventas y los cobros con su asiento en otro día son 20, ninguno escrito
  después del 13 de octubre.

Encontrado:
- **El saldo de una cuenta era la suma de sus últimas 100 líneas.** En Plan de
  cuentas, la página de una cuenta traía 100 y las sumaba: falso en las 15
  cuentas con más movimiento, y de otro signo en Caja, Bancos y Por cobrar. El
  filtro por fecha guardaba las fechas y no las usaba, la fecha y el número del
  asiento salían vacíos y, en escritorio, la tabla no se podía bajar. Estaba así
  al menos desde el 2025-12-23. **Arreglado:** `account_ledger_v1` trae los
  totales de todo el período y el saldo con el signo del balance.
- **El buscador de Asientos miraba sólo lo cargado:** 100 de 4.125. Lo mismo el
  filtro por tipo. **Arreglado:** los contesta la base.
- **En efectivo, un pago borrado seguía contando.** El gráfico de Inicio y el
  detalle sumaban los pagos a proveedor borrados; el Estado de Resultados,
  también los cobros. Son dos pagos (junio y julio) y un cobro (julio): una
  compra contaba dos veces. **Arreglado.**
- **Cualquier sesión podía reescribir un asiento por su id, de cualquier
  taller** (`normalize_journal_entry_to_clp`, sin llamador). **Cerrada.**
- **«Cuánto quedó» tiene dos respuestas.** El Estado de Resultados en Devengado
  y «Resultado del mes» difieren en 10 de los 12 meses de 2026, y en diciembre
  uno dice pérdida y el otro ganancia. No es un error de suma: el segundo aparta
  los ajustes de bodega y el IVA de las tarjetas, y el primero no lo dice.
- **El Balance muestra IVA a favor cuando se debe.** El crédito (2120) y el
  débito (2150) nunca se cruzan, y el IVA de lo cobrado con tarjeta sin factura
  se paga contra 2150 sin haberse anotado ahí. Va a `AGENT_ROOT_FIX_PLAN.md`,
  R-167.
- **El F29 suma un PPM de 1 % que «Disponible» no cuenta.** Los dos leen el mismo
  IVA, pero el total a pagar difiere cada mes. La tasa es fija en la función y
  nadie la ha confirmado.
- **El F29 no se usa:** una sola declaración guardada, un borrador de marzo con
  la cuenta vieja, que mostraba crédito a favor en un mes en que se debía.
- **Un asiento cuyo tipo la app no conoce se muestra como «Manual»:** 12, entre
  notas de crédito y reversos.
- **Vivo sin uso:**
  - cinco lecturas de saldos (`get_account_balance`, `get_balances_by_type`,
    `get_balances_by_category`, `get_cumulative_balance` y
    `get_cumulative_balances_by_type`), la versión vieja de
    `get_income_statement_data` y de `get_income_expense_timeseries`,
    `create_mechanic_job_journal_entry` y `create_prepaid_purchase_confirmation_entry`.
    Ninguna está abierta a una sesión;
  - en la app, `PurchaseServiceExtensions` entera y
    `PurchaseService.undoLastPayment`, que además tomaría un pago ya borrado.

Arreglado esa noche:
- Base, `20261222150000_a_deleted_payment_is_not_cash`: ensayado con la
  sesión de la app en `begin … rollback` (cambian sólo junio y julio, por esos
  tres pagos). Prueba: `supabase/tests/a_deleted_payment_is_not_cash.sql`.
- Base, `20261222151000_the_ledger_shows_every_line`: ensayado igual; el
  saldo de seis cuentas da lo mismo que el libro. Prueba:
  `supabase/tests/the_ledger_shows_every_line.sql`.
- Las dos se aplicaron a las 03:12 de Chile con su `--verify`. Antes pasó la
  suite entera con ellas puestas: 572 archivos en los tres relojes, 0 rojos.
  `just db-accounting` sigue sin filas.
- App: la página de la cuenta y la lista de asientos. Pasan las 1.074 pruebas de
  los 93 archivos que leen lo cambiado o `lib/` entero. Nota de versión:
  `accounting-ledger-and-entry-search-whole`. Vista en
  la app con datos reales, en escritorio y a ancho de teléfono, en claro.

Propuestas:
1. **Que el Estado de Resultados aparte los ajustes de bodega,** como el
   resultado del mes. Nace de los 10 meses en que no dicen lo mismo. Cambia una
   cifra que se ve: va con lienzo.
2. **Que el F29 salga solo cada mes** con la cuenta que ya usa «Disponible», en
   vez de un botón que nadie aprieta. Antes hay que saber la tasa del PPM.

### 2026-12-23 · Clientes y portal (tarea nocturna)

Medido desde las 02:41 de Chile: 1.848 clientes (596 con actividad, 7 archivados,
20 con cuenta en el portal), 42 creados en 30 días.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sigue sólo la rodillera Leatt 3DF XXL (dos
  colores, 9,8 %), que se dejó así el 2026-12-14.
- Ningún terminado sin factura.
- La suite de la base: 584 archivos en los tres relojes, 1.752 de 1.752, en 453 s
  con cuatro copias.
- Disco: 12 GB libres de 460 al empezar. La Papelera tenía 11 GB.

Lo que calza:
- La lista de Clientes da lo mismo en la base y en la app: 740 consultas de
  vistas, búsquedas y páginas, sin una diferencia.
- «En el taller» son los 6 trabajos abiertos que no son de prueba.
- Ningún trabajo tiene la bici de otro cliente, y ninguna factura es de otro
  cliente que su trabajo. Ningún RUT ni correo repetido.
- Toda cuenta del portal tiene su ficha, y los 8 intentos de unirse con el QR
  resultaron.

Encontrado:
- **Editar un cliente desde el trabajo borraba su dirección.** El lápiz de
  «Seleccionar Cliente» partía de la fila de la lista, que no trae la dirección
  (`Customer.listPreviewSelect`), y guardaba la fila entera. Además, un dato
  vaciado no se borraba. Hoy sólo 4 clientes tienen dirección; cuántas se
  perdieron no se puede saber. **Arreglado:** abre el registro completo y escribe
  sólo lo que cambió, con el mismo guardado de la página del cliente.
- **La página del cliente contaba como deuda la factura «enviada»**, que no está
  asentada. La lista ya no la contaba desde el 2026-12-21, y el arreglo de la app
  del 2026-12-18 nunca entró a `main`. Son 3 clientes. **Arreglado:**
  `invoiceIsOwed` usa la regla de la base, y la factura dice «Enviada».
- **«Última visita» tenía dos reglas:** la lista cuenta trabajos y ventas, y la
  página sólo trabajos. Difería en 53 clientes, 44 de ellos sin ninguna fecha en
  su página. **Arreglado:** las dos usan `customerLastVisit`.
- **El RUT repetido se buscaba como se escribió y se guarda con puntos.** Sin
  puntos no lo encontraba. **Arreglado** al crear; al editar ya comparaba bien.
- **17 teléfonos están en 38 fichas.** En 6 grupos también se repite el nombre:
  es la misma persona dos veces, con su historia y su deuda partidas. En los
  otros puede ser una familia. No hay cómo juntar dos fichas. R-181.
- **Dos de las 20 cuentas del portal no ven sus trabajos:** su teléfono está en
  otra ficha, que es la que usa el taller. Verificar el teléfono las uniría, y
  está construido y apagado.
- **El portal puede leer la nota que el taller escribe de un cliente.** La cuenta
  lee su fila completa de `customers`, con `notes`. Hoy ningún cliente con cuenta
  tiene nota (6 en total la tienen). R-182.
- **7 clientes figuran creados después de su primer trabajo.** El formulario
  viejo de edición volvía a escribir la fecha de creación. Ya no existe. Las
  fechas no se tocaron: la original no quedó en ninguna parte.
- **Vivo sin uso, sacado esa noche:** `customer_detail_page.dart` y
  `clients_list_page.dart` (sin ruta), los puntos de fidelización y el «historial
  de bicis» en la app (leía una tabla que no existe), y la edición en
  `/clientes/:id/editar`, que ahora lleva a la página del cliente.
- **Vivo sin uso, sin tocar:** la tabla `loyalty` (166 filas, todas en cero: cada
  cliente nuevo escribía una), `vehicles`, `work_orders`, `orders`,
  `sales_orders` y `maintenance_reminders` (0 filas), y
  `mechanic_jobs.assigned_to`, que apunta a clientes y nunca se usó.

Pruebas: las que alcanzan el cambio, y la app con datos reales en escritorio y en
claro. El editor se abrió con un cliente que tiene dirección y se cerró sin
guardar. La nota de versión es `clientes-editar-sin-perder-la-direccion-20261223`.
Publicado esa noche en la 1.8.1: Mac, Android y web.

Propuestas:
1. **Juntar dos fichas del mismo cliente**, como ya se hace con los productos:
   muestra lo que tiene cada una, la persona elige y se puede deshacer. Nace de
   los 6 clientes repetidos.
2. **Encender la verificación del teléfono en el portal.** Nace de las dos cuentas
   que no ven sus trabajos. Le manda un WhatsApp al cliente, así que la enciende
   el dueño.

### 2026-12-24 · Mensajería y correo (tarea nocturna)

Medido desde las 02:41 de Chile: 164 conversaciones, 2.222 mensajes de WhatsApp
e Instagram en 60 días, 1.057 correos y dos casillas.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Con menos de 15 % de margen sigue sólo la rodillera Leatt 3DF XXL (9,8 %), que
  se dejó así el 2026-12-14.
- Ningún terminado sin factura.
- La base local estaba apagada y la primera corrida de la suite salió al instante
  sin probar nada: hay que correr antes `scripts/db/ensure_local.sh`.
- La suite tenía tres rojos de los cambios del 23:
  - `job_for_staff_internal` preguntaba el taller en cada fila. Arreglada.
  - El aviso de pedido pagado ahora también suena con una transferencia que
    confirmó el banco solo (`20261223330000`). La prueba seguía con la regla de
    antes: ahora prueba los dos casos.
  - `job_progress_for_customer_internal` cuenta movimientos deshechos. Es una
    falla real y queda en rojo: R-195.
- La vuelta final, con las dos migraciones: 596 archivos en los tres relojes, 1.785 de
  1.788, en 361 s con cuatro copias. Los 3 son ese mismo rojo.
- Disco: 25 GB libres de 460.

Lo que calza:
- Ningún mensaje de WhatsApp perdido desde julio. Los 158 avisos de Meta sin su
  mensaje son de marzo a junio, cada mes de una sola persona: conversaciones
  borradas.
- Las 85 reacciones tienen su mensaje. Ningún aviso de Meta quedó sin procesar.
- Ningún chat con dos vínculos principales, con el cliente equivocado ni con el
  trabajo de otro cliente.
- El correo se sincronizó cada dos minutos, sin errores.

Encontrado:
- **El asistente decía que 20 chats esperaban respuesta y «Hoy» mostraba 3.** Tenía
  su propia regla, del 11 de agosto: el último mensaje es de ellos. De los 20, 17
  son de clientes: contaba «gracias», «voy en camino» y lo que Claude ya había
  leído. **Arreglado:** los chats de clientes usan la regla de «Hoy»; los 3 de
  proveedores siguen con el último mensaje.
- **10 de 13 correos de transferencia pedían un pago ya registrado.** El correo sólo
  miraba si el nombre de quien paga calza con el cliente, y a veces paga otra
  persona. La conciliación ya había unido ese abono a su venta. **Arreglado:** se da
  por hecho si hay un solo abono y un solo aviso de ese monto en esos días, y ese
  abono está unido a un pago vigente. «Para hoy» del correo bajó de 35 a 31.
- **Los recibos de Google Play y de WhatsApp nunca se pueden dar por hechos.** No
  traen folio, y la regla busca el gasto por folio: 9 en cuatro meses. Salen solos a
  los 45 días. R-196.
- **Una reseña respondida en Google sigue pidiendo respuesta.** El ERP no sabe si se
  contestó: 10 en «Para hoy». Una es un aviso de políticas de Google, tomado por
  reseña porque su asunto dice «Review». R-196.
- **El total de mensajes sin leer está escrito cinco veces en la app** (menú, barra
  dos veces, burbuja y avisos). Hoy dicen lo mismo. No se tocó.
- **Los mensajes que Meta entrega tarde siguen con la hora de llegada** (R-104): 3 de
  822 en 60 días, hasta tres días y medio.
- **Vivo sin uso, sin tocar:** `mail_counts_v1`, `mail_morning_summary_v1`,
  `delete_conversation`, `mark_whatsapp_job_quote_sent` y
  `reconcile_conversation_context_projections`. Ningún chat se ha marcado resuelto.

Base: `20261224060000` y `20261224061000`, ensayadas en `begin … rollback` y releídas
en producción. No hubo cambios en la app.

Propuestas:
1. **Leer de Google si la reseña ya tiene respuesta**, para que «Agradecer» se cierre
   solo. Nace de las 10 que siguen pidiendo.
2. **Que el progreso que Claude le dice al cliente no cuente un movimiento deshecho**
   (R-195). Cambia lo que recibe el cliente, así que lo decide el dueño.

### 2026-12-25 · Recursos humanos y sueldos (tarea nocturna)

Medido desde las 02:56 de Chile: 6 trabajadores, 597 asistencias desde diciembre de
2025, 51 nóminas (50 pagadas), 11 anticipos y 154 turnos publicados.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Nada a pedido con menos de 15 % de margen.
- Ningún terminado sin factura.
- La suite tenía once rojos y ninguno del ERP nuevo: siete por un secreto que dejaba una
  migración del 24 en la copia, tres porque el 25 de diciembre el taller está cerrado, y
  R-195, que sigue esperando. Al vaciar los secretos cayó una más, que usaba el de la
  migración sin decirlo: ahora crea el suyo. Arreglados todos menos R-195.
- Vuelta con los arreglos, a la hora real: 598 de 600 archivos; la que usaba el secreto se
  corrigió después y pasó sola, 39 de 39. A las 21:30: 599 de 600.
- Disco: 21 GB libres de 460.

Lo que calza:
- Toda asistencia tiene su salida, sus horas son la resta de las dos, y ninguna se cruza
  con otra de la misma persona. Ninguna hora extra.
- El total de cada nómina es la suma de sus líneas, y toda línea pagada desde agosto tiene
  su gasto por el mismo monto, pagado completo.
- Los 10 anticipos aplicados tienen su aplicación por el monto entero.

Encontrado:
- **«Disponible» y «Hoy» pedían la semana sin descontar el anticipo ya entregado.**
  Nóminas lo descuenta desde el 2026-11-08; la función del 2026-12-19 no lo sabía. La
  semana por pagar salía 9 % más alta que en Nóminas. **Arreglado** con el mismo reparto.
- **El costo de las horas usaba la tarifa de hoy para todas las semanas.** Noviembre
  salía 8 % bajo lo que se pagó. **Arreglado:** cada hora vale lo que dice la nómina de
  su semana, en los cortes del negocio, en el mes y en el indicador del taller.
- **Las nóminas llevan horas y valores hora distintos de las marcas y de la ficha.** No es
  un hallazgo: son ajustes a propósito (dueño, 2026-12-26, después de preguntárselo varias
  veces). No se reporta, no se corrige y no se le pregunta. R-201 y R-202.
Base: `20261225060000`, ensayada en `begin … rollback` y releída en producción: la semana
por pagar bajó justo el anticipo, octubre y las horas no cambiaron.

Propuestas:
1. *(Descartada por el dueño el 2026-12-26: los ajustes de nómina son a propósito.)*
2. **Sacar «Contratos» y «Licencias Médicas» del menú** mientras no se usen: 0 filas en un
   año. Los turnos, o se ponen al día o dejan de publicarse solos.

### 2026-12-26 · Sitio web y tienda (tarea nocturna)

Medido desde las 02:41 de Chile: 1.892 fichas (71 servicios), 17 páginas, 100 bloques, 149
entradas de menú y 84 pedidos web, 78 de ellos de prueba.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Nada a pedido con menos de 15 % de margen.
- Ningún terminado sin factura.
- La suite tenía dos rojos: R-195, que sigue esperando, y los avisos con botón, que guardaban
  un horario roto y desde el 25 la base no lo acepta. Arreglada. Vuelta con el arreglo:
  603 de 604 archivos en los tres relojes, en 340 s con cuatro copias.
- Disco: 11 GB libres de 460, con 14 GB en la Papelera.

Lo que calza:
- Los dos interruptores de la web dicen lo mismo en las 1.892 fichas.
- Los pedidos web reales calzan con su venta. En los de prueba, 7 siguen «confirmado» con la
  venta anulada.
- Ningún bloque sin página, y ninguna reserva activa de un pedido cerrado.
- La tienda publicada es el último commit de `main`; las ocho rutas probadas responden bien.

Encontrado:
- **El Catálogo decía «Agotado» de 153 productos que la tienda vende** con el plazo del
  proveedor. «En venta» mostraba 255 y son 408. Ocho categorías publicadas (Cascos,
  Horquillas, Bicicletas, Protectores…) contaban cero, y «Enlaces» las marcaba «Sin
  productos». **Arreglado:** R-206.
- **El editor daba por visible lo que la tienda no muestra.** Miraba sólo el interruptor: 215
  productos sin foto o bajo el costo se elegían y enlazaban sin aviso. **Arreglado** con la
  misma regla.
- **La guía «En bici a Lo Vásquez» muestra 9 de los 13 productos elegidos,** y la de frenos
  uno menos: tres se sacaron de la web, a uno le falta la foto y un servicio está oculto. No
  se tocó: es contenido.
- **Un pedido por transferencia sigue abierto desde el 22,** con el stock confirmado el 24 y
  lo apartado vencido el 25. «Hoy» lo muestra. El recordatorio antes de vencer no sale porque
  su texto está vacío en el editor.
- **68 productos con stock no salen a la venta:** 52 sin foto y 16 bajo el costo.
- **22 entradas del menú apuntan a categorías que no se publican.** La tienda no las muestra.
- **Vivo sin uso, sacado:** `getWebsiteProducts`, que leía el catálogo entero.
- **Vivo sin uso, sin tocar:** doce ajustes que ni la app ni la tienda nombran: `body_font`, `body_size`, `heading_font`,
  `heading_size`, `page_background`, `header_nav_links`, `enable_orders`, `enable_reviews`,
  `require_login`, `show_prices`, `show_stock` y `site_description`.

Base: `20261226060000`, ensayada en `begin … rollback` y releída en producción: sólo cambió el
estado de esos 153, y la tienda y el Catálogo dan los mismos 408.

Pruebas: 121 archivos de la app, y el Catálogo con datos reales en escritorio y teléfono, en
claro.

Propuestas:
1. **Escribir el texto del recordatorio** antes de que venza lo apartado. Nace del pedido del
   22. Le llega al cliente, así que lo decide el dueño.
2. **Que un bloque del editor diga cuántos de sus elegidos se ven** («9 de 13»). Nace de la guía
   de Lo Vásquez, que perdió cuatro sin que nadie lo notara.

### 2026-12-28 · Taller · estados y ciclo (tarea nocturna, segunda vuelta)

Medido desde las 02:42 de Chile: 709 trabajos vivos, 632 de ellos entregados, y 16 estados.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Nada a pedido con menos de 15 % de margen.
- Ningún terminado sin factura.
- La suite de la base tenía tres rojos: R-195, que sigue esperando, y dos pruebas que dependían
  de cómo se armó la plantilla. Una suponía una fila que sólo deja su migración; la otra ordenaba
  tres avisos por una hora idéntica. Arregladas, y pasaron solas. Vuelta entera, antes de
  corregirlas: 1.825 de 1.830 en los tres relojes, en 639 s con cuatro copias.
- Disco: 23 GB libres de 460, con la Papelera vacía.

Lo que calza:
- La tabla, el asistente y el directorio cuentan lo mismo: 12 trabajos activos, y las 9
  bicis del taller son las mismas 9 en los dos lados.
- La marca de pagado dice lo mismo que la factura en los 709.
- Todo entregado tiene su fecha de entrega.
- De los 16 estados, sólo «Desglosar» no se usó en 90 días.

Encontrado:
- **Cinco trabajos decían dos estados distintos y nada lo impedía** (R-45, R-94 y R-102, el
  mismo hallazgo anotado tres veces). Una garantía entregada en marzo seguía «Terminado» para
  lo que lee el texto. **Arreglado:** el texto sale del estado elegido, en la base, y los cinco
  quedaron iguales.
- **El chat escondía el trabajo cuando la bici estaba lista.** Tenía su propia regla de
  «abierto» y dejaba fuera Terminado, justo cuando el cliente pregunta si puede venir: 3 de los
  4 terminados sin retirar no salían en su chat. **Arreglado:** la misma regla del directorio.
- **Bicicletas daba por lista para retirar una bici en «Probado»,** que para el resto del ERP
  sigue en el taller. Hoy no hay ninguna; se usó 6 veces en 90 días. **Arreglado.**
- **El asistente lee como terminado un trabajo reabierto:** mira si alguna vez tuvo fecha de
  término, y esa fecha no se borra al reabrir. Hoy no hay ninguno abierto así. No se tocó.
- **Siguen como el 2026-12-06:** 195 entregados sin fecha de término (el último, de julio), 53
  trabajos con la bici sólo en la cabecera (R-44), 24 cancelados marcados «facturado», y 7 bicis
  con un estado distinto del de su trabajo (R-43; la última, de noviembre).
- **Vivo sin uso, sin tocar:** la página `pegas_list_page.dart` (2.276 líneas, ninguna ruta la
  abre) con su `getDashboardStats` y `MechanicJob.isActive`, que traen otra regla de «activo»; y
  en la base `migrate_job_statuses` y `mark_whatsapp_job_quote_sent`, que escriben el estado sin
  el comando.

Base: `20261228060000`, ensayada en `begin … rollback` y releída en producción: cambian sólo esos cinco, y quedan idénticos los
activos, los hitos, las fechas, las entregas, los avisos, las facturas y el libro.

Pruebas: 152 archivos de la app. Una falló por esperar 100 ms fijos a leer un archivo
(`incoming_share_page_test.dart`); ahora espera a que termine.

Propuestas:
1. **Sacar la página vieja de trabajos y las dos funciones de la base sin uso.** Nace de que
   conservan reglas propias de estado, que es de donde salió cada falla de esta área. Hecho el
   2026-12-30 (`20261231530000`).
2. **Un aviso para lo terminado que nadie retira hace meses.** Nace de un trabajo terminado hace
   126 días, sin pagar y sin retirar: la tabla lo muestra igual que uno de ayer.

### 2026-12-29 · Taller · plata del trabajo (tarea nocturna, segunda vuelta)

Medido desde las 02:42 de Chile: 711 trabajos vivos, 668 con factura.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Nada a pedido con menos de 15 % de margen.
- Ningún terminado sin factura.
- La suite de la base, entera en los tres relojes (486 s): dos rojos en los tres.
  - R-195, que espera el sí del dueño.
  - `supplier_credit_sums_internal`, del 28-dic, preguntaba el taller por fila. **Arreglada.**
  - En el tercer reloj cayeron además dos archivos que se estaban editando mientras corría: la prueba nueva de esta noche, sin
    su arreglo todavía, y una de otra sesión (`an_aliexpress_purchase_comes_in.sql`, sin commitear).
- Disco: 17 GB libres de 460.

Lo que calza:
- «Pagado» y «facturado» del trabajo dicen lo mismo que su factura en los 711, y el total es el mismo en todos.
- El saldo guardado es total menos pagado en todas las facturas vigentes, y los pagos suman lo que la factura dice.
- Ninguna factura está en dos trabajos, y ningún cancelado tiene la factura viva.
- Los 8 trabajos que deben son los mismos, por el mismo monto, en el asistente y en los pasos del trabajo; los 5 por retirar,
  también en Inicio. Los pagos de más del 2026-12-07 ya no están.

Encontrado:
- **Claude creía que 28 clientes debían, y debían 11** (R-235). Al repasar un chat recibe si el cliente «debe», y esa cifra
  sumaba facturas anuladas (14 clientes) y enviadas sin asiento. En la ficha del trabajo, 9 facturas anuladas salían «emitida,
  con saldo». No se midió si alguna propuesta suya salió de ahí. **Arreglado** en la base, y `deploy_invariants.sql` no deja
  sellar una migración que vuelva a mirar sólo la fecha de anulación.
- **El pago proponía cobrar de más si la factura tenía una nota de crédito parcial.** La base lo rechazaba. Las 8 notas de
  crédito que hay son por el total y sobre ventas sueltas, así que todavía no le pasó a nadie. **Arreglado** en la app, con una
  sola cuenta para los ocho lugares que la hacían.
- **La misma resta sigue en cuatro funciones de la base** (R-236). Hoy no cambia ninguna cifra.
- **La bodega y la 1105 se separaron por una nota de crédito de compra** (R-237). Es del área 11; quedó anotada.
- **Vivo sin uso, sin tocar:** `create_mechanic_job_journal_entry`, que asentaría un trabajo aparte de su factura. Nadie la
  llama, nadie tiene permiso y no dejó ningún asiento.

Base: `20261229180000`, ensayada en `begin … rollback` y releída en producción: las 24 fichas con factura anulada lo dicen y
ninguna trae saldo; las 7 que deben siguen igual. El chequeo de cuadres da lo mismo antes y después.

Pruebas: 13 archivos de la base en verde con la migración, y la del repaso de chats cae sin ella. De los 139 archivos de la app
cayó uno, `workshop_mobile_jobs_surface_test.dart`, que fijaba el texto de la resta vieja: corregido, y pasó solo.

La app quedó en `main` dentro de `9c101ef42`, un commit de otra sesión que se llevó lo preparado aquí, y sin empujar: esa noche ya había salido una versión y otra sesión tenía un commit esperando
la siguiente.

Propuesta:
1. **Sacar `create_mechanic_job_journal_entry`** junto con las dos funciones sin uso que propuso la noche anterior.
   `create_mechanic_job_journal_entry`, hecha el 2026-12-30 (`20261231520000`).

### 2026-12-30 · Taller · bicicletas del trabajo (tarea nocturna, segunda vuelta)

Medido desde las 02:42 de Chile: 716 trabajos vivos, 649 bicis de trabajos, 19 trabajos con dos bicis.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Nada a pedido con menos de 15 % de margen.
- Ningún terminado sin factura.
- La suite de la base no corrió con su comando: la copia local es del 27-dic y dos migraciones del 31 dependen una de otra al
  revés de su número (R-312). Con las migraciones en el orden en que se aplicaron, una vez y sólo a la hora
  real: 677 de 683 archivos en verde. Los seis rojos:
  - cuatro eran listas o datos de la prueba sin actualizar desde el 29-dic (`auth_tenant_provisioning_hardening`,
    `claude_models_in_one_place`, `policies_ask_once`, `undone_moves_leave_no_trace`). **Corregidas**, y pasan. La primera avisaba de
    siete funciones del computador del taller que se llaman sin sesión: se leyeron, y piden el secreto del equipo.
  - `a_job_has_one_status` sólo necesitaba su migración, que ese orden se salta: con ella, 9 de 9.
  - `google_oauth_tenant_scope` es la de la R-37, que va en su propia copia.
  - No se corrió a las 21:30 ni a fin de mes.
- Disco: 11 GB libres de 460 al empezar y 7 al terminar, con otras sesiones trabajando.

Lo que calza:
- Ninguna bici de un trabajo es de otro cliente, ninguna está repetida, y la de la cabecera siempre está entre las del trabajo.
- El subtotal de cada bici calza con sus líneas en todas.
- «En el taller» da las mismas bicis en la app y en la base.
- Los repuestos que son una parte de la bici llegan todos a su memoria: ninguno queda fuera por no reconocerse. La memoria se calcula
  al abrir la bici desde el 22-dic (R-173), y las cuatro tablas viejas no reciben nada desde ese día.

Encontrado:
- **Guardar un trabajo de dos bicis las daba vuelta** (R-310), y con ellas la bici principal y lo que pidió el cliente en la
  cabecera. PG-00484 y PG-00638 quedaron con la otra; están entregados y no se tocaron. **Arreglado** en la app.
- **Lo escrito antes de elegir la bici quedaba en General** (R-310): ocho líneas desde octubre, ninguna un accesorio. La ficha de esas
  bicis no sabía de la cadena, la cámara ni las pastillas nuevas. **Arreglado** en la app, y las cuatro líneas vigentes, corregidas.
- **Siete bicis de trabajos entregados decían «Comenzar» o «Esperando aprobación»** (R-43). **Arreglado:** dicen lo de su trabajo.
- **Los trabajos y sus bicis se leían en un solo pedido, con un tope de mil filas** que no avisa. Al ritmo de hoy se cruzaba a mediados
  de 2027. **Arreglado:** se leen todas.
- **El mismo orden al revés sigue en 105 lecturas de otros módulos** (R-311).
- **El recordatorio de mantención no ve la segunda bici:** mira sólo la de la cabecera, así que 16 bicis entregadas no lo tendrían. Y
  deja de considerar «en el taller» a la que lleva más de 90 días: hoy hay una, sin retirar desde junio, a la que se le avisaría. No se
  ha mandado ninguno. No se tocó porque decide qué recibe el cliente.
- **Siguen como el 2026-12-09:** 53 trabajos con la bici sólo en la cabecera (R-44), ninguno nuevo desde el 3-dic.

Base: `20261231310000`, ensayada en `begin … rollback` y releída en producción. Cambian cuatro líneas y diez bicis; quedan idénticos
trabajos, facturas, asientos, stock, fichas, tareas y avisos, y el chequeo de cuadres da lo mismo.

Pruebas de la app: 818 en verde, entre las del formulario, las del servicio y las 51 que lo usan. No se corrió la suite completa ni
se miró en la app: la sesión de prueba la estaba usando otro chat.

La app quedó en `main` dentro de `9c101ef42`, un commit de otra sesión que se llevó lo preparado aquí, y sin empujar: otras sesiones tienen commits esperando la 1.27.0, y sale con ella.

Propuestas:
1. **Que el recordatorio de mantención mire todas las bicis del trabajo y la misma regla de «en el taller» que la app.** Nace de las
   16 segundas bicis y de la que espera desde junio. Conviene antes de que salga el primero.
2. **Retirar las cuatro tablas viejas de la memoria de la bici** (R-173). La condición era que ningún equipo tuviera una versión anterior
   a la 1.4.0: los tres que se usan están en la 1.24.0 o más, y queda un Mac con la 1.0.120 que no se conecta desde el 16-dic. Es un
   borrado: espera el sí del dueño.

### 2026-12-31 · Taller · presupuestos y cotizaciones (tarea nocturna, segunda vuelta)

Medido desde las 02:42 de Chile: 45 trabajos en modo presupuesto (13 activos sin cancelar ni entregar), 52 aprobaciones vigentes y 5
cotizaciones de la tienda.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Nada a pedido con menos de 15 % de margen.
- Ningún terminado sin factura.
- La suite de la base, entera en los tres relojes (566 s con cuatro copias): cuatro archivos en rojo, ninguno por una falla de
  esta área.
  - Dos dependían del momento: `what_happened_since_you_looked` cae antes de las 3 de la mañana, y `assistant_available_funds` cuando dos
    fechas coinciden.
  - Dos fijaban algo que cambió a propósito el 30-dic: `public_storefront_change_stamp`, y una espera de `the_table_follows_the_chat`.
  - El resto de `the_table_follows_the_chat` encontró una falla real, la de «espero sus novedades» (abajo).
  - **Corregidas.** Otra vuelta entera con las dos migraciones de esta noche: 2.126 de 2.127. La que faltó se corrigió a media vuelta y pasó
    en los otros dos relojes.
- Disco: 34 GB libres de 460 al empezar y 30 al terminar.

Lo que calza:
- Ninguna aprobación vigente quedó sin su marca en el trabajo. 183 trabajos anteriores al 7-dic tienen la marca sin el hecho: es historia.
- «Esperan aprobación» da lo mismo, uno y por el mismo monto, en Inicio, en el resultado del negocio y en el tablero del asistente.
- Desde el 7-dic, 38 de los 43 trabajos entregados llevan su aprobación anotada.
- Los presupuestos enviados guardan su versión, y ninguna captura falló.

Encontrado:
- **Un presupuesto con la fecha pasada decía «Sin aprobación» y ofrecía «Enviar»** (R-366), y la base rechaza ese envío. El resto del ERP
  ya lo mostraba vencido. Hoy no hay ninguno activo con bici: los primeros vencen a fines de enero. **Arreglado** en la app: dice
  «Presupuesto vencido», no ofrece enviarlo y deja registrar la aprobación.
- **Un trabajo pagado pedía aprobar un cambio de $0** (R-367). Se cambió un repuesto desde la factura, y la línea que nace ahí no lleva id:
  el plan no la reconocía como pagada. PG-00791 salía así en la tabla y en el asistente. De 633 facturas de trabajos pagadas, 103 tienen
  alguna línea sin id. **Arreglado** en la base.
- **«Dale, espero sus novedades» contaba como pregunta** y subía el chat al principio de «Hoy» (R-355 lo dejaba fijo ahí). Un mensaje en
  180 días. **Arreglado** en la base.
- **R-54 sigue igual:** 25 cancelados con el presupuesto pendiente, y un cliente real con una tarjeta que todavía aprueba en su WhatsApp. No
  se tocó, porque cambia lo que le pasa al cliente.
- **«Esperan aprobación» se decide con dos reglas:** Inicio deja fuera lo vencido por fecha y `business_result_internal` no. Hoy dan lo
  mismo, y el asistente usa una tercera, la del plan. Quedó anotado en R-366.
- **Vivo sin uso, sin tocar:** `get_public_on_order_terms_v1`, que no llama nadie, y `mechanic_jobs.converted_from_id`, que nadie escribe.

Base: `20261231540000` y `20261231550000`, ensayadas en `begin … rollback`, aplicadas y releídas en producción; el chequeo de cuadres no
trae filas. La primera cambia uno de 1.288 mensajes. La segunda, tres
de 259 planes: en PG-00791 desaparece lo pendiente, y en dos entregados y pagados, la nota de un cambio.

Pruebas de la app: 63 archivos. Cayó uno, que fijaba el texto de la regla vieja: corregido, y pasó solo. No se miró en la app.

Propuestas:
1. **Que cancelar un trabajo cierre su presupuesto también para el cliente** (R-54). Al tocar una tarjeta de un trabajo cancelado no se
   aprobaría nada y el taller lo vería en su campana. Espera el sí del dueño desde el 10-dic.

La app quedó en `main` sin empujar: esa noche salía la 1.30.1 de otra sesión. Va con la versión que sigue.

### 2027-01-01 · Taller · garantías y ventas sueltas (tarea nocturna, segunda vuelta)

Medido desde las 02:42 de Chile: 9 trabajos de garantía (6 cubiertos, 2 rechazados y uno sin decidir), una venta suelta, 119
comprobantes de entrega y 738 trabajos que no son venta.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Cuatro productos a pedido con menos de 15 % de margen, y no se cambió ningún precio:
  - las dos rodilleras Leatt 3DF XXL (9,8 %) siguen como se decidió el 2026-12-14: un solo precio para todas las tallas, y Rideshop
    tiene la S/M a $67.990;
  - el bolso Topeak Aero Wedge DX (10,6 %) está en $33.990 y Rideshop lo tiene a $34.990;
  - el soporte Topeak Ninja Master+ (3,2 %) está en $10.990. Rideshop lo tiene en oferta a $5.990, bajo nuestro costo de $10.633.
- Ningún terminado sin factura.
- La suite de la base: trece archivos en rojo entre los tres relojes, ninguno por una falla del ERP. Seis suponían el taller abierto y
  el 1 de enero es feriado, cuatro llevaban una fecha o un período fijo, y tres fijaban una regla que cambió a propósito el 31-dic.
  **Corregidas.** Vuelta entera con la migración de esta noche, un reloj por vez: 726 de 726 archivos en los tres. Corrida así no
  deja el recibo de la suite.
- Disco: 21 GB libres de 460 al empezar y 15 al terminar. Quedaron 17 GB en la Papelera (cachés de Gradle y de Xcode), que se liberan al
  vaciarla en dos días.

Lo que calza:
- «Garantías abiertas» se cuenta con una sola regla en el escritorio, el teléfono y la base. Hoy no hay ninguna.
- Las 6 cubiertas tienen su factura en $0, sin pagos, sin stock y sin asiento: ninguna llevó un repuesto.
- Todo trabajo entregado tiene su ventana, y el plazo del comprobante es el mismo de la vista en los 119.
- Las 10 entregas desde el 26-dic llevan los plazos nuevos (45 días y 6 meses); las anteriores conservan el suyo.
- Las dos garantías registradas desde que existe el registro (noviembre y diciembre) entraron dentro de plazo, con su trabajo original y
  su decisión.

Encontrado:
- **65 entregas decían «Venció» con el repuesto todavía en garantía** (R-399). El comprobante promete un plazo por el trabajo y otro más
  largo por los repuestos; la tabla, el calendario, el reclamo y lo que lee Claude en un chat sólo conocían el primero. Viene de la
  propuesta 1 del 2026-12-11, cuando eran 35. **Arreglado** en la base y en la app. El filtro «Garantía vigente» pasa de 28 a 93 trabajos.
- **El registro del 2026-12-11 decía que las 9 garantías tienen su trabajo original, y son 2.** Las otras 7 son de antes del registro
  (diciembre de 2025 a julio de 2026) y figuran sin origen. No se inventa uno.
- **Aceptar con el plazo del trabajo vencido pide un motivo aunque el repuesto esté cubierto.** Se deja: la base no sabe qué falló, y
  escribirlo no detiene nada. No ha pasado todavía.
- **«Garantía terminada» está escrita tres veces en la app** (la regla de activos, la tabla y el cuadro para asignar un chat). Hoy las
  tres dan lo mismo: ningún trabajo reabierto conserva su fecha de entrega. No se tocó.
- **Siguen como el 2026-12-11:** PG-00248 cobrada con la garantía «por decidir», PG-00344 sin decir qué dejó el cliente, tres facturas
  de $0 en borrador o enviadas, y una sola venta suelta en toda la historia (julio).

Base: `20270101030517`, ensayada en `begin … rollback` y releída en producción. Las 738 filas de la vista quedan iguales salvo la columna
nueva, las fichas que lee Claude cambian sólo en «garantia», y la lectura de la lista tarda lo mismo (11 ms).

Pruebas de la app: 1.831 en verde, de los archivos que alcanza el cambio. No se miró en la app: la sesión de prueba era de otro chat.

La app quedó en `main` sin empujar: otra sesión tiene dos commits esperando la versión que sigue, y va con ella.

Propuestas:
1. **Avisar al recibir si esa bici se entregó hace menos de 45 días,** con un toque para dejarla como garantía y sin frenar nada. Es la del
   2026-12-11 con el plazo nuevo: desde octubre, 22 trabajos entraron así y sólo 2 se anotaron como garantía. Cuántos de los otros eran
   reclamos no se sabe.
2. **Que el asistente sepa hasta cuándo tiene garantía un trabajo.** Ninguna de sus funciones de la base trae ese dato; Claude en los chats
   sí lo tiene.

### 2027-01-02 · Taller · tareas y bandeja (tarea nocturna, segunda vuelta)

Medido desde las 02:41 de Chile: 110 tareas (12 abiertas, 89 completadas y 9 canceladas), ninguna privada, 6 servicios encargados.

Antes del área:
- Los dos archivos de proveedor están al día y sin fallas.
- Los mismos cuatro productos a pedido de anoche con menos de 15 % de margen. No se cambió ningún precio ni se volvió a mirar la
  competencia: se había comparado el día anterior.
- Ningún terminado sin factura, y el chequeo de cuadres sin filas.
- La suite de la base, en los tres relojes (1.025 s con dos copias): un solo archivo en rojo, `the_bike_sheet_fills_itself`, que otra sesión
  editaba en ese momento junto con su migración. Repetida a la hora real con todo comiteado, también lo de esta noche: 736 de 736.
- Disco: 12 GB libres de 460 al empezar y 32 al terminar; en el medio bajó a 7.

Lo que calza:
- Ninguna tarea abierta es de un trabajo entregado, cancelado o archivado. El 2026-12-12 eran 8 de 10: desde entonces se cerraron 23, 19
  de ellas solas.
- «Vencida» da lo mismo, 10, contada por su hora y por su día de Chile, y el examen del asistente acepta las dos.
- Una propuesta cerrada nunca tiene su tarea todavía abierta.

Encontrado:
- **«Completadas» no mostraba lo que se acababa de terminar** (R-413). Ordenaba por plazo, como las abiertas, y cortaba en veinte: de 98
  cerradas salían siempre las veinte más antiguas, hasta el 20 de junio, y ninguna de las 26 de diciembre. Una cancelada salía como hecha.
  **Arreglado** en la app: se llama «Cerradas», parte por lo último y una cancelada lo dice.
- **15 de los 16 avisos «Tarea completada» decían «Alguien completó…»** y no los completó nadie: 10 los cerró una regla y 5 Claude.
  **Arreglado** en la base, también los que ya estaban en la campana. Ninguno de los 16 se ha leído.
- **Las dos bandejas tenían cada una su copia de la regla**, anotado el 2026-12-12. Ya diferían: la de Trabajos no traía en «Mi bandeja» lo
  que alguien deja por un turno. Nadie lo notó porque no se ha pasado ninguna cosa todavía. **Arreglado:** una sola regla.
- **R-74 estaba mal descrito.** La pestaña de tareas del trabajo tiene muertas las casillas (354 filas, la última de septiembre), pero ahí
  se lee también qué incluye cada servicio, y es el único lugar que lo muestra. No se sacó; quedó corregido qué se saca y qué no.
- **Encargar servicios no se usa desde octubre:** 4 tareas con 6 servicios, las cuatro canceladas y ningún servicio marcado hecho.
- **Seis tareas de junio a agosto siguen abiertas.** «Hoy» las junta en una línea. Claude las miró en diciembre y no encontró prueba de que
  estén hechas.
- **El asistente cuenta como «sin asignar» la tarea de un trabajador sin cuenta** (`assistant_query_tasks_v2` mira sólo la cuenta). Hoy no hay
  ninguna así, y no se vio a nadie llamando esa función (el registro de consultas bota lo poco usado, así que no lo prueba). No se tocó.
- **Vivo sin uso, sin tocar:** `assistant_search_tasks_v1`, igual que el 2026-12-12.

Base: `20270102170000`, ensayada en `begin … rollback` y releída en producción: cambian 15 avisos y ningún otro. Su prueba falla sin la
migración y pasa con ella.

Pruebas de la app: 1.166 en verde, de los archivos que alcanza el cambio. No se miró en la app.

La app quedó en `main` sin empujar. El código entró en `c0600f386`, un commit de otra sesión que se llevó lo que había en la carpeta; las
pruebas y la nota van en el siguiente. Otra sesión estaba pasando la 1.35.0 por el control de GitHub con los dos commits adentro: sale con ella.

Propuestas:
1. **Que lo que se cierra solo no deje aviso en la campana.** «Hoy» ya lo cuenta en «automáticas», y de los 16 avisos no se leyó ninguno.
2. **Dejar la pestaña «Tareas» del trabajo sólo con las instrucciones** (R-74), sin casillas ni barra de avance. Va primero en el lienzo.
