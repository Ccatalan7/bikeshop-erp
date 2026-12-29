# Las fotos del ingreso de una bici

El dueño (2026-12-21): «al apuntar la bicicleta con la distancia correcta y el
ángulo correcto la cámara saque sola la foto». Con esa foto se llenan los datos de
la bici y se hace su imagen de catálogo. La foto misma **no** queda como imagen de
la bici: «se va a ver muy desordenado». Se guarda y se abre al lado de su imagen
(«La foto original»).

Nadie espera al servidor para guardar ni para seguir. Ningún error de aquí detiene
un ingreso.

## La cámara

`BikeGuidedCameraPage`, con el diseño de GPT que aprobó el dueño. «No lo hagas muy
complicado… si es muy complicado no lo van a usar»: dice una cosa a la vez, dispara
sola y con una foto basta. El cambio y la manilla derecha se ofrecen después y no son
obligación. El botón de disparo funciona siempre, también si la guía no reconoce
nada.

- **Encuentra la bici por sus dos ruedas** (`bike_wheels.dart`), sin internet ni
  modelo: los bordes votan por el centro del círculo al que pertenecerían. Unos
  10 ms por cuadro en el computador, en un hilo aparte.
- **Son ruedas si juntan votos y además se ve su contorno** (`WheelPair.sure`). Sólo
  con los votos, en un cuarto con un librero y un televisor la cámara decía
  «Endereza»: 1,6 puntos, los mismos que una MTB negra a contraluz. El contorno los
  separa: 0,97 contra 0,72.
- **Calibrada con fotos inventadas por GPT** (`test/fixtures/bike_camera`), porque
  todavía no hay fotos reales del taller. Para medir otras:
  `dart run tool/bike_wheels/measure.dart <con bici> <sin bici>`, y para ver los
  círculos encima, `tool/bike_wheels/look.dart`.
- **Un acercamiento sale solo cuando se ve la pieza** (`CloseUpGuide`). Al principio
  bastaba con quedarse quieto, para no dejar afuera un freno de tambor o un motor en la
  maza, y salían fotos de cualquier cosa. El dueño, 2026-12-22: «uno apunta cualquier
  cosa y si uno se queda quieto después saca la foto igual». Ahora la app manda un cuadro
  gris de 480 a `bike-camera-look` (20261222190000), que contesta `part`, `far` u `other`
  en cerca de 1,3 segundos: dispara, «Acércate» o «Apunta al cambio trasero». Lo mira
  Haiku, a US$0,00005 por cuadro, y no se guarda. Sin internet dice «Toca el botón».
- **Medido con 91 fotos** (las pruebas del dueño, las reales del taller en Instagram y las
  inventadas): ninguna del piso, del local, de gente ni de otra parte de la bici disparó,
  y la bici entera o el manubrio entero piden acercarse. Pedirle que la pieza se viera
  «entera» salió mal: con esa palabra la bici completa contaba como de cerca. Lo que
  funciona es el tamaño: más de un tercio del ancho del cuadro.
- **La tercera es la manilla derecha, no el manubrio.** Con el manubrio entero, que fue lo
  primero, las letras de la manilla quedaban en seis pixeles («¿de qué sirve esa foto?»).
  De cerca se lee la marca del freno y del mando, y el derecho lleva el del cambio
  trasero. La guía dice «Números del mando derecho» (2026-12-28): apuntando a la manilla, la
  ventanilla de los números quedaba de lado y cortada en el 3.
- **Una foto automática se revisa después de sacarla.** Si quedó sin la bici entera se
  bota y sigue mirando, una sola vez: peor que una foto regular es no poder avanzar.
- **En Android no se le pide un tamaño al complemento** (`_OwnSizes`). Así la foto sale
  en la mejor calidad y el video que se analiza en 640 x 480. Con cualquiera de sus
  tamaños, los dos salían iguales.

La app manda la completa a 1600, los dos acercamientos a 2200 y cinco recortes a tamaño real, elegidos por dónde
quedaron las ruedas (`bikeCloseUps`): el cuadro, el piñón, los platos, la horquilla y
el manubrio. Se redibujan antes de salir, así que no llevan ni el lugar ni los datos
del teléfono.

## Una bici que ya estaba

La foto no es sólo de las nuevas. El dueño, 2026-12-24: «igual se podría ingresar sacando
la foto alguna que haya llegado después de que empezamos… aunque ya se haya ingresado».
Medido ese día: 58 de los 174 ingresos de 90 días eran de una bici que ya había venido,
ninguna tenía foto, y el ingreso sólo la pedía al agregar una nueva.

