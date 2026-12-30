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

### Con la regla nueva (2026-12-09, tarde)

Las cifras de arriba incluían los trabajos de prueba (15 en total). Sin
ellos, con la misma regla de la tabla «Trabajos activos»
(`workshop_active_jobs_internal_v1`), cambian así:
- H1: el inicio inventado queda en 53 de 158 terminados (34 %);
- H5: 38 de 180 aprobados pasaron por «Esperando aprobación». Los 17
  aprobados en menos de 5 minutos eran todos reales;
- los presupuestos enviados desde el 5-nov son 20, no 27. Siete pruebas
  salieron al minuto y bajaban la mediana de respuesta de 12,7 h a 7,2 h.

El camino de una bici, en horas de taller abierto, sin feriados. Son trabajos
recibidos desde el 2026-08-05; los dos tramos del presupuesto se miden desde
el 5-nov, cuando el aviso empezó a guardar su envío:

| Tramo | Dueño | Desde → hasta | Trabajos | Mediana | Mitad central |
|---|---|---|---|---|---|
| Respuesta del presupuesto | taller | recibida → presupuesto enviado | 20 | 12,7 h | 6,1–21,8 h |
| Decisión del cliente | cliente | enviado → aprobado | 14 | 3,2 h | 0,4–18,1 h |
| Cola | taller | aprobada (o recibida) → primer «En curso» | 54 | 17,5 h | 5,1–26,6 h |
| Paso en taller | taller | primer «En curso» → «Finalizado» | 45 | 5,4 h | 1,5–11,0 h |
| Espera de retiro | cliente | «Finalizado» → entregada | 146 | 7,8 h | 2,6–17,1 h |
| Recibida → lista | — | recepción → «Finalizado» | 150 | 21,0 h (3,1 días calendario) | 6,4–41,5 h |

- **Corregido el 2026-12-10 con los hitos en sombra y el calendario del
  taller (R-48).** La decisión del cliente decía 13,6 h con 15 aprobados: se
  midió con la aprobación guardada en el trabajo, que en 93 de 168 casos es
  el sello del cierre. Con el registro de aprobaciones (8 casos, casi todos
  con el botón de WhatsApp) la mediana es 0,6 h. Las 6 que el taller anotó a
  mano dan 21,9 h, porque se anotaron tarde. La cola y la espera de retiro
  cambian poco.
- **La cola pesa más que el trabajo.** Eso sí, sale del 30 % que marca «En
  curso». Con los 16 inicios estimados (un «Comenzar» desde las 17:00), la
  cola es de 14,3 h.
- **Presupuestos:** de los 20 enviados, 15 aprobados, 3 no y 2 esperando:
  el 83 % de los decididos.
- **Rendimiento:** en las 8 semanas hasta el 6-dic se entregaron 13,4 bicis
  por semana.
- **Estadía:** de recibida a entregada, mediana de 4,0 días; el 90 % antes
  de 14,4 días.
- **La estadía tiene dos grupos:** 31 de 107 bicis se van antes de 24 horas,
  y 29 entre el día 4 y el 7.
- **Lista sin marcar:** 52 de 186 entregas desde agosto (28 %) no pasaron por
  «Finalizado».

Los feriados cuentan como taller cerrado. El 18 y 19-sep, el 12-oct y el
8-dic no hubo ni un cambio de estado; el sábado 15-ago y el 31-oct sí se
trabajó. El horario de la base no los conoce (R-48).

### Los hitos en sombra (2026-12-10)

`mechanic_job_milestones_internal_v1` (20261210004300) da los hitos de cada
trabajo con la regla de la sección 4, sin inventar ninguno. Medido el
2026-12-10, con los trabajos reales recibidos desde el 5 de agosto:

| Hito o marca | Trabajos |
|---|---|
| Recibidos | 238 |
| Con «lista» | 150 |
| Entregados | 209 |
| Inicio medido («En curso») | 54 |
| Inicio estimado («Comenzar» desde las 17:00) | 16 |
| Con «lista» y sin inicio conocido | 95 de 150 |
| Inicio guardado inventado al terminar | 104 de 150 con «lista» |
| «Lista» marcada en tanda | 43 de 150 (29 %) |
| Entregados sin pasar por «lista» | 63 de 209 |
| Reabiertos después de «lista» | 10 |
| Presupuesto enviado (aviso) | 20 |
| Aprobación del registro | 13 |
| Aprobación guardada que vale | 75 |
| Aprobación guardada que es un sello del cierre | 93 |

- El inicio inventado sube de 55 a 104 porque la auditoría de la mañana
  contaba sólo los trabajos sin «Comenzar»: la regla vieja tomaba ese
  «Comenzar» como inicio. El inicio guardado de los otros 49 también es el
  del término.
