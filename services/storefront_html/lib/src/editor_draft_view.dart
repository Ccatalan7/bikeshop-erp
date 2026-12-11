import 'editor_draft_formatting.dart';
import 'editor_draft_patch.dart';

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
    '<script>$draftPatchScript$draftFormattingScript$_draftScript</script>';

const _draftCss = '''
/* The editor's own controls over the page have one look, whatever the ERP's
   palette or the site's (owner, 2026-12-10: «has algo a la altura»): dark
   plates attached to what they act on, one accent, labels in capitals,
   figures in tabular digits. Lienzo «Lenguaje visual del ERP». The letter
   travels with the app (`assets/fonts/Manrope-*.ttf`, SIL OFL 1.1). */
@font-face{font-family:Manrope;src:url(/assets/assets/fonts/Manrope-SemiBold.ttf) format("truetype");font-weight:600;font-display:swap}
@font-face{font-family:Manrope;src:url(/assets/assets/fonts/Manrope-Bold.ttf) format("truetype");font-weight:700;font-display:swap}
@font-face{font-family:Manrope;src:url(/assets/assets/fonts/Manrope-ExtraBold.ttf) format("truetype");font-weight:800;font-display:swap}
:root{--vb-k:#0B0D10;--vb-s:#14171C;--vb-r:#1C2027;--vb-line:#262B33;--vb-on:#EEF0F3;--vb-on2:#A9B0BC;--vb-on3:#8A93A1;
  --vb-acc:#3DDC97;--vb-onacc:#04201C;--vb-sel:#1C2027;--vb-onsel:#EEF0F3;--vb-warn:#F2A54A;--vb-danger:#F47A70;
  --vb-f:Manrope,system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;--vb-wash:rgb(128 134 145 / .14);
  --vb-halo:0 0 0 1px rgb(11 13 16 / .55);--vb-lift:0 8px 24px rgb(0 0 0 / .28);
  --vb-hold:0 0 0 1.5px #fff,0 1px 4px rgb(11 13 16 / .4)}
/* A label of the chrome: a plate with its words in capitals. */
.vb-mark>span,.vb-bar b,.vb-chip,.vb-ghost,.vb-angle,.vb-snap b,.vb-wghost b,.vb-tag,.vb-ibar b,[data-hidden]::after,.car-when,
.vb-dropzone b,.vb-flash{font:800 11px/1 var(--vb-f);letter-spacing:.08em;text-transform:uppercase;font-variant-numeric:tabular-nums;
  -webkit-text-stroke:0;white-space:nowrap}
.vb-mark{position:fixed;z-index:2147483646;pointer-events:none;display:none;box-sizing:border-box;
  border:1px solid rgb(61 220 151 / .75);box-shadow:var(--vb-halo)}
.vb-mark.vb-on{display:block}
.vb-mark.vb-picked{border:2px solid var(--vb-acc);box-shadow:0 0 0 1px rgb(11 13 16 / .4)}
.vb-mark>span{position:absolute;left:-1px;top:-23px;height:22px;padding:0 9px;border-radius:6px 6px 0 0;
  background:var(--vb-k);color:var(--vb-on);line-height:22px}
.vb-mark>span::before,.vb-bar b::before{content:"";display:inline-block;width:6px;height:6px;margin-right:8px;border-radius:50%;
  background:var(--vb-acc);vertical-align:1px}
/* A part narrower than the window is framed around it: its words start at
   its very edge. (A block's frame is where its handles are.) */
.vb-mark.vb-out:is(*,.vb-picked.vb-writing){border-color:transparent;box-shadow:none;outline:1px solid rgb(61 220 151 / .75);outline-offset:6px}
.vb-mark.vb-out.vb-picked:not(.vb-writing,.vb-chose){outline:2px solid var(--vb-acc)}
.vb-mark.vb-out>span{left:-8px;top:-30px}
.vb-mark.vb-inside>span{top:0;left:0;border-radius:0 0 8px 0}
.vb-mark.vb-below>span{top:100%;left:-1px;border-radius:0 0 6px 0}
.vb-mark.vb-has-bar>span{display:none}
.vb-mark.vb-writing>span,.vb-mark.vb-chose>span{display:none}
.vb-mark.vb-writing .vb-bar{display:none}
/* A part of the page under the pointer: the accent between two dark
   hairlines, so it reads on a light page and on a dark one. */
.vb-text-hot,.vb-button-hot{outline:1px solid var(--vb-acc);outline-offset:1px;box-shadow:0 0 0 3px rgb(11 13 16 / .4)}
.vb-text-hot{cursor:text}
.vb-button-hot{cursor:pointer}
/* Going to «Ver como cliente»: the editor leaves the page at once, while
   the store's own is drawn. */
.vb-leaving>body>[class^="vb-"]{display:none!important}
/* The store's chat button is no block: the canvas never drew it, and on a
   phone it covered the text being written (2026-10-08). */
.chat-fab{display:none!important}
/* What the store does not show, veiled and named: the block, or at this
   width (its «Visibilidad» for the viewport). */
[data-hidden]{position:relative}
[data-hidden]::before{content:"";position:absolute;inset:0;z-index:3;background:rgb(11 13 16 / .45);pointer-events:none}
[data-hidden]::after{content:"Oculto";position:absolute;top:var(--vb-badge,8px);left:8px;z-index:4;padding:0 9px;border-radius:6px;
  background:var(--vb-k);color:var(--vb-on);line-height:22px;pointer-events:none}
[data-hidden="aqui"]::after{content:"Oculto en este tamaño"}
/* Out of its dates (R-42): the block, or a slide of a carousel, named with
   when it ends or starts; amber, as the editor's panel marks it. */
[data-hidden="fechas"]::after{content:attr(data-hidden-label);background:var(--vb-warn);color:#1B1300}
.car-when{position:absolute;top:var(--vb-badge,12px);left:12px;z-index:6;padding:0 9px;border-radius:6px;
  background:var(--vb-warn);color:#1B1300;line-height:22px;pointer-events:none}
/* A text or a button whose `{precio}` the catalog cannot give today: the
   store does not show it, the draft keeps its box and says why. */
.cl.unpriced{display:flex;align-items:center;justify-content:center;overflow:hidden;
  border:1px dashed rgb(255 255 255 / .8);background:rgb(11 13 16 / .72)}
.cl.unpriced::after{content:"Sin precio: no se muestra";padding:0 6px;color:#fff;
  font:700 11px/14px var(--vb-f);text-align:center}
.vb-mark.vb-layer{border:1.5px solid var(--vb-acc);border-radius:0}
.vb-mark.vb-layer.vb-typing .vb-rot{display:none}
.vb-mark.vb-layer>span{display:none}
.vb-grip{position:absolute;right:-5px;bottom:-5px;width:9px;height:9px;border-radius:3px;
  background:var(--vb-acc);box-shadow:var(--vb-hold);pointer-events:auto;cursor:nwse-resize}
.vb-grip::before{content:"";position:absolute;inset:-6px}
.vb-side{position:absolute;right:-4px;top:50%;width:6px;height:24px;margin-top:-12px;border-radius:3px;
  background:var(--vb-acc);box-shadow:var(--vb-hold);pointer-events:auto;cursor:ew-resize;display:none}
.vb-side::before{content:"";position:absolute;inset:-6px -8px}
.vb-mark.vb-words .vb-side{display:block}
.vb-rot{position:absolute;left:50%;top:-34px;width:22px;height:22px;margin-left:-11px;box-sizing:border-box;
  border-radius:50%;background:var(--vb-k);border:1px solid var(--vb-line);
  pointer-events:auto;cursor:grab;display:flex;align-items:center;justify-content:center}
.vb-rot::after{content:"";position:absolute;left:50%;top:21px;width:1px;height:12px;background:var(--vb-acc)}
.vb-rot svg{width:13px;height:13px;fill:none;stroke:var(--vb-on);stroke-width:2.2;stroke-linecap:round}
.vb-angle{position:absolute;left:50%;top:-62px;transform:translateX(-50%);padding:0 8px;border-radius:6px;
  background:var(--vb-k);color:var(--vb-on);line-height:22px;display:none}
.vb-rotating .vb-angle{display:block}
/* The words being written are drawn as they will be (no case of their
   own: a title in capitals is written in capitals, 2026-12-10). */
.vb-editing{outline:none;cursor:text;-webkit-user-select:text;user-select:text;caret-color:currentColor;-webkit-line-clamp:none!important}
/* Their frame is of the overlay, as every mark: an outline on the words
   themselves was cut where what follows them is painted over (the logos
   under the title «Marcas», 2026-12-10). */
.vb-field{position:absolute;display:none;box-sizing:border-box;border:1.5px solid var(--vb-acc);border-radius:0;
  box-shadow:0 0 0 1px rgb(11 13 16 / .4);pointer-events:none;z-index:4}
.vb-mark.vb-writing .vb-field,.vb-mark.vb-chose .vb-field{display:block}
/* The handles of every text, wherever it is (a block's, a slide's). */
.vb-field .vb-grip{display:none}
.vb-field.vb-sizes .vb-grip,.vb-field.vb-boxes .vb-side{display:block}
.vb-field.vb-at-left .vb-grip{right:auto;left:-5px;cursor:nesw-resize}
.vb-field.vb-at-left .vb-side{right:auto;left:-4px}
.vb-mark.vb-picked.vb-writing,.vb-mark.vb-picked.vb-chose{border-width:1px;border-color:rgb(61 220 151 / .6)}
/* The words read back as written: a title drawn in capitals keeps the
   case it was written in (`wordsOf`). */
.vb-raw,.vb-raw *{text-transform:none!important}
/* The picked block's bar, on its frame: its name at one corner (dragged,
   it moves the block), what is done with it at the other. */
.vb-bar{position:absolute;left:0;right:0;top:0;z-index:4;display:flex;align-items:flex-start;pointer-events:none;
  color:var(--vb-on2);font:700 12px/1 var(--vb-f);white-space:nowrap}
.vb-bar>*{pointer-events:auto}
.vb-bar b{flex:0 1 auto;min-width:0;height:24px;margin-right:auto;padding:0 10px;overflow:hidden;text-overflow:ellipsis;
  border-radius:0 0 8px 0;background:var(--vb-k);color:var(--vb-on);line-height:24px}
.vb-bar b[data-grip]{cursor:grab;user-select:none}
.vb-bar.vb-out:not(.vb-docked){top:auto!important;bottom:100%;align-items:flex-end}
.vb-bar.vb-out:not(.vb-docked) b{border-radius:0 8px 0 0}
.vb-bar.vb-out:not(.vb-docked) b+button{border-radius:8px 0 0 0}
.vb-bar.vb-out.vb-below:not(.vb-docked){bottom:auto;top:100%!important;align-items:flex-start}
.vb-bar.vb-out.vb-below:not(.vb-docked) b{border-radius:0 0 8px 0}
.vb-bar.vb-out.vb-below:not(.vb-docked) b+button{border-radius:0 0 0 8px}
.vb-drop{position:fixed;z-index:2147483647;height:2px;margin-top:-1px;background:var(--vb-acc);box-shadow:var(--vb-halo);pointer-events:none;display:none}
.vb-drop::before,.vb-drop::after{content:"";position:absolute;top:-4px;width:10px;height:10px;box-sizing:border-box;border-radius:50%;
  background:var(--vb-acc);border:2px solid var(--vb-k)}
.vb-drop::before{left:-5px}.vb-drop::after{right:-5px}
.vb-into{position:fixed;z-index:2147483647;box-sizing:border-box;border:2px solid var(--vb-acc);background:rgb(61 220 151 / .08);
  box-shadow:var(--vb-halo);pointer-events:none;display:none}
.vb-ghost{position:fixed;z-index:2147483647;pointer-events:none;padding:0 10px;border-radius:8px;display:none;
  background:var(--vb-k);color:var(--vb-on);line-height:28px;box-shadow:0 0 0 1px var(--vb-line),var(--vb-lift)}
.vb-moving,.vb-moving *{cursor:grabbing!important;user-select:none!important}
.vb-guide{position:fixed;z-index:2147483646;pointer-events:none;display:none;background:var(--vb-acc);opacity:.9}
.vb-guide-x{width:1px;margin-left:-.5px}.vb-guide-y{height:1px;margin-top:-.5px}
/* `all` takes the pointer back from them, with everything else. */
.vb-bar button{all:unset;pointer-events:auto;flex:none;display:grid;place-items:center;width:32px;height:32px;background:var(--vb-k);cursor:pointer}
.vb-bar b+button{border-bottom-left-radius:8px}
.vb-bar button:hover,.vb-bar button.vb-hov,.vb-bar button:focus-visible{background:var(--vb-r);color:var(--vb-on)}
.vb-bar button:focus-visible{box-shadow:inset 0 0 0 1.5px var(--vb-acc)}
.vb-bar button[data-action="delete"]{color:var(--vb-danger)}
.vb-bar svg{width:16px;height:16px;fill:currentColor}
.vb-bar>.vb-under{visibility:hidden}
/* «Fondo» and «Posición»: words in the bar, with the tone they hold. */
.vb-bar button.vb-txt{display:inline-flex;align-items:center;gap:6px;width:auto;padding:0 8px 0 10px;color:var(--vb-on);font:700 12px/1 var(--vb-f)}
.vb-bar button.vb-txt[aria-expanded="true"]{background:var(--vb-r)}
.vb-bar button.vb-txt i{width:12px;height:12px;border-radius:50%;box-shadow:0 0 0 1.5px var(--vb-on)}
.vb-bar button.vb-txt svg{width:14px;height:14px;color:var(--vb-on2)}
.vb-bar button.vb-txt svg.vb-chev{width:12px;height:12px}
.vb-menu.vb-bmenu{min-width:0;width:max-content;padding:12px}
.vb-menu.vb-bmenu .vb-cap{margin:0 2px 8px;padding:0;border:0;font:800 11px/1.2 var(--vb-f);letter-spacing:.08em;text-transform:uppercase;color:var(--vb-on3);opacity:1}
.vb-menu.vb-bmenu .vb-tones{grid-template-columns:repeat(var(--n,3),56px);padding:0 0 4px}
.vb-menu.vb-bmenu .vb-tones span{border-radius:8px}
.vb-menu.vb-bmenu>.vb-wide{display:inline-flex;justify-content:center;gap:8px;min-height:36px;margin-top:8px;border:1px solid var(--vb-line);border-radius:10px}
.vb-menu.vb-bmenu .vb-veil{display:flex;align-items:center;gap:10px;margin-top:10px;font:700 13px/1 var(--vb-f)}
.vb-menu.vb-bmenu .vb-veil input{flex:1;min-width:120px;accent-color:var(--vb-acc)}
.vb-menu.vb-bmenu .vb-veil output{min-width:44px;text-align:right;font-variant-numeric:tabular-nums}
.vb-menu.vb-bmenu small{display:block;margin:6px 2px 0;font:600 12px/1.2 var(--vb-f);color:var(--vb-on3);opacity:1}
.vb-menu.vb-bmenu .vb-grid3{display:grid;grid-template-columns:repeat(3,48px);gap:6px}
.vb-menu.vb-bmenu .vb-grid3>button{all:unset;display:grid;place-items:center;height:40px;border-radius:8px;cursor:pointer;background:var(--vb-r)}
.vb-menu.vb-bmenu .vb-grid3>button:hover,.vb-menu.vb-bmenu .vb-grid3>button.vb-hov,.vb-menu.vb-bmenu .vb-grid3>button:focus-visible{background:var(--vb-line)}
.vb-menu.vb-bmenu .vb-grid3>button:focus-visible{outline:1.5px solid var(--vb-acc);outline-offset:1px}
.vb-menu.vb-bmenu .vb-grid3>button[aria-checked="true"]{background:var(--vb-acc)}
.vb-menu.vb-bmenu .vb-grid3>button[aria-checked="true"] span{width:10px;height:10px;border-radius:3px;background:var(--vb-onacc)}
.vb-menu.vb-bmenu p.vb-cur{margin:10px 2px 0;font-weight:700;opacity:1}
/* «+» on each seam of the picked block: a section added there. */
.vb-add{all:unset;position:absolute;left:50%;top:0;transform:translate(-50%,-50%);display:grid;place-items:center;
  width:22px;height:22px;border-radius:50%;background:var(--vb-k);color:var(--vb-on);box-shadow:0 0 0 1px var(--vb-line);
  pointer-events:auto;cursor:pointer;font:700 15px/1 var(--vb-f);z-index:3}
/* The seam below also holds the height's handle, in the middle: the «+» goes
   before it and the handle's value grows away from it, whatever it says
   (owner, 2026-12-10: the «+» lay on the words). A handle held has the
   seam to itself. */
.vb-add.vb-after{top:100%;left:calc(50% - 56px)}
.vb-mark[data-held] .vb-add{display:none}
.vb-add:hover,.vb-add.vb-hov,.vb-add:focus-visible{background:var(--vb-acc);color:var(--vb-onacc);box-shadow:0 0 0 2px var(--vb-k)}
.vb-mark:is(.vb-writing,.vb-chose) .vb-add{display:none}
/* The picked block's handles: its height on its bottom edge, its top and
   bottom padding and the space after it as bands over them.
   At rest they draw nothing but the height's grip: a band shows under the
   pointer or while it is held, with its value. Until 2026-12-10 the bands
   were always striped, and the owner read them as margins the editor had
   added («¿qué es esa mierda de esos márgenes rayados que genera?»).
   `.vb-hov` is the pointer where the page sees none (`hoverChrome`). */
.vb-edge{position:absolute;left:0;right:0;bottom:-9px;height:18px;pointer-events:auto;cursor:ns-resize;z-index:2}
.vb-edge::after{content:"";position:absolute;left:0;right:0;top:8px;height:2px;background:var(--vb-acc);opacity:0;transition:opacity .12s}
.vb-edge:hover::after,.vb-edge.vb-hov::after,.vb-sizing .vb-edge::after{opacity:1}
.vb-chip{position:absolute;display:flex;align-items:center;gap:8px;height:22px;padding:0 8px;border-radius:6px;box-sizing:border-box;
  background:var(--vb-k);color:var(--vb-on);box-shadow:0 0 0 1px var(--vb-line);pointer-events:auto;cursor:ns-resize;user-select:none;z-index:3}
.vb-chip small{font:700 11px/1 var(--vb-f);letter-spacing:.04em;text-transform:none;color:var(--vb-on3)}
.vb-edge .vb-chip{left:calc(50% - 22px);top:-2px}
/* With a pointer that hovers, the height's handle at rest is a grip; under
   the pointer or held it says its value. A finger has no hover: it keeps
   the value. */
@media (hover:hover){
.vb-mark:not([data-held="height"]) .vb-edge:not(:hover):not(.vb-hov) .vb-chip{top:6px;width:40px;height:6px;padding:0;gap:0;
  border-radius:3px;font-size:0;background:var(--vb-acc);box-shadow:var(--vb-hold)}
.vb-mark:not([data-held="height"]) .vb-edge:not(:hover):not(.vb-hov) .vb-chip small{display:none}
}
.vb-pad,.vb-gap{position:absolute;left:0;right:0;box-sizing:border-box;pointer-events:auto;cursor:ns-resize;z-index:1}
.vb-pad:hover,.vb-pad.vb-hov,.vb-pad.vb-on,.vb-gap:hover,.vb-gap.vb-hov,.vb-gap.vb-on{background:var(--vb-wash)}
.vb-pad[data-side="top"]:hover,.vb-pad[data-side="top"].vb-hov,.vb-pad[data-side="top"].vb-on{border-bottom:1px dashed var(--vb-acc)}
.vb-pad[data-side="bottom"]:hover,.vb-pad[data-side="bottom"].vb-hov,.vb-pad[data-side="bottom"].vb-on{border-top:1px dashed var(--vb-acc)}
.vb-gap:hover,.vb-gap.vb-hov,.vb-gap.vb-on{border-bottom:1px dashed var(--vb-acc)}
/* A finger does not hover: its bands are a faint wash it can find. */
@media (hover:none){.vb-pad,.vb-gap{background:rgb(128 134 145 / .08)}}
/* Its value beside the seam's «+», clear of the name and the bar on the
   frame's corners. */
.vb-pad .vb-chip,.vb-gap .vb-chip{left:calc(50% + 22px);top:50%;transform:translateY(-50%);display:none}
/* A band's value shows under the pointer or while it is held; the handle
   held shows its value alone, and the block's bar steps aside. */
.vb-pad:hover .vb-chip,.vb-gap:hover .vb-chip,.vb-pad.vb-hov .vb-chip,.vb-gap.vb-hov .vb-chip,
.vb-pad.vb-on .vb-chip,.vb-gap.vb-on .vb-chip{display:flex}
.vb-mark[data-held] .vb-pad:not(.vb-on) .vb-chip,.vb-mark[data-held] .vb-gap:not(.vb-on) .vb-chip,
.vb-mark[data-held]:not([data-held="height"]) .vb-edge .vb-chip{display:none}
.vb-mark.vb-dragging .vb-bar{visibility:hidden}
.vb-mark:has(.vb-pad:hover,.vb-gap:hover,.vb-pad.vb-hov,.vb-gap.vb-hov):not([data-held="height"]) .vb-edge .vb-chip{display:none}
.vb-snap{position:fixed;z-index:2147483647;height:0;border-top:1px dashed var(--vb-acc);pointer-events:none;display:none}
.vb-snap b{position:absolute;right:12px;top:-11px;padding:0 8px;border-radius:6px;background:var(--vb-k);color:var(--vb-on);
  line-height:22px;box-shadow:0 0 0 1px var(--vb-line)}
/* What is picked has its own handles alone: a part of the block (a text, a
   photo, a button) puts the block's away. */
.vb-mark:is(.vb-writing,.vb-chose) :is(.vb-edge,.vb-pad,.vb-gap){display:none}
/* The Text's width (stage 5): its two sides marked, a pill on each at half
   its height; while dragged, the sides it had, dashed and named. Under 600
   px a text already spans the page: no handles. */
.vb-wbox,.vb-wghost{position:absolute;box-sizing:border-box;pointer-events:none;z-index:1}
.vb-wbox{border-left:1px dashed var(--vb-acc);border-right:1px dashed var(--vb-acc)}
.vb-wbox.vb-on{border-left-style:solid;border-right-style:solid;background:rgb(128 134 145 / .08)}
.vb-wghost{display:none;border-left:1px dashed var(--vb-on3);border-right:1px dashed var(--vb-on3)}
.vb-wghost.vb-on{display:block}
.vb-wghost b{position:absolute;left:100%;top:0;margin-left:8px;padding:0 8px;border-radius:6px;background:var(--vb-k);
  color:var(--vb-on2);line-height:22px}
.vb-wid{position:absolute;width:6px;height:40px;margin:-20px 0 0 -3px;border-radius:3px;
  background:var(--vb-acc);box-shadow:var(--vb-hold);pointer-events:auto;cursor:ew-resize;z-index:3}
.vb-wid::before{content:"";position:absolute;inset:-4px -8px}
.vb-wid .vb-chip{left:22px;top:50%;transform:translateY(-50%);cursor:ew-resize;display:none}
.vb-wid .vb-chip.vb-flip{left:auto;right:22px}
.vb-mark:not([data-held]):has(>.vb-wid:is(:hover,.vb-hov))>.vb-wid[data-side="right"] .vb-chip,
.vb-mark[data-held="width"] .vb-wid[data-side="right"] .vb-chip{display:flex}
.vb-mark:is(.vb-writing,.vb-chose) :is(.vb-wid,.vb-wbox,.vb-wghost){display:none}
/* A size of the block's design (`info.measure`), on the edge it moves: a
   grip, and under the pointer the whole edge and its value. */
.vb-seam{position:absolute;z-index:3;pointer-events:auto;box-sizing:border-box}
.vb-seam[data-dir="x"]{width:18px;margin-left:-9px;cursor:ew-resize}
.vb-seam[data-dir="y"]{height:18px;margin-top:-9px;cursor:ns-resize}
.vb-seam::before,.vb-seam::after{content:"";position:absolute;background:var(--vb-acc)}
.vb-seam::before{opacity:0;transition:opacity .12s;box-shadow:var(--vb-halo)}
.vb-seam::after{border-radius:3px;box-shadow:var(--vb-hold)}
@media (hover:hover){.vb-seam{opacity:0;transition:opacity .15s}.vb-under>.vb-seam,.vb-seam.vb-on{opacity:1}}
.vb-seam[data-dir="x"]::before{left:8px;top:0;bottom:0;width:2px}
.vb-seam[data-dir="x"]::after{left:6.5px;top:50%;width:5px;height:28px;margin-top:-14px}
.vb-seam[data-dir="y"]::before{top:8px;left:0;right:0;height:2px}
.vb-seam[data-dir="y"]::after{top:6.5px;left:50%;width:28px;height:5px;margin-left:-14px}
.vb-seam:hover::before,.vb-seam.vb-hov::before,.vb-seam.vb-on::before{opacity:1}
.vb-seam .vb-chip{left:24px;top:50%;transform:translateY(-50%);cursor:inherit;display:none}
.vb-seam .vb-chip.vb-flip{left:auto;right:24px}
.vb-seam:hover .vb-chip,.vb-seam.vb-hov .vb-chip,.vb-seam.vb-on .vb-chip{display:flex}
.vb-mark[data-held] .vb-seam:not(.vb-on) .vb-chip,.vb-mark.vb-dragging .vb-seam:not(.vb-on){display:none}
.vb-mark:is(.vb-writing,.vb-chose) .vb-seam{display:none}
@media (max-width:599.98px){.vb-wid,.vb-wbox,.vb-wghost{display:none!important}}
/* A handle dragged with a mouse shows its keys. */
.vb-keys{position:fixed;right:16px;top:16px;z-index:2147483647;display:none;gap:14px;height:32px;padding:0 12px;align-items:center;border-radius:10px;
  background:var(--vb-s);color:var(--vb-on2);box-shadow:0 0 0 1px var(--vb-line),var(--vb-lift);font:700 12px/1 var(--vb-f);
  pointer-events:none;white-space:nowrap}
.vb-keys.vb-on{display:flex}
.vb-keys span{display:inline-flex;align-items:center;gap:6px}
.vb-keys kbd,.vb-path kbd{padding:2px 6px;border-radius:5px;background:var(--vb-r);color:var(--vb-on);font:800 11px/1.2 var(--vb-f)}
/* The text's toolbar, its menus and the button's card: the editor's own
   controls over the page. */
.vb-fmt,.vb-card,.vb-menu,.vb-path nav{background:var(--vb-s);color:var(--vb-on);border:1px solid var(--vb-line);
  box-sizing:border-box;pointer-events:auto;font:700 13px/1.2 var(--vb-f);text-transform:none;
  letter-spacing:0;text-align:left;-webkit-text-stroke:0}
.vb-fmt{position:absolute;display:none;align-items:center;gap:2px;height:40px;padding:0 6px;border-radius:12px;
  box-shadow:var(--vb-lift);white-space:nowrap;z-index:5}
.vb-mark.vb-writing .vb-fmt,.vb-mark.vb-chose .vb-fmt{display:flex}
/* Picked and not being written, its own keys do not end it. */
.vb-mark.vb-chose:not(.vb-writing) [data-end="drop"]{display:none}
.vb-moving .vb-fmt,.vb-moving .vb-menu{visibility:hidden}
/* Every button of the chrome starts from nothing: one left with the
   browser's own border read as a control from another decade (owner,
   2026-12-10, on «Listo»: «parece de windows 98»). */
.vb-fmt>button,.vb-ends>button,.vb-card button,.vb-menu button{all:unset;display:inline-flex;align-items:center;justify-content:center;
  gap:4px;box-sizing:border-box;border-radius:8px;cursor:pointer;font:inherit;color:inherit}
.vb-fmt>button,.vb-ends>button{min-width:30px;height:28px;padding:0 6px;color:var(--vb-on2)}
.vb-ends{display:flex;align-items:center;gap:4px;margin-left:auto;padding-left:4px}
.vb-fmt.vb-docked .vb-ends{position:sticky;right:-8px;padding:0 8px 0 6px;margin-right:-8px;align-self:stretch;
  background:var(--vb-s);box-shadow:-10px 0 10px -8px rgb(0 0 0 / .45)}
.vb-fmt>button.vb-wide{padding:0 6px 0 10px;color:var(--vb-on)}
.vb-fmt>button.vb-goes{gap:7px;padding:0 10px 0 8px}
.vb-fmt>button.vb-goes span{max-width:150px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.vb-fmt>button:hover,.vb-fmt>button.vb-hov,.vb-fmt>button:focus-visible,.vb-ends>button:hover,.vb-ends>button.vb-hov,.vb-ends>button:focus-visible,
.vb-menu button:hover,.vb-menu button.vb-hov,.vb-menu button:focus-visible,
.vb-card button:hover,.vb-card button.vb-hov,.vb-card button:focus-visible{background:var(--vb-r);color:var(--vb-on)}
.vb-fmt>button:focus-visible,.vb-ends>button:focus-visible,.vb-menu button:focus-visible,.vb-card button:focus-visible{box-shadow:inset 0 0 0 1.5px var(--vb-acc)}
.vb-fmt>button[aria-pressed="true"],.vb-fmt>button[aria-expanded="true"]{background:var(--vb-sel);color:var(--vb-onsel)}
.vb-fmt .vb-b{font-weight:800;font-size:14px}
.vb-fmt .vb-i{font:italic 700 14px/1 var(--vb-f)}
.vb-fmt .vb-u{text-decoration:underline;font-size:14px}
.vb-fmt>i{width:1px;height:18px;margin:0 4px;background:var(--vb-line)}
.vb-size{display:flex;align-items:center;height:28px;border-radius:8px;background:var(--vb-r)}
.vb-size>button{all:unset;display:grid;place-items:center;width:26px;height:28px;border-radius:8px;cursor:pointer;
  color:var(--vb-on2);font:700 15px/1 var(--vb-f)}
.vb-size>button:hover,.vb-size>button.vb-hov,.vb-size>button:focus-visible{background:var(--vb-line);color:var(--vb-on)}
.vb-num{all:unset;width:30px;height:28px;text-align:center;color:var(--vb-on);font:800 13px/28px var(--vb-f);
  font-variant-numeric:tabular-nums;cursor:text;-webkit-user-select:text;user-select:text}
.vb-num:focus{box-shadow:inset 0 -2px 0 var(--vb-acc)}
.vb-round>b{display:inline-flex;align-items:center;justify-content:center;gap:5px;min-width:42px;color:var(--vb-on);
  font:800 13px/28px var(--vb-f);font-variant-numeric:tabular-nums}
/* «Listo» closes what is being written: the one filled button. */
.vb-fmt .vb-done,.vb-card .vb-done{order:2;height:28px;padding:0 12px;gap:8px;background:var(--vb-acc);color:var(--vb-onacc);font:800 12px/1 var(--vb-f)}
.vb-fmt .vb-done small,.vb-card .vb-done small{font:700 11px/1 var(--vb-f);opacity:.7}
.vb-fmt .vb-done:hover,.vb-card .vb-done:hover,.vb-fmt .vb-done.vb-hov,.vb-card .vb-done.vb-hov,
.vb-fmt .vb-done:focus-visible,.vb-card .vb-done:focus-visible{background:var(--vb-acc);color:var(--vb-onacc);filter:brightness(1.08)}
.vb-dot{width:14px;height:14px;border-radius:50%;box-shadow:0 0 0 1.5px var(--vb-on)}
/* An open menu is over the picked layer's frame too, which is drawn after. */
.vb-mark:has(>.vb-menu),.vb-mark:has(>.vb-card){z-index:2147483647}
.vb-menu{position:absolute;z-index:6;display:flex;flex-direction:column;gap:2px;min-width:240px;max-width:calc(100vw - 16px);
  max-height:min(70vh,520px);overflow:auto;padding:6px;border-radius:12px;box-shadow:var(--vb-lift)}
/* Where the toolbar does not fit (a phone), it lies along the window's
   bottom as the phone's other tools, scrolling sideways, and its menus
   open over it. */
.vb-fmt.vb-docked{position:fixed;left:0;right:0;bottom:0;top:auto!important;width:auto;height:60px;
  padding:0 8px env(safe-area-inset-bottom,0px);border-width:1px 0 0;border-radius:0;overflow-x:auto;overflow-y:hidden;
  box-shadow:0 -6px 20px rgb(0 0 0 / .3)}
.vb-fmt.vb-docked>button,.vb-fmt.vb-docked .vb-ends>button{flex:none;min-width:44px;height:44px}
.vb-fmt.vb-docked .vb-size{flex:none;height:44px}
.vb-fmt.vb-docked .vb-size>button{width:44px;height:44px}.vb-fmt.vb-docked .vb-num{height:44px;line-height:44px;width:38px}
.vb-menu.vb-up{position:fixed;left:8px!important;right:8px;top:auto!important;bottom:68px;min-width:0}
/* The picked block's bar lies there too on a phone: inside the block it
   covered a short block's words, which a finger then could not reach to
   write them (2026-12-10). The page keeps room to scroll above it. */
.vb-bar.vb-docked{position:fixed;left:0;right:0;bottom:0;top:auto!important;height:60px;align-items:center;gap:2px;
  padding:0 8px env(safe-area-inset-bottom,0px);background:var(--vb-k);border-top:1px solid var(--vb-line);pointer-events:auto;
  box-shadow:0 -6px 20px rgb(0 0 0 / .3)}
.vb-bar.vb-docked b{flex:1 0 auto;min-width:72px;max-width:40vw;height:auto;padding:0 6px;border-radius:0;background:none}
.vb-bar.vb-docked button{width:44px;height:44px;border-radius:10px}
/* Its menus' buttons keep their words; a bar wider than the phone scrolls. */
.vb-bar.vb-docked{overflow-x:auto;overflow-y:hidden}
.vb-bar.vb-docked button.vb-txt{width:auto;padding:0 10px}
html.vb-room{padding-bottom:60px}
.vb-menu>button{justify-content:space-between;gap:16px;min-height:34px;padding:6px 10px;color:var(--vb-on)}
.vb-menu button[aria-checked="true"]{background:var(--vb-sel);color:var(--vb-onsel);box-shadow:inset 2px 0 0 var(--vb-acc)}
.vb-menu small{font:600 12px/1 var(--vb-f);color:var(--vb-on3);opacity:1}
/* The block's context menu, at the pointer, with each action's key. */
.vb-ctx{position:fixed;z-index:2147483647;min-width:250px}
/* A card of the picked block's list: its bar on its top edge, a «+» after
   it, and while dragged a line where it lands. */
.vb-item-hot{outline:1px solid var(--vb-acc);outline-offset:1px;box-shadow:0 0 0 3px rgb(11 13 16 / .4)}
.vb-item-busy{opacity:.45;transition:opacity .15s}
.vb-ibar{position:fixed;z-index:2147483645;display:none;align-items:center;gap:0;height:28px;padding:0 2px 0 8px;
  border-radius:8px;background:var(--vb-k);color:var(--vb-on2);box-shadow:0 0 0 1px var(--vb-line),0 4px 12px rgb(0 0 0 / .28);white-space:nowrap}
.vb-ibar b{max-width:150px;overflow:hidden;text-overflow:ellipsis;margin-right:4px;color:var(--vb-on);cursor:grab;user-select:none;touch-action:none}
.vb-ibar button{all:unset;display:grid;place-items:center;width:26px;height:24px;border-radius:6px;cursor:pointer}
.vb-ibar button:hover,.vb-ibar button.vb-hov,.vb-ibar button:focus-visible{background:var(--vb-r);color:var(--vb-on)}
.vb-ibar button[disabled]{opacity:.35;cursor:default;background:none}
.vb-ibar.vb-across [data-item=prev] svg,.vb-ibar.vb-across [data-item=next] svg{transform:rotate(-90deg)}
.vb-icopy{position:fixed!important;z-index:2147483646;margin:0!important;pointer-events:none;transform-origin:0 0;
  opacity:.94;box-shadow:0 18px 40px rgb(0 0 0 / .4);border-radius:6px;overflow:hidden}
.vb-item-moving{opacity:.35}
.vb-ibar svg{width:15px;height:15px;fill:currentColor}
.vb-iadd{all:unset;position:fixed;z-index:2147483645;display:none;place-items:center;width:22px;height:22px;margin:-11px 0 0 -11px;
  border-radius:50%;background:var(--vb-k);color:var(--vb-on);box-shadow:0 0 0 1px var(--vb-line);cursor:pointer;font:700 15px/1 var(--vb-f)}
.vb-iadd:hover,.vb-iadd.vb-hov,.vb-iadd:focus-visible{background:var(--vb-acc);color:var(--vb-onacc);box-shadow:0 0 0 2px var(--vb-k)}
.vb-iline{position:fixed;z-index:2147483647;display:none;border-radius:1px;background:var(--vb-acc);box-shadow:var(--vb-halo);pointer-events:none}
.vb-ctx>i{height:1px;margin:4px 6px;background:var(--vb-line)}
.vb-ctx>button[disabled]{opacity:.4;cursor:default;background:none}
.vb-ctx>button.vb-danger{color:var(--vb-danger)}
.vb-menu .vb-row{display:inline-flex;align-items:center;gap:10px}
.vb-menu p{margin:6px 6px 2px;padding-top:8px;border-top:1px solid var(--vb-line);font:600 12px/1.3 var(--vb-f);color:var(--vb-on3);opacity:1}
.vb-menu p.vb-cur{margin:4px 8px 6px;padding:0;border:0;max-width:280px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.vb-swatches{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:6px;padding:6px 2px}
.vb-swatches>button{flex-direction:column;gap:6px;padding:4px 0;font:600 11px/1.2 var(--vb-f);color:var(--vb-on2)}
.vb-swatches>button[aria-checked="true"]{background:none;color:var(--vb-on);box-shadow:none}
.vb-swatches span{width:30px;height:30px;border-radius:50%;box-shadow:inset 0 0 0 1px rgb(255 255 255 / .22)}
.vb-swatches>button[aria-checked="true"] span{box-shadow:0 0 0 2px var(--vb-s),0 0 0 3.5px var(--vb-acc)}
/* A color of its own, written. */
.vb-hexrow{display:flex;align-items:center;gap:10px;margin:4px 2px 2px;padding-top:10px;border-top:1px solid var(--vb-line)}
.vb-hexrow i{flex:none;width:30px;height:30px;border-radius:50%;box-shadow:inset 0 0 0 1px rgb(255 255 255 / .22)}
.vb-hexrow .vb-input{height:34px;font-variant-numeric:tabular-nums;text-transform:uppercase}
.vb-card{position:absolute;z-index:5;width:300px;padding:14px;border-radius:12px;box-shadow:var(--vb-lift)}
.vb-card>p{margin:0 0 6px;font:800 11px/1.2 var(--vb-f);letter-spacing:.08em;text-transform:uppercase;color:var(--vb-on3);opacity:1}
.vb-card>p~p{margin-top:14px}
/* The destination is a row the card's width (over its buttons' reset). */
.vb-card .vb-dest{width:100%;justify-content:flex-start;gap:10px;height:38px;padding:0 12px;
  border-radius:10px;background:var(--vb-r);font-size:14px}
.vb-card .vb-dest span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.vb-seg{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:2px;padding:3px;border-radius:10px;background:var(--vb-r)}
.vb-seg button{height:28px;border-radius:7px;color:var(--vb-on2)}
.vb-seg button[aria-checked="true"]{background:var(--vb-s);color:var(--vb-on);box-shadow:0 0 0 1px var(--vb-line)}
.vb-card-end{display:flex;justify-content:flex-end;gap:6px;margin-top:16px}
.vb-card-end button{height:28px;padding:0 12px;color:var(--vb-on2)}
/* What is being written, where the block's name was: the block and the
   part of it, on the frame's corner. */
.vb-path{position:absolute;left:0;top:0;z-index:4;display:none;align-items:center;gap:6px;white-space:nowrap;
  pointer-events:none}
.vb-mark.vb-writing .vb-path,.vb-mark.vb-chose .vb-path{display:flex}
/* It is there for a part only picked too (a photo, a shape, a text), in
   the place of the block's name: whatever is picked reads the same. */
.vb-mark.vb-chose .vb-bar:not(.vb-docked) b{visibility:hidden}
/* On a phone the path sits over the bar along the window's bottom: at the
   block's top it covered the words of the block (2026-12-10). */
@media (max-width:599px){.vb-path{position:fixed;left:8px;right:auto;top:auto!important;bottom:68px;align-items:flex-start}
.vb-path nav{border-radius:8px}}
.vb-path nav{display:flex;align-items:center;gap:8px;height:24px;padding:0 10px;border:0;border-radius:0 0 8px 0;background:var(--vb-k);
  font:800 11px/1 var(--vb-f);letter-spacing:.08em;text-transform:uppercase;opacity:1}
.vb-path nav::before{content:"";width:6px;height:6px;border-radius:50%;background:var(--vb-acc)}
.vb-path nav span{color:var(--vb-on2);opacity:1}.vb-path nav .vb-here{color:var(--vb-on);opacity:1;font-weight:800}
.vb-path svg{width:12px;height:12px;color:var(--vb-on3);opacity:1}
.vb-path small,.vb-tag{padding:0 8px;border-radius:6px;background:var(--vb-k);color:var(--vb-on2);
  font:700 11px/22px var(--vb-f)}
.vb-tag{position:fixed;z-index:2147483646;display:none;color:var(--vb-on);line-height:20px;pointer-events:none}
.vb-sizing,.vb-sizing *{cursor:ns-resize!important;user-select:none!important}
.vb-sizing.vb-sizing-x,.vb-sizing.vb-sizing-x *{cursor:ew-resize!important}
/* A photo being worked: outlined; its framing dragged over it, the photo
   following the pointer; a file over it says it replaces it. */
.vb-photo-on,.vb-photo-on img{outline:1.5px solid var(--vb-acc);outline-offset:-1.5px}
.vb-pan{position:absolute;z-index:3;pointer-events:auto;cursor:grab;touch-action:none;
  box-shadow:inset 0 0 0 1.5px var(--vb-acc),inset 0 0 0 2.5px rgb(11 13 16 / .5)}
.vb-pan .vb-chip{left:50%;transform:translateX(-50%);cursor:grab}
.vb-panning,.vb-panning *{cursor:grabbing!important;user-select:none!important}
.vb-dropzone{position:fixed;z-index:2147483646;display:none;place-items:center;pointer-events:none;box-sizing:border-box;
  border:1.5px dashed var(--vb-acc);background:rgb(11 13 16 / .5)}
.vb-dropzone b,.vb-flash{padding:0 12px;border-radius:8px;background:var(--vb-acc);color:var(--vb-onacc);line-height:28px}
.vb-flash{position:fixed;z-index:2147483646;transform:translateX(-50%);pointer-events:none;background:var(--vb-danger);color:#2A0704}
.vb-uploading img,img.vb-uploading{opacity:.55;transition:opacity .2s}
.vb-card.vb-alt{width:320px}
.vb-input{box-sizing:border-box;width:100%;height:38px;padding:0 12px;border-radius:10px;border:1px solid var(--vb-line);
  background:var(--vb-r);color:inherit;font:600 14px/1.2 var(--vb-f)}
.vb-input:focus{outline:1.5px solid var(--vb-acc);outline-offset:0;border-color:transparent}
.vb-card.vb-up{position:fixed;left:8px!important;right:8px;top:auto!important;bottom:68px;width:auto}
[data-vb-touch],.vb-grip,.vb-side,.vb-rot,.vb-edge,.vb-pad,.vb-gap,.vb-wid,.vb-seam,.vb-chip,.vb-bar b[data-grip]{touch-action:none}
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
  // What the bar and the handles of the picked block are made of: all the
  // editor says of it but the numbers it holds, which they read as they
  // are laid out. Told again with those alone changed (the panel's slider
  // being dragged, the page drawn again), they stay as they are: made
  // again each time, one being pointed at or pressed went from under the
  // pointer.
  var barOn = null, barIs = null;
  function barMade() {
    return JSON.stringify([pickedId, meta], function (k, v) {
      if (k === 'layer' || k === 'letters' || k === 'value' && typeof v !== 'string') return undefined;
      if (v && (k === 'padding' || k === 'gap' || k === 'width')) return [v.only, v.min, v.max, v['default']];
      return v;
    });
  }
  // Their slopes are measured on the block, which may be another size now.
  var tuning = null;
  function tuneSoon() {
    clearTimeout(tuning);
    tuning = setTimeout(function () {
      if (sizing || !pick.target || !seams.length) return;
      [].forEach.call(pick.el.querySelectorAll('.vb-seam'), function (old) { old.remove(); });
      drawSeams();
      refresh();
    }, 400);
  }
  function drawBar() {
    barOn = pick.target;
    barIs = barMade();
    [].forEach.call(pick.el.querySelectorAll('.vb-bar,.vb-add,.vb-edge,.vb-pad,.vb-gap,.vb-wid,.vb-seam,.vb-wbox,.vb-wghost,.vb-bmenu'), function (old) { old.remove(); });
    pick.el.classList.remove('vb-has-bar');
    seams = [];
    var b = meta && meta.bar;
    if (!pick.target) return;
    // The header and the footer have their sizes and nothing else of a
    // block's.
    if (!b) { drawSeams(); return; }
    var bar = document.createElement('div');
    bar.className = 'vb-bar';
    bar.setAttribute('role', 'toolbar');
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
      add.textContent = '+';
      pick.el.appendChild(add);
    });
  }
  // The picked block's handles (`info.height`, `info.padding`, `info.gap`
  // of vbDraftPicked): its height on its bottom edge, its top and bottom
  // padding striped, the space after it on its seam below. Each says what
  // it holds and where a drag writes («Común», or only this size).
  function drawHandles() {
    function chip() {
      var c = document.createElement('span');
      c.className = 'vb-chip';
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
      handle('vb-pad', 'Margen de arriba',
        'Arrastra para cambiar el margen de arriba. ' + keys + ': arriba y abajo juntos; Mayús: de a 1 px; doble clic: ' + back,
        'padding', 'top');
      handle('vb-pad', 'Margen de abajo',
        'Arrastra para cambiar el margen de abajo. ' + keys + ': arriba y abajo juntos; Mayús: de a 1 px; doble clic: ' + back,
        'padding', 'bottom');
    }
    if (meta.gap) {
      handle('vb-gap', 'Separación con el bloque de abajo',
        'Arrastra para cambiar la separación con el bloque de abajo; Mayús: de a 1 px; doble clic: la del tema',
        'gap', null);
    }
    // What the block's bottom edge does is the server's to say
    // (`data-vb-size`): it enlarges the content of a block that has a size
    // of its own (`info.scale`), sets the height of one that fills a height
    // (`info.height`), and is not there on a block as tall as its content,
    // whose only spaces are its padding and the gap under it.
    var size = pick.target.getAttribute('data-vb-size');
    if (meta.scale && size === 'scale') {
      handle('vb-edge', 'Tamaño del contenido',
        'Arrastra para agrandar o achicar el contenido. Esc: como estaba; doble clic: tamaño original',
        'scale', null);
    } else if (meta.height && !size) {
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
    drawSeams();
  }
  // The sizes of the picked block's design (`info.measure`: the block's
  // fields a person changes), each where the server says it shows
  // (`data-vb-measures`): on which element, what of it changes, and on
  // which of its edges the handle goes. One that changes nothing at this
  // width has no handle.
  var seams = [];
  // What carries a size's number: the block, or the page's content for one
  // that changes what is around the block too (`spec.page`).
  function carrierOf(key) {
    var page = (parsed(pick.target.getAttribute('data-vb-measures')) || []).some(function (spec) {
      return spec.k === key && spec.page;
    });
    return page ? document.getElementById('contenido') || pick.target : pick.target;
  }
  function seamSize(m) {
    var r = m.node.getBoundingClientRect();
    if (m.spec.of === 'height') return r.height;
    if (m.spec.of === 'left') return r.left - m.block.getBoundingClientRect().left;
    if (m.spec.of === 'gap') {
      var n = besideOf(m.node);
      return n ? Math.max(r.left, n.left) - Math.min(r.right, n.right) : NaN;
    }
    return r.width;
  }
  // The box of the next one, where it is beside it (not under it).
  function besideOf(node) {
    var next = node.nextElementSibling;
    if (!next || !next.getClientRects().length) return null;
    var r = node.getBoundingClientRect(), n = next.getBoundingClientRect();
    return n.top < r.bottom - 1 && n.bottom > r.top + 1 ? n : null;
  }
  // Where the handle's edge is: a column in the middle of its block moves
  // half of what it grows, and a photo at the right grows to the left.
  function seamEdge(m) {
    if (m.spec.of === 'gap' || m.spec.of === 'left') return seamSize(m);
    var r = m.node.getBoundingClientRect();
    return m.edge === 'left' ? r.left : m.edge === 'top' ? r.top : m.edge === 'bottom' ? r.bottom : r.right;
  }
  // The edge of a handle that goes on the side towards the middle.
  function seamSide(node, at) {
    if (at !== 'inner') return at || 'right';
    var r = node.getBoundingClientRect(), p = node.parentElement.getBoundingClientRect();
    return r.left + r.width / 2 > p.left + p.width / 2 ? 'left' : 'right';
  }
  // How far its edge goes and how much it grows with one more of it,
  // measured on the block for an instant; `false` when it moves nothing.
  function tuneSeam(m) { return still(function () { return measured(m); }); }
  // What measures the page by changing it for an instant leaves it where it
  // was: near its end, a block that shrinks takes the page with it.
  function still(look) {
    var top = scrollY, seen = look();
    if (scrollY !== top) window.scrollTo(scrollX, top);
    return seen;
  }
  function measured(m) {
    var st = m.carrier.style, name = m.info['var'], unit = m.info.unit || '', was = st.getPropertyValue(name);
    var low = m.info.min, high = m.info.max, by = Math.min((m.info.step || 1) * 4, (high - low) / 4);
    var px = unit === 'px' && m.spec.of !== 'gap' ? seamSize(m) : null;
    // From its block's top: at the page's end a block that shrinks moves
    // the page with it.
    var edgeAt = function () { return seamEdge(m) - (m.dir === 'y' ? m.block.getBoundingClientRect().top : 0); };
    var moves = [m.info.value, m.info.def, px, low + by].some(function (v) {
      if (v == null || !isFinite(v)) return false;
      var at = Math.max(low, Math.min(high, v)), to = at - by < low ? at + by : at - by;
      st.setProperty(name, at + unit);
      var size = seamSize(m), edge = edgeAt();
      st.setProperty(name, to + unit);
      m.grow = (seamSize(m) - size) / (to - at);
      m.slope = (edgeAt() - edge) / (to - at);
      m.at = at;
      m.size = size;
      return Math.abs(m.slope) > 0.02 && Math.abs(m.grow) > 0.02;
    });
    if (was) st.setProperty(name, was); else st.removeProperty(name);
    return moves;
  }
  // The number it holds as it shows: a column wider than the window is as
  // wide as the window.
  function seamValue(m) {
    var v = m.at + (seamSize(m) - m.size) / m.grow;
    return m.info.value != null && Math.abs(m.info.value - v) < (m.info.step || 1) ? m.info.value : v;
  }
  function drawSeams() {
    seams = [];
    var info = meta && meta.measure;
    if (!info || !pick.target) return;
    (parsed(pick.target.getAttribute('data-vb-measures')) || []).forEach(function (spec) {
      if (!info[spec.k] || seamOf(spec.k)) return;
      (spec.on === ':scope' ? [pick.target] : spec.on === ':parent' ? [pick.target.parentElement] :
        [].slice.call(pick.target.querySelectorAll(spec.on), 0, 8)).some(function (node) {
        if (!node.getClientRects().length) return false;
        var m = { spec: spec, info: info[spec.k], node: node, block: pick.target, carrier: carrierOf(spec.k) };
        m.edge = seamSide(node, spec.at);
        m.dir = m.edge === 'top' || m.edge === 'bottom' ? 'y' : 'x';
        if (!tuneSeam(m)) return false;
        // Pulled out, it grows: where that edge goes in as it does (the
        // first of a centered row), the other one.
        var back = m.edge === 'right' ? 'left' : m.edge === 'left' ? 'right' : null;
        if (back && spec.of === 'width' && m.slope > 0 === (m.edge === 'left')) {
          m.edge = back;
          if (!tuneSeam(m)) return false;
        }
        addSeam(m);
        return true;
      });
    });
  }
  function addSeam(m) {
    var el = document.createElement('div'), key = m.spec.k;
    el.className = 'vb-seam';
    el.setAttribute('data-dir', m.dir);
    el.setAttribute('data-key', key);
    el.setAttribute('role', 'slider');
    el.setAttribute('aria-label', m.info.label);
    el.setAttribute('aria-valuemin', String(m.info.min));
    el.setAttribute('aria-valuemax', String(m.info.max));
    el.title = m.info.label + ': se arrastra; doble clic, ' + (m.info.only ? 'como en todos los tamaños' : 'el del diseño');
    var chip = document.createElement('span');
    chip.className = 'vb-chip';
    el.appendChild(chip);
    el.addEventListener('pointerdown', function (event) { startDrag(event, 'measure', key); });
    el.addEventListener('dblclick', function (event) {
      event.preventDefault();
      event.stopPropagation();
      resetDrag('measure', key);
    });
    m.el = el;
    seams.push(m);
    pick.el.appendChild(el);
  }
  function seamOf(key) { return seams.filter(function (m) { return m.spec.k === key; })[0] || null; }
  // Each handle on its edge now ([s], the one held).
  function layoutSeams(r, s) {
    seams.forEach(function (m) {
      var n = m.node.getBoundingClientRect(), by = m.spec.by || 0, held = s && s.kind === 'measure' && s.side === m.spec.k ? s : null;
      var next = m.spec.of === 'gap' ? besideOf(m.node) : null;
      var x = next ? (Math.min(n.right, next.right) + Math.max(n.left, next.left)) / 2 : m.edge === 'left' ? n.left : n.right;
      var y = m.edge === 'top' ? n.top : n.bottom;
      // One of what holds the block, or beside it, is past the block's edge.
      var past = m.spec.on === ':parent' || (m.spec.on === ':scope' && m.spec.of === 'gap');
      var seen = m.node.getClientRects().length > 0 && (m.spec.of !== 'gap' || !!next) &&
        (past || (m.dir === 'x' ? x >= r.left - 1 && x <= r.right + 1 : y >= r.top - 1 && y <= r.bottom + 1));
      m.el.style.display = seen ? 'block' : 'none';
      if (!seen) return;
      if (by && !next) {
        x = Math.max(r.left + 4, Math.min(r.right - 4, m.edge === 'left' ? x - by : x + by));
        y = Math.max(r.top + 4, Math.min(r.bottom - 4, m.edge === 'top' ? y - by : y + by));
      }
      if (m.dir === 'x') {
        var top = Math.max(n.top, r.top), bottom = Math.min(n.bottom, r.bottom);
        m.el.style.left = (x - r.left) + 'px';
        m.el.style.top = (top - r.top) + 'px';
        m.el.style.height = Math.max(24, bottom - top) + 'px';
      } else {
        var left = Math.max(n.left, r.left), right = Math.min(n.right, r.right);
        m.el.style.top = (y - r.top) + 'px';
        m.el.style.left = (left - r.left) + 'px';
        m.el.style.width = Math.max(24, right - left) + 'px';
      }
      var v = held && held.begun ? held.to : Math.round(seamValue(m)), chip = m.el.firstChild;
      m.el.classList.toggle('vb-on', !!(held && held.begun));
      m.el.setAttribute('aria-valuenow', String(v));
      chipText(chip, m.info.label + ' · ' + v + (m.info.shown ? ' ' + m.info.shown : m.info.unit === 'px' ? ' px' : ''), m.info.only || '');
      chip.classList.remove('vb-flip');
      if (x + 24 + chip.offsetWidth > innerWidth - 8) chip.classList.add('vb-flip');
    });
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
  // A layer of words has a handle on its side too: its width, where its
  // words fall into place.
  var layerSide = document.createElement('i');
  layerSide.className = 'vb-side';
  layerSide.title = 'Arrastra para cambiar el ancho';
  layerPick.el.appendChild(layerSide);
  // Its rotation handle above it, as the canvas's (Shift snaps to 15°).
  var layerTurn = document.createElement('i');
  layerTurn.className = 'vb-rot';
  layerTurn.title = 'Arrastra para girar. Mayús ajusta a 15 grados.';
  layerTurn.innerHTML = '<svg viewBox="0 0 24 24"><path d="M20 12a8 8 0 1 1-2.34-5.66"/><path d="M20 4v4.5h-4.5"/></svg>';
  layerPick.el.appendChild(layerTurn);
  var layerAngle = document.createElement('b');
  layerAngle.className = 'vb-angle';
  layerPick.el.appendChild(layerAngle);
  // The letters of a layer of words (a text, a button with a look of its
  // own): the element that draws them, their size and the space between
  // them, in the canvas's units where its text goes with it (`scaled`), or
  // in pixels. `null` for any other layer.
  function lettersOf(el) {
    var text = el.classList.contains('cl-text');
    var node = text ? el.firstElementChild : el.classList.contains('cl-btn') ? el : null;
    var st = node && node.getAttribute('style');
    if (!st) return null;
    var size = /font(?:-size)?:[^;]*?calc\(([\d.]+) \* var\(--s\)\)(?:\/([\d.]+))?/.exec(st), scaled = !!size;
    if (!size) size = /font(?:-size)?:(?:[^;]*?\s)?([\d.]+)px(?:\/([\d.]+)px)?/.exec(st);
    if (!size) return null;
    var gap = /letter-spacing:(?:calc\()?(-?[\d.]+)/.exec(st);
    return {
      node: node, text: text, scaled: scaled, size: parseFloat(size[1]),
      // A line in pixels goes with the size: its share of it.
      line: !scaled && size[2] ? parseFloat(size[2]) / parseFloat(size[1]) : null,
      gap: gap ? parseFloat(gap[1]) : 0, gapScaled: /letter-spacing:calc/.test(st), style: st
    };
  }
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
      m.el.classList.toggle('vb-words', !!lettersOf(t));
    }
    if (r.width === 0 && r.height === 0) { m.el.classList.remove('vb-on'); return; }
    var s = m.el.style;
    s.left = r.left + 'px'; s.top = r.top + 'px';
    s.width = r.width + 'px'; s.height = r.height + 'px';
    m.el.firstChild.textContent = t.getAttribute('data-block-label') || '';
    m.el.firstChild.style.display = m.el.firstChild.textContent ? '' : 'none';
    m.el.classList.toggle('vb-out', m !== layerPick && !t.classList.contains('blk') && r.left > 12 && r.right < innerWidth - 12);
    // The header's name would be over its logo: under it. Another's that
    // would be over the header, inside the part, where the header leaves it.
    var head = t.getAttribute('data-block-id') === 'header', under = head ? 0 : cover();
    m.el.classList.toggle('vb-inside', r.top < under + 24);
    m.el.classList.toggle('vb-below', head && r.top < 24);
    m.el.firstChild.style.top = r.top < under ? (under - r.top) + 'px' : '';
    m.el.classList.add('vb-on');
    if (m === pick) frameWords(r);
    var tools = m.el.querySelector('.vb-fmt:not(.vb-pbar)');
    if (tools && edit && edit.on) {
      // Above the text being written (over the block's top edge too), or
      // below it when the header leaves no room; along the window's
      // bottom where it does not fit across (a phone).
      tools.classList.remove('vb-docked');
      if (tools.scrollWidth > innerWidth - 16) {
        tools.classList.add('vb-docked');
        tools.style.left = '';
        tools.style.top = '';
      } else {
        // (A slide's layer has its turn handle over it.)
        var held = edit.layer ? edit.host : null;
        var t = held ? held.getBoundingClientRect() : wordsRect(edit.el);
        var room = cover() + 4 - r.top;
        var y = t.top - r.top - tools.offsetHeight - (held && !edit.typing ? 46 : 12);
        if (y < room) y = t.top + t.height - r.top + 14;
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
    var hidden = Math.max(0, cover() - r.top);
    var path = m.el.querySelector('.vb-path');
    if (path) path.style.top = Math.min(hidden, Math.max(0, r.height - 24)) + 'px';
    var bar = m.el.querySelector('.vb-bar');
    if (bar) {
      // In sight while the block is: on the frame's top edge, or right
      // below the header that stays on top (sticky, or fixed over the
      // home's first block) where that edge is under it; along the
      // window's bottom on a phone, where inside the block it covers its
      // words. The «+» of its upper seam stays in the middle of the seam:
      // on the header's own edge where the header lies over it (under it,
      // it lay on the part's words), nowhere once it is scrolled past.
      bar.classList.toggle('vb-docked', innerWidth < 600);
      var add = m.el.querySelector('.vb-add.vb-before');
      if (add) {
        add.style.top = hidden + 'px';
        add.style.display = r.top < 0 ? 'none' : '';
      }
      bar.style.top = Math.min(hidden, Math.max(0, r.height - 32)) + 'px';
      // A block lower than its bar (a line of text, a separator) has it
      // outside: over it, or under it without room above.
      var low = r.height < 64 && innerWidth >= 600;
      bar.classList.toggle('vb-out', low);
      bar.classList.toggle('vb-below', low && r.top - 34 < cover());
      // What the text's tools cover of it is not there meanwhile: half a
      // button that shows under them is nobody's.
      var over = tools && edit && edit.on && !tools.classList.contains('vb-docked') ? tools.getBoundingClientRect() : null;
      var covered = function (x) {
        var q = x.getBoundingClientRect();
        return !!over && q.left < over.right + 6 && q.right > over.left - 6 && q.top < over.bottom + 6 && q.bottom > over.top - 6;
      };
      var whole = [].slice.call(bar.querySelectorAll('button')), some = whole.some(covered);
      whole.forEach(function (x) { x.classList.toggle('vb-under', some); });
      bar.firstChild.classList.toggle('vb-under', covered(bar.firstChild));
    }
  }
  // The frame of the words picked or being written (a text's, a button's),
  // in the overlay: around them, whatever the page paints over them. It has
  // the handles a slide's texts have: its corner sizes the letters (the
  // whole button), its side the box they fall into place in (owner,
  // 2026-12-10: «¿por qué un recuadro de texto del carrusel se puede
  // cambiar de tamaño y el de Instagram no?»).
  function frameWords(r) {
    var text = edit && edit.on && !edit.layer;
    var on = text ? edit.el : btn && btn.on ? btn.label : null;
    var frame = pick.el.querySelector('.vb-field');
    if (!on) { if (frame) frame.remove(); return; }
    if (!frame) {
      frame = document.createElement('div');
      frame.className = 'vb-field';
      [['vb-grip', 'Arrastra para cambiar el tamaño de la letra; doble clic: el de antes', false],
        ['vb-side', 'Arrastra para cambiar el ancho; doble clic: el de antes', true]].forEach(function (h) {
        var x = document.createElement('i');
        x.className = h[0];
        x.title = h[1];
        x.addEventListener('pointerdown', function (event) { startWording(event, h[2]); });
        x.addEventListener('dblclick', function (event) {
          event.preventDefault();
          event.stopPropagation();
          setFormat(h[2] ? { boxWidth: null } : edit && edit.btn ? { scale: null } : { fontSize: null });
        });
        frame.appendChild(x);
      });
      pick.el.appendChild(frame);
    }
    frame.classList.toggle('vb-sizes', !!(text && edit.full));
    frame.classList.toggle('vb-boxes', !!(text && edit.box));
    frame.classList.toggle('vb-at-left', !!(text && sideOf() === 'right'));
    var w = text ? wordsRect(on) : on.getBoundingClientRect(), out = 5;
    frame.style.left = (w.left - r.left - out) + 'px';
    frame.style.top = (w.top - r.top - out) + 'px';
    frame.style.width = (w.width + 2 * out) + 'px';
    frame.style.height = (w.height + 2 * out) + 'px';
  }
  function alignOf(el) {
    var a = getComputedStyle(el).textAlign;
    return a === 'center' || a === '-webkit-center' ? 'center' : a === 'right' || a === 'end' ? 'right' : 'left';
  }
  // Which way the box picked grows: where its words are read from, or, a
  // button's, the side of its place that stays put (tried on it once).
  function sideOf() {
    if (!edit.btn) return alignOf(edit.el);
    if (edit.grows) return edit.grows;
    var st = edit.host.style, was = st.width, a = edit.host.getBoundingClientRect();
    st.width = (edit.host.offsetWidth + 40) + 'px';
    var b = edit.host.getBoundingClientRect();
    st.width = was;
    var left = a.left - b.left, right = b.right - a.right;
    edit.grows = left < 1 || right > left * 3 ? 'left' : right < 1 || left > right * 3 ? 'right' : 'center';
    return edit.grows;
  }
  // The box whose width its side changes: the text, or the button whole.
  function boxEl() { return edit.btn ? edit.host : edit.el; }
  // How many times its own size what is picked is drawn (the block's
  // content enlarged, the button itself).
  function zoomOf(el) {
    var z = el.currentCSSZoom || (el.offsetWidth ? el.getBoundingClientRect().width / el.offsetWidth : 1);
    return z > 0 ? z : 1;
  }
  // Where the words are: their box where it has a width of its own, what
  // they take of it where it is as wide as its block (a title, centered).
  function wordsRect(el) {
    var box = el.getBoundingClientRect();
    var own = { left: box.left, top: box.top, width: box.width, height: box.height };
    if (edit && edit.btn && edit.el === el) {
      box = edit.host.getBoundingClientRect();
      return { left: box.left, top: box.top, width: box.width, height: box.height };
    }
    if (edit && edit.el === el && (edit.layer || fmtNow().boxWidth)) return own;
    var range = document.createRange();
    range.selectNodeContents(el);
    var w = range.getBoundingClientRect();
    if (!(w.width > 0)) return own;
    own.left = Math.max(box.left, Math.min(w.left, box.right - 24));
    own.width = Math.max(24, Math.min(box.right, w.right) - own.left);
    return own;
  }
  // A handle of a text's frame held: its corner sizes the letters, along
  // the words' own diagonal; its side the box, at the pace its edge moves
  // (a centered box grows on both sides). Escape leaves it as it was; what
  // it changes is written on release, as any of its toolbar's.
  var wording = null;
  function startWording(event, side) {
    if (event.button !== 0 || !event.isPrimary || !edit || !edit.on || !edit.full || edit.layer) return;
    event.preventDefault();
    event.stopPropagation();
    closeMenus();
    var w = wordsRect(edit.el);
    wording = {
      side: side, x: event.clientX, y: event.clientY, w: w.width, h: w.height, size: sizeNow(),
      align: sideOf(), begun: false,
      was: { fontSize: fmtNow().fontSize || null, boxWidth: fmtNow().boxWidth || null, scale: fmtNow().scale || null }
    };
  }
  function beginWording(m) {
    m.begun = true;
    document.documentElement.classList.add('vb-sizing', 'vb-sizing-x');
    if (!m.side) return;
    // The widest its block lets it be, and how far its edge goes with it.
    var box = boxEl(), scale = sizeScale() * (edit.btn ? zoomOf(box) / (fmtNow().scale || 1) : zoomOf(box)), edge = function () {
      var r = box.getBoundingClientRect();
      return m.align === 'right' ? r.left : r.right;
    };
    setFormat({ boxWidth: edit.btn ? BUTTON_MAX : 2400 });
    m.most = Math.floor(box.getBoundingClientRect().width / scale);
    // Never narrower than its longest word.
    setFormat({ boxWidth: edit.btn ? BUTTON_MIN : 60 });
    m.least = Math.min(m.most, Math.max(edit.btn ? BUTTON_MIN : 60, Math.ceil(box.scrollWidth * zoomOf(box) / scale)));
    m.from = Math.max(m.least, Math.min(m.most, Math.round(m.w / scale)));
    setFormat({ boxWidth: m.from });
    var a = edge(), step = m.from > 120 ? -40 : 40;
    setFormat({ boxWidth: m.from + step });
    m.pace = (edge() - a) / step;
    setFormat({ boxWidth: m.from });
  }
  document.addEventListener('pointermove', function (event) {
    var m = wording;
    if (!m || !event.isPrimary || !edit) return;
    var dx = event.clientX - m.x, dy = event.clientY - m.y;
    if (!m.begun) {
      if (Math.abs(dx) < 3 && Math.abs(dy) < 3) return;
      beginWording(m);
    }
    event.preventDefault();
    if (m.side) {
      if (!m.pace) return;
      setFormat({ boxWidth: Math.max(m.least, Math.min(m.most, Math.round(m.from + dx / m.pace))) });
    } else {
      var across = m.align === 'center' ? dx * 2 : m.align === 'right' ? -dx : dx;
      var k = 1 + (across * m.w + dy * m.h) / (m.w * m.w + m.h * m.h);
      setSize(Math.max(SIZE_MIN, m.size * k));
    }
    showFormatting();
    soon();
  }, true);
  function endWording(keep) {
    var m = wording;
    if (!m) return false;
    wording = null;
    document.documentElement.classList.remove('vb-sizing', 'vb-sizing-x');
    if (!m.begun) return true;
    dragged = Date.now();
    if (!keep) setFormat(m.side ? { boxWidth: m.was.boxWidth } : edit && edit.btn ? { scale: m.was.scale } : { fontSize: m.was.fontSize });
    keepNow();
    soon();
    return true;
  }
  document.addEventListener('pointerup', function () { endWording(true); }, true);
  document.addEventListener('pointercancel', function () { endWording(false); }, true);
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
    var held = edit && !edit.layer ? null : shownLayer();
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
    if (turn && pick.target && part(turn) === pick.target && !inHand()) return;
    event.preventDefault();
    event.stopPropagation();
    // Inside the text picked: pressed again it is written; one being
    // written (or the key press a summary turns into a click) keeps its
    // caret.
    if (edit && onWords(event.target)) {
      if (edit.on) startTyping();
      else if (event.detail > 1) edit.wants = true;
      return;
    }
    if (btn && btn.on && btn.label.contains(event.target)) return;
    var near = function (selector) { return event.target.closest && event.target.closest(selector); };
    if (near('.vb-field')) return;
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
    if (end) { endWords(end.getAttribute('data-end') === 'keep'); return; }
    var format = near('.vb-fmt [data-fmt]');
    if (format) { toggle(format.getAttribute('data-fmt')); return; }
    var sizeStep = near('.vb-fmt [data-size]');
    if (sizeStep) { stepSize(+sizeStep.getAttribute('data-size')); return; }
    var turnRound = near('.vb-fmt [data-round]');
    if (turnRound) { stepRound(+turnRound.getAttribute('data-round')); return; }
    if (near('.vb-fmt [data-fit]')) {
      if (edit && edit.layer) setOfLayer({ fit: edit.layer.values.fit === 'contain' ? 'cover' : 'contain' });
      return;
    }
    var menu = near('.vb-fmt [data-menu]');
    if (menu) { openMenu(menu.getAttribute('data-menu'), menu); return; }
    var set = near('.vb-menu [data-set]');
    if (set) { chosen(set.getAttribute('data-set'), set.getAttribute('data-value')); return; }
    if (near('.vb-menu [data-ask],.vb-fmt [data-ask]')) { askLink(); return; }
    var ofLayer = near('.vb-fmt [data-lay]');
    if (ofLayer) {
      var asked = ofLayer.getAttribute('data-lay');
      if (asked !== 'photo') done(true);
      layerCommand(asked);
      return;
    }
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
      keepNow();
      var id = pick.target && pick.target.getAttribute('data-block-id');
      var action = act.getAttribute('data-action');
      if (id) send('vbDraftAction', [id, action], { type: 'vb-draft-action', id: id, action: action });
      return;
    }
    if (event.target.closest && event.target.closest('.vb-mark')) return;
    var pressed = edit || btn ? null : pressable(event.target);
    if (pressed) { beginButton(pressed, event.detail > 1); return; }
    var text = editable(event.target);
    if (text && !edit && !btn) { begin(text, event.detail > 1); return; }
    var layer = edit ? null : layerOf(event.target);
    if (layer) { askLayer(layer, event.detail > 1); return; }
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
    // What is pressed of a block that is not picked yet is picked with it:
    // its text, its button, its slide's layer, its photo. Not the photo it
    // has behind everything: that is the block itself.
    var inner = found && found !== pick.target && event.target.closest
      ? event.target.closest('[data-edit-text],[data-edit-button],[data-layer],[data-edit-image]') : null;
    if (inner && inner.hasAttribute('data-edit-image') && fills(inner, found)) inner = null;
    wanted = inner && part(inner) === found
      ? { id: found.getAttribute('data-block-id'), el: inner, type: event.detail > 1, at: Date.now() } : null;
    // A press on the block itself lets its slide's layer go.
    if (found && found === pick.target && layerSel && can('layers')) { leaveLayer(); return; }
    tell(found ? found.getAttribute('data-block-id') : null);
  }, true);
  var wanted = null;
  function enterWanted() {
    var w = wanted;
    if (!w || w.id !== pickedId) return;
    wanted = null;
    if (!can('layers') || !pick.target || !w.el.isConnected || part(w.el) !== pick.target || Date.now() - w.at > 4000 || edit || btn || pic) return;
    if (w.el.hasAttribute('data-layer')) askLayer(w.el, w.type);
    else if (w.el.hasAttribute('data-edit-button')) beginButton(w.el, w.type);
    else if (w.el.hasAttribute('data-edit-text')) begin(w.el, w.type);
    else if (can('photos')) beginPhoto(w.el);
  }
  // Whether [el] covers all of [block].
  function fills(el, block) {
    var a = el.getBoundingClientRect(), b = block.getBoundingClientRect();
    return a.width >= b.width * .9 && a.height >= b.height * .9;
  }
  document.addEventListener('submit', function (event) { event.preventDefault(); }, true);
  document.addEventListener('mouseover', function (event) {
    hover.target = part(event.target);
    heat(event.target, event.clientX, event.clientY);
    under(event.clientX, event.clientY);
    soon();
  }, true);
  document.addEventListener('mouseleave', function () { hover.target = null; under(-1, -1); soon(); });
  // The sizes of the picked block show their handles while the pointer is on
  // it (a finger has no pointer: there they always show).
  function under(x, y) {
    var r = pick.target && x >= 0 ? pick.target.getBoundingClientRect() : null;
    pick.el.classList.toggle('vb-under', !!r && x >= r.left - 8 && x <= r.right + 8 && y >= r.top - 8 && y <= r.bottom + 8);
  }
  addEventListener('scroll', soon, { passive: true, capture: true });
  addEventListener('resize', soon);
  addEventListener('load', soon);
  if (window.ResizeObserver) new ResizeObserver(soon).observe(document.body);
  // The frame of the words being written grows with them, and the box of a
  // slide's text whose words are each on the line they were written in.
  document.addEventListener('input', function () {
    if (edit && edit.typing && edit.whole) widen(edit);
    soon();
  });
  // The editor's own controls under the pointer (`vb-hov`). The desktop
  // app's native view gets no pointer moves, so `:hover` never matches there:
  // a handle did not light up, a band did not say its value and a button of
  // the bar did not answer the pointer (seen in the app, 2026-12-10; the
  // stand-in page the stages were checked on has a pointer of its own).
  var HOVERABLE = '.vb-field .vb-grip,.vb-field .vb-side,.vb-layer .vb-grip,.vb-layer .vb-side,.vb-edge,.vb-pad,.vb-gap,.vb-wid,.vb-seam,.vb-add,.vb-bar button,.vb-bar b[data-grip],.vb-menu button,.vb-fmt button,.vb-card button,.vb-ibar button,.vb-ends>button';
  var hovered = [];
  function hoverChrome(node) {
    var now = [];
    var el = node && node.closest ? node.closest(HOVERABLE) : null;
    while (el) {
      now.push(el);
      el = el.parentElement && el.parentElement.closest ? el.parentElement.closest(HOVERABLE) : null;
    }
    hovered.forEach(function (old) { if (now.indexOf(old) < 0) old.classList.remove('vb-hov'); });
    now.forEach(function (on) { on.classList.add('vb-hov'); });
    hovered = now;
  }
  // The pointer the page asks for there: the editor shows it, since the
  // native view cannot (`cursor` of its own CSS; none for the arrow).
  function cursorAt(node) {
    if (!node) return '';
    var c = getComputedStyle(node).cursor || '';
    if (c === 'auto' || c === 'default') {
      return node.closest && node.closest('[contenteditable="true"],[contenteditable="plaintext-only"]') ? 'text' : '';
    }
    return c;
  }
  // The desktop editor's native view gets no pointer moves: the editor
  // tells where its pointer is, as fractions of the window (-1: gone), and
  // is told the pointer to show.
  window.vbDraftHover = function (fx, fy) {
    var node = fx < 0 ? null : document.elementFromPoint(fx * innerWidth, fy * innerHeight);
    hover.target = part(node);
    heat(node);
    hoverChrome(node);
    under(fx < 0 ? -1 : fx * innerWidth, fy * innerHeight);
    soon();
    return cursorAt(node);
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
  // The controls over the page have their own colors (the stylesheet's
  // `--vb-*`), the same in a light editor and in a dark one, on a light
  // page and on a dark one: nothing is painted from the editor's palette
  // (until 2026-12-10 they took its roles, and came out light blue).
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
  // [type]: pressed twice, its words are written at once.
  var typeLayer = null;
  function askLayer(l, type) {
    var id = pick.target.getAttribute('data-block-id');
    var holder = l.closest('[data-canvas-slide]');
    var raw = holder ? holder.getAttribute('data-canvas-slide') : 'root';
    var slide = raw === 'root' ? -1 : +raw;
    var layer = l.getAttribute('data-layer');
    typeLayer = type ? layer : null;
    send('vbDraftLayer', [id, slide, layer],
      { type: 'vb-draft-layer', id: id, slide: slide, layer: layer });
  }
  // The layer picked let go: its block stays picked.
  function leaveLayer() {
    if (!layerSel || !pick.target) return;
    var id = pick.target.getAttribute('data-block-id');
    send('vbDraftLayer', [id, layerSel.slide, null],
      { type: 'vb-draft-layer', id: id, slide: layerSel.slide, layer: null });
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
    var html = '<button type="button" class="vb-wide" data-photo="pick">' + icon('photo') + 'Reemplazar</button>';
    if (pic.info.framed && framing(pic.img)) {
      html += '<button type="button" class="vb-wide" data-photo="frame" aria-pressed="false">' + icon('frame') +
        'Encuadre</button>';
    }
    if (typeof pic.info.alt === 'string') html += '<button type="button" data-photo="alt">Texto alt.</button>';
    if (TOUCH) html += '<span class="vb-ends"><button type="button" class="vb-done" data-photo="end">Listo</button></span>';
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
    // A text that is not a block's may be drawn with words it does not
    // hold (a category's name): the editor starts from those.
    if (text === undefined && (phase === 'look' || phase === 'begin')) text = wordsOf(e.el);
    send('vbDraftEdit', [e.id, e.field, phase, text === undefined ? null : text, e.token, formatting || null],
      { type: 'vb-draft-edit', id: e.id, field: e.field, phase: phase, text: text, token: e.token,
        formatting: formatting || null });
  }
  // The text as it was drawn, its look included.
  function putBack(e) {
    e.el.innerHTML = e.html;
    if (e.style === null || e.style === undefined) e.el.removeAttribute('style');
    else e.el.setAttribute('style', e.style);
    drawMates(e, e.fmt || {});
  }
  // The header and the footer: those of their texts that share a name (the
  // links) share their letters, and are drawn with one of them.
  function ofSite(block) {
    return !!block && /^(header|footer)$/.test(block.getAttribute('data-block-id'));
  }
  function drawMates(e, as) {
    var block = part(e.el);
    if (!ofSite(block)) return;
    textsOf(block, e.field.split('@')[0]).forEach(function (el) {
      if (el !== e.el) drawnAs(el, as, parsed(el.getAttribute('data-vb-fmt')));
    });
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
    if (edit.layer) {
      drawLayer(values);
    } else {
      Object.keys(values).forEach(function (k) { edit.changes[k] = values[k]; });
      dress();
    }
    edit.changedAt = Date.now();
    showFormatting();
    soon();
    keepSoon();
  }
  // The text in its formatting, as the server will draw it.
  function dress() {
    if (edit.btn) { dressButton(); return; }
    var as = fmtNow(), css = vbFmt.style(as, edit.preset);
    if (css) edit.el.setAttribute('style', css); else edit.el.removeAttribute('style');
    drawMates(edit, as);
  }
  // What the toolbar changes of a text that is picked and not being
  // written is written as it is changed, a moment after the last change.
  var keepTimer = 0;
  function keepSoon() {
    clearTimeout(keepTimer);
    if (wording || !edit || edit.typing) return;
    keepTimer = setTimeout(keepNow, 280);
  }
  function keepNow() {
    clearTimeout(keepTimer);
    var e = edit;
    if (!e || !e.on || e.typing) return;
    if (e.layer) { sendLayer(); return; }
    if (!e.light || !Object.keys(e.changes).length) return;
    if (e.btn) buttonSay(e, 'set', buttonValue(e, e.raw)); else editMessage(e, 'set', null, e.changes);
    e.fmt = fmtNow();
    e.changes = {};
  }
  // A theme style is the text's whole typography: choosing one clears the
  // size, line, spacing, weight and family set for this text alone.
  function setStyle(value) {
    if (edit && edit.layer) { setLayerStyle(value); return; }
    setFormat({ textStyle: value || null, fontSize: null, lineHeight: null, letterSpacing: null,
      fontWeight: null, fontFamily: null });
  }
  // The size the text has, in pixels: its own, or the one its style draws
  // at this width.
  var SIZE_MIN = 8, SIZE_MAX = 200;
  // What the block multiplies its letters by where they go with its height
  // (`--ct`, the gallery): the toolbar speaks of the size that is seen.
  function sizeScale() {
    var scale = !edit.layer && edit.preset && edit.preset.k ? parseFloat(getComputedStyle(edit.el).getPropertyValue('--ct')) : 1;
    return scale > 0 ? scale : 1;
  }
  function sizeNow() {
    if (edit.btn) return Math.round(parseFloat(getComputedStyle(edit.el).fontSize) * (fmtNow().scale || 1));
    var own = fmtNow().fontSize;
    return Math.round(typeof own === 'number' ? own * sizeScale() : parseFloat(getComputedStyle(edit.el).fontSize));
  }
  function setSize(v) {
    if (!edit || !edit.on || !edit.full) return;
    var seen = Math.max(SIZE_MIN, Math.min(edit.layer ? 600 : SIZE_MAX, Math.round(v)));
    // A button is sized whole: its letters and the room around them.
    if (edit.btn) {
      var k = seen / parseFloat(getComputedStyle(edit.el).fontSize);
      setFormat({ scale: Math.max(BUTTON_LEAST, Math.min(BUTTON_MOST, Math.round(k * 100) / 100)) });
      return;
    }
    setFormat({ fontSize: Math.round(seen / sizeScale() * 10) / 10 });
  }
  // A step of the buttons: finer on small letters.
  function stepSize(way) {
    var v = sizeNow(), by = v + way < 20 ? 1 : v + way < 48 ? 2 : 4;
    setSize(Math.round((v + way * by) / by) * by);
  }
  // The keys of the size while it is written: the arrows by 1 (⇧: 10),
  // Enter back to the words, Escape back with the size it had.
  function sizeKey(event) {
    var field = event.target;
    if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
      event.preventDefault();
      setSize(sizeNow() + (event.key === 'ArrowUp' ? 1 : -1) * (event.shiftKey ? 10 : 1));
      field.value = String(sizeNow());
      field.select();
    } else if (event.key === 'Enter' || event.key === 'Escape') {
      event.preventDefault();
      if (edit.typing) edit.el.focus(); else field.blur();
    }
  }
  // A theme color replaces a color of its own, and back.
  function setColor(value) {
    if (edit && edit.layer) { if (value) setHex(hexOf(vbFmt.roles[value])); return; }
    setFormat({ colorRole: value || null, textColor: null });
  }
  function setHex(hex) {
    if (!edit || !hex) return;
    if (edit.btn) setFormat({ ink: hex });
    else if (edit.layer) setFormat({ hex: hex });
    else setFormat({ textColor: 0xFF000000 + parseInt(hex.slice(1), 16), colorRole: null });
  }
  // A color of the page as #RRGGBB.
  function hexOf(css) {
    var probe = document.createElement('i');
    probe.style.cssText = 'position:absolute;visibility:hidden;color:' + css;
    document.body.appendChild(probe);
    var m = /rgba?\((\d+)[ ,]+(\d+)[ ,]+(\d+)/.exec(getComputedStyle(probe).color);
    probe.remove();
    return m ? '#' + [1, 2, 3].map(function (i) { return ('0' + (+m[i]).toString(16)).slice(-2); }).join('').toUpperCase() : null;
  }
  // The weight the design draws a text at, and whether it is drawn bold
  // now: a title that is bold already is let go of it by the same key.
  function designWeight() {
    var style = vbFmt.styles[fmtNow().textStyle];
    return style ? style.w : edit.preset ? edit.preset.w : 400;
  }
  function boldNow() {
    var f = fmtNow();
    if (f.bold === true) return true;
    return (typeof f.fontWeight === 'number' ? (f.fontWeight + 1) * 100 : designWeight()) >= 600;
  }
  function toggle(name) {
    if (!edit || !edit.on || !edit.full || edit.btn) return;
    if (name === 'bold' && !edit.layer && can('letters')) {
      var bold = designWeight() >= 600;
      setFormat(boldNow() ? { bold: null, fontWeight: bold ? 3 : null } : { bold: bold ? null : true, fontWeight: null });
      return;
    }
    var on = fmtNow()[name] !== true;
    var change = {};
    change[name] = on ? true : null;
    setFormat(change);
  }
  var ALIGN = [['', 'Del bloque', ''], ['left', 'Izquierda', 'start'], ['center', 'Centro', 'center'],
    ['right', 'Derecha', 'right'], ['justify', 'Justificado', 'justify']];
  function drawFormatting() {
    var old = pick.el.querySelector('.vb-fmt');
    if (old) old.remove();
    if (!edit) return;
    var bar = document.createElement('div');
    bar.className = 'vb-fmt';
    bar.setAttribute('role', 'toolbar');
    bar.setAttribute('aria-label', 'Formato del texto');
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
      if (edit.btn) {
        if (edit.looks.length > 1) {
          button({ 'data-menu': 'look', 'class': 'vb-wide', 'aria-haspopup': 'true' },
            '<span></span>' + icon('chev', 14), 'Estilo del botón');
          rule();
        }
      } else if (edit.rich && !(edit.layer && edit.layer.kind === 'button')) {
        button({ 'data-menu': 'style', 'class': 'vb-wide', 'aria-haspopup': 'true' },
          '<span></span>' + icon('chev', 14), 'Estilo');
        rule();
      }
      // The size of the letter, in pixels: written, or by its steps
      // (owner, 2026-12-10: «no me sale algo tan simple como el tamaño de
      // la letra»). It is the whole text's, as the rest of the toolbar.
      var sizes = document.createElement('span');
      sizes.className = 'vb-size';
      sizes.setAttribute('role', 'group');
      sizes.setAttribute('aria-label', 'Tamaño de letra');
      bar.appendChild(sizes);
      button({ 'data-size': '-1' }, '−', 'Letra más chica', sizes);
      var number = document.createElement('input');
      number.type = 'text';
      number.className = 'vb-num';
      number.maxLength = 3;
      number.setAttribute('inputmode', 'numeric');
      number.setAttribute('aria-label', 'Tamaño de letra');
      number.title = 'Tamaño de letra';
      number.addEventListener('focus', function () { number.select(); });
      number.addEventListener('input', function () {
        var v = parseInt(number.value, 10);
        if (v >= SIZE_MIN && v <= (edit.layer ? 600 : SIZE_MAX)) setSize(v);
      });
      number.addEventListener('blur', showFormatting);
      sizes.appendChild(number);
      button({ 'data-size': '1' }, '+', 'Letra más grande', sizes);
      rule();
      if (edit.btn) {
        button({ 'data-ask': 'link', 'class': 'vb-wide vb-goes' }, icon('link') + '<span></span>', 'Destino');
        rule();
        button({ 'data-menu': 'color', 'class': 'vb-wide', 'aria-haspopup': 'true' },
          '<span class="vb-dot"></span>' + icon('chev', 14), 'Color de la letra');
        button({ 'data-menu': 'ground', 'class': 'vb-wide', 'aria-haspopup': 'true' },
          'Fondo<span class="vb-dot vb-ground"></span>' + icon('chev', 14), 'Color del botón');
        rule();
      } else {
      button({ 'data-fmt': 'bold', 'class': 'vb-b' }, 'B', 'Negrita (' + MOD + 'B)');
      if (edit.layer ? edit.layer.kind === 'text' : edit.slants !== false)
      button({ 'data-fmt': 'italic', 'class': 'vb-i' }, 'I', 'Cursiva (' + MOD + 'I)');
      button({ 'data-fmt': 'underline', 'class': 'vb-u' }, 'U', 'Subrayado (' + MOD + 'U)');
      rule();
      if (edit.rich) {
        // (What the header and the footer say already goes where it goes.)
        if (!edit.layer && !ofSite(pick.target)) button({ 'data-menu': 'link' }, icon('link'), 'Enlace');
        button({ 'data-menu': 'color', 'class': 'vb-wide', 'aria-haspopup': 'true' },
          '<span class="vb-dot"></span>' + icon('chev', 14), edit.layer && edit.layer.kind === 'button' ? 'Color de la letra' : 'Color');
        if (edit.layer && edit.layer.kind === 'button') {
          button({ 'data-menu': 'ground', 'class': 'vb-wide', 'aria-haspopup': 'true' },
            'Fondo<span class="vb-dot vb-ground"></span>' + icon('chev', 14), 'Color del botón');
        }
        rule();
        if (edit.layer ? edit.layer.kind === 'text' : edit.aligns !== false) {
          button({ 'data-menu': 'align', 'class': 'vb-wide', 'aria-haspopup': 'true' },
            '<span></span>' + icon('chev', 14), 'Alineación');
          rule();
        }
      }
      }
    }
    // A photo of a slide, and a shape: what each one is.
    var kind = edit.layer && edit.layer.kind;
    if (kind === 'image') {
      if (can('looks')) button({ 'data-lay': 'photo', 'class': 'vb-wide' }, icon('photo') + 'Reemplazar', 'Reemplazar la foto');
      button({ 'data-fit': '' , 'class': 'vb-wide' }, '<span></span>', 'Recortada a su recuadro o entera');
      rule();
    } else if (kind === 'shape') {
      button({ 'data-menu': 'fill', 'class': 'vb-wide', 'aria-haspopup': 'true' },
        '<span class="vb-dot"></span>' + icon('chev', 14), 'Color');
      rule();
    }
    if (kind === 'image' || (kind === 'shape' && edit.host.style.borderRadius !== '50%') || (kind === 'button' && edit.full)) {
      var round = document.createElement('span');
      round.className = 'vb-size vb-round';
      round.setAttribute('role', 'group');
      round.setAttribute('aria-label', 'Esquinas');
      bar.appendChild(round);
      button({ 'data-round': '-1' }, '−', 'Esquinas más rectas', round);
      var corner = document.createElement('b');
      corner.title = 'Esquinas';
      corner.innerHTML = '<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" ' +
        'stroke-width="2.5" stroke-linecap="round" aria-hidden="true"><path d="M5 20v-7a8 8 0 0 1 8-8h7"/></svg><span></span>';
      round.appendChild(corner);
      button({ 'data-round': '1' }, '+', 'Esquinas más redondas', round);
      rule();
    }
    if (edit.layer) {
      button({ 'data-lay': 'duplicate' }, '<svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true"><path d="' + ICONS.duplicate + '"/></svg>',
        'Duplicar (' + MOD + 'D)');
      button({ 'data-lay': 'remove' }, '<svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true"><path d="' + ICONS.remove + '"/></svg>',
        'Eliminar (Supr)');
      rule();
    }
    // A finger has no Escape and its keyboard covers the page: «Listo» and
    // ✕ stay in sight at the end, also where the rest scrolls. With a mouse
    // a click anywhere else is done, as in any editor (owner, 2026-12-10,
    // on «Listo»: «¿es broma ese botón?»).
    if (TOUCH) {
      var ends = document.createElement('span');
      ends.className = 'vb-ends';
      bar.appendChild(ends);
      button({ 'data-end': 'keep', 'class': 'vb-done' }, 'Listo', 'Listo', ends);
      button({ 'data-end': 'drop' }, icon('close', 16), 'Cancelar', ends);
    }
    if (bar.lastChild && bar.lastChild.nodeName === 'I') bar.lastChild.remove();
    pick.el.appendChild(bar);
    showFormatting();
  }
  function showFormatting() {
    var bar = pick.el.querySelector('.vb-fmt');
    if (!bar || !edit) return;
    if (edit.layer) {
      var v = edit.layer.values, round = bar.querySelector('.vb-round b span'), fit = bar.querySelector('[data-fit]');
      if (round) round.textContent = String(Math.round(roundOf(edit.layer)));
      if (fit) fit.firstChild.textContent = v.fit === 'contain' ? 'Entera' : 'Recortada';
      if (edit.layer.kind === 'shape') bar.querySelector('.vb-dot').style.background = getComputedStyle(edit.host).backgroundColor;
    }
    if (!edit.full) return;
    var f = fmtNow();
    var at = function (selector) { return bar.querySelector(selector); };
    ['bold', 'italic', 'underline'].forEach(function (key) {
      var b = at('[data-fmt="' + key + '"]');
      var on = key === 'bold' && !edit.layer && can('letters') ? boldNow() : f[key] === true;
      if (b) b.setAttribute('aria-pressed', on ? 'true' : 'false');
    });
    var number = at('.vb-num');
    if (number && document.activeElement !== number) number.value = String(sizeNow());
    if (edit.btn) {
      if (at('[data-menu="look"] span')) at('[data-menu="look"] span').textContent = LOOKS[f.variant] || 'Estilo';
      at('.vb-goes span').textContent = edit.destination || 'Sin destino';
      at('.vb-dot').style.background = getComputedStyle(edit.host).color;
      var fills = at('[data-menu="ground"]');
      fills.style.display = filled() ? '' : 'none';
      fills.querySelector('.vb-dot').style.background = getComputedStyle(edit.host).backgroundColor;
      return;
    }
    if (!edit.rich) return;
    var style = vbFmt.styles[f.textStyle] ? f.textStyle : '', look = getComputedStyle(edit.el);
    if (at('[data-menu="style"] span')) at('[data-menu="style"] span').textContent = style ? STYLE_NAMES[style] : 'Estilo';
    at('.vb-dot').style.background = look.color;
    if (at('.vb-ground')) at('.vb-ground').style.background = getComputedStyle(edit.host || edit.el).backgroundColor;
    var link = at('[data-menu="link"]');
    if (link) {
      link.setAttribute('aria-pressed', f.linkUrl ? 'true' : 'false');
      link.title = f.linkUrl ? 'Enlace: ' + f.linkUrl : 'Enlace';
    }
    var align = look.textAlign;
    var shown = align === 'center' ? 'center' : align === 'right' || align === 'end' ? 'right'
      : align === 'justify' ? 'justify' : 'start';
    if (at('[data-menu="align"] span')) at('[data-menu="align"] span').innerHTML = icon(shown);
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
      if (edit && edit.typing) edit.el.focus();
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
      menu.innerHTML = (edit.layer ? '' : item({ 'data-set': 'textStyle', 'data-value': '' }, '<span>Del bloque</span>', !now)) +
        Object.keys(STYLE_NAMES).map(function (k) {
          var s = vbFmt.styles[k];
          var look = 'font-family:var(' + (s.head ? '--head' : '--body') + ');font-weight:' + s.w +
            ';font-size:' + { title1: 26, title2: 22, title3: 18, eyebrow: 12, body: 16, note: 14 }[k] + 'px' +
            (s.up ? ';text-transform:uppercase' : '') + (s.ls ? ';letter-spacing:' + s.ls + 'em' : '');
          var size = parseFloat(root.getPropertyValue(s.v)) || '';
          return item({ 'data-set': 'textStyle', 'data-value': k },
            '<span style="' + look + ';line-height:1">' + STYLE_NAMES[k] + '</span><small>' + size + '</small>', now === k);
        }).join('');
    } else if (name === 'look') {
      menu.innerHTML = edit.looks.map(function (k) {
        return item({ 'data-set': 'variant', 'data-value': k }, '<span>' + LOOKS[k] + '</span>', f.variant === k);
      }).join('');
    } else if (name === 'color' || name === 'ground' || name === 'fill') {
      // The theme's colors, the others of this slide (a layer's), and any
      // other, written. A layer and a button keep the color itself.
      var ground = name !== 'color', key = name === 'color' ? 'hex' : name, held = !!(edit.layer || edit.btn);
      var role = vbFmt.roles[f.colorRole] ? f.colorRole : '';
      var seen = hexOf(ground ? getComputedStyle(edit.host || edit.el).backgroundColor : getComputedStyle(edit.el).color) || '';
      menu.classList.add('vb-colors');
      var html = edit.layer ? '' : edit.btn
        ? item({ 'data-set': key, 'data-value': '' }, '<span>Del diseño</span>', !(ground ? f.ground : f.ink))
        : item({ 'data-set': 'colorRole', 'data-value': '' }, '<span>Del bloque</span>', !role && !f.textColor);
      html += '<div class="vb-swatches">' + Object.keys(COLOR_NAMES).map(function (k) {
        var hex = held ? hexOf(vbFmt.roles[k]) : '';
        return item(held ? { 'data-set': key, 'data-value': hex || '', 'aria-label': COLOR_NAMES[k] }
          : { 'data-set': 'colorRole', 'data-value': k, 'aria-label': COLOR_NAMES[k] },
          '<span style="background:' + vbFmt.roles[k] + '"></span>' + COLOR_NAMES[k], held ? hex === seen : role === k);
      }).join('');
      if (edit.layer) {
        html += slideColors().map(function (hex) {
          return item({ 'data-set': key, 'data-value': hex, 'aria-label': hex },
            '<span style="background:' + hex + '"></span>', hex === seen);
        }).join('');
      }
      html += '</div>' + (can('colors') || held ? '<div class="vb-hexrow"><i style="background:' + seen + '"></i>' +
        '<input class="vb-input vb-hex" maxlength="7" spellcheck="false" aria-label="Otro color" data-key="' + key + '" value="' + seen + '"></div>'
        : '<p>Otro color: en el panel</p>');
      menu.innerHTML = html;
      var hexField = menu.querySelector('.vb-hex');
      if (hexField) {
        hexField.addEventListener('focus', function () { hexField.select(); });
        hexField.addEventListener('input', function () {
          var hex = '#' + hexField.value.replace(/[^0-9a-f]/gi, '').toUpperCase();
          if (hex.length !== 7) return;
          hexField.previousSibling.style.background = hex;
          if (key === 'fill') setOfLayer({ fillColor: hex });
          else if (ground) setFormat({ ground: hex });
          else setHex(hex);
        });
      }
    } else if (name === 'align') {
      // A layer's words are always at one side, never as its block's.
      var align = f.textAlign === 'end' ? 'right' : f.textAlign || (edit.layer ? 'left' : '');
      menu.innerHTML = ALIGN.filter(function (a) {
        return edit.layer ? a[0] && a[0] !== 'justify' : a[0] !== 'left' || can('letters');
      }).map(function (a) {
        return item({ 'data-set': 'textAlign', 'data-value': a[0] }, '<span class="vb-row">' +
          (a[2] ? icon(a[2]) : '<svg width="18" height="18" aria-hidden="true"></svg>') + a[1] + '</span>', align === a[0]);
      }).join('');
    } else if (name === 'link') {
      var named = edit.link && edit.link.name && edit.link.href === f.linkUrl ? edit.link.name : f.linkUrl;
      menu.innerHTML = '<p class="vb-cur" title="' + escaped(f.linkUrl) + '">' + escaped(named) + '</p>' +
        '<button type="button" data-ask="link">Cambiar enlace</button>' +
        '<button type="button" data-set="linkUrl" data-value="">Quitar enlace</button>';
    }
    anchor.setAttribute('aria-expanded', 'true');
    menu.setAttribute('data-for', name);
    pick.el.appendChild(menu);
    placeMenu();
    var first = menu.querySelector('[aria-checked="true"]') || menu.querySelector('button');
    if (first && edit.typing) first.focus();
  }
  // The colors of the slide the layer is of, the ones most used first.
  function slideColors() {
    var set = edit.host && edit.host.closest('.cnv-set'), count = {};
    if (!set) return [];
    [].forEach.call(set.querySelectorAll('[data-layer]'), function (x) {
      var words = x.classList.contains('cl-text') ? x.firstElementChild : x.classList.contains('cl-btn') ? x : null;
      var st = getComputedStyle(words || x);
      [words ? st.color : null, x.classList.contains('cl-text') ? null : st.backgroundColor].forEach(function (c) {
        if (!c || /rgba\([^)]*,\s*0\)|transparent/.test(c)) return;
        var hex = hexOf(c);
        if (hex) count[hex] = (count[hex] || 0) + 1;
      });
    });
    var theme = Object.keys(COLOR_NAMES).map(function (k) { return hexOf(vbFmt.roles[k]); });
    return Object.keys(count).filter(function (h) { return theme.indexOf(h) < 0; })
      .sort(function (a, b) { return count[b] - count[a]; }).slice(0, 5);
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
    else if (key === 'hex' && edit && edit.btn) setFormat({ ink: value || null });
    else if (key === 'hex') setHex(value);
    else if (key === 'ground') setFormat({ ground: value || null });
    else if (key === 'fill') setOfLayer({ fillColor: value });
    else if (key === 'variant') setFormat({ variant: value });
    if (edit && edit.typing) edit.el.focus();
  }
  // The link's destination is chosen in the editor's own picker (its pages,
  // categories, products, an address): the text keeps being written
  // meanwhile (`vbDraftEdit … 'link'`, answered by `vbDraftLinked`).
  function askLink() {
    if (!edit || !edit.on) return;
    closeMenus();
    edit.asking = true;
    if (edit.btn) { buttonSay(edit, 'pick', { href: fmtNow().href || '' }); return; }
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
    if (edit.typing) edit.el.focus();
  };
  // A text pressed is picked: its frame with its handles and its toolbar,
  // as a layer of a slide; pressed again ([type]: pressed twice) it is
  // written. Picked, it holds nothing of the editor: what its toolbar
  // changes is written as it changes (`vbDraftEdit … 'look'`, 'set'). An
  // editor from before gets it written at once, as it knows.
  function begin(el, type) {
    heat(null);
    written = null;
    edit = {
      el: el, id: pick.target.getAttribute('data-block-id'),
      field: el.getAttribute('data-edit-text'), html: el.innerHTML, style: el.getAttribute('style'), on: false,
      light: can('layers') && !type, changes: {},
      token: Date.now().toString(36) + '.' + (++editSeq)
    };
    editMessage(edit, edit.light ? 'look' : 'begin');
  }
  // The picked text written: its caret, where it was pressed again.
  function startTyping() {
    var e = edit;
    if (!e || !e.on || e.typing || e.asked) return;
    keepNow();
    if (e.layer) {
      if (!e.words) return;
      sendLayer();
      layerSetMessage(e, 'begin');
      typeNow();
      return;
    }
    // The editor lends it to be written, and answers with its words.
    e.asked = true;
    e.light = false;
    e.token = Date.now().toString(36) + '.' + (++editSeq);
    if (e.btn) buttonSay(e, 'begin'); else editMessage(e, 'begin');
  }
  window.vbDraftEditing = function (raw, field, token, formatting, path, linkName) {
    if (!edit || edit.layer || token !== edit.token || (edit.on && !edit.asked && !edit.looking)) return;
    if (raw === null || raw === undefined || field !== edit.field) {
      if (edit.on) closeWords();
      edit = null;
      soon();
      return;
    }
    var el = edit.el, first = !edit.on;
    edit.on = true;
    edit.looking = false;
    edit.raw = raw;
    edit.fmt = formatting || null;
    edit.link = formatting && typeof formatting.linkUrl === 'string' && typeof linkName === 'string'
      ? { href: formatting.linkUrl, name: linkName } : null;
    edit.preset = parsed(el.getAttribute('data-vb-fmt'));
    // The toolbar formats only what the server draws the formatting of.
    edit.full = !!(edit.fmt && edit.preset);
    edit.rich = edit.full && can('styles');
    // Words in the middle of a line have no box; the Text block's is its
    // own «Ancho máximo».
    edit.box = edit.full && can('box') && !el.hasAttribute('data-vb-width') && getComputedStyle(el).display !== 'inline';
    // Nothing is offered that would not be seen to change.
    if (first && edit.full) {
      var room = roomOf(el, edit.preset, fmtNow());
      edit.aligns = room.align;
      edit.slants = room.slant;
      edit.roomy = room.box;
    }
    if (edit.roomy === false) edit.box = false;
    if (edit.redress && edit.full) { edit.redress = false; edit.changes = {}; dress(); }
    if (first) {
      pick.el.classList.add('vb-chose');
      drawFormatting();
      drawPath(pathFor(el, path));
    } else {
      showFormatting();
    }
    if (!edit.light) typeNow();
    else if (edit.wants) startTyping();
    refresh();
  };
  function typeNow() {
    var el = edit.el;
    edit.asked = false;
    edit.typing = true;
    if (edit.layer) {
      edit.top = el.offsetTop / (edit.host.offsetWidth / (unitsOf(edit.host).w || 1));
      edit.whole = edit.layer.kind === 'text' && !turnOf(edit.host) && widthOfWords(el) <= edit.host.offsetWidth + 1;
    }
    edit.html = el.innerHTML;
    edit.style = el.getAttribute('style');
    pick.el.classList.add('vb-chose', 'vb-writing');
    if (edit.layer) {
      layerPick.el.classList.add('vb-typing');
      el.style.whiteSpace = 'pre-wrap';
      if (edit.upper) el.style.textTransform = 'uppercase';
    }
    el.classList.add('vb-editing');
    el.textContent = edit.raw;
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
    document.documentElement.style.scrollPaddingTop = (cover() + 12) + 'px';
    refresh();
    keepWriting();
  }
  // Whether [node] is of the words picked: a slide's layer is its box too.
  function onWords(node) {
    return !!edit && (edit.el.contains(node) || (edit.host ? edit.host.contains(node) : false) ||
      (node.tagName === 'SUMMARY' && node.contains(edit.el)));
  }
  // Its toolbar, its frame and its place over the block go with it.
  function closeWords() {
    closeMenus();
    pick.el.classList.remove('vb-writing', 'vb-chose');
    layerPick.el.classList.remove('vb-typing');
    // The toolbar goes with its text: a button written next has its own
    // card, and the toolbar left behind showed over it (2026-12-10).
    var tools = pick.el.querySelector('.vb-fmt:not(.vb-pbar)');
    if (tools) tools.remove();
    drawPath(null);
  }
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
    if (e.on && !e.typing) keepNow();
    // First: leaving the element (below) takes its focus, and the focusout
    // that follows must not end the edit a second time.
    edit = null;
    wording = null;
    if (!e.on) { if (e.btn) buttonSay(e, 'cancel'); else if (!e.light) editMessage(e, 'cancel'); return; }
    if (!e.typing) {
      if (e.btn) buttonSay(e, 'cancel'); else if (!e.layer) editMessage(e, 'cancel');
      closeWords();
      soon();
      return;
    }
    var text = wordsOf(e.el);
    if (text.slice(-1) === '\n' && e.raw.slice(-1) !== '\n') text = text.slice(0, -1);
    document.documentElement.style.scrollPaddingTop = '';
    e.el.removeAttribute('contenteditable');
    e.el.removeAttribute('spellcheck');
    e.el.classList.remove('vb-editing');
    closeWords();
    if (e.layer) { writeLayer(e, keep, text); soon(); return; }
    if (e.btn) { writeButton(e, keep, text); soon(); return; }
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
    var el = edit && edit.typing ? edit.el : btn && btn.on ? btn.label : null;
    if (!el) return;
    var r = el.getBoundingClientRect(), top = cover() + 12;
    var room = pick.el.querySelector('.vb-fmt.vb-docked') ? 60 : 0;
    if (r.top < top || r.top > innerHeight - room - 48) window.scrollBy(0, r.top - top);
  }
  var settling = null;
  addEventListener('resize', function () {
    if (!(edit && edit.typing) && !(btn && btn.on)) return;
    clearTimeout(settling);
    settling = setTimeout(keepWriting, 250);
  });
  window.vbDraftEdited = function (ok, token) {
    // Refused what the toolbar changed of a text picked: it is as the
    // editor has it.
    if (!ok && edit && edit.light && edit.on && edit.token === token) { look(true); return; }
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
  // A button pressed is picked as a text is, its words written when it is
  // pressed again: its frame with the same handles and a toolbar with its
  // look, its size, where it goes and its colors, each written as it
  // changes (`vbDraftButton … 'look'`, 'set'). An editor from before gets
  // its card.
  var BUTTON_MIN = 40, BUTTON_MAX = 1200, BUTTON_LEAST = 0.5, BUTTON_MOST = 3;
  function pickButton(el, type) {
    heat(null);
    written = null;
    var label = el.querySelector('[data-vb-label]') || el;
    edit = {
      btn: el.getAttribute('data-edit-button'), host: el, el: label, id: pick.target.getAttribute('data-block-id'),
      html: label.innerHTML, cls: el.getAttribute('class'), style: el.getAttribute('style'), changes: {},
      drawn: parsed(el.getAttribute('data-vb-look')) || {}, looks: [], on: false, light: !type,
      token: Date.now().toString(36) + '.' + (++editSeq)
    };
    buttonSay(edit, edit.light ? 'look' : 'begin');
  }
  function buttonSay(e, phase, value) {
    buttonMessage({ id: e.id, spec: e.btn, where: null, token: e.token }, phase, value);
  }
  // What the editor has of the button picked.
  function buttonShown(token, value) {
    var e = edit;
    if (token !== e.token || (e.on && !e.asked && !e.looking)) return;
    if (!value) {
      if (e.on) closeWords();
      edit = null;
      soon();
      return;
    }
    var first = !e.on, look = value.look || {};
    e.on = true;
    e.looking = false;
    e.raw = value.label;
    e.destination = value.destination || '';
    e.looks = (value.looks || []).filter(function (k) { return k in e.drawn; });
    e.fmt = { variant: value.variant, size: value.size || null, href: value.href || '', scale: look.scale || null,
      boxWidth: look.width || null, ground: look.fill || null, ink: look.ink || null };
    e.full = e.rich = e.box = true;
    if (e.redress) { e.redress = false; e.changes = {}; dressButton(); }
    if (first) {
      pick.el.classList.add('vb-chose');
      drawFormatting();
      drawPath(pathFor(e.host, value.path));
    } else {
      showFormatting();
    }
    if (!e.light) typeNow();
    else if (e.wants) startTyping();
    refresh();
  }
  // The look it is filled in, of the ones it is drawn apart.
  function filled() {
    var k = fmtNow().variant;
    return edit.looks.length ? k === 'filled' : !/rgba\([^)]*, ?0\)|transparent/.test(getComputedStyle(edit.host).backgroundColor);
  }
  // The button as the server will draw it (`WebsiteButtonLook.css`).
  function dressButton() {
    var e = edit, f = fmtNow(), st = e.host.style, scale = f.scale || 1;
    Object.keys(e.drawn).forEach(function (k) { classes(e.host, e.drawn[k], false); });
    classes(e.host, e.drawn[f.variant] || '', true);
    st.zoom = scale === 1 ? '' : String(scale);
    st.width = f.boxWidth ? Math.round(f.boxWidth / scale * 100) / 100 + 'px' : '';
    st.maxWidth = f.boxWidth ? '100%' : '';
    st.boxSizing = f.boxWidth ? 'border-box' : '';
    if (f.ground) st.setProperty('--bk', f.ground); else st.removeProperty('--bk');
    if (f.ink) st.setProperty('--bt', f.ink); else st.removeProperty('--bt');
  }
  // The button whole, for the editor to write.
  function buttonValue(e, label) {
    var was = edit;
    edit = e;
    var f = fmtNow();
    edit = was;
    return { label: label, href: f.href || '', variant: f.variant, size: f.size || null,
      look: { scale: f.scale || null, width: f.boxWidth || null, fill: f.ground || null, ink: f.ink || null } };
  }
  // Its words, written ([keep]) or left as they were. Empty ones leave the
  // ones it had: a button is taken away in its block.
  function writeButton(e, keep, text) {
    var label = text.replace(/\s*\n\s*/g, ' ').trim() || e.raw;
    e.el.innerHTML = e.html;
    if (keep && (label !== e.raw || Object.keys(e.changes).length)) {
      e.el.textContent = label;
      buttonSay(e, 'commit', buttonValue(e, label));
      written = e;
    } else {
      buttonSay(e, 'cancel');
      putBackButton(e);
    }
  }
  function putBackButton(e) {
    e.host.setAttribute('class', e.cls);
    if (e.style === null) e.host.removeAttribute('style'); else e.host.setAttribute('style', e.style);
    e.el.innerHTML = e.html;
  }
  function beginButton(el, type) {
    if (!can('buttons')) { askButton(el); return; }
    if (can('looks')) { pickButton(el, type); return; }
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
    if (edit && edit.btn) { buttonShown(token, value); return; }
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
    if (edit && edit.btn) {
      if (token !== edit.token || !edit.asking) return;
      edit.asking = false;
      if (typeof href === 'string') {
        edit.destination = destination || href;
        setFormat({ href: href });
      }
      if (edit.typing) edit.el.focus();
      return;
    }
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
    if (edit && edit.btn && edit.token === token) { if (!ok && edit.light && edit.on) look(true); return; }
    if (written && written.btn && written.token === token) {
      if (!ok) putBackButton(written);
      written = null;
      return;
    }
    if (!sent || sent.token !== token) return;
    if (!ok) restoreButton(sent);
    sent = null;
  };
  // Pasted words come in as words, never with what they were copied with:
  // a browser without `plaintext-only` gets them so, and a button's words
  // stay on one line.
  document.addEventListener('paste', function (event) {
    var into = btn && btn.on ? btn.label : edit && edit.typing ? edit.el : null;
    if (!into || !event.clipboardData || !into.contains(event.target)) return;
    var oneLine = !!(btn && btn.on) || !!(edit && (edit.btn || edit.layer && edit.layer.kind === 'button'));
    if (into.contentEditable === 'plaintext-only' && !oneLine) return;
    event.preventDefault();
    var text = event.clipboardData.getData('text/plain') || '';
    document.execCommand('insertText', false, oneLine ? text.replace(/\s*\n\s*/g, ' ') : text);
  }, true);
  // A press on the toolbar, its menus or the card keeps the words being
  // written in focus.
  document.addEventListener('mousedown', function (event) {
    if (event.target.closest && event.target.closest('.vb-fmt,.vb-card,.vb-menu,.vb-field') &&
        !event.target.closest('input,textarea')) event.preventDefault();
  }, true);
  // The words being written and their toolbar (or card) are one session:
  // focus moving between them keeps it; leaving both ends it (written),
  // unless the editor's picker is open for it.
  function inSession(node) {
    if (!node || !node.closest) return false;
    if (edit && edit.on) return (!!edit.typing && edit.el.contains(node)) || !!node.closest('.vb-fmt,.vb-menu');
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
    if (edit && edit.on) { if (edit.typing && !edit.asking) done(true); }
    else if (btn && btn.on && !btn.asking) finishButton(true);
  }, true);
  document.addEventListener('keydown', function (event) {
    if (!inSession(event.target)) return;
    event.stopPropagation();
    if (edit && event.target.classList.contains('vb-num') && event.key !== 'Tab' &&
        !((event.metaKey || event.ctrlKey) && event.key === 'Enter')) { sizeKey(event); return; }
    if (edit && event.target.classList.contains('vb-hex') && event.key === 'Enter') { event.preventDefault(); closeMenus(); return; }
    var menu = pick.el.querySelector('.vb-menu');
    if (event.key === 'Escape') {
      event.preventDefault();
      if (menu) {
        var opener = pick.el.querySelector('[data-menu][aria-expanded]');
        closeMenus();
        if (opener) opener.focus();
      } else if (edit) letWordsGo();
      else finishButton(false);
      return;
    }
    if (edit) {
      var shortcut = (event.metaKey || event.ctrlKey) &&
        { b: 'bold', i: 'italic', u: 'underline' }[event.key.toLowerCase()];
      if (shortcut) { event.preventDefault(); toggle(shortcut); return; }
    }
    var oneLine = btn ? event.target === btn.label
      : !!(edit && edit.typing && (edit.btn || edit.layer && edit.layer.kind === 'button') && event.target === edit.el);
    if (event.key === 'Enter' && (event.metaKey || event.ctrlKey || (oneLine && !event.shiftKey))) {
      event.preventDefault();
      if (edit) endWords(true); else finishButton(true);
      return;
    }
    // Tab goes from the words to their controls and around them, back to
    // the words.
    if (event.key === 'Tab') {
      var holder = pick.el.querySelector(edit ? '.vb-fmt' : '.vb-card');
      var buttons = holder ? [].slice.call(holder.querySelectorAll('button,input')) : [];
      var open = edit && pick.el.querySelector('.vb-menu');
      if (open) buttons = buttons.concat([].slice.call(open.querySelectorAll('button')));
      if (!buttons.length) return;
      var stops = (edit ? (edit.typing ? [edit.el] : []) : [btn.label]).concat(buttons);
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
  // the value the panel shows and the editor writes. Its slides' layers go
  // with it (`.cnv-set.fit`): shorter, the whole composition is smaller; it
  // stops at the height they are designed in (`--chx`), where a taller one
  // would only add an empty band.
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
      : s.kind === 'scale' ? [['⇧', 'sin imán'], ['Esc', 'como estaba'],
        ['Doble clic', meta.scale.only ? 'como en todos los tamaños' : 'tamaño original']]
      : s.kind === 'width' ? [['⇧', 'sin imanes'], ['Esc', 'como estaba'], ['Doble clic', widthBack()]]
      : s.kind === 'measure' ? [['⇧', 'de a 1'], ['Esc', 'como estaba'],
        ['Doble clic', s.m.info.only ? 'como en todos los tamaños' : 'el del diseño']]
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
      var words = phase === 'commit' && s.grown ? s.grown : null;
      send('vbDraftHeight', [s.id, phase, v, words],
        { type: 'vb-draft-height', id: s.id, phase: phase, value: v, words: words });
    } else if (s.kind === 'scale') {
      send('vbDraftScale', [s.id, phase, v], { type: 'vb-draft-scale', id: s.id, phase: phase, value: v });
    } else if (s.kind === 'padding') {
      send('vbDraftPadding', [s.id, phase, s.side, v],
        { type: 'vb-draft-padding', id: s.id, phase: phase, side: s.side, value: v });
    } else if (s.kind === 'width') {
      send('vbDraftWidth', [s.id, phase, v], { type: 'vb-draft-width', id: s.id, phase: phase, value: v });
    } else if (s.kind === 'measure') {
      send('vbDraftMeasure', [s.id, s.side, phase, v],
        { type: 'vb-draft-measure', id: s.id, field: s.side, phase: phase, value: v });
    } else {
      send('vbDraftGap', [s.id, phase, v], { type: 'vb-draft-gap', id: s.id, phase: phase, value: v });
    }
  }
  // What carries the number of a size that is not its block's is put back
  // as it was too.
  function carried(s) {
    if (s.m.carrier === s.el) return;
    s.carrier = s.m.carrier;
    s.carrierStyle = s.carrier.getAttribute('style');
  }
  function restoreSize(s) {
    if (!s) return;
    [[s.el, s.style], [s.child, s.childStyle], [s.srf, s.srfStyle], [s.txt, s.txtStyle], [s.carrier, s.carrierStyle]].forEach(function (pair) {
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
    // Measured at a height under any design's: past its slides' design
    // height the block grows no more (`--chx`).
    el.style.setProperty('--chh', '100');
    var k = el.getBoundingClientRect().height / 100;
    if (!(k > 0)) return;
    s.fit = true;
    s.scale = k;
    s.cap = fitCap(el);
    s.from = Math.round(s.from / k);
    if (s.cap) s.from = Math.min(s.from, s.cap);
    s.to = s.from;
    el.style.setProperty('--chh', String(s.from));
    s.magnets = heightMagnets(s);
  }
  // The height the slides of a carousel that goes with its composition are
  // designed in, where they say it (`--chx`): the tallest it is drawn, since
  // its layers could not fill a taller one. `null` without one.
  function fitCap(el) {
    var cap = parseFloat(getComputedStyle(el).getPropertyValue('--chx'));
    return cap > 0 && cap < 99999 ? Math.round(cap) : null;
  }
  // A block with a minimum height, as tall as its content: measured with
  // its minimum taken off for an instant.
  function naturalHeight(el) {
    return still(function () {
      var was = el.style.minHeight;
      el.style.minHeight = '0px';
      var h = el.getBoundingClientRect().height;
      el.style.minHeight = was;
      return h;
    });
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
    if (s.cap) list.push({ label: 'Diseño', at: s.cap });
    else if (meta.height.design && s.was) list.push({ label: 'Diseño', at: Math.round(s.was) });
    return list;
  }
  function startDrag(event, kind, side) {
    if (edit && !edit.typing) done(true);
    if (event.button !== 0 || !event.isPrimary || !pick.target || !meta || edit || sizing || moving) return;
    if (!meta[kind]) return;
    var txt = kind === 'width' ? widthOf(pick.target) : null;
    if (kind === 'width' && !txt) return;
    var seam = kind === 'measure' ? seamOf(side) : null;
    if (kind === 'measure' && !seam) return;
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
      x: event.clientX, y: event.clientY, begun: false, auto: false, hit: null, scale: 1, fit: false,
      at: event, run: 0, grip: event.currentTarget
    };
    if (kind === 'height') {
      s.from = Math.round(el.getBoundingClientRect().height);
      s.exact = !!meta.height.exact;
      // The words on it grow with it (`data-vb-grows`).
      if (meta.scale && el.hasAttribute('data-vb-grows')) s.words = meta.scale.value || 1;
      s.was = meta.height.value;
      if (s.exact && el.classList.contains('car-fit')) {
        // Drawn at a share of its design height under its design width.
        var design = parseFloat(getComputedStyle(el).getPropertyValue('--chh'));
        var shown = el.getBoundingClientRect().height;
        s.cap = fitCap(el);
        // A saved height over its design's is drawn at the design's.
        if (s.cap && design > s.cap) design = s.cap;
        if (design > 0 && shown > 0) {
          s.fit = true;
          s.scale = shown / design;
          s.from = Math.round(design);
        }
      }
      s.natural = s.exact ? null : naturalHeight(el);
      s.magnets = heightMagnets(s);
    } else if (kind === 'scale') {
      // The content's size, times its design's (`--cs`, which the block's
      // stylesheet multiplies its sizes by). How much taller the block gets
      // per unit is measured on the block itself, so the edge follows the
      // pointer: its content at a larger size for an instant.
      s.from = meta.scale.value || 1;
      s.h0 = el.getBoundingClientRect().height;
      el.style.setProperty('--cs', String(s.from + 0.25));
      s.slope = (el.getBoundingClientRect().height - s.h0) / 0.25;
      if (s.style === null) el.removeAttribute('style'); else el.setAttribute('style', s.style);
      // A content that does not grow (nothing to enlarge at this width)
      // has no drag.
      if (!(s.slope > 4)) return;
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
    } else if (kind === 'measure') {
      if (!tuneSeam(seam)) return;
      s.m = seam;
      carried(s);
      s.from = Math.round(seamValue(seam));
    } else {
      s.from = Math.round(meta.gap.value);
    }
    s.to = s.from;
    sizing = s;
    sized = null;
    document.documentElement.classList.add('vb-sizing');
    if (kind === 'width' || (seam && seam.dir === 'x')) document.documentElement.classList.add('vb-sizing-x');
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
        if (s.words) {
          s.grown = Math.round(Math.max(meta.scale.min || 0.5, Math.min(meta.scale.max || 2, s.words * s.to / s.from)) * 100) / 100;
          s.el.style.setProperty('--cs', String(s.grown));
        }
      } else {
        s.el.style.minHeight = s.auto ? '0px' : s.to + 'px';
        // As the server draws a minimum (`minh`): its content laid out in
        // it, not left at its top.
        if (s.auto) s.el.setAttribute('class', s.cls); else s.el.classList.add('minh');
      }
    } else if (s.kind === 'scale') {
      s.el.style.setProperty('--cs', String(s.to));
    } else if (s.kind === 'padding') {
      (s.side === 'both' ? ['top', 'bottom'] : [s.side]).forEach(function (side) { padded(s.el, side, s.to); });
    } else if (s.kind === 'width') {
      s.txt.style.width = 'min(calc(' + s.to + 'px / var(--cz,1)),100%)';
    } else if (s.kind === 'measure') {
      s.m.carrier.style.setProperty(s.m.info['var'], s.to + (s.m.info.unit || ''));
    } else {
      s.el.style.setProperty('--gap', s.to + 'px');
    }
  }
  // The numbers of the picked block that the panel changes show at once,
  // as a drag of their handles does, without waiting for the server to draw
  // the page with them: what was told of them last stands over a drawing
  // that was already on its way with one from before.
  var live = {}, liveFor = null;
  function showNumbers(was, now) {
    if (!was || !now || !pick.target) return;
    if (liveFor !== pickedId) { live = {}; liveFor = pickedId; }
    var el = pick.target;
    Object.keys(now.measure || {}).forEach(function (k) {
      var a = (was.measure || {})[k], b = now.measure[k];
      if (a && a.value !== b.value) live['measure ' + k] = { size: k, name: b['var'], to: b.value == null ? null : b.value + (b.unit || '') };
    });
    if (was.padding && now.padding) {
      ['top', 'right', 'bottom', 'left'].forEach(function (side) {
        var v = now.padding[side];
        if (v != null && v !== was.padding[side]) {
          live['padding ' + side] = { pad: side, to: v === now.padding[side + 'Default'] ? null : v };
        }
      });
    }
    if (was.gap && now.gap && was.gap.value !== now.gap.value) live.gap = { name: '--gap', to: now.gap.value + 'px' };
    if (was.scale && now.scale && was.scale.value !== now.scale.value) live.scale = { name: '--cs', to: String(now.scale.value) };
    if (was.width && now.width && was.width.value !== now.width.value && now.width.value != null) live.width = { width: now.width.value };
    // The letters of its texts, as «Letra» of the panel changes them.
    var had = was.letters || {}, has = now.letters || {};
    Object.keys(had).concat(Object.keys(has)).forEach(function (name) {
      if (JSON.stringify(had[name]) !== JSON.stringify(has[name])) live['letters ' + name] = { letters: name, as: has[name] || {} };
    });
    var h = now.height;
    // (A carousel's first height is the server's to draw.)
    if (was.height && h && was.height.value !== h.value && h.value != null &&
        !(el.hasAttribute('data-vb-fit') && !el.classList.contains('car-fit'))) {
      live.height = { height: h.value, exact: !!h.exact };
    }
    applyLive();
  }
  function applyLive() {
    var el = pick.target;
    if (!el || sizing || sized || liveFor !== pickedId) return;
    Object.keys(live).forEach(function (k) {
      var n = live[k];
      if (n.name) {
        var st = (n.size ? carrierOf(n.size) : el).style;
        if (n.to == null) st.removeProperty(n.name); else st.setProperty(n.name, n.to);
      } else if (n.pad) {
        padded(el, n.pad, n.to);
      } else if (n.width) {
        var txt = widthOf(el);
        if (txt) applySize({ kind: 'width', txt: txt, to: n.width });
      } else if (n.letters) {
        lettered(el, n.letters, n.as);
      } else {
        var child = el.firstElementChild;
        applySize({ kind: 'height', el: el, to: n.height, exact: n.exact, auto: false, hinted: hintsOf(el),
          fit: n.exact && el.classList.contains('car-fit'), child: child && child.style.height ? child : null });
      }
    });
  }
  // The texts of a block the editor names [name]: `title`, or
  // `title@slides#0` for an item's; of the header and the footer, all those
  // of that name.
  function textsOf(block, name) {
    var field = name.split('@')[0], at = (name.split('@')[1] || '').split('#'), all = ofSite(block);
    return [].filter.call(block.querySelectorAll('[data-edit-text][data-vb-fmt]'), function (el) {
      var raw = el.getAttribute('data-edit-text').split('@'), place = (raw[1] || '').split('#');
      return raw[0].split(',').indexOf(field) >= 0 &&
        (all || place[0].split(',').indexOf(at[0]) >= 0 && place[1] === at[1]);
    });
  }
  // A text drawn as the server will with the letters [as].
  function drawnAs(el, as, preset) {
    var css = vbFmt.style(as, preset);
    if (css) el.setAttribute('style', css); else el.removeAttribute('style');
  }
  // The letters of a text of a block. (The one picked on the page is its
  // own toolbar's.)
  function lettered(block, name, as) {
    textsOf(block, name).forEach(function (el) {
      if (!(edit && edit.on && edit.el === el)) drawnAs(el, as, parsed(el.getAttribute('data-vb-fmt')));
    });
  }
  // What can be changed of a text's letters that is seen on it: its side
  // and its box's width, where its place lets them move; the slant, where
  // the design has none of its own.
  function roomOf(el, preset, as) {
    var was = el.getAttribute('style'), words = document.createRange();
    words.selectNodeContents(el);
    function tried(change) {
      var f = {}, k;
      for (k in as) if (k !== 'boxWidth' && k !== 'textAlign' && k !== 'italic') f[k] = as[k];
      for (k in change) f[k] = change[k];
      drawnAs(el, f, preset);
    }
    function start() { var r = words.getClientRects()[0]; return r ? r.left : 0; }
    function wide() { return el.getBoundingClientRect().width; }
    tried({ textAlign: 'left' });
    var left = start(), slanted = getComputedStyle(el).fontStyle === 'italic';
    tried({ textAlign: 'right' });
    var right = start();
    tried({ boxWidth: 60 });
    var thin = wide();
    tried({ boxWidth: 2400 });
    var thick = wide();
    if (was === null) el.removeAttribute('style'); else el.setAttribute('style', was);
    return { align: Math.abs(left - right) > 1, box: Math.abs(thin - thick) > 4, slant: !slanted };
  }
  // A side of a block's padding, in its own style (`null`: its design's).
  function padded(el, side, to) {
    if (to != null) {
      hintsOf(el).forEach(function (h) {
        var cls = h.el.getAttribute('data-vb-padded');
        if (cls) cls.split(' ').forEach(function (c) { h.el.classList.add(c); });
      });
    }
    var value = to == null ? '' : to + 'px';
    if (el.getAttribute('data-pad') === 'wrap') {
      (el.querySelector(':scope>.srf') || el).style['padding' + side.charAt(0).toUpperCase() + side.slice(1)] = value;
    } else if (to == null) {
      el.style.removeProperty('--sp-' + side.charAt(0));
    } else {
      el.style.setProperty('--sp-' + side.charAt(0), value);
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
    label.textContent = s.hit.label + ' · ' + Math.round(s.hit.at);
  }
  document.addEventListener('pointermove', function (event) {
    if (!sizing || !event.isPrimary) return;
    event.preventDefault();
    sizing.at = event;
    resize(sizing);
  }, true);
  // A drag up or down held at the window's edge takes the page along, so a
  // block can be pulled past what is in sight (the last one of the page
  // ends where the window does). Its edge stays under the pointer; where
  // the value has no more to give, the page stays.
  function follow(s) {
    if (sizing !== s) return;
    requestAnimationFrame(function () { follow(s); });
    var y = s.at.clientY, grip = s.grip.getBoundingClientRect(), off = y - (grip.top + grip.height / 2);
    if (s.hold == null) s.hold = off;
    var down = y - Math.max(innerHeight - 24, s.y + 4), up = Math.min(cover() + 24, s.y - 4) - y;
    var by = down > 0 ? Math.min(6, down / 4) : up > 0 ? -Math.min(6, up / 4) : 0;
    if (!by || Math.abs(off - s.hold) > 48) return;
    s.run += by;
    resize(s);
    window.scrollBy(0, by);
  }
  // The block at the size the pointer says.
  function resize(s) {
    var event = s.at;
    // A side of a Text moves out to the right on the right, to the left on
    // the left.
    var dy = s.kind === 'width'
      ? (event.clientX - s.x) * (s.side === 'left' ? -1 : 1)
      : s.kind === 'measure' && s.m.dir === 'x' ? event.clientX - s.x : event.clientY - s.y + s.run;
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
      if (s.kind !== 'width' && !(s.m && s.m.dir === 'x') && s.id !== 'header') follow(s);
    }
    // Both sides move: the width changes twice what one does.
    var v = s.kind === 'width' ? s.from + 2 * dy : s.from + dy / (s.scale || 1);
    if (s.kind === 'scale') {
      // The edge follows the pointer, by 1 %, pulled to the design's own
      // size within 3 % (Shift: no pull).
      var held = function (x) { return Math.max(meta.scale.min || 0.5, Math.min(meta.scale.max || 2.5, x)); };
      v = held(s.from + dy / s.slope);
      // What it is drawn with decides: its layout changes with its size, so
      // the pace it started at is put right on the block itself.
      s.el.style.setProperty('--cs', String(v));
      v = held(v + (s.h0 + dy - s.el.getBoundingClientRect().height) / s.slope);
      v = !event.shiftKey && Math.abs(v - 1) <= 0.03 ? 1 : v;
      v = Math.round(v * 100) / 100;
      s.hit = null;
    } else if (s.kind === 'height') {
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
        v = Math.max(low, Math.min(meta.height.max, s.cap || meta.height.max, v));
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
    } else if (s.kind === 'measure') {
      // By the field's step (Shift: by 1), inside its range.
      var by = event.shiftKey ? Math.min(1, s.m.info.step || 1) : s.m.info.step || 1;
      v = Math.round((s.from + dy / s.m.slope) / by) * by;
      v = Math.max(s.m.info.min, Math.min(s.m.info.max, v));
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
  }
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
    if (edit && !edit.typing) done(true);
    if (!pick.target || !meta || !meta[kind] || edit || sizing) return;
    var el = pick.target, child = el.firstElementChild, srf = el.querySelector(':scope>.srf');
    var s = {
      kind: kind, side: side || null, id: el.getAttribute('data-block-id'), el: el, reset: true,
      child: kind === 'height' && child && child.style.height ? child : null, srf: srf,
      style: el.getAttribute('style'), childStyle: child ? child.getAttribute('style') : null,
      srfStyle: srf ? srf.getAttribute('style') : null, cls: el.getAttribute('class'), hinted: hintsOf(el)
    };
    var seam = kind === 'measure' ? seamOf(side) : null;
    if (kind === 'measure') {
      if (!seam) return;
      s.m = seam;
      carried(s);
      s.was = seam.info.value;
      if (!seam.info.only) {
        seam.carrier.style.removeProperty(seam.info['var']);
        seam.info.value = null;
      }
      sized = s;
      dragMessage(s, 'reset');
      soon();
      return;
    }
    if (kind === 'width') {
      // Every size's width where this size has its own (none: as wide as
      // its column), the width a new Text takes otherwise.
      s.txt = widthOf(el);
      s.txtStyle = s.txt ? s.txt.getAttribute('style') : null;
      var back = meta.width.only ? meta.width.base : meta.width['default'];
      if (s.txt && back == null) s.txt.style.removeProperty('width');
      else if (s.txt) s.txt.style.width = 'min(calc(' + Math.round(back) + 'px / var(--cz,1)),100%)';
    } else if (!meta[kind].only) {
      if (kind === 'scale') {
        el.style.removeProperty('--cs');
      } else if (kind === 'height') {
        el.style.removeProperty('height');
        el.style.removeProperty('min-height');
        if (s.child) s.child.style.removeProperty('height');
        el.classList.remove('minh');
        if (el.classList.contains('car-fit')) {
          el.classList.remove('car-fit');
          ['--chh', '--chm', '--cht', '--chd', '--cxm', '--cxt', '--cxd'].forEach(function (name) { el.style.removeProperty(name); });
        }
        sizeHinted(s, false, 0);
      } else if (kind === 'padding') {
        (s.side === 'both' ? ['top', 'bottom'] : [s.side]).forEach(function (one) { padded(el, one, null); });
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
    if (s.reset && s.kind === 'measure') return;
    if (s.reset) {
      if (s.kind === 'height' && meta.height) meta.height.value = null;
      if (s.kind === 'scale' && meta.scale && !meta.scale.only) meta.scale.value = 1;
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
    if (s.kind === 'scale' && meta.scale) meta.scale.value = s.to;
    if (s.kind === 'padding' && meta.padding) {
      if (s.side !== 'bottom') meta.padding.top = s.to;
      if (s.side !== 'top') meta.padding.bottom = s.to;
    }
    if (s.kind === 'gap' && meta.gap) meta.gap.value = s.to;
    if (s.kind === 'width' && meta.width) meta.width.value = s.to;
    if (s.kind === 'measure') s.m.info.value = s.to;
  }
  window.vbDraftSized = function (ok) {
    if (ok) { keepSize(sized); sized = null; soon(); return; }
    // Refused at the start (the block cannot be changed now) or at the end.
    var s = sizing || sized;
    if (sizing) { sizing = null; unsize(); }
    sized = null;
    if (s && s.kind === 'measure') { if (s.reset) s.m.info.value = s.was; }
    else if (s && s.reset && s.was && meta) meta[s.kind] = s.was;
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
    // The edge is one handle, whichever it writes: a height or a size.
    if (s) pick.el.setAttribute('data-held', s.kind === 'scale' ? 'height' : s.kind);
    else pick.el.removeAttribute('data-held');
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
      chipText(band.firstChild, (side === 'top' ? 'Margen arriba ' : 'Margen abajo ') + v,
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
    if (edge && meta.scale && pick.target.getAttribute('data-vb-size') === 'scale') {
      // The content's size and how tall it leaves the block.
      var z = live('scale'), zv = z ? z.to : meta.scale.value || 1;
      chipText(edge.firstChild, 'Tamaño ' + Math.round(zv * 100) + ' %',
        Math.round(h) + ' px' + (meta.scale.only ? ' · ' + meta.scale.only : ''));
      edge.setAttribute('aria-valuenow', String(Math.round(zv * 100)));
    } else if (edge && meta.height) {
      var e = live('height'), only = meta.height.only;
      if (e && e.auto) {
        chipText(edge.firstChild, 'Auto · ' + Math.round(e.natural), 'contenido + relleno' + (only ? ' · ' + only : ''));
      } else if (e) {
        chipText(edge.firstChild, e.to + ' px', (e.exact
          ? (e.cap && e.to >= e.cap ? 'máximo del diseño' : e.cap ? Math.round(e.to * 100 / e.cap) + ' % del diseño'
            : e.was ? 'exacto · era ' + Math.round(e.was) : 'exacto')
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
    layoutSeams(r, sizing);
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
      // Past the column's edge, clear of its first letter.
      pill.style.left = (pill.getAttribute('data-side') === 'left' ? left - 6 : left + t.width + 6) + 'px';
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
    [[guides[0], lineX], [guides[1], lineY]].forEach(function (g, i) {
      var el = g[0], at = g[1];
      el.style.display = at == null ? 'none' : 'block';
      if (at == null) return;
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
    if (m.letters && m.letters.text) m.letters.node.setAttribute('style', m.letters.style);
    soon();
  }
  document.addEventListener('pointerdown', function (event) {
    if (event.button !== 0 || !event.isPrimary || inHand() || sizing || shifting || !layerPick.target || !layerSel) return;
    // A press on the picked block's own handles, bar or tools is theirs.
    if (event.target.closest && event.target.closest('.vb-edge,.vb-pad,.vb-gap,.vb-wid,.vb-seam,.vb-add,.vb-bar,.vb-menu,.vb-fmt,.vb-card')) return;
    var el = layerPick.target;
    var turn = !!(event.target.closest && event.target.closest('.vb-rot'));
    var side = !turn && !!(event.target.closest && event.target.closest('.vb-side'));
    var grip = side || (!turn && !!(event.target.closest && event.target.closest('.vb-grip')));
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
    var letters = grip ? lettersOf(el) : null;
    if (letters) {
      from.fontSize = letters.size;
      if (letters.gap) from.letterSpacing = letters.gap;
      // The words' own height; a box taller than them has them centered,
      // and from its first step it is theirs.
      letters.tall = letters.text ? letters.node.offsetHeight / z.s : from.h;
      letters.top = letters.text ? Math.max(0, (from.h - letters.tall) / 2) : 0;
    }
    // A turn goes around the layer's center, where its turned frame's is.
    var c = layerPick.el.getBoundingClientRect();
    var cx = c.left + c.width / 2, cy = c.top + c.height / 2;
    shifting = {
      id: pick.target.getAttribute('data-block-id'), slide: layerSel.slide, layer: layerSel.id,
      mode: turn ? 'rotate' : grip ? 'resize' : 'move', el: el, style: el.getAttribute('style'),
      from: from, to: null, sx: event.clientX, sy: event.clientY, z: z, lock: null, begun: false,
      letters: letters, side: side,
      cx: cx, cy: cy, a0: Math.atan2(event.clientY - cy, event.clientX - cx)
    };
  }, true);
  // Where the drag puts the layer: a place (Shift keeps it on one axis), a
  // size from the corner (Shift keeps its proportions; the canvas's
  // smallest frame, larger for a button) or a turn around its center
  // (Shift snaps to 15°), as the canvas does each.
  // A layer of words sized as editors do it (owner, 2026-12-10: «cuando uno
  // agranda o achica el recuadro… la letra se adapta al nuevo tamaño u
  // orden de su cuadro»): its corner sizes its letters and its box
  // together; its side changes its width, where a text's words fall into
  // place. A text's box is always as tall as its words.
  function wordsTo(m, dx, dy) {
    var z = m.z, f = m.from, g = m.letters, th = (f.rotation || 0) * Math.PI / 180, lineX = null;
    var ldx = dx * Math.cos(th) + dy * Math.sin(th), ldy = dy * Math.cos(th) - dx * Math.sin(th);
    var tall = g.tall, w = m.side ? f.w + ldx : f.w * (1 + (ldx * f.w + ldy * tall) / (f.w * f.w + tall * tall));
    if (!th) {
      var hit = pulled(f.x + w, 0, z.xs, z, [0]);
      if (hit) { w = hit.at - f.x; lineX = hit.line; }
      else if (m.side) w = gridded(f.x + w, z) - f.x;
    }
    w = Math.max(g.text ? 24 : 60, Math.min(w, z.bleed || th ? 20000 : Math.max(24, z.dw - f.x)));
    var k = m.side ? 1 : w / f.w, size = f.fontSize;
    if (!m.side) {
      size = Math.round(Math.max(6, Math.min(600, f.fontSize * k)) * 10) / 10;
      k = size / f.fontSize;
      w = f.w * k;
    }
    w = Math.round(w);
    if (lineX != null && Math.abs(f.x + w - lineX) > 1) lineX = null;
    // The letters, drawn as the server will.
    m.el.style.setProperty('--w', w);
    if (!m.side) {
      g.node.style.fontSize = g.scaled ? 'calc(' + size + ' * var(--s))' : size + 'px';
      if (g.line) g.node.style.lineHeight = String(g.line);
      if (g.gap) {
        var gap = Math.round(g.gap * k * 100) / 100;
        g.node.style.letterSpacing = g.gapScaled ? 'calc(' + gap + ' * var(--s))' : gap + 'px';
      }
    }
    var h = g.text ? Math.ceil(g.node.offsetHeight / z.s) : Math.round(f.h * k);
    var to = { x: f.x, y: f.y + g.top, w: w, h: h };
    if (th) {
      // Turned, the corner opposite the handle stays where it is.
      var hx = (w - f.w) / 2, hy = (h - f.h) / 2;
      var mx = f.x + f.w / 2 + hx * Math.cos(th) - hy * Math.sin(th);
      var my = f.y + f.h / 2 + hx * Math.sin(th) + hy * Math.cos(th);
      to.x = mx - w / 2;
      to.y = my - h / 2;
    }
    to.x = Math.round(z.bleed ? to.x : Math.max(0, to.x));
    to.y = Math.round(z.bleed ? to.y : Math.max(0, to.y));
    if (!m.side) {
      to.fontSize = size;
      if (g.gap) to.letterSpacing = Math.round(g.gap * k * 100) / 100;
      if (edit && edit.layer) { edit.fmt.fontSize = size; showFormatting(); }
    }
    showGuides(z, lineX, null);
    return to;
  }
  function shiftedTo(m, event) {
    var z = m.z, f = m.from, dx = (event.clientX - m.sx) / z.s, dy = (event.clientY - m.sy) / z.s;
    var lineX = null, lineY = null, to, hit;
    if (m.letters) return wordsTo(m, dx, dy);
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
      closeMenus();
      sendLayer();
      document.documentElement.classList.add('vb-moving');
      if (m.mode === 'rotate') layerPick.el.classList.add('vb-rotating');
      layerMessage(m, 'begin');
    }
    event.preventDefault();
    var to = shiftedTo(m, event);
    m.to = to;
    Object.keys(to).forEach(function (k) {
      if (k === 'rotation') m.el.style.setProperty('rotate', to[k] + 'deg');
      // A letter's size and spacing are drawn where its words are.
      else if (k !== 'fontSize' && k !== 'letterSpacing') m.el.style.setProperty('--' + k, to[k]);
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
    if (inHand() || shifting || shifted || !layerPick.target || !layerSel) return false;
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
  // Whether the operator has a text in hand: one of a block picked or
  // being written, a layer's being written. A layer's that is only picked
  // leaves the layer its handles and its keys.
  function inHand() { return !!edit && (!edit.layer || !!edit.typing); }
  // «Listo»: what was written stays, its layer still picked; a layer that
  // was only picked is let go.
  function endWords(keep) {
    var e = edit, typed = !!e && !!e.typing;
    done(keep);
    if (!e || !e.layer) return;
    if (typed) layerWords(); else leaveLayer();
  }
  // The words let go: what is being written as it was (a layer's stay
  // picked), a picked text let go, its layer too.
  function letWordsGo() {
    if (wording) { endWording(false); return; }
    var e = edit;
    if (!e) return;
    if (e.typing) { done(false); if (e.layer) layerWords(); return; }
    done(true);
    if (e.layer) leaveLayer();
  }
  // The words of the layer picked (a composed slide's, a canvas block's):
  // the toolbar every text has is over them as soon as it is picked, and
  // they are written where they are.
  function layerWords() {
    var l = layerSel, host = l ? shownLayer() : null;
    if (!host || !l.kind || !l.values) { if (edit && edit.layer) done(true); return; }
    var text = l.kind === 'text', words = l.words === true;
    var node = (text ? host.firstElementChild : l.kind === 'button' ? host.querySelector('span') : null) || host;
    var same = edit && edit.layer && edit.layer.id === l.id && edit.layer.slide === l.slide && edit.id === pickedId;
    if (same && edit.typing) return;
    if (edit && !same) done(true);
    var letters = (text || l.kind === 'button') && !!lettersOf(host);
    var fresh = !same;
    if (fresh) edit = { changes: {}, on: true };
    edit.layer = l;
    edit.host = host;
    edit.el = node;
    edit.id = pickedId;
    edit.words = words && (!text || node !== host);
    edit.full = letters;
    edit.rich = letters;
    edit.raw = String((text ? l.values.text : l.values.label) || '');
    edit.upper = l.values.uppercase === true;
    // What was just changed and is on its way is not undone meanwhile.
    if (fresh || !toSet && Date.now() - (edit.changedAt || 0) > 1500) edit.fmt = layerFormat(l);
    pick.el.classList.add('vb-chose');
    if (fresh) {
      drawFormatting();
      drawPath([pick.target.getAttribute('data-block-label') || 'Bloque', l.name || 'Capa']);
      if (typeLayer === l.id) { typeLayer = null; startTyping(); }
    } else {
      showFormatting();
    }
  }
  var WEIGHTS = { w400: 400, w500: 500, w600: 600, w700: 700 };
  // What a layer holds, in the toolbar's own terms.
  function layerFormat(l) {
    var v = l.values, text = l.kind === 'text', f = {};
    f.fontSize = typeof v.fontSize === 'number' ? v.fontSize : text ? 24 : 14;
    if ((WEIGHTS[v.fontWeight] || 600) >= 600) f.bold = true;
    if (v.fontStyle === 'italic') f.italic = true;
    if (text ? v.decoration === 'underline' : v.underline === true) f.underline = true;
    f.textAlign = text ? v.align || 'left' : 'center';
    return f;
  }
  // A change of the picked layer's words, drawn as the server will draw it
  // and waiting to be written ([toSet]).
  var toSet = null, setAway = null;
  function drawLayer(values) {
    var e = edit, l = e.layer, text = l.kind === 'text', st = e.el.style, host = e.host, g = lettersOf(host);
    if (!g) return;
    if (!toSet) toSet = { id: e.id, slide: l.slide, layer: l.id, values: {}, host: host, el: e.el,
      hostStyle: host.getAttribute('style'), elStyle: e.el.getAttribute('style') };
    var to = toSet.values, u = unitsOf(host), scale = host.offsetWidth / (u.w || 1), top = e.el.offsetTop / scale;
    // Words on the lines they were written in stay on them: the box goes
    // with them. Ones that fall into place in their box keep its width.
    var wide = text ? widthOfWords(e.el) : 0, whole = wide > 0 && wide <= host.offsetWidth + 1;
    var heading = text && l.values.fontRole !== 'body' && !l.values.fontFamily;
    Object.keys(values).forEach(function (k) {
      var v = values[k];
      if (k === 'fontSize' && typeof v !== 'number') v = text ? 24 : 14;
      if (k === 'fontSize') {
        var was = e.fmt.fontSize || g.size;
        to.fontSize = v;
        st.fontSize = g.scaled ? 'calc(' + v + ' * var(--s))' : v + 'px';
        if (g.line) st.lineHeight = String(g.line);
        if (g.gap) {
          e.gap = Math.round((e.gap || g.gap) * v / was * 100) / 100;
          to.letterSpacing = e.gap;
          st.letterSpacing = g.gapScaled ? 'calc(' + e.gap + ' * var(--s))' : e.gap + 'px';
        }
      } else if (k === 'bold') {
        to.fontWeight = v ? 'w700' : 'w400';
        if (heading) st.webkitTextStroke = v ? '.032em currentColor' : '0';
        else st.fontWeight = v ? '700' : '400';
      } else if (k === 'italic') {
        to.fontStyle = v ? 'italic' : 'normal';
        st.fontStyle = to.fontStyle;
      } else if (k === 'underline') {
        if (text) to.decoration = v ? 'underline' : 'none'; else to.underline = !!v;
        st.textDecoration = v ? 'underline' : 'none';
      } else if (k === 'textAlign') {
        to.align = v || 'left';
        ['left', 'center', 'right'].forEach(function (a) { host.classList.toggle('al-' + a, a === to.align); });
        st.textAlign = to.align;
      } else if (k === 'hex') {
        to[text ? 'color' : 'fgColor'] = v;
        st.color = v;
      } else if (k === 'ground') {
        to.bgColor = v;
        host.style.background = v;
      } else if (k === 'uppercase') {
        to.uppercase = !!v;
        st.textTransform = v ? 'uppercase' : 'none';
      } else if (k === 'fontRole') {
        to.fontRole = v;
        st.fontFamily = v === 'heading' ? 'var(--head)' : 'var(--body)';
      } else if (k === 'letterSpacing' || k === 'lineHeight') {
        to[k] = v;
        st[k] = k === 'lineHeight' ? String(v) : g.scaled ? 'calc(' + v + ' * var(--s))' : v + 'px';
      } else return;
      if (v === null || v === false) delete e.fmt[k]; else e.fmt[k] = v;
    });
    if (whole && !turnOf(host)) {
      u = widen(e, wide > host.offsetWidth * .9);
      to.x = u.x;
      to.w = u.w;
    }
    if (text) fitLayer(host, e.el, u, scale, top, to);
    Object.keys(to).forEach(function (k) { l.values[k] = to[k]; });
  }
  // The box of a layer as wide as its words ([hugs]), or at least as them,
  // growing to the side they are read from.
  function widen(e, hugs) {
    var host = e.host, u = unitsOf(host), scale = host.offsetWidth / (u.w || 1);
    var need = Math.ceil(widthOfWords(e.el) / scale), w = hugs ? need : Math.max(u.w, need);
    if (Math.abs(w - u.w) < 1) return u;
    var al = e.fmt && e.fmt.textAlign;
    u.x = Math.round(al === 'center' ? u.x - (w - u.w) / 2 : al === 'right' ? u.x - (w - u.w) : u.x);
    u.w = w;
    host.style.setProperty('--x', u.x);
    host.style.setProperty('--w', w);
    return u;
  }
  // What its words take on the lines they are written in.
  function widthOfWords(node) {
    var st = node.style, was = [st.whiteSpace, st.maxWidth, st.width, st.flex];
    st.whiteSpace = 'nowrap';
    st.maxWidth = 'none';
    st.width = 'max-content';
    st.flex = 'none';
    var w = node.offsetWidth;
    st.whiteSpace = was[0];
    st.maxWidth = was[1];
    st.width = was[2];
    st.flex = was[3];
    return w;
  }
  // A text's box is as tall as its words, their first line where it was.
  function fitLayer(host, node, u, scale, top, to) {
    if (turnOf(host)) return;
    var h = Math.ceil(node.offsetHeight / scale);
    if (!(h > 0) || Math.abs(h - u.h) < 1) return;
    to.h = h;
    to.y = Math.round(u.y + top);
    to.x = u.x;
    to.w = u.w;
    host.style.setProperty('--h', h);
    host.style.setProperty('--y', to.y);
  }
  // A style of the theme, as this layer's own typography: a slide's texts
  // are sized in its composition.
  function setLayerStyle(name) {
    var t = vbFmt.styles[name], e = edit;
    if (!t || !e || e.layer.kind !== 'text') return;
    var size = parseFloat(getComputedStyle(document.documentElement).getPropertyValue(t.v)) || e.fmt.fontSize;
    setFormat({ fontRole: t.head ? 'heading' : 'body', fontSize: Math.round(size), bold: t.w >= 600,
      uppercase: !!t.up, letterSpacing: Math.round((t.ls || 0) * size * 100) / 100, lineHeight: t.lh });
  }
  // How round the corners of the picked layer are, in its slide's units.
  function roundOf(l) {
    var r = l.values.radius;
    return typeof r === 'number' ? r : l.kind === 'image' ? 12 : l.kind === 'button' ? 10 : 0;
  }
  function stepRound(way) {
    if (!edit || !edit.layer) return;
    var now = roundOf(edit.layer), by = now + way < 12 ? 2 : 4;
    setOfLayer({ radius: Math.max(0, Math.min(400, Math.round((now + way * by) / by) * by)) });
  }
  // What a layer is, not its letters: drawn as the server will and waiting
  // to be written.
  function setOfLayer(values) {
    var e = edit, l = e && e.layer, host = e && e.host;
    if (!l || !e.on) return;
    if (!toSet) toSet = { id: e.id, slide: l.slide, layer: l.id, values: {}, host: host, el: e.el,
      hostStyle: host.getAttribute('style'), elStyle: e.el.getAttribute('style') };
    Object.keys(values).forEach(function (k) {
      var v = values[k];
      toSet.values[k] = v;
      l.values[k] = v;
      if (k === 'fillColor') host.style.background = v;
      else if (k === 'fit') host.style.objectFit = v;
      else if (k === 'radius') host.style.borderRadius = l.kind === 'shape'
        ? 'min(calc(' + v + ' * var(--s)),999px)' : 'calc(' + v + ' * var(--s))';
    });
    e.changedAt = Date.now();
    showFormatting();
    soon();
    keepSoon();
  }
  function layerSetMessage(e, phase, values) {
    var l = e.layer && typeof e.layer === 'object' ? e.layer : { slide: e.slide, id: e.layer };
    send('vbDraftLayerSet', [e.id, l.slide, l.id, phase, values || null],
      { type: 'vb-draft-layer-set', id: e.id, slide: l.slide, layer: l.id, phase: phase, values: values || null });
  }
  function sendLayer() {
    clearTimeout(keepTimer);
    var t = toSet;
    toSet = null;
    if (!t || !Object.keys(t.values).length) return;
    setAway = t;
    layerSetMessage(t, 'commit', t.values);
  }
  // The words of a layer, written ([keep]) or left as they were.
  function writeLayer(e, keep, text) {
    if (e.layer.kind === 'button') text = text.replace(/\s*\n\s*/g, ' ').trim();
    var changed = keep && text !== e.raw && (e.layer.kind === 'text' || text);
    if (!changed) {
      e.el.innerHTML = e.html;
      e.el.style.whiteSpace = '';
      e.el.style.textTransform = '';
      if (toSet && keep) { sendLayer(); return; }
      if (toSet) { putLayerBack(toSet); toSet = null; }
      layerSetMessage(e, 'cancel');
      return;
    }
    e.layer.values[e.layer.kind === 'text' ? 'text' : 'label'] = text;
    var t = toSet || { id: e.id, slide: e.layer.slide, layer: e.layer.id, values: {}, host: e.host, el: e.el,
      hostStyle: e.host.getAttribute('style'), elStyle: e.style, html: e.html };
    t.values[e.layer.kind === 'text' ? 'text' : 'label'] = text;
    if (e.layer.kind === 'text') {
      var u = unitsOf(e.host), scale = e.host.offsetWidth / (u.w || 1);
      fitLayer(e.host, e.el, u, scale, typeof e.top === 'number' ? e.top : e.el.offsetTop / scale, t.values);
    }
    toSet = t;
    sendLayer();
  }
  window.vbDraftLayerSet = function (ok) {
    var t = setAway;
    setAway = null;
    if (!ok && t) putLayerBack(t);
  };
  function putLayerBack(t) {
    if (t.host.isConnected) t.host.setAttribute('style', t.hostStyle || '');
    if (t.el !== t.host && t.el.isConnected) t.el.setAttribute('style', t.elStyle || '');
    if (t.html != null && t.el.isConnected) t.el.innerHTML = t.html;
    soon();
  }
  // What the editor has of the text picked, again (the page was drawn
  // again, a change was refused).
  function look(redress) {
    var e = edit;
    if (!e || e.layer || !e.light || !e.on) return;
    e.looking = true;
    e.redress = !!redress;
    if (e.btn) buttonSay(e, 'look'); else editMessage(e, 'look');
  }
  // Delete removes the picked layer and ⌘D (Ctrl+D) duplicates it, as on
  // the canvas: the editor does it (`vbDraftLayerCommand`).
  function layerCommand(command) {
    if (inHand() || shifting || shifted || !layerPick.target || !layerSel || !pick.target) return false;
    sendLayer();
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
    var command = event.metaKey || event.ctrlKey, did = false;
    if (edit && edit.on && !edit.typing && (event.key === 'Escape' || event.key === 'Enter') && !command) {
      // A text that is only picked: Enter writes it, Escape lets it go.
      if (event.key === 'Enter') startTyping(); else letWordsGo();
      did = true;
    } else if (/^Arrow/.test(event.key)) {
      if (!command && !event.altKey) did = nudge(event.key, event.shiftKey);
    } else if ((event.key === 'Delete' || event.key === 'Backspace') && !command) {
      did = layerCommand('remove');
    } else if (command && !event.altKey && (event.key === 'd' || event.key === 'D')) {
      did = layerCommand('duplicate');
    }
    if (did) { event.preventDefault(); event.stopPropagation(); }
  }, true);
  // The same keys when the editor holds the keyboard (macOS, where a press
  // in the page does not give it the keys).
  window.vbDraftKey = function (key, shift) {
    if (key === 'Enter') { startTyping(); return; }
    if (key !== 'Escape') { nudge(key, !!shift); return; }
    if (closeBlockMenu()) return;
    if (shifting) letGo();
    else if (edit && edit.on) letWordsGo();
    else if (layerSel && can('layers')) leaveLayer();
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
    if (edit && !edit.typing) done(true);
    if (event.button !== 0 || !event.isPrimary || !pick.target || edit || sizing) return;
    event.preventDefault();
    event.stopPropagation();
    var line = document.createElement('div'), ghost = document.createElement('div');
    line.className = 'vb-drop';
    ghost.className = 'vb-ghost';
    ghost.textContent = 'Mover «' + (pick.target.getAttribute('data-block-label') || '') + '»';
    document.body.appendChild(line);
    document.body.appendChild(ghost);
    moving = { el: pick.target, id: pick.target.getAttribute('data-block-id'), line: line, ghost: ghost,
      x: event.clientX, y: event.clientY, y0: event.clientY, free: false, seam: null, speed: 0 };
    document.documentElement.classList.add('vb-moving');
    aim();
    requestAnimationFrame(scrollWhileMoving);
  }
  // The seam nearest to [y]: before or after a block of the page; `null` on
  // a page without any.
  function seamAt(y) {
    var blocks = pageBlocks(), seam = null;
    blocks.some(function (el, i) {
      var r = el.getBoundingClientRect();
      if (y > r.bottom && i < blocks.length - 1) return false;
      var before = y < r.top + r.height / 2;
      seam = { el: el, next: before ? i : i + 1,
        anchor: el.getAttribute('data-block-id'), side: before ? 'before' : 'after',
        y: before ? r.top : r.bottom, left: r.left, width: r.width };
      return true;
    });
    return seam;
  }
  function drawSeamLine(line, seam) {
    line.style.display = seam ? 'block' : 'none';
    if (!seam) return;
    line.style.top = seam.y + 'px';
    line.style.left = seam.left + 'px';
    line.style.width = seam.width + 'px';
  }
  // How fast the page scrolls under what is dragged at [y], near its edges.
  function edgeSpeed(y) {
    var top = cover() + 48, bottom = innerHeight - 48;
    return y < top ? -Math.min(24, (top - y) / 2) : y > bottom ? Math.min(24, (y - bottom) / 2) : 0;
  }
  // The seam under the pointer, unless it leaves the dragged block where it
  // is.
  function aim() {
    var m = moving, seam = seamAt(m.y), index = pageBlocks().indexOf(m.el);
    if (seam && (seam.el === m.el || seam.next === index || seam.next === index + 1)) seam = null;
    m.seam = seam;
    drawSeamLine(m.line, seam);
    m.ghost.style.display = 'block';
    m.ghost.style.left = (m.x + 14) + 'px';
    m.ghost.style.top = (m.y + 14) + 'px';
    // Only once it has left where it was pressed: a bar along the window's
    // bottom (a phone) is in that band.
    if (Math.abs(m.y - m.y0) > 24) m.free = true;
    m.speed = m.free ? edgeSpeed(m.y) : 0;
  }
  // Something dragged from the editor's «Agregar» over the page (owner,
  // 2026-12-10: «lo mismo que hace Wix»; until then it could be dragged and
  // landed nowhere). The pointer was pressed in the editor and stays its
  // own, so the editor says where it is, in fractions of the window, and
  // the page shows where what it brings would land and answers it:
  // a section's seam, or the point of a composition's design ([layer]).
  // Gone (a negative fraction), so is what it showed.
  var coming = null;
  window.vbDraftDrop = function (fx, fy, layer) {
    if (fx < 0) {
      if (coming) {
        coming.mark.remove();
        coming = null;
        document.documentElement.classList.remove('vb-moving');
      }
      return '';
    }
    if (!coming) {
      coming = { mark: document.createElement('div') };
      document.body.appendChild(coming.mark);
      document.documentElement.classList.add('vb-moving');
      requestAnimationFrame(scrollWhileComing);
    }
    coming.fx = fx;
    coming.fy = fy;
    coming.layer = !!layer;
    coming.mark.className = layer ? 'vb-into' : 'vb-drop';
    var place = drawComing();
    return place ? JSON.stringify(place) : '';
  };
  function drawComing() {
    var x = coming.fx * innerWidth, y = coming.fy * innerHeight;
    if (!coming.layer) {
      var seam = seamAt(y);
      drawSeamLine(coming.mark, seam);
      return seam ? { seam: [seam.anchor, seam.side] } : null;
    }
    var set = compositionAt(x, y);
    coming.mark.style.display = set ? 'block' : 'none';
    if (!set) return null;
    var r = set.getBoundingClientRect(), own = set.style;
    coming.mark.style.left = r.left + 'px';
    coming.mark.style.top = r.top + 'px';
    coming.mark.style.width = r.width + 'px';
    coming.mark.style.height = r.height + 'px';
    var dw = parseFloat(own.getPropertyValue('--dw')), dh = parseFloat(own.getPropertyValue('--dh'));
    var unit = Math.min(r.width / dw, 1);
    if (dh > 0) unit = Math.min(unit, r.height / dh);
    var slide = set.closest('[data-canvas-slide]').getAttribute('data-canvas-slide');
    return { layer: [
      set.closest('.blk[data-block-id]').getAttribute('data-block-id'),
      slide === 'root' ? null : +slide,
      Math.round((x - r.left - Math.max(0, (r.width - dw * unit) / 2)) / unit),
      Math.round((y - r.top) / unit)
    ] };
  }
  // The composition on screen under the point: a free design's, or the one
  // of the slide being shown.
  function compositionAt(x, y) {
    return [].filter.call(document.querySelectorAll('.blk[data-block-id] [data-canvas-slide] > .cnv-set'), function (set) {
      var slide = set.closest('.car-slide'), r = set.getBoundingClientRect();
      return (!slide || slide.classList.contains('on')) && r.width > 0 && r.height > 0 &&
        x >= r.left && x <= r.right && y >= r.top && y <= r.bottom;
    })[0] || null;
  }
  function scrollWhileComing() {
    if (!coming) return;
    var speed = edgeSpeed(coming.fy * innerHeight);
    if (speed) { window.scrollBy(0, speed); drawComing(); }
    requestAnimationFrame(scrollWhileComing);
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
        html += '<label class="vb-veil"><span>Oscurecer</span><input type="range" min="0" max="1" step="' + f.veil.step +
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
    pick.el.appendChild(menu);
    var range = menu.querySelector('.vb-veil input');
    if (range) {
      var item = f.veil.item || null, out = menu.querySelector('.vb-veil output');
      var from = +range.value, sent = false;
      range.setAttribute('aria-label', 'Oscurecer la foto');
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
  // The page changed under the marks (`vbDraftPatch`): they stay on what
  // they are on, or on what took its place.
  addEventListener('vb-patched', function () {
    // A size of the header or the footer is the page's, not theirs: what a
    // drag left on them goes once the page is drawn with it.
    ['header', 'footer'].forEach(function (id) {
      var el = document.querySelector('[data-block-id="' + id + '"]');
      if (!el || sizing && sizing.el === el) return;
      var page = getComputedStyle(document.documentElement);
      [].slice.call(el.style).forEach(function (name) {
        if (name.slice(0, 2) === '--' && page.getPropertyValue(name).trim() === el.style.getPropertyValue(name).trim()) {
          el.style.removeProperty(name);
        }
      });
    });
    var was = pick.target;
    if (pickedId) pick.target = shown(pickedId);
    if (hover.target && !hover.target.isConnected) hover.target = null;
    if (pick.target !== was || seams.some(function (m) { return !m.node.isConnected; })) drawBar();
    applyLive();
    rebindWords();
    refresh();
  });
  // The text picked is still picked on a page drawn again: on its element,
  // or on what took its place, in what was changed of it and is not drawn
  // yet.
  function rebindWords() {
    var e = edit;
    if (!e || e.typing) return;
    if (e.layer) { layerWords(); return; }
    if (!e.el.isConnected) {
      var name = e.btn ? 'data-edit-button' : 'data-edit-text';
      var same = pick.target ? [].filter.call(pick.target.querySelectorAll('[' + name + ']'), function (x) {
        return x.getAttribute(name) === (e.btn || e.field) && x.getClientRects().length && part(x) === pick.target;
      }) : [];
      if (!same.length) { if (e.on) closeWords(); edit = null; return; }
      e.el = e.btn ? same[0].querySelector('[data-vb-label]') || same[0] : same[0];
      if (e.btn) e.host = same[0];
    }
    if (!e.on || !e.light) return;
    if (Date.now() - (e.changedAt || 0) < 1500) dress(); else look();
  }
  window.vbDraftLeaving = function (on) { document.documentElement.classList.toggle('vb-leaving', on === true); };
  window.vbDraftPicked = function (id, info, show) {
    if (pic && pic.id !== id) endPhoto();
    if (edit && edit.id !== (id || null)) done(true);
    var told = pickedId === (id || null) ? meta : null;
    pickedId = id || null;
    meta = info || null;
    layerSel = meta && meta.layer && typeof meta.layer.id === 'string' ? meta.layer : null;
    pick.target = pickedId ? shown(pickedId) : null;
    showNumbers(told, meta);
    if (pick.target && pick.target === barOn && barMade() === barIs && seams.every(function (m) { return m.node.isConnected; })) {
      seams.forEach(function (m) { m.info = meta.measure[m.spec.k]; });
      tuneSoon();
    } else {
      drawBar();
    }
    layerWords();
    if (show && pick.target) bring(pick.target);
    refresh();
    enterWanted();
    return !!pick.target;
  };
  // How a text of a block is drawn (`title`, or `title@slides#0` for an
  // item's) and what of its letters can change: the panel's «Letra» shows
  // the design's where the text has none of its own, as the toolbar here.
  window.vbDraftLetters = function (id, name, as) {
    var block = typeof id === 'string' ? shown(id) : null;
    var el = block && textsOf(block, name).filter(function (x) { return x.getClientRects().length; })[0];
    if (!el) return null;
    var preset = parsed(el.getAttribute('data-vb-fmt')), st = getComputedStyle(el), size = parseFloat(st.fontSize);
    var scale = preset.k ? parseFloat(st.getPropertyValue('--ct')) : 1, room = roomOf(el, preset, as || {});
    return { size: size, line: parseFloat(st.lineHeight) / size || 0, gap: parseFloat(st.letterSpacing) || 0,
      scale: scale > 0 ? scale : 1, color: hexOf(st.color), weight: preset.w,
      align: room.align, slant: room.slant };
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
    var CALLS = ['vbDraftPicked', 'vbDraftLeaving', 'vbDraftEditing', 'vbDraftEdited', 'vbDraftSized', 'vbDraftSlides',
      'vbDraftLayered', 'vbDraftLayerSet', 'vbDraftKey', 'vbDraftLinked', 'vbDraftButtoning', 'vbDraftButtonPicked',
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
