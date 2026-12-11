import 'dart:convert';

import 'package:vinabike_public_core/modules/website/models/website_text_style.dart';

import 'storefront_fonts.dart';
import 'website_blocks_view.dart' show largeTextSize;

/// [textFormattingCss] for the editor's page: a text being written is
/// drawn with its formatting the moment the toolbar changes it, exactly as
/// this server will draw it once written (owner, 2026-12-10: «los cambios
/// igual deben verse inline en el momento»). Its tables come from the same
/// owners as the server's (`WebsiteTextStyle`, `WebsiteTextColorRole`,
/// `storefrontFontFaces`), and `text_formatting_parity_test.dart` runs it
/// in Node against [textFormattingCss] case by case.
///
/// `vbFmt.style(formatting, preset)` is the `style` the server writes for a
/// text drawn with `preset` (its `data-vb-fmt`, `BlockRenderContext
/// .formatHint`); `''` for none.
final draftFormattingScript =
    '''
var vbFmt = (function () {
  var STYLES = ${jsonEncode({
      for (final style in WebsiteTextStyle.values)
        style.storageValue: {
          'head': style.usesHeadingFont,
          'w': style.weight,
          'up': style.uppercase,
          'ls': style.letterSpacingEm,
          'lh': style.lineHeight,
          'v': style.cssVariable,
        },
    })};
  var ROLES = ${jsonEncode({for (final role in WebsiteTextColorRole.values) role.storageValue: role.css})};
  var REGULAR = ${jsonEncode([
      for (final face in storefrontFontFaces)
        if (storefrontFontDrawsRegularOnly(face.family)) face.family.toLowerCase(),
    ])};
  var LARGE = $largeTextSize;
$_formatter
})();
''';

const _formatter = r'''
  function finite(v) { return typeof v === 'number' && isFinite(v); }
  function num(v) { return v === Math.round(v) ? String(Math.round(v)) : v.toFixed(2); }
  function px(v) { return num(v) + 'px'; }
  function trim3(v) {
    var fixed = v.toFixed(3);
    return fixed.indexOf('.') >= 0 ? fixed.replace(/\.?0+$/, '') : fixed;
  }
  // WebsiteRgba.fromArgb(argb).css
  function argb(c) {
    var a = ((c >>> 24) & 255) / 255, r = ((c >>> 16) & 255) / 255,
      g = ((c >>> 8) & 255) / 255, b = (c & 255) / 255;
    var rgb = trim3(r * 255) + ' ' + trim3(g * 255) + ' ' + trim3(b * 255);
    return a >= 1 ? 'rgb(' + rgb + ')' : 'rgb(' + rgb + ' / ' + trim3(a) + ')';
  }
  function regularOnly(family) {
    return REGULAR.indexOf(String(family).trim().toLowerCase()) >= 0;
  }
  // textFormattingCss(f, family: p.f, weight: p.w, fallback: p.b,
  // fontSize: p.s, lineHeight: p.h, responsiveSize: p.r), the theme's
  // heading and body families in p.t.
  function css(f, p) {
    var style = Object.prototype.hasOwnProperty.call(STYLES, f.textStyle) ? STYLES[f.textStyle] : null;
    var theme = p.t || [p.f, p.f];
    var baseFamily = style ? (style.head ? theme[0] : theme[1]) : p.f;
    var baseFallback = style ? (style.head ? 'var(--head)' : 'var(--body)') : p.b;
    var baseWeight = style ? style.w : p.w;
    var wi = f.fontWeight;
    var authoredWeight = f.bold === true ? 700
      : (typeof wi === 'number' && wi % 1 === 0 && wi >= 0 && wi < 9 ? (wi + 1) * 100 : null);
    var effective = authoredWeight !== null ? authoredWeight : baseWeight;
    var size = finite(f.fontSize) ? f.fontSize : null;
    var sized = size !== null && size > 0;
    var height = finite(f.lineHeight) ? f.lineHeight : null;
    var color = f.textColor;
    var role = Object.prototype.hasOwnProperty.call(ROLES, f.colorRole) ? ROLES[f.colorRole] : null;
    var spacing = finite(f.letterSpacing) ? f.letterSpacing : null;
    var family = String(f.fontFamily === null || f.fontFamily === undefined ? '' : f.fontFamily).trim();
    var safe = family.length > 0 && !/[";{}<>\\]/.test(family);
    var drawn = safe ? family : baseFamily;
    var align = { left: 'left', center: 'center', end: 'right', right: 'right', justify: 'justify' }[f.textAlign] || null;
    var out = [];
    if (finite(f.boxWidth) && f.boxWidth > 0) {
      var box = px(Math.max(60, Math.min(2400, f.boxWidth)));
      out.push('width:min(' + (p.k ? 'calc(' + box + ' * var(--ct,1))' : box) + ',100%)');
      out.push('max-width:none');
      out.push('flex:0 1 auto');
      out.push('margin-inline:' + (align === 'center' ? 'auto' : align === 'right' ? 'auto 0'
        : align ? '0' : 'var(--bx,0)'));
    }
    if (align) out.push('text-align:' + align);
    if (style) out.push('font-family:' + baseFallback);
    if (authoredWeight !== null || baseWeight !== 400 || safe || style) {
      if (regularOnly(drawn)) {
        out.push('font-weight:400');
        if (effective >= 600) out.push('-webkit-text-stroke:.032em currentColor');
        else if (style || authoredWeight !== null) out.push('-webkit-text-stroke:0');
      } else {
        out.push('font-weight:' + effective);
      }
    }
    if (f.italic === true) out.push('font-style:italic');
    if (f.underline === true) out.push('text-decoration:underline');
    if (sized) {
      var sizeCss = p.k ? 'calc(' + px(size) + ' * var(--ct,1))' : px(size);
      out.push('font-size:' + (size > LARGE ? 'min(' + sizeCss + ',12vw)' : sizeCss));
    }
    else if (style) out.push('font-size:' + (p.k ? 'calc(var(' + style.v + ') * var(--ct,1))' : 'var(' + style.v + ')'));
    if (style && !sized) {
      out.push(height === null && !p.k ? 'line-height:var(' + style.v + '-lh)'
        : 'line-height:' + num(height === null ? style.lh : height));
    } else if (sized && (p.k || size > LARGE)) {
      out.push('line-height:' + num(height !== null ? height : (style ? style.lh : p.h)));
    } else if (sized || height !== null) {
      out.push(p.r && !sized ? 'line-height:' + num(height)
        : 'line-height:' + Math.round((sized ? size : p.s) *
            (height !== null ? height : (style ? style.lh : p.h))) + 'px');
    }
    if (style) out.push('text-transform:' + (style.up ? 'uppercase' : 'none'));
    if (role) out.push('color:' + role);
    else if (typeof color === 'number' && color % 1 === 0) out.push('color:' + argb(color));
    if (spacing !== null) out.push('letter-spacing:' + px(spacing));
    else if (style) out.push('letter-spacing:' + (style.ls === 0 ? '0' : num(style.ls) + 'em'));
    if (safe) out.push('font-family:"' + family + '",' + baseFallback);
    return out;
  }
  // The element's `style` as the server writes it: what comes before the
  // formatting (p.x), then the formatting; none at all for a text that has
  // a style only once formatted (p.o) and has no formatting.
  function style(f, p) {
    f = f || {};
    if (p.o && !Object.keys(f).length) return '';
    var rules = css(f, p);
    if (p.x) rules.unshift(p.x);
    return rules.join(';');
  }
  return { css: css, style: style, styles: STYLES, roles: ROLES };
''';