- «En tanda» quiere decir que la misma persona terminó otro trabajo a menos
  de 3 minutos. La hora de «lista» de esos trabajos puede ser la hora en que
  alguien se acordó de marcarla, no la de cuando quedó lista.
- Todos los trabajos desde el 5 de agosto tienen sus cambios de estado
  registrados. Los 415 anteriores usan las horas guardadas en el trabajo.
- La función responde los 671 trabajos del taller en 0,1 s. Nadie la lee
  todavía.

### Lo que leen la app y la sección (2026-12-10)

Desde `20261210081853` tres lecturas para un empleado con sesión leen los
hitos y el calendario: el tramo de cada trabajo abierto
(`workshop_job_tramos_v1`), el detalle de un trabajo
(`workshop_job_stage_detail_v1`) y los agregados de la sección
(`workshop_operation_metrics_v1`). La regla está en la sección 4. Medido el
10-dic a las 04:45, con los trabajos reales desde el 5 de agosto:

| Tramo | Trabajos | Mediana | Mitad central |
|---|---|---|---|
| Respuesta del presupuesto | 20 | 12,7 h | 6,2–21,8 h |
| Decisión del cliente | 14 | 3,2 h | 0,4–18,1 h |
| Cola | 43 | 11,5 h | 4,8–24,1 h |
| Paso en taller | 47 | 5,4 h | 1,9–11,2 h |
| Espera de retiro | 150 | 7,8 h | 2,8–17,1 h |
| Recibida → lista | 155 | 21,4 h (3,2 días calendario) | 6,4–43,8 h |

- **La cola baja de 54 trabajos y 17,5 h a 43 y 11,5 h.** La del lienzo
  partía de la aprobación guardada en el trabajo; ahora un sello del cierre
  no es una aprobación, y un trabajo que pide presupuesto sin aprobación
  conocida queda fuera de la cola. Los demás tramos calzan con la sección
  «Con la regla nueva».
- **Presupuestos:** 20 enviados, 16 aprobados, 3 no y 1 esperando. 4 de 20
  salieron el mismo día en que llegó la bici.
- **Entregas:** 14,9 por semana en las 8 semanas completas hasta el 6-dic;
  11,8 desde agosto. El lienzo decía 13,4: contaba sólo bicis recibidas desde
  agosto, y una entrega se cuenta la semana que sale, venga de cuando venga.
- **Estadía:** mediana de 4,0 días; el 90 % antes de 13,9.
- **De dónde sale cada hito:** la aprobación se conoce en 89 de 183 (13 con
  su canal; 94 eran sellos del cierre); el inicio se midió en 47 de 155
  terminados (30 %) y se infiere en 10; 104 tienen guardado el inicio del
  término; 150 de 216 entregas pasaron por «lista»; 43 de 155 «lista» se
  marcaron en tanda.
- **Los 20 trabajos abiertos, por tramo:** 9 por diagnosticar, 1 por enviar
  presupuesto, 1 con el cliente, 3 en cola, 1 en curso (inferido), 2 en
  pausa y 3 por retirar. Siete de los «por diagnosticar» llevan entre 80 y
  1.550 horas de taller: trabajos en «Pendiente» desde abril, julio, octubre
  y noviembre. PG-00673 se aprobó con el registro el 8-nov y sigue en
  «Esperando aprobación»: la celda lo dice como cola, 207 h.
- Sin contar el viaje (~0,2 s), la celda de los trabajos abiertos tarda unos
  0,05 s en la base; el detalle de un trabajo, unos 0,03 s; la sección
  completa, unos 0,2 s.

### Además, lo que cuesta

Hasta esta versión el tablero pedía los tiempos de todos los trabajos en cada
carga (`_hydrateJobTimeMetrics`, `get_mechanic_job_time_metrics`), aunque la
tabla ya no los mostraba: R-04 de `docs/development/AGENT_ROOT_FIX_PLAN.md`.
Con la sección, pide una vez por carga el tramo de los trabajos que tiene
(`_hydrateJobTramos`); con más de 50, sin ids, y `workshop_job_tramos_v1`
responde sólo los abiertos (20 de 671). El detalle se pide sólo del trabajo
que se abre o se pasa el mouse, y se recuerda un minuto.
`get_mechanic_job_time_metrics` se queda sin lector en la app nueva; se
borra de la base cuando Mac, Windows y Android tengan esa versión.

### El presupuesto en sombra (2026-12-18)

Mide qué podía proponer el ERP antes de que una persona armara el presupuesto
(`20261218200000`, `quote_shadow_week_internal`). Hay una foto por bici en tres
momentos: al recibirla, con su primera línea y al primer envío. Las tres se
comparan con el mismo primer presupuesto enviado.

