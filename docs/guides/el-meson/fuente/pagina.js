  /* =================== El recorrido =================== */
  const N = BEATS.length;
  BEATS.forEach((b) => { b.kind = b.scene ? "scene" : b.img ? "shot" : "sheet"; });
  Object.keys(IMG).forEach((k) => { const i = new Image(); i.src = "img/" + k + ".webp"; });

  const stage = $("#stage"), beatEl = $("#beat"), sceneLayer = $("#scene-layer"), shotLayer = $("#shot-layer"), sheetLayer = $("#sheet-layer"),
    canvas = $("#canvas"), shot = $("#shot"), spot = $("#spot"), spotTag = $("#spot-tag"), toggle = $("#toggle");
  let idx = -1, full = false, visKey = null, token = 0;
  const first = (part) => BEATS.findIndex((x) => x.s === part);

  STEPS.forEach((t, i) => {
    const li = document.createElement("li"), b = document.createElement("button");
    b.type = "button"; b.textContent = String(i + 1); b.title = t[0];
    b.setAttribute("aria-label", "Parte " + (i + 1) + ": " + t[0]);
    b.addEventListener("click", () => go(first(i + 1)));
    li.appendChild(b); $("#bar").appendChild(li);
  });
  $("#moments").innerHTML = STEPS.map((t, i) => `<li><button type="button" data-part="${i + 1}"><b class="k">${i + 1}</b><span>${esc(t[0])}<small>${esc(t[1])}</small></span></button></li>`).join("");
  $("#moments").addEventListener("click", (e) => { const b = e.target.closest("button"); if (b) go(first(Number(b.dataset.part))); });
  $("#cover-art").innerHTML = SCENES.portada();

  function region(b, W) {
    if (full || !b.hs) return [0, 0, 100, 100];
    const narrow = W < 600, [x, y, w, h] = b.hs, tall = IMG[b.img][1] > IMG[b.img][0] * 1.3, wide = IMG[b.img][0] > IMG[b.img][1] * 1.9;
    const rw = tall ? 100 : Math.min(100, Math.max(w * (narrow ? 1.25 : 1.35), narrow ? 46 : 64));
    const rh = tall ? Math.max(h * 1.35, 40) : wide ? 100 : Math.min(100, Math.max(h * 1.6, narrow ? 34 : 56));
    return [Math.min(Math.max(x + w / 2 - rw / 2, 0), 100 - rw), Math.min(Math.max(y + h / 2 - rh / 2, 0), 100 - rh), rw, rh];
  }
  function camera(b) {
    const W = stage.clientWidth, H = stage.clientHeight, pad = Math.min(28, W * 0.04), top = 46, low = 56;
    const [iw, ih] = IMG[b.img], reg = region(b, W), aw = W - 2 * pad, ah = H - top - low;
    const kfit = Math.min(aw / iw, ah / ih);
    let k = Math.min(aw / (reg[2] / 100 * iw), ah / (reg[3] / 100 * ih));
    k = Math.max(kfit, Math.min(k, 1));
    const dw = iw * k, dh = ih * k;
    let tx = W / 2 - (reg[0] + reg[2] / 2) / 100 * dw, ty = top + ah / 2 - (reg[1] + reg[3] / 2) / 100 * dh;
    tx = dw <= aw ? (W - dw) / 2 : Math.min(pad, Math.max(W - dw - pad, tx));
    ty = dh <= ah ? top + (ah - dh) / 2 : Math.min(top, Math.max(H - dh - low, ty));
    return { k, tx, ty, dw, dh, W, H };
  }
  function applyCamera(b) {
    const c = camera(b);
    canvas.style.transform = `translate(${c.tx.toFixed(1)}px, ${c.ty.toFixed(1)}px) scale(${c.k.toFixed(4)})`;
    if (b.hs && !full) {
      const Pd = 6, [x, y, w, h] = b.hs, L = c.tx + x / 100 * c.dw - Pd, Tp = c.ty + y / 100 * c.dh - Pd, Wd = w / 100 * c.dw + 2 * Pd, Ht = h / 100 * c.dh + 2 * Pd;
      spot.style.left = L + "px"; spot.style.top = Tp + "px"; spot.style.width = Wd + "px"; spot.style.height = Ht + "px";
      spot.classList.remove("off");
      spotTag.textContent = b.tag;
      spotTag.classList.toggle("below", Tp < 44);
      spotTag.classList.toggle("right", L + b.tag.length * 8.4 + 30 > c.W - 6);
    } else spot.classList.add("off");
    toggle.textContent = full ? "Acercar" : "Ver toda la pantalla";
  }
  function instantCamera(b) { stage.classList.add("instant"); applyCamera(b); void stage.offsetWidth; stage.classList.remove("instant"); }
  function paintVisual(b) {
    sceneLayer.hidden = b.kind !== "scene"; shotLayer.hidden = b.kind !== "shot"; sheetLayer.hidden = b.kind !== "sheet";
    stage.classList.toggle("is-shot", b.kind === "shot"); stage.classList.toggle("is-sheet", b.kind === "sheet");
    beatEl.classList.toggle("sheet-mode", b.kind === "sheet");
    if (b.kind === "shot") {
      const [iw, ih, alt] = IMG[b.img];
      shot.width = iw; shot.height = ih; shot.alt = alt; shot.src = "img/" + b.img + ".webp";
      instantCamera(b);
      return shot.decode ? shot.decode().catch(() => {}) : Promise.resolve();
    }
    if (b.kind === "sheet") { sheetLayer.innerHTML = SHEETS[b.sheet](); sheetLayer.scrollTop = 0; return Promise.resolve(); }
    sceneLayer.innerHTML = SCENES[b.scene]();
    return Promise.resolve();
  }
  function showBeat(b, animate) {
    const key = b.kind + ":" + (b.img || b.scene || b.sheet);
    if (key !== visKey) {
      const t = ++token, swap = () => {
        if (t !== token) return;
        paintVisual(b).then(() => { if (t === token) requestAnimationFrame(() => stage.classList.remove("fade")); });
        visKey = key;
      };
      if (animate && visKey) { stage.classList.add("fade"); setTimeout(swap, 170); } else { stage.classList.add("fade"); swap(); }
    } else if (b.kind === "shot") applyCamera(b);
  }
  function paintPanel(b) {
    const kind = $("#kind"), same = BEATS.filter((x) => x.s === b.s), pos = same.indexOf(b);
    kind.className = "kind " + (b.kind === "shot" ? "real" : b.kind === "sheet" ? "data" : "idea");
    kind.textContent = b.k || "En el taller";
    $("#step-label").textContent = "Parte " + b.s + " de " + STEPS.length + " · " + STEPS[b.s - 1][0];
    $("#dots").innerHTML = same.map((_, i) => `<i class="${i === pos ? "on" : ""}"></i>`).join("");
    $("#beat-title").textContent = b.title;
    $("#beat-text").textContent = b.text;
    const ex = $("#beat-extra"); ex.textContent = "";
    (b.tags || []).forEach((t) => {
      const row = document.createElement("div"); row.className = "tagrow";
      const p = document.createElement("span"); p.className = "pill " + t[0]; p.textContent = t[1];
      const d = document.createElement("span"); d.textContent = t[2];
      row.appendChild(p); row.appendChild(d); ex.appendChild(row);
    });
    if (b.note) { const p = document.createElement("p"); p.className = "note"; p.textContent = b.note; ex.appendChild(p); }
  }
  function render(animate) {
    const on = idx >= 0;
    $("#cover").hidden = on; beatEl.hidden = !on;
    const cur = on ? BEATS[idx].s : 0;
    $$("#bar button").forEach((b, i) => { b.classList.toggle("done", i + 1 < cur); if (i + 1 === cur) b.setAttribute("aria-current", "step"); else b.removeAttribute("aria-current"); });
    $("#prev").disabled = !on;
    $("#next").textContent = !on ? "Empezar" : idx === N - 1 ? "Ver de nuevo" : "Siguiente";
    $("#count").textContent = on ? (idx + 1) + " de " + N : STEPS.length + " partes";
    if (on) { const b = BEATS[idx]; showBeat(b, animate); paintPanel(b); $("#panel").scrollTop = 0; beatEl.scrollTop = 0; }
  }
  function go(i) {
    const t = Math.max(-1, Math.min(N - 1, i));
    if (t === idx) return;
    const animate = idx >= 0 && t >= 0;
    if (!animate) visKey = null;
    idx = t; full = false;
    render(animate);
  }
  $("#next").addEventListener("click", () => go(idx === N - 1 ? 0 : idx + 1));
  $("#prev").addEventListener("click", () => go(idx - 1));
  $("#glance").addEventListener("click", () => go(N - 1));
  toggle.addEventListener("click", () => { full = !full; applyCamera(BEATS[idx]); });
  document.addEventListener("keydown", (e) => {
    if (e.key === "ArrowRight" || e.key === "PageDown") { e.preventDefault(); go(idx + 1); }
    if (e.key === "ArrowLeft" || e.key === "PageUp") { e.preventDefault(); go(idx - 1); }
  });
  let sx = null, sy = null;
  stage.addEventListener("pointerdown", (e) => { sx = e.clientX; sy = e.clientY; });
  stage.addEventListener("pointerup", (e) => {
    if (sx === null) return;
    const dx = e.clientX - sx, dy = e.clientY - sy; sx = null;
    if (Math.abs(dx) > 50 && Math.abs(dy) < 60) go(idx + (dx < 0 ? 1 : -1));
  });
  const camWatch = window.ResizeObserver ? new ResizeObserver(() => { if (idx >= 0 && BEATS[idx].kind === "shot") instantCamera(BEATS[idx]); }) : null;
  if (camWatch) camWatch.observe(stage);
  window.__tour = { go, N, BEATS };
  render(false);
