  /* =================== Piezas de esta visita =================== */
  const verde = (x, y, n) => `<circle class="s-ok" cx="${x}" cy="${y}" r="9"/>` + T(x, y + 4, [n], { size: 11.5, weight: 700, cls: "tw", anchor: "middle" });
  // Quien escribe desde su casa, con el celular en la mano.
  const escribe = (x, demora, dicho, by) => person({ x, c: "client", arms: [[x - 18, 229, x - 22, 262], [x + 18, 229, x + 30, 236, x + 34, 218]] }) + phoneSmall(x + 25, 186) +
    A("a-pop", demora, bubble(x - 34, by, [dicho], { size: 16, tail: [x - 6, x + 14, x + 6, 170] }));
  const lista = (x, y, w) => T(x + 10, y + 20, ["Mensajería"], { size: 13.5, weight: 700 }) + ["Ignacia", "Tomás", "Florencia"].map((n, i) => T(x + 10, y + 42 + i * 21, [n], { size: 12.5, weight: 700 }) + verde(x + w - 16, y + 38 + i * 21, i ? "1" : "2")).join("");
  // El freno, de cerca: el disco, el cáliper y su pastilla.
  const freno = (x, y, w, h) => `<rect class="s-sky" x="${x}" y="${y}" width="${w}" height="${h}" rx="8"/><circle class="s-metal" cx="${x + w * 0.4}" cy="${y + h * 0.58}" r="${h * 0.34}"/><circle class="s-sky" cx="${x + w * 0.4}" cy="${y + h * 0.58}" r="${h * 0.2}"/><circle class="s-dark" cx="${x + w * 0.4}" cy="${y + h * 0.58}" r="${h * 0.08}"/>` +
    `<rect class="s-dark" x="${x + w * 0.52}" y="${y + h * 0.16}" width="${w * 0.24}" height="${h * 0.42}" rx="6"/><rect class="s-tape" x="${x + w * 0.57}" y="${y + h * 0.26}" width="${w * 0.07}" height="${h * 0.22}" rx="2"/>`;
  const luna = (x, y, r) => `<circle class="s-warn" cx="${x}" cy="${y}" r="${r}"/><circle class="s-bg" cx="${x + r * 0.46}" cy="${y - r * 0.26}" r="${r * 0.86}"/>`;

  /* =================== Escenas =================== */
  const SCENES = {
    portada: () => svg(
      waPhone(30, 22, 220, 306, [
        { who: "client", lines: ["Hola! Cuánto sale", "cambiar una cámara?"] },
        { who: "shop", lines: ["$6.000 la cámara 29 y", "$5.000 el cambio.", "La traes hoy?"], delay: 1.1 },
      ]) + meson(lista) + floorLabel(140, "Ignacia") + floorLabel(490, "Mesón"),
      "En su celular, Ignacia pregunta cuánto sale cambiar una cámara y le contestan; en el mesón, la bandeja muestra tres chats sin leer."),

    espera: () => svg(
      escribe(52, 0.2, "Cuánto sale?", 100) + escribe(150, 0.7, "Está lista?", 52) + escribe(246, 1.2, "Me sirve?", 100) +
      `<line class="tie" x1="330" y1="40" x2="330" y2="${F}"/>` + meson(lista) +
      floorLabel(150, "En su casa") + floorLabel(490, "Mesón"),
      "Tres personas escriben desde su casa. En el mesón no hay nadie esperando, y en la bandeja hay tres chats sin leer."),

    precio: () => svg(
      A("a-rise", 0.2, doc(38, 40, 236, "Cámara 29", [["Precio", "$6.000"], ["Quedan", "4"]])) + A("a-rise", 0.7, doc(74, 160, 236, "Cambio de cámara", [["Precio", "$5.000"]])) +
      meson((x, y, w) => T(x + 10, y + 21, ["Venta Rápida"], { size: 14, weight: 700 }) + `<rect class="s-field" x="${x + 10}" y="${y + 32}" width="${w - 20}" height="20" rx="5"/>` + T(x + 18, y + 46, ["camara 29"], { size: 11.5, weight: 700 }) + bar(x + 10, y + 64, 112) + bar(x + 10, y + 78, 92)) +
      floorLabel(180, "Lo que dice el ERP") + floorLabel(490, "Mesón"),
      "En el mesón se busca la cámara 29: sale seis mil pesos y quedan cuatro. El cambio sale cinco mil."),

    queBici: () => svg(
      waPhone(40, 14, 230, 318, [
        { who: "client", lines: ["Tienen pastillas", "de freno?"] },
        { who: "shop", lines: ["Sí! Qué bici es? Me", "mandas una foto", "del freno?"], delay: 1 },
      ]) + A("a-pop", 2, `<rect class="s-waout" x="118" y="222" width="134" height="96" rx="12"/>` + freno(124, 228, 122, 84)) +
      A("a-rise", 2.6, doc(330, 60, 262, "Para saber si calza", [["Marca y modelo"], ["Foto de la pieza"], ["Dónde va puesta"]])) +
      person({ x: 470, c: "staff", apron: true, arms: [[452, 229, 430, 214, 426, 194], [488, 229, 496, 262]] }) +
      floorLabel(155, "Florencia") + floorLabel(470, "Quien atiende"),
      "Florencia pregunta por pastillas de freno; le piden qué bici es y una foto, y manda la foto de su freno."),

    hora: () => svg(
      onStand(276, 236, 1) + mechanic(420, [[402, 229, 380, 216, 360, 206], [438, 229, 446, 262]]) +
      A("a-pop", 0.3, bubble(24, 24, ["A las 5 está."], { size: 20 }) + crossBadge(196, 30, 16)) +
      A("a-pop", 1.1, bubble(300, 24, ["Mañana. Te avisamos", "apenas esté."], { size: 20 }) + checkBadge(556, 32, 16)) +
      floorLabel(330, "La bici de Tomás"),
      "La bici de Tomás está en el soporte. Decir a las cinco está, mal; decir mañana, te avisamos apenas esté, bien."),

    transferencia: () => svg(
      waPhone(40, 14, 230, 318, [
        { who: "client", lines: ["Listo! Ahí transferí"] },
        { who: "client", lines: ["Comprobante", "$38.000"], delay: 0.8 },
        { who: "shop", lines: ["Gracias! Lo revisamos", "y te confirmamos."], delay: 1.6 },
      ]) + A("a-rise", 2.2, doc(330, 46, 262, "La cuenta del banco", [["Abonos de hoy", "Ninguno"]])) + A("a-pop", 2.9, chip(372, 136, "Todavía no llega", "#F5B800")) +
      person({ x: 470, c: "staff", apron: true, arms: [[452, 229, 436, 210, 430, 188], [488, 229, 496, 262]] }) +
      floorLabel(155, "Emilia") + floorLabel(470, "Quien atiende"),
      "Emilia manda el comprobante de su transferencia; en la cuenta del banco todavía no hay ningún abono."),

    noche: () => svg(
      luna(70, 74, 30) + clock(128, 74, "22:40") +
      A("a-pop", 0.3, bubble(54, 128, ["Abren mañana?"], { size: 19 })) +
      A("a-pop", 1.1, `<rect class="s-shadow" x="93" y="188" width="236" height="66" rx="14"/><rect class="s-waout" x="90" y="184" width="236" height="66" rx="14"/>` + T(104, 206, ["Claude"], { size: 14, weight: 700, cls: "tgreen" }) + T(104, 232, ["Sí, desde las 10:30."], { size: 19 })) +
      sign(392, 196, "CERRADO") + counter(360, 260) + monitor(455, 176, 108, (x, y, w) => T(x + 10, y + 21, ["Mensajería"], { size: 13.5, weight: 700 }) + bar(x + 10, y + 36, 74) + bar(x + 64, y + 52, 88) + bar(x + 10, y + 68, 96)) +
      floorLabel(190, "De noche") + floorLabel(490, "Mesón"),
      "De noche, con el taller cerrado, alguien pregunta si abren mañana y Claude contesta con el horario."),
  };