- **Diagnóstico independiente / simultáneo / sin diagnóstico:** si la hoja
  decía algo de alguna pieza en una transacción **anterior** a la primera
  línea, si se escribió junto con las líneas (el servicio guiado la llena al
  configurar el servicio) o si no había nada.
- **Propuestas, decisiones, resueltas, sobrantes:** lo que piden la hoja y el
  cliente con las reglas de «Hoy». «Revisar» o el diagnóstico completo es una
  decisión, no una línea. Una propuesta está resuelta si el presupuesto la
  trae, según las mismas reglas.
- **Líneas, anticipadas, por decisión, faltaron, pesos que faltaron:** cada
  línea del presupuesto con parte conocida, si alguna propuesta de la misma
  parte y tipo la anticipaba, o sólo una decisión de esa parte. Frenos y
  neumáticos se cuentan aparte. Las líneas sin parte («Mecánica básica») van
  como no clasificadas.
- **Con evidencia:** líneas cuya parte estaba pedida o mirada en la hoja de
  ese momento. En la foto de la primera línea es el indicador adelantado: qué
  parte de lo que se cobró tenía algo anotado antes de escribir líneas.

Línea base medida a mano el 18-dic, con 32 presupuestos enviados desde el
8-nov y la hoja actual (la foto real parte ese día):
- La hoja y lo pedido anticipan el 39 % de lo presupuestado, y el 57 % de lo
  que proponen se presupuesta.
- De lo que faltó, el 4 % estaba anotado y la regla no lo leyó, el 10 %
  apareció al configurar el servicio y el 86 % no estaba en ningún lado.
- Lo que más faltó fue la limpieza, el centrado y la regulación, junto con la
  cadena y los piñones. Son observaciones que no se anotan: sucia, desviada,
  frena poco, gastada.
- La costumbre no las explica. Por tipo de pedido, ningún servicio pasa del
  57 % de los trabajos (frenos en un pedido completo); la limpieza llega al
  41 %.
- Si esas observaciones se hubieran anotado, las reglas de hoy proponen todas
  las omisiones (68 contando cada lado), sin agregar ninguna línea de más.
  Para eso cada bici necesitaba en promedio 2,3 observaciones, con un máximo
  de 5, y 24 de los 32 trabajos necesitaban alguna.
- Seis preguntas cubren el 96 %: ruedas (16), frenos (15), transmisión sucia
  (12), cadena medida (10), piñones (6) y cambios (6). Neumáticos y mazas
  suman 3. Es el contenido de la revisión rápida antes de la primera línea.

La cifra que importa sigue siendo cuántos presupuestos salen sin la persona
que los arma. Ésta dice dónde se pierde lo que haría falta para eso.

Primera lectura, el 2026-12-28, con los cinco presupuestos enviados desde el 18:
las propuestas anticiparon 7 de 12 líneas (58 %, contra 39 % de la línea base) y las
diez que hizo se presupuestaron. Lo que no vio suma $38.000 de $104.000. Son cinco
presupuestos: sirve para saber que anda, no para comparar. Se repite a fines de enero.

### Qué cabe hoy (2026-12-29, prendido el 2026-12-30)

Se pidió ver «el día por hora» de cada persona. Se midió antes de dibujarlo, con
las 137 bicis que quedaron listas en 90 días y las 82 con su «En curso» en 150:

- **Una hora no se puede decir.** Aun sabiendo cuándo parte un trabajo, el
  cálculo se equivoca en 2,9 horas de mediana, y 16 de 82 caen dentro de una.
  Ni la mano de obra ni las horas de la gente lo explican (0,31 y 0,19 de
  correlación por día). La colación no se marca, así que tampoco se conoce.
- **Tampoco cuál sale.** Que una bici esté en la lista de la mañana casi no dice
  si se termina ese día: 32 % contra 22 %.
- **Tampoco por persona.** Hasta el 26 de diciembre todas las «lista» las marcó
  la misma cuenta, y ningún trabajo tenía a alguien asignado.
- **Cuántas, sí.** Desde una hora hasta cerrar, con cuánta gente hay, el número
  se repite. Aprendido con 50 días y probado en los 24 siguientes: «cabe»
  acertó 83 de cada 100, y «no cabe», 90.
- **El tamaño manda cuando queda poco.** Con menos de cinco horas por delante,
  un trabajo del quinto con más mano de obra, o de ocho líneas o más, quedó
  listo el mismo día en 6 de 27.

`workshop_day_fit_internal(taller, hora)` (`20261231222000`) mira los días
abiertos de los últimos tres meses en el momento en que les quedaba lo mismo que
a hoy, y cuenta cuántas quedaron listas de ahí al cierre: con una persona o con
dos o más, y con todos los días si hay menos de 15 así. Se calcula al leerlo, así
que aprende solo. Cuenta sólo la primera vez que un trabajo quedó listo; un día
en que nadie marcó no cuenta.