- **Al recibirla:** elegida y sin foto, «Fotografiar bici» sale al lado de su nombre
  (`_missesPhoto` y `_addIntakeBike` en `MechanicJobFormPage`). Abre la ficha de esa bici
  y sigue igual que con una nueva, también la firma y el diagnóstico en el celular. En un
  teléfono parte en la cámara (`BikeFormDialog.startPhoto`). Se va al guardar la ficha:
  la imagen todavía viene en camino.
- **Con el trabajo ya guardado:** en el celular, Trabajos y el nombre de la bici; en el
  computador, el trabajo y «Completar ficha» (o «Editar ficha»), o la bici y «Editar».
- Las condiciones no llegan a una bici recibida antes de encenderlas: es a propósito
  ([documentos-para-el-cliente.md](documentos-para-el-cliente.md)).

## Un juego de fotos

Un juego es una bici vista una vez (`bike_photo_sets`, 20261222110000). Su id lo
pone la app y nace antes que la bici: `bike_id` se llena al guardarla.

- **Las fotos** van al depósito privado `vinabike-files`, en
  `<taller>/bike-intake/<juego>/<nombre>.jpg`. Los nombres son `full` (siempre),
  `drivetrain`, `cockpit` (la manilla derecha) y `zoom-1` a `zoom-5`, que son recortes de `full` a tamaño
  real: al achicar la completa se pierden las letras chicas.
- **Volver a sacar la completa** es otro juego. Subir otra con el mismo nombre no
  borra lo ya leído.
- **El interruptor** es `company_settings.bike_camera_mode`: `on` prende, `test`
  atiende a la app de prueba sin mostrarle la cámara a nadie, sin fila está apagado.

| Orden | Quién | Qué hace |
|---|---|---|
| `bike_photo_set_start_v1(juego, nombres, bici)` | la persona | Al terminar de subir, con el número que tendrá la bici. Cuenta sólo las fotos que de verdad llegaron. Repetirla no cambia nada; con fotos nuevas las suma y hay que leer de nuevo |
| `bike_photo_set_attach_v1(juego, bici)` | la persona | Al guardar la bici, también si recién se apagó la cámara |
| `bike_photo_set_v1(juego)` | la persona | Cómo va: lo leído y la imagen |
| `bike_photo_read_begin_v1`, `bike_photo_read_finish_v2` | `bike-intake-read` | Aparta una lectura y la guarda, con la ficha de fábrica si se encontró. Ocho por juego y 150 al día por taller |

## La lectura

`bike-intake-read`, con la sesión de la persona: `POST {setId, stage, facts}`.
`facts` es lo que ya escribió en el formulario.

- **`see`** anota sólo lo que se ve. Contesta en 7 a 12 segundos.
- **`lookup`** busca en internet la ficha de ese modelo y completa. Demora unos 15.
  Si pasa de 135 segundos contesta 202 `{pending: true}`, sigue por detrás y el
  resultado se lee con `bike_photo_set_v1`.

Las dos contestan lo mismo, y `lookup` trae todo junto:
`{clear, facts: {<campo>: {value, confidence, from, evidence}}, source}`, más `modelSheet`
si la ficha quedó en el catálogo. Lo que no se vio no viene. Una foto que no sirve contesta `clear: false`, sin datos, y termina
ahí. Los campos y sus valores están en `_shared/bike_intake_read.ts`
(`bikePhotoFields`, `cleanValue`).

- **Lo que sale de la ficha va siempre `low`**: dice con qué salió de fábrica, no
  qué tiene puesto hoy. La app lo muestra con «Confirmar» al lado.
- **Lo dudoso se confirma y lo equivocado se cambia** (`bike_part_rows.dart`): un toque en
  «Confirmar», o el lápiz para escribir lo que de verdad trae («Maxxis Ardent» donde la ficha
  dice WTB). Está al recibir, en el celular y en «Editar» de la bici. Queda en la ficha de esa bici
  (`confirmedObservations`) y vale hasta que el taller cambie la pieza; el modelo del catálogo no
  se toca.
- **La foto manda** donde se vio con claridad. La ficha llena lo que falta, lo dudoso
  y el nombre completo de lo leído a medias («Carve» → «Carve Comp 29»). Una pieza
  leída que no calza con la ficha es una pieza cambiada: queda la leída.
- **De la manilla derecha salen `brake_levers` y `shifters`** (2026-12-22). Van con las
  observaciones de la foto, como «Manillas» y «Mandos». El lector los anota sólo si la foto
  es de la misma bici: con la manilla de otra, no los puso.
