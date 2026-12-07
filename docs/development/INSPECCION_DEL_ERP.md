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
    `--verify`, y se relee.
  - Servidor (funciones de Supabase): se prueba y se despliega.
  - App: se escribe y se prueba en un worktree, y queda esperando la palabra
    del dueño. Publicar la app o la tienda sigue siendo suyo.
- **No toca lo que le llega al cliente** (avisos, correos, WhatsApp), ni
  plata de verdad, ni borra sin vuelta atrás. Eso se propone.
- **Avisa al teléfono del dueño** con dos o tres líneas: qué encontró, qué
  arregló y la única decisión que necesite su palabra.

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
