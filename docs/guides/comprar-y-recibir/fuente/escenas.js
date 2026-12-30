  /* =================== Piezas de esta visita =================== */
  // Una cosa colgada en su gancho, con cuántas quedan. Sin ninguna, su hueco.
  const gancho = (x, n, nombre, demora) => `<rect class="s-dark" x="${x - 3}" y="104" width="6" height="22" rx="3"/>` +
    (n ? Array.from({ length: n }, (_, i) => `<rect class="${i % 2 ? "s-box" : "s-tape"}" x="${x - 27 + i * 9}" y="${120 + i * 8}" width="46" height="58" rx="5"/>`).join("") : `<rect class="tie" x="${x - 25}" y="122" width="50" height="62" rx="6"/>`) +
    T(x, 218, nombre, { size: 14.5, lh: 18, cls: "tl", anchor: "middle" }) +
    A("a-pop", demora, `<circle class="${n ? "s-warn" : "s-bad"}" cx="${x + 27}" cy="118" r="15"/>` + T(x + 27, 124, [String(n)], { size: 17, weight: 700, cls: n ? "t" : "tw", anchor: "middle" }));
  // La fila de un proveedor en la pantalla del mesón.
  const fila = (x, y, w, arriba, abajo) => `<rect class="s-hl" x="${x + 8}" y="${y + 30}" width="${w - 16}" height="${abajo ? 54 : 30}" rx="7"/>` + T(x + 16, y + 49, [arriba], { size: 12.5 }) + (abajo ? T(x + 16, y + 68, [abajo], { size: 13, weight: 700 }) : "");
  const cajaAbierta = (x, y) => `<path class="s-tape" d="M${x} ${y - 52}l-20 -20h40l20 20zM${x + 78} ${y - 52}l20 -20h-40l-20 20z"/><rect class="s-box" x="${x}" y="${y - 52}" width="78" height="52" rx="3"/><rect class="s-tape" x="${x + 32}" y="${y - 52}" width="14" height="52"/>`;
  const cuantas = (x, y, n, cls, demora) => A("a-pop", demora, `<circle class="${cls}" cx="${x}" cy="${y}" r="16"/>` + T(x, y + 6.5, [n], { size: 18, weight: 700, cls: "tw", anchor: "middle" }));
  const alex = (x, arms) => person({ x, c: "supplier", arms });

  /* =================== Escenas =================== */
  const SCENES = {
    portada: () => svg(
      truck(12, "REPARTO") + person({ x: 236, c: "client2", cap: true, arms: [[218, 229, 236, 244, 262, 246], [254, 229, 270, 240, 286, 242]] }) + box(258, 262, 56) +
      meson((x, y, w, h) => T(x + 10, y + 21, ["Caja de"], { size: 13 }) + T(x + 10, y + 39, ["Distribuidora Norte"], { size: 14, weight: 700 }) + btn(x + 12, y + h - 34, w - 24, 25, "Ingresar", true, 13)) +
      floorLabel(130, "Llega el pedido") + floorLabel(490, "Mesón"),
      "Llega la caja de un proveedor y en el mesón la pantalla ofrece ingresarla."),

    falta: () => svg(
      `<rect class="s-peg" x="22" y="78" width="306" height="176" rx="10"/>` +
      gancho(78, 0, ["Cámara 27.5", "auto"], 0.3) + gancho(176, 2, ["Cámara 29", "francesa"], 0.7) + gancho(274, 0, ["Cassette", "9 v"], 1.1) +
      meson((x, y, w) => T(x + 10, y + 21, ["Hoy"], { size: 15, weight: 700 }) + A("a-pop", 1.7, fila(x, y, w, "Pedir a", "Distribuidora Norte"))) +
      floorLabel(176, "El estante") + floorLabel(490, "Mesón"),
      "En el estante no quedan cámaras 27.5 ni cassettes, y quedan dos cámaras 29; en el mesón, «Hoy» propone pedirle a Distribuidora Norte."),

    pedido: () => svg(
      waPhone(26, 10, 266, 322, [
        { who: "shop", lines: ["Hola Alex, ¿me puede", "reservar esto, por favor?", "• 8 × Cámara 27.5 auto", "• 3 × Cámara 29 francesa", "• 1 × Cassette 9 v", "¿Me confirma el total?"] },
        { who: "client", lines: ["Hola! Te mando la", "cotización"], delay: 1.6 },
      ]) + warehouse(406, 208, 206, ["Distribuidora Norte"]) + alex(352, [[334, 229, 326, 262], [370, 229, 384, 236, 388, 214]]) + phoneSmall(378, 184) +
      floorLabel(160, "Su celular") + floorLabel(352, "Alex"),
      "Alex, el vendedor, recibe el pedido en su celular: ocho cámaras 27.5, tres cámaras 29 y un cassette, y contesta que manda la cotización."),

    paga: () => svg(
      waPhone(26, 10, 266, 322, [
        { who: "shop", lines: ["En la cotización 4123 no", "aparece Cámara 29 (3).", "¿Lo puede agregar?"] },
        { who: "client", lines: ["Sí! Se me pasó.", "Con esa son $47.600"], delay: 0.9 },
        { who: "shop", lines: ["Perfecto, gracias!"], delay: 1.7 },
      ]) + A("a-rise", 2.3, doc(338, 26, 276, "Transferir a Distribuidora Norte", [["Pidió", "$47.600"], ["Por", "3 cosas"]])) +
      person({ x: 476, c: "owner", arms: [[458, 229, 442, 236, 436, 212], [494, 229, 502, 262]] }) + phoneSmall(424, 180) + A("a-pop", 3, checkBadge(606, 122, 17)) +
      floorLabel(160, "Alex") + floorLabel(476, "Quien paga"),
      "Alex se había saltado la cámara 29 y con ella el total es de cuarenta y siete mil seiscientos pesos; a quien paga le sale la transferencia con ese monto."),

    cuenta: () => svg(
      person({ x: 366, c: "staff", apron: true, arms: [[348, 229, 322, 222, 304, 236]] }) + counter(20, 316) + cajaAbierta(46, TOP) +
      [0, 1, 2, 3, 4, 5, 6, 7].map((i) => `<rect class="${i % 2 ? "s-box" : "s-tape"}" x="${152 + (i % 4) * 15}" y="${TOP - 21 - Math.floor(i / 4) * 21}" width="13" height="20" rx="2.5"/>`).join("") +
      [0, 1].map((i) => `<rect class="s-sup" x="${234 + i * 15}" y="${TOP - 21}" width="13" height="20" rx="2.5"/>`).join("") + cog(296, TOP - 17, 14) +
      cuantas(181, 184, "8", "s-ok", 0.4) + cuantas(248, 184, "2", "s-bad", 0.9) + cuantas(296, 184, "1", "s-ok", 1.4) +
      doc(404, 34, 214, "Factura 7741", [["Cámara 27.5", "8"], ["Cámara 29", "3"], ["Cassette 9 v", "1"]], { total: ["Total", "$47.600"] }) +
      A("a-pop", 2, `<rect class="ring bad" x="408" y="88" width="206" height="24" rx="8"/>`) +
      floorLabel(178, "Lo que venía") + floorLabel(511, "Lo que dice el papel"),
      "La caja está abierta en el mesón: salieron ocho cámaras 27.5, dos cámaras 29 y un cassette. La factura dice tres cámaras 29."),
  };