La app no muestra porcentajes ni horas por trabajo. Al tocar a quien está, en el
equipo de «Hoy», dice cuántas alcanzan («1 o 2»: las que salen en 60 de cada 100
días así, y hasta las que salen en más de 20), y parte la lista en las que
alcanzan y las que no, en el orden de «Hoy». La cuenta es del taller entero: la
que tiene otra persona también ocupa el día. La que no alcanza se deja para el
próximo día abierto, y al cliente se le deja escrito el aviso sin fecha: lo manda
una persona.

**Quién está no siempre se sabe.** La entrada se suele escribir al cerrar: a las
12:30 nadie había marcado en 21 de 76 días, y en 18 de esos había una persona
(medido el 2026-12-30, el primer día prendido: había dos bicis por terminar y no
le salía a nadie). Por eso, mientras no marque nadie, cuenta quien tiene su turno
a esa hora (`TodayTeam.countsOn`), y su cara dice «sin marcar». Al cálculo no se
le supone gente: sin marcas usa todos los días, que es lo que de verdad se sabe.

Lo prende `company_settings.today_day_fit_mode` = `on`. Pruebas:
`how_many_bikes_fit_today.sql`, `today_day_fit_test.dart` y
`today_person_day_test.dart`.

**Para poder decir una hora** faltan dos datos que hoy no existen: quién hace
cada trabajo (desde el 26 de diciembre «Hoy» ya lo reparte) y desde y hasta
cuándo lo tuvo en las manos. Con unas semanas de lo primero se vuelve a medir.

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
- **El inicio real: medido sólo con «En curso».** Corrige lo que este archivo
  decía en la mañana del 2026-12-09, que daba cinco señales. Medido esa
  noche, tres no existen en los datos:
  - El repuesto descontado no sirve: el stock se descuenta con la factura, y
    ningún movimiento de `stock_movements` apunta al trabajo. Los 1.012
    «repuestos agregados» de `mechanic_job_timeline` son del presupuesto, no
    del inicio.
  - Tampoco las fotos ni las notas. En el historial sólo hay 48
    «diagnóstico agregado».
  - La revisión de los chats todavía no deja una señal propia: tiene 15
    acciones (tareas, aprobaciones y plazos).
    `chat_review_job_started_internal` sólo pregunta si un trabajo ya
    empezó.

  Queda así:
  1. el primer «En curso» es el inicio medido;
  2. un «Comenzar» marcado después de las 17:00 da un inicio estimado en la
     apertura siguiente;
  3. sin eso, el inicio es desconocido.

  El tramo interno principal es «En el taller», de la aprobación a «lista».
  La cola y el paso se separan sólo donde hay «En curso».
- **El inicio inventado no se borra de golpe.** Lo leen 17 funciones de la
  base, entre ellas:
  - el tablero de Inicio del dueño (`get_strategic_dashboard_metrics`): desde
    el 2026-12-17 ya no, lee el resultado de esta sección (`20261217220000`);
  - los recordatorios, cuando miran si «el trabajo no entró al taller»
    (`workshop_notice_reminders_due_internal`).

  Primero van los hitos nuevos en sombra, en una función que nadie usa. Se
  comparan con los trabajos reales. Después se cambia cada lector, uno por
  uno, con el dueño al tanto de lo que cambia en su Inicio. Lo manda
  «Riguroso, nunca rígido».
- **«Presupuesto enviado» es el envío real.** Desde B3 y B6 los avisos al
  cliente guardan cuándo salieron (`workshop_customer_notices.sent_at`). Antes
  no existía ese dato.
- **«Aprobado» es la decisión del cliente, no un sello.** Medido el
  2026-12-10 con los trabajos reales desde agosto. De las 168 aprobaciones
  guardadas en el trabajo sin registro:
  - 93 se marcaron a menos de 2 minutos de «lista» o de la entrega. 70 son
    la conversión del presupuesto al cerrar y 23, la marca de quien cerró.
    Son sellos: la decisión queda desconocida;
  - 75 se anotaron antes del cierre, 47 de ellas como conversión del
    presupuesto (PG-00718: el viernes 4 a las 19:15, con la bici todavía en
    el taller). Es cuando el taller anotó el sí, y valen.

  Primero vale el registro de aprobaciones (`mechanic_job_approvals`, desde
  noviembre, con su canal). La primera versión de los hitos (20261210004300)
  dejaba desconocida también toda conversión; la corrigió 20261210021700.
- **Horas de mecánico sin trabajo extra para el coworker.** Una estimación por
  servicio, el tiempo estándar de cada servicio del catálogo, ajustada con lo
  medido. Un registro manual que nadie llena no sirve (H4).
