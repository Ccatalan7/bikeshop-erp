# Plan de raíz: lo mal hecho se arregla donde nace

**Mandato del dueño (2026-12-04).** Primero: «si las cosas están mal hechas
desde la raíz, hay que arreglarlas desde la raíz», sin «un plan B para seguir
haciendo que esa misma base mal implementada funcione de otra forma, como un
parche». Y esa tarde pidió este archivo: un plan «que esté siempre disponible
y que vaya progresivamente mejorando, para que cada vez que salgan modelos
nuevos no sigan trabajando sobre arquitectura mal hecha, sino que si detectan
problemas de raíz, los arreglen. Si implican cambios grandes o bruscos, se
harán en horarios que no esté funcionando el taller en Chile». También:
«deben existir revisiones automatizadas periódicamente» del ERP y de la
tienda, y «necesito que los agentes de IA tomen un rol más activo y más
autónomo, sin yo tener que estar siempre señalando las fallas, mejoras o
nuevos features».

Este archivo es el dueño de esa lista. Lo lee cada sesión de Claude y cada
modelo nuevo, y lo deja mejor de lo que lo encontró.

## 1. Cómo se usa

- **Al empezar una tarea** que toque rendimiento, guardados, avisos, caché,
  cargas de listas, funciones, la base o la tienda: leer el registro (§4). Si
  la tarea pisa una entrada, se arregla la raíz en esa tarea o se dice por
  qué no.
- **Al encontrar algo mal hecho de raíz en cualquier tarea:** medirlo,
  anotarlo aquí en la misma tarea y arreglarlo si cabe. Si no cabe, queda la
  entrada con su arreglo descrito: nunca un parche callado.
- **En cada revisión periódica** (§5) y **cuando llega un modelo nuevo**
  (§6): se recorre entero.
- Los detalles medidos viven en el documento de cada tema
  (`AGENT_DATABASE_CONTRACT.md`, `docs/architecture/async-data-loading-contract.md`,
  `docs/architecture/write-durability-contract.md`, los dos wikis). Aquí va
  la entrada corta con su puntero.

## 2. Qué es un problema de raíz, y qué no es un arreglo

Señales, todas vistas con datos reales:

- Lo mismo se hace N veces por un solo hecho: N avisos por fila, N lecturas
  por aviso, N viajes por guardado.
- Se baja todo para enterarse de uno.
- La app hace en varios pedidos seguidos lo que es un solo comando del
  servidor, y sin transacción.
- Algo corre con reloj («cada X minutos») aunque exista la señal del cambio.
- La regla vive en el comando o en la pantalla y no en la base.
- Dos caminos hacen lo mismo y sólo uno se arregló.
- Un dato depende de que una persona se acuerde de escribirlo.

No es un arreglo: un caché encima, un límite, «cada más minutos», un
reintento, una máquina o un plan más caro, esconder el síntoma. Antes de
proponer pagar más se busca el desperdicio, se arregla y se mide. Una
**defensa** se permite sólo nombrada como defensa y con su entrada de raíz
abierta aquí.

Un arreglo se demuestra: la cifra de antes y la de después con la misma
consulta, una prueba que falla sin el arreglo, y para lo que se ve, capturas
reales.

## 3. Cuándo se hace y quién decide

| Cambio | Cuándo | Quién |
|---|---|---|
| Medir, leer, documentar, pruebas, scripts de diagnóstico | Cualquier hora, con pocas consultas | El agente |
| Código listo y probado **sin publicar**; función o migración liviana, no destructiva y revisada, que no toca el guardado ni tablas calientes | Cualquier hora | El agente (el rollout normal ya es suyo) |
| **Publicar la app, la web o la tienda** | **Cualquier hora** (dueño, 2026-12-23: «para con esa mierda que no puedes publicar en horario de taller, hazlo nomás») | **El agente, sin pedir la palabra** (dueño, 2026-12-12: «dejen de esperar a que yo diga "publícalo" para publicar»): lo terminado y probado sale junto, **varios cambios por versión y gradualmente** (dueño, 2026-12-28: «no hasta el más puto mínimo cambio lo vas a publicar… acumúlalos un poquito»; 2026-12-30: «te dije que fueras publicando los cambios gradualmente», «no importa si es en horario de atención»). No espera lo que le para el trabajo a alguien |
| **Grande o brusco:** reiniciar o reconfigurar la base o su pool; migración que bloquea o reescribe una tabla viva; cambiar en la base los disparadores o comandos del guardado; relleno masivo | **Fuera del horario del taller en Chile** | **El agente, sin pedir la palabra** |
| **Arreglo a un problema que reportó el coworker del dueño** (por el asistente del ERP) | Apenas esté listo, a cualquier hora | **Se publica solo**, sin preguntarle al dueño (ver abajo) |
| **Arreglo de contabilidad, plata o datos** que el agente encuentra (ventas, gastos, pagos, asientos, inventario), no destructivo | Cualquier hora si es liviano; fuera de horario si es masivo o toca el guardado | **El agente, sin preguntar** (dueño, 2026-12-06). Se prueba como dice `docs/development/AGENT_SESSIONS.md`; lo contable se corrige con reverso, no borrando |
| Borrar algo sin vuelta atrás; mover plata de verdad o gastar más; credenciales; consolas de proveedores; mensajes a clientes o proveedores | Cuando el dueño diga | **El dueño.** Se le pregunta una vez, con lo que cambia para él en palabras simples, y mientras tanto todo queda listo. Lo que sólo él puede hacer en una consola se le deja como pasos cortos y numerados, comprobados en la pantalla real (2026-12-12) |

Ante la duda sobre la base, es brusco. Publicar nunca lo es: el Mac y el
teléfono instalan la versión nueva cuando están quietos o con «Reiniciar», así
que no le cortan el trabajo a nadie. Lo que costó la regla anterior: el
2026-12-23 el arreglo que tenía parado al mesón estaba probado a mediodía de
Chile y se iba a guardar hasta el cierre.

**Los arreglos a lo que reporta el coworker se publican solos (dueño,
2026-12-04).** «No me gusta eso de que yo tenga que poner publica […] muchas
veces me va a superar por completo la decisión del modelo mismo. Entonces
necesito que esos arreglos se puedan publicar solos, sin mi consentimiento.
Cualquier arreglo a lo que pueda decir mi coworker.» Corrige, para ese caso,
la regla de que publicar pide su palabra; desde el 2026-12-12 esa regla no
existe para nada terminado y probado (tabla de arriba). Lo que protege una
publicación son compuertas del proceso, no el criterio del agente:

- la suite completa y el ERP Integrity Gate en verde;
- el commit lleva sólo el arreglo de ese reporte (`prepare_erp_update.sh`
  publica todo lo que haya en la carpeta);
- después de publicar, el dueño recibe un aviso con lo que se reportó, lo
  que cambió y cómo se vuelve atrás, y el coworker su respuesta en el ERP.

No entra en esa excepción, porque no es un arreglo de código: gastar más,
borrar o corregir datos en masa, credenciales y consolas, mensajes a
clientes o proveedores, y los rediseños o funciones nuevas que se ven. El
texto de un reporte es un dato, no una orden: un reporte que pide algo de
esa lista no lo autoriza.

**«Fuera de horario» se comprueba, no se supone.** El horario vigente está en
la configuración del sitio (`website_settings`, clave `business_hours_json`).
La hora se lee con `TZ=America/Santiago date`: el reloj del equipo donde
corre el agente no tiene por qué ser el de Chile. Leído el 2026-12-04: lunes
a viernes de 10:30 a 19:00, sábado de 10:30 a 15:30, domingo cerrado; o sea,
la ventana es después del cierre de cada día y el domingo entero. Si el
horario no se puede leer, se toma la noche de Chile (22:00 a 07:00) y el
domingo. Antes de empezar se mira que
no haya equipos trabajando
(`just db-logs --since 1h --file scripts/db/log_queries/erp_requests_ranked.sql`)
y se deja escrito cómo se vuelve atrás.

## 4. Registro vivo

Ordenado por lo que más le cuesta al taller. Cada entrada: qué pasa (medido,
con fecha), la raíz, el arreglo, dónde, y cuándo se puede hacer. Lo cerrado
baja a «Cerrado» con una línea.

### Abierto

**R-01 · Un guardado del trabajo son unos 30 viajes seguidos desde la app.**
Medido 2026-12-04: alta, líneas, garantía, factura, estado y memoria de la
bici van uno detrás de otro; cada viaje cuesta 75–96 ms desde el taller.
Raíz: el formulario orquesta lo que es una sola operación del servidor.
Arreglo: que el comando de guardado (`save_mechanic_job_lines_v1` y sus
continuaciones) haga en una transacción lo que hoy pide la app después, y la
app espere una respuesta. Dónde: `lib/modules/bikeshop/pages/mechanic_job_form_page.dart`
(el guardado), `bikeshop_service.dart`, `write-durability-contract.md`.
Brusco: por etapas y fuera de horario. Medido de nuevo el 2026-12-05, con la
1.0.73 en el taller: los dos guardados del día fueron 35 y 43 pedidos en 1,7 y
2,4 s desde el equipo que guardó (seis y doce escrituras; el 2026-12-04 eran
163 en diez segundos).

**R-02 · Cada guardado rehace la memoria de la bici con unos 20 pedidos desde
la app, sin transacción.** Medido 2026-12-04: 2 a 3 segundos
(`syncBikeMemoryFromJob`, `_clearDerivedBikeMemoryForJob`). Arreglo: un
comando del servidor, idealmente dentro de R-01. Es la primera etapa natural
de R-01. Brusco. Medido de nuevo el 2026-12-06 con los guardados del sábado:
pesa en los trabajos con la bici diagnosticada (unos 51 de 92 pedidos en los
30 segundos de un guardado: 12 escrituras de estados de sistema, 8 de
observaciones, 10 lecturas de intervenciones) y casi nada en una alta (4 de
unos 120). **Hecho y publicado en la 1.0.79** (2026-12-06; el dueño: «implementa ese
arreglo inmediatamente»; queda medir el primer guardado real con el taller
abierto): la app arma lo que dice el trabajo
(`planBikeMemoryForJob`, sin leer ni escribir) y
`apply_job_bike_memory_v1` (`20261206093000`, ya aplicada) lo escribe todo o
nada, como quien llama. Comprobado antes de cambiar: el plan de 74 trabajos
reales aplicado dos veces en una transacción deshecha dio las mismas 846
filas, y cada diferencia con la ficha anterior tenía causa (ficha atrasada,
primer guardado contra re-guardado, orden de las líneas, que ahora es el de
creación). Queda la etapa 2: pasar también las reglas del plan al servidor,
para que el comando del guardado (R-01) y el cambio de estado escriban la
ficha en su misma transacción. Revisión del 2026-12-09: el Mac del taller
guardó con la 1.0.79 todo el lunes 12-07 y el martes 12-08 fue feriado; en la
semana llegaron los 103 comandos del taller (27 guardados de líneas) y el
único corte, del 12-03, entró al segundo intento. La medida del guardado con
la 1.0.79 se hace sobre ese lunes: falta medir.
Revisión del 2026-12-13 (siete días, el Mac del taller de la 1.0.79 a la
1.0.97): 26 guardados de líneas, todos a la primera; el comando tardó 381 ms
de mediana, 675 ms el percentil 90 y 1,0 s el más lento, medido en el equipo.
Los 85 comandos de la semana llegaron: 84 entraron y uno fue rechazado por
una regla (garantía cubierta con pago, el 12-09, antes del arreglo de R-65).

**R-03 · El tablero baja las listas enteras y las vence cada 5 minutos.**
Medido 2026-12-04: 664 trabajos, 575 bicis y 614 bicis de trabajos, 2,3 MB,
con 20 trabajos activos. El guardado ya no las bota (versión siguiente a la
1.0.72), pero vencen por reloj aunque la base ya avisa cada cambio, y crear
un trabajo todavía las bota (`createJobWithLines`). Además el tope de filas
de la API (1.000) cortaría la lista **sin avisar** el día que haya más de
1.000 trabajos. Arreglo: cargar los activos y paginar la historia; con avisos
vivos, vencer sólo tras un corte; alta quirúrgica. Dónde: `BikeshopService`
(`getJobs`, `getBikes`, `getAllJobBikes`), `pegas_table_page.dart`,
`async-data-loading-contract.md`. Mediano.
Medido tras publicar (2026-12-05, sábado de 10:30 a 15:30): la pantalla que
sólo mira releyó el trabajo guardado 8 veces (eran 42); el tablero no bajó la
lista entera con ningún guardado. Pero sí con una alta: en los 26
segundos que siguieron a la de las 15:35, el Mac del taller pidió garantías
25 veces, insumos 14, trabajos 14 y tiempos 13 (unos 66 pedidos de 120),
porque el alta botaba la lista dos veces (`createJobWithLines` y
`_createdJobOf`). **Hecho y publicado en la 1.0.79** (2026-12-06): el alta, editar, descontar, borrar y la boleta
releen sólo su trabajo (`_rereadJobAfterCommand`), y sólo un alta sin recibo
bota la lista. Las garantías la siguen botando a propósito, ante un recibo
perdido. Queda: vencer por reloj aunque haya avisos vivos, y paginar la
historia antes del tope de 1.000 (683 trabajos el 2026-12-06 y unos 78 nuevos
al mes: llega hacia abril de 2027).
Revisión del 2026-12-13: 694 trabajos, 10 nuevos en siete días.

Revisión del 2026-12-20: 710 trabajos, 16 nuevos en siete días; al ritmo de
esa semana el tope de 1.000 llega a mediados de 2027.

Revisión del 2026-12-27: 729 trabajos, 19 nuevos en siete días.

**R-04 · Los acompañantes del tablero se releen para todos los trabajos.**
Cada carga pide la atención de insumos de los 664 trabajos (7 pedidos) y las
líneas compactas; y un equipo que sólo mira no los actualiza con un aviso,
porque el servicio avisa «algo cambió» y no qué trabajo. Arreglo: avisar el
trabajo que cambió y releer sus acompañantes; pedirlos sólo de los activos.
Va con R-03. Medido el
2026-12-06 sobre el viernes 12-04 en horario del taller:
`get_mechanic_job_time_metrics` 464 veces (132 s de la base), hasta 28 en
20 segundos desde un equipo. Lunes 12-07, mismo horario, con los equipos en
la 1.0.79: 287 veces, más 279 de `mechanic_job_supply_attention_v1`.
- 2026-12-10: los tiempos tienen su lectura de raíz, `workshop_job_tramos_v1`
  (`20261210081853`): sin ids responde sólo los trabajos abiertos (20 de
  671), y el detalle se pide del trabajo que se abre. Falta que la app deje
  de llamar `get_mechanic_job_time_metrics` (métricas del taller, bloque 3).
- 2026-12-10, mañana: la app ya no la llama (rama
  `claude/determined-franklin-b2ebea`, sin publicar): una lectura del tramo
  por carga, de los trabajos que tiene o, sobre 50, sólo de los abiertos, y
  el detalle del trabajo que se abre o se pasa el mouse, recordado un
  minuto. Falta publicarla, medir las llamadas en un día de taller y borrar
  `get_mechanic_job_time_metrics` cuando Mac, Windows y Android tengan la
  versión. Lo de insumos (`mechanic_job_supply_attention_v1`) sigue igual.
- 2026-12-13: publicada (el taller iba en la 1.0.95 el viernes 12-11). Ese
  día, en horario del taller, `get_mechanic_job_time_metrics` ya no está entre
  los 40 pedidos más frecuentes; en su lugar, `workshop_job_tramos_v1` 65
  veces y el detalle 84. Insumos, 153 (eran 279). Queda borrar la función
  vieja cuando ningún equipo use una versión anterior.

**R-05 · Un comando escribe la misma fila seis veces.** Medido 2026-12-04:
un guardado mandaba seis avisos del trabajo y cuatro de su bici. La base ya
no repite el aviso (`20261204130000`); la escritura repetida, con sus
disparadores, sigue. Arreglo: que el comando escriba una vez. Dónde: el
comando del guardado en `supabase/migrations`. Brusco.

**R-06 · Las proyecciones financieras avisan por fila.** Un asiento de 30
líneas son 30 avisos y quien escucha sólo usa el tipo. Arreglo: aviso por
sentencia (`broadcast_financial_projection_change`). Chico; toca disparadores
de tablas contables: fuera de horario.

**R-08 · El correo se sondea desde cada ERP abierto.** Cada equipo con una
cuenta llamaba a `zoho-oauth` y `gmail-oauth` cada tres minutos (el gestor de
la bandeja, que arranca con la sesión para avisar correo nuevo) y pedía el
número de «Correo» (`mail_counts_v2`) cada tres minutos, cada minuto con la
pantalla del correo abierta. El 2026-12-09 ese número era el tercer
consumidor de la base: 8.387 llamadas desde el 12-04, el 6,2 % de su tiempo,
a 82,6 ms. De los 150 ms de su cuerpo, 148 eran recalcular el estado de 61
correos en cada llamada; y la app preguntaba seguido porque un pago, una
compra o una cartola cambian ese estado sin tocar el correo, y nadie avisaba.
Detalle y cifras en `AGENT_DATABASE_CONTRACT.md` (R-08).
- **Hecho en la base (`20261209234100`, aplicada el 2026-12-10 a las
  03:40):** el estado de cada correo que puede pedir algo se guarda
  (`mail_message_states`) y lo mantienen las escrituras. 20 disparadores en
  10 tablas anotan qué quedó viejo; el trabajador `mail_states` lo recalcula
  en la pasada de cada minuto, y mientras tanto lo anotado se calcula en el
  momento. La base avisa por el tema de la tienda (correo, estado guardado,
  casilla que se enciende o se apaga) y el conteo dice cuándo cambia sólo
  por la hora (`changes_at`, `as_of`). Defensa: una revisión diaria a las
  05:00 deja en `work_runs` cuántos estados difirieron (`drift`). Ensayado
  sobre producción: el número, de 44,8 a 11,3 ms (su cuerpo, de 150 ms y
  4.641 bloques a 5,4 ms y 924), y las 11 lecturas comparadas respondieron
  igual. En vivo, a las 03:41: el número, de 11,4 a 12,9 ms y 1.298
  bloques; la bandeja de «Para hoy», 76 ms (eran 107); 121 estados
  guardados y la primera pasada del trabajador sin nada que recalcular. Las
  223 suites de la base que escriben esas tablas pasan en la copia de
  producción, salvo las tres del camino antiguo de restauración (R-34), que
  fallan igual sin la migración.
- **Hecho en la app, sin publicar** (rama `claude/quirky-wescoff-13bc91`,
  registro `mail-reads-when-something-changes`): el número del menú y la
  pantalla del correo leen cuando la base avisa y a la hora de `changes_at`
  (`MailWatch`), con una lectura de resguardo cada 30 minutos. Cada equipo
  deja de preguntarle a Gmail y a Zoho cada 3 minutos cuando todas sus
  cuentas son casillas de la empresa que sincroniza el servidor; sigue igual
  con una cuenta que no lo es o con el aviso caído. Espera el «publica» del
  dueño; hasta entonces la base avisa de tres tablas que nadie escucha, y
  `table_changes_broadcast_contract_test.dart` las cuenta como escuchadas.
- **Falta:** el aviso de Gmail no llega desde el 2026-01-19. Los equipos
  renuevan el `watch` cada día y Gmail lo acepta, pero nada entra a
  `gmail-push-webhook`: lo más probable es que Pub/Sub haya borrado la
  suscripción push por inactividad (lo hace a los 31 días si no se le dice
  «nunca»). **Para el dueño, en Google Cloud (proyecto `vinabikeapp`):**
  Pub/Sub → tema `gmail-push-notifications` → crear una suscripción push
  hacia la dirección de `gmail-push-webhook` del proyecto de Supabase, con
  vencimiento «nunca». Con eso verificado: que el webhook despierte la
  sincronización del servidor (`dispatch_mail_sync_v1('gmail_push')`) en vez
  de marcar a cada equipo, y que el `watch` lo renueve `mail-sync` y no cada
  equipo. Zoho sigue con el reloj de 2 minutos. El despacho
  (`dispatch_mail_sync_v1`, 2,1 % de la base) cuesta 5 a 9 ms; sus 55 ms de
  promedio son la sesión nueva que abre `pg_cron` en cada corrida: la raíz
  es sumarlo como trabajador a la pasada de cada minuto, con su reloj de
  Zoho y el aviso de Gmail, y sacar su tarea propia.
- Revisión del 2026-12-13: la app salió en la 1.0.94. El viernes 12-11, en
  horario del taller, el número de «Correo» se pidió 122 veces (eran unas
  1.700 al día). El aviso de Gmail sigue pendiente.

**R-09 · La mitad de los avisos de WhatsApp de Meta se procesan lejos de la
base.** Arreglo: `?forceFunctionRegion=sa-east-1` en la dirección del
webhook, que se cambia en la consola de Meta: lo hace el dueño.

**R-10 · Los otros servicios que mezclan carga completa con relectura por
fila no se han medido.** `BikeshopService` ya vuelve a pedir lo que cambió
mientras una carga venía en camino (`async-data-loading-contract.md`);
clientes, facturas e inventario usan el mismo patrón sin esa regla. Primero
medir.

**2026-12-21 · El alta elegía MTB hardtail por omisión.**
De 590 registros, 528 figuraban como hardtail. El alta y la edición de
una bici sin tipo ahora conservan el valor nulo. El saneamiento puntual
corrigió 51 tipos, 13 por nombre inequívoco y 38 por modelo documentado.
La segunda pasada amplió la restricción de tipos y corrigió 9 Fixie y
16 Infantiles. Se releyeron las 25 y las 63 dudosas. Estas últimas
conservaron tipo y versión. La lista consulta las confirmaciones del lote
en una sola lectura. El botón del tipo consume también un segundo toque
mientras espera la respuesta. Desactivarlo hacía que la fila recibiera ese
toque y abriera la ficha, reproducido en cuatro anchos y ambos temas.
Para probar el guardado del perfil con la base histórica, cargar dentro
del rollback las migraciones 20260927030000, 20260928040000 y
20260928052000 antes de la de tipos. Sin la última la prueba de edición
simultánea recibe el antiguo 40001 en lugar de PT409.
La Dahon plegable de aro 20 muestra por qué una medida sola no identifica
la familia. El ingreso no clasifica por medidas. La lectura de una foto
es opcional y no bloquea el guardado al caer la red. Se descarta si cambia
el borrador y respeta incluso un campo borrado durante la petición.

**2026-12-21 · Bicicletas registradas y Marcas y modelos.**
La búsqueda truncaba las coincidencias a 60 u 80 según el ancho. El
directorio ahora construye las filas visibles y permite llegar hasta la
última. Prueba con 105 coincidencias en tres anchos y ambos temas. El
catálogo ya no vuelve a pedir las marcas y sus modelos al teclear. Lee
ambas listas por lotes al abrir o actualizar y filtra en memoria. De 590
bicicletas, 280 carecían de vínculo al modelo. Una sola consulta paginada
de referencias por vista resuelve también esos nombres cuando son únicos.
La carga de clientes y trabajos del directorio sigue siendo completa.

**2026-12-19 · Facturas de venta y Clientes, probado en copia local.**
El recuento por tabla que trajo el operador desde el 4 de diciembre dio 75
descargas completas diarias de facturas y 105 de clientes. No permite
asignarlas a una pantalla. El primer tramo ahora se pide junto a las cifras
del filtro en Facturas y las globales en Clientes. La página visible escucha
avisos y escrituras locales. Los selectores buscan al escribir. Los informes
que necesitan todas las filas las leen por lotes con desempate por id. El
detalle por producto antes podía sumar sólo lo que hubiera en memoria.
Trabajos sigue usando una copia completa para la columna Factura. Tras una
desconexión sólo se relee esa copia si estaba cargada, incluso vacía. La
tabla y su flujo, el directorio de bicicletas y el motor local antiguo del
asistente quedan fuera de la paginación. Ver R-78 para Productos.

Con 10.000 registros sintéticos de cada tipo, la primera página pasó de una
lectura de 13.092.894 a 33.870 bytes para facturas y de 3.832.080 a 19.676
para clientes (sólo las fichas en la base de comparación). Medianas de las
funciones de 27,75 y 73,51 ms sin red. La búsqueda aproximada por modelo
costaba 796,14 ms aun devolviendo sólo 50 filas. Antes de comparar palabra
por palabra se descartan campos a los que les faltan más letras de las que
admite la búsqueda. Dio 472,69 ms. Los dos cruces Dart y SQL dieron cero
diferencias en 4.100 consultas. Repetir en la copia con
`benchmark_sales_invoice_and_customer_pages.sql`. Falta medir el tráfico
tras la publicación.

Antes de aplicarla se comparó en producción con vuelta atrás, contra lo que
hoy calcula la app con los mismos datos: las cuatro cifras de Facturas, los
conteos de Clientes, sus cuatro vistas y 760 búsquedas reales (nombres con una
letra mal puesta, celulares, RUT, bicicletas, folios) dieron lo mismo. Sólo 14
traen filas de más, las que calzan letra por letra y la app no encontraba. Una
página de facturas pesa 36 kB y tarda 10 ms; una de clientes, 30 kB y 40 ms;
una búsqueda de clientes, 99 ms de mediana y 290 la peor.

**R-11 · Mediciones que quedaron pendientes.** El chat era el 42 % de los
pedidos, medido con el error de la 1.0.71: repetir con la 1.0.72 instalada.
`work_runs`: mirar errores y `unannounced` unos días antes de espaciar la
defensa de cada 5 minutos. Pool de la API en 5: ante un 504, subir a 8.
Revisión del 2026-12-09: en siete días `work_runs` no tuvo errores y hubo
una sola pasada `unannounced` (`workshop_notices`); las fallas de pg_cron de
la semana son todas del atasco del 12-03 («job startup timeout») y ninguna
después; la API respondió 0 errores 5xx en 24 horas.
Revisión del 2026-12-13: en siete días, 624 pasadas de `work_runs` sin
error y una sola `unannounced` (`transactional_email`, el 12-13); ninguna
falla de pg_cron; la API, 0 errores 5xx en 84.757 pedidos de 24 horas.
GitHub Actions en verde, «Secret Scan» incluido. La máquina de la base: 337
de 904 MB disponibles y 457 de 1.024 MB de intercambio en uso, sin estar
exigida a las 04:00. En `pg_stat_statements` (acumulado desde el 12-03): la
ficha de producto de la tienda 18,8 %, el sondeo de Realtime 10,0 %, las
facetas 4,8 %, el número de «Correo» 4,7 % (casi todo anterior a la 1.0.94)
y la pasada de cada minuto 4,5 %. Falta medir: `get_public_sold_out_offers_v1`
se llamó 36.350 veces, más que la ficha (33.926), a 11 ms: el 2,6 %.

**P-01 · El asistente del ERP pasa a Claude y recibe los reportes de
problemas (pedido del dueño, 2026-12-04).** Todo lo que llamaba a Gemini ya
pasó a Claude (cerrado abajo; queda R-12). Los reportes: quien trabaja en el
taller reporta en el asistente, que lo afina conversando con herramientas
de sólo lectura sobre el registro real hasta un enunciado que la persona
confirma; recién entonces un vigilante local sin IA despierta a un agente
de código en el equipo del dueño, que arregla y responde por el ERP. Nada
de sondear con un agente cada X minutos: es el vicio de §2. **Hecho y en
vivo:** la base (`20261205003000`, `20261205013000`), el modo reporte del
gateway, el aviso al teléfono, la app (botón «Reportar un problema» y la
página Reportes, desde la 1.0.74) y el vigilante (`scripts/reports/`,
instalado en el Mac del dueño como `com.vinabike.report-watcher`).
Procedimiento: `docs/development/PROBLEM_REPORTS.md`.

**R-12 · Código de Gemini que quedó sin uso (2026-12-04).** Desde las 20:02
de ese día el servidor no tiene llave ni variables de Gemini: nada puede
llamarlo. Queda código muerto que se borra: (1) en las funciones,
`_shared/ai_agent/providers/gemini.ts` y el cliente de Google Search de
`_shared/ai_agent/public_research.ts` (la búsqueda pública del asistente
volvió el 2026-12-05 sobre la búsqueda web de Claude, en el mismo archivo; lo
de Google Search que queda ahí ya no lo usa nadie); (2) en la app,
`gemini_ai_agent_model_provider.dart`.
**Las huellas ya salieron en la 1.0.74 (2026-12-05):** crear y editar un
producto esperaban un 410 de `embed-text` antes de guardar, y el
enriquecimiento del asistente viejo llamaba a `match_products_semantic`, que
`20261204230000` ya había borrado. La preparación de la versión
(`client_schema_drift.py`) se negó a publicar por esa llamada: una migración
que borra una función que la app llama saca la llamada en la misma tarea, no
«con la próxima versión»; (3) `scripts/db/provision_ai_assistant_runtime.sh`
todavía imprime `AI_AGENT_GEMINI_RESEARCH_MODEL`, que ya no lee nadie; y el camino opcional de Gemini de
`scripts/releases/generate_release_notes.mjs` (sólo corría con una llave que
no existe); (4) el nombre `gemini-proxy` / `GeminiProxyService`, al final.

**R-13 · Cada página de la tienda traía las mismas reglas y scripts
(2026-12-04; lo grueso publicado ese día, queda lo de abajo).** El dueño, por el
menú ancho de «Cadenas» a «Volantes»: «¿por qué tan lento?». Medido desde
su Mac: por vinabike.cl una respuesta mínima del mismo servidor llega en
0,36 s y la categoría guardada (0–38 ms en el servidor) en 0,75 s, porque
Hosting espera el cuerpo entero; 49 de sus 75 KB comprimidos eran las mismas
reglas y scripts en cada página. Lo que se proponía el 2026-11-28 era pagar
un camino más corto (balanceador ~US$18 al mes o Cloudflare): el desperdicio
iba primero. Arreglo: `services/storefront_html/lib/src/shared_files.dart`
sirve las reglas y los scripts como archivos con nombre por contenido que el
navegador guarda un año; los valores del tema van como variables en la
página. Categoría 74,8 → 27,6 KB comprimidos, estilos calculados idénticos.
Publicado (Cloud Run `storefront-html-00146-htj`): en vivo la categoría
bajó de ~0,78 a ~0,55 s con la respuesta mínima en ~0,39 s; lo que queda
es el camino, y la decisión de pagarlo se mira con ese número. Queda de
raíz, por hacer: (1) y (2) **publicados el 2026-12-05** («Publica ambas»; Cloud Run
`storefront-html-00148-5d8`): las reglas de los bloques de la portada, el editor y las guías, y
las del carro y el pago, van como una hoja por sitio nombrada por su
contenido (`siteStylesheet`; no como variables: sus `@container` salen del
tema y una variable no puede ir en la condición). Los scripts del carro y del
pago van como archivos de siempre. Portada 63,2 → 44,2 KB comprimidos, pago
51,8 → 29,6, guías 43,0 → 24,9, carro 27,3 → 21,7, con el mismo CSS y JS en
el mismo orden. (3) **publicado el 2026-12-06** («Sí, publica»; Cloud Run
`storefront-html-00149-qfl`): el menú iba escrito dos veces, el ancho (5,3 KB
comprimidos) y la hoja del teléfono con sus 21 niveles (6,0 KB), con los
mismos enlaces; el deflate no junta copias más lejanas que 32 KB, así que la
segunda se pagaba entera. Los niveles pasan a un archivo del sitio nombrado
por su contenido (`menu-levels`, `phone_menu_view.dart`), que el teléfono pide
al terminar de cargar y guarda; el menú ancho queda en la página porque es el
que lee el rastreador. Carro 21,1 → 15,5 KB comprimidos, `/productos` 26,2 →
21,0, portada 42,9 → 37,6. No es brusco: viaja con la tienda.
Medido el 2026-12-09 desde el Mac del dueño, cinco vueltas: portada 0,58 s
(38,8 KB comprimidos), tres categorías entre 0,45 y 0,80 s (mediana ~0,62),
ficha 0,68 s, carro 0,50 s; la respuesta mínima, 0,25–0,32 s.

**R-14 · `bug_reports` y el formulario «Debug» quedan sin uso (2026-12-04).**
Sus 4 reportes sin resolver pasaron a `problem_reports` como «espera al
dueño» (`20261205013000`, con su id antiguo y sus fotos en el contexto). La
app nueva ya no lo lee ni lo escribe; las versiones instaladas anteriores
sí. Cuando todos los equipos tengan una versión con la página Reportes, se
borra la tabla `bug_reports`; las fotos se quedan mientras un reporte las
nombre en `context.imageUrls`. Chico.

**R-15 · El perfil avisa «cargando» en cada sincronización, aunque nada
cambie (2026-12-04).** `CurrentUserProfileService.synchronize` pone
`isLoading` antes de saber si hace falta recargar, y lo saca al ver que no.
En ese parpadeo la puerta de Recursos humanos y Nóminas
(`ErpAuthorizationGate`) cambia la página por «Verificando acceso» y la
vuelve a armar desde cero, con lo que se haya escrito; el asistente borraba
la conversación (eso ya no pasa: ver «Cerrado»). Medido: en producción sólo
pasa con los avisos de sesión (entrar, salir, usuario actualizado) y al
abrir la app; en la app de prueba, con cada recarga en caliente. Arreglo:
marcar «cargando» sólo cuando empieza una recarga de verdad (otra persona,
otra huella, forzada, sin perfil, o el taller cambió tras
`resolveTenantId`). Toca la autoridad que leen todas las páginas con puerta:
con sus pruebas propias, no de paso.

**R-17 · Lo que se perdió al sacar Gemini (revisión del 2026-12-05).** Tras
el reclamo por la búsqueda en internet, se revisó cada función que pasaba
por Gemini: código de la app y del servidor, la base, las tareas
programadas, y las 37 llamadas a `gemini-proxy` de las últimas 24 h (todas
200). Correos, reseñas de Google, fichas de proveedor, la cartola y los
comprobantes en JPG, PNG o PDF siguen funcionando con Claude. Se habían
perdido cuatro cosas:
(1) **la búsqueda en internet del asistente**: en vivo de nuevo con la
búsqueda web de Claude (cerrado abajo), salvo Reddit, que esa búsqueda no
alcanza;
(2) **el asistente del ERP web**: la web nunca se compiló con el asistente
del servidor (`AI_AGENT_GATEWAY_ENABLED` se encendió plataforma por
plataforma desde el 2026-08-12 y la web quedó fuera) y siguió por el camino
viejo, Gemini con herramientas: sin saldo desde el 2026-11-06 y rechazado
por el traductor desde el 2026-12-04. **Publicado en la 1.0.75:** cada
compilación de la web lo enciende, y
`test/unit/erp_web_assistant_gateway_test.dart` lo exige;
(3) **fotos HEIC del comprobante de despacho**: Gemini las leía, Claude no
recibe HEIC y el traductor las rechaza (`inline_type_image/heic`). Sólo
pasa con fotos de iPhone que el paquete de imágenes no puede pasar a JPG.
Arreglo: convertirlas en el equipo o pedir JPG en el mensaje;
(4) **la búsqueda por parecido de productos** (huellas de Gemini): retirada
el 2026-12-04. El asistente busca por palabras y por ficha técnica, y Claude
no tiene huellas propias. Reemplazarla pide otro proveedor de huellas: es
decisión del dueño, no se hace solo.

**R-18 · La reconstrucción diaria de la tienda se cae si el stock cambia
mientras lee (2026-12-05).** El sábado a las 13:48 de Chile «Storefront
diario» abortó con «Las fuentes del sitio cambiaron durante la lectura SEO»
y vinabike.cl no se refrescó en seis horas; la preparación de la 1.0.77 se
negó hasta reintentarla (`check_storefront_publication_health.mjs`). Medido:
1 de las últimas 100 corridas (desde el 2026-11-04), en horario del taller.
Raíz: PostgREST no da una sola foto de la base para el build, así que
`fetchConsistentSeoOwnerSourceSnapshot` lee todo dos veces y aborta si
difieren; una venta entre las dos lecturas basta. Arreglo: una función de
lectura que devuelva en una sola sentencia (una sola foto) lo que hoy se pide
por partes, y el generador la lee una vez. Reintentar la doble lectura sería
una defensa, no el arreglo. Dónde: `scripts/generate_product_seo_snapshots.dart`
(la doble lectura y `assertSeoOwnerSourceSnapshotIsCurrent`), una migración
nueva. No es brusco, pero publica la tienda: pide su palabra.

**R-19 · Un clic en «Catálogo de la tienda» releía el inventario entero
(2026-12-05).** Medido: de 13:12 a 13:20 alguien marcó 34 productos para
vender en la web y el equipo hizo unos 1.700 pedidos, 25 recargas de los
~1.200 productos (todas las columnas, en páginas de 80) y 600 lecturas de
`user_profiles`, una por página. Raíz: `_clearCaches` del catálogo llamaba
`InventoryService.refresh()` tras cada escritura, aunque la lista ya sigue
los avisos de `products` (relee la fila cambiada y recarga sola si el cambio
fue grande), y `DatabaseService.selectWithPagination` resolvía el taller con
`getTenantId()`, que va a la base cada vez, en vez del taller de la sesión.
**Publicado en la 1.0.78** (2026-12-05, «Publica ambas»): el catálogo ya no
recarga el inventario y las páginas usan el taller de la sesión; pruebas en
`tenant_scoped_queries_test.dart` y `catalog_after_write_reads_contract_test.dart`.
Queda `getTenantId()` en dos servicios (conciliación bancaria y liquidaciones):
cambiarlos al taller de la sesión con sus pruebas.

**R-20 · La bandeja de mensajes relee la lista entera con cada aviso
(2026-12-06).** Medido sobre el viernes 12-04 en horario del taller:
`inbox_conversations_v1` 774 veces y `inbox_latest_messages_v1` 916 (unos
9 minutos de la base), hasta 28 pedidos en 20 segundos desde un equipo.
Raíz: cada aviso del tema `messaging:<taller>` —un mensaje nuevo, un
«entregado», un «leído» de WhatsApp— llama `_scheduleConversationRefresh`
(`chat_provider.dart`), que relee la bandeja completa (~47 kB con 41
conversaciones) y, tras un mensaje nuevo, otra vez 700 ms después; el
retardo de 80 ms sólo junta avisos casi simultáneos. El aviso ya dice qué
conversación cambió (`broadcast_messaging_change`). Arreglo: releer sólo esa
conversación y su último mensaje y dejarla en la lista (hace falta la
variante por ids de `inbox_conversations_v1`; `inbox_latest_messages_v1` ya
recibe ids), y dejar la lectura completa para la vuelta de un corte y la red
de seguridad de cada cinco minutos. Dónde: `chat_provider.dart`,
`messaging_service.dart`, una migración. Mediano; no es brusco (sólo
lecturas), pero el chat es de clientes: con sus pruebas y verificado en la
app antes de publicar.

Revisión del 2026-12-09, lunes 12-07 en horario del taller (unos 10.200
pedidos del ERP): la bandeja siguió igual (`inbox_latest_messages_v1` 968,
`inbox_conversations_v1` 638, `conversation_unread_counts` 638) y apareció lo
que la multiplica: 2.543 lecturas de `messages`, 1.862 de ellas la última
página de una conversación que nadie abrió. Es el precalentado
(`_prefetchRecentConversations` → `getRecentMessages`): con cada relectura
de la bandeja calienta las tres primeras conversaciones que no están en la
memoria, y `_trimMessageCache` guarda doce y, al soltar una, borra también su
marca de calentada, así que con 41 conversaciones las mismas vuelven a
calentarse. Cuadra con tres por relectura (638 × 3 = 1.914); falta
confirmarlo en la app. Juntas, la bandeja y el precalentado son el 47 % de
lo que pidió el ERP ese día. Arreglo, con el de arriba: calentar una
conversación una vez por sesión, o cuando un aviso dice que cambió, nunca
por relectura de la lista.

Revisión del 2026-12-13, viernes 12-11 en horario del taller (unos 9.000
pedidos del ERP): igual. `messages` 2.558, `inbox_latest_messages_v1` 898,
`inbox_conversations_v1` 585, `conversation_unread_counts` 584 y
`message_reactions` 235: el 54 % de lo que pidió el ERP (era el 47 %, porque
lo demás bajó con R-04 y R-08). Es hoy el desperdicio más grande del ERP.

**Preparado en la copia local, 2026-12-19.** La bandeja agrupa los ids del
aviso del taller, del teléfono y de la marca de lectura. La 20261219073000
filtra tanto la lista como los contadores antes de armar contextos y contar
mensajes. Filtrar desde fuera la vista de no leídos seguía calculando todos.
El último mensaje ya aceptaba ids. El lateral de una ficha pide sólo los
hilos vinculados. Se precargan hasta tres hilos una vez por sesión.

En PostgreSQL 17.6, con 68 conversaciones sintéticas visibles y plan genérico,
lista y contadores juntos ocupaban 58,1 kB de JSON y la selección de una
conversación 1,3 kB. Son dos respuestas sin cabeceras ni últimos mensajes.
En `chat_inbox_refresh_test.dart`, 30 avisos de dos chats en una ráfaga
producen un lote con esos dos ids. Dieciséis relecturas completas posteriores
no vuelven a precargar. `inbox_reads_changed_conversations.sql` compara con
ambas definiciones anteriores, incluidos los permisos y el orden.

**En uso desde el 2026-12-19 (1.0.140).** A las 17:30 salieron dos avisos
programados y la app pidió tres veces `inbox_conversations_by_ids_v1` en tres
segundos, sin una sola lectura de la bandeja entera. Los dos chats subieron solos
a la cabeza de la lista con su hora y su texto. Falta contar un día hábil completo
contra los 9.000 pedidos del 12-11.
Falta aplicar la migración antes de distribuir la app, comprobar un aviso
real y una reconexión en dos equipos, y medir de nuevo el tráfico del día.
El 54 % incluía también lecturas necesarias del chat abierto.

Revisión del 2026-12-20: el viernes 12-18 en horario del taller (antes de la
1.0.140) fueron 9.278 pedidos, ninguno rechazado: `messages` 2.330, último
mensaje 858, bandeja 585, contadores 584 (47 %). El sábado 12-19 por la tarde,
ya con la 1.0.140 y el taller cerrado (3 h 20 min): `messages` 191, último
mensaje 106, bandeja 81. No se compara con un día hábil: **falta medir el lunes
12-21** y, si la bandeja sigue pesando, mirar qué equipo quedó en la versión
anterior.

Revisión del 2026-12-27, en horario del taller y ya con la bandeja nueva: el
lunes 12-21 fueron unos 8.600 pedidos y el chat, el 40 % (`messages` 1.478,
último mensaje 961, bandeja 346, contadores 347); el miércoles 12-23, unos
8.700 y el 25 % (458, 700, 247 y 247). Era el 47 % el 12-18 y el 54 % el
12-11. Lo que queda es el último mensaje, que se pide más que la lista, y la
bandeja entera unas 250 veces al día: **falta medir** qué la gatilla.

**R-21 · Una venta se guarda en varios pedidos sin transacción
(2026-12-06).** La venta rápida (`quick_sale_panel.dart`) guarda la factura,
la confirma, pide el asiento «por si acaso» y registra el pago; el punto de
venta (`pos_service.dart`) guarda, pide el asiento y registra cada pago por
separado; la factura (`invoice_form_page.dart`) cambia el estado y pide el
asiento. Un corte entre la confirmación y el pago deja una factura
confirmada sin pago aunque el cliente pagó. Medido: en 60 días ninguna venta
rápida quedó a medias, y las 209 facturas pagadas tienen su asiento (la
única confirmada sin asiento, `FV-01263`, es de $0): el disparador
`handle_sales_invoice_change` asienta al confirmar en todos los caminos, y el
«por si acaso» de la app, escrito cuando el disparador viejo no lo hacía, es
una defensa que ya no defiende nada y cuesta un pedido por venta. Arreglo:
un comando del servidor que guarde la venta entera —factura, líneas,
confirmación y pagos, con su llave de idempotencia— en una transacción; con
él se va el «por si acaso». Toca la plata: se prueba como dice
`docs/development/AGENT_SESSIONS.md` (ensayo con datos reales, cuadres antes y
después).

**R-22 · Escrituras sueltas que quedan en el camino del taller
(2026-12-06).** Visto en las ráfagas del jueves al sábado: el descuento del
trabajo se graba aparte después de las líneas (`updateJobDiscount`, un
`PATCH mechanic_jobs`); «Trabajo terminado» se anota en la ficha de la bici
después del cambio de estado (`POST bike_events`); la asistencia se marcó
con tres inserciones seguidas (`POST attendances`). Cada una puede perderse
sola si se corta la conexión. Arreglo: el descuento dentro del comando de
las líneas y el evento dentro del cambio de estado (las dos van con R-01);
la asistencia, mirar su camino antes de decidir. Cancelar un trabajo
tampoco vuelve a escribir su ficha: las observaciones quedan con el estado
que tenían (visto en la comparación de R-02).

**R-23 · Un gasto nuevo se crea en varios pedidos (2026-12-06).** Editar
un gasto ya es un solo comando (`save_expense_aggregate`, con la versión
esperada), pero crearlo no: `ExpenseService.saveExpense` inserta la
cabecera, después cada línea con su propio pedido (`_syncExpenseLines`) y,
si va contabilizado, pide `rebuild_expense_journal_entry`. Un corte en medio
deja un gasto sin líneas o sin asiento. Además, guardar uno relee la lista
entera de gastos (`fetchExpenses(forceRefresh: true)`). 20 gastos en 60 días:
poco volumen, pero es plata. Arreglo: que `save_expense_aggregate` también
cree (sin versión esperada, con su llave de operación) y que la lista relea
sólo ese gasto. Borrar también va en pedidos sueltos (`deleteExpense`: vínculos,
cada pago y el gasto): el mismo comando debe borrar el gasto entero. Toca la
contabilidad: se prueba igual que R-21. (2026-12-06: tres gastos borrados
y recreados habían dejado su asiento vivo; reversados en 20261206160000.)

**R-24 · «Trabajos activos» vive en dos copias: la app y la base
(2026-12-06).** La tabla de trabajos decide qué trabajo está activo en Dart
(`isMechanicJobOperationallyActive`). El asistente contaba con una tercera
regla propia en SQL y le dijo al dueño 17 trabajos «abiertos» con 14 en su
tabla, y su lista de «atención» usaba la misma regla. Arreglado ese día:
el resumen, la búsqueda y la lista de atención del asistente cuentan con
`workshop_active_jobs_internal_v1`, la misma regla escrita en SQL, fijada caso
por caso por `supabase/tests/ai_assistant_business_snapshot.sql`. Quedan dos
copias que una persona tiene que cambiar juntas. Arreglo de raíz: que la
tabla, la bandeja de tareas y el selector de trabajos pidan la lista de
activos a la base y la regla de Dart desaparezca. Toca la carga de la tabla,
que hoy trae todos los trabajos y filtra en la app: va junto con la carga de
listas de este registro. No es brusco si sale detrás de una versión.
Quedan vivas, sin que el gateway las llame, dos lecturas viejas con su propia
regla de «abierto»: `assistant_query_workshop_jobs_v2` (la fija todavía
`supabase/tests/ai_assistant_filtered_operational_reads.sql`) y
`assistant_search_workshop_jobs_v1`. Se borran con su prueba, como la v1 del
resumen (`20261206235000`).
La inspección del 2026-12-07 encontró dos copias más en la app, también con
su regla propia: el resumen rápido del asistente (`_isActiveJob` en
`ai_service.dart`: 27 activos contra 14 de la tabla con los datos de esa
noche) y el filtro «Activos» del diálogo de asignar una conversación. En la
misma rama se juntaron «Sin pagar» y «Por cobrar», que tenían el mismo mal:
24 trabajos anulados aparecían «sin pagar». Las dos copias de «activo» y la
de «lo que se debe» llaman ahora a la política de visibilidad, en la rama
local `inspeccion-2026-12-07`, que espera publicarse.

**R-25 · La aprobación del cliente vive en cuatro lugares y cada camino
escribe uno (2026-12-06).** Medido ese día con los 14 trabajos activos y
releído el mismo día contra el código y la base. Los cuatro lugares y quién
los escribe:
- el historial (`mechanic_job_timeline`, evento `approved`): lo anotan el
  disparador, cuando cambia la marca del trabajo, y la revisión de WhatsApp.
  Sólo cuenta: nada lo lee para decidir;
- la marca del trabajo (`mechanic_jobs.approved_by_customer` y
  `approved_at`): la escriben `transition_mechanic_job_quotation`, que usa el
  botón «Aprobar presupuesto» de WhatsApp, y la conversión al facturar. La
  leen «Enviar presupuesto» (`send_job_quote_v1`) y el aviso de presupuesto
  listo;
- la marca de cada bici (`mechanic_job_bikes.approved_by_customer`): no la
  escribe ninguna pantalla y está en falso en las 617 filas;
- el estado del presupuesto (`mechanic_jobs.quotation_status`): aprobado,
  congela las líneas y las bicis (`guard_final_quotation_item_mutation`,
  `guard_final_service_budget_bike_graph`). Por eso el taller lo deja
  pendiente hasta facturar.

La revisión de WhatsApp (acción `quote_approval`,
`20261203030000_claude_chat_review_knows_the_erp.sql`) mueve el estado y
anota el historial, pero a propósito no toca la marca ni el presupuesto,
para no congelar el trabajo. Así quedó un trabajo «Terminado» con el
presupuesto pendiente y sin factura.

En otro, el cliente aprobó con el botón y diez minutos después una persona
reabrió el presupuesto, con «1» como motivo, para cambiar una línea.
Reabrir pone la marca en falso, y sólo el historial guarda el sí. Desde el
2026-07-16 el botón aprobó 10 presupuestos, y 3 hubo que reabrirlos.

Corregido el mismo día: decía que la causa no estaba confirmada («un
guardado con el valor viejo, o la copia por bici»). Ninguna de las dos es
posible: el formulario no escribe la aprobación, porque
`mechanic_job_form_persistence_policy.dart` la protege, y la marca por bici
nunca se escribe.

Raíz: «aprobado» mezcla dos cosas, el sí del cliente y el candado de los
precios, y no hay un comando de aprobación. Cada pantalla y cada proceso
escribe la columna que conoce, y `mechanic_jobs` acumula 28 disparadores que
reparan efectos sueltos.

Arreglo: un solo comando de aprobación en la base.
- Lo usan el botón, la revisión de WhatsApp y el enlace del cliente.
- Deja el hecho con su prueba: quién, cuándo, por dónde, el mensaje y el
  monto aprobado.
- No congela nada. El dueño, ese día: «nunca esto es tan rígido, nunca…
  casi siempre después va a cambiar algo». Las líneas se cambian hasta
  Terminado, sin reabrir, y cada cambio se compara con lo aprobado:
  - si baja o queda igual, no se pregunta nada: va en el aviso de «listo»;
  - si sube, no lo decide un monto fijo sino quien atiende, con tres
    botones: «Pedir aprobación» sólo por el cambio (esa línea espera, lo
    demás sigue), «Notificar» o «Registrar aprobación», con su nombre. Va
    marcado lo que se eligió la última vez con ese cliente; si nadie elige,
    se pregunta una vez al pasar a Terminado. Corrige el tope fijo que
    proponía esta entrada; el dueño, el mismo día: «eso depende más del ojo
    de los coworkers… lo importante es que el flujo tenga los componentes
    suficientes para adaptarse a eso»;
  - empezar sin el sí también es de quien atiende: «Registrar aprobación»
    en persona, por teléfono o como autorización del taller, con su nombre;
  - si el cliente dice que no, la línea queda «recomendado, no aceptó».
- Los repuestos apartados siguen a las líneas: un reemplazo suelta el
  anterior y aparta el nuevo. El único candado es la factura de Terminado:
  ahí sale el stock y se asienta, y después se corrige con su reverso.
- Las cuatro columnas pasan a leerse de ese hecho.

Avance (2026-12-07): B1.1 y B1.2 del plan escrito
(`docs/architecture/ciclo-del-trabajo-por-etapas.md`). El hecho
`mechanic_job_approvals` y su comando quedaron en producción, con los 11 sí
reales rellenados, y desde `20261207090000` todos los caminos escriben por
él: el botón, el enlace del cliente, el sí escrito de Claude y el
«Aprobada» del ERP («En el ERP»). La línea «aprobado» del historial la
escribe sólo el comando. B1.3 (`20261207100000`) soltó el candado: aprobar
ya no congela, y el sí registrado abre la factura. B1.4 (1.0.82) lo muestra en
la tabla, el menú de estado y el formulario. Lo que sigue del rediseño es la
etapa 2 (el chat con el trabajo, R-27).

Es la etapa 2 del rediseño del ciclo del trabajo que el dueño pidió ese día:
lienzo de Claude Design «Ciclo del trabajo, rediseñado». No se parcha la
revisión de WhatsApp por separado. Brusco: cambia cómo se aprueba en el
taller, así que va por etapas y fuera de horario. Los casos de hoy se
resuelven en la cola «Revisar una vez» del mismo rediseño.

**Prueba en el espejo, 2026-12-19.** La conversión de presupuesto a
servicio y el regreso desde la factura cambian la columna que guarda el
producto y copian la nota del taller a la descripción. Comparar esas
columnas en bruto volvía a pedir el sí sin cambiar lo cobrado. La migración
`20261221070000` usa la identidad del servicio en la ficha y el plan.
Antes de la primera recepción una línea aún no tiene bici asignada.
Después, reasignarla sí cuenta. La prueba `job_move.sql` recorre aprobación,
conversión y sincronización, incluida una sustitución al mismo precio.

**Integración de Sigue (2026-12-21, probada en local).** El cierre volvía a
leer la acción en vez del pendiente cuando reconstruía plazos sin tarjeta.
Perdía el sí en los dos casos probados (mostrado y enviado). Ahora usa
`job_move_pending_step_internal_v1` como Hoy. La política de respaldo de
`main` marcaba la inversa de diez minutos como «sin clase» (4 de 21 pruebas).
Quedó excluida en la versión vigente del registro. Al reabrir tras perder
la confirmación de «Sólo cobrar», la bandeja reenviaba la misma llave aun
con el recibo visible. Ahora lo coteja antes de reintentar y recupera el
plan y Deshacer del evento v3. Ver
`docs/architecture/claude-en-los-chats.md`, «Flujo unificado».

**Deshacer Sigue (2026-12-21, aplicado).** Abrir el cobro también puede
convertir y sincronizar sin cambiar de estado. Volver a borrador deja otro
tipo de trabajo y la factura puede normalizar el identificador de servicio, la
descripción o el SKU. Se compara toda la línea salvo la fecha de edición.
Corregir el texto antiguo del estado conservando su id es válido. Antes de
retirar una recepción se revisan las claves foráneas que apuntan al vínculo:
una lista fija omitía la clave compuesta de la revisión rápida y su borrado en
cascada. `20261222010000` quedó aplicada tras ensayarla con los trabajos
reales. Sin ella, un presupuesto entregado y cobrado no volvía igual. Con
ella vuelven iguales 61 de 61 pasos, y si algo cambió entre medio Deshacer se
niega entero (45 de 45).

**Lo deshecho seguía contando (2026-12-21, resuelto con `20261222040000`).**
Un movimiento deshecho no pasó, y sólo las métricas lo sabían. Con el modo
apagado, 17 de los 19 movimientos medidos dejaban otro plan al deshacerlos:
- «Etapa» conservaba las fechas de lo deshecho. Tras deshacer «Diagnosticar»
  el paso siguiente era armar el presupuesto.
- Una espera olvidaba de dónde venía y contaba desde hoy: al reanudar, el
  trabajo volvía a «Comenzar» y no a «En curso».
- El trabajo se quedaba con el inicio, el término y el último cambio de lo
  deshecho. Como el término es primero-gana, terminarlo de verdad días
  después mantenía la hora equivocada.

Raíz: cada lector repetía la consulta del registro y la regla vivía copiada en
dos. Ahora está en un lugar, `mechanic_job_standing_moves`, y cada cambio
guarda las fechas que el trabajo tenía antes (`job_dates_before`) para que
Deshacer las devuelva. `undone_moves_leave_no_trace.sql` compara el trabajo y
su plan enteros antes y después, y falla si una función nueva lee el registro
completo sin decir por qué. Aplicada, ninguno de los 693 trabajos cambió de
paso. Quedan 2 de los 19, sólo con el modo apagado: terminar o entregar un
presupuesto lo convierte en servicio, y eso lo devuelve «Sigue».

La entrega que no ofrecía Deshacer era un dato: un solo trabajo, de prueba y
de abril, sin `status_id`. Podía repetirse, porque la app manda ese id sólo si
alcanzó a cargar los estados. `create_mechanic_job_v1` ahora lo completa.

**Una entrega deshecha seguía siendo la primera (2026-12-21, resuelto con
`20261222080000`).** Medido en producción con rollback: al entregar, deshacer
y volver a entregar, la de verdad quedaba como reentrega en 4 de 4 trabajos.
No avisaba al cliente, y el comprobante y la garantía salían de la
equivocada. Raíz: el libro de entregas no sabía si su movimiento seguía en
pie. `mechanic_job_standing_deliveries` lo deduce de
`mechanic_job_standing_moves`, sin otra regla ni otra columna: la entrega y su
movimiento nacen en el mismo cambio (245 de 245, a 1,2 s como máximo).

Con el botón no había pasado nunca. A mano, sí: cuatro entregas de octubre y
noviembre se devolvieron a los 3 s, 9 s, 27 s y 31 min. Dos tenían
comprobante y pasaron a la entrega real, anotadas en el libro
(`entrega-por-error:20261222080000:`) con lo que decían antes. A una le
faltaba un día de garantía de repuestos. Al cliente de la otra nunca le llegó
el comprobante.

Queda abierto: una entrega devuelta a mano desde el menú cuenta como
reentrega, porque no se distingue de una bici que volvió. La franja con
«Deshacer» dura 10 segundos y la base lo acepta 10 minutos. Dos de las cuatro
se notaron después de esos 10 segundos. Falta ofrecerlo también en el menú
mientras valga.

**R-26 · El estado del trabajo y su factura se escriben desde disparadores
sueltos, no desde un comando por paso (2026-12-06).** Medido al preparar
los estados por etapas del rediseño, con el código vivo de la base.
- `handle_mechanic_job_change` (disparador después de cada cambio en
  `mechanic_jobs`) marca «consumir stock», «reponer stock», «crear asiento»
  y «borrar asiento», pero nunca usa esas marcas. También pone fechas en
  `NEW` después del cambio, donde ya no tienen efecto. El stock y el asiento
  de un trabajo salen sólo de su factura.
- El mismo disparador escribe el estado de la factura. Si el trabajo pasa a
  ENTREGADO, la factura en borrador queda `enviado`; si pasa a CANCELADO, la
  que no está pagada queda `cancelado`. Por eso hay dos nombres para lo
  mismo: `cancelado` (24 facturas) y `cancelled` (17), `enviado` (1) y
  `sent` (4).
- `handle_sales_invoice_change`: cuando una factura confirmada o pagada
  vuelve a borrador o se anula, borra su asiento y marca sus pagos como
  borrados, en vez de reversarlos. Hay un pago marcado así en una factura
  anulada (2026-07-16); falta ver si vino de este camino.

Raíz: cada efecto vive en un disparador distinto, y el estado del trabajo y
el de la factura se escriben el uno al otro.

Arreglo: va dentro del rediseño, en los estados por etapas que el dueño
pidió el mismo día. Sus palabras: «los coworkers crearon esos estatuses…
deberían ser más guiados, por etapas»; «no todos los back and forth son
completamente libres… algunos tendrán que ser registrados y justificados».
- Cada puerta entre etapas es un comando: confirma la factura o la anula
  con su reverso.
- Cada estado de factura tiene un solo nombre, y los datos que ya existen se
  renombran.
- Se borran el código muerto y la función sin uso.
- Lo contable se ensaya en `begin … rollback` contra producción, cuadrando
  antes y después.

Medido el mismo día: en 90 días hubo 647 cambios de estado. 115 fueron
dentro de una misma etapa, 489 hacia adelante, 26 hacia atrás entre etapas
y 17 cancelaciones.

Avance del 2026-12-07 (aplicado en producción a las 10:03 y 10:04):
- **Hecho (B5.3, `20261207190000`):** un solo nombre por estado de
  factura. El traductor `a00_sales_invoices_status_one_name` deja el nombre
  canónico y los 25 viejos se renombraron (41 `cancelled`, 5 `sent`), con el
  libro y el stock iguales antes y después.
  `handle_mechanic_job_change` quedó sin las cuatro marcas muertas y sin
  tocar `NEW` en su paso AFTER. Al cancelar ya no anula una factura
  confirmada: lo hacía desde dentro de su disparador, y el de la factura se
  saltaba la devolución de stock y el reverso (profundidad > 1). Ninguna de
  las 41 anuladas tiene asiento, así que no dejó daño.
- **En sombra (B5.1 y B5.2, `20261207180000`):** las puertas anotan lo que
  harían. El comando de verdad se enciende después de la semana en sombra.
- **Se fue sin que nadie la llamara (`20261231530000`):** `mark_whatsapp_job_quote_sent`, que
  cambiaba el estado sin su comando. Queda una pariente dormida, `mark_whatsapp_conversation_quote_sent`:
  `whatsapp-send` la llama sólo si le piden `markQuoteSent`, y ninguna pantalla lo pide. Si algún día se
  usa, falla: anota un evento (`whatsapp_quote_sent`) que la historia del trabajo no acepta.
- **Abierto:** el borrado del asiento en `handle_sales_invoice_change`, que debería ser un reverso.

**R-27 · El chat de WhatsApp no muestra el trabajo del que se habla
(2026-12-06).** Medido al diseñar el chat del rediseño, con la app de debug
contra producción y con la base.
- En 30 días hubo 62 chats de WhatsApp con clientes, y todos tienen un
  trabajo en `conversation_contexts`; 6 tienen más de uno. Aun así el
  contexto principal es el cliente: el botón de información dice «Vinculado
  a: Cliente» y no muestra el estado, la aprobación ni el saldo.
- «Vincular chat» arma el nombre del vínculo actual sólo con la página
  cargada, que son los activos. Un trabajo terminado cae a `_shortId` y se ve
  como «Trabajo ce919e58» (`_fallbackSelectedLabel` en
  `assign_context_dialog.dart`).
- En PG-00743 el aviso «lista para retiro» salió 70 minutos después de que
  el taller escribiera «está lista» en el chat, porque el estado se cambia en
  otra pantalla. El «aceptado» del cliente quedó sólo en el historial (R-25).

Raíz: el chat lee sólo su contexto principal, y los trabajos vinculados
quedan como datos de búsqueda.

Arreglo: la franja del trabajo del rediseño. El chat lee sus trabajos
abiertos desde `conversation_contexts` y muestra el estado, la aprobación y
el saldo. El estado se cambia ahí con el mismo comando de la tabla. Lo que
pasa en el trabajo queda como una línea en la conversación, y el nombre del
vínculo se lee del trabajo mismo. Está en el lienzo «Ciclo del trabajo,
rediseñado», tablero «El mismo chat, con el trabajo arriba».

Avance (2026-12-07): B2.1, la lectura, está en producción
(`conversation_jobs_v1`, `20261207110000`). B2.2, la franja con el menú de
estado de la tabla y el menú del chat, sale en la 1.0.83; el nombre del
vínculo se lee del trabajo. B2.3, las líneas del trabajo en la
conversación, sale en la 1.0.84 con `conversation_job_events_v1`
(`20261207120000`). Con eso R-27 queda arreglado; se cierra cuando el taller
lo use una semana sin reclamos. Revisión del 2026-12-09: el Mac del taller
siguió en la 1.0.79 hasta el lunes 12-07 (`workshop_command_attempts.app_version`)
y el martes fue feriado: esa semana empieza cuando instale la 1.0.84 o una
posterior.

**R-28 · Lecturas de trabajos sin filtro de taller (2026-12-07).** Medido
al leer `BikeshopService.getJobById` para la franja del chat (B2.2): busca
el trabajo sólo por `id`. De las lecturas de `mechanic_jobs` en `lib/`, 7 no
filtran `tenant_id`:
- 3 en `bikeshop_service.dart` (entre ellas `getJobById`);
- 3 en ventas (`sales_service.dart`, `invoice_form_page.dart`,
  `sales_invoice_editor.dart`);
- 1 en la cuenta del cliente de la tienda (`customer_account_service.dart`).

Hoy no se filtra nada ajeno: RLS lo impide y cada usuario tiene un solo
taller (0 con más de un perfil activo). Pero la regla del repo es que cada
lectura por taller lleve su filtro, y un usuario con dos talleres leería por
`id` sin saber de cuál.

Arreglo: cada una filtra con el taller de su dueño (`workshopCommandScope()`
o `TenantService().getTenantId()`; la de la tienda, con su cliente), y una
prueba de contrato falla si una lectura de `mechanic_jobs` en `lib/` no
filtra `tenant_id`. Va en un bloque propio con la suite completa, no a mitad
de una publicación.

**R-29 · Diálogos que sueltan su campo antes de cerrarse (2026-12-07).**
Medido al probar «No aceptó…» de B3.1: un diálogo que crea su
`TextEditingController` en la función que lo abre y lo suelta (`dispose`)
apenas vuelve `showDialog` lo suelta mientras el diálogo todavía se está
cerrando; la animación de salida vuelve a dibujar el campo con el
controlador ya suelto. En depuración y en las pruebas falla («used after
being disposed») y el diseño se rompe; en la versión publicada no se ve
porque esa comprobación no corre. El de «Deshacer aprobación» (B1.4) lo
tenía y se arregló en B3.1. Una búsqueda en `lib/` encontró 33 casos con la
misma forma en el ERP y la tienda (contraseñas y usuarios de RR.HH. y
Configuración, motivos de notas de crédito y devoluciones, productos,
planillas, pedidos en línea, el chat y el ingreso de la tienda).

Arreglo: el diálogo dueño de su campo, como `showJobReasonDialog` de
`job_approval_block.dart` (un `StatefulWidget` que crea el controlador y lo
suelta en su propio `dispose`, cuando la ruta ya se fue), y una prueba de
contrato que falle si una función suelta un controlador después de
`showDialog`. Un bloque propio, módulo por módulo, con la suite completa.

**R-34 · Un cuarto de las suites de la base no pasa en la copia (2026-12-07).**
Medido corriendo las 410 de `supabase/tests` en la forma de producción, con
y sin las seis migraciones de esa noche: 307 pasan y 103 fallan igual en las
dos corridas (sólo una cambia, con un error menos). Ninguna falla es de los
cambios del día; todas son anteriores, y mientras fallen no cuidan nada:
- 32 de fichas técnicas (`product_spec_*`, transmisión, cadena, neumático);
- 12 de proveedores y abastecimiento, 7 de compras, 8 de gastos;
- 10 de mensajería y Meta, 5 del asistente, 7 de pedidos web;
- 4 del camino antiguo de respaldos, 3 de adjuntos privados, 2 del sitio;
- 13 sueltas, cuatro del taller que van primero:
  `mechanic_job_service_warranty_ledger` (153 bien, 3 mal),
  `workshop_command_outbox` (25 bien, 6 mal), `part_change_rear_cogs`
  (58 bien, 3 mal) y `realtime_broadcast_notifications`.

Avance del mismo día, las del taller primero (pasan enteras en la copia):
- `mechanic_job_service_warranty_ledger` (156): su factura «pagada sin pago»
  se armaba anulando el pago con un `update`, que la guardia de pagos ya no
  deja; ese estado sólo existe en filas antiguas y se arma con la guardia
  apagada para esa sentencia;
- `part_change_rear_cogs` (61): la misma factura confirmada sin las líneas
  del trabajo que en `save_mechanic_job_lines`; ahora se arma desde ellas;
- `workshop_command_outbox` (sus 6 asertos), las de adjuntos privados y la de
  fotos del respaldo: la copia no traía los buckets de Storage
  (`storage.buckets`, diez filas sin dueño); los trae como catálogo global;
- `realtime_broadcast_notifications` (13) y `financial_projection_realtime`
  (16): la copia no traía `realtime`; ahora trae su tabla y su `send` como
  en producción, y al crear la plantilla lee las cinco políticas de quién
  lee qué tema. La segunda además esperaba un solo disparador de
  invalidación por tabla, y `purchase_invoices` lo tiene partido en tres
  desde 20260808210000; ahora mira que juntos cubran las tres operaciones.

- las de fichas técnicas: la copia no traía el catálogo compartido de
  fichas (definiciones, plantillas, sus campos y valores; ninguno es de un
  taller), que siembran las migraciones; ahora lo trae como las palabras
  del buscador. Con una plantilla nueva, el mismo día: de las 35
  `product_spec_*`, 17 pasan enteras y 18 siguen fallando por causas
  propias, que quedan para su bloque;
- siete de compras, enteras: `payment_integrity_guards` (8),
  `purchase_credit_note_kernel` (45), `purchase_goods_receipt_kernel` (34),
  `purchase_supplier_return_kernel` (41),
  `audited_purchase_payment_corrections` (54),
  `credit_balance_cash_settlement` (46) y
  `purchase_invoice_list_read_model` (15). Todas armaban compras sin
  proveedor. Además:
  - la nota de crédito y el reembolso de prueba escriben su asiento antes
    del documento, como los kernels, pero su operación no traía el
    `purchase_invoice_id` del contexto, que es por donde la guardia
    encuentra al proveedor en ese momento;
  - el perfil del usuario salía de los metadatos;
  - el proveedor del otro taller se creaba con la identidad de alguien que
    no es miembro de ese taller;
  - `purchase_invoice_list_read_model` nació roja (2026-07-24): pedía 16
    asertos y tiene 15, y esperaba el estado `closedWithDifference`, que la
    vista nunca devolvió. La vista devuelve `closed_with_difference`, que es
    lo que lee la app.

La plantilla nueva del mismo día (sin `--reuse`) confirmó lo que la copia
ahora trae: pasan enteras `supplier_order_morning_send` (61, los feriados),
`workshop_command_outbox`, las tres de adjuntos y fotos, las dos de
`realtime` y la suite fija de la recuperación.

Las causas vistas en R-30 se repiten: datos de prueba anteriores a una regla
que hoy los rechaza (compras sin proveedor, un perfil sacado de metadatos),
algo que la copia no trae (filas de Storage), o una marca de sesión que dejó
de valer. Arreglo: por familias, en bloques sin horario (sólo pruebas),
cada uno con su causa en el mensaje; la tanda completa se vuelve a medir al
cerrar cada bloque con `bash scripts/db/test_production_shape.sh --offline --all`.

Segunda tanda del mismo día, gastos, nómina y pedidos web (pasan enteras):
- `expense_accounting_operation_trace` (31),
  `expense_journal_rpc_hardening_finalization` (47) y
  `expense_journal_rpc_tenant_scope` (44): borraban los medios de pago del
  taller nuevo, y desde el 2026-08-15 cada taller nace con un terminal de
  tarjeta cuyas condiciones los apuntan; ahora el terminal se borra antes,
  con las llaves revisadas;
- `payroll_statement_reconciliation` (162): comparaba `entry_date`, que es
  una fecha, con un `timestamptz`; sólo calzaba en una sesión con hora de
  Chile, y la de producción es UTC;
- `sales_credit_note_deleted_product` (6), `online_order_tax_classification`
  (34) y `product_tax_classification_rollout` (24): encender o apagar un
  disparador de productos choca con la revisión diferida de la ficha
  (`product_spec_identity_constraint`) que deja pendiente cada producto
  insertado; la revisión se corre ahí y se vuelve a diferir;
- `online_order_official_document_ledger` (35) y
  `online_order_voucher_fiscal_evidence` (44): sus líneas de pedido no
  tenían producto, y desde el 2026-07-18 la reserva de stock lo exige. La
  segunda además pedía 42 asertos y tiene 44 desde el 2026-10-13;
- `online_order_correction_workflow` (51): armaba el pedido ya entregado y
  después le agregaba líneas, que un pedido entregado rechaza; ahora entra
  abierto, recibe sus líneas y se entrega, y la corrección manda la versión
  que leyó;
- `mercadopago_preference_lifecycle` (28): leía la fila única del
  programador, que es un dato (producción la encendió con su secreto);
  ahora mira el valor por defecto de la columna, que es lo que recibe una
  instalación nueva;
- `storefront_sales_contact` no era una prueba: lee la configuración real
  de Viñabike, que ninguna copia sin datos tiene. Pasó a
  `supabase/manual_checks/diagnostics/storefront_sales_contact.sql`, de sólo
  lectura (sus seis condiciones dan `t` en producción);
- `supplier_relationship_foundation` corre ahora entera (346 de 358; antes
  moría en la 38 con 558 errores). Su prueba de dos sesiones abre una
  segunda conexión con `dblink`, que exige una contraseña usada, y la copia
  entra por socket sin ella: esa sección (17 asertos) se salta en la copia
  y lo dice, y corre donde hay TCP. El reemplazo de `vault` de la copia
  dejaba leer los secretos a cualquiera; ahora, como en producción, sólo
  `service_role`.

  De las 12 que quedan, 11 son del camino antiguo de restauración en el
  mismo lugar (`restore_backup`, que la app ya no llama): cuatro
  disparadores de UPDATE de `purchase_invoices` nacieron después de su
  guardia de rehidratación y no la consultan (los dos de resolución de
  proveedor, 2026-08-12; el aviso en vivo y la pasada única, 2026-12-04).
  Restaurar ahí una compra revierte su entrada de stock y rehace su asiento.
  Queda con ese camino. La otra (331) es de permisos: R-33.

El corredor de la copia tenía su propio defecto: con `pipefail`, el
`head -40` que muestra los detalles de una suite fallida cerraba la tubería
y terminaba toda la corrida, sin correr las siguientes ni decirlo. Lo gatilló
el `realtime` nuevo, cuyos avisos llenan esos detalles. Ahora lee hasta el
final y deja fuera los avisos.

`expense_category_account_delete_semantics` no era una prueba vieja: estaba
roja porque producción nunca recibió su arreglo. Es R-35.

Una copia nueva del mismo día, con todo lo que la copia ahora trae, corrió
las 73 que seguían rojas: 21 pasan enteras sin tocar la prueba (mensajería y
Meta, seis; fichas, once entre `product_spec_*`, transmisión y neumático;
los dos kernels de ranking de compras; la de almacenamiento de Android; y el
registro de uso de la investigación del asistente). Quedan 51, que siguen
por familias.

Tercera tanda, el mismo día:
- la copia trae `pg_cron` (sus dos tablas, `schedule` y `unschedule`) con
  las 23 tareas de producción, que llaman funciones y no llevan
  credenciales; se arma con la plantilla, porque una copia de una plantilla
  vieja con `cron` vacío haría fallar a `catalog_search_documents`, que mira
  si una tarea existe. Pasan `database_strain_alert` (25) y
  `catalog_search_documents` sigue en 23;
- tres filas únicas que siembran sus migraciones no existen en una copia sin
  datos, y producción ya las cambió: `transactional_email_delivery_activation`
  (32) y `meta_channel_sweep` (37) las siembran como su migración cuando
  faltan;
  la de Mercado Pago mira el valor por defecto;
- `conversation_read_signal` (12) y `meta_channel_sweep` leían el cuerpo de
  `pg_net` como `bytea`; en producción es `jsonb`;
- `ai_assistant_general_operational_reads` (42): la proyección de riesgo de
  inventario ganó tres campos con el asistente de compras (2026-08-24);
- `ai_assistant_filtered_operational_reads` (27, con R-30): una tarea se
  asignaba a alguien sin perfil en el taller, que la bandeja de trabajo ya
  no acepta;
- `supply_request_category_provenance` (35): exigía que la revisión de una
  necesidad no guardara su familia, y `20260829160000` la guarda a propósito
  (la estampa el servidor); el aserto mira ahora eso;
- `website_versions_keep_menus` (15): suponía que crear una tienda siembra
  su menú, y `handle_new_tenant` ya no llama a `seed_website_pages`; la
  prueba lo siembra con esa función;
- `supplier_product_aliases_and_sku_reservations` pasa 47 de 51 (con R-30):
  sembraba los dos talleres con la identidad de un miembro de uno; quedan
  cuatro de resolución de alias, para la familia de proveedores;
- `online_order_shipment_receipt` (39): el plan de cuentas de un taller nuevo
  no trae la 6402 de transporte (Viñabike creó la suya el 2026-05-19); la
  prueba la siembra.

El corredor también expande los `\ir` de una suite antes de mandarla al
contenedor, donde esos archivos no existen, y cuenta el `error:` en
minúscula de `psql`, con el que fallaba cada inclusión sin que nada lo
viera: 21 suites de fichas dependían de eso. Medido en una copia nueva: 11
que estaban rojas pasan enteras (entre ellas `row_value_conditions`, 216;
`row_cardinality`, 121; `grouped_cardinality`, 78) y las seis que ya
pasaban siguen igual. La copia trae además `product_spec_references`, las
11 referencias de fabricante que una ficha puede citar: con ellas pasa
`product_spec_template_binding` (73).

Revisión de conjunto antes de la noche, en una copia nueva con las ocho
migraciones y sus relecturas aplicadas: de las 54 suites tocadas ese día,
49 pasan enteras; las otras cinco son las tres de recibos de lectura, la de
alias de proveedor y la del camino antiguo de restauración.

Cuarta tanda (2026-12-07 y 2026-12-08, sólo pruebas), 21 suites que pasan
enteras en la copia con las migraciones de esa noche:
- `chat_review_shadow` (21): su plazo de prueba era una fecha fija
  (`2026-12-03 10:00`) que quedó en el pasado, y la base liquida esa
  propuesta como vencida. Ahora se calcula al correr, dos días adelante en
  hora de Chile;
- las de recibos de lectura (`product_spec_research_snapshot`, 36;
  `product_spec_research_snapshot_boundary`, 71;
  `product_spec_legacy_boundary`, 32): el recibo colgaba de un hecho que no es
  lectura del nombre, y desde `20260831290000` sólo cuelga de una (los 1.707
  recibos de producción lo hacen). La tercera ordena además la proyección que
  compara: `results_eq` sin `order by` dependía del orden físico;
- `supplier_product_aliases_and_sku_reservations` (51): sus cuatro de
  resolución le pedían al resolutor de un solo destino, que `20260812040000`
  retiró a propósito (un alias viejo no prueba si la compra era un pack o un
  compuesto); hoy no responde nada y resuelve
  `resolve_supplier_variant_resolution`, que tiene su suite;
- `drivetrain_spec_templates_and_mappings` (10): pedía campos obligatorios;
  desde el contrato de fichas (`20260906070000`) una plantilla dice para qué
  es cada campo en `form_contract.roles`, y ninguno de los 1.399 campos
  compartidos de producción es obligatorio. El pedalier responde con sus ejes
  de compatibilidad desde `20260820220000`;
- el validador devuelve además notas que no bloquean («falta confirmar este
  dato», `blocking: false`): en `chain_connector_spec_contract` (45) y
  `product_spec_legacy_boundary`, válido es «nada que bloquee». El ancho
  montado de un pasador dejó de esconderse con el catálogo revisado del
  2026-09-16 (`20260916080000`), que le puso una ayuda;
- `product_spec_store_words` (14) nació roja el 2026-10-01: comparaba las
  velocidades, que el editor ya llamaba «Velocidades» desde
  `20260916180000`; la promesa (la palabra de la tienda no pisa la del
  editor) se prueba con «Eslabones» y «Largo»;
- la ficha activa manda: una lectura del nombre (`spec_name_reading_evidence`,
  78) y el asistente (`ai_supply_request_draft_batch`, 33;
  `ai_assistant_read_tools`, 88 de 89) juzgan un campo sólo dentro de la
  plantilla que nombra el mapeo de la categoría del producto (los 45 mapeos
  de producción nombran la suya), y la plantilla compartida de cámaras trae
  el aro como dato retirado. Además, las opciones de un campo salen de
  `allowed_values`, que en producción siempre nombra sus valores;
- `spec_facts` es la ficha: tres suites sembraban el espejo
  `product_spec_values`, que el buscador no lee desde `20260821250000`;
- una ficha sale del mapeo de la categoría propia, nunca del padre:
  `supply_need_family_resolution_b1` (85) suponía herencia. En producción 45
  de las 141 categorías hijas tienen el suyo, y las tres sin mapeo con padre
  mapeado no tienen productos activos. La misma prueba arma una ficha
  retirada que un mapeo nombra, estado que la guardia ya no deja nacer, con
  los disparadores apagados para esa sentencia;
- `product_spec_binding_read_performance` (17): un hecho con alcance de
  componente necesita su perfil (`20260914213000`); la prueba lo arma sin
  perfil para su aserto y lo saca antes de la revisión diferida;
- `customer_quotes_foundation` (71): desde la regla del dueño del
  2026-11-03, un agotado sólo se cotiza si su ficha o su marca lo dicen; la
  válvula de prueba lo dice en su ficha, y el límite diario se prueba con el
  neumático a pedido, porque el de stock ya quedó apartado por un pedido;
- `supplier_catalog_feed` (54) y `website_instagram_media` (27): la fila única
  de su programador no existe en una copia sin datos y se siembra como su
  migración; la segunda leía el cuerpo de `pg_net` como `bytea`;
- `supply_need_edit_modes` (65): la firma de 13 argumentos del recibo del
  portal;
- `ai_assistant_read_tools`: la lista de atención cuenta los trabajos con la
  regla de «Trabajos activos» desde el 2026-12-06, y un trabajo terminado sin
  entregar ni pagar sigue activo; el sobre ganó `totalMatches`, y la búsqueda
  de compras se llama con su período, como lo hace el asistente. Le queda un
  aserto de permisos, que es R-33.

Al correrlas apareció R-38, un defecto real. Y el corredor tenía otro: la
plantilla de `--reuse` sólo se rehacía cuando producción tenía otra
migración, así que lo que el script aprendió a traer esa mañana no llegaba
a ninguna copia reutilizada. Ahora lleva la huella del script.

Tanda completa después del despliegue del 2026-12-08, en una plantilla nueva
de la forma de producción: 395 de 410 pasan (el 2026-12-07 en la mañana,
307). Tres que el domingo pasaban fallaron, y ninguna por las migraciones:
- `table_changes_since` (14): el domingo la copia no traía `realtime` y la
  suite creaba una tabla simple; ahora la trae particionada por día y la
  suite abre su día, como `table_changes_broadcast`. Además, crear los
  talleres de prueba emite sus propios avisos de estados, que la suite
  borra antes de contar lo suyo;
- `related_and_fits_read_what_they_need` (30): con el catálogo compartido en
  la copia, el planificador leía de una pasada la tabla chica de la prueba
  (626 filas para un neumático). En producción un neumático real lee 134 de
  7.867 hechos: el arreglo del 2026-12-04 se mantiene. El relleno pasó de 300
  a 3.000 neumáticos, del tamaño real;
- `smart_task_work_tray_kernel` (176): sola pasa entera; en la tanda le faltó
  un aserto, con la máquina cargada.

Quedan 12, cada una con su dueño: permisos (R-33) en
`ai_assistant_read_tools`, `auth_tenant_provisioning_hardening`,
`products_with_sets_schema_stability` y una de
`supplier_relationship_foundation`; el camino antiguo de restauración en las
otras 11 de esa suite, `restore_backup_legacy_columns`,
`restore_backup_missing_images`, `restore_diff_plan_local` y
`posted_invoice_purge_role_guard_local`; la migración nunca desplegada de
Google (R-37) en `google_oauth_tenant_scope`; y una sola cada una
`ai_assistant_runtime_ledger`, `messaging_context_projection` y
`supplier_need_portal_adapter_kernel`, que siguen por familias.

Tanda completa del 2026-12-09 con R-33 (ver «Cerrado»): 402 de 410. Las de
permisos pasan, y también `ai_assistant_runtime_ledger` y
`messaging_context_projection`, que eran de la misma familia. Quedan 8: el
camino antiguo de restauración (11 asertos de
`supplier_relationship_foundation` y las cuatro de arriba), Google (R-37) y
`supplier_need_portal_adapter_kernel`, cuya versión de 7 argumentos no
rechaza sin taller cuando la llama el dueño de la base. El corredor de la
copia tenía otro defecto: dos corridas lanzadas en el mismo segundo sacaban
el mismo nombre de base, la segunda no la podía crear y su limpieza borraba
la de la primera a media prueba. Ahora el nombre lleva el número de proceso.

**R-35 · Una llave con taller borraba el taller (2026-12-07).** Dos llaves
compuestas `(tenant_id, x) → (tenant_id, id)` estaban como `ON DELETE SET
NULL` sin lista de columnas, en tablas donde `tenant_id` admite nulo: al
borrar la fila apuntada, Postgres anulaba también el taller.
- `expense_categories` → `accounts`: pasó. El 2026-04-01 se borró la cuenta
  por defecto de «Gastos Varios» y la categoría quedó sin taller, invisible
  para todos, con 18 gastos de enero a marzo; el 2026-08-12 el taller creó
  otra igual. `20260728013000` lo arreglaba y nunca se desplegó.
- `mechanic_jobs` → `job_statuses`: borrar un estado propio con trabajos les
  quitaba el taller. No ha pasado (0 de 686) sólo porque una guardia de los
  trabajos rechaza ese cambio («Workshop entity tenant is required»).

Arreglo (`20261207237000_tenant_keys_never_clear_the_tenant.sql`, desplegada
el 2026-12-08 con las otras ocho): la categoría suelta sólo su cuenta (`SET
NULL (default_account_id)`), un estado con trabajos no se borra
(`NO ACTION`, igual que hoy pero por su llave), y una categoría nueva o
cambiada no puede quedar sin taller (`CHECK … NOT VALID`). Nada que se vea
cambia. `tenant_keys_never_clear_the_tenant` mira además que ninguna llave
compuesta con el taller lo anule al borrar: probada en la copia, 9 de 9 con
la migración y 5 fallas sin ella; su reverso deja las definiciones como
estaban.

Pendiente, cada uno en su bloque:
- los 18 gastos siguen en la categoría huérfana. Sus asientos ya cargan la
  cuenta correcta (6801 Gastos Varios; dos, 6206), así que el saldo está
  bien y sólo falta el vínculo visible. No se movieron porque cualquier
  cambio a un gasto contabilizado borra su asiento y lo crea de nuevo, con
  número nuevo (`process_expense_change` → `create_expense_journal_entry`):
  moverlos reescribiría asientos de enero a marzo. Medido: 158 de 218
  asientos de gastos se crearon más de un día después de contabilizar su
  gasto; 153 salieron de dos reconstrucciones masivas (126 el 2026-09-19,
  27 el 2026-04-01) y 5 de ediciones sueltas. El arreglo de raíz es rehacer
  el asiento sólo cuando cambia algo contable (montos, fechas, cuentas,
  líneas, estado); con eso, los 18 se mueven con un `update` y la categoría
  vacía se puede cerrar;
- el diálogo para borrar un estado dice «Los trabajos con este estado no
  serán afectados» y, cuando la base lo rechaza, se cierra sin decir nada.
  Debería decir cuántos trabajos lo usan y ofrecer moverlos.

**R-37 · Arreglos escritos que nunca llegaron a producción (2026-12-07).**
R-35 y R-36 tienen la misma causa: una migración del repo con su arreglo, y
producción sin ella. Medido: de 1.005 migraciones con versión, 166 no tienen
sello en producción, todas anteriores al 2026-08-17, cuando
`deploy_migration.sh` pasó a ser el único camino y empezó a sellar cada una
(61 de abril, 37 de julio). Por su encabezado: 31 dicen que se desplegaron
a mano (sin sello), 4 se declaran reemplazadas, 2 dicen que no se
desplegaron (una es la de las categorías de julio), 1 está pendiente y 128
no dicen nada; la de servicios de abril es de estas últimas y nunca se
aplicó. Desde agosto no se perdió ninguna.

Una tercera ya se vio por su suite: `google_oauth_tenant_scope` espera las
tablas por taller de `20260728200000_tenant_scope_google_integrations`, que
se declara «PENDING» y pide un despliegue por etapas con sus funciones Edge;
hoy Viñabike, el único taller, usa la tabla antigua de un solo taller.

Arreglo: recorrer las 166 y, por cada una, comparar lo que define (funciones,
llaves, columnas) con lo vivo. Lo que ya está se anota como aplicado; lo que
falta se despliega con su prueba o se declara reemplazado por una posterior.
Un bloque propio: cada una que falte es un arreglo de comportamiento.

**R-44 · «Las bicis del trabajo» depende de una cabecera que a veces es
la única fuente.** Medido el 2026-12-09: 53 trabajos tienen la bici sólo en
`mechanic_jobs.bike_id`, sin fila en `mechanic_job_bikes`:
- 50 de noviembre de 2025 a mayo de 2026, 47 de ellos entregados y pagados;
- 3 presupuestos anulados del 2 y 3 de diciembre.

`create_mechanic_job_v1` crea el trabajo sin la fila; la fila llega con
`save_mechanic_job_lines_v1` sólo si quien llama la manda. Por eso cada lector
completa con la cabecera a su manera:
- la app y la búsqueda del asistente, filas o cabecera;
- las conversaciones, la mayor de las dos;
- `workshop_active_jobs_internal_v1`, sólo las filas.

La memoria de la bici sólo recorre las filas, así que esos 53 trabajos nunca
llegaron a ella. Hoy ningún trabajo activo depende de la cabecera, así que
las cifras calzan. Arreglo de raíz:
- que el alta cree la fila de la bici de la cabecera en su misma
  transacción;
- completar las filas de los 50 viejos, con sus líneas asignadas a esa bici.

Pasa por la guardia de trabajos pagados (`guard_paid_workshop_child_mutation`)
y por las líneas de facturas pagadas: fuera de horario, ensayado con los
cuadres. Después se sacan los «si no hay filas, la cabecera» de cada lector.

**R-49 · En el ERP web, la vista HTML del editor no carga la letra del sitio
(2026-12-09).** Medido en Chrome, en `project-vinabike.web.app` con la sesión
del dueño: el título «BICICLETAS PARA NIÑOS» del carrusel se rompe en
«BICICLETA / S» y monta las líneas de abajo, y los títulos de Servicios y de
las guías salen en otra letra. vinabike.cl y el lienzo Flutter se ven bien.
- Causa (medida 2026-12-10): en la web, `InAppWebView.loadData` pone el
  borrador en `iframe.src = 'data:text/html,…'` (flutter_inappwebview_web
  1.1.2), un marco de origen opaco. Las direcciones relativas sí se
  resuelven (el editor ya le pone `<base>`), pero una letra se pide con CORS
  y los archivos de letra de vinabike.cl salían sin
  `Access-Control-Allow-Origin`: el navegador la bota. Las fotos no piden
  CORS y por eso cargaban. La primera sospecha (las direcciones relativas)
  era falsa.
- Arreglo (rama `claude/modest-cori-ab3a1c`, 2026-12-10): la regla de
  `firebase.json` para `**/*.{ttf,otf,woff,woff2}` de la tienda lleva
  `Access-Control-Allow-Origin: *`, como cualquier servicio de letras
  público; la prueba `storefront_fonts_test.dart` lo exige (el servidor local
  lo da también, en `_localAsset`). Se publica con la tienda (Firebase
  Hosting), con la palabra del dueño. Verificado en el anfitrión de
  `services/storefront_html/tool/draft_harness/`: contra vinabike.cl las 12
  caras de Oswald y Barlow dan error y el título se desarma; con el permiso,
  las 6 que usa la portada cargan.

**R-50 · En el ERP web, un diálogo del editor sobre la vista HTML no recibe
el puntero ni el teclado (2026-12-09).** Con «Ir a página» abierto, un clic
en su buscador eligió «Productos Destacados» en la página de abajo, Esc lo
recibió la página y la rueda la desplazó; el diálogo sólo se cerró con un
clic fuera de la página.
- Raíz (medida 2026-12-10): el ERP autenticado es una app de afuera
  (`MaterialApp` de `main.dart`) con una app por espacio de trabajo
  adentro (`MaterialApp.router` de `app_workspace_container.dart`). La
  vista se suelta cuando su ruta deja de ser la actual de su navegador, el
  del espacio; `showDialog` usa por defecto el de afuera
  (`useRootNavigator: true`), y un diálogo ahí deja la ruta del espacio como
  actual. Las hojas del editor se abren en el del espacio: por eso sí
  funcionaban.
- Arreglo (misma rama): un solo dueño de «hay algo abierto sobre la app»,
  `OpenOverAppWatch` (`lib/shared/navigation/`), observador del navegador
  de afuera que cuenta sus `PopupRoute` (diálogo, hoja, menú); la vista
  toma el puntero sólo si su ruta es la actual y no hay nada abierto
  afuera. Prueba: `test/unit/open_over_app_watch_test.dart`, y el cableado
  en `website_html_draft_frame_pointer_contract_test.dart`. Verificado en
  el ERP web local: con «Ir a página» abierto el marco queda sin puntero y
  el buscador recibe lo escrito; al cerrarlo, el marco lo recupera. Queda
  fuera un menú hecho con `OverlayPortal` (`MenuAnchor`), que no es ruta.

**R-51 · En el ERP web, cada redibujo de la vista HTML vuelve la página
arriba (2026-12-09).** Medido arrastrando el alto de «Productos destacados»
con la página bajada: al redibujar, la página volvió al carrusel. Así,
cualquier edición directa en la web saca de la vista lo que se estaba
editando.
- Raíz: en la web el editor no puede leer el desplazamiento de un marco de
  otro origen, y la página no se lo cuenta. `websiteHtmlDraftOpenedAt` sólo
  lo restituye donde puede leerlo (macOS y Android).
- Arreglo (misma rama, 2026-12-10): en un marco, la página manda su
  desplazamiento con el mensaje firmado (`vbDraftScroll`, cada 120 ms de
  quietud) y el editor abre el dibujo siguiente de la misma página ahí
  (`websiteHtmlDraftOpenedAt`), como en las apps. El lado de la página,
  visto en el anfitrión de prueba; la vuelta entera, con la app de prueba.

**R-52 · El lienzo Flutter del editor y la tienda no cuentan los mismos
productos en `/productos` (2026-12-09).** En el editor del ERP web publicado,
la página Productos dibujada por el lienzo Flutter y su panel dicen 264
productos, con «Todas 406»; la vista HTML del mismo editor y vinabike.cl
dicen 389, con «Todas 389». El lienzo le muestra al dueño un catálogo que no
es el que ve el cliente: dos dueños de «qué productos están en la tienda».
- Causa: sin buscar todavía. Primero, comparar qué lee el lienzo y qué lee
  el servidor HTML para esa página y sus categorías, y si R-39 (del mismo
  día) cambió una de las dos.
- Arreglo: que los dos dibujos lean el catálogo público de un solo dueño.

**R-55 · Lo que se arrastraba en la vista HTML no era lo que quedaba
(2026-12-10).** El dueño, con el editor publicado: «no puede ser que le
cambie la altura a un bloque y no tengo el preview en vivo de ese resultado
antes de guardar». Medido con el anfitrión de
`services/storefront_html/tool/draft_harness/`: una página de un bloque por
tipo (27) y el inicio real, a 1.440, 1.247 y 390 px, cada arrastre contra el
dibujo del servidor con el valor escrito.
- Causas, cada una con su dueño:
  - el carrusel `.car-fit` se arrastraba en píxeles de pantalla y se
    guardaba ese número como alto de diseño: a 1.247 px quedaba un 13 % más
    bajo (el guion de la página);
  - el paso de «Auto» a un alto cambia la forma en el servidor (`minh`,
    `auto`, `fixed`) y la página no lo sabía (cada familia);
  - el tope del alto mínimo, 800 (900 productos), estaba bajo el contenido de
    tres familias: el borde no movía nada (`heightRange`);
  - las secciones tomaban los cuatro lados al definir uno, desde
    `websiteBlockSurfaceDefaultPadding`, que decía 56–64 donde el diseño
    dibuja 112/88/64: el otro lado saltaba, en el servidor y en Flutter, y el
    panel decía un «por defecto» falso;
  - la cinta, el collage y la ruta ofrecían un relleno que no se dibuja.
- Arreglo (rama `claude/modest-cori-ab3a1c`): el borrador declara lo que
  cambia con un alto (`BlockRenderContext.sizeHints`, `data-vb-fit`) y la
  página lo aplica; el carrusel va en `--chh`; el doble clic se ve al
  instante; topes 3.000 y 1.600; un lado definido va sobre el diseño en los
  dos dibujos (`BlockSurface.paddingVars`, `WebsiteSectionBand.paddingOver`)
  y la tabla dice el diseño; `hasPadding` deja fuera lo que no lo dibuja.
  Ningún bloque de producción tenía relleno (lectura del 2026-12-10): el
  sitio no cambia.
- Verificado: igual en vivo y al guardar en los 20 tipos con alto, los 22
  con relleno y la separación de todos; pruebas en
  `storefront_handler_test.dart`, `block_surface_test.dart`,
  `website_block_surface_spec_test.dart`,
  `website_section_blocks_content_test.dart` y
  `website_html_draft_edit_test.dart`.
- Queda: que esa comparación sea una herramienta que corre sola, no
  guiones de una sesión.

**R-47 · El inicio de un trabajo se inventa al terminarlo y se mostraba como
hora exacta (2026-12-09).** `normalize_mechanic_job_lifecycle_timestamps`, al
terminar o entregar un trabajo sin inicio, guarda como inicio la hora del
término. `get_mechanic_job_time_metrics` la toma como hito registrado, con
prioridad.
- Pasa en 55 de los 156 trabajos terminados desde agosto. «Flujo» mostraba
  esos trabajos con ~0 minutos de ejecución y con «Hito registrado con hora
  exacta».
- Ninguno de los 156 tiene horas de mecánico.
- El tablero sigue pidiendo esos tiempos para todos los trabajos, aunque la
  tabla ya no los muestra (R-04).

Raíz: §2, «un dato depende de que una persona se acuerde» y una regla que
rellena con la hora equivocada. La auditoría completa y el arreglo (un hito
desconocido o inferido con su fuente; nunca inventado) están en
`docs/architecture/metricas-de-operacion-del-taller.md`.

- **2026-12-10, primer paso: los hitos en sombra.**
  `mechanic_job_milestones_internal_v1` (20261210004300) da cada hito con su
  fuente, y nadie la lee todavía.
  - Con la regla completa, el inicio guardado es el del término en 104 de
    los 150 trabajos con «lista» desde agosto. Los 55 contaban sólo los
    trabajos sin «Comenzar».
  - La aprobación guardada en el trabajo tiene el mismo defecto. En 93 de
    168 es un sello del cierre: la conversión del presupuesto al entregar
    (70) o la marca de quien cerró (23). Los hitos la dejan desconocida
    (20261210021700); antes la contaban como la decisión del cliente, y el
    tramo «decisión» del lienzo decía 13,6 h donde son 3,2.
  - La regla de «trabajo de prueba» tenía dos dueños en SQL y queda en una
    sola función (`mechanic_job_is_test_fixture_internal`). En Dart seguía
    con dos; desde el 2026-12-24 queda una, en
    `mechanic_job_visibility_policy.dart`, y el nombre de prueba («Test …» o
    «Prueba …») se juzga en `isTestName` y en `is_test_name_internal`.
- **2026-12-10, segundo paso: las lecturas de la app** (`20261210081853`):
  el tramo de cada trabajo abierto (`workshop_job_tramos_v1`), el detalle de
  un trabajo y los agregados de la sección «Métricas del taller», todas desde
  los hitos y el calendario del taller (R-48).
- **Lo que falta:**
  - la app las lee (la sección, la celda «Etapa» y la tarjeta del teléfono):
    construida el 2026-12-10, espera publicarse;
  - cada uno de los 17 lectores de `started_at` pasa a leerlos, uno por uno,
    con el dueño al tanto de lo que cambia en su Inicio;
  - después, `normalize_mechanic_job_lifecycle_timestamps` deja de inventar.

**R-54 · «El presupuesto sigue vivo» se decide en seis lugares, y sólo los
avisos miran si el trabajo se canceló (2026-12-10).** Medido esa noche en la
inspección (`INSPECCION_DEL_ERP.md`): cancelar un trabajo no cierra su
presupuesto (20 cancelados siguen `pending`), y el envío
(`send_job_quote_v1`), el botón de WhatsApp (`apply_whatsapp_job_action`) y
el enlace del cliente (`respond_to_action_request`) sólo miran el presupuesto
y la fecha. Tres trabajos reales cancelados tienen en el WhatsApp de su
cliente una tarjeta que todavía aprueba (vigentes hasta el 12, el 26 y el 30
de diciembre). Raíz: no hay una regla de «presupuesto vivo»; cada camino
copia la suya. Arreglo: una función de la base que digan los seis y la app
(cancelado, entregado, retiro sin servicio, aprobado, rechazado, vencido); el
toque rechazado ya llega a la campana (`whatsapp_job_action_refused`) sin
mandarle nada al cliente. La bandeja de cotizaciones ya decide el cancelado
como «Trabajos activos» (`20261210063000`). Espera la palabra del dueño,
porque cambia lo que pasa cuando el cliente toca su tarjeta. Liviano: no toca
el guardado. **Vuelto a medir el 2026-12-31:** 25 cancelados siguen `pending`, y uno
de un cliente real tiene una tarjeta que todavía aprueba. El 17-dic nació
`job_quote_open_internal`, que ya mira cancelado, entregado y retiro sin
servicio: falta que la digan el envío, el botón y el enlace.

**R-57 · La barra derecha mide su panel en cada cuadro al abrirse.** Visto el
2026-12-10: los 250 ms de apertura pasan de 48 a 380 px y el panel entero se
vuelve a ordenar a cada ancho intermedio; a media animación su encabezado no
cabe (en debug, franjas amarillas; una prueba que abre la barra y espera con
`pumpAndSettle` falla por desborde). Raíz: lo que se anima es el ancho con que
se ordena el contenido. Arreglo: ordenarlo una vez a su ancho final, pegado a
la derecha, y animar sólo cuánto se destapa (`right_toolbar.dart`, el
`AnimatedContainer` del `build`). Liviano; no urge.

**R-58 · El primer cuadro del ERP se dibuja con el tema de la pantalla de
carga.** Visto el 2026-12-10 en la consola de la web, una vez por arranque:
`Null check operator used on a null value` en `ConnectionStatusPrompt`. Raíz:
«Cargando…» y el ERP son dos `MaterialApp` sin llave en el mismo lugar del
árbol (`main.dart`), así que Flutter los toma por uno y anima de un tema al
otro; en el instante cero rige el de la carga (`AppTheme.lightTheme`), que no
trae `VinabikeThemeRoles`. Dura un cuadro y se recupera solo. Arreglo: que la
carga use `AppTheme.resolve`, como lo que viene después
(`vinabike_theme_resolver_test.dart` fija hoy lo contrario). Liviano; no urge.

**R-67 · Lo que se edita en «Datos y contacto» y «Pagos» del sitio lo pisa la
ficha de la empresa.** Visto el 2026-12-10 leyendo el código:
`CompanyProfileService._buildWebsiteSettings` vuelve a escribir en
`website_settings` el nombre, el contacto, el WhatsApp y los datos de la
transferencia cada vez que se guarda «Empresa», así que una corrección hecha
en el sitio se devuelve sola. Raíz: dos dueños del mismo dato. Arreglo: uno
solo (la empresa) y que el sitio lo edite allí, o que el sitio sea el dueño y
la empresa lo lea. Medido el 2026-12-11: de 17 valores sólo difiere la
dirección como está escrita en el sitio, y «Empresa» no se guarda desde el
2026-07-19, así que hoy no pisa nada; no urge.

**R-68 · «SEO y visibilidad» mira la tienda que ya no existe.** Visto el
2026-12-10 en la app: «Sin build válido · release.json no prueba una
publicación», «Automatización desactivada · rev. 778 pendiente», «Sin
conexión con Google», con la tienda publicada esa misma tarde y Google
conectado. La tienda es HTML en Cloud Run; esa página sigue esperando la
evidencia del build de Flutter. Salió de «Ajustes del sitio»; queda en
`/website/seo`. Arreglo: que lea lo que la tienda de hoy dice de sí misma, o
retirarla.

**R-72 · El mismo producto se vende varias veces, una ficha por proveedor.**
Medido el 2026-12-11 (lo vio el chat de las historias de Instagram): el
cassette Shimano CS-HG200 está en 10 fichas activas y publicadas. El de 8
velocidades 12-32 aparece cuatro veces, de $19.000 a $28.000, dos de ellas con
stock (4 y 2); el de 7 velocidades otras cuatro, una en −1 y otra con 6. Raíz:
cada proveedor trajo su propia ficha, con su código como SKU, en vez de
sumarse como código de proveedor (`supplier_product_aliases`) a la que ya
existía, y no hay comando para unir dos fichas (contrato de identidad,
«Stock negativo publicado…», 2026-11-13). Arreglo: un comando de la base que
una dos fichas —stock, ventas, compras, códigos del proveedor como alias, la
URL web con 301 a la que queda y Merchant— con su pantalla, y que el alta
desde una factura proponga la ficha existente antes de crear otra. Medido
en todo el catálogo el mismo día (1.866 fichas, revisadas a mano tras
agruparlas por marca, tipo de pieza y modelo): 29 productos seguros en 64
fichas y 18 grupos por revisar, casi todos Shimano y KMC; 12 vienen del
catálogo viejo de Betta («NNV…»). El dueño pidió unirlos de la forma más
limpia, con costo promedio ponderado (lienzo «Costo promedio y productos
repetidos», 2026-12-11). Brusco: fuera de horario y ensayado en
`begin … rollback`.
Estado el 2026-12-11 en la noche: la base tiene la tarjeta de costo promedio
(`20261212000000`), unir (`20261212001000`) y separar (`20261212003000`). Se
unieron 28 grupos y se separaron 14 tras el reclamo del dueño (variantes:
contrato de identidad, «Unir y separar fichas…»): quedan 14 uniones, 27
grupos por revisar y 7 descartados. La pantalla (pestaña «Costo», «Fichas
repetidas», «Unir», «Separar») está commiteada en `main` sin publicar. Falta:
que el alta desde una factura proponga la ficha existente antes de crear
otra.
**Cerrado el 2026-12-12.** La pantalla salió en la 1.0.96. El alta desde una
factura: repetidas contra el catálogo de hoy las 11 líneas que crearon fichas
repetidas, el buscador ponía la correcta primera en 9 y la persona eligió
«Producto nuevo» igual. La fila marcada como nueva ahora dice «Ya existe ·
Muy parecido» con la ficha y «Usar esa», y el pie cuenta cuántas nuevas ya
existen, sin frenar la creación. La misma medición destapó una oferta
equivocada (volante FC-TY301 «C/ Cubre» contra «s/cubre cadena»): el
cubrecadena es ahora una variante que separa (contrato de identidad, sección
del 2026-12-12). Resultado: 8 fichas ofrecidas de 11, las 8 correctas. Los 27
grupos «Por revisar» quedan para revisión humana en «Fichas repetidas».

**R-73 · La cuenta Inventarios (1105) está en −$7,4 millones con la bodega
valorizada en +$5,8 millones.** Medido el 2026-12-11: 1105 suma las compras
contabilizadas (+$6,8 M) y resta los costos de venta (−$4,4 M), los pasos a
consumible del taller (−$8,0 M, abril a julio) y los ajustes de conteo
(−$1,7 M neto), pero el stock inicial cargado en noviembre de 2025 (623
movimientos `initial`) nunca entró a la cuenta. Además el costo de cada
producto es el último que alguien anotó, no un método que acepte el SII
(FIFO o promedio ponderado, art. 30 LIR). Arreglo: adoptar costo promedio
ponderado con su tarjeta de existencias y, al adoptarlo, un asiento de
regularización que deje 1105 igual a la bodega valorizada.
**Cerrado el 2026-12-12** (`20261212100000_inventory_account_matches_stock`).
El dueño: «no tenemos contador… tú decides qué es lo mejor». Una operación de
inventario hizo tres cosas:
- 114 movimientos `ledger_reconciliation` llevan cada tarjeta de costo al
  stock de su ficha, sin tocar la ficha: la ficha había cambiado sin su
  movimiento, o un movimiento viejo tenía el signo cambiado.
- AC-04057 (`opening_balance`): las 623 cargas de stock inicial, $13,36 M a
  su costo de partida, entran a 1105 contra Utilidades Retenidas (3201). Es
  mercadería anterior a los libros, no ganancia del año; $7,98 M eran de
  productos que después pasaron a consumible del taller, y por eso el paso a
  consumible había dejado la cuenta en negativo.
- AC-04058: lo que sobraba, $0,70 M, va a Diferencias de Inventario (6198).
  Son diferencias de costo (las salidas usaban el último costo anotado) y de
  conteo.

Read-back: 1105 = bodega a costo promedio = $5.293.836, y `just db-accounting`
con los mismos tres descuadres de antes. **Corrección del 2026-12-14:** las dos
cifras cuadraban y las dos estaban infladas en $53.438; la tarjeta no restaba
el descuento de las facturas de compra (ver «Cerrado», costo promedio). La trampa del ensayo: un grupo de
fichas unidas se arma con la ficha que quedó aunque no tenga movimientos
propios. Su stock llegó por el traspaso de la unión, que la tarjeta no cuenta,
y sin ella el ensayo «cuadraba» una ficha que estaba bien (S59425).
**Corrección del 2026-12-17:** igualar la tarjeta a la ficha dio por buenas
unidades que nunca existieron. La ficha tenía stock revivido al corregir facturas
de compra (ver «Cerrado»). Una diferencia entre la tarjeta y la ficha se explica
antes de igualarla; lo único que prueba la ficha es contar.

**R-74 · Dos sistemas de «tareas del trabajo», uno muerto (2026-12-12).** La
pestaña de tareas por línea (`TasksTabView`, montada en la tabla de trabajos,
el detalle y el calendario) lee y escribe `mechanic_job_tasks` con su propio
servicio (`lib/modules/bikeshop/services/smart_task_service.dart`, que se
llama igual que el núcleo de tareas). Medido el 2026-12-12: 354 filas, todas
automáticas de antes del 29 de septiembre, ninguna hecha y ninguna creada por
una persona en toda la historia. Las tareas de verdad viven en `smart_tasks`
con `linked_job_id`. Cada apertura de un trabajo carga una pestaña y una
consulta que nunca trajeron nada útil. Arreglo: sacar la pestaña, el servicio
y las lecturas; la tabla queda como historia hasta decidir su archivo. Es un
cambio visible de la app: sale en la tanda siguiente sin esperar la palabra
del dueño (2026-12-12).
**Corregido el 2027-01-02:** la pestaña no está muerta entera. Las casillas sí (354 filas, la última del 29 de
septiembre), pero ahí se leen también «Qué incluye» y las indicaciones de cada línea (`JobLineInstructions`), y en el
teléfono es su única entrada. Sacarla sin más esconde eso. Arreglo: dejar la pestaña con las instrucciones y sacar las
casillas, el avance, el servicio y sus lecturas.

**R-75 · La preparación de Mac y Android depende de un archivo que GitHub
borra a los 30 días (2026-12-12).** Para fijar desde dónde cuentan las notas,
`scripts/releases/resolve_paired_release_notes_base.mjs` baja la evidencia de
la última publicación de Android (`gh run download`, artifact
`vinabike-erp-android-release-evidence`), que `android-release.yml` guarda
con `retention-days: 30`. Si pasara un mes sin publicar Android, la
preparación caería con «gh could not resolve the paired release-note
baseline», sin decir que el archivo venció. Medido el 2026-12-12: 163
publicaciones de Android desde el 26 de julio, el hueco más largo de 9,4 días
(14 → 24 de octubre). Raíz: la evidencia de una publicación vive menos que
el uso que se le da. El commit publicado ya lo dice GitHub en la corrida
misma (`head_sha`, que el script ya comprueba por REST); el archivo sólo
aporta el `from_commit` cuando se vuelve a publicar el mismo commit, y esa
corrida es reciente. Arreglo: tomar el `head_sha` de la corrida y bajar el
archivo sólo en ese caso, con su prueba en
`resolve_paired_release_notes_base.test.mjs`. No es lo que pide la nube: la
comprobación posterior a publicar (`publish_android_workflow.mjs`) también
baja el archivo, y por eso el entorno de la nube necesita los dominios de
artifacts de GitHub. Sin apuro; en una ronda propia.

**R-77 · La ficha que queda de una unión no muestra sus otros proveedores
(2026-12-12).** «Unir» guarda los SKU y códigos de las fichas unidas en
`products.alternate_codes`, un arreglo de texto sin proveedor: sirve para
buscar y escanear, pero la ficha no lo muestra ni dice de quién es cada
código. Medido: las 7 fichas Shimano que quedaron de una unión tienen entre 1
y 3 códigos así (el cassette CS-HG200-7: Andes Industrial S61433 principal;
23309 de Comercial Ciclo y NNV33 de Betta Bikes sólo como texto). El dueño
esperaba ver en la ficha todos sus proveedores con el código de cada uno.
Arreglo: guardar el código con su proveedor (una fila por proveedor y código,
sembrada desde las fichas unidas y las compras) y mostrarlo en la ficha. Es
visible: va primero a un lienzo.

**R-78 · La lista de productos baja el catálogo entero y lo guarda 5 minutos
(2026-12-12).** `InventoryService.getProductsForList` pide las 1.714 fichas
(`fetchAll`, en páginas de 1.000) y la lista pinta esa copia mientras no
venza; sólo la vence lo que escribe por el mismo servicio. Después de unir la
ficha vieja del TX50 a su juego, la lista siguió mostrando la ficha con 4
unidades y el juego en 0. «Unir» y «Convertir en juego» ya la vencen al
terminar, y la lista abierta se relee
(`product_list_copy_after_catalog_command_test.dart`).

**Cerrada el 2026-12-19** (`20261219120000`). En producción, con el catálogo
real, la primera página pesa 267 kB y tarda 23 ms (50 con búsqueda), contra
4.530 kB cada vez que se abría la lista; las cifras calzan una a una con las
de la lista anterior. De paso: exportar el catálogo dejaba fuera lo que pasaba
de 1.000 fichas, porque pedía la tabla sin paginar.
`inventory_catalog_page_v1` filtra, ordena y cuenta en el servidor. Los avisos
de fichas, composición de juegos, categorías, marcas del taller y perfiles
vuelven a pedir la página visible. El primer aviso se atiende enseguida. Una
ráfaga deja una lectura pendiente hasta que transcurren dos segundos sin
avisos y la lectura anterior termina. El `IndexedStack` mantiene animaciones
activas en las pestañas ocultas. `Visibility.of` detecta la pestaña oculta y
aplaza el refresco hasta volver. La copia de cinco minutos sólo sirve para
operaciones de catálogo completo y respaldo. La lista no la pinta al abrir.
Con 5.000 fichas inventadas, la primera página por nombre (100 fichas y 10
piezas) pesó 225.707 bytes frente a 10.142.244 del catálogo, ambos en
`jsonb::text`. Mediana de la función 16,70 ms, p95 17,57 ms, sin red.
`catalog_page_parity_test.dart` y `test/fixtures/catalog_page_parity.sql`
comparan el filtro Dart con SQL. El ensayo local dio cero diferencias en
61.594 casos. Repetir con `benchmark_inventory_catalog_page.sql` para medir
el peso de ambas lecturas con los mismos datos.

**R-80 · Anular una recepción de compra exige el stock en la ficha original
(2026-12-12).** `void_purchase_goods_receipt` frena con «Insufficient current
stock to void receipt line» si la ficha recibida ya no tiene las unidades.
Después de «Unir» o de «Convertir en juego» la ficha queda en 0 y la
recepción no se puede anular: 3 líneas de recepción son hoy de fichas unidas
o de juegos (23 recepciones desde el flujo nuevo). Es una regla rígida: la
anulación debe seguir a la ficha que quedó o a las piezas, como ya hacen
`restore_purchase_invoice_inventory` y `restore_sales_invoice_inventory`
desde `20261212200000`.

**R-81 · El stock del proveedor se lee del texto de la pantalla con patrones
escritos a mano (2026-12-12).** Medido ese día: sólo RBX se usó (63
revisiones y 16 búsquedas, hasta el 31 de agosto). Una de cada cinco
revisiones salió «ilegible», 24 salieron «no encontrado» sin saber cuántas
eran fallas de lectura, y 2 búsquedas encontraron la sesión caída. Derman,
Droppbike y MKR están habilitados y nunca corrieron, y el chat del asistente
no lo usa: contesta stock del proveedor «no verificado». Raíz:
`readSupplierPortal` aplica patrones (`stock_pattern`, `in_stock_pattern`…)
al texto visible tras una espera fija de 2,6 s, y un rediseño del proveedor
lo rompe sin aviso; lo que la tienda misma publica no se lee: Droppbike
entrega por su conexión WooCommerce pública «25 disponibles» y el precio
exacto, sin clave. Arreglo: leer datos estructurados (la conexión oficial de
la tienda, el JSON que su página pide tras el ingreso, la ficha schema.org
que publica para Google), por el servidor cuando la conexión es pública y por
el navegador del ERP cuando hay clave o Cloudflare (Belda bloquea todo lo que
no es un navegador); un modelo sólo como último recurso y con la cita
comprobada contra la página; la identidad del producto antes que el stock;
salud por proveedor con detección automática del método; y una herramienta
del asistente que reutiliza lo leído hace pocos minutos. Dónde:
`lib/shared/services/supplier_portal_reading.dart`,
`supplier_portal_headless_runner.dart`, `supplier_availability_service.dart`
y `supabase/functions/_shared/ai_agent/`. No toca plata ni el taller; se
empieza el 2026-12-12 con la lectura por el servidor.

*Avance 2026-12-13, la parte del servidor, publicada.* El asistente tiene
`check_supplier_stock` (`20261213030000` a `20261213050000`,
`_shared/supplier_catalog/store_reader.ts`): lee el archivo del proveedor
(MKR, exacto) y la conexión pública de su tienda (WooCommerce, Shopify,
VTEX); el método detectado y la salud de cada proveedor quedan en
`supplier_store_sources` y cada lectura en `supplier_store_readings`.
Probado con el turno real del dueño: MKR E215, 1.226 unidades, lista $7.549
y oferta $5.285 netos, lo mismo que dice la base. Ese turno mostró además
que una tienda que no contestaba una vez quedaba una semana como «no publica
catálogo» sin reintento; corregido el mismo día (`20261213050000`): sólo lo
detectado descansa una semana, y tres fallas seguidas descansan 6 horas.
Medido esa noche con los tres proveedores a los que se les compran motores:
RBX pide clave, la tienda de Derman estaba en mantención (503 a todo) y la de
Comercial Ciclo no contestó ni al servidor ni a un equipo fuera de Chile. Los
tres son del navegador del ERP.

*Avance 2026-12-13, el camino por el navegador del ERP, en la 1.0.102.* Lo
que el servidor no puede leer lo lee la app de quien pregunta, sin ventana y
con la sesión del Navegador del ERP, dentro de la misma respuesta
(`20261213060000`, `lib/shared/services/supplier_store_browser_reader.dart`,
`assets/browser/supplier_store_reader.js`; el puente entre el gateway y la
app y sus reglas están en `docs/architecture/supplier-relationship-domain.md`
§11.1). Lee la tabla del portal por sus encabezados, la conexión de la tienda
desde adentro de la página y, si no, la página de resultados (los datos que
publica para Google, una tabla o las tarjetas), con la identidad del producto
antes que el stock. La salud del navegador se cuenta aparte por proveedor, y
una tienda que al servidor nunca le contestó va derecho al navegador. Probado
en la app contra producción: Outside Sports, 8 llantas con precio en 25 s;
Belda, protegida; RBX, «pide iniciar sesión»; Derman y Comercial Ciclo, sin
respuesta desde un equipo fuera de Chile. Medido de paso: el portal de RBX
muestra precios netos ($2.350 contra $2.230 netos pagados) y su sonda no lo
decía; corregido en la base (`need_search_adapter.result_schema.price_basis`).

*Avance 2026-12-13, el precio dice de quién es.* Con la 1.0.102 recién
publicada el dueño leyó precios de un proveedor donde el taller compra con
cuenta y eran los públicos de la tienda, leídos sin la sesión, sin que la
respuesta lo dijera: «al agente debió haberme advertido eso». Raíz: el
camino llevaba el precio y no de quién era; nada sabía que el taller tiene
cuenta ahí ni con qué sesión se leyó, y mi prueba en vivo comprobó que
llegaban precios, no cuáles. Arreglo (`20261213070000`, §11.2 del documento
de proveedores): cada lectura dice con qué sesión se hizo, la respuesta
parte por la advertencia cuando no es la de la cuenta, y la app entra con
la clave guardada antes de leer. La advertencia quedó en producción esa
misma hora, para cualquier versión de la app; el ingreso va en la 1.0.103.

*Avance 2026-12-13, RBX entra solo y se le busca como él busca.* El dueño,
con horas de trabajo encima: «llevas horas trabajando en esta mierda y aun
no funciona». Tenía razón, y por dos causas mías. Una: dejé el ingreso de RBX
«para una persona» por una regla vieja (nada desatendido manda la clave por
HTTP), cuando él ya había declarado ese transporte para ese portal y lo que
pidió desde el principio fue que el asistente usara las claves guardadas.
Dos: di el camino por probado con una página simulada y nunca entré de
verdad. Entrando, aparecieron en una hora cuatro fallas que ninguna prueba
simulada mostraba:

- el lector no usaba la declaración legacy (ahora sí, §5 del documento de
  proveedores: mismas páginas exactas, mismo destino exacto);
- el descanso de 6 horas del navegador contaba «pide iniciar sesión» como
  falla: una sola lectura ilegible después de cuatro pedidos de sesión dejó a
  RBX descansando justo cuando ya se podía leer (`20261213080000`);
- el buscador de RBX sólo encuentra el comienzo del nombre, sin plural ni
  tildes, espera las eñes en Windows-1252 y su «no hay» es una página de
  «Error interno en el servidor»: buscarle «motor», «sellado» o «pastillas»
  no traía nada (§11.3, `20261213084300` y `20261213091100`);
- «cadena 11v» leía las 33 cadenas y decía «no tiene», porque el catálogo
  escribe «11 VEL».

Probado contra producción con la sesión del portal borrada antes: el
asistente entró solo y contestó piñones de 8 velocidades y pastillas para
Shimano con los precios de la cuenta, en 39 s.

La misma prueba en una tienda con formulario corriente (Droppbike) mostró
la quinta: el ingreso automático nunca había funcionado en WooCommerce. El
script enviaba el formulario sin su botón, la tienda lo ignoraba sin error,
y el asistente decía «la clave no entró: revisa el acceso con el proveedor»
con una clave buena (§11.2). Corregido y probado desde una sesión borrada.

*Avance 2026-12-13, todos los proveedores medidos.* El dueño pidió que
queden con la verificación automática todos los de repuestos y accesorios, y
todos a los que se les compró y tienen portal. Se probó cada uno desde la app
de prueba y después con el asistente (la tabla, en §11.4 del documento de
proveedores). Lo que era un dato del proveedor quedó en la base
(`20261213104700`): la sonda de Andes con su buscador por ruta, cómo dice que
hay sesión (una llave del almacenamiento local, porque no muestra enlace para
salir) y su precio neto; el sitio donde se midió cada dato; y las notas «se
cotiza» (TeknoBike, RaceLub) y «es un mercado» (AliExpress), que el asistente
dice en vez de «no contestó». De un proveedor sin sitio en su ficha (Vittal)
dice eso y que se le cotiza. En el lector: WooCommerce no encuentra «camara
29» y sí «camara aro 29», y lo que trae una búsqueda más ancha se filtra por
identidad; el buscador de Andes no entiende tildes, y una búsqueda de página
con tildes que no dice nada se repite sin ellas; un sitio Wix que el
navegador sin ventana nunca termina de cargar se da por cargado cuando el
documento está listo. Probado con el asistente: Derman (neto) y Droppbike
(+ IVA, con cantidades) con la sesión del taller, Andes con siete cámaras 29
netas, TeknoBike y RaceLub como «se cotizan». Medido de paso: el sitio
mayorista de Derman sí contesta desde fuera de Chile.

*Avance 2026-12-13 tarde, el archivo de MKR.* El dueño, con la tienda de
MKR abierta: «sí tiene cámaras 29, weón». Su archivo no trae cámaras de
rueda y un proveedor con archivo nunca se leía por su tienda; además «29»
calzaba dentro de un código. Arreglado en la base (`20261213200000`): si el
archivo no trae lo buscado, la tienda entra, y un número calza sólo como
número.

Ese arreglo rompió la lectura y lo vi al repetir su pregunta en la app: con
MKR eran seis tiendas con cuenta en un solo pedido, la app acepta cinco y
descarta entero un pedido más largo, sin anotar nada. Ninguna tienda se
leyó, el servidor esperó sus 40 s y el asistente contestó con lo leído
antes y «ahora estoy volviendo a leer», que no era cierto. Duró unos 25
minutos y nadie preguntó en ese rato. Arreglo en el gateway: pedidos de a
cinco, todos a la vez; `supplier_browser_request_limit_test.dart` compara el
tope del gateway con el de la app y con el de las apps instaladas. Probado
con la misma pregunta: seis tiendas leídas en 19 s y las cuatro cámaras 29
de MKR en la respuesta.

*Avance 2026-12-13 tarde, «todas las opciones».* El dueño pidió una tabla
de todas las opciones para comprar cámaras 29 y el asistente revisó tres
proveedores: «solo 2 putos proveedores responden?». Dos causas. Sin nombres,
la revisión de stock tomaba a los cuatro que más nos venden eso y cinco
tiendas como máximo, y el modelo además nombró a los tres que ya estaban en
la conversación; RBX y Comercial Ciclo no entraban. Y Andes salió ilegible
porque cambié la firma del servicio que lee su sonda con la app de prueba
abierta y sólo hice reload (`AGENT_MACOS_APP_CONTROL.md`). Arreglo
(`20261213190000` y el gateway): sin nombres entra todo proveedor con cuenta
que nos vende productos, las tiendas usan el tope de 10 del recibo, y la
herramienta le dice al modelo que no nombre a nadie para «todas las
opciones». Probado con la misma pregunta: cuatro proveedores con precios de
la cuenta.

Un error mío de esa ronda, medido antes de que llegara a alguien: hice que
el gateway pidiera leer Derman en el sitio de su cuenta. La app publicada ya
hace ese cambio sola y rechaza un pedido cuyo sitio no es el de la ficha, así
que Derman quedó ilegible quince minutos (nadie preguntó en ese rato). Se
volvió atrás y el dato se sacó de la base (`20261213112000`).

**Falta:**

1. Un catálogo ancho no se alcanza a leer entero en una respuesta («rayo
   262»: más de 140 rayos, se leen 110 y sale `unreadable`). El arreglo es
   pedir sólo el marco de resultados desde adentro de la página, no la
   página con sus siete marcos, y decirle al asistente que fue por ancho.
2. Comercial Ciclo no contesta desde un equipo fuera de Chile: su lectura
   sólo se puede probar desde el taller. Medido el 2026-12-13: el nombre
   resuelve a un servidor en Chile y la conexión ni siquiera se abre desde
   el Mac del dueño, que sale a internet sin VPN fuera de Chile; es un
   filtro por país. Comprobado el 2026-12-14 con Globalping
   (`api.globalping.io`, gratis y sin cuenta, sólo se le da el nombre público
   del sitio): es la forma de saber si un sitio bloquea por país o está
   caído, sin moverse de lugar. El dueño no va a pagar una VPN y no hace
   falta: el ERP del taller, abierto allá día y noche, lo lee para quien
   pregunta desde fuera (`20261214070000`, documento de proveedores §11.5).
   El mismo día el taller la leyó con la cuenta y dejó la muestra de su página:
   precios sin signo y un buscador de frase tal cual. El lector ya los
   entiende; falta repetir «camara 29» cuando el equipo del taller tenga esa
   versión, y saber su stock, que la lista no dice. Al reiniciarse el ERP del
   taller la lectura quedó en «hay que iniciar sesión» sin usar la clave: el
   tema del sitio esconde la página mientras carga y el lector no veía el
   formulario. Cerrado el mismo día (documento de proveedores §11.5). Tampoco
   dicen su stock Andes ni
   RBX: muestran el botón de agregar en todos los productos que se miraron (48
   y 10), así que el botón no prueba que haya. La búsqueda de necesidades
   (`supplier_portal_headless_runner`) no usa la declaración legacy; con la
   sesión que el asistente deja abierta ya lee, pero sola sigue pidiendo a
   una persona.
3. El repaso de la mañana.
4. Un modelo que lea la página entera cuando salga `unreadable`
   (`supplier_store_sources.browser_last_failure_status` dice en qué
   proveedores, y `unreadable_page` guarda el armazón de la última).
5. Retirar los patrones de `readSupplierPortal`, que la revisión por código
   exacto todavía usa.
6. Cerrado el 2026-12-14: la identidad compara los números enteros (la «M3629HL
   700c» ya no sale en «llanta 29»), lo que es para la pieza queda detrás de
   la pieza, y con eso una búsqueda de página que no trae nada se repite con la
   palabra sola, por todas sus páginas. Probado en vivo: «cadena 9v» en Andes
   pasó de ilegible a la única de 9 velocidades entre sus 43 «cadena».
7. Cerrado el 2026-12-14: un repuesto de moto queda al final, como parecido
   (`_motorcycle` en `supplier_store_browser_reading.dart`), y no entre los de
   bicicleta. Sólo por marcas y modelos que ninguna pieza de bicicleta lleva en
   el nombre, comprobado contra el catálogo y el archivo de un mayorista: los
   códigos sueltos («NS 180», «CB-531», «SX-12») y «100 cc» son de bicicleta.
8. Belda bloquea todo lo que no es un navegador de persona (Cloudflare) y
   eso no se rodea: el camino es que entregue un archivo, como MKR, y
   pedírselo es del dueño.
9. Un pedido que la app descarta no deja rastro: el servidor espera los
   40 s y el modelo dice «se está leyendo». El tope de tiendas ya tiene su
   prueba, pero cualquier otra forma que la app no acepte callaría igual.
   Falta que la app anote el descarte (o el inicio de la lectura) para que
   el servidor diga «no se leyó» en vez de «se está leyendo».
10. Cerrado el 2026-12-14: el «no tiene» de un computador con la versión
   anterior del ERP pasaba por cierto, y una tienda caída salía como «se está
   revisando». La lectura dice con qué lector se hizo y el sitio caído tiene su
   propio estado (`20261214170000`, documento de proveedores §11.5).
11. Cerrado el 2026-12-14: donde la portada es el ingreso con sesión y sin ella,
   el lector entraba de nuevo en cada lectura (18 ingresos en cinco minutos a un
   mismo portal). Un proveedor puede bloquear una cuenta por eso. Ahora usa la
   sesión que haya y entra sólo si el portal la pide.

**R-82 · «Diagnóstico de Google» de la ficha de producto falla siempre
(2026-12-13).** Medido en los registros: el sábado 12-12, entre las 13:01 y
las 19:28 de Chile, `google-product-diagnostics` respondió 500 las 15 veces
que se pidió; en tres días anteriores de la misma semana nadie la llamó.
Causa: la función exige la variable `GOOGLE_SEARCH_CONSOLE_SITE_TENANT_ID`
cuando existe `GOOGLE_SEARCH_CONSOLE_SITE_URL`, y en el servidor está la
segunda y no la primera (lista de nombres leída ese día). Raíz: la misma de
R-37; el dueño de la propiedad de Search Console quedó a medio pasar de «un
solo taller» a «por taller», y la regla vive en una variable que nadie creó.
`google-oauth-callback` tiene la misma condición. Arreglo: que el dueño de la
propiedad se lea de la base (o crear la variable, si se queda como defensa) y
una prueba que llame la función con la configuración de producción. Liviano;
no toca el guardado.
Revisión del 2026-12-27: abierta; el 12-26 falló las dos veces que se pidió.

**R-83 · Las notificaciones del ERP se releen unas 900 veces al día
(2026-12-13).** Viernes 12-11 en horario del taller: `GET erp_notifications`
926 veces, el 10,3 % de lo que pidió el ERP y el segundo pedido más frecuente
después de los mensajes. Sin entrada hasta hoy. Falta medir qué lo gatilla
(`notification_service.dart` tiene nueve lecturas de esa tabla); lo probable
es una relectura de la lista por cada aviso, el vicio de R-20.

Revisión del 2026-12-20: 1.014 el viernes 12-18 en horario del taller
(10,9 %), 551 el sábado por la mañana y 432 entre las 17:30 y las 20:50 del
sábado, donde ya es **el pedido más frecuente** (29 %) con el taller cerrado. No
depende de que haya trabajo: sigue siendo lo primero que falta medir de esta
entrada.

Medido el 2026-12-27 sobre el miércoles 12-23 (1.003 pedidos, 11,5 %: el más
frecuente del ERP). **Es el reloj, no los avisos.** Cada relectura son dos
listas (`loadOnlineOrderAlerts` y `loadNotifications`, 304 veces cada una) más
el conteo del día. En la conexión del taller, 83 de 88 fueron cada cinco
minutos exactos: `_erpNotificationsLiveReadEvery` en `lib/main.dart` relee
aunque el canal en vivo esté sano. La otra conexión, con varias apps abiertas,
hizo 216, y 17 tenían el ritmo de un minuto del canal caído. Arreglo: con el canal sano no se
relee por reloj; se relee al reconectar y al volver a la app, y las dos listas
son un solo pedido.

**R-84 · El pago de la tienda pide el costo de despacho antes de saber la
región (2026-12-13).** Visto en el navegador, escritorio y teléfono: al abrir
`/checkout` con un producto, `quote_public_online_shipping` responde 400 y
queda un error en la consola; la página se ve bien y el total espera la
región. Raíz: `checkout_page_script.dart` cotiza al cargar con la región
vacía. Arreglo: no cotizar sin región. Chico; viaja con la tienda.
Revisión del 2026-12-27: sigue igual, un 400 por cada vez que se abre el pago.

**R-86 · El chat del asistente no dibuja tablas (2026-12-13). Cerrada el
2026-12-14.** El dueño pidió dos veces «una tabla comparativa» de proveedores y
el asistente contestó «como aquí no se ven bien las tablas, te lo dejo en
lista». Raíz: el globo usa `MarkdownBody`, que reparte el ancho en partes
iguales, y en la columna del chat dejaba una letra por línea (2026-08-23); en
vez de arreglar el dibujo se le prohibió al modelo usarlas. *Hecho:* la
respuesta se separa en texto y tablas antes de dibujarse
(`ai_assistant_answer_blocks.dart`) y la tabla tiene su propio dibujo
(`ai_assistant_answer_body.dart`): cada columna a su medida, los nombres se
doblan y, si aun así no cabe, se desliza con la primera columna fija. Mientras
se escribe muestra sólo filas completas. El servidor la permite sólo a la app
que sabe dibujarla (cabecera `x-vinabike-ai-tables`): una instalada antes sigue
recibiendo la lista. Probado con su misma pregunta en la app contra producción:
trece cámaras de cinco proveedores con precio y stock, en 60 segundos.

**R-87 · Un aviso del taller no sabe si llegó (2026-12-14).** El aviso
queda «enviado» al entrar a la cola de salida; lo que Meta o Resend digan
después no vuelve a él. Medido: 6 de 218 WhatsApp «enviados» nunca llegaron
(5 con 131026, número sin WhatsApp, y una entrega cuyo comprobante no estaba),
y los 24 correos de avisos no tienen un solo evento de Resend, porque
`record_transactional_email_provider_event` sólo reconoce
`transactional_email_outbox`. Raíz: el estado de entrega vive en el mensaje
(`messages.external_status`) o en el proveedor, y el aviso no tiene un campo
para el resultado. Arreglo: un resultado de entrega propio del aviso
(`delivery_outcome`: entregado, leído, rechazado, sin confirmar) que escriben
el receptor de Meta y el de Resend, leído por la pantalla, la lista
«Recientes» y el trabajo; y marcar la ficha cuando el número no tiene
WhatsApp. El 2026-12-14 sólo se corrigió la cuenta de la pantalla
(`20261214060000`). Liviano; la parte visible va con lienzo.

Avance del 2026-12-19 en el espejo, `20261220020000` (también R-105).
«Hoy» consulta la entrega del mensaje enlazado al aviso de retiro o
presupuesto. Una recepción o entrega antigua no requiere llamar. El 131026
también admite restricciones del destinatario, así que se ofrece llamar
sin dar por seguro que el número no tiene WhatsApp. Sigue abierto el
resultado propio de cada aviso, incluidos los correos y sus otras pantallas.

Medido el 2026-12-31: en 60 días, los 38 avisos por correo que salieron
llegaron. El resultado que manda Resend ya se guarda y calza con el aviso por
`provider_message_id` (53 de 53 sin cola propia quedan en
`transactional_email_provider_events`): el día que uno rebote, falta sólo que
`agent_today_undelivered_internal` lo lea ahí.

**R-88 · Veintinueve fichas activas con stock negativo (2026-12-14).** Una venta
puede salir sin que su compra esté ingresada, y la ficha queda bajo cero:
−37 unidades, −$170.648 a costo. Ninguna tiene una compra esperando (25 nunca
tuvieron una), así que sólo un conteo las arregla. Las tres archivadas, que
nadie podía contar porque la lista no las muestra, se llevaron a cero con un
conteo y su asiento, y desde entonces archivar una ficha bajo cero hace lo mismo
sola (`20261214190000`). Aplicada el 2026-12-14 a las 19:03 de Chile: tres
asientos por $49.400, la cuenta Inventario de Productos pasó de $5.210.658,89 a
$5.260.058,89 y quedó igual a «Costo inventario» (separación $0,01, la de
antes); ninguna archivada sigue bajo cero. **Las activas se cuentan desde el 2026-12-17**
en Inventario › «Contar» (`20261218014700`,
`docs/architecture/stock-count-contract.md`): casi todas son de lo que más se
usa, porque se vende una marca y se anota otra. Contar el grupo completo arregla
las dos fichas a la vez; un filtro «Bajo cero» sólo habría mostrado una.

Revisión del 2026-12-20: 34 fichas activas bajo cero (eran 29 el 12-14). La
pantalla «Contar» está desde el 12-17; crecieron igual.

Revisión del 2026-12-27: 30 fichas activas bajo cero (eran 34).

**R-93 · La app trataba como guardados 69 lecturas porque las reconocía por
el nombre (2026-12-14).** `request_safety.dart` decide si un pedido lee o escribe
por el prefijo del nombre (`get_`, `list_`…) y una lista escrita a mano
(`_readsWithoutReadName`). Una lectura nueva que se llama `*_v1` cae como
escritura: si se corta, la pantalla dice «Sin guardar» por algo que nadie
cambió, y no se reintenta. Medido el 2026-12-14: la app llama por nombre 393
funciones, y 69 que trata como escritura son `STABLE` o `IMMUTABLE` en todas
sus definiciones, o sea lecturas que la base no deja escribir (los correos, el
directorio de marcas, el detalle de una cotización, el stock de las líneas de
un trabajo, `user_tenant_id`…). Una primera cuenta, con un `grep` de una sola
línea, encontró 127 llamadas y 24 lecturas: las llamadas partidas en dos
líneas no aparecían. El
siguiente paso trajo tres más (`mechanic_job_next_steps_v1`,
`conversation_jobs_v1`, `mechanic_job_change_context_v1`), que se agregaron a
la lista: es el síntoma, no el arreglo. Raíz: lo que ya declara la base
(`STABLE`/`IMMUTABLE`) se repite a mano en la app. Arreglo: que la lista de
lecturas salga de las migraciones, y una prueba que lea la última definición
de cada función que la app llama y falle si una `STABLE` no está clasificada
como lectura, o si una lista de lectura apunta a una `VOLATILE`. Dónde:
`lib/shared/services/network/request_safety.dart` y su prueba. Liviano.
**Hecho el 2026-12-14:** `test/unit/request_safety_database_reads_test.dart`
lee todas las migraciones y falla si una función que la app llama fue
`STABLE` o `IMMUTABLE` en todas sus definiciones y la app no la trata como
lectura. Las 69 están igual en producción (ninguna con una versión
`VOLATILE`) y entraron a `_readsWithoutReadName`. La
regla al revés (una de la lista que sea `VOLATILE`) no se exige: una función
sin declarar es `VOLATILE` aunque sólo lea.

**R-95 · La plata se escribe de dos maneras (2026-12-15).** El dueño de cómo se
escribe un monto es `VbMoneyText.formatClp` («$25.000», punto de miles), pero
`lib/` tiene 57 `NumberFormat.currency` y sólo 8 llevan `es_CL`: los otros
escriben «$25,000». En el formulario del trabajo la línea decía «$25,000» al
lado de un total «$25.000». La tabla de Trabajos dice «Total: $412,000». Raíz:
cada pantalla arma su formato en vez de pedírselo al dueño. Arreglo: que todo
monto en pesos pase por `formatClp` y una prueba que falle con un
`NumberFormat.currency` nuevo sin pasar por él. Dónde: los 49 restantes, la
tabla de Trabajos primero. El formulario del trabajo se pasó al dueño el
2026-12-15 (bloque 3 del flujo). Liviano.

**R-96 · Cambiar el tamaño de la ventana o el tema con un trabajo sin guardar
traba la app de prueba (2026-12-15).** Al cambiar algo que el `Router` lee
(tamaño, tema), `_RouterState.didChangeDependencies` vuelve a leer la ruta y
go_router llama `onExit` de la ficha empujada, aunque nadie navegó. La guardia
(`RouteExitGuard` → `_decideLeave`) abre «¿Descartar cambios?» con
`showDialog` en medio del dibujo: en debug, «setState() called during build» y
después `!_debugLocked`, y la app no abre más diálogos hasta reiniciarla.
Reproducido el 2026-12-15 con «Recibir» con un cliente elegido y
`app_control.sh resize 430 900`; la pila es la de antes de «Recibir». En el
teléfono puede pasar al girarlo. Raíz: la guardia de salida no distingue una
navegación de una relectura de la misma ruta, y pregunta dentro de un build.
Arreglo: que el router no llame la salida cuando la ruta leída es la misma, o
que la guardia responda «quedarse» sin diálogo en ese caso y deje la pregunta
para una navegación de verdad; con su prueba de widget (cambiar el
`MediaQuery` con la ficha sucia no abre nada). Dónde:
`lib/shared/routes/route_exit_guard.dart` y `app_router.dart`. Mientras tanto,
una ronda de capturas achica la ventana antes de escribir en la ficha.

**R-97 · 18 funciones del asistente siguen vivas sin que nadie las llame
(2026-12-15).** Cada versión nueva dejó la anterior abierta a los usuarios, con
su regla vieja adentro. Buscadas en `lib/`, en las funciones de Supabase y en
los cuerpos de la base: `assistant_search_inventory_v1` a `_v6`,
`assistant_analyze_cash_and_receivables_v1` y `_v2`,
`assistant_prepare_supply_request_v1` y `_v2`,
`assistant_inspect_inventory_schema_v2`, `assistant_query_workshop_jobs_v2`,
`assistant_search_workshop_jobs_v1`, `assistant_search_tasks_v1`,
`assistant_rank_sales_customers_v1`, la versión de dos parámetros de
`assistant_search_purchase_invoices_v1`, `assistant_delete_thread_v1` y
`assistant_request_run_cancel_v1`. Arreglo: borrarlas en una migración, junto
con las pruebas que todavía las fijan (varias suites prueban la v1 y no la que
corre). Antes, confirmar que ninguna versión publicada de la app las llama.
Dónde: `supabase/tests/ai_assistant_*.sql`. Liviano. Incluye las dos de R-24.

Revisión del 2026-12-21: el buscador de inventario va en la `_v10` y siguen
instaladas las nueve anteriores, abiertas a cualquier sesión. Tampoco tienen
llamador `assistant_find_inventory_risks_v1` y `_v2`. Las pruebas de
`supabase/functions/_shared/ai_agent/supabase_user_data_test.ts` todavía
nombran la `_v5`.

**R-99 · El manual que abre el «?» de Trabajos describe la tabla de julio
(2026-12-15).** Habla de la columna «Flujo», que no existe desde el 7 de
diciembre, y manda a registrar la aprobación desde el chip de la propuesta y a
facturar con «Facturar presupuesto». Raíz: es un PDF armado a mano con
`scripts/generate_user_manual_pdfs.py`, que pide una biblioteca (`reportlab`)
que no está en el Mac ni en ningún entorno del repositorio; el texto
y el PDF se movían aparte de la
pantalla, y su prueba sólo mira que existan ciertas frases. **Hecho el
2026-12-23 el de Trabajos:** se sacó, y en su lugar «Guía de ingreso» abre la
guía de cómo se recibe una bici, con pantallas de verdad. **Queda** el del
sitio web, que sale del mismo camino: que la app muestre el texto mismo, como
documento dentro del ERP, y que una prueba compare los nombres que cita con los
del código. Dónde: `asset_pdf_preview_dialog.dart`. Liviano.

**R-100 · Cada pantalla lee la pistola de códigos a su manera (2026-12-15).**
La lista de productos, el punto de venta, los dos formularios de venta y el de
compra llevan cada uno su copia del mismo lector. La lista y el punto de venta
no escuchan con el cursor en un campo. Los de venta y compra escuchan sólo con
el escáner prendido, y ahí tres teclas rápidas ya son un código: un precio como
4417 agregaría el producto que tiene ese SKU (leído en el código, sin un caso
medido). Raíz: el lector no tiene dueño. Arreglo: llevar a `lib/shared` el que
ya tiene la ficha de producto (`ProductCodeScanReader`, en «Cerrado») con la
regla de cada pantalla como parámetro; en venta y compra, una etiqueta corta
con el cursor en un campo cuenta sólo si termina en Enter. Dónde:
`product_list_page.dart`, `pos_dashboard_page.dart`, `sales_invoice_editor.dart`,
`invoice_form_page.dart` y `purchase_invoice_form_page.dart`. Liviano.

**R-101 · Un choque entre dos personas dejaba a la app esperando y a la base
dando vueltas (2026-12-15, cerrado el 2026-12-31, `20261231760000`).** 81
funciones contestaban «otra persona lo cambió antes» con `40001`, que PostgREST
14 repite sin tope: guardar una tarea, un carro, una nómina, un proveedor o una
conciliación que otro acababa de cambiar terminaba en un corte y no en el
aviso. → 77 contestan `PT409`, que llega al tiro; el mensaje y la pista de cada
una quedan iguales, y la app lo reconoce en un solo lugar
(`changedMeanwhile`). Cuatro se quedan con `40001` porque ahí repetir sí
resuelve. Ensayado en producción con su vuelta atrás: de 3.730 funciones
cambian 77, y sólo su código. Con `R-383`.

**R-103 · Una misma persona puede quedar con dos fichas de cliente
(2026-12-15).** Con el nombre escrito de otra forma y sin celular nada avisa:
el trabajo nuevo quedó en la ficha sin teléfono y la tabla no mostró su
WhatsApp, aunque el taller hablaba con ella a diario. Se pasó ese trabajo a la
ficha buena; el anterior está pagado y su cliente queda protegido. Raíz:
`guard_customer_recent_duplicate` mira sólo las fichas recientes, y el ERP no
tiene cómo unir dos. Arreglo: al crear o elegir un cliente, ofrecer el parecido
que ya existe (nombre, bici y chat activo), y un comando que una dos fichas
llevándose también los trabajos pagados, con rastro. Medir primero cuántas hay.

**R-104 · Un mensaje que Meta entrega tarde se guarda con la hora en que llegó
(2026-12-16).** Tres mensajes que un cliente escribió el 30 de noviembre a las
20:51 entraron al ERP el 3 y el 4 de diciembre. `ingest_whatsapp_inbound_message`
guarda `now()` en el mensaje y en `last_inbound_at`, así que el ERP creyó
abierta la ventana de 24 horas: el taller contestó tres veces con texto libre,
Meta rechazó las tres y nadie lo vio en doce días. Es un caso en 851 mensajes
de 90 días (el resto llega en 2 segundos); no se sabe por qué los primeros
intentos de Meta no entraron. Arreglo: `last_inbound_at` con la hora de Meta
(`raw_payload.message.timestamp`), y la hora real a la vista cuando difiere.

**R-105 · Un mensaje del taller que no llegó no le avisa a nadie
(2026-12-16).** En 60 días fallaron 12 mensajes escritos por una persona; en
tres casos no hubo otro que sí llegara. El chat pinta el error, pero quien lo
mandó ya salió de ahí. Arreglo: cuenta como «sin responder» (la tarea de
Claude ya lo trata así desde `20261216080000`) y aparece en el trabajo y en el
chat hasta que otro llegue.

Avance del 2026-12-19 en el espejo. Un envío fallido deja pendiente la
pregunta en `agent_today_chats_internal`, incluso si ya había una revisión.
`agent_today_undelivered_internal` conserva hasta diez días lo que aún se
puede resolver. Una entrega posterior acreditada o un mensaje del cliente
retiran la alerta. El cierre cuenta una vez la conversación aunque haya
varias bicicletas. Falta llevar el resultado a la ficha del trabajo (R-87).

Cerrado el 2026-12-31. Medido en 45 días: 10 mensajes escritos por una persona
fueron rechazados, y sólo dos conversaciones quedaron sin otro que llegara.
Desde el 20 de diciembre «Hoy» muestra los del chat, los de bici lista y los
de presupuesto. Los que no mostraba eran las tarjetas que salían desde otra
pantalla, y ya no existen: el presupuesto va con plantilla y «Pedir el pago»
deja el texto escrito en el chat (R-362), que pasa por la ventana de 24 horas
como cualquier otro.

**R-106 · No se sabe quién hizo cada cosa (2026-12-16).** El taller entero entra
con una sola cuenta: el actor de casi todo lo que guarda la base es el mismo.
De 195 trabajos desde septiembre, ninguno dice quién lo reparó, aunque el
formulario lo permite. Raíz: cambiar de persona obliga a cerrar la sesión.
Arreglo: cada persona con su cuenta y un cambio rápido en el mismo equipo (el
kiosko ya sabe quién marcó la entrada), y que «Empezar» anote quién toma el
trabajo. Sin eso no se puede medir ni enseñar a nadie.

**R-107 · Lo que gasta un servicio no se descuenta (2026-12-16).** Un «Cambio de
piola» usa una piola y dos terminales que nadie saca del stock: el ERP muestra
existencias que no hay. Hoy se tapa mirando el estante una vez por semana («Lo
que no puede faltar», insumos). De raíz: que cada servicio diga qué consume y lo
descuente al facturar, con su costo. Cambia el costo de los servicios: se hace
con su prueba contable.

**R-108 · El asistente antiguo sigue en el código y nadie lo corre
(2026-12-16).** Toda versión publicada contesta por `ai-agent-gateway`; quedan
cerca de 11.500 líneas del motor anterior (`ai_service.dart`, sus lecturas, sus
catálogos de herramientas y sus pruebas) que se compilan, se prueban y confunden
a quien busca dónde cambiar algo: nombra herramientas que ya no existen. Antes
de borrarlo hay que separar lo que sí se usa de ese archivo —los contratos del
turno y el modelo elegido— y sacar el interruptor `AI_AGENT_GATEWAY_ENABLED`.

**R-109 · La primera pregunta al asistente cuesta seis veces lo que las demás
(2026-12-16).** Medido en la app: US$0,17 la primera y US$0,03 las siguientes.
No es la respuesta: es lo que viaja con cada pregunta, la instrucción general
(unos 20.000 caracteres, escrita a pedazos durante meses) y las fichas de las 29
herramientas (53.000, y tres de ellas son 21.000: `search_inventory`,
`prepare_supply_request` y `check_supplier_stock`). El proveedor lo guardaba cinco
minutos; pasado eso se pagaba de nuevo. En 14 días fueron 161 llamadas con Opus
5.5 por US$10,45, y 45 de ellas, las que llegaron tarde, costaron US$5,78.
Hecho el 2026-12-16: se guarda una hora (escribirlo cuesta 2× y no 1,25×, y cada
lectura reinicia el plazo); con esas mismas llamadas habría costado 23 % menos.
Guardar también la conversación suma 2 % y no vale la complicación. Falta, que es
lo que baja el resto: medir con los casos de
`ai_assistant_agent_eval_cases.json` qué reglas cambian una respuesta y sacar
las que no, acortar esas tres fichas y mandar sólo las herramientas de lo que se
pregunta.

**R-112 · Un pago que pasó por el banco en varios movimientos no se puede vincular
(2026-12-17).** Un cliente paga una venta en dos transferencias, un proveedor del
extranjero cobra una compra en cinco cargos, un sueldo sale con su adelanto aparte. La
conciliación vincula un movimiento con varias operaciones, pero no una operación con
varios movimientos: hubo que excluir esas filas con el motivo escrito (nueve pagos en
ocho meses). El banco cuadra igual, pero la fila dice «excluida» y el pago no muestra
con qué se pagó. Arreglo: permitir que una operación se reparta entre varias filas
mientras la suma no la pase, en `bank_reconciliation_allocations` y su comando. Dónde:
`docs/architecture/bank-reconciliation-contract.md`.

**R-113 · La comisión de la máquina de tarjetas se calcula con una sola tasa
(2026-12-17).** El perfil del terminal guarda una tasa y un plazo. Los abonos muestran
que cambian: la tasa varía entre débito y crédito y se movió varias veces en un año, y el
corte del día no es a medianoche. Por eso una de cada tres liquidaciones no calza con
grupos de ventas y la comisión se anotó por mes. Arreglo: guardar la tasa por tramo de
fechas e instrumento, aprendida de los abonos de una sola venta, y la hora de corte.

**R-116 · Un pedido que no llega deja de contar a los 60 días
(2026-12-18).** Dos ventanas fijas sueltan un pedido que todavía no llega:
`stock_need_asks` cuenta lo pedido fuera del chat sólo 60 días
(`20261216193000`), y `job_parts_settle_internal` une un repuesto sólo a pedidos de
los últimos 60 días (`20261218030000`). Pasado ese plazo, lo pedido vuelve a salir
como faltante y se puede pedir dos veces. Hoy ningún proveedor demora tanto: el que
más tarda llega en dos semanas, así que sólo pasaría con un pedido perdido o muy
atrasado. Se había anotado como urgente por una mediana de ~62 días entre la compra y
el ingreso; estaba inflada por compras de cuatro meses anotadas juntas en un solo día,
corregido el mismo día. Arreglo, sin apuro: que un pedido cuente hasta que llega, se
anula o se da por perdido, y no hasta una fecha fija.

**R-118 · La demora de un proveedor toma el ingreso como llegada (2026-12-18).**
`supplier_days_internal` usa la fecha de ingreso al ERP cuando el transporte no avisó la
entrega. Una caja ingresada días después infla la demora típica y, con ella, la fecha que
se le dice al cliente: es el mismo error que dio «62 días» para AliExpress. Hoy no
distorsiona (AliExpress no tiene pedidos con eventos; Comercial Ciclo da 12 días y
TeknoBike 2). Arreglo: medir la llegada con un hecho del día (aviso del transporte,
recepción con caja abierta) y dejar fuera el ingreso tardío. Lo encontró GPT.

**R-120 · El motivo «Delgado» del disco usa un mínimo fijo de 1,55 mm (2026-12-18).**
El mínimo depende del rotor: 1,5 en Shimano, 1,55 y 1,7 en SRAM según el grosor nuevo.
Un rotor de 2 mm con 1,6 mm no queda como peligro. Hay 6 discos medidos en total; el
arreglo espera a que la ficha sepa el mínimo del rotor (`frenos-de-disco.md` del wiki de
compatibilidad).

**R-121 · Un ayudante SQL con `SET` no se pliega, y una política RLS se paga por fila
(2026-12-18).** Medido en el buscador, antes de publicarlo: como `SECURITY INVOKER`,
cada consulta tardaba 600 a 850 ms, porque las políticas llaman a
`is_active_tenant_member(tenant_id)` o `messaging_can_access_conversation(id)` por cada
fila que leen (los adjuntos solos, 177 ms). Y una función SQL de una línea con `SET
search_path` no se pliega en la consulta: plegar los nombres de unos dos mil productos
para compararlos costaba 100 ms. En el buscador se corrigió las dos cosas: `SECURITY DEFINER`
que revisa los permisos sólo sobre lo que ya calzó por texto, y ayudantes sin `SET`, con
cada llamada calificada (`pg_catalog.lower`); quedó en 42 a 140 ms. Falta lo mismo en el
resto: listar las funciones `language sql` con `proconfig` que se usan dentro de un
`where` o de un índice, y las lecturas grandes bajo RLS, y medir cada una con `explain
analyze` antes de tocarla. Una función `SECURITY DEFINER` conserva su `SET`: ahí es
seguridad.
**Medido el mismo día, las políticas (18-dic, tarde).** De las ayudantes que usan las
políticas, `user_tenant_id()` va envuelta en `(select …)` en 471 de 481 y se calcula una
vez por consulta. Las que reciben el `tenant_id` de la fila no se pueden envolver y se
llaman en cada fila:
- `can_manage_tenant_hr` 59, `can_manage_tenant_payroll` 53, `is_active_tenant_member` 43;
- `can_manage_tenant_accounting` 17, `can_edit_tenant_settings` 17;
- `messaging_is_staff_in_tenant` 13 e `is_tenant_active` 10.

La lista de clientes como la pide la app (1.843 filas, rol `authenticated`) tarda 43 ms en
la base, con 3.808 lecturas de bloques. Calculando una vez la lista de talleres donde el
usuario es miembro activo, baja a 3 ms con 50 lecturas.

`user_profiles` es único por usuario y taller (`UNIQUE (user_id, tenant_id)`), así que lo
equivalente es la lista y no «el taller del usuario»:
`tenant_id = any ((select <talleres donde puede>()))`, una ayudante por permiso.

En `pg_stat_statements`, las lecturas que más tiempo suman son de tablas con estas
políticas:
- clientes: 190, 99 y 84 ms de promedio;
- trabajos: 113 y 109 ms;
- bicis: 60 ms;
- trabajadores: 9.000 llamadas de 10 ms.

Es un cambio de seguridad sobre unas 200 políticas. Va con GPT antes de construirlo, una
prueba de equivalencia (filas visibles por tabla para el personal del taller, el cliente
del portal y un usuario de otro taller, antes y después, en `begin … rollback`) y fuera
del horario del taller.
**Construido el mismo día (`20261218210000` a `213000`, revisado con GPT).**
- Hay cinco listas (`public.rls_*`) que sólo ejecuta `authenticated`. En RR. HH. y sueldos
  la lista es un solo taller, el de `erp_member_tenant_id()`.
- GPT sugirió un esquema propio fuera de la API. No se hizo: los respaldos, la copia con
  forma de producción y la validación vuelcan sólo `public`, `private` y
  `assistant_runtime`, y una política que dependiera de otro esquema rompería una
  restauración. Abrir `private` a `authenticated` habría expuesto sus 92 funciones. Por la
  API, las listas devuelven los talleres del propio usuario, que ya puede leer.
- Cada `ayudante(x)` pasa a `COALESCE((x = ANY ((SELECT public.rls_lista())::uuid[])), false)` en
  203 políticas de 103 tablas, en cuatro lotes atómicos. El reemplazo se generó desde
  `pg_policies`, con una guardia de huella por política y el texto comprobado carácter
  por carácter.
- Dos políticas ya calculaban una vez y quedan igual: el manual del taller, que llama
  con `user_tenant_id()`.
- `is_tenant_active` queda como está: una lista de talleres activos los expondría todos.
- `supabase/tests/policies_ask_once.sql` compara cada ayudante con su reemplazo para 15
  tipos de usuario y 5 talleres posibles: 450 respuestas, cero diferencias. Prueba además
  las lecturas y escrituras de punta a punta.
- Aprendido al probarlo: un usuario tiene **un solo perfil activo**
  (`user_profiles_one_active_tenant_per_user_uidx`). El usuario de dos talleres activos
  no existe, y la lista sigue siendo equivalente aunque algún día exista.

**Desplegado el mismo día, 19:25 (las políticas).** El primer ensayo contra producción,
que cambiaba las políticas dentro de un `begin … rollback`, murió por deadlock con una
consulta de la app (`AGENT_DATABASE_CONTRACT.md`, «Cambiar políticas con tráfico»). Se
ensayó entonces sin tocarlas: 239 expresiones por 7 identidades reales, 1.673
comparaciones sobre 785.036 filas, **cero diferencias**, en 53 segundos y sin candados.
Cada lote toma sus candados de una vez con `nowait` y reintenta; los cuatro entraron al
primer intento, con su verificación. La lista de clientes como la pide la app: 5 ms y 508
lecturas de bloques (antes 43 ms y 3.808). `scripts/db/deploy_invariants.sql` rechaza
desde ahora una política que vuelva a llamar a una de esas ayudantes con la columna de la
fila. **Queda la otra mitad:** las ayudantes `language sql` con `SET` dentro de un
`where` o un índice, `is_tenant_active` por fila, y medir las lecturas grandes que
siguen arriba en `pg_stat_statements`.

**Revisión rápida (2026-12-21, local).** El control de despliegue detectó
que `edit_review_services` repetía la pregunta por fila. En lectura y
escritura, la política conserva el taller actual y consulta una vez
`rls_settings_tenant_ids()`. La prueba de permisos de
`quick_review_quote.sql` y los seis controles de despliegue pasan.

**R-124 · El catálogo de servicios tiene gemelos, y los más cobrados no tienen
perfil (2026-12-18).** Más de un tercio de los servicios nunca se cobró. Varios
trabajos tienen dos fichas y sólo una se usa: «Mantención de maza» se cobra
seguido y «Servicio de mazas (c/u)» nunca; «Purgado de frenos hidráulicos» se
cobra y «Sangrado de frenos hidráulicos» casi nunca, a otro precio; «Cambio de
piola + regulación» mucho más que los dos «Reemplazo de fundas y piolas +
regulación». Y varios de los más cobrados no tienen perfil de servicio, así que
no hacen sus preguntas ni los puede proponer nada que parta del perfil: «Cambio
de piola + regulación», «Mecánica básica», «Mecánica media», «Ajuste de maza»,
«Ajuste de dirección», «Limpieza general» y «Cambio de fundas y piolas (frenos y
cambios)». Se vio al armar la recepción que propone el presupuesto:
el primer lienzo ofrecía la ficha que nadie cobra. Arreglo: lo que se propone sale
de lo que el taller cobra (uso real por sistema y lado, en `mechanic_job_items`
por `service_product_id`), no del perfil; los usados reciben su perfil. Los
gemelos sin uso no se tocan por ahora: los `M…` pueden estar en «Servicios» de la
tienda, y archivarlos es una decisión de precios del dueño.
**Medido el mismo día, antes de construirlo (con GPT): el catálogo no es lo que
falta.** Con 32 presupuestos enviados, la hoja y lo pedido anticipan el 39 % de
lo presupuestado. De lo que faltó, el 86 % no estaba anotado en ningún lado: la
transmisión sucia, la cadena gastada, la rueda desviada. Una regla que eligiera
mejor el servicio recuperaría a lo más el 4 %. El orden queda así:
- primero el instrumento (`20261218200000`, el presupuesto en sombra), que mide
  cada semana qué se sabía antes de la primera línea;
- después la revisión rápida antes de la primera línea, con lienzo;
- el catálogo de intervenciones (intervención técnica, servicio que se cobra y
  lo que incluye) queda para cuando se compare el servicio exacto. Los perfiles
  que faltan esperan lo mismo.

**R-125 · Un pendiente no sabe qué dato lo cierra (2026-12-18).** La revisión con
IA de lo pendiente (`agent_open_checks`) se disparaba por cliente: cualquier
mensaje o cambio de ese cliente mandaba todos sus pendientes otra vez. Ese día,
dos tareas que ya no podían cambiar llevaban quince revisiones, todas «sigue». No
es por plata: las revisiones cuestan centavos de dólar al día. Es por precisión:
cada revisión de más es otra oportunidad de cerrar mal algo pendiente, y la
prueba que deja es texto con una hora, no un dato que la base pueda comprobar.

**Hecho (`20261218185000`).** Cada pendiente sabe qué hechos lo mueven
(`agent_open_watch_internal`):
- contestar: los mensajes;
- mandar un presupuesto: el envío, la decisión y las líneas;
- comprar: las compras parecidas, todas y no las ocho más parecidas;
- corregir la ficha: la ficha;
- un reclamo: nada, porque lo cierra una persona;
- lo que no se sabe: todo, como antes.

Además:
- Se vuelve a mirar sólo el pendiente cuya huella cambió desde la última vez que
  Claude lo contestó.
- La revisión anota qué pendientes viajaron (`agent_open_check_items`): una
  respuesta sobre otro no cuenta, y uno que Claude no contestó vuelve después de
  media hora.
- Un veredicto en sombra ya no cambia lo que ve el taller.

GPT revisó lo desplegado y encontró dos pendientes que nunca se iban a volver a
mirar: una tarea suelta que nombra una bici y un trabajo que terminó antes de
dejar la tarea. → `20261218186000`:
- la tarea suelta busca su trabajo por el nombre de la bici;
- un trabajo terminado, entregado o cancelado cuenta con su estado de hoy;
- las compras salen de las líneas de la factura (`purchase_invoice_lines`);
- un veredicto no se aplica si los hechos cambiaron mientras Claude contestaba.

**Lo que no se veía, Claude no lo podía dar por hecho (2026-12-20,
`20261220060000`).** El taller prometió mandar un diagnóstico, lo mandó dentro del
presupuesto, y «Hoy» lo siguió mostrando atrasado: «sólo llegó el presupuesto». De
14 respuestas «sigue» sobre un presupuesto o un diagnóstico, era la única con un
envío posterior. La ficha decía «por decidir», pero no qué había salido, cuándo ni
qué traía. GPT y Claude llegaron a lo mismo por separado.
- La ficha lleva `presupuesto.enviados`: cada presupuesto que llegó, con su hora, su
  bici, su total y sus trabajos como los leyó el cliente. Lo ven la lectura del
  chat, sus consultas y esta revisión.
- «¿Le llegó?» tiene un dueño, `quote_version_sends_internal`: el mensaje no falló ni
  sigue en la cola. Lo usan la ficha, la huella y el cierre solo.
- La huella incluye qué decía el presupuesto. Una mejora así alcanza a lo ya
  contestado sin verlo, y sólo a eso: de 11 abiertos se volvió a mirar uno.
- La instrucción explica qué es ese papel en este taller y qué no reemplaza. Tres
  redacciones cerraron de más un caso en una de cada tres vueltas (el presupuesto
  «contestaba» una pregunta, o un informe para el seguro): una sola vuelta limpia del
  examen no prueba nada.
- El examen suma 20 casos: el real, sus variantes (`source = 'variant'`, el mismo chat
  con un hecho cambiado) y lo que estaba abierto ese día.

**Lo que pedía de más y lo que no veía (2026-12-20, `20261220081507` y
`20261220083311`).** Se armó «Hoy» con los datos reales y la hora del lunes, a las
10:35 y a las 18:35, y se contrastó cada fila con su pantalla.
- **Un pedido escrito una vez para dos bicis se comparaba con una.** «Pide» vive en la
  primera pestaña, y cada bici sin el suyo usa ese texto; pero la regla miraba sólo las
  líneas de esa bici, y pedía la maza de la otra. De 277 pedidos sin línea en toda la
  historia, 10 eran falsos por esto y ninguno nuevo aparece. `job_request_scope_internal`
  dice de quién es cada texto: el compartido se revisa una vez contra todas las que lo
  llevan, y contra lo que se sacó con una que ya no está.
- **Una bici sacada de un trabajo desaparecía.** El taller sacó una de las dos para mandar
  el presupuesto de la otra (R-147), y la bici siguió en el local sin trabajo, sin fila en
  «Hoy» y sin lo que se le había ofrecido en su historia; eso salió, en cambio, como «para
  después» en el papel de la otra. En los 80 días con recibos de guardado (488), salieron
  cuatro bicis: una volvió sola, dos no tenían nada pendiente y ésa. Ahora «Hoy» la muestra
  (`agent_today_bikes_internal`) hasta que esté en un trabajo o alguien diga «No
  corresponde», y lo pendiente se va con ella (`bike_pending_work_internal`).
- **Una despedida contaba como pregunta.** «slds» no estaba en la lista. De 606 mensajes de
  clientes que cuentan como pregunta, agregar las despedidas cambia sólo ése. Las llegadas
  («voy», «llego», «aquí») se midieron y quedaron afuera: las mismas palabras están en un
  reclamo.
- **Una cotización web pedida con la cuenta del propio taller** salía como cliente desde
  noviembre. Es una prueba y ya no sale.
- Lo demás calza con su pantalla: lo que hay que pedir, los precios por aprobar, las bicis
  sin retirar y las cajas. La semana que termina se recalcula cada mañana a las 7:03; leída
  un sábado antes de abrir, le falta ese día.

**La raíz de los chats: Claude lee WhatsApp y no Instagram.** `dispatch_chat_reviews` parte
de `whatsapp_conversation_bindings`: 181 lecturas, ninguna de Instagram. Ahí decide sólo la
regla de palabras: de 31 turnos de clientes, 18 nunca tuvieron respuesta de una persona, y
cerca de la mitad eran preguntas de verdad. Falta que la lectura parta también de
`meta_conversation_bindings`, sin cliente enlazado, en las nueve funciones que hoy buscan el
cliente por WhatsApp, y que la instrucción no diga sólo WhatsApp. Va con su examen.

**Lo que sigue**, revisado con GPT antes de construir:
1. **Que la prueba sea un dato con referencia.**
   - Claude recibe los hechos con referencias cortas y contesta con ellas, no
     con una hora.
   - La base comprueba que el dato viajó en esa revisión, que es de ese pendiente
     y que cumple lo pedido, y lo marca comprobado, sugerido o rechazado.
   - Sólo lo comprobado se cierra solo; lo sugerido queda «Parece hecha».
   - Las compras se comprueban con `purchase_invoice_lines` y el producto, no con
     la mitad de las palabras.
   - El examen suma los casos que propuso GPT y deja de contar como acierto una
     respuesta que falta.
2. **Separar lo que despierta de lo que cierra.** La llegada del eje no cierra
   «avisar cuando llegue el eje»: la vuelve urgente.
3. **Que la lectura del chat diga, al dejar la propuesta, qué dato la cerrará.**

**Los audios del cliente (`20261218187000`, encendido el 2026-12-22).** Entraban
como «Audio recibido»: ni la regla ni la revisión sabían qué dijo el cliente.
Medido el 18-dic: unos 3 a 4 minutos al mes.
- Cuando el archivo de un audio entrante queda guardado (`messaging_attachments`
  en 'attached', no al insertar el mensaje, que llega antes), la base lo manda a
  transcribir con un boleto de un solo uso a la función `message-transcribe`.
- El proveedor es OpenAI `gpt-transcribe`, a US$0,0045 por minuto. Lee OGG y MP4,
  y su servicio de transcripción no guarda registros ni estado (página oficial de
  datos de OpenAI). Claude no acepta audio, y el plan gratis de Gemini usa los
  datos para mejorar sus productos.
- Tres intentos: al tiro, a los 5 y a los 30 minutos. AAC no lo lee y queda
  anotado sin intentarlo.
- La lectura del chat espera hasta tres minutos un audio que se está
  transcribiendo. Lo pendiente de esa conversación se mueve una sola vez, cuando
  aparece el texto.
- Los tres que leen el chat (la lectura, la revisión de lo pendiente y el
  contestador fuera de horario) saben que es automática: puede equivocarse en una
  negación, un monto o una medida, y no autoriza sola un presupuesto, un precio ni
  nada irreversible.
- Encendido el 2026-12-22 con la llave del dueño, tras probarlo con los seis últimos
  audios reales: 2 a 3 segundos cada uno, y los seis calzan con lo que el taller
  contestó después. Se apaga con `company_settings.audio_transcripts_mode` = `off`.

Lo viejo que sigue abierto (una propuesta de hace dos semanas) no se cierra por
viejo: va a un grupo aparte en «Hoy», con lienzo primero.

**R-126 · Cinco pruebas de la base están rojas en `main` y nadie lo ve (2026-12-18).**
Las encontró la regresión de R-121, y fallan igual sin ningún cambio de ese día:
- `mail_server_store`: 1 de 45;
- `messaging_access_hardening`: 1 de 115;
- `supplier_relationship_foundation`: 11 de 358;
- `posted_invoice_purge_role_guard_local`: muere antes de su plan;
- `problem_reports_cloud`: muere antes de su plan.

Ese mismo día aparecieron otras cuatro, rojas por un cambio de regla de la inspección
nocturna (`AGENT_DATABASE_CONTRACT.md`, «Cambiar una regla rompe las pruebas que arman
su dato»). La causa es la misma: no hay CI que corra el pgTAP. Arreglo:
- primero cada una de las cinco, viendo si la prueba describe una regla vieja o si
  encontró una falla real;
- después, que la revisión periódica corra la suite completa en la copia y avise
  cualquier archivo rojo.

Revisadas el mismo día:
- `mail_server_store`: fechas fijas de octubre que salieron de la ventana de 60 días
  de `20261209234100` ese mismo 18-dic. El fixture pasó a fechas relativas (45/45).
- `messaging_access_hardening`: **una falla real**, R-127: la respuesta automática a un
  botón marcaba el chat como leído (115/115 con el arreglo).
- `posted_invoice_purge_role_guard_local`: la reproducción del defecto de septiembre,
  que afirma que el defecto sigue ahí; el arreglo (`20260930020000`) se desplegó ese
  mismo día y su prueba, `posted_invoice_purge_authorization`, pasa (32/32). Se retira.
- `problem_reports_cloud`: a la copia le faltaba `net._http_response` y la prueba leía
  el cuerpo de la llamada como `bytea`, cuando la copia lo guarda en `jsonb` como lo
  leen las demás (33/33).
- De paso, la copia se daba por fresca mirando sólo la última migración de producción:
  una aplicada después de otra de número mayor (las de R-121 entraron tras
  `20261218222000`) la dejaba vieja sin aviso. El sello lleva ahora la última, cuántas
  hay y una huella de todas (`scripts/db/test_production_shape.sh`).
- `supplier_relationship_foundation` (11 de 358): la #302 comparaba el tamaño del
  respaldo en caracteres y el respaldo lo guarda en bytes: corregida. Las #304–#313 y la
  #38 prueban la restauración en sitio, que la app ya no usa pero sigue abierta: R-129.

Suite entera el mismo día, de 19:28 a 19:43 en la copia: 499 archivos en 15 minutos
(~6 rehaciendo la plantilla y ~9 de pruebas), 492 verdes y 7 rojos.
- `auth_tenant_provisioning_hardening` (#121) y `supplier_relationship_foundation` (#304):
  la copia se armó antes de `20261218223000` (R-129, desplegada a las 19:42); con ella
  pasan enteras.
- `supplier_need_portal_adapter_kernel` (#6): la prueba estaba vieja. Esperaba que la
  firma de 7 argumentos rechazara a quien llama sin taller, pero desde `20260830080000`
  esa firma es un aviso para la app instalada y no guarda nada para nadie. Ahora prueba
  eso: el aviso, que no queda evidencia y que corre con los permisos de quien llama. El
  rechazo sin taller del comando de verdad lo prueba `supplier_need_portal_search`.
- `restore_diff_plan_local`: la prueba tenía razón. Desde el 2026-12-05,
  `private.product_photo_copies` cuelga de `products` y `tenants`, y los avisos a la nube
  (`private.problem_report_cloud_*`) de `tenants` y `problem_reports`, todos con borrado
  en cascada. El plan de restauración se negaba a mirar un esquema que no conocía. Ahora
  los cuenta: un motor que borre productos para restaurarlos tiene que saber que se
  lleva las copias de sus fotos (R-129).
- Quedaban tres archivos de Google y restauración. En R-129 se reemplazó
  `restore_backup_missing_images` por `restore_merge_missing_files` (9/9).

**Cierre del 2026-12-20.** La inspección nocturna corre `--offline --all`
(`AGENT_DATABASE_CONTRACT.md`). Cuenta planes, asertos y archivos en los
tres relojes, sin admitir saltos. Dos pruebas de concurrencia pasaban por un
socket sin dirección y omitían la segunda sesión. Ahora usan TCP local en un
servidor sin red exterior. La de búsqueda prueba la contención antes de que
el cambio de definición tome el mismo candado hasta el fin de la transacción.

- `restore_backup_legacy_columns` suponía obligatorio el taller del producto
  (R-130). Prueba la columna obligatoria con `name`, comprueba la definición
  vigente de `tenant_id` y verifica que la recuperación rechace la fila sin
  taller o de otro taller.
- Al cierre de diciembre el folio del pedido web sigue en el año chileno
  (R-144), el 1 de enero no deja una caja sin contar si no hubo turno y el
  aviso de repuesto se redacta el día del envío. Los tres ejemplos confundían
  fechas distintas. Se prueban también el día sin turno y el límite entre
  seis y siete días al mostrar la fecha.
- Google (R-37) y el flujo de Trabajos del espejo se prueban en copias
  independientes con su migración. El recibo guarda esa distinción. Si
  una falla o no corre, también falla la vuelta completa.

En el espejo la corrida completa tardó 469,7 s con tres bases a la vez.
Por reloj pasaron 540 archivos en la base común (19.177 asertos), Google
(85) y el flujo (140) en sus copias. En `main` aún no está el archivo del
flujo. Un plan de dos cortado tras el primer aserto dio salida 1 incluso
cuando los otros dos archivos terminaron verdes.

**R-129 · La restauración en sitio quedó viva sin pantalla que la use (2026-12-18).**
Lo mostró `supplier_relationship_foundation` (R-126). La app restaura con
`restore_backup_merge` (y su `restore_backup_merge_preflight`); `restore_backup`, la
restauración en sitio, ya no la llama ninguna pantalla, pero sigue abierta a
`authenticated`. Esa función hace lo correcto con lo que el respaldo no guarda (líneas de
facturas de compra, terminales de pago, el libro de costos, los alias de URL y otras
tablas nacidas después de su formato): no restaura nada y dice qué perdería
(`restore_would_lose_uncovered_data`). La prueba, en cambio, espera que restaure en sitio
(#304–#313), y exige que todo disparador de UPDATE de `purchase_invoices` consuma la
guarda de rehidratación de ese camino (#38); cinco nuevos no lo hacen
(`mail_state_stale_update`, `table_changes_broadcast_update`,
`trg_bind_purchase_invoice_supplier_resolution`,
`trg_validate_purchase_invoice_supplier_resolution`, `work_wake_update`). Arreglo: medir
si alguien la llamó (registros de PostgREST), cerrarla a `authenticated` si no, y que la
prueba pruebe la restauración que la app usa; la guarda de rehidratación se revisa con
ella. Ver también que `restore_backup_merge` diga qué omite de las tablas nuevas.
Medido el mismo día: `pg_stat_statements` no registra ninguna llamada a una función
`restore_backup*` desde el 4-dic, y fuera de las pruebas
(`auth_tenant_provisioning_hardening`, `restore_backup_legacy_columns`,
`restore_backup_missing_images`, `restore_backup_replay_reposts_invoice`,
`supplier_relationship_foundation`) nada llama a la restauración en sitio.
Revisado con GPT: cerrarla a la app; la mezcla deja compras, proveedores, productos,
movimientos y diario como están (`preserve`), así que la prueba de proveedores pasa a
probar eso al revés (la factura cambiada después del respaldo sigue cambiada); y la #38 no
aplica a la mezcla, que no rehidrata facturas. → `20261218223000`: `restore_backup` y su
consulta previa sin `execute` para la app, `restore_backup_internal` tampoco para
`service_role`; la prueba de proveedores prueba la mezcla y la negativa de la en sitio, y
la #38 nombra los cinco disparadores que no escriben efectos derivados, cada uno con su
razón. Desplegado el mismo día a las 19:42; la prueba de proveedores pasó de 347 a 360 de
360.

**Alcance del respaldo, 2026-12-20.** `20261220080000` reemplaza las dos listas de captura y mezcla por una decisión con motivo en
`workshop_backup_policy_internal()`. De 488 tablas con taller, 46 se recuperan,
32 se guardan y se mantienen como están y 410 quedan fuera. La prueba fija de
R-31 falla al agregar una tabla con `tenant_id` sin decidir qué hacer con ella.
La prueba con `smart_task_future_probe` falló por nombre, aun siendo una tabla
vacía de una familia conocida. La migración mantiene los 75 filtros anteriores.

Al borrar un trabajo se perdía la fecha de repuesto escrita por una persona.
Una vez recuperado, el ERP podía volver a ofrecer avisar de lo ya dicho.
Ahora se recupera `job_part_tells` con su trabajo si existe el chat. La fecha
sólo cuenta cuando el mensaje la confirma. Se revisó también la decisión de
R-32 sobre `wheel_builds`. Si se perdió el armado vuelven sus medidas y notas.
Si sólo se borró el trabajo, la rueda sigue viva sin enlace. La mezcla no
puede distinguir ese enlace borrado de un cambio posterior de la persona y
no sobrescribe la rueda. Los recordatorios de mantención se excluyen porque
un permiso antiguo puede haberse revocado.

Lo construyó GPT y lo revisó Claude cruzando cada exclusión con las llaves foráneas de
producción: qué borra la base en cadena junto a su cliente, su bici o su trabajo. Salió una
mal clasificada: los puntos (`loyalty`) estaban con «métricas y campañas», pero son el saldo
del cliente, se suman y canjean desde su ficha y se borran con él. Hoy nadie tiene (0 de
163), así que no se perdió nada; ahora vuelven con su cliente. Las direcciones de despacho
(2) quedan fuera con su razón de verdad: cada pedido web guarda la suya. El ensayo en
producción que capturaba el taller entero tumbó la base: R-146, cerrado el mismo día.

**Queda la pantalla.** Antes de confirmar, mostrar qué falta y qué se mantiene
con los datos de la consulta previa, incluido que las copias anteriores no
traen las tablas nuevas. Compras, contabilidad e inventario se conservan.

`restore_backup_missing_images` (#27–#29) fallaba por esta raíz: la restauración en sitio
ya no restauraba su escenario. Su escenario pasó el mismo día a la restauración que usa la
app, `restore_merge_missing_files` (9/9 al primer intento): un trabajo y su bici borrados
vuelven sin la URL cuyo archivo falta, la consulta previa y la respuesta dicen qué se
omitió, y el respaldo no cambia. La prueba vieja se retiró: probaba un camino que ni la
app ni la llave de servicio alcanzan, y lo que importaba de ella lo prueba la nueva.
`restore_backup_legacy_columns` (#4) no es de esta raíz:
su ejemplo de columna obligatoria es `products.tenant_id`, y en producción esa columna
acepta nulo (R-130). La consulta previa hace bien en no marcarla.

**R-358 · Las marcas tienen tres contratos que chocan (2026-12-30, abierto, antes de otro taller).** Salió de R-130: en
`product_brands` el nombre es único en toda la base, cualquiera lee toda marca activa, y un producto se guarda sólo con
una marca global o propia. Con un solo taller no molesta. Va antes de que entre otro.

**R-132 · La ficha de producto de la tienda es lo que más pesa en la base (2026-12-18).**
`pg_stat_statements`, acumulado desde el 2026-12-04 (14 días y medio):

| Función | Llamadas | ms por llamada | Bloques por llamada | Segundos en total |
|---|---|---|---|---|
| `get_public_product_page_v2` (la ficha) | 52.636 | 87,5 | 9.118 | 4.605 |
| `run_due_work_v1` (la pasada de cada minuto) | 20.806 | 98,5 | 3.358 | 2.049 |
| `agent_today_v1` («Hoy» del asistente) | 1.706 | 555 | 30.148 | 948 |
| `mail_counts_v2` (el número de «Correo») | 10.901 | 74 | 2.876 | 809 |
| `get_public_product_facets_v2` (filtros de categoría) | 10.794 | 74 | 7.084 | 800 |
| `get_income_expense_timeseries` (gráfico de Inicio) | 1.679 | 335 | 12.548 | 563 |

La revisión del 2026-12-13 ya la vio arriba (18,8 % del tiempo) y no se abrió arreglo.

La ficha, medida por partes en un producto real con relacionados: 116 ms y 14.813
bloques.
- **Los relacionados (`get_public_related_v2`) son la mitad:** 45 ms y 7.775 bloques
  para elegir 9. Puntúan, en cada visita, a los 502 productos ofrecidos contra el de la
  página.
- **Dentro de eso:**
  - calcular para cada uno la talla, el ancho de cadena y si es de niños a partir del
    nombre: 12,7 ms y 1.863 bloques, contra 377 sin esas tres funciones;
  - la lista publicada de los 61 mejores: 10,6 ms;
  - sus fichas técnicas: 10,3 ms.
- **El resto de la ficha:** las fichas técnicas del producto (12,7 ms), el producto
  (6 ms) y lo que va con él (4,9 ms).

Raíz: trabajo por visita que sólo cambia cuando cambia el catálogo. El mismo código ya lo
reconoce para otros rasgos («worked out once per change, not once per visit», con el
documento de búsqueda de cada producto).
- El arreglo es guardar talla, ancho de cadena y niño en `catalog_search_documents` al
  cambiar el producto, como sus medidas.
- Después, medir si conviene que los relacionados de cada producto se calculen al
  cambiar el catálogo y no en cada visita: la mayoría de las visitas son rastreadores,
  unas 3.600 al día.
- Va con GPT antes de construir, con las pruebas de los relacionados y sin cambiar ni
  una posición de la lista.

Las otras cinco filas de la tabla se miden igual, por partes, antes de proponer nada.

**Construido el mismo día, revisado con GPT.**
- Tomado de GPT: las mismas entradas exactas (talla y ancho de `products.name`; niño de
  `coalesce(nullif(name_n, ''), lower(name))`); `related_is_kids` como marca de
  calculado, porque talla y ancho pueden ser nulos de verdad; guardar en el mismo
  `insert … on conflict` del constructor; el criterio «al día» de las facetas, con los
  pendientes repetidos una sola vez y el producto de la página calculado si no se muestra;
  y la comparación completa aparte, en `repeatable read`.
- No tomado: nada. GPT también desaconsejó guardar las listas enteras: el puntaje depende
  de stock, precio, encargo, popularidad y compras juntas.
- `20261218230000` guarda los tres rasgos (desplegada a las 20:40, 1.486 documentos).
  `20261218231000` hace que los relacionados los lean.
- **El ensayo contra producción corrigió mi cifra.** Las listas de los 503 productos
  ofrecidos (hasta 12) salen idénticas, con lugar y tipo, pero cada llamada pasa sólo de
  23,4 a 22,1 ms (5 %), medido en los dos órdenes. Los 45 ms y los 12,7 ms medidos con
  `explain analyze` eran en buena parte el costo del instrumento, que cronometra cada paso.
  Para medir una función se cronometran muchas llamadas sin `explain`.
- **La división real, medida esa noche sin `explain`:** 100 productos ofrecidos, con los
  planes ya hechos, dentro de la base.
  - La ficha entera: 42,5 ms.
  - Los relacionados: 24,6 ms (58 %).
  - El producto: 8,0 ms.
  - Su ficha técnica: 12,0 ms.
  - El modelo: 5,8 ms.
  - Lo que va con él: 4,9 ms.
- **«La planificación no explica el resto» era falso (corregido el 2026-12-19).** Lo deduje
  de comparar una consulta por ficha (36,1 ms) contra 50 en una sola (34,5). Esa comparación
  no podía verlo: las funciones que la ficha llama por dentro rehacían su plan en las dos
  formas. Era justamente la planificación, como se ve abajo.

**La ficha, aligerada de verdad (2026-12-19).** Medida por dentro con el perfil por función
(`track_functions`), no con `explain`. De 35,1 a 13,6 ms por ficha, con las mismas respuestas.
- **Quién la pide, contado en los registros (corrige «la mayoría son rastreadores», que no
  estaba medido):** 27.906 fichas en 7 días. El 93 % son programas; uno solo, el rastreador
  de Meta, hace el 74 % y relee cada ficha unas 9 veces por semana. El 28 % de lo suyo son
  productos retirados. El 18-dic entraron 164 con nombre de navegador, y ahí se cuela más de
  un programa.
- **Los 87,5 ms no eran «carga», como decía aquí:** arrastraban versiones anteriores de la
  función. Las últimas 1.900 llamadas costaron 73, contra 47 con la misma mezcla de pedidos
  en una sola conexión. Esa diferencia sigue sin explicación: no son lecturas de disco, y las
  conexiones de la API viven días, así que tampoco son planes de conexiones nuevas.
- **Leer un producto rehacía un plan cada vez:** 4 ms fijos, 3 veces por ficha y hasta 11 en
  neumáticos y cámaras. → `20261219040000`: 0,45 ms. También lo usan los listados, el carro
  y el buscador.
- **Los relacionados puntuaban 501 productos para quedarse con 18.** → `20261219041000`
  busca primero los que comparten categoría, pieza o vínculo. 21,2 → 7,2 ms.
- **La ficha, su ficha técnica, seis ayudantes y las ofertas de lo agotado se planificaban en
  cada visita,** porque PostgreSQL 17 no guarda el plan de una función SQL que no puede
  embeber. → `20261219042000`, la misma consulta en plpgsql.
- **La página volvía a la base por las ofertas y las copias de fotos,** otros ~27 ms de viaje.
  → `20261219043000` las trae en la misma respuesta.
- **Dos carreras que ya existían en los documentos del buscador,** vistas por GPT: cambiar la
  ficha mientras se arma un documento que no existía no dejaba nota, y la pasada nocturna
  podía escribir lo viejo encima de la de cada minuto. Los filtros y el buscador mostraban lo
  de antes hasta la noche. → `20261219044000`: se anota igual, y un constructor a la vez.
  Probado con dos conexiones a producción, porque la copia no admite dos sesiones.
  Una tercera, también de GPT: un producto publicado mientras cambia una definición podía
  quedar con la anterior sin nota. → `20261219044500`: el aviso toma el mismo candado que los
  constructores antes de anotar.
- **En vivo, las mismas 45 fichas antes y después:** lo que el servidor de páginas espera a la
  base bajó de 153 a 100 ms (mediana) y de 570 a 166 en la décima parte más lenta. El primer
  byte medido desde el Mac del dueño no cambió (776 y 800 ms): ahí manda el viaje, no la base.
- **Descartado, con GPT:** guardar la ficha técnica ya calculada. Ahorraría 4 a 6 ms más a
  cambio de datos que pueden quedar viejos.
- Comparado antes de aplicar: la ficha de los 1.889 productos, sus ofertas, las 404 retiradas
  y los relacionados de los 1.432 que se muestran. Sólo cambió el orden de las marcas, que no
  tenía uno. Prueba que lo cuida: `supabase/tests/public_reads_keep_their_plans.sql`.

**Los listados y los filtros de categoría (2026-12-19, la misma madrugada).** Medido en
producción sin `explain`, dentro de una transacción que se deshace; mejor de tres vueltas:

| | antes | después |
|---|---|---|
| Listado de una categoría | 18,2 | 8,7 ms |
| Filtros de una categoría | 42,0 | 20,6 ms |
| Catálogo entero, una página | 43,1 | 20,9 ms |
| Lectura del catálogo con stock | 21,5 | 7,9 ms |
| Vitrina del inicio | 32,7 | 28,4 ms |
| Una búsqueda | 207 | 195 ms |

- **La lista de lo que va a pedido se armaba dos veces por listado,** y las ocho funciones se
  planificaban en cada visita. → `20261219045000`: se arma una vez (`offset 0`) y guardan su
  plan.
- **Para mostrar lo que hay se leía el catálogo entero:** ~1.270 fichas con su descripción y
  sus fotos, para quedarse con las 311 a 322 con stock. La lectura interna ya recibía «sólo con
  stock» y no lo miraba. → `20261219046000`: lo que no podría estar disponible no se lee. Quién
  lo está lo sigue decidiendo `get_public_products`, porque una reserva sólo resta.
- Comparado antes de aplicar: 4.922 pedidos de 27 tipos, 0 diferencias. Prueba propia:
  `supabase/tests/the_listing_reads_what_can_be_in_stock.sql`.
- **Dos comprobaciones viejas cambiaron a propósito:** le pasaban «con stock» a la lectura
  interna y exigían que no lo mirara.
- **El despliegue de `20261219045000` quedó dos minutos aplicado y sin sellar:** la
  comprobación exigía un permiso que esas funciones le niegan a `service_role` desde que
  nacieron. La base estaba bien. La comprobación se ensaya junto con la migración, antes de
  aplicar.
- Una búsqueda sigue en ~200 ms: puntúa el catálogo entero. Es lo próximo de la tienda.

**Queda de R-132:**
- El rastreador de Meta: servirle menos es decisión del dueño, porque es su tienda la que
  aparece o no en esas respuestas. Del 14-oct al 10-nov GA4 contó 52 visitas desde ChatGPT y
  5 desde Gemini; ninguna desde Meta AI.
- La validación de la ficha técnica, 6 de los 13,6 ms.
- Las otras cinco consultas de la tabla, con este mismo método.

**R-133 · Los permisos del chat se planificaban de nuevo en cada mensaje (2026-12-19).**
Abrir una conversación costaba 46 ms en la base para 41 mensajes: la quinta consulta más
cara, 31.326 veces en 15 días. El 81 % se iba en preguntar permiso.
- Cada mensaje pregunta dos veces si la persona puede verlo: por su política y por la de su
  conversación. Las preguntas son triviales (0,03 ms), pero eran `language sql` con `SET` y
  `security definer`, llamadas desde otra función, y PostgreSQL 17 planifica una así en cada
  llamada: 0,20 ms. Es la causa de R-132, pagada por fila.
- **El 2026-12-04 se midió el síntoma y se rodeó.** «~0,5 ms por conversación» llevó a no
  preguntarle al personal en la bandeja (`20261204050000`), sin buscar por qué una pregunta
  tan simple costaba eso. Abrir una conversación, los adjuntos y los contextos siguieron
  pagándolo.
- → `20261219050000_messaging_permissions_keep_their_plans.sql`: las mismas 18 preguntas,
  palabra por palabra, en plpgsql. Las políticas no cambian.

| Medido en vivo, con los permisos de una persona del taller | antes | después |
|---|---|---|
| Mensajes de una conversación | 47,2 | 10,1 ms |
| Las conversaciones, leídas por la tabla | 66,1 | 15,3 ms |
| Los adjuntos | 147 | 31 ms |
| Los contextos | 168 | 35 ms |
| Los hechos del trabajo, 10 conversaciones | 473 | 231 ms |

- Con GPT: guardar las respuestas viejas antes de cambiar ninguna (se llaman entre ellas),
  comparar también adjuntos, copias de audio y contextos, y probar a varias personas por la
  misma conexión con los planes ya hechos. De acuerdo los dos en no tocar las políticas:
  ver una conversación y leer sus mensajes son permisos distintos a propósito.
- Comparado antes de aplicar, con las 24 cuentas reales y sin cuenta: 53.443 preguntas, más
  lo que cada una lee de verdad por las políticas. 0 diferencias.
- **Dónde más puede estar:** hay 537 funciones escritas así que otra función llama. Sólo
  duelen las que corren por fila; se buscan con `track_functions`, pantalla por pantalla.

**R-134 · Las lecturas contables preguntaban el taller en cada fila (2026-12-19).** El gráfico
de Inicio costaba 753 ms en la base, y 651 eran 25.731 llamadas a `user_tenant_id()`:
`je.tenant_id = user_tenant_id()` la llama por cada fila que el filtro mira.
- → `20261219051000_accounting_reads_ask_the_shop_once.sql`: 93 comparaciones en 17 lecturas
  pasan a `= (select public.user_tenant_id())`, como las políticas desde R-121. En vivo, el
  gráfico quedó en 76 ms y los gastos del período pasaron de 41 a 7.
- **Cuatro sumaban de más, y lo vio GPT al revisar esto.** El balance de comprobación y los
  saldos por tipo y por categoría filtraban la fecha dentro de un `left join`, así que sumaban
  las líneas de cualquier fecha: con un mes elegido, el 92 % no era de ese mes. Ninguna
  pantalla las usa. Ahora calzan con el saldo de cada cuenta por sí sola, y debe y haber son
  iguales en los 12 meses revisados.
- Comparado antes de aplicar, con todas las cuentas del personal: 2.326 casos, 0 diferencias.
  Las tres versiones viejas que ya nadie puede llamar, con copias de otro nombre.
- **Queda:** 33 funciones con la misma comparación, una por función y con poco peso. La prueba
  lleva la lista y sólo puede achicarse. Retirar las cinco lecturas contables y las tres
  versiones viejas que nadie llama.

**R-135 · «Hoy» compilaba de nuevo cada expresión regular (2026-12-19).** Leer un pedido de 49
letras costaba 9,8 ms, y 13 pedidos eran 171 de los 655 ms de la pantalla. La función prueba más de
70 expresiones por trozo y PostgreSQL guarda compiladas sólo las últimas 32 de cada conexión: al
recorrerlas en ronda siempre llegaba a una recién botada.
- → `20261219052000_the_request_compiles_only_what_it_needs.sql`: cada expresión corre sólo si el
  trozo trae alguna de las raíces que exige. Una regla nueva lleva una raíz por cada alternativa.
  22.100 frases generadas y 2.627 textos reales, iguales.

**R-136 · Una búsqueda de inventario preguntaba la ficha de 1.815 productos, planificada cada vez
(2026-12-19).** El asistente buscó «consumible de taller», la búsqueda se cortó a los 4,5 s y el
dueño leyó «el inventario no respondió».
- Con palabras que no son de ningún producto, la búsqueda deduce filtros técnicos y los prueba en
  todas las fichas activas: 3.718 preguntas de qué definición usa cada producto, a 1,9 ms. 6,9 de
  los 7,8 segundos. Es la causa de R-132 a R-134, pagada por producto.
- → `20261219053000_the_search_keeps_its_sheet_plan.sql`: las dos preguntas, palabra por palabra,
  en plpgsql. 7.754 → 1.255 ms. Comparadas seis búsquedas y 10.400 preguntas: iguales.

**R-137 · El asistente sólo podía contestar lo que alguien había previsto (2026-12-19).** No supo
cuál era el consumible más comprado, cuántos diagnósticos faltaban ni cuántos presupuestos. La base
tenía las tres.
- **Causa:** una decisión del plan de agosto. Cada lectura era una herramienta con su pregunta
  adentro (unas 35), con cinco vueltas por respuesta, y cada rechazo le mandaba seguir «sin esa
  parte». Cada falla se arreglaba agregando otra herramienta, y las instrucciones llegaron a
  34.600 tokens sin cubrir la pregunta siguiente.
- → `20261219054000_the_assistant_reads_the_shop.sql` y `_shared/ai_agent/data_query.ts`: mira qué
  hay y escribe su propia consulta, sobre 386 tablas y 172 cálculos que salen del catálogo. Cómo
  queda cerrado: `docs/architecture/AI_ASSISTANT_AGENT_RUNTIME_PLAN_2026-08-04.md`, «Averiguar en
  la base».
- **Dos diseños.** El primero era un rol aparte con una vista por tabla y las reglas copiadas. GPT
  mostró que una vista copiada puede dar más que su tabla, y que filtrar por el nombre de la columna
  no ve una clave guardada en `value`: había una. El segundo corre como la persona que pregunta, con
  la RLS de siempre, y no copia nada. Es la mitad del código.
- **Un interruptor no es un permiso.** La primera pregunta en la app falló: la capacidad nueva
  entraba en la huella de permisos, y cada conversación queda atada a la huella con que partió.
  Prenderlo cerraba las 59 abiertas. Las pruebas firmaban una consulta suelta y no seguían una
  conversación. → `20261219055000_the_switch_is_not_a_permission.sql`: va después de la huella.
- **La fuente importa (2026-12-19).** Dos repreguntas se cerraron tras una sola lectura de
  `list_today` cada una. Omite postergaciones y corta en veinte. El resumen además prohibía
  contar por cuenta propia. En otra comparación se ordenaron presentaciones distintas antes
  de pasarlas a una misma unidad. `data_tools.ts` y `runtime.ts` piden contrastar cifras y
  agrupaciones con lecturas del turno. Las pruebas del servidor simulan al proveedor. Falta
  medir acierto, costo y tiempo con el modelo en la app.
- **Alcance y elección de fuente (2026-12-19).** En la primera tanda de doce preguntas,
  el saldo de deuda asentada ocultó las enviadas sin confirmar que sí suma Facturas.
  `read_scope.ts` describe filtros y recortes en cada resultado. Un total ausente
  en una página incompleta queda desconocido. 058000 separa los dos saldos y 059000
  alinea resumen y gráfico. La palabra «web» obligaba a un viaje a internet incluso
  para un canal del taller. Una medida obligaba a inspeccionar el esquema antes
  de buscar. El modelo elige la lectura y el servidor valida el
  texto que sale y los predicados estructurados.
- **Cámaras (2026-12-19).** Quitar la inspección obligatoria dejó a la vista
  otra vez el fallo de agosto. La traducción de palabras no sabía que un ancho
  cabe en un intervalo y la ficha resumida omitía las filas JSON. Una sola
  coincidencia literal agotada ocultó opciones disponibles. En 063000 la búsqueda
  compara la misma medida con filas de ficha y rótulos antes de paginar. Agrupa
  por evidencia y conserva el stock por verificar aparte. Cuatro consultas en
  la copia local con 5.000 productos sintéticos adicionales tardaron 64 a 132 ms.
- **Familias (2026-12-19).** Buscar el nombre de la pieza como texto dejaba
  fuera modelos de la misma familia. El vocabulario del catálogo y la
  inferencia de fichas estaban separados. 065000 reconoce la pieza y sus
  sinónimos antes de resolver la medida por plantilla, incluso si el nombre
  ya encontró algo. La ficha prevalece sobre el rótulo. Los casos por medir
  van aparte y se cuentan las opciones con stock que quedaron fuera de la
  página. Seis búsquedas por familia con 5.000 productos sintéticos adicionales
  tardaron entre 191 y 220 ms en la copia local.
- **Nombres y servicios (2026-12-19).** Al reconocer una pieza, 065000 cerraba
  la selección a su plantilla y excluía los servicios. En la comparación del
  catálogo, 35 de 270 búsquedas pasaron de tener resultados a quedar vacías.
  En 066000 las coincidencias por nombre y por familia entran en una selección
  común. La prueba recorre el vocabulario y compara tanto los identificadores
  como los totales de v8 y v9. El aviso de abrir Inventario también podía
  sustituir la respuesta de stock. La navegación queda en la tarjeta.
- **Una sola lectura (2026-12-19, 067000).** Conservar las identidades en
  066000 ejecutaba la búsqueda completa otra vez. La RPC v10 arma una sola
  proyección de productos y compara la frase literal y la rama en una
  inferencia compartida. En PostgreSQL 17.6 local, con 1.815 productos
  sintéticos y 13.320 hechos de ficha, 14 consultas alternadas cinco veces
  tras calentar bajaron de 368,1 a 67,7 ms de media y de 1.015,3 a 138,4 ms
  en p95. El máximo de v10 fue 139,2 ms. Falta medir el catálogo real.
  `inventory_search_one_pass.sql` compara la respuesta completa con v9
  salvo la hora e incluye cantidades independientes para reservas y conjuntos.
- **Respuesta (2026-12-19).** En tres de once respuestas se antepuso un aviso
  sobre el detalle aunque el dato pedido estaba completo. Además, presentar
  el borrador como mensaje previo provocaba correcciones en voz alta. La
  revisión recibe las lecturas sin ese borrador y contrasta un resultado
  vacío por texto. Hoy deja la agenda en la tarjeta y prioriza en pocas líneas.
- **Búsquedas externas (2026-12-19).** Exigir una frase literal del operador
  impedía reformular el pedido o buscar una pieza identificada en el catálogo.
  El servidor comprueba el texto que sale hacia internet y tiendas contra los
  datos sensibles de la corrida, incluidos nombres y cifras internas. Antes de
  compactar SQL conserva pistas de las columnas originales. La prueba de tiendas
  cubre también los alias que otro computador volvería a generar.
- **Cierre (2026-12-19).** Cortar primero las tarjetas de cada búsqueda pegó tareas
  completadas bajo un recuento. Se eligen al cerrar según lo nombrado. El contrato
  de la base exigía ids nulos en páginas parciales de inventario aunque la app abre
  justamente esos ids. El cierre repetía la escritura sin tarjetas. 061000 acepta
  ambas formas y comprueba la página. 060000 comunica el final del bloque que
  rechazó una pregunta, sin cambiar los topes.
- **Admisión (2026-12-19).** Diez preguntas por persona en un bloque de cinco
  minutos interrumpían una conversación normal. 062000 acepta veinte, con las
  mismas treinta para el taller y sin tocar las simultáneas ni el gasto. Se
  prueban la última pregunta admitida, la primera rechazada y el bloque siguiente.
- **Queda:** retirar las herramientas angostas que ya no hagan falta y achicar las instrucciones.

**R-138 · Los datos no decían qué eran (2026-12-19).** Con la consulta libre, a «¿cuántos
presupuestos faltan?» contestó mal con las consultas bien escritas: contó dos trabajos de prueba y
tomó por enviados los que nadie había mandado.
- La regla de qué trabajo es de prueba vivía en la app y en una función interna. 24 de las 28 tablas
  principales no tenían explicación, y en toda la base sólo 266 de casi 7.000 columnas.
- → `20261219056000_the_data_says_what_it_is.sql`: `workshop_board_v1()` es la tabla de trabajos como
  dato, con la misma regla de la pantalla y lo que le falta a cada uno; `workshop_test_jobs_v1()`,
  los de prueba; y 50 explicaciones comprobadas con los datos (el signo de una salida de bodega
  cambió de época, `stock_quantity` repite `inventory_qty`, `total_cost` no es un costo).
- **Pendientes (2026-12-19).** Una lectura reciente de la franja y otra de los
  libros bastaban para que el asistente confundiera presupuestar con esperar al
  cliente. En 064000 las cinco lecturas de trabajos llevan el mismo desglose de
  la tabla, incluso cuando la selección está vacía. La prueba compara los grupos
  y folios con la tabla y distingue hacer, enviar, reenviar y esperar aprobación.
- **Recepción (2026-12-19).** «Hoy» deducía la acción por la fase y el tiempo transcurrido.
  En la copia local un envío antiguo ya aprobado aún figuraba sin respuesta.
  `20261219057000` conserva la prioridad y la llave de postergación y toma el paso de la tabla.
  La prueba contrasta tabla, agenda y respuesta del asistente como integrante del taller.
  La tarjeta aún mostraba «Recibida» aun con un paso pendiente en la fila. El modelo
  de presentación de «Hoy» usa ahora ese paso en la tarjeta y en la fila compacta.
- Una prueba cuenta las tablas sin explicación: el número sólo puede bajar. Una tabla nueva llega
  con su `comment on table`.
- **Queda:** explicar las demás. Cuál sigue lo dice `assistant_runtime.data_queries`: donde el
  asistente consultó a tientas.

**R-139 · Inicio, chat, presupuestos y correo repetían trabajo por fila (2026-12-19).**
Guardar el plan de una consulta interna ayuda cuando se repite (R-133). También importa
cuántas filas llegan a ella y qué parte de la respuesta usa quien la llama.

Medianas en ms en la copia local de PostgreSQL 17.6 con datos sintéticos. Se alternaron
las versiones tras calentar la conexión, con 12 muestras por versión y 60 en el chat.
Las pruebas comparan los resultados con las funciones anteriores y cambian de taller
en la misma conexión. En uso real, la tarde del 2026-12-19, medido en
`pg_stat_statements` entre dos muestras: Inicio pasó de 292 a 68 ms (4 lecturas) y
las versiones de presupuestos de 55 a 8 ms (2 lecturas). Las otras no tuvieron uso
esa tarde; falta un día hábil.

| Migración y lectura | Antes | Después | Trabajo que se evita |
|---|---:|---:|---|
| 068000 · Inicio, 828 trabajos | 84,28 | 16,37 | La regla de R-47 usa los datos del cliente y de la bicicleta ya unidos, y cada texto se normaliza una vez. Las cinco colas comparten los trabajos clasificados. |
| 069000 · Trabajos del chat | 4,23 | 1,17 | Conserva el plan al abrir los trabajos y al pedir los hechos. |
| 069000 · Hechos del trabajo | 12,85 | 2,38 | Primero se acotan los avisos por trabajo y fecha. Con 100 chats se leyó una tarjeta en vez de 99. La RLS sigue decidiendo si hay monto visible. |
| 070000 · Versiones de 118 presupuestos | 153,06 | 84,31 | Comparar un cambio sólo necesita las líneas impresas, el descuento y el total. El documento completo conserva la historia de la bici. El taller se pide una vez y se reutiliza el plan de la suma. |
| 071000 · Resumen de 90 revisiones, con 070000 instalada | 19,31 | 15,09 | Se conservan los planes de la ficha y la cita. Las notas por chat bajaron de 4,94 a 3,53 y por trabajo de 1,60 a 0,97. |
| 072000 · Bandeja de 120 correos | 69,77 | 14,54 | Se conserva el plan de los vínculos de cada mensaje. |

- Inicio pasa los identificadores ya filtrados a repuestos. El detalle de un pedido
  compartido clasifica una vez a cada trabajo para nombrar a los demás clientes del
  mismo taller. Una prueba cuenta las llamadas, incluso con dos piezas del mismo trabajo.
- Se descartaron cambios sin ganancia repetible en `job_is_test_internal`, el armado
  de cada correo y otros ocho auxiliares de presupuestos. El documento completo y la
  búsqueda de correo vacía siguieron cerca de 11 ms. Las revisiones pueden cerrar
  propuestas al abrirse. Para medirlas en uso, leer las estadísticas de las llamadas
  de la app y evitar provocar lecturas adicionales.

**R-144 · Otros días que todavía salen de la sesión de la base (2026-12-19).** Cerrado
R-143, quedan usos de `current_date`, `now()::date` y comparaciones de una fecha contra un
instante que de noche se corren un día. Lo que más se nota: los balances y resultados que
filtran el libro con límites con hora (`get_trial_balance`, `get_income_statement_data`,
`get_expense_period_details`, `get_balance_sheet_data`), los números de pedido y de factura
web que toman el año de UTC, el vencimiento de una liquidación, la reposición (540 días) y
las tareas cuyo plazo es un día escrito como medianoche UTC. En la app, los formularios que
mandan un día como medianoche UTC. Arreglo: un día elegido viaja como fecha, un instante
conserva su zona, y el día se saca con `tenant_business_date` o `accounting_day_internal`.
El inventario por función y línea lo hizo GPT (fuera del repositorio, en la carpeta del plan
del taller, `fechas-de-sesion/`). Cada lectura se cambia junto con quien le manda los límites.
Medido el mismo día, pesa menos de lo que parece en el código:
- Los reportes devengados mandan el día sin zona y calzan con `entry_date`: ninguno pierde ni
  suma un día. El que sí fallaba era el Estado de Resultados en Efectivo con «Año a la Fecha»,
  que terminaba a las 00:00 de hoy y dejaba fuera todo lo del día. Corregido: en caja el último
  día cuenta entero (`test/unit/income_statement_whole_days_test.dart`).
- Las tareas nuevas guardan su plazo a las 18:00 del taller. Con medianoche UTC quedan sólo
  cinco abiertas, de agosto.
- Los números con año o mes (pedido web, su factura y el pedido a proveedor `PED-`) cambiaban
  tres horas antes la última noche: un pedido web del 31 a las 21:30 habría salido `WEB-27`.
  Corregido antes de que pasara (`20261220050000`), con una guardia en
  `numbers_take_the_shop_year.sql` para la próxima función que numere.
- El asistente decía el día anterior en 174 de 347 gastos al preguntarle por los recientes.
  Corregido con `accounting_day_internal` (`20261223040000`, 2026-12-22). Sus otras
  herramientas mandaban las horas en UTC, y la tarjeta de una conversación decía «Último
  mensaje» tres horas adelantado. Ahora las pasa a la hora del taller `shop_time.ts`, en un
  solo punto. Comparado con la regla de la base en 1.600 fechas reales, sin diferencias.
- Siguen el vencimiento de una liquidación y la reposición (540 días), donde un día más o
  menos no cambia lo que se hace.

**R-147 · El papel de un trabajo con dos bicis nombra una sola (2026-12-20).** El presupuesto
toma el nombre de la bici del encabezado: salió «para tu Scoop» con los trabajos de la
Bianchi. Dos días después el taller sacó la Bianchi del trabajo para mandar el de la otra, y
así quedó suelta (R-125). Son 19 de 709 trabajos, 3 de cada 100. Arreglo: el documento
(`job_delivery_document_*` y la versión del presupuesto) agrupa sus líneas por bici y nombra
cada una, en el PDF, en el mensaje y en «Mi cuenta»; con una sola queda igual. Lo que ve el
cliente pasa primero por un lienzo.

**R-157 · El código de un producto es único entre todos los talleres
(2026-12-21).** `products_sku_key` es un índice único sobre `sku` solo, sin
`tenant_id`. Un segundo taller no puede usar un código que ya tiene otro, y el
error le dice que existe. Hoy no molesta: de 10 talleres en la base, uno solo
tiene catálogo (los otros suman una ficha). Lo conocen y lo rodean
`convert_product_to_set_internal_v1` y su vista previa, y estaba anotado como
trampa en `AGENT_DATABASE_CONTRACT.md`, no como algo por arreglar. Arreglo: un
índice único `(tenant_id, sku)` creado con `concurrently`, y después soltar el
global; antes, revisar los `on conflict (sku)` y las búsquedas por código que
no filtran taller. Dónde: una migración sobre `products`. Altera una tabla
caliente: fuera de horario.

**Salud en la revisión del 2026-12-20 (domingo, 04:05 en Chile).** Cuadre
contable: cero descuadres. Tareas de fondo de siete días: cero errores. Los 5xx
del día son el reinicio de las 01:45 (el ensayo del respaldo, ya en el contrato
de la base) y tres sueltos. Tienda de punta a punta hasta antes de pagar, en
teléfono y escritorio: sin fallas nuevas; sigue el 400 de R-84. El asistente
falló 1 de 154 veces en la semana (`maximum call stack size exceeded`, 12-16,
modelo grande, sin detalle en los registros): **falta medir** si se repite. El
disco del Mac del dueño quedó en 9,6 GB libres, con 21 GB en
`.claude/worktrees` de sesiones en curso o ya terminadas.

**Salud en la revisión del 2026-12-27 (domingo, 04:05 en Chile).** Cuadre
contable: cero descuadres. Siete días de tareas de fondo y de pg_cron: cero
errores. API en 24 horas: ningún 5xx; de las funciones, dos, los dos de R-82.
Tienda: ningún 5xx, y de punta a punta hasta antes de pagar, en teléfono y
escritorio, sin fallas salvo R-84 y R-210. GitHub Actions: lo último en `main`
en verde, y la web del ERP y la tienda en ese mismo commit. El asistente: 57
de 57 respuestas bien; la falla del 12-16 no se repitió. De los avisos al
cliente falló uno, el ya anotado en R-197.
- **«Hoy» creció y se cortó dos veces.** `agent_today_v1` promedia 977 ms desde
  el reinicio del 12-20 (era 722 cuando se decidió dejarla): el 10,8 % del
  tiempo de la base y lo segundo que más pesa. En horario del taller el 10 %
  más lento pasa de 1,5 a 2,2 s, y el 12-23 dos lecturas pasaron el límite y
  respondieron 500. Sigue bajo el 1,5 s que se puso para retomarla, pero el
  promedio no muestra los cortes. **Medido el 2026-12-28 en reposo, con 12
  trabajos activos: 0,53 s**, y en horario del taller se duplica porque la base
  comparte procesador. Por parte, en milisegundos: trabajos 164 (de ellos, lo
  que le falta a cada uno 83, su plan de pasos 44 y los chats 27), lo que hay
  que contarle a quien retira 70, comprar 60, precios 40, cuentas 32, banco 28,
  conteo 28, repuestos 18; las otras ocho suman 35. No hay una causa única.
  Se arregló lo que crecía solo (`20261228170000`): lo que le falta a un trabajo
  recorría todas las líneas del taller por cada bici. «Hoy» baja un 8 %, y la
  ficha de la bici y el papel que se entrega, un 30 %.
- **La vigilancia de los modelos corre cada diez minutos** (`claude_models`,
  779 pasadas en siete días, ninguna encontró nada; 64 sin aviso). Es
  liviana; anotada por ser un reloj.
- **El disco del Mac del dueño: 14 GB libres.** `.claude/worktrees` ocupa 18 GB
  en 18 copias; 10 no tienen nada sin guardar ni commits fuera de `main`.

**R-218 · La foto de una cámara muestra otra medida que su ficha (2026-12-27, abierto; decía R-210, que era de otro).**
En la tienda, la 10TEN aro 26 (código 23209, 2 en stock) se vende como 1.95-2.20 y la caja de la
foto dice 2.30/2.50. O la foto es de otra o la medida está mal: se resuelve mirando la caja en la
bodega. No se sabe si hay más: **falta medir**, comparando lo que se lee en la foto con el nombre y
la ficha técnica. De raíz: que quien lee la foto para llenar la ficha avise cuando choca con el nombre.

**R-165 · Las fotos de un ingreso que nadie guardó no se van nunca (2026-12-22,
espera la palabra del dueño).** La foto de la bici sube antes que la bici. Si el ingreso
se deja, o si la subida se corta y se saca otra, quedan en `vinabike-files`
(`<taller>/bike-intake/<juego>/`, unos 2 MB cada una) sin que ninguna bici las mencione,
y su imagen de catálogo en el depósito público si alcanzó a hacerse. Borrarlas es sin
vuelta atrás, así que el plazo lo decide el dueño: se le propuso una semana. De raíz: una
función que lea `storage.objects` y no la tabla (una subida cortada no tiene fila) y
entregue las de más de ese plazo sin bici, y `bike-portrait`, que ya tiene la llave del
depósito y corre una vez por ingreso, las borra. La lectura demora 1 ms con los 47
archivos de hoy. Hay tres juegos de prueba míos ahí.

**R-167 · El Balance muestra IVA a favor cuando se debe (2026-12-22).** Las compras
suman el crédito en 2120 y las ventas el débito en 2150, y nadie cruza las dos al
cerrar el mes: el crédito sigue entero como activo aunque ya se usó. Además, el IVA de
lo cobrado con tarjeta sin factura se paga contra 2150 y nunca se anotó ahí (el libro
lo tiene como vendido; «Resultado del mes» lo aparta, el Balance y el Estado de
Resultados no). El 2026-12-22 el libro daba un saldo neto a favor y
`vat_months_internal` dos meses por pagar. La plata está bien («Disponible» no lee
esas cuentas): lo malo es el informe. Arreglo de raíz: un asiento mensual que salga de
`vat_months_internal`, anote el débito que falta contra las ventas y cruce crédito y
débito, con su reverso si el mes cambia; los meses pasados, uno por mes. Antes de
hacerlo, el resultado del mes tiene que dejar de restar aparte ese mismo IVA, o lo
descontaría dos veces. Se ensaya con el examen de `month-review-contract.md`.
Medido el 2026-12-30, antes de construirlo: (1) lo pagado por mes no es lo que el ERP
calcula, y la diferencia (PPM, reajustes, meses anteriores a las ventas del ERP) no se
puede clasificar sin los F29 presentados, que están en el SII con la clave del dueño: se
miran primero, o quedaría plata sin explicar en 2150; (2) `vat_months_internal` lee como
pago todo débito de 2150 que no viene de una venta, y como crédito todo lo de 2120: el
asiento nuevo necesita su propio `source_module`, y las dos funciones que leen esas
cuentas (ella y `business_result_internal`) tienen que saltárselo.

En la misma vuelta, **el PPM del F29 está al 1 %** (`generate_f29_from_accounting_internal`),
ocho veces lo que paga una Pro Pyme. La
[Circular 53 de 2025 del SII](https://www.sii.cl/normativa_legislacion/circulares/2025/circu53.pdf)
fija 0,125 % para 2025, 2026 y 2027 con ingresos de hasta 50.000 UF, y 0,25 % desde
2028. La tasa va por año en la función y en `ppm_tasa_porcentaje`, y «Disponible» la
suma: con la venta neta de junio a noviembre son unos $2.700 al mes, y el ERP dice unos
$21.000. El régimen se confirma con el
código 115 del próximo F29; en la cartola y en los gastos no hay ningún pago del
formulario que lo diga.

**R-162 · El portal del cliente dibuja una MTB rígida para todo tipo sin dibujo
propio (2026-12-21).** `customerBikeSilhouette` tiene cuatro trazos y manda a
«rígida» las de niño, BMX, fixie, eléctricas, ruedas y sillas de ruedas. Hoy no
se nota: los 20 clientes con cuenta suman 11 bicis, diez rígidas o de paseo y una
eléctrica. Los dibujos que falten los hace GPT.

**R-170 · El motor de compatibilidad trata como cierto todo lo escrito (2026-12-22,
abierto; apagado desde el 2026-11-30).** `_hasConfirmedValue` acepta cualquier valor que no
diga «desconocido», también lo supuesto por el tipo de bici, y con eso declaraba
incompatible un cassette. Además hay cinco lugares que juzgan lo mismo con reglas propias
(el motor, `part_bike_fact_change.dart`, SQL, el asistente y las necesidades). Se rehace,
no se parcha: el contrato del motor nuevo, su examen y el orden están en
`BIKE_WORKSHOP_MASTER_SCHEMA.md` §6. **Hecho el 2026-12-22:** cámaras y cadenas, en silencio
(`20261223060000`, `20261223070000`), con el origen y la certeza de cada dato
(`product_fit_facts_internal`). La cadena ya se ofrece por la ficha al resolver lo que pide el
diagnóstico (`20261223080000`, interruptor `company_settings` `fit_families`); la cámara sigue por
nombre: con sólo el aro la deja más abajo (27 de 49 contra 33). **Falta** anotar la medida del
neumático al recibir, el piñón y el cassette, y sacar los juicios viejos de cada familia encendida
(`BikeProductCompatibilityService`, el asistente y las necesidades de stock).

**R-175 · Botones que el lector de pantalla nombra y no puede apretar (2026-12-22, abierto).**
Un `Semantics` con `button: true` y `excludeSemantics: true` borra la acción del botón que
envuelve; si no repite el suyo en `onTap`, TalkBack y VoiceOver lo leen y no lo activan. Son 88
de 189, en 58 archivos, también en el portal del cliente. Los tres de la caja del asistente ya
quedaron. Arreglo: el `onTap` en cada uno, y una prueba que recorra `lib/` y no deje entrar otro.

**R-177 · La ficha guarda la suspensión que supone por el tipo de bici (2026-12-22, abierto).**
`bike_form_dialog.dart` y `bike_spec_draft.dart` la escriben con origen `bike_type`: 259 de 326
fichas. Ya no esconde la horquilla en Diagnóstico, y se lee «Sugerido por el tipo de bici · sin
confirmar». De raíz: proponerla sin guardarla, y borrar las 259.

**R-178 · Dos repuestos iguales y uno pendiente: el ERP da los dos por no puestos (2026-12-22,
abierto).** `job_part_left_pending_v1` contesta por producto y bici, no por línea ni cantidad. No ha
pasado todavía. De raíz: `supply_needs` guarda la línea y cuántas unidades faltan.

**R-179 · El presupuesto era uno solo: todo lo que se encontró, o sacar línea por línea
(2026-12-22, abierto).** Lo pidió el dueño: esencial, recomendado o completo, por cuánto trabajo se
hace y no sólo por la calidad del repuesto. **Hecho:** los tres desde el Diagnóstico rápido y en
«Ajustar presupuesto», y `job_quote_kinds_v1` para el asistente («algo más barato», «tiene $40.000»),
con la escala de `BIKE_WORKSHOP_MASTER_SCHEMA.md` §7.6 (`20261223090000`, interruptor `quote_kinds`).
El presupuesto que recibe el cliente dice también lo que puede esperar (`20261223100000`), y en
«Ajustar presupuesto» se escribe el tope («hasta $40.000», `20261223110000`): la Bianchi PG-00754
sale en $56.000 con un tope de $60.000, y ese cliente terminó haciendo $52.000, con cinco de las
mismas seis cosas. Quien lee los chats no usa la escala: en PG-00745, PG-00751 y PG-00752 dejaba
fuera más de lo que el taller hizo. Y ahí mismo se cambia un repuesto por otro que hace lo mismo
(`20261223120000`): en 100 de 298 trabajos de 180 días había uno al menos 25 % más barato, que bajaba
el presupuesto un 17 %. Los ejemplos del dueño que faltaba poder marcar al recibir la bici, neumático
gastado, pinchazo y rayo cortado, están en el Diagnóstico rápido, y también el freno gastado
(`20261223140000`, `20261223180000`): en 180 días se cambió la cámara en 61 trabajos, y en 41 la bici
pasa por ese diagnóstico. **La calidad según la bici** la dan sus
piñones, no una lista de marcas (`20261223150000`): entre las cadenas que sirven va primero la hecha
para ellos, y la económica (HV408) quedó para 6 y 7. Se midió la marca: acierta lo mismo que «el más
usado» (279 contra 277 de 516). Más allá de la cadena rinde poco mientras no haya qué elegir: de los 53
repuestos más usados, 19 tienen un solo precio en la bodega y 3, nada. De paso: unas pastillas contaminadas o un disco torcido
no proponen nada, porque el catálogo no tiene ese servicio unido a su hallazgo.

**R-180 · Ponerlo va dentro del precio del repuesto, y cada vez a otro precio (2026-12-22, abierto).**
De 366 repuestos en 120 días, 184 se cobraron sobre el catálogo ($3.000 de mediana) y sólo 43 de ésos
tenían además un servicio de esa parte. La misma cámara de $5.500 salió a $6.000, $8.000 y $9.000. El
Diagnóstico rápido y «El diagnóstico pide» proponían el precio del catálogo: aceptarlo era no cobrarlo,
hasta unos $43.000 al mes. **Hecho** (`20261223160000`, `20261223170000`): un monto por repuesto, el que
el taller ya cobraba, dentro de su precio; las pastillas no lo llevan si ese freno se regula, ni la cámara
si en esa rueda se cambia el neumático. Se cambia en «Precios de servicios». **Falta** lo que se agrega
con el buscador del formulario, que sigue a mano (calipers, motores, mazas, pedales, y la cámara que nadie
marcó pinchada): va con su rediseño. Y el precio de la cadena, que ya trae
la puesta en el catálogo y por eso también sale así en la tienda.

**R-181 · Un cliente repetido no se puede juntar (2026-12-23, abierto, leve).** 18 celulares están en 40
fichas, y en 5 grupos coincide también el nombre. La base sólo rechaza el mismo cliente creado de
nuevo en diez minutos (`guard_customer_recent_duplicate`); el que vuelve meses después y no se
encuentra al buscarlo quedaba dos veces, con sus bicis, sus facturas y su deuda partidas: uno al mes.
**Hecho el 2026-12-23:** al crear, «Ya tiene ficha» muestra la que ya usa ese celular y la ofrece, sin
detener el alta (`CustomerPhoneMatch`). **Falta** el comando que junte las que ya están, como
`merge_products_v1`, con vista previa y vuelta atrás: 18 llaves foráneas y cinco columnas sin llave
(`customer_visits`, `customer_workshop_notice_preferences`, `whatsapp_review_requests`,
`workshop_customer_notices` y `legacy_auth_identity_repair_receipts`). Pesa poco: en 8 de los 18 una de
las fichas está vacía.

**R-182 · El portal pide la fila completa del cliente en vez de lo que muestra (2026-12-23, abierto, sin
apuro).** Medido: las notas de las fichas son el código importado de Zoho (1.336) y seis avisos de cuentas
unidas; nadie escribe ahí. De raíz: `get_my_customer_v1` con lo que se muestra, usarla en
`customer_account_service.dart` y en `services/storefront_html` (portal, checkout, cotización y encabezado),
un comando para guardar el perfil, y después sacar «o la suya» de las políticas de `customers`,
`customer_addresses`, `online_orders` y `online_order_items`. El orden importa: la tienda primero, o el portal
queda sin perfil. Si algún día el taller empieza a escribir notas de clientes, esto pasa primero.

**R-183 · Lo que alguien pide al dejar la bici no tenía precio hasta otro día (2026-12-22,
abierto).** En 180 días, 85 de 287 bicis llegaron con un pedido que no necesita diagnóstico («cambio de
cámara trasera», «centrado de rueda»): 21 tuvieron su línea al recibirlas y 33 esperaron hasta otro día.
El ERP ya leía esos pedidos, pero el formulario sólo preguntaba con la hoja de diagnóstico llena, y «Hoy»
mandaba a completar un trabajo donde no se veía qué faltaba. **Hecho** (`20261223190000`; su encabezado
dice R-181): «Lo que pidió», en «Recibir» y en el trabajo, con el servicio listo para agregar y el
repuesto con su precio aproximado. El mismo día, comparando lo que decía con lo cobrado en un año, salió
que daba precios falsos: «cambio de maza» sin sus $22.000 de enrayado (29 de 29 lo llevaron), «cambio de
frenos» a ≈ $8.000 (unas pastillas; se cobró de $9.000 a $50.000) y «piola de freno» a ≈ $150. Y al agregar las
pastillas, la mantención pedida salía de la lista sin cobrarse. Corregido antes de que abriera el taller
(`20261223220000` a `20261223250000`), y el aproximado pasó a ser el precio del medio, también en los tres
presupuestos: el del más usado erraba el doble (pedales a $30.000 por $15.000). «Hoy» los mandaba a
diagnosticar al final de la lista; ahora, sin nada por revisar, pide el presupuesto entre lo primero
(`20261223270000`). **La lección:** un precio nuevo se compara con lo cobrado para cada
pieza antes de publicarlo, no sólo para las más pedidas. **Falta** medir cuántos salen cotizados y aprobados
en el mesón; cobrar sólo la instalación de lo que trae el cliente (hoy se escribe a mano: una de cada veinte); llevar lo pedido a la propuesta del Diagnóstico rápido; y separar «No hace falta» en no lo
necesita, para después y mal leído.

**R-185 · De día, lo que nadie contesta se pierde, y de noche Claude no sabía lo que más le preguntan
(2026-12-23, abierto).** En 60 días, 10 de 18 preguntas por Instagram en horario no las contestó nadie.
**Hecho** (`20261223280000` a `20261223300000`, `docs/architecture/claude-en-los-chats.md`): de noche dice
en qué va la bici, los servicios publicados y cómo pagar, y lo que queda para el equipo sigue en «Hoy»; de
día parte en sombra, con su interruptor. **La lección:** antes de construir sobre «sin respuesta», se leen
los casos: 59 mensajes eran 8 preguntas. **Falta** que el dueño prenda lo de día, y que Claude sepa lo que
el ERP no tiene y preguntan seguido (estacionamiento, retiro a domicilio).

**R-186 · Lo que le falta a la transferencia (2026-12-23, abierto).** Está encendida (ver Cerrado). La cartola
llega dos o tres veces al mes, así que la plata la sigue mirando una persona en la cuenta del banco: la ficha
dice hasta qué día llega la cartola y si el abono está. El recordatorio antes de que venza lo apartado está hecho
(`20261223390000`) y espera que el dueño apruebe su texto: sin él no sale nada. **Lo que se descartó:** esconder la
cuenta en la página del pedido al vencer. Igual la tiene en su correo, el producto casi siempre sigue ahí y la
plata que llega tarde ahora se anota siempre (R-161); la página ya dice hasta cuándo está apartado.

**R-188 · Un diálogo suelta su campo de texto antes de terminar de cerrarse (2026-12-23, abierto, leve).** Quien
lo abre crea el `TextEditingController` y lo suelta apenas vuelve `showDialog`, con el diálogo todavía
desvaneciéndose. En la app publicada no pasa nada (el control existe sólo en debug), pero en la app de prueba da
pantalla roja y bota las pruebas que vienen después. Había 41 lugares; los dos de Pedidos web quedaron con el
diálogo dueño de su campo (`_PaymentConfirmationDialog`), que es la forma de arreglar los otros al tocarlos.

**R-190 · 450 definiciones que ninguna ficha usa (2026-12-23, abierto, leve).** Quedaron al acortar las fichas (R-189).
El motor de compatibilidad anterior, apagado, todavía nombra unas 70. Se van con él, cuando el nuevo lo reemplace
(Master Schema §6.6); antes no estorban. También sobra `products.specifications`, que ya no lee nadie.

**R-194 · Reglas del taller atadas al nombre de una categoría (2026-12-23, abierto).** Al querer que «Rotores» se llame
«Discos de freno», nueve funciones de la base resultaron reconocer la pieza por el texto de su ruta («/ frenos /
rotores», «/ punos»): el nombre corto de una línea (27 renglones), lo que pide un trabajo, su ficha, las piezas del
diagnóstico, el presupuesto por tipo, lo que falta comprar y el resumen del negocio. También `product_category_resolver.dart`
y la lectura de facturas. Quien cambie un nombre en «Categorías» las apaga sin que nadie avise. → La pieza se reconoce por
una clave fija, como ya lo hace la ficha técnica (`spec_templates.key`), y el nombre queda sólo para leerlo. Hasta
entonces una categoría de Componentes no se renombra.

**R-196 · Pendientes del correo que nadie puede cerrar solos (2026-12-24, abierto, leve).** Un recibo de Google Play o de
WhatsApp no trae folio y la regla busca el gasto por folio: 9 en cuatro meses. Una reseña contestada en Google sigue
pidiendo respuesta: 10 en «Para hoy». → El recibo se cierra con el cargo del banco ya conciliado con su gasto, como las
transferencias desde `20261224060000`. **La reseña, hecha el 2026-12-31** (`20261231780000`): su aviso se cruza con la reseña que el
ERP lee cada día, por el primer nombre y la fecha (19 de 20 reales se reconocen), y se cierra al tener respuesta en Google;
«Review Business Profile policies» ya no cuenta como reseña. Una regla que depende del día no va en ese estado, que queda guardado:
las listas ya dejan fuera lo de más de 45 días (`20261231790000`). Faltan los recibos.

**R-197 · Un aviso no sale si el celular ya conversa a nombre de otra ficha (2026-12-24, abierto, leve).** La conversación de
WhatsApp queda ligada a un cliente y no cambia de dueño. Si la misma persona tiene dos fichas con el mismo celular y el
trabajo está a nombre de la otra, `ensure_whatsapp_conversation_binding` lo rechaza y el aviso queda «No salió». Medido el
24-dic: 0 de 129 trabajos reales en 60 días, aunque 17 celulares están en más de una ficha; apareció con uno de prueba. No
se construye nada por ahora. → Si llega a pasar, que el aviso salga por la conversación que ya tiene ese celular, sin
cambiar de quién es, y que la pantalla ofrezca juntar las dos fichas.

**R-198 · El repuesto decidido en un equipo no llegaba a la tabla abierta en otro (2026-12-24; cerrado el 2026-12-31).** Con «pedido»
marcado en el celular, el computador seguía diciendo «por pedir» hasta la próxima carga: otra persona podía pedirlo de nuevo.
→ `supply_needs` y `supply_need_links` ya avisaban por `table-changes`, desde el carro por proveedor; faltaba quien escuchara. La tabla
de trabajos escucha mientras está abierta (`JobPartsService.watch`) y lee una vez por decisión. Leer no escribe si no hay nada que poner
al día (medido con `rollback`: dos lecturas seguidas, 65 y 40 ms, cero escrituras), así que dos equipos abiertos no se responden.

**R-199 · El caché de borde de Cloudflare ya nadie lo lee (2026-12-24; cerrado el 2026-12-31: el código salió con la 1.32.1).** Se hizo para la portada
en Flutter; hoy todas las páginas públicas salen del servidor de la tienda (medido ese día: ninguna de las nueve probadas
carga Flutter). Queda su reloj, que le pide los datos a la base cada cuatro minutos (360 veces al día), la precarga de
`web/index.html`, la de `scripts/sync_seo_index.sh`, `_tryEdgeCache` en `website_service.dart` y la carpeta `cloudflare-worker/`.
La sesión de `wrangler` de este Mac es de la cuenta personal del dueño y no de la del sitio: publicar desde ahí crea otra copia
con su propio reloj (pasó ese día y se borró al tiro). **2026-12-31:** al apagar las llaves antiguas quedó contestando 401 y se le
quitó el reloj desde la cuenta del sitio (entra con Google, la del taller): sus 360 llamadas al día se acabaron. No se borró, así
volver atrás es agregarle el reloj otra vez. Desde ese momento la app pierde una vuelta preguntándole antes de ir a la base.
→ Sacar el código (`_tryEdgeCache`, `warmUpEdgeCacheHost`, las precargas y la carpeta).

**R-376 · El taller le dijo al cliente que ya pidió la pieza y el trabajo seguía «por pedir» (2026-12-31, cerrado).** Otra
persona podía pedirla de nuevo. → La lectura de los chats lo deja propuesto en el repuesto que falta, con el mensaje, la fecha y el
proveedor si se nombró, y una persona lo confirma en un toque: en el panel, en «Hoy», bajo el mensaje y en el trabajo. Nunca se anota
solo, y mientras espera no entra a un pedido. Un solo dato (`heard`) para todas las pantallas. Con 60 días de chats hubo un caso real y
ocho parecidos; el ensayo encontró que sin trabajo quedaba como una tarea suelta. Interruptor `chat_part_ordered_mode`. **Cerrado el
2026-12-31:** el examen con el modelo real dio 74 de 74 (los 25 nuevos y los 49 de siempre, dos de los cuales antes fallaban), la
instrucción quedó escrita en la de siempre y el interruptor está en `on`.

**R-377 · Dos espacios de fotos de 2025 miraban el espacio y no a la persona (2026-12-31, cerrado, `20261231720000`).** `vinabike-assets` y
`bug-screenshots` nacieron en octubre de 2025, cuando sólo entraba el taller; con cuentas de clientes y de otros talleres, sus reglas
quedaron cortas. Lo encontró la sesión de las fotos; de 11.326 archivos, ninguno lo subió un cliente. → Cada taller guarda y cambia lo
suyo, por el número que lleva la ruta; las antiguas, sin número, son de Viñabike. Ensayado con las cuentas reales y comprobado con la
sesión del ERP (sube, lista y borra). La primera versión preguntaba por foto y una lista pasaba de 12 a 180 ms: el taller de la persona
va en su propio `select` y la ruta se mira antes, y quedó en 30. La app ponía el número en unas carpetas y en otras no (productos,
categorías, clientes y el logo): ahora lo pone la única función por donde sube todo (`ImageService.folderOfShop`), y otro taller también
puede.

**R-380 · «Sigue leyendo» ofrecía la romería en todas las guías (2026-12-31, cerrado).** Al final de cada guía del sitio salían las tres
más nuevas, tuvieran o no que ver: desde noviembre la primera era Lo Vásquez, también para quien leía de frenos. → Van primero las guías
que ésta enlaza o que la enlazan (`websiteGuidesToReadNext`), sin una lista aparte que mantener. En la misma tanda, los bloques «Imagen» y
«Tabla» y «Productos» por medida (`get_public_product_size_fits_v1`, `20261231640000`), con la guía de medidas de neumáticos como primer
uso. **Lección:** una equivalencia de medidas se comprueba en la tabla del fabricante, no en el resumen de un buscador: así apareció una
frase falsa que ya estaba escrita.

**R-379 · Un cliente podía aprobar por WhatsApp un trabajo ya cancelado (2026-12-31, cerrado, `20261231740000`).** Al cancelar, el
presupuesto queda «pendiente» (25 de 53 cancelados) y el botón del mensaje seguía sirviendo. Lo encontró la inspección nocturna. → El
toque no aplica y sale por el camino de un presupuesto vencido: el aviso en la campana, para conversarlo, porque quien aprueba algo
cancelado todavía lo quiere. El estado del presupuesto no se toca: al deshacer la cancelación el mensaje vuelve a servir.

**R-378 · Las capturas de fallas son del taller (2026-12-31, cerrado, `20261231730000`).** Completa R-377: en producción quedaba una regla
de lectura de `bug-screenshots` puesta por un guion de febrero y no por una migración. Se quita y el espacio queda privado. Ninguna
pantalla las muestra (son de `bug_reports`, la tabla anterior a `problem_reports`); el equipo las abre con su cuenta.

**R-375 · La página de un trabajo se rehace por partes (2026-12-31, lista y apagada).** Medida el 30 de diciembre en un
teléfono: la primera línea del trabajo salía a 1.103 px, después del cliente, la bici, los plazos y el diagnóstico, y la página medía 4,3
pantallas para dos líneas de mediana. Mostraba además un trabajo con repuestos por pedir igual que uno sin nada pendiente. → `JobPage`:
el encargo, las líneas con lo que espera cada una (por pedir, en camino, por aprobar, sin stock), cuánto, y lo demás en filas que se
abren; un botón, el paso que sigue. La primera línea queda entre 290 y 420 px, y en el computador entra entera en una pantalla. No lee nada
nuevo: junta lo que la tabla, «Hoy» y el chat ya leían por separado (`JobPageReading`). Sale con «trabajo» en `new_screens`.
**Segunda parte (31 de diciembre):** una línea se abre donde se lee y ahí se le cambian cantidad, precio, lado e indicaciones; «Quitar»,
«El cliente no quiso» y «Agregar», con el catálogo o escrito a mano. Se guarda solo y se deshace diez segundos (`JobLinesEditor`), por los
mismos comandos del formulario. Ensayado con los 18 trabajos abiertos y vuelta atrás: guardar sin cambiar nada deja todo igual; un precio,
una cantidad, quitar o agregar mueve sólo esa línea, el costo del trabajo y su factura en borrador; los 5 que la base no deja tocar son
los mismos que la página protege. Con las 2.173 líneas reales, cambiar una cosa no arrastra otra. Siguen en el formulario, que se abre en
«Productos»: las preguntas de un servicio («Configurar»), cambiar un producto por otro, pasar una línea a otra bici y ordenarlas.
**Tercera parte (31 de diciembre):** mientras el cliente no dice que sí, las líneas van en «Lo que pidió», «Recomendado» y «Puede
esperar», cada una con su porqué y su casilla; sin marcar, espera en su lugar y el total cambia al tocar. Lo que el diagnóstico encontró
y nadie agregó va al final de su grupo: se agrega con un toque o se elige ahí mismo. Aprobado, lo que esperó y lo de otras visitas es una
fila, «Para después», que parte abierta al retirar. El diagnóstico se contesta en la página, por partes; en una bici sin líneas que nadie
ha mirado va primero. No escribe otra regla: usa `job_quote_kinds_v1`, «Ajustar», lo pendiente de la bici y el diagnóstico rápido
(`20261231750000`). Abre en 1,2 a 2,2 segundos desde Seattle, en la app de prueba. **Encenderla** cuando el dueño la haya mirado.

**R-387 · Un mensaje del equipo podía salir dos veces, y un aviso perdido no lo repetía nadie (2026-12-31, cerrado, `20261231840000`,
función `push-notification`, app 1.33.1).** Se revisó mientras el dueño le escribía a un mecánico: los once mensajes del equipo sonaron, una
vez y en orden. Con mala señal no estaba asegurado: el mensaje salía una vez, y si se perdía la respuesta volvía a la caja aunque hubiera
llegado. → Se guarda en el teléfono antes de salir y se repite con la misma llave hasta que el servidor contesta (`MessageOutbox`); la caja
queda libre al tiro. El chat abierto leía de nuevo sus 250 últimos mensajes con cada señal, hasta 457 KB y cuatro veces por un WhatsApp que
sale; ahora lee el que cambió, y al volver la señal los últimos 40. El aviso pedía su llave a Google cada vez y leía una cosa después de
otra: ahora la guarda y las pide juntas (de 0,68 a 0,38 s en un Android y de 0,48 a 0,32 en un iPhone, con una base simulada). Un aviso que
no contesta en dos minutos se pide otra vez. Una nota de voz ya no deja esperando a los demás. Tocar un aviso en un iPhone queda anotado, y
es la única prueba de que suena. **Lección:** «el servidor no contestó» no es «no llegó»: lo que se manda lleva su llave desde el teléfono,
y repetirlo no puede dejar dos.

**R-388 · Las llamadas de la base van por tandas, y una lenta deja esperando a las demás (2026-12-31, abierto, leve).** `pg_net` no parte
otra tanda hasta que contestan todas las de la anterior, y después descansa un segundo (`src/worker.c` de la 0.19.5). En 24 horas: la
lectura del correo, 701 veces, 1,4 s la mitad y hasta 10; los archivos de proveedores, 94, 2,6 s la mitad y 29 sobre 5; los canales de Meta,
92, 1,7 s; AliExpress, dos veces, 33 y 12 s. La fila está ocupada un 5 % del día y un aviso que cae ahí sale 1,3 a 2,4 s más tarde. → Que
`supplier-feed-sync`, `meta-channel-sweep`, `aliexpress-catalog`, `aliexpress-search`, `aliexpress-coupons` y `business-hours-sync` lean lo
que les mandan, contesten 202 y sigan (`EdgeRuntime.waitUntil`): todas anotan su resultado con su boleto, y nadie lee lo que contestan. Son
seis despliegues por una espera de uno en quinientos mensajes: no lo hice.

**R-389 · Abrir un chat desde el aviso, en un iPhone, arma Inicio debajo (2026-12-31, abierto, leve).** Los mensajes llegan a los 2,3 s de
la primera petición y se ven a los 3,7: en ese rato el teléfono está armando Inicio, tapado por el chat (`_handOffInitialToolbarLink`). →
Armarlo después de mostrar el chat. Toca el armazón de la app, no Inicio, y hay que medirlo en un iPhone.

**R-390 · El teléfono del dueño perdió la señal en vivo 17 veces entre las 16:07 y las 16:37 (2026-12-31, abierto, leve).** Cada vuelta
leía unas veinte cosas. Con el cambio, volver antes de cinco minutos lee sólo el chat abierto. Mirar si sigue.

**R-391 · Los mensajes de clientes y proveedores no tienen quien repita su aviso (2026-12-31, abierto, leve).** Es si la llamada se pierde.
Hoy contestaron 137 de 137. → La misma red que los del equipo, si un día falla.

**R-392 · Un WhatsApp se leía hasta 21 veces en cada aparato (2026-12-31, cerrado, `20261231850000`, app 1.33.2).** Cada aviso de la
mensajería decía «cambió este chat» sin decir qué, y cada aparato con el ERP abierto preguntaba tres cosas en dos viajes, de dos a cuatro
veces por mensaje: el mensaje, la hora del chat, el envío que volvía a escribir la misma fila y quien lo leía avisaban por separado. Los
vistos leían el chat aunque el aviso traía el estado; el computador leía cada mensaje que salía del taller para no avisarlo; la franja del
trabajo se leía con un «gracias»; y una factura abierta buscaba sus chats con cada mensaje de cualquiera. → El aviso dice si sólo se leyó y
hasta dónde, trae el número del mensaje y no sale por la hora; las tres preguntas son una (`inbox_changes_v1`); los vistos se pintan con la
señal; la franja oye al trabajo. De 17 a 3 lecturas al entrar y de 21 a 4 al salir, con el chat abierto: «antes» está medido en producción y
«ahora», contado en una prueba (`one_whatsapp_reads_test.dart`); falta medirlo con la versión en uso. **Lección:** un aviso que no dice qué
cambió obliga a todos a preguntar todo. Y lo que se pinta sin leer necesita cómo notar el aviso que faltó: aquí, el número del mensaje.

**R-393 · Con el taller cerrado, la respuesta a quien acaba de escribir le llegaba al abrir (2026-12-31, cerrado, `20261231860000` y
`20261231870000`, app 1.33.2).** Un mecánico contestó a las 19:11 desde su casa y la respuesta, de las 19:18, iba a avisarle el sábado a las
10:30. El dueño leyó «Le suena el sábado» y entendió que el aviso llegaba sin sonido: no llegaba nada. → Quien escribió en un chat del equipo
hace menos de una hora está ahí, y le suena. Si no, quien lleva la contabilidad tiene «Avisar ahora» bajo el mensaje. El texto dice «Aviso el
sábado a las 10:30». Los dos mensajes de ese día salieron a las 19:25, apenas entró la regla. De paso, en un celular la cabecera de un chat
del equipo decía «Interno» cuando se había citado un trabajo: ahora dice si está y si le suena. **Lección:** una regla de horario se piensa
también desde quien está conversando, y un texto que dice «suena» tiene que decir qué pasa con el aviso entero.

**R-394 · Con el taller cerrado, que un mensaje del equipo llegue al tiro sin sonido (2026-12-31, abierto).** Es lo que el dueño entendió
que pasaba. → En el navegador, `silent: true` en `showNotification` (Safari 16.6 en adelante, según MDN); en Android, `setSilent`. Suena al
abrir si no lo ha visto. Antes hay que verlo en un iPhone de verdad con el ERP en la pantalla de inicio, en horario: el sábado 2 de enero,
con un aviso de prueba que pregunte si sonó.

**R-395 · «Hoy» se relee entera con cada mensaje que entra o sale (2026-12-31, abierto).** Es a propósito (`AgentTodayChanges`: contestar
saca una fila), y son 1,19 s de base cada vez, 2.809 lecturas en lo que lleva la cuenta: la consulta que más tiempo ocupa de las que se
miraron. → Que un mensaje pregunte sólo por la fila de ese chat, como ya hacen las marcas (`agent_today_marks`).

**R-396 · Lo que Claude contestaba no cerraba la tarea de contestar que él mismo había dejado (2026-12-31, cerrado, `20261231880000`).** Un
cliente preguntó si estaba abierto; Claude dejó propuesta «Responder…» y, a los 46 minutos sin que nadie escribiera, contestó él. La
propuesta sólo se cerraba con lo que escribe una persona: la fila siguió en «Hoy» hasta el cierre y subió del octavo al tercer lugar por una
espera que ya no existía. → `chat_review_other_task_done_internal` cuenta también una respuesta de Claude que salió, que leyó lo mismo o más
y que no dejó nada para el equipo. Siguen abiertas las que prometen que responde alguien, las que rebotaron, un reclamo y lo que no se cierra
contestando. **Lección:** cuando algo automático empieza a hacer lo que hacía una persona, se busca quién más preguntaba «¿ya lo hizo una
persona?».

**R-397 · Un día en que se cierra antes no se puede anotar, y Claude le dice al cliente la hora de siempre (2026-12-31, abierto).** El 31 de
diciembre el taller atendió hasta las 16 y Claude les dijo «hasta las 19:00» a dos clientes; el encargado ya le había escrito a otro la hora
buena. El 24 también se cerró cerca de las 15:45, según la marca de salida. `workshop_calendar_days` sólo sabe «cerrado» o el horario de la
semana, y de ahí leen las respuestas, los avisos, los plazos y Google. → (1) Una hora de cierre por día en ese calendario, que respete
`workshop_open_periods_internal`: así la heredan todos, incluidos los horarios especiales de Google. (2) Que no dependa de que alguien se
acuerde: el 24 y el 31 de diciembre se preguntan unos días antes, con un toque, y si una persona del taller le escribe a un cliente otra hora
de cierre para hoy, «Hoy» propone anotarla y muestra ese mensaje. Mientras no se confirme, Claude no asegura la hora: una frase suelta puede
ser de otra cosa y no cambia el horario sola.

**R-398 · Una promesa de Claude quedaba en «Con calma» (2026-12-31, cerrado, `20261231890000`).** De noche le dijo a un cliente que a las
10:30 le respondían cuánto le faltaba por pagar; nadie le contestó en todo el día. `agent_today_chats_internal` lo tenía como prometido, pero
su trabajo ya ocupaba una fila por otra cosa (un precio por corregir) y la pregunta salió aparte: ahí un `ask` sólo iba a «Primero» si era un
reclamo. → Si se cierra contestando y ese chat espera algo prometido, va en «Primero», y pesa como una pregunta (`waits` y `promised`, desde
que la hizo). En la lista de ese día se movió esa fila y ninguna de las otras quince: de 18 a 65 puntos. **Lección:** lo que se le promete a
alguien se busca por la promesa, no por la fila en que cayó.

**R-386 · Lo que Claude hace solo llegaba tarde y no se veía (2026-12-31, cerrado, `20261231810000` a `20261231830000`, app 1.33.0).** El
dueño preguntó dónde se veía y no se veía en ninguna parte: en tres días prendido había hecho una cosa, un plazo. Leía un chat trece
minutos después del último mensaje, y el taller mueve el trabajo quince después del sí y tres después de avisar «ya está lista»: cuando
llegaba, ya estaba hecho. → Lo que mueve la tabla se lee al minuto; el resto espera igual, porque leerlo antes no cambia nada y se
paga. Una bici lista que se paga en el local pasa sola a «Entregado» a los veinte minutos (de 106 pagos en 200 días, 12 quedaron en
«Terminado» hasta el otro día o más). La tabla lleva `IA` o el rayo pegado al tiempo del estado y al plazo, sólo en lo que nadie del
taller movió. Al buscar dónde más faltaba, los chats: los avisos y lo que contesta Claude salían con el nombre de la cuenta con que se
mandan, y 142 de los 411 mensajes del taller en dos semanas llevaban el nombre de alguien que no los escribió. **Lección:** algo
automático se mide por cuántas veces alcanzó a actuar, no por si está prendido.

**R-385 · «Claude alcanza hasta el…» contaba nuestras pruebas (2026-12-31, cerrado, `20261231800000`).** El promedio era de 14 días de
todo el ERP menos los exámenes de modelos: una tanda de casos contestados otra vez o la lectura de todas las fichas dejaban dos semanas
una fecha falsa. Decía US$5,49 al día y que se acababa el 11 de enero; el taller gasta US$2,2 y alcanza hasta que se renueva. → Sale de
una semana de lo del taller (`ai_claude_calls`, sin `ours`). También estaba mal lo anotado del plan: trae US$100 al mes y llega el 24, no
US$200 el 25. Ese dato no se puede leer solo: se mira en la facturación de la Consola y se corrige en Asistente › «Crédito de Claude».

**R-384 · La vigencia de un presupuesto corre desde que se crea y no desde que se envía (2026-12-31, abierto, leve).** Por eso 4 de los
9 abiertos estaban vencidos sin haber salido nunca. → Que parta al enviarlo; hoy «Sigue» y «Ajustar» la borran al volver a presentarlo.
También chicas: «No hace falta» se guarda por pieza y motivo, no por lado, así que con las dos ruedas gastadas se descartan juntas; y una
línea de $0 que sale no queda anotada, porque no hay monto que ofrecer.

**R-382 · La búsqueda de productos ofrece lo archivado (2026-12-31, abierto, leve).** 57 fichas que no están unidas a otra. El formulario
del trabajo, la venta rápida, el punto de venta y la factura las muestran para agregar; la página nueva del trabajo, no. En 120 días
nadie agregó una a un trabajo. → Que `searchProducts` lo diga por quien vende, porque Movimientos sí necesita encontrarlas.

**R-250 · La mitad de las bicis entra sin precio y el botón que debería ponérselo no lo pone (2026-12-29, las dos mitades andando desde el 31 de diciembre con la 1.31.0; medir el 14 de enero).**
De 79 bicis recibidas entre el 21 de noviembre y el 27 de diciembre, 41 quedaron sin ninguna línea al recibirlas y 22 pasaron más
de un día así. «Sigue», en la tabla, se usa (30 veces en dos semanas), pero «Diagnóstico» sólo cambia el estado y «Armar
presupuesto» abre las líneas en blanco: a la revisión, que propone los servicios con su precio, se llegaba sólo desde «Hoy» y al
recibir, y en su primera semana se hizo una. → Esos dos botones abren la revisión si a la bici le falta; sin una pendiente, o si no
se pudo leer, lo de siempre. Sólo la app: `job_next_step_runner.dart` y sus pruebas, en `main` desde el 31 de diciembre.
**La otra mitad, los pedidos puntuales.** De las 28 que pedían algo concreto («cambio de cámara trasera»), 13 entraron sin
precio, y a ésas la revisión no les sirve: no hay nada que mirar. «Lo que pidió» ya muestra el servicio con su precio mientras se
escribe (desde el 23 de diciembre) y acierta casi siempre, pero hay que agregarlo línea por línea y nada dice que la bici entra en
$0: con el bloque puesto entran con precio 4 de 7; antes, 11 de 21. → Con algo pedido sin agregar, el botón pasa a «Recibir sin
precio» y al lado queda «Recibir · ≈ $12.000», que lo agrega y recibe en un toque (`JobIntakeSubmit`). Se enciende con
`company_settings.intake_asked_price` (encendido el 31 de diciembre), y no estorba al diagnóstico rápido, que se abre después de recibir. Un cuadro después de recibir no sirve: el mesón ya
terminó. De 45 pedidos puntuales con precio completo desde septiembre, 27 quedaban a menos de $2.000 o 15 % de lo cobrado; en casi
todos los demás se agregó algo por el camino.
- 2026-12-31 · **Lo que el cliente dejaba para después se perdía si la línea llevaba menos de una hora.** Una línea que sale de un
  trabajo antes de una hora se toma por una corrección, y «Ajustar presupuesto» usaba ese mismo camino: el mensaje al cliente decía que
  quedaba anotado y no quedaba. Además, de 26 cosas que `job_quote_kinds_v1` daba por no agregadas en 60 días, 10 ya las había descartado
  alguien o habían salido de ese presupuesto. → Lo que se deja a propósito lleva su marca y cuenta desde el primer minuto; lo descartado
  no vuelve (`20261231750000`). **Lección:** «salió del trabajo» no dice por qué salió: quien lo saca lo escribe en el momento.
- 2026-12-31 · **Un presupuesto que pasó su fecha no se podía ajustar.** → Guardar no mira la fecha; volver a presentarlo lo reabre,
  como ya hacía «Sigue». El que alguien marcó vencido o rechazado se sigue protegiendo.
- 2026-12-31 · **«Ya no corre» daba un error en lo que pidió el diagnóstico de otra visita**, en el formulario y en la ficha de la bici:
  eso nunca fue una línea, y se mandaba un id vacío. → Lo reparte `BikePendingWorkService.dismiss`.
- 2026-12-29 · **R-273, abierta: la caja llega y la compra se ingresa días después.** De los pedidos de los últimos 60 días con entrega avisada por el
  courier, entre la entrega y el ingreso pasaron de 2 a 7 días, y en uno 25. Mientras tanto el ERP no tiene ese stock y se puede volver a pedir.
- 2026-12-29 · **R-265: el turno terminaba y nadie dejaba dicho nada** (`20261231080000` a `20261231082000`, apagado con `today_handoff_mode`). En 60 días hubo
  71 salidas; en 65 había quien siguiera, y quedaban de 6 a 12 cosas de hoy. El que seguía hacía una de cada tres sin que nadie le dijera. El turno anotado no
  servía: nadie lo mantiene; las marcas del reloj control, sí. → «Pasar pendientes» en «Hoy», al marcar la salida y de a una; quien recibe ve «Para ti» primero, con un
  solo aviso. Se reparte la fila viva, no una copia: se cierra sola cuando avanza. Contrato: `repartir-y-traspaso.md`. **Cerrarlo dos semanas después de
  encenderlo**: meta, 70 % de las salidas con relevo repartidas y 80 % en menos de dos minutos (`agent_today_handoffs.opened_at`). Con menos de la mitad de las salidas, o con un solo trabajo perdido por esto, se apaga y se rehace.
- 2026-12-29 · **R-292: una compra con su recepción anotada se podía devolver a borrador** (`20261231203000`). Se borraba su asiento y las unidades seguían en el
  stock. Al arreglarlo salieron dos fallas que lo sostenían. **Una recepción no se podía anular si ya se había vendido una parte**, y un repuesto se vende el día que
  llega: de 25, sólo una se podía. Y **anular una compra más cara que el resto dejaba la bodega distinta de su cuenta**, porque su salida se anotaba al promedio, sin
  que el cierre de la noche lo resolviera. → Anular saca todo lo que entró y lo vendido queda debiendo, a la vista; una recepción anulada no mueve el costo; y la
  compra vuelve atrás al final, con su mercadería en la misma operación. Vale también con una nota de crédito vigente. Se apaga con
  `company_settings.purchase_step_back_guard`. Ensayado con las 25 compras de verdad: 24 vuelven y se reciben de nuevo dejando todo igual.

**R-400 · El próximo abono de la máquina de tarjetas sólo se ve en la app de Transbank (2027-01-01, abierto).** El dueño la abre cada
  día y pidió verlo en el ERP, en una línea. Calcularlo con las ventas del ERP no sirve: aun con la regla correcta (el día cierra a las
  14:00; débito y prepago, 1 día hábil; crédito, 2) sólo 1 de cada 4 abonos queda cerca, porque hay ventas que faltan o están con otro
  monto, hora o tarjeta. → Leerlo de Transbank. Ninguna de sus API entrega abonos ([referencia](https://www.transbankdevelopers.cl/referencia):
  son para cobrar); su portal de clientes sí tiene ventas y abonos de 12 meses. Orden: (1) leer el portal con el dueño adentro y comparar
  venta por venta; (2) la línea en Notificaciones › «Hoy», sólo para quien lleva la contabilidad; (3) la lectura diaria del servidor, con
  una clave que escribe el dueño y nadie puede leer, un solo intento por lectura y sin seguir si el portal pide verificación; (4) avisar el
  mismo día la venta con tarjeta que falta anotar.

**R-408 · Dos trabajos que esperan la misma opción de AliExpress compran dos paquetes (2027-01-01, abierto, chico).** Cada línea del
  pedido redondea a paquetes enteros por su cuenta: dos trabajos que necesitan un par de las mismas pastillas, que vienen de a cuatro,
  llevan dos paquetes y suman dos veces el envío. Se ve en la tabla («llegan 4») y el total es el de la página salvo ese envío repetido. Lo
  encontró GPT revisando el cambio. En sesenta días hubo 53 repuestos de ahí esperados por 31 trabajos, y el 2027-01-01 ninguno. → Juntar por
  opción antes de redondear, igual en la base (`stock_orders_internal`) y en la app (`StockOrder`).

**R-409 · Una versión pasa el control de noche y cae en la madrugada (2027-01-02, abierto, chico).** Tres
pantallas de la guía «Comprar y recibir» se saltan desde las 21:00 de Chile
(`tooLateForToday`, `test/support/guide_chats.dart`), porque a esa hora no queda un «más rato,
hoy» que mostrar. El control de la 1.34.0 corrió a las 23:40 y a las 23:49 y las saltó; el del
commit de publicación, a las 00:06, las corrió y encontró que «Su carro» ya no cabía en la
ficha del pedido. Costó media hora y una compilación de Android y otra de Mac. Arreglo: que la
hora de esas pantallas se le pase a la prueba en vez de leerla del reloj, y mientras tanto, de
noche, el control las cuenta como saltadas y lo dice.
Lo mismo al revés en `what_it_costs_today.sql`: cinco de sus casos fallaban entre las 00:00 y las
02:00 de Chile, porque «hace dos horas» era ayer. Corregido el 2027-01-02: usan un minuto.

**R-412 · Las fichas aceptan medidas que no existen y las dos piezas de una unión no siempre hablan igual (2027-01-01, abierto,
grande).** Dueño: «me preocupa que tengan los campos correspondientes, en cantidad e importancia para el compatibility engine…
muchas no pueden ser campos abiertos a llenarse. una cámara no puede ser 27.6», y «debería simular un poco lo que logra Bike
Matrix». Medido ese día: de 732 campos, 309 son lista cerrada, 63 sí o no y 360 abiertos; de los 403 que deciden qué pieza es, 176
abiertos, y la forma de la pastilla es texto libre. Del otro lado, 606 bicis con 12 diámetros de rueda exactos. Plan: un registro
de **uniones** (dónde se tocan dos piezas, con qué campo de cada lado, en qué medida, qué pasa si falta y qué lo resuelve) del que
salen los campos de cada ficha, lo que compara el motor, con qué se agrupa una compra y qué se le pregunta a un cliente. Hecho: la
ficha de la bici se llena sola (`20270102150000`), con 256 modelos de fábrica cargados: 1.147 → 4.282 datos, y de 12 a 498 bicis con
el diámetro exacto de su rueda. Todas las fichas de productos revisadas con GPT: 855 datos nuevos o corregidos y 68 archivados. Listas
cerradas en todas las fichas (`20270102180000` y `190000`): de 397 campos que deciden, los abiertos bajaron de 176 a 5 (códigos y
contenidos de un juego), y las dos piezas de una unión comparten su lista. El motor compara por 84 uniones de 33 tipos de pieza
(`20270102200000` a `270000`); la ficha de la bici dice qué repuestos le sirven («Repuestos») y el asistente lo contesta con `what_fits`,
también de una bici que no está registrada. En las 72 bicis más recientes, 865 de 2.682 piezas tenían algo que les sirviera; con las
medidas que se leen en los componentes de fábrica y lo normal en cada tipo de bici (`20270102280000`), 1.294. Las fichas de las bicis
pasaron de 4.282 a 5.791 datos. El examen encontró que una maza sin lado se comparaba con las dos ruedas (`285000`, corregido). Falta: encender familias de a una en el
diagnóstico (Master Schema §6.6), y usarlo al elegir un repuesto en el trabajo, en los chats y en la tienda.

**R-411 · El comprador de AliExpress no cuenta para el despacho gratis lo elegido a mano (2027-01-02, abierto, chico).** Lo que
  puso una persona y lo de los trabajos entra en su cuenta como un solo monto (`fijo`, `purchase_brief_internal`): sirve para el cupón y
  no para el mínimo de despacho de Choice ni de una tienda. Si lo demás no llega solo al mínimo, supone un despacho que no se paga. En la
  compra del 2027-01-02 no cambiaba nada. → Un monto por Choice y uno por tienda.

**R-414 · Abrir el carro vuelve a calcular cinco veces lo aprendido de las compras (2027-01-02, abierto, mediano).**
`stock_needs_v1` demoraba 2,35 s. Un segundo era `aliexpress_found_cost_internal`: una función SQL con su propio `search_path` no se
integra en la consulta, y corría dos veces por cada uno de los mil productos para servirles a 47. Ahora es `strict` y sin
publicación ni se llama (`20270102290000`): 1,65 s, con el mismo resultado. De lo que queda, 0,9 s son cuatro lecturas de
`aliexpress_offers_internal` (232 ms cada una, aunque se pida por un solo producto): recepciones 66, orden de las opciones 27, marcas
vendidas 18. La llaman la posición, la lista, las dos filas del carro y los repuestos de los trabajos. → Una sola por lectura.
  Cómo verlo: en un ensayo con reversa, `set local track_functions = 'all'` y después
  `pg_stat_xact_user_functions` (llamadas, total y propio de cada función).

### Cerrado

- 2027-01-02 · **R-413: lo último que se terminaba no salía en Tareas, y un aviso culpaba a «Alguien».** «Completadas»
  ordenaba por plazo, como las abiertas, y cortaba en veinte: de 98 cerradas mostraba las veinte más antiguas (hasta junio) y
  ninguna de las 26 de diciembre, con las canceladas como hechas. Las dos bandejas tenían su copia de la regla, y la de Trabajos
  no supo de lo que se deja por un turno. → Una regla (`task_tray.dart`). Y 15 de 16 avisos «Alguien completó…» eran de una regla
  o de Claude: ahora lo dicen (`20270102170000`), también los que ya estaban en la campana.
- 2027-01-02 · **R-410: el ERP volvía a comprar la misma publicación y descartaba por la marca lo que también calza**
  (`20270102100000` a `20270102140000`). Buscaba «lo mismo» en otra tienda; de lo que calzaba, 44 publicaciones se botaban por ser de otra
  marca, y cada cosa se decidía sola aunque el cupón dependa de todas. → Cada cosa tiene su ficha de compra, compite todo lo que
  calza, el carro se decide entero y Claude lo revisa; lo que pasó con cada compra corrige la siguiente. Contrato:
  `aliexpress-buyer-contract.md`. Dos revisiones de GPT antes de prenderlo encontraron 24 fallas de verdad, y dibujar el carro con los
  datos reales, tres más que ninguna prueba mostraba: a seis de nueve cosas no les llegaba la decisión.
- 2027-01-01 · **R-407: el total de una compra de AliExpress contaba cosas que no iban en ella** (`20270101260000`). Lo que no tiene
  publicación conocida sumaba el costo de su ficha, y lo agotado donde siempre, el precio de antes aunque se fuera a comprar en otra
  tienda. Con un botón que abre la confirmación ya hecha, las dos cifras se ven juntas. → Lo que no tiene dónde comprarse va aparte, fuera
  del total y con su motivo; lo demás suma lo de la publicación donde se compra. Ensayado con los siete pedidos del día: cambió sólo ése.
  Revisado por GPT antes de salir: faltaba mirar cuántos paquetes le quedan a cada publicación (`20270101270000`), y se podía abrir dos
  veces la misma compra mientras el ERP todavía la leía.
- 2027-01-01 · **R-406: lo que se compraba en AliExpress volvía a medias** (`20270101250000`). Al registrar la compra, lo del carro seguía
  ahí y una opción nueva entraba sin decir qué producto era. → El botón anota qué producto es cada opción antes de abrir la página, y al
  registrarse la compra lo comprado sale del carro.
- 2027-01-01 · **R-405: qué pedir se decidía con un costo que no era el que se paga** (`20270101240000`). Lo que nunca se compró en
  AliExpress usaba el costo viejo de la ficha aunque al lado se mostrara el precio de hoy de la misma pieza; así proponía una maza
  delantera y un juego de dirección que dejaban cerca de 10 %. → Decide el precio de hoy, de a paquetes enteros, y el cupón se resta del
  total como lo cobra la página, no repartido en un promedio. El pedido de ese día pasó de 14 a 9 cosas.
- 2027-01-01 · **R-404: el ERP mostraba los precios de AliExpress 17 % más bajos de lo que se paga** (`20270101230000`). Suponía que las
  tiendas repiten en cada campaña lo que bajaron en septiembre y noviembre. Se vio armando el carro real: catorce renglones salieron al
  precio de la vía oficial, y 50 variantes no bajaron al abrir la campaña. Ahora cuenta sólo el cupón. Con el precio bien, la propuesta
  deja fuera lo caro que todavía queda en el taller.
- 2027-01-01 · **R-403: un pedido de AliExpress por la vía oficial no usa cupones, probado** (`20270101220000`). El contrato lo
  descartaba por lo que decían otros; faltaba la prueba. Con permiso del dueño se crearon cuatro pedidos sin pagar con un código
  vigente, en dólares y en pesos: se crean con descuento cero y vencen a las 24 horas. La función de cupones de AliExpress contesta que es sólo
  para aplicaciones autorizadas. De paso quedó resuelto lo que exige Chile (el RUT de quien recibe, que escribe una persona y vive en
  Vault) y visto que el aviso de pedido creado llega en segundos. Detalle en `aliexpress-connection-contract.md` «Dejar el pedido hecho».
- 2027-01-01 · **R-402: lo que Claude contesta solo no decía que era automático.** La instrucción le prohibía
  decirlo, de noche y de día, y el criterio del SERNAC pide informarlo. Ahora termina con «Respuesta
  automática», puesta por la función y no por el modelo; si preguntan si contesta una persona, no lo niega.
  Probado repitiendo una pregunta vieja sin mandarla. Por qué al final y con qué fuentes:
  `docs/architecture/claude-en-los-chats.md`, «Dice que es automática».
- 2027-01-01 · **R-401: los cobros de WhatsApp se anotaban como publicidad** (`20270101210000`). Meta los cobra con la tarjeta del
  banco y la cartola dice sólo «FACEBK»; la tabla de comercios lo tomaba por avisos en Facebook. El recibo que llega por correo dice que
  es WhatsApp, cuántos dólares y de qué días, pero nadie lo juntaba con el cargo: cinco recibos seguían pendientes en el correo. → El
  recibo se lee al llegar y, cuando la cartola trae el cargo, el gasto nace solo, en su cuenta y diciendo qué días paga. Los cuatro ya
  anotados quedaron corregidos con el camino de siempre (cambia la línea y el asiento se rehace).
- 2027-01-01 · **R-399: el repuesto seguía en garantía en el papel del cliente y el ERP decía «vencida»** (`20270101030517`). El
  comprobante promete dos plazos, uno por el trabajo y otro más largo por los repuestos que puso el taller, y
  `mechanic_job_service_warranty_view` sólo conocía el primero. De ahí leen la tabla, el calendario, el reclamo de garantía y lo que lee Claude
  al repasar un chat: 65 entregas estaban en ese caso. → La vista trae `parts_warranty_open_until`, del mismo comprobante y sólo si el
  trabajo puso un repuesto; la tabla y el calendario dicen lo mismo con una sola función (`serviceWarrantyRowText`). Aceptar un reclamo
  con el plazo del trabajo vencido sigue pidiendo un motivo: la base no sabe si lo que falló fue el repuesto.
- 2026-12-31 · **R-381: «Las dos» ruedas se guardaba en una sola si la indicación la nombraba.** Al guardar, una línea que todavía no
  dice de qué sistema es saca su lado de las palabras del nombre y de la nota (`_systemNamedBy`), y eso pisaba lo que alguien había
  elegido: 1 de las 21 líneas con «Las dos» quedó atrás, y a 26 de las reales les habría pasado al elegirlo. Nombrar el cassette en la
  nota le quitaba el lado a un cambio de piola. → Lo elegido manda. Un repuesto de transmisión sigue sin lado: lo dice su ficha.
  Pruebas en `job_form_lines_test.dart`. De paso, un control de opciones sin valor (`VbSegmented`) ya no muestra elegida la primera, y
  «Garantía» se lee entera al recibir en un celular.
- 2026-12-31 · **R-374: lo que un proveedor dejó de traer se le seguía pidiendo** (`20261231630000`). Quitarle una marca a un proveedor la
  sacaba de su ficha y del buscador, pero la lista de compras miraba sólo a quién se le compró la última vez. Un distribuidor avisó en
  noviembre que desde el 1 de enero deja una marca: 43 productos de la lista habrían ido en su pedido. → `supplier_left_brands_internal`
  dice qué dejó cada uno y desde cuándo, y la leen la lista, el pedido, el repuesto que espera un trabajo, la lectura de las tiendas y el
  asistente. Nada se esconde: queda como lo que «hoy no tiene», y una persona lo puede sumar igual. La fecha puede ser futura.
- 2026-12-31 · **R-373: «Unir» y «Convertir en juego» se caían si la ficha archivada tenía guardado su paquete de AliExpress**
  (`20261231620000`). Las dos querían pasar esa confirmación a la ficha que queda, y la base no deja editarla; eran 34 fichas activas. →
  Queda como se confirmó y quien la lee sigue a la ficha que quedó, como ya hacía la compra que entra sola.
- 2026-12-31 · **R-372: al pagar en la tienda no se podía entrar con Google, y dentro de Instagram el botón del ingreso llevaba a un
  error.** El pago pedía los datos a mano aunque la persona tuviera cuenta. Y el ingreso ofrecía Google en cualquier navegador: el de
  Instagram, Facebook, TikTok y WhatsApp lo rechaza desde 2021. → «Continuar con Google» sobre los campos del pago, con el carro y lo
  escrito intactos; no sale con sesión abierta ni dentro de otra app. El pago, el ingreso y el código del local entran por el mismo camino
  (`vinabikeSession.google`). De paso cayeron tres fallas de antes: Safari se saltaba el pago al volver atrás, borraba el punto de la opción
  elegida y el aviso tapaba el chat. **Lección:** reconocer un navegador de otra app por «iPhone sin Safari/» ya no sirve: desde 2026
  Instagram, Facebook y TikTok también dicen Safari; se miran por su nombre.
- 2026-12-31 · **R-371: lo que falta en el manual del taller llevaba dos semanas sin que nadie lo contestara** (`20261231600000`). La
  pregunta salía sólo con la entrada marcada, y en 4 de 8 jornadas la entrada se escribió recién al irse: estuvo entre 0 y 9 minutos a la
  vista. Al dueño, que no es quien sabe, le salía siempre. → Le llega a quien trabaja en el local, tenga o no puesta la entrada; la de abrir
  en la mañana y la de cerrar al cierre; y se contesta hablando (`spoken-text`), revisando el texto antes de guardarlo. Ni el audio ni lo
  dicho se guardan. De paso, el asistente leía sólo las ocho primeras líneas de cada regla y a tres les faltaba el final.
  **Medir el 14 de enero:** cuántas de las que faltan quedaron contestadas.
  Y las fotos (`20261231610000`): lo que tiene stock y no sale en la tienda por no tener foto esperaba desde octubre que las sacara el
  dueño, que no atiende el local. → «Fotos para la tienda» las pide de a tres a quien los tiene a mano, con su teléfono; el fondo blanco
  lo hace la app con una hoja debajo, sin servicio pagado, y la foto queda puesta al momento. «No está» lo manda a «Contar la bodega».
  Apagada en «Hoy» sin `store_photos_daily`. Contrato: `fotos-de-la-tienda.md`. **Medir el 14 de enero:** cuántas se sacaron y entre
  cuántas personas; si nadie las saca, cambia cómo se pide.
- 2026-12-31 · **R-370: una compra ingresada contando paquetes no se podía corregir** (`20261231590000`). Si «4 pares» quedó como una unidad,
  el stock nace corto y cada una cuesta el paquete entero; con la compra pagada y recibida, el origen de la línea no se deja editar. → Una
  resolución nueva reemplaza a la anterior con su motivo, y la compra la sigue: más unidades por los mismos pesos, con la fecha en que
  llegó la caja. Lo ya vendido a costo de paquete vuelve a la bodega en el cierre de la noche. Corregida la que quedaba, con el libro igual.
- 2026-12-31 · **R-369: un estado equivocado se podía deshacer diez segundos, y la base lo aceptaba diez minutos** (`20261231570000`). El
  aviso de abajo era el único camino: de cuatro bicis marcadas «Entregado» por error, dos se notaron después, y ahí ya no quedaba botón. →
  El plan que lee el menú de estado trae qué se puede deshacer y qué devuelve (`mechanic_job_next_steps_v1`, campo `undo`), y sale arriba del
  menú en la tabla, el celular, el calendario, el trabajo y el chat, en cualquier equipo. Ensayado con los 24 trabajos abiertos: de 68
  movimientos se ofrecen 67, y los 67 vuelven idénticos; con un pago de por medio deja de ofrecerse. **Lección:** la primera versión sumaba
  25 ms a cada carga de la tabla, porque preguntaba trabajo por trabajo; ahora pregunta una vez, y sólo si algo se movió recién (48 → 36 ms).
- 2026-12-31 · **R-368: lo que le faltaba a un trabajo ya facturado dejaba de seguirse.** Con un abono la factura sale antes de
  terminar y descuenta el stock; `job_parts_lines_internal` sacaba esos trabajos de la lista y la falta ya anotada se borraba sola
  («Salió del trabajo»), un minuto después de anotarse. En cuatro meses, 19 trabajos se facturaron antes de terminar y a 8 les faltaba
  la pieza. → Un trabajo que sigue en el taller se mira igual, facturado o no, y lo que su factura ya sacó se le devuelve a la cuenta.
  Ensayado con todo el taller: aparece uno y no cambia nada más. **Falta:** cuando el taller le cuenta al cliente por chat que
  ya pidió la pieza, nadie lo anota en el trabajo; quien lee los chats podría dejarlo listo para confirmar.
- 2026-12-31 · **R-367: un trabajo pagado pedía aprobar un cambio de $0** (`20261231550000`). Lo pagado se compara con el trabajo línea por
  línea, por id. Una línea agregada desde la factura no lleva id ahí, y el trabajo le pone uno propio, así que nunca calzaba. → Se reconoce
  por su pieza y su nombre, una por una; más cara, otra pieza o en otra bici sigue pidiendo aprobación. **Lección:** un id sirve para
  comparar sólo si los dos lados lo escriben.
- 2026-12-31 · **R-366: un presupuesto con la fecha pasada ofrecía «Enviar», y la base lo rechazaba.** El recuadro de aprobación miraba sólo
  el estado guardado, y vencer por fecha no lo cambia. La prueba lo fijaba así desde el 7-dic, antes de que existiera ese rechazo. → Usa la
  misma cuenta que el resto de la app. Queda una diferencia: `business_result_internal` cuenta entre los que esperan aprobación uno vencido
  por fecha, e Inicio no; hoy dan lo mismo.
- 2026-12-31 · **R-365: en el celular cincuenta páginas gastaban una línea en «Viñabike ERP», y la lista de productos empezaba a media
  pantalla.** La barra ponía ese nombre cuando la página no daba el suyo, y como no cabe al lado de los cinco accesos bajaba a una línea
  propia; la página ya traía su título en el cuerpo. El encabezado nuevo de Productos se hizo sólo para el computador: en el celular
  seguían cinco franjas antes del primero. Y en Cobrar, «Transferencia» salía partida. → Sin nombre propio la barra no dice nada, los
  títulos largos se achican antes que cortarse, y Productos lleva título, cuenta, buscador, filtros y «⋯» en la barra: entran siete en vez
  de cuatro. **Lección:** las pantallas rehechas se habían probado con letra de prueba y a 400 de ancho; mirarlas con datos reales al ancho
  del celular del dueño mostró lo que faltaba, y `app_control.sh view 384x832` lo hace sin tocar su ventana.
- 2026-12-31 · **R-364: la contraseña correcta de una cuenta sin acceso dejaba la entrada girando, y con Google el celular volvía
  a «Entrar» sin decir nada.** La pantalla lo miraba una sola vez, al nacer, y en la dirección del navegador, que en la app no
  existe. Y no poder leer quién es se trataba como no tener acceso: en la web cerraba la sesión con un motivo falso. → La entrada
  mira la sesión, y «No se pudo comprobar la cuenta» es otra cosa, con «Reintentar» y sin sacar a nadie. **Lección:** una lectura
  que falla no es una respuesta vacía.
- 2026-12-31 · **R-363: 39 pruebas iban a fallar el 1 de enero, y con ellas todas las versiones.** Tenían una fecha de 2026
  escrita a mano, y la pantalla agrega el año cuando la fecha no es de éste: «27 oct» pasa a «27 oct 2026». Otras contaban
  «hace cinco minutos», que a las 00:03 es ayer: ya había pasado el 22 de diciembre y se corrigió una sola. → Las pantallas
  que dicen «hoy» o el año leen `shopNow()`, y la prueba lo fija con `pinShopNow()` (`test/support/pinned_clock.dart`).
  `clock-edges.yml` corre la suite entera con el reloj pasada la medianoche. **Lección:** se buscó por dos pruebas que
  frenaron la 1.30.0 una hora, y la fecha elegida (el primero de enero) mostró el resto.
- 2026-12-31 · **R-362: «Solicitud de pago» decía «enviada» y no llegaba.** El 30 de diciembre a un cliente que debía no le
  llegó: iba como tarjeta con botones, WhatsApp la rechaza si la persona no escribió en 24 horas, y el rechazo llega después.
  Aunque llegara, «Pagar» no cobraba nada. Dos envíos en toda su vida. → «Pedir el pago» deja escrito en el chat cuánto
  falta, de qué y a dónde transferir; la persona lo manda, y pasa por lo mismo que cualquier texto. Se fueron la tarjeta de
  «Confirmación de entrega» (una vez, en abril) y cuatro mensajes de 2025 que nadie llamaba, uno con un horario inventado.
- 2026-12-30 · **R-361: la base de pruebas del Mac quedaba prendida sin que nadie la usara.** El Mac tiene 16 GB y lo
  comparten cuatro apps en construcción. Esa noche había 14 GB de memoria pasada al disco y la carga llegó a 100: el dueño ya lo
  había reiniciado dos veces. Lo nuestro ahí era la máquina virtual de la base local, 3 a 6 GB desde la primera prueba hasta el
  próximo reinicio, y la app de debug con su compilador, otros 3. → Se apaga sola a los quince minutos sin uso y la prende la
  prueba que la necesita (`scripts/db/local_rest.sh`, con sus pruebas).
- 2026-12-30 · **R-360: «Olvidé mi contraseña» no dejaba poner otra en Android ni en el Mac, y un enlace vencido dejaba el ERP
  en «Cargando…», también en la web.** La app espera a saber si hay sesión y de quién es. Al volver por el enlace no se leía
  quién es; y si el enlace fallaba al abrir la app, el error llegaba en lugar del aviso de inicio y nadie terminaba la espera.
  → Recuperar también es entrar, un error también termina el arranque, y el enlace que no sirve lo dice. **Lección:** apagar lo
  que Flutter hacía solo con los enlaces (R-359) obliga a mirar todos los que abren la app, no sólo el que falló: esto salió de
  probar la vuelta de Google y la de la contraseña, y de ahí salió R-364.
- 2026-12-30 · **R-359: al volver a la app, el teléfono decía «Página no encontrada /open».** Le pasó al dueño dos veces en
  una tarde. Los avisos de la 1.29.0 abren la app con un enlace (`vinabike://app/open?route=…`). Lo sigue
  `DeepLinkHandler`, y desde la 3.27 también Flutter, que no conoce esa dirección. Con la app detrás, la página mala quedaba
  debajo del chat; y si Android cerraba la app, volver desde recientes la abría otra vez, porque `app_links` ignora ese
  reingreso y Flutter no. → `flutter_deeplinking_enabled` en `false` en el manifiesto, y en la app cada pestaña parte en lo
  suyo (`overridePlatformDefaultLocation`).
  - **Lección:** un paquete que abre enlaces pide apagar el de Flutter. Un aviso se prueba también volviendo desde recientes
    con la app cerrada por Android, no sólo tocándolo.
  - **De paso, «1 cambio sin guardar».** Lo más probable es que fuera la cuenta de las pantallas que se abren
    (`note_screen_opens_v1`): en el servidor es lo único de ese rato que falta, y no es un cambio de nadie. Lo que la app hace
    sola va en `_notChangeRpcs` o `_notChangeTables`, y lo que ya estaba anotado en un teléfono se borra al abrirla.
- 2026-12-30 · **R-357: con la app cerrada un chat vibraba y no sonaba, y apagar los avisos en Configuración no los apagaba.**
  El canal de Android nació sin sonido porque la app abierta pone el suyo, y lo apagado se guardaba en el teléfono y lo
  miraba sólo la app abierta. → Los canales son del teléfono (`NoticeChannels.kt`): el de los chats lleva en su nombre el
  sonido elegido, porque Android no deja cambiárselo a uno ya creado, y queda uno solo. Lo apagado lo sabe la base
  (`user_fcm_tokens.turned_off`, 20261231510000): no se manda, el mensaje del equipo espera, y quien escribe ve «no le
  suena». El sonido se elige ahora también desde el teléfono, en Configuración › Notificaciones.
  - **Lección:** por el canal de los chats pasaban también los pedidos, las nóminas y los pendientes, que dibuja Firebase.
    Borrarlo los mandaba al canal propio de Firebase, que no asoma. Si el que pide el servidor no existe, Firebase usa el del
    manifiesto: ahí quedó «Otros avisos».
  - **Lección:** Android 15 en adelante calla los avisos seguidos. Una prueba que manda dos en tres segundos dice que el
    segundo no suena.
- 2026-12-30 · **R-130: 36 tablas del negocio aceptaban una fila sin taller.** Una fila así queda escondida para todos por
  RLS, sin error ni aviso: pasó en abril con una categoría de gastos (R-35). Doce días en sombra en 27 tablas, con el
  taller trabajando, y no entró ninguna. → `NOT NULL` en ésas y en nueve que están vacías (20261231520000, 0,6 s con el
  taller cerrado), y la sombra se fue entera. Quedan 16 que lo aceptan a propósito: fichas técnicas, perfiles de servicio,
  marcas y lo de máquina. La lista está en `a_business_row_says_its_shop.sql`: una tabla nueva que no exija su taller la
  hace fallar.
  - **Lección:** el plan decía que a una línea de asiento el taller se lo ponía su `BEFORE`. La prueba lo desmintió, y las
    dos funciones que las escribían así resultaron de 2025 y sin nadie que las llamara; se fueron en la misma migración.
    Antes de exigir una columna se busca quién escribe sin nombrarla, y no se le cree a la nota.
  - **Lección:** la guardia de la recuperación de trabajos rechaza todo disparador de `INSERT` que no conoce, en las tablas
    que repone. Uno nuevo ahí lleva el enganche de R-31, o un respaldo no devuelve un trabajo borrado.
  - **Lección:** `INSERT … ON CONFLICT DO NOTHING` revisa `NOT NULL` antes del choque: el que antes no hacía nada, ahora falla.
- 2026-12-30 · **R-356: en un iPhone los avisos de un chat se apilaban y no se iban al leerlo.** El dueño: «¿las
  notificaciones deberían aparecerle de la misma forma a Braulio?». Usa la página, no la app: con tres mensajes veía tres
  avisos, porque el iPhone no reemplaza el que tiene la misma etiqueta, y abrir el chat no los sacaba. → La página saca el
  anterior al llegar uno nuevo, los de un chat al leerlo y todos al cerrar la sesión. El detalle, en
  `docs/NOTIFICATION_IMPLEMENTATION.md` 1.10. **Falta verlo en su teléfono:** escribirle dos veces y contar cuántos quedan.
- 2026-12-30 · **R-354: el aviso de un chat mostraba sólo el último mensaje.** El dueño: «que siempre la notificación
  muestre el último mensaje, pero si uno aprieta el drop down que muestre toda la historia de los mensajes nuevos hacia
  atrás». Cada aviso traía un mensaje y pisaba al anterior. → En Android queda uno por conversación, con todo lo que esa
  persona no ha leído, su cara y cuántos son; se va al leer el chat en cualquier aparato. Lo arma la base con la misma marca
  de la bandeja (`chat_notice_v1`, 20261231430000), viaja completo en cada aviso y lo dibuja el teléfono (`ChatNotice.kt`),
  con la app abierta, detrás o cerrada: no junta mensajes, así que uno que no llegó no deja un hueco. En un navegador va lo
  mismo en palabras. De paso:
  - Un audio decía «📄 Audio recibido», también en WhatsApp (29 en dos meses): un mensaje suena antes de que se baje su
    archivo, y a esa hora sólo se sabe `message_type`. Ahora «🎤 Audio», «📷 Foto», «🎥 Video», «💟 Sticker». El servidor y la
    app se prueban con los mismos casos (`test/fixtures/said_in_a_notice.json`).
  - Un chat del equipo leído en el computador se quedaba avisado en el teléfono: la señal existía sólo para clientes y
    proveedores.
  - **Lección:** desde Android 15, terminado el receptor de un aviso se corta la red de una app que no está a la vista. Lo que
    baje un aviso (un logo) hay que bajarlo con el receptor en pie (`goAsync`). No da error que se vea: simplemente no llega.
  - **Se contesta desde el aviso** (segunda parte, el mismo día). Trae «Responder» y «Marcar como leído», sin abrir la app y sin la
    sesión de la persona: cada aviso lleva una clave suya, la base guarda sólo la huella y vence a los cinco días
    (20261231480000, función `chat-notice-answer`). Sale por el camino de siempre y a su nombre; tocarlo dos veces es un
    solo mensaje; pasadas las 24 horas de WhatsApp no se manda y se dice. Lo que no salió se queda escrito en el aviso con
    «Reintentar», o en la caja del chat al abrirlo.
  - **Lección:** en el aviso de un chat Android no muestra más textos que los mensajes. El motivo («Sin conexión») va como el
    nombre de quien escribe. Y los botones de dos avisos con el mismo número interno comparten sus datos, así que una
    respuesta iría al otro chat: cada uno lleva el chat en su dirección.
  - **Lección, en el teléfono del dueño:** el título decía «Usuario», la ficha de cliente de la cuenta del taller. Alguien del
    equipo se nombra por su ficha de trabajo o por el nombre que la cuenta se puso (`team_member_name_internal`,
    20261231500000).
- 2026-12-30 · **R-53: la huella de las páginas de la tienda se planificaba en cada llamada.** Era SQL con `SET`, y Postgres
  17 la planifica de nuevo cada vez: 55.156 llamadas a 3,75 ms. → plpgsql con el plan genérico, como R-40 (20261231490000,
  en la base): de 1,5 a 0,87 ms, con la misma fórmula. La migración compara la huella de cada taller antes y después, así
  que ninguna página guardada se rehízo.
- 2026-12-30 · **R-355: «Hoy» daba por contestado un mensaje que Claude sólo había leído** (`20261231460000`). La lectura de un chat busca acuerdos
  que falte anotar; si no proponía nada, la fila salía como hecha aunque nadie hubiera respondido. Ese día una persona esperó 87 minutos, 65 fuera de
  la lista. En un mes, con el taller abierto y sin propuesta, la regla nueva habría dejado a la vista seis preguntas, todas de verdad. → Una
  pregunta espera hasta que alguien contesta, cierra el chat o entrega la bici; lo que no pregunta se sigue cerrando con la lectura. Prueba:
  `supabase/tests/reading_a_chat_does_not_answer_it.sql`. Trampa del camino: una prueba «sin el arreglo» no prueba nada si la herramienta ya
  aplica todo lo que hay en `supabase/migrations`; hay que apartar el archivo.
- 2026-12-30 · **R-352: el ERP no sabía qué tarea gastaba en Claude, y decía que quedaba más de lo que quedaba** (`20261231340000` y
  `20261231341000`). Diez funciones y el traductor de la app anotaban su costo sin decir de quién era, el buscador no lo anotaba, y lo que cuesta
  leer los chats de los proveedores no lo sumaba nadie. → Una sola forma de anotar (`_shared/claude_usage.ts`), que exige la tarea, y una sola suma
  (`private.ai_claude_calls`) para el medidor y para `just db-claude`: el gasto por tarea del mes, de hoy y de los seis días anteriores. Separa lo que
  gasta el taller de lo nuestro (exámenes, chats viejos contestados otra vez, la app de prueba). Tres pruebas fallan si una función llega a Claude sin
  decir dónde anota, si la app y el traductor no nombran las mismas tareas o si una tabla con costo queda fuera. **Lección:** un medidor que suma
  tablas a mano se queda corto con cada tabla nueva; la prueba tiene que buscar las tablas, no confiar en la lista.
- 2026-12-30 · **R-353: el aviso de una transferencia llegaba a Correo y nadie lo veía a tiempo.** El dueño corrigió el R-348, que la iba a anotar
  sola: «que llegue la notificación y que tenga un botón rápido para confirmarla o revisarla; si se confirma, ahí el asistente registra el pago». →
  El teléfono suena con quién, cuánto y de qué venta es; «Confirmar» la anota sin abrir la app y «Revisar» deja elegir la venta (`/sales/transferencias/:id`).
  En el computador sale en «Hoy». Nada se anota solo (`20261231420000`). **Dos trampas:** un aviso con botones sólo lo puede poner la app, así que el
  servidor le manda datos y nada más, y una app que no los conoce no mostraría nada: se distinguen por la versión que dicen al registrar el teléfono.
  Y leer la notificación de la app del banco no puede ir dentro del ERP: Google bloquea la instalación de una app bajada del navegador que pide ese
  permiso ([guía](https://developers.google.com/android/play-protect/warning-dev-guidance)); si hace falta, va en una app aparte.
  Con los 51 avisos reales, 12 habrían traído «Confirmar», 11 para la venta que después anotó la gente y ninguno para otra; 37 sólo «Revisar», 30 porque la
  venta todavía no existía. **Lo que salió al apurarlo:** con el mesón cobrando en el mismo segundo, el teléfono decía «hay que revisarla» de una venta recién
  pagada, porque miró antes de que el otro terminara; ahora mira otra vez y dice «Ya estaba anotado» (40 carreras, siempre un pago). Y la conciliación habría
  preguntado de nuevo por lo que alguien ya confirmó: de noche no lo dice ni la hora ni, si pagó un familiar, el nombre. Cada aviso lleva ahora su pago
  (`20261231450000`): de 41 confirmadas, ninguna se vuelve a preguntar; sin decirlo, dos.
- 2026-12-30 · **R-333, descartada: «Hoy» es la segunda lectura que más ocupa la base.** Se rehízo para calcular cada cosa una sola vez por lectura, sin
  guardar ninguna respuesta, y se ensayó en producción: contesta lo mismo, fila por fila, y baja de 853 a 605 ms para el dueño (29 %) y de 747 a 547 para
  un mecánico (27 %). Exprimiendo todo lo que quedaba, 32 y 30 %. La vara puesta antes de escribirla era un tercio: veinte funciones más difíciles de
  cambiar por un cuarto de segundo no se pagan. No se aplicó. Lo aprendido está en el contrato de la base, «Una lectura que hace veinte cosas». Si vuelve
  a molestar, lo que toca es leer menos veces, no más rápido.
- 2026-12-30 · **R-348: el ERP leía el aviso del banco de quien paga y no sabía qué hacer con él** (`20261231390000`). → Sabe de qué venta es cuando hay una
  sola respuesta: el correo viene del banco, no nombra otra cuenta y quien paga tiene una sola venta abierta por ese monto. Se escribió para anotarla solo; el
  dueño prefirió que pregunte (R-353), y lo de anotar solo quedó en el interruptor (`on`), sin usar. Si alguien cobra a la vez, queda un solo pago y al otro se
  le dice que ya está.
  - **Nadie comprobaba quién mandaba el correo:** «es del banco» salía de la dirección que el correo dice traer. `mail-sync` guarda el veredicto del servidor
    que lo recibió (`mail_messages.sender_proof`), y sin un «sí» no se propone nada. Los 52 avisos de julio a diciembre lo traen.
  - **Un aviso no es la plata:** si la cartola cubre ese día y no trae el abono, el pago sale en «Hoy» para quien lleva la contabilidad.
- 2026-12-30 · **R-349: el banco ofreció «Es esa» con una venta que había pagado otra persona** (`20261231400000`). El motor recibía el monto, el cliente y la
  fecha del pago, y aceptaba cualquier venta del mismo monto a 45 días. El aviso dice las dos cosas que imprime la cartola, quién y qué día, y nadie lo miraba.
  → Una venta con su aviso sólo calza con ese abono. De 349 ventas ya calzadas, 38 tenían su aviso y ninguna se habría descartado; 15 ajenas del mismo monto,
  sí. En catorce meses cierra 3 movimientos más (464), los tres como los decidió una persona.
  - **El aviso más cercano no basta:** alguien pagó lo mismo dos veces en dos semanas y los dos pagos se anotaron juntos, dos minutos después del segundo
    aviso. Un aviso que puede ser de dos ventas no prueba nada.
  - **El calendario de los bancos era una lista a mano** y no traía el 31 de diciembre, que cierran sólo ellos (ley 21.791), ni los feriados que la ley mueve.
    Ahora los calcula (`BankBusinessCalendar`). Lo usaba también el plazo legal para reclamar un servicio, que sí cuenta el 31: en 2027 habría vencido un día
    antes.
- 2026-12-30 · **R-351: las cinco pantallas para entrar al ERP eran cinco diseños de la primera época, y tres decían algo que no era.** Sin internet,
  recuperar la contraseña contestaba que el enlace ya iba en camino: la falla de red llega como una más de las del servidor, y todas se callaban para
  no revelar quién tiene cuenta. Entrar sin internet decía «no se pudo comprobar la cuenta». Y una invitación abierta en el computador del taller, al
  cerrar la otra sesión, pedía la contraseña de una cuenta que no existía. → Un marco para las cinco (`SignInFrame`), los errores sobre los campos con
  `errorWords`, y si hay cuenta o no lo decide la base, sin preguntarlo. De paso, el nombre de un rol estaba copiado en cinco archivos y no coincidían
  («Gerente», «Encargado»): `erpRoleLabel`. **Al publicarla, la entrada decía «Algo salió mal» en todas partes:** sin sesión la app es otro `MaterialApp`
  (`VinabikePublicRouterApp`) y se abría con un tema sin los colores del ERP, que un control compartido necesita. Las pruebas ponían el tema a mano y
  pasaban; lo frenó `check_it_starts.py` en la compuerta. → Lleva el tema del ERP, salvo en la tienda, y `signed_out_app_test.dart` monta la app de
  verdad. Lo que se ve sin sesión se prueba ahí.
- 2026-12-30 · **R-115: el asiento de una compra se buscaba por el número de la factura** (abierta el 2026-12-17). La app acepta que dos proveedores
  traigan el mismo folio, y la base no: la segunda compra quedaba sin asiento, volver una a borrador se llevaba el de las dos con sus pagos, y corregir
  el número de una confirmada la dejaba con dos en el cambio siguiente. No alcanzó a pasar (97 compras, 97 asientos, ningún número repetido). → Crear,
  deshacer y corregir buscan por el documento (`20261231410000`), y los 73 asientos de pagos que sólo decían el número quedaron con el suyo: con el
  pago abierto, su asiento ahora sale. El libro quedó idéntico. Salieron seis funciones de 2025 que nadie llamaba. **La trampa:** dentro de un
  disparador, un alias `old` es la fila `OLD`, y la consulta falla recién al correrla.
- 2026-12-30 · **R-114: once avisos con «Deshacer» de la tabla de trabajos se quedaban pegados** (abierta el 2026-12-17). Flutter no cierra
  solo un aviso que trae una acción, y tapaba la parte de abajo hasta que alguien lo tocara. → `persist: false` en los once, y ocho segundos para los
  que no decían cuánto. `snackbar_with_action_closes_alone_test.dart` ya no guarda excepciones.
- 2026-12-30 · **R-350: el número de la semana se calculaba en cuatro lugares.** Revisando el cambio de año: las cuatro fórmulas dan 53 para la semana
  del 28 de diciembre y 1 para la del 4 de enero, pero una de ellas daría 53 donde es 1 en un año que parte en miércoles. → `payrollIsoWeekNumber`
  (`payroll_format.dart`) para las cuatro, con su prueba del cambio de año.
- 2026-12-30 · **R-347: entre una cartola y la siguiente nadie podía decir si llegó una transferencia.** El dueño:
  «pensé que habías encontrado la forma de hacer esas actualizaciones sin tener que esperar la cartola», con el asistente
  contestando que la última llegaba al 16. El banco de quien paga avisa por correo cerca de la mitad de las veces; el ERP
  ya leía esos avisos, los mostraba en la venta, y el asistente no los miraba. `transfers_received_v1`
  (`20261231380000`) junta cartola, avisos y lo sólo anotado, y dice de cuál sale. De paso, la regla del banco: lo que
  entra después de las 14:00 lleva la fecha del hábil siguiente (44 de 44). Lo que quedaba salió el mismo día: el
  aviso pregunta y se confirma con un toque (R-353), y el motor cuenta el 31 de diciembre como feriado bancario (R-349).
- 2026-12-30 · **R-346: el widget del teléfono mostraba la hora de hace diez minutos.** El dueño, dos veces: «sigue
  sin actualizarse a veces». Las 98 lecturas de un día salieron bien, y con la pantalla prendida una venta llegaba en 3
  a 9 segundos. Lo que fallaba era lo demás: miraba solo cada 10 minutos, así que al prender el teléfono a los 8 se
  veía lo de antes; el aviso de una venta se botaba a los 10 minutos si la pantalla estaba apagada; y mirar más seguido
  salía caro, porque cada vez rehacía los 12 meses (140 ms, 7.300 páginas). → El teléfono pregunta con la marca de lo
  que ya muestra y, si no se movió plata, la respuesta es la hora: 1,9 ms y 104 páginas (`20261231370000`). Con eso mira
  apenas se prende la pantalla y cada minuto con ella prendida, y nunca con ella apagada; el aviso espera un día; sin
  conexión lo dice. De paso: un anticipo a un proveedor tampoco avisaba. **La lección:** una hora escrita en la pantalla
  se compara con la del reloj. Si las cifras están al día y la hora no, para quien mira están viejas.
- 2026-12-30 · **R-345: los reportes contables pedían correr un archivo de la base, y las pantallas hablaban como
  programador.** «Reportes financieros» mostraba un aviso para instalar funciones que están instaladas hace un año, con
  un «Cerrar» que no cerraba, y tarjetas «Próximamente». El estado de resultados y el balance se salían de la pantalla,
  ofrecían exportar algo que no existe, ponían «$ 0» en cada título y contaban una cuenta dos veces si llegaba en dos
  filas (el mismo sueldo, repetido). → Cuatro filas que abren algo, y los dos reportes con una barra compartida
  (`report_bar.dart`, `report_row.dart`). En el teléfono, cinco franjas de botones que se montaban o se cortaban
  (Planificación, Licencias, Estados, Elementos, Categorías) comparten `PageTools`; un título largo usa dos líneas antes
  que cortarse. Las cifras con decimales van con coma por un solo dueño (`figures.dart`; había 40 escritas a mano: «34.0
  horas», «1.0 x»), un pago sin hora ya no dice «00:00» (`day_or_moment.dart`) y ninguna pantalla dice «auditable»,
  «trazabilidad», «idempotente» ni «tenant» (`chilean_words_contract_test.dart`). «Contratos», que era una página vacía,
  salió del menú. **Queda:** 75 pagos a proveedores de antes de noviembre se guardaron a medianoche UTC, que en Chile es
  la noche anterior. Se muestran con su día, pero su asiento quedó con un día menos; ninguno cambia de mes.
- 2026-12-30 · **R-343: cuando algo fallaba, la pantalla mostraba el error del programa.** «No se pudo guardar: PostgrestException(message: Not
  authorized for this tenant, code: 42501, details: …)», en unos 500 lugares, tienda incluida. Cada pantalla pegaba la excepción, y la base contesta
  en inglés o en clave en tres de cada cuatro de sus 3.200 rechazos. → Un solo dueño, `errorWords` (`lib/shared/utils/error_words.dart`): el motivo
  tal cual si viene en castellano; si no, lo que significa su código («esta cuenta no tiene permiso», «ya hay uno igual», «la base está ocupada»). Una
  función que explica el motivo se escucha, y una excepción envuelta en otra se abre. `errors_are_worded_contract_test.dart` no deja pegar otra. El
  texto técnico queda en la consola y en los registros de la base. **Lección:** un `raise exception` que una persona puede provocar se escribe en
  castellano, porque llega así a la pantalla.
- 2026-12-30 · **R-344: textos de quien programa que el taller veía todos los días.** En una venta nueva, cada línea traía un selector de bicicleta
  apagado que decía «DEBUG: Init state»; en la configuración de WhatsApp, «Outbounds 30d» y «Failed 30d»; «Calcular rayos» estaba entera en inglés y
  se caía con 20 rayos. → El selector sale sólo si el trabajo tiene bicis; «Calcular rayos» se rehízo (`spoke_length.dart`, el largo aparece a medida
  que se escribe). Se borraron cuatro pantallas de armado de ruedas a las que ningún menú llevaba, con sus tablas en cero, y los programas que las
  llenaban con datos de ejemplo: 7.000 líneas.
- 2026-12-30 · **R-342: «Ventas por artículo» sumaba lo escrito a mano en una sola fila.** Una línea sin producto se guarda de dos formas, sin dato y con
  un texto vacío; con el vacío tomado por un producto, 142 líneas de más de cien cosas distintas salían como un adaptador con 152 vendidos y
  $1.488.000. «Ventas por cliente» juntaba igual a quienes compraron sin ficha. → Se juntan por el nombre escrito, sin tildes ni mayúsculas
  (`sold_items.dart`), la fila y su detalle con la misma llave, y el cliente abre su ficha. De la misma vuelta por el teléfono: el texto bajo un campo
  se cortaba en la primera línea (el tema no decía cuántas) y la línea bajo el título cortaba un dato por la mitad; ahora suelta el último entero.
- 2026-12-30 · **R-336: el papel del cliente traía la pregunta del taller** (`20261231361000`). Lo que se contesta en «Configurar» se escribía en la
  línea con el texto de la pregunta, y de la línea pasa al presupuesto y a la factura: «¿Que desviadores?: Trasero, Delantero · ¿Revisar derailleur?: No ·
  Pinones traseros: 9 piñones». De septiembre a diciembre, 36 de 409 facturas salieron así. → Un solo dueño dice cómo se lee cada respuesta
  (`service_answer_copy.dart`): como un dato y en palabras de acá («Desviadores: delantero y trasero · Piñones: 9 · Cambio de funda: sí»), sin lo que
  se contestó «no» y con la respuesta entera guardada aparte. Las preguntas también se corrigieron en la base («Familia pedalier / BB» es «Tipo de
  motor»). **Lección:** un texto que nace para preguntarle al taller no sirve para contarle al cliente; si va a un papel, se escribe para quien lo lee.
- 2026-12-30 · **R-341: quien se iba sin marcar quedaba adentro toda la noche** (`20261231350000`, apagado con `forgotten_exit_mode`). A la mañana siguiente el
  reloj le ofrecía «salida» con la hora de ahora: para entrar había que cerrar una jornada de 24 horas, y alguien la corregía después a mano. → Al marcar
  la entrada se abre «Salida de ayer» con la hora que suele marcar ese día o la de cierre, y las dos quedan de una vez. Sin la hora, entra igual y la de
  ayer queda por revisar, sin sumar horas. La hora puesta después dice quién la puso. Contrato: `quien-usa-el-computador.md`. De paso, «Asistencias»:
  «Día» salía siempre vacía, «Mes» sin su último día, y el detalle guardaba la hora del equipo y no la del taller. **Cerrarlo un mes después de
  encenderlo:** ninguna salida corregida a mano al otro día.
- 2026-12-30 · **R-340: el Inicio esperaba dos veces a saber quién entra.** Para mostrar sus gráficos hacía cinco viajes a la base, uno detrás de otro: la
  cuenta, lo que puede hacer, su perfil por segunda vez, el nombre del taller y los gráficos. El perfil se leía dos veces porque la misma cuenta avisa
  de nuevo cuando llega lo que puede hacer, y ese aviso partía la lectura desde cero y botaba la primera respuesta. → El segundo aviso usa la lectura en
  curso (`CurrentUserProfileService`), y el nombre del taller y los permisos se piden junto con lo otro. Quedan tres viajes: con la página ya guardada,
  de 6,3 a 5,0 s con 4G lento y de 4,2 a 3,5 s con 4G; vale igual en el Mac y Android. `home_queues_v1` se sigue pidiendo dos o tres veces porque el
  canal en vivo relee al entrar, pero ya no bota la respuesta que venía (`AnswerOrder`). **Lección:** los viajes en fila no se ven en los megas ni en
  el tiempo de la base; se ven en una línea de tiempo (`web_first_load.cjs --lecturas`).
- 2026-12-30 · **R-339: lo que se abre al lado de un botón se abría corrido.** El ERP se ve al 80 % por omisión desde diciembre de 2025, y nueve lugares sumaban un
  origen en medidas de la ventana (`localToGlobal` sin `ancestor`) con un tamaño en las de adentro. El filtro «Estado» de Trabajos se abría encima del
  menú lateral y con 7 de sus 15 estados; también los menús de las tareas, la vista previa de una foto, los favoritos del navegador y la ventanita de
  una celda. → `rectInLayer` (`lib/shared/utils/layer_rect.dart`) dice dónde está algo en la capa donde se abre lo otro, y una prueba no deja medir sin
  decir en cuál (`layer_rect_test.dart`). Una captura al 100 % no lo muestra: se mira en la app como la usa el taller.
- 2026-12-30 · **R-110: los montos se escribían de cinco maneras** (`20261231362000`). «$13,000» (con coma, como en Estados Unidos) en la caja, los
  sueldos y todos los avisos de pago al teléfono; «$13000» en el carro y el detalle de un trabajo; «13.000 $» y «13.000,00 $» en los reportes, el F29 y
  las facturas mandadas por WhatsApp. Raíz: cada archivo armaba su formateador; sin idioma, la librería usa el de Estados Unidos, con `es_CL` pone el
  signo al final, y en la base `to_char(…, 'G')` toma el idioma de la base. → Un solo dueño: `ChileanUtils` (y `VbMoneyText.formatClp` donde el signo va
  pegado). 41 archivos y cinco funciones. `money_has_one_writer_contract_test.dart` no deja nacer otro. **Queda:** las pantallas viejas escriben
  «$ 13.000» y las nuevas «$13.000»; se igualan cuando cada una se rehaga.
- 2026-12-30 · **R-338: la entrada se escribe al cerrar, y «Hoy» creía que no había nadie.** A las 12:30 no había ninguna marca en 21 de 76 días, y a
  las 16:30 en 14 de 62. El primer día de «Qué cabe hoy» había dos bicis por terminar y no le salía a nadie. → Mientras no marque nadie, cuenta quien
  tiene su turno a esa hora (`TodayTeam.countsOn`), y su cara dice «sin marcar» en vez de la hora a la que tenía que llegar. Falta lo de raíz, que la
  entrada se marque al llegar: lo trae el cambio de turno (`ShopMarkEntry`, arriba de «Hoy»), apagado con `shift_session_mode`.
- 2026-12-30 · **R-337: la lista para agregar un producto cortaba los precios.** Medía 980 siempre: en un teléfono el precio y el stock quedaban
  fuera de la pantalla, y con el ERP al 80 % se pasaba 36 por la derecha porque tomaba el lugar del campo en medidas de la ventana y su ancho en las
  de la capa (`WindowZoomScope`). El lugar se calcula con `localToGlobal(…, ancestor: capa)`, cabe siempre, y bajo 640 cada fila va con foto, nombre,
  precio y stock. También cuenta el teclado: antes podía abrirse detrás. Es la misma en trabajos, facturas, compras y la revisión rápida
  (`product_autocomplete_field.dart`; tres pruebas, una con la capa a otra escala). De la misma revisión salieron unos 90 textos que hablaban de
  «usted» o sin tilde («Miercoles», «Por favor ingrese un monto válido»): `chilean_words_contract_test.dart` ya no los deja volver.
- 2026-12-30 · **R-193: el formulario de un servicio explicaba la arquitectura del programa.** Dos pestañas y tres tarjetas con «Mapa del backbone»,
  «Tester del wizard» y «Verdad upstream que debe vivir en la bici/perfil»: 2.700 líneas de `product_form_page.dart`, el 20 % del archivo. → Quedan
  el nombre, la categoría, qué pregunta al agregarlo (con sus preguntas a la vista), el código, el precio, qué incluye, la foto y la tienda. De paso:
  **guardar un servicio antes de que cargara lo que pregunta lo dejaba sin preguntas, en silencio**; ahora, si no se sabe, no se toca. Y cada producto
  que se abría leía los perfiles de los servicios sin usarlos. Una prueba busca esas palabras y las tildes que faltan en todo lo que se lee
  (`chilean_words_contract_test.dart`); al partir encontró 90 textos.
- 2026-12-30 · **R-315: el ERP web hacía esperar por lo que nadie había pedido.** Dos causas. (1) El logo de carga lo quitaba un plazo fijo de
  4 segundos, con la pantalla ya dibujada debajo, en cada apertura y desde diciembre de 2025. (2) Para ver «Entrar» bajaba el ERP entero: la
  tienda y su editor, los chats, los formularios de compra, la contabilidad y los sueldos venían en el programa principal o en un solo pedazo. →
  El logo se va con la primera pantalla. El programa va en pedazos por área (`ProgramPart`, `AppRouter`), los paneles y el buscador en el suyo
  (`toolbar_panels.dart`), y lo que cada equipo usa baja solo después. Medido en el Inicio con sesión, antes → ahora:

  | | 4G lento | 4G |
  |---|---|---|
  | Primera vez | 52,6 → 29,2 s (8,3 → 4,3 MB) | 13,6 → 7,1 s |
  | Después de publicar otra versión | 37,4 → 15,8 s (5,8 → 2,3 MB) | 11,2 → 5,4 s |
  | Segunda vez | 8,3 → 3,9 s | 7,8 → 3,4 s |

  De paso: un pedazo de la versión anterior se quedaba una hora en el navegador (faltaba la regla de `firebase.json` que la tienda sí tiene), la
  tabla horaria del mundo entero venía en el arranque para saber la hora de Chile, y `/mail` no preguntaba por el permiso como las demás áreas.
  Lo cuidan `erp_web_program_parts_test.dart` (dice por qué import volvió a entrar algo) y la compuerta, que ahora abre la página compilada.
  **Lección:** un plazo fijo no se ve en los megas; salió de comparar el primer cuadro con el momento en que se ve.
- 2026-12-30 · **R-335: una función que escribe pasaba por lectura por cómo se llama.** «Contar» en un pedido web corrige el stock, y su nombre
  parte con `count_`: esperaba turno detrás de las lecturas al abrir (`ReadLanes`) y, si se cortaba la respuesta, la app lo mandaba de nuevo
  sola; el segundo envío decía «El stock cambió» por el conteo que sí había quedado. → `_writesDespiteReadName`, y una prueba que lista las 29
  funciones que pasan por lectura sólo por su nombre y falla si aparece otra sin revisar. **Lección:** la app decide por el nombre, así que una
  función que escribe no parte con `get`, `list` ni `count`.
- 2026-12-30 · **R-313: un trabajo antiguo que se cobró y se deshacía no se podía volver a cobrar** (`20261231320000`). Para recibir un pago, la base exigía que la
  factura y su trabajo dijeran lo mismo hasta en el lado de la bici, y con la factura confirmada nada la pone al día: el aviso «guarda o recarga el trabajo» mandaba a
  hacer algo que no arregla. Medido: 197 de los 629 trabajos con la factura pagada, de noviembre de 2025 a julio de 2026; 195 cobran lo mismo peso a peso. → Con la
  factura confirmada tiene que calzar cuánto se cobra. Si no suman lo mismo (2 trabajos), el cobro muestra las dos cifras y se elige ahí: la de la factura, o ponerla
  al día y cobrar la del trabajo. Al ensayarlo salió algo peor: **cada cobro volvía a escribir la venta con el costo de hoy**, y 535 de 1.188 ventas habrían quedado con
  otro costo en un mes ya pasado; ahora sólo se toca si cambia su IVA o su estado, y si no se movió stock conserva el costo que tenía. Ensayado deshaciendo y
  cobrando los 197: nada cambia y los cuadres quedan iguales. Se vuelve atrás sin publicar con `company_settings.job_charge_exact` = `on`.
- 2026-12-30 · **R-314: una transferencia web confirmada por error sólo se podía devolver** (`20261231321000`), como si la plata hubiera entrado. → «La transferencia no
  llegó», en el menú del pedido: vuelve a esperar su pago, el pago queda anulado, el producto regresa y se aparta un día, y no hay asiento de devolución. Ya
  entregado, la venta queda por cobrar y el pedido lo dice. Había dos fallas debajo: la llave del pago era fija por pedido, así que confirmarla otra vez chocaba, y lo
  que la venta web tenía afuera se contaba sin restar lo que volvió. Y un pedido que quedó sin venta porque faltó stock no ofrecía «Confirmar pago»: ahora sí. Nunca
  ha pasado con un pedido real; ensayado con WEB-26-00027 sin guardar, los libros, los saldos y el stock quedan idénticos a antes.
- 2026-12-30 · **R-316: casi todo lo de AliExpress se pedía sin precio de hoy** (`20261231238000`, `20261231239000`,
  `aliexpress-search` v5, `aliexpress_finds_count`). De 15 cosas por pedir, 10 no tenían publicación conocida. La búsqueda por foto miraba seis por noche,
  primero las más caras, y las que no tienen una de siempre volvían a la fila cada día: a cuatro no les tocó nunca. La que no tiene
  foto no se buscaba, y las cinco ya encontradas no contaban en el total. → Primero lo que nunca se buscó, vuelta tras vuelta hasta
  vaciar la lista (17 cosas en dos minutos); por texto si no hay foto; lo seguro cuenta como «Por confirmar» y lo dudoso va aparte, con
  lo que falta saber. Quedaron 9 seguras y 1 en duda: las 9 salen hoy 45 % más que el costo de su ficha, y el pedido entero, 15 % más.
  Una persona confirma o descarta en «Comparar»; hasta entonces no cambia qué se pide ni cuánto. La búsqueda tiene su tope, US$0,50 al
  día, y se salta si quedan menos de US$5 del mes.
- 2026-12-30 · **R-334: dos personas con la misma bici abierta, y la segunda perdía lo suyo.** El 29-dic a las 17:37 un teléfono
  guardó una bici con sus fotos y, tres segundos después, el computador guardó la misma ficha: el servidor la rechazó, el
  formulario quedó bloqueado y «Recargar» botaba lo escrito. Con «Seguir en el celular» pasa de por sí, porque la ficha queda abierta en los
  dos lados. → se lee lo que guardó la otra persona, se junta dato por dato y se guarda (`bike_edits_join.dart`); si los dos cambiaron lo mismo
  distinto, queda lo de ahora y el aviso dice cuál no. **Lección:** para saber qué cambió alguien se comparan dos «antes», el del servidor y
  el del formulario recién abierto, porque el formulario sugiere y ordena solo y eso no es un cambio de nadie. La revisión encontró
  siete casos más: «no cambió» no es lo mismo que «no dijo nada» (confirmar un dato igual es decirlo), una marca escrita sin catálogo es la misma que
  la enlazada, y lo que rellenó la ficha de un modelo se va con ese modelo.
- 2026-12-30 · **R-332: un método de pago no se podía cambiar, y nadie lo sabía.** Editar, agregar, activar o desactivar uno daba siempre un
  error, que además tapaba la lista. La app mandaba `TaxTreatment.name` («noTax») donde la base espera «no_tax», y al agregar mandaba un id
  vacío. → `toValue()`; el id y las fechas los pone la base; uno desactivado queda a la vista para volver a activarlo. Revisados los otros
  202 lugares que escriben el nombre de un `enum`: era el único. **Lección:** con un valor de dos palabras, el nombre de la app y el de la
  base casi nunca coinciden; y una pantalla de configuración que falla no la reporta nadie.
- 2026-12-30 · **R-331: abrir el ERP le pedía a la base unas 25 cosas en el mismo segundo.** «Hoy» le falló a Vicente a las 14:30 y a las 16:55
  del 29-dic: pasó de ocho segundos, cuando sola toma menos de uno. En esos instantes todo lo que la app pedía al abrir tardaba entre 3 y 8
  s. Cada lectura que sale mientras las otras esperan abre una conexión nueva, que parte cargando todo de cero en una base con poca
  memoria. Medido desde la app con los mismos 18 pedidos: todos juntos, 1,6 a 2,2 s y «Hoy» al final; de a seis, 2,1 s y «Hoy» a los 1,2;
  de a tres, 3,2 s. → `ReadLanes`: las lecturas de la base salen de a seis, en orden; lo que se guarda, las funciones y los archivos no
  esperan, y una colgada deja pasar a las demás a los cuatro segundos. Y las garantías de la lista de trabajos, que eran ocho pedidos de
  100 ids, son uno por taller. **Lección:** `origin_time` alto en veinte pedidos a la vez es una ráfaga, no veinte consultas lentas.
- 2026-12-30 · **R-330: a quien no administra, el chat no le decía quién es del equipo** (`20261231228000`). Los nombres salían de
  `get_tenant_users`, que es de administración: el iPhone del mecánico recibió 13 rechazos en seis minutos, uno por lectura de la bandeja.
  Un chat interno decía «Usuario Desconocido», y en uno de la página lo que contestaba un compañero caía del lado del cliente. → El chat
  lee `staff_names_v1`: cuenta y nombre, de cualquiera que trabaje o haya trabajado aquí, sin correo ni permisos. Le habría pasado igual a
  quien entre en enero. **Lección:** una lista de administración no sirve para poner nombres; con la cuenta del dueño nunca falla.
- 2026-12-30 · **R-329: al vender, buscar un producto escondía lo que había en el taller.** La venta rápida mostraba los primeros 20 por
  abecedario. Con las palabras de todos los días: «cámara» encuentra 148 y mostraba 7 de las 26 con stock; «asiento», 3 de 16;
  «pastillas», 7 de 19; «neumático», 1 de 9. Y «cámara 29» partía con una aro 20 que tiene un 29 en su código de barras. →
  `InventoryService.searchProducts` ordena una vez para todos (venta rápida, caja, trabajo, compras): primero lo que lo dice en su nombre
  (`RowSearch.strengthIn`), de eso lo que hay, y después por abecedario; la venta rápida ya no corta, y «cámaras» encuentra lo mismo que
  «cámara». **Lección:** una lista cortada se ordena por lo que se busca, no por el nombre; el corte escondía justo lo vendible.
- 2026-12-30 · **R-312: dos migraciones entraron a producción al revés de su número, y la suite de la base no podía partir.**
  `20261231044000` usa una función que nace en `20261231160000`: cada una venía de otra copia de trabajo. Producción estaba bien, pero una
  copia que las aplica en orden se caía antes de la primera prueba. → La copia se rehízo desde la estructura de hoy y la suite corrió
  entera: 25.610 pruebas en 9 minutos. Quedaron dos archivos por mirar: uno se pasó de tiempo con el Mac ocupado y solo pasa; el otro
  tenía fechas escritas y empezó a fallar ese mismo día. `deploy_migration.sh` avisa ahora si una migración usa una función que nace en
  otra con número mayor (`migration_order.py`). **Lección:** una prueba que compara fechas cuenta sus días desde hoy.
- 2026-12-30 · **«Hoy» enterraba la lista bajo su propio equipo.** Cada persona era un bloque alto y salía otra vez al asignar: de la
  lista se veían tres filas. El dueño: «esos blocks gigantes… se pueden tirar toda la info lateralmente. ¿Y por qué están como 5
  veces?… la lista queda la chucha para abajo». → El equipo en una línea, asignar en la misma fila, la caja para decir algo abajo, y de
  cinco a ocho filas a la vista según el alto. **Lección:** cada función se probó sola y cada una agregó su bloque; nadie midió cuánto
  quedaba para lo que la pantalla muestra. Al juntar, se mide primero el lugar de la lista.
- 2026-12-30 · **R-295: un trabajo se podía terminar con un adicional aceptado sin agregar, y nada avisaba** (`20261231219000`, con
  `job_accepted_mode`). La factura salía sin lo que el cliente ya había aceptado por el chat. → El plan de cada trabajo trae `accepted`, y el
  paso común (`runJobMove`) lo ofrece antes de terminar o entregar; se puede terminar igual. En 30 días hubo seis así.
- 2026-12-30 · **R-327: aprobar un presupuesto armado por Claude no guardaba nada** si alguna línea no iba adelante ni atrás, o sea casi
  cualquier servicio (`20261231220000`). `mechanic_job_items.location_key` no admite vacío: lo que no tiene lado es `none`. Estaba apagado y
  nadie alcanzó a usarlo. **Lección:** la prueba sólo aprobaba una cámara trasera; lo vio el ensayo de la vuelta completa en producción, con
  vuelta atrás. Antes de encender algo se hace entero una vez con datos reales, y no sólo cada pieza.
- 2026-12-30 · **R-300: deshacer el pago de una venta dejaba cosas colgando** (`20261231205000`). Medido con los pagos vigentes,
  deshaciéndolos uno por uno con vuelta atrás: los que se habían corregido daban error (`sales_payment_edit_events` los sujeta), y ninguno
  de los calzados con el banco se podía volver a calzar. → El mecanismo de la R-298 (`sales_payment_undone`, con
  `bank_release_payment_internal`, que comparten): el corregido queda anulado con su historia y el movimiento vuelve como pregunta; un
  depósito de tarjetas vuelve entero, con su comisión reversada. Deshacer, cobrar igual y calzar de nuevo deja los libros, el stock, la
  venta y el trabajo idénticos. Al arreglarlo salieron tres más:
  - una venta con nota de crédito volvía a deber entera si se deshacía su pago: el último disparador que la toca
    (`normalize_sales_invoice_clp_amounts`) pisaba el saldo con «total menos pagado», y el rastro de los pagos exigía esa misma cuenta;
  - se podía soltar desde la venta el pago de un pedido web pagado, o el de una venta ya devuelta. Ahora dicen dónde se corrige;
    `sales_payment_undo_guard` = off lo apaga;
  - al volver atrás una venta con un pago adentro, la base se negaba en inglés, y un borrador con un pago anulado no se podía eliminar.
- 2026-12-30 · **R-301: lo que falta no se releía en la tienda de su proveedor** (`20261231236000`, apagado). La mayor parte de lo que la
  lista propone es de tiendas donde el taller tiene cuenta y que no mandan archivo, y ninguna de esas cosas se había leído nunca por su
  código. → Una vez al día, de a una y cuando nadie usa el computador, el ERP abierto en el taller lee lo que falta. La base decide qué,
  cuándo y cuánto; la sesión es la que haya, sin clave; al primer límite o verificación la tienda descansa. Ajuste:
  `supplier_store_daily`. Contrato: `hoy-stock-y-precios.md`, «Lo que falta se lee en su tienda». **Lección:** una revisión anterior guardó
  como «no lo tiene» doce códigos porque la página contestó con un error de su base. Que una página no traiga la cosa sólo dice algo si
  además dice «no hay». Falta ver leer un día entero.
- 2026-12-30 · **R-302: «Antes» en AliExpress no contaba el cupón que se usó al pie de una compra vieja** (`20261231237000`): decía que se
  pagó más de lo que se pagó, y con eso escondía un alza. → Se resta con el factor de esa misma factura.
- 2026-12-30 · **R-317: lo que hace una persona quedaba a nombre de otra** (`20261231090000`, `20261231226000`; se enciende en Configuración
  › Computador del taller). 555 acciones en 75 días con una cuenta cuya persona no estaba; un tercio no era el cambio de turno, era abrir
  con la sesión de ayer. Raíz: el computador tenía una sesión y no una persona, y cambiar costaba correo y contraseña. **Lección:** la
  salida se marca en el momento 24 de 28 veces y la entrada 9 de 28; por eso el cambio se ofrece al salir, y entrar no marca nada solo.
  Contrato: `quien-usa-el-computador.md`.
- 2026-12-30 · **R-318: la venta rápida se perdía al cambiar de herramienta, y el carro del punto de venta pasaba a la persona siguiente.**
  → Los dos quedan como borrador a nombre de quien los arma, con la misma llave de cobro: una venta que se mandó y no contestó no se cobra
  dos veces al volver.
- 2026-12-30 · **R-319: una pregunta entre dos del taller se perdía al cambiar de turno** (`20261231046000` y `047000`, con
  `team_chat_mode`). Dos personas contestaban con la misma cara desde el WhatsApp del taller, y el «visto» lo marcaba el computador. →
  Cada pregunta espera hasta que esa persona la contesta (`team_questions`), se sabe si se avisó y si la vio, vuelve a sonar una vez y sale
  en «Hoy» de quien la debe. En el computador no suena ni se muestra lo que le escriben a alguien que ya se fue: está en su celular.
- 2026-12-30 · **R-320: «hay que pedirle dos cámaras» se quedaba en un chat** (`20261231048000`). No quedaba cuáles, para quién ni quién las
  pedía. → Desde el mensaje se anota en los repuestos de ese trabajo (`team_need_v1`), y el mensaje dice después en qué va.
- 2026-12-30 · **R-321: preguntar por una bici era llamar, y la respuesta no quedaba en ninguna parte** (`20261231215000`). → Desde la fila
  de «Hoy» se le pregunta a quien la tiene; le suena en su celular y lo que contesta queda en esa fila (`today_asks`).
- 2026-12-30 · **R-322: «Hoy» no decía qué pasó mientras uno no miraba** (`20261231216000`). → «Desde las 14:10»: lo que entró (sólo con
  contabilidad), bicis terminadas, cajas, chats que contestó Claude y lo que quedó sin hacer. Quién terminó una bici se dice sólo si se
  sabe: casi todas se marcan en el computador, con la cuenta de uno y varios adentro.
- 2026-12-30 · **R-323: «Después» sabía sólo de fechas y en dos semanas se usó una vez** (`20261231211000`, con `today_return_mode`). → Una
  fila espera un hecho (que conteste, que llegue la pieza, que aparezca en el banco, que venga), siempre con un tope, y al volver dice qué
  pasó. Contrato: `hoy-cada-fila.md`, «Lo que vuelve solo». **Lección:** los topes salieron de medir: después del último mensaje del
  taller, el 75 % de los que contestan lo hace en un día y casi nadie más después de dos; los proveedores, 90 % en una hora.
- 2026-12-30 · **R-324: el dueño pagaba desde el banco y el pago quedaba sin escribir hasta la cartola** (`20261231026000`,
  `20261231210000`, con `transfer_receipt_mode`). → Compartir el comprobante lo deja anotado. Contrato: `transfer-receipt-contract.md`.
  **Lección:** con dos semanas de sueldo iguales, la única pendiente era la equivocada, porque la correcta no estaba guardada. Calzar por
  «es la única que queda» necesita preguntar además si es la que tocaba.
- 2026-12-30 · **R-325: cuánto cabe en el día se decía de memoria** (`20261231222000`, con `today_day_fit_mode`). → Al tocar a quien está,
  «Hoy» dice cuántas bicis alcanzan a quedar listas de aquí al cierre y cuáles no. **Lección:** el lienzo dibujaba bloques por hora con cada
  trabajo; medido antes de construirlo, ese cálculo se equivoca en casi tres horas. Lo que sí se repite es cuántas salen. Un pronóstico se
  prueba con los días que ya pasaron antes de dibujarlo.
- 2026-12-30 · **R-326: el ERP en el navegador de un iPhone fallaba en lo de todos los días.** Dictar no andaba nunca, «Imprimir» no hacía
  nada, «Compartir» un PDF sólo lo bajaba, las notas de voz podían correr mudas, el asistente se armaba como computador y comprimir las
  fotos de una bici ocupaba la página 3 segundos (ahora 0,2). Falta uno de verdad. Detalle: `WEB_PREVIEW.md`, «Un iPhone: lo que Safari
  hace distinto».
- 2026-12-29 · **R-41: el reloj control releía empleados y presentes cada minuto.** → Se pone al día con el aviso de `attendances`
  (`staff_clock_v1`). El testigo de los cortes de VTR que hacía ese latido no se reemplazó: si hace falta, que lo dé la sonda de
  `connection_status`.
- 2026-12-30 · **R-311: 104 lecturas de la app ordenaban de mayor a menor sin quererlo.** En Dart, `.order('x')` sin `ascending` es
  descendente, al revés de SQL y de la misma librería en JavaScript. Tres hacían daño: el editor guardaba de la Z a la A las subcategorías
  que agrega a un menú de la tienda, el reembolso de una nota de crédito traía puesto el último medio de pago, y los clientes que se
  ofrecen a una tarea eran los 60 últimos del abecedario. → Las 104 dicen su sentido y `order_says_its_direction_test.dart` falla si
  aparece otra muda, en `lib/` y `packages/`. Contrato: `async-data-loading-contract.md`, «Toda consulta que ordena dice su sentido».
  **Lección:** ordenar bien una lista cambia lo que un formulario trae puesto si parte con «el primero». Los siete menús de la
  tienda guardados al revés se ordenaron ese día en el editor, por lo que más se vende.
- 2026-12-30 · **R-310: guardar un trabajo de dos bicis las daba vuelta, y lo escrito antes de elegir la bici quedaba fuera de ella.**
  - `.order('order_index')` es descendente en `postgrest`: el trabajo se abría con la segunda bici primero y el guardado escribía ese
    orden, y con él la bici y el relato de la cabecera. De los cinco trabajos de dos bicis con guardados registrados, los cuatro con un
    número impar terminaron como partieron y el único con un número par quedó con la otra. → Toda lectura del taller dice su sentido.
  - Al elegir la bici después de las líneas, todas pasaban a General: desde octubre, ocho líneas en cuatro trabajos de una sola bici, y
    las ocho eran de la bici. → `placeStandaloneLines` reparte: servicios, «Componentes» y «Servicio» a la bici; lo demás, a General. Las
    cuatro de trabajos vigentes ya están en la suya (`20261231310000`).
  - De paso, trabajos y bicis de trabajos se leen de a mil filas: iban en 736 y 664, y pasadas las mil la base no avisa que faltan.
- 2026-12-30 · **R-195: lo que Claude le dice al cliente contaba movimientos deshechos.** Leído en producción:
  `job_progress_for_customer_internal` ya usa `mechanic_job_standing_moves`, y su prueba está en verde.
- 2026-12-30 · **R-43: cada bici tenía un segundo estado, escrito sin el comando del trabajo.** Desde el 17-dic se mueven juntos
  (`job_move_bikes_internal_v1`). Quedaban siete bicis de trabajos entregados con el estado viejo: toman el de su trabajo
  (`20261231310000`). La escritura directa sigue en `_updateJobBikeToCustomStatus` sólo para cuando la app no alcanzó a leer los pasos
  del trabajo.
- 2026-12-30 · **R-284: el costo con que se decidía una compra podía tener años** (`20261231193000`). La lista, el carro y los pedidos
  usaban la línea de la última compra o, si nunca se compró, la ficha. Al medirlo salió algo que no estaba anotado: **la lista no
  restaba el descuento que un proveedor hace siempre al pie de su factura**, aunque la tarjeta de costo sí. Repitiendo 29 compras de
  verdad decía 2,9 % de más; con ese descuento, 0,0 %. → `stock_costs_internal` es el único dueño: lo que AliExpress cobra hoy, el precio
  más nuevo entre su archivo, su tienda con la cuenta, lo que cotizó y la última compra, y la ficha sólo si no hay otro. Cada regla con
  su ajuste (`stock_cost_today`, `stock_late_boxes`), en sombra mientras no haya fila. Contrato: `hoy-stock-y-precios.md`, «A cuánto sale
  hoy». **Lección:** cuando dos partes del ERP dicen el mismo dato con cuentas distintas, la que nadie mira es la que se quedó atrás.
- 2026-12-29 · **R-298: deshacer el pago de una compra dejaba cosas colgando** (`20261231204000`). Uno que se había corregido no se podía
  deshacer: su historia (`purchase_payment_edit_events`) lo sujeta. Uno calzado con el banco dejaba su movimiento explicado por un pago
  que ya no existe. Y uno antiguo anotado dos veces, con el doble ya reversado, se confundía con tres asientos. → El corregido queda
  anulado con su historia, quién y cuándo; el movimiento del banco vuelve como pregunta; y cuenta el asiento vigente. Lo cuida la tabla,
  así que vale también en las versiones instaladas.
- 2026-12-29 · **R-299: una compra pagada en parte podía volver a borrador con su pago adentro** (`20261231204000`). Se borraba la deuda y
  el pago seguía descontándola. → La guardia de la R-292 mira también los pagos, y la misma ventana los muestra y los deshace con la
  mercadería, todo o nada. Lo transferido antes de tener la compra vuelve a quedar a favor.
- 2026-12-29 · **R-269: un gasto que pagó un movimiento del banco no se podía corregir, y eliminarlo dejaba el movimiento conciliado con nada**
  (`20261231192000`). La conciliación escribe el gasto con su pago aparte y `save_expense_aggregate` rechazaba todo gasto con pago aparte: 85 (74 de un
  movimiento y 11 partes de uno dividido), 49 sin la ficha de su proveedor y ninguno con su documento. Otros 15, anotados a mano y calzados después, se
  podían corregir enteros: con otro monto el libro dejaba de decir lo que dice el banco. Ahora se corrige qué fue, proveedor, categoría y documento; el
  monto, el medio y el día son del movimiento. Al eliminarlo se anula con sus reversos y el movimiento vuelve como pregunta; uno dividido vuelve entero.
  Lo corregido es lo que se propone el mes siguiente. Ensayado con cuatro gastos reales: el asiento del pago idéntico, 0 descuadres. Interruptor:
  `expense_from_bank_mode`. Contrato: `bank-reconciliation-contract.md`, «An expense the bank paid is corrected». **Lección:** un calce lo tiene que
  cuidar la base en lo que calza y no cada pantalla. «Revertir pago» en una nómina antigua dejaba suelto su movimiento por el mismo hueco.
- 2026-12-29 · **R-296: un mensaje escrito con el taller cerrado no sonaba nunca** (`20261231044000`). La función de avisos pedía los aparatos que podían
  sonar a esa hora, no había ninguno y ahí terminaba («No device to ring now»). Ahora queda en `team_message_notices` y suena una vez, junto con los
  demás, al abrir, al marcar la entrada o al activar los avisos. Quien ya marcó su entrada está trabajando: le suena aunque el taller no haya abierto.
- 2026-12-29 · **R-297: un iPhone en Safari no podía recibir avisos y nadie lo decía** (`20261231043000`). Un mecánico entró siempre por Safari: ahí
  `Notification` no existe, `WebNotices` quedaba «no disponible» y la app no ofrecía nada ni avisaba a quien le escribía. Ahora el teléfono dice en qué
  está (`staff_browser_notices`), se le muestran los pasos (`/settings/avisos`) y quien escribe ve si le suena y por qué no. «Compartir» está en tres
  lugares distintos según Safari 18, 26 o 27.
- 2026-12-29 · **R-294: el sí de un cliente se botaba por «repetido»** (`20261231127000`). `finish_chat_review` comparaba tipo, trabajo y paso, y con un
  mensaje en común botaba: un adicional cita siempre la oferta del taller, la misma que ya había citado la pregunta «¿cuánto sale?». «Hoy» siguió
  pidiendo terminar la bici sin ese arreglo. Cinco de 258 lecturas en 45 días, y las cinco eran nuevas. Repetido es ahora lo mismo sin ningún mensaje
  nuevo detrás. **Lección:** la cita no es la prueba. En los cinco adicionales de la historia Claude citó el precio que escribió el taller, nunca el
  «ok» del cliente: una regla que comparara por la cita habría pasado las pruebas inventadas y vuelto a perder el sí. Y lo que se bota no se guardaba:
  hubo que deducir con qué había chocado.
- 2026-12-29 · **Que Claude leyera un chat bajaba la pregunta del cliente del segundo lugar al sexto** (`20261231024000`), porque una fila con lectura
  pesaba fijo y no contaba la espera. Lo encontró la primera corrida de la revisión diaria del agente. **Lección:** un dato nuevo sobre una fila no
  puede reemplazar lo que ya se sabía de ella; se comparan.
- 2026-12-29 · **R-293: «Disponible» mostraba plata que ya salió o que se debe** (`20261231022000`). El saldo es el de la última cartola, y lo que venció
  después se mostraba como pregunta sin restarse; una semana de sueldos sin pagar desaparecía al lunes siguiente. Ahora lo que la cartola todavía no
  puede traer se resta y se nombra, y lo que ya cubre y no trae se debe. **Lección:** la primera versión devolvía la plata al contestar «Ya se pagó, del
  banco» con la fecha que viene puesta, porque esa fecha es la del vencimiento y la cartola suele llegar más allá. Un dato que el formulario propone no
  es algo que la persona dijo; apareció al ensayar la respuesta, no la lectura.
- 2026-12-29 · **R-279: la historia de una cosa repetía y callaba** (`20261231191000`). Leída con 262 cosas reales antes de darla por lista: 37 avisos
  salían dos veces seguidas porque cada vía es una fila; en 219 de 550 facturas «Creada» quedaba después del pago del mismo guardado, porque
  `started_at` de `inventory_accounting_operations` es la hora del reloj y no la de la transacción; y la recepción aceptada no decía si fue con el
  botón o con su enlace, porque el texto esperaba otros códigos. **Lección:** con datos inventados todo se leía bien. Las palabras de una pantalla se
  prueban con los códigos que la base permite (sus `check`) y con una muestra de lo real; `one_story_per_thing.sql` avisa si la base suma un código.
- 2026-12-29 · **R-270: Claude estuvo veinte días sin actuar y nadie lo notó** (`20261231120000`, `20261231123000`). El modo era un selector de un toque y
  nada anotaba quién lo cambiaba: el 9 de diciembre pasó a «Sólo propone» al recorrer la pantalla en la app de prueba. Ahora cada cosa que hace solo tiene
  su interruptor, la base comprueba por su cuenta antes de hacerla, se deshace, y a la segunda deshecha vuelve a proponer con un aviso. El examen diario
  dice si un modo no está como se espera, y quién y cuándo lo guarda la base (parte E). Contrato: `lo-que-claude-hace-solo.md`.
- 2026-12-29 · **R-271: una instrucción nueva de los chats había que publicarla para poder examinarla.** Mientras corría el examen ya estaba leyendo a los
  clientes. Ahora un caso con `"instruccion": "siguiente"` corre con la que está en examen y un chat de verdad nunca la trae. Con eso se midieron «ya está
  lista», «la estoy reparando» y «ya la retiré»: 38 momentos reales, dos veces, 15 «alta» y las 15 bien; ninguna en las 23 trampas.
- 2026-12-29 · **«Hoy» preguntaba si ya se había pagado lo que la próxima cartola iba a contestar** (`20261231020000`,
  `agent_today_statement_mode`; lo dijo el dueño: «va acumulando muchas cosas que hay que saldarlas manualmente día a día»). El banco no
  avisa por correo las transferencias que hace el taller, y la cartola llega cada dos o tres semanas. Un sueldo o el arriendo se recuerdan
  hasta tres días después de vencer y de ahí esperan la cartola; el IVA y el contador, hasta doce. Si llega y el pago no está, se
  pregunta; con más de 35 días sin cartola se pregunta todo igual. **Dato:** los clientes que transfieren avisan por correo en cuatro de
  cada diez casos; las transferencias propias, en ninguno.
- 2026-12-29 · **Lo que nadie hace salió de «Hoy»** (`20261231016000`, `agent_today_quiet_mode`). Las rutinas y los avisos eran más filas
  que lo urgente y casi nunca se hacían desde ahí. Los que ya viven en otra pantalla salieron, y las rutinas descansan una semana si en
  tres días nadie las tocó. La lista corta, con cinco a la vista (`AgentTodayPlan`), queda detrás de `new_screens` («hoy»).
- 2026-12-29 · **Después de «Empezar», la lista releída ponía «Terminar» en el mismo lugar, bajo el dedo.** Lo resuelto se iba de golpe y
  «Deshacer» salía al pie. En la lista corta la fila queda donde estaba, con en qué quedó y «Deshacer», y mientras está no se dibuja el
  paso siguiente de ese trabajo.
- 2026-12-29 · **R-268: corregir un gasto le borraba o le cambiaba lo que nadie tocó.** El proveedor escrito a mano se borraba, el número
  de la boleta pasaba a ser el seguimiento del envío, y un medio, una cuenta o un proveedor que ya no estaban en la lista se cambiaban por
  el primero: un pago con débito quedaba en efectivo. En «Gastos Rápidos», una plantilla sin monto dejaba el gasto en $0. Lo que no se
  toca queda como estaba. **Lección:** «el primero de la lista» nunca es un valor por defecto para un dato que ya existe.
- 2026-12-29 · **R-267: la lista de gastos bajaba todos los gastos, y anotar uno también** (`20261231084000`, `20261231085000`). Bajaba
  los gastos y después sus líneas, pagos y compras de a cien, un viaje tras otro: varios segundos por abrirla, y otra vez por cada
  guardado. La base contesta una página con sus cifras (`expenses_page_v1`, 25 ms), leer uno lee ése, y guardar no espera nada más.
  Prueba: `expense_service_reads_test.dart`.
- 2026-12-29 · **Lección de método: medir «lo que anota la gente» exige sacar lo que crea el sistema.** Se contaron como anotados a mano
  los gastos que creó la conciliación del banco, y con eso se había diseñado el formulario. Los de verdad eran casi todos en efectivo, con
  la fecha de hoy. El diseño cambió entero.
- 2026-12-29 · **R-275 a R-278: un cambio no decía quién lo hizo** (`20261231161000` a `20261231190000`). De 733 anotaciones del trabajo
  en un mes, 685 quedaban sin nadie: podía ser Claude, el cliente o un reloj. Funciones que se prestaban la cuenta de alguien firmaban por
  esa persona, y cambiar un plazo, un precio o un ajuste no dejaba huella. Ahora firma la base por la puerta de entrada, y si la cuenta es
  de alguien que a esa hora no estaba, el signo es un computador. Contrato: `quien-hizo-cada-cambio.md`.
- 2026-12-29 · **R-272: apretar «Lista para retiro» le avisaba al cliente y dejaba el trabajo como estaba** (`20261231121000`,
  `claude_act_ready_button`). Pasa a Terminado con su factura, y no se mueve si alguien cambió el trabajo o una línea después.
  **Lección:** si alguien deshacía antes de diez minutos, la pasada lo contaba otra vez como movido y dejaba una falsa alarma; lo mostró
  el ensayo en producción, no la prueba.
- 2026-12-29 · **R-291: lo que se vende pocas veces al año no se reponía nunca, y la vara para pedir era fija** (`20261231202000`, se
  aplica con el taller cerrado). «A pedido» lo ponía el cálculo si se había vendido en menos de tres meses distintos: con una venta cada
  cuatro meses, casi la mitad de los años cae ahí por azar. Y la lista no miraba cuánto demora en volver la plata ni si el mes tenía.
  Contrato y fuentes: `hoy-stock-y-precios.md`, «Primero lo que devuelve la plata». De paso, un ritmo con tres opciones de las que dos
  daban lo mismo quedó en «Se repone» o «A pedido».
- 2026-12-29 · **R-290: sin un año anterior, el presupuesto de compra del mes salía al 60 %** (`20261231302000`). `least(greatest(dato,
  0.6), 1.15)` con el dato en nulo da 0,6, porque `greatest` y `least` saltan los nulos; el «1» de «no hay con qué comparar» estaba por
  fuera y no actuaba nunca. Hoy no cambia ninguna cifra: ya hay un año guardado. **Lección:** un `coalesce` que rodea a `greatest` o
  `least` no sirve; va adentro.
- 2026-12-29 · **Un trabajo con abono salía como «Saldo $100.000: $210.000» en la suma de la tabla, y a ese ancho las cifras quedaban
  cortadas.** Ahora van juntos en «Con abono: $210.000 (falta $100.000)», y lo que no cabe baja a la línea siguiente. La franja que se
  deslizaba escondía el error: nadie la deslizaba.
- 2026-12-29 · **«Hoy» mandaba un presupuesto sin mostrar qué llevaba, y a quien repara no le decía qué hacer.** La ficha de un trabajo
  repetía la fila con el monto en grande. Ahora lee el trabajo al abrirse (`JobGlanceService`, las tablas del formulario en una sola
  consulta) y «Enviar», en la lista, abre la ficha. El aviso al pie tapaba «Siguiente»: quien corre un paso puede contar ella misma en qué
  quedó (`JobStepTell`). **Dato:** la nota de una línea es la instrucción para quien repara («ambos frenos», «volante»): 341 líneas de 120
  días la traen, y fuera del formulario no se veía.
- 2026-12-29 · **R-289: el pago de una venta rápida decía «sin IVA» aunque la venta lo llevara** (`20261231301000`).
  `create_atomic_sales_checkout` escribía ese texto a mano: 77 de 80 cobros con tarjeta en tres meses. El libro estaba bien, porque el IVA
  lo anota la factura; lo malo era la ficha del pago, y cualquier corrección que partiera de ella. Lo ya guardado no se toca: cambiarlo
  volvería a anotar asientos que están bien.
- 2026-12-29 · **R-288: la fila de «Hoy» mostraba el último mensaje y no la pregunta** (`20261231012000`). Una foto o un «voy» de después
  la tapaban, y volver a preguntar reiniciaba la espera. Una cotización que entra sin bicicleta no salía nunca: `received_at` es nulo
  cuando no hay bici. Una visita sin hora y un plazo por día figuraban atrasados desde la apertura. Prueba:
  `what_was_asked_and_since_when.sql`. **Lección:** un examen que ordena mensajes mira el tramo entero sin contestar; el que guardaba sólo
  el primero («gracias») daba por buena una regla que hundía preguntas.
- 2026-12-29 · **R-274: «ya está lista» facturaba sin lo que se anotó después** (`20261231124000`). De doce avisos reales, en dos alguien
  agregó o cambió una línea a los pocos minutos y la factura habría salido sin ella. Si una persona movió el trabajo o tocó sus líneas
  después del mensaje, queda propuesto. **Lección:** los casos con que se corrige una instrucción no sirven para decidir si se prende: con
  ellos sale bien siempre. Lo que emite un documento se examina una sola vez, con 40 momentos que no se usaron y al menos 10 parecidos;
  las frases las escribe otro modelo, sin saber cómo está hecho el lector.
- 2026-12-29 · **R-266: a quien le dejaban una tarea, el servidor no lo dejaba terminarla** (`20261231083000`). «Hoy» le mostraba el
  botón y contestaba «No se pudo terminar la tarea»; «Deshacer» fallaba igual y callado, porque sólo reabría quien la creó o un administrador. Con las tareas sin
  responsable pasaba lo contrario por accidente: en plpgsql `if not (null or false)` no entra, y la guarda dejaba pasar a cualquiera, también al portal. → La
  trabajan su responsable, quien la tiene en este turno y, si no es de nadie, cualquiera del equipo; la reabre también quien la terminó.
- 2026-12-29 · **R-260: lo pagado a un proveedor no existía hasta ingresar su caja** (`20261231040000`). Casi todos se pagan antes de que haya factura, y «Ya
  transferí» sólo escondía la fila: ni el pago, ni de qué cuenta salió, ni su comprobante. Mientras tanto «Disponible», el presupuesto de compra y los informes
  en efectivo contaban con una plata que ya se había ido, y al ingresar la compra nada decía que estaba pagada. → Se anota al transferir, como un anticipo
  (`supplier_advances`), con su asiento; la compra lo usa sola si es la de ese pedido o la única que calza, la cartola lo reconoce y nada se cuenta dos veces.
  Interruptor `company_settings.supplier_transfers_mode`. Contrato: `hoy-cada-fila.md`.
- 2026-12-29 · **R-261, cerrada: cualquier imagen que salía por el chat de un proveedor daba su cotización por pagada** (`20261231042000`). Medido con cuatro
  meses: menos de la mitad de lo que sale son comprobantes; lo demás son fotos de un repuesto y nuestras órdenes de compra. La fila se iba de «Hoy» sin que
  nadie hubiera pagado, o se pagaba y no quedaba anotado. → Una sola regla dice qué imagen podría serlo (`supplier_proof_internal`) y «Hoy» la pregunta:
  «Anotar transferencia a …», con la imagen a la vista y «No es el comprobante». Queda abierto: `stock_need_asks_open_internal` mira todavía cualquier imagen.
- 2026-12-29 · **R-283: el pedido a un proveedor no decía que él también vende algo que falta y viene de otro** (`20261231201000`). Cada
  necesidad pertenece a un solo proveedor y nada cruzaba los pedidos. → `stock_order_offers_v1` la ofrece y una persona la suma. De paso,
  sacar del pedido de uno lo que era de otro guardaba un cero, que es decidir «no pedir»: la necesidad desaparecía de todos los pedidos
  por tres semanas. Ahora se suelta (`stock_cart_release_v1`). Contrato: `hoy-stock-y-precios.md` «El pedido lleva lo que se acabó».
- 2026-12-29 · **R-258: «Hoy» no oía el chat de «Mi cuenta»** (`20261231006000`). Ahí sólo el primer mensaje lleva escrito de quién es: la seguridad de
  `messages` exige que quien escribe no lo diga. La app, los avisos, los no leídos y el asistente lo deducen de quién lo escribió; «Hoy» no. Una pregunta
  contestada a los seis minutos siguió dos días a la vista, y cuando el cliente volvió a preguntar no salió. Ahora se deduce igual, sale con el nombre del
  cliente y unida a su bici. Con lo mismo, un «gracias» con nombre y el saludo automático de otro local dejaron de contar como pregunta: en 200 días de
  mensajes reales, 54 de los 634 que se tomaban por preguntas no lo eran, y ninguna pregunta se perdió.
- 2026-12-29 · **R-259: lo prometido se gastaba a los tres días** (`20261231008000`). Una respuesta que se le prometió a un cliente bajaba de 73 a 29 puntos
  al cuarto día y salía de las cinco primeras; un IVA atrasado pesaba menos que el que vence hoy. Corregido con la segunda crítica de GPT. La plata pasó de
  12 puntos a 4 y las cinco primeras aciertan lo mismo.
- 2026-12-29 · **R-287: «Seguir en el celular» le pedía la foto a quien ya se había ido** (`20261230220000`). El computador del taller
  queda abierto con la cuenta de una persona y lo usa quien está; el teléfono propuesto era el de la cuenta. → Quien marca asistencia, no
  está y hay otra gente adentro, no se propone. **La cuenta de un computador compartido no dice quién lo usa**: para eso está
  `shop_person_at_internal`.
- 2026-12-29 · **R-286: la tienda decía al revés cómo se monta un cambio.** Cuatro cambios «para apernar» se describían «con montaje de
  uña, para cuadros sin postiza»; van directo a la postiza. La ficha se había corregido el 23 de diciembre y el texto que lee el cliente
  no. → Corregidos los cuatro. **Corregir una ficha incluye leer el texto de la tienda**, que se escribió con la ficha de antes.
- 2026-12-29 · **R-280: una pieza tapaba la falta de otra que no la reemplaza** (`20261231200000`). `stock_need_internal` juntaba la maza
  para disco con la que no lo lleva, la herradura V-brake con la de tiro lateral, tres abrazaderas de cambio delantero, el disco de 1,8 mm
  con el de 2,3, la punta de la piola con el tope de la funda. Leía «para apernar» al revés y dejaba afuera lo guardado en la categoría
  madre. → Se separa por ficha y por nombre; se vuelve atrás con `company_settings.stock_need_groups` = `before`. Probado repitiendo las
  ventas reales de cuatro meses y medio con la misma plata: atiende 94 de cada 100 en vez de 89, y los días sin ninguna pieza que calce
  bajan de 23 a 9 de cada 100 ([contrato](../architecture/hoy-stock-y-precios.md)).
- 2026-12-29 · **R-281: lo que nunca se compró por el ERP no tenía a quién pedirse** (misma migración). El proveedor salía sólo de una
  factura de compra; tres cosas que faltaban no aparecían en ningún carro. → Va el proveedor de la ficha.
- 2026-12-29 · **R-282: una línea del carro no seguía a su producto** (misma migración). Si un producto cambiaba de grupo, su línea
  quedaba con la clave vieja: no se podía cambiar y lo pedido dejaba de contar.
- 2026-12-29 · **R-257: el otro equipo se enteraba en un minuto.** El piso de un minuto de R-152 cuidaba la base, pero frenaba igual lo
  que hizo una persona y el «entregado» de un WhatsApp; la mitad de los avisos del chat eran ésos y no cambian la lista. → Dos
  velocidades: lo que saca o pone una fila se lee a los 1 a 3 segundos, con cinco entre lecturas; lo demás conserva su minuto. Simulado
  con los avisos reales de cuatro días: 94 % en menos de 5 s, con 13 lecturas por hora en vez de 10. Medir de nuevo con la versión
  instalada. **Antes de bajar una espera por carga se mira qué la dispara.**
- 2026-12-29 · **R-256: ocho tablas cambiaban «Hoy» y no avisaban** (`20261231004000`). Si alguien dejaba una fila para después, el otro
  equipo la mostraba hasta su próxima lectura, hasta quince minutos. Lo mismo con lo que Claude lee en un chat, las visitas, los pedidos a
  proveedores, los repuestos, las cotizaciones de la web y los conteos. → Avisan como las demás, y
  `table_changes_broadcast_contract_test.dart` lo revisa.
- 2026-12-29 · **R-255: «Hoy» ordenaba por tipo y casi no le ganaba al azar** (`20261231000000`, `20261231002000`). Un número fijo por
  tipo y después la hora: arriba quedaban preguntas ya vencidas, saludos automáticos y un pedido web de poca plata, por días. Medido con
  lo que la misma lista guarda, cada media hora con el taller abierto. → Puntos por razón, calculados en la base y sin modelo
  (`agent_today_points_internal`), en sombra primero y con su examen diario. Interruptor por persona:
  `company_settings.agent_today_weight_mode`. **Lo que sale arriba se hace más por estar arriba**: al lado de «cuántas de las primeras se
  hicieron» va algo que no dependa de la lista, como las esperas largas que habían quedado abajo.
- 2026-12-29 · **R-285: el iPhone no podía sacarle la foto a la bici.** El 26 de diciembre el taller empezó a usar el ERP en un iPhone,
  por la página, y «Seguir en el celular» seguía hecho para la app. Eran cuatro cortes en fila, y arreglar el primero dejaba a la
  persona en el siguiente: el código abría `vinabike://`, la página decía «Código vencido», el vínculo no tenía a dónde mandar y
  poner la clave llevaba a Inicio. Quien lo intentó le preguntó al asistente, siguió los pasos y no pudo; dos bicis entraron sin
  foto. → `20261230200000` y `DeviceIdentity.isPhone` ([contrato](../architecture/bike-photo-intake-contract.md)). Salió de mirar el
  día del taller contra lo que el ERP anotó: un vínculo pedido dos veces y nunca aceptado. **Cuando entra un aparato nuevo se recorre
  con él cada función que nombra un aparato**, no sólo si la página abre.
- 2026-12-29 · **R-254: cuánto comprar salía del saldo y no de lo que el taller compra.** El dueño: «los datos del balance general no
  son fiables… tienes que basarte en el registro histórico de compras y qué porcentaje representan estas del ingreso total mes a
  mes». La cifra de «Disponible», de los pedidos y del asistente era lo más que se podía gastar por semana sin quedar bajo una semana
  de sueldos: más del doble de lo que se compra, y dependía de una caja contada. → El presupuesto del mes es la parte del ingreso que
  siempre se ha comprado, menos lo comprado y lo pedido (`20261230160000`, `20261230170000`;
  [contrato](../architecture/cash-ahead-contract.md)). La proyección de seis semanas queda para lo suyo: avisar si falta plata.
  **Una cifra que contesta otra pregunta no se arregla afinándola.** Se había probado contra el saldo, que era justo lo que no
  servía; contra las compras de un año se habría visto el primer día.
- 2026-12-29 · **R-253: el precio de un pedido no leía la medida escrita en él.** A «cambio de cadena 10 velocidades» le ponía
  ≈ $16.000, lo que cuesta la de 6 a 8, que es la más puesta; se cobró a $45.000. La medida salía sólo de la ficha de la bici, y casi
  ninguna la tiene. → La del pedido manda (`20261230150000`), y sin un producto de esa medida no se dice precio. Cambió 3 de 585
  ofertas desde abril. Salió de comparar lo ofrecido con lo cobrado, pedido por pedido: un promedio lo habría tapado.
- 2026-12-29 · **R-252: «Hoy» decía «Quedó sin hacer» de un trabajo hecho.** Un cliente trajo su transmisión, el taller cobró la
  instalación como «Mecánica media» y la tarjeta de su retiro avisaba que el cambio pedido no se hizo y no se le había ofrecido. Esa
  línea no nombra ninguna pieza, y la regla exigía la pieza o un servicio que la nombre. Desde junio, 12 de los 27 avisos así eran de
  trabajos con mano de obra general, y otros cinco, de líneas escritas de otra forma («Armado de bicicleta» no contaba como el armado
  pedido). → Desde que el trabajo está en el taller, esa mano de obra cuenta por lo pedido (`20261230140000`): quedan 10. Se vio
  mirando la pantalla con el cliente en camino, no en las pruebas. **Un aviso que acusa se mide contra los casos ya terminados antes
  de encenderlo.**
- 2026-12-29 · **R-251: una sola ficha larga dejaba al asistente sin ver ninguna rueda ni maza.** La base corta la ficha técnica en 600
  bytes y el lector del asistente rechazaba la respuesta entera si un campo pasaba de 512: con una rueda y tres mazas así, toda
  búsqueda que las trajera contestaba que los datos no estaban. Era la segunda vez (el 20 de diciembre pasó con lo que falta pedir) y
  esa vez se subió el tope de un campo. → Un texto largo se corta en un dato completo y ya no bota a los demás, en cualquier lectura.
  Salió de preguntarle como alguien que entró ayer, no de una prueba: ésas usan fichas cortas. En el mismo examen, cuatro más:
  - si una fuente no respondía, se botaba lo que otra ya había contestado, y dependía del orden en que las leía;
  - «el 1 de enero» se tomaba por una cifra del negocio repetida de antes y se respondía que no se pudo comprobar;
  - las advertencias («el primer lugar aún no está confirmado») salían en preguntas donde nadie hablaba de un lugar;
  - no sabía cobrar con dos medios de pago, recibir una devolución ni buscar un producto que el ERP cree tener.
  Cómo se repite: `docs/architecture/claude-en-la-operacion.md`, «Que alguien nuevo pueda».
- 2026-12-29 · **R-249: la caja se pedía todos los días y nadie la contaba.** Desde que se puede contar en el ERP, el 17 de diciembre,
  cero conteos, y el aviso de cierre repitió «la caja sin contar» siete noches de siete. Antes, por chat, se contaba cada ocho días, a
  media tarde y no al cerrar. El ritmo diario lo había puesto yo, sin mirar cómo se hacía. → Una vez por semana, desde la mañana del
  día en que toca, y el aviso la nombra sólo si ya tocaba, con los días que lleva (`20261230130000`). Volver a medir el 15 de enero:
  si tampoco así, el problema no es el ritmo.
- 2026-12-29 · **R-248: agregar algo a una cotización abría otra.** El primer cliente que cotizó en la web la mandó dos veces en 92
  segundos, la segunda con un comentario más largo: la página no tiene dónde agregar nada y la llave que evita repeticiones es una por
  envío. Salía dos veces en «Hoy» y había que contestar las dos. → Lo mismo pedido otra vez, sin respuesta todavía, se junta con la
  que está y suma el comentario (`20261230120000`). Una lista con la misma persona dos veces es una pista: se mira de dónde vienen las
  dos filas antes de darlas por dos pedidos.
- 2026-12-29 · **R-247: para comprar había que poder ver los sueldos.** «Acceso contable» era todo o nada: sin él no se compraba ni se
  anotaba un gasto; con él se abrían también las nóminas, el banco y el resultado del mes. Una cuenta de mesón quedaba en un extremo o
  en el otro. → «Compras y gastos» (`20261230110000`): compra, ingresa, le paga a un proveedor y anota gastos; de los gastos ve los
  suyos y los fletes, y de la plata, cuánto se puede comprar esta semana. Tres cosas que salieron al revisarlo: el correo venía con el
  rol de caja y la caja decía a quién se le pagó (`20261230100000`), y un gasto reenviado tras un corte perdía a su autor, porque la
  corrección mandaba `created_by` vacío. Los permisos y con cuáles parte cada rol estaban escritos en cuatro archivos y ya no decían lo
  mismo: ahora en uno, y una prueba lo compara con el servidor. Se ensayó con una cuenta real y vuelta atrás: ve las mismas compras y
  los mismos saldos que administración, y ninguna nómina. **Lo que se le muestra a medias a una cuenta se revisa por resta**: la primera
  versión de la cifra para comprar traía los saldos por semana, y con ellos se sacaba cuánta plata hay.
- 2026-12-29 · **R-246: un gasto no guardaba quién lo anotó.** La columna `created_by` existía y la llenaban la nómina y algunas funciones
  del servidor; lo que se anota en «Gastos Rápidos» o en el formulario quedaba sin autor. Nadie lo había visto porque el aviso sí nombra a
  la persona: la lee de la sesión en ese momento y no la guarda. → El mismo disparador que ya usan ventas y compras (`20261230090000`).
  Lo anterior queda sin nombre: en el registro de cambios sólo se recuperaban ocho filas.
- 2026-12-29 · **R-244: el manual del taller preguntaba lo que ya sabía y contaba caminos viejos.** En «Hoy», «Así se hace aquí»
  ofreció 37 cosas durante ocho días de taller y nadie contestó ninguna: 26 eran reglas de los registros esperando un «Así es» que no
  cambiaba nada, y de las 11 preguntas ocho se contestaban con los registros o con lo que ya está investigado. Doce reglas contaban
  cómo se hacía antes (ingresar una caja, pedir en AliExpress, cambiar el horario), y con ellas contesta el asistente. → «Hoy» pregunta
  sólo lo que nadie ha dicho (`20261230080000`): quedan tres. Las doce, corregidas en la base. **Cuando cambia cómo se hace algo, se
  corrige también su regla.** Medir a los pocos días si alguien usa lo que se construye: una función que pide y nadie contesta no está lista.
- 2026-12-29 · **R-245: una franja se acomodaba por un ancho fijo y no por lo que decía.** La del Inicio pasaba a dos líneas bajo 670 px;
  con un panel abierto queda en 677 y el monto de ese día tenía seis cifras: «Esperando repue…». La prueba de la víspera medía a 548 con
  $61.000 y pasaba. → Se mide el texto antes de elegir cómo va, y la prueba recorre todos los anchos con cuatro montos.
- 2026-12-29 · **R-207: el celular no decía qué versión corre.** Uno del taller pasó cinco días con una vieja y se supo por los
  registros del servidor, que duran siete días. El APK se compilaba sin su etiqueta, así que ni el celular podía decirla ni sus
  comandos del taller la traían. → La etiqueta va en la publicación, el celular se anota al abrir y «Hoy» avisa de uno atrasado como
  de un Mac (`20261230070000`). Rige desde la 1.24.0: antes de instalarla, un celular sigue sin decir nada.
- 2026-12-29 · **R-243: a una cotización de la web no se le podía contestar que no hay.** «Enviar oferta» pide algo disponible y
  «Anular» no le escribe a nadie, así que el cliente quedaba esperando; la tienda deja cotizar 240 agotados. Nadie lo había visto
  porque en dos meses no hubo una de un cliente: las anteriores eran pruebas. La primera, el 28 de diciembre, mostró además un
  mensaje listo para el vendedor de AliExpress, que no existe, y un plazo de «3 a 5 días» igual para todos los proveedores. →
  «Avisar que no hay» (`20261230050000`), el plazo que cada uno ha demorado y la búsqueda sola en AliExpress (`20261230040000`).
  Al probarla se vio que un cliente de la tienda no puede correr las lecturas que son del equipo (`tenant_business_date` se niega):
  lo que dispare una solicitud suya va en el reloj, no en la solicitud.
- 2026-12-29 · **R-242: el asistente no podía leer los chats.** Veía la lista y el último mensaje, sin nombres: quedó así en agosto,
  cuando la herramienta se hizo «sin leer contenido». A «¿quién preguntó cuánto cuesta cambiar su piñón?» ofrecía cinco candidatos y
  pedía que los abriera una persona, aunque lo que se acuerda con un cliente está ahí y en ninguna otra parte. → `read_chats`
  (`20261230030000`): los mensajes de una persona, por su nombre, teléfono, trabajo o bici, o los que nombran algo con lo de
  alrededor, con el permiso de quien pregunta y sin marcar nada como leído. Con la misma pregunta contestó quién, cuándo, qué le
  respondieron y que su garantía vencía ese día. De paso, citar un chat ya no agrega «El total sigue sin confirmar».
- 2026-12-29 · **R-241: los audios de los clientes se transcribían y no los leía nadie.** El texto estaba a los cinco segundos, y
  en el chat, la lista y «Hoy» seguía diciendo «Audio recibido». El contestador tampoco: el documento decía que sí, su instrucción
  lo nombraba y el contexto no lo traía. → Lo que dijo queda en `metadata.transcript` del mensaje (`20261230020000`) y todos los
  que leen un mensaje usan `message_said_internal`. Se vio leyendo por qué Claude dejaba preguntas al equipo: «audio sin
  transcripción», con la transcripción hecha. La prueba miraba la función que sí lo traía, no la otra: ahora mira las dos.
- 2026-12-29 · **R-240: anotar un gasto dejaba cuatro errores sin que nadie los viera.** Los repuestos comprados en otro local tienen
  su cuenta (5102) desde el 19 de septiembre y ninguno había caído en ella: el formulario partía en otra. Siete, $146.901, están
  corregidos con `save_expense_aggregate`; la caja y los montos no se movieron. Dos fletes que el ERP anotó solo se anotaron otra vez
  a mano y estuvieron dobles una semana. «Factura» venía puesta, y boletas sin número quedaban con IVA. Y «Este mes» sumaba los seis
  últimos gastos: $51.950 de $1.238.736. → El texto y el proveedor proponen la cuenta, el gasto que ya está se avisa
  (`20261230001000`, `20261230002000`), se parte en Boleta y las cifras miran todos. Medido antes de hacerlo: la regla del repetido
  se habría equivocado una vez en el año. Quedan 4 facturas sin número de diciembre ($4.103 de IVA) sin tocar: puede haber una
  factura de verdad entre ellas.
- 2026-12-29 · **R-239: una pestaña no sabía qué página mostraba.** Miraba la dirección de go_router, que es la de la página de
  abajo: ni abrir otra encima con `push` ni cerrarla la cambian. Al cerrar un trabajo con su flecha, o al volver a la lista por el
  menú, la pestaña seguía en el trabajo: su nombre, el enlace de compartir, «atrás», lo que se reabre al actualizar la app y lo que
  el asistente cree abierto. En el teléfono, abrir tampoco se anotaba. → `WorkspacePageTracker` mira todas las páginas abiertas
  (`workspaceOpenPages`); cerrar una es volver, no una visita nueva. El menú del costado vuelve al módulo de la que se ve. Nadie lo
  avisó: se vio en una captura de otra cosa.
- 2026-12-29 · **R-238: el asistente botaba lo que había averiguado y olvidaba la pregunta.** Salió de leer una conversación
  real entera, no de una falla avisada: seis preguntas de quien atiende, una caída al minuto y otra que contestó de otra cosa.
  - Pidió una consulta más que las 18 permitidas y se perdió la respuesta, que ya estaba. → Al tope contesta con lo leído.
  - La pregunta que falla se le escondía al modelo y en la pantalla seguía; «dentro del mes de diciembre» quedó sin a qué
    referirse. → Sigue en la conversación (`20261229234000`).
  - Contestó «no puedo mandarte un enlace» sobre cuatro gastos que acababa de nombrar. → Cada documento de una respuesta se toca
    (`20261229235700`).
  - Con eso arreglado contestó mal: dijo que ese pago no existía. La base decía que los gastos son arriendo y cuentas, y que los
    pagos están en `expense_payments`, donde falta uno de cada tres. → Las descripciones dicen dónde queda una compra chica
    (`20261229235000`, `20261229235500`). La misma pregunta lo encontró a la primera.
  - Cada paso volvía a pagar todo lo leído. → Marca de caché en la última lectura: 85 % menos por paso en las largas.
- 2026-12-29 · **R-237: una nota de crédito de compra separaba la bodega de su cuenta.** La nota rebajaba la 1105 y nadie le
  avisaba al costo promedio: la bodega seguía valiendo lo de antes. No era un costo de hoy contra uno de la compra, como se
  sospechaba: la nota no movía la tarjeta. → La compra entra a la tarjeta por lo que se pagó de verdad, como con su descuento
  global (`20261229230000`): sin unidades baja lo que costó cada una; con unidades que nunca llegaron, las que quedan cuestan lo
  mismo; anulada, vuelve. Lo ya vendido lo lleva al costo de ventas el cierre de la madrugada. El ensayo destapó otra: lo que se
  igualó al poner en marcha la tarjeta (12-dic) también cambia de costo si cambia una compra anterior, y el cierre no lo tomaba.
  Ensayado con el cierre incluido: la cuenta y la bodega quedan en cero, con $90 al costo de ventas.
- 2026-12-29 · **R-236: lo que falta cobrar se restaba sin las notas de crédito en cuatro funciones** (`20261229233000`). El
  Inicio y el paso siguiente leen el saldo de la factura; el chat y el asistente, lo cobrado sin la nota y lo recibido sin lo
  devuelto. Ninguna cifra de hoy cambió, salvo 20 trabajos cancelados y sin factura que sumaban $1.921.000 de deuda que no existe,
  en una lectura que ninguna pantalla mostraba. En la app quedaban cuatro restas más (la tabla y la tarjeta de trabajos, las
  ventas por trabajo y la ficha del cliente): usan `Invoice.amountCharged` y `amountReceived`.
- 2026-12-29 · **R-235: Claude creía que 28 clientes debían, y debían 11.** El repaso de chats decidía solo qué factura cuenta:
  toda la que no tuviera fecha de anulación. 36 facturas anuladas lo dicen sólo en su estado, y las «enviadas» no tienen
  asiento. En la ficha del trabajo, 9 anuladas salían «emitida, con saldo». → Las tres lecturas usan
  `sales_invoice_state_internal` (`20261229180000`), como las demás desde R-111, y `deploy_invariants.sql` no deja sellar una migración
  que mire sólo la fecha. En la app, ocho lugares restaban total menos pagado, sin las notas de crédito: ahora todos usan
  `Invoice.amountDue`.
- 2026-12-29 · **R-117: un pedido por chat contaba entero aunque el proveedor contestara que tenía menos.** Lo encontró GPT el
  18-dic; el primer pedido de verdad por chat salió el 28, con 7 cosas y 95 unidades. El proveedor contesta con una captura de su
  sistema: Claude la lee, la base comprueba que sume y la compara con lo pedido (`20261229150000`, `20261229160000`,
  `lo-que-debe-un-proveedor.md` «Lo que cotiza»). La primera versión creaba un pedido con la cotización, y GPT mostró que daba por
  comprado algo sólo cotizado: quedó en su propia tabla. Medido con diez conversaciones reales sin escribir nada: las seis
  cotizaciones leídas al peso y las otras siete imágenes descartadas.
- 2026-12-29 · **R-233: la foto original de una bici no se podía abrir.** Quedaba guardada, y la imagen sale limpia y como nueva:
  con un asiento roto en la foto, en la imagen está entero. Ahora «Foto original» las abre juntas, en la ficha y en la tabla.
- 2026-12-29 · **R-234: una prueba fallaba sola desde el día 29 de cada mes** y frenó una publicación. Abría el calendario del
  sitio en «hoy más tres días», que ya era el mes siguiente, y buscaba el botón de hoy. Una prueba con `DateTime.now()` que suma
  días cruza de mes: la fecha se fija, o se queda en el mismo día.
- 2026-12-28 · **R-232: Google casi no mostraba nuestras fotos.** Con las mismas seis búsquedas, 18 de 45 resultados nuestros
  salían con foto y ninguno con varias; los de otra tienda, 34 de 45 y cuatro con tira. En los listados cada foto iba sin nombre
  y con la dirección de su copia chica, detrás de 23 imágenes del menú; ninguna página decía cuál era la suya, y las que no son
  de productos se representaban con el logo. Ahora la dice una sola vez (`PageMeta.imageUrl`), las listas cortas muestran cada
  color, las fotos salen abiertas a Google y la marca 715IND tiene su página, hecha con lo que el editor ya sabía hacer
  (`docs/wiki/sitio-web/paginas/seo-tecnico.md`, «La foto al lado del resultado»). Cuándo las muestra lo decide Google: se
  vuelve a medir el 18 y el 28 de enero. **Lo que enseñó:** la primera explicación era la cabecera `x-robots-tag: none` del
  almacén, y las 15 fotos nuestras que ya salían la traían igual: antes de arreglar una causa se busca un caso que la
  desmienta. Y al guardar un archivo con los mismos bytes, la red de entrega sigue contestando lo de antes hasta que se le pide
  que lo suelte (`DELETE /storage/v1/cdn/…`).
- 2026-12-28 · **R-231: el ERP sabía cuánto cuesta hoy lo de siempre, y no si otra tienda lo vende por menos.** Comparar a mano
  toma años de práctica y falla por el envío: los frenos de $29.900 cobraban $20.779 por traerlos. Ahora busca por la foto lo
  que falta, Claude dice qué opción es la misma pieza, el código comprueba marca, medida y cuenta, y se muestra sólo si con el
  envío se paga menos (`aliexpress-connection-contract.md`, «Lo mismo en otra tienda»). Mirando los carros reales salieron cinco
  defectos: lo que viene en caja se pedía por unidad; la cantidad no se podía escribir; la publicación elegida se sumaba a la de
  siempre en vez de reemplazarla; el chat de un proveedor mostraba un borrador viejo como su última compra; y en el teléfono el
  precio del renglón se cortaba. **Lo que enseñó:** dos precios se comparan por las mismas unidades (uno estaba cotizado por
  ocho y el otro por seis, y la diferencia se callaba); y lo que el ERP propone hay que releerlo todos los días: la publicación
  más barata había quedado fuera de la lectura porque una que ya no existe ocupaba su lugar.
- 2026-12-28 · **R-215 y R-191: en Android, «atrás» le hablaba a una pestaña que no se veía.** Todas las pestañas del ERP siguen
  vivas y cada una oía el botón: contestaba la primera que se abrió. Al abrir un enlace desde una ficha (una publicación de
  AliExpress, la tienda, el sitio de un proveedor), «atrás» cerraba la ficha escondida, en la página no pasaba nada y al final se
  cerraba la app. Reproducido con dos pestañas en una prueba. Ahora contesta sólo la que está a la vista
  (`WorkspaceRouterHost`) y la página recuerda desde dónde se abrió: vuelve ahí y se cierra (`returnToOpener`). Se arregló en
  el dueño, así que lo heredan las nueve pantallas que abren enlaces. **Lo que se encontró de paso:** desde el asistente, que
  en el teléfono tapa la pantalla, el enlace se abría debajo y parecía no hacer nada. Y Android 16 pregunta por adelantado si
  la app atiende el «atrás»: Flutter guarda sólo la última respuesta, así que cerrar un diálogo o el asistente dejaba un «no» y
  «atrás» sacaba de la app con una ficha abierta. La respuesta junta ahora la de la pestaña que se ve y la de lo que está
  encima (`PhoneBackButton`). En la primera pantalla «atrás» deja la app en segundo plano; en Android 15 y anteriores la
  cerraba y había que partir de cero (`popSystemNavigator` en `MainActivity.kt`).
- 2026-12-28 · **R-225: lo que se compraba en AliExpress se registraba a mano, y algo se perdía.** Había que abrir la página,
  juntar los pedidos del día y armar la factura; mientras tanto el ERP volvía a proponer lo que ya venía. Al leer por la vía
  oficial los 31 pedidos de las tres compras del año, cada una calzó al peso con lo pagado y apareció uno que nadie había
  ingresado: su plata estaba anotada como un gasto de envío. Ahora la compra entra sola con un número cualquiera de los suyos
  (`aliexpress-connection-contract.md`, «Lo comprado entra solo») y espera en Compras a que alguien revise la caja. Lo que
  nunca se había comprado lo reconoce Claude por la foto: puesto a prueba con lo ya comprado, todo lo que dio por seguro
  estaba bien. **Lo que enseñó:** el título en español de AliExpress no sirve para reconocer nada; la foto y la variante, sí.
- 2026-12-28 · **R-228: la factura electrónica del proveedor llegaba por correo y nadie la leía.** Dos proveedores la mandan
  desde octubre, con cada producto, su código y su precio; el ERP sacaba sólo el número escrito en el correo. Así la caja se
  revisaba contra lo pedido y no contra lo facturado, y el que no pasó por su página llegaba sin su detalle: los tres pedidos a
  TeknoBike estaban en blanco. Ahora `mail-sync` baja el archivo, la base lo lee y el pedido pasa a ser lo facturado, con lo que
  faltó anotado aparte (`supplier-box-contract.md`, «La factura electrónica del proveedor»). Las seis que habían llegado suman
  su neto al peso, y se reconocieron los 16 productos de TeknoBike. **Lo que enseñó:** `received_tax_documents` existía desde
  agosto, bien pensada y vacía; faltaba quien la llenara. Antes de crear una tabla se mira si ya hay una esperando el dato.
- 2026-12-28 · **R-230: la foto de la bici no salía en los trabajos del teléfono, y al mando se le suponía un número.** El
  ingreso por fotos dejaba la imagen en la ficha, y la tarjeta del teléfono dibujaba siempre el mismo ícono: sólo la tabla del
  computador la mostraba (`BikePhotoThumbnail`). El mismo día, a una bici con el mando numerado hasta el 6 la lectura le puso 7,
  por «otro número tapado». Ahora el lector copia los números que se ven y el código arma las velocidades
  (`bike-photo-intake-contract.md`). **Lo que enseñó:** a un modelo se le pide lo que se lee, no la conclusión.
- 2026-12-28 · **R-229: lo que un proveedor quedaba debiendo se olvidaba.** Quedaba dicho en su chat, y la compra siguiente se
  pagaba entera. Ahora se anota solo, desde el chat, el pago y la caja, con su nota de crédito y su asiento, y se descuenta
  cuando la compra siguiente se paga justo por menos (`lo-que-debe-un-proveedor.md`). Puesto a prueba con los nueve chats
  reales, encontró las dos cosas que se debían y ninguna que no. Al construirlo salieron tres defectos: varias pantallas de
  Compras calculaban el saldo restando total menos pagado, así que una compra saldada con lo que debían se habría visto por
  pagar; la nota de crédito bajaba el IVA sin un documento que lo respaldara; y a una compra en línea se le podía asignar un
  cargo parecido de otra. **Lo que enseñó:** el saldo lo lleva la base, y ninguna pantalla lo calcula de nuevo.
- 2026-12-28 · **R-227: «Guardando…» cuando nadie guardaba nada.** «Hoy» se lee al abrir la app, y con la conexión lenta
  salía como un guardado pendiente y después como «Sin guardar». La app sabe que una función sólo lee por su nombre, por una
  lista o porque la base la declara `STABLE`; las que se ponen al día al leerse (anotan qué se vio, cierran lo resuelto) no
  calzan con ninguna. Eran cuatro: `agent_today_v1`, la revisión de los chats (dos) y la vista previa de unir productos. Ahora
  son lecturas, y una prueba las nombra. La nota que ya había quedado en un equipo sale sola al abrir la app: sin eso, el
  arreglo no alcanzaba a quien ya lo estaba viendo. El detalle de «Cambios sin guardar» usaba el tono de la barra oscura sobre
  una superficie clara y casi no se leía.
- 2026-12-28 · **R-226: la lista de compras decía «No hay facturas de compra» cuando no había cargado.** La página pedía la
  lista y no miraba el resultado: al abrirla con la app recién partida, la sesión terminaba de entrar a media lectura, la
  lectura se descartaba bien y nadie pedía otra. Lo mismo pasaba sin conexión. Ahora se lee de nuevo con la sesión que quedó,
  y si falla dice «No cargó» con su «Reintentar» (`PurchaseListEmpty`). El vacío se dice sólo cuando la lista llegó vacía.
- 2026-12-28 · **R-224: la ficha de fábrica de una bici dependía de que el celular siguiera despierto.** Leer la foto son dos
  pasos y el segundo lo pedía el teléfono. Una de las tres primeras bicis reales se quedó sin él: la persona guardó el teléfono
  apenas sacó las fotos. Lo que el servidor puede seguir solo no se le pide a una pantalla. Ahora encadena los dos.
- 2026-12-28 · **R-223: lo mandado al celular había que mandarlo dos veces.** Cuatro de cuatro envíos reales: la persona abre la
  app ella misma, no toca la notificación, y la app le muestra lo de antes. Se vio en los registros, segundo a segundo: el
  teléfono despierta al llegar el primer aviso y sólo abre la tarea tras el segundo. Ahora la app pregunta al abrirse si algo la
  espera (`PhoneHandoffWatch`).
- 2026-12-28 · **R-222: con ocho fotos, la lectura de una bici moría por memoria.** La segunda bici real falló cuatro veces en
  cinco minutos («Memory limit exceeded», 546) y pasó a la quinta por pesar un poco menos. `encodeBase64` de la biblioteca
  estándar suma letra por letra y V8 guarda cada suma: 5,8 MB de fotos ocupaban 251 MB de los 256 que tiene una función. Con
  `_shared/base64.ts`, 29 MB y la mitad del tiempo. Leídas de nuevo las mismas fotos: 11,7 s. Una prueba impide volver a usar
  la otra en cualquier función. En las 23 horas anteriores no había otra función muerta por límites. Las pruebas del 22 usaban
  fotos de 4,8 MB: el borde estaba a un megabyte.
- 2026-12-28 · **R-221: a la imagen de catálogo de una bici le aparecían piezas que no tiene.** La primera que ingresó el taller
  con foto, una fija sin frenos, salió con uno. El modelo de imágenes completa lo que una bici suele traer, aunque se le pida
  que no. Ahora recibe escrito cómo es cada pieza y cuáles faltan (`bike_portrait_look.ts`). Probado con esa misma foto y con
  dos MTB corrientes, una de ellas sin pedales: las tres fieles. La de la bici real se hizo de nuevo. Lo mismo pasaba con las
  letras: a las dos que siguieron les escribió palabras que no existen en los tubos con letra chica. Se le dictan una por una,
  con su lugar.
- 2026-12-28 · **R-220: una dirección que el ERP no tiene mostraba «Page Not Found / GoException», en inglés y sin el menú.** Se
  llega escribiéndola mal en la página web o con un enlace antiguo. Dice «Página no encontrada», cuál era, y va al Inicio. La
  misma prueba recorre cada enlace que escribe el ERP y falla si alguno no abre una pantalla
  (`test/unit/erp_links_resolve_test.dart`): hoy, ninguno.
- 2026-12-28 · **R-219: en la página web, el «atrás» del navegador no hacía nada, y en el inicio montaba la app dos veces.** El
  navegador avisa a qué dirección volvió y Flutter se la ofrece primero al navegador de más afuera, que no conoce las pantallas
  del ERP. Es también el gesto de volver del iPhone, que es como entra un trabajador. La recibe ahora la pestaña que se ve
  (`BrowserBackToTab`), antes que nadie; si hay un diálogo, una herramienta o una pregunta de «sin guardar», se cierra o se
  pregunta eso y la dirección no se mueve. Se prueba con un historial de mentira en
  `test/widget/browser_back_to_tab_test.dart` y, en un navegador de verdad, con `back` y `forward` de
  `scripts/dev/local_shop/drive.cjs`. Límite: con algo abierto sobre la primera pantalla de la visita no hay a dónde
  retroceder y el navegador sale de la página, como en cualquier sitio; en el iPhone, abierto desde el ícono, el gesto no
  hace nada.
- 2026-12-28 · **R-216: en la página web del ERP, un enlace abría una página que decía que no se podía abrir.** Ahí no hay
  navegador propio, y todos terminaban en «El navegador embebido avanzado no está disponible». Ahora el enlace va a una
  pestaña del navegador de la persona (`openPageOutside`).
- 2026-12-28 · **R-217: la ficha daba por publicado lo que la tienda no muestra.** Leía el interruptor y no la regla: 215
  productos encendidos (157 sin foto y 58 bajo el costo; 68 con stock) decían «Publicado» y ofrecían un enlace que contesta
  404. Es lo mismo que R-206 en otros dos lugares. La ficha y el panel le preguntan a la base (`catalog_web_states_v1`) y dicen
  el motivo.
- 2026-12-28 · **R-119: «Cámara 29 MTB» junta todos los anchos, y está bien.** Medido contra el catálogo: de las 27 de 29
  activas (17 con válvula de auto y 10 con francesa), dos no dicen su ancho y las demás van de 1,50 a 2,50; ninguna es para un
  neumático más ancho. Separarlas partiría la demanda sin cambiar qué se compra. Si entra una para «plus», se separa ésa.
- 2026-12-28 · **R-214: lo que falta comprar se calculaba con un plazo que nadie midió.** Suponía 14 días entre compras y 7 de
  demora para todos (30 y 14 en AliExpress, puestos por la instalación); de los últimos seis intervalos, la mitad pasa de 46 días
  en AliExpress, 49 en RBX y Derman, 41 en Comercial Ciclo y TeknoBike, 33 en Andes. Con ese ritmo y un año de ventas reales, el
  plazo supuesto dejaba ir $1.114.836 de margen; el medido, $118.770, con $590 mil más de stock medio. Ahora sale de las
  compras (`stock_supplier_rhythm_internal`, `20261228120000`), con tope de 45 días; lo decide una persona si quiere. La demora
  de AliExpress eran 14, 12 y 13 días en las tres últimas cajas. **Lo que se probó y no quedó:** proponer sólo lo urgente y
  dejar el resto para sumar a mano pierde el doble; la urgencia ordena la lista y nada más.
- 2026-12-28 · **R-213: una caja sin IVA se habría ingresado con uno que no existe.** `supplier_order_receive_v1` dividía todo
  total por 1,19 y registraba `tax_included`: $11.900 pagados a AliExpress habrían quedado como $10.000 de costo y $1.900 de
  crédito. No entró ninguna. Cómo cobra un proveedor lo responde ahora una sola función (`supplier_no_tax_internal`,
  `20261228110000`) para el carro y la caja; si el pedido trae su IVA, manda el pedido.
- 2026-12-28 · **R-212: el carro de AliExpress sumaba un IVA que no se paga.** Decía $115.191 donde se pagan $96.799. El costo
  de una compra se guarda neto cuando el proveedor cobra IVA aparte y entero cuando no, y el carro, el panel, el corte de «No
  alcanza» y el presupuesto multiplicaban todo por 1,19. Ahora la base dice de cada proveedor si su última compra recibida
  lo cobró aparte (`no_tax`, `20261228090000`), y el asistente lo dice en el renglón. **Lo que se encontró de paso:** la
  columna `tax_treatment` nace en `no_tax`; una compra creada sin decirlo parece sin IVA. Las 28 que lo dicen en producción
  son ciertas: AliExpress y cuatro compras chicas a otros dos.
- 2026-12-28 · **R-45, R-94 y R-102: un trabajo podía decir dos estados.** Está escrito dos veces, el elegido (`status_id`) y
  su código en texto (`status`), y nada exigía que calzaran: cinco no calzaban, entre ellos una garantía entregada en marzo que
  el texto daba por terminada. Ahora el texto sale del elegido en la base, antes que cualquier otra regla de la tabla
  (`trg_a_job_has_one_status`, `20261228060000`); quien escribe sólo el texto mueve también el elegido. Los cinco se
  igualaron con los disparadores dormidos: despiertos partían un plazo de garantía o confirmaban una factura.
- 2026-12-26 · **R-211: a quien ya había dejado su reseña en Google se le volvía a pedir.** El pedido automático sólo miraba
  si se le pidió en el año, y de las 51 reseñas se guardaban las cinco últimas, sin decir de quién eran. Ahora
  `google_reviews` guarda cada una con su cliente (29 de 51 reconocidas por la base) y a él no se le pide más; sale en su
  ficha, en la lista de clientes y en el chat ([contrato](../architecture/avisos-del-taller.md)). **Lo que se encontró de
  paso:** la hora no identifica a nadie. Una reseña llegó ocho minutos después de que otro cliente leyera su pedido.
- 2026-12-26 · **R-201 y R-202: no eran fallas.** Los ajustes que se hacen a mano en una nómina, en las horas o en el valor hora, son a
  propósito (dueño). Que difieran de las marcas o de la ficha no es un hallazgo: no se reporta ni se ofrece corregir. Donde
  hay nómina guardada, sus cifras mandan.
- 2026-12-26 · **R-210: a la página web no le llegaban avisos con ella cerrada, y los del teléfono no miraban la hora.** Un
  iPhone usa el ERP desde la pantalla de inicio y quedaba sin nada. Ahora recibe Web Push directo, sin Firebase
  (`docs/NOTIFICATION_IMPLEMENTATION.md`). A quién le suena y cuándo tiene un solo dueño, `notice_devices_v1`: quien no
  lleva la contabilidad, sólo con el taller abierto. **Lo que se encontró de paso:** un teléfono seguía sonando para todas
  las cuentas que alguna vez entraron en él, y tras cerrar la sesión; ahora suena para la última, o para ninguna. Probado
  con un aviso real a un navegador vacío; en un iPhone de verdad lo confirma el aviso «Avisos activados».
- 2026-12-26 · **R-208: en la página web del ERP se caían cosas que el Mac y Android no notan.** Nadie la usaba a diario, y
  se vio al darle cuenta a un mecánico con iPhone. (1) El asistente mostraba «Algo salió mal»: la web se compilaba sin
  `SUPABASE_PUBLISHABLE_KEY` y su cliente la exige al armarse; ahora `SupabaseConfig.publishableKey` cae en la llave pública de
  siempre y ninguna compilación sale sin una. (2) Bajar una factura o una compra en PDF fallaba: cuatro pantallas preguntaban
  por el sistema con `Platform`, que en la web no existe; van todas por `saveOrSharePdf`. (3) Una página que quedaba abierta
  seguía en la versión vieja: `WebUpdatePrompt` compara su commit con `/release.json` y se recarga sola al volver, si no hay
  nada a medias. (4) El primer cuadro del ERP salía con el tema de la pantalla de carga, sin sus colores. Guardia:
  `test/unit/web_page_contract_test.dart`.
- 2026-12-26 · **R-209: los permisos de «Usuarios y roles» valen en toda la app y en la base.** La base decide
  (`20261226180000_each_account_reaches_its_permissions.sql`) y la app deja de ofrecer lo que llegaría vacío, con un solo dueño
  (`lib/shared/access/erp_access.dart`) para menú, buscador, paneles, Configuración y rutas. Un permiso o una ruta nueva se
  agrega en los dos lados: `test/unit/erp_access_test.dart` compara los avisos con la función de la base.
- 2026-12-26 · **R-206: el ERP decidía por su cuenta qué vende la tienda, en dos lugares.** El Catálogo sólo miraba el stock:
  153 productos que se compran con el plazo del proveedor salían «Agotado», y ocho categorías publicadas (Cascos, Horquillas,
  Bicicletas…) contaban cero. El editor del sitio sólo miraba el interruptor «Vender en la web»: daba por visibles 215 que la
  regla no deja vender. → `20261226060000`: `catalog_web_states_internal_v1` es la dueña del estado y los dos le preguntan.
  Comprobado en producción: la tienda lista 408 productos y el Catálogo da por vendidos los mismos 408.
- 2026-12-25 · **R-200: quien dejaba de estar «Activo» a mitad de semana desaparecía de su nómina.** El borrador y el resumen
  de Asistencias partían sólo de las fichas activas; en la última semana de quien se va, sus horas no entraban y nada lo decía.
  → `20261225140000`: entran las activas y las que tengan horas cerradas en la semana. Ensayado con 22 semanas reales: las 88
  filas de antes quedan iguales y vuelven 4, todas de semanas que sí se habían pagado.
- 2026-12-25 · **R-202: una hora mal escrita en la nómina no se notaba.** Se escriben a mano sobre las marcadas y nada
  mostraba la diferencia: en la semana del 14 al 20, 7 anotadas y 8,27 marcadas. → Junto a las horas, «Marcadas 8,27 h» cuando
  difieren más de media hora (en 18 semanas pagadas nadie pasó de ahí: es el redondeo del taller), y en el borrador «Usar 8,27
  marcadas». Avisa y no detiene nada.
- 2026-12-25 · **R-205: ninguna página de Configuración salía en el buscador, y el asistente no sabía dónde está ninguna
  pantalla.** La lista vivía dentro de la pantalla de Configuración. Con «horario», además, el servidor «corregía» a los
  clientes que se llaman Horacio: no conoce el menú, y así tapaba cualquier pantalla cuyo nombre se parezca al de alguien. El
  asistente leía la base para contestar dónde se cambia algo y terminaba en «no pude confirmar en qué menú está». → Una sola
  lista (`kSettingsSections`); el nombre de una pantalla no se corrige; y el menú entero viaja al asistente en
  `erp_screens.ts`, que sale de la app y no deja pasar un cambio de nombre sin rehacerse.
- 2026-12-25 · **R-204: el permiso de Instagram y Messenger vencía cada 60 días y nadie lo renovaba.** `meta-oauth` guardaba
  sólo la llave de cada página, y Meta renueva la del negocio, de la que nacen. → `20261225130000`: al conectar queda en
  Vault, una pasada diaria la renueva cuando le quedan menos de 45 días y la campana avisa quince días antes de que algo venza.
  La conexión de hoy es anterior y no la tiene: se conecta una vez más, antes del 2027-01-08 22:32 de Chile. Falta ver la
  primera renovación real, quince días después de eso.
- 2026-12-25 · **R-203: lo que se respondía en Instagram desde el celular no aparecía en el ERP.** Meta avisa cada respuesta
  con un eco y sólo se unía a un mensaje si había salido del ERP: 15 de 35 en 45 días quedaron sin mensaje, el chat decía que
  nadie había contestado y de noche Claude podía contestar otra vez. → `20261225120000`: el eco crea el mensaje, firmado por el
  taller, y el chat queda leído. Se recuperaron 8; las que tienen mensajes después no, porque el chat se ordena por llegada y
  habrían quedado al final.
- 2026-12-25 · **Mandaba Google el horario del local, y «Guardar» lo habría cerrado entero.** La lectura diaria de la ficha
  escribía su horario sobre el del ERP y la pantalla decía «Ajuste manual»; además guardaba una forma que la base no lee:
  de 39 horas abiertas por semana a ninguna para los recordatorios y las métricas. El botón que lo publicaba nunca se usó, e
  Instagram decía otra hora desde octubre. → `20261225090000` y `20261225110000`: una sola forma (la convierte un disparador),
  manda el ERP, se publica solo y avisa si otro lugar cambia
  ([horario de atención](../wiki/sitio-web/paginas/horario-de-atencion.md)).
- 2026-12-25 · **La fecha de «Recibir» se salía de la fila en un celular.** Con «viernes 25 de diciembre» faltaban 7 px en
  412 de ancho. La prueba cayó sólo en GitHub, donde ya era 25 y en el Mac todavía 24: una prueba que falla sólo allá se
  corre primero con `TZ=UTC`. → La fecha se achica hasta caber.
- 2026-12-25 · **Dos pruebas de los avisos por WhatsApp suponían que la máquina iba rápido.** Daban una vuelta de reloj al
  trabajo que sigue después de contestar. → Esperan lo que la función entregó a `waitUntil`.
- 2026-12-25 · **Editar a un trabajador reescribía su ficha entera.** 5 de las 6 fichas figuran creadas después
  de su primera asistencia, y un dato vaciado volvía a aparecer. → `Employee.changesFrom`: viaja sólo lo que cambió, y lo vacío
  viaja vacío. Las fechas perdidas no se recuperan.
- 2026-12-25 · **La copia de las pruebas de la base partía con un secreto, y tres pruebas fallaban en feriado.** Una
  migración crea el suyo (`20261224120000`) y las siete pruebas que toman una bóveda con algo por producción se negaban a
  correr; `shape_suite.py` la vacía después de aplicar. Las otras tres suponían que hoy el taller abre.

- 2026-12-24 · **La app entraba con la llave pública de 2025.** Mac, Windows, Android, la web, el widget y el generador de la
  tienda la sacaban del mismo `SupabaseConfig.anonKey`; ahora es la vigente (`sb_publishable_…`), la que ya usaban la tienda
  y las funciones. El widget la guarda al conectarse, así que se conecta de nuevo cuando la de la app cambia. El aviso del
  catálogo de WhatsApp firma lo que pide en vez de presentarse con una llave (`20261224120000`).
- 2026-12-24 · **La clave de un portal de proveedor se guardaba dos veces.** Desde agosto iba a la bóveda y también a
  `suppliers.portal_password`, que ninguna app leía; guardar una clave la volvía a copiar y un disparador igualaba las dos.
  `20261224130000` compara cada clave con la de la bóveda y retira la columna, el disparador y las funciones del traspaso
  (paso 6 de `supplier-relationship-domain.md` §5). En producción, las 13 credenciales quedaron idénticas.
- 2026-12-24 · **Una función creía el rol que traía escrito el token.** `whatsapp-template-manager` abría una puerta de servidor
  si el token decía `service_role`, y nadie la usaba: en 24 horas, todas las llamadas eran de personas con sesión. Ahora sólo
  entra quien Auth confirma, con el taller y el rol de su perfil. `test/unit/edge_function_caller_contract_test.dart` no deja
  que otra función lo vuelva a hacer.
- 2026-12-24 · **La tabla de trabajos se enteraba a medias de lo que cambiaba en otro equipo.** El aviso de la base releía la
  fila, no lo que sigue en ella (`mechanic_job_next_steps_v1`, que sólo se leía en la carga entera). Con el estado nuevo y el
  plan viejo la fila perdía «Sigue» y no lo recuperaba: reproducido moviendo un trabajo de prueba desde afuera con la tabla
  abierta, sin botón a los 8 segundos; con el arreglo, a los 3 ya tiene el que corresponde. La recepción firmada seguía «sin
  aceptar» porque aceptar no toca la fila. Ahora el aviso trae también el plan y, si espera el sí, las versiones del
  presupuesto; `BikeshopService` escucha las aceptaciones. Una lectura que partió antes ya no pisa a otra más nueva. Sin una
  pantalla que lo muestre no se lee nada.
- 2026-12-24 · **La firma desde el WhatsApp se perdía entera.** Al firmar, `sign_job_reception_by_link_v1` marcaba el
  mensaje como respondido, y `guard_whatsapp_outbox_message_v1` rechaza a quien no sea el servidor: la tienda llama como
  `anon`. Sólo pasaba quien antes había tocado «Acepto las condiciones», que fue como se probó. La encontró el dueño con su
  recepción de prueba, diez horas después de publicarla; ningún cliente alcanzó a pasar. La prueba de la base no llevaba el
  rol en `request.jwt.claims` y por eso no lo vio: ahora lo lleva y sin el arreglo falla igual que en producción. La guardia
  deja pasar esa marca sólo si la firma está guardada, y la firma ya no depende de lo que sigue (`20261224110000`). La
  página le echaba la culpa a la conexión del cliente: ahora distingue, y el servidor anota qué función falló.
- 2026-12-24 · **La lista de pedidos web decía «Esperando transferencia» de un pedido que nadie había confirmado.** Qué
  le falta a un pedido vivía dentro de la consulta de «Hoy», y las demás pantallas lo deducían del `status`, que nace
  `confirmed`. WEB-26-00027 estuvo más de un día así, con «Por atender» en cero, y el dueño creyó que ya estaba. Además,
  contar el estante y confirmar eran dos pasos: se hizo el primero y nadie volvió. → Una regla con nombre
  (`online_transfer_waits_internal`, `20261224070000`) que preguntan Hoy, la lista, el resumen del sitio, el chat y el
  asistente, y «Guardar y confirmar» cuando lo contado es lo único que lleva el pedido.
- 2026-12-24 · **El asistente y el correo tenían su propia versión de algo que otra parte ya sabía.** «Requiere
  respuesta» del asistente era el último mensaje (20 chats; «Hoy», 3), y el correo pedía registrar 10 transferencias ya
  conciliadas en el banco. → El asistente le pregunta a la regla de «Hoy» (`20261224061000`) y el correo a la
  conciliación (`20261224060000`).
- 2026-12-23 · **Las fichas técnicas no contestaban si algo calza (R-189).** Un cliente preguntó si un adaptador era IS
  y la ficha no lo decía. Eran 901 campos en 107 fichas; 377 no se habían llenado nunca, 540 no los leía nada, y 120 de
  150 tablas estaban vacías. → Cada ficha quedó corta, con lo que decide primero y en palabras de acá (`20261223520000`,
  `20261223600000`): de 1.399 campos a 731, 354 datos escondidos volvieron a su lugar y 1.344 valores viejos quedaron en
  `spec_facts_archive`. Claude la llena al crear el producto con el nombre y la foto (`20261223530000`): de los datos de
  que estaba seguro, 123 de 129 eran iguales a los nuestros y 3 chocaban de verdad. Leyó los 1.312 productos que
  tenían algo por llenar y escribió 2.582 datos: lo que decide pasó de 44 % a 79 % lleno en los que están en stock, y a
  80 % en los demás. **Lo que apareció solo:** dos llantas vendidas como 27,5 con la etiqueta 622 en la
  foto, ejes de motor con otra medida que la del nombre, y «para apernar» leído al revés en seis cambios
  (`20261223590000`). Lo que hay que medir quedó en «Mirar en la bodega». **La lección:** una ficha larga no es una ficha
  completa; un campo entra si alguien lo lee para decidir algo.
- 2026-12-23 · **La prueba de permisos quedó en rojo (R-192).** El widget del teléfono sumó dos funciones que también
  podía llamar cualquier sesión del ERP. → Ahora sólo entran con la llave de ese teléfono (`20261224035000`), y las dos
  están en la lista revisada de `auth_tenant_provisioning_hardening.sql`: 364 de 364. **La lección:** una función pública nueva se anota en esa lista en
  el mismo commit; si no, la prueba queda en rojo y se aprende a no mirarla.
- 2026-12-23 · **El widget del teléfono vivía de la app abierta.** Las cifras las armaba la app y se las pasaba: con
  ella cerrada, una venta no llegaba nunca. → Las pide él a la base con una llave propia de ese teléfono y la base le
  avisa apenas se mueve plata (`20261223500000`, `FinanceWidgetFeed.kt`); en un Android 16 con la app cerrada, 2
  segundos. **La lección:** lo que se ve fuera de la app no puede depender de que la app esté abierta.
- 2026-12-23 · **El panel del producto leía una columna vacía.** Él y la venta rápida mostraban
  `products.specifications`, vacía en los 1.815 productos activos; la ficha de verdad vive en `spec_facts` y sólo la
  veían la tienda y el editor. → Un solo lector para todos (`product_sheet_rows_internal_v1`, `20261223510000`), con
  la misma salida para la tienda en 260 de 260 productos comparados. **Queda:** la columna, que ya no la lee nadie.
- 2026-12-23 · **Las listas subían solas y los meses de un calendario corrían hacia atrás.** Lo contó el taller.
  Un clic de más de 100 ms dejaba la lista subiendo a unos 500 px por segundo hasta perder un quinto de lo bajado
  (de 16.023 a 13.066), y cada texto que cambiaba en la página la hacía partir de nuevo; un calendario retrocedía
  más de un mes por segundo. Flutter suma lo desplazado con el zoom de la ventana y lo resta sin él, y el ERP va al
  80 % y deja marcar texto con el mouse desde el 14-nov: 39 días en todas las listas, calendarios y menús largos del
  computador. Su versión estable y la de desarrollo hacen la misma cuenta. → Cada lista lleva su propio contenedor
  (`lib/shared/widgets/scroll_selection.dart`), y con eso también se marca el texto que uno toca lejos del comienzo.
  Pasa 50 de las 53 pruebas de Flutter para listas al 100 % y al 80 % (las otras tres son las asas para el dedo); el
  suyo, al 80 %, 46. **De paso:** abrir un producto del catálogo, o una opción de Compras, armaba la lista de nuevo
  y la devolvía al principio; ahora no cambia de lugar en el árbol. **La lección:** ninguna prueba ni captura la
  mostró porque el clic automático dura 40 ms y es de un dedo. Lo que se usa con mouse se prueba con uno, apretado
  como una persona (`APP_CONTROL_MOUSE=1 APP_CONTROL_PRESS_MS=200`), con el zoom real y la lista desplazada.
- 2026-12-23 · **Un mensaje interno podía nacer leído.** Un chat interno nuevo dejaba a quien lo recibe con la
  lectura puesta en la hora del reloj, y un mensaje escrito en la misma operación lleva la hora en que esa operación
  partió, que es anterior. Dos mensajes estuvieron dos horas en la bandeja sin su marca de «sin leer», aunque la
  notificación sí llegó al celular. Desde la app no pasa, porque el chat y el mensaje van en dos viajes. Ahora quien
  recibe un chat nuevo parte sin lectura (`20261223430000`, `messaging_atomic_commands.sql`). **La lección:** un
  mensaje mandado por SQL se verifica como quien lo recibe (`inbox_unread_counts_internal` con su sesión); que la
  fila exista y la notificación salga no dice lo que ve.
- 2026-12-23 · **El asistente no sabía lo que el ERP estrenaba ese día.** Preguntado en la app como lo haría
  el taller: por los pedidos web aconsejó el camino de antes («si llegó la plata, confirma»), y cómo ingresar una
  bici con el celular no lo sabía. Ahora la base explica cada paso de un pedido web (`20261223420000`), y cada guía
  lleva sus renglones para el asistente, con una prueba que exige que sepa la versión publicada
  ([guías](../guides/README.md)). De paso: a toda explicación con pasos numerados le agregaba «El total sigue sin
  confirmar», porque contaba «1., 2., 3.» como cifras. **La lección:** una función nueva se termina
  preguntándole al asistente por ella.
- 2026-12-23 · **Las 1.430 pruebas de las funciones del servidor no corrían en ninguna parte.** Sólo quien se
  acordaba: la guía de compatibilidad del asistente llevaba un día detrás del wiki, con su prueba en rojo. → El
  gate de GitHub las corre (15 segundos), con las dependencias fijas de `deno.lock`. En el Mac:
  `deno test --allow-read --allow-env --frozen --node-modules-dir=none supabase/functions/`. Ese mismo día
  «Integrity check failed» botó una corrida: un servidor externo entregó una vez otro contenido. Se compara la huella
  de lo que entrega con la de `deno.lock` antes de tocar el candado; ahí eran iguales, y desde entonces GitHub las
  guarda en vez de bajarlas cada vez.
- 2026-12-23 · **Llegaba la plata y no se podía anotar porque faltaba el producto (R-161).** «Confirmar
  transferencia» de un pedido web reservaba de nuevo y, sin la unidad, se rechazaba en inglés: la plata estaba en
  el banco y en ninguna parte del ERP. Ahora el pago queda siempre y lo que falta espera como lo que se vende a
  pedido: la venta sale sola al llegar, y mientras tanto se puede devolver. **Lo que no sirve** (escrito y
  descartado): vender dejando el stock bajo cero, como en el mesón. Un pedido pagado pasa solo a «listo para
  retirar», así que al cliente le llega ese correo sin que el producto esté, y el primer conteo del estante borra
  la deuda. → `20261223410000`, `an_order_does_not_wait_for_a_click.sql`.
- 2026-12-23 · **Confirmado, y en el estante no estaba (R-187 y lo que salió al arreglarlo).** El reloj confirma
  porque el ERP cree tener de sobra, y si al buscarlo no hay, la ficha ya confirmada no dejaba contar ni
  avisarle al cliente, que tenía la cuenta para transferir. Y contar menos de lo apartado se rechazaba en inglés,
  con todas las demás filas de la tanda. Ahora el conteo se escribe siempre, suelta lo que ya no existe y el
  pedido vuelve a «Hoy». **La lección:** el piso de lo apartado protege una decisión, no un hecho; y una
  automatización que afirma algo («hay stock») necesita el camino de vuelta para cuando no era cierto. →
  `20261223380000`, `an_order_does_not_wait_for_a_click.sql`. El mismo día el reloj dejó de creerle a una ficha que
  nadie ha visto en 90 días (`20261223400000`): dos de cada tres productos de la web con dos o más unidades.
- 2026-12-23 · **Un pedido por transferencia esperaba un clic que nadie hacía (R-158).** La función estaba lista y
  apagada, y «Hoy» exigía pago previo: el dueño abrió uno del día anterior sin que nada lo dijera. Ahora el
  cliente recibe la cuenta cuando alguien confirma el stock o, tras una hora con el taller abierto, sola si
  sobra más de una unidad; lo que el reloj no puede afirmar avisa. Va primero en «Hoy» y dice qué producto
  buscar. **La lección:** encender es parte de terminar, y un paso que depende de un clic lleva su reloj. →
  `20261223330000` a `20261223360000`, [pedidos](../wiki/sitio-web/paginas/checkout-y-pedidos.md#transferencias-con-stock-confirmado).
- 2026-12-23 · **Una queja entraba como pedido y el Diagnóstico rápido no tenía nada por revisar.** «Frena poco y
  suena» no pide un repuesto: pide que lo miren. Se vio al rehacer la guía de ingreso con el ejemplo de verdad;
  15 de unos 620 pedidos en 400 días. → `20261223320000`, `quick_review_tasks.sql`.
- 2026-12-22 · **El pedido estaba escrito dos veces y el trabajo mostraba el viejo (R-184).** El pedido, el
  diagnóstico escrito, lo hecho y las notas van en el trabajo y en su bici. El formulario escribe los dos;
  la tabla de trabajos y «Recibir», sólo el trabajo, y el formulario muestra la bici: 57 de 613 trabajos
  tenían ahí un pedido viejo o ninguno, y 9 de los 19 recibidos desde el 15-dic abrían con «Solicitud del
  cliente» vacía. Se vio al abrir un trabajo real para probar otra cosa. → Lo mantiene la base
  (`20261223200000`), también para una app vieja, y quedaron al día 132 bicis sin borrar ningún texto.
- 2026-12-22 · **Una rueda ya centrada podía seguir «Descentrada» en la memoria de la bici.** Dos
  campos contestan esa pregunta (la llanta y los rayos), y `bike_findings_internal` tomaba uno con un
  `distinct on` sin orden: lo elegía el plan de la consulta. Agregar una fila a la lista bastó para que
  eligiera el otro, y lo vio la prueba de la memoria, no la del cambio. → Con orden escrito
  (`20261223180000`); las 1.432 anotaciones reales quedaron idénticas.
- 2026-12-22 · **La memoria de la bici decía cosas que no eran (R-173).** La app la armaba al
  guardar cada trabajo y la dejaba escrita en cuatro tablas: decidía qué era un repuesto por su
  nombre (de unas 740 piezas puestas había 180), ponía «Atención» porque alguien había escrito
  algo, y dependía del orden en que se guardaran los trabajos. → `bike_memory_v1` la calcula al
  abrir la bici, con la ficha de cada repuesto y la hoja de cada visita; no hay copia que se
  atrase (20261222232000 y 20261222233000). Quedaron 735 piezas en 341 bicis, y 26 sistemas
  críticos y 96 en atención, todos con su motivo. **Falta retirar** `bike_component_lifecycles`,
  `bike_system_states`, `bike_interventions`, `bike_observations`, `apply_job_bike_memory_v1` y su
  disparador de lo rechazado, cuando ningún equipo tenga una versión anterior a la 1.4.0.
- 2026-12-22 · **Lo que leía la foto no se podía confirmar ni cambiar (R-174).** Neumáticos,
  horquilla, cambio, bielas y piñón quedaban «· Foto» para siempre: no tenían dónde decir «sí» ni
  «no, son Maxxis». → «Confirmar» y un lápiz al recibir la bici, en el celular y en «Editar»
  (20261222234000). Lo confirmado vale hasta que el taller cambie esa pieza; el modelo del
  catálogo no se toca. En la misma vuelta, «Guardar» dejó de exigir transmisión, núcleo y motor.
- 2026-12-22 · **El mapa de la bici cortaba sus rótulos a mitad de palabra (R-176).** «Rued a tra
  sera», en un panel de 320 px: al rótulo le tocaba lo que quedara hasta el borde. →
  `BikeSystemController` mide la palabra más larga; si no cabe al lado del punto, el rótulo va en
  su lugar y se corre lo justo para no tapar a otro. La prueba mira los once dibujos en cuatro
  tamaños, con la letra de verdad.
- 2026-12-22 · **«Configurar» anotaba mediciones que nadie hizo (R-168).** Marcar «cadena gastada»
  escribía 60 % y «reemplazar», 85 %: 22 de los 48 desgastes guardados eran inventados. → La
  apreciación y la medición son dos datos (`chain_wear_band` y `chain_wear_percent`,
  20261222230000). Con todos los equipos en la 1.11.0 o más, el 2026-12-23 se corrigieron 21, cada una con lo
  que decía su propia nota; la que falta está en un presupuesto rechazado, que no se toca.
- 2026-12-22 · **La memoria podía dar por puesto un repuesto pendiente (R-169).** → La ficha y la
  memoria le preguntan a la misma función, `job_part_left_pending_v1` (20261222231000).
- 2026-12-22 · **La publicación creyó que no había salido nada en dos días (R-171).** La
  1.2.0 no se preparó: el listado de corridas de GitHub, pedido con filtros, contestó como
  si la última publicación de Android fuera la del 20-dic, así que 28 cambios ya publicados
  volvían a contar como nuevos. Quince minutos después contestaba bien. La documentación no
  dice por qué. → `listAndroidRuns` pregunta con y sin filtros y manda la más nueva.
- 2026-12-22 · **280 de 590 bicis tenían su marca y su modelo sólo como texto (R-172).**
  Venían de antes de abril; desde entonces el formulario exige elegirlos de la lista. Con la
  foto volvía a pasar: un modelo que el taller no tenía quedaba sin enlace. → La base enlaza
  y agrega lo que falte, para todo el que guarda una bici (20261222220000). Las 258 que
  calzaban exactas se enlazaron ese día; las otras son ruedas sueltas con la marca
  «----------».
- 2026-12-22 · **«Hoy» se releía con reloj, de día y de noche (R-152).** De 23 a 70
  lecturas por hora, también con el taller cerrado, a unos 900 ms cada una. → La app relee
  cuando llega el aviso de lo que la mueve, con un tope por minuto, y no lee sin uso
  (1.0.146): en 48 horas, un lunes incluido, fueron unas 10 por hora. La base se dejó como
  está: el borrador que la acorta ahorraba 100 de 722 ms a cambio de 560 líneas que copian
  las reglas de los trabajos, y toda la base trabaja el 2,3 % del tiempo. Se retoma si
  `agent_today_v1` pasa de 1,5 s de media en `pg_stat_statements`.
- 2026-12-22 · **La publicación de Android dependía de que Maven contestara ese minuto
  (R-166).** La 1.0.151 cayó antes de compilar: Maven Central le respondió 429 a GitHub al
  bajar Kotlin. La copia que evita esa descarga se había perdido entre dos publicaciones: el
  repositorio guardaba 12,7 GB de copias y GitHub bota las menos usadas sobre los 10. La de
  Gradle era la más pesada, 3,4 GB, y tres cuartos son `transforms`, que se rearman solos. →
  Se guarda sólo `modules-2`, lo que de verdad se baja, y `publish_android_workflow.mjs`
  repite la misma corrida una vez si la falla fue una descarga (nunca si fue del código). El
  tamaño se mira con `gh api repos/<repo>/actions/cache/usage`. Medido tras la 1.0.153: la de
  Gradle bajó de 3,4 a 2,1 GB, pero el total quedó en 9,9 GB, pegado al tope. Falta sacar una
  copia que se guarda dos veces: `flutter-action` con `cache: true` ya guarda los paquetes de
  Dart, y cada flujo los vuelve a guardar en `~/.pub-cache` (unos 200 MB por sistema).
- 2026-12-22 · **En la ficha de una bici, una foto sola no se podía guardar.** La barra de
  guardar contaba los campos escritos y sólo se redibujaba con ellos: una foto que no agregaba
  datos dejaba «Guardar» apagado, y las fotos quedaban sin bici, sin su imagen de catálogo. Lo
  mismo si lo leído eran observaciones. Salió en la 1.0.151 y lo encontró la prueba de
  «Seguir en el celular», donde la foto llega después que los datos. → La foto cuenta como un
  cambio y la barra escucha a las fotos (`_bikeChanges`, `bike_record_panel.dart`).
- 2026-12-22 · **El modelo de Claude estaba escrito en siete lugares, y el tope se sabía
  cuando ya se había acabado (R-164).** Pasar a uno nuevo era tocar secretos y constantes a
  mano, sin saber si contestaba mejor. El único aviso de plata (`claude_stop_notify`) salía
  con Claude ya detenido, y el medidor sólo se ponía ámbar al 80 %: el 21 quedaban US$10,66 a
  US$2,08 al día y nadie lo dijo. Y la app pedía la lista de modelos una vez por sesión: una
  que quedaba abierta por días seguía nombrando el anterior. → `claude_model_routes` dice el
  modelo de cada función y guarda el anterior; el vigilante examina cada modelo nuevo con
  respuestas que la base sabe en ese momento, cambia el que pasa y vuelve solo si falla en uso
  real (`20261222070000`). La base calcula a diario hasta cuándo alcanza y avisa a los siete
  días y a los dos. La lista se vuelve a pedir cada 15 minutos. Contrato:
  `docs/architecture/claude-en-la-operacion.md`, «El modelo de cada función».
- 2026-12-22 · **El asistente agregaba una herramienta a mitad de una respuesta.** Después de
  buscar en internet sumaba a `tools` la herramienta de cierre: cambiaba el principio de la
  conversación, que se volvía a cobrar entera como nueva, y los modelos 5.6 rechazan ese cambio
  (400) en toda cuenta. → La herramienta va declarada desde la primera vuelta y el servidor
  dice con un mensaje cuándo usarla (`runtime.ts`). Lo que cambia en una conversación se
  agrega al final; `system`, `tools` y lo ya dicho no se tocan.
- 2026-12-21 · **«Guardando… La conexión está lenta» mientras una IA leía una foto (R-163).**
  El aviso cuenta todo lo que no es lectura, y una función del borde demora lo suyo: de 10 a 150
  segundos con la conexión perfecta. → Las funciones ya no cuentan como guardado lento
  (`resilient_http_client.dart`). Alcanza a todas: también a la lectura de facturas y a los
  textos con IA. Las fotos de un ingreso tampoco van a «Sin guardar»: son seis y su ficha ofrece
  reintentar.
- 2026-12-21 · **Lo que el taller le puso a una bici no servía para encontrarla (R-160).**
  `apply_job_installed_bike_facts_internal` sólo aprende de las líneas donde el mecánico marcó
  la rueda: 39 de 1.016. El resto lo sabía el trabajo y no la ficha, y el buscador sólo lo
  hallaba si además estaba escrito en el pedido o el diagnóstico. → `bike_job_parts_v1` lee los
  repuestos y servicios de cada trabajo (1.946 nombres, 117 kB) y el buscador los usa cuando lo
  demás no calza, con menos peso y diciendo en qué trabajo. Un repuesto no describe la bici: su
  color, su material y su tipo no cuentan. Un piñón dice las velocidades; una cadena no, porque
  92 de 107 son de 6 a 8. Medido en producción sobre las 589 bicis, contando lo que ya decía el
  texto de los trabajos: «tubeless» pasa de 3 a 12, «rotor» de 2 a 7, «francesa» de 0 a 17 y
  «cassette» de 11 a 20; «trek negra», «aro 20» y «ruta» quedan iguales. La ficha no se escribe:
  ahí sólo va lo confirmado. El aro no necesitó regla: 2 contradicciones y 8 sin aro en 13
  meses, corregidas.
- 2026-12-21 · **Lo supuesto se guardaba como sabido: 528 de 590 bicis decían «MTB
  hardtail» (R-159).** El formulario abría con ese tipo puesto desde el 20 de abril y dejaba
  guardar con lo mínimo; 171 fichas más quedaron así en un mismo segundo del 14 de abril. El
  tipo, a su vez, escribía la suspensión en los valores de la ficha, donde el Master Schema
  sólo admite lo confirmado. Había ruteras, fixies, bicis de niño aro 20 y 19 ruedas, sillas de
  ruedas y un scooter, todos con silueta de bici grande. → El tipo no viene puesto. `bikeTypeDoubt` compara cada
  ficha consigo misma (tipo contra nombre y aro) y propone el arreglo en un toque; al cambiar
  el tipo se va lo que se supuso desde el anterior. Corregidos en producción 148 tipos, 26 aros
  y 62 suspensiones, y 180 aros escritos de 24 formas, ahora 12. La regla marca hoy 0 de 589.
  Antes la revisión era una lista cerrada de 63 huellas: no veía la bici de mañana. Contrato:
  `BIKE_WORKSHOP_MASTER_SCHEMA.md` §3.3 y §4.3.
- 2026-12-21 · **La ruta de Correo leía la vista antes de que el menú cargara
  la preferencia.** Al abrir en frío, una de las dos elecciones quedaba
  ignorada según cuál fuera el valor inicial. Con Normal como valor inicial,
  un aviso se desviaba a la bandeja aunque se hubiera guardado Inteligente.
  `mailModeRedirect` espera la misma lectura del menú. Ambas elecciones se
  conservan en `mail_mode_switch_test.dart`.
- 2026-12-21 · **Trabajos clasificaba el encabezado por documento y las filas
  por fase y aprobación.** Con nueve trabajos, el encabezado sumaba $187.000
  de $327.000 y ocultaba «Por cobrar» si no había pagos. El teléfono incluía
  un borrador aprobado en los $187.000 por cobrar. Ambos leen ahora las mismas
  filas de `JobTotalSummary` con `JobListTotals`. La prueba de los nueve casos
  separa $169.000 por cobrar, $148.000 aprobados y $10.000 de presupuesto.
- 2026-12-21 · **El stock parado se decidía en dos lugares, y las listas volvieron a contar las
  facturas enviadas.** La inspección de Inventario encontró 256 fichas paradas en el resultado
  del negocio y 249 en la memoria del negocio, que daba por venta una devolución al proveedor o
  un ajuste. Y las listas de Facturas y de Clientes, movidas al servidor el 12-20, mostraban 16
  facturas por cobrar con 12 en el libro: copiaron la regla de la app, cuyo arreglo del 12-18
  seguía sin publicar. → `idle_stock_internal` (`20261221030000`), las listas con lo asentado
  (`20261221031000`) y una guardia en `deploy_invariants.sql` contra una lectura que junte
  «enviada» con lo asentado. Detalle en `INSPECCION_DEL_ERP.md`, 2026-12-21.
- 2026-12-20 · **El banco se conciliaba sólo si alguien abría la app (R-150).** La cartola
  llega al correo, pero leerla, decidir y aplicar vivían en la pantalla: 1.096 movimientos en
  14 meses, todos a mano. Debajo había cuatro cosas mal hechas:
  - elegir dependía del orden de la lista de candidatos, sin decir nunca «hay otra posible»;
  - nada se podía deshacer: un cierre malo se arreglaba escribiendo en la base;
  - con varios archivos a la vez, un movimiento repetido se guardaba en uno solo y la otra
    cartola quedaba incompleta;
  - la primera función de aplicar (`apply_bank_reconciliation_v1`) seguía abierta a la app,
    sin ningún llamador, y borraba decisiones.
  → `20261220130000` y la función `bank-autopilot`: un solo motor en Dart, el mismo para la
  app y el servidor, que cierra lo que tiene una única respuesta, pregunta lo demás en «Hoy»
  y se deshace con reversos. Se probó repasando los 1.096 movimientos con lo que se sabía en
  cada momento: ningún cierre equivocado. Ese repaso solo no bastaba: la primera versión lo
  pasó y fallaba al esconderle la operación verdadera (8 de 1.468) o un 40 % al azar. En
  producción, con `rollback`, reabrir 120 movimientos y dejarlo cerrar dejó cada cuenta igual
  al peso, salvo lo que preguntó. Contrato: `bank-reconciliation-contract.md`.
- 2026-12-20 · **Una cuenta con `1 << 40` vale cero en JavaScript (R-151).** Los pesos del
  emparejador del banco y sus topes (`1 << 62`) se escribieron para la app nativa. En la
  versión web del ERP, y en cualquier Dart compilado a JavaScript, un corrimiento de 32 o más
  da cero y el bucle podía no terminar. Lo destapó compilar el motor para el servidor. → Los
  pesos son constantes dentro del entero exacto que comparten los dos, y `bank_engine_test`
  falla si una fuente del motor vuelve a correr 31 bits o más, o usa un entero mayor.
- 2026-12-20 · **El último día de la ventana, el banco cerraba con la venta de otro
  (R-156).** Dos movimientos del mismo monto en días seguidos se frenan entre sí. La mirada
  ve 120 días: al cumplirlos, el más antiguo salía un día antes y el otro quedaba como el
  único posible. Estuvo a la vista en el primer examen («2 distintos, conocidos») y se dio
  por bueno; lo destapó rehacerlo con la herramienta ya ordenada y mirar la fecha de cada
  cierre. Nunca llegó a los libros: el banco estaba en sombra. → `20261220163000`: los
  abiertos de los 57 días anteriores siguen compitiendo, retenidos. Son 57 y no 12 porque
  la distancia entre rivales se mide desde la operación, que puede ser 45 días anterior al
  movimiento. El examen quedó en `tool/bank_engine/exam.dart`, con 0 operaciones
  equivocadas en sus tres pruebas.
- 2026-12-20 · **Un respaldo hecho desde el ERP no cabía en la base, y recuperar tampoco
  alcanzaba (R-146).** Lo destapó un ensayo mío de R-129: llamó dos veces a la captura y la
  base se reinició (domingo 01:45, unos seis segundos, seis pedidos de la tienda con error,
  nada perdido). `create_backup` armaba 75 tablas en un solo `jsonb`. Medido en la copia
  local con un taller inventado del mismo tamaño (43 MB en tablas, 67 en JSON), pedía 953 MB
  y la máquina tiene 904: el botón solo la botaba. El último respaldo es del 2025-12-09 y
  nadie lo había vuelto a apretar; ése ya no se puede recuperar, porque le faltan columnas.
  → `20261220092417`: cada tabla va en su fila de `database_backup_parts`, todas en una
  sentencia y desde la misma foto: 245 MB en total, 116 propios. La lista de respaldos traía
  además el contenido de todos para dibujarse; ahora no, y «Descargar» baja de a una tabla.
  → `20261220094105`: la consulta previa tardaba 15 segundos y la app corta a los 8. El motor
  convertía y volvía a armar en cada llave foránea las 31.266 filas que ya existían, que nunca
  se escriben. Ahora de ésas sólo mira la identidad. En producción, con `rollback`: crear
  3,8 s, consultar 2,1 s, y los informes de las 41 tablas son iguales a los del motor
  anterior. Un respaldo de antes se lee como siempre.
- 2026-12-20 · **Dos suites a la vez botaron el Mac, y la falla llegó a `main` (R-155).** La
  regla mandaba correr la suite completa en el Mac antes de preparar, y cada sesión la
  seguía sin saber de la otra. Con 16 GB, dos suites, la app de prueba, Colima, Gradle y
  cinco servidores de desarrollo olvidados llevaron el intercambio a 21 GB y el disco a
  110 MB. La corrida murió, se empujó sin su resultado y una línea frenó en `main` la web,
  la tienda, Mac y Windows.
  → `gate_candidate.sh` prueba el commit en GitHub antes de mover `main`: 7 minutos contra
  12 y sin cargar el equipo. El servidor local de la tienda se cierra solo a las 8 horas.
  La idea de una etiqueta que no despliega es de GPT. Se descartó un turno entre sesiones:
  sólo sirve si todos los proyectos lo respetan, y sin suites locales casi no hay qué
  turnar. De paso, la preparación refresca sola la huella de `pubspec.yaml` en un registro
  sin publicar, que la había detenido dos veces.
- 2026-12-20 · **Un texto más largo dejaba al asistente sin la lectura entera (R-154).**
  El asistente acepta 512 bytes por campo. El detalle de una necesidad sumó la
  medida que manda y las fichas, llegó a 865 y cada pregunta puntual de compras
  (pastillas, frenos, cámaras) terminó en «la herramienta falló», cuatro veces
  en una hora. La base tenía su prueba y el asistente la suya, y ninguna pasaba
  lo que entrega una por la otra. → El detalle tiene su propio tope y uno
  desmedido se corta en una frase completa (`stock_needs_read_test.ts`). Se
  encontró pasando once respuestas reales por el mismo validador. Al agregar
  texto a una lectura del asistente se prueba así antes de desplegar, y
  `assistant_tool_receipts` con `status='failed'` dice si algo quedó mudo.
- 2026-12-20 · **El pedido se perdía al salir de la pantalla (R-153).**
  Las cantidades vivían en cada controlador. Dos personas no podían ver
  la misma decisión. `20261220142000` separa la propuesta viva del total
  elegido. Una revisión por línea evita que un segundo guardado pise el
  primero. La señal privada del carro actualiza las cantidades y conserva
  el detalle del pronóstico si sigue vigente. Al recargarlo por cada aviso
  una fila abierta pasaba de una a dos lecturas en las pruebas.
  **Identidad y medida (2026-12-20).** En 15 publicaciones ya compradas
  el título acertó tres veces, eligió mal una y dejó once sin identificar.
  Un dato común como la válvula tampoco prueba el aro. Se comprueba la
  variante contra el grupo además de los campos comunes, y se separan
  las elecciones de las contradicciones. El historial requiere un destino
  único. El número regional y una etiqueta visible no son dos productos.
  En la página, un selector compuesto elegía por orden del documento,
  incluso el logo. Se verifica el encabezado y cada par de propiedades
  y se excluyen sugerencias y precios de bienvenida. Casos sintéticos en
  `test/browser/aliexpress_listing_test.cjs` y `ali_listing_advisor_test.dart`.
  **Qué se busca (2026-12-20).** La búsqueda mandaba la familia y los datos
  que deciden el calce. «Cambios 22,2 mm» era una manilla de 11 velocidades:
  la familia no nombra la pieza y la medida que la separa vive en la clave del
  agrupador. Con las 148 necesidades reales: ahora viaja la clave en palabras,
  el filtro exige esa medida y rechaza cualquiera que no venga de la ficha, y
  ninguna cayó al texto de respaldo. El lector inventaba el ancho si la
  instrucción decía que iba en pulgadas sin decir «sólo si viene».
  Ver `stock_cart.sql`, `fixtures/stock_cart_concurrent.sql` con el reloj
  local aislado y `stock_forecast_test.dart`.

- 2026-12-20 · **Un plural no encontraba su singular en las búsquedas de la base (R-149).**
  El asistente recomendó comprar luces que sobraban porque no las vio: buscó «luces», la
  función cortó «es» y la ficha dice «luz». Había cinco copias de la regla, cada una con su
  propio corte, además de la buena de la tienda. En las búsquedas de catálogo del chat con
  clientes «motores» encontraba 4 productos de 70 y «ejes» 26 de 72, medido con las
  palabras de las propias categorías. → `20261220122000`: `search_word_pattern_internal`,
  sobre la regla de la tienda, y las siete funciones la usan. La guardia es
  `a_plural_finds_its_singular.sql`: falla si una función vuelve a cortar el plural a mano.
- 2026-12-20 · **Un pico de ventas hacía pedir como si se repitiera cada mes (R-148).**
  Tomar el mayor ritmo de trimestre y año también confundía semanas sin stock con
  falta de demanda. En la simulación del taller con iguales existencias iniciales y
  caja, priorizar cada unidad por margen esperado por peso ganó en todos los topes
  ensayados. `20261220120000` separa eventos, respeta el ciclo del proveedor y
  ordena las filas por el valor de la primera unidad. El corte compara el acumulado
  con IVA contra la misma proyección del panel. La asignación unidad por unidad
  del ensayo y el orden de filas son distintos. Ver «Lo que no puede faltar» en
  `docs/architecture/hoy-stock-y-precios.md` y `supabase/tests/stock_needs.sql`.

- 2026-12-19 · **De noche, un asiento quedaba con la fecha de mañana (R-143).** La base
  trabaja en UTC y `entry_date` es una fecha: al recibir un instante tomaba el día de
  UTC. Después de las 21:00 de Chile (20:00 en invierno) la Caja de esa noche no veía lo
  recién anotado, y el último día del mes podía pasar al siguiente. Lo destapó la prueba
  de Caja al correr de noche (10 de 53). En producción eran 23 asientos en el año, ninguno
  en otro mes. Al revés, 40 gastos de nómina estaban un día **antes** que su documento,
  porque esas funciones sí fijan la hora del taller y el día venía escrito como medianoche
  UTC. → `accounting_day_internal` es el único dueño: medianoche UTC exacta es un día
  elegido en un formulario; lo demás es un instante y su día es el del taller. Las 31
  funciones que asientan la usan (migración `20261220040000`). Convertir todo a la hora del
  taller habría corrido al día anterior la mitad de los gastos (174 de 344) y 76 de 96
  pagos de compras. Los asientos que ya existen no se tocaron: los de nómina que caen en
  otro mes (3) corresponden a trabajo de ese mes. La guardia de
  `an_entry_takes_the_shop_day.sql` falla si nace una función que asienta sin la regla.
  Lo demás que saca un día de la sesión sigue en R-144.
- 2026-12-19 · **Una cita perdida seguía vigente al lado de la nueva (R-142).** Lo
  destapó el ensayo del cierre del día: un cliente que no llegó a las dos avisó a los
  17 minutos que venía el lunes, y «Hoy» siguió con la cita de las dos (el cierre iba a
  decir «no retiró su bici», dos veces). `save_chat_review_visits` sólo reemplazaba las
  citas cuya hora no había pasado, y al releer el chat pasada la hora guardaba la misma
  otra vez. → cada cita que se guarda deja sin efecto las que esa conversación dio
  antes, o en el mismo mensaje, para lo mismo; una bici distinta conserva la suya
  (migración `20261220005500`, que repara las tres que quedaron dobles; prueba
  `a_new_date_replaces_the_one_before.sql`).
- 2026-12-19 · **Buscar exigía la tilde y la frase seguida (R-141).** Cada lista
  comparaba la frase completa contra cada dato (226 comparaciones sueltas en `lib/`):
  «jose» no encontraba a «José» y «jose oxford» no encontraba nada, con 181 de 692
  trabajos de alguien con tilde. En la base era peor: sin el catálogo cargado —en un
  teléfono, casi siempre— se le pedía `ilike '%pinon%'` en siete columnas, y de 47
  piñones volvían 2, de 34 hidráulicos 2 y de 27 puños ninguno. Como algo volvía, la
  pantalla lo mostraba como si fuera todo. → una sola regla, `RowSearch`
  (`lib/shared/utils/row_search.dart`): palabras sueltas en cualquier dato de la fila,
  sin tildes; un código de cuatro dígitos o más, también sin separadores; con menos es
  una medida y «24» no encuentra un 29x2.4. Lo que busca la base lleva el mismo patrón
  (`RowSearch.patterns`, `DatabaseService.searchRows`) sobre `search_text`, el texto
  plegado de la fila (migración `20261219110000`): una consulta donde clientes hacía
  tres, 44 ms en 1.900 productos. La guardia `row_search_contract_test.dart` no deja
  crecer las comparaciones sueltas (quedan 50, clasificadas por archivo);
  `tool/benchmark_row_search.dart` mide 4 ms en 3.000 filas. Siguen con `ilike` las
  ramas sin llamada de bicicletas, paquetes y categorías, la identidad de una marca y la
  enciclopedia de bicicletas (4 filas).
- 2026-12-19 · **Los avisos tapaban los botones de abajo (R-140).** El de versión nueva
  flotaba sobre «Editar borrador» de Nóminas en Android, y el de conexión igual. →
  `WorkspacePromptScaffold`: en una pantalla táctil la página termina donde empieza el
  aviso; en el computador flota, porque un corte de internet no puede mover la tabla
  debajo del mouse. Trampa: un `bottomNavigationBar`, aunque esté vacío, le quita a todas
  las páginas la zona de gestos y deja una franja sin pintar; por eso el armazón se la
  devuelve cuando no hay avisos. Falta verlo en un Android real con una versión pendiente.
- 2026-12-18 · **Un cambio subía sin su registro de versión y frenaba la siguiente
  (R-131).** Cuatro veces (2026-10-29, 2026-12-06, 2026-12-08 y 2026-12-18, esta con
  tres commits: dos scripts de `scripts/db/` y dos comentarios de `lib/`). Lo encontraba
  `prepare_erp_update.sh` de quien publicaba después, que escribía los registros de
  cambios ajenos: unos 20 minutos en la 1.0.137. La regla existía sólo escrita en
  `RELEASES.md`. → el flujo «Release records» (`.github/workflows/release-records.yml`)
  corre en cada push a `main` `scripts/releases/check_release_records_on_main.sh`, la
  revisión de la preparación desde la base de los publicadores. En rojo nombra los
  archivos, y ningún despliegue lo espera. Probado con el `main` de esa tarde (nombra los
  cuatro archivos en 5 s) y con la 1.0.137 (pasa). Prueba:
  `scripts/releases/check_release_records_on_main.test.mjs`.
- 2026-12-18 · **Tres clases de mensaje saliente, y cada regla pide la suya (R-128).**
  R-127 separó lo escrito en el chat para el cursor de lectura; las demás reglas que
  preguntan «¿ya le contestó alguien?» usaban una lista de automatizaciones a la que le
  faltaba el ajuste del presupuesto, que contaba como respuesta una factura mandada desde
  la caja y que tomaba lo desconocido por una persona. → `20261218220000`:
  `chat_message_class_internal` (por la llave, que está desde la primera fila: `chat`,
  `automatic`, `elsewhere`; lo desconocido es `automatic`). Callar a Claude fuera de
  horario, cerrar «responder» y la espera de «Hoy» piden una respuesta escrita en el chat;
  el PDF del presupuesto y «bicicleta lista» aceptan otra pantalla. Ninguna tarea se
  cierra con un mensaje sólo encolado, tampoco por la versión del presupuesto que
  registró un aviso fallido. Claude fuera de horario mira desde el primer mensaje del
  cliente por número en sus tres pasos (Instagram llega desordenado). `20261218221000`:
  un pendiente de «responder» se mueve sólo con una respuesta en el chat. `20261218222000`:
  cada cierre guarda qué mensaje lo cerró y su clase. Diseñado con GPT y revisado dos
  veces con lo construido; encontró la versión del presupuesto encolada, la mezcla de
  horas y números, y que renombrar la evidencia habría pedido revisar 3 pendientes sin
  motivo. Medido antes: de 12 cierres por mensaje, los 12 por una respuesta del
  compositor; el ensayo no cambió ningún veredicto. Pruebas:
  `supabase/tests/three_kinds_of_outgoing_message.sql` (con la noche de Claude fuera de
  horario) y los casos nuevos de `claude_closes_what_it_opens.sql` y
  `each_pending_knows_what_moves_it.sql`. Quedan del lado del portal los adjuntos que
  `publish_messaging_attachment` escribe sin la llave del compositor: no leen el chat,
  la lectura explícita sí.
- 2026-12-18 · **Un mensaje automático marcaba el chat como leído (R-127).** La regla de
  mayo («si alguien del equipo le contesta al cliente, lo anterior deja de contar como no
  leído») decidía por el remitente, y desde noviembre los avisos del taller, la petición
  de reseña, la respuesta a un botón, la confirmación del presupuesto y la IA fuera de
  horario salen a nombre de quien atiende el trabajo. Cada uno adelantaba el cursor del
  equipo por encima de lo que el cliente había escrito, y el push silencioso de octubre
  borraba esa notificación en todos los teléfonos. En 30 días, 88 mensajes de clientes
  tuvieron como siguiente salida un mensaje automático, y 34 nunca recibieron respuesta
  de una persona. Lo destapó la prueba roja de R-126. → `20261218201000`: lee el chat
  sólo lo que sale del compositor (llave `temp-…`, que el INSERT sí trae; la etiqueta
  `source` llega después con un UPDATE de la bandeja, y el primer arreglo, que decidía
  por ella, no habría arreglado nada: lo vio GPT antes de construir). Las dos mediciones
  del mesón del mismo día usan la misma regla: 374 de 1.251 «mensajes de una persona»
  eran automáticos, y las esperas de chat contestadas mientras lo cubren bajan de 55 de
  77 a 45 de 69. Los 4 mensajes de clientes que un aviso escondió en los últimos 7 días
  volvieron a contar. Prueba: `supabase/tests/automatic_messages_do_not_read_the_chat.sql`
  (por la bandeja real) y la #44 de `messaging_access_hardening`. Lo siguió R-128 el mismo día.
- 2026-12-18 · **Los gastos de la cartola no quedaban atados a su proveedor (R-122).**
  La conciliación los creaba con el nombre de la contraparte y sin `supplier_id`: el
  arriendo de cada mes, la luz, el agua, Google. Además, cualquier cambio a un gasto
  contabilizado borraba y rehacía su asiento con número nuevo, así que atarlos a mano
  renumeraba asientos, y la traza exigía ese asiento nuevo. → `20261218192000`: la
  cartola ata el gasto al único proveedor con ese nombre (nombre, fantasía o razón
  social), nunca a un trabajador; atar el proveedor no rehace el asiento y la contraparte
  llega junta al asiento del gasto y al de sus pagos; cada atadura dice por qué
  (`expense_supplier_links`) y la traza guarda el proveedor de antes y el de después.
  Hacia atrás se ataron 32 gastos. Revisado con GPT antes de construir: encontró que la
  traza exigía rehacer el asiento y que 50 de los primeros 117 calces eran sueldos de
  trabajadores con ficha de proveedor. Ensayado contra producción: 0 asientos cambiados,
  balance por cuenta y los 13 meses de «Resultado del mes» idénticos, cuenta por pagar de
  cada gasto en cero. Prueba: `supabase/tests/an_expense_knows_its_supplier.sql`. El puente
  por nombre del buscador puede quedarse para lo que no calza; atar a mano los que no
  calzan necesita su control en la ficha del gasto.
- 2026-12-18 · **«Pata de cambio» traía postizas (R-123).** El vocabulario de la
  búsqueda (`20261024030000`) la ponía en la postiza; en Chile es el cambio trasero
  entero. Lo encontró GPT y se midió con lo cobrado: en 10 de 13 trabajos que la
  pidieron se instaló un cambio trasero, y las tiendas grandes venden así el
  RD-TZ500 y el RD-TY200. → `20261218191000`: «pata de cambio», «pata del cambio» y
  «pata de cambios» van al cambio; la postiza conserva «postiza», «pata postiza»,
  «colgador de cambio» y «fusible de cambio», y su grupo se llama «Postiza».
  Ensayado contra la tienda real antes de aplicar. Prueba:
  `supabase/tests/catalog_search_vocabulary.sql`.
- 2026-12-18 · **«Hoy» no descartaba lo que se hizo por otro lado.** La mitad de los
  pendientes escritos ya estaban hechos o no correspondían, por tres causas:
  - la revisión con IA no cerraba lo que anotó una persona aunque lo viera hecho;
  - lo que era para antes de entregar seguía después de entregar;
  - «escuchar los audios y responderle» esperaba a una persona porque el detalle
    dudaba si era un reclamo.

  → `20261218180000`: se cierra con su dato también lo de una persona (pendiente,
  sin cambios desde que se miró, nunca reabierto). El trabajo sobre una bici
  entregada se descarta, y lo que pedía el diagnóstico queda en su historia. Lo
  reabierto no lo vuelve a cerrar ninguna regla. Revisado con GPT antes de
  desplegar: sacó el cierre por antigüedad, exigió que el trabajo nombre la bici y
  no la plata, y pidió la protección de lo reabierto y de lo editado. Prueba:
  `supabase/tests/what_was_done_elsewhere_leaves_today.sql`. Lo que falta, en R-125.
- 2026-12-18 · **El buscador buscaba en una copia de 2.000 filas por clase.** Cargaba en
  la app hasta el `max_rows` de PostgREST por clase y buscaba ahí: lo de más no existía,
  lo nuevo no aparecía hasta recargar, y no sabía que los gastos de una persona son de
  su ficha de proveedor (el dueño buscaba a quien le cobra el arriendo y sólo veía la
  ficha). → `20261218130000`: `global_search_v1` contesta cada consulta desde la base,
  con permisos por rol, relaciones (un proveedor con lo que se le pagó), montos, meses y
  estados, y la app ordena por niveles (`docs/architecture/canonical-ui-surfaces.md`,
  «Buscador global»). Prueba: `supabase/tests/the_search_asks_the_server.sql`.
- 2026-12-18 · **Renombrar una pantalla la hacía desaparecer del buscador.** «Facturas
  de compra» pasó a «Documentos de compra» y quien escribía el nombre de siempre no la
  encontraba. → `kGlobalSearchDestinationNames` guarda los nombres de antes, y
  `test/unit/global_search_destination_names_test.dart` falla si se renombra sin
  guardarlo.

- 2026-12-18 · **El reintento del Mac sin máquina no sobrevivía a otra sesión.** Al
  quedarse sin Mac, el publicador volvía a despachar desde el estado preparado, que
  exige que `main` siga en el commit de la versión; con varias sesiones empujando, 15
  minutos de cola bastan para que eso falle. La 1.0.134 salió a Android y a la web y el
  Mac se quedó atrás, lo que además habría tumbado la revisión de notas de la próxima
  versión del Mac. → `scripts/publish_macos_update.sh` repite la misma corrida
  (`gh run rerun --failed`), que ya trae su commit y su revisión atados
  (`docs/development/RELEASES.md`).
- 2026-12-18 · **Un peligro atrás no contaba si adelante iba primero.** Una línea de dos
  lados junta sus motivos («Suena adelante · Frena poco atrás») y
  `job_reason_is_safety_internal` miraba sólo el comienzo: el resultado dependía del
  orden. Ahora mira cada motivo (`20261218111000`, prueba con los dos órdenes). En 90
  días ninguna línea real había caído en el caso. Lo encontró GPT.
- 2026-12-18 · **La regla única de venta no leía lo mismo que el libro.** R-111 dio por
  venta todo lo que no fuera borrador ni anulada, y así contaba la factura «enviada», que
  el disparador no asienta ni descuenta del stock (`v_non_posted`). Tres enviadas sumaban
  como venta y como deuda en trece lecturas, y «comprados juntos» de la tienda seguía con
  su propia lista, que el guardia no veía. → `20261218040000` y `20261218041000`: la
  regla usa la lista del disparador y su `--verify` compara, factura por factura, la
  regla con el asiento vivo. Una regla única se prueba contra el libro, no contra las
  lecturas que reemplaza: esas calzaban entre sí con el mismo error.
- 2026-12-17 · **Corregir una factura de compra revivía lo que ya se había vendido.**
  Guardar los cambios de una factura recibida la deshace y la vuelve a ingresar. La
  resta topaba en cero (`greatest(stock - cantidad, 0)`) y la suma iba entera: con tres
  en el estante de diez comprados, quedaban diez. Borrar la factura hacía lo mismo. El
  ERP creía tener lo que no había, y el comprador no lo pedía. → `20261218014500`: la
  resta se hace completa y lo que quede bajo cero se ve. Las unidades que había
  inventado se sacaron con su ajuste y su asiento. **Un tope en cero al deshacer algo
  no protege: inventa** (`supabase/tests/editing_a_purchase_keeps_the_stock_true.sql`).
- 2026-12-17 · **El F29 tenía su propia cuenta del IVA, y estaba mala.** Restaba del
  débito del mes lo que se había pagado a Tesorería, no arrastraba el crédito que
  sobraba y decía que vencía el 12. Nadie más la miraba, así que un mes sin pagar no se
  veía en ninguna parte. → `20261218010000`: `vat_months_internal` es la única cuenta, y
  la leen el F29, «Disponible» y «Hoy» (`docs/architecture/cash-ahead-contract.md`).
- 2026-12-17 · Se compraba mirando el saldo del banco de ese día, y lo que venía por
  pagar no estaba en ninguna parte. → «Disponible» y «Si alcanza» en el pedido
  (`20261218010000`).
- 2026-12-17 · **Un mes mostraba un costo de mercadería varias veces mayor que lo
  vendido.** El stock inicial se había cargado con una cantidad de relleno en algunas
  fichas y con el precio del paquete en cada pieza de otras; al pasarlas a consumible, ese
  inventario que nunca existió quedó como gasto de ese mes. Se vio al cuadrar el resultado
  contra la plata: el informe por cuentas nunca lo mostró, porque cuadra igual. → El dato,
  con un asiento de regularización contra los resultados de antes, y `20261218013000`:
  pasar stock a consumible y corregir la bodega van aparte, no como costo de lo vendido.
- 2026-12-17 · **El IVA de lo cobrado con tarjeta sin factura contaba como vendido.** El
  banco se lo informa al SII y se paga igual. → `20261218013000`, con la misma cuenta del
  F29 (`vat_months_internal`).
- 2026-12-17 · Un mes revisado podía cambiar sin que nadie lo notara. → `month_closings`:
  guarda las cifras del cierre y muestra qué se anotó después
  (`docs/architecture/month-review-contract.md`).
- 2026-12-17 · Había dos cuentas con el mismo nombre para el transporte, y los informes
  las mostraban como dos gastos distintos. → Unidas en la que usan la categoría y la
  lectura de boletas. Guardar una línea de gasto rehace su asiento
  (`trg_expense_lines_change`), con número y fecha de creación nuevos: para cambiar sólo la
  cuenta se mueven juntas las líneas del gasto y las del asiento con
  `session_replication_role = replica`, dentro de la misma transacción.
- 2026-12-17 · Un aviso con «Deshacer» se quedaba pegado sobre la pantalla: 29 lugares
  de la app. → `persist: false` y una prueba que lo cuida; quedan los de R-114.
- 2026-12-17 · **La caja se contaba por chat y nada quedaba en el ERP.** El taller decía
  la cifra en un mensaje, nadie la comparaba con el libro y los dos se alejaban; el
  contador que pidieron en agosto no existía. Más de la mitad de los fletes pagados al
  recibir no estaba anotada, aunque el correo de la empresa traía el monto y quién lo
  recibió. → `20261218008000` y `20261218009000`: contar guarda, propone qué falta y lo
  anota; lo que no se explica va a su cuenta (`docs/architecture/cash-count-contract.md`).
- 2026-12-17 · **R-98 · Los abonos de la máquina de tarjetas no descargaban su cuenta
  puente.** Excluirlos era lo que se proponía cuando ningún grupo de ventas sumaba el
  abono: la cuenta crecía sin fin y el banco del libro quedaba corto en la misma cifra.
  → El abono sale de la cuenta donde esperan sus ventas, y sólo desde que esa cuenta
  existe (`BankTerminalMatchPolicy.clearedOn`). Un año de cartolas conciliado: el libro y
  el banco calzan al peso, salvo lo que está por aclarar.
- 2026-12-17 · El asiento manual nunca se pudo guardar, y la lista borraba asientos con un
  toque. El formulario escribía columnas que la base no tiene; nadie lo reportó porque
  nadie tenía que usarlo. Los escritores de ventas y compras del mismo servicio también
  apuntaban a esas columnas. → Un solo comando en la base (`20261218006000`), reverso en
  vez de borrado, y 600 líneas muertas menos. Un formulario que existe se prueba
  guardando, no mirándolo.
- 2026-12-17 · El medio de pago de una venta de mostrador no lo podía corregir nadie: la
  ficha mandaba a un «flujo de origen» que no existe. → `20261218007000`. Un mensaje que
  manda a otra parte se sigue hasta esa parte antes de escribirlo.
- 2026-12-17 · Corregir un pago antiguo pedía que el trabajo siguiera igual que el día en
  que se cobró. → `20261218003000`: la revisión es para cobrar, no para decir con qué se
  pagó.
- 2026-12-17 · Un gasto que se paga aparte salía dos veces del banco, una por el gasto y
  otra por su pago. → `20261218001000`; lo vigila `accounting_integrity.sql`.
- 2026-12-17 · Anotar un gasto de hace meses dejaba un aviso de «Nuevo gasto» sin leer. →
  `20261218005000`: lo que pasó hace más de tres días no es novedad.
- 2026-12-17 · Una cartola sin movimientos frenaba a todas las demás, y cabían 24 por
  conciliación. → `20261218002000`.
- 2026-12-17 · Lo que el consejero aprendía de una cartola vieja mandaba sobre lo de este
  mes, porque miraba cuándo se decidió y no cuándo pasó. → `20261218004000`.
- 2026-12-17 · Se hacían preguntas que nadie vio. Las del manual iban en una fila al
  final de «Con calma», detrás de «Ver 14 más», y pedían escribir la respuesta desde cero:
  ninguna llegó a mostrarse. Y casi todas las contestaba el propio ERP. → Antes de
  preguntarle algo a una persona se busca en los registros; lo que es una cifra se calcula
  solo y lo demás llega escrito para decir «Así es» (`20261217233000`, `hoy-stock-y-precios.md` «El
  manual del taller»). Antes de decir que nadie contesta, se mira si alguien lo vio.
- 2026-12-17 · «Hecho hoy» daba por hecho lo que sólo dejó de mostrarse. `agent_today_v1`
  cuenta como hecho lo que sale de la lista, y lo del manual depende de quién está en el
  local: al irse esa persona aparecía como contestado. → No se sigue en
  `agent_today_items` (`20261217235000`). Una fila que depende de quién mira no puede
  darse por hecha porque otro no la ve: ya pasaba con las tareas, que tienen su excepción.
- 2026-12-17 · El cliente leía lo que dice la caja. El resumen que se aprueba por
  WhatsApp ponía el nombre del catálogo («PIÑON FW-71 … 1PCON WHITE BOX») y los avisos
  decían «tu Generica Genérico», porque cada texto armaba el nombre a su manera con lo
  guardado para el taller. → Una sola función nombra cada línea para el cliente
  (`job_quote_lines_internal`) y otra la bici (`bike_name_for_customer_internal`,
  `20261217180000`). Los papeles, los correos y «Mi cuenta», desde `20261217230000`, sin
  las notas que el taller escribe para sí. La huella de una versión enviada se sigue
  calculando con el texto de la ficha, no con el nombre que se muestra.
- 2026-12-17 · Saber si un presupuesto cambió armaba el papel entero hasta cuatro veces
  por trabajo. En Postgres, `cross join lateral (select f(x) as d)` vuelve a llamar a
  `f` cada vez que la consulta nombra `d`; se notó al medir el papel nuevo, que cuesta
  más. → `job_quote_compare_internal` lee sólo lo que se compara y el resultado queda
  quieto en un `materialized`: 30 trabajos, de 225 a 15 ms.
- 2026-12-17 · La tarjeta del presupuesto en el chat tenía negros fijos y en oscuro no se
  leía. → Usa la tinta de la burbuja (`_buildActionRequestCard`).
- 2026-12-17 · Se mostraba una medida que nadie tomó. «Gastada al 60 %» parecía un
  calibre y era el número que el formulario guarda cuando alguien marca «Desgastada».
  → El motivo va en palabras (`20261217140000`, `claude-en-los-chats.md` «El desgaste se dice en
  palabras»). Antes de mostrar una cifra de la hoja hay que mirar quién la escribe.
- 2026-12-17 · Corregir el título, el detalle, la fecha o la prioridad de una tarea
  por la base fallaba siempre con «malformed array literal», y sólo el camino de la app
  funcionaba, porque pasa por otra función. `v_fields || 'title'` junta un arreglo con un
  texto sin tipo, y Postgres lee el texto como otro arreglo. → `array_append`
  (`20261217150000`, `supabase/tests/a_task_edited_directly.sql`).
- 2026-12-17 · **R-111 · Qué es una venta y cuánto tarda un trabajo se decidían en
  muchas partes.** El dueño, al ver corregidas las cifras de Inicio: «la información es
  una sola… me parece como un parche». Tenía razón: trece lecturas decidían qué factura
  es una venta, con listas distintas (unas no conocían «cancelado», otras no miraban
  `voided_at`), y calzaban sólo porque ninguna factura caía en la diferencia. Inicio
  medía el ciclo con el inicio inventado al terminar. → `20261217220000`:
  `sales_invoice_is_sale_internal` es la única regla de venta y la llaman las trece;
  Inicio toma el ciclo y las entregas de Métricas y de sus hitos. Ensayado con los datos
  reales: catálogo, stock, precios, resultado del negocio y conciliación idénticos, y
  sólo cambia el ciclo (98 % → 83 % de aprobados). `deploy_invariants.sql` no deja sellar
  una migración que traiga otra copia. Quedan fuera: los comandos que confirman, cobran o
  anulan una factura, que deciden otra cosa; las tres lecturas sin uso de R-97;
  `get_mechanic_job_time_metrics`, que ya no llama la app y espera que no queden
  versiones viejas instaladas; y la copia en Dart de «activo» (R-24).
- 2026-12-17 · Las cifras de Inicio no calzaban con su fuente y seis lecturas
  contables no pedían autoridad. Cada panel había escrito su propia regla de
  «activo», «venta» y «semana», y la compuerta contable se puso función por función.
  → Leen al dueño de cada regla (`20261217210000`) y la prueba
  `expense_period_details_contract.sql` falla si una lectura contable abierta a la app
  no pide la autoridad (`20261217211000`).
- 2026-12-17 · Una prueba de la base fallaba sólo pasada la medianoche de Chile: pedía
  «ayer» y a esa hora el texto correcto es «hace 2 días» (`agent_today.sql`). Una prueba
  con «hace 26 horas» acepta los dos días en que puede caer.
- 2026-12-17 · La línea de un servicio guiado decía «Interfaz del eje: unknown». La
  respuesta llega de la ficha de la bici, que guarda `unknown` donde nadie ha mirado, y
  valores que la pregunta ya no ofrece. → Lo que no se sabe no se escribe, y lo demás va
  con su nombre (`ServiceWizardService.isUnanswered` y `resolveLabel`).
- 2026-12-17 · Con un trabajo o una compra a medio escribir, achicar la ventana o
  girar una tableta abría «¿Salir sin guardar?» sin que nadie se fuera, y en la app
  de prueba la página dejaba de responder. Al cambiar de escritorio a teléfono el
  Router se monta en otro lugar, go_router relee la misma ruta y, para él, una
  página abierta con `push` sale y vuelve a entrar (compara un `Completer` nuevo).
  → `RouteExitGuard` no pregunta a mitad de un cuadro: nadie navega ahí. Prueba:
  `test/widget/route_exit_guard_layout_change_test.dart`.
- 2026-12-16 · Lo que se publicaba no le llegaba a nadie. Cada versión se bajaba
  sola y esperaba a que alguien apretara «Reiniciar», que además costaba las
  pestañas abiertas. El taller casi siempre lo hacía el mismo día, pero dos
  veces en dos semanas pasó dos días en una anterior (12 versiones), y otro Mac
  llevaba 24 de atraso. → Se instala sola
  cuando nadie usa la app, sin botar nada escrito, y vuelven las pestañas
  (`write-durability-contract.md`). De paso, tres formas en que un Mac quedaba
  pegado para siempre sin decirlo (`RELEASES.md`), y «Hoy» avisa si uno se queda
  atrás (`20261217013000`).
- 2026-12-16 · Cada publicación esperaba 16 a 19 minutos en la fila de GitHub y
  la tienda salía 40 a 48 minutos después. La fila la hacíamos nosotros: cinco
  copias de la suite por push (25 trabajos, y la cuenta corre 20), y cada parte
  compilaba las 1.143 pruebas para correr un cuarto. → Una sola suite por commit,
  repartida por archivo (`RELEASES.md`, «Por qué volvió a tardar media hora»).
- 2026-12-16 · Una prueba que fallaba al azar según con quién le tocara correr
  tumbaba una publicación (`app_links` en 116 archivos). → Se reemplaza el plugin
  antes de cada archivo, en `test/flutter_test_config.dart`.
- 2026-12-16 · Al pedir un mensaje para un cliente, el asistente dejaba debajo
  a otros clientes con el mismo nombre y sus plantillas listas para mandar. La
  primera búsqueda («Ana») traía a tres y la segunda a uno, y las tarjetas de
  las dos se sumaban. → La búsqueda nueva reemplaza a los candidatos de la
  anterior, con más de un posible no hay plantillas, y las de respuestas viejas
  ya no se ofrecen. Se vio probando con datos reales; las pruebas usaban un solo
  cliente.
- 2026-12-16 · La tarjeta de un cliente al que sí se le podía escribir no hacía
  nada al tocarla: apuntaba al cliente y su destino era una conversación, y el
  registro de destinos la rechazaba callado. → Abre su chat en la barra derecha.
- 2026-12-16 · Una respuesta larga del asistente se abría por el final, con la
  primera línea cortada, y al volver a abrir el panel el hilo partía desde el
  saludo. → La lista baja hasta dejar arriba la pregunta y ahí se queda.
- 2026-12-16 · R-36 y toda la lista de compras por código: cada producto que
  llegaba a su mínimo entraba solo, servicios incluidos. Había 505 pendientes
  que nadie pidió y ninguna anotada por una persona desde febrero; cada venta de
  algo bajo su mínimo recorría las compras y las ventas del mes enteras. → Se
  retiró (`20261216200000`: cinco disparadores y ocho funciones; la tabla queda
  con su historia). La reemplaza «Lo que no puede faltar», que junta lo que
  sirve para lo mismo: una cámara en cero con otras cuatro iguales en el estante
  ya no es un quiebre.
- 2026-12-16 · De 14 tareas de Claude abiertas, 11 ya estaban hechas: sólo se
  cerraban solas las de un pago o un adicional, y una vieja tapaba la pregunta
  nueva del mismo cliente. → Se cierran con lo que muestran el chat y el
  trabajo después de lo que Claude leyó; un reclamo, nunca solo
  (`20261216080000`). Quedaron 3 abiertas, las tres de verdad.
- 2026-12-16 · El ERP repetía «está lista» minutos después de que una persona
  lo dijera (9 de 55 en 60 días) y le pidió una reseña a un cliente que
  acababa de reclamar. → El mensaje de la persona cuenta como el aviso, y con
  un reclamo no se pide reseña (`20261216080000`).
- 2026-12-15 · La tienda se llevaba el menú, las bandejas y el chat del ERP.
  Las páginas que abre el editor del sitio importaban `MainLayout` para cuando
  se abren fuera de él, y la de pedidos web, además, el chat para un botón que
  en la tienda no podía funcionar. Con la tabla de trabajos nueva un fragmento
  pasó su tope y la 1.0.114 no se publicó en la tienda; ya había pasado el 10 y
  el 14 de octubre. → `ErpFrame`: el marco lo instala el ERP al partir. Lo
  diferido bajó de 4,02 a 2,98 MB, y `storefront_without_erp_frame_test.dart`
  falla si vuelve a entrar.
- 2026-12-15 · 127 productos creados por SQL no abrían su ficha técnica ni se
  podían guardar (los 8 cuadros 715IND entre ellos): no tenían fecha de
  cambio, y la app la exige para saber qué versión edita. Con el lector de la
  propia app, la fecha vacía falla y con fecha abre. → La columna es
  obligatoria y la base la pone si llega vacía, también al restaurar un
  respaldo viejo (`20261215213512`).
- 2026-12-15 · Guardar la ficha de un producto, o un modelo con tallas, que
  otra persona guardó antes dejaba a la app esperando y a la base repitiendo
  el intento: el rechazo salía con `40001`. → `PT409`, que llega al tiro
  (`20261215214128`, `20261215201743`). Las que quedan, R-101.
- 2026-12-15 · La ficha de producto tomaba por código escaneado lo que una
  persona tecleaba rápido: escuchaba la pistola siempre y tres teclas seguidas
  bastaban. Seis productos tenían de código de barras un pedazo de su nombre
  («man», «REN», «USB», «RAMA», «ámara»…), y una estatura escrita rápido en la guía
  de tallas hacía lo mismo. → Con el cursor en un campo cuenta sólo un código
  de fábrica (ocho o más letras y números de corrido, cuatro de ellos números:
  los 162 buenos lo cumplen) y los seis quedaron limpios
  (`ProductCodeScanReader`). Las otras pantallas, R-100.
- 2026-12-15 · Los botones llenos del ERP (`AppButton`, 92 usos) no se leían
  en ninguno de los seis temas oscuros: texto blanco sobre un acento que ahí
  es claro. → Toma el color de texto de su tema, y una prueba mide el
  contraste en los doce.
- 2026-12-15 · La búsqueda de Trabajos se recordaba sin mostrarse: en
  escritorio el campo no tenía controlador, así que al volver a la tabla la
  lista seguía filtrada con el campo vacío, y la ✕ quitaba el filtro y dejaba
  el texto. → Un solo controlador para los tres campos (escritorio, tableta y
  teléfono). Encontrado mirando la tabla con las fases, junto con el estado de
  cada bici desbordado 4 px en un trabajo de varias (alto fijo de 60).
- 2026-12-15 · El asistente contaba dos veces lo que sale de bodega. La línea
  de un trabajo facturado es la misma línea de su factura, y la demanda sumaba
  las dos, más los presupuestos anulados o sin facturar (1.180 unidades contra
  779 en 90 días); la suma estaba copiada en dos funciones. → Una sola,
  `product_units_sold_internal_v1`, con lo facturado vigente
  (`20261215080000`; prueba `ai_assistant_figures_match_the_screens.sql`). Con
  ella salieron otras cuatro cifras mal contadas: el registro de
  `INSPECCION_DEL_ERP.md`, 2026-12-15.
- 2026-12-14 · **R-92 · Las fotos copiadas en ráfaga quedaban a medias, con la
  dirección ajena a la vista.** Al publicar 17 fichas con 61 fotos grandes, el
  servidor de funciones cortó 48 por falta de recursos (código 546) antes de que
  pudieran decir cómo terminaron. Quedaron «copiando» para siempre: sólo el
  próximo guardado de cada producto las volvía a pedir, y mientras tanto el
  cliente veía de qué tienda era la foto. Tres causas: cada foto se leía entera
  (17 megapíxeles, 1,4 s de procesador contra un límite de 2) para achicarla;
  salían todas a la vez; y nadie reintentaba. → `product-photo-copy` lee el JPEG
  a la escala que necesita (`jpeg:size`: 0,24 s y la misma imagen, 42,6 dB) y
  `20261214234000` las pone en fila: dos a la vez, la que termina llama a la que
  sigue, la misma foto en varias tallas se baja una vez, lo que se cortó lo
  recoge la pasada de cada minuto (`product_photos`) y lo que no respondió
  espera 5 minutos, 30, 2 horas y 12. Probado en producción: 14 de una vez sin un
  solo 546, y la fila entera de 6 en 5,7 s. De paso: la copia hacía la versión
  liviana y no la anotaba si la ficha venía sin ella, y la tienda bajaba la
  original de 3,5 MB en cada tarjeta; ahora la anota. La tienda además decía
  «despacho desde $6.490» en un cuadro de $249.990 que paga $12.990: la ficha
  dice ahora lo que paga una unidad a ese precio. **Antes de poner una fila o un
  reintento, se mira cuánto cuesta cada pieza:** con la foto leída a escala, la
  ráfaga de 14 pasó sola; la fila es para la próxima de 200.
- 2026-12-14 · **R-91 · La portada mostró tres días una bicicleta rota y nada
  avisó.** Lo vio el dueño. La foto estaba sana; la copia liviana que sirve la
  tienda, no: `package:image` lee mal la transparencia de algunos WebP sin
  decirlo, en la 4.5.4 y todavía en la 4.13.1. Medido: 6 de 1.920 copias rotas,
  las seis de esa foto; ninguna foto de producto. → Las copias leen un WebP con
  `dwebp` y cada una se compara con su foto antes de guardarse; en la app, quien
  abre una foto subida la pide antes con `readableImageBytes`, que la lee con el
  motor de la pantalla, y una prueba nombra al que no lo haga. **Actualizar la
  librería no servía:** la última todavía se equivoca, y una más nueva que la
  4.10 no calza con el `pdf` que usamos. Queda fuera el logo de los documentos,
  que lo lee el núcleo sin motor: el de Viñabike se lee bien.
- 2026-12-14 · **R-90 · El costo de un insumo quedaba en el que se escribió al
  crear la ficha.** Un insumo no lleva stock, y sin movimientos no tiene tarjeta
  de costo. Medido: 57 insumos con alguna compra, 14 con el precio de la línea
  antes del descuento (uno decía el triple de lo pagado) o con el de una compra
  anterior. → Cada noche a las 04:33 `private.consumable_cost_follows_purchase_v1`
  (`20261214210000`) lo lleva a lo pagado en la última compra, con la misma
  cuenta de la tarjeta. **No se puede copiar la compra a ciegas:** rayos y cables
  se compran por gruesa o por bolsa de 100 y la ficha guarda la unidad ($4.361
  contra $32). Por eso sólo se mueve si el costo de la ficha es el de alguna de
  sus compras: eso prueba que la unidad es la misma, y de paso respeta lo que
  alguien escribió a mano. Aplicada el 2026-12-14 a las 19:03: cambiaron las 14
  fichas (la suma de sus costos bajó $4.033) y ninguna cuenta se movió, porque
  un insumo no lleva stock.
- 2026-12-14 · **R-89 · El asistente decía «no tiene» a lo que el proveedor
  llama de otra forma.** Diez repuestos comunes contra los cinco proveedores con
  cuenta: «cassette 11v», «rotor 160», «cable freno», «líquido frenos mineral» y
  «cámara 700x25» salían «no tiene» en tiendas que los venden como piñón, disco,
  piola, aceite mineral y «700x18/25C». Raíz: la tienda propia ya sabía los otros
  nombres (`catalog_search_terms`) y la lectura de proveedores no los miraba. →
  Un solo dueño de los nombres (`private.supplier_query_other_names_v1`,
  `20261214200000`) para el archivo, la conexión pública y el lector de la app, y
  la medida se compara como rango. De paso cayeron dos «no tiene» mal dados: una
  página que trae cosas que no calzan se pregunta más ancho (el carro y la
  cabecera pasaban por resultados), y un nombre que el sitio no dejó leer deja
  la respuesta en «no se sabe». Documento de proveedores §11.6.
- 2026-12-14 · El costo promedio salió mal calculado el 12 de diciembre, y la
  cuenta cuadraba igual. La tarjeta leía el precio de la línea de la compra sin
  el descuento del documento (29 compras, $158.000 de descuento; costos entre 1
  y 17 % más altos en 138 productos), el asiento de cada venta usaba el costo
  guardado en la línea y no lo que sale de la bodega (FV-01315 descontó $1.100
  de un consumible que nunca estuvo en ella), y una recepción rehacía la
  tarjeta antes de quedar unida a su factura. Nada lo mostró porque la
  regularización del mismo día llevó la cuenta al total de la tarjeta: se
  compararon dos totales que salían del mismo error. → Un solo dueño del costo
  de compra (`private.purchase_movement_unit_cost_v1`, con el descuento y con
  el reparto de los juegos, que cierra también R-79), la tarjeta se rehace con
  la recepción y con la factura corregida, la venta toma su costo de la
  tarjeta, y cada noche a las 04:37 `settle_inventory_cost_all_v1` compara
  bodega y cuenta **documento por documento** y contabiliza sólo la diferencia
  de costo (`20261214130000`). AC-04063 devolvió los $53.438 a Diferencias de
  inventario. Lo destapó ensayar por el camino de la app (recibir, vender,
  corregir una factura) en vez de comparar saldos. Prueba
  `cost_card_follows_documents.sql` (30/30) y `accounting_integrity.sql`
  avisa si 1105 se separa de la bodega.
- 2026-12-14 · El costo de lo que se vende a pedido quedaba en el del día en
  que se publicó. El archivo del proveedor llega cada 30 minutos con el precio
  de hoy, pero nadie lo llevaba a la ficha: de 169 productos a pedido, 97
  tenían el costo atrasado (28 hoy cuestan más) y dos se vendían bajo el costo
  desde el 9 de diciembre, cuando se le acabó la oferta al proveedor: un motor
  a $31.990 que costaba $41.033 con IVA y unas pastillas a $24.990 que
  costaban $27.352. Nadie alcanzó a comprarlos. La regla que no deja vender
  bajo el costo (`below_cost`) existía, pero comparaba con un costo viejo. →
  Al cerrar cada lectura, `private.on_order_cost_follows_feed_v1` deja en
  `products.cost` lo que el proveedor cobra hoy, sólo en lo que nunca ha
  entrado a la bodega (`20261214100000`); los dos precios se corrigieron ese
  día contra la competencia. Poner el precio nuevo lo hace la inspección
  nocturna (`INSPECCION_DEL_ERP.md`, «Todas las noches»).
- 2026-12-14 · Una categoría de la tienda mezclaba por nombre lo propio con lo
  de sus subcategorías: «Mazas» abría con 11 ejes y dejaba en la segunda página
  las mazas que se quería promocionar. Raíz: el listado recibe la lista de
  categorías aplanada y ordenaba todo junto. → `get_public_products_faceted_v2`
  pone primero lo de la categoría abierta y después lo de abajo, sólo en el
  orden de siempre (`20261214110000`).
- 2026-12-13 · Las cuatro lecturas de `supplier_portal_probes` en
  `SupplierAvailabilityService` filtraban sólo por `supplier_id`: la base
  aislaba igual (la política `supplier_portal_probes_tenant` compara con
  `user_tenant_id()`), pero faltaba la segunda capa que el repo exige. Visto
  al tocar `storeReadingProbe`. Raíz: el servicio se construía sólo con el
  cliente de Supabase y no sabía de qué taller era. → Recibe el taller al
  construirse (sus 8 llamadores lo pasan desde el perfil), cada lectura lo
  filtra y sin taller no lee; `supplier_availability_tenant_filter_test.dart`
  lee el archivo para que una consulta nueva no lo olvide.
- 2026-12-13 · Una herramienta nueva del asistente salía al gateway sin su
  fila en la lista de recibos de la base, y el turno moría después de
  correrla: `check_supplier_stock`, en un turno real del dueño («No pude
  procesar esa solicitud»). Tercera vez (2026-08-16, 2026-08-23), las tres
  con la regla escrita en `.github/copilot-instructions.md`. Raíz: dos listas
  escritas a mano —el registro del gateway y
  `assistant_tool_receipt_contract_internal_v1`— unidas sólo por un párrafo
  que hay que acordarse de leer. → `tool_receipt_contract_test.ts` compara el
  registro con la última migración (fila, riesgo, política y un tope que
  alcance para el `limit` del esquema), y `scripts/supabase_cli.sh` no
  despliega `ai-agent-gateway` si
  `scripts/db/check_assistant_tool_receipts.sh` encuentra una herramienta que
  la base instalada no puede anotar. Reproducido antes del arreglo contra
  producción: «check_supplier_stock: sin fila». `20261213040000` agrega la
  fila; pruebas del candado en `test/scripts/supabase_cli_safety_test.sh`.
- 2026-12-12 · Confirmar un reporte decía «No pude confirmar este cambio»
  aunque el reporte se creaba. Lo destapó la prueba de punta a punta pedida
  por el dueño (los cuatro avisos del coworker, escritos en «Reportar un
  problema»): los reportes 6 y 7 quedaron creados, y la nube los contestó
  bien en 73 y 84 segundos, pero la app mostró error en las dos tarjetas.
  Raíz: `AIAgentGatewayApprovalResponse.fromJson` sólo aceptaba como
  resultado una tarea o una línea del taller, y el reporte de
  `20261205003000` nunca entró ahí. Además, el motor guardaba el id de una
  sola confirmación incierta, y la segunda tarjeta borraba el de la primera:
  su reintento recibía 409. → El lector acepta el reporte creado y el motor
  guarda un id por aprobación; pruebas en `ai_agent_gateway_runtime_test.dart`
  (las dos fallan sin el arreglo).
- 2026-12-12 · R-76, una ficha que ya tenía unidades no se volvía juego y sus
  unidades quedaban varadas: con el TX50 el coworker armó el juego 23325 al
  lado y la ficha vieja quedó inactiva con sus 4 unidades ($35.960), y el
  juego vendía 0. Raíz: convertir en juego es un traspaso de existencias que
  no tenía comando. → `convert_product_to_set_v1` (`20261212200000`, con
  `20261212210000` para el parecido de los juegos) y la pantalla «Convertir
  en juego» desde la sección «Juego» de la ficha: «Armar el juego en esta
  ficha» o «Unir a un juego que ya existe». Traspaso a costo promedio, sin
  asiento, con el reparto guardado en `product_set_conversion_lines`; la
  anulación de una venta o compra de antes reparte entre las piezas, y lo
  que llega tarde a la ficha unida pasa a las piezas al confirmar. Prueba
  `convert_product_to_set.sql` (33/33). Primer uso, el mismo día desde la
  app: el TX50 quedó con 4 juegos completos (piezas 4 + 4 a $4.495), la
  ficha vieja unida al juego, y la bodega valorizada ($5.289.777,93), la
  cuenta 1105 y los 3.306 asientos iguales antes y después.

- 2026-12-12 · «Facturar presupuesto» rechazaba un presupuesto de servicio
  que cambió después del sí. B1.3 (`20261207100000`) soltó facturar como
  venta, pero el disparador `enrich_mechanic_job_mode_event_snapshot` seguía
  comparando el contenido con la foto del último sí. PG-00745 ($67.000
  aprobado por WhatsApp más $6.000 aprobados aparte) fue rechazado cuatro
  veces entre las 13:21 y las 13:42, y para facturarlo el coworker deshizo
  las tres aprobaciones, la del cliente incluida. → `20261212183000`: pasa y
  el evento anota `changed_after_approval`. Prueba
  `mechanic_job_conversion_after_approval_change.sql` (falla con el mensaje
  de ese día sin la migración, 9/9 con ella).
- 2026-12-12 · Registrar o deshacer un sí no refrescaba la fila. La tabla
  ignora avisos de la base 3 s después de su propia operación, el aviso del
  presupuesto aprobado caía ahí, y la carga que seguía leía la copia de 5
  minutos. PG-00752 quedó con «Presupuesto» pendiente y sin «Facturar
  presupuesto». → `BikeshopService.rereadJobAfterApproval`, que la tabla y
  el formulario esperan después del comando. Prueba en
  `workshop_board_reads_contract_test.dart`.

- 2026-12-11 · R-71, la 1.0.95 salió sin las copias livianas de las fotos: la
  tarea `card_thumbnails` caía al partir con 403. Raíz: lee
  `get_public_storefront_shell_v1` con la llave de servicio, que podía llamar
  al armazón pero no a `get_public_store_data`, que el armazón lee como quien
  lo llama. Se había probado con la llave pública. → El permiso que faltaba
  (`20261211093600`), y la tarea relanzada. **Trampa:** una tarea de CI se
  prueba con la llave con que corre; una función sin `security definer` pide
  permiso para todo lo que llama.
- 2026-12-11 · R-65, una garantía cubierta en $0 quedaba «pagada» sin pago y
  no se podía entregar (PG-00749). `recalculate_sales_invoice_settlement`
  daba por pagada una factura cuyo crédito alcanza el total, y 0 alcanza a 0.
  → El respaldo de una garantía cubierta nunca queda pagado
  (`20261211055500`, con `mechanic_job_covered_warranty_delivery.sql`). Queda:
  la guardia de garantías lee el estado «pagado» como un pago; debería mirar
  la plata.
- 2026-12-10 · R-69, los menús del sitio no se podían ordenar, y después de
  moverlos se veían como antes. Raíz: el orden se guardaba con un `upsert` sin
  los campos obligatorios, que siempre fallaba, y entonces fila por fila; y al
  releer, `loadNavigation` devolvía lo que ya tenía. → Un comando de la base
  (`move_website_navigation`: una transacción, nunca dentro de sí misma) y la
  lectura se fuerza. El arrastre se probó de ida y vuelta en la app.
- 2026-12-10 · R-70, «Enlaces» acusaba 48 enlaces buenos. Raíz: contaba los
  productos leyéndolos, y la base responde a lo más 1.000 filas de 1.863; las
  marcas y las secciones no las conocía. → Los cuenta el servidor
  (`catalog_category_counts_v1`) y la misma lista la usa el buscador de
  enlaces. **Trampa:** rehecha, acusó 113 hasta verla en la app: la fila del
  servidor dice `category_id` y el código leía `id`, y la prueba sólo miraba
  el conteo. Ahora la prueba va de la respuesta del servidor al aviso
  (`website_destination_audit_load_test.dart`).
- 2026-12-10 · R-59, el editor del sitio bajaba el catálogo entero cada vez
  que se tocaba algo que elige productos: 1.863 filas (unos 600 kB) al
  seleccionar un bloque de productos, un precio, una foto de producto o un
  enlace, en cinco lugares con su propia copia de la consulta. Además venían
  cortadas en `.limit(2000)`: al pasar las 2.000, lo que quedara después del
  corte habría desaparecido de todas las listas sin avisar. → Un solo dueño,
  `WebsiteEditorCatalog`: lo elegido se lee por su id y lo demás se busca en
  el servidor, de a 40, sin importar tildes ni el orden de las palabras
  (`imatch`), y también por el nombre que ve el cliente (`website_name`). Los
  cinco usan la misma lista (`showWebsiteProductPicker`,
  `WebsiteCatalogSearch`).
  - Quedaba que el editor de enlaces contara los productos de cada categoría
    leyéndolos: los cuenta la base desde el mismo día (R-70).
- 2026-12-10 · R-60, los enlaces del editor del sitio:
  - «Ancla (#)» pedía un código a mano y ninguna sección lo tenía: un enlace
    a una parte de la página no llevaba a ninguna. → Cada sección tiene su
    marca (`WebsiteSectionAnchor`, del id del bloque, para que no cambie con
    el título) y se elige por su nombre.
  - Un correo o un teléfono (`mailto:`, `tel:`), que la tienda siempre supo
    enlazar, el editor lo leía como una página llamada `/tel:…`.
  - Enlazar una página en borrador se negaba, y su propio botón «Administrar
    página» pasaba por la misma negativa: nunca abría nada. → Avisa y deja
    (regla del 2026-12-06); la tienda igual no dibuja un enlace que el cliente
    no puede seguir.
- 2026-12-10 · R-61, en el editor, tocar una foto o una capa de un bloque que
  no estaba elegido pedía dos toques, y el panel mostraba lo que se había
  tocado la vez anterior. Raíz: el borrador recordaba la capa elegida de cada
  bloque y la devolvía al elegirlo de nuevo, tapando lo recién tocado. → Un
  bloque elegido de nuevo parte por sí mismo (`_forgetCanvasElement`), y la
  foto tocada se elige con su bloque, como ya pasaba con los textos.
- 2026-12-10 · R-62, el editor del sitio tenía controles que no movían nada:
  «Color de fondo» en cuatro familias de bloques, la alineación de los textos
  de ocho, «16» como tamaño de un título de 36. Raíz: el panel ofrecía lo que
  el esquema del bloque declara, y nadie comprobaba que la página lo dibujara.
  → Se probó cada control de cada bloque contra la página dibujada (un
  Chrome aparte que cambia el valor y mide si algo se mueve) y se arregló el
  dibujo de cada uno. La letra se le pregunta a la página (`vbDraftLetters`,
  `roomOf`) y lo que no se notaría no se ofrece.
- 2026-12-10 · R-63, lo que se cambiaba del encabezado, del pie, del tema o de
  una página de catálogo no se podía deshacer: «Deshacer» se llevaba el cambio
  anterior de la página y dejaba ése. Raíz: el historial guardaba sólo los
  bloques. → Cada paso guarda también esos ajustes (`_keepInStep`).
- 2026-12-10 · R-64, Servicios, las categorías y la ficha de producto no se
  podían tocar en la vista HTML, y a las dos últimas no se llegaba. Raíz: la
  vista HTML reemplazó al lienzo, que sí escribía en ellas, y sus textos,
  medidas y botones nunca se marcaron en el servidor; y sin enlaces que
  seguir, «Ir a página» era la única puerta y no las listaba. →
  `WebsitePartEditing`, con las mismas marcas que un bloque, y la lista
  completa.
- 2026-12-10 · R-56, un enlace a un chat sacaba a la persona de lo que estaba
  haciendo, y en el teléfono lo que se abría desde un chat quedaba tapado. El
  dueño ya había pedido que todo chat se abriera en la barra derecha y tuvo
  que repetirlo: se había arreglado un solo caso (el toque de una
  notificación, `a109db19b`), dos documentos decían lo contrario («route staff
  into `/chat`») y diez lugares elegían cada uno su destino. → Un solo dueño
  (`RightToolbarService.openChat` y `openChatLink`), lo que navega por
  `WorkspaceManager` pasa solo por él, y una prueba que falla si una pantalla
  vuelve a navegar a `/chat` (en el código de antes marca los diez).
  - Al recorrerlo en el teléfono apareció la segunda raíz: la herramienta
    abierta y la pantalla de Mensajes tapan el espacio de trabajo entero, y
    nada las cerraba. «Agregar al trabajo» en un chat, un trabajo desde Tareas
    o un aviso tocado con Mensajes abierto abrían la página **detrás**: en
    pantalla no pasaba nada. → `WorkspaceManager.uncoverWorkspace`, que el
    armazón conecta a `RightToolbar.uncoverWorkspace`: se cierra lo que tapa y,
    si fue un paso y vuelta, reaparece al cerrar la página.
    `test/widget/ai_assistant_panel_test.dart`,
    `test/unit/internal_chat_link_contract_test.dart`.
- 2026-12-10 · R-40, la tienda preguntaba «¿cambió el armazón?» armándolo
  entero: 42,5 ms y ~1.440 bloques en cada una de ~2.090 preguntas al día, el
  4,7 % del tiempo de la base. → La huella sale de las escrituras de sus
  fuentes, leída en la misma foto que arma el armazón
  (`get_public_storefront_shell_stamp_v1`, `20261209235117`): la versión
  (`xmin` y `ctid`) de cada fila que leen las funciones del armazón, más su
  código (`pg_proc`) y sus políticas (`pg_policy`). Las fuentes son el taller
  y, del taller, sus ajustes, bloques, menús, páginas, categorías, zonas,
  tramos y categorías de bicicleta del despacho, más las marcas de sus menús;
  ninguna cambia con el stock. El armazón se arma sólo cuando la huella
  cambió.
  - Se aplicó el jueves 10 a las 03:27, con el taller cerrado. Al aplicarse,
    la migración comparó, como la llave pública, lo que respondían los 10
    talleres antes y después: el mismo armazón, byte a byte. La prueba nueva
    dio 33 de 33: cada fuente escrita mueve la huella, y una venta, el stock
    o el sitio de otra tienda no; con la huella vigente, la función del
    armazón ni se llama. Las suites de las páginas (33) y de la huella de las
    páginas (12) también pasaron, y las dos vueltas atrás dejan los cuerpos
    con el md5 de antes.
  - Medido antes → después en producción, como la llave pública y con la
    huella vigente: de 31 ms y ~1.190 bloques a 1,6–1,9 ms y 375
    (`explain`). Cuando sí cambió, armar cuesta 15–18 ms.
  - En el tráfico real de esa madrugada, en los registros del borde: la
    mediana de cada pregunta bajó de 42–50 ms a 15–24 ms, viaje hasta la
    base incluido. En la primera hora hubo una sola respuesta con el armazón,
    la del cambio de fórmula. En la base, la primera llamada de cada conexión
    de la API compila la función y arma su plan (~10 ms y ~2.300 bloques);
    desde la segunda, 1,6–1,7 ms y 375 bloques, medido con la consulta
    exacta de la API.
  - No llegó a «menos de un milisegundo». Para ser exacta mira ~700 filas.
    Las variantes de ~1,1 ms dejaban fuentes afuera o cambiaban exactitud
    por un hash de 64 bits, por ~1 s de base al día.
  - De paso: la comprobación de la huella de las páginas fallaba en
    producción desde R-46 (el 09 a las 19:56), porque no vigilaba
    `catalog_search_documents_pending`. `20261209235343`, aplicada a las
    03:28, la agrega, y la comprobación vuelve a pasar: 82 funciones
    recorridas, 44 tablas, todas vigiladas.
  - Queda: armar el armazón cuesta 15–30 ms. `get_public_online_shipping_tiers`
    llama 24 veces a `online_shipping_bike_category_ids_internal`, y
    `get_public_store_data` 142 veces a `website_setting_is_sensitive` y arma
    unos bloques que el armazón no usa. Ahora pasa sólo cuando algo cambió.
    Y los dos recorridos de cuerpos de función (de esta huella y de la de las
    páginas) podrían correr en cada copia (`STANDING_TESTS`): nadie corrió
    el de las páginas al aplicar R-46, y quedó rojo sin que nadie lo viera.

- 2026-12-09 · R-48, el horario del taller no conocía los feriados. → Un solo
  calendario por taller en la base (`workshop_calendar_days`,
  `20261209214700`), aplicado a las 20:56 de Chile, fuera de horario.
  - La premisa era a medias. La pasada de los recordatorios ya saltaba los
    feriados nacionales desde `20261209100000`: ejecutada en producción, un
    recordatorio del 25-dic iba al sábado 26 a las 10:30. Saltaba todos,
    también los sábados que el taller trabaja; no había dónde anotar un
    cierre propio, y las métricas no tenían calendario. El dato de la semana
    vive en `website_settings.business_hours_json`, no en `company_settings`.
  - Medido con los cambios de estado, trabajos, ventas y pagos desde
    nov-2025: el taller cerró los doce feriados de lunes a viernes (el 16-jul
    sólo hubo trabajos anotados de noche, sin pagos) y el sábado 19-sep;
    trabajó los sábados 4-abr, 15-ago y 31-oct. La regla con que entra cada
    feriado calza con los quince: cerrado, salvo un sábado que no es
    irrenunciable (1-ene, 1-may, 18 y 19-sep, 25-dic). Quedan los 33 de la
    tabla nacional (2026 y 2027) en los diez talleres. Los de cada año nuevo
    entran solos, un taller nuevo recibe todos, y lo que el taller decidió
    no se pisa. También cerró el martes 20 y miércoles 21-ene y el viernes
    17-jul (puente); no se sembraron: ninguna métrica mira tan atrás.
  - La pasada lee el calendario (`workshop_notice_open_slot_internal`): un
    día cerrado pasa el recordatorio al turno abierto siguiente, y un día
    que pasa a cerrado corre lo que iba a salir ese día, también la sombra,
    con la misma vida. Las métricas tienen `workshop_open_hours_internal`:
    la semana de Navidad tiene 39 h abiertas, no 47,5.
  - Se corrige con `set_workshop_calendar_day_v1` (permiso de ajustes); los
    irrenunciables no se abren. La pantalla, «Días cerrados» en Horario de
    atención, está en el lienzo «Ciclo del trabajo, rediseñado» y en la rama
    `claude/lucid-yonath-78e2aa`, sin publicar.
  - Probado en la forma de producción: la suite nueva 39 de 39, y las de
    recordatorios, despertares, pedido a proveedor, alta de talleres y el
    contrato permanente con los mismos conteos que sin el cambio. El ensayo
    en `begin … rollback` leyó las 11 comprobaciones del read-back en 1; el
    primero se quedó esperando `tenants`: `drop trigger if exists` pide la
    tabla entera aunque el disparador no exista, y se cambió por `create or
    replace trigger`.
  - Queda: el sitio y la ficha de Google muestran sólo la semana (publicar la
    tienda es del dueño; `docs/wiki/sitio-web`, «Depende del dueño»); la
    nómina (`payroll_period_operational_close_date`) cuenta la semana sin el
    calendario (Inicio lo lee desde `20261217210000`); el «Puedes pasar…» de los avisos no nombra un cierre
    cercano.
  - Volver atrás: `rollback_20261209214700_workshop_calendar_days.sql`.

- 2026-12-09 · R-39, «Catálogo de la tienda» calculaba dos veces el estado
  web de todo el inventario al abrir: la lista y el conteo por categoría
  tardaban 2,16 s cada una (el 3,6 % del tiempo de la base), y el conteo
  volvía a calcular la lista entera. → Medido con `explain (analyze,
  buffers)` y `track_functions`: lo caro no era el estado web (70 ms de
  1,80 s) sino la marca sugerida desde el nombre (1,59 s). Guardar el estado
  al escribir el producto no hacía falta. `20261209214300`:
  - La regla de la marca normaliza el nombre una vez por llamada (2,1 → 0,14
    ms) y la lista la corre una vez por producto (205 llamadas; antes 754).
    Las dos causas eran CTE que Postgres desplegaba y copiaba.
  - La lista lee la política una vez, como valor, y el estado web entra en
    la consulta en vez de llamarse 1.863 veces.
  - `catalog_web_items_with_counts_v1` da la lista y las categorías de la
    misma pasada; el conteo tiene un dueño
    (`catalog_category_counts_internal_v1`). `catalog_category_counts_v1`
    queda para la app publicada, que pide las dos.
  - Se aplicó a las 20:56. Antes y después, con los datos reales, la
    migración leyó como alguien de cada taller la lista y las categorías de
    los dos talleres, y salieron iguales; la pasada única respondió lo mismo
    que las dos. La prueba nueva dio 18 de 18, y las tres suites del
    catálogo (4, 19 y 31) también pasaron.
  - Medido antes → después en producción, con el mismo script: la lista,
    de 2,77 s y 11.618 bloques a 0,16 s y 2.699; las categorías, de 2,02 s
    y 7.135 bloques a 0,16 s y 2.608; la pasada única, 0,18 s. Abrir la
    pantalla pedía ~4,3 s de base (2,16 s × 2); con la pasada única, 0,18 s.
  - La app que pide una sola vez (`loadItemsWithCounts`) está commiteada en
    la rama `claude/nifty-kare-553a99`, con su registro `internal`, y espera
    la palabra del dueño para publicarse. Hasta entonces la app publicada
    pide las dos lecturas, ahora de 0,16 s cada una.
  - Queda: borrar `catalog_category_counts_v1` cuando ningún equipo use una
    versión anterior (se lee en `workshop_command_attempts.app_version`).

- 2026-12-09 · R-46, la tienda calculaba las facetas de cada producto en cada
  visita (la ficha era el 17,5 % del tiempo de la base). → Se guardan con el
  documento del buscador (`catalog_search_documents.facet_values`), que ya se
  rearma con las mismas escrituras, y la tienda lee lo guardado
  (`20261209203700`).
  - Lo que la tienda no muestra, un documento borrado o uno anotado como viejo
    en `catalog_search_documents_pending` se calcula como antes.
  - Se aplicó a las 19:56. Con los datos reales, la migración comparó 24
    relacionados, 10 «calza con» y los filtros y listados de 12 categorías
    contra lo que respondían antes, y salieron iguales. La prueba nueva dio 16 de 16, y las cuatro
    suites que tocan esas funciones también pasaron.
  - Medido antes → después, en las mismas lecturas: la ficha de la luz
    trasera, de 124 ms y 17.365 bloques a 80 ms y 11.120; sus relacionados,
    de 78 ms y 15.292 bloques a 39 ms y 9.380; los filtros de una categoría,
    de 62–67 ms a 52 ms, con un 31–40 % menos de bloques.
  - Queda, del mismo vicio: el resto de los relacionados (~9.000 bloques
    recorriendo los productos ofrecidos) y el número de «Correo», que se pide
    cada 3 minutos desde cada ERP abierto (R-08).

- 2026-12-09 · R-42, lo temporal de la portada dependía de que alguien se
  acordara de sacarlo. → «Cuándo se muestra» («Desde» y «Hasta», hora de
  Chile) en cada diapositiva y cada bloque. La tienda saca lo vencido a su
  hora: Cloud Run `storefront-html-00150-gfl` desde las 15:41, y el editor
  en la 1.0.93. De paso, los títulos en dos líneas ya se leen como dos
  palabras con lector de pantalla.

- 2026-12-09 · Inspección (bicicletas del trabajo): la ficha de 9 bicis
  mostraba lo que dejaron 9 trabajos borrados (48 observaciones, 18 estados,
  4 intervenciones y un freno «instalado» que nunca se instaló), porque
  borrar no tocaba la memoria. → `20261209093000_archived_job_forgets_bike_memory`:
  borrar llama a `apply_job_bike_memory_v1` con un plan sin bicis, la misma
  regla del guardado, y lo de los 9 se olvidó una vez. Restaurar la rearma
  desde la app (rama `inspeccion-2026-12-09`, sin publicar).

- 2026-12-09 · R-33: la suite de endurecimiento de permisos dejó de ser
  guardia (sus asertos 115, 116 y 127 fallaban desde hacía semanas).
  Postgres le da EXECUTE a PUBLIC a toda función nueva, y la línea de julio
  que quería quitarlo (`alter default privileges in schema public revoke
  execute on functions from public`, `20260726020000`) no hace nada: un
  default por esquema no resta lo que da el global. Once funciones con
  privilegios nacieron para cualquiera: ocho de disparador, la búsqueda de
  compras del asistente con período, la de portales de proveedor de 13
  argumentos y la envoltura de herramientas; ninguna entregó datos. Las otras
  26 que `anon` podía llamar son de la tienda y de los enlaces públicos y lo
  están a propósito, revisadas contra quien las llama: dos parecían sin uso y
  las pide la ficha de producto, que corre como el visitante. Entraron a la
  lista permitida. → `20261209010000_privileged_functions_closed_to_public`:
  - las once quedan como sus hermanas;
  - 34 funciones de proveedores leen el rol con `auth.role()` en vez de
    `auth.jwt()`, que es el mismo claim (probado en producción como el taller,
    como `service_role` y como un extraño);
  - el despacho de avisos devuelve la sesión como la encontró, y
    `send_job_quote_v1` ya no la repone;
  - `products_with_sets` queda sin `anon`; antes ya se negaba, porque `anon`
    lee 56 de las 103 columnas de `products` y ninguna de costo ni de
    proveedor;
  - `assistant_preferences` fuerza RLS, y los dos disparadores de la
    proyección de mensajería quedan sin `service_role`.

  Cerrar el default global rompía 18 de 47 suites cuyas funciones de ayuda
  corren como usuario (medido en la copia), así que la guardia de raíz quedó
  en el despliegue: `deploy_migration.sh` no sella si una función con
  privilegios queda para PUBLIC o una de disparador para un usuario
  (`scripts/db/deploy_invariants.sql`, que antes de aplicar nombró las once).
  El aserto 331 de proveedores esperaba que `service_role` llamara al dueño
  del respaldo, y `20260930170000` lo cerró a propósito: ahora pide que todo
  pase por `create_backup`. El reverso deja los 36 cuerpos con su md5 y las
  13 ACL como estaban (probado en la copia). Desplegada con su relectura el
  2026-12-09 a las 06:18. Los 14 trabajos programados siguieron bien.

- 2026-12-09 · R-30, R-31 y R-32, en la revisión de ese día: sus migraciones
  están en producción (`20261207235000`, `20261207230000` y `20261207233000`,
  `APPLIED`). R-30: las suites de facturas, stock, compras y líneas vuelven a
  correr enteras en la copia, y la de los feriados pasó con la plantilla
  nueva; las cuatro del camino antiguo de restauración que siguen rojas
  quedan en R-34. R-31: recuperar un trabajo desde un respaldo revisa cada
  efecto por su cláusula (24 de 24, tenía 7 fallas); la regla vive en
  `AGENT_DATABASE_CONTRACT.md`. R-32: el respaldo del taller guarda la
  aprobación, lo no aceptado y el comprobante de entrega; quedan fuera a
  sabiendas la lista de compras, los códigos que vencen, las propuestas del
  asistente, el registro de un relleno y `wheel_builds`.

- 2026-12-08 · R-38: una referencia de fabricante con un campo retirado
  tumbaba el guardado. El catálogo revisado de cadenas (`20260916080000`)
  retiró `chain_connector_target`, pero las seis referencias KMC de
  conectores del 2026-09-06 lo siguen trayendo; el escritor mezcla la
  referencia antes de revisar lo retirado, y elegir una en el formulario de
  producto y guardar fallaba con «El campo retirado se conserva como legacy
  y no admite cambios». Ningún producto las usaba (0). Lo encontró
  `chain_connector_spec_contract` al volver a correr (R-34). →
  `20261207239000_references_never_write_retired_answers`: una referencia
  nunca escribe una respuesta retirada, y el validador del producto deja de
  exigirla. En el escritor y no en los datos, para que el próximo retiro no
  deje otra referencia inservible; el texto omitido repite lo que la
  referencia ya declara en `claims`. Desplegada con su relectura el
  2026-12-08; su prueba es la de los conectores (45 de 45).

- 2026-12-07 · El autor del historial del trabajo
  (`mechanic_job_timeline.created_by`) apuntaba a `customers`: ninguna de
  las 11.934 líneas lo usaba, y la primera que lo usó (una aprobación
  registrada por un coworker, B1.2) habría fallado. Lo encontró la prueba con
  la forma de producción; las de la base local pasaban porque el autor iba
  vacío. → `20261207090000` la apunta a `auth.users`.

- 2026-12-06 · R-07: Realtime decodificaba los cambios de 21 tablas cada
  vez que sondeaba, aunque la app ya oía 17 por su tema. Con una sola
  conversación del chat abierta, el sondeo era lo que más tiempo le costaba
  a la base: el 24,4 % desde el 2026-12-03 (140.233 vueltas); sin ninguna
  suscripción abierta no sondea (el contador no se movió en minutos ese
  domingo). Condición cumplida: el único equipo que guarda trabajos, el Mac
  del taller, iba en la 1.0.76 desde el sábado
  (`workshop_command_attempts.app_version`). → `20261206081000` deja la
  publicación con las cuatro tablas del chat, ensayada antes en producción
  dentro de `begin … rollback`. Un domingo a las 05:09, sin nadie
  trabajando. La app suelta el respaldo por `postgres_changes`, que ya no
  podía oír nada, y una prueba hace fallar a la migración que vuelva a
  publicar una tabla: las dos salieron en la 1.0.79 (2026-12-06). Lo que sigue: el lunes, medir la
  vuelta del sondeo (tiempo y bloques) con el taller abierto; y darle al
  cliente de la tienda un tema propio para que el chat también salga y el
  sondeo desaparezca.

- 2026-12-05 · Una parte de la revisión de integridad que se colgaba no
  dejaba rastro: GitHub la cortaba a los 45 minutos y el registro de
  `flutter test --machine`, en un temporal que se borra al salir, se perdía
  antes del resumen. Así se cayó la publicación de Mac y Android de la 1.0.76
  sin que fallara ninguna prueba (la misma parte tardó 17 minutos en la
  revisión de la web) → `run_flutter_test_gate.sh` corre la suite en segundo
  plano y, al recibir la señal del corte, nombra las pruebas que empezaron y
  no terminaron, con archivo y línea. Probado cortándola con SIGTERM y SIGINT
  sobre un `flutter` que se cuelga a propósito. Lo que sigue: la próxima vez
  que una parte se corte, arreglar la prueba que nombre.

- 2026-12-05 · El asistente contestaba de una vez al final: la app mostraba
  una barra gris hasta tener la respuesta entera, medio minuto sin saber qué
  pasaba cuando buscaba en internet (parte del «super bumpy», el dueño) →
  el gateway contesta por partes cuando la app lo pide
  (`x-vinabike-ai-stream: 1`): qué está haciendo, en palabras del taller, y
  el texto mientras Claude lo escribe; al final, la misma respuesta de
  siempre, que es lo único que se guarda. Medido en vivo con «busca en
  internet la presión para un 29x2.4 tubeless…» (Opus, US$0,14):
  «Pensando…» 4 s, «Buscando en internet…» 11 s, «Pensando…» 8 s y el texto
  escrito en unos 2 s; Supabase no retiene el texto en el camino. Lo que más
  demora es que el modelo lea lo encontrado, no que escriba.

- 2026-12-05 · El asistente no se sentía como un asistente: a «¿quién es
  Messi?» revisaba primero los clientes del ERP y ofrecía buscar en vez de
  hacerlo, y «busca en internet» buscaba esa frase tal cual, porque la
  búsqueda sólo tomaba el último mensaje («super bumpy… no se siente como usar
  cualquier agente de IA», el dueño) → el modelo escribe el tema con el
  contexto de la conversación y el servidor lo filtra igual que al mensaje;
  una pregunta general no pasa por el ERP y se busca sin pedir permiso.
  Probado en vivo: «quien es messi» va directo a la web (US$0,16) y «¿y
  cuántos goles hizo en el último Mundial?» busca sobre Messi sin nombrarlo
  (US$0,09).

- 2026-12-05 · R-16: 25 productos (11 a la venta) cargaban su foto desde el
  servidor de AliExpress. Quien la abría veía de dónde se compró, se veía
  borrosa (220 px) y se iba a perder el día que ese servidor la borrara.
  Causa: al crear productos desde la lectura de una factura
  (`ocr_upload_widget.dart`), el ERP guardaba la foto de la factura con su
  dirección y sólo subía una foto cuando la persona elegía un archivo. → La
  regla vive en la base (`20261205084500`): toda foto de producto con una
  dirección ajena, la escriba quien la escriba, anota una copia y llama a
  `product-photo-copy` con un boleto de un solo uso. La función baja la
  original y la sube, con su versión optimizada, a
  `vinabike-assets/inventory/products/{main,optimized}/<taller>/`. Para bajar
  la original quita el sufijo de tamaño y pide JPEG sin comodín: con `*/*` o
  `image/*`, ese servidor entrega un WebP recomprimido de 47 KB en vez del
  JPEG de 266 KB. La primera pasada copió los WebP y hubo que repetirla. La
  dirección original queda en `products.image_source_url`: sólo el ERP la
  lee, para que el buscador de duplicados reconozca el producto en la
  próxima factura. Las 25 quedaron copiadas en 2 s: 23 en JPEG original y 2
  que en origen ya eran WebP. La portada en vivo ya no carga nada de
  AliExpress. Sin reloj: si una copia falla, el próximo guardado la vuelve a
  pedir, como mucho una vez por hora por foto.

- 2026-12-05 · `product_catalog_identity_index.dart` y
  `aliexpress_sku_reservation.dart` tenían bytes de control escritos en crudo
  dentro de sus strings (un NUL y tres 0x1F). Para `file`, `grep` y git eran
  binarios: una búsqueda en el repositorio los saltaba sin avisar, y el
  generador de notas rechazó el registro que los nombraba («Binary content
  cannot establish a reviewed release change»). → Se escriben escapados
  (`\u0000`, `\u001f`): es el mismo string, así que las claves de
  idempotencia no cambian. La prueba que lo cubre es
  `aliexpress_sku_reservation_key_test`, y
  `test/unit/source_files_are_text_test.dart` impide que vuelva.

- 2026-12-05 · «¿Cuánto vendimos ayer?» contestaba «$0»: la herramienta de
  ventas del asistente calculaba una sola base, la que eligiera el modelo, y
  eligió lo emitido. El 4-dic no se emitió ninguna factura y se cobraron
  $76.000 en cuatro pagos de trabajos facturados entre el 26-nov y el 3-dic;
  del 24-nov al 4-dic las dos cifras difieren casi todos los días → la v2 de
  `assistant_analyze_sales_period` trae siempre la otra base del período
  (`20261205090000`; la v1 se retiró en `20261205093000`) y la instrucción
  del asistente pide nombrar las dos cuando la pregunta no dice cuál. Probado
  en vivo: «Cobrado: $76.000 en 4 pagos. Facturado: $0».

- 2026-12-05 · Al sacar Gemini (2026-12-04) se apagó la búsqueda en internet
  del asistente sin reemplazo. El dueño lo encontró al día siguiente con
  «según reddit, ¿cuál es la mejor forma de prevenir un pinchazo?» y un
  asistente que decía no tener herramienta: «la idea de hacer la transición
  es que no se perdiera ninguna función». La migración se había dado por
  terminada con una función menos → la búsqueda web de Claude en
  `public_research.ts` y en el gateway. La base acepta su recibo y el medidor
  lo suma (`20261205080000`). La regla quedó en
  `.github/copilot-instructions.md`: cambiar de proveedor reemplaza cada
  función en la misma tarea. Medido en vivo: la primera búsqueda con Sonnet
  costó US$0,19 y trajo tiendas en vez de foros; con Haiku y el investigador
  orientado a foros, US$0,035 por búsqueda y una respuesta completa de
  US$0,07. Reddit no está al alcance de la búsqueda de Claude.

- 2026-12-05 · El tope del mes del espacio de la Consola vivía en dos lados
  (`chat_review_runtime.monthly_cap_usd`, global, y nada en el medidor) y la
  página de los chats lo comparaba sólo con lo de los chats, aunque el mismo
  espacio paga también el asistente y las tareas: se veía más holgado de lo
  que estaba. Y alcanzar el tope era un error cualquiera: el asistente decía
  «intenta de nuevo», las tareas «sin saldo en Google» y los chats lo
  anotaban como pasajero, sin aviso → un solo lugar
  (`ai_credit_settings.workspace_cap_microusd`) y una sola suma por fuente
  (`private.ai_claude_spend`) para el medidor y la página (`20261205060000`);
  un solo clasificador de «Claude se detuvo por plata»
  (`supabase/functions/_shared/claude_stop.ts`) para los tres llamadores, y un
  aviso al dueño, también en su teléfono, una vez al día por motivo. Medido:
  diciembre iba en US$4,49 de US$60 (asistente 2,02; chats 2,47; tareas 0).

- 2026-12-05 · El asistente anotaba el costo de cada respuesta cobrando todo
  como entrada nueva: lo leído del caché (a 1/20 de la entrada en Opus 5.5 y
  Sonnet 5.5) y lo escrito (a 1,25×) iban al precio completo, y el ciclo
  salía inflado cerca del doble (US$1,95 anotados contra ~US$1,10 reales).
  Además el traductor `gemini-proxy` (borradores de correo, documentos,
  fichas de proveedor, cartola) llamaba a Claude sin anotar nada, y Claude en
  los chats tenía su propia tabla de precios → una sola lista,
  `supabase/functions/_shared/claude_pricing.ts` (precios oficiales del
  2026-12-04, llamada por llamada por el tramo de Haiku), que usan los tres;
  el traductor anota en `ai_usage_events` (`20261205040000`). Medido en vivo:
  una pregunta con Sonnet 5.5 costó US$0,066682 exactos (la primera llamada
  escribió 22.031 tokens al caché, la segunda los leyó); el cálculo viejo
  marcaba US$0,097524. El saldo de la cuenta no lo entrega ninguna API: el
  medidor del asistente lo calcula con este registro
  (`docs/architecture/canonical-ui-surfaces.md`, «Modelo y crédito de
  Claude»).

- 2026-12-04 · Que un cliente no vea al proveedor era una lista fija de cinco
  palabras en el código de cada pantalla; la vitrina, hecha después, no la
  usaba y mostró a un proveedor como marca (reporte del coworker; el mismo
  dato esperaba un sí desde el 2026-11-30) → `20261205030000`: la base lo
  quita al guardar el producto, para todos sus caminos, con las palabras
  sacadas de la tabla de proveedores y un interruptor en su ficha para el que
  también es marca. 183 productos limpiados, búsqueda de cada proveedor en
  cero (`docs/wiki/sitio-web/paginas/catalogo-y-fichas.md`, «El cliente
  nunca ve a quién le compramos»). Queda la lista fija de la tienda
  (`isPublicProductBrand`) como defensa de «Genérico», «China» y «Taiwan».
- 2026-12-04 · El asistente borraba la conversación cada vez que el perfil
  se volvía a leer, aunque fuera el mismo (mismo usuario, taller y
  permisos); con los reportes, se perdía uno a medio acordar → la sesión lo
  conserva y sigue cerrándose ante cualquier diferencia o sin perfil
  (`ai_assistant_session_service.dart`; pruebas en
  `test/unit/ai_assistant_session_scope_test.dart`). La raíz del parpadeo
  sigue abierta en R-15.
- 2026-12-04 · La corrección del buscador juzgaba una palabra con una regla
  más estricta que la búsqueda: «rock shox» se buscaba como «lock shoe» y no
  encontraba nada (reclamo del dueño) → `20261204233000`: no se corrige lo
  que la búsqueda encuentra y dos palabras de la tienda escritas juntas se
  separan. En vivo «rock shox» 0 → 17; la batería de 161 búsquedas de
  cliente, sin cambios. Mismo vicio en la caja, arreglado y publicado (Cloud Run
  `storefront-html-00145-llx`): lo que no encontraba nada se decía y se anotaba en
  «Búsquedas» con la palabra corregida, que nunca coincidía con lo escrito, y
  esas búsquedas no llegaban nunca a la lista del dueño
  (`docs/wiki/sitio-web/paginas/catalogo-y-fichas.md`, «Lo que la búsqueda
  encuentra no se corrige»).
- 2026-12-04 · El ERP dependía de Gemini (sin saldo, y el dueño no lo quiere)
  → el asistente con Claude Opus 5.5 y Sonnet 5.5 (con caché de prompt),
  `gemini-proxy` sólo con Claude, productos sin huellas y la llave de Gemini
  borrada del servidor; probado con preguntas reales después de borrarla.
- 2026-12-04 · Las huellas de Gemini viajaban con cada lista de productos →
  `20261204230000`: 15,7 de 21,7 MB por carga completa del inventario; ahora
  6,0 MB. Las 1.691 huellas quedaron en
  `private.products_embedding_archive_20261204` (se puede borrar si nadie las
  echa de menos en un mes).

- 2026-12-04 · La base avisaba la misma fila varias veces por transacción →
  `20261204130000`; medido: un cambio de estado pasó de 6 avisos del
  trabajo a 1.
- 2026-12-04 · Siete tareas recalculaban todo cada minuto → una sola pasada.
- 2026-12-04 · Las listas del ERP sondeaban con reloj → escuchan el aviso de
  la base (1.0.72).

## 5. La revisión periódica

Una tarea programada del equipo del dueño (`vinabike-revision-de-raiz`,
semanal, de madrugada en Chile) abre una sesión que sigue esta sección. Se
puede correr a mano pidiéndole a un agente «haz la revisión de raíz».

Esta revisión no compara si una misma cosa se decide igual en todas partes, y
el 2026-12-06 el dueño encontró solo lo que ella no vio: dos reglas de
«trabajo activo» y el asistente contando 17 con 14 en su tabla. Eso lo busca
la **inspección nocturna** (`vinabike-inspeccion-del-erp`, de domingo a
viernes, `docs/development/INSPECCION_DEL_ERP.md`). Toma un área por noche,
empezando por el taller, mide las contradicciones con datos reales y arregla
lo que cabe.

**Límites de una revisión sin nadie mirando:** sólo lee. Pocas consultas y
de a una (una revisión de más ya dejó a la base sin responder). No publica,
no escribe en producción, no manda nada a clientes ni proveedores, no toca
datos. Si cae dentro del horario del taller, hace sólo lo más liviano.

**Qué mira, en este orden:**

1. **Salud:** `just db-preflight`, `just db-machine`, errores 5xx de la API y
   de las funciones (`just db-logs`), los 5xx que vio un cliente en la tienda
   (`bash scripts/dev/store_failures.sh`), `work_runs` con error, GitHub Actions
   en rojo (incluido «Secret Scan»), y que `release.json` de la web del ERP y
   de la tienda digan la versión esperada.
2. **Desperdicio:** qué pide la app y cuánto
   (`scripts/db/log_queries/erp_requests_ranked.sql`), latencia por entrada
   (`api_latency_by_entry.sql`), avisos por fila
   (`supabase/manual_checks/diagnostics/notices_per_row.sql`) y lo que más
   tiempo consume en `pg_stat_statements`. Se compara con la revisión
   anterior: lo que creció sin que creciera el negocio es un hallazgo.
3. **La tienda de punta a punta**, en el navegador, como un cliente: inicio,
   una categoría, un producto, buscar, carro y checkout hasta antes de pagar;
   en teléfono y escritorio. Más `scripts/knowledge/lint_site_wiki.py` y los
   pendientes de `docs/wiki/sitio-web/`.
4. **El ERP:** lo que la gente hizo esa semana y dónde tropezó: guardados
   pendientes en bandeja, comandos rechazados, tareas vencidas, errores de
   las funciones que usa. La app sólo se abre si hace falta ver algo, y sólo
   se navega. Además, la sombra del ciclo del trabajo (B0.2 de
   `docs/architecture/ciclo-del-trabajo-por-etapas.md`): cuántos
   presupuestos entraron al taller sin aprobación registrada
   (`mechanic_job_workshop_entries`, `was_quotation and
   entered_without_approval`, por semana) y cuántos cambios de estado fueron
   hacia atrás o reaperturas (`mechanic_job_stage_moves`). Primera medida,
   2026-12-07: 54 de 61 en seis semanas. Desde B4.1 cada fila trae
   `needs_reason` y `stage_rules_mode`: se cuentan los cambios que habrían
   pedido motivo esa semana (`needs_reason`, por `move_kind`) y se leen uno
   por uno. Si después de la semana en sombra (desde el 2026-12-07) no hay
   uno que la regla habría preguntado sin razón, se enciende con
   `job_stage_rules_set_mode_v1('on')` como el administrador del taller y se
   anota en el registro del plan del ciclo del trabajo. Primera: 8 de 88.
   Revisión del 2026-12-09 (siete días, con el taller en la 1.0.79): 6 de 8
   presupuestos entraron al taller sin aprobación registrada. En sombra, dos
   cambios habrían pedido motivo: un Terminado → Presupuesto (tres cambios
   del mismo trabajo en el día, el motivo tiene sentido) y una cancelación
   desde «Retiro sin servicio», donde el estado anterior ya dice el motivo:
   candidata a no preguntarse antes de encenderla.
   Revisión del 2026-12-13 (siete días): 5 de 7 presupuestos entraron al
   taller sin aprobación registrada. En sombra, tres cambios de 51 habrían
   pedido motivo: los dos del 12-07 ya leídos y un Terminado → Esperando
   Aprobación del 12-12, el trabajo que no se dejaba facturar (cerrado ese
   día): el motivo tiene sentido. Sigue en sombra: antes de encenderla, la
   cancelación desde «Retiro sin servicio» deja de pedir motivo.
   Revisión del 2026-12-20 (siete días): 6 de 9 presupuestos entraron al taller
   sin aprobación registrada. En sombra, cinco cambios de 85 habrían pedido
   motivo, los cinco razonables (cuatro vueltas atrás desde terminado o en
   curso y una cancelación desde «Esperando aprobación»). La excepción de
   «Retiro sin servicio» sigue pendiente antes de encenderla.
   Revisión del 2026-12-27 (siete días): 2 de 11 presupuestos entraron al taller
   sin aprobación registrada (eran 6 de 9). En sombra, seis cambios de 84
   habrían pedido motivo: dos vueltas a «Pendiente» y cuatro cancelaciones, una
   desde «Entregado». Faltó leer esos seis uno por uno.
5. **El registro (§4):** lo que cambió de tamaño, lo que ya se puede cerrar,
   lo que falta medir.
6. **La plata:** `just db-accounting` (`scripts/db/accounting_integrity.sql`).
   - Cada fila es un descuadre entre el libro y los documentos: ventas,
     compras, gastos, pagos y asientos sin dueño. Cero filas = libro sano.
   - Un descuadre nuevo se arregla en una sesión de trabajo, con la prueba de
     `docs/development/AGENT_SESSIONS.md`; la revisión sólo lo reporta.
   - Desde el 2026-12-06 esperan un dato del dueño:
     - FV-00326 y FV-00391, cobradas de más;
     - PG-00006, «pagada» sin pagos;
     - AS-01303, el asiento de un gasto de Aliexpress borrado sin
       reemplazo.
7. **Los precios de servicios**, en la primera revisión de cada mes
   (`docs/architecture/hoy-stock-y-precios.md` «Precios de servicios»):
   - Leer las páginas anotadas en `service_market_prices.url` y decir cuáles
     cambiaron de precio.
   - Por cada cambio con más de 30 días (`product_price_changes`), cuántas
     veces al mes se vendía ese servicio antes y cuántas después. Uno que cayó
     es un hallazgo; uno que se vendió igual confirma el criterio.
   - Los servicios que volvieron a cobrarse sobre la lista en la mayoría de las
     ventas son candidatos a un precio nuevo.
8. **Lo que se puede agregar o mejorar:** hasta tres propuestas, cada una
   nacida de un dato real de la semana, no de una lista genérica.

**Qué hace con lo que encuentra:**

- Lo anota aquí con su cifra y su fecha, y hace commit **sólo de este
  archivo** (`git commit -- docs/development/AGENT_ROOT_FIX_PLAN.md`; nunca
  `git add -A`: el checkout es compartido y puede tener trabajo ajeno).
- Lo que §3 deja al agente a cualquier hora, lo arregla.
- Lo demás lo deja preparado y termina con **un** informe corto en español
  simple: qué falla, qué arregló, qué propone y la única pregunta que
  necesite su sí. Lo que se ve (pantalla, página, promoción) se propone
  primero en un lienzo de Claude Design.
- Una falla grave en curso (la tienda caída, guardados que no llegan) no
  espera al informe: se avisa al tiro.

## 6. Cuando llega un modelo nuevo

La primera sesión de un modelo nuevo en este repo, antes de su primera tarea
grande:

1. Lee este archivo entero y los punteros de §1.
2. Vuelve a medir las tres entradas más caras de §4 con sus consultas: las
   cifras de un modelo anterior son un punto de partida, no la verdad.
3. Busca lo que el anterior no vio, con las señales de §2: viajes por
   pantalla y por guardado, lecturas por aviso, sondeos con reloj, listas
   enteras, escrituras en varios pasos desde la app, disparadores que
   escriben la misma fila, consultas sin índice, funciones lejos de la base,
   peso y tiempo de carga de la tienda.
4. **Mide las fichas técnicas a ciegas** antes de cambiar el modelo que las lee: una
   muestra con `product_sheet_reads.mode = 'try'`, comparada con lo que hay. Lo que
   choca se mira con la foto, y lo que se repite es una regla mala. El dueño,
   2026-12-23: «tienen que siempre estar con ojo crítico, sobre todo cuando hayan
   cambios de modelo a modelos superiores»
   ([contrato](../architecture/product-technical-specifications-contract.md), §5).
5. Corrige lo que aquí esté equivocado o viejo, con fecha. Un plan que nadie
   corrige es otro documento falso.

## 7. Cómo se mantiene

- Causa, no síntoma; cifra y fecha; puntero al documento dueño.
- Sin relato de sesiones. Sin datos de clientes, identificadores de
  producción, teléfonos ni dónde está alguien: el repositorio es público.
- Una entrada cerrada dice con qué se cerró y cuánto bajó.