- **Los piñones son los que dice el mando** (2026-12-28). A una bici con el mando numerado
  hasta el 6 le puso 7, por «otro número tapado», y se notó en el taller. El lector copia los números
  que se ven y si después del último no hay otro; el código arma las velocidades
  (`speedsOnShifter`). La ficha de fábrica no los cambia: sólo pone los platos. Contados en la
  foto del piñón son siempre dudosos, y mandan menos que la ficha.
- **Un modelo a medio leer no se adivina.** Con «Reba» adivinado en una horquilla que
  era Recon, la búsqueda llegó a la ficha de otra versión.
- **El color sale de la paleta del formulario** (`_shared/bike_colors.ts`), de uno a
  cuatro y el principal primero. `cleanValue` bota lo que no esté en ella.
- **Lo que llenó la foto no es un borrador de la persona.** El formulario avisa antes de
  llenarse (`FormDraftScopeState.beforeFilling`): el aro de una bici fotografiada y nunca
  guardada aparecía escrito en la siguiente (2026-12-22).
- **Las fotos se pasan a base64 con `base64Of`** (`_shared/base64.ts`), no con la biblioteca
  estándar. La segunda bici que ingresó el taller, el 2026-12-28, traía ocho fotos (5,8 MB) y
  la función murió cuatro veces seguidas por memoria: la biblioteca las hacía ocupar 251 MB de
  256. Ahora son 29. La persona sólo veía «No se pudo leer la foto», y el juego quedaba
  `pending` sin un código: una función que muere no alcanza a anotar nada. Se ve en los
  registros, como un 546.
- **«Reintentar» lee de nuevo las fotos que ya llegaron**, sin subirlas otra vez.
- **La ficha la busca el servidor solo, al terminar de ver** (20261228200000). La pedía el
  celular, y con la tercera bici real la persona sacó las fotos y guardó el teléfono: lo visto
  llegó al computador y la ficha nunca se buscó. Se aparta antes de contestar
  (`searching_since`); una app que la pida igual recibe 202 `{pending: true}` y la recoge del
  juego. Si la función muere a la mitad, a los 150 segundos se puede buscar de nuevo.
- **El celular recoge lo que se leyó sin él.** Si la conexión se corta, mira el juego por un
  minuto antes de decir que no se pudo. Un no del servidor se dice al tiro.
- A Claude van las fotos y ese formulario: ni el cliente, ni el trabajo, ni el taller.
  El registro lleva códigos, cuentas y tiempos, nunca lo leído.

## El catálogo de modelos

La ficha de fábrica que encuentra `lookup` queda en `bike_catalog` (20261222210000). El
dueño, 2026-12-22: «¿todas estas bicicletas que yo vaya agregando van a enriquecer el
catálogo que nosotros tenemos?». Hasta ese día se perdía con la lectura, y el catálogo
eran cuatro filas de un listado de avisos.

- **Se aprende la ficha entera**, una por marca, versión y año («Marlin 5 Gen 3», 2026).
  El catálogo es de todos los talleres: entra lo que dice la página pública, con su enlace,
  y nada de la foto, la bici ni el cliente. Sólo escribe el servidor
  (`bike_photo_read_finish_v2`), y si falla al aprender no se pierde la lectura.
- **Conocer una ficha no es decir que la bici sea ésa.** El lector contesta `exact` sólo si
  la foto prueba la versión y el año; entonces la bici queda enlazada
  (`bike_profiles.catalog_bike_id`). Con dudas, la versión se ofrece. Sólo 8 de 590 bicis
  tenían año: la ficha de una Marlin 5 de 2026 no puede llenar sola la de otra (lo vio GPT
  antes de construirlo). A una bici de 2019 ni se le ofrece. La misma foto puede salir con
  y sin `exact` en dos lecturas: por eso nada depende de que salga.
- **La primera página manda y las siguientes completan.** Si dos dicen distinto una medida
  (aro, velocidades, piñón, frenos, tija), queda en `disputed` y no se sugiere.
- **«Versión de fábrica»** (`BikeModelVersions` sobre `BikeModelLink`), en el formulario y
  en la ficha: sale sola bajo la marca y el modelo, y no ocupa lugar si no hay ninguna.
  Elegir una llena lo vacío. Cambiarla, soltarla o escribir otro modelo se lleva lo que ella
  puso y nadie confirmó; lo anotado, lo leído en la foto y lo confirmado no se toca.
- **Cada dato dice de dónde salió**: `sources` lleva `catalog` y no `photo`, y
  `technical_profile.sheetObservations` nombra las observaciones que son del modelo. En la
  ficha se leen «De fábrica» y no «Foto».
