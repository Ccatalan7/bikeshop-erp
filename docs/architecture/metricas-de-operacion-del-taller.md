# Métricas de operación del taller

«Su objetivo principal era como la colecta de métricas muy estratégicas para
la operación y para la gestión de operaciones… tiempos por etapa,
rotaciones… nosotros en este momento no tenemos reportes de gestión de
operaciones» — el dueño, 2026-12-09, al ver que la columna «Etapa» había
reemplazado a «Flujo». Pidió revisar si esas mediciones eran precisas entre
cada hito, si correspondían a los conceptos de gestión de operaciones, cómo se
colectaban, qué cálculos hacían y cómo se mostraban. También advirtió que los
coworkers marcan «Comenzar» para el turno siguiente y después pasan a
«Terminado» sin «En progreso».

Este archivo es el dueño de esas definiciones: qué se mide, de dónde sale cada
hora y con qué confianza. Lo visible se propone antes en un lienzo de Claude
Design con datos reales.

## 1. Qué era «Flujo»

Era una columna de la tabla de trabajos (`CompactJobTimeMetrics`), hasta que
B4.2 la reemplazó por «Etapa» el 2026-12-07. Mostraba tres puntos con un
tooltip cada uno. El detalle del trabajo (`JobTimeMetricsPanel`, que sigue
vivo) muestra los mismos tramos con su cifra, más uno de aprobación.

Los hitos los resuelve la base, `get_mechanic_job_time_metrics`. En cada hito
gana el más temprano de sus candidatos:

| Hito | Candidatos |
|---|---|
| Decisión del cliente | `approved_at`; el evento de modo `approved`/`rejected`; el historial viejo |
| Inicio | `started_at`; el primer cambio a `COMENZAR` o `EN_CURSO` del historial |
| Término | `completed_at`; el primer `FINALIZADO`/`TERMINADO` posterior al inicio |
| Entrega | el primer evento de entrega |

Los tramos los calculaba la app, en tiempo calendario:

| Tramo | Desde → hasta | Dónde se veía |
|---|---|---|
| Decisión cliente | recepción → decisión | sólo en el detalle |
| Espera a taller | aprobación (si hubo), si no recepción → inicio | tabla y detalle |
| Ejecución | inicio → término («incluye pausas y esperas de repuestos») | tabla y detalle |
| Ciclo total | recepción → primera entrega | tabla y detalle |

Cada tramo decía su fuente. «Hito registrado con hora exacta» si venía de
una columna del trabajo, «Estimación según historial» si venía del historial.
Además se listaban los avisos de calidad (`quality_flags`) y las horas de
mecánico imputadas, si había.

## 2. Auditoría con datos reales (2026-12-09)

Base: los 160 trabajos que llegaron a «Finalizado» desde el 2026-08-05, que es
desde cuando cada cambio de estado tiene su hora exacta
(`mechanic_job_stage_moves`, 1.108 cambios). Las consultas están en la sección
6; las cifras son de ese día.

### Lo que estaba bien

- **No inventaba sin avisar en el detalle.** Los hitos reconstruidos y los
  datos contradictorios (un término antes del inicio, una entrega antes de la
  recepción) se descartaban y se nombraban.
- **Separaba el retiro del ciclo cuando hubo reapertura** («Primera entrega»).
- **Usaba hitos de la base, no horas sueltas de la app:** una sola regla para
  la tabla y el detalle.

### Lo que no medía lo que decía

**H1 · El inicio se inventa al terminar, y se mostraba como hora exacta.** El
disparador `normalize_mechanic_job_lifecycle_timestamps`, al terminar o
entregar un trabajo sin inicio, guarda como inicio la hora del término («un
término implica que el trabajo también comenzó»). La idea es correcta; la hora
elegida es la última posible. La métrica la toma como `recorded_timestamp`,
con prioridad, y el tooltip decía «Hito registrado con hora exacta».
- Pasa en **55 de 156** trabajos terminados (35 %): su inicio está a menos de
  2 minutos del término.
- En esos, «Ejecución» mostraba ~0 minutos y «Espera a taller» todo el
  tiempo, trabajo incluido.

**H2 · «Comenzar» es una cola, no el inicio.** Antes de su primer
«Finalizado»:

