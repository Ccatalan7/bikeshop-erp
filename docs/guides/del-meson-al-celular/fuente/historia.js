  /* =================== La visita =================== */
  const IMG = {
    "r-recibir": [2160, 1800, "Pantalla Recibir con Camila Rojas, lo que deja, lo que pide y el presupuesto"],
    "r-con-bici": [2160, 1800, "Pantalla Recibir con la Specialized Carve Comp 29 elegida"],
    "f-ofrece": [2000, 1390, "Nueva bicicleta en el computador, con Seguir en el celular"],
    "f-notificacion": [2000, 1390, "Notificación enviada, con los botones Enviar de nuevo y Código QR"],
    "aceptar-vinculo": [868, 1828, "En el celular, Vincular con el computador del taller"],
    "c-camara-bici": [1732, 824, "La cámara del celular con la bici entera y un círculo en cada rueda"],
    "c-camara-cambio": [1732, 824, "La cámara del celular con el cambio trasero de cerca"],
    "f-lleno": [2000, 1390, "La ficha escrita sola en el computador, con la imagen de la bici"],
    "c-celular-lleno": [824, 1732, "La misma ficha en el celular, con Condiciones y firma, Diagnóstico rápido y Listo"],
    "c-firma-celular": [824, 1732, "Condiciones y firma en el celular: los plazos, Ver el documento y la firma de Camila"],
    "c-firmada-celular": [824, 1732, "La recepción ya firmada en el taller, con Diagnóstico rápido y Listo"],
    "c-revision-celular": [824, 1732, "Diagnóstico rápido en el celular: transmisión, frenos, ruedas y neumáticos"],
    "c-tres-celular": [824, 1732, "Revisión lista: Esencial $4.000, Recomendado $9.000 y Completo $17.000"],
    "c-presupuesto-celular": [824, 1732, "El presupuesto recomendado de $9.000, por enviar"],
    "r-pide": [2160, 1800, "Pantalla Recibir con Lo que pidió: cadena, cerca de $16.000, y regulación de cambios, $4.000"],
  };
  const PC = "En el computador", CEL = "En el celular";
  const STEPS = [["Llega", "Quién es, qué deja, qué pide"], ["Al celular", "Un toque y suena"], ["La foto", "La bici entera, de lado"], ["De cerca", "El cambio y la manilla"], ["La vuelta", "La ficha se escribe sola"], ["La firma", "Plazos y garantía, con el dedo"], ["Diagnóstico rápido", "Cuatro sistemas y su precio"], ["Recibida", "El aviso a Camila"], ["Otros casos", "Y si algo no sale"]];
  const BEATS = [
    { s: 1, scene: "llega", title: "Camila llega con su bici", text: "Es su primera vez en el taller. En el mesón se abre «Nuevo trabajo» y aparece «Recibir», que se llena de arriba a abajo.", note: "Camila y sus horas son un ejemplo. Las pantallas son las de verdad." },
    { s: 1, img: "r-recibir", k: PC, hs: [13, 13.2, 74, 7.6], tag: "Quién es", title: "1. Quién es", text: "Se busca a la persona, o se crea ahí mismo. Con su celular anotado, los avisos por WhatsApp le llegan solos." },
    { s: 1, img: "r-recibir", k: PC, hs: [13, 31.4, 74, 7.8], tag: "Qué deja", title: "2. Qué deja", text: "Casi siempre, la bicicleta. Los otros tres casos están al final." },
    { s: 1, img: "r-recibir", k: PC, hs: [13, 43.9, 74, 15.2], tag: "Con sus palabras", title: "3. Qué pide", text: "Tal como lo dijo. La entrega puede quedar sin fecha." },

    { s: 2, scene: "antes", title: "Aquí antes se escribía todo", text: "Marca, modelo, año, aro, velocidades, frenos. Con la persona esperando, casi nunca se alcanzaba." },
    { s: 2, img: "r-recibir", k: PC, hs: [13, 22.4, 14.8, 4.5], tag: "Bici nueva", title: "4. «Agregar bicicleta»", text: "Si la bici ya hubiera venido, aparecería aquí con su nombre: se toca y, si no tiene foto, «Fotografiar bici» sale al lado." },
    { s: 2, img: "f-ofrece", k: PC, hs: [1.7, 15.2, 36.2, 23.3], tag: "Un toque", title: "5. «Seguir en el celular»", text: "Abajo dice a qué celular va. Con la flecha se elige otro." },
    { s: 2, scene: "salta", title: "El celular suena y queda en la cámara", text: "El mecánico no busca la app ni escribe nada: va donde está la bici.", tags: [["person", "Una persona", "Aprieta «Seguir en el celular» en el mesón."], ["auto", "Solo", "Suena, se abre y deja lista la cámara. Con el celular bloqueado, aparece al desbloquearlo."]] },
    { s: 2, img: "f-notificacion", k: PC, hs: [31.2, 13.6, 37.5, 72.9], tag: "Si no suena", title: "¿No sonó? «Código QR»", text: "El computador dice si llegó. Si no, se lee el código con la cámara del celular y sigue en el mismo punto. Un iPhone va siempre por aquí, salvo que tenga activados sus avisos." },
    { s: 2, img: "aceptar-vinculo", k: CEL, hs: [5, 82, 90, 14.5], tag: "Una sola vez", title: "El celular se vincula una vez", text: "En el computador: Configuración, Celulares vinculados. El celular lee el código y se aprieta «Vincular», con «Abrir automáticamente» puesto. Un iPhone abre la página del ERP: primero se entra con la cuenta." },

    { s: 3, scene: "apunta", title: "6. La bici entera, de lado", text: "Con la cadena hacia el celular y las dos ruedas adentro.", tags: [["person", "Una persona", "Apunta y se queda quieta."], ["auto", "Solo", "Encuentra las dos ruedas y saca la foto."]] },
    { s: 3, img: "c-camara-bici", k: CEL, hs: [30.4, 6.9, 14.5, 11.4], tag: "Una cosa a la vez", title: "Dice qué hacer, de a una cosa", text: "«Acércate», «Endereza», «Quieto». En verde, ya la encontró." },
    { s: 3, img: "c-camara-bici", k: CEL, hs: [81.2, 73.9, 9.4, 19.4], tag: "Siempre sirve", title: "El botón blanco siempre sirve", text: "Si no dispara sola, se aprieta y listo. También con una bici rara o poca luz." },

    { s: 4, scene: "cerca", title: "7. El cambio y la manilla, de cerca", text: "De ahí salen la marca, las velocidades y el freno.", tags: [["person", "Una persona", "Acerca el celular a cada pieza."], ["na", "Se puede saltar", "Con apuro, basta la primera foto."]] },
    { s: 4, img: "c-camara-cambio", k: CEL, hs: [21.7, 6.9, 31.8, 11.4], tag: "Espera", title: "Espera hasta ver la pieza", text: "Si apunta a otra parte o está lejos, lo dice y no dispara." },
    { s: 4, img: "c-camara-cambio", k: CEL, hs: [90.4, 76.6, 8, 13.8], tag: "Listo", title: "«Listo», cuando ya está", text: "Se puede apretar después de la primera foto." },

    { s: 5, scene: "vuelve", title: "8. Los datos vuelven solos", text: "En menos de medio minuto la ficha queda escrita en las dos pantallas.", tags: [["auto", "Solo", "Lee las fotos, busca el modelo y llena la ficha."]] },
    { s: 5, scene: "imagen", title: "Y la foto se vuelve su imagen", text: "Limpia y de lado, como en un catálogo. Así se ve en su ficha y en la lista de bicis." },
    { s: 5, img: "f-lleno", k: PC, hs: [1.8, 54.4, 36, 42.2], tag: "Lo que leyó", title: "Lo dudoso se confirma con un toque", text: "Es lo que ese modelo trae de fábrica. Si Camila le puso otros neumáticos, se cambian con el lápiz: quedan en su bici y el modelo del catálogo sigue igual." },
    { s: 5, img: "c-celular-lleno", k: CEL, hs: [6.4, 77, 87.2, 21.4], tag: "Lo que sigue", title: "En el celular quedan tres botones", text: "Primero la firma, con Camila todavía ahí. Después el diagnóstico, con la bici al frente. «Listo» termina en cualquier momento." },

    { s: 6, scene: "firma", title: "9. Camila firma con el dedo", text: "Se aprieta «Condiciones y firma» y se le pasa el celular.", tags: [["person", "Una persona", "Le muestra los plazos y le pasa el celular."], ["na", "Se puede saltar", "La bici se recibe igual. Camila puede aceptar o firmar después, por WhatsApp."]] },
    { s: 6, img: "c-firma-celular", k: CEL, hs: [6.6, 3, 86.8, 17.8], tag: "Se lee con Camila", title: "Los plazos, en tres líneas", text: "Quince días para retirarla sin costo, desde que se le avisa que está lista. Después, bodegaje con tope. Al año, la ley la da por abandonada. «Ver el documento» lo abre completo." },
    { s: 6, img: "c-firma-celular", k: CEL, hs: [6.6, 20.8, 86.8, 12], tag: "Si hay algo", title: "Cómo llegó y qué se queda", text: "Un rayón, un golpe, las luces, la caramayola. Se anota antes de firmar y sale en el documento." },
    { s: 6, img: "c-firma-celular", k: CEL, hs: [6.6, 40.2, 86.8, 24.7], tag: "Con el dedo", title: "Firma en el recuadro", text: "Con «Borrar» parte de nuevo. «Firmar y recibir» se prende cuando ya hay una firma." },
    { s: 6, img: "c-firmada-celular", k: CEL, hs: [6.6, 40.2, 86.8, 23.8], tag: "Queda guardada", title: "Queda firmada, y ella recibe su copia", text: "Le llega por WhatsApp con su firma puesta. De aquí se sigue con el diagnóstico.", tags: [["auto", "Solo", "Guarda la firma en el documento y le manda la copia."]] },
    { s: 6, img: "c-firma-celular", k: CEL, hs: [6.6, 92, 86.8, 6.5], tag: "Si va apurada", title: "¿No alcanza a firmar?", text: "«Enviar por WhatsApp»: le llega el documento con dos botones, «Acepto las condiciones» y «Firmar con el dedo», para firmarlo en su propio celular. Aunque nadie apriete nada, igual le llega con el aviso de recibida." },

    { s: 7, scene: "revisa", title: "10. Diagnóstico rápido", text: "Transmisión, frenos, ruedas y neumáticos, con la bici al frente.", tags: [["person", "Una persona", "Toca cómo viene cada sistema."], ["auto", "Solo", "Arma tres presupuestos con su precio."], ["na", "Se puede saltar", "Queda pendiente en Hoy."]] },
    { s: 7, img: "c-revision-celular", k: CEL, hs: [5, 63.6, 90, 15.4], tag: "Freno trasero", title: "Se toca lo que tiene", text: "Adelante está bien, atrás frena poco. Lo que está bien también se marca." },
    { s: 7, img: "c-tres-celular", k: CEL, hs: [5, 31, 90, 7.8], tag: "A un toque", title: "Salen tres presupuestos", text: "Esencial, lo que no puede esperar. Recomendado, lo que conviene hacer ahora. Completo, todo. Viene puesto el recomendado y se cambia con un toque." },
    { s: 7, img: "c-tres-celular", k: CEL, hs: [5, 56.2, 90, 7.4], tag: "Al trabajo", title: "«Pasar al presupuesto»", text: "Agrega al trabajo las líneas del que está elegido." },
    { s: 7, img: "c-presupuesto-celular", k: CEL, hs: [5, 28.2, 90, 38.6], tag: "Por enviar", title: "El presupuesto queda armado", text: "Cada línea dice por qué está. Con la equis se saca la que no va, y arriba se puede cambiar de presupuesto." },

    { s: 8, img: "r-con-bici", k: PC, hs: [79.6, 88.8, 8.2, 6], tag: "El último toque", title: "11. «Recibir»", text: "El trabajo queda con su número. Si se siguió en el celular con la firma o el diagnóstico, el computador lo guarda solo." },
    { s: 8, scene: "aviso", title: "A Camila le llega el aviso", text: "Por WhatsApp, con su número de trabajo y el documento en PDF. Por ese mismo chat recibirá el presupuesto para aprobar.", tags: [["auto", "Solo", "Sale al recibir, o al firmar."], ["na", "Si no firmó", "Trae dos botones: «Acepto las condiciones» y «Firmar con el dedo»."]] },
    { s: 8, scene: "tresMeses", title: "La próxima vez, un toque", text: "La bici ya tiene su imagen, sus partes y lo que se le hizo. No se le saca foto ni se escribe de nuevo.", tags: [["person", "Para que firme", "En el trabajo se toca su etapa y «Recepción sin aceptar»."]] },

    { s: 9, img: "r-pide", k: PC, hs: [13, 67.4, 74, 18.6], tag: "Con su precio", title: "Pide algo concreto", text: "«Cambio de cadena»: el precio aparece apenas se escribe, y se le dice al tiro. «Elegir» muestra las que le calzan a su bici." },
    { s: 9, scene: "rueda", title: "Deja una rueda, no la bici", text: "«Componente» y la pieza. No pide foto ni datos de la bici." },
    { s: 9, scene: "precio", title: "Sólo quiere saber el precio", text: "«Sólo cotiza». Queda guardada la cotización sin ninguna bici en el taller." },
    { s: 9, scene: "garantia", title: "Vuelve por lo mismo", text: "«Garantía» y el trabajo original. Así se ve qué se le hizo y cuándo." },
    { s: 9, sheet: "noSale", k: "Si algo no sale", title: "Nada de esto detiene un ingreso", text: "Todo se puede saltar y completar después." },
    { s: 9, sheet: "resumen", k: "De un vistazo", title: "Los once pasos", text: "Lo amarillo lo hace una persona. Lo azul pasa solo." },
  ];

  /* =================== Láminas =================== */
  const ICON = {
    tick: '<svg viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><path d="M5 10.4l3.2 3.2L15 6.8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  };
  const I = (i) => ` style="--i:${i}"`;
  const SHEETS = {
    noSale: () => {
      const c = [
        ["El celular no suena", "«Código QR» en el computador, y se lee con la cámara."],
        ["Es un iPhone", "Con cada bici se lee el código y se toca «Fotografiar bici». Basta una foto, entera y de lado."],
        ["La cámara no dispara", "Botón blanco."],
        ["Leyó mal un dato", "Con el lápiz se escribe el correcto."],
        ["No quiere firmar", "«Recibir» igual. Sin aceptar las condiciones, no se le cobra bodegaje."],
        ["No hay tiempo de revisar", "«Recibir» igual. El diagnóstico queda pendiente en Hoy."],
        ["No hay celular a mano", "Marca, modelo y color se escriben en el computador, como antes."],
        ["La foto ya está en el computador", "«Elegir foto», debajo de «Seguir en el celular»."],
        ["Quedó ingresada sin foto", "Se le saca después: en el celular, Trabajos, el nombre de la bici y «Fotografiar bici»."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ul class="cases anchos">${c.map((x) => `<li><b>${x[0]}</b><span>${x[1]}</span></li>`).join("")}</ul></div></div>`;
    },
    resumen: () => {
      const r = [
        ["1", "Quién es", "Mesón"], ["2", "Qué deja", "Mesón"], ["3", "Qué pide", "Mesón"], ["4", "«Agregar bicicleta»", "Mesón. Si ya vino, se toca su nombre."],
        ["5", "«Seguir en el celular»", "Mesón"], ["", "Suena y abre la cámara", ""],
        ["6", "La bici entera, de lado", "Mecánico"], ["", "Saca la foto al ver las dos ruedas", ""], ["7", "El cambio y la manilla, de cerca", "Mecánico. Se puede saltar."],
        ["8s", "Escribe la ficha y hace la imagen", "En las dos pantallas."],
        ["9", "«Condiciones y firma»", "El cliente, con el dedo. Se puede saltar."], ["", "Guarda la firma y manda la copia", ""],
        ["10", "Diagnóstico rápido", "Mecánico. Se puede saltar."], ["", "Arma tres presupuestos con su precio", ""],
        ["11", "«Recibir»", "Mesón"], ["", "Número de trabajo y aviso a WhatsApp", ""],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ol class="chain dos">${r.map((x, i) => `<li${I(i * 0.5 + 1)}><span class="ic ${/^\d+$/.test(x[0]) ? "p" : ""}">${parseInt(x[0], 10) || ICON.tick}</span><span><b>${x[1]}</b>${x[2] ? `<small>${x[2]}</small>` : ""}</span></li>`).join("")}</ol>
        <div class="legend"><span><i class="sw" style="background:var(--mark)"></i> Una persona</span><span><i class="sw" style="background:var(--auto)"></i> Solo</span></div></div></div>`;
    },
  };