- **Los trabajos de prueba no entran.** Se usa la misma regla de la tabla
  «Trabajos activos», que desde el 2026-12-10 es una sola función de la base
  (`mechanic_job_is_test_fixture_internal`). Siete presupuestos de prueba, enviados al minuto, bajaban
  a la mitad la mediana de respuesta.
- **Un solo calendario del taller, con sus feriados** (R-48). Lo leen las
  métricas y la pasada de los avisos.

- **Los tramos de un trabajo (2026-12-10).** Salen de los hitos, no del
  estado que marcó el coworker. El estado sólo dice si la bici ya está lista
  o cerrada, y si está en pausa. Los tramos van sin huecos ni cruces:

  | Tramo | Desde → hasta | De quién |
  |---|---|---|
  | Respuesta | recibida → presupuesto enviado | taller |
  | Decisión | enviado → aprobado | cliente |
  | Con el cliente | enviado, todavía sin respuesta | cliente |
  | Sin repartir | recibida (o enviado) → aprobado, sin envío o sin hora de la decisión | los dos |
  | Por diagnosticar | recibida, en «Recepción» | taller |
  | Por enviar presupuesto | recibida, pide presupuesto y no salió | taller |
  | Cola | aprobado (o recibida, si no pide) → inicio | taller |
  | En curso | inicio → lista; el inicio estimado lo hereda | taller |
  | En el taller | aprobado → lista, sin inicio conocido | taller |
  | Pausa | «En pausa» o «Repuestos» | taller |
  | Por retirar | lista → entregada | cliente |

  - Pide presupuesto: un trabajo de cotización, o uno con presupuesto enviado
    o con aprobación.
  - Una pausa se saca de los tramos del taller; de los del cliente, no.
  - Un trabajo que vuelve de «lista» al taller sigue en curso (retrabajo)
    desde que volvió.
  - Cerrado es la etapa cerrada o, como `isMechanicJobCurrentlyDelivered`
    de la app, el estado en texto «Entregado» o «Cancelado». PG-00005 (2025)
    tiene el estado en texto «Entregado» y el nuevo en «Terminado».
  - Las pausas van por el código del estado (`EN_PAUSA`,
    `ESPERANDO_REPUESTOS`), como «Comenzar» en los hitos. Un estado de pausa
    propio de otro taller no cuenta hasta que el estado tenga esa marca.
- **Cada cifra cuenta cuando termina.** Un tramo entra en la ventana cuando
  termina; una entrega, la semana en que sale; un presupuesto, la semana en
  que se envía, con lo que pasó después con ese presupuesto (aprobado: tiene
  aprobación, o el trabajo siguió; no aprobado: se cerró o se rechazó;
  esperando: lo demás).
- **La sección elige la ventana, y la ventana mueve todo.** «8 semanas» son
  las ocho completas y la que va (desde su lunes), «Mes» los últimos 30
  días y «Desde <mes>» todo lo registrado, que es como abre. «El mismo día»
  de un presupuesto es el mismo día del calendario en Chile, no menos de 24
  horas. En un teléfono, una serie de semanas con barras de menos de 24 px
  deja la cifra de cada barra al eje y al promedio, y rotula una semana de
  cada tanto; las clases de un histograma se rotulan siempre todas.

## 5. Lo que viene

1. **Un lienzo de Claude Design con datos reales.** Hecho el 2026-12-09, con
   dos tableros nuevos en «Ciclo del trabajo, rediseñado», bajo el título
   «Métricas de operación del taller»:
   - «Métricas del taller»: el camino de una bici por tramo y dueño, las
     entregas por semana, cuánto se queda una bici, los presupuestos por
     semana, cuánto tarda en salir el presupuesto y de dónde sale cada hito;
   - «Etapa, al pasar el mouse»: la celda suma el tramo y sus horas, y el
     detalle muestra cada hito con su hora y su fuente. Los ejemplos son
     PG-00744, que esperó su presupuesto diciendo «Comenzar», y PG-00718, con
     un inicio inferido y el feriado. Desde el 2026-12-15 «Etapa» son las
     fases del trabajo, con sus pasos al pasar el mouse: las horas siguen
     bajo la línea, y el detalle de los hitos se ve al abrir el trabajo
     («Tiempos del trabajo») y en la tarjeta abierta del teléfono;
   - «En el teléfono, el mismo tramo»: la tarjeta dice el tramo, y al abrirla
     salen los hitos. Hoy, al abrir una tarjeta del teléfono, todavía sale
     «Espera · Ejecución · Ciclo» con las reglas de «Flujo»
     (`_buildMobileTimeSummary`). Para PG-00744 decía «Ejecución 5d 1h» el
     mismo día en que recién se aprobó su presupuesto.
