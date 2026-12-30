# Claude en la operación

Plan vivo de la participación de Claude en el trabajo diario del taller (dueño,
2026-12-14: que sea «cada vez más automática», por módulos, «de a poco», y que
no choque con los coworkers). Lo visible está en el lienzo privado «Claude en la
operación». **Las cifras del negocio, los clientes, los proveedores y el
criterio comercial no van en este archivo: el repositorio es público.** Viven en
la base y en la memoria del agente.

Qué hace solo en los chats, con qué compuerta y cómo se deshace:
[lo-que-claude-hace-solo.md](lo-que-claude-hace-solo.md). Cómo los lee:
[claude-en-los-chats.md](claude-en-los-chats.md).

## Orden

Se ordena por la plata que hay en cada parte, medida en el ERP, no por lo que es
más fácil (dueño, 2026-12-16: los mensajes son «la punta del iceberg»). Uno a la
vez; el siguiente no parte hasta que el anterior pase su examen.

| | Módulo | Queda hecho | Su examen |
|---|---|---|---|
| 1 | El comprador | Un pedido por semana calculado por necesidad, y un plan para lo que no se vende | Meses pasados: lo que habría pedido contra lo que se vendió |
| 2 | Presupuestos | Se revisa antes de enviarlo y lo indispensable queda listo para cuando el cliente duda; lo que se saca queda anotado en la bicicleta | Lo que una persona sacó de cada presupuesto contra lo que Claude habría sacado |
| 3 | Cuentas | El mes cerrado y explicado | Los meses ya conciliados |
| 4 | Que vuelvan | Aviso de la próxima mantención, a quien dijo que sí al retirar; listo antes del invierno | Los avisados a los cinco meses contra los de siete |
| 5 | Vitrina | Lo que dice el ERP está en el estante; después, todo lo que hay, publicado | Lo contado contra la ficha, y lo que tiene stock y no está en la web |

Los mensajes ya están prendidos y se siguen puliendo; no son un módulo.

## Comprar por necesidad, no por código

El concepto es del dueño (2026-12-16): «el concepto detrás es si tenemos ejes
traseros o delanteros perforados QR… más allá de la marca, más allá de qué
proveedor se compra».

- Una **necesidad** agrupa las fichas que sirven para lo mismo: familia más las
  características que deciden si calza (aro, ancho, válvula, velocidades,
  montaje). Sale de `spec_facts`, llena en cerca del 95 % de esas familias, y del
  wiki de compatibilidad; del nombre sólo cuando falta el dato.
- Cada necesidad tiene **gamas** (barata, media, buena) y cuántas unidades van
  en cada una. El criterio del dueño manda sobre el cálculo; si las ventas no lo
  pueden confirmar, se prueba con una o dos unidades y se mide.
- Las ventas antiguas de una ficha unida (`merged_into_product_id`) se suman a
  la que quedó. Sin eso, la cadena más vendida parecía no venderse.
- **El examen** (2026-12-16): con lo que se sabía a fines de agosto se calculó
  lo que se vendería de septiembre a noviembre en nueve familias. Por código, el
  error fue el 99 % de las unidades; por necesidad, el 43 %. Un tercio de los
  códigos vendidos no tenía ninguna venta antes.
- Por código, el ERP ve quiebres que no existen: una cámara «agotada» con otras
  cuatro equivalentes en el estante. La plata perdida por quiebres, contada así,
  salía cinco veces más grande que la real.
- **Cómo quedó** (`20261216190000`, `hoy-stock-y-precios.md` «Lo que no puede faltar»): la
  necesidad sale de la familia y la ficha. Es «siempre» si se usó en seis meses
  distintos o doce veces en el año; «a veces» o «a pedido» si no. Una persona
  puede corregirlo y poner su mínimo, y su decisión manda.
- **Cuánto pedir** (`20261220120000`, dueño, 2026-12-20: «tiene que ser un experto
  en forecasting, considerando estacionalidades, eventos… técnicas oficiales»).
  Reemplaza a «cinco semanas, hasta completar dos meses», que pedía parejo lo
  barato y lo caro, lo que rota y lo que no:
  - se cubre el tiempo entre un pedido y el siguiente **más lo que demora en
    llegar**, medidos en las compras de cada proveedor (`20261228120000`); si una
    persona decide otro plazo, manda ella;
  - la venta de 52 semanas se lee con sus ceros, sin las semanas de un evento ni
    las que estuvo agotado con prueba;
  - cada unidad se compra si la probabilidad de venderla por su margen alcanza a
    pagar la plata parada: **la primera unidad vale más que la quinta**;
  - un evento (Lo Vásquez) va aparte, con su fecha y con cuándo hay que haber
    pedido; lo que no alcanza a llegar antes del día no se pide por él;
  - lo que no cabe en el presupuesto de la semana queda debajo de la línea, en
    orden de margen que salva por peso.
- **Cómo se midió** (2026-12-20): la regla vieja y la nueva, repetidas semana a
  semana sobre un año de ventas reales con el mismo presupuesto. La nueva atiende
  más pedidos y pierde menos margen comprando algo menos. Con la regla vieja el
  asistente proponía luces delanteras que sobraban para más de un año.
- **El plazo se mide, no se supone** (2026-12-28). La regla nació suponiendo 14 días
  entre compras y a los proveedores se les compra cada 33 a 64. Un año de ventas
  repetido con las 67 cosas que se compran seguido: a ese ritmo, el plazo supuesto
  dejaba ir $1,1 millones de margen al año, y el medido, con tope de 45 días, unos
  $120 mil, con $590 mil más en el estante. Aguantó ventas al azar, el doble de costo
  por la plata parada y pedir más seguido. Lo propuesto ese día pasó de $243.856 a
  $494.898, con $388.000 a la semana para comprar.
- **Estacionalidad: todavía no hay con qué medirla** (2026-12-28). El ERP tiene ventas
  desde noviembre de 2025. En ese único año, lo que se repone vendió 112 unidades al mes;
  enero y febrero, 100 y 79, y de septiembre a diciembre, 132. Con un año no se separa la
  temporada del crecimiento: manda el promedio de 52 semanas. Se vuelve a mirar en
  marzo de 2027, con dos veranos.
- **Una pieza se compara por lo que calza, no por su nombre.** Las pastillas se
  juntan por la forma de la placa (`20261220095000`): un código sólo vale con su
  marca, porque DUST y ZTTO usan el mismo número para placas distintas
  (`docs/wiki/compatibilidad/paginas/frenos-de-disco.md`).