| Camino | Trabajos |
|---|---|
| «Comenzar» y «En curso» | 35 (22 %) |
| Sólo «Comenzar» | 55 (34 %) |
| Sólo «En curso» | 12 (8 %) |
| Ninguno | 58 (36 %) |

- Después de «Comenzar», el estado siguiente llega **otro día en el 73 %** de
  los casos, con una mediana de 26,7 h. El 28 % de los «Comenzar» se marcan
  después de las 17:00.
- De «Comenzar» a «En curso» hay una mediana de 26,7 h calendario (11,2 h con
  el taller abierto). Es la cola del turno siguiente, y «Ejecución» la sumaba
  como trabajo.

**H3 · Tiempo calendario.** Cerca del 71 % de cada tramo pasa con el taller
cerrado (noches, domingos):

| Tramo | Trabajos | Mediana calendario | Mediana con el taller abierto | Parte abierta |
|---|---|---|---|---|
| Espera a taller | 102 | 30,9 h | 9,7 h | 29 % |
| Ejecución | 102 | 46,5 h | 14,6 h | 29 % |
| Retiro (término → entrega) | 153 | 23,7 h | 7,8 h | 28 % |
| Ciclo total | 153 | 123,6 h | 35,2 h | 28 % |

Taller abierto: lunes a viernes de 10:30 a 19:00 y sábado hasta las 15:30,
según `business_hours_json`, sin feriados.

**H4 · «Ejecución» no es trabajo.** Es tiempo de paso por el taller: incluye
la cola, las esperas de repuestos y los otros trabajos del mecánico. El tiempo
de trabajo (en gestión de operaciones, *touch time*) no existe en los datos:
- **0 de 156** trabajos tienen horas de mecánico (`actual_labor_hours`);
- 0 tienen duración estimada;
- 0 tienen `diagnostic_sent_at`.

Sin eso no hay «rendimiento por horas de trabajo» ni eficiencia del flujo
(trabajo ÷ tiempo de paso).

**H5 · «Decisión cliente» mezcla dos dueños.** Va de la recepción a la
decisión, así que suma lo que tarda el taller en enviar el presupuesto y lo
que tarda el cliente en contestar. No hay un hito «presupuesto enviado».
- De 213 trabajos con aprobación desde agosto, sólo **50** pasaron por
  «Esperando aprobación».
- En esos 50, la mediana de la recepción a esa marca es 46,0 h, y de esa marca
  a la aprobación, 45,3 h.
- 17 se aprobaron a menos de 5 minutos de la recepción.

**H6 · «Ciclo total» incluye la espera de retiro del cliente** (mediana 23,7 h
calendario). Eso no es desempeño del taller: va aparte, como «listo → retiro».

**H7 · Gana el primer término.** 9 trabajos se terminaron más de una vez
(reaperturas). El retrabajo no se veía, ni como tiempo ni como tasa.

**H8 · La hora del registro no es la hora del hecho.** Son marcas de la misma
persona, del mismo estado, a menos de 3 minutos entre sí:

| Estado | Marcadas en tandas |
|---|---|
| «Finalizado» | 51 de 169 (30 %) |
| «Entregado» | 42 de 223 (19 %) |
| «Comenzar» | 25 de 127 (20 %) |

Son puestas al día, no el momento del hecho.

**H9 · Se entrega sin pasar por «lista».** De los 219 trabajos entregados
desde agosto:
- 68 (31 %) no tuvieron «Finalizado» antes de la entrega;
- 41 (19 %) no tuvieron ninguna marca de taller: ni «Comenzar», ni «En curso»,
  ni «Finalizado».

Para esos no existe la hora en que la bici quedó lista. El disparador de H1
les pone inicio y término a la hora de la entrega: «Ejecución» 0, y toda la
estadía queda como espera. En las series semanales se nota como más
entregados que listos.

### La presentación

- **Por trabajo, sin agregados.** Tres puntos de color con la cifra escondida
  en el tooltip. No había promedios, distribuciones, tendencias ni carga del
  taller: no servía para gestionar, sólo para mirar un caso.
- **La etiqueta prometía más precisión de la que había.** «Hito registrado con
  hora exacta» aparecía en los inicios inventados de H1; «Ejecución» sonaba a
  trabajo y era tiempo de paso.
- **Un tramo en curso se mostraba con el reloj de pared** («en curso · tiempo
  calendario»): un domingo sumaba como espera.

### Además, lo que cuesta hoy