- **Lo que se encuentra después de guardar no se pierde.** La búsqueda demora y la bici se
  guarda sin esperarla. Si `bike_photo_sets.reading_at` es posterior a la ficha, la bici
  ofrece «Agregar N datos de la foto».
- **La marca y el modelo quedan en las listas del taller** (`bike_name_in_lists_internal`,
  20261222220000), escritos como sea: «S-Works» y «s works» son la misma. Va en la base, así
  que vale para todo el que guarda una bici. Lo que alguien borró de la lista no vuelve.
- **Se ve en «Marcas y modelos»**, al lado de cada modelo del taller, con el enlace a la
  página de donde se leyó.

## Con qué modelo, y cuánto cuesta

La ruta `bike_photo_read` de `claude_model_routes`. Medido el 2026-12-22 con **una
sola bici**, conocida y fácil (una Specialized Carve Comp 29 de 2013), tres lecturas
completas de Sonnet y de Opus. Falta repetirlo con bicis corrientes en la luz del
taller.

| Modelo | Ficha correcta | Ver | Buscar | Por bici |
|---|---|---|---|---|
| Sonnet 5.6 (el que quedó) | 3 de 3 | 7 a 12 s | 13 a 14 s | US$0,12 |
| Opus 5.6 | 2 de 3 | 9 s | 17 a 24 s | US$0,31 |
| Haiku 5.5 | no se probó | 6 s | no se probó | casi nada, pero inventó piezas y un cuadro de carbono |

**La búsqueda en internet cuesta por cómo se pide**, no sólo por el modelo:

