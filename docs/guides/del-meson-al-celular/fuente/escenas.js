  /* =================== Piezas de esta visita =================== */
  // La cámara del ERP en el celular acostado, en grande.
  function cam(x, y, w, h, photo, o) {
    o = o || {};
    const px = x + 26, pw = w * 0.64, sx = px + pw, cw = x + w - 12 - sx, cx = sx + cw / 2 + 1;
    let s = `<rect class="s-shadow" x="${x + 5}" y="${y + 6}" width="${w}" height="${h}" rx="24"/><rect class="s-dev" x="${x}" y="${y}" width="${w}" height="${h}" rx="24"/><rect class="s-cam" x="${x + 9}" y="${y + 9}" width="${w - 18}" height="${h - 18}" rx="16"/>` +
      `<clipPath id="lente"><rect x="${px}" y="${y + 9}" width="${pw}" height="${h - 18}"/></clipPath><g clip-path="url(#lente)">${photo(px, y + 9, pw, h - 18)}</g>`;
    [0, 1, 2].forEach((i) => { s += `<rect class="${i === (o.on || 0) ? "s-sys" : "s-cam2"}" x="${sx + 11}" y="${y + 22 + i * 27}" width="${cw - 20}" height="21" rx="6"/>` + (i < (o.on || 0) ? checkBadge(cx, y + 32.5 + i * 27, 7) : `<rect fill="#fff" opacity=".85" x="${cx - 14}" y="${y + 30.5 + i * 27}" width="28" height="4" rx="2"/>`); });
    return s + `<circle fill="#fff" cx="${cx}" cy="${y + h - 45}" r="23"/><circle class="s-cam" cx="${cx}" cy="${y + h - 45}" r="20"/><circle fill="#fff" cx="${cx}" cy="${y + h - 45}" r="17"/>`;
  }
  // El letrero oscuro que da una sola instrucción.
  function say(cx, y, text, ok) {
    const w = text.length * 8.2 + (ok ? 48 : 30);
    return `<rect class="s-cam" x="${cx - w / 2}" y="${y}" width="${w}" height="28" rx="14"/>` + (ok ? `<polyline fill="none" stroke="#22C57E" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" points="${cx - w / 2 + 14},${y + 14} ${cx - w / 2 + 19},${y + 19} ${cx - w / 2 + 28},${y + 9}"/>` : "") +
      T(cx + (ok ? 11 : 0), y + 19, [text], { size: 15, weight: 700, cls: "tw", anchor: "middle" });
  }
  const outdoors = (x, y, w, h) => `<rect class="s-day" x="${x}" y="${y}" width="${w}" height="${h}"/><rect class="s-ground" x="${x}" y="${y + h * 0.8}" width="${w}" height="${h * 0.2}"/>`;
  // El aviso del ERP en el celular: no es un WhatsApp.
  function erpNote(x, y, title, action, delay) {
    const w = 214;
    return A("a-pop", delay, `<rect class="s-shadow" x="${x + 3}" y="${y + 4}" width="${w}" height="56" rx="12"/><rect class="s-note" x="${x}" y="${y}" width="${w}" height="56" rx="12"/><circle class="s-sys" cx="${x + 24}" cy="${y + 28}" r="13"/>` +
      `<path fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" d="M${x + 18} ${y + 32}l4 -7h7l-4.5 7zM${x + 22} ${y + 25}l-1 -2.4M${x + 30.5} ${y + 32}l-2.6 -9h2.4"/><circle fill="none" stroke="#fff" stroke-width="1.7" cx="${x + 18}" cy="${y + 32}" r="3.8"/><circle fill="none" stroke="#fff" stroke-width="1.7" cx="${x + 30.5}" cy="${y + 32}" r="3.8"/>` + T(x + 46, y + 23, [title], { size: 14, weight: 700 }) + T(x + 46, y + 43, [action], { size: 13.5, weight: 700, cls: "tblue" }));
  }
  const ringing = (x, y) => `<g class="a-pulse">` + [[-1, x - 7], [1, x + 29]].map(([d, bx]) => [0, 1].map((i) => `<path class="ringing" d="M${bx + d * i * 9} ${y + 8 - i * 5}q${d * (7 + i * 2)} ${11 + i * 5} 0 ${22 + i * 10}"/>`).join("")).join("") + `</g>`;
  const fields = (x, y, w, names, filled) => names.map((n, i) => T(x, y + i * 14, [n], { size: 10.5, cls: "tm" }) + `<rect class="s-field" x="${x + 62}" y="${y - 9 + i * 14}" width="${w - 62}" height="11" rx="3"/>` + (filled ? A("a-pop", 1.1 + i * 0.35, T(x + 66, y - 0.4 + i * 14, [filled[i]], { size: 9.5, weight: 700 })) : "")).join("");
  const mesonIzq = (content, arms) => sign(60, 196, "VIÑABIKE · TALLER") + person({ x: 76, c: "staff", cap: true, apron: true, arms: arms || [[94, 229, 106, 241]] }) + counter(30, 262) + monitor(190, 190, 116, content);
  const lone = (x, y, r) => `<circle class="tire" cx="${x}" cy="${y}" r="${r}" stroke-width="${r * 0.19}"/><circle fill="none" class="s-darkS" stroke-width="1.6" cx="${x}" cy="${y}" r="${r * 0.82}"/><circle class="s-metal" cx="${x}" cy="${y}" r="${r * 0.13}"/>`;

  /* =================== Dibujos: escenas =================== */
  const SCENES = {
    llega: () => svg(
      meson((x, y) => T(x + 10, y + 21, ["Recibir"], { size: 15, weight: 700 }) + ["Cliente", "Deja", "Pide", "Presupuesto"].map((t, i) => T(x + 10, y + 39 + i * 15, [t], { size: 11, cls: "tm" }) + bar(x + 78, y + 32 + i * 15, [70, 44, 76, 32][i], 7)).join(""), [[557, 229, 546, 241]]) +
      bike(52, BY, 1, "f-r") +
      person({ x: 262, c: "client2", arms: [[244, 229, 238, 262], [280, 229, 312, 234, 340, 228]] }) +
      bubble(206, 24, ["Frena poco y suena", "al pedalear."], { size: 18, tail: [256, 286, 264, 172] }) +
      clock(40, 48, "Mar 22, 11:05") +
      floorLabel(262, "Camila") + floorLabel(575, "Mesón"),
      "Camila llega al mesón del taller con su bici roja y dice que frena poco y suena al pedalear."),

    antes: () => svg(
      meson((x, y, w) => T(x + 10, y + 19, ["Nueva bicicleta"], { size: 13, weight: 700 }) + fields(x + 10, y + 38, w - 20, ["Marca", "Modelo", "Año", "Aro"]), [[557, 229, 538, 214, 556, 198]]) +
      bike(40, BY, 1, "f-r") +
      person({ x: 262, c: "client2", arms: [[244, 229, 240, 262], [280, 229, 284, 262]] }) +
      bubble(388, 24, ["¿Qué aro es? ¿De qué año?"], { size: 16, tail: [552, 578, 576, 172] }) +
      A("a-pop", 0.5, T(24, 92, ["8 de 593"], { size: 74, cls: "tbig" })) + T(28, 122, ["bicis tienen el año anotado"], { size: 22, cls: "tl" }) +
      floorLabel(262, "Camila espera") + floorLabel(575, "Mesón"),
      "Antes, en el mesón se escribía cada dato de la bici mientras el cliente esperaba; de 593 bicis, sólo 8 tienen el año anotado."),

    salta: () => svg(
      mesonIzq((x, y, w, h) => T(x + 12, y + 22, ["Nueva bicicleta"], { size: 14, weight: 700 }) + bar(x + 12, y + 34, 120) + bar(x + 12, y + 47, 84) + btn(x + 14, y + h - 36, w - 28, 25, "Seguir en el celular", true, 13)) +
      `<path class="flow" d="M302 166 C 344 104, 412 96, 458 136"/>` + arrow(458, 136, 46) +
      person({ x: 526, c: "staff", apron: true, arms: [[508, 229, 490, 214, 486, 194], [544, 229, 550, 262]] }) + ringing(475, 158) + phoneSmall(475, 158) +
      erpNote(402, 24, "Foto de la bici · Camila", "Seguir en el celular", 1.0) +
      clock(40, 48, "11:07") +
      floorLabel(76, "Mesón") + floorLabel(526, "Mecánico"),
      "En el mesón se aprieta Seguir en el celular, y al mecánico le suena el celular con la foto de la bici de Camila por sacar."),

    apunta: () => svg(
      person({ x: 58, c: "staff", apron: true, arms: [[40, 229, 34, 262], [76, 229, 94, 212, 98, 192]] }) + phoneSmall(87, 156) +
      bike(150, BY, 1.05, "f-r") +
      `<polyline class="zoom" points="109,158 312,26"/><polyline class="zoom" points="109,192 312,206"/>` +
      cam(300, 14, 332, 202, (x, y, w, h) => outdoors(x, y, w, h) + bike(x + 50, y + 122, 1.07, "f-r") +
        A("a-pop", 0.7, `<circle class="see" cx="${x + 50}" cy="${y + 122}" r="42"/>`) + A("a-pop", 1.1, `<circle class="see" cx="${x + 161}" cy="${y + 122}" r="42"/>`) + A("a-pop", 1.7, say(x + w / 2, y + 12, "Quieto", true))) +
      A("a-pop", 2.5, chip(330, 232, "La foto sale sola", "#2E9E5B", false)) +
      floorLabel(58, "Mecánico") + floorLabel(206, "La bici, de lado"),
      "El mecánico apunta el celular a la bici de lado; la cámara encuentra las dos ruedas, dice Quieto y saca la foto sola."),

    cerca: () => svg(
      person({ x: 58, c: "staff", apron: true, arms: [[40, 229, 34, 262], [76, 229, 92, 250, 112, 262]] }) + phoneSmall(108, 244) +
      bike(176, BY, 1.05, "f-r") +
      `<polyline class="zoom" points="130,246 312,26"/><polyline class="zoom" points="130,280 312,206"/>` +
      cam(300, 14, 332, 202, (x, y, w, h) => outdoors(x, y, w, h) +
        `<path class="frame f-r" stroke-width="15" d="M${x + 84} ${y + 84}L${x + w + 12} ${y + 104}"/><path class="frame s-darkS" stroke-width="11" d="M${x + 84} ${y + 84}L${x + 150} ${y - 10}"/>` + cog(x + 84, y + 84, 46) +
        `<path class="frame s-darkS" stroke-width="13" d="M${x + 88} ${y + 96}L${x + 118} ${y + 122}L${x + 102} ${y + 160}"/><circle class="s-metal" cx="${x + 118}" cy="${y + 122}" r="8"/><circle class="s-metal" cx="${x + 102}" cy="${y + 160}" r="8"/>`, { on: 1 }) +
      A("a-pop", 0.8, chip(330, 230, "Cambio: SRAM X7 · 2x10", "#2E9E5B", false)) + A("a-pop", 1.4, chip(330, 272, "Manilla: disco hidráulico", "#2E9E5B", false)) +
      floorLabel(58, "Mecánico"),
      "El mecánico acerca el celular al cambio trasero; de esa foto y de la de la manilla derecha salen la marca, las velocidades y el freno."),

    vuelve: () => svg(
      meson((x, y, w, h) => `<rect class="s-tile" x="${x + 8}" y="${y + 9}" width="${w - 16}" height="35" rx="5"/>` + bike(x + 58, y + 33, 0.42, "f-r") + fields(x + 10, y + 57, w - 20, ["Marca", "Tipo", "Aro"], ["Specialized", "MTB hardtail", "29"]), [[557, 229, 551, 262]]) +
      person({ x: 58, c: "staff", apron: true, arms: [[40, 229, 34, 262], [76, 229, 94, 212, 98, 192]] }) + phoneSmall(87, 156) +
      gear(238, 196, 25) + `<path class="flow" d="M116 176 C 150 160, 178 172, 204 188"/><path class="flow" d="M268 188 C 300 172, 330 166, 358 168"/>` + arrow(358, 168, 4) +
      A("a-rise", 0.7, doc(112, 8, 240, "Lo que leyó", [["Marca y modelo", "Carve Comp 29"], ["Color", "Rojo y negro"], ["Frenos", "Disco hidráulico"], ["Cambio", "SRAM X7"]])) +
      A("a-pop", 2.2, bubble(440, 26, ["No escribí nada."], { size: 17, tail: [556, 580, 576, 172] })) +
      floorLabel(58, "Mecánico") + floorLabel(238, "Solo") + floorLabel(575, "Mesón"),
      "Las fotos se leen solas y los datos aparecen en el computador del mesón, donde nadie escribió nada."),

    imagen: () => {
      const frame = (x, inner) => `<rect class="s-shadow" x="${x + 4}" y="66" width="240" height="172" rx="12"/><rect class="s-paper" x="${x}" y="60" width="240" height="172" rx="12"/><clipPath id="m${x}"><rect x="${x + 9}" y="69" width="222" height="154" rx="6"/></clipPath><g clip-path="url(#m${x})">${inner}</g>`;
      return svg(
        frame(24, `<rect fill="#C4CFD9" x="24" y="60" width="260" height="190"/><rect class="s-ground" x="24" y="196" width="260" height="50"/>` + box(38, 196, 44) + box(56, 152, 30) + `<g opacity=".5">` + bike(150, 160, 0.9, "f-g") + `</g>` + box(228, 196, 30) + bike(82, 178, 1.06, "f-r")) +
        gear(320, 146, 26) + `<path class="flow" d="M272 146 L 290 146"/><path class="flow" d="M352 146 L 368 146"/>` +
        A("a-pop", 0.9, frame(376, `<rect fill="#fff" x="376" y="60" width="260" height="190"/><ellipse fill="#0A1218" opacity=".1" cx="490" cy="206" rx="92" ry="6"/>` + bike(434, 168, 1.12, "f-r"))) +
        T(144, 270, ["La foto"], { size: 23, cls: "tl", anchor: "middle" }) + T(496, 270, ["Su imagen"], { size: 23, cls: "tl", anchor: "middle" }) +
        floorLabel(144, "No se guarda en la ficha") + floorLabel(496, "Es la que queda"),
        "La foto, con el desorden del taller detrás, se convierte en una imagen limpia de la bici sobre fondo blanco.");
    },

    firma: () => {
      const px = 404, py = 14, pw = 220, ph = 372, sx = px + 9, sy = py + 9, sw = pw - 18, sh = ph - 18;
      const term = (i, a, b) => T(sx + 14, sy + 62 + i * 22, [a], { size: 12.5, cls: "tm" }) + T(sx + sw - 14, sy + 62 + i * 22, [b], { size: 12.5, weight: 700, anchor: "end" });
      return svg(
        bike(40, BY, 0.94, "f-r") +
        person({ x: 206, c: "staff", apron: true, arms: [[188, 229, 182, 262], [224, 229, 242, 238, 260, 230]] }) +
        person({ x: 328, c: "client2", arms: [[310, 229, 300, 246, 284, 236], [346, 232, 330, 250, 294, 218]] }) + phoneSmall(266, 196) +
        `<polyline class="zoom" points="288,198 ${px + 4},${py + 14}"/><polyline class="zoom" points="288,232 ${px + 4},${py + ph - 14}"/>` +
        `<rect class="s-shadow" x="${px + 5}" y="${py + 6}" width="${pw}" height="${ph}" rx="30"/><rect class="s-dev" x="${px}" y="${py}" width="${pw}" height="${ph}" rx="30"/><rect class="s-scr" x="${sx}" y="${sy}" width="${sw}" height="${sh}" rx="23"/>` +
        T(sx + sw / 2, sy + 30, ["Condiciones y firma"], { size: 16, weight: 700, anchor: "middle" }) +
        term(0, "Retiro sin costo", "15 días") + term(1, "Bodegaje", "$1.000 por día") + term(2, "Tope", "$30.000") +
        `<rect class="s-field" x="${sx + 12}" y="${sy + 126}" width="${sw - 24}" height="140" rx="10"/><rect class="s-ui" x="${sx + 26}" y="${sy + 232}" width="${sw - 52}" height="2" rx="1"/>` +
        T(sx + sw / 2, sy + 254, ["Camila Rojas"], { size: 13, cls: "tm", anchor: "middle" }) +
        `<path class="ink a-ink" pathLength="1" transform="translate(${sx + 8} ${sy + 48}) scale(.74)" d="M62 172c-8 -14 -30 -6 -32 16c-2 22 22 26 32 10c6 -10 16 -16 18 -8c-8 -4 -18 12 -8 18c10 2 12 -16 12 -20c-2 14 8 22 14 -2c-2 10 -2 16 -2 18c4 -20 14 -26 14 2c4 -18 14 -24 14 0c4 6 10 -4 12 -16c-2 12 0 20 8 12c12 -20 16 -56 8 -54c-10 4 -8 52 6 50c12 -4 16 -14 24 -14c-10 -2 -16 16 -6 20c10 0 12 -14 12 -18c0 14 6 22 16 8"/>` +
        A("a-pop", 2.3, btn(sx + 16, sy + sh - 54, sw - 32, 36, "Firmar y recibir", true, 15, "s-sys")) +
        clock(40, 48, "11:16") +
        floorLabel(206, "Mecánico") + floorLabel(328, "Camila"),
        "El mecánico le pasa el celular a Camila, que lee los plazos y firma con el dedo en la pantalla.");
    },

    revisa: () => svg(
      onStand(104, 222, 1.08, "f-r") +
      person({ x: 296, c: "staff", apron: true, arms: [[278, 229, 258, 214, 236, 208], [314, 229, 330, 212, 334, 192]] }) + phoneSmall(323, 156) +
      A("a-pop", 0.4, chip(24, 4, "Transmisión: seca", "#E39B1B", false)) + A("a-pop", 0.8, chip(24, 41, "Freno trasero: frena poco", "#E39B1B", false)) + A("a-pop", 1.2, chip(24, 78, "Ruedas: centradas", "#2E9E5B", false)) + A("a-pop", 1.6, chip(24, 115, "Neumáticos: buenos", "#2E9E5B", false)) +
      `<path class="flow" d="M292 60 C 322 46, 360 46, 392 58"/>` + arrow(392, 58, 20) +
      A("a-rise", 2.0, doc(402, 22, 224, "Presupuesto", [["Regulación de freno", "$4.000"], ["Limpieza transmisión", "$5.000"]], { total: ["Total", "$9.000"] })) +
      floorLabel(296, "Mecánico"),
      "Con la bici en el soporte, el mecánico toca en el celular cómo viene cada sistema, y los servicios quedan en el presupuesto."),

    aviso: () => svg(
      onStand(44, 236, 0.92, "f-r") + tag(130, 188, "PG-00812") + `<path class="tie" d="M236 16 V ${F}"/>` +
      person({ x: 296, c: "client2", arms: [[278, 229, 270, 266], [314, 229, 332, 212, 336, 192]] }) + phoneSmall(325, 156) +
      `<polyline class="zoom" points="347,158 398,28"/><polyline class="zoom" points="347,192 398,382"/>` +
      waPhone(396, 18, 236, 366, [{ who: "shop", lines: ["Recepción PG-00812.pdf"], delay: 0.6 }, { who: "shop", lines: ["Hola Camila, ya tenemos", "tu Specialized Carve", "Comp 29 en el taller.", "Arriba va tu copia del", "comprobante que", "firmaste…"], delay: 1.1 }]) +
      clock(274, 48, "11:20") +
      floorLabel(100, "En el taller") + floorLabel(300, "Camila"),
      "La bici queda en el soporte con la etiqueta PG-00812, y a Camila le llega por WhatsApp su recepción firmada, en PDF."),

    tresMeses: () => svg(
      meson((x, y, w) => T(x + 10, y + 21, ["Camila Rojas"], { size: 14, weight: 700 }) + btn(x + 12, y + 38, w - 24, 25, "Specialized Carve", true, 12.5) + T(x + 14, y + 86, ["+ Otra bicicleta"], { size: 11.5, cls: "tm" })) +
      bike(40, BY, 1, "f-r") +
      person({ x: 250, c: "client2", arms: [[232, 229, 226, 262], [268, 229, 300, 234, 330, 230]] }) +
      A("a-rise", 0.5, doc(24, 22, 306, "La bici recuerda", [["Regulación de freno trasero", "22-dic"], ["Limpieza de transmisión", "22-dic"]])) +
      A("a-pop", 1.3, bubble(404, 26, ["¿Cómo siguió el freno?"], { size: 17, tail: [556, 580, 576, 172] })) +
      floorLabel(250, "Camila, tres meses después") + floorLabel(575, "Mesón"),
      "Tres meses después Camila vuelve; su bici aparece con su nombre y con lo que se le hizo."),

    rueda: () => svg(
      meson((x, y, w) => T(x + 10, y + 21, ["Deja: Componente"], { size: 13.5, weight: 700 }) + btn(x + 12, y + 36, w - 24, 25, "Rueda trasera", true, 12.5) + T(x + 14, y + 84, ["Rueda delantera · Otro"], { size: 11.5, cls: "tm" })) +
      person({ x: 226, c: "client", arms: [[208, 229, 202, 262], [244, 229, 270, 240, 296, 236]] }) + lone(306, 236, 40) +
      A("a-pop", 0.6, T(24, 92, ["14"], { size: 74, cls: "tbig" })) + T(28, 122, ["ruedas traseras en un año"], { size: 22, cls: "tl" }) +
      floorLabel(226, "Deja sólo la rueda") + floorLabel(575, "Mesón"),
      "Un cliente deja sólo la rueda trasera; en el mesón se elige Componente y la pieza."),

    precio: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["Deja: Sólo cotiza"], { size: 13.5, weight: 700 }) + bar(x + 10, y + 34, 116) + bar(x + 10, y + 47, 84) + btn(x + 12, y + h - 34, w - 24, 25, "Guardar cotización", true, 12.5)) +
      person({ x: 262, c: "client", arms: [[244, 229, 238, 262], [280, 229, 312, 234, 340, 228]] }) +
      bubble(150, 26, ["¿Cuánto me sale cambiar", "los frenos?"], { size: 18, tail: [250, 280, 264, 172] }) +
      floorLabel(262, "No deja nada") + floorLabel(575, "Mesón"),
      "Un cliente pregunta cuánto sale cambiar los frenos sin dejar la bici; en el mesón se guarda una cotización."),

    garantia: () => svg(
      meson((x, y, w, h) => T(x + 10, y + 21, ["Deja: Garantía"], { size: 13.5, weight: 700 }) + T(x + 10, y + 42, ["Trabajo original"], { size: 11.5, cls: "tm" }) + btn(x + 12, y + 52, w - 24, 25, "PG-00812 · 22-dic", true, 12.5)) +
      bike(40, BY, 1, "f-r") +
      person({ x: 250, c: "client2", arms: [[232, 229, 226, 262], [268, 229, 300, 234, 330, 230]] }) +
      bubble(120, 26, ["Volvió a frenar poco."], { size: 18, tail: [228, 256, 250, 172] }) +
      floorLabel(250, "Camila") + floorLabel(575, "Mesón"),
      "Camila vuelve por lo mismo; en el mesón se elige Garantía y el trabajo original."),
  };
