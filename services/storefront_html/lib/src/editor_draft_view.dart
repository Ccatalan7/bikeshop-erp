import 'editor_draft_formatting.dart';

/// The draft's own look and behaviour, added before `</body>`: the
/// editor's marks (the only visual difference the editor contract allows),
/// links that do not leave the page, and a click that tells the editor which
/// part it picked.
///
/// The marks are a layer over the page, as Shopify's and Wix's editors draw
/// theirs, never a style on the page's own elements: an outline on an
/// element was hidden under a positioned child (the product photo), and the
/// `position: relative` it needed took the header off its sticky place.
final draftExtrasHtml =
    '<style>$_draftCss</style>'
    '<script>$draftFormattingScript$_draftScript</script>';

const _draftCss = '''
.vb-mark{position:fixed;z-index:2147483646;pointer-events:none;display:none;box-sizing:border-box;
  border:1px dashed rgb(26 115 232 / .75);border-radius:2px}
.vb-mark.vb-on{display:block}
.vb-mark.vb-picked{border:2px solid #1a73e8}
.vb-mark>span{position:absolute;left:-2px;top:-22px;padding:2px 8px;border-radius:4px 4px 4px 0;
  background:#1a73e8;color:#fff;font:600 11px/16px system-ui,-apple-system,sans-serif;white-space:nowrap}
.vb-mark.vb-inside>span{top:0;left:0;border-radius:0 0 4px 0}
.vb-mark.vb-has-bar>span{display:none}
.vb-mark.vb-writing>span{display:none}
.vb-mark.vb-writing .vb-bar{display:none}
.vb-text-hot{outline:1px dashed rgb(26 115 232 / .7);outline-offset:3px;cursor:text}
.vb-button-hot{outline:1px dashed rgb(26 115 232 / .7);outline-offset:3px;cursor:pointer}
/* The store's chat button is no block: the canvas never drew it, and on a
   phone it covered the text being written (2026-10-08). */
.chat-fab{display:none!important}
/* What the store does not show, veiled and named: the block, or at this
   width (its «Visibilidad» for the viewport). */
[data-hidden]{position:relative}
[data-hidden]::before{content:"";position:absolute;inset:0;z-index:3;background:rgb(0 0 0 / .35);pointer-events:none}
[data-hidden]::after{content:"Oculto";position:absolute;top:var(--vb-badge,8px);left:8px;z-index:4;padding:4px 8px;border-radius:4px;
  background:#424242;color:#fff;font:500 12px/16px system-ui,-apple-system,sans-serif;pointer-events:none}
[data-hidden="aqui"]::after{content:"Oculto en este tamaño"}
/* Out of its dates (R-42): the block, or a slide of a carousel, named with
   when it ends or starts; amber, as the editor's panel marks it. */
[data-hidden="fechas"]::after{content:attr(data-hidden-label);background:#F5B800;color:#1B1300;font-weight:700}
.car-when{position:absolute;top:var(--vb-badge,12px);left:12px;z-index:6;padding:5px 10px;border-radius:6px;
  background:#F5B800;color:#1B1300;font:700 12px/16px system-ui,-apple-system,sans-serif;pointer-events:none;
  box-shadow:0 2px 8px rgb(0 0 0 / .25)}
/* A text or a button whose `{precio}` the catalog cannot give today: the
   store does not show it, the draft keeps its box and says why. */
.cl.unpriced{display:flex;align-items:center;justify-content:center;overflow:hidden;
  border:1px dashed rgb(255 255 255 / .8);background:rgb(66 66 66 / .72)}
.cl.unpriced::after{content:"Sin precio: no se muestra";padding:0 6px;color:#fff;
  font:500 11px/14px system-ui,-apple-system,sans-serif;text-align:center}
.vb-mark.vb-layer{border:2px solid #1a73e8;border-radius:0}
.vb-mark.vb-layer>span{display:none}
.vb-grip{position:absolute;right:-7px;bottom:-7px;width:12px;height:12px;box-sizing:border-box;border-radius:3px;
  background:#fff;border:2px solid #1a73e8;pointer-events:auto;cursor:nwse-resize}
.vb-rot{position:absolute;left:50%;top:-34px;width:22px;height:22px;margin-left:-11px;box-sizing:border-box;
  border-radius:50%;background:#fff;border:1.5px solid #1a73e8;box-shadow:0 1px 4px rgb(0 0 0 / .3);
  pointer-events:auto;cursor:grab;display:flex;align-items:center;justify-content:center}
.vb-rot::after{content:"";position:absolute;left:50%;top:21px;width:1px;height:12px;background:#1a73e8}
.vb-rot svg{width:14px;height:14px;fill:none;stroke:#1a73e8;stroke-width:2.2;stroke-linecap:round}
.vb-angle{position:absolute;left:50%;top:-62px;transform:translateX(-50%);padding:2px 6px;border-radius:4px;
  background:#1a73e8;color:#fff;font:600 11px/16px system-ui,-apple-system,sans-serif;display:none;white-space:nowrap}
.vb-rotating .vb-angle{display:block}
/* The words being written are drawn as they will be (no case of their
   own: a title in capitals is written in capitals, 2026-12-10). */
.vb-editing{outline:2px solid #1a73e8;outline-offset:3px;cursor:text;
  -webkit-user-select:text;user-select:text;caret-color:currentColor}
.vb-editing:focus{outline:2px solid #1a73e8}
/* The words read back as written: a title drawn in capitals keeps the
   case it was written in (`wordsOf`). */
.vb-raw,.vb-raw *{text-transform:none!important}
.vb-bar{position:absolute;right:8px;top:8px;z-index:4;display:flex;align-items:center;gap:2px;padding:2px 4px 2px 10px;
  border-radius:10px;box-shadow:0 2px 6px rgb(0 0 0 / .3);pointer-events:auto;
  font:700 12px/1 system-ui,-apple-system,sans-serif;white-space:nowrap}
.vb-bar{max-width:calc(100% - 16px);box-sizing:border-box}
.vb-bar b{margin-right:6px;min-width:0;overflow:hidden;text-overflow:ellipsis}
.vb-bar b[data-grip]{cursor:grab;user-select:none}
.vb-bar b[data-grip]::before{content:"⠿";margin-right:6px;opacity:.6;font-weight:400}
.vb-drop{position:fixed;z-index:2147483647;height:4px;margin-top:-2px;border-radius:2px;pointer-events:none;display:none}
.vb-drop::before,.vb-drop::after{content:"";position:absolute;top:-4px;width:12px;height:12px;border-radius:50%;background:inherit}
.vb-drop::before{left:-6px}.vb-drop::after{right:-6px}
.vb-ghost{position:fixed;z-index:2147483647;pointer-events:none;padding:6px 10px;border-radius:8px;display:none;
  box-shadow:0 4px 12px rgb(0 0 0 / .3);font:700 12px/1 system-ui,-apple-system,sans-serif;white-space:nowrap}
.vb-moving,.vb-moving *{cursor:grabbing!important;user-select:none!important}
.vb-guide{position:fixed;z-index:2147483646;pointer-events:none;display:none;opacity:.8}
.vb-guide-x{width:1px;margin-left:-.5px}.vb-guide-y{height:1px;margin-top:-.5px}
.vb-bar button{flex:none}
.vb-bar button{all:unset;display:grid;place-items:center;width:30px;height:30px;border-radius:8px;cursor:pointer}
.vb-bar button:hover,.vb-bar button:focus-visible{background:rgb(0 0 0 / .1)}
.vb-bar svg{width:18px;height:18px;fill:currentColor}
/* «Fondo» and «Posición»: words in the bar, with the tone they hold. */
.vb-bar button.vb-txt{display:inline-flex;gap:6px;width:auto;padding:0 6px 0 8px;font:600 12px/1 system-ui,-apple-system,sans-serif}
.vb-bar button.vb-txt[aria-expanded="true"]{background:rgb(0 0 0 / .12)}
.vb-bar button.vb-txt i{width:14px;height:14px;border-radius:4px;box-shadow:inset 0 0 0 1.5px currentColor}
.vb-bar button.vb-txt svg{width:14px;height:14px}
.vb-bar button.vb-txt svg.vb-chev{width:12px;height:12px}
.vb-menu.vb-bmenu{min-width:0;width:max-content;padding:10px}
.vb-menu.vb-bmenu .vb-cap{margin:0 2px 8px;padding:0;border:0;font:700 11px/1.2 system-ui,-apple-system,sans-serif;letter-spacing:.08em;text-transform:uppercase;opacity:.7}
.vb-menu.vb-bmenu .vb-tones{grid-template-columns:repeat(var(--n,3),56px);padding:0 0 4px}
.vb-menu.vb-bmenu .vb-tones span{border-radius:8px}
.vb-menu.vb-bmenu>.vb-wide{display:inline-flex;justify-content:center;gap:8px;min-height:38px;margin-top:8px;border:1px solid var(--vb-line);border-radius:8px}
.vb-menu.vb-bmenu .vb-veil{display:flex;align-items:center;gap:10px;margin-top:10px;font:600 13px/1 system-ui,-apple-system,sans-serif}
.vb-menu.vb-bmenu .vb-veil input{flex:1;min-width:120px;accent-color:var(--vb-acc)}
.vb-menu.vb-bmenu .vb-veil output{min-width:44px;text-align:right;font-variant-numeric:tabular-nums}
.vb-menu.vb-bmenu small{display:block;margin:6px 2px 0;font:500 12px/1.2 system-ui,-apple-system,sans-serif;opacity:.7}
.vb-menu.vb-bmenu .vb-grid3{display:grid;grid-template-columns:repeat(3,48px);gap:6px}
.vb-menu.vb-bmenu .vb-grid3>button{all:unset;display:grid;place-items:center;height:40px;border-radius:7px;cursor:pointer;
  background:color-mix(in srgb,var(--vb-on) 9%,transparent)}
.vb-menu.vb-bmenu .vb-grid3>button:hover,.vb-menu.vb-bmenu .vb-grid3>button:focus-visible{background:color-mix(in srgb,var(--vb-on) 18%,transparent)}
.vb-menu.vb-bmenu .vb-grid3>button:focus-visible{outline:2px solid var(--vb-acc);outline-offset:1px}
.vb-menu.vb-bmenu .vb-grid3>button[aria-checked="true"]{background:var(--vb-acc)}
.vb-menu.vb-bmenu .vb-grid3>button[aria-checked="true"] span{width:10px;height:10px;border-radius:3px;background:var(--vb-onacc)}
.vb-menu.vb-bmenu p.vb-cur{margin:10px 2px 0;font-weight:600;opacity:1}
/* «+» on each seam of the picked block: a section added there. */
.vb-add{all:unset;position:absolute;right:16px;top:0;transform:translateY(-50%);display:grid;place-items:center;
  width:26px;height:26px;border-radius:50%;box-shadow:0 1px 4px rgb(0 0 0 / .3);pointer-events:auto;cursor:pointer;
  font:700 17px/1 system-ui,-apple-system,sans-serif;z-index:3}
.vb-add.vb-after{top:100%}
.vb-add:hover,.vb-add:focus-visible{filter:brightness(1.08);outline:2px solid rgb(255 255 255 / .7)}
.vb-mark.vb-writing .vb-add{display:none}
/* The picked block's handles: its height on its bottom edge, its top and
   bottom padding striped, the space after it on its seam. */
.vb-edge{position:absolute;left:0;right:0;bottom:-6px;height:12px;pointer-events:auto;cursor:ns-resize;z-index:2}
.vb-edge::after{content:"";position:absolute;left:0;right:0;top:5px;height:2px;background:var(--vb-acc);opacity:0;transition:opacity .12s}
.vb-edge:hover::after,.vb-sizing .vb-edge::after{opacity:1}
.vb-chip{position:absolute;display:flex;align-items:center;gap:6px;height:24px;padding:0 10px;border-radius:8px;box-sizing:border-box;
  box-shadow:0 1px 4px rgb(0 0 0 / .3);pointer-events:auto;cursor:ns-resize;user-select:none;white-space:nowrap;
  font:700 11px/1 system-ui,-apple-system,sans-serif;font-variant-numeric:tabular-nums;z-index:3}
.vb-chip small{font:600 10px/1 system-ui,-apple-system,sans-serif;opacity:.75}
.vb-edge .vb-chip{left:50%;top:-6px;transform:translateX(-50%)}
.vb-pad{position:absolute;left:0;right:0;pointer-events:auto;cursor:ns-resize;z-index:1;
  background:repeating-linear-gradient(135deg,var(--vb-hatch) 0 2px,transparent 2px 9px)}
.vb-pad .vb-chip,.vb-gap .vb-chip{left:12px;top:50%;transform:translateY(-50%);display:none}
/* A band's value shows under the pointer or while it is held; the handle
   held shows its value alone, and the block's bar steps aside. */
.vb-pad:hover .vb-chip,.vb-gap:hover .vb-chip,.vb-pad.vb-on .vb-chip,.vb-gap.vb-on .vb-chip{display:flex}
.vb-mark[data-held] .vb-pad:not(.vb-on) .vb-chip,.vb-mark[data-held] .vb-gap:not(.vb-on) .vb-chip,
.vb-mark[data-held]:not([data-held="height"]) .vb-edge .vb-chip{display:none}
.vb-mark.vb-dragging .vb-bar{visibility:hidden}
.vb-mark:has(.vb-pad:hover,.vb-gap:hover):not([data-held="height"]) .vb-edge .vb-chip{display:none}
.vb-gap{position:absolute;left:0;right:0;pointer-events:auto;cursor:ns-resize;z-index:1;
  background:repeating-linear-gradient(45deg,var(--vb-hatch) 0 2px,transparent 2px 9px)}
.vb-snap{position:fixed;z-index:2147483647;height:0;border-top:1px dashed;pointer-events:none;display:none}
.vb-snap b{position:absolute;right:12px;top:-11px;padding:3px 8px;border-radius:6px;
  font:700 11px/16px system-ui,-apple-system,sans-serif;white-space:nowrap}
.vb-mark.vb-writing .vb-edge,.vb-mark.vb-writing .vb-pad,.vb-mark.vb-writing .vb-gap{display:none}
/* The Text's width (stage 5): its two sides marked, a pill on each at half
   its height; while dragged, the sides it had, dashed and named. Under 600
   px a text already spans the page: no handles. */
.vb-wbox,.vb-wghost{position:absolute;box-sizing:border-box;pointer-events:none;z-index:1}
.vb-wbox{border-left:1.5px dashed var(--vb-acc);border-right:1.5px dashed var(--vb-acc)}
.vb-wbox.vb-on{border-left-style:solid;border-right-style:solid;background:color-mix(in srgb,var(--vb-acc) 5%,transparent)}
.vb-wghost{display:none;border-left:1.5px dashed #8a95a3;border-right:1.5px dashed #8a95a3}
.vb-wghost.vb-on{display:block}
.vb-wghost b{position:absolute;left:100%;top:0;margin-left:8px;padding:3px 8px;border-radius:6px;background:#fff;
  border:1px solid #8a95a3;color:#3f4b59;font:600 11px/1.2 system-ui,-apple-system,sans-serif;white-space:nowrap}
.vb-wid{position:absolute;width:12px;height:48px;margin:-24px 0 0 -6px;border-radius:999px;box-sizing:border-box;
  background:var(--vb-acc);box-shadow:0 0 0 2px #fff,0 2px 8px rgb(0 0 0 / .3);pointer-events:auto;cursor:ew-resize;z-index:3}
.vb-wid::before{content:"";position:absolute;inset:-4px -8px}
.vb-wid .vb-chip{left:22px;top:50%;transform:translateY(-50%);cursor:ew-resize}
.vb-wid .vb-chip.vb-flip{left:auto;right:22px}
.vb-wid[data-side="left"] .vb-chip{display:none}
.vb-mark[data-held]:not([data-held="width"]) .vb-wid .vb-chip{display:none}
.vb-mark.vb-writing .vb-wid,.vb-mark.vb-writing .vb-wbox,.vb-mark.vb-writing .vb-wghost{display:none}
@media (max-width:599.98px){.vb-wid,.vb-wbox,.vb-wghost{display:none!important}}
/* A handle dragged with a mouse shows its keys. */
.vb-keys{position:fixed;right:16px;top:16px;z-index:2147483647;display:none;gap:14px;padding:7px 12px;border-radius:8px;
  background:rgb(15 27 42 / .86);color:#fff;font:500 12px/1.2 system-ui,-apple-system,sans-serif;pointer-events:none;white-space:nowrap}
.vb-keys.vb-on{display:flex}
.vb-keys span{display:inline-flex;align-items:center;gap:6px}
.vb-keys kbd{padding:1px 6px;border-radius:4px;border:1px solid #8a95a3;font:600 12px/1.2 system-ui,-apple-system,sans-serif}
/* The text's toolbar, its menus and the button's card: the editor's own
   controls over the page, in the editor's colors (`paint`). */
.vb-fmt,.vb-card,.vb-menu,.vb-path nav{background:var(--vb-s);color:var(--vb-on);border:1px solid var(--vb-line);
  box-sizing:border-box;pointer-events:auto;font:600 13px/1.2 system-ui,-apple-system,sans-serif;text-transform:none;
  letter-spacing:0;text-align:left;-webkit-text-stroke:0}
.vb-fmt{position:absolute;display:none;align-items:center;gap:2px;height:42px;padding:0 5px;border-radius:10px;
  box-shadow:0 6px 18px rgb(15 27 42 / .18);white-space:nowrap;z-index:5}
.vb-mark.vb-writing .vb-fmt{display:flex}
.vb-fmt>button,.vb-card button,.vb-menu button{all:unset;display:inline-flex;align-items:center;justify-content:center;
  gap:4px;box-sizing:border-box;border-radius:8px;cursor:pointer;font:inherit;color:inherit}
.vb-fmt>button,.vb-ends>button{min-width:32px;height:32px;padding:0 6px}
.vb-ends{display:flex;align-items:center;gap:2px;margin-left:auto}
.vb-fmt.vb-docked .vb-ends{position:sticky;right:-8px;padding:0 8px 0 6px;margin-right:-8px;align-self:stretch;
  background:var(--vb-s);box-shadow:-10px 0 10px -8px rgb(15 27 42 / .25)}
.vb-fmt>button.vb-wide{padding:0 6px 0 9px}
.vb-fmt>button:hover,.vb-fmt>button:focus-visible,.vb-ends>button:hover,.vb-ends>button:focus-visible,.vb-menu button:hover,.vb-menu button:focus-visible,
.vb-card button:hover,.vb-card button:focus-visible{background:color-mix(in srgb,var(--vb-on) 9%,transparent)}
.vb-fmt>button[aria-pressed="true"],.vb-fmt>button[aria-expanded="true"]{background:var(--vb-sel);color:var(--vb-onsel)}
.vb-fmt .vb-b{font-weight:800;font-size:15px}
.vb-fmt .vb-i{font:italic 500 16px/1 Georgia,serif}
.vb-fmt .vb-u{text-decoration:underline;font-size:15px}
.vb-fmt>i{width:1px;height:22px;margin:0 3px;background:var(--vb-line)}
.vb-fmt .vb-done,.vb-card .vb-done{height:30px;padding:0 12px;background:var(--vb-acc);color:var(--vb-onacc)}
.vb-fmt .vb-done:hover,.vb-card .vb-done:hover{background:var(--vb-acc);filter:brightness(1.08)}
.vb-dot{width:18px;height:18px;border-radius:50%;box-shadow:inset 0 0 0 1px rgb(0 0 0 / .2)}
.vb-menu{position:absolute;z-index:6;display:flex;flex-direction:column;gap:2px;min-width:240px;max-width:calc(100vw - 16px);
  max-height:min(70vh,520px);overflow:auto;padding:6px;border-radius:12px;box-shadow:0 10px 28px rgb(15 27 42 / .2)}
/* Where the toolbar does not fit (a phone), it lies along the window's
   bottom as the phone's other tools, scrolling sideways, and its menus
   open over it. */
.vb-fmt.vb-docked{position:fixed;left:0;right:0;bottom:0;top:auto!important;width:auto;height:60px;
  padding:0 8px env(safe-area-inset-bottom,0px);border-width:1px 0 0;border-radius:0;overflow-x:auto;overflow-y:hidden;
  box-shadow:0 -6px 20px rgb(15 27 42 / .16)}
.vb-fmt.vb-docked>button,.vb-fmt.vb-docked .vb-ends>button{flex:none;min-width:44px;height:44px}
.vb-menu.vb-up{position:fixed;left:8px!important;right:8px;top:auto!important;bottom:68px;min-width:0}
/* The picked block's bar lies there too on a phone: inside the block it
   covered a short block's words, which a finger then could not reach to
   write them (2026-12-10). The page keeps room to scroll above it. */
.vb-bar.vb-docked{position:fixed;left:0;right:0;bottom:0;top:auto!important;max-width:none;height:60px;gap:2px;
  padding:0 8px env(safe-area-inset-bottom,0px);border-radius:0;box-shadow:0 -6px 20px rgb(15 27 42 / .16)}
.vb-bar.vb-docked b{flex:1 0 auto;min-width:72px;max-width:40vw}
.vb-bar.vb-docked button{width:44px;height:44px}
/* Its menus' buttons keep their words; a bar wider than the phone scrolls. */
.vb-bar.vb-docked{overflow-x:auto;overflow-y:hidden}
.vb-bar.vb-docked button.vb-txt{width:auto;padding:0 10px}
html.vb-room{padding-bottom:60px}
.vb-menu>button{justify-content:space-between;gap:16px;min-height:36px;padding:6px 12px}
.vb-menu button[aria-checked="true"]{background:var(--vb-sel);color:var(--vb-onsel)}
.vb-menu small{font:500 12px/1 system-ui,-apple-system,sans-serif;opacity:.7}
/* The block's context menu, at the pointer, with each action's key. */
.vb-ctx{position:fixed;z-index:2147483647;min-width:250px}
/* A card of the picked block's list: its bar on its top edge, a «+» after
   it, and while dragged a line where it lands. */
.vb-item-hot{outline:1px dashed rgb(26 115 232 / .8);outline-offset:2px}
.vb-item-busy{opacity:.45;transition:opacity .15s}
.vb-ibar{position:fixed;z-index:2147483645;display:none;align-items:center;gap:2px;height:30px;padding:0 3px 0 8px;
  border-radius:8px;box-shadow:0 2px 6px rgb(0 0 0 / .3);font:700 11px/1 system-ui,-apple-system,sans-serif;white-space:nowrap}
.vb-ibar b{max-width:150px;overflow:hidden;text-overflow:ellipsis;margin-right:4px;cursor:grab;user-select:none;touch-action:none}
.vb-ibar b::before{content:"⠿";margin-right:5px;opacity:.6;font-weight:400}
.vb-ibar button{all:unset;display:grid;place-items:center;width:26px;height:26px;border-radius:6px;cursor:pointer}
.vb-ibar button:hover,.vb-ibar button:focus-visible{background:rgb(0 0 0 / .1)}
.vb-ibar button[disabled]{opacity:.35;cursor:default;background:none}
.vb-ibar.vb-across [data-item=prev] svg,.vb-ibar.vb-across [data-item=next] svg{transform:rotate(-90deg)}
.vb-icopy{position:fixed!important;z-index:2147483646;margin:0!important;pointer-events:none;transform-origin:0 0;
  opacity:.94;box-shadow:0 18px 40px rgb(15 27 42 / .35);border-radius:6px;overflow:hidden}
.vb-item-moving{opacity:.35}
.vb-ibar svg{width:16px;height:16px;fill:currentColor}
.vb-iadd{all:unset;position:fixed;z-index:2147483645;display:none;place-items:center;width:24px;height:24px;margin:-12px 0 0 -12px;
  border-radius:50%;box-shadow:0 1px 4px rgb(0 0 0 / .3);cursor:pointer;font:700 16px/1 system-ui,-apple-system,sans-serif}
.vb-iline{position:fixed;z-index:2147483647;display:none;border-radius:2px;pointer-events:none}
.vb-ctx>i{height:1px;margin:4px 6px;background:var(--vb-line)}
.vb-ctx>button[disabled]{opacity:.4;cursor:default;background:none}
.vb-ctx>button.vb-danger{color:var(--vb-danger,#b3261e)}
.vb-menu .vb-row{display:inline-flex;align-items:center;gap:10px}
.vb-menu p{margin:6px 6px 2px;padding-top:8px;border-top:1px solid var(--vb-line);font:500 12px/1.3 system-ui,-apple-system,sans-serif;opacity:.75}
.vb-menu p.vb-cur{margin:4px 8px 6px;padding:0;border:0;max-width:280px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.vb-swatches{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:6px;padding:6px 2px}
.vb-swatches>button{flex-direction:column;gap:6px;padding:4px 0;font:500 11px/1.2 system-ui,-apple-system,sans-serif}
.vb-swatches>button[aria-checked="true"]{background:none;color:inherit}
.vb-swatches span{width:32px;height:32px;border-radius:50%;box-shadow:inset 0 0 0 1px rgb(0 0 0 / .18)}
.vb-swatches>button[aria-checked="true"] span{box-shadow:0 0 0 2px var(--vb-s),0 0 0 4px var(--vb-acc)}
.vb-card{position:absolute;z-index:5;width:300px;padding:14px;border-radius:12px;box-shadow:0 14px 34px rgb(15 27 42 / .3)}
.vb-card>p{margin:0 0 6px;font:700 11px/1.2 system-ui,-apple-system,sans-serif;letter-spacing:.08em;text-transform:uppercase;opacity:.7}
.vb-card>p~p{margin-top:14px}
/* The destination is a row the card's width (over its buttons' reset). */
.vb-card .vb-dest{width:100%;justify-content:flex-start;gap:10px;height:42px;padding:0 12px;
  border:1px solid var(--vb-line);font-size:14px}
.vb-card .vb-dest span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.vb-seg{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:4px;padding:3px;border-radius:9px;
  background:color-mix(in srgb,var(--vb-on) 7%,transparent)}
.vb-seg button{height:32px;border-radius:7px}
.vb-seg button[aria-checked="true"]{background:var(--vb-s);box-shadow:0 1px 3px rgb(15 27 42 / .25)}
.vb-card-end{display:flex;justify-content:flex-end;gap:8px;margin-top:16px}
.vb-card-end button{height:30px;padding:0 12px}
.vb-path{position:absolute;right:8px;top:8px;z-index:4;display:none;flex-direction:column;align-items:flex-end;gap:6px;
  pointer-events:none}
.vb-mark.vb-writing .vb-path{display:flex}
/* On a phone the path sits over the bar along the window's bottom: at the
   block's top it covered the words of the block (2026-12-10). */
@media (max-width:599px){.vb-path{position:fixed;left:8px;right:auto;top:auto!important;bottom:68px;align-items:flex-start}}
.vb-path nav{display:flex;align-items:center;gap:6px;height:36px;padding:0 12px;border-radius:10px;
  box-shadow:0 6px 18px rgb(15 27 42 / .22);opacity:1}
.vb-path nav span{opacity:.72}.vb-path nav .vb-here{opacity:1;font-weight:700}
.vb-path svg{opacity:.5}
.vb-path small,.vb-tag{padding:3px 8px;border-radius:6px;background:rgb(15 27 42 / .86);color:#fff;
  font:500 12px/1.2 system-ui,-apple-system,sans-serif}
.vb-path kbd{margin-right:6px;padding:0 5px;border-radius:4px;border:1px solid #8a95a3;font:600 11px/1.4 inherit}
.vb-tag{position:fixed;z-index:2147483646;display:none;padding:2px 7px;border-radius:4px;font-weight:600;
  font-size:11px;pointer-events:none;white-space:nowrap}
.vb-sizing,.vb-sizing *{cursor:ns-resize!important;user-select:none!important}
.vb-sizing.vb-sizing-x,.vb-sizing.vb-sizing-x *{cursor:ew-resize!important}
/* A photo being worked: outlined; its framing dragged over it, the photo
   following the pointer; a file over it says it replaces it. */
.vb-photo-on,.vb-photo-on img{outline:2px solid #1a73e8;outline-offset:-2px}
.vb-pan{position:absolute;z-index:3;pointer-events:auto;cursor:grab;touch-action:none;
  box-shadow:inset 0 0 0 2px var(--vb-acc,#0b57d0)}
.vb-pan .vb-chip{left:50%;transform:translateX(-50%);cursor:grab}
.vb-panning,.vb-panning *{cursor:grabbing!important;user-select:none!important}
.vb-dropzone{position:fixed;z-index:2147483646;display:none;place-items:center;pointer-events:none;box-sizing:border-box;
  border:2px dashed #1a73e8;background:rgb(26 115 232 / .2)}
.vb-dropzone b,.vb-flash{padding:8px 14px;border-radius:10px;background:#1a73e8;color:#fff;
  font:700 13px/1.2 system-ui,-apple-system,sans-serif;white-space:nowrap}
.vb-flash{position:fixed;z-index:2147483646;transform:translateX(-50%);pointer-events:none;background:#b3261e}
.vb-uploading img,img.vb-uploading{opacity:.55;transition:opacity .2s}
.vb-card.vb-alt{width:320px}
.vb-input{box-sizing:border-box;width:100%;height:40px;padding:0 12px;border-radius:8px;border:1px solid var(--vb-line);
  background:transparent;color:inherit;font:500 14px/1.2 system-ui,-apple-system,sans-serif}
.vb-input:focus{outline:2px solid var(--vb-acc,#0b57d0);outline-offset:1px}
.vb-card.vb-up{position:fixed;left:8px!important;right:8px;top:auto!important;bottom:68px;width:auto}
[data-vb-touch],.vb-grip,.vb-rot,.vb-edge,.vb-pad,.vb-gap,.vb-wid,.vb-chip,.vb-bar b[data-grip]{touch-action:none}
@media (pointer:coarse){
/* A finger's 48: the toolbar, its menus and the button's card. */
.vb-fmt.vb-docked>button,.vb-fmt.vb-docked .vb-ends>button,.vb-menu>button,.vb-card button,.vb-seg button{min-height:48px}
.vb-fmt.vb-docked>button,.vb-fmt.vb-docked .vb-ends>button{min-width:48px}
.vb-bar.vb-docked button{width:48px;height:48px}
.vb-ibar{height:48px}.vb-ibar button{width:44px;height:44px}
.vb-iadd{width:40px;height:40px;margin:-20px 0 0 -20px}
.vb-pan .vb-chip::before{content:none}
.vb-input{height:48px}
.vb-grip::before,.vb-rot::before,.vb-chip::before{content:"";position:absolute;inset:-12px}
/* A finger's target is 48 px: the edge, the «+» and the chips. */
.vb-edge{bottom:-24px;height:48px}.vb-edge::after{top:23px}
.vb-wid{width:16px;height:56px;margin:-28px 0 0 -8px}.vb-wid::before{inset:-4px -16px}
.vb-edge .vb-chip{top:12px}
.vb-add{width:40px;height:40px;font-size:22px}
.vb-add::before{content:"";position:absolute;inset:-4px}
.vb-chip{height:32px;padding:0 12px;font-size:12px}
.vb-grip{width:18px;height:18px;right:-10px;bottom:-10px}
.vb-rot{width:30px;height:30px;margin-left:-15px;top:-42px}
.vb-rot::after{top:29px;height:12px}
.vb-angle{top:-72px}
}
.draft-missing{display:grid;place-items:center;gap:4px;min-height:160px;margin:0;padding:24px;
  border:1px dashed #9aa0a6;border-radius:8px;background:repeating-linear-gradient(135deg,#f8f9fa 0 12px,#f1f3f4 12px 24px);
  color:#5f6368;font:400 14px/1.4 var(--body,system-ui);text-align:center}
.draft-missing p{margin:0;max-width:52ch}
.draft-missing-t{font-weight:700;color:#3c4043}
''';

