  /* =================== La visita =================== */
  const IMG = {
    "b-bandeja": [760, 1560, "Mensajería en la barra derecha: tres chats sin leer en verde, con su número, y dos ya leídos"],
    "h-esperan": [760, 1560, "Hoy: Responder a Ignacia y Responder a Tomás, con la hora en que escribieron"],
    "c-precio": [760, 1560, "El chat de Ignacia con la respuesta escrita: la cámara 29 sale $6.000 y el cambio $5.000"],
    "c-adjuntar": [760, 1560, "Adjuntar: Galería, Cámara y Archivo"],
    "c-trabajo": [760, 1560, "El chat de Tomás con su trabajo arriba: PG-00846, En curso, aprobado $38.000"],
    "c-transferencia": [920, 432, "Mensajes automáticos: Datos de transferencia y Pedir reseña en Google"],
    "c-24": [760, 1560, "El chat de Benjamín, que escribió hace tres días: WhatsApp dice sólo mensajes autorizados"],
    "c-saludo": [840, 1152, "Mensajes WhatsApp: Primer contacto elegido, con el saludo tal como le llega y el botón Enviar"],
    "c-contesto": [760, 1560, "Benjamín contestó y arriba del chat está lo que quedó sin enviar, con el botón Usar"],
    "h-responder": [760, 1560, "Responder a Ignacia desde Hoy: lo que escribió, los precios del catálogo y la propuesta de Claude"],
  };
  const BARRA = "En la barra derecha";
  const STEPS = [["Quién espera", "Mensajería y «Hoy»"], ["Un precio", "Se mira y se contesta"], ["Qué bici es", "Una foto, antes de nada"], ["¿Está lista?", "El día, no la hora"], ["La plata", "Los datos, y confirmar"], ["Pasaron 24 horas", "Un saludo, y esperar"], ["Claude", "Si nadie alcanza, y en «Hoy»"], ["Otros casos", "Y si algo no sale"]];
  const BEATS = [
    { s: 1, scene: "espera", title: "El mesón está vacío, y hay tres esperando", text: "En el mesón se ve quién llegó. En el chat hay que mirar.", note: "Ignacia, Tomás y sus montos son un ejemplo. Las pantallas son las de verdad." },
    { s: 1, img: "b-bandeja", k: BARRA, hs: [0, 25.8, 87.4, 30.6], tag: "Sin leer", title: "1. «Mensajería»", text: "En verde, lo que nadie ha abierto. Arriba, lo último que llegó.", tags: [["na", "Ojo", "El número se borra para todos apenas uno abre el chat, haya contestado o no."]] },
    { s: 1, img: "h-esperan", k: BARRA, hs: [3.4, 32.8, 80.6, 17.6], tag: "Falta contestar", title: "En «Hoy» siguen hasta que alguien contesta", text: "«Responder» muestra lo conversado y deja contestar ahí mismo.", tags: [["na", "Ojo", "A los seis días se va de la lista, contestada o no."]] },

    { s: 2, scene: "precio", title: "Ignacia quiere saber cuánto sale", text: "Primero se mira: en «Venta Rápida», o preguntándole al «Asistente IA». Dice el precio y cuántas quedan." },
    { s: 2, img: "c-precio", k: BARRA, hs: [2.4, 79.6, 82.4, 19.4], tag: "Corto", title: "2. Se contesta corto", text: "El precio, qué incluye y qué sigue. Sale con el botón azul o con Enter.", tags: [["person", "Varias cosas", "En «⋮», «Crear cotización»: se arma con cada precio y se le envía en PDF."]] },

    { s: 3, scene: "queBici", title: "3. Qué bici es, y una foto", text: "Marca, modelo y una foto de la pieza, puesta donde va. Recién ahí se dice si calza.", tags: [["na", "No basta", "El modelo solo: el freno o las ruedas pueden no ser los que traía."]] },
    { s: 3, img: "c-adjuntar", k: BARRA, hs: [3.4, 61.4, 86.2, 29.6], tag: "Qué se manda", title: "4. Mandarle una foto o un PDF", text: "«+» y «Foto o archivo». «Galería» para una foto, «Archivo» para un PDF. Se ve antes de enviarse.", tags: [["na", "Instagram", "Recibe fotos, no PDF. Messenger, igual."]] },

    { s: 4, img: "c-trabajo", k: BARRA, hs: [0, 13.8, 87.4, 17.6], tag: "Su bici", title: "5. Arriba del chat está su trabajo", text: "Qué bici es, en qué va y cuánto aprobó. Se contesta con eso, sin salir del chat." },
    { s: 4, scene: "hora", title: "6. Se dice el día, no la hora", text: "Una hora que se atrasa es un viaje perdido.", tags: [["auto", "Solo", "Al marcarla «Terminado» le llega el aviso de que está lista. No se escribe a mano."]] },

    { s: 5, img: "c-transferencia", k: BARRA, hs: [3, 37, 94, 27], tag: "Un toque y le llegan", title: "7. Los datos para transferir", text: "«+», «Mensajes para el cliente» y «Mensajes automáticos». No se escriben de memoria.", tags: [["na", "Con un trabajo", "Ese botón dice «Solicitud al cliente»."]] },
    { s: 5, scene: "transferencia", title: "8. El comprobante no es la plata", text: "Se le agradece y se revisa. Se confirma cuando está en la cuenta, y recién ahí se le pasa la bici." },

    { s: 6, img: "c-24", k: BARRA, hs: [2.4, 82.6, 82.4, 16.6], tag: "Más de 24 horas", title: "9. Dice «sólo mensajes autorizados»", text: "WhatsApp cierra el chat 24 horas después de lo último que escribió. Se escribe igual, y se envía." },
    { s: 6, img: "c-saludo", k: BARRA, hs: [2.6, 25.4, 94.4, 29.4], tag: "Así le llega", title: "Sale un saludo primero", text: "Se abre solo: «Primer contacto», se lee y «Enviar». Va con el nombre de la cuenta que está abierta." },
    { s: 6, img: "c-contesto", k: BARRA, hs: [0, 13.8, 87.4, 16.4], tag: "Lo que faltaba decirle", title: "Cuando contesta, «Usar»", text: "Lo escrito quedó arriba del chat, a la vista de todos. «Usar» lo baja al campo.", tags: [["auto", "Salen siempre", "El presupuesto, el aviso de que está lista, el comprobante y un PDF."]] },

    { s: 7, scene: "noche", title: "Si nadie contesta, contesta Claude", text: "Con el taller cerrado, al rato. Abierto, a los 15 minutos en Instagram y a los 45 en WhatsApp. Sólo lo simple, y se ve con su nombre.", tags: [["person", "Al abrir", "Se lee qué preguntaron y qué les dijo."]] },
    { s: 7, img: "h-responder", k: BARRA, hs: [2.4, 75.4, 82.4, 23.8], tag: "Se puede cambiar", title: "10. Si ya dejó una respuesta escrita", text: "Al tocar «Responder» en «Hoy». Se lee, se cambia lo que no va y se envía. Arriba dice de qué precios la sacó.", tags: [["person", "Una persona", "Siempre la manda alguien: esa no sale sola."]] },

    { s: 8, sheet: "noSale", k: "Si algo no sale", title: "Los casos de todos los días", text: "Lo que ya le llegó no se puede borrar." },
    { s: 8, sheet: "resumen", k: "De un vistazo", title: "Los diez pasos", text: "Lo amarillo lo hace una persona. Lo azul pasa solo." },
  ];

  /* =================== Láminas =================== */
  const ICON = {
    tick: '<svg viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><path d="M5 10.4l3.2 3.2L15 6.8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  };
  const I = (i) => ` style="--i:${i}"`;
  const SHEETS = {
    noSale: () => {
      const c = [
        ["Pregunta hasta qué hora hay alguien", "El cierre de ese día sale arriba en «Hoy». El «Asistente IA» también lo dice."],
        ["Mandó un audio", "Debajo queda escrito lo que dijo. Un precio o una medida se escuchan igual."],
        ["Escribió sólo para dar las gracias", "Se abre y listo. «Hoy» no lo cuenta como espera."],
        ["No salió", "Queda en rojo y el texto vuelve al campo. Se envía de nuevo."],
        ["Le escribí a quien no era", "Se le aclara al tiro, en el mismo chat."],
        ["Reclama por un trabajo", "No se discute por escrito: que la traiga, y se prueba ahí mismo."],
        ["Es un proveedor", "En «⋮», «Es de un proveedor»: el chat pasa a «Proveedores»."],
        ["Estoy con el celular", "«Mensajes», arriba a la derecha: es la misma bandeja."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ul class="cases anchos">${c.map((x) => `<li><b>${x[0]}</b><span>${x[1]}</span></li>`).join("")}</ul></div></div>`;
    },
    resumen: () => {
      const r = [
        ["1", "«Mensajería»", "Quién espera."], ["", "«Hoy» lo recuerda", "Hasta que alguien conteste."],
        ["2", "El precio, mirado", "Y corto."], ["3", "Qué bici es, y una foto", "Antes de decir que calza."], ["4", "Una foto o un PDF", "En «+»."],
        ["5", "Su trabajo, arriba", "En qué va."], ["6", "El día, no la hora", "Si está lista."],
        ["", "El aviso de que está lista", ""],
        ["7", "Los datos para transferir", "Un toque."], ["8", "Se confirma con la plata", "No con el comprobante."],
        ["9", "Más de 24 horas, un saludo", "Lo escrito queda esperando."], ["", "Si nadie alcanza, contesta Claude", ""],
        ["10", "Lo que propone Claude", "Se lee, y recién ahí se envía."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ol class="chain dos">${r.map((x, i) => `<li${I(i * 0.5 + 1)}><span class="ic ${/^\d+$/.test(x[0]) ? "p" : ""}">${parseInt(x[0], 10) || ICON.tick}</span><span><b>${x[1]}</b>${x[2] ? `<small>${x[2]}</small>` : ""}</span></li>`).join("")}</ol>
        <div class="legend"><span><i class="sw" style="background:var(--mark)"></i> Una persona</span><span><i class="sw" style="background:var(--auto)"></i> Solo</span></div></div></div>`;
    },
  };
