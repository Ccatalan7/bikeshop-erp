  const F = 340, TOP = 252, BY = F - 36; // piso, cubierta del mesón, eje de una bici en el piso
  function T(x, y, lines, o) {
    o = o || {};
    const size = o.size || 15, lh = o.lh || Math.round(size * 1.28);
    let s = `<text class="${o.cls || "t"}" x="${x}" y="${y}" font-size="${size}"${o.weight ? ` font-weight="${o.weight}"` : ""}${o.anchor ? ` text-anchor="${o.anchor}"` : ""}>`;
    lines.forEach((l, i) => { s += `<tspan x="${x}" dy="${i ? lh : 0}">${esc(l)}</tspan>`; });
    return s + "</text>";
  }
  function svg(inner, label) {
    return `<svg class="sc" viewBox="0 0 640 400" preserveAspectRatio="xMidYMax meet" role="img" aria-label="${esc(label)}">` +
      `<rect class="s-bg" x="-2000" y="-2000" width="4640" height="2340"/>` +
      `<rect class="s-floor" x="-2000" y="${F}" width="4640" height="2000"/>` +
      `<rect class="s-floor-line" x="-2000" y="${F}" width="4640" height="3"/>` + inner + `</svg>`;
  }
  const A = (cls, delay, inner, extra) => `<g class="${cls}" style="animation-delay:${delay}s;${extra || ""}">${inner}</g>`;
  function person(o) {
    const x = o.x, c = o.c;
    let s = `<rect class="${c}" x="${x - 18}" y="${F - 66}" width="15" height="66" rx="7.5"/><rect class="${c}" x="${x + 3}" y="${F - 66}" width="15" height="66" rx="7.5"/>`;
    s += `<rect class="${c}" x="${x - 23}" y="${F - 124}" width="46" height="76" rx="23"/>`;
    if (o.apron) s += `<path class="s-apron" d="M${x - 13} ${F - 110}h26v48a6 6 0 0 1-6 6h-14a6 6 0 0 1-6-6z"/>`;
    s += `<circle class="${c}" cx="${x}" cy="${F - 146}" r="17"/>`;
    if (o.cap) {
      const bx = o.capLeft ? x - 28 : x - 2;
      s += `<path class="${o.capCls || "s-mark"}" d="M${x - 17} ${F - 149}a17 17 0 0 1 34 0z"/><rect class="${o.capCls || "s-mark"}" x="${bx}" y="${F - 152}" width="30" height="6" rx="3"/>`;
    }
    (o.arms || []).forEach((a) => { s += `<polyline class="${c}-s arm" points="${a.join(" ")}"/>`; });
    return s;
  }
  function counter(x, w) {
    return `<rect class="s-cfront" x="${x + 6}" y="${TOP + 12}" width="${w - 12}" height="${F - TOP - 12}"/>` +
      `<rect class="s-mark" x="${x + 6}" y="${TOP + 28}" width="${w - 12}" height="7"/>` +
      `<rect class="s-ctop" x="${x}" y="${TOP}" width="${w}" height="14" rx="4"/>`;
  }
  function monitor(x, w, h, content) {
    const sx = x - w / 2, sy = TOP - 26 - h;
    return `<rect class="s-dev" x="${x - 7}" y="${TOP - 28}" width="14" height="28"/><rect class="s-dev" x="${x - 34}" y="${TOP - 6}" width="68" height="7" rx="3"/>` +
      `<rect class="s-dev" x="${sx}" y="${sy}" width="${w}" height="${h}" rx="9"/><rect class="s-scr" x="${sx + 7}" y="${sy + 7}" width="${w - 14}" height="${h - 14}" rx="4"/>` +
      content(sx + 7, sy + 7, w - 14, h - 14);
  }
  const bar = (x, y, w, h) => `<rect class="s-ui" x="${x}" y="${y}" width="${w}" height="${h || 7}" rx="${(h || 7) / 2}"/>`;
  function btn(x, y, w, h, label, hl, size, cls) {
    size = size || 14;
    return (hl ? `<rect class="ring" x="${x - 5}" y="${y - 5}" width="${w + 10}" height="${h + 10}" rx="${h / 2 + 5}"/>` : "") +
      `<rect class="${cls || "s-navy"}" x="${x}" y="${y}" width="${w}" height="${h}" rx="${h / 2}"/>` +
      T(x + w / 2, y + h / 2 + size * 0.36, [label], { size, weight: 700, cls: "tw", anchor: "middle" });
  }
  function bubble(x, y, lines, o) {
    o = o || {};
    const size = o.size || 19, pad = 13, lh = Math.round(size * 1.28);
    const w = Math.round(Math.max.apply(null, lines.map((l) => l.length)) * size * 0.54 + pad * 2);
    const h = Math.round(pad * 2 + size * 0.9 + lh * (lines.length - 1));
    let s = `<rect class="s-shadow" x="${x + 3}" y="${y + 4}" width="${w}" height="${h}" rx="14"/>`;
    let tail = "";
    if (o.tail) {
      const [b1, b2, tx, ty] = o.tail;
      s += `<path class="s-shadow" d="M${b1 + 3} ${y + h + 2}L${tx + 3} ${ty + 4}L${b2 + 3} ${y + h + 2}z"/>`;
      tail = `<path class="s-paper" d="M${b1} ${y + h - 2}L${tx} ${ty}L${b2} ${y + h - 2}z"/>`;
    }
    s += `<rect class="s-paper" x="${x}" y="${y}" width="${w}" height="${h}" rx="14"/>` + tail;
    return s + T(x + pad, y + pad + size * 0.78, lines, { size, lh });
  }
  function chip(x, y, label, dot, ring) {
    const w = Math.round(label.length * 15 * 0.57 + 42), h = 32;
    return (ring === false ? "" : `<rect class="ring" x="${x - 5}" y="${y - 5}" width="${w + 10}" height="${h + 10}" rx="21"/>`) +
      `<rect class="s-shadow" x="${x + 2}" y="${y + 3}" width="${w}" height="${h}" rx="16"/><rect class="s-paper" x="${x}" y="${y}" width="${w}" height="${h}" rx="16"/>` +
      `<circle cx="${x + 17}" cy="${y + 16}" r="6" fill="${dot}"/>` + T(x + 30, y + 21, [label], { size: 15, weight: 700 });
  }
  function clock(x, y, label) {
    return `<circle class="s-mark" cx="${x}" cy="${y}" r="22"/><circle class="clock" cx="${x}" cy="${y}" r="13"/><polyline class="clock" points="${x},${y - 8} ${x},${y} ${x + 6},${y + 4}"/>` +
      T(x + 32, y + 9, [label], { size: 24, cls: "tl" });
  }
  const floorLabel = (x, text) => T(x, 378, [text], { size: 21, cls: "tl", anchor: "middle" });
  function envelope(x, y, w, h) {
    return `<rect fill="#3B6FD8" x="${x}" y="${y}" width="${w}" height="${h}" rx="5"/><polyline class="env" points="${x + 6},${y + 7} ${x + w / 2},${y + h / 2 + 2} ${x + w - 6},${y + 7}"/>`;
  }
  function waIcon(x, y, r) {
    r = r || 9;
    return `<circle class="s-wa" cx="${x}" cy="${y}" r="${r}"/><path fill="#fff" d="M${x - r * 0.5} ${y - r * 0.32}h${r}v${r * 0.62}h${-r * 0.55}l${-r * 0.32} ${r * 0.3}v${-r * 0.3}h${-r * 0.13}z"/>`;
  }
  function phoneSmall(x, y) {
    return `<rect class="s-dev" x="${x}" y="${y}" width="22" height="38" rx="5"/><rect class="s-scr2" x="${x + 3}" y="${y + 4}" width="16" height="28" rx="2"/>`;
  }
  function plant(x) {
    return `<ellipse class="s-leaf" cx="${x - 12}" cy="${F - 64}" rx="11" ry="24" transform="rotate(-24 ${x - 12} ${F - 64})"/><ellipse class="s-leaf" cx="${x + 12}" cy="${F - 66}" rx="11" ry="26" transform="rotate(22 ${x + 12} ${F - 66})"/><ellipse class="s-leaf" cx="${x}" cy="${F - 76}" rx="10" ry="28"/>` +
      `<path class="s-pot" d="M${x - 22} ${F - 44}h44l-6 44h-32z"/>`;
  }
  function picture(x, y, w, h) {
    return `<rect class="s-cfront" x="${x - 5}" y="${y - 5}" width="${w + 10}" height="${h + 10}" rx="4"/><rect class="s-sky" x="${x}" y="${y}" width="${w}" height="${h}"/>` +
      `<path class="s-leaf" d="M${x} ${y + h}l${w * 0.34} ${-h * 0.62} ${w * 0.22} ${h * 0.34} ${w * 0.16} ${-h * 0.2} ${w * 0.28} ${h * 0.48}z"/>`;
  }
  function checkBadge(x, y, r) {
    return `<circle class="s-shadow" cx="${x + 3}" cy="${y + 4}" r="${r}"/><circle class="s-ok" cx="${x}" cy="${y}" r="${r}"/><polyline class="checkmark" stroke-width="${Math.max(3, r * 0.22)}" points="${x - r * 0.42},${y + r * 0.02} ${x - r * 0.1},${y + r * 0.32} ${x + r * 0.45},${y - r * 0.3}"/>`;
  }
  function crossBadge(x, y, r) {
    return `<circle class="s-shadow" cx="${x + 3}" cy="${y + 4}" r="${r}"/><circle class="s-bad" cx="${x}" cy="${y}" r="${r}"/><path class="checkmark" stroke-width="${Math.max(3, r * 0.22)}" d="M${x - r * 0.36} ${y - r * 0.36}l${r * 0.72} ${r * 0.72}M${x + r * 0.36} ${y - r * 0.36}l${-r * 0.72} ${r * 0.72}"/>`;
  }
  function cog(x, y, r) {
    return `<circle class="s-cog" cx="${x}" cy="${y}" r="${r}" stroke-width="${(r * 0.26).toFixed(1)}" stroke-dasharray="${(r * 0.2).toFixed(1)} ${(r * 0.15).toFixed(1)}"/>` +
      `<circle class="s-cogf" cx="${x}" cy="${y}" r="${(r * 0.8).toFixed(1)}"/><circle class="s-dark" cx="${x}" cy="${y}" r="${(r * 0.5).toFixed(1)}"/><circle class="s-scr" cx="${x}" cy="${y}" r="${(r * 0.2).toFixed(1)}"/>`;
  }
  function box(x, y, s) {
    return `<rect class="s-box" x="${x}" y="${y - s}" width="${s}" height="${s}" rx="3"/><rect class="s-tape" x="${x + s / 2 - s * 0.09}" y="${y - s}" width="${s * 0.18}" height="${s}"/>`;
  }
  function card(x, y, k) {
    k = k || 1;
    return `<g transform="translate(${x} ${y}) scale(${k})"><rect fill="#1E6FD9" width="46" height="30" rx="4"/><rect fill="#FFD84D" x="6" y="8" width="10" height="8" rx="2"/><rect fill="#fff" opacity=".75" x="6" y="21" width="26" height="3" rx="1.5"/></g>`;
  }
  function truck(x, label) {
    return `<rect class="s-truck" x="${x}" y="${F - 96}" width="118" height="76" rx="6"/>` +
      `<path class="s-cab" d="M${x + 122} ${F - 72}h30l22 26v26h-52z"/><path class="s-sky" d="M${x + 129} ${F - 64}h19l14 17h-33z"/>` +
      `<rect class="s-dev" x="${x - 4}" y="${F - 24}" width="182" height="8" rx="3"/>` +
      `<circle class="s-dark" cx="${x + 30}" cy="${F - 13}" r="13"/><circle class="s-ui" cx="${x + 30}" cy="${F - 13}" r="5"/><circle class="s-dark" cx="${x + 146}" cy="${F - 13}" r="13"/><circle class="s-ui" cx="${x + 146}" cy="${F - 13}" r="5"/>` +
      (label ? T(x + 59, F - 52, [label], { size: 16, weight: 700, anchor: "middle" }) : "");
  }
  function warehouse(x, w, h, name) {
    const y = F - h;
    return `<path class="s-wh-roof" d="M${x - 6} ${y}l${w / 2 + 6} ${-28} ${w / 2 + 6} 28z"/><rect class="s-wh" x="${x}" y="${y}" width="${w}" height="${h}"/>` +
      `<rect class="s-wh-door" x="${x + w / 2 - 20}" y="${F - 46}" width="40" height="46"/>` +
      `<rect class="s-sup" x="${x + 6}" y="${y + 8}" width="${w - 12}" height="26" rx="5"/>` + T(x + w / 2, y + 25, name, { size: 14, weight: 700, cls: "tw", anchor: "middle" });
  }
  function gear(x, y, r) {
    let teeth = "";
    for (let i = 0; i < 8; i++) teeth += `<rect class="s-sys" x="${(x - r * 0.17).toFixed(1)}" y="${(y - r * 1.24).toFixed(1)}" width="${(r * 0.34).toFixed(1)}" height="${(r * 0.5).toFixed(1)}" rx="3" transform="rotate(${i * 45} ${x} ${y})"/>`;
    return `<g class="a-spin" style="transform-origin:${x}px ${y}px">${teeth}<circle class="s-sys" cx="${x}" cy="${y}" r="${r}"/><circle class="s-scr" cx="${x}" cy="${y}" r="${(r * 0.4).toFixed(1)}"/></g>`;
  }
  function calendar(x, y, title, hl) {
    let s = `<rect class="s-shadow" x="${x + 3}" y="${y + 4}" width="158" height="118" rx="10"/><rect class="s-paper" x="${x}" y="${y}" width="158" height="118" rx="10"/>` +
      `<path class="s-navy" d="M${x} ${y + 10}a10 10 0 0 1 10-10h138a10 10 0 0 1 10 10v20h-158z"/>` + T(x + 79, y + 21, [title], { size: 15, weight: 700, cls: "tw", anchor: "middle" });
    for (let i = 0; i < 14; i++) {
      const cx = x + 19 + (i % 7) * 20, cy = y + 54 + Math.floor(i / 7) * 30;
      if (hl.includes(i)) s += A("a-pop", 0.4 + hl.indexOf(i) * 0.5, `<circle class="s-warn" cx="${cx}" cy="${cy}" r="9"/>` + waIcon(cx, cy, 5));
      else s += `<circle class="s-ui" cx="${cx}" cy="${cy}" r="5"/>`;
    }
    return s;
  }
  const arrow = (x, y, ang, cls) => `<path class="ah ${cls || ""}" d="M0 -8L14 0L0 8z" transform="translate(${x} ${y}) rotate(${ang})"/>`;
  const sign = (x, w, text) => `<rect class="s-sign" x="${x}" y="-78" width="${w}" height="50" rx="8"/>` + T(x + w / 2, -45, [text], { size: 22, cls: "tsign", anchor: "middle" });
  const coworker = (arms) => person({ x: 575, c: "staff", cap: true, capLeft: true, apron: true, arms: arms || [[557, 229, 546, 241]] });
  const meson = (content, arms) => sign(392, 196, "VIÑABIKE · TALLER") + coworker(arms || [[557, 229, 532, 240]]) + counter(360, 260) + monitor(455, 176, 108, content);

  // Una bici de perfil. x, y: eje trasero; k: escala.
  function bike(x, y, k, cls) {
    k = k || 1; cls = cls || "f-k";
    const r = 33 * k, fx = x + 104 * k, n = (v) => (v * k).toFixed(1);
    const bb = [x + 44 * k, y + 2 * k], st = [x + 34 * k, y - 50 * k], ht = [fx - 16 * k, y - 48 * k], hb = [fx - 10 * k, y - 30 * k];
    const P = (a) => a.map((p) => p[0].toFixed(1) + "," + p[1].toFixed(1)).join(" ");
    return `<circle class="tire" cx="${x}" cy="${y}" r="${r.toFixed(1)}" stroke-width="${n(6)}"/><circle class="tire" cx="${fx.toFixed(1)}" cy="${y}" r="${r.toFixed(1)}" stroke-width="${n(6)}"/>` +
      `<circle class="s-metal" cx="${x}" cy="${y}" r="${n(4)}"/><circle class="s-metal" cx="${fx.toFixed(1)}" cy="${y}" r="${n(4)}"/>` +
      `<polyline class="frame ${cls}" stroke-width="${n(6)}" points="${P([[x, y], bb, st, [x, y]])}"/>` +
      `<polyline class="frame ${cls}" stroke-width="${n(6)}" points="${P([st, ht, hb, bb])}"/>` +
      `<polyline class="frame ${cls}" stroke-width="${n(5)}" points="${P([hb, [fx, y]])}"/>` +
      `<polyline class="frame s-darkS" stroke-width="${n(4)}" points="${P([st, [st[0] - 4 * k, st[1] - 12 * k]])}"/>` +
      `<rect class="s-dark" x="${(st[0] - 18 * k).toFixed(1)}" y="${(st[1] - 18 * k).toFixed(1)}" width="${n(28)}" height="${n(7)}" rx="${n(3.5)}"/>` +
      `<polyline class="frame s-darkS" stroke-width="${n(4)}" points="${P([ht, [ht[0] - 2 * k, ht[1] - 12 * k], [ht[0] + 12 * k, ht[1] - 16 * k]])}"/>` +
      `<circle class="s-metal" cx="${bb[0].toFixed(1)}" cy="${bb[1].toFixed(1)}" r="${n(8)}"/>`;
  }
  // La bici en el soporte: el soporte la toma de la tija.
  function onStand(x, y, k, cls) {
    const sx = x + 30 * k, sy = y - 58 * k;
    return `<rect class="s-metal" x="${(sx - 4).toFixed(1)}" y="${sy.toFixed(1)}" width="8" height="${(F - sy - 8).toFixed(1)}"/>` +
      `<path class="s-metal" d="M${sx.toFixed(1)} ${F - 34}L${(sx - 50).toFixed(1)} ${F}h12L${sx.toFixed(1)} ${F - 22}L${(sx + 38).toFixed(1)} ${F}h12z"/>` +
      bike(x, y, k, cls) + `<rect class="s-dark" x="${(sx - 12).toFixed(1)}" y="${(sy - 6).toFixed(1)}" width="24" height="14" rx="4"/>`;
  }
  const mechanic = (x, arms) => person({ x, c: "staff", apron: true, arms });
  // La tarjeta de los tres carriles.
  const LN = ["La bici", "El trabajo", "La plata"], LD = ["d-b", "d-w", "d-m"];
  function lanes(x, y, st, o) {
    o = o || {};
    const w = o.w || 236, rh = 27, h = rh * 3 + 14;
    let s = `<rect class="s-shadow" x="${x + 3}" y="${y + 4}" width="${w}" height="${h}" rx="12"/><rect class="s-paper" x="${x}" y="${y}" width="${w}" height="${h}" rx="12"/>`;
    st.forEach((v, i) => {
      const ry = y + 7 + i * rh, hl = (o.hl || []).includes(i), bad = (o.bad || []).includes(i);
      let g = `<circle class="${LD[i]}" cx="${x + 16}" cy="${ry + rh / 2}" r="5.5"/>` + T(x + 28, ry + rh / 2 + 4.5, [LN[i]], { size: 12.5, cls: "tm" }) +
        T(x + w - 12, ry + rh / 2 + 5, [v], { size: 14, weight: 700, cls: bad ? "tred" : "t", anchor: "end" });
      if (hl) g = A("a-pop", (o.delay || 0.6) + i * 0.15, `<rect class="s-hl" x="${x + 6}" y="${ry + 1}" width="${w - 12}" height="${rh - 2}" rx="7"/>` + g);
      s += g;
    });
    return (o.ring ? `<rect class="ring" x="${x - 5}" y="${y - 5}" width="${w + 10}" height="${h + 10}" rx="16"/>` : "") + s;
  }
  // Un WhatsApp abierto: mensajes del taller (izquierda) y del cliente (derecha).
  function waPhone(x, y, w, h, msgs) {
    let s = `<rect class="s-shadow" x="${x + 5}" y="${y + 6}" width="${w}" height="${h}" rx="30"/><rect class="s-dev" x="${x}" y="${y}" width="${w}" height="${h}" rx="30"/>` +
      `<rect class="s-chat" x="${x + 8}" y="${y + 8}" width="${w - 16}" height="${h - 16}" rx="23"/>` +
      `<path fill="#128C4A" d="M${x + 8} ${y + 31}a23 23 0 0 1 23-23h${w - 62}a23 23 0 0 1 23 23v21h${-(w - 16)}z"/>` +
      T(x + w / 2, y + 38, ["Viñabike"], { size: 17, weight: 700, cls: "tw", anchor: "middle" });
    let by = y + 64;
    msgs.forEach((m, i) => {
      const out = m.who === "client";
      const bw = Math.min(w - 44, Math.round(Math.max.apply(null, m.lines.map((l) => l.length)) * 7.6 + 26));
      const bh = 16 + m.lines.length * 19;
      const bx = out ? x + w - 18 - bw : x + 18;
      let g = (m.ring ? `<rect class="ring a-pulse" x="${bx - 5}" y="${by - 5}" width="${bw + 10}" height="${bh + 10}" rx="16"/>` : "") +
        `<rect class="${out ? "s-waout" : "s-note"}" x="${bx}" y="${by}" width="${bw}" height="${bh}" rx="12"/>` + T(bx + 12, by + 22, m.lines, { size: 14, lh: 19 });
      by += bh + 6;
      (m.buttons || []).forEach((b) => {
        g += `<rect class="s-note" x="${x + 18}" y="${by}" width="${w - 44}" height="28" rx="10"/>` + T(x + 18 + (w - 44) / 2, by + 19, [b], { size: 14, weight: 700, cls: "tblue", anchor: "middle" });
        by += 33;
      });
      s += A("a-pop", m.delay != null ? m.delay : 0.3 + i * 0.6, g);
      by += 8;
    });
    return s;
  }
  function waNote(x, y, text, o) {
    o = o || {};
    const lines = Array.isArray(text) ? text : [text];
    const w = Math.round(Math.max.apply(null, lines.map((l) => l.length)) * 7.4 + 54), h = 18 + lines.length * 18;
    return A("a-pop", o.delay != null ? o.delay : 0.8, `<rect class="s-shadow" x="${x + 3}" y="${y + 4}" width="${w}" height="${h}" rx="12"/><rect class="s-note" x="${x}" y="${y}" width="${w}" height="${h}" rx="12"/>` +
      waIcon(x + 20, y + h / 2, 10) + T(x + 38, y + 22, lines, { size: 13.5, lh: 18 }));
  }
  // Un papel con encabezado: presupuesto, factura, pedido.
  function doc(x, y, w, title, lines, o) {
    o = o || {};
    const h = 46 + lines.length * 21 + (o.total ? 34 : 0);
    let s = `<rect class="s-shadow" x="${x + 3}" y="${y + 4}" width="${w}" height="${h}" rx="8"/><rect class="s-paper" x="${x}" y="${y}" width="${w}" height="${h}" rx="8"/>` +
      `<path class="${o.head || "s-navy"}" d="M${x} ${y + 8}a8 8 0 0 1 8-8h${w - 16}a8 8 0 0 1 8 8v22h${-w}z"/>` + T(x + 12, y + 21, [title], { size: 13, weight: 700, cls: "tw" });
    lines.forEach((l, i) => {
      const ly = y + 50 + i * 21;
      s += T(x + 12, ly, [l[0]], { size: 13.5 });
      if (l[1]) s += T(x + w - 12, ly, [l[1]], { size: 13.5, weight: 700, anchor: "end" });
    });
    if (o.total) {
      const ty = y + h - 14;
      s += `<rect class="s-ui" x="${x + 10}" y="${ty - 22}" width="${w - 20}" height="1.5"/>` + T(x + 12, ty, [o.total[0]], { size: 14, weight: 700 }) + T(x + w - 12, ty, [o.total[1]], { size: 17, weight: 700, anchor: "end" });
    }
    return s;
  }
  function tag(x, y, text) {
    const w = Math.round(text.length * 7.6 + 30);
    return `<path class="s-darkS" stroke-width="2" d="M${x} ${y}l12 16"/><g transform="rotate(-5 ${x + 12} ${y + 16})"><rect class="s-tag" x="${x + 6}" y="${y + 14}" width="${w}" height="28" rx="6"/><circle class="s-bg" cx="${x + 16}" cy="${y + 28}" r="3.5"/>` +
      T(x + 26, y + 33, [text], { size: 13.5, weight: 700 }) + `</g>`;
  }
  function shelf(x, y) {
    return `<rect class="s-peg" x="${x}" y="${y}" width="190" height="186" rx="8"/>` + [0, 1, 2].map((r) => `<rect class="s-ctop" x="${x + 6}" y="${y + 58 + r * 58}" width="178" height="6" rx="3"/>`).join("");
  }
  function card2(x, y, w, h) {
    return `<rect class="s-shadow" x="${x + 3}" y="${y + 4}" width="${w}" height="${h}" rx="10"/><rect class="s-paper" x="${x}" y="${y}" width="${w}" height="${h}" rx="10"/>`;
  }