La tabla ya no muestra esos tramos, pero el tablero todavía los pide para
todos los trabajos en cada carga (`_hydrateJobTimeMetrics`). Es lo mismo que
R-04 de `docs/development/AGENT_ROOT_FIX_PLAN.md`. El detalle los necesita
sólo del trabajo abierto.

## 3. Conceptos de gestión de operaciones que se usan aquí

- **Tiempo de entrega al cliente** (*lead time*): de la recepción a «lista
  para retiro». Calendario, porque es lo que vive el cliente.
- **Tiempo de respuesta del presupuesto:** de la recepción a «presupuesto
  enviado». Es del taller.
- **Tiempo de decisión:** de «presupuesto enviado» a la decisión. Es del
  cliente, y no se mezcla con el anterior.
- **Cola:** de la aprobación (o la recepción, si no pide) al inicio real.
- **Tiempo de paso en taller:** del inicio real a «lista para retiro», con sus
  esperas (repuestos, pausa) aparte.
- **Tiempo de trabajo** (*touch time*): las horas de mecánico. Sin él no hay
  rendimiento por hora ni eficiencia del flujo.
- **Espera de retiro:** de «lista» a «entregada». Es del cliente.
- **Rendimiento** (*throughput*): trabajos terminados por semana.
  **Trabajo en curso** (*WIP*): bicis en el taller. Los dos se relacionan por
  la ley de Little: en curso = rendimiento × tiempo de paso. **Rotación:**
  cuántas veces se renueva el taller en un periodo.
- **Retrabajo:** reaperturas sobre terminados.
- **Horas de taller abierto** para lo interno (capacidad, cola, paso);
  **calendario** para lo que vive el cliente.

## 4. Cómo se colecta bien

- **Ningún hito se inventa.** Un término sin inicio deja el inicio
  desconocido, o estimado con su fuente; nunca la hora del término presentada
  como exacta (H1).
- **Cada hito lleva su fuente y su confianza.** Medido (el botón en el
  momento), inferido (otra señal) o estimado (una regla).
- **El inicio real se infiere de señales que ya existen.** En orden:
  1. el cambio a «En curso»;
  2. el primer repuesto descontado del trabajo;
  3. la primera foto o nota del trabajo;
  4. lo que la revisión de Claude lee en el chat («ya la estamos
     revisando»);
  5. si «Comenzar» se marcó después de las 17:00, la apertura del día
     siguiente.

  Se prueba antes contra los trabajos reales en sombra, como manda «Riguroso,
  nunca rígido».
- **«Presupuesto enviado» es el envío real.** Desde B3 y B6 los avisos al
  cliente guardan cuándo salieron (`workshop_customer_notices.sent_at`). Antes
  no existía ese dato.
- **Horas de mecánico sin trabajo extra para el coworker.** Una estimación por
  servicio, el tiempo estándar de cada servicio del catálogo, ajustada con lo
  medido. Un registro manual que nadie llena no sirve (H4).

## 5. Lo que viene

1. **Un lienzo de Claude Design con datos reales:**
   - la sección «Métricas del taller», con los tramos de la sección 3,
     tendencias semanales, distribución y no sólo promedio, y la calidad del
     dato al lado de cada cifra;
   - el detalle de «Etapa» al pasar el mouse: desde cuándo está en la etapa,
     el tramo en horas de taller abierto y la línea de tiempo.
2. **La base:** hitos con fuente y confianza, sin inventar el inicio,
   «presupuesto enviado» desde los avisos, horas de taller abierto. Primero
   en sombra.
3. **La app:** la sección y el detalle, por bloques publicados.

## 6. Cómo se midió (2026-12-09)

Sólo lectura, `scripts/db/query.sh production`, filtrando `tenant_id`:

- los caminos y tiempos entre estados, sobre `mechanic_job_stage_moves`:
  primer «Finalizado» por trabajo, marcas previas, `lead()` al estado
  siguiente;
- las horas con el taller abierto: la suma, por día, del cruce de cada tramo
  con el horario de `business_hours_json`;
- el inicio inventado: `started_at` a menos de 2 minutos del primer
  «Finalizado» en trabajos sin «Comenzar» ni «En curso».

## 7. Registro

- 2026-12-09 · Auditoría de «Flujo» (este archivo, secciones 1 a 4), pedida
  por el dueño. Ningún cambio en la base ni en la app todavía.