- **AliExpress por la vía oficial** ([contrato](aliexpress-connection-contract.md)):
  primero lo que ya se compró, porque de eso se sabe que calza y cuántas unidades trae
  el paquete; se lee cuánto cuesta hoy la misma variante y en qué va cada pedido. Buscar
  marcas nuevas y dejar un pedido hecho sin pagar vienen después, si al comparar dos
  carros del mismo día no sale más caro que comprar en la página con sus ofertas.

## Presupuestos: lo indispensable, cuando el cliente duda

Medido el 2026-12-16 con los presupuestos grandes (las cifras y la propuesta
están en la página 7 del lienzo). Muchos no se hacen enteros: el cliente pide
«algo más básico» y quien más sabe lo arma a mano, conversando por chat. Lo que
saca no le sale a nadie después, ni cuando el cliente dice que vuelve por el
resto.

- **Sale uno solo, el que corresponde a lo que pidió** (dueño, 2026-12-22: «a
  veces le ofrecemos a los clientes el presupuesto esencial y a veces el de
  absolutamente todo lo que tiene que hacer»; corrige «el completo sale primero»,
  del 2026-12-16). Quien pidió dejarla operativa recibe el esencial; quien pidió
  mantención completa, el completo; los demás, el recomendado. Los otros dos quedan
  listos para quien atiende y no se le mandan los tres precios al cliente: con el
  menor a la vista lo elige también quien iba a aceptar más. La escala, con qué va
  en cada uno, está en `BIKE_WORKSHOP_MASTER_SCHEMA.md` §7.6.
- **Lo que pide al dejarla se cotiza ahí mismo** (2026-12-22). «Recibir» muestra el
  precio mientras se escribe el pedido, así que quien atiende no necesita saber cuánto
  vale un centrado. Lo que hay que revisar primero no lleva precio.
- **Más barato son dos cosas distintas:** hacer menos ahora y poner un repuesto más
  barato. La escala decide lo primero. Para lo segundo manda lo que la bici trae
  puesto: no se le baja la calidad a una bici que ya usa algo mejor, y a una de
  supermercado se le puede ofrecer lo económico (dueño, 2026-12-22). En las cadenas lo
  decide el número de piñones; en lo demás, quien atiende o el asistente, con las otras
  de la bodega a la vista. **Ojo con el precio:** la cadena económica (HV408) está más
  cara que la buena (Z8.3), así que «la más barata» no es siempre la inferior.
- **Medido con lo que ya pasó** (2026-12-22): en 13 trabajos el cliente sacó cosas,
  entre el 26 y el 90 % del monto. Repartidos con la escala, en 10 el precio final
  cayó entre el esencial y el recomendado, y en 3 bajo el esencial.
- **El motivo de cada línea sale del diagnóstico** (`service_configuration_data`
  y la hoja de la bicicleta), no de una suposición. Desgaste, juego o un freno
  que falla es indispensable; preventivo, limpieza y óxido puede esperar. Una
  línea sin motivo anotado la decide una persona.
- **Antes de enviarlo se compara con el diagnóstico:** lo que el mecánico marcó
  para reemplazar y no está cobrado se avisa con su botón. Pasa con las pastillas
  de freno gastadas.
- **Lo que se saca queda pendiente en la bicicleta.** Desde `20261215040000`
  cada envío guarda sus líneas, así que es una resta entre lo enviado y lo hecho.
  De antes queda la historia del trabajo (`mechanic_job_timeline`, `parts_added`),
  que anota cada línea que entra y no la que sale: la que entró y ya no está, se
  sacó (corregido el 2026-12-16; aquí decía que sólo quedó el total). Sale al
  retirar, en la ficha de la bicicleta y al abrir su próximo trabajo, y es el motivo
  del aviso del módulo 4. Esperar a que vuelva no basta, porque la mayoría no
  vuelve pronto: se cuenta en el mesón cuando la retira.
- **Cada corrección es un caso.** Lo que la persona mueve de un lado a otro se
  guarda y se trae cuando aparece uno parecido; es la forma de que el criterio de
  quien sabe quede en el taller.

## Que vuelvan: sólo a quien dijo que sí