- Cada paso vuelve a mandar todo lo anterior. Sin una marca `cache_control` en el
  pedido, nada de eso se guarda y se cobra entero cada vez: 68.000 a 96.000 tokens por
  bici, US$0,37 a 0,46 con Opus. Con una sola marca, la API guarda sola cada resultado
  ([documentación](https://platform.claude.com/docs/en/agents-and-tools/tool-use/tool-use-with-prompt-caching)).
- Las versiones nuevas de las herramientas filtran con código: escriben y corren un
  programa en cada paso. Aquí demoraron 23, 118 y más de 240 segundos con la misma
  foto. Con `allowed_callers: ["direct"]` y páginas de 6.000 tokens bajó a 13 a 24.

## La imagen de catálogo

El dueño (2026-12-21), sobre la foto cruda: «se va a ver muy desordenado. Quiero que con
esa foto la pasen a como el tipo de imágenes que ya están subidos». La hace Google,
`gemini-nano-banana-3` (`bike-portrait`, 20261222160000), a 1.248 por 832: unos 15
segundos y US$0,05 cada una. Al guardarla se comprime (`lighten.ts`) de 500 a 130 KB.

**Por qué Google y no GPT, que fue el primero que eligió.** Esa primera la hizo GPT desde
su aplicación, mirando la foto y corrigiendo. Un servidor la hace de una sola pasada, y así
la de GPT salió inflada y con «POOLYGON» en el cuadro, al mismo precio. Con la misma
instrucción y las mismas fotos, las de Google: «a million times better than gpt»
(2026-12-22). Seis de seis fieles, con una de paseo, una de niño y una de ruta entre ellas.
Una muestra para elegir se hace como la va a hacer el sistema, sin nadie que la arregle.

- **Quien dibuja sabe pieza por pieza qué trae la bici y qué no** (`bike_portrait_look.ts`,
  20261228180000). La primera que ingresó el taller, el 2026-12-28, era una fija sin frenos y
  salió con un freno delantero completo, los pedales blancos negros y el plato plateado
  también, aunque el pedido ya decía «nunca agregues una pieza que la foto no muestra»: un
  modelo de imágenes completa lo que una bici suele traer. Ahora Claude mira antes la foto y
  sus acercamientos, y al pedido van unas 23 piezas descritas y las que faltan por su nombre
  («NO front brake»). También la silueta del cuadro, tubo por tubo: sin ella, unos tirantes
  que seguían hasta el tubo de arriba salieron cortos. Son 5 a 8 segundos y US$0,03 más. Si
  falla, la imagen se hace sólo con la foto.
- **Las palabras del cuadro van una por una, con su tubo** (`lettering`). Con la marca y el
  modelo sueltos, a una Oxford que dice «ALUMINUM» en el tirante le escribió ahí una palabra
  que no existe, y «ALUMINUM» en la vaina, donde no va; a una GT, dos más (2026-12-28).
  Dictadas quedan en su lugar, y la chica se lee o casi: a este tamaño no da para más.
  Pedirle que la deje fuera no sirve, porque dibuja la que ve en la foto.
- **Las piezas leídas sin duda en la foto van en el pedido.** Sin ellas le escribió «XT»
  de Shimano a la biela de una bici con SRAM. Lo que no se lee queda sin letras.

- **La pide la base sola**, apenas la lectura dice que la foto sirve. Manda a la función
  un boleto de un solo uso; nadie más puede pedir una, porque cada una cuesta plata.
- **Nadie la espera.** La app pregunta por ella mientras la ficha está abierta y la
  revela sobre la foto (`_PortraitReveal`). Si se guarda antes, el servidor se la pone a
  la bici cuando llega y las pantallas abiertas la vuelven a leer
  (`BikeIntakeSession.portraits`; las listas, por el aviso de `bikes`).
- **Vive en la carpeta de su bici**: `bike-images/<taller>/<bici>/portrait-<juego>.jpg`.
  Dos reglas anteriores lo exigen: la base rechaza en una bici una foto de otra carpeta
  (`bike_image_urls_exist`) y el respaldo la omite al restaurar. Como suele estar lista
  antes de guardar, el juego sabe desde el principio qué número tendrá la bici
  (`draft_bike_id`). Si al final se guardó con otro, se hace de nuevo en la suya.
- **Llegar no es un cambio de otra persona.** Ponerla mueve `bikes.updated_at`, y quien
  tenía la bici abierta habría recibido «otra persona cambió esta bicicleta». El juego
  anota la versión de antes y la de después (`portrait_over`, `portrait_on`), y
  `save_bike_aggregate` acepta ese salto y no borra la imagen por no haberla visto.
- **Nunca tapa la foto que alguien puso.** Sí reemplaza a la que hizo antes.

| `portrait_status` | Qué pasa |
|---|---|
| `queued` | Por pedir. Cada diez minutos un barrido recoge lo pendiente |
| `making` | Pedida. Demora unos 20 segundos; si pasa de seis minutos, vuelve a la fila |
| `done` | Lista, y puesta si la bici ya existe |
| `waiting_credit` | Sin saldo en Google, o falta la llave. No gasta un intento, se prueba cada seis horas y, cuando una sale, siguen las demás. Lo ve quien puede cargarlo, donde ya ve el crédito de Claude |
| `failed` | Tres intentos, o la rechazaron. La bici queda con su dibujo |

**Cuánto se gasta.** `portrait_usd` guarda lo que cobró cada una. Hay un tope de 40 al día
por taller, y un ingreso que nadie guardó se hace sólo dentro de la primera hora.

**Qué sale del taller.** A Google van la foto completa, dos imágenes de catálogo como
estilo (`_shared/bike_portrait_styles.ts`), cómo es cada pieza y, si se leyeron sin duda,
marca, modelo y color, con el encargo de no guardarlo (`store: false`). Los recortes los ve
sólo Claude. El cliente, el trabajo y el taller no van a ninguno.

**La llave** es el secreto `GOOGLE_IMAGES_API_KEY` de Supabase, con nombre propio para que
ninguna otra función vuelva a usar Gemini. Es la del proyecto `gen-lang-client-0739927715`,
el único de esa cuenta de AI Studio con facturación: en el nivel gratis no hace ninguna
imagen. Se gasta de lo que haya cargado ahí. **No desvincular proyectos de esa cuenta de
facturación**: también paga Firebase Hosting y Cloud Run, o sea la tienda.

**Para repetir una** que salió mal, sacar la foto otra vez: la nueva reemplaza a la
anterior. Si la bici ya no está, `redraw_bike_portrait_internal(<juego>)` la hace de nuevo con
la misma foto. Va en otra dirección (`portrait_take`), porque la anterior quedó guardada por
un año en los teléfonos que la vieron, y la reemplaza cuando llega; mientras tanto se ve la que
había. No tiene botón: cada una cuesta plata.

**Google rechaza la foto de una pantalla** con la página de una tienda (dos de tres, el 22 y el
28 de diciembre). No ha rechazado la de una bici de verdad.

## La foto original

El dueño (2026-12-28): «¿en la base quedan las fotos originales? de esa forma puedo comparar».
Quedaban las 6 u 8 de cada bici, y no se podían abrir. «Foto original», sobre la imagen en la
ficha, las pone al lado (`BikePhotosViewer`); en la tabla de trabajos, al tocar la foto.

**La imagen no dice en qué estado llegó la bici.** Comparadas las cuatro primeras del taller:
cuadro, colores, letras grandes y piezas calzan, hasta un portacaramañola y una pata de apoyo.
Salen limpias y como nuevas: un asiento roto quedó entero, y unas barras oscuras de la horquilla,
plateadas. Faltaron los reflectantes de dos ruedas, una abrazadera y un adhesivo. Para un reclamo
vale la original.

## Seguir en el celular

El dueño (2026-12-21): «cuando uno esté haciendo el ingreso por desktop, que uno pueda
llevar la tarea de subir la foto al celular… y que me dé la opción de terminar ahí en el
celular con el diagnóstico rápido». El diseño es de GPT, láminas 3 y 4
(`~/Dev/plan-del-taller/bicis/celular-gpt/`).

1. **En el computador**, donde iba «Elegir foto de la bici», la tarjeta ofrece «Seguir en
   el celular». Va al último que se eligió en ese computador, al vinculado, o al teléfono
   de la misma cuenta.
2. **Suena ese teléfono.** Al tocar el aviso se abre `PhoneIntakePage`
   (`/taller/bicicletas/celular/<traspaso>`), directo en la cámara.
   **En el computador se ve que sonó** (`PhoneSentDialog`, lámina 5 de GPT). La primera
   vez que lo probó, el dueño creyó que no había llegado nada: la tarjeta decía
   «Esperando foto» y mostraba un código grande. «Que me deje más de manifiesto que se
   envió una notificación» (2026-12-22). El cuadro dice si va saliendo, si llegó, si ya
   se abrió allá (se cierra solo) o si no llegó, y sólo entonces muestra el código QR.
   El diagnóstico rápido de un trabajo ya guardado usa el mismo cuadro.
3. **La ficha se llena en las dos pantallas.** El teléfono manda las fotos a leer; el
   computador mira el mismo juego (`BikeIntakeSession.follow`) y llena su formulario, sin
   tocar lo que alguien escribió.
4. **En el teléfono hay dos salidas:** «Listo», y «Diagnóstico rápido» cuando el ingreso
   es de un trabajo y la revisión rápida está encendida. Con «Recepción con condiciones»
   encendida (2026-12-23) se suma «Condiciones y firma» (`phone_handoffs`, `canSign`): el
   computador guarda igual que para el diagnóstico y el teléfono abre
   `/taller/pegas/firma/<trabajo>` ([documentos-para-el-cliente.md](documentos-para-el-cliente.md)).

**El formulario del computador es el único que guarda.** Al pedir el diagnóstico guarda
la bici cuando termina de leerse, después el trabajo, y contesta con la bici de ese
trabajo; ahí el teléfono abre la revisión de siempre. Guarda solo únicamente si nadie
volvió al computador: con el formulario de la bici ya cerrado, apretar «Recibir» es de la
persona. Si falta la marca o algo obligatorio, el formulario queda abierto y el teléfono
dice «Falta guardar en el computador».

- **El traspaso** (`phone_handoffs`, 20261222130000) dice qué bici, qué juego de fotos, qué
  trabajo y en qué va. Dura medio día. Uno nuevo para la misma bici deja sin efecto el
  anterior, y uno terminado ya no se mueve. Lo único de la bici que lleva es lo que la
  persona confirmó o escribió en el celular (`said`, `phone_handoff_say_v1`,
  20261222234000), porque el que guarda es el computador.
- **Las dos pantallas se enteran** por el aviso de cambios de la tabla. Un reloj de seis
  segundos lo asegura si ese aviso se pierde.
- **A quién se puede mandar** lo dice `phone_handoff_targets_v1`: cuentas activas del
  taller con un teléfono que abrió la app en los últimos 45 días. El nombre del teléfono
  es el de sus ajustes (`user_fcm_tokens.device_name`) y lo escribe la app al registrarse,
  desde la primera versión que sabe abrir un traspaso. Uno sin nombre no se ofrece: le
  llegaría un aviso que no abre nada.
  El de quien manda (`agent_today_owner`) va marcado `away` para las demás cuentas
  (`phone_handoff_targets_v2`, 20261222170000): se puede elegir y nunca viene puesto,
  porque vive en otro país y un ingreso del taller le sonaría de madrugada. Cada
  computador recuerda el que eligió. Esconderlo, que fue lo primero, se lo quitó también
  a él: en su Mac usa la cuenta del taller y en el teléfono la suya. Una cuenta no dice en
  qué computador está la persona. El código QR sirve desde cualquier teléfono.
  El de quien ya marcó su salida, con otra gente en el taller, va marcado `gone` y tampoco
  viene puesto (`shop_person_at_internal`, 20261230220000), ni siquiera si fue el último
  que se usó. El 2026-12-29 el computador del taller seguía con la cuenta de quien se había
  ido, y a quien ingresaba la bici el botón le pedía la foto a ese teléfono. A las versiones
  hasta la 1.24.0, que proponen el último usado, no se les manda (`p_gone`).
- **El aviso** es `PHONE_HANDOFF` en `push-notification`. Va sólo a los teléfonos de esa
  persona, nunca al computador donde apretó el botón. Suena los primeros cinco minutos y
  si nadie lo abrió. Con la app abierta aparece adentro, sin sacar a la persona de donde
  está.
- **También se abre al abrir la app** (`PhoneHandoffWatch`, 20261228190000). En los cuatro
  primeros envíos reales, el 2026-12-28, pasó lo mismo: apretar el botón, tomar el teléfono y
  abrir la app a mano. La notificación quedaba atrás, la app mostraba lo de antes y había que
  mandarla de nuevo; el celular se abría 2 a 4 segundos después del segundo envío. Al partir y
  al volver a ella, la app pregunta si algo la espera (`phone_handoff_waiting_v1`) y lo abre:
  sólo lo que esa persona se mandó a sí misma, o lo de un celular vinculado que aceptó
  abrirse solo, hasta diez minutos después. Lo que manda otra persona se abre desde su
  notificación, que se retira cuando la tarea ya está en pantalla.
- **Si llegó lo dice quien lo manda**, no el botón que se apretó: `push-notification`
  anota en `phone_handoffs.rang` a cuántos teléfonos se lo entregó Google
  (20261222180000). Cero, o doce segundos sin saber, es que no llegó. Mandarlo otra vez
  reemplaza la notificación anterior en el teléfono (la etiqueta es por bici): la vieja
  abriría un traspaso que ya quedó sin efecto.
- **Quién espera a quién** en el ingreso lo lleva `IntakePhones` (`phone_handoff.dart`):
  se queda con el celular que sigue con una bici, le contesta cuando el trabajo se guarda
  y lo suelta si el ingreso se deja.

### Desde el navegador del celular

Un iPhone entra al ERP por la página web, sin la app (dueño, 2026-12-26). «Seguir en el celular»
sólo conocía la app: el código abría `vinabike://`, que en un iPhone es un error; si la página
llegaba a abrirse decía «Código vencido»; con el vínculo puesto no había a dónde mandar la tarea; y
quien tenía que poner su clave terminaba en Inicio, no en la bici. El 2026-12-29 dos bicis entraron
sin foto por eso. Desde ese día (20261230200000):

- **Un celular es un celular con la app o en su navegador** (`DeviceIdentity.isPhone`). El
  computador es el único al que no se le pasan tareas.
- **La cámara es la del teléfono** (`BikeIntakeSession.shoot`): en el navegador no hay cuadros que
  mirar para guiar. `BikeGuidedCameraPage.open` elige cuál; quien la abre no lo distingue. Un
  navegador sólo la muestra en respuesta a un toque: por eso ahí ninguna pantalla la abre sola
  (`opensAlone`) y la página del celular espera en «Fotografiar bici».
- **El código abre la página directo** en un iPhone o un iPad (`web/app-open.html`,
  `web/index.html` y su copia en `scripts/sync_seo_index.sh`); en los demás sigue probando la app.
- **Poner la clave vuelve a lo que se había abierto** (`WorkspaceManager`), una sola vez.
- **Un vínculo de navegador es de la persona, no del aparato** (`phone_links.in_browser`). Un iPhone
  guarda aparte lo de Safari, donde abre un código leído con la cámara, y lo de la página de la
  pantalla de inicio, donde llegan los avisos: son dos números de aparato distintos.
- **Si no recibe avisos, el computador muestra el código al tiro** (`rings`), sin decir que algo no
  llegó. Con «Recibir avisos» activado en la página de la pantalla de inicio suena como cualquiera, y
  su dueño aparece entre los celulares aunque nadie lo haya vinculado (`web_push_devices.phone_name`).
- **Recién vinculado, la página pregunta por la tarea durante veinte segundos** (`phoneJustLinked`):
  quien vincula lo hace para seguir ahí.

Probado el 2026-12-29 en Chrome haciéndose pasar por un iPhone, con una foto de 12 MP girada como las
suyas: sale derecha y se prepara en unos 2 segundos. Safari no se ha probado con las manos.

### Vincular un celular

El dueño (2026-12-22): «que al apretar pasarlo al celular, me abra solo la aplicación…
alguna especie de vinculación previa entre la aplicación de desktop y el celular mismo… y
que después esas vinculaciones uno las pueda administrar en settings».

1. **El código** (`PhoneLinkDialog`) sale desde Configuración › Celulares vinculados
   (`/settings/phones`), y desde «Seguir en el celular» cuando no hay ningún teléfono o se
   elige otro. El celular lo lee con su cámara, una vez.
2. **El sí se da en el celular** (`PhoneLinkAcceptPage`, `/settings/phones/<vínculo>`):
   con qué computador, y si las tareas se abren automáticamente. El cuadro del computador
   se cierra solo; si venía de «Seguir en el celular», la tarea parte a ese teléfono.
3. **Se administra en los dos lados:** el computador ve sus celulares y el celular sus
   computadores, con «Abrir automáticamente» y «Desvincular».

- **El vínculo es entre dos instalaciones de la app, no entre cuentas** (`phone_links`,
  20261222200000). Cada una tiene su número (`DeviceIdentity.key`), que viaja con su
  dirección de avisos (`user_fcm_tokens.device_key`). La tarea va a quien use hoy ese
  celular. Reinstalar la app la hace otra: se vincula de nuevo.
- **Abrirse sola es cosa de Android** (`PhoneHandoffReceiver.kt`). Al celular que lo
  aceptó, `push-notification` le manda sólo datos y la app pone lo demás. Con el teléfono
  en uso la abre al tiro, si la persona dio «Mostrar sobre otras apps»: sin ese permiso
  Android no deja que una app se abra desde el segundo plano. Bloqueado, suena y la tarea
  está adelante al desbloquearlo. Si a los tres segundos no abrió, suena la notificación.
  Aunque abra, deja una notificación callada por diez segundos: Google mira los últimos
  7 días de cada teléfono y atrasa los avisos urgentes que no muestran nada
  (firebase.google.com/docs/cloud-messaging/android-message-priority).
- **El permiso puede venir trabado** desde Android 15 en una app que no se instaló desde
  la tienda: la primera vez dice que no, y se destraba en los ajustes de la app, menú ⋮,
  «Permitir ajustes restringidos». La pantalla lo dice después de ese primer no, y al
  volver lo pide otra vez. Android abre la lista de todas las apps, no la nuestra: por
  eso la pantalla dice cuál buscar («vb-ERP»).
- **Probado en Android 16 simulado** (2026-12-22, `tool/camera_bench`): en uso con y sin
  el permiso, bloqueado con y sin clave, y con la app cerrada. Con el servidor y el aviso
  de Google de verdad, en uso y dormido: tres segundos desde el toque en el computador.
  El encendido va sólo si el
  teléfono ya estaba bloqueado: con él en uso, Android lo volvía a encender cuando la
  persona, que no quiso abrirla, apagaba la pantalla.

| Orden | Quién | Qué hace |
|---|---|---|
| `phone_link_offer_v1(computador, nombre)` | el computador | Un código nuevo. Dura diez minutos y bota el anterior que nadie leyó |
| `phone_link_v1(id)` | los dos | El código, o el vínculo que ya es |
| `phone_link_accept_v1(id, celular, nombre, si se abre sola, si es un navegador)` | el celular | Los vincula. Leerlo dos veces no cambia nada; los mismos dos aparatos quedan una sola vez |
| `phone_links_v1(aparato)` | los dos | Los suyos, con quién usa hoy cada celular y si le suena (`rings`). Sin nadie, no se le puede mandar |
| `phone_link_change_v1(id, si se abre sola, desvincular)` | los dos | |
| `phone_handoff_targets_v2(con los que se fueron)` | la persona | Los teléfonos: el propio primero, el de quien vive afuera al final y marcado; con `true`, también el de quien marcó su salida. La `v1` es de las versiones que no conocen ninguna marca |
| `phone_handoff_start_v2(id, a quién, bici, cliente, si se puede revisar, bici del trabajo, vínculo)` | el computador | Lo manda y suena. Con la bici de un trabajo ya guardado va directo al diagnóstico. Con un vínculo, sólo a ese aparato. La `v1` es de las versiones que no saben de vínculos |
| `phone_handoff_v1(id)` | los dos | Cómo va |
| `phone_handoff_waiting_v1(aparato)` | el celular | Lo que se abre solo al abrir la app, o nada |
| `phone_handoff_rang_v1(id, teléfonos)` | quien manda el aviso | A cuántos les llegó. Sólo el servidor |
| `phone_handoff_move_v1(id, paso, fotos, bici del trabajo)` | los dos | `open`, `photo`, `review` y `done` desde el teléfono; `saved` y `back` desde el computador |