2. **La base:** hitos con fuente y confianza, sin inventar el inicio,
   «presupuesto enviado» desde los avisos, horas de taller abierto. Primero
   en sombra. Hecho el 2026-12-10: los hitos en
   `mechanic_job_milestones_internal_v1` (sección 2, «Los hitos en sombra»)
   y las horas abiertas en `workshop_open_hours_internal` (R-48). Las
   lecturas de la app, el 2026-12-10 (`20261210081853`, sección 2, «Lo que
   leen la app y la sección»). Falta cambiar uno por uno los 17 lectores del
   inicio guardado.
3. **La app:** la sección y el detalle, por bloques publicados. Con el
   tramo nuevo se va la línea vieja del teléfono, y el tablero deja de pedir
   los tiempos de todos los trabajos en cada carga (R-04): el detalle los pide
   del trabajo que se abre. Construida el 2026-12-10: la sección
   (`/taller/metricas`, «Métricas» en el menú del taller, después de
   Calendario), el tramo en la celda «Etapa» con su tarjeta al pasar el
   mouse, la tarjeta del teléfono y «Tiempos del trabajo» del detalle. Al
   construirla, el lienzo se igualó a lo construido: las cifras de ese día,
   «Terminado» (el nombre del estado en el taller, no «Finalizado»), la
   ventana que mueve todos los gráficos, los presupuestos por semana contados
   por la semana en que salieron, cada duración en el hito donde termina su
   tramo, y un tablero nuevo, «Métricas del taller, en el teléfono».

## 6. Cómo se midió (2026-12-09)

Sólo lectura, `scripts/db/query.sh production`, filtrando `tenant_id`:

- los caminos y tiempos entre estados, sobre `mechanic_job_stage_moves`:
  primer «Finalizado» por trabajo, marcas previas, `lead()` al estado
  siguiente;
- las horas con el taller abierto: la suma, por día, del cruce de cada tramo
  con el horario de `business_hours_json`;
- el inicio inventado: `started_at` a menos de 2 minutos del primer
  «Finalizado» en trabajos sin «Comenzar» ni «En curso».

**La hora de antes del 22 de julio de 2026 está corrida** (medido el 2026-12-16).
Los trabajos de marzo a julio figuran creados entre las 07:00 y las 15:00 de
Chile; desde agosto, entre las 10:30 y las 19:30, que es el horario del taller.
La app guardaba la hora local como si fuera UTC, tres o cuatro horas antes de lo
que fue. El día está bien y las duraciones también, porque los dos extremos se
corren igual; lo que no sirve es preguntar **a qué hora** pasó algo. Un corte por
hora parte el 22 de julio, y lo anterior va a «Sin hora» (`business_cut_internal`).

## 7. Registro

- 2026-12-09 · Auditoría de «Flujo» (este archivo, secciones 1 a 4), pedida
  por el dueño. Ningún cambio en la base ni en la app todavía.
- 2026-12-09, tarde · El lienzo de la sección 5 y «Con la regla nueva»
  (sección 2): las cifras sin trabajos de prueba y sin feriados. Sólo
  lectura.
- 2026-12-10 · Los hitos en sombra (R-47, 20261210004300 y la aprobación en
  20261210021700) y la regla de «trabajo de prueba» en una sola función de
  la base. La última comprobación de
  `verify_mechanic_job_milestones_in_shadow.sql` (`no_approval_from_a_stamp`)
  quedó reemplazada por la de 20261210021700 y ahora falla a propósito: una
  conversión anotada antes del cierre sí vale. La tabla de trabajos
  activos responde lo mismo que antes, comprobado fila por fila en la
  migración. Lo que ve el taller no cambia.
- 2026-12-10, madrugada · Las lecturas de la app (`20261210081853`): el
  tramo de cada trabajo abierto, el detalle de un trabajo y los agregados de
  la sección. Ensayadas en `begin … rollback` contra producción y aplicadas a
  las 04:50 con su read-back. Nadie las lee todavía.
- 2026-12-10, mañana · La app lee las tres lecturas: la sección «Métricas
  del taller», el tramo en la celda «Etapa» con su tarjeta al pasar el
  mouse, la tarjeta del teléfono y «Tiempos del trabajo». El tablero deja de
  pedir los tiempos de todos los trabajos (R-04). Se publica con la palabra
  del dueño.
- 2026-12-10, mañana · Capturas reales en la app de prueba, escritorio y
  teléfono, claro y oscuro, con el código del worktree copiado al checkout
  compartido. Destaparon tres cosas que las pruebas no veían: la tarjeta de
  «Etapa» se cortaba abajo con el zoom de la ventana, la columna perdía las
  horas en nombres largos y «Con el cliente · Con el cliente 1,7 h» repetía
  la etapa; y en la sección, la cifra de las tarjetas se cortaba a la mitad
  de su texto. Corregidas, cada una con su prueba. Con datos de ese día,
  PG-00414 lleva 701 horas de taller esperando que la retiren.