- **Sin permiso no se escribe.** [WhatsApp](https://whatsappbusiness.com/policy/)
  (leída el 2026-12-16, versión del 23 de septiembre) exige que la persona haya
  aceptado recibir mensajes, y puede limitar un número por quejas. El taller vive
  de ese número: una lista larga de clientes antiguos no se escribe de una vez.
- **El permiso se pide al entregar, en el mismo comprobante** (`20261218015000`,
  `avisos-del-taller.md` «El aviso de mantención que pide el cliente»). Corregido el
  2026-12-17: aquí decía que iba en un mensaje aparte y que Meta lo cobraría como
  publicidad. Como pregunta al final del comprobante y sobre esa bicicleta, Meta la
  recibió como aviso de servicio. Pocos leen el comprobante, así que juntar
  permisos toma meses: cada entrega sin preguntar no se recupera.
- **El aviso dice qué pidió, cuándo fue la última y qué quedó pendiente**, y nada
  más. Lo pendiente solo no alcanza: casi ninguna bicicleta entregada tiene algo
  anotado. En un [ensayo con sorteo](https://docs.iza.org/dp6699.pdf) (Altmann y
  Traxler, una consulta dental alemana) un aviso simple dobló las horas pedidas en
  un mes, y agregarle argumentos no sirvió. Es otro rubro: acá a la mitad se le
  ofrece a los cinco meses y a la otra a los siete, y se comparan.
- **Está apagado** hasta que el dueño apruebe los dos textos
  (`company_settings.maintenance_reminder = 'on'`). Meta los aprobó el 2026-12-17.
  Ensayado con el interruptor puesto y deshecho el 2026-12-23: de las 48 entregas de
  los últimos diez días, 46 habrían llevado la pregunta.
- **La ley.** Hoy manda la 19.496, art. 28 B: cada mensaje dice cómo dejar de
  recibirlos y se respeta. La de datos personales (21.719) rige desde el 15 de
  octubre de 2027, por la [21.855](https://www.bcn.cl/leychile/navegar?idNorma=1230520):
  para entonces, cada permiso tiene que tener su fecha y su texto.

## Vitrina: primero contar, después publicar

El módulo partía de los productos con stock que no se venden en la web. Publicarlos
habría sido un error: casi todos los había sacado el equipo, uno por uno, porque no
los encontraba. El ERP creía tenerlos por una falla propia y por ventas anotadas en
otra marca (`stock-count-contract.md`).

- **Contar de a un grupo**, uno por día en «Hoy», sin ver lo que dice la ficha. Lo
  que aparece y está listo para venderse vuelve solo a la tienda.
- **Después**, con lo contado: revisar el precio de lo que quedó bajo su costo, sacar
  la foto que falta y un plan para lo que lleva meses quieto. Al elegir un repuesto,
  ofrecer primero lo que ya está en el estante.
- Publicar más no trae más gente: las visitas se trabajan y se miden aparte.

## Que alguien nuevo pueda

El taller tiene que andar igual el día que lo atiende otra persona: un reemplazo, unas
vacaciones o alguien que recién parte. Lo que esa persona necesite está en el ERP, no en
la memoria de nadie.

- **Primero se arregla la pantalla que confunde; la guía es para lo que no se puede
  hacer obvio.** En un [ensayo con 70 personas y cuatro
  aplicaciones](https://www.nngroup.com/articles/mobile-tutorials/) leer el tutorial
  antes no ayudó (91 % de tareas bien hechas contra 94 % sin leerlo) y la tarea se
  sintió más difícil.
- **La ayuda sale en el momento y al lado del paso**
  ([NN/g, 2023](https://www.nngroup.com/articles/onboarding-tutorials/)): la primera
  vez que esa persona está en esa situación, con el dibujo y el paso de verdad.
  Después desaparece. No es un curso ni un control.
- **Al que sabe, una lista obligatoria le sobra; al que parte, lo sostiene.** En [145
  panaderías](https://econtribute.de/RePEc/ajk/ajkdps/ECONtribute_304_2024.pdf) sacar
  dos listas de control subió las ventas 2,7 % y retuvo a los jefes, pero se fueron
  más los que no tenían experiencia.
- **Qué se arregla primero** se busca recorriendo la app como quien parte mañana, y se
  ordena con los datos: cuánto tarda cada paso y cuántas veces queda a medias. El
  primero fue la caja de un proveedor (`supplier-box-contract.md`).
- **Al asistente se le toma examen como si uno hubiera entrado ayer.** Va a ser a quien
  más le pregunte. Se le pregunta en la app, con palabras de mesón y sin decirle dónde
  mirar, y se revisa cada respuesta contra el ERP y el manual: que sea cierta, que diga
  qué hacer y que no advierta de más. El primero fue el 2026-12-29: 24 preguntas,
  US$1,7. Se repite antes de que entre alguien y cuando cambia el modelo que contesta.
  - El día: hasta qué hora se atiende, qué día no se abre, qué hacer antes de cerrar.
  - Un cliente: «está muy caro», pide descuento, quiere devolver, reclama una garantía,
    paga con dos medios, mandó una transferencia, pregunta por el despacho.
  - Un producto: cuánto vale puesto, si hay una rueda usada, no aparece lo que el ERP
    dice que hay, lo compró en otra parte y quiere que se lo instalen.
  - Un proveedor: llegó la caja, falta una pieza, qué se pide hoy, quién le paga.
  - Lo que falla se arregla donde vive: un dato que no lee, en la función; un camino del
    ERP, en `erp_usage_guide.ts`; cómo se hace en el taller, en su manual. Lo que no
    sabe nadie queda como pregunta en «Hoy».

## Cómo se hace experto

Revisado en las fuentes originales el 2026-12-16, por pedido del dueño («sé un
poco más crítico, no me hagas caso en absolutamente todo»).

| Técnica | Evidencia | Acá |
|---|---|---|
| Datos a la vista y pasos obligatorios antes de decidir | [Project Vend 2](https://www.anthropic.com/research/project-vend-2): una tienda real manejada por Claude casi dejó de tener semanas con pérdida al ver el costo y seguir un procedimiento; un agente «jefe» no ayudó | Sí, primero |
| Surtido por características | [Fisher y Vaidyanathan, 2014](https://econpapers.repec.org/RePEc:inm:ormnsc:v:60:y:2014:i:10:p:2401-2415): +5,8 % de ventas en neumáticos en una cadena | Sí; con volúmenes chicos, el criterio de la persona pesa más |
| Fórmula, IA y persona juntas | [Baek y otros, 2026](https://arxiv.org/abs/2602.12631): cada combinación le gana a sus partes. [AIM-Bench](https://arxiv.org/abs/2508.11416): los modelos solos repiten los sesgos de la gente al decidir cuánto pedir | Sí: **la cantidad sale de una fórmula**; Claude agrupa, compara y explica; una persona aprueba |
| Memoria que se revisa contra lo que pasó | [Anthropic, noviembre 2026](https://www.anthropic.com/research/components-of-agent-memory): de 13 % a 48 % con repasos; una nota equivocada se cree después | Sí, chica, con fuente y fecha |
| Instrucciones que se corrigen con los resultados | [ACE](https://arxiv.org/abs/2510.04618), [GEPA](https://arxiv.org/abs/2507.19457) | Después, cuando haya examen |
| Un examen antes de prenderlo | [Anthropic, enero 2026](https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents): con 20 a 50 casos sacados de fallas reales se puede partir | Sí, uno por módulo |
| Entrenar un modelo propio | La API de Claude [no ofrece entrenamiento propio](https://platform.claude.com/docs/en/about-claude/glossary) y OpenAI [fijó el cierre del suyo](https://developers.openai.com/api/docs/deprecations) para el 2026-12-15. [Ovadia y otros, 2024](https://arxiv.org/abs/2312.05934): para hechos, consultar los datos le gana a entrenar | No |
| Un programa de inventario hecho | [Netstock](https://help.netstock.com/en/articles/12441710-supersessions-in-netstock) une un código con el que lo reemplaza y aclara que no sirve para dos que se venden uno por otro; en una [comparación de 11](https://www.guideflow.com/blog/inventory-replenishment-software) ninguno nombra equivalentes ni gamas; [Oracle](https://docs.oracle.com/en/cloud/saas/supply-chain-and-manufacturing/26b/faurp/item-relationship-options-for-replenishment-plans.html) sí, para empresas grandes | No |
| Dejarlo solo | [Andon Labs, 2026](https://andonlabs.com/blog/opus-5-vending-bench): en un negocio simulado, Claude inventó cotizaciones para presionar a sus proveedores | Nunca: a un proveedor no le escribe sin una persona |

### Que no parta de cero cada día

El dueño, al ver que la memoria era un manual: «es como que sea virgen y nuevo
cada día, y lo único que tenga es un manual cada vez más grande». Tiene razón:
un manual que crece se lee entero en cada decisión, cuesta más y acierta menos.
Lo aprendido se guarda donde menos cueste usarlo, en este orden:

1. **Un cálculo del ERP**, si se puede escribir como regla. No se vuelve a
   pensar ni gasta tokens: el orden de «Hoy», el paso de un trabajo, cuántas
   cadenas faltan.
2. **Una ficha al día** de cada cliente, proveedor y necesidad, con lo que ya se
   concluyó y su fecha. Se actualiza cuando pasa algo, no al preguntar.
3. **Casos parecidos** con su resultado: qué se propuso, qué se corrigió, en qué
   terminó. Se traen los dos o tres que se parecen, no todos.
4. **El manual** (`20261216130000`), sólo para el criterio que no cabe en lo
   anterior. Se busca por tema y se trae la parte que sirve. Una cifra no se
   escribe ahí: la calcula el ERP (capa 1) y el manual la muestra al día.

Cada repaso semanal intenta bajar algo de la capa 4 a la 1 y borrar lo que ya no
se usa. La medida son tres cifras por semana: propuestas aceptadas sin cambios,
demora y costo de cada una. Si en un mes no mejoran, se cambia el método.

«Segundo cerebro» es un método para tomar apuntes, no una técnica de agentes.
Aquí se traduce en **una sola memoria para todos los agentes** (chats,
asistente, comprador), en la base, que el dueño lee y corrige: lugar, cliente,
qué es barato, normal y caro en cada cosa según lo que se paga en el taller, y
su criterio con fecha. Lo que viene de las ventas se recalcula solo.

### Cómo se mantiene al día

El dueño: «qué tan bueno es para tener conciencia de cuando las cosas se hacen
por otro lado, de forma natural». Una lista que no se entera de eso deja de
usarse. Son cuatro capas, de la más barata a la más cara:

1. **La lista se calcula al abrirla**, con lo que hay en el ERP en ese momento.
   Cobrar, entregar, contestar o mandar un comprobante la mueve al minuto.
2. **Reglas** que prueban lo hecho con un dato exacto: el pago, la línea, el
   presupuesto enviado, la respuesta.
3. **Volver a mirar** lo que no cabe en una regla, sólo cuando se movió lo que
   ese pendiente espera (`agent_open_checks`). Desde el 2026-12-18
   (20261218185000) cada pendiente sabe qué hechos lo mueven y se vuelve a mirar
   sólo el que cambió, no todo el cliente. Cada cierre dice con qué dato y se
   puede reabrir.
4. **Leer el chat también cuando escribe el taller**: lo que ya se dijo ahí y la
   tabla no muestra queda con su botón (`claude-en-los-chats.md`, «El chat va adelante de la
   tabla»).

Lo que se dice de palabra o por teléfono, y lo que pasa en el piso sin que nadie
lo anote, no lo ve nadie más que quien estuvo. Ahí la lista pregunta, no supone.

**Corrección del 2026-12-18 (20261218180000).** El dueño encontró en «Hoy» unos
audios por escuchar y responder que el mecánico ya había respondido: «no sé si
están descartando las cosas que se están realizando paralelamente». Ese día, la
mitad de los pendientes escritos ya estaban hechos o ya no correspondían, y
ninguno se iba a ir solo. Desde ahí:

- **También se cierra lo que anotó una persona.** Hasta el 16-dic sólo se cerraba
  lo que había dejado Claude, y lo demás se miraba una y otra vez. Ahora se
  cierra si cumple cuatro condiciones:
  - Claude lo vio hecho con un dato que tiene hora;
  - sigue pendiente (no en curso ni detenido);
  - nadie lo cambió desde que se miró;
  - nunca fue reabierto.
  Se reabre desde «Hoy» como lo demás.
- **Lo reabierto no se vuelve a cerrar.** Una persona puede reabrir desde «Hoy» o
  desde la tarea; después de eso, ninguna regla ni revisión lo cierra.
- **Un trabajo sobre la bici deja de corresponder al entregarla.** Mirar el freno
  antes de entregar o sumar una pieza al trabajo se descarta; no se da por
  hecho. Lo que el diagnóstico pedía sigue en la historia de la bici, para la
  próxima visita. Preguntar, avisar, cobrar o corregir la ficha siguen.
- **«Escuchar los audios y responderle» se cierra con la respuesta.** Un detalle
  que duda («ver si es un reclamo») no lo vuelve reclamo; lo que dice el cliente
  sí cuenta.
- **Nada se cierra sólo por viejo.** Diez mensajes sobre otra cosa no contestan
  la pregunta pendiente.
- **El diagnóstico le llega al cliente como presupuesto** (2026-12-20,
  20261220060000). La ficha que lee Claude dice qué presupuestos recibió el
  cliente, cuándo, de qué bici y con qué trabajos. Mandar el diagnóstico está
  hecho cuando salió uno de esa bici, después de prometerlo. Una pregunta, una
  foto o un informe aparte siguen. Uno que falló o espera en la cola no llegó.

**Los audios del cliente se transcriben (20261218187000) y se leen donde se oyen
(20261230020000).** Cuando el audio de un cliente queda guardado, se transcribe una vez;
tarda entre 3 y 5 segundos. `message_transcripts` es la dueña y lo que dijo se proyecta en
`metadata.transcript` del mensaje, que se vuelve a derivar en cada escritura: quien guarda
el archivo escribe `metadata` entera con una copia vieja. Así llega al chat abierto, a la
lista y a la copia del equipo sin otro aviso. Quien necesita lo que dijo un mensaje usa
`message_said_internal(content, metadata)`, nunca `content` solo: lo hacen «Hoy», la
pregunta que espera respuesta, el contestador, la cita de un acuerdo, la respuesta citada,
la búsqueda del asistente y el freno de las reseñas a quien reclamó. Una transcripción no
autoriza sola un presupuesto, un precio ni nada irreversible, y si el proveedor dudó se
dice («Puede tener errores»). El interruptor es `company_settings.audio_transcripts_mode`,
encendido desde el 2026-12-22.

Corregido el 2026-12-29 (R-241): aquí decía que el contestador ya los leía. Su instrucción
los nombraba y el contexto no los traía, así que a una pregunta hecha en audio respondía
que la revisaba el equipo. Con los ocho casos reales vueltos a pasar, contesta dos, en
cuatro ve que no hay nada que responder y deja dos al equipo diciendo qué preguntaron.

Lo que falta para que esté al día sin gastar de más está en el registro de raíz
(R-125): que el cierre lo pruebe un dato con referencia, no una hora.

Cada lectura tiene su examen, con casos reales y su respuesta correcta —la de lo
pendiente (`agent_open_cases`) y la de los chats (`chat_review_cases`)—: no se cambia
la instrucción ni el modelo sin correrlo. Con más de unas 15 preguntas a la vez la API
contesta «limite» y faltan respuestas: se corre por tandas y se repite lo que falló. Se
pasa tres veces, porque un cierre de más puede salir en una sola vuelta de varias.

## El modelo de cada función

El dueño (2026-12-21): «¿cómo podemos cambiarlo? O sea, sin tener que estar
diciéndote manualmente cada vez que lo cambies». Migración `20261222070000`.

**Un solo lugar.** `claude_model_routes` tiene una fila por función (el asistente
con sus cuatro opciones, los pantallazos, la búsqueda en internet, la revisión de
chats, lo que sigue pendiente, las respuestas fuera de horario, el buscador, los
textos, los documentos, los comprobantes, lo que debe un proveedor y la foto de una
bici), con el modelo en uso
y el anterior.
Antes estaba repartido entre secretos (`AI_AGENT_*_MODEL`, que ya no lee nadie) y
constantes de seis funciones. Una función lo pide con `loadClaudeModels`
(`_shared/claude_models.ts`, `claude_models_v1`): un cambio llega en un minuto sin
desplegar nada, y si la base se corta sirve lo último que dijo. Un llamador nuevo
lleva su fila; una constante con el nombre de un modelo es un defecto.

**El vigilante.** El trabajador `claude_models` del reloj compartido pide la lista
de modelos una vez por noche (`claude-model-watch`, sin gasto) y busca, en la misma
familia, uno activo y más nuevo que el que está en uso. Los precios que el código
no trae los lee de la página oficial y exige que las cinco tarifas calcen entre sí;
sin precio no prueba nada: avisa.

**El examen.** El nuevo y el que está en uso contestan lo mismo, uno al lado del
otro, sin escribir nada: cada consulta corre como el dueño y se deshace al
terminar (`claude_exam_call_v1`). El vigilante lleva dentro el código de las
funciones que examina, para que conteste lo mismo que en la vida real: la que
cambie se publica junto con `claude-model-watch`, y `scripts/supabase_cli.sh` lo exige.

| Función | Con qué se examina |
|---|---|
| Asistente | Preguntas de stock, trabajos, ventas y pagos cuya respuesta calcula la base en ese momento, y las reglas: no inventar, no nombrar un proveedor a un cliente, tratar al dueño de tú, no pedir una herramienta que no existe |
| Chats y pendientes | Los casos que una persona ya corrigió |
| Fuera de horario | Chats reales ya contestados: al menos 20, con 90 % de acierto y ninguna regla rota |
| Buscador, textos, documentos, comprobantes, internet | Ejemplos inventados con una sola respuesta correcta |
| Foto de una bici | Cuatro fotos inventadas (`bike_photos.ts`), una sin bici. Un dato que no vio resta aciertos; uno inventado cuenta como delicado, porque hace buscar la ficha de otra bici |

Cambia solo si acierta igual o más, no rompe una regla que el anterior no rompía,
no tiene **ni un caso peor** en lo delicado (la plata, lo que lee un cliente), no
demora más de vez y media (tres veces donde nadie espera) y no sale más caro: sobre un
10 % por respuesta, si con el uso real de esa función suma más de US$1 al mes. Si no
pasa, queda anotado por qué y no se vuelve a probar ese modelo en esa función. La
excepción es cuando el modelo en uso se retira en menos de una semana: ahí entra el más
nuevo que haya, de preferencia uno que no haya fallado.

**La plata del examen.** Primero van tres preguntas por modelo; con ese costo real
se estima el resto, y sigue sólo si alcanza para el examen y para el uso de siempre
hasta que se reinicie el tope. El uso de siempre no cuenta las pruebas.

**La vuelta atrás.** Si el nuevo falla en uso real —tres seguidas, o tres y uno de
cada cinco, por culpa del modelo y no de la red ni del saldo—, vuelve solo al
anterior en menos de diez minutos, durante sus primeros 14 días, y ese modelo queda
descartado ahí. A mano: `claude_model_set_internal('<función>', '<modelo>',
'by_hand', '<por qué>')`.

**Antes de que se corte.** Todos los días a las 14:00 se calcula hasta cuándo
alcanza, al ritmo de los últimos 14 días. Si no llega a renovarse, avisa a los siete
días y a los dos, y el asistente lo muestra en ámbar. Hasta el 2026-12-22 el único
aviso salía con Claude ya detenido: el 21 el dueño lo supo mirando el panel.

**Órdenes** (por `scripts/db/query.sh`, como dueño de la base):
- pasada chica, que se detiene a contar cuánto cuesta:
  `select * from public.claude_exams_start_internal(array['claude-sonnet-5-6'], true);`
- el examen entero, que sigue donde quedó: lo mismo con `false`;
- cómo va: `select * from public.claude_exams_report_internal();`
- apagarlo, dejando los modelos como están:
  `update public.claude_model_watch set enabled = false;`

## Cuánto gasta y en qué

`just db-claude` muestra lo que gastó cada tarea en el mes de la Consola, hoy y los seis
días anteriores, y cuánto queda del tope: primero lo del taller y aparte lo nuestro. Para
otras fechas, `ai_claude_spend_by_day_internal('<taller>', '<desde>')`.

- **Si alcanza lo dice el taller** (`20261231341000`). Se compara lo que queda con el TOTAL
  del taller por día, no con el gasto entero: un día de pruebas nuestras parece un día caro.
  Es nuestro lo de los exámenes (`model_exam`, `chat_review_cases`), los chats viejos
  contestados otra vez para probar (`replay`) y todo lo que se pide desde la cuenta general
  del taller, la que no tiene ficha de trabajador y usa la app de prueba. Cada persona pide
  desde la suya, así que una prueba hecha con la cuenta de alguien cuenta como del taller,
  y lo que el dueño pregunta desde la general cuenta como nuestro.
- **Una sola suma.** `private.ai_claude_calls` (`20261231340000`) junta cada gasto de las
  nueve tablas donde se anota, con su momento, su tarea, su modelo y su costo. De ahí salen
  el medidor del panel (`private.ai_claude_spend`) y esta consulta. Hasta el 2026-12-30
  nadie sumaba lo que cuesta leer los chats de los proveedores, y el ERP decía que quedaba
  más de lo que quedaba.
- **Una sola forma de anotar.** Una función que llama a Claude y no guarda su corrida en
  una tabla propia usa `recordClaudeUsage` (`_shared/claude_usage.ts`): exige la tarea y
  quién la pidió (`null` si parte sola), y es la única que escribe `ai_usage_events`. Si la
  base no contesta, quien pidió la tarea recibe su resultado igual y queda
  `[CLAUDE-USAGE] … was not recorded` en el registro.
- **Lo que pide la app** pasa por `gemini-proxy`: cada llamada dice su `AiTask`
  (`gemini_proxy_service.dart`). Una app anterior a la 1.28.0 no la dice y queda como
  `app_other`.
- **Una tarea nueva** va en `claudeTasks`, o en `AiTask` y `appTasks` si parte de la app.
  **Una tabla nueva con costo** va en `private.ai_claude_calls`. Tres pruebas lo cuidan:
  `claude_usage_test.ts` falla si una función llega a Claude sin decir dónde anota,
  `usage_ledger_test.ts` si la app y el traductor no nombran las mismas tareas, y
  `supabase/tests/every_claude_call_says_its_task.sql` si una tabla queda fuera de la suma.
- **Al leerla:** el mes trae cargas que no se repiten, como leer de una vez las fichas de
  todos los productos; por eso se mira el día. `bike_photo_read` junta lo anterior a esa
  fecha de la cámara y de la lectura de fotos, que comparten ruta, y `sin_decir` es lo que no
  se pudo atribuir.

## Reglas para no chocar

1. Se dice una sola vez: lo que una persona ya dijo, el ERP no lo repite.
2. La persona tiene la última palabra: lo que cambió, Claude no lo vuelve a tocar.
3. Cierra lo que abre, con el dato que lo prueba a la vista.
4. Mira antes de mandar.
5. Un turno a la vez: con el taller abierto deja el borrador.
6. Firma y prueba: «Claude», la hora, la evidencia y «Deshacer».
7. Donde ya se trabaja: cada cosa se hace en el trabajo o en el chat, con su
   botón de siempre. «Hoy» (dueño, 2026-12-16: «una sección activa») ordena el
   día y lleva ahí; no es otro lugar donde registrar lo mismo.

La autonomía se gana por tipo de acción: **mira → avisa → prepara → hace**. Sube
con 30 casos seguidos sin corrección; baja con un error que llegue a un cliente
o a una cuenta. Siempre una persona: transferir, cobrar, rebajar un precio,
resolver un reclamo o una garantía, borrar.

## Estado

- 2026-12-29 · El proveedor contesta y el pedido se ajusta (`20261229150000`,
  `lo-que-debe-un-proveedor.md` «Lo que cotiza»). Claude lee la captura con que contesta, la
  base la comprueba y la compara. Lo que viene en menor cantidad vuelve a faltar, y quien paga
  ve en «Hoy» cuánto transferir.
- 2026-12-29 · **AliExpress se compra cuando hay cupón** (`20261229200000`,
  `aliexpress-connection-contract.md` «Los cupones»). Lo dijo el dueño y los pedidos leídos lo
  confirman: el ERP daba por fijo un descuento que sólo hay en campaña. Su carro espera la
  siguiente si conviene. Crear el pedido por la vía oficial quedó descartado: no usa cupones.
  Sigue: que el carro muestre el cupón, y llevar cada cosa al carro de la página.
- 2026-12-29 · **El carro se presenta solo** (`20261229170000`, `hoy-stock-y-precios.md` «A quién
  le toca pedido»). El dueño: «¿al final tú podrás generar los carros y presentárselos a Vicente o
  a mí para la aprobación?». Cuando le toca a un proveedor, su carro sale en «Hoy» con el total y
  suena una vez en el teléfono de quien compra. Pagar es siempre de una persona.
- 2026-12-28 · AliExpress aprobó la solicitud y el dueño autorizó la cuenta. El ERP la
  renueva y lee cuánto cuesta hoy lo que se compró antes (`20261228070000`,
  `20261228080000`); el carro con ese precio (`20261228100000`) quedó encendido el mismo
  día. Revisado con GPT: se dejan para después crear pedidos y buscar en masa. De paso se
  corrigió el total del carro de AliExpress, que sumaba un IVA que no se paga (R-212).
- 2026-12-28 · Una compra de AliExpress entra sola (`20261228220000`, `20261228230000`,
  `aliexpress-connection-contract.md`). Claude reconoce por la foto lo que se compra por
  primera vez, con el modelo de `product_sheet_read`: lo seguro queda puesto «Por
  confirmar» y una persona lo confirma al revisar la caja.
- 2026-12-22 · Modelos nuevos, solos (`20261222070000`, «El modelo de cada función»).
  Primer examen, con Opus 5.6 y Sonnet 5.6 el día que salieron: el asistente pasó a los
  dos (14 de 14 en ambos, Opus en 7,0 segundos contra 9,9) y la lectura de documentos a
  Sonnet 5.6. Siguen con Opus 5.5 las respuestas fuera de horario (el nuevo 23 de 24, el
  anterior 24: le escribió, las dos veces que se le preguntó, a un cliente que ya había
  dicho cuándo pasaba) y la revisión de chats (24 de 26 contra 26: leyó la aprobación de
  una parte como si fuera de todo el presupuesto). Los documentos habían quedado fuera por
  US$0,0004 más en cada uno: desde ahí pesa lo que suma al mes (`20261222115000`), y la
  foto de una bici tiene su examen.
- 2026-12-20 · El comprador, segunda parte: cuánto pedir (`20261220120000`, Master
  Schema «Lo que no puede faltar»). La cantidad sale de la venta, del tiempo que
  demora cada proveedor y del margen; los eventos van aparte y se anotan en la lista o
  preguntándole al asistente, que los deja para confirmar. Ya rige en la base, en «Hoy»
  y en el asistente; la pantalla nueva llega a los equipos con la versión siguiente. En
  construcción: el pedido compartido, donde dos personas agregan a la vez, y leer
  AliExpress con un veredicto por ficha: calza, falta saber o no calza. Se apaga por
  taller con `stock_forecast_mode=off`.
- 2026-12-18 · El repuesto de cada trabajo (`20261218030000`,
  `job-parts-contract.md`). La tarjeta de estado dice en qué va («6 días sin pedir»,
  «llega el vie 27», «ya llegó») y al tocarla se ve el recorrido con sus fechas, se pide
  y se le avisa al cliente. Nadie lo anota. El pedido a un proveedor parte por lo que
  esperan los trabajos, «Hoy» dice qué falta pedir y quién espera cada caja, y Claude lo
  sabe al contestar en el chat y en el asistente (`20261218033000`). Los dos avisos al
  cliente, para cuándo llega y si se atrasó (`20261218032000`), nacen apagados hasta que el
  dueño apruebe los textos. Falta el plazo en el presupuesto.
- 2026-12-17 · Que alguien nuevo pueda, primera parte: «Llegó la caja»
  (`20261218020000`, `supplier-box-contract.md`). Se marca lo que sale de la caja y
  entra de una vez la compra, su pago, la recepción y el stock. La factura
  que mandan en XML se lee desde el 2026-12-28. Falta: en «Hoy», lo que entra por la puerta
  («Recibir», «Vender»); «Venta Rápida» partiendo por lo que más se vende; el cliente
  por su celular y una fecha propuesta al recibir; y las guías de la primera vez.
- 2026-12-17 · Vitrina (módulo 5), primera parte: «Contar» en Inventario y en «Hoy»
  (`20261218014700`, `stock-count-contract.md`), y cerrada la falla que inventaba
  stock al corregir una factura de compra (`20261218014500`). Falta lo que viene
  después de contar: precios, fotos y lo que lleva meses quieto.
- 2026-12-20 · El banco se concilia solo: el servidor lee la cartola del correo, cierra lo
  que tiene una única respuesta y pregunta lo demás en «Hoy». Todo lo que cierra dice con
  qué dato y se deshace (`bank-reconciliation-contract.md`, «The bank reconciles itself»).
- 2026-12-17 · Cuentas (módulo 3), las cuatro partes. La cartola llega sola por
  correo y un año quedó conciliado: el libro calza con el banco al peso
  (`bank-reconciliation-contract.md`). La caja se cuenta en el ERP, propone qué
  parece faltar y lo anota de un toque (`cash-count-contract.md`). «Disponible» dice
  cuánto hay, qué viene y cuánto queda para comprar por semana; «Hoy» avisa lo que
  vence y lo que no aparece pagado, y el pedido a proveedores dice si alcanza
  (`cash-ahead-contract.md`). El asistente contesta «¿puedo comprar esto?» con esa
  misma cuenta. «Resultado del mes» cierra cada mes solo, dice cuánto quedó y por qué,
  qué falta para creerle y qué cambió después de cerrarlo (`month-review-contract.md`).
- 2026-12-16 · Reglas 1, 3 y 4 prendidas en los chats (`20261216080000`,
  `claude-en-los-chats.md`). Falta que un reclamo quede primero y
  que una promesa («lo reviso y te aviso») se siga aunque el cliente no vuelva a
  escribir: hoy una revisión sólo parte con un mensaje nuevo del cliente.
- 2026-12-16 · «Hoy» (`20261216150000`, `hoy-stock-y-precios.md`): la lista del día
  con su botón, en la primera pestaña del Asistente IA; se abre sola cuando
  alguien marca su entrada. Claude anota quién quedó de venir y a qué hora.
  El cierre del día llegó el 2026-12-19, más abajo.
- 2026-12-16 · Los pedidos a proveedores existen en la base desde que se hacen,
  leídos del correo y del portal (`20261216104123`), y el asistente sabe qué
  viene en camino (`20261216110000`). Falta leer los que nacen en una cotización
  del portal y la compra sin factura.
- 2026-12-16 · El manual del taller (`20261216130000`): cómo se hace cada cosa,
  con su porqué y su fecha, y las preguntas para quien sabe, que se contestan en
  «Hoy». El asistente lo busca desde el 2026-12-16 (`search_shop_manual`).
- 2026-12-16 · El comprador, primera parte: «Lo que no puede faltar»
  (`20261216190000`). Dice qué falta y arma el pedido de cada proveedor; lo
  envía una persona desde el chat. «Hoy» avisa lo que se acaba, lo que falta
  pedir y los insumos que hay que mirar. Se retiró la lista por código
  (`20261216200000`), y el asistente contesta «qué falta» con lo mismo. Falta:
  comparar precios entre proveedores al armarlo y un plan para lo que sobra.
- 2026-12-16 · El asistente contesta con botones (`20261216220000`): opciones
  para tocar, la lista del día, el pedido por proveedor y el mensaje para un
  cliente, que queda escrito en su chat y lo manda una persona. Y con dibujos
  (`20261217090000`): elige cuál según la pregunta, se tocan hasta llegar al
  documento, y «¿y si…?» deja mover los supuestos. Cómo se reparte el trabajo
  entre el modelo, el servidor y la app está en el plan del asistente, «Qué
  dibujar lo decide el modelo». Falta: mandar el mensaje desde ahí mismo, una
  tarea editable antes de crearla y achicar la instrucción del asistente, que es
  lo que más cuesta en cada pregunta.
- 2026-12-16 · Precios de servicios (`20261216234000`): Claude compara la lista
  con lo que se cobra y con lo que publican otros talleres, propone con su
  motivo y una sola persona, la que decide los precios, aprueba la tanda en un
  toque, con «Deshacer». Cada cambio de precio queda anotado con su antes. Falta: los talleres que no publican su
  lista (cualquiera del equipo los anota al preguntar) y mirar al mes si lo
  aprobado se vendió igual.
- 2026-12-16 · La semana y las redes (`20261217003000`, `20261217010000`): cada
  lunes «Hoy» le muestra a quien manda la semana que terminó contra lo normal, y
  el Instagram se anota día a día desde hoy. Falta lo que se hace con eso:
  cuando entran pocos trabajos, qué presupuesto viejo retomar (módulo 2).
- 2026-12-16 · Se mantiene al día (`20261217020000` a `20261217040000`): vuelve a
  mirar lo pendiente cuando algo se mueve, dice con qué dato lo cerró y se puede
  reabrir; si el chat va adelante de la tabla, deja el paso listo; y ningún
  trabajo con alguien que viene hoy queda fuera de «Hoy».
- 2026-12-16 · Un trabajo, una tarjeta (`20261217060000`): lo de un mismo
  trabajo sale junto, con los mensajes que lo prueban y en cuánto queda. El
  Asistente IA quedó con dos pestañas, «Hoy» y la conversación; el modelo, el
  crédito y cómo trabaja Claude en los chats, en sus ajustes.
- 2026-12-16 · El asistente sabe si el negocio gana o pierde (`20261217070000`):
  cada mes con el arriendo y los sueldos, estimados cuando nadie los anotó, y
  hasta qué día llegan los libros. Es la primera pieza de las cuentas (módulo 3).
  Falta la cartola al día: sin ella nadie puede decir cuánta plata hay.
- 2026-12-16 · Lo construido llega solo (`20261217013000`): la versión nueva se
  instala cuando nadie usa la app, y «Hoy» le avisa a quien manda si un equipo
  sigue un día entero en una anterior. Antes un Mac podía llevar una semana sin
  nada de esto y no se sabía.
- 2026-12-17 · Presupuestos, primera parte (`20261217110000` a `20261217130000`,
  `claude-en-los-chats.md` «Lo que se saca de un trabajo queda en la bici»): toda línea que
  sale de un trabajo se guarda sola, con su motivo. Aparece en el trabajo, al
  retirar la bicicleta en «Hoy», en su ficha y arriba del próximo presupuesto, con
  «Agregar».
- 2026-12-17 · Presupuestos, segunda parte (`20261217140000` a `20261217170000`,
  `claude-en-los-chats.md` «Lo que el diagnóstico pide y nadie puso»): el trabajo dice, mientras
  se arma, qué marcó el diagnóstico que nadie puso, y con qué se resuelve: lo que
  calza con esa bicicleta y hay en stock. Un presupuesto que salió sin eso vuelve a
  «Hoy» para completarlo. Avisa y no frena nada.
- 2026-12-17 · Presupuestos, tercera parte (`20261217180000`, `claude-en-los-chats.md` «Ajustar un
  presupuesto cuando el cliente duda»): una hoja para dejar algo para después, desde el
  chat o desde el trabajo. Se ve el total nuevo, se envía con el detalle escrito y sus
  botones, o se anota que ya aprobó.
- 2026-12-17 · Presupuestos, cuarta parte (`20261217190000` y `20261217200000`, Master
  Schema «Claude reconoce la duda en el chat»): Claude distingue en la conversación a quien
  lo encontró caro, a quien pide hacerlo por partes y a quien aceptó sólo una parte, elige
  qué puede esperar y lo deja en «Hoy» con «Ajustar». Lo envía una persona. La lectura de
  los chats tiene desde ese día su propio examen, con conversaciones reales. Falta mirar en
  unas semanas qué cambió la gente de lo que Claude propuso: es el examen del módulo.
- 2026-12-17 · Presupuestos, quinta parte (`20261217230000`, `entrega-y-garantia.md` «Los papeles que
  recibe el cliente»): el PDF del presupuesto y el comprobante de entrega nombran cada cosa
  como se conversa, dicen cómo está según el diagnóstico y qué quedó para más adelante, y
  ninguno imprime una nota del taller. Los correos y «Mi cuenta», igual. Con esto el
  presupuesto habla con las mismas palabras de punta a punta: en el mensaje, en el papel y
  en la cuenta del cliente.
- 2026-12-17 · Lo que el taller sabe (`20261217233000` a `20261217235000`, `hoy-stock-y-precios.md`
  «El manual del taller»): las preguntas del manual esperaban una respuesta escrita desde
  cero y nadie las llegó a ver. Casi todas se contestaron con lo que ya estaba guardado.
  Lo que es una cifra se calcula solo cada lunes; lo demás llega escrito, con su evidencia,
  y alguien dice «Así es» o lo corrige, de a una y hasta tres por día. Para quien llega
  hay una pantalla, «Manual del taller». Falta: que lo que una persona corrige de una
  propuesta de Claude (un presupuesto, un pedido) entre solo como regla por confirmar, y
  mirar en unas semanas cuántas se corrigieron: es el examen del módulo.
- 2026-12-18 · Cuánto depende el mesón de quien más sabe (`20261218100000`,
  `20261218112000`): `counter_work_share_v1` atribuye trabajos, presupuestos, ventas,
  compras y mensajes por las marcas de asistencia, porque casi todo se hace con una sola
  cuenta, y en `cover` dice qué de lo que nace mientras lo cubren se resolvió antes de
  que volviera. Medido: compras 10 de 10 suyas; 0 de 8 presupuestos antes de su vuelta
  (diagnóstico y líneas entran juntos cuando vuelve); 53 de 77 esperas de chat sí. Es la
  cifra del traspaso. «Comprar» pasó al taller (`20261218110000`): le llegaba sólo a
  quien manda, que vive afuera. Lo siguiente, en enero: Claude propone el presupuesto
  antes, a escondidas, y se compara con el que se envía.
  **Corregido el mismo día (R-127, `20261218201000`):** las dos mediciones contaban como
  escrito por una persona cualquier saliente con remitente, y 374 de 1.251 mensajes en
  60 días eran avisos, reseñas y respuestas automáticas a nombre del equipo; además un
  aviso entre dos mensajes del cliente partía una espera en dos. Contando sólo lo que
  sale del compositor del chat: 877 mensajes de una persona, 721 (82 %) de quien más sabe;
  de 69 esperas mientras lo cubren, 45 se contestaron antes de que volviera, 13 lo
  esperaron y 11 nunca tuvieron respuesta de una persona. Contestar se cubre menos de lo
  que decía la primera cifra. Lo encontró GPT al revisar R-127.
- 2026-12-18 · El presupuesto en sombra, primero como instrumento (`20261218200000`,
  `docs/architecture/metricas-de-operacion-del-taller.md`). Antes de construir el
  generador se midió con 32 presupuestos enviados: la hoja y lo pedido anticipan el 39 %
  de lo presupuestado, y el 86 % de lo que faltó no estaba anotado en ningún lado
  (sucia, gastada, desviada, frena poco). Ni un catálogo mejor ni la costumbre lo
  cambian. Desde ese día cada bici guarda lo que el ERP habría propuesto al recibirla,
  con su primera línea y al primer envío, y la semana se compara con lo que salió. Lo
  siguiente es la revisión rápida antes de la primera línea, con lienzo: unas pocas
  observaciones de un toque, con «falta revisar» de partida.
- 2026-12-18 · Lo que sale solo no cuenta como una persona (R-127 `20261218201000`, R-128
  `20261218220000`). Los avisos del taller, la petición de reseña, la respuesta a un
  botón, la confirmación del presupuesto y Claude fuera de horario salen a nombre de quien
  atiende el trabajo, y el ERP los tomaba por una persona: marcaban el chat como leído
  (escondían lo que el cliente escribió y borraban la notificación de los teléfonos) y
  contaban como respuesta. Desde ese día cada mensaje saliente tiene una de tres clases,
  por su llave, que está desde la primera fila: escrito en el chat (`temp-…`), enviado
  solo por el ERP, o enviado por una persona desde otra pantalla (la factura de la caja).
  Leer el chat, contestar una espera, cerrar «responder» y callar a Claude fuera de
  horario piden una respuesta escrita en el chat; el presupuesto en PDF y «bicicleta
  lista» aceptan también otra pantalla; lo desconocido no cuenta. Una tarea no se cierra
  con un mensaje sólo encolado. Diseñado y revisado con GPT en tres vueltas; las dos
  primeras encontraron fallas que las pruebas no veían.
- 2026-12-19 · El cierre del día (`20261220020000`, `hoy-stock-y-precios.md` «El cierre del día»,
  construido con GPT). Media hora antes de cerrar, «Hoy» junta lo que no puede quedar en
  el aire: los clientes que esperan respuesta («Responder» o «Dejar para el lunes») y lo
  prometido para ese día. Cuando sale el último, a quien manda le llega un aviso con lo
  cobrado y lo que quedó abierto; al tocarlo ve el detalle. No va a la hora de cierre
  porque en 18 de 51 días entró un pago después: cierra con la última marca de salida, o a
  los 60 minutos si alguien olvidó marcar. La página vuelve a contar la plata al abrirse
  (en 5 de 24 cierres se anotó un pago más tarde); de la foto sólo sale lo que quedó
  abierto. `company_settings.day_close_mode`: `off`, `shadow` (guarda sin avisar) u `on`.
  De paso, un mensaje que rebotó dejó de contar como respuesta y aparece en «Hoy».