/// A click picks the part under it and goes nowhere: the editor hears it
/// through the web view's handler (`vbDraftPick`) or, in the ERP on the
/// web, a message to the page that holds the frame. The editor marks its
/// selection with `vbDraftPicked(id, info, show)`: `info.bar` says which of
/// the block bar's buttons apply (a press, or one of the seams' «Agregar
/// aquí», goes back as `vbDraftAction`), and `show` brings a selection made
/// outside the page into sight. The pointer's part is marked as it passes
/// (`vbDraftHover` where the page sees no pointer), both following the page
/// as it scrolls or changes size.
const _draftScript = r'''
(function () {
  function send(name, args, message) {
    var host = window.flutter_inappwebview;
    if (host && host.callHandler) { host.callHandler.apply(host, [name].concat(args)); return; }
    if (window.parent && window.parent !== window) {
      message.nonce = window.vbDraftNonce || null;
      window.parent.postMessage(message, '*');
    }
  }
  var ICONS = {"up":"M12.984 18.984L12.984 7.828L17.859 12.703C18.281 13.078 18.891 13.078 19.312 12.703C19.688 12.328 19.688 11.672 19.312 11.297L12.703 4.688C12.328 4.312 11.672 4.312 11.297 4.688L4.688 11.297C4.312 11.672 4.312 12.328 4.688 12.703C5.109 13.078 5.719 13.078 6.094 12.703L11.016 7.828L11.016 18.984C11.016 19.547 11.438 20.016 12 20.016C12.562 20.016 12.984 19.547 12.984 18.984z","down":"M11.016 5.016L11.016 16.172L6.141 11.297C5.719 10.922 5.109 10.922 4.688 11.297C4.312 11.672 4.312 12.328 4.688 12.703L11.297 19.312C11.672 19.688 12.328 19.688 12.703 19.312L19.312 12.703C19.688 12.328 19.688 11.672 19.312 11.297C18.891 10.922 18.281 10.922 17.859 11.297L12.984 16.172L12.984 5.016C12.984 4.453 12.562 3.984 12 3.984C11.438 3.984 11.016 4.453 11.016 5.016z","show":"M12 6C15.797 6 19.172 8.109 20.812 11.484C19.172 14.859 15.797 17.016 12 17.016C8.203 17.016 4.828 14.859 3.188 11.484C4.828 8.109 8.203 6 12 6zM12 3.984C6.984 3.984 2.719 7.125 0.984 11.484C2.719 15.891 6.984 18.984 12 18.984C17.016 18.984 21.281 15.891 23.016 11.484C21.281 7.125 17.016 3.984 12 3.984zM12 9C13.359 9 14.484 10.125 14.484 11.484C14.484 12.891 13.359 14.016 12 14.016C10.641 14.016 9.516 12.891 9.516 11.484C9.516 10.125 10.641 9 12 9zM12 6.984C9.516 6.984 7.5 9 7.5 11.484C7.5 13.969 9.516 15.984 12 15.984C14.484 15.984 16.5 13.969 16.5 11.484C16.5 9 14.484 6.984 12 6.984z","hide":"M12 6C15.797 6 19.172 8.109 20.812 11.484C20.25 12.703 19.406 13.781 18.422 14.625L19.828 16.031C21.188 14.812 22.312 13.266 23.016 11.484C21.281 7.125 17.016 3.984 12 3.984C10.734 3.984 9.516 4.219 8.344 4.547L10.031 6.234C10.641 6.094 11.297 6 12 6zM10.922 7.125L12.984 9.188C13.547 9.469 14.016 9.938 14.297 10.5L16.359 12.562C16.453 12.234 16.5 11.859 16.5 11.484C16.5 9 14.484 6.984 12 6.984C11.625 6.984 11.297 7.031 10.922 7.125zM2.016 3.891L4.688 6.562C3.047 7.828 1.781 9.516 0.984 11.484C2.719 15.891 6.984 18.984 12 18.984C13.5 18.984 15 18.703 16.312 18.188L19.734 21.609L21.141 20.203L3.422 2.438L2.016 3.891zM9.516 11.391L12.141 13.969C12.094 13.969 12.047 14.016 12 14.016C10.641 14.016 9.516 12.891 9.516 11.484C9.516 11.438 9.516 11.438 9.516 11.391zM6.094 7.969L7.875 9.703C7.641 10.266 7.5 10.875 7.5 11.484C7.5 13.969 9.516 15.984 12 15.984C12.609 15.984 13.219 15.891 13.781 15.656L14.766 16.641C13.875 16.875 12.938 17.016 12 17.016C8.203 17.016 4.828 14.859 3.188 11.484C3.891 10.078 4.922 8.906 6.094 7.969z","duplicate":"M18 2.016L9 2.016C7.922 2.016 6.984 2.906 6.984 3.984L6.984 15.984C6.984 17.109 7.922 18 9 18L18 18C19.078 18 20.016 17.109 20.016 15.984L20.016 3.984C20.016 2.906 19.078 2.016 18 2.016zM18 15.984L9 15.984L9 3.984L18 3.984L18 15.984zM3 15L3 12.984L5.016 12.984L5.016 15L3 15zM3 9.516L5.016 9.516L5.016 11.484L3 11.484L3 9.516zM9.984 20.016L12 20.016L12 21.984L9.984 21.984L9.984 20.016zM3 18.516L3 16.5L5.016 16.5L5.016 18.516L3 18.516zM5.016 21.984C3.891 21.984 3 21.094 3 20.016L5.016 20.016L5.016 21.984zM8.484 21.984L6.516 21.984L6.516 20.016L8.484 20.016L8.484 21.984zM13.5 21.984L13.5 20.016L15.516 20.016C15.516 21.094 14.578 21.984 13.5 21.984zM5.016 6L5.016 8.016L3 8.016C3 6.891 3.891 6 5.016 6z","copy":"M15 20.016L5.016 20.016L5.016 6.984C5.016 6.469 4.547 6 3.984 6C3.469 6 3 6.469 3 6.984L3 20.016C3 21.094 3.891 21.984 5.016 21.984L15 21.984C15.562 21.984 15.984 21.562 15.984 21C15.984 20.438 15.562 20.016 15 20.016zM20.016 15.984L20.016 3.984C20.016 2.906 19.078 2.016 18 2.016L9 2.016C7.922 2.016 6.984 2.906 6.984 3.984L6.984 15.984C6.984 17.109 7.922 18 9 18L18 18C19.078 18 20.016 17.109 20.016 15.984zM18 15.984L9 15.984L9 3.984L18 3.984L18 15.984z","remove":"M6 18.984C6 20.109 6.891 21 8.016 21L15.984 21C17.109 21 18 20.109 18 18.984L18 9C18 7.922 17.109 6.984 15.984 6.984L8.016 6.984C6.891 6.984 6 7.922 6 9L6 18.984zM9 9L15 9C15.562 9 15.984 9.469 15.984 9.984L15.984 18C15.984 18.562 15.562 18.984 15 18.984L9 18.984C8.438 18.984 8.016 18.562 8.016 18L8.016 9.984C8.016 9.469 8.438 9 9 9zM15.516 3.984L14.812 3.281C14.625 3.094 14.344 3 14.109 3L9.891 3C9.656 3 9.375 3.094 9.188 3.281L8.484 3.984L6 3.984C5.438 3.984 5.016 4.453 5.016 5.016C5.016 5.531 5.438 6 6 6L18 6C18.562 6 18.984 5.531 18.984 5.016C18.984 4.453 18.562 3.984 18 3.984L15.516 3.984z"};
  // The bar of the picked block, as the canvas draws it (`BlockActionBar`):
  // the editor says which buttons apply and in which colours.
  function drawBar() {
    [].forEach.call(pick.el.querySelectorAll('.vb-bar,.vb-add,.vb-edge,.vb-pad,.vb-gap,.vb-wid,.vb-wbox,.vb-wghost,.vb-bmenu'), function (old) { old.remove(); });
    pick.el.classList.remove('vb-has-bar');
    var b = meta && meta.bar;
    if (!b || !pick.target) return;
    var bar = document.createElement('div');
    bar.className = 'vb-bar';
    bar.setAttribute('role', 'toolbar');
    bar.style.background = meta.fill || '#d3e3fd';
    bar.style.color = meta.onFill || '#041e49';
    var name = document.createElement('b');
    name.textContent = pick.target.getAttribute('data-block-label') || '';
    // A block of the page moves by dragging its name.
    if (pick.target.classList.contains('blk')) {
      name.setAttribute('data-grip', '');
      name.title = 'Arrastra para mover el bloque';
      name.addEventListener('pointerdown', startMoving);
    }
    bar.appendChild(name);
    function button(action, title, icon, danger) {
      var x = document.createElement('button');
      x.type = 'button';
      x.title = title;
      x.setAttribute('aria-label', title);
      x.setAttribute('data-action', action);
      x.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="' + ICONS[icon] + '"/></svg>';
      if (danger) x.style.color = meta.danger || '#b3261e';
      bar.appendChild(x);
    }
    if (!b.first) button('up', 'Subir', 'up');
    if (!b.last) button('down', 'Bajar', 'down');
    // «Fondo» and «Posición» (`info.fondo`, `info.position`): menus of the
    // panel's own fields.
    function menuButton(name, words, mark) {
      var x = document.createElement('button');
      x.type = 'button';
      x.className = 'vb-txt';
      x.setAttribute('data-bmenu', name);
      x.setAttribute('aria-haspopup', 'dialog');
      x.innerHTML = mark + words + '<svg class="vb-chev" viewBox="0 0 24 24" aria-hidden="true">' + PATHS.chev + '</svg>';
      bar.appendChild(x);
    }
    var fondo = fondoNow();
    if (fondo) {
      var tone = (fondo.tones || []).filter(function (t) { return t.value === fondo.tone; })[0];
      menuButton('fondo', 'Fondo', tone ? '<i style="background:' + tone.color + '"></i>'
        : '<svg viewBox="0 0 24 24" aria-hidden="true">' + PATHS.photo + '</svg>');
    }
    if (meta.position) menuButton('position', 'Posición', '<svg viewBox="0 0 24 24" aria-hidden="true">' + PATHS.place + '</svg>');
    button('visibility', b.visible ? 'Ocultar' : 'Mostrar', b.visible ? 'show' : 'hide');
    button('duplicate', 'Duplicar', 'duplicate');
    if (b.copy) button('copy', 'Copiar para otra página', 'copy');
    button('delete', 'Eliminar', 'remove', true);
    pick.el.appendChild(bar);
    pick.el.classList.add('vb-has-bar');
    drawHandles();
    // «+» on the block's two seams, as the canvas's markers.
    ['before', 'after'].forEach(function (side) {
      var add = document.createElement('button');
      var label = side === 'before' ? 'Agregar una sección arriba' : 'Agregar una sección abajo';
      add.type = 'button';
      add.className = 'vb-add vb-' + side;
      add.setAttribute('data-action', 'insert-' + side);
      add.setAttribute('aria-label', label);
      add.title = label;
      add.style.background = meta.accent || '#0b57d0';
      add.style.color = meta.onAccent || '#fff';
      add.textContent = '+';
      pick.el.appendChild(add);
    });
  }
  // The picked block's handles (`info.height`, `info.padding`, `info.gap`
  // of vbDraftPicked): its height on its bottom edge, its top and bottom
  // padding striped, the space after it on its seam below. Each says what
  // it holds and where a drag writes («Común», or only this size).
  function drawHandles() {
    var accent = meta.accent || 'rgb(11 87 208 / 1)';
    var rgb = /rgb\((\d+) (\d+) (\d+)/.exec(accent);
    pick.el.style.setProperty('--vb-acc', accent);
    pick.el.style.setProperty('--vb-hatch', rgb ? 'rgb(' + rgb[1] + ' ' + rgb[2] + ' ' + rgb[3] + ' / .3)' : 'rgb(11 87 208 / .3)');
    function chip() {
      var c = document.createElement('span');
      c.className = 'vb-chip';
      c.style.background = meta.fill || '#d3e3fd';
      c.style.color = meta.onFill || '#041e49';
      return c;
    }
    function handle(cls, label, title, kind, side) {
      var el = document.createElement('div');
      el.className = cls;
      el.setAttribute('role', 'slider');
      el.setAttribute('aria-label', label);
      el.title = title;
      if (side) el.setAttribute('data-side', side);
      el.appendChild(chip());
      el.addEventListener('pointerdown', function (event) { startDrag(event, kind, side); });
      el.addEventListener('dblclick', function (event) {
        event.preventDefault();
        event.stopPropagation();
        resetDrag(kind, event.altKey && side ? 'both' : side);
      });
      pick.el.appendChild(el);
    }
    var keys = /Mac|iP/.test(navigator.platform) ? '⌥' : 'Alt';
    if (meta.padding) {
      var back = meta.padding.only ? 'como en todos los tamaños' : 'el de por defecto';
      handle('vb-pad', 'Relleno de arriba',
        'Arrastra para cambiar el relleno de arriba. ' + keys + ': arriba y abajo juntos; Mayús: de a 1 px; doble clic: ' + back,
        'padding', 'top');
      handle('vb-pad', 'Relleno de abajo',
        'Arrastra para cambiar el relleno de abajo. ' + keys + ': arriba y abajo juntos; Mayús: de a 1 px; doble clic: ' + back,
        'padding', 'bottom');
    }
    if (meta.gap) {
      handle('vb-gap', 'Separación con el bloque de abajo',
        'Arrastra para cambiar la separación con el bloque de abajo; Mayús: de a 1 px; doble clic: la del tema',
        'gap', null);
    }
    if (meta.height) {
      handle('vb-edge', 'Alto del bloque',
        'Arrastra para cambiar el alto. Mayús: sin imanes; Esc: como estaba; doble clic: automático',
        'height', null);
    }
    // The Text's sides (`info.width`), dragged together: the text stays
    // centered, as the server draws its «Ancho máximo».
    if (meta.width && widthOf(pick.target)) {
      var box = document.createElement('div');
      box.className = 'vb-wbox';
      pick.el.appendChild(box);
      var ghost = document.createElement('div');
      ghost.className = 'vb-wghost';
      ghost.appendChild(document.createElement('b'));
      pick.el.appendChild(ghost);
      var tip = 'Arrastra para cambiar el ancho; el texto sigue centrado. Mayús: sin imanes; Esc: como estaba; doble clic: ' +
        widthBack();
      handle('vb-wid', 'Ancho del texto, lado izquierdo', tip, 'width', 'left');
      handle('vb-wid', 'Ancho del texto, lado derecho', tip, 'width', 'right');
      [].forEach.call(pick.el.querySelectorAll('.vb-wid'), function (pill) {
        pill.setAttribute('aria-valuemin', String(meta.width.min || 200));
        pill.setAttribute('aria-valuemax', String(meta.width.max || 1200));
      });
    }
  }
  // The element whose width is the picked block's «Ancho máximo»
  // (`data-vb-width`), where it shows.
  function widthOf(el) {
    var w = el && el.querySelector('[data-vb-width]');
    return w && w.getClientRects().length ? w : null;
  }
  // What a double click on the Text's sides gives back: every size's width
  // where this size has its own, the width a new Text takes otherwise.
  function widthBack() {
    if (meta.width.only) return 'como en todos los tamaños';
    return meta.width['default'] == null ? 'sin máximo' : Math.round(meta.width['default']) + ' px';
  }
  var meta = null;
  function tell(id) {
    send('vbDraftPick', [id], { type: 'vb-draft-pick', id: id });
  }
  function mark(picked) {
    var el = document.createElement('div');
    el.className = picked ? 'vb-mark vb-picked' : 'vb-mark';
    el.appendChild(document.createElement('span'));
    document.body.appendChild(el);
    return { el: el, target: null };
  }
  var hover = mark(false), pick = mark(true), pickedId = null;
  // The canvas layer picked in the panel (`info.layer` of vbDraftPicked:
  // its slide, or -1 for a canvas block's own, and its id), marked where it
  // shows.
  var layerPick = mark(true), layerSel = null;
  layerPick.el.classList.add('vb-layer');
  var layerGrip = document.createElement('i');
  layerGrip.className = 'vb-grip';
  layerGrip.title = 'Arrastra para cambiar el tamaño';
  layerPick.el.appendChild(layerGrip);
  // Its rotation handle above it, as the canvas's (Shift snaps to 15°).
  var layerTurn = document.createElement('i');
  layerTurn.className = 'vb-rot';
  layerTurn.title = 'Arrastra para girar. Mayús ajusta a 15 grados.';
  layerTurn.innerHTML = '<svg viewBox="0 0 24 24"><path d="M20 12a8 8 0 1 1-2.34-5.66"/><path d="M20 4v4.5h-4.5"/></svg>';
  layerPick.el.appendChild(layerTurn);
  var layerAngle = document.createElement('b');
  layerAngle.className = 'vb-angle';
  layerPick.el.appendChild(layerAngle);
  // A layer's turn in degrees, as its style says (`rotate`).
  function turnOf(el) { return parseFloat(el.style.getPropertyValue('rotate')) || 0; }
  function shownLayer() {
    if (!layerSel || !pick.target) return null;
    var slide = layerSel.slide < 0 ? 'root' : String(layerSel.slide);
    var found = null;
    [].some.call(pick.target.querySelectorAll('[data-canvas-slide]'), function (c) {
      if (c.getAttribute('data-canvas-slide') !== slide) return false;
      [].some.call(c.querySelectorAll('[data-layer]'), function (el) {
        if (el.getAttribute('data-layer') !== layerSel.id || !el.getClientRects().length) return false;
        found = el;
        return true;
      });
      return !!found;
    });
    return found;
  }
  function place(m) {
    var t = m.target;
    if (!t || !t.isConnected) { m.el.classList.remove('vb-on'); return; }
    var r = t.getBoundingClientRect();
    if (m === layerPick && t.offsetParent) {
      // The layer's own frame, turned with it: a turned layer's bounds
      // are not where its handles go.
      var o = t.offsetParent.getBoundingClientRect();
      r = { left: o.left + t.offsetLeft, top: o.top + t.offsetTop, width: t.offsetWidth, height: t.offsetHeight };
      r.bottom = r.top + r.height;
      var turn = turnOf(t);
      m.el.style.rotate = turn ? turn + 'deg' : '';
    }
    if (r.width === 0 && r.height === 0) { m.el.classList.remove('vb-on'); return; }
    var s = m.el.style;
    s.left = r.left + 'px'; s.top = r.top + 'px';
    s.width = r.width + 'px'; s.height = r.height + 'px';
    m.el.firstChild.textContent = t.getAttribute('data-block-label') || '';
    m.el.firstChild.style.display = m.el.firstChild.textContent ? '' : 'none';
    m.el.classList.toggle('vb-inside', r.top < 24);
    m.el.classList.add('vb-on');
    var tools = m.el.querySelector('.vb-fmt:not(.vb-pbar)');
    if (tools && edit && edit.on) {
      // Above the text being written, or below it when the header (or the
      // block's top) leaves no room; along the window's bottom where it
      // does not fit across (a phone).
      tools.classList.remove('vb-docked');
      if (tools.scrollWidth > innerWidth - 16) {
        tools.classList.add('vb-docked');
        tools.style.left = '';
        tools.style.top = '';
      } else {
        var t = edit.el.getBoundingClientRect();
        var room = Math.max(0, cover() - r.top) + 4;
        var y = t.top - r.top - tools.offsetHeight - 10;
        if (y < room) y = t.bottom - r.top + 10;
        tools.style.top = y + 'px';
        tools.style.left = Math.max(8, Math.min(t.left, innerWidth - tools.offsetWidth - 8)) - r.left + 'px';
      }
      placeMenu();
    }
    var card = m.el.querySelector('.vb-card');
    if (card && btn && btn.on) {
      // Beside the button: under it, or over it when the window has no
      // room below.
      var c = btn.el.getBoundingClientRect();
      var below = c.bottom + 10;
      var cy = below + card.offsetHeight > innerHeight - 8 && c.top - card.offsetHeight - 10 > cover() + 4
        ? c.top - card.offsetHeight - 10 : below;
      card.style.top = (cy - r.top) + 'px';
      card.style.left = (Math.max(8, Math.min(c.left, innerWidth - card.offsetWidth - 8)) - r.left) + 'px';
    }
    if (m === pick) layoutHandles(r);
    if (m === pick && pic && pic.on) placePhoto(r);
    var bar = m.el.querySelector('.vb-bar');
    if (bar) {
      // In sight while the block is: below the header that stays on top
      // (sticky, or fixed over the home's first block), inside the block,
      // and under the «+» of its upper seam; along the window's bottom on
      // a phone, where inside the block it covers its words.
      bar.classList.toggle('vb-docked', innerWidth < 600);
      var hidden = Math.max(0, cover() - r.top);
      var add = m.el.querySelector('.vb-add.vb-before');
      if (add) add.style.top = (hidden ? hidden + 18 : 0) + 'px';
      var top = hidden ? hidden + 40 : 22;
      bar.style.top = Math.min(top, Math.max(8, r.height - 52)) + 'px';
      var path = m.el.querySelector('.vb-path');
      if (path) path.style.top = Math.max(8, hidden + 8) + 'px';
    }
  }
  // The photo's bar over its top where it is tall (a background), above it
  // where it is not, along the window's bottom where it does not fit
  // across; its framing layer over it; its description card under the bar.
  function placePhoto(r) {
    if (!pic.el.isConnected) return;
    var pr = (pic.img || pic.el).getBoundingClientRect();
    var bar = pick.el.querySelector('.vb-pbar');
    if (bar) {
      bar.classList.remove('vb-docked');
      if (innerWidth < 600 || bar.scrollWidth > innerWidth - 16) {
        bar.classList.add('vb-docked');
        bar.style.left = '';
        bar.style.top = '';
      } else {
        var inside = pr.height > bar.offsetHeight * 3;
        var y = inside ? Math.max(pr.top, cover()) + 12 : pr.top - bar.offsetHeight - 10;
        if (!inside && y < cover() + 4) y = pr.bottom + 10;
        bar.style.top = (y - r.top) + 'px';
        bar.style.left = (Math.max(8, Math.min(pr.left + (inside ? 12 : 0), innerWidth - bar.offsetWidth - 8)) - r.left) + 'px';
      }
    }
    var pan = pick.el.querySelector('.vb-pan');
    if (pan) {
      pan.style.left = (pr.left - r.left) + 'px';
      pan.style.top = (pr.top - r.top) + 'px';
      pan.style.width = pr.width + 'px';
      pan.style.height = pr.height + 'px';
      // Its figure at the bottom of what shows of the photo, clear of the
      // header and of a bar along the window's bottom.
      var low = Math.min(pr.bottom, innerHeight - (bar && bar.classList.contains('vb-docked') ? 68 : 8));
      pan.firstChild.style.top = Math.max(Math.max(pr.top, cover()) - pr.top + 12, low - pr.top - 40) + 'px';
    }
    var card = pick.el.querySelector('.vb-card.vb-alt');
    if (card) {
      var docked = !bar || bar.classList.contains('vb-docked');
      card.classList.toggle('vb-up', docked);
      if (!docked) {
        var b = bar.getBoundingClientRect();
        card.style.top = (b.bottom + 8 - r.top) + 'px';
        card.style.left = (Math.max(8, Math.min(b.left, innerWidth - card.offsetWidth - 8)) - r.left) + 'px';
      }
    }
  }
  // How much of the window the header that stays on top (sticky, or fixed
  // over the home's first block) covers.
  function cover() {
    var header = document.querySelector('header.top');
    var position = header ? getComputedStyle(header).position : '';
    return position === 'sticky' || position === 'fixed'
      ? Math.max(0, header.getBoundingClientRect().bottom) : 0;
  }
  // A part picked from the panel (or just added) out of sight comes under
  // the header, as the canvas scrolls to its selection.
  function bring(el) {
    var r = el.getBoundingClientRect(), top = cover();
    if (r.bottom > top + 48 && r.top < innerHeight - 48) return;
    window.scrollBy({ top: r.top - top - 24, behavior: 'smooth' });
  }
  function part(node) {
    return node && node.closest ? node.closest('[data-block-id]') : null;
  }
  // The part drawn with [id]: a block drawn once per band (a phone copy
  // and a wide one, `data-bands`) is marked where it shows.
  function shown(id) {
    var first = null, seen = null;
    [].some.call(document.querySelectorAll('[data-block-id]'), function (el) {
      if (el.getAttribute('data-block-id') !== id) return false;
      first = first || el;
      if (el.getClientRects().length) seen = el;
      return !!seen;
    });
    return seen || first;
  }
  function refresh() {
    // A hidden block that starts under the header laid over the page's
    // first block (the home's; a guide's opening carousel, at the widths it
    // floats) names itself below it (each band's copy, as drawn).
    var head = document.querySelector('header.top.over,header.top.over-b');
    var headHeight = head && getComputedStyle(head).position === 'fixed'
      ? head.offsetHeight : 0;
    // A slide out of its dates (`.car-when`, R-42) names itself the same
    // way: the variable is set on its block and inherited.
    [].forEach.call(document.querySelectorAll('[data-hidden],.car-when'), function (el) {
      var b = el.classList.contains('car-when') ? el.closest('.blk') : el;
      if (!b || !b.getClientRects().length) return;
      var top = b.getBoundingClientRect().top + scrollY;
      b.style.setProperty('--vb-badge', Math.max(8, headHeight - top + 8) + 'px');
    });
    // The window changed band: the picked part shows in its other copy.
    if (pickedId && !edit && pick.target && !pick.target.getClientRects().length) {
      var other = shown(pickedId);
      if (other !== pick.target) { pick.target = other; drawBar(); }
    }
    place(pick);
    document.documentElement.classList.toggle('vb-room',
      pick.el.classList.contains('vb-on') && !!pick.el.querySelector('.vb-bar.vb-docked,.vb-fmt.vb-docked'));
    var held = edit ? null : shownLayer();
    // The picked layer keeps a finger's drag for itself; the rest of the
    // page still scrolls under one.
    if (layerPick.target !== held) {
      if (layerPick.target) layerPick.target.removeAttribute('data-vb-touch');
      if (held) held.setAttribute('data-vb-touch', '');
    }
    layerPick.target = held;
    place(layerPick);
    if (hover.target && hover.target === pick.target) hover.el.classList.remove('vb-on');
    else place(hover);
    placeTag();
    placeCard();
  }
  var queued = false;
  function soon() {
    if (queued) return;
    queued = true;
    requestAnimationFrame(function () { queued = false; refresh(); });
  }
  // The click that ends a drag (a move, a height) picks nothing.
  var dragged = 0;
  document.addEventListener('click', function (event) {
    if (Date.now() - dragged < 500) {
      dragged = 0;
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    // The picked carousel's arrows and dots move it, as on the store.
    var turn = event.target.closest &&
      event.target.closest('[data-car-prev],[data-car-next],[data-car-go]');
    if (turn && pick.target && part(turn) === pick.target && !edit) return;
    event.preventDefault();
    event.stopPropagation();
    // Inside the text being written (or the key press a summary turns into
    // a click): the caret moves, nothing is picked.
    if (edit && (edit.el.contains(event.target) ||
        (event.target.tagName === 'SUMMARY' && event.target.contains(edit.el)))) return;
    if (btn && btn.on && btn.label.contains(event.target)) return;
    var near = function (selector) { return event.target.closest && event.target.closest(selector); };
    var cardButton = near('.vb-ibar [data-item],.vb-iadd');
    if (cardButton) {
      if (card && !cardButton.disabled) {
        var act = cardButton.getAttribute('data-item');
        if (act === 'prev' || act === 'next') {
          var row = siblingsOf(card), here = row.indexOf(card);
          var past = row[act === 'prev' ? here - 1 : here + 1];
          if (past) cardAct(card, 'move', { index: storedOf(past), side: act === 'prev' ? 'before' : 'after' });
        } else {
          cardAct(card, act);
        }
      }
      return;
    }
    if (near('.vb-ibar')) return;
    var row = near('.vb-ctx [data-ctx]');
    if (row) {
      if (!row.disabled) blockAct(row.closest('.vb-ctx').getAttribute('data-id'), row.getAttribute('data-ctx'));
      closeCtx();
      return;
    }
    if (near('.vb-ctx')) return;
    var bmenu = near('.vb-bar [data-bmenu]');
    if (bmenu) { openBlockMenu(bmenu.getAttribute('data-bmenu'), bmenu); return; }
    var choiceOf = near('.vb-bmenu [data-tone],.vb-bmenu [data-pos],.vb-bmenu [data-bphoto]');
    if (choiceOf) { blockMenuChoice(choiceOf); return; }
    if (near('.vb-bmenu')) return;
    closeBlockMenu();
    var photoAct = near('.vb-pbar [data-photo],.vb-card [data-photo]');
    if (photoAct) { photoAction(photoAct.getAttribute('data-photo')); return; }
    var end = near('.vb-fmt [data-end]');
    if (end) { done(end.getAttribute('data-end') === 'keep'); return; }
    var format = near('.vb-fmt [data-fmt]');
    if (format) { toggle(format.getAttribute('data-fmt')); return; }
    var menu = near('.vb-fmt [data-menu]');
    if (menu) { openMenu(menu.getAttribute('data-menu'), menu); return; }
    var set = near('.vb-menu [data-set]');
    if (set) { chosen(set.getAttribute('data-set'), set.getAttribute('data-value')); return; }
    if (near('.vb-menu [data-ask]')) { askLink(); return; }
    var choice = near('.vb-card [data-btn]');
    if (choice) {
      var what = choice.getAttribute('data-btn');
      if (what === 'pick') askDestination();
      else if (what === 'keep' || what === 'drop') finishButton(what === 'keep');
      else setButton(what, choice.getAttribute('data-value'));
      return;
    }
    if (near('.vb-fmt,.vb-card,.vb-menu')) return;
    // A click anywhere else ends what was being written, written.
    if (edit && edit.on && !edit.asking) done(true);
    if (btn && btn.on && !btn.asking) finishButton(true);
    if (pic && !pic.asking && !pic.el.contains(event.target) &&
        photoOf(event.target, event.clientX, event.clientY) !== pic.el) endPhoto();
    var act = event.target.closest && event.target.closest('.vb-bar [data-action],.vb-add');
    if (act) {
      var id = pick.target && pick.target.getAttribute('data-block-id');
      var action = act.getAttribute('data-action');
      if (id) send('vbDraftAction', [id, action], { type: 'vb-draft-action', id: id, action: action });
      return;
    }
    if (event.target.closest && event.target.closest('.vb-mark')) return;
    var pressed = edit || btn ? null : pressable(event.target);
    if (pressed) { beginButton(pressed); return; }
    var text = editable(event.target);
    if (text && !edit && !btn) { begin(text); return; }
    var layer = edit ? null : layerOf(event.target);
    if (layer) { askLayer(layer); return; }
    var photo = edit ? null : photoOf(event.target, event.clientX, event.clientY);
    if (photo) { if (!pic || pic.el !== photo) beginPhoto(photo); return; }
    var found = part(event.target);
    // A finger has no hover: a touch on a card shows its bar.
    var touched = itemIn(event.target);
    if (touched && touched !== card) {
      if (card) card.classList.remove('vb-item-hot');
      card = touched;
    }
    // A question of the picked block opens and closes, as on the store.
    var question = event.target.closest && event.target.closest('summary');
    if (question && found && found === pick.target && question.parentElement) {
      question.parentElement.open = !question.parentElement.open;
      soon();
    }
    tell(found ? found.getAttribute('data-block-id') : null);
  }, true);
  document.addEventListener('submit', function (event) { event.preventDefault(); }, true);
  document.addEventListener('mouseover', function (event) {
    hover.target = part(event.target);
    heat(event.target, event.clientX, event.clientY);
    soon();
  }, true);
  document.addEventListener('mouseleave', function () { hover.target = null; soon(); });
  addEventListener('scroll', soon, { passive: true, capture: true });
  addEventListener('resize', soon);
  addEventListener('load', soon);
  if (window.ResizeObserver) new ResizeObserver(soon).observe(document.body);
  // The desktop editor's native view gets no pointer moves: the editor
  // tells where its pointer is, as fractions of the window (-1: gone).
  window.vbDraftHover = function (fx, fy) {
    var node = fx < 0 ? null : document.elementFromPoint(fx * innerWidth, fy * innerHeight);
    hover.target = part(node);
    heat(node);
    soon();
  };
  // Writing a text where it is drawn (`data-edit-text`): a click on a text
  // of the picked block asks the editor (`vbDraftEdit … 'begin'`), which
  // answers with the text and its formatting as the draft holds them
  // (`vbDraftEditing`, or null to refuse) and where it is (`path`);
  // leaving it (a click elsewhere, «Listo», ⌘/Ctrl+Enter) writes it
  // (`'commit'`, with what its toolbar changed), Escape or ✕ leaves it as it
  // was (`'cancel'`). The toolbar draws each change at once as the server
  // will (`vbFmt` over the text's `data-vb-fmt`; owner, 2026-12-10: «los
  // cambios igual deben verse inline en el momento»). The text written
  // stays until the editor redraws the page, or goes back if the editor
  // refuses it (`vbDraftEdited(false)`).
  var edit = null, written = null, hot = null;
  // A finger has no ⌘↵ nor Escape: on a touch screen the toolbar's «Listo»
  // and ✕ end it (Android, 2026-10-08).
  var TOUCH = !!(window.matchMedia && matchMedia('(pointer: coarse)').matches);
  var MOD = /Mac|iP/.test(navigator.platform) ? '⌘' : 'Ctrl+';
  var DONE = MOD + '↵';
  var PATHS = {
    photo: '<path d="M4 6.5A1.5 1.5 0 0 1 5.5 5h13A1.5 1.5 0 0 1 20 6.5v11a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 17.5zM4 15l4.5-4.5 3.5 3.5 2.5-2.5L20 17M15 9.5h.01" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>',
    frame: '<path d="M12 3v4M12 17v4M3 12h4M17 12h4M9 6l3-3 3 3M9 18l3 3 3-3M6 9l-3 3 3 3M18 9l3 3-3 3" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>',
    chev: '<path d="M7 9.5l5 5 5-5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>',
    place: '<rect x="4" y="4" width="16" height="16" rx="3" fill="none" stroke="currentColor" stroke-width="2"/><rect x="9.5" y="9.5" width="5" height="5" rx="1.2" fill="currentColor"/>',
    link: '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    start: '<path d="M4 6h16M4 10h10M4 14h16M4 18h10" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    center: '<path d="M4 6h16M7 10h10M4 14h16M7 18h10" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    right: '<path d="M4 6h16M10 10h10M4 14h16M10 18h10" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    justify: '<path d="M4 6h16M4 10h16M4 14h16M4 18h16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    close: '<path d="M6 6l12 12M18 6L6 18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    dest: '<path d="M4 6h6l2 2h8v10H4z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/>',
    next: '<path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>',
    check: '<path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>'
  };
  function icon(name, size) {
    var s = size || 18;
    return '<svg viewBox="0 0 24 24" width="' + s + '" height="' + s + '" aria-hidden="true">' + PATHS[name] + '</svg>';
  }
  function escaped(text) {
    var d = document.createElement('span');
    d.textContent = text == null ? '' : String(text);
    return d.innerHTML;
  }
  function parsed(raw) {
    if (!raw) return null;
    try { return JSON.parse(raw); } catch (e) { return null; }
  }
  // What the editor says it knows (`info.can` of vbDraftPicked): the
  // theme's styles, colors and links in the text's toolbar (`styles`), a
  // button written where it is (`buttons`). An editor from before them gets
  // what it knows: bold, italic and underline, and its own button card.
  function can(what) { return !!(meta && meta.can && meta.can[what]); }
  // The editor's colors for its own controls over the page (`info` of
  // vbDraftPicked), light or dark as the editor is.
  function paint(el) {
    var m = meta || {};
    var s = el.style;
    s.setProperty('--vb-s', m.surface || '#fff');
    s.setProperty('--vb-on', m.onSurface || '#0f1b2a');
    s.setProperty('--vb-line', m.line || '#d5dce3');
    s.setProperty('--vb-acc', m.accent || '#0b57d0');
    s.setProperty('--vb-onacc', m.onAccent || '#fff');
    s.setProperty('--vb-sel', m.fill || '#d3e3fd');
    s.setProperty('--vb-onsel', m.onFill || '#041e49');
  }
  function editable(node) {
    var text = node && node.closest ? node.closest('[data-edit-text]') : null;
    return text && pick.target && part(text) === pick.target ? text : null;
  }
  // A button of the picked block (`data-edit-button`): its words are
  // written on it and its card opens beside it.
  function pressable(node) {
    var b = node && node.closest ? node.closest('[data-edit-button]') : null;
    return b && pick.target && part(b) === pick.target ? b : null;
  }
  // A layer of the picked block's canvas (a composed slide, a canvas
  // block): a click picks it in the panel, as on the Flutter canvas
  // (`vbDraftLayer(id, slide, layer)`, slide -1 for a canvas block's own).
  function layerOf(node) {
    var l = node && node.closest ? node.closest('[data-layer]') : null;
    return l && pick.target && part(l) === pick.target ? l : null;
  }
  function askLayer(l) {
    var id = pick.target.getAttribute('data-block-id');
    var holder = l.closest('[data-canvas-slide]');
    var raw = holder ? holder.getAttribute('data-canvas-slide') : 'root';
    var slide = raw === 'root' ? -1 : +raw;
    var layer = l.getAttribute('data-layer');
    send('vbDraftLayer', [id, slide, layer],
      { type: 'vb-draft-layer', id: id, slide: slide, layer: layer });
  }
  // A photo of the picked block (`data-edit-image`): a click opens the
  // editor's image picker for it (`vbDraftImage(id, spec)`), as the Flutter
  // canvas's media slot.
  function photoOf(node, x, y) {
    var f = node && node.closest ? node.closest('[data-edit-image]') : null;
    if (f && pick.target && part(f) === pick.target) return f;
    // A background lies under its veil and its words: found where the
    // pointer is, through what is no text, button, layer or control.
    if (x === undefined || !pick.target || !node || !pick.target.contains(node) || !can('photos')) return null;
    if (node.closest('[data-edit-text],[data-edit-button],[data-layer],button,summary,input,select,textarea')) {
      return null;
    }
    var under = document.elementsFromPoint(x, y);
    for (var i = 0; i < under.length; i++) {
      var g = under[i].closest && under[i].closest('[data-edit-image]');
      if (g && part(g) === pick.target) return g;
    }
    return null;
  }
  function askPhoto(f) {
    var id = pick.target.getAttribute('data-block-id');
    var spec = f.getAttribute('data-edit-image');
    send('vbDraftImage', [id, spec], { type: 'vb-draft-image', id: id, image: spec });
  }
  // A photo of the picked block worked where it is (`can('photos')`): a
  // click on it, or on its veil, asks the editor (`vbDraftImage … 'begin'`),
  // which answers with what it holds (`vbDraftImaging`: its address, its
  // description, whether its framing moves, its name). Its bar offers
  // another photo from the editor's picker («Reemplazar»: `'pick'`,
  // answered by `vbDraftImagePicked`), its framing dragged on it
  // («Encuadre»: `'focal'`, written once on release and answered by
  // `vbDraftImaged`) and its description («Texto alt.»: `'alt'`). A picture
  // file dropped on a photo of the picked block replaces it (`'file'`).
  // Each write is one step of the history, and what the page shows
  // meanwhile is what the store draws (owner, 2026-12-10).
  var pic = null, picSeq = 0, pending = {};
  function imgIn(f) { return f.tagName === 'IMG' ? f : f.querySelector('img'); }
  function photoMessage(p, phase, value) {
    var v = value === undefined ? null : value;
    send('vbDraftImage', [p.id, p.spec, phase, p.token, v],
      { type: 'vb-draft-image', id: p.id, image: p.spec, phase: phase, token: p.token, value: v });
  }
  function newPhoto(f) {
    var img = imgIn(f);
    return {
      el: f, img: img, id: part(f).getAttribute('data-block-id'), spec: f.getAttribute('data-edit-image'),
      token: Date.now().toString(36) + '.p' + (++picSeq), on: false,
      src: img && img.getAttribute('src'), srcset: img && img.getAttribute('srcset')
    };
  }
  function beginPhoto(f) {
    if (!can('photos')) { askPhoto(f); return; }
    endPhoto();
    heat(null);
    pic = newPhoto(f);
    photoMessage(pic, 'begin');
  }
  window.vbDraftImaging = function (token, info) {
    if (!pic || pic.on || token !== pic.token) return;
    if (!info) { pic = null; return; }
    pic.on = true;
    pic.info = info;
    pic.el.classList.add('vb-photo-on');
    pick.el.classList.add('vb-writing');
    drawPhotoBar();
    drawPath(pathFor(pic.el, info.path));
    refresh();
  };
  // Its framing moves where the store draws it with `object-position` over
  // a photo that covers its frame: dragged, the photo follows the pointer.
  function framing(img) {
    if (!img || !img.naturalWidth || !img.naturalHeight) return null;
    var c = getComputedStyle(img);
    if (c.objectFit !== 'cover') return null;
    var r = img.getBoundingClientRect();
    var scale = Math.max(r.width / img.naturalWidth, r.height / img.naturalHeight);
    var at = c.objectPosition.split(' ');
    function share(v) { var n = parseFloat(v); return /%$/.test(v) && isFinite(n) ? n / 100 : 0.5; }
    return { ox: img.naturalWidth * scale - r.width, oy: img.naturalHeight * scale - r.height,
      x: share(at[0] || '50%'), y: share(at[1] || at[0] || '50%') };
  }
  function pct(v) { return +(v * 100).toFixed(1) + '%'; }
  function drawPhotoBar() {
    var old = pick.el.querySelector('.vb-pbar');
    if (old) old.remove();
    if (!pic || !pic.on) return;
    var bar = document.createElement('div');
    bar.className = 'vb-fmt vb-pbar';
    bar.setAttribute('role', 'toolbar');
    bar.setAttribute('aria-label', 'Foto');
    paint(bar);
    var html = '<button type="button" class="vb-wide" data-photo="pick">' + icon('photo') + 'Reemplazar</button>';
    if (pic.info.framed && framing(pic.img)) {
      html += '<button type="button" class="vb-wide" data-photo="frame" aria-pressed="false">' + icon('frame') +
        'Encuadre</button>';
    }
    if (typeof pic.info.alt === 'string') html += '<button type="button" data-photo="alt">Texto alt.</button>';
    html += '<span class="vb-ends"><button type="button" class="vb-done" data-photo="end">Listo</button></span>';
    bar.innerHTML = html;
    pick.el.appendChild(bar);
  }
  function photoAction(name) {
    if (!pic || !pic.on) return;
    if (name === 'pick') { pic.asking = true; pending[pic.token] = pic; photoMessage(pic, 'pick'); }
    else if (name === 'frame') framePhoto(!pic.panning);
    else if (name === 'alt') describePhoto();
    else if (name === 'alt-keep' || name === 'alt-drop') describedPhoto(name === 'alt-keep');
    else if (name === 'end') endPhoto();
  }
  function framePhoto(on) {
    pic.panning = on;
    var old = pick.el.querySelector('.vb-pan');
    if (old) old.remove();
    if (on) {
      var pan = document.createElement('div');
      pan.className = 'vb-pan';
      pan.setAttribute('role', 'slider');
      pan.setAttribute('aria-label', 'Encuadre');
      pan.title = 'Arrastra la foto para encuadrarla';
      var chip = document.createElement('span');
      chip.className = 'vb-chip';
      chip.style.background = (meta && meta.fill) || '#d3e3fd';
      chip.style.color = (meta && meta.onFill) || '#041e49';
      pan.appendChild(chip);
      pan.addEventListener('pointerdown', startPan);
      pick.el.appendChild(pan);
      showFraming();
    }
    var b = pick.el.querySelector('.vb-pbar [data-photo="frame"]');
    if (b) b.setAttribute('aria-pressed', on ? 'true' : 'false');
    soon();
  }
  function showFraming() {
    var chip = pick.el.querySelector('.vb-pan .vb-chip'), f = pic && framing(pic.img);
    if (chip && f) chip.textContent = 'Encuadre ' + Math.round(f.x * 100) + ' · ' + Math.round(f.y * 100);
  }
  var panning = null;
  function startPan(event) {
    if (event.button !== 0 || !event.isPrimary || !pic || !pic.on) return;
    var f = framing(pic.img);
    if (!f) return;
    event.preventDefault();
    event.stopPropagation();
    panning = { px: event.clientX, py: event.clientY, f: f, x: f.x, y: f.y, moved: false };
    document.documentElement.classList.add('vb-panning');
  }
  document.addEventListener('pointermove', function (event) {
    if (!panning || !event.isPrimary) return;
    event.preventDefault();
    var p = panning, f = p.f, dx = event.clientX - p.px, dy = event.clientY - p.py;
    if (!p.moved && Math.abs(dx) + Math.abs(dy) < 3) return;
    p.moved = true;
    // A thousandth of the photo, the step the editor writes.
    function axis(start, delta, over) {
      return over > 0.5 ? Math.round(Math.min(1, Math.max(0, start - delta / over)) * 1000) / 1000 : start;
    }
    p.x = axis(f.x, dx, f.ox);
    p.y = axis(f.y, dy, f.oy);
    pic.img.style.objectPosition = pct(p.x) + ' ' + pct(p.y);
    showFraming();
  }, true);
  document.addEventListener('pointerup', function () { endPan(true); }, true);
  document.addEventListener('pointercancel', function () { endPan(false); }, true);
  function endPan(keep) {
    var p = panning;
    if (!p) return;
    panning = null;
    dragged = Date.now();
    document.documentElement.classList.remove('vb-panning');
    if (!pic || !pic.on) return;
    if (!keep || !p.moved || (p.x === p.f.x && p.y === p.f.y)) {
      pic.img.style.objectPosition = pct(p.f.x) + ' ' + pct(p.f.y);
      showFraming();
      return;
    }
    pic.framed = { x: p.f.x, y: p.f.y };
    photoMessage(pic, 'focal', { x: p.x, y: p.y });
  }
  function describePhoto() {
    var old = pick.el.querySelector('.vb-card.vb-alt');
    if (old) { old.remove(); return; }
    var card = document.createElement('div');
    card.className = 'vb-card vb-alt';
    card.setAttribute('role', 'dialog');
    card.setAttribute('aria-label', 'Texto alternativo');
    paint(card);
    card.innerHTML = '<p>Texto alternativo</p><input type="text" class="vb-input" maxlength="300" aria-label="Texto alternativo">' +
      '<div class="vb-card-end"><button type="button" data-photo="alt-drop">Cancelar</button>' +
      '<button type="button" class="vb-done" data-photo="alt-keep">Listo</button></div>';
    var input = card.querySelector('input');
    input.value = pic.info.alt || '';
    input.addEventListener('keydown', function (event) {
      if (event.key === 'Enter') { event.preventDefault(); describedPhoto(true); }
      else if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); describedPhoto(false); }
    });
    pick.el.appendChild(card);
    refresh();
    input.focus();
    input.select();
  }
  function describedPhoto(keep) {
    var card = pick.el.querySelector('.vb-card.vb-alt');
    if (!card) return;
    var value = card.querySelector('input').value.trim();
    card.remove();
    if (!keep || !pic || !pic.on || value === (pic.info.alt || '')) return;
    pic.said = pic.info.alt || '';
    pic.info.alt = value;
    if (pic.img) pic.img.setAttribute('alt', value);
    photoMessage(pic, 'alt', value);
  }
  window.vbDraftImaged = function (token, ok) {
    if (!pic || token !== pic.token) return;
    if (!ok && pic.framed) {
      pic.img.style.objectPosition = pct(pic.framed.x) + ' ' + pct(pic.framed.y);
      showFraming();
    }
    if (!ok && typeof pic.said === 'string') {
      pic.info.alt = pic.said;
      if (pic.img) pic.img.setAttribute('alt', pic.said);
    }
    pic.framed = null;
    pic.said = null;
  };
  window.vbDraftImagePicked = function (token, url) {
    var d = pending[token];
    if (!d) return;
    delete pending[token];
    d.asking = false;
    d.el.classList.remove('vb-uploading');
    if (typeof url === 'string' && url) {
      if (d.img) { d.img.removeAttribute('srcset'); d.img.setAttribute('src', url); }
      if (d.info) d.info.url = url;
    } else if (d.uploading && d.img) {
      if (d.srcset) d.img.setAttribute('srcset', d.srcset);
      if (d.src) d.img.setAttribute('src', d.src);
      flash(d.el, 'Sin subir');
    }
    if (d.uploading) { URL.revokeObjectURL(d.uploading); d.uploading = null; }
    soon();
  };
  function endPhoto() {
    var p = pic;
    if (!p) return;
    pic = null;
    if (panning) endPan(false);
    ['.vb-pbar', '.vb-pan', '.vb-card.vb-alt'].forEach(function (sel) {
      var x = pick.el.querySelector(sel);
      if (x) x.remove();
    });
    p.el.classList.remove('vb-photo-on');
    if (!edit && !(btn && btn.on)) pick.el.classList.remove('vb-writing');
    drawPath(null);
    if (p.on) photoMessage(p, 'end');
    soon();
  }
  // A picture file dropped on a photo of the picked block: shown at once,
  // sent to the editor to upload and write; the photo it had comes back if
  // it is not written. Anywhere else the page takes no file (the frame
  // would open it).
  function filesIn(event) {
    var dt = event.dataTransfer;
    return dt && dt.types && [].indexOf.call(dt.types, 'Files') >= 0 ? dt : null;
  }
  var dropzone = document.createElement('div');
  dropzone.className = 'vb-dropzone';
  dropzone.innerHTML = '<b>Soltar para reemplazar</b>';
  document.body.appendChild(dropzone);
  function showDrop(f) {
    if (!f) { dropzone.style.display = 'none'; return; }
    var r = (imgIn(f) || f).getBoundingClientRect();
    dropzone.style.display = 'grid';
    dropzone.style.left = r.left + 'px';
    dropzone.style.top = r.top + 'px';
    dropzone.style.width = r.width + 'px';
    dropzone.style.height = r.height + 'px';
  }
  document.addEventListener('dragover', function (event) {
    var dt = filesIn(event);
    if (!dt) return;
    event.preventDefault();
    var f = edit || btn ? null : photoOf(event.target, event.clientX, event.clientY);
    if (f && !can('photos')) f = null;
    dt.dropEffect = f ? 'copy' : 'none';
    showDrop(f);
  }, true);
  document.addEventListener('dragleave', function (event) {
    if (!event.relatedTarget) showDrop(null);
  }, true);
  document.addEventListener('drop', function (event) {
    var dt = filesIn(event);
    if (!dt) return;
    event.preventDefault();
    showDrop(null);
    var f = edit || btn ? null : photoOf(event.target, event.clientX, event.clientY);
    var file = [].filter.call(dt.files || [], function (x) { return /^image\//.test(x.type); })[0];
    if (!f || !file || !can('photos')) return;
    dropPhoto(f, file);
  }, true);
  function dropPhoto(f, file) {
    if (file.size > 15 * 1024 * 1024) { flash(f, 'Más de 15 MB'); return; }
    var d = pic && pic.on && pic.el === f ? pic : newPhoto(f);
    if (!d.img) return;
    var reader = new FileReader();
    reader.onload = function () {
      d.uploading = URL.createObjectURL(file);
      d.img.removeAttribute('srcset');
      d.img.setAttribute('src', d.uploading);
      d.el.classList.add('vb-uploading');
      pending[d.token] = d;
      photoMessage(d, 'file', { name: file.name, data: reader.result });
      soon();
    };
    reader.readAsDataURL(file);
  }
  // A short state over a photo: what did not happen with it.
  function flash(f, text) {
    var r = (imgIn(f) || f).getBoundingClientRect();
    var note = document.createElement('div');
    note.className = 'vb-flash';
    note.textContent = text;
    note.style.left = (r.left + r.width / 2) + 'px';
    note.style.top = (Math.max(r.top, cover()) + 16) + 'px';
    document.body.appendChild(note);
    setTimeout(function () { note.remove(); }, 2600);
  }
  // A part's name, as the block's panel names it (`info.names` of
  // vbDraftPicked: a text by its field, `slides.title` for one of a list's
  // items): what the tag over it says under the pointer.
  function nameOf(el) {
    if (el.hasAttribute('data-edit-button')) return 'Botón';
    if (el.hasAttribute('data-edit-image')) return 'Foto';
    if (!el.hasAttribute('data-edit-text')) return 'Capa';
    var raw = el.getAttribute('data-edit-text');
    var at = raw.indexOf('@');
    var field = (at < 0 ? raw : raw.slice(0, at)).split(',')[0];
    var list = at < 0 ? '' : raw.slice(at + 1).split('#')[0].split(',')[0];
    var names = (meta && meta.names) || {};
    return names[list ? list + '.' + field : field] || names[field] || 'Texto';
  }
  var tag = document.createElement('div');
  tag.className = 'vb-tag';
  document.body.appendChild(tag);
  function placeTag() {
    if (!hot || !hot.isConnected || edit || btn || pic) { tag.style.display = 'none'; return; }
    var r = hot.getBoundingClientRect();
    tag.textContent = nameOf(hot);
    tag.style.display = 'block';
    var top = r.top - 22;
    tag.style.left = Math.max(2, r.left - 4) + 'px';
    tag.style.top = (top < cover() + 2 ? r.top + 2 : top) + 'px';
  }
  // Nothing lights up under a drag (a block, a card, a size, a framing):
  // what is dragged and where it lands are all that shows.
  function heat(node, x, y) {
    var target = edit || btn || pic || busyNow() ? null :
      (pressable(node) || editable(node) || layerOf(node) || photoOf(node, x, y));
    if (target === hot) return;
    if (hot) hot.classList.remove('vb-text-hot', 'vb-button-hot');
    hot = target;
    if (hot) hot.classList.add(hot.hasAttribute('data-edit-text') ? 'vb-text-hot' : 'vb-button-hot');
    placeTag();
  }
  // Where the part being edited is, as the editor names it (its block, its
  // item in a list, the part), over the block's bar; Escape leaves it.
  function drawPath(path) {
    var old = pick.el.querySelector('.vb-path');
    if (old) old.remove();
    if (!path || !path.length) return;
    var el = document.createElement('div');
    el.className = 'vb-path';
    paint(el);
    el.innerHTML = '<nav aria-label="Ruta">' + path.map(function (p, i) {
      return (i ? icon('next', 12) : '') + '<span' + (i === path.length - 1 ? ' class="vb-here"' : '') + '>' +
        escaped(p) + '</span>';
    }).join('') + '</nav>' +
      (TOUCH || path.length < 2 ? '' : '<small><kbd>Esc</kbd>' + escaped(path[path.length - 2]) + '</small>');
    pick.el.appendChild(el);
  }
  function pathFor(el, path) {
    return path && path.length ? path
      : [pick.target.getAttribute('data-block-label') || 'Bloque', nameOf(el)];
  }
  // Each edit carries its own token, and an answer for another one (late,
  // or for the page before a redraw) is ignored.
  var editSeq = 0;
  function editMessage(e, phase, text, formatting) {
    send('vbDraftEdit', [e.id, e.field, phase, text === undefined ? null : text, e.token, formatting || null],
      { type: 'vb-draft-edit', id: e.id, field: e.field, phase: phase, text: text, token: e.token,
        formatting: formatting || null });
  }
  // The text as it was drawn, its look included.
  function putBack(e) {
    e.el.innerHTML = e.html;
    if (e.style === null || e.style === undefined) e.el.removeAttribute('style');
    else e.el.setAttribute('style', e.style);
  }
  // The formatting the text will be written with: as the draft holds it,
  // with what the toolbar changed (`null`: removed), as the editor merges
  // them (`WebsiteInlineTextWrite.formattingWith`).
  function fmtNow() {
    var f = {}, k;
    for (k in (edit.fmt || {})) f[k] = edit.fmt[k];
    for (k in edit.changes) {
      var v = edit.changes[k];
      if (v === null || v === false) delete f[k]; else f[k] = v;
    }
    return f;
  }
  function setFormat(values) {
    if (!edit || !edit.on || !edit.full) return;
    Object.keys(values).forEach(function (k) { edit.changes[k] = values[k]; });
    var css = vbFmt.style(fmtNow(), edit.preset);
    if (css) edit.el.setAttribute('style', css); else edit.el.removeAttribute('style');
    showFormatting();
    soon();
  }
  // A theme style is the text's whole typography: choosing one clears the
  // size, line, spacing, weight and family set for this text alone.
  function setStyle(value) {
    setFormat({ textStyle: value || null, fontSize: null, lineHeight: null, letterSpacing: null,
      fontWeight: null, fontFamily: null });
  }
  // A theme color replaces a color of its own, and back.
  function setColor(value) { setFormat({ colorRole: value || null, textColor: null }); }
  function toggle(name) {
    if (!edit || !edit.on || !edit.full) return;
    var on = fmtNow()[name] !== true;
    var change = {};
    change[name] = on ? true : null;
    setFormat(change);
  }
  var ALIGN = [['', 'Del bloque', 'start'], ['center', 'Centro', 'center'], ['right', 'Derecha', 'right'],
    ['justify', 'Justificado', 'justify']];
  function drawFormatting() {
    var old = pick.el.querySelector('.vb-fmt');
    if (old) old.remove();
    if (!edit) return;
    var bar = document.createElement('div');
    bar.className = 'vb-fmt';
    bar.setAttribute('role', 'toolbar');
    bar.setAttribute('aria-label', 'Formato del texto');
    paint(bar);
    function button(attrs, html, title, into) {
      var b = document.createElement('button');
      b.type = 'button';
      Object.keys(attrs).forEach(function (k) { b.setAttribute(k, attrs[k]); });
      b.title = title;
      b.setAttribute('aria-label', title);
      b.innerHTML = html;
      (into || bar).appendChild(b);
      return b;
    }
    function rule() { bar.appendChild(document.createElement('i')); }
    if (edit.full) {
      if (edit.rich) {
        button({ 'data-menu': 'style', 'class': 'vb-wide', 'aria-haspopup': 'true' },
          '<span></span>' + icon('chev', 14), 'Estilo');
        rule();
      }
      button({ 'data-fmt': 'bold', 'class': 'vb-b' }, 'B', 'Negrita (' + MOD + 'B)');
      button({ 'data-fmt': 'italic', 'class': 'vb-i' }, 'I', 'Cursiva (' + MOD + 'I)');
      button({ 'data-fmt': 'underline', 'class': 'vb-u' }, 'U', 'Subrayado (' + MOD + 'U)');
      rule();
      if (edit.rich) {
        button({ 'data-menu': 'link' }, icon('link'), 'Enlace');
        button({ 'data-menu': 'color', 'class': 'vb-wide', 'aria-haspopup': 'true' },
          '<span class="vb-dot"></span>' + icon('chev', 14), 'Color');
        rule();
        button({ 'data-menu': 'align', 'class': 'vb-wide', 'aria-haspopup': 'true' },
          '<span></span>' + icon('chev', 14), 'Alineación');
        rule();
      }
    }
    // «Listo» and ✕ stay in sight at the end, also where the rest scrolls.
    var ends = document.createElement('span');
    ends.className = 'vb-ends';
    bar.appendChild(ends);
    button({ 'data-end': 'keep', 'class': 'vb-done' }, 'Listo', TOUCH ? 'Listo' : 'Listo (' + DONE + ')', ends);
    button({ 'data-end': 'drop' }, icon('close', 16), TOUCH ? 'Cancelar' : 'Cancelar (Esc)', ends);
    pick.el.appendChild(bar);
    showFormatting();
  }
  function showFormatting() {
    var bar = pick.el.querySelector('.vb-fmt');
    if (!bar || !edit || !edit.full) return;
    var f = fmtNow();
    ['bold', 'italic', 'underline'].forEach(function (key) {
      bar.querySelector('[data-fmt="' + key + '"]').setAttribute('aria-pressed', f[key] === true ? 'true' : 'false');
    });
    if (!edit.rich) return;
    var style = vbFmt.styles[f.textStyle] ? f.textStyle : '';
    bar.querySelector('[data-menu="style"] span').textContent = style ? STYLE_NAMES[style] : 'Estilo';
    bar.querySelector('.vb-dot').style.background = getComputedStyle(edit.el).color;
    bar.querySelector('[data-menu="link"]').setAttribute('aria-pressed', f.linkUrl ? 'true' : 'false');
    bar.querySelector('[data-menu="link"]').title = f.linkUrl ? 'Enlace: ' + f.linkUrl : 'Enlace';
    var align = getComputedStyle(edit.el).textAlign;
    var shown = align === 'center' ? 'center' : align === 'right' || align === 'end' ? 'right'
      : align === 'justify' ? 'justify' : 'start';
    bar.querySelector('[data-menu="align"] span').innerHTML = icon(shown);
  }
  var STYLE_NAMES = { title1: 'Título 1', title2: 'Título 2', title3: 'Título 3', eyebrow: 'Antetítulo',
    body: 'Párrafo', note: 'Nota' };
  var COLOR_NAMES = { text: 'Texto', brand: 'Marca', accent: 'Acento', muted: 'Suave', white: 'Blanco' };
  function closeMenus() {
    // A focused element that is taken away loses its focus (a blur the
    // session would read as leaving it): the words being written take it
    // back first.
    var menus = pick.el.querySelectorAll('.vb-menu');
    var focused = document.activeElement;
    if (focused && [].some.call(menus, function (m) { return m.contains(focused); })) {
      if (edit && edit.on) edit.el.focus();
      else if (btn && btn.on) btn.label.focus();
    }
    [].forEach.call(menus, function (m) { if (m.parentNode) m.remove(); });
    [].forEach.call(pick.el.querySelectorAll('[data-menu][aria-expanded]'), function (b) {
      b.removeAttribute('aria-expanded');
    });
  }
  function openMenu(name, anchor) {
    var was = anchor.getAttribute('aria-expanded') === 'true';
    closeMenus();
    if (was || !edit || !edit.on) return;
    var f = fmtNow();
    if (name === 'link' && !f.linkUrl) { askLink(); return; }
    var menu = document.createElement('div');
    menu.className = 'vb-menu';
    menu.setAttribute('role', 'menu');
    function item(attrs, html, checked) {
      return '<button type="button" role="menuitemradio" aria-checked="' + (checked ? 'true' : 'false') + '"' +
        Object.keys(attrs).map(function (k) { return ' ' + k + '="' + escaped(attrs[k]) + '"'; }).join('') + '>' +
        html + '</button>';
    }
    var root = getComputedStyle(document.documentElement);
    if (name === 'style') {
      var now = vbFmt.styles[f.textStyle] ? f.textStyle : '';
      menu.innerHTML = item({ 'data-set': 'textStyle', 'data-value': '' }, '<span>Del bloque</span>', !now) +
        Object.keys(STYLE_NAMES).map(function (k) {
          var s = vbFmt.styles[k];
          var look = 'font-family:var(' + (s.head ? '--head' : '--body') + ');font-weight:' + s.w +
            ';font-size:' + { title1: 26, title2: 22, title3: 18, eyebrow: 12, body: 16, note: 14 }[k] + 'px' +
            (s.up ? ';text-transform:uppercase' : '') + (s.ls ? ';letter-spacing:' + s.ls + 'em' : '');
          var size = parseFloat(root.getPropertyValue(s.v)) || '';
          return item({ 'data-set': 'textStyle', 'data-value': k },
            '<span style="' + look + ';line-height:1">' + STYLE_NAMES[k] + '</span><small>' + size + '</small>', now === k);
        }).join('');
    } else if (name === 'color') {
      var role = vbFmt.roles[f.colorRole] ? f.colorRole : '';
      menu.classList.add('vb-colors');
      menu.innerHTML = item({ 'data-set': 'colorRole', 'data-value': '' }, '<span>Del bloque</span>', !role && !f.textColor) +
        '<div class="vb-swatches">' + Object.keys(COLOR_NAMES).map(function (k) {
          return item({ 'data-set': 'colorRole', 'data-value': k, 'aria-label': COLOR_NAMES[k] },
            '<span style="background:' + vbFmt.roles[k] + '"></span>' + COLOR_NAMES[k], role === k);
        }).join('') + '</div><p>Otro color: en el panel</p>';
    } else if (name === 'align') {
      var align = f.textAlign === 'end' ? 'right' : f.textAlign || '';
      menu.innerHTML = ALIGN.map(function (a) {
        return item({ 'data-set': 'textAlign', 'data-value': a[0] }, '<span class="vb-row">' + icon(a[2]) + a[1] + '</span>',
          align === a[0]);
      }).join('');
    } else if (name === 'link') {
      var named = edit.link && edit.link.name && edit.link.href === f.linkUrl ? edit.link.name : f.linkUrl;
      menu.innerHTML = '<p class="vb-cur" title="' + escaped(f.linkUrl) + '">' + escaped(named) + '</p>' +
        '<button type="button" data-ask="link">Cambiar enlace</button>' +
        '<button type="button" data-set="linkUrl" data-value="">Quitar enlace</button>';
    }
    anchor.setAttribute('aria-expanded', 'true');
    paint(menu);
    menu.setAttribute('data-for', name);
    pick.el.appendChild(menu);
    placeMenu();
    var first = menu.querySelector('[aria-checked="true"]') || menu.querySelector('button');
    if (first) first.focus();
  }
  // An open menu under the button that opened it (over it when the window
  // has no room below), or over the toolbar where it lies along the bottom.
  function placeMenu() {
    var menu = pick.el.querySelector('.vb-menu');
    var anchor = pick.el.querySelector('.vb-fmt [data-menu][aria-expanded]');
    if (!menu || !anchor) return;
    var docked = anchor.parentNode.classList.contains('vb-docked');
    menu.classList.toggle('vb-up', docked);
    if (docked) return;
    var r = pick.el.getBoundingClientRect(), a = anchor.getBoundingClientRect();
    var left = Math.max(8, Math.min(a.left, innerWidth - menu.offsetWidth - 8));
    var top = a.bottom + 6;
    if (top + menu.offsetHeight > innerHeight - 8 && a.top - menu.offsetHeight - 6 > 8) top = a.top - menu.offsetHeight - 6;
    menu.style.left = (left - r.left) + 'px';
    menu.style.top = (top - r.top) + 'px';
  }
  function chosen(key, value) {
    closeMenus();
    if (key === 'textStyle') setStyle(value);
    else if (key === 'colorRole') setColor(value);
    else if (key === 'textAlign') setFormat({ textAlign: value || null });
    else if (key === 'linkUrl') setFormat({ linkUrl: value || null });
    if (edit && edit.on) edit.el.focus();
  }
  // The link's destination is chosen in the editor's own picker (its pages,
  // categories, products, an address): the text keeps being written
  // meanwhile (`vbDraftEdit … 'link'`, answered by `vbDraftLinked`).
  function askLink() {
    if (!edit || !edit.on) return;
    closeMenus();
    edit.asking = true;
    editMessage(edit, 'link', null, { linkUrl: fmtNow().linkUrl || '' });
  }
  // The editor names the destination it chose (`name`, as its picker
  // says it: «Categoría: Bicicletas»); one that does not, its address.
  window.vbDraftLinked = function (token, href, name) {
    if (!edit || !edit.on || token !== edit.token || !edit.asking) return;
    edit.asking = false;
    if (typeof href === 'string') {
      edit.link = { href: href.trim(), name: typeof name === 'string' ? name : null };
      setFormat({ linkUrl: href.trim() || null });
    }
    edit.el.focus();
  };
  function begin(el) {
    heat(null);
    written = null;
    edit = {
      el: el, id: pick.target.getAttribute('data-block-id'),
      field: el.getAttribute('data-edit-text'), html: el.innerHTML, on: false,
      token: Date.now().toString(36) + '.' + (++editSeq)
    };
    editMessage(edit, 'begin');
  }
  window.vbDraftEditing = function (raw, field, token, formatting, path, linkName) {
    if (!edit || edit.on || token !== edit.token) return;
    if (raw === null || raw === undefined || field !== edit.field) { edit = null; return; }
    var el = edit.el;
    edit.on = true;
    edit.raw = raw;
    edit.style = el.getAttribute('style');
    edit.fmt = formatting || null;
    edit.link = formatting && typeof formatting.linkUrl === 'string' && typeof linkName === 'string'
      ? { href: formatting.linkUrl, name: linkName } : null;
    edit.preset = parsed(el.getAttribute('data-vb-fmt'));
    // The toolbar formats only what the server draws the formatting of.
    edit.full = !!(edit.fmt && edit.preset);
    edit.rich = edit.full && can('styles');
    edit.changes = {};
    drawFormatting();
    drawPath(pathFor(el, path));
    el.classList.add('vb-editing');
    el.textContent = raw;
    el.setAttribute('contenteditable', 'plaintext-only');
    if (el.contentEditable !== 'plaintext-only') el.setAttribute('contenteditable', 'true');
    el.setAttribute('spellcheck', 'true');
    el.focus();
    var range = document.createRange();
    range.selectNodeContents(el);
    // A finger gets the caret at the end: the whole text selected opened the
    // phone's own selection menu over the toolbar (Android, 2026-10-08).
    if (TOUCH) range.collapse(false);
    var selection = getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
    pick.el.classList.add('vb-writing');
    document.documentElement.style.scrollPaddingTop = (cover() + 12) + 'px';
    refresh();
    keepWriting();
  };
  // The words as written, not as drawn: `innerText` gives a title the
  // page draws in capitals in capitals, and they would be stored so (the
  // case is the page's style since 2026-12-10).
  function wordsOf(el) {
    el.classList.add('vb-raw');
    var text = el.innerText;
    el.classList.remove('vb-raw');
    return text;
  }
  function done(keep) {
    var e = edit;
    if (!e) return;
    // First: leaving the element (below) takes its focus, and the focusout
    // that follows must not end the edit a second time.
    edit = null;
    if (!e.on) { editMessage(e, 'cancel'); return; }
    var text = wordsOf(e.el);
    if (text.slice(-1) === '\n' && e.raw.slice(-1) !== '\n') text = text.slice(0, -1);
    document.documentElement.style.scrollPaddingTop = '';
    e.el.removeAttribute('contenteditable');
    e.el.removeAttribute('spellcheck');
    e.el.classList.remove('vb-editing');
    pick.el.classList.remove('vb-writing');
    closeMenus();
    // The toolbar goes with its text: a button written next has its own
    // card, and the toolbar left behind showed over it (2026-12-10).
    var tools = pick.el.querySelector('.vb-fmt');
    if (tools) tools.remove();
    drawPath(null);
    var formatted = Object.keys(e.changes || {}).length > 0;
    if (keep && (text !== e.raw || formatted)) {
      editMessage(e, 'commit', text, formatted ? e.changes : null);
      written = e;
    } else {
      editMessage(e, 'cancel');
      putBack(e);
    }
    soon();
  }
  // A phone's keyboard shrinks the window and the browser scrolls the text
  // being written into sight, under the fixed header: while it is written
  // the page's scroll padding is the header (the browser's own scroll keeps
  // clear of it), and once the window settles it is checked again.
  function keepWriting() {
    var el = edit && edit.on ? edit.el : btn && btn.on ? btn.label : null;
    if (!el) return;
    var r = el.getBoundingClientRect(), top = cover() + 12;
    var room = pick.el.querySelector('.vb-fmt.vb-docked') ? 60 : 0;
    if (r.top < top || r.top > innerHeight - room - 48) window.scrollBy(0, r.top - top);
  }
  var settling = null;
  addEventListener('resize', function () {
    if (!(edit && edit.on) && !(btn && btn.on)) return;
    clearTimeout(settling);
    settling = setTimeout(keepWriting, 250);
  });
  window.vbDraftEdited = function (ok, token) {
    if (!written || written.token !== token) return;
    if (!ok) putBack(written);
    written = null;
  };
  // A button of the picked block: its words written on it, its
  // destination, look and size in a card beside it (`vbDraftButton …
  // 'begin'`, answered by `vbDraftButtoning(token, value)` or null to
  // refuse). Each choice is drawn on the button at once as the server will
  // (its `data-vb-look`, the `sz-*` classes); leaving it writes them as one
  // step (`'commit'`, answered by `vbDraftButtoned`), Escape or «Cancelar»
  // leaves it as it was.
  var btn = null, sent = null;
  var LOOKS = { filled: 'Relleno', outline: 'Contorno', text: 'Texto' };
  var SIZES = [['small', 'S'], ['medium', 'M'], ['large', 'L']];
  function buttonMessage(b, phase, value) {
    var v = value === undefined ? null : value;
    send('vbDraftButton', [b.id, b.spec, b.where, phase, b.token, v],
      { type: 'vb-draft-button', id: b.id, button: b.spec, where: b.where, phase: phase, token: b.token, value: v });
  }
  // An editor from before it opens its own card for the button.
  function askButton(b) {
    var id = pick.target.getAttribute('data-block-id');
    var spec = b.getAttribute('data-edit-button');
    var r = b.getBoundingClientRect();
    var where = [r.left / innerWidth, r.top / innerHeight, r.width / innerWidth, r.height / innerHeight];
    send('vbDraftButton', [id, spec, where],
      { type: 'vb-draft-button', id: id, button: spec, where: where });
  }
  function beginButton(el) {
    if (!can('buttons')) { askButton(el); return; }
    heat(null);
    var r = el.getBoundingClientRect();
    var label = el.querySelector('[data-vb-label]') || el;
    btn = {
      el: el, label: label, id: pick.target.getAttribute('data-block-id'),
      spec: el.getAttribute('data-edit-button'),
      where: [r.left / innerWidth, r.top / innerHeight, r.width / innerWidth, r.height / innerHeight],
      token: Date.now().toString(36) + '.' + (++editSeq), on: false,
      cls: el.getAttribute('class'), html: label.innerHTML, look: parsed(el.getAttribute('data-vb-look'))
    };
    buttonMessage(btn, 'begin');
  }
  window.vbDraftButtoning = function (token, value) {
    if (!btn || btn.on || token !== btn.token) return;
    if (!value) { btn = null; return; }
    btn.on = true;
    btn.value = value;
    btn.now = { label: value.label, href: value.href, variant: value.variant, size: value.size || null };
    btn.destination = value.destination || '';
    var l = btn.label;
    l.textContent = value.label;
    l.setAttribute('contenteditable', 'plaintext-only');
    if (l.contentEditable !== 'plaintext-only') l.setAttribute('contenteditable', 'true');
    l.setAttribute('spellcheck', 'true');
    l.classList.add('vb-editing');
    drawCard();
    drawPath(pathFor(btn.el, value.path));
    pick.el.classList.add('vb-writing');
    l.focus();
    var range = document.createRange();
    range.selectNodeContents(l);
    if (TOUCH) range.collapse(false);
    var selection = getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
    refresh();
    keepWriting();
  };
  function drawCard() {
    var old = pick.el.querySelector('.vb-card');
    if (old) old.remove();
    if (!btn || !btn.on) return;
    var v = btn.value;
    var card = document.createElement('div');
    card.className = 'vb-card';
    card.setAttribute('role', 'dialog');
    card.setAttribute('aria-label', 'Botón');
    paint(card);
    var html = '<p>Destino</p><button type="button" class="vb-dest" data-btn="pick">' + icon('dest', 16) +
      '<span></span>' + icon('next', 16) + '</button>';
    var looks = (v.looks || []).filter(function (k) { return btn.look && btn.look[k]; });
    if (looks.length > 1) {
      html += '<p>Estilo</p><div class="vb-seg" role="radiogroup" aria-label="Estilo">' + looks.map(function (k) {
        return '<button type="button" role="radio" data-btn="variant" data-value="' + k + '">' + LOOKS[k] + '</button>';
      }).join('') + '</div>';
    }
    if (v.sizes) {
      html += '<p>Tamaño</p><div class="vb-seg" role="radiogroup" aria-label="Tamaño">' + SIZES.map(function (s) {
        return '<button type="button" role="radio" data-btn="size" data-value="' + s[0] + '">' + s[1] + '</button>';
      }).join('') + '</div>';
    }
    html += '<div class="vb-card-end"><button type="button" data-btn="drop">Cancelar</button>' +
      '<button type="button" class="vb-done" data-btn="keep" title="' + (TOUCH ? 'Listo' : 'Listo (' + DONE + ')') +
      '">Listo</button></div>';
    card.innerHTML = html;
    pick.el.appendChild(card);
    showCard();
  }
  function showCard() {
    var card = pick.el.querySelector('.vb-card');
    if (!card || !btn || !btn.on) return;
    card.querySelector('.vb-dest span').textContent = btn.destination || 'Sin destino';
    var size = btn.now.size || btn.value.effectiveSize || 'medium';
    [].forEach.call(card.querySelectorAll('[data-btn="variant"],[data-btn="size"]'), function (x) {
      var now = x.getAttribute('data-btn') === 'variant' ? btn.now.variant : size;
      x.setAttribute('aria-checked', x.getAttribute('data-value') === now ? 'true' : 'false');
    });
  }
  function classes(el, list, on) {
    list.split(' ').forEach(function (c) { if (c) el.classList.toggle(c, on); });
  }
  function setButton(key, value) {
    if (!btn || !btn.on) return;
    btn.now[key] = value;
    if (key === 'variant' && btn.look) {
      Object.keys(btn.look).forEach(function (k) { classes(btn.el, btn.look[k], false); });
      classes(btn.el, btn.look[value] || '', true);
    }
    if (key === 'size') {
      ['sz-s', 'sz-m', 'sz-l'].forEach(function (c) { btn.el.classList.remove(c); });
      btn.el.classList.add('sz-' + value.charAt(0));
    }
    showCard();
    soon();
  }
  function askDestination() {
    if (!btn || !btn.on) return;
    btn.asking = true;
    buttonMessage(btn, 'pick', { href: btn.now.href });
  }
  window.vbDraftButtonPicked = function (token, href, destination) {
    if (!btn || !btn.on || token !== btn.token || !btn.asking) return;
    btn.asking = false;
    if (typeof href === 'string') {
      btn.now.href = href;
      btn.destination = destination || href;
      showCard();
    }
    btn.label.focus();
  };
  function restoreButton(b) {
    b.el.setAttribute('class', b.cls);
    b.label.innerHTML = b.html;
  }
  function finishButton(keep) {
    var b = btn;
    if (!b) return;
    btn = null;
    if (!b.on) { buttonMessage(b, 'cancel'); return; }
    var l = b.label;
    var words = wordsOf(l).replace(/\s*\n\s*/g, ' ').trim();
    l.removeAttribute('contenteditable');
    l.removeAttribute('spellcheck');
    l.classList.remove('vb-editing');
    pick.el.classList.remove('vb-writing');
    var card = pick.el.querySelector('.vb-card');
    if (card) card.remove();
    drawPath(null);
    // Empty words keep the ones it had: a button is taken away in its block.
    var now = { label: words || b.value.label, href: b.now.href, variant: b.now.variant, size: b.now.size };
    var changed = now.label !== b.value.label || now.href !== b.value.href ||
      now.variant !== b.value.variant || (now.size || null) !== (b.value.size || null);
    if (keep && changed) {
      buttonMessage(b, 'commit', now);
      sent = b;
      l.textContent = now.label;
    } else {
      buttonMessage(b, 'cancel');
      restoreButton(b);
    }
    soon();
  }
  window.vbDraftButtoned = function (token, ok) {
    if (!sent || sent.token !== token) return;
    if (!ok) restoreButton(sent);
    sent = null;
  };
  // Pasted words come in as words, never with what they were copied with:
  // a browser without `plaintext-only` gets them so, and a button's words
  // stay on one line.
  document.addEventListener('paste', function (event) {
    var into = btn && btn.on ? btn.label : edit && edit.on ? edit.el : null;
    if (!into || !event.clipboardData || !into.contains(event.target)) return;
    var oneLine = !!(btn && btn.on);
    if (into.contentEditable === 'plaintext-only' && !oneLine) return;
    event.preventDefault();
    var text = event.clipboardData.getData('text/plain') || '';
    document.execCommand('insertText', false, oneLine ? text.replace(/\s*\n\s*/g, ' ') : text);
  }, true);
  // A press on the toolbar, its menus or the card keeps the words being
  // written in focus.
  document.addEventListener('mousedown', function (event) {
    if (event.target.closest && event.target.closest('.vb-fmt,.vb-card,.vb-menu') &&
        !event.target.closest('input,textarea')) event.preventDefault();
  }, true);
  // The words being written and their toolbar (or card) are one session:
  // focus moving between them keeps it; leaving both ends it (written),
  // unless the editor's picker is open for it.
  function inSession(node) {
    if (!node || !node.closest) return false;
    if (edit && edit.on) return edit.el.contains(node) || !!node.closest('.vb-fmt,.vb-menu');
    if (btn && btn.on) return btn.label.contains(node) || !!node.closest('.vb-card');
    return false;
  }
  document.addEventListener('keydown', function (event) {
    if (!pic || event.key !== 'Escape' || (event.target.closest && event.target.closest('.vb-card'))) return;
    event.preventDefault();
    event.stopPropagation();
    if (pic.panning) framePhoto(false);
    else endPhoto();
  }, true);
  document.addEventListener('focusout', function (event) {
    if (!inSession(event.target) || inSession(event.relatedTarget)) return;
    if (edit && edit.on && !edit.asking) done(true);
    else if (btn && btn.on && !btn.asking) finishButton(true);
  }, true);
  document.addEventListener('keydown', function (event) {
    if (!inSession(event.target)) return;
    event.stopPropagation();
    var menu = pick.el.querySelector('.vb-menu');
    if (event.key === 'Escape') {
      event.preventDefault();
      if (menu) {
        var opener = pick.el.querySelector('[data-menu][aria-expanded]');
        closeMenus();
        if (opener) opener.focus();
      } else if (edit) done(false);
      else finishButton(false);
      return;
    }
    if (edit) {
      var shortcut = (event.metaKey || event.ctrlKey) &&
        { b: 'bold', i: 'italic', u: 'underline' }[event.key.toLowerCase()];
      if (shortcut) { event.preventDefault(); toggle(shortcut); return; }
    }
    if (event.key === 'Enter' && (event.metaKey || event.ctrlKey ||
        (btn && event.target === btn.label && !event.shiftKey))) {
      event.preventDefault();
      if (edit) done(true); else finishButton(true);
      return;
    }
    // Tab goes from the words to their controls and around them, back to
    // the words.
    if (event.key === 'Tab') {
      var holder = pick.el.querySelector(edit ? '.vb-fmt' : '.vb-card');
      var buttons = holder ? [].slice.call(holder.querySelectorAll('button')) : [];
      var open = edit && pick.el.querySelector('.vb-menu');
      if (open) buttons = buttons.concat([].slice.call(open.querySelectorAll('button')));
      if (!buttons.length) return;
      var stops = [edit ? edit.el : btn.label].concat(buttons);
      var at = stops.indexOf(event.target);
      if (at < 0) at = 0;
      event.preventDefault();
      stops[(at + (event.shiftKey ? stops.length - 1 : 1)) % stops.length].focus();
    }
  }, true);
  // The carousels show the slide picked in the editor's panel, as on the
  // canvas (`vbDraftSlides({blockId: index}, instant)`; instant when the
  // page has just been drawn), and a turn of one with its arrows or dots
  // picks that slide in the panel (`vbDraftSlide`).
  var slides = {};
  window.vbDraftSlides = function (wanted, instant) {
    slides = wanted || {};
    [].forEach.call(document.querySelectorAll('[data-block-id]'), function (block) {
      var id = block.getAttribute('data-block-id');
      if (!(id in slides)) return;
      [].forEach.call(block.querySelectorAll('[data-car]'), function (c) {
        var on = c.querySelector(':scope>.car-slide.on');
        if (on && +on.getAttribute('data-slide') === slides[id]) return;
        if (instant) {
          c.vbDur = c.vbDur || c.style.getPropertyValue('--car-dur');
          c.style.setProperty('--car-dur', '0ms');
        }
        c.dispatchEvent(new CustomEvent('car:go', { detail: slides[id] }));
      });
    });
  };
  document.addEventListener('car:shown', function (event) {
    var c = event.target;
    if (c.vbDur) {
      var dur = c.vbDur;
      c.vbDur = null;
      requestAnimationFrame(function () { c.style.setProperty('--car-dur', dur); });
    }
    soon();
    var block = part(c), id = block && block.getAttribute('data-block-id');
    if (!id || slides[id] === event.detail) return;
    slides[id] = event.detail;
    send('vbDraftSlide', [id, event.detail], { type: 'vb-draft-slide', id: id, index: event.detail });
  });
  // Dragging a handle of the picked block: the block takes the new height,
  // padding or space as it goes (its own style: the height, `--sp-t` and
  // `--sp-b` its family reads or its wrapper's padding, `--gap`), and the
  // editor writes it once, when the drag ends (`vbDraftHeight`,
  // `vbDraftPadding`, `vbDraftGap`: begin at the first step, then commit or
  // cancel), as the panel writes the same fields. The page puts the block
  // back if the write is refused (`vbDraftSized(false)`); Escape lets the
  // drag go; a double click takes the value back (`reset`): the height to
  // its content's, a padding to its default, the space to the theme's.
  //
  // What the page does while a drag goes is what the server draws for that
  // value, so the block is seen as it will be (owner, 2026-12-10: «los
  // cambios igual deben verse inline en el momento»): a minimum takes the
  // server's `minh`, and a carousel that keeps its proportions under its
  // design width (`.car-fit`) is dragged in its design's pixels (`--chh`),
  // the value the panel shows and the editor writes.
  //
  // The height snaps to 10 px and to its magnets, within 8 px (Shift: none):
  // the content (a block with a minimum height), the window under the header,
  // the photo whole and, for a slide or a canvas, its design. A block with a
  // minimum height stops at its content: under it the value is «Auto», never
  // a height that does not show. A padding goes by 8 px (Shift: 1 px; ⌥ or
  // Alt: both sides), the space by 4 px (Shift: 1 px).
  //
  // A Text's sides (stage 5, 2026-12-10) move together, the text centered:
  // its width goes by 10 px, the panel's step, within its range, pulled to
  // 640, 800 and 1000 within 12 px (Shift: none), and is drawn as the server
  // draws its «Ancho máximo», `min(Wpx,100%)` (`vbDraftWidth`). Wider than
  // its column, the text shows at the column's width, and its value says so.
  var sizing = null, sized = null;
  var snapLine = document.createElement('div');
  snapLine.className = 'vb-snap';
  snapLine.appendChild(document.createElement('b'));
  document.body.appendChild(snapLine);
  // A handle dragged with a mouse shows its keys, as the editor's canvas.
  var keysStrip = document.createElement('div');
  keysStrip.className = 'vb-keys';
  keysStrip.setAttribute('aria-hidden', 'true');
  document.body.appendChild(keysStrip);
  function showKeys(s) {
    var list = s.kind === 'height' ? [['⇧', 'sin imanes'], ['Esc', 'como estaba'], ['Doble clic', 'automático']]
      : s.kind === 'width' ? [['⇧', 'sin imanes'], ['Esc', 'como estaba'], ['Doble clic', widthBack()]]
      : s.kind === 'padding' ? [['⇧', 'de a 1 px'], [MAC ? '⌥' : 'Alt', 'arriba y abajo'], ['Esc', 'como estaba'],
        ['Doble clic', meta.padding.only ? 'como en todos los tamaños' : 'por defecto']]
      : [['⇧', 'de a 1 px'], ['Esc', 'como estaba'], ['Doble clic', 'la del tema']];
    keysStrip.textContent = '';
    list.forEach(function (k) {
      var item = document.createElement('span'), key = document.createElement('kbd');
      key.textContent = k[0];
      item.appendChild(key);
      item.appendChild(document.createTextNode(k[1]));
      keysStrip.appendChild(item);
    });
    keysStrip.classList.add('vb-on');
  }
  // The page as it is when no handle is held.
  function unsize() {
    document.documentElement.classList.remove('vb-sizing', 'vb-sizing-x');
    showSnap(null);
    keysStrip.classList.remove('vb-on');
  }
  // The widths a Text's sides are pulled to: 640, 800 and 1000, and the
  // width a new Text takes, within the field's range.
  function widthMagnets() {
    var list = [640, 800, 1000], def = meta.width['default'];
    if (def != null && list.indexOf(Math.round(def)) < 0) list.push(Math.round(def));
    return list.filter(function (at) {
      return at >= (meta.width.min || 200) && at <= (meta.width.max || 1200);
    }).map(function (at) {
      return { at: at, label: def != null && at === Math.round(def) ? 'por defecto' : '' };
    });
  }
  function dragMessage(s, phase, value) {
    var v = value === undefined ? null : value;
    if (s.kind === 'height') {
      send('vbDraftHeight', [s.id, phase, v], { type: 'vb-draft-height', id: s.id, phase: phase, value: v });
    } else if (s.kind === 'padding') {
      send('vbDraftPadding', [s.id, phase, s.side, v],
        { type: 'vb-draft-padding', id: s.id, phase: phase, side: s.side, value: v });
    } else if (s.kind === 'width') {
      send('vbDraftWidth', [s.id, phase, v], { type: 'vb-draft-width', id: s.id, phase: phase, value: v });
    } else {
      send('vbDraftGap', [s.id, phase, v], { type: 'vb-draft-gap', id: s.id, phase: phase, value: v });
    }
  }
  function restoreSize(s) {
    if (!s) return;
    [[s.el, s.style], [s.child, s.childStyle], [s.srf, s.srfStyle], [s.txt, s.txtStyle]].forEach(function (pair) {
      if (!pair[0]) return;
      if (pair[1] === null) pair[0].removeAttribute('style'); else pair[0].setAttribute('style', pair[1]);
    });
    if (s.el && s.cls != null) s.el.setAttribute('class', s.cls);
    (s.hinted || []).forEach(function (h) {
      if (h.cls === null) h.el.removeAttribute('class'); else h.el.setAttribute('class', h.cls);
      if (h.style === null) h.el.removeAttribute('style'); else h.el.setAttribute('style', h.style);
    });
    soon();
  }
  // The family's own elements as the server draws them with a height or
  // without one, and once a padding is set (`BlockRenderContext.sizeHints`).
  function hintsOf(el) {
    return [].map.call(el.querySelectorAll('[data-vb-sized],[data-vb-unsized],[data-vb-sized-height],[data-vb-padded]'),
      function (e) { return { el: e, cls: e.getAttribute('class'), style: e.getAttribute('style') }; });
  }
  function sizeHinted(s, sized, height) {
    (s.hinted || []).forEach(function (h) {
      var e = h.el, add = e.getAttribute('data-vb-sized'), drop = e.getAttribute('data-vb-unsized');
      if (add) add.split(' ').forEach(function (c) { e.classList.toggle(c, sized); });
      if (drop) drop.split(' ').forEach(function (c) { e.classList.toggle(c, !sized); });
      if (e.hasAttribute('data-vb-sized-height')) e.style.height = sized ? height + 'px' : '';
    });
  }
  // A slide show that goes with its composition takes the server's
  // proportions (`car-fit`) with its first height: its design widths come
  // with the draft (`data-vb-fit`), and the drag goes on in its design's
  // pixels from where it is.
  function startFit(s) {
    var el = s.el;
    el.classList.add('car-fit');
    el.getAttribute('data-vb-fit').split(';').forEach(function (pair) {
      var at = pair.indexOf(':');
      if (at > 0) el.style.setProperty(pair.slice(0, at), pair.slice(at + 1));
    });
    el.style.setProperty('--chh', '1000');
    var k = el.getBoundingClientRect().height / 1000;
    if (!(k > 0)) return;
    s.fit = true;
    s.scale = k;
    s.from = Math.round(s.from / k);
    s.to = s.from;
    el.style.setProperty('--chh', String(s.from));
    s.magnets = heightMagnets(s);
  }
  // A block with a minimum height, as tall as its content: measured with
  // its minimum taken off for an instant.
  function naturalHeight(el) {
    var was = el.style.minHeight;
    el.style.minHeight = '0px';
    var h = el.getBoundingClientRect().height;
    el.style.minHeight = was;
    return h;
  }
  // The height at which the block's photo shows whole: its widest image,
  // when it spans most of the block.
  function photoHeight(el) {
    var width = el.getBoundingClientRect().width, best = null;
    [].forEach.call(el.querySelectorAll('img'), function (img) {
      if (!img.naturalWidth || !img.naturalHeight || !img.getClientRects().length) return;
      var w = img.getBoundingClientRect().width;
      if (w < width * 0.6 || (best && w <= best.w)) return;
      best = { w: w, h: Math.round(width * img.naturalHeight / img.naturalWidth) };
    });
    return best ? best.h : null;
  }
  // In the drag's units: the page's pixels over the design's (`s.scale`).
  function heightMagnets(s) {
    var list = [], k = s.scale || 1;
    if (s.natural != null) list.push({ label: 'Contenido', at: Math.round(s.natural) });
    var screen = Math.round((innerHeight - cover()) / k);
    if (screen > 0) list.push({ label: 'Pantalla', at: screen });
    var photo = photoHeight(s.el);
    if (photo) list.push({ label: 'Foto', at: Math.round(photo / k) });
    if (meta.height.design && s.was) list.push({ label: 'Diseño', at: Math.round(s.was) });
    return list;
  }
  function startDrag(event, kind, side) {
    if (event.button !== 0 || !event.isPrimary || !pick.target || !meta || edit || sizing || moving) return;
    if (!meta[kind]) return;
    var txt = kind === 'width' ? widthOf(pick.target) : null;
    if (kind === 'width' && !txt) return;
    event.preventDefault();
    event.stopPropagation();
    // The page takes the keys, as a click in it does: Escape lets the drag
    // go (where the editor holds them, it passes Escape on: `vbDraftKey`).
    if (!document.hasFocus()) window.focus();
    var el = pick.target, child = el.firstElementChild, srf = el.querySelector(':scope>.srf');
    var s = {
      kind: kind, side: side || null, id: el.getAttribute('data-block-id'), el: el,
      child: kind === 'height' && child && child.style.height ? child : null, srf: srf,
      style: el.getAttribute('style'), childStyle: child ? child.getAttribute('style') : null,
      srfStyle: srf ? srf.getAttribute('style') : null, cls: el.getAttribute('class'), hinted: hintsOf(el),
      txt: txt, txtStyle: txt ? txt.getAttribute('style') : null, mouse: event.pointerType === 'mouse',
      x: event.clientX, y: event.clientY, begun: false, auto: false, hit: null, scale: 1, fit: false
    };
    if (kind === 'height') {
      s.from = Math.round(el.getBoundingClientRect().height);
      s.exact = !!meta.height.exact;
      s.was = meta.height.value;
      if (s.exact && el.classList.contains('car-fit')) {
        // Drawn at a share of its design height under its design width.
        var design = parseFloat(getComputedStyle(el).getPropertyValue('--chh'));
        var shown = el.getBoundingClientRect().height;
        if (design > 0 && shown > 0) {
          s.fit = true;
          s.scale = shown / design;
          s.from = Math.round(design);
        }
      }
      s.natural = s.exact ? null : naturalHeight(el);
      s.magnets = heightMagnets(s);
    } else if (kind === 'padding') {
      s.from = Math.round(meta.padding[side]);
    } else if (kind === 'width') {
      // From the width it shows: a value wider than its column shows at
      // the column's.
      var tr = txt.getBoundingClientRect();
      s.from = Math.round(tr.width);
      s.left0 = tr.left - el.getBoundingClientRect().left;
      s.width0 = tr.width;
      s.magnets = widthMagnets();
    } else {
      s.from = Math.round(meta.gap.value);
    }
    s.to = s.from;
    sizing = s;
    sized = null;
    document.documentElement.classList.add('vb-sizing');
    if (kind === 'width') document.documentElement.classList.add('vb-sizing-x');
    soon();
  }
  // The block as the drag leaves it, in its own style.
  function applySize(s) {
    if (s.kind === 'height') {
      sizeHinted(s, !s.auto, s.to);
      if (s.fit) {
        s.el.style.setProperty('--chh', String(s.to));
      } else if (s.exact) {
        s.el.style.height = s.to + 'px';
        if (s.child) s.child.style.height = s.to + 'px';
      } else {
        s.el.style.minHeight = s.auto ? '0px' : s.to + 'px';
        // As the server draws a minimum (`minh`): its content laid out in
        // it, not left at its top.
        if (s.auto) s.el.setAttribute('class', s.cls); else s.el.classList.add('minh');
      }
    } else if (s.kind === 'padding') {
      (s.hinted || []).forEach(function (h) {
        var cls = h.el.getAttribute('data-vb-padded');
        if (cls) cls.split(' ').forEach(function (c) { h.el.classList.add(c); });
      });
      var wrap = s.el.getAttribute('data-pad') === 'wrap';
      (s.side === 'both' ? ['top', 'bottom'] : [s.side]).forEach(function (side) {
        if (wrap) (s.srf || s.el).style[side === 'top' ? 'paddingTop' : 'paddingBottom'] = s.to + 'px';
        else s.el.style.setProperty(side === 'top' ? '--sp-t' : '--sp-b', s.to + 'px');
      });
    } else if (s.kind === 'width') {
      s.txt.style.width = 'min(' + s.to + 'px,100%)';
    } else {
      s.el.style.setProperty('--gap', s.to + 'px');
    }
  }
  // The magnet a height drag is on, as a line across the block (a width
  // says its own on its value).
  function showSnap(s) {
    if (!s || !s.hit || s.kind === 'width') { snapLine.style.display = 'none'; return; }
    var r = s.el.getBoundingClientRect(), label = snapLine.firstChild;
    snapLine.style.display = 'block';
    snapLine.style.left = r.left + 'px';
    snapLine.style.width = r.width + 'px';
    snapLine.style.top = (r.top + s.hit.at * (s.scale || 1)) + 'px';
    snapLine.style.borderColor = (meta && meta.accent) || '#0b57d0';
    label.textContent = s.hit.label + ' · ' + Math.round(s.hit.at);
    label.style.background = (meta && meta.accent) || '#0b57d0';
    label.style.color = (meta && meta.onAccent) || '#fff';
  }
  document.addEventListener('pointermove', function (event) {
    var s = sizing;
    if (!s || !event.isPrimary) return;
    event.preventDefault();
    // A side of a Text moves out to the right on the right, to the left on
    // the left.
    var dy = s.kind === 'width'
      ? (event.clientX - s.x) * (s.side === 'left' ? -1 : 1)
      : event.clientY - s.y;
    if (!s.begun) {
      if (Math.abs(dy) < 3) return;
      // Which padding moves is decided as the drag starts: ⌥ (Alt), both.
      if (s.kind === 'padding' && event.altKey) s.side = 'both';
      if (s.kind === 'height' && s.exact && !s.fit && s.el.hasAttribute('data-vb-fit')) startFit(s);
      // The editor leases the value at the first step, not at a mere press
      // (a double click asks for its default instead).
      s.begun = true;
      dragMessage(s, 'begin');
      if (s.mouse) showKeys(s);
    }
    // Both sides move: the width changes twice what one does.
    var v = s.kind === 'width' ? s.from + 2 * dy : s.from + dy / (s.scale || 1);
    if (s.kind === 'height') {
      var hit = null, reach = 8 / (s.scale || 1);
      if (!event.shiftKey) {
        s.magnets.forEach(function (m) {
          var d = Math.abs(v - m.at);
          if (d <= reach && (!hit || d < Math.abs(v - hit.at))) hit = m;
        });
      }
      v = hit ? hit.at : Math.round(v / 10) * 10;
      if (!s.exact && (v <= s.natural + 4 || s.natural >= meta.height.max)) {
        s.auto = true;
        v = Math.round(s.natural);
        hit = { label: 'Contenido', at: v };
      } else {
        s.auto = false;
        var low = s.exact ? meta.height.min : Math.max(meta.height.min, Math.ceil(s.natural));
        v = Math.max(low, Math.min(meta.height.max, v));
        if (hit && hit.at !== v) hit = null;
      }
      s.hit = hit;
    } else if (s.kind === 'width') {
      var near = null;
      if (!event.shiftKey) {
        s.magnets.forEach(function (m) {
          var d = Math.abs(v - m.at);
          if (d <= 12 && (!near || d < Math.abs(v - near.at))) near = m;
        });
      }
      v = near ? near.at : Math.round(v / 10) * 10;
      v = Math.max(meta.width.min || 200, Math.min(meta.width.max || 1200, v));
      s.hit = near && near.at === v ? near : null;
    } else {
      var step = event.shiftKey ? 1 : s.kind === 'padding' ? 8 : 4;
      var top = s.kind === 'padding' ? meta.padding.max || 240 : meta.gap.max || 200;
      v = Math.max(0, Math.min(top, Math.round(v / step) * step));
    }
    if (v === s.to && s.begun && s.kind !== 'height') return;
    s.to = v;
    applySize(s);
    showSnap(s);
    soon();
  }, true);
  function endDrag() {
    var s = sizing;
    if (!s) return;
    sizing = null;
    unsize();
    if (!s.begun) { restoreSize(s); return; }
    dragged = Date.now();
    if (s.kind === 'height' && s.auto) {
      // Down to its content the block is as tall as its content: «Auto».
      dragMessage(s, 'cancel');
      if (s.was == null) { restoreSize(s); return; }
      sized = s;
      dragMessage(s, 'reset');
      return;
    }
    if (s.to === s.from) { dragMessage(s, 'cancel'); restoreSize(s); return; }
    sized = s;
    dragMessage(s, 'commit', s.to);
  }
  document.addEventListener('pointerup', endDrag, true);
  document.addEventListener('pointercancel', function () { letSizeGo(); }, true);
  // A release the page never sees (outside its frame) ends the drag too.
  addEventListener('blur', endDrag);
  function letSizeGo() {
    var s = sizing;
    if (!s) return false;
    sizing = null;
    unsize();
    if (s.begun) { dragged = Date.now(); dragMessage(s, 'cancel'); }
    restoreSize(s);
    return true;
  }
  document.addEventListener('keydown', function (event) {
    if (event.key === 'Escape' && sizing) {
      event.preventDefault();
      event.stopPropagation();
      letSizeGo();
    }
  }, true);
  // The double click's result is seen at once, as the server will draw it,
  // where the page knows it (a value common to every size); the editor
  // writes it (`reset`) and the page puts it back if that is refused.
  function resetDrag(kind, side) {
    if (!pick.target || !meta || !meta[kind] || edit || sizing) return;
    var el = pick.target, child = el.firstElementChild, srf = el.querySelector(':scope>.srf');
    var s = {
      kind: kind, side: side || null, id: el.getAttribute('data-block-id'), el: el, reset: true,
      child: kind === 'height' && child && child.style.height ? child : null, srf: srf,
      style: el.getAttribute('style'), childStyle: child ? child.getAttribute('style') : null,
      srfStyle: srf ? srf.getAttribute('style') : null, cls: el.getAttribute('class'), hinted: hintsOf(el)
    };
    if (kind === 'width') {
      // Every size's width where this size has its own (none: as wide as
      // its column), the width a new Text takes otherwise.
      s.txt = widthOf(el);
      s.txtStyle = s.txt ? s.txt.getAttribute('style') : null;
      var back = meta.width.only ? meta.width.base : meta.width['default'];
      if (s.txt && back == null) s.txt.style.removeProperty('width');
      else if (s.txt) s.txt.style.width = 'min(' + Math.round(back) + 'px,100%)';
    } else if (!meta[kind].only) {
      if (kind === 'height') {
        el.style.removeProperty('height');
        el.style.removeProperty('min-height');
        if (s.child) s.child.style.removeProperty('height');
        el.classList.remove('minh');
        if (el.classList.contains('car-fit')) {
          el.classList.remove('car-fit');
          ['--chh', '--chm', '--cht', '--chd'].forEach(function (name) { el.style.removeProperty(name); });
        }
        sizeHinted(s, false, 0);
      } else if (kind === 'padding') {
        var wrap = el.getAttribute('data-pad') === 'wrap';
        (s.side === 'both' ? ['top', 'bottom'] : [s.side]).forEach(function (one) {
          if (wrap) (srf || el).style[one === 'top' ? 'paddingTop' : 'paddingBottom'] = '';
          else el.style.removeProperty(one === 'top' ? '--sp-t' : '--sp-b');
        });
      } else {
        el.style.setProperty('--gap', Math.round(meta.gap.default) + 'px');
      }
    }
    s.was = JSON.parse(JSON.stringify(meta[kind]));
    if (!meta[kind].only) keepSize(s);
    sized = s;
    dragMessage(s, 'reset');
    soon();
  }
  // The values a written drag left until the page is drawn again.
  function keepSize(s) {
    if (!s || !meta) return;
    if (s.reset) {
      if (s.kind === 'height' && meta.height) meta.height.value = null;
      if (s.kind === 'padding' && meta.padding) {
        if (s.side !== 'bottom') meta.padding.top = meta.padding.topDefault;
        if (s.side !== 'top') meta.padding.bottom = meta.padding.bottomDefault;
      }
      if (s.kind === 'gap' && meta.gap) meta.gap.value = meta.gap.default;
      if (s.kind === 'width' && meta.width) {
        meta.width.value = meta.width.only ? meta.width.base : meta.width['default'];
      }
      return;
    }
    if (s.kind === 'height' && meta.height) meta.height.value = s.auto ? null : s.to;
    if (s.kind === 'padding' && meta.padding) {
      if (s.side !== 'bottom') meta.padding.top = s.to;
      if (s.side !== 'top') meta.padding.bottom = s.to;
    }
    if (s.kind === 'gap' && meta.gap) meta.gap.value = s.to;
    if (s.kind === 'width' && meta.width) meta.width.value = s.to;
  }
  window.vbDraftSized = function (ok) {
    if (ok) { keepSize(sized); sized = null; soon(); return; }
    // Refused at the start (the block cannot be changed now) or at the end.
    var s = sizing || sized;
    if (sizing) { sizing = null; unsize(); }
    sized = null;
    if (s && s.reset && s.was && meta) meta[s.kind] = s.was;
    restoreSize(s);
  };
  // What each handle says, where it is, as the block is now or as a drag
  // leaves it.
  function chipText(c, main, small) {
    c.textContent = main;
    if (!small) return;
    var x = document.createElement('small');
    x.textContent = small;
    c.appendChild(x);
  }
  function layoutHandles(r) {
    if (!meta) return;
    var h = r.height, s = sizing || sized;
    var live = function (kind) { return s && s.kind === kind && s.begun ? s : null; };
    // The handle held (pressed, dragged or being written) and its band.
    if (s) pick.el.setAttribute('data-held', s.kind); else pick.el.removeAttribute('data-held');
    pick.el.classList.toggle('vb-dragging', !!(s && s.begun));
    // A block thinner than its bands (a divider, 1 px) has them outside it,
    // above and below, the space after it under them: on it they lay one
    // over another and a press on the padding took the space.
    var sizes = {};
    [].forEach.call(pick.el.querySelectorAll('.vb-pad'), function (band) {
      var side = band.getAttribute('data-side'), d = s && s.kind === 'padding' && !s.reset ? s : null;
      var moving = !!(d && (d.side === side || d.side === 'both'));
      sizes[side] = Math.max(8, Math.round(moving ? d.to : meta.padding[side]));
    });
    var thin = sizes.top != null && sizes.bottom != null && h < sizes.top + sizes.bottom;
    [].forEach.call(pick.el.querySelectorAll('.vb-pad'), function (band) {
      var side = band.getAttribute('data-side'), d = s && s.kind === 'padding' && !s.reset ? s : null;
      var moving = !!(d && (d.side === side || d.side === 'both'));
      var v = Math.round(moving ? d.to : meta.padding[side]);
      var size = Math.max(8, v);
      band.style.height = size + 'px';
      band.style.top = (side === 'top' ? (thin ? -size : 0) : (thin ? h : h - size)) + 'px';
      band.classList.toggle('vb-on', moving);
      var def = Math.round(meta.padding[side + 'Default']);
      chipText(band.firstChild, (side === 'top' ? 'Arriba ' : 'Abajo ') + v,
        (v === def ? 'por defecto' : def + ' por defecto') + ' · ' + (meta.padding.only || 'Común'));
    });
    var gap = pick.el.querySelector('.vb-gap');
    if (gap && meta.gap) {
      var g = s && s.kind === 'gap' && !s.reset ? s : null, gv = Math.round(g ? g.to : meta.gap.value);
      gap.classList.toggle('vb-on', !!g);
      gap.style.top = (h + (thin ? sizes.bottom : 0)) + 'px';
      gap.style.height = Math.max(8, gv) + 'px';
      chipText(gap.firstChild, 'Separación · ' + gv,
        (gv === Math.round(meta.gap.default) ? 'la del tema · ' : '') + (meta.gap.only || 'Común'));
    }
    var edge = pick.el.querySelector('.vb-edge');
    if (edge && meta.height) {
      var e = live('height'), only = meta.height.only;
      if (e && e.auto) {
        chipText(edge.firstChild, 'Auto · ' + Math.round(e.natural), 'contenido + relleno' + (only ? ' · ' + only : ''));
      } else if (e) {
        chipText(edge.firstChild, e.to + ' px', (e.exact
          ? (e.was ? 'exacto · era ' + Math.round(e.was) : 'exacto')
          : '+' + Math.round(e.to - e.natural) + ' sobre el contenido') + (only ? ' · ' + only : ''));
      } else if (meta.height.value == null) {
        chipText(edge.firstChild, 'Auto · ' + Math.round(h), only);
      } else if (!meta.height.exact && Math.round(h) > Math.round(meta.height.value) + 1) {
        // A minimum its content passes: the block is as tall as its content.
        chipText(edge.firstChild, 'Auto · ' + Math.round(h),
          'mínimo ' + Math.round(meta.height.value) + (only ? ' · ' + only : ''));
      } else {
        // The saved value, as the panel says it: a carousel drawn at a share
        // of its design height says its design's.
        chipText(edge.firstChild, Math.round(meta.height.exact ? meta.height.value : h) + ' px', only);
      }
    }
    layoutWidth(r, live('width'));
  }
  // The Text's sides where it is drawn now: its box, a pill on each side at
  // half its height and, while dragged ([w]), the sides it had. The value
  // says what the panel holds, and the width it shows where its column is
  // narrower.
  function layoutWidth(r, w) {
    var box = pick.el.querySelector('.vb-wbox'), txt = box && widthOf(pick.target);
    if (!box || !txt || !meta.width) return;
    var t = txt.getBoundingClientRect(), left = t.left - r.left, top = t.top - r.top;
    box.style.left = left + 'px';
    box.style.top = (top - 6) + 'px';
    box.style.width = t.width + 'px';
    box.style.height = (t.height + 12) + 'px';
    box.classList.toggle('vb-on', !!w);
    var seen = Math.round(t.width), value = w ? w.to : meta.width.value;
    [].forEach.call(pick.el.querySelectorAll('.vb-wid'), function (pill) {
      pill.style.left = (pill.getAttribute('data-side') === 'left' ? left : left + t.width) + 'px';
      pill.style.top = (top + t.height / 2) + 'px';
      pill.setAttribute('aria-valuenow', String(Math.round(value == null ? seen : value)));
    });
    var ghost = pick.el.querySelector('.vb-wghost');
    if (ghost) {
      ghost.classList.toggle('vb-on', !!w && w.to !== w.from);
      if (w) {
        ghost.style.left = w.left0 + 'px';
        ghost.style.top = (top - 6) + 'px';
        ghost.style.width = w.width0 + 'px';
        ghost.style.height = (t.height + 12) + 'px';
        var def = meta.width['default'];
        ghost.firstChild.textContent = w.from + (def != null && w.from === Math.round(def) ? ' · por defecto' : ' · antes');
      }
    }
    var chip = pick.el.querySelector('.vb-wid[data-side="right"] .vb-chip');
    if (!chip) return;
    var only = meta.width.only, notes = [];
    if (value != null && Math.round(value) > seen + 1) notes.push('se ve ' + seen);
    if (w) {
      if (w.hit && w.hit.label) notes.push(w.hit.label);
      notes.push(meta.width.value == null ? 'era sin máximo' : 'era ' + Math.round(meta.width.value));
      notes.push(only || 'Común');
      chipText(chip, w.to + ' px', notes.join(' · '));
    } else {
      if (value == null) notes.push('sin máximo');
      if (only) notes.push(only);
      chipText(chip, 'Ancho · ' + (value == null ? seen : Math.round(value)), notes.join(' · '));
    }
    // Where the window has no room past the text, the value goes inside it.
    // (Not `vb-in`: the store's video banner has that class.)
    chip.classList.remove('vb-flip');
    if (t.right + 22 + chip.offsetWidth > innerWidth - 8) chip.classList.add('vb-flip');
  }
  // Moving the picked canvas layer (a press inside it and a drag) or
  // resizing it (its corner grip): the layer follows the pointer in the
  // canvas's own units (`--x`/`--y`/`--w`/`--h`) and lands as the canvas
  // lands it (`landing`); the editor writes it when the drag ends, as the
  // canvas's direct manipulation (`vbDraftLayerDrag` begin / commit /
  // cancel), and the page puts it back if the write is refused
  // (`vbDraftLayered(false)`) or Escape lets it go. A press that does not
  // move is a click, which picks as always.
  var shifting = null, shifted = null;
  function layerMessage(m, phase, values) {
    send('vbDraftLayerDrag', [m.id, m.slide, m.layer, phase, m.mode, values || null],
      { type: 'vb-draft-layer-drag', id: m.id, slide: m.slide, layer: m.layer,
        phase: phase, mode: m.mode, values: values || null });
  }
  function unitsOf(el) {
    var st = el.style;
    return {
      x: parseFloat(st.getPropertyValue('--x')) || 0, y: parseFloat(st.getPropertyValue('--y')) || 0,
      w: parseFloat(st.getPropertyValue('--w')) || 0, h: parseFloat(st.getPropertyValue('--h')) || 0
    };
  }
  // How a layer of [set] lands, as `CanvasBlock` lands it: its center, then
  // its near edge, then its far edge pulled to the canvas's edges and middle
  // or to another layer's, within the document's distance in pixels
  // (`data-pull`), a line showing what it lined up with; otherwise to the
  // document's grid (`data-grid`, 0 when snapping is off). Kept inside the
  // canvas, or with a grab of it inside where the document lets layers
  // bleed (`data-bleed`). `null` for a layer the page cannot measure.
  function landing(el) {
    var u = unitsOf(el), set = el.closest('.cnv-set'), cnv = set && set.closest('.cnv');
    if (!(u.w > 0) || !el.offsetWidth || !cnv) return null;
    var s = el.offsetWidth / u.w, r = set.getBoundingClientRect();
    var dw = parseFloat(getComputedStyle(set).getPropertyValue('--dw')) || u.x + u.w;
    var dh = r.height / s;
    var grid = parseFloat(cnv.getAttribute('data-grid')), pull = parseFloat(cnv.getAttribute('data-pull'));
    var z = {
      u: u, s: s, dw: dw, dh: dh, rect: r, ox: r.left + Math.max(0, (r.width - dw * s) / 2),
      grid: grid >= 0 ? grid : 8, reach: (pull >= 0 ? pull : 6) / s,
      bleed: cnv.hasAttribute('data-bleed'),
      button: el.classList.contains('cl-btn') || el.classList.contains('cl-tbtn'),
      xs: [0, dw / 2, dw], ys: [0, dh / 2, dh]
    };
    [].forEach.call(set.querySelectorAll('[data-layer]'), function (other) {
      if (other === el || !other.getClientRects().length) return;
      var o = unitsOf(other);
      z.xs.push(o.x, o.x + o.w / 2, o.x + o.w);
      z.ys.push(o.y, o.y + o.h / 2, o.y + o.h);
    });
    return z;
  }
  // The nearest target within reach of [pos] plus each share of [size]
  // (the center, the near edge, the far edge, in that order on a tie).
  function pulled(pos, size, targets, z, shares) {
    var best = null;
    shares.forEach(function (k) {
      targets.forEach(function (t) {
        var d = Math.abs(pos + k * size - t);
        if (d <= z.reach && (!best || d < best.d)) best = { d: d, at: t - k * size, line: t };
      });
    });
    return best;
  }
  function gridded(v, z) {
    if (!(z.grid > 0)) return v;
    var g = Math.round(v / z.grid) * z.grid;
    return Math.abs(g - v) <= z.reach ? g : v;
  }
  function keptIn(v, size, room, z) {
    if (z.bleed) {
      var grab = Math.min(32, Math.max(12, size));
      return Math.max(grab - size, Math.min(v, room - grab));
    }
    return Math.max(0, Math.min(v, Math.max(0, room - size)));
  }
  var guides = ['x', 'y'].map(function (axis) {
    var el = document.createElement('div');
    el.className = 'vb-guide vb-guide-' + axis;
    document.body.appendChild(el);
    return el;
  });
  // The lines a landing lined up with, in units of [z]; `null` hides one.
  function showGuides(z, lineX, lineY) {
    var color = (meta && meta.accent) || '#1a73e8';
    [[guides[0], lineX], [guides[1], lineY]].forEach(function (g, i) {
      var el = g[0], at = g[1];
      el.style.display = at == null ? 'none' : 'block';
      if (at == null) return;
      el.style.background = color;
      if (i === 0) {
        el.style.left = (z.ox + at * z.s) + 'px';
        el.style.top = z.rect.top + 'px';
        el.style.height = z.rect.height + 'px';
      } else {
        el.style.top = (z.rect.top + at * z.s) + 'px';
        el.style.left = z.rect.left + 'px';
        el.style.width = z.rect.width + 'px';
      }
    });
  }
  function restoreLayer(m) {
    if (!m) return;
    if (m.style === null) m.el.removeAttribute('style'); else m.el.setAttribute('style', m.style);
    soon();
  }
  document.addEventListener('pointerdown', function (event) {
    if (event.button !== 0 || !event.isPrimary || edit || sizing || shifting || !layerPick.target || !layerSel) return;
    // A press on the picked block's own handles or bar is theirs.
    if (event.target.closest && event.target.closest('.vb-edge,.vb-pad,.vb-gap,.vb-wid,.vb-add,.vb-bar,.vb-menu')) return;
    var el = layerPick.target;
    var turn = !!(event.target.closest && event.target.closest('.vb-rot'));
    var grip = !turn && !!(event.target.closest && event.target.closest('.vb-grip'));
    var r = el.getBoundingClientRect();
    var inside = event.clientX >= r.left && event.clientX <= r.right &&
      event.clientY >= r.top && event.clientY <= r.bottom;
    if (!grip && !turn && !inside) return;
    var z = landing(el);
    if (!z) return;
    // Text and photos would start their own selection or drag.
    event.preventDefault();
    if (grip || turn) event.stopPropagation();
    var from = z.u;
    from.rotation = turnOf(el);
    // A turn goes around the layer's center, where its turned frame's is.
    var c = layerPick.el.getBoundingClientRect();
    var cx = c.left + c.width / 2, cy = c.top + c.height / 2;
    shifting = {
      id: pick.target.getAttribute('data-block-id'), slide: layerSel.slide, layer: layerSel.id,
      mode: turn ? 'rotate' : grip ? 'resize' : 'move', el: el, style: el.getAttribute('style'),
      from: from, to: null, sx: event.clientX, sy: event.clientY, z: z, lock: null, begun: false,
      cx: cx, cy: cy, a0: Math.atan2(event.clientY - cy, event.clientX - cx)
    };
  }, true);
  // Where the drag puts the layer: a place (Shift keeps it on one axis), a
  // size from the corner (Shift keeps its proportions; the canvas's
  // smallest frame, larger for a button) or a turn around its center
  // (Shift snaps to 15°), as the canvas does each.
  function shiftedTo(m, event) {
    var z = m.z, f = m.from, dx = (event.clientX - m.sx) / z.s, dy = (event.clientY - m.sy) / z.s;
    var lineX = null, lineY = null, to, hit;
    if (m.mode === 'rotate') {
      var a = Math.atan2(event.clientY - m.cy, event.clientX - m.cx);
      var deg = f.rotation + (a - m.a0) * 180 / Math.PI;
      if (event.shiftKey) deg = Math.round(deg / 15) * 15;
      deg = Math.round((((deg % 360) + 540) % 360 - 180) * 10) / 10;
      if (deg === -180) deg = 180;
      layerAngle.textContent = Math.round(deg) + '°';
      showGuides(z, null, null);
      return { rotation: deg };
    }
    var th = m.mode === 'resize' ? (f.rotation || 0) * Math.PI / 180 : 0;
    if (th) {
      // A turned layer grows in its own axes, and the corner opposite the
      // grip stays where it is: its place moves with its size.
      var minTW = z.button ? 120 : 40, minTH = z.button ? 44 : 32;
      var ldx = dx * Math.cos(th) + dy * Math.sin(th), ldy = dy * Math.cos(th) - dx * Math.sin(th);
      var tw = f.w + ldx, thh = f.h + ldy, tr = f.w / Math.max(f.h, 1);
      if (event.shiftKey) { if (Math.abs(ldx) >= Math.abs(ldy)) thh = tw / tr; else tw = thh * tr; }
      tw = Math.max(minTW, Math.min(tw, 20000));
      thh = Math.max(minTH, Math.min(thh, 20000));
      var hx = (tw - f.w) / 2, hy = (thh - f.h) / 2;
      var mx = f.x + f.w / 2 + hx * Math.cos(th) - hy * Math.sin(th);
      var my = f.y + f.h / 2 + hx * Math.sin(th) + hy * Math.cos(th);
      to = { x: Math.round(mx - tw / 2), y: Math.round(my - thh / 2), w: Math.round(tw), h: Math.round(thh) };
      if (!z.bleed) { to.x = Math.max(0, to.x); to.y = Math.max(0, to.y); }
      showGuides(z, null, null);
      return to;
    }
    if (m.mode === 'move') {
      if (event.shiftKey) {
        if (!m.lock) m.lock = Math.abs(dx) >= Math.abs(dy) ? 'x' : 'y';
      } else {
        m.lock = null;
      }
      if (m.lock === 'x') dy = 0;
      if (m.lock === 'y') dx = 0;
      var x = f.x + dx, y = f.y + dy;
      hit = m.lock === 'y' ? null : pulled(x, f.w, z.xs, z, [0.5, 0, 1]);
      if (hit) { x = hit.at; lineX = hit.line; } else if (m.lock !== 'y') x = gridded(x, z);
      hit = m.lock === 'x' ? null : pulled(y, f.h, z.ys, z, [0.5, 0, 1]);
      if (hit) { y = hit.at; lineY = hit.line; } else if (m.lock !== 'x') y = gridded(y, z);
      to = { x: Math.round(keptIn(x, f.w, z.dw, z)), y: Math.round(keptIn(y, f.h, z.dh, z)) };
      if (lineX != null && Math.abs(to.x - Math.round(x)) > 0) lineX = null;
      if (lineY != null && Math.abs(to.y - Math.round(y)) > 0) lineY = null;
    } else {
      var minW = z.button ? 120 : 40, minH = z.button ? 44 : 32;
      var right = f.x + f.w + dx, bottom = f.y + f.h + dy, w, h;
      var ratio = f.w / Math.max(f.h, 1);
      var byWidth = !event.shiftKey || Math.abs(dx) >= Math.abs(dy);
      var byHeight = !event.shiftKey || !byWidth;
      if (byWidth) {
        hit = pulled(right, 0, z.xs, z, [0]);
        right = hit ? hit.at : gridded(right, z);
        if (hit) lineX = hit.line;
      }
      if (byHeight) {
        hit = pulled(bottom, 0, z.ys, z, [0]);
        bottom = hit ? hit.at : gridded(bottom, z);
        if (hit) lineY = hit.line;
      }
      w = right - f.x;
      h = bottom - f.y;
      if (event.shiftKey) {
        if (byWidth) h = w / ratio; else w = h * ratio;
      }
      var maxW = z.bleed ? 20000 : Math.max(minW, z.dw - f.x);
      var maxH = z.bleed ? 20000 : Math.max(minH, z.dh - f.y);
      to = {
        w: Math.round(Math.max(minW, Math.min(w, maxW))),
        h: Math.round(Math.max(minH, Math.min(h, maxH)))
      };
      if (lineX != null && to.w !== Math.round(w)) lineX = null;
      if (lineY != null && to.h !== Math.round(h)) lineY = null;
    }
    showGuides(z, lineX, lineY);
    return to;
  }
  document.addEventListener('pointermove', function (event) {
    var m = shifting;
    if (!m || !event.isPrimary) return;
    if (!m.begun) {
      if (Math.abs(event.clientX - m.sx) < 4 && Math.abs(event.clientY - m.sy) < 4) return;
      m.begun = true;
      document.documentElement.classList.add('vb-moving');
      if (m.mode === 'rotate') layerPick.el.classList.add('vb-rotating');
      layerMessage(m, 'begin');
    }
    event.preventDefault();
    var to = shiftedTo(m, event);
    m.to = to;
    Object.keys(to).forEach(function (k) {
      if (k === 'rotation') m.el.style.setProperty('rotate', to[k] + 'deg');
      else m.el.style.setProperty('--' + k, to[k]);
    });
    soon();
  }, true);
  function stopShifting() {
    shifting = null;
    showGuides(null, null, null);
    document.documentElement.classList.remove('vb-moving');
    layerPick.el.classList.remove('vb-rotating');
  }
  function endShifting() {
    var m = shifting;
    if (!m) return;
    stopShifting();
    if (!m.begun) return;
    dragged = Date.now();
    var to = m.to || {};
    if (Object.keys(to).every(function (k) { return to[k] === m.from[k]; })) {
      layerMessage(m, 'cancel');
      restoreLayer(m);
      return;
    }
    shifted = m;
    layerMessage(m, 'commit', to);
  }
  document.addEventListener('pointerup', endShifting, true);
  // The browser took the finger (a scroll, a second finger): the layer goes
  // back where it was.
  document.addEventListener('pointercancel', function () { letGo(); }, true);
  addEventListener('blur', endShifting);
  // Escape lets a drag go: the layer goes back where it was.
  function letGo() {
    var m = shifting;
    if (!m) return false;
    stopShifting();
    if (m.begun) {
      dragged = Date.now();
      layerMessage(m, 'cancel');
      restoreLayer(m);
    }
    return true;
  }
  // An arrow nudges the picked layer by one unit (ten with Shift), as on
  // the canvas: each press is a whole move, written as one step.
  function nudge(key, shift) {
    if (edit || shifting || shifted || !layerPick.target || !layerSel) return false;
    var dx = { ArrowLeft: -1, ArrowRight: 1 }[key] || 0;
    var dy = { ArrowUp: -1, ArrowDown: 1 }[key] || 0;
    if (!dx && !dy) return false;
    var el = layerPick.target, z = landing(el);
    if (!z) return false;
    var u = z.u, step = shift ? 10 : 1;
    var to = {
      x: Math.round(keptIn(u.x + dx * step, u.w, z.dw, z)),
      y: Math.round(keptIn(u.y + dy * step, u.h, z.dh, z))
    };
    if (to.x === u.x && to.y === u.y) return true;
    var m = {
      id: pick.target.getAttribute('data-block-id'), slide: layerSel.slide, layer: layerSel.id,
      mode: 'move', el: el, style: el.getAttribute('style'), from: u, to: to
    };
    layerMessage(m, 'begin');
    el.style.setProperty('--x', to.x);
    el.style.setProperty('--y', to.y);
    shifted = m;
    layerMessage(m, 'commit', to);
    soon();
    return true;
  }
  // Delete removes the picked layer and ⌘D (Ctrl+D) duplicates it, as on
  // the canvas: the editor does it (`vbDraftLayerCommand`).
  function layerCommand(command) {
    if (edit || shifting || shifted || !layerPick.target || !layerSel || !pick.target) return false;
    var id = pick.target.getAttribute('data-block-id');
    send('vbDraftLayerCommand', [id, layerSel.slide, layerSel.id, command],
      { type: 'vb-draft-layer-command', id: id, slide: layerSel.slide, layer: layerSel.id,
        command: command });
    return true;
  }
  document.addEventListener('keydown', function (event) {
    if (event.key === 'Escape' && shifting) {
      event.preventDefault();
      event.stopPropagation();
      letGo();
      return;
    }
    // Keys typed in a field of the page are the field's.
    var t = event.target;
    if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
    var command = event.metaKey || event.ctrlKey, done = false;
    if (/^Arrow/.test(event.key)) {
      if (!command && !event.altKey) done = nudge(event.key, event.shiftKey);
    } else if ((event.key === 'Delete' || event.key === 'Backspace') && !command) {
      done = layerCommand('remove');
    } else if (command && !event.altKey && (event.key === 'd' || event.key === 'D')) {
      done = layerCommand('duplicate');
    }
    if (done) event.preventDefault();
  }, true);
  // The same keys when the editor holds the keyboard (macOS, where a press
  // in the page does not give it the keys).
  window.vbDraftKey = function (key, shift) {
    if (key !== 'Escape') { nudge(key, !!shift); return; }
    if (closeBlockMenu()) return;
    if (edit && edit.on) done(false);
    else if (btn && btn.on) finishButton(false);
    else if (pic) { if (pic.panning) framePhoto(false); else endPhoto(); }
    else if (!letSizeGo()) letGo();
  };
  window.vbDraftLayered = function (ok) {
    if (ok) { shifted = null; return; }
    // Refused at the start (the layer cannot be moved now) or at the end.
    var m = shifting || shifted;
    if (shifting) stopShifting();
    shifted = null;
    restoreLayer(m);
  };
  // Dragging the picked block by its name: a line marks the seam it would
  // land on (between the page's blocks, as they show), the page scrolls near
  // its edges, and the release asks the editor to move it there
  // (`vbDraftMove(id, anchor, side)`), which does the canvas's own move.
  // Escape, or a seam next to the block itself, moves nothing.
  var moving = null;
  function pageBlocks() {
    return [].filter.call(document.querySelectorAll('.blk[data-block-id]'), function (el) {
      return el.getClientRects().length > 0;
    });
  }
  function startMoving(event) {
    if (event.button !== 0 || !event.isPrimary || !pick.target || edit || sizing) return;
    event.preventDefault();
    event.stopPropagation();
    var line = document.createElement('div'), ghost = document.createElement('div');
    line.className = 'vb-drop';
    ghost.className = 'vb-ghost';
    line.style.background = (meta && meta.accent) || '#0b57d0';
    ghost.style.background = (meta && meta.fill) || '#d3e3fd';
    ghost.style.color = (meta && meta.onFill) || '#041e49';
    ghost.textContent = 'Mover «' + (pick.target.getAttribute('data-block-label') || '') + '»';
    document.body.appendChild(line);
    document.body.appendChild(ghost);
    moving = { el: pick.target, id: pick.target.getAttribute('data-block-id'), line: line, ghost: ghost,
      x: event.clientX, y: event.clientY, y0: event.clientY, free: false, seam: null, speed: 0 };
    document.documentElement.classList.add('vb-moving');
    aim();
    requestAnimationFrame(scrollWhileMoving);
  }
  // The seam under the pointer: before or after the nearest block, unless
  // that leaves the dragged block where it is.
  function aim() {
    var m = moving, blocks = pageBlocks(), seam = null;
    var index = blocks.indexOf(m.el);
    blocks.some(function (el, i) {
      var r = el.getBoundingClientRect();
      if (m.y > r.bottom && i < blocks.length - 1) return false;
      var before = m.y < r.top + r.height / 2;
      var next = before ? i : i + 1;
      if (el !== m.el && next !== index && next !== index + 1) {
        seam = { anchor: el.getAttribute('data-block-id'), side: before ? 'before' : 'after',
          y: before ? r.top : r.bottom, left: r.left, width: r.width };
      }
      return true;
    });
    m.seam = seam;
    if (seam) {
      m.line.style.display = 'block';
      m.line.style.top = seam.y + 'px';
      m.line.style.left = seam.left + 'px';
      m.line.style.width = seam.width + 'px';
    } else {
      m.line.style.display = 'none';
    }
    m.ghost.style.display = 'block';
    m.ghost.style.left = (m.x + 14) + 'px';
    m.ghost.style.top = (m.y + 14) + 'px';
    // The page scrolls under a pointer near its edges once it has left
    // where it was pressed: a bar along the window's bottom (a phone) is
    // in that band.
    var top = cover() + 48, bottom = innerHeight - 48;
    if (Math.abs(m.y - m.y0) > 24) m.free = true;
    m.speed = !m.free ? 0
      : m.y < top ? -Math.min(24, (top - m.y) / 2) : m.y > bottom ? Math.min(24, (m.y - bottom) / 2) : 0;
  }
  function scrollWhileMoving() {
    if (!moving) return;
    if (moving.speed) { window.scrollBy(0, moving.speed); aim(); }
    requestAnimationFrame(scrollWhileMoving);
  }
  function stopMoving(drop) {
    var m = moving;
    if (!m) return;
    moving = null;
    dragged = Date.now();
    m.line.remove();
    m.ghost.remove();
    document.documentElement.classList.remove('vb-moving');
    if (drop && m.seam) {
      send('vbDraftMove', [m.id, m.seam.anchor, m.seam.side],
        { type: 'vb-draft-move', id: m.id, anchor: m.seam.anchor, side: m.seam.side });
    }
    soon();
  }
  document.addEventListener('pointermove', function (event) {
    if (!moving || !event.isPrimary) return;
    event.preventDefault();
    moving.x = event.clientX;
    moving.y = event.clientY;
    aim();
  }, true);
  document.addEventListener('pointerup', function () { stopMoving(true); }, true);
  document.addEventListener('pointercancel', function () { stopMoving(false); }, true);
  addEventListener('blur', function () { stopMoving(false); });
  document.addEventListener('keydown', function (event) {
    if (moving && event.key === 'Escape') { event.preventDefault(); stopMoving(false); }
  }, true);
  // The picked block's actions by key and in its context menu, as its bar's
  // (`vbDraftAction`; stage 4, 2026-12-10): Supr deletes it (the editor
  // asks first), ⌘D duplicates it, ⌘C copies it for another page, ⌘V
  // pastes the copied section after it, ⌥↑/⌥↓ move it, ↑/↓ pick the one
  // above or below, Esc lets it go, ⌘Z/⇧⌘Z undo and redo (Ctrl and Alt
  // elsewhere). Where the editor has the keys (the desktop app) it does
  // the same. A block of the catalog's sections has no bar: no keys.
  var MAC = /Mac|iP/.test(navigator.platform);
  var KEYS = MAC ? { cmd: '⌘', alt: '⌥' } : { cmd: 'Ctrl+', alt: 'Alt+' };
  function blockAct(id, action) {
    if (id) send('vbDraftAction', [id, action], { type: 'vb-draft-action', id: id, action: action });
  }
  function busyNow() { return !!(edit || (btn && btn.on) || pic || sizing || moving || shifting || panning || cardDrag); }
  function keyAction(event) {
    var cmd = MAC ? event.metaKey : event.ctrlKey, k = event.key;
    if (cmd && !event.altKey && (k === 'z' || k === 'Z')) return event.shiftKey ? 'redo' : 'undo';
    if (!pick.target || !(meta && meta.bar)) return null;
    if (cmd && !event.shiftKey && !event.altKey) {
      return { d: 'duplicate', D: 'duplicate', c: 'copy', C: 'copy', v: 'paste', V: 'paste' }[k] || null;
    }
    if (event.altKey && !cmd && !event.shiftKey) return { ArrowUp: 'up', ArrowDown: 'down' }[k] || null;
    if (cmd || event.altKey || event.shiftKey) return null;
    return { Delete: 'delete', Backspace: 'delete', ArrowUp: 'previous', ArrowDown: 'next', Escape: 'unpick' }[k] || null;
  }
  var ctx = null;
  function closeCtx() { if (ctx) { ctx.remove(); ctx = null; } }
  document.addEventListener('keydown', function (event) {
    if (ctx) {
      // The menu's own keys: its rows by the arrows, Esc closes it.
      var rows = [].slice.call(ctx.querySelectorAll('button:not([disabled])'));
      var at = rows.indexOf(document.activeElement);
      if (event.key === 'Escape') { event.preventDefault(); closeCtx(); }
      else if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        event.preventDefault();
        var next = rows[(at + (event.key === 'ArrowDown' ? 1 : rows.length - 1)) % rows.length];
        if (next) next.focus();
      }
      return;
    }
    if (event.defaultPrevented || busyNow()) return;
    var t = event.target;
    if (t && t.closest && t.closest('input,textarea,select,[contenteditable]')) return;
    var action = keyAction(event);
    if (!action) return;
    // A layer picked in the panel keeps its own keys.
    if (layerSel && /^(delete|duplicate|previous|next|unpick)$/.test(action)) return;
    // Copying words chosen on the page stays the browser's.
    if (action === 'copy' && String(getSelection() || '').length) return;
    if (action === 'paste' && !meta.bar.paste) return;
    event.preventDefault();
    blockAct(action === 'undo' || action === 'redo' ? pickedId || 'page' : pick.target.getAttribute('data-block-id'), action);
  });
  // A right click on a block: it is picked, and its actions open where the
  // pointer is, with their keys. The menu names its block: a row pressed
  // before the editor picked it does nothing (the editor acts only on the
  // block picked).
  document.addEventListener('contextmenu', function (event) {
    var found = part(event.target);
    if (!found || busyNow() || (event.target.closest && event.target.closest('input,textarea,[contenteditable]'))) return;
    event.preventDefault();
    closeCtx();
    var id = found.getAttribute('data-block-id');
    var bar = found === pick.target ? meta && meta.bar : null;
    if (found === pick.target && !bar) return;
    if (found !== pick.target) tell(id);
    var b = bar || { copy: true, visible: !found.hasAttribute('data-hidden'), paste: !!(meta && meta.bar && meta.bar.paste) };
    var m = document.createElement('div');
    m.className = 'vb-menu vb-ctx';
    m.setAttribute('role', 'menu');
    m.setAttribute('data-id', id);
    paint(m);
    m.style.setProperty('--vb-danger', (meta && meta.danger) || '#b3261e');
    function row(action, label, key, off, danger) {
      return '<button type="button" role="menuitem" data-ctx="' + action + '"' + (off ? ' disabled' : '') +
        (danger ? ' class="vb-danger"' : '') + '><span>' + label + '</span>' + (key ? '<small>' + key + '</small>' : '') + '</button>';
    }
    m.innerHTML = row('up', 'Subir', KEYS.alt + '↑', b.first) + row('down', 'Bajar', KEYS.alt + '↓', b.last) + '<i></i>' +
      row('duplicate', 'Duplicar', KEYS.cmd + 'D') + row('copy', 'Copiar para otra página', KEYS.cmd + 'C', b.copy === false) +
      row('paste', 'Pegar la copiada', KEYS.cmd + 'V', !b.paste) + '<i></i>' +
      row('visibility', b.visible === false ? 'Mostrar' : 'Ocultar', '') +
      row('insert-before', 'Agregar arriba', '') + row('insert-after', 'Agregar abajo', '') + '<i></i>' +
      row('delete', 'Eliminar', 'Supr', false, true);
    document.body.appendChild(m);
    ctx = m;
    m.style.left = Math.max(8, Math.min(event.clientX, innerWidth - m.offsetWidth - 8)) + 'px';
    m.style.top = Math.max(8, Math.min(event.clientY, innerHeight - m.offsetHeight - 8)) + 'px';
    var first = m.querySelector('button:not([disabled])');
    if (first) first.focus();
  }, true);
  document.addEventListener('pointerdown', function (event) {
    if (ctx && !(event.target.closest && event.target.closest('.vb-ctx'))) closeCtx();
  }, true);
  addEventListener('scroll', function () { closeCtx(); }, { passive: true, capture: true });
  // The cards of the picked block's lists (`data-edit-item`, stage 4,
  // 2026-12-10): the one under the pointer (or touched) shows its bar —
  // its name, dragged to move it, Duplicar and Eliminar — and a «+» after
  // it adds a new one there. Dragged, a line says where it lands and a tag
  // what it becomes («Accesorios → 3.º»); released, it is written once
  // (`vbDraftItem … 'move'`). Each is one step of the history, and the
  // page is drawn again with it (`vbDraftListed` says if it was refused).
  var card = null, cardSeq = 0, cardDrag = null, pendingCards = {};
  var ibar = document.createElement('div');
  ibar.className = 'vb-ibar';
  ibar.setAttribute('role', 'toolbar');
  ibar.innerHTML = '<b data-item-grip title="Arrastra para mover"></b>' +
    '<button type="button" data-item="prev"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="' + ICONS.up + '"/></svg></button>' +
    '<button type="button" data-item="next"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="' + ICONS.down + '"/></svg></button>' +
    '<button type="button" data-item="duplicate" title="Duplicar" aria-label="Duplicar"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="' + ICONS.duplicate + '"/></svg></button>' +
    '<button type="button" data-item="delete" title="Eliminar" aria-label="Eliminar"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="' + ICONS.remove + '"/></svg></button>';
  document.body.appendChild(ibar);
  var iadd = document.createElement('button');
  iadd.type = 'button';
  iadd.className = 'vb-iadd';
  iadd.setAttribute('data-item', 'add');
  iadd.title = 'Agregar una después';
  iadd.setAttribute('aria-label', 'Agregar una después');
  iadd.textContent = '+';
  document.body.appendChild(iadd);
  var iline = document.createElement('div');
  iline.className = 'vb-iline';
  document.body.appendChild(iline);
  var ighost = document.createElement('div');
  ighost.className = 'vb-ghost';
  document.body.appendChild(ighost);
  ibar.querySelector('[data-item-grip]').addEventListener('pointerdown', startCardDrag);
  function itemIn(node) {
    var it = node && node.closest ? node.closest('[data-edit-item]') : null;
    return it && pick.target && part(it) === pick.target ? it : null;
  }
  function listOf(el) { return el.getAttribute('data-edit-item').split('#')[0]; }
  function storedOf(el) { return +el.getAttribute('data-edit-item').split('#')[1]; }
  // The cards of [el]'s list in the picked block, in the order drawn: only
  // those of its group (`data-item-group`: a grid's large cards are drawn
  // before the rest whatever their stored order, so a card moves among its
  // own), the whole list with [all], and with [hidden] also those this
  // window does not show.
  function siblingsOf(el, all, hidden) {
    var list = listOf(el), group = el.getAttribute('data-item-group');
    return [].filter.call(pick.target.querySelectorAll('[data-edit-item]'), function (x) {
      return listOf(x) === list && part(x) === pick.target &&
        (all || x.getAttribute('data-item-group') === group) &&
        (hidden || x.getClientRects().length > 0);
    });
  }
  // Whether a new card of [el]'s group would be drawn: a group that a wide
  // window shows only so many of (`data-item-room`) is full there.
  function roomFor(el) {
    var room = +el.getAttribute('data-item-room');
    return !room || innerWidth < 600 || siblingsOf(el, false, true).length < room;
  }
  // Whether the list is laid across (cards side by side) where [el] is.
  function across(el, items) {
    var r = el.getBoundingClientRect();
    return items.some(function (x) {
      if (x === el) return false;
      var o = x.getBoundingClientRect();
      return Math.abs(o.top - r.top) < r.height / 2;
    });
  }
  function cardAct(el, action, to) {
    var id = part(el).getAttribute('data-block-id'), spec = el.getAttribute('data-edit-item');
    var token = Date.now().toString(36) + '.i' + (++cardSeq);
    pendingCards[token] = el;
    el.classList.add('vb-item-busy');
    send('vbDraftItem', [id, spec, action, token, to || null],
      { type: 'vb-draft-item', id: id, item: spec, action: action, token: token, to: to || null });
  }
  window.vbDraftListed = function (token, ok) {
    var el = pendingCards[token];
    delete pendingCards[token];
    if (!el || ok) return;
    el.classList.remove('vb-item-busy');
    flash(el, 'Sin cambios');
  };
  function placeCard() {
    var show = card && card.isConnected && itemIn(card) === card && !busyNow() && !cardDrag;
    if (!show) {
      if (card && !cardDrag) card.classList.remove('vb-item-hot');
      ibar.style.display = 'none';
      iadd.style.display = 'none';
      return;
    }
    card.classList.add('vb-item-hot');
    var r = card.getBoundingClientRect(), m = meta || {};
    ibar.style.background = m.fill || '#d3e3fd';
    ibar.style.color = m.onFill || '#041e49';
    ibar.lastChild.style.color = m.danger || '#b3261e';
    ibar.firstChild.textContent = card.getAttribute('data-item-name') || 'Tarjeta';
    var sibs = siblingsOf(card), at = sibs.indexOf(card), row = across(card, sibs);
    var prev = ibar.querySelector('[data-item="prev"]'), next = ibar.querySelector('[data-item="next"]');
    ibar.classList.toggle('vb-across', row);
    prev.disabled = at <= 0;
    next.disabled = at < 0 || at >= sibs.length - 1;
    prev.title = row ? 'Mover a la izquierda' : 'Subir';
    next.title = row ? 'Mover a la derecha' : 'Bajar';
    prev.setAttribute('aria-label', prev.title);
    next.setAttribute('aria-label', next.title);
    var room = roomFor(card), copy = ibar.querySelector('[data-item="duplicate"]');
    copy.disabled = !room;
    copy.title = room ? 'Duplicar' : 'En pantalla ancha caben ' + card.getAttribute('data-item-room');
    ibar.style.display = 'flex';
    ibar.style.left = Math.max(4, r.right - ibar.offsetWidth - 6) + 'px';
    // On the card's top edge, half out, off what the card draws (a
    // question's toggle, a plan's badge) and still reached without leaving
    // the card (above it the pointer would cross the card before); inside
    // it when the edge is under the header.
    var above = r.top - Math.round(ibar.offsetHeight / 2);
    ibar.style.top = (above >= cover() + 2 ? above : Math.max(r.top, cover()) + 6) + 'px';
    iadd.style.background = m.accent || '#0b57d0';
    iadd.style.color = m.onAccent || '#fff';
    iadd.style.display = room && card.getAttribute('data-item-adds') !== 'no' ? 'grid' : 'none';
    if (row) {
      iadd.style.left = (r.right + 2) + 'px';
      iadd.style.top = (r.top + r.height / 2) + 'px';
    } else {
      iadd.style.left = (r.left + r.width / 2) + 'px';
      iadd.style.top = (r.bottom + 2) + 'px';
    }
  }
  function startCardDrag(event) {
    if (event.button !== 0 || !event.isPrimary || !card) return;
    event.preventDefault();
    event.stopPropagation();
    cardDrag = { el: card, items: siblingsOf(card), x: event.clientX, y: event.clientY, to: null };
    cardDrag.across = across(card, cardDrag.items);
    // A copy of the card follows the pointer (beside it, so the block's
    // rules still dress it), without the marks that would count it.
    var r = card.getBoundingClientRect(), copy = card.cloneNode(true);
    [copy].concat([].slice.call(copy.querySelectorAll('*'))).forEach(function (n) {
      [].slice.call(n.attributes).forEach(function (a) {
        if (/^(id$|data-edit-|data-item-|data-block-id|data-vb)/.test(a.name)) n.removeAttribute(a.name);
      });
    });
    copy.classList.remove('vb-item-hot', 'vb-item-busy');
    copy.classList.add('vb-icopy');
    // A card without a background of its own takes what is behind it, or
    // the page would show through its words.
    for (var under = card; under && under.nodeType === 1; under = under.parentElement) {
      var paint = getComputedStyle(under).backgroundColor;
      if (paint && !/rgba\([^)]*,\s*0\)|transparent/.test(paint)) { copy.style.backgroundColor = paint; break; }
    }
    // Smaller than the card, never so small its words cannot be read.
    cardDrag.scale = Math.min(0.84, Math.max(0.6, 300 / Math.max(1, r.width)));
    cardDrag.dx = event.clientX - r.left;
    cardDrag.dy = event.clientY - r.top;
    cardDrag.h = r.height;
    copy.style.width = r.width + 'px';
    copy.style.height = r.height + 'px';
    copy.style.transform = 'scale(' + cardDrag.scale + ') rotate(-2deg)';
    card.parentNode.appendChild(copy);
    cardDrag.copy = copy;
    card.classList.add('vb-item-moving');
    document.documentElement.classList.add('vb-moving');
    ibar.style.display = 'none';
    iadd.style.display = 'none';
    ighost.style.background = (meta && meta.fill) || '#d3e3fd';
    ighost.style.color = (meta && meta.onFill) || '#041e49';
    iline.style.background = (meta && meta.accent) || '#0b57d0';
    aimCard();
  }
  function aimCard() {
    var d = cardDrag, best = null, far = Infinity;
    d.items.forEach(function (x) {
      var r = x.getBoundingClientRect();
      var dist = Math.hypot(d.x - (r.left + r.width / 2), d.y - (r.top + r.height / 2));
      if (dist < far) { far = dist; best = { el: x, r: r }; }
    });
    var name = d.el.getAttribute('data-item-name') || 'Tarjeta';
    var left = d.x - d.dx * d.scale, top = d.y - d.dy * d.scale;
    d.copy.style.left = left + 'px';
    d.copy.style.top = top + 'px';
    ighost.style.display = 'block';
    ighost.style.left = Math.max(4, left) + 'px';
    ighost.style.top = (top + d.h * d.scale + 10) + 'px';
    d.to = null;
    iline.style.display = 'none';
    if (!best || best.el === d.el) { ighost.textContent = name; return; }
    var r = best.r;
    var before = d.across ? d.x < r.left + r.width / 2 : d.y < r.top + r.height / 2;
    var order = d.items.filter(function (x) { return x !== d.el; });
    var at = order.indexOf(best.el) + (before ? 0 : 1);
    if (at === d.items.indexOf(d.el)) { ighost.textContent = name; return; }
    d.to = { el: best.el, before: before };
    // A group's cards are drawn together: its place in the list is the
    // group's first place plus its place in the group.
    ighost.textContent = name + ' → ' + (siblingsOf(d.el, true).indexOf(d.items[0]) + at + 1) + '.º';
    iline.style.display = 'block';
    if (d.across) {
      iline.style.left = ((before ? r.left : r.right) - 2) + 'px';
      iline.style.top = r.top + 'px';
      iline.style.width = '4px';
      iline.style.height = r.height + 'px';
    } else {
      iline.style.left = r.left + 'px';
      iline.style.top = ((before ? r.top : r.bottom) - 2) + 'px';
      iline.style.width = r.width + 'px';
      iline.style.height = '4px';
    }
  }
  function stopCardDrag(keep) {
    var d = cardDrag;
    if (!d) return;
    cardDrag = null;
    dragged = Date.now();
    document.documentElement.classList.remove('vb-moving');
    iline.style.display = 'none';
    ighost.style.display = 'none';
    d.copy.remove();
    d.el.classList.remove('vb-item-moving');
    if (keep && d.to) cardAct(d.el, 'move', { index: storedOf(d.to.el), side: d.to.before ? 'before' : 'after' });
    soon();
  }
  document.addEventListener('pointermove', function (event) {
    if (!cardDrag || !event.isPrimary) return;
    event.preventDefault();
    cardDrag.x = event.clientX;
    cardDrag.y = event.clientY;
    aimCard();
  }, true);
  document.addEventListener('pointerup', function () { stopCardDrag(true); }, true);
  document.addEventListener('pointercancel', function () { stopCardDrag(false); }, true);
  document.addEventListener('keydown', function (event) {
    if (cardDrag && event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); stopCardDrag(false); }
    else if (event.key === 'Escape' && closeBlockMenu()) { event.preventDefault(); event.stopPropagation(); }
  }, true);
  document.addEventListener('mouseover', function (event) {
    if (cardDrag || (event.target.closest && event.target.closest('.vb-ibar,.vb-iadd'))) return;
    var it = itemIn(event.target);
    if (it === card) return;
    if (card) card.classList.remove('vb-item-hot');
    card = it;
    soon();
  }, true);
  // The picked block's «Fondo» and «Posición» (stage 4, 2026-12-10), as
  // the editor tells them (`info.fondo`, `info.position`): a section's tone
  // and where a hero's words sit are written when chosen, and the page is
  // drawn again with them; the layer over a photo («Capa») shows as it is
  // dragged by the formula the server drew it with (`data-vb-veil`) and is
  // written once when let go (`vbDraftValue`, answered by `vbDraftValued`).
  var POS_Y = [['top', 'Arriba'], ['center', 'Centro'], ['bottom', 'Abajo']];
  var POS_X = [['left', 'Izquierda'], ['center', 'Centro'], ['right', 'Derecha']];
  var valueSeq = 0, pendingValues = {};
  function sendValue(field, value, item) {
    var id = pickedId, token = Date.now().toString(36) + '.v' + (++valueSeq);
    if (!id) return;
    pendingValues[token] = true;
    send('vbDraftValue', [id, field, value, token, item || null],
      { type: 'vb-draft-value', id: id, field: field, value: value, token: token, item: item || null });
  }
  window.vbDraftValued = function (token, ok) {
    var known = pendingValues[token];
    delete pendingValues[token];
    if (known && !ok && pick.target) flash(pick.target, 'Sin cambios');
  };
  // Whether a menu was open (and is closed now).
  function closeBlockMenu() {
    var old = pick.el.querySelector('.vb-bmenu');
    [].forEach.call(pick.el.querySelectorAll('.vb-bar [data-bmenu][aria-expanded]'), function (b) {
      b.removeAttribute('aria-expanded');
    });
    if (!old) return false;
    if (old.vbVeil) old.vbVeil();
    old.remove();
    return true;
  }
  function veilEls(item) {
    return [].filter.call(pick.target.querySelectorAll('[data-vb-veil]'), function (el) {
      return (el.getAttribute('data-vb-veil-for') || '') === (item || '');
    });
  }
  function showVeil(item, a) {
    veilEls(item).forEach(function (el) {
      el.setAttribute('style', el.getAttribute('data-vb-veil').replace(/\{([\d.]+)\}/g, function (m, k) {
        return String(Math.round(a * parseFloat(k) * 1000) / 1000);
      }));
    });
  }
  // What «Fondo» holds for the picked block as drawn: its tones, and its
  // photo and layer only where the page draws them (a call to action
  // without a photo has neither); `null` when nothing is left.
  function fondoNow() {
    var f = meta && meta.fondo;
    if (!f || !pick.target) return null;
    var photo = f.photo && [].some.call(pick.target.querySelectorAll('[data-edit-image]'), function (x) {
      return x.getAttribute('data-edit-image') === f.photo && part(x) === pick.target;
    }) ? f.photo : null;
    var veil = f.veil && veilEls(f.veil.item).length ? f.veil : null;
    if (!f.tones && !photo && !veil) return null;
    return { tones: f.tones, tone: f.tone, photo: photo, veil: veil };
  }
  function positionName(p) {
    var y = POS_Y.filter(function (v) { return v[0] === p.y; })[0], x = POS_X.filter(function (v) { return v[0] === p.x; })[0];
    return (y ? y[1] : '') + ' · ' + (x ? x[1].toLowerCase() : '');
  }
  function openBlockMenu(name, anchor) {
    var was = anchor.getAttribute('aria-expanded') === 'true';
    closeBlockMenu();
    if (was || !meta || !pick.target) return;
    var menu = document.createElement('div');
    menu.className = 'vb-menu vb-bmenu';
    menu.setAttribute('role', 'dialog');
    var html = '';
    var f = name === 'fondo' ? fondoNow() : null;
    if (f) {
      menu.setAttribute('aria-label', 'Fondo');
      if (f.tones) {
        html += '<p class="vb-cap">Color del tema</p><div class="vb-swatches vb-tones" role="radiogroup" ' +
          'aria-label="Color del tema" style="--n:' + f.tones.length + '">' + f.tones.map(function (t) {
            return '<button type="button" role="radio" aria-checked="' + (t.value === f.tone) + '" data-tone="' +
              escaped(t.value) + '"><span style="background:' + t.color + '"></span>' + escaped(t.label) + '</button>';
          }).join('') + '</div>';
      }
      if (f.photo) html += '<button type="button" class="vb-wide" data-bphoto="' + escaped(f.photo) + '">' + icon('photo') + 'Foto</button>';
      if (f.veil) {
        var now = f.veil.off ? 0 : f.veil.value;
        html += '<label class="vb-veil"><span>Capa</span><input type="range" min="0" max="1" step="' + f.veil.step +
          '" value="' + now + '"><output>' + Math.round(now * 100) + ' %</output></label>' +
          (f.veil.only ? '<small>' + escaped(f.veil.only) + '</small>' : '');
      }
    } else if (name === 'position' && meta.position) {
      var p = meta.position;
      menu.setAttribute('aria-label', 'Posición del contenido');
      html += '<p class="vb-cap">Contenido</p><div class="vb-grid3" role="radiogroup" aria-label="Posición del contenido">';
      POS_Y.forEach(function (y) {
        POS_X.forEach(function (x) {
          var on = p.x === x[0] && p.y === y[0];
          html += '<button type="button" role="radio" aria-checked="' + on + '" data-pos="' + y[0] + '-' + x[0] +
            '" aria-label="' + y[1] + ' · ' + x[1].toLowerCase() + '"><span></span></button>';
        });
      });
      html += '</div><p class="vb-cur">' + positionName(p) + '</p>' + (p.only ? '<small>' + escaped(p.only) + '</small>' : '');
    } else {
      return;
    }
    menu.innerHTML = html;
    anchor.setAttribute('aria-expanded', 'true');
    paint(menu);
    pick.el.appendChild(menu);
    var range = menu.querySelector('.vb-veil input');
    if (range) {
      var item = f.veil.item || null, out = menu.querySelector('.vb-veil output');
      var from = +range.value, sent = false;
      range.setAttribute('aria-label', 'Capa');
      range.addEventListener('input', function () {
        showVeil(item, +range.value);
        out.textContent = Math.round(range.value * 100) + ' %';
      });
      range.addEventListener('change', function () {
        sent = true;
        sendValue('veil', +range.value, item);
      });
      // Closed before it was let go: the layer goes back to what it was.
      menu.vbVeil = function () { if (!sent && +range.value !== from) showVeil(item, from); };
    }
    placeBlockMenu(menu, anchor);
    var first = menu.querySelector('[aria-checked="true"]') || menu.querySelector('button,input');
    if (first) first.focus();
  }
  function placeBlockMenu(menu, anchor) {
    var docked = anchor.parentNode.classList.contains('vb-docked');
    menu.classList.toggle('vb-up', docked);
    if (docked) return;
    var r = pick.el.getBoundingClientRect(), a = anchor.getBoundingClientRect();
    var left = Math.max(8, Math.min(a.left, innerWidth - menu.offsetWidth - 8));
    var top = a.bottom + 6;
    if (top + menu.offsetHeight > innerHeight - 8 && a.top - menu.offsetHeight - 6 > 8) top = a.top - menu.offsetHeight - 6;
    menu.style.left = (left - r.left) + 'px';
    menu.style.top = (top - r.top) + 'px';
  }
  function blockMenuChoice(el) {
    if (el.hasAttribute('data-bphoto')) {
      var spec = el.getAttribute('data-bphoto');
      var photo = [].filter.call(pick.target.querySelectorAll('[data-edit-image]'), function (x) {
        return x.getAttribute('data-edit-image') === spec && part(x) === pick.target;
      })[0];
      closeBlockMenu();
      if (photo) beginPhoto(photo);
      return;
    }
    if (el.getAttribute('aria-checked') === 'true') { closeBlockMenu(); return; }
    var tone = el.getAttribute('data-tone'), pos = el.getAttribute('data-pos');
    [].forEach.call(el.parentNode.children, function (x) { x.setAttribute('aria-checked', String(x === el)); });
    if (tone) sendValue('tone', tone);
    else if (pos) sendValue('position', pos);
    closeBlockMenu();
  }
  window.vbDraftPicked = function (id, info, show) {
    if (pic && pic.id !== id) endPhoto();
    pickedId = id || null;
    meta = info || null;
    layerSel = meta && meta.layer && typeof meta.layer.id === 'string' ? meta.layer : null;
    pick.target = pickedId ? shown(pickedId) : null;
    drawBar();
    if (show && pick.target) bring(pick.target);
    refresh();
    return !!pick.target;
  };
  // On the ERP on the web the editor cannot read this frame's place: the
  // page tells it as it scrolls, and the next drawing of the same page
  // opens there (R-51).
  if (window.parent && window.parent !== window &&
      !(window.flutter_inappwebview && window.flutter_inappwebview.callHandler)) {
    var toldScroll = -1, tellingScroll = null;
    addEventListener('scroll', function () {
      clearTimeout(tellingScroll);
      tellingScroll = setTimeout(function () {
        var y = Math.max(0, Math.round(scrollY));
        if (y === toldScroll) return;
        toldScroll = y;
        send('vbDraftScroll', [y], { type: 'vb-draft-scroll', y: y });
      }, 120);
    }, { passive: true });
  }
  // In the ERP on the web the page is a frame of another origin, which the
  // editor cannot script: it says it is ready, and the editor calls these
  // functions as messages signed with the view's nonce, only from the page
  // that holds the frame. What `vbDraftPicked` found goes back the same way.
  if (window.parent && window.parent !== window &&
      !(window.flutter_inappwebview && window.flutter_inappwebview.callHandler)) {
    var CALLS = ['vbDraftPicked', 'vbDraftEditing', 'vbDraftEdited', 'vbDraftSized', 'vbDraftSlides',
      'vbDraftLayered', 'vbDraftKey', 'vbDraftLinked', 'vbDraftButtoning', 'vbDraftButtonPicked',
      'vbDraftButtoned', 'vbDraftImaging', 'vbDraftImagePicked', 'vbDraftImaged', 'vbDraftListed', 'vbDraftValued'];
    addEventListener('message', function (event) {
      var data = event.data;
      if (event.source !== window.parent || !data || data.type !== 'vb-host' ||
          data.nonce !== window.vbDraftNonce || CALLS.indexOf(data.call) < 0) return;
      var result = window[data.call].apply(null, data.args || []);
      if (data.call === 'vbDraftPicked') {
        window.parent.postMessage({ type: 'vb-draft-result', call: data.call, result: !!result,
          nonce: window.vbDraftNonce || null }, '*');
      }
    });
    window.parent.postMessage({ type: 'vb-draft-ready', nonce: window.vbDraftNonce || null }, '*');
  }
})();
''';