- 2026-12-18 · El presupuesto en sombra (`20261218200000`, sección 2): las
  tres fotos de cada bici recibida desde ese día y su comparación con el
  primer presupuesto enviado. Revisado con GPT antes de construirlo: separar
  la decisión de la línea, congelar las entradas y las líneas reales, contar
  los fallos y elegir la hoja de una transacción anterior. Nada se muestra.

- 2026-12-29 · Qué cabe hoy (`20261231222000`, sección 2): se midió si se podía
  decir a qué hora queda lista una bici, y no; cuántas alcanzan, sí. Apagado.

<!-- Vino del Master Schema el 2026-12-22. -->

## Strategic workshop KPI read model (2026-07-17)

The dashboard consumes one tenant-scoped database read model,
`get_strategic_dashboard_metrics(start, end)`. It does not copy workshop truth
into a reporting table and it does not infer missing historical events. Every
ratio returns its sample or coverage so the UI can render `sin muestra` rather
than a false zero.

Until 2026-12-10 the workshop table and every shared job-detail host consumed
a second read-only projection, `get_mechanic_job_time_metrics(job_ids)`. Since
then they read the tramos of the shadow milestones (below), only for the open
jobs and, in detail, only for the job that is opened (R-04); the function stays
in the base while apps installed before that version still call it. It resolves the earliest
credible start and completion from recorded timestamps or the historical
status bitácora and stops the full cycle only at the first append-only delivery
event. Every milestone carries its source and quality flags. This is
non-destructive reconstruction: it never backfills `started_at`, `completed_at`
or `delivered_at`, never uses reception as a fake workshop start, and never
turns `diagnosis_added` into proof that a diagnostic was sent. A terminal job
without enough evidence remains `Sin dato`; a later reopened job still exposes
its first delivery.

### Milestone capture and the status-transition ledger (2026-08-05)

Reconstruction was honest but starved: the `job_statuses` semantic flags
(`triggers_start`, `triggers_completion`, `triggers_delivery`) were stored and
edited in the statuses admin UI yet **nothing executed `triggers_start`** —
`started_at` sat at 49% coverage, `completed_at` at 11%, and the only durable
transition evidence was a name-based timeline entry plus a self-overwriting
`status_updated_at`. Delivery alone had the correct shape (semantic resolver +
immutable `mechanic_job_delivery_events` + server-side capture). Migration
`20260805210000` completes that pattern for the whole lifecycle:

- `mechanic_job_resolves_start(status, status_id)` mirrors the delivery and
  completion resolvers (flag first, canonical code fallback, legacy
  `EN_CURSO` text).
- `normalize_mechanic_job_lifecycle_timestamps()` (the BEFORE lifecycle guard)
  now also stamps `started_at`, first-wins and never cleared: moving to
  `En Pausa` or `REPUESTOS` does not un-start a job, and reaching a
  completion or delivery status implies a start even when nobody passed
  through `En Curso`. Delivery keeps its existing clear-on-reopen semantics;
  completion keeps first-wins. The one exception is «Deshacer»
  (20261222040000): the job gets back the dates it had before the undone move.
- `mechanic_job_status_transitions` is the append-only ledger: every status
  write from every writer (form, table quick-change, POS, future automations)
  records from/to status, **phase and flags frozen at the moment of the
  change** (renaming a status later cannot rewrite history), the acting
  `auth.uid()` and a `clock_timestamp()`. The only writer is the AFTER trigger
  (`security definer`); clients hold a tenant-scoped SELECT policy and no
  insert/update/delete path. Jobs with text-only statuses (no `status_id`)
  still record with `false` flags and a null phase.
- Per-status residence time — the diff between consecutive ledger rows —
  becomes computable from the ledger's first day forward. This is the data
  source for bottleneck analysis (time sitting in `Presupuesto`,
  `REPUESTOS`, `Contactar`…) that the Flujo column and dashboard could never
  derive from a mutable `status_updated_at`. History before 2026-08-05 stays
  under non-destructive reconstruction; the ledger is never backfilled.

The operational clocks remain deliberately distinct:

- business open hours come from the database-backed
  `website_settings.business_hours_json` week in the tenant's zone, minus the
  days the workshop calendar closes (`workshop_calendar_days`, R-48,
  20261209214700). `workshop_open_hours_internal(tenant, from, to)` is the one
  function that counts them, and `workshop_open_periods_internal` lists the
  open shifts day by day;
- mechanic attendance person-hours come from `attendances`, limited to active
  employees whose job title begins with `Mecánico`;
- productive hours come only from the nullable
  `mechanic_jobs.actual_labor_hours` entered on the canonical routed/embedded
  job form. Historical nulls are preserved and are not replaced with status
  elapsed time;
- lifecycle cycle time continues to use the canonical proposal decision,
  started/completed fields and first immutable delivery event. Time in the
  process includes waiting; it is not presented as technician labor;
