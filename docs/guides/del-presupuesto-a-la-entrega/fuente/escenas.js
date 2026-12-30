  /* =================== Piezas de esta visita =================== */
  const CARVE = "Specialized Carve";
  const taller = (x) => `<rect class="s-peg" x="${x}" y="-64" width="150" height="96" rx="8"/><circle class="tire" cx="${x + 44}" cy="-16" r="26" stroke-width="5"/>` +
    [0, 1, 2].map((i) => `<rect class="s-metal" x="${x + 90 + i * 18}" y="-50" width="7" height="${46 - i * 9}" rx="3.5"/>`).join("");
  const conCelular = (x) => person({ x, c: "client2", arms: [[x - 18, 229, x - 26, 266], [x + 18, 229, x + 36, 212, x + 40, 192]] }) + phoneSmall(x + 29, 156) +
    `<polyline class="zoom" points="${x + 51},158 398,28"/><polyline class="zoom" points="${x + 51},192 398,382"/>`;
  const enCasa = (x) => picture(x - 58, 20, 104, 70) + plant(x - 76);
  const camilaMeson = (arms) => person({ x: 262, c: "client2", arms: arms || [[244, 229, 238, 262], [280, 229, 312, 234, 340, 228]] });

  const mesonIzq = (content, arms) => sign(60, 196, "VIÑABIKE · TALLER") + person({ x: 76, c: "staff", cap: true, apron: true, arms: arms || [[94, 229, 106, 241]] }) + counter(30, 262) + monitor(190, 190, 116, content);

  /* =================== Escenas =================== */
  const SCENES = {
    portada: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["PG-00812"], { size: 14, weight: 700 }) + ["Presupuesto", "Taller", "Pago", "Entrega"].map((t, i) => `<circle class="s-ok" cx="${x + 17}" cy="${y + 36 + i * 15}" r="4.5"/>` + T(x + 28, y + 40 + i * 15, [t], { size: 11.5 })).join("")) +
      bike(38, BY, 1, "f-r") + camilaMeson([[244, 229, 206, 246, 158, 254], [280, 229, 288, 262]]) +
      A("a-pop", 0.6, bubble(166, 26, ["¡Gracias!"], { size: 22, tail: [232, 258, 262, 172] })) +
      floorLabel(262, "Camila") + floorLabel(575, "Mesón"),
      "Camila se lleva su bici del taller; en el computador del mesón, su trabajo tiene listos el presupuesto, el taller, el pago y la entrega."),

    revisada: () => svg(
      taller(28) + onStand(60, 236, 1, "f-r") + tag(152, 186, "PG-00812") +
      person({ x: 296, c: "staff", apron: true, arms: [[278, 229, 256, 214, 236, 210], [314, 229, 322, 262]] }) +
      A("a-rise", 0.4, doc(376, 16, 252, "Presupuesto", [["Regular freno trasero", "$4.000"], ["Limpiar transmisión", "$5.000"]], { total: ["Total", "$9.000"] })) +
      A("a-pop", 1.2, chip(420, 176, "Por enviar", "#F5B800")) +
      clock(424, 262, "11:25") + floorLabel(110, "La bici de Camila") + floorLabel(296, "Mecánico"),
      "La bici de Camila está en el soporte, ya revisada; su presupuesto suma nueve mil pesos y todavía no se le envía."),

    llegaPpto: () => svg(
      enCasa(150) + conCelular(190) + clock(248, 48, "11:26") +
      waPhone(396, 18, 236, 366, [
        { who: "shop", lines: ["Presupuesto PG-00812.pdf"], delay: 0.5 },
        { who: "shop", lines: ["Hola Camila, arriba te", "dejamos el presupuesto", "para tu " + CARVE + ":", "$9.000."], buttons: ["Revisar y aprobar", "Tengo una consulta"], delay: 1.1 }]) +
      floorLabel(190, "Camila"),
      "A Camila le llega por WhatsApp el presupuesto en PDF, con los botones Revisar y aprobar, y Tengo una consulta."),

    aprueba: () => svg(
      enCasa(100) + person({ x: 128, c: "client2", arms: [[110, 229, 102, 266], [146, 229, 164, 212, 168, 192]] }) + phoneSmall(157, 156) +
      `<polyline class="zoom" points="179,158 208,28"/><polyline class="zoom" points="179,192 208,322"/>` +
      waPhone(206, 18, 214, 306, [
        { who: "client", lines: ["Revisar y aprobar"], delay: 0.4 },
        { who: "shop", lines: ["Son 2 cosas, $9.000"], buttons: ["Sí, apruebo", "Todavía no"], delay: 1.0 },
        { who: "client", lines: ["Sí, apruebo"], ring: true, delay: 1.8 }]) +
      gear(486, 150, 27) + `<path class="flow" d="M424 150 L 452 150"/><path class="flow" d="M486 186 L 486 214"/>` + arrow(486, 218, 90) +
      A("a-pop", 2.5, chip(434, 238, "Comenzar", "#326DD0")) +
      floorLabel(128, "Camila") + floorLabel(486, "Solo"),
      "Camila toca Revisar y aprobar, ve el resumen y toca Sí, apruebo; el trabajo pasa solo a Comenzar."),

    dice: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["Aprobación"], { size: 14, weight: 700 }) + btn(x + 12, y + 34, w - 24, 23, "En persona", true, 12.5) + bar(x + 12, y + 70, 74) + bar(x + 12, y + 82, 96)) +
      camilaMeson() + bubble(176, 24, ["Ya, háganlo no más."], { size: 19, tail: [240, 268, 264, 172] }) +
      floorLabel(262, "Camila") + floorLabel(575, "Mesón"),
      "Camila aprueba de palabra en el mesón, y se anota en el computador: En persona."),

    caro: () => svg(
      mesonIzq((x, y, w, h) => T(x + 12, y + 22, ["Mensajería"], { size: 14, weight: 700 }) + bar(x + 12, y + 34, 90) + bar(x + 12, y + 47, 120) + btn(x + 14, y + h - 36, w - 28, 25, "Ajustar presupuesto", true, 13)) +
      waPhone(396, 18, 236, 300, [
        { who: "shop", lines: ["Total $9.000"], buttons: ["Revisar y aprobar"], delay: 0.3 },
        { who: "client", lines: ["¿Y se podrá hacer", "por menos?"], ring: true, delay: 1.1 }]) +
      `<path class="flow" d="M392 190 C 360 190, 338 176, 306 166"/>` + arrow(306, 166, 196) +
      floorLabel(76, "Mesón") + floorLabel(514, "Camila"),
      "Camila pregunta por WhatsApp si se puede hacer por menos, y en el mesón se abre Ajustar presupuesto."),

    trabaja: () => svg(
      taller(28) + onStand(56, 236, 1, "f-r") +
      person({ x: 268, c: "staff", apron: true, arms: [[250, 229, 226, 222, 206, 232], [286, 229, 296, 262]] }) +
      A("a-rise", 0.4, doc(366, 14, 262, "Qué hacer", [["Regular freno trasero", "Frena poco"], ["Limpiar transmisión", "Seca"]])) +
      A("a-pop", 1.1, chip(376, 140, "En curso", "#16A34A", false)) + arrow(500, 156, 0) + A("a-pop", 1.7, chip(516, 140, "Terminado", "#0D7F75")) +
      clock(384, 232, "16:40") + floorLabel(106, "PG-00812") + floorLabel(268, "Mecánico"),
      "El mecánico trabaja en la bici con la lista de qué hacer a la vista, y el trabajo pasa de En curso a Terminado."),

    avisoLista: () => svg(
      enCasa(150) + conCelular(190) + clock(240, 48, "16:50") +
      waPhone(396, 18, 236, 366, [
        { who: "shop", lines: ["Mapa: Viñabike"], delay: 0.5 },
        { who: "shop", lines: ["Terminamos el trabajo en", "tu " + CARVE + ". Puedes", "pasar de lunes a viernes", "de 10:30 a 19:00. Es sin", "costo hasta el 6 de enero."], buttons: ["Ver mi trabajo"], delay: 1.0 },
        { who: "client", lines: ["¡Qué rápido! Voy"], delay: 1.9 }]) +
      floorLabel(190, "Camila"),
      "Diez minutos después de terminarla, a Camila le llega el aviso de que su bici está lista, con el horario y el mapa."),

    viene: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["Camila Rojas"], { size: 14, weight: 700 }) + bar(x + 10, y + 34, 116) + bar(x + 10, y + 47, 84) + btn(x + 12, y + h - 34, w - 24, 25, "Cobrar $9.000", true, 12.5)) +
      onStand(24, 236, 0.9, "f-r") + tag(106, 190, "PG-00812") + camilaMeson() +
      bubble(176, 24, ["Vengo por mi bici."], { size: 19, tail: [240, 268, 264, 172] }) +
      floorLabel(262, "Camila") + floorLabel(575, "Mesón"),
      "Camila llega al mesón a buscar su bici, y en el computador está el botón Cobrar nueve mil pesos."),

    comprobante: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["¿Ya está en el banco?"], { size: 12.5, weight: 700 }) + `<rect class="s-field" x="${x + 10}" y="${y + 32}" width="${w - 20}" height="22" rx="5"/>` + T(x + 18, y + 47, ["N° de operación"], { size: 11, cls: "tm" }) + bar(x + 10, y + 66, 92)) +
      person({ x: 262, c: "client2", arms: [[244, 229, 238, 262], [280, 229, 300, 208, 306, 186]] }) + phoneSmall(296, 150) +
      A("a-pop", 0.5, `<g>` + doc(36, 20, 196, "Transferencia", [["Monto", "$9.000"], ["Estado", "Enviada"]]) + `</g>`) +
      `<polyline class="zoom" points="296,160 236,70"/>` +
      A("a-pop", 1.3, crossBadge(226, 116, 21)) + T(130, 152, ["No prueba que llegó"], { size: 20, cls: "tl", anchor: "middle" }) +
      floorLabel(262, "Camila") + floorLabel(575, "Mesón"),
      "Camila muestra en su celular el comprobante de una transferencia; el comprobante no prueba que la plata llegó."),

    seVa: () => svg(
      enCasa(98) + bike(20, BY, 0.86, "f-r") + conCelular(204) + clock(250, 48, "18:15") +
      waPhone(396, 18, 236, 366, [
        { who: "shop", lines: ["Comprobante PG-00812.pdf"], delay: 0.5 },
        { who: "shop", lines: ["Gracias por dejar tu", CARVE + " aquí.", "Tiene garantía hasta el", "5 de febrero."], delay: 1.0 },
        { who: "shop", lines: ["Una reseña en Google", "nos ayuda mucho."], buttons: ["Dejar una reseña"], delay: 1.9 }]) +
      floorLabel(204, "Camila"),
      "Camila ya está en su casa con la bici; le llegan el comprobante con la garantía y, tres horas después, el pedido de una reseña."),
  };
