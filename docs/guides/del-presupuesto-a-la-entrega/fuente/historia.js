  /* =================== La visita =================== */
  const IMG = {
    "p-enviar": [840, 700, "Pasos del trabajo PG-00812: el presupuesto de $9.000 con el botón Enviar"],
    "p-aprobo": [840, 700, "El presupuesto ya enviado, con En persona, Por teléfono, Por WhatsApp y Autoriza el taller"],
    "a-ajustar": [2000, 1220, "Ajustar presupuesto: el esencial de $4.000 encendido y la limpieza para después"],
    "t-sigue": [860, 500, "La etapa de un trabajo en la tabla: a la izquierda en qué está, a la derecha la flecha a lo que sigue"],
    "p-cobrar": [840, 700, "La fase Entrega de un trabajo terminado, con Cobrar y Entregar"],
    "c-cobrar": [2000, 1143, "Cobrar $9.000 a Camila Rojas, con Débito elegido"],
    "c-transferencia": [2000, 1143, "Cobrar con Transferencia: falta el número de operación"],
    "c-abono": [2000, 1143, "Cobrar $5.000 de $9.000 en efectivo: queda debiendo $4.000"],
    "p-entregar": [840, 700, "La fase Entrega de un trabajo pagado, con Entregar"],
    "q-cobro": [840, 540, "Cobro de $9.000: Cobrar y entregar, Entregar sin cobrar, Sólo cobrar"],
  };
  const PC = "En el computador";
  const STEPS = [["El presupuesto", "Se mira y se manda"], ["Le llega", "Dos toques y aprueba"], ["De palabra", "En el mesón o por teléfono"], ["Le pareció caro", "Se deja algo para después"], ["Al taller", "La flecha a lo que sigue"], ["Está lista", "El aviso sale solo"], ["Cobrar", "Con uno o dos medios"], ["Entregar", "Su comprobante y su garantía"], ["Otros casos", "Y si algo no sale"]];
  const BEATS = [
    { s: 1, scene: "revisada", title: "La bici de Camila ya está revisada", text: "El diagnóstico dejó un presupuesto de $9.000. A ella todavía no le llega nada.", note: "Sigue donde termina «Del mesón al celular». Camila y sus montos son un ejemplo; las pantallas son las de verdad." },
    { s: 1, img: "p-enviar", k: PC, hs: [6, 23.6, 82.4, 13], tag: "En qué va", title: "1. «Pasos del trabajo»", text: "En Trabajos se toca su estado y ahí están las tres partes: Recepción, Taller y Entrega. Lo que lleva el presupuesto se ve en el trabajo." },
    { s: 1, img: "p-enviar", k: PC, hs: [63, 50, 22.8, 11.4], tag: "Le llega a Camila", title: "2. «Enviar»", text: "Pregunta una vez y sale por WhatsApp. También está arriba de su chat, como «Enviar presupuesto»." },

    { s: 2, scene: "llegaPpto", title: "Le llega con todo", text: "El PDF con cada cosa y su precio, y dos botones.", tags: [["auto", "Solo", "Si no contesta, a los dos días le llega un recordatorio."]] },
    { s: 2, scene: "aprueba", title: "Aprueba en dos toques", text: "Primero ve el resumen. Recién «Sí, apruebo» aprueba.", tags: [["person", "Camila", "«Revisar y aprobar» y «Sí, apruebo»."], ["auto", "Solo", "Queda anotado y el trabajo pasa a la cola del taller."]] },

    { s: 3, scene: "dice", title: "¿Lo dijo de palabra?", text: "En el mesón, por teléfono o escrito en el chat: vale igual, y hay que anotarlo.", tags: [["na", "Sin anotarlo", "El trabajo termina sin factura y no se puede cobrar bien."]] },
    { s: 3, img: "p-aprobo", k: PC, hs: [16.2, 72.2, 70, 24.4], tag: "Cómo aprobó", title: "3. Un toque: cómo aprobó", text: "«En persona», «Por teléfono» o «Por WhatsApp». Si fue un error, se deshace en el mismo lugar." },

    { s: 4, scene: "caro", title: "Pregunta si se puede por menos", text: "Casi siempre se puede: hay cosas que frenan la bici y otras que pueden esperar." },
    { s: 4, img: "a-ajustar", k: PC, hs: [10.6, 15.4, 43.4, 34], tag: "Qué espera", title: "4. «Ajustar presupuesto»", text: "«Esencial» deja sólo lo que no puede esperar. O se apaga una cosa a la vez." },
    { s: 4, img: "a-ajustar", k: PC, hs: [75.4, 88, 14.2, 7.4], tag: "Total nuevo", title: "Se envía con el total nuevo", text: "A la derecha se lee el mensaje tal como le llega. Si ya dijo que sí, «Ya aprobó».", tags: [["auto", "Solo", "Lo que quedó para después se guarda en su bici y vuelve a salir al entregarla."]] },

    { s: 5, img: "t-sigue", k: "En la tabla de Trabajos", hs: [63.6, 26.6, 15.6, 21.6], tag: "Lo que sigue", title: "5. La flecha pasa a lo que sigue", text: "A la izquierda, en qué está la bici. A la derecha, el paso que viene. En el celular el primer toque lo muestra y el segundo avanza." },
    { s: 5, scene: "trabaja", title: "Se repara con la lista a la vista", text: "El trabajo dice qué hacer, por qué y qué repuestos lleva. Si falta uno, «Falta repuesto» lo deja esperando.", tags: [["person", "Mecánico", "Hace lo aprobado. Si aparece algo más, se agrega y se pide otra aprobación."]] },
    { s: 5, img: "t-sigue", k: "En la tabla de Trabajos", hs: [63.6, 52.4, 15.6, 21.6], tag: "Terminar", title: "6. Probada, y recién ahí «Terminado»", text: "Desde ese toque corre el aviso a la dueña de la bici.", tags: [["auto", "Solo", "Queda hecha la factura y los repuestos salen del stock."]] },

    { s: 6, scene: "avisoLista", title: "Le avisa a los diez minutos", text: "Con el horario de ese día y el mapa.", tags: [["auto", "Solo", "Si no viene, se le recuerda a los 3, 10 y 30 días."], ["na", "No hace falta", "Escribirle «está lista» a mano: le llegaría dos veces."]] },

    { s: 7, scene: "viene", title: "Camila viene a buscarla", text: "Se busca su nombre en Trabajos. Primero se cobra." },
    { s: 7, img: "p-cobrar", k: PC, hs: [7.4, 49.4, 78.8, 13.4], tag: "Pago", title: "7. «Cobrar»", text: "En «Entrega». La factura ya está hecha: no se escribe nada." },
    { s: 7, img: "c-cobrar", k: PC, hs: [4, 31.4, 48.4, 21], tag: "Con qué paga", title: "8. El medio, y «Cobrar»", text: "No viene ninguno puesto, para no anotar uno por otro. El IVA se pone solo según el medio." },
    { s: 7, scene: "comprobante", title: "¿Transfirió?", text: "El comprobante no prueba que la plata llegó. Se mira en el banco antes de pasarle la bici." },
    { s: 7, img: "c-transferencia", k: PC, hs: [4, 61, 48.4, 12], tag: "Del banco", title: "El número de operación", text: "Sale en el aviso del banco. Con él, el pago se encuentra después en la cartola." },
    { s: 7, img: "c-abono", k: PC, hs: [3.4, 15.4, 49.4, 20], tag: "La primera parte", title: "¿Con dos medios?", text: "Se cambia el monto y se cobra la primera parte. Después, «Cobrar» de nuevo con lo que falta." },

    { s: 8, img: "p-entregar", k: PC, hs: [7.4, 60, 78.8, 13.6], tag: "Se la lleva", title: "9. «Entregar»", text: "Recién cuando la bici sale por la puerta: desde ese día corre la garantía." },
    { s: 8, scene: "seVa", title: "Le llega su comprobante", text: "Con lo que se le hizo y hasta cuándo tiene garantía: 45 días por el trabajo y 6 meses por los repuestos nuevos.", tags: [["auto", "Solo", "Tres horas después se le pide una reseña, una vez al año."]] },

    { s: 9, img: "q-cobro", k: PC, hs: [7, 46.6, 78.6, 44.4], tag: "Tres salidas", title: "¿Se la lleva sin pagar?", text: "Al pasar a Entregado pregunta. «Entregar sin cobrar» deja la deuda anotada en su factura." },
    { s: 9, sheet: "noSale", k: "Si algo no sale", title: "Casi todo se puede volver atrás", text: "Lo que ya le llegó al cliente, no." },
    { s: 9, sheet: "resumen", k: "De un vistazo", title: "Los nueve pasos", text: "Lo amarillo lo hace una persona. Lo azul pasa solo." },
  ];

  /* =================== Láminas =================== */
  const ICON = {
    tick: '<svg viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><path d="M5 10.4l3.2 3.2L15 6.8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  };
  const I = (i) => ` style="--i:${i}"`;
  const SHEETS = {
    noSale: () => {
      const c = [
        ["Me equivoqué de estado", "«Deshacer», abajo, apenas se cambia. Hasta diez minutos después, arriba en el menú de su estado. Más tarde, en «Pasos del trabajo», «Volver al taller»."],
        ["El presupuesto salió con un error", "Se corrige en el trabajo y «Reenviar». Le llega el nuevo."],
        ["Dice que no lo puede abrir", "«Ajustar» escribe el detalle en el mensaje, sin PDF."],
        ["No aceptó", "«No aceptó». Pasa a «Retiro sin servicio» y se le avisa que puede retirarla."],
        ["Apareció algo más al repararla", "Se agrega al trabajo y sale «Pedir aprobación». Si ya lo aceptó por el chat y nadie lo agregó, al terminar lo pregunta: «Agregarlo»."],
        ["Cobré con el medio equivocado", "En su factura, «Deshacer pago», y se cobra de nuevo con el que corresponde."],
        ["Se la llevó y nadie la marcó", "«Entregar» ahora. El comprobante le llega igual."],
        ["Vuelve por lo mismo", "«Nuevo trabajo», «Garantía» y el trabajo original."],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ul class="cases anchos">${c.map((x) => `<li><b>${x[0]}</b><span>${x[1]}</span></li>`).join("")}</ul></div></div>`;
    },
    resumen: () => {
      const r = [
        ["1", "«Pasos del trabajo»", "Mesón. Se toca su estado."], ["2", "«Enviar»", "Mesón. Pregunta una vez."], ["", "Le llega el PDF con sus botones", ""], ["", "Si aprueba con el botón, pasa al taller", ""],
        ["3", "Cómo aprobó", "Sólo si fue de palabra."], ["4", "«Ajustar presupuesto»", "Sólo si le pareció caro."],
        ["5", "La flecha: empezar", "Mecánico"], ["6", "La flecha: terminar", "Mecánico. Probada antes."], ["", "Factura, stock y aviso de lista", ""],
        ["7", "«Cobrar»", "Mesón"], ["8", "El medio", "Con transferencia, su número."],
        ["9", "«Entregar»", "Mesón. Cuando sale por la puerta."], ["", "Comprobante, garantía y reseña", ""],
      ];
      return `<div class="sheet-in"><div class="box"${I(0)}><ol class="chain dos">${r.map((x, i) => `<li${I(i * 0.5 + 1)}><span class="ic ${/^\d+$/.test(x[0]) ? "p" : ""}">${parseInt(x[0], 10) || ICON.tick}</span><span><b>${x[1]}</b>${x[2] ? `<small>${x[2]}</small>` : ""}</span></li>`).join("")}</ol>
        <div class="legend"><span><i class="sw" style="background:var(--mark)"></i> Una persona</span><span><i class="sw" style="background:var(--auto)"></i> Solo</span></div></div></div>`;
    },
  };