- the milestones with their source, in shadow (R-47, 20261210004300):
  `mechanic_job_milestones_internal_v1(tenant, job_ids)` reads them from the
  ledger, the sent customer notices and `mechanic_job_approvals`, and invents
  none. The start is the first `En Curso` before ready (measured) or, after a
  `COMENZAR` marked from 17:00 and already approved, the next open shift of
  the workshop calendar (estimated); otherwise unknown. Ready and delivered
  are the first status with the completion or delivery flag. The stored
  `started_at` (filled at completion when nobody passed through `En Curso`)
  and the stored `approved_at` come back apart as legacy values; a stored
  approval within 2 minutes of ready or delivery is the closing stamp, not
  the customer's decision, and the milestone leaves it unknown
  (20261210021700). Its readers (20261210081853):
  `mechanic_job_tramos_internal_v1` cuts each job into contiguous tramos
  (respuesta, decisión, con el cliente, sin repartir, por diagnosticar, por
  enviar presupuesto, cola, en curso, en el taller, pausa, por retirar), each
  with its owner (taller, cliente or both), open-shop hours and source, pauses
  cut out of the workshop's time; `workshop_job_tramos_v1(job_ids)` gives the
  running tramo of each open job to «Estado ▾ → Pasos del trabajo» in the
  table and phone card, `workshop_job_stage_detail_v1(job)` the milestones
  of one job to the expanded phone card and «Tiempos del trabajo», and
  `workshop_operation_metrics_v1(from, to)` the aggregates to
  `/taller/metricas`. The three take the tenant from the session
  (`user_tenant_id`), refuse anything but an employee session and carry no
  money; the rules and the live figures are in
  `docs/architecture/metricas-de-operacion-del-taller.md`. The 17 readers of
  `started_at` are unchanged until each one is compared and moved. The test-job rule of the
  database is `mechanic_job_is_test_fixture_internal`
  (`mechanicJobMatchesTestFixture`), read by it and by
  `workshop_active_jobs_internal_v1`.

`actual_labor_hours` is an operational total only. It does not post payroll,
revenue, tax, accounting or inventory, and it remains editable as an
operational field even when a linked invoice has payment evidence. Estimated
and real hours are entered together under `Recepción y compromiso` so future
estimate accuracy and productive utilization have an explicit source.

Economic classification is line-based:

- service lines are those explicitly marked with `is_service=true` or
  `item_type=service` and represent the work delivered by the mechanic;
- product/repuesto/accesorio lines require an explicit false service flag or a
  product-like `item_type`;
- a line without either piece of evidence remains `Sin clasificar`, contributes
  to the total and classification-coverage denominator, and is never silently
  counted as a product or service;
- tax-included invoices allocate their authoritative net amount across lines
  before comparing categories;
- product gross margin uses the historical `cost` snapshot stored on each
  invoice line and reports cost coverage. Missing-cost lines are excluded from
  the margin instead of being treated as free inventory;
- service contribution is workshop service sales minus mechanic cost. Mechanic
  cost prefers included `payroll_voucher_lines`, separates paid and pending
  payroll, and falls back to attendance multiplied by the configured employee
  hourly rate only when no payroll line covers the period. This is explicitly
  a labor contribution, not net business profit: products, IVA, general
  expenses and owner compensation remain outside it.

The capacity KPI therefore compares three different denominators without
collapsing them: store clock-hours, mechanic person-hours and job labor-hours.
Per-mechanic attribution is shown only when `mechanic_jobs.assigned_to` actually
links to an active mechanic; otherwise the dashboard labels the result as a
team-level reading.

Expense accrual/payment journals share the same tenant boundary as the source
expense. The legacy-compatible UUID entry points keep their public names, but
only `rebuild_expense_journal_entry` and `recalculate_expense_totals` are
executable by an authenticated client; both first prove the expense belongs to
`user_tenant_id()` and return the same access-denied result for a missing or
foreign UUID. The four create/delete
compatibility names are service/trigger-only, and the retained accounting
implementations, four untraced helpers and tenant assertion helper are
owner-only. Journal replacement/deletion scopes a mutable `expense_number` by
tenant and uses the immutable expense UUID/source-document identity for cleanup
after source deletion. Trigger-driven
cleanup may finish after an `expense_payments` source row has already been
deleted; this narrow trigger exception grants no direct employee mutation path.
Deleting a parent expense is also safe when it still owns live payments: the
payment row trigger proves `OLD.tenant_id`, skips total recalculation only after
the exact parent has disappeared, and removes the UUID-linked payment journal
through an owner-only implementation. This convergence is recorded by
`20260719217000_finalize_expense_journal_rpc_hardening.sql`; the fresh version
is deliberate because an earlier production migration record existed before
the final RPC/ACL state had converged.
