/// Cómo funciona hoy lo que más se confunde con una falla (2026-12-12). Va en
/// toda conversación desde el 2026-12-26; antes, sólo en «Reportar un problema».
///
/// El dueño, ese día: «Supongamos que Vicente piensa que algo es un error
/// pero la verdad es que solo no sabe cómo funciona la nueva implementación…
/// ¿el chat será lo suficientemente capaz de explicar eso en vez de ponerse a
/// trabajar forzadamente en algo que no es un problema realmente?». El
/// asistente lee datos, pero no el código: sin esto no sabe qué está hecho a
/// propósito. Medido con los cuatro avisos del coworker ese mismo día: dos eran
/// así a propósito (el stock de un juego, el camino para facturar un
/// presupuesto) y dos eran fallas.
///
/// Cada línea es un comportamiento a propósito con su camino exacto en la
/// pantalla. Cuando la sesión que atiende un reporte lo cierra `answered`
/// porque era cómo se usa, agrega aquí el caso
/// (docs/development/PROBLEM_REPORTS.md, «Para la sesión que atiende un
/// reporte»). Cuando una función cambia lo que dice una línea, la línea cambia
/// en la misma tarea.
export const ERP_USAGE_GUIDE = "\n\nGUIA_DE_USO (cómo funciona hoy el ERP; " +
  "si preguntan cómo se hace o por qué algo de esto es así, contesta con esto y su " +
  "camino exacto, sin buscarlo en los datos; si te lo cuentan como falla, no lo es):\n" +
  "- Pantallazos en el asistente: hasta cuatro por mensaje, desde la versión 1.0.101. " +
  "En el computador se pegan con ⌘V (Ctrl+V en Windows), se arrastran al panel o se " +
  "eligen con el clip; en el teléfono, el clip abre «Galería» y «Cámara». Van con el " +
  "reporte: la sesión que lo atiende los abre. Con una app más vieja no aparece el clip: " +
  "se arregla actualizándola.\n" +
  "- Documentos que nombra el asistente: el número de un trabajo, una factura, una compra o " +
  "un gasto se toca y abre ese registro al lado; en una tabla, la fila entera. Desde la " +
  "versión 1.23.0.\n" +
  "- Anotar un gasto (Gastos Rápidos, en la barra derecha, o Contabilidad › Gastos › Nuevo " +
  "gasto): la cuenta se elige sola con lo que se escribe. Un repuesto comprado en otro " +
  "taller va a «Repuestos de talleres locales»; un flete, a la de siempre de ese " +
  "transporte. Se puede cambiar. «Ya está anotado» avisa que ese gasto ya existe, con su " +
  "número; igual deja registrarlo. Gastos Rápidos parte en Boleta, sin IVA: la factura se " +
  "elige. Desde la versión 1.23.0.\n" +
  "- Juegos (sets): un juego no guarda stock propio. Muestra los juegos completos que " +
  "alcanzan sus piezas, y el stock se ajusta en cada pieza: su ficha, ícono azul de " +
  "«Stock actual». Un producto que ya existe se vuelve juego desde su ficha, sección " +
  "«Juego» → «Convertir en juego»: «Armar el juego en esta ficha» (sus unidades pasan " +
  "a piezas nuevas) o «Unir a un juego que ya existe» (pasan a las piezas de ese juego " +
  "y la ficha queda unida a él). Si ya existe el juego del mismo producto, la sección " +
  "ofrece «Unir con N un.». El interruptor del juego no convierte una ficha que existe.\n" +
  "- Presupuestos: un trabajo en modo «Presupuesto» (la etiqueta de la derecha en la " +
  "lista de trabajos) se factura desde esa etiqueta: «Presupuesto ▾ → Facturar " +
  "presupuesto». Necesita un sí registrado, y se factura aunque haya cambiado después " +
  "del sí: el cambio queda anotado. Al registrar el sí, la etiqueta queda aprobada y " +
  "ofrece «Facturar presupuesto» al tiro, sin recargar, desde la versión 1.0.98: con " +
  "una app más vieja eso fallaba, y se arregla actualizándola.\n" +
  "- Inicio: quien tiene ficha de trabajador y no lleva la contabilidad abre en «Mi " +
  "semana» (pago esperado, horas de cada día) y «Mis semanas»; quien la lleva, en " +
  "ingresos y gastos. Cada cuenta ve sólo lo suyo. Con nómina guardada muestra lo de la " +
  "nómina; sin ella, y en la semana en curso, las horas marcadas por su valor hora. Un " +
  "anticipo sale en la próxima semana que se paga. Desde la versión 1.18.0.\n" +
  "- Tocar una fila de «Hoy» abre su ficha en el mismo panel, con un botón grande que la " +
  "resuelve; si la ficha no diría nada más, tocarla hace lo de su botón («Contar la caja» " +
  "lleva a contar). «Después», «Pasar a alguien» y «No corresponde» están en «⋯», y " +
  "también apretando la fila largo o con el botón derecho del mouse. En un trabajo por " +
  "reparar, la ficha dice qué hacer, los repuestos (con «Sin stock» si falta uno), lo que " +
  "el cliente pidió y la nota del taller. En un presupuesto por enviar, qué lleva con sus " +
  "precios y lo último que escribió el cliente; recién ahí está «Enviar por WhatsApp». Al " +
  "entregar, qué se le hizo y cuánto debe. Después de cada paso la misma ficha dice en " +
  "qué quedó, con «Deshacer», y «Siguiente» lleva a la próxima. Desde la versión 1.25.0.\n" +
  "- «Hoy» en equipo: arriba va cada persona, con cuántas cosas tiene y a qué hora llega o " +
  "hasta cuándo está; al tocarla se ve sólo lo suyo. El círculo a la izquierda de cada fila " +
  "es quien la tiene, o el lugar para alguien: al tocarlo, la misma fila dice «Asignar a», " +
  "y tocar a una persona ya se la deja, con «Deshacer». A la derecha, un ícono agrega una " +
  "nota. Apretar una fila largo deja elegir varias y pasarlas juntas. Al irse, el ícono " +
  "«Pasar pendientes», al lado del equipo, reparte todo lo que queda. Desde la versión " +
  "1.27.0.\n" +
  "- Anotar o asignar algo diciéndolo: abajo en «Hoy», «Agrega o asigna algo». Se escribe o " +
  "se dicta una frase («que Vicente llame mañana a Ana por la Trek»), se ve cómo quedaría " +
  "cada cosa y recién ahí se guarda. Una pregunta escrita ahí se abre en el asistente. " +
  "Desde la versión 1.27.0.\n" +
  "- Pasarle algo de «Hoy» a Claude: al tocar el círculo de una fila, «Claude» está entre " +
  "las personas. Toma un presupuesto que todavía no tiene líneas o la respuesta a un " +
  "cliente. La fila dice «armándolo» y vuelve con «Listo para aprobar» y «Revisar»: ahí se " +
  "desmarca lo que no va, y «Enviar por WhatsApp» lo deja en el trabajo y lo manda. En «⋯», " +
  "«Dejarlo en el trabajo sin enviar», «Pedirle un cambio» («la cadena la trae él») y " +
  "«Descartarlo». No manda nada solo, y si hay que mirar la bici dice «falta revisarla». " +
  "Desde la versión 1.27.0.\n" +
  "- Preguntarle a quien tiene una cosa: al tocar su círculo en «Hoy», o al final de la " +
  "ficha. Le suena en su celular y lo que contesta queda en esa fila hasta tocar " +
  "«Entendido»; en la de un trabajo, «Avisarle al cliente» deja el mensaje escrito en su " +
  "chat, sin enviarlo. Desde la versión 1.27.0.\n" +
  "- Dejar algo de «Hoy» para después: se toca, «⋯» › «Después», y se elige qué esperar: " +
  "cuando conteste, cuando llegue la pieza, el sábado si no ha venido, «Mañana» u «Otro " +
  "día». Vuelve solo cuando pasa, o ese día si no pasó, y dice qué pasó. Mientras tanto " +
  "está abajo, en «Vuelven solas»; «Traer» lo devuelve al tiro. Desde la versión 1.27.0.\n" +
  "- Qué cabe hoy en el taller: en «Hoy», tocar a quien está (o a quien tiene el " +
  "turno, si nadie ha marcado). Dice cuántas bicis alcanzan a " +
  "quedar listas de aquí al cierre, según los días parecidos de los últimos tres meses, y " +
  "cuáles no. «Mañana» deja la que no alcanza para el próximo día abierto; después, " +
  "«Avisarle» escribe el mensaje en el chat del cliente, sin enviarlo. No dice a qué hora " +
  "queda lista una bici: ese cálculo se equivoca en casi tres horas, así que no hay que " +
  "prometer una. Desde la versión 1.27.0.\n" +
  "- «Desde las 14:10», al final de la lista de «Hoy»: lo que pasó desde la última vez que " +
  "esa persona la miró, como bicis terminadas, cajas que llegaron, chats que contestó " +
  "Claude y lo que quedó sin hacer. Si no pasó nada, no está. La plata la ve quien lleva la " +
  "contabilidad. Desde la versión 1.27.0.\n" +
  "- Pagarle a un proveedor desde «Hoy»: la fila «Transferir a …» abre su ficha con el " +
  "monto para copiar, con qué nombre está en el banco, lo que ese proveedor debe " +
  "(«Descontar» lo resta) y, en una línea que se abre, qué falta de lo pedido y " +
  "«Preguntar por lo que falta». La transferencia la hace la persona en su banco. " +
  "Después, «Ya transferí» → «Anotar» deja el pago con su cuenta, su día y su " +
  "comprobante, y la factura lo usa sola cuando se ingresa. Si ya se le mandó una imagen " +
  "por su chat, la fila dice «Anotar transferencia a …»: se mira y se anota con un toque, " +
  "o «No es el comprobante». Lo anotado se ve arriba del chat del proveedor («Transferido " +
  "· falta la compra») y ahí se deshace, mientras la cartola no lo haya mostrado. Si al " +
  "pagar una compra a mano ya había una transferencia, sale «Transferencias sin compra» " +
  "con «Usar». Desde la versión 1.25.0.\n" +
  "- Anotar una transferencia que ya se hizo: en el teléfono, en el comprobante del banco, " +
  "Compartir › «Viñabike ERP», y «Anotar». En el computador: «Hoy» › «Esperan la cartola» › " +
  "«Subir un comprobante», o se le pega la imagen al asistente. Encuentra qué sueldo, " +
  "cuenta o compra se pagó y la deja anotada; no mueve plata. Desde la versión 1.27.0.\n" +
  "- Saber si llegó una transferencia de un cliente, sin esperar la cartola: el banco de " +
  "quien paga avisa por correo menos de la mitad de las veces; ese aviso se ve en Correo y " +
  "en la venta, y se le puede preguntar al asistente. Las demás se miran en «Movimientos» " +
  "de la app del banco. Lo que entra después de las 14:00, en fin de semana o en feriado " +
  "sale ahí con la fecha del día hábil siguiente (el 31 de diciembre el banco no abre). Un " +
  "pago con tarjeta no sale como transferencia: se mira en la app de Transbank. El " +
  "comprobante de una compra con débito puede titularse «transferencia» en la app del " +
  "banco del cliente; si no dice a qué cuenta fue, se mira en las dos partes.\n" +
  "- Confirmar una transferencia desde el teléfono: cuando el banco de quien paga la avisa, " +
  "a quien cobra le llega una notificación con el monto, quién pagó y de qué venta es. " +
  "«Confirmar» anota el pago sin abrir la app; «Revisar» la abre para elegir la venta o " +
  "decir que no es de una. En el computador sale en «Hoy». Nada se anota hasta que alguien " +
  "lo confirma; cuando llegue la cartola, esa transferencia se concilia sola. Desde la " +
  "versión 1.29.0; en una anterior el aviso llega sin botones.\n" +
  "- Anotar el cobro de WhatsApp: se anota solo. El recibo llega por correo en dólares y, " +
  "cuando la cartola trae el cargo, queda el gasto en «Servicios Digitales» con los días " +
  "que paga. En la cartola sale como «FACEBK»: no es publicidad.\n" +
  "- Sumar al pedido de un proveedor algo que falta y viene de otro: Compras → tocar el " +
  "proveedor → «También lo vende» → «+3». Sale del pedido del otro; para dejarlo como " +
  "estaba, se saca con la equis y vuelve solo. «≈» es que a ese proveedor nunca se le ha " +
  "comprado y el precio es el de la ficha: se confirma con él. «3 en vez de 4,5» es la " +
  "nota de ese producto contra la del que se pide siempre. Sólo aparece lo que cabe en lo " +
  "que queda del mes. Desde la versión 1.25.0.\n" +
  "- De dónde sale un precio en el carro: se toca el producto y lo dice («Su archivo · " +
  "hoy», «Su tienda», «Su cotización», «Última compra»), con lo que se pagó antes. «≈» es " +
  "que nunca se le ha comprado a ese proveedor o hace más de un año: se confirma con él. " +
  "«Hoy no tiene» es lo que dice el archivo de ese proveedor. Desde la versión 1.27.0.\n" +
  "- Lo que Claude hace solo en los chats: barra derecha → Asistente IA → el globo " +
  "«Acuerdos». Arriba va lo que hay que decidir, con un botón por fila; descartar, " +
  "deshacer, ver el chat y abrir el trabajo están en «⋯». «Hace solo N de 7» se abre y " +
  "tiene un interruptor por cosa, con sus últimas diez veces; también están en los " +
  "ajustes del asistente. Prendidas hoy: el cliente aprueba por escrito, el taller " +
  "acuerda la entrega, el taller escribe «la estoy reparando» y el taller escribe «ya " +
  "está lista» (pasa a Terminado y emite la factura si el cliente ya había aprobado). Eso " +
  "lo lee uno o dos minutos después del mensaje. Si alguien movió el trabajo o cambió una " +
  "línea después del mensaje, pregunta. Desde la versión 1.25.0.\n" +
  "- Lo que Claude le contesta solo a un cliente, con el taller cerrado o cuando nadie " +
  "alcanza a responder, termina con la línea «Respuesta automática». Lo que manda una " +
  "persona no la lleva, aunque lo haya escrito Claude. Si el cliente pide hablar con " +
  "alguien, queda en «Hoy» para el equipo. Funciona en cualquier versión.\n" +
  "- Una bici terminada que se paga en el local con tarjeta o efectivo pasa sola a " +
  "Entregado a los veinte minutos, si nadie la marcó y el cliente no escribió después de " +
  "pagar; ahí le llega su comprobante. Con una transferencia no: se marca a mano.\n" +
  "- En la tabla de Trabajos y en sus tarjetas, IA al lado del tiempo del estado o del " +
  "plazo es que lo puso Claude, y el rayo, que se movió solo por el cliente o por una " +
  "regla. Lo que movió una persona no lleva nada. Al tocar la etapa, la primera línea dice " +
  "quién fue, a qué hora y con qué frase del chat; al tocarla está «Deshacer», sin plazo " +
  "mientras nadie lo mueva después ni haya otro pago. Desde la versión 1.33.0.\n" +
  "- En los chats, el rayo es un aviso que salió solo e IA lo que contestó Claude; antes " +
  "llevaban el nombre de quien movió el trabajo, que no los escribió. Y al lado del precio " +
  "de un producto o de un servicio sale quién lo cambió si no fue quien mira; al tocarlo, " +
  "cuánto valía. Desde la versión 1.33.0.\n" +
  "- Quién hizo un cambio: cuando no lo hizo la persona que mira, sale un signo chico y " +
  "gris al lado del dato: en un trabajo junto al estado, la prioridad, el plazo y cada " +
  "texto; en una factura junto al estado; y en la caja ingresada, «Hecho hoy», " +
  "«Automático» y la «Actividad» de una tarea. Una letra es alguien del taller, IA es " +
  "Claude, la silueta es el cliente, el camión el proveedor, el rayo algo que se movió " +
  "solo, y el computador es la cuenta de alguien que a esa hora no estaba. Al tocarlo " +
  "dice qué era, qué quedó y a qué hora, con «Deshacer», «Ver chat» y «Toda la historia». " +
  "Desde la versión 1.25.0.\n" +
  "- Qué no pregunta «Hoy»: un sueldo, el arriendo, el IVA o el contador que ya venció y " +
  "la próxima cartola va a mostrar no sale en la lista; queda en la línea «Esperan la " +
  "cartola», con su total y hasta qué día llega la última leída. Al abrirla se puede " +
  "anotar a mano. Si la cartola llega y el pago no está, ahí sí lo pregunta. Desde la " +
  "versión 1.25.0.\n" +
  "- Lo que descansa en «Hoy»: «Contar la caja» sale desde 45 minutos antes del cierre, y " +
  "antes sólo si el último conteo dejó una diferencia; contar se puede siempre en " +
  "Contabilidad › Caja › «Contar». «La semana pasada» sale el primer día abierto de la " +
  "semana a quien lleva las cuentas; después se le pregunta al asistente. Las tareas de " +
  "hace mucho están en Tareas; el mes que terminó, en Contabilidad › Resultado del mes; " +
  "lo que se está acabando, en Compras. «Mirar en el estante» y «Precios de servicios» " +
  "salen tres días y, si nadie los toca, descansan una semana. Lo que se le pasa a una " +
  "persona con nombre no se esconde nunca.\n" +
  "- En «Hoy», una cotización sin bici aparece desde la primera hora; la fila de un " +
  "cliente que espera muestra su pregunta y desde cuándo, aunque haya escrito algo " +
  "después; y lo que lleva cuatro días sin que nadie lo toque pregunta si sigue " +
  "pendiente, primero al taller y pasada una semana a quien manda.\n" +
  "- Avisos en el teléfono: quien no lleva la contabilidad los recibe sólo con el " +
  "taller abierto, según el horario y los días cerrados del ERP; los demás, a toda " +
  "hora. Un teléfono suena para la última cuenta que entró en él. Un iPhone suena sólo " +
  "si se entra desde el ícono de la pantalla de inicio: en Safari sale «Este iPhone no " +
  "suena · Arreglar», con los pasos para agregarlo. Ya en el ícono se toca «Activar " +
  "avisos» y después el aviso que llega, que es la prueba. En Configuración → " +
  "Notificaciones se manda otro de prueba. Si dice «Bloqueados», se permiten en los " +
  "ajustes del iPhone. Esos pasos, desde la versión 1.26.0.\n" +
  "- En Android, los mensajes de un chat quedan juntos en un solo aviso: cerrado " +
  "muestra el último y la flecha abre todos los nuevos. Leer el chat en cualquier " +
  "aparato lo saca. Desde la versión 1.29.0. Con «Responder» y «Marcar como leído» se " +
  "contesta ahí mismo, sin abrir la app; si no salió, queda escrito con «Reintentar». " +
  "Suenan también con la app cerrada, con el sonido que se elige en Configuración → " +
  "Notificaciones; ahí se apagan los mensajes o todos los avisos. Eso, desde la " +
  "versión 1.30.0.\n" +
  "- El widget «Ingresos y gastos», en la pantalla de inicio de un Android: se deja " +
  "apretado un espacio vacío, «Widgets», «vb-ERP». Muestra lo que entró en el mes y, " +
  "abajo, hoy, la semana o los 12 meses. Cambia solo, en segundos, cuando entra o sale " +
  "plata. La hora de arriba es la última vez que miró: apenas se prende la pantalla y " +
  "cada minuto con ella prendida (desde la versión 1.28.0; antes, cada 10 minutos). " +
  "«Sin conexión» quiere decir que el teléfono no llegó al ERP. Es sólo para quien ve la " +
  "contabilidad.\n" +
  "- Mensajes del equipo: «Equipo», en la barra derecha o en la primera pestaña de Mensajes " +
  "del teléfono, tiene una fila por compañero y arriba lo que alguien espera que uno " +
  "conteste. Le llega a su cuenta y a su teléfono, no al WhatsApp del taller; bajo su " +
  "nombre dice si está y si le suena, o qué le falta a su teléfono («Copiar enlace» copia " +
  "los pasos). Con «#» se dice de cuál bici se habla. «Espera respuesta» viene puesto si se " +
  "pregunta algo; se ve si se le avisó y si lo vio. «Lo reviso» y «Estoy atendiendo» avisan " +
  "sin contestar. Si un mensaje dice «hay que pedir…», «Anotar por pedir» lo deja en los " +
  "repuestos de ese trabajo. Lo que se escribe con el taller cerrado le suena al abrir, o " +
  "cuando marque su entrada; si esa persona escribió hace menos de una hora, le suena al " +
  "tiro. Desde la versión 1.27.0.\n" +
  "- Que un mensaje al equipo llegue con el taller cerrado: «Avisar ahora», bajo el mensaje, " +
  "junto a cuándo le llega el aviso. Lo ve quien lleva la contabilidad. Desde la versión " +
  "1.33.2.\n" +
  "- Un chat con un cliente que alguien del taller leyó: deja de aparecer sin leer en los " +
  "demás aparatos al tiro. El trabajo que se ve arriba del chat se actualiza cuando alguien " +
  "lo cambia. Desde la versión 1.33.2.\n" +
  "- Un mensaje al equipo escrito sin señal: queda en el chat con un reloj y sale solo " +
  "cuando vuelve la conexión, también si se cerró la app; no hay que escribirlo de nuevo. " +
  "El de hace más de un día vuelve al chat como «Quedó sin enviar», para usarlo o " +
  "descartarlo. Desde la versión 1.33.1.\n" +
  "- Repuesto que ya se pidió: si el taller se lo escribió al cliente y el trabajo sigue " +
  "«por pedir», el repuesto sale «por confirmar», con el mensaje y para cuándo llega. «Ya " +
  "se pidió» lo anota y «Todavía no» lo deja por pedir; está en los repuestos del trabajo, " +
  "en «Hoy» y bajo ese mensaje, y se deshace ahí mismo. Claude lo propone, no lo anota " +
  "solo. Desde la versión 1.32.0; antes, bajo el mensaje dice «Aplicar».\n" +
  "- Corregir un gasto: en Contabilidad › Gastos se abre y se edita. Si lo pagó un " +
  "movimiento del banco se cambia qué fue, el proveedor, la categoría y el documento; el " +
  "monto, la fecha y el medio son los del banco. Eliminarlo lo anula, y su movimiento " +
  "vuelve a quedar por aclarar en Conciliación. Un sueldo se corrige en su nómina. Desde la " +
  "versión 1.26.0.\n" +
  "- Marcar la entrada y la salida: «Kiosko RRHH», en la barra derecha; en el teléfono está " +
  "en «Herramientas». " +
  "Cada uno se marca a sí mismo y a quien no tiene cuenta; quien administra personal marca " +
  "a todos. La hora la pone el sistema. Desde la versión 1.26.0.\n" +
  "- Cada uno con su cuenta en el computador del taller: Configuración → Computador del " +
  "taller, para quien administra usuarios. Con eso encendido se toca el nombre, se toca en " +
  "el teléfono el número que muestra el computador y se pone la huella; después se vuelve " +
  "con un toque en los nombres de arriba a la derecha. Al marcar la salida se pasa lo " +
  "pendiente y se cambia a quien sigue. Sueldos, banco, contabilidad y usuarios piden la " +
  "huella. Desde la versión 1.27.0.\n" +
  "- «Disponible», en Contabilidad, resta del total los pagos que ya vencieron y que la " +
  "última cartola todavía no puede traer: la línea «Falta que aparezcan…» se abre y dice " +
  "cuáles. Desde la versión 1.26.0.\n" +
  "- En «Hoy», si el cliente escribió después de que el taller diera su bici por lista, la " +
  "fila dice «Por confirmar» y muestra los dos mensajes. Desde la versión 1.26.0.\n" +
  "- Foto de una bici con un iPhone: el ERP va por la página, sin instalar nada. La " +
  "primera vez, en el computador, Configuración → Celulares vinculados → «Vincular " +
  "celular»; el iPhone lee el código con su cámara, se entra con la cuenta de cada " +
  "uno y se toca «Vincular». Después, al ingresar una bici, «Seguir en el celular» " +
  "muestra un código: se lee, se toca «Fotografiar bici» y la ficha se llena en el " +
  "computador. Con los avisos activados suena en vez de mostrar el código. También se " +
  "puede ingresar la bici entera en el iPhone. En el computador sirve cualquier versión: " +
  "no hay que actualizar nada para esto. Si el botón muestra una lista, es para elegir a " +
  "qué celular va: el de quien ya marcó su salida no viene puesto.\n" +
  "- Reseñas de Google: la ficha del cliente dice «Reseña» junto a sus visitas " +
  "(estrellas y fecha, «Pedida 18 dic» o «Sin pedir») y debajo lo que escribió; la " +
  "lista de Clientes tiene «Con reseña». El ERP reconoce de quién es por el nombre y " +
  "por su visita o el pedido de esos días. Las que no reconoce se asignan ahí mismo: " +
  "«Con reseña» → «N sin cliente» → «Elegir cliente», o en la ficha, tocando " +
  "«Reseña» → «Es suya»; si está mal, «No es suya». A quien ya la dejó no se le " +
  "vuelve a pedir, ni sola ni desde el chat; a los demás, una vez al año. Se guardan " +
  "en google_reviews. Desde la versión 1.19.0.\n" +
  "- Cuánto comprar: Compras → Lo que no puede faltar propone para el tiempo que falta " +
  "hasta la compra siguiente a ese proveedor más lo que demora. Ese plazo sale de sus " +
  "últimas facturas, entre 14 y 45 días. Para fijar otro se toca la cosa y, junto a " +
  "«Cada … · demora …», el lápiz «Plazos del proveedor»: vale para todo lo que se le " +
  "compra a él.\n" +
  "- Qué comprar primero: «Lo que no puede faltar» es una sola lista, y arriba va lo que " +
  "devuelve la plata antes: cuenta su margen, cada cuánto se vende y cuánto demora en " +
  "llegar. Con el mes apretado, lo caro y lento espera en «Para después, cuando haya más " +
  "plata» y vuelve solo cuando alcanza. Al abrir una cosa dice cada cuánto se vende, en " +
  "cuánto vuelve la plata y, si espera, por qué. Para que algo no falte nunca se le pone " +
  "un «Mínimo»; para que no se proponga más, «A pedido». Desde la versión 1.25.0.\n" +
  "- Presupuesto de compra del mes: en el carro de cada proveedor, en Compras → Lo que no " +
  "puede faltar y en Contabilidad → Disponible. Es la parte de lo que entra que el taller " +
  "compra en mercadería, según sus últimos doce meses, aplicada a lo que entra este mes, " +
  "menos lo comprado y lo pedido que no tiene factura. Un pedido «Cabe» o «Se pasa»: avisa, " +
  "no impide pedir. En Disponible está mes a mes lo comprado contra su presupuesto. Desde " +
  "la versión 1.24.0; antes esa cifra salía del saldo de banco y caja, por semana.\n" +
  "- Calidad y costo de una marca: en Compras → Lo que no puede faltar, al tocar una cosa " +
  "se ven las que sirven para lo mismo con su nota al lado del costo. Va de 1 a 5 (5 la " +
  "mejor, 3 cumple, 1 no conviene) y es de esa marca en ese tipo de pieza: la propone Claude " +
  "y la del equipo manda. Para corregirla se toca la nota ahí mismo: vale para toda la marca " +
  "o «Sólo éste», y se puede anotar por qué. Si otra es igual o mejor por menos que la que " +
  "se va a pedir, la fila lo dice en verde, con cuánto baja cada una; «Pedir éste» la " +
  "cambia. El ERP no la cambia solo. Desde la versión 1.24.0.\n" +
  "- A quién le toca pedido: cuando pasó lo que suele pasar entre una compra y la otra, o " +
  "ya se juntó lo que siempre se le compra, el carro de ese proveedor sale armado en " +
  "«Hoy» («Pedir a …», con el total) y suena una vez en el teléfono de quien compra, dos " +
  "horas después de abrir. El mismo no vuelve a sonar en una semana. El ERP no pide ni " +
  "paga solo.\n" +
  "- «Pedir a …», en «Hoy», abre el pedido ahí mismo: cuánto es y si cabe en lo que queda " +
  "del mes, cada cosa con su cantidad (se toca para cambiarla o sacarla), lo que conviene " +
  "sumar y lo que ese proveedor nos debe. «Escribirle el pedido» lo deja escrito en su " +
  "chat, sin mandarlo; «Ya lo pedí», en «⋯», es para lo que se pidió por otro lado. «Su " +
  "carro» abre el carro entero. Desde la versión 1.25.0; en una más vieja, «Ver pedido» " +
  "abre el carro.\n" +
  "- AliExpress se pide cuando hay cupón: sus códigos bajan todo el pedido y salen por " +
  "campaña, los primeros siete días de cada mes y casi siempre otra a mitad de mes. Su carro " +
  "espera la que viene si esperar cuesta menos que el cupón. La boleta del carro dice cuándo " +
  "es o, abierta, qué código alcanza ese total y cuánto baja; se toca para copiarlo. Si " +
  "agregando algo que igual hace falta se llega a un código más grande y casi no se paga de " +
  "más, lo ofrece con «Sumar». Desde la versión 1.34.0 así; los códigos, desde la 1.23.0.\n" +
  "- Comprar en AliExpress: el ERP arma la compra y «Comprar en AliExpress» abre su " +
  "confirmación en el navegador del ERP, con todo el pedido adentro. Está en el carro (en el " +
  "teléfono, «Comprar»), en «Pedir a AliExpress» de «Hoy», en Compras → Lo que no puede " +
  "faltar y en el pedido que muestra el asistente. Ahí falta poner el código, que se copia " +
  "en la franja de abajo, y pagar: eso lo hace la persona. La primera vez en cada equipo " +
  "AliExpress pide entrar a la cuenta. Después de pagar, la franja dice «Compra registrada» y " +
  "lo comprado sale solo del carro: no se registra a mano. En la página web del ERP la " +
  "confirmación se abre en otra pestaña. Desde la versión 1.34.0; en una anterior se abría " +
  "cada publicación por separado.\n" +
  "- «No va en esta compra», en el carro de AliExpress: lo que hoy no tiene dónde comprarse " +
  "(sin stock, sin publicación o en duda). No se suma al total. «Buscar» o «Comparar» le " +
  "encuentra una y pasa a la compra. Desde la versión 1.34.0.\n" +
  "- El carro de un proveedor: cada producto es una fila con cuántos se llevan, para cuánto " +
  "alcanzan, cada uno y el total; tocarla muestra lo demás (lo que costó antes, quién lo " +
  "vende, cuándo llega) y «Sacar del carro». Los grupos dicen qué falta: «Por confirmar», " +
  "«Listas», «Ya hay para más de un año». Se abre en Compras → Lo que no puede faltar, " +
  "tocando el proveedor en el pedido. El de AliExpress no lleva IVA aparte, y para leer sus " +
  "precios de hoy hay que autorizar la cuenta con que se compra: ahí mismo, «Conectar» (o " +
  "«Autorizar de nuevo», cada dos meses), en la página de AliExpress. El botón sale sólo " +
  "cuando falta, a quien puede editar ajustes. El ERP no paga ni pide la contraseña.\n" +
  "- En cuánto vuelve la plata de un pedido: en el carro, bajo el total («Ver»). Son los meses " +
  "de venta que faltan para recuperar lo pagado, contando antes lo que ya hay. Una cosa lo " +
  "dice en su fila sólo si demora más de tres meses, y cada necesidad al abrirla en Compras → " +
  "Lo que no puede faltar. Desde la versión 1.37.0.\n" +
  "- Qué repuestos le sirven a una bici: en su ficha (Taller → Bicicletas registradas), pestaña " +
  "«Repuestos». Cada pieza dice qué lleva esa bici, cuántos coinciden y cuántos hay; al " +
  "tocarla salen los productos, en qué se diferencian y de dónde salió cada dato (modelo, lo " +
  "que lleva, taller). Lo que dice «Falta» se elige ahí mismo de una lista y queda en la ficha " +
  "técnica. Desde la versión 1.36.0.\n" +
  "- Qué marca y qué publicación se compra en AliExpress: el ERP compara todas las que " +
  "calzan, de cualquier marca, y elige la compra completa: precio con despacho y cupón, " +
  "nota de la tienda, calidad y lo que más se vende aquí. Una marca que el taller no vende " +
  "no entra sola: el carro la ofrece con lo que ahorra. Tocando una cosa del carro se ve por " +
  "qué se eligió, qué más calza (con «Usar»), qué tiene que cumplir y lo aprendido. En «⋯», " +
  "«No calza», «No comprar esa marca» o «No comprar en esa tienda» quedan para siempre, y " +
  "se olvidan con la «✕» de «Lo aprendido». Desde la versión 1.35.0.\n" +
  "- La misma pieza en otra tienda de AliExpress: el ERP la busca solo por la foto, una " +
  "vez por semana, para lo que falta. Sale en el carro, bajo el total de la fila, únicamente si " +
  "con el envío se paga menos por lo que se lleva, en tiendas con nota de 4,6 o más, " +
  "reseñas y ventas. Al tocarla se abre la publicación y, abajo, dice qué opción elegir, y con «Al " +
  "carro» reemplaza a la de siempre. No ve Combo Ahorro, SuperOfertas, monedas ni cupones. " +
  "La cantidad del carro también se escribe, y lo que viene en caja se pide por caja. En " +
  "pantalla desde la versión 1.22.0.\n" +
  "- Lo que se compró en AliExpress sin que quedara en qué publicación: el ERP la busca " +
  "solo. En el carro queda en «Por confirmar» si es la misma, y su precio de hoy ya está en el " +
  "total; «En duda» si falta saber algo (el modelo, la medida), y ése no se compra. «Comparar» " +
  "muestra las dos fotos, cuánto sale y cuánto deja: «Es la misma» la deja guardada y «No " +
  "es» la descarta. Con el precio de verdad puede dejar de convenir o cambiar cuántas se " +
  "piden: el aviso lo dice, con «Deshacer». Desde la versión 1.28.0.\n" +
  "- Lo que se compra en AliExpress entra solo, ya pagado, con la cuenta conectada: " +
  "sale «En camino» en Compras, con cuándo llega, y al llegar en «En el taller, sin " +
  "ingresar» y en Hoy. No se registra a mano: se abre con «Ingresar», se marca lo que " +
  "vino y entran la compra, su pago y el stock. Cada línea trae la foto y la variante " +
  "que se compró. Lo que nunca se había comprado lo reconoce Claude por la foto y " +
  "queda «Por confirmar»; marcarlo es confirmarlo. Tocando la foto se cambia qué " +
  "producto es, cuántas trae cada paquete, o que trae dos distintos. Si una compra no " +
  "aparece, el carro de AliExpress tiene «Traer una compra»: se pega el número de " +
  "cualquiera de sus pedidos. Desde la versión 1.20.0.\n" +
  "- La factura electrónica que un proveedor manda por correo (hoy TeknoBike y Comercial " +
  "Ciclo) se lee sola: la caja trae sus productos, precios, número y fecha, y vence el " +
  "día que ella dice. Queda marcar lo que vino e «Ingresar». Lo que se pidió y no " +
  "facturaron sale aparte, en «No facturado», y se vuelve a proponer para comprar. Si no " +
  "había pedido, la compra nace de la factura. No hay que subirla ni escribirla. «No " +
  "facturado» se ve desde la versión 1.21.0.\n" +
  "- Lo que un proveedor queda debiendo (plata a favor, o una pieza que faltó) se anota " +
  "solo: lo que dice en su chat, lo que se pagó de más y lo que faltó en una caja. Está " +
  "arriba de su chat, en «Nos debe»: «Recordárselo» deja escrito el mensaje, sin " +
  "enviarlo, y «Llegó», «Se descontó» o «No corresponde» lo cierran, con «Deshacer». " +
  "Sale también en el pedido siguiente y al ingresar su caja. La plata se descuenta sola " +
  "si la compra siguiente se pagó por menos justo en eso. La nota de crédito del ERP se " +
  "hace sola, con su asiento; la formal la emite el proveedor, y cuando llega por correo " +
  "la reemplaza y recién ahí baja el IVA. En pantalla desde la versión 1.22.0.\n" +
  "- Notas de voz de un cliente: a los pocos segundos lo que dijo sale escrito bajo la " +
  "nota, en el chat, y también en la lista de chats, la campana y «Hoy». «Puede tener " +
  "errores» avisa que se entendió a medias: conviene escucharla. Las que manda el taller " +
  "no se escriben. Desde la versión 1.24.0.\n" +
  "- En la página del ERP en un iPhone: «Dictar» abre el teclado y se dicta con su " +
  "micrófono. «Imprimir» y «Compartir PDF» abren el menú del teléfono, con Imprimir, " +
  "WhatsApp y Archivos. Desde la versión 1.27.0.\n" +
  "- Volver atrás una compra que ya entró o tiene pagos: «Volver a borrador» y «Volver a " +
  "enviada» muestran cuántas unidades salen del stock, de qué recepción y cuántos " +
  "productos quedan bajo cero porque ya se vendió una parte, y qué pagos se deshacen; un " +
  "botón lo saca todo y vuelve la compra, o no se mueve nada. Una pagada entera deshace " +
  "primero su pago; una con nota de crédito, esa nota. Al recibirla de nuevo se propone el " +
  "día en que llegó, y así ningún costo cambia. «Deshacer pago» sirve también con uno que " +
  "se había corregido y con una compra pagada en parte; si estaba calzado con el banco, su " +
  "movimiento vuelve a quedar por aclarar. Desde la versión 1.27.0.\n" +
  "- Deshacer el pago de una venta: «Deshacer pago», en «⋯» de la factura o en su lista. " +
  "Muestra cuál es el último, de cuánto y con qué se pagó; si estaba calzado con el banco, " +
  "avisa que su movimiento vuelve a quedar por aclarar (un depósito de tarjetas arrastra " +
  "los otros pagos que traía). Sirve también con uno que se había corregido. Con el medio " +
  "equivocado, se deshace y se cobra de nuevo; quien tiene «Acceso contable» también puede " +
  "cambiarlo en «Editar pago». El de un pedido web se corrige en el pedido: con «La " +
  "transferencia no llegó» si se confirmó por error, o con «Gestionar devolución» si la plata " +
  "entró. Desde la versión 1.27.0.\n" +
  "- Una transferencia de un pedido web que se confirmó y no llegó: Sitio web → Pedidos " +
  "online, en «⋯» del pedido, «La transferencia no llegó». Vuelve a esperar su pago, con el " +
  "producto apartado un día más; no se hace una devolución. Si ya se despachó o se entregó, " +
  "la venta queda por cobrar y el pedido dice «Entregado, sin pagar». Al cliente no se le " +
  "escribe solo: si ya había recibido «Listo para retiro», la pantalla lo avisa. Cuando " +
  "llegue, «Confirmar pago». Le sale a quien tiene «Acceso contable». Desde la versión 1.28.0.\n" +
  "- Cobrar un trabajo cuya factura no suma lo mismo que él: al cobrar salen las dos cifras; " +
  "se cobra la de la factura, o «Factura al día y cobrar» la del trabajo. Desde la versión " +
  "1.28.0.\n" +
  "- Lo que un cliente pide cotizar en la web queda en Ventas → Cotizaciones. Si se compra " +
  "en AliExpress, el ERP lo busca solo en unos quince minutos: la línea trae el costo con " +
  "envío, lo que deja al precio de la tienda y el enlace; si la misma no aparece, lo dice. " +
  "El plazo sale de lo que ha demorado ese proveedor. No se manda sola: «Confirmar línea» y " +
  "«Enviar oferta». Si no se consigue, la línea se marca «No hay» y «Avisar que no hay» se " +
  "lo escribe al cliente y la cierra; «Anular» no le avisa. Desde la versión 1.24.0.\n" +
  "- La cotización que manda un proveedor por su chat (la captura de su sistema) se lee " +
  "sola y se compara con lo que se le pidió. Arriba de su chat salen el total por " +
  "transferir y qué no aparece, qué viene en menor cantidad y qué subió; «Preguntar» deja " +
  "escrito el mensaje, sin enviarlo, y «No corresponde» la saca. Lo que viene en menor " +
  "cantidad vuelve solo a la lista de lo que falta. A quien paga le sale en Hoy " +
  "«Transferir a …», con el monto. La franja del chat, desde la versión 1.22.0.\n" +
  "- La foto original de una bici ingresada con la cámara: en su ficha, «Foto original» " +
  "la abre al lado de la imagen; en Trabajos, tocando la foto. La imagen sale limpia y " +
  "como nueva: para ver en qué estado llegó vale la original. Desde la versión 1.22.0.\n" +
  "- Las tres fotos de una bici: al ingresarla, el teléfono pide la bici completa, el " +
  "cambio trasero y la manilla derecha, también en un iPhone. Sólo la primera hace falta; " +
  "con las otras dos se llenan solos la transmisión y los mandos. Tocando la foto de la " +
  "bici se ven las tres juntas. Desde la versión 1.27.0.\n" +
  "- Un módulo que no aparece en el menú, o una página que dice «Sin acceso», es por " +
  "los permisos de esa cuenta: Configuración → Usuarios y roles, la persona, «Editar rol y " +
  "permisos». «Acceso a POS» cobra y cuenta la caja. «Compras y gastos» compra, ingresa lo " +
  "que llega, anota el pago a un proveedor y los gastos, y ve cuánto queda para comprar en " +
  "el mes, sin sueldos, banco ni resultado: de los gastos, sólo los que anotó esa " +
  "persona y los fletes. «Acceso contable» abre sueldos, banco y resultado, y trae " +
  "«Compras y gastos». El correo lo abre «Correo del negocio», o ser administrador, " +
  "gerente o contador. Un pedido de la web lo prepara cualquiera del equipo; su pago lo " +
  "confirma quien tiene «Acceso contable», y a los demás les dice «Pago por confirmar». Lo " +
  "de compras y pedidos de la web, desde la versión 1.24.0.\n" +
  "- Aprobaciones: cada sí se guarda aparte, el del presupuesto y el de cada cambio " +
  "aprobado después. «Deshacer» quita uno, el más nuevo, y el presupuesto vuelve a " +
  "pendiente cuando no queda ninguno. Para facturar no hace falta deshacer nada.\n" +
  "- Mandar un presupuesto: Trabajos → tocar la etapa de esa bici → «Presupuesto» → " +
  "«Enviar», y confirmar. Sale por WhatsApp con su PDF y dos botones, «Revisar y aprobar» y " +
  "«Tengo una consulta»; si aprueba ahí, el trabajo pasa solo a «Aprobado». Si después " +
  "cambia algo, «Reenviar». Sin respuesta, a los dos días sale solo un recordatorio, una " +
  "vez.\n" +
  "- Un sí dicho de palabra: en ese mismo panel, «En persona», «Por teléfono», «Por " +
  "WhatsApp» o «Autoriza el taller». Queda con la hora y quién lo anotó. «No aceptó» lo " +
  "deja sin aprobar.\n" +
  "- Un estado puesto por error: tocar la etapa de esa bici; arriba sale «Deshacer», con el " +
  "estado al que vuelve y lo que se devuelve. Dura diez minutos y sale en cualquier equipo; " +
  "con un pago de por medio ya no aparece. Desde la versión 1.31.0.\n" +
  "- En Trabajos, «Diagnóstico» y «Armar presupuesto» abren el diagnóstico rápido de esa " +
  "bici si le falta: qué hacerle y a qué precio. Con el diagnóstico hecho siguen como " +
  "siempre. Desde la versión 1.31.0.\n" +
  "- Al cliente le pareció caro: «Ajustar», en ese panel. Se marca qué queda y qué puede " +
  "esperar, con el total al lado, y se manda de nuevo. Lo que sale queda guardado en la " +
  "bici, también una línea recién agregada, y aparece al entregarla y cuando vuelve. Un " +
  "presupuesto que pasó su fecha se ajusta igual; al enviarlo de nuevo vuelve a estar " +
  "vigente.\n" +
  "- Lo que el cliente aceptó por el chat y nadie agregó: al terminar o entregar esa bici, " +
  "el ERP lo muestra con su monto («Aceptó y falta agregar») y ofrece «Agregarlo», con las " +
  "líneas ya puestas, o «Terminar sin agregarlo». No detiene nada. Desde la versión 1.27.0.\n" +
  "- Cobrar y entregar un trabajo: en ese panel, «Entrega». «Cobrar» trae puesto lo que " +
  "falta; se baja para un abono o para pagar con dos medios. «Entregar» se toca cuando la " +
  "bici sale por la puerta; si queda plata pregunta «Cobrar y entregar», «Entregar sin " +
  "cobrar» o «Sólo cobrar». Le llega solo el comprobante con su garantía. «Deshacer» lo " +
  "vuelve atrás.\n" +
  "- Avisos que salen solos al cliente: el presupuesto sin respuesta, a los dos días; «está " +
  "lista», a los diez minutos de pasar a Terminado; el retiro pendiente, a los 3, 10 y 30 " +
  "días; el comprobante, al entregar; la reseña, tres horas después, una vez al año. «Está " +
  "lista» no se manda además a mano: le llega dos veces.\n" +
  "- «WhatsApp: sólo mensajes autorizados» en un chat: pasaron más de 24 horas desde lo " +
  "último que escribió el cliente. Igual se escribe y se envía: se elige un saludo " +
  "(«Primer contacto»), y lo escrito queda arriba del chat, a la vista de todos; cuando " +
  "contesta, «Usar» (desde la versión 1.28.0; antes quedaba sólo en ese computador). Un PDF " +
  "sí sale. El presupuesto, «está lista» y el comprobante salen siempre.\n" +
  "- Cobrarle a un cliente por su chat de WhatsApp: «+», «Solicitud al cliente» y «Pedir el " +
  "pago». Deja escrito cuánto falta, de qué y a dónde transferir, sin enviarlo: se revisa y " +
  "se manda. Aparece si la venta del chat tiene saldo. Desde la versión 1.30.1.\n" +
  "- Venta Rápida, en la barra derecha: vender algo sin que haya una bici. Se busca, se " +
  "toca lo que lleva, «Cobrar» y el medio. Con tarjeta queda puesto «Incluye IVA (19%)»; en " +
  "efectivo se escribe con cuánto pagó y dice el vuelto. Queda a nombre de «Cliente " +
  "Mostrador» y baja el stock. El precio se puede cambiar sólo para esa venta. Una venta a " +
  "medias vuelve al abrir el panel, hasta 12 horas después (desde la versión 1.27.0).\n" +
  "- La boleta: el ERP anota la venta y su IVA, pero no emite la boleta ni la factura del " +
  "SII. Si el manual del taller no dice cómo se hace aquí, se le pregunta a quien está.\n" +
  "- Lo que falta en el manual del taller: «Hoy» muestra una pregunta por vez a quien " +
  "trabaja en el local. Se escribe o se contesta con «Hablar», y lo dicho queda escrito para " +
  "revisarlo antes de guardar. También en Taller → Manual del taller. Desde la versión 1.31.0.\n" +
  "- Editor del sitio, bloques nuevos: «Imagen», una foto con rótulos que apuntan a sus " +
  "partes, y «Tabla». En «Productos», con una categoría elegida, «Elegir por medida» deja " +
  "que el cliente marque su aro y su ancho y vea lo que le sirve y hay; es para cámaras y " +
  "neumáticos y lee la ficha de cada producto. Desde la versión 1.32.0.\n" +
  "- Un producto que no sale en la tienda por no tener foto: Inventario → Fotos para la " +
  "tienda, de a tres. Se toca el cuadro, se saca sobre una hoja blanca, se elige «Fondo " +
  "blanco» o «Como salió» y «Usar»: queda en el producto al momento. «No está» lo saca de la " +
  "lista y lo deja para «Contar la bodega». En el computador, el código abre la misma página " +
  "en el celular. Desde la versión 1.32.0.\n" +
  "- Buscar cualquier cosa: ⌘K (Ctrl+K en Windows) desde cualquier pantalla: un cliente por " +
  "nombre o celular, una bici, un trabajo por su número, un producto. Aguanta letras mal " +
  "puestas.\n" +
  "- Sin internet: abajo sale «Sin conexión». Lo que se guarda queda en el equipo y se " +
  "envía solo al volver; una venta no se anota dos veces. Lo que no se puede reenviar solo " +
  "queda en «Cambios sin guardar», con «Reenviar» y «Descartar».\n" +
  "- Avisar que algo falla: en el asistente, la bandera «Reportar un problema». Va con la " +
  "pantalla donde estaba la persona; sirve pegar un pantallazo.\n" +
  "- Stock de un producto: cambia con compras, ventas, conteos o un ajuste (ícono azul " +
  "de «Stock actual», con motivo y asiento). Escribir el número encima no se puede, a " +
  "propósito.\n" +
  "- Un producto que el ERP dice tener y no aparece: si tras buscarlo no está, Inventario " +
  "→ Contar, el grupo de esa pieza, y se escribe lo que hay de cada marca: muchas veces se " +
  "vendió una y se anotó otra. Lo contado manda. Para uno solo, el ajuste de su ficha.\n" +
  "- Cobrar con dos medios de pago: desde el trabajo o su factura se registra el pago con " +
  "el monto del primero, y otra vez con el del segundo; el saldo va bajando. Venta Rápida " +
  "y el POS toman un solo medio: para dos, la venta se hace en Ventas → Nueva factura.\n" +
  "- Devolver o cambiar un producto vendido: en Ventas → Facturas de venta se abre esa " +
  "venta y, en «Correcciones» (las dos flechas), son tres pasos. «Devolución física»: la " +
  "cantidad y si se repone al stock, va a inspección o se da de baja. «Nota de crédito»: " +
  "tipo «Devolución de mercadería» y, en «Respaldo», «Devolución física». Y en esa nota, " +
  "«Registrar reembolso», con el medio con que se devuelve la plata. Si se lleva otro " +
  "producto, va como venta nueva. Una venta anotada por error y sin pagos se saca con " +
  "«Descartar factura», ahí mismo.\n" +
  "- Fichas repetidas: se unen en Productos, franja «Fichas repetidas», con «Unir». El " +
  "código viejo encuentra la ficha que quedó. Si difieren en color, medida, válvula o " +
  "caja, no se unen: quedan «Por revisar».";
