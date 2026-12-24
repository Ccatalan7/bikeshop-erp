import 'dart:math' as math;

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/store_document_style.dart';

import 'reception_sign_script.dart';
import 'site_layout.dart';
import 'storefront_fonts.dart';

/// `/cuenta/firmar#c=<código>`: where «Firmar con el dedo» of a reception's
/// WhatsApp message takes the customer (owner, 2026-12-24; board «Firma por
/// WhatsApp» of «Documentos para el cliente»). It shows that reception — the
/// bike, the pickup terms, the warranty, the whole paper — and a pad to sign.
///
/// It looks like the paper it signs, not like the store: no menu, cart or
/// chat between the terms and the signature. The code travels in the fragment
/// and leaves the address before anything paints; the page has nobody's data
/// until [receptionSignPath] answers a `POST` with it.
const receptionSignPath = '/cuenta/firmar';

/// `POST` with the code: the same version as a PDF.
const receptionSignPdfPath = '/cuenta/firmar.pdf';

/// What a sign link opens (`job_reception_by_link_v1`).
class ReceptionByLink {
  const ReceptionByLink({
    required this.state,
    required this.paper,
    required this.contentHash,
    this.problem,
  });

  /// Null when [answer] opens nothing: the code expired or never was.
  static ReceptionByLink? read(Object? answer) {
    if (answer is! Map) return null;
    final document = answer['document'];
    final paper = JobReceptionPdfInput.fromProjection(document);
    if (paper == null) return null;
    return ReceptionByLink(
      state: switch (answer['state']) {
        'signed' when paper.signed != null => 'signed',
        'open' => 'open',
        _ => 'closed',
      },
      paper: paper,
      contentHash: '${(document as Map)['content_hash'] ?? ''}',
      problem: answer['problem']?.toString(),
    );
  }

  /// `open`, `signed` or `closed`.
  final String state;
  final JobReceptionPdfInput paper;

  /// The version's mark: what is signed is what was shown.
  final String contentHash;

  /// `signature_invalid` or `changed`, when the signature was not taken.
  final String? problem;
}

/// The frame every visitor gets, the same for all.
Component receptionSignDocument(PageContext page, {String? logo}) {
  final prefix = page.hidden ? '/_html' : '';
  return Document(
    lang: 'es-CL',
    base: null,
    title: 'Recepción de tu bicicleta | ${page.shell.storeName}',
    meta: const {
      'robots': 'noindex,nofollow',
      'referrer': 'no-referrer',
      'format-detection': 'telephone=no',
    },
    head: [
      Component.element(
        tag: 'link',
        attributes: {
          'rel': 'icon',
          'type': 'image/png',
          'sizes': '192x192',
          'href': storeIconPath,
        },
      ),
      Component.element(
        tag: 'style',
        children: [
          RawText(storefrontFontFacesCss()),
          const RawText(receptionSignCss),
        ],
      ),
      // Before painting: the code leaves the address.
      script(content: receptionSignCapture),
    ],
    body: Component.element(
      tag: 'main',
      classes: 'rs',
      attributes: {
        'data-rs': '',
        'data-state': 'loading',
        'data-url': '$prefix$receptionSignPath',
        'data-pdf-url': '$prefix$receptionSignPdfPath',
      },
      children: [
        header(classes: 'rs-head', [
          if (logo == null)
            span(classes: 'rs-name', [.text(page.shell.storeName)])
          else
            img(
              classes: 'rs-logo',
              src: logo.startsWith('https://') ? logo : '/$logo',
              alt: page.shell.storeName,
            ),
          p(
            classes: 'rs-number',
            attributes: {'data-number': '', 'hidden': ''},
            [
              .text('Recepción'),
              Component.element(tag: 'b', children: const []),
            ],
          ),
        ]),
        const RawText(_bars),
        div(
          classes: 'rs-view',
          attributes: {'data-view': '', 'aria-live': 'polite'},
          [
            p(classes: 'rs-wait', [.text('Abriendo la recepción…')]),
          ],
        ),
        Component.element(
          tag: 'template',
          attributes: {'data-gone': ''},
          children: [
            _notice(
              'Este enlace ya no sirve',
              'La recepción sigue en el mensaje de WhatsApp con que llegó, en '
                  'PDF. Cualquier duda, la vemos por ese mismo chat.',
            ),
          ],
        ),
        Component.element(
          tag: 'template',
          attributes: {'data-failed': ''},
          children: [
            _notice(
              'No se pudo abrir la recepción',
              'Puede ser la conexión.',
              action: button(
                classes: 'rs-go',
                attributes: {'type': 'button', 'data-retry': ''},
                [.text('Reintentar')],
              ),
            ),
          ],
        ),
        Component.element(
          tag: 'noscript',
          children: [
            _notice(
              'Para firmar hace falta JavaScript',
              'También se puede aceptar con «Acepto las condiciones», en el '
                  'mensaje de WhatsApp.',
            ),
          ],
        ),
        script(content: receptionSignScript),
      ],
    ),
  );
}

/// The reception for whoever has its link: to sign, signed or no longer open.
Component receptionSignView(ReceptionByLink link) {
  final paper = link.paper;
  final before = paper.acceptances
      .where((said) => said.signature == null)
      .firstOrNull;
  return Component.fragment([
    h1(classes: 'rs-title', [.text(paper.title)]),
    p(classes: 'rs-who', [
      .text(
        [
          '${storeDocumentLongDate(paper.receivedAt)}, '
              '${storeDocumentHour(paper.receivedAt)}',
          ?paper.customerName,
        ].join(' · '),
      ),
    ]),
    div(classes: 'rs-body', [
      div(classes: 'rs-paper', [
        div(classes: 'rs-came', [
          if (paper.bikes.length < 2)
            if (paper.bikeImageUrl case final photo?)
              img(
                classes: 'rs-bike',
                src: photo,
                alt: paper.item ?? 'Bicicleta',
              ),
          ..._facts(paper),
        ]),
        h2([.text('Plazos de retiro')]),
        ol(classes: 'rs-steps', [
          for (final step in paper.steps)
            li(classes: 'rs-${_stepKind(step.kind)}', [
              strong([.text(step.title)]),
              span([.text(step.body)]),
            ]),
        ]),
        if (paper.conditions.isNotEmpty)
          dl(classes: 'rs-terms', [
            for (final one in paper.conditions) ...[
              dt([.text(one.title)]),
              dd([.text(one.body)]),
            ],
          ]),
        button(
          classes: 'rs-doc',
          attributes: {
            'type': 'button',
            'data-pdf': '',
            'data-file-name': paper.fileName,
          },
          [
            span([.text('Ver el documento (PDF)')]),
            const RawText(_chevron),
          ],
        ),
      ]),
      div(classes: 'rs-side', [
        if (before != null && link.state == 'open')
          p(classes: 'rs-before', [
            const RawText(_check),
            span([
              strong([.text(before.way.title)]),
              .text(
                ' · ${storeDocumentShortDate(before.at)}, '
                '${storeDocumentHour(before.at)}',
              ),
            ]),
          ]),
        switch (link.state) {
          'open' => _pad(link),
          'signed' => _signed(paper),
          _ => _notice(
            'Ya no hace falta firmarla',
            'El trabajo se cerró o ya hay otra versión firmada.',
          ),
        },
      ]),
    ]),
    p(classes: 'rs-foot', [
      .text(
        [paper.storeName, ?paper.city, 'No es boleta ni factura'].join(' · '),
      ),
    ]),
  ]);
}

String _stepKind(String kind) => switch (kind) {
  'free' || 'storage' => kind,
  _ => 'unclaimed',
};

/// How the bike came, what stays with it and what was asked for.
List<Component> _facts(JobReceptionPdfInput paper) {
  final several = paper.bikes.length > 1;
  final facts = [
    for (final bike in paper.bikes) ...[
      if (several && bike.name != null) ('Bicicleta', bike.name!),
      if (bike.stateText case final state?)
        ('Estado al ingresar', state.replaceAll('\n', ' ')),
      if (bike.staysText case final stays?) ('Accesorios que quedan', stays),
    ],
    if (paper.askedText case final asked?) ('Servicio solicitado', asked),
  ];
  if (facts.isEmpty) return const [];
  return [
    dl(classes: 'rs-facts', [
      for (final (label, text) in facts) ...[
        dt([.text(label)]),
        dd([.text(text)]),
      ],
    ]),
  ];
}

Component _pad(ReceptionByLink link) {
  final signer = link.paper.customerName;
  final label = signer == null ? 'Firma del cliente' : 'Firma de $signer';
  return section(
    classes: 'rs-sign',
    attributes: {'data-sign-box': '', 'data-hash': link.contentHash},
    [
      div(
        classes: 'rs-pad',
        attributes: {'data-pad': ''},
        [
          Component.element(
            tag: 'canvas',
            attributes: {'role': 'img', 'aria-label': label},
            children: const [],
          ),
          p(
            classes: 'rs-hint',
            attributes: {'aria-hidden': 'true'},
            [
              span(classes: 'rs-touch', [.text('Firma con el dedo')]),
              span(classes: 'rs-mouse', [.text('Firma con el mouse')]),
            ],
          ),
          div(classes: 'rs-line', [
            span([.text(label)]),
            button(
              attributes: {'type': 'button', 'data-clear': ''},
              [.text('Borrar')],
            ),
          ]),
        ],
      ),
      p(
        classes: 'rs-err',
        attributes: {'data-err': '', 'role': 'alert', 'hidden': ''},
        const [],
      ),
      div(classes: 'rs-bar', [
        button(
          classes: 'rs-go',
          attributes: {'type': 'button', 'data-sign': ''},
          [.text('Firmar')],
        ),
      ]),
    ],
  );
}

Component _signed(JobReceptionPdfInput paper) {
  final said = paper.signed!;
  return section(classes: 'rs-done', [
    h2(
      attributes: {'data-done': '', 'tabindex': '-1'},
      [const RawText(_check), .text('Firmada')],
    ),
    p([
      .text(
        [
          '${storeDocumentShortDate(said.at)}, ${storeDocumentHour(said.at)}',
          if (said.code case final code?) 'Código $code',
        ].join(' · '),
      ),
    ]),
    div(classes: 'rs-ink', [RawText(handSignatureSvg(said.signature!))]),
    p(classes: 'rs-after', [
      .text(
        'La copia firmada llega por WhatsApp. Por ese mismo chat se avisa cómo '
        'va el trabajo.',
      ),
    ]),
    button(
      classes: 'rs-go rs-soft',
      attributes: {
        'type': 'button',
        'data-pdf': '',
        'data-file-name': paper.fileName,
      },
      [
        span([.text('Descargar la copia (PDF)')]),
      ],
    ),
  ]);
}

Component _notice(String title, String text, {Component? action}) =>
    section(classes: 'rs-notice', [
      h2([.text(title)]),
      p([.text(text)]),
      ?action,
    ]);

/// The strokes as they were drawn, framed by what they take, in the paper's
/// ink ([buildJobReceptionPdf] draws the same curve).
String handSignatureSvg(HandSignature signature) {
  final dots = signature.strokes.expand((stroke) => stroke);
  final left = dots.map((dot) => dot.x).reduce(math.min) - 6;
  final top = dots.map((dot) => dot.y).reduce(math.min) - 6;
  final width = dots.map((dot) => dot.x).reduce(math.max) + 6 - left;
  final height = dots.map((dot) => dot.y).reduce(math.max) + 6 - top;
  String at(double value) => value.toStringAsFixed(1);
  final path = StringBuffer();
  for (final stroke in signature.strokes) {
    path.write('M${at(stroke.first.x)} ${at(stroke.first.y)}');
    for (var i = 1; i < stroke.length; i++) {
      final from = stroke[i - 1], to = stroke[i];
      final last = i == stroke.length - 1;
      path.write(
        'Q${at(from.x)} ${at(from.y)} '
        '${at(last ? to.x : (from.x + to.x) / 2)} '
        '${at(last ? to.y : (from.y + to.y) / 2)}',
      );
    }
  }
  return '<svg viewBox="${at(left)} ${at(top)} ${at(width)} ${at(height)}" '
      'role="img" aria-label="Firma"><path d="$path" fill="none" '
      'stroke="#0B3558" stroke-width="2.6" stroke-linecap="round" '
      'stroke-linejoin="round"/></svg>';
}

const _check =
    '<svg class="rs-check" viewBox="0 0 26 26" aria-hidden="true">'
    '<circle cx="13" cy="13" r="13" fill="#1F7A54"/>'
    '<path d="M7.5 13.4l3.7 3.7 7.3-7.6" fill="none" stroke="#fff" '
    'stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>';

const _chevron =
    '<svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true">'
    '<path d="M9 5l7 7-7 7" fill="none" stroke="currentColor" '
    'stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg>';

/// The paper's line, cut by the logo's two bars.
const _bars =
    '<div class="rs-bars" aria-hidden="true"><i></i>'
    '<svg viewBox="0 0 18 12" width="18" height="12">'
    '<path d="M4.2 10.6l3.2-9.2M10.2 10.6l3.2-9.2" stroke="#D98A1F" '
    'stroke-width="2.3"/></svg><i></i></div>';

/// The colors are the workshop paper's (`workshop_paper.dart`).
///
/// WhatsApp's browser hides its bar when the document goes down and brings it
/// back when it goes up. At the end of the page the taller screen pushed the
/// document up and, with the bar back, scroll anchoring returned it: the bar
/// went in and out by itself every 0.77 s (owner's video, 2026-12-24). So
/// nothing is anchored and, on a phone, the page scrolls inside `main` and the
/// document stays still: the bar does not move at all. The missing pixel keeps
/// `main` from filling the screen; one that does, Android scrolls as if it
/// were the document.
const receptionSignCss = '''
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%;overflow-anchor:none}
body{margin:0;background:#fff;color:#15232E;font:400 16px/22px Barlow,system-ui,sans-serif;-webkit-font-smoothing:antialiased}
[hidden]{display:none!important}
button{font:inherit;color:inherit;cursor:pointer}
button:focus-visible,[tabindex]:focus-visible{outline:3px solid #0A6E93;outline-offset:2px}
.rs{max-width:1080px;margin:0 auto;padding:16px max(20px,env(safe-area-inset-right)) 0 max(20px,env(safe-area-inset-left))}
.rs-head{display:flex;justify-content:space-between;align-items:center;gap:16px;min-height:38px}
.rs-logo{height:30px;width:auto;display:block;margin-left:-3px}
.rs-name{font-size:22px;font-weight:800;color:#0B3558}
.rs-number{margin:0;text-align:right;font-size:13px;line-height:16px;color:#5E6D78}
.rs-number b{display:block;font-size:17px;line-height:20px;font-weight:700;color:#15232E;font-variant-numeric:tabular-nums}
.rs-bars{display:flex;align-items:center;margin-top:8px}
.rs-bars i{height:1px;background:#0B3558;flex:1}
.rs-bars i:last-child{flex:0 0 18%}
.rs-wait{padding:72px 0;text-align:center;color:#5E6D78}
.rs-title{margin:14px 0 0;font-size:30px;line-height:33px;font-weight:800;letter-spacing:-.4px;color:#0B3558;text-wrap:balance}
.rs-who{margin:5px 0 0;font-size:15px;line-height:20px;color:#5E6D78}
.rs h2{margin:18px 0 0;font-size:19px;line-height:24px;font-weight:700}
.rs-bike{display:block;width:100%;max-height:190px;object-fit:contain;margin:12px auto 0}
.rs-facts{margin:14px 0 0;padding-left:14px;border-left:3px solid #0B3558}
.rs-facts dt{font-size:14px;line-height:18px;font-weight:600;color:#8A5311}
.rs-facts dd{margin:0 0 8px}
.rs-facts dd:last-child{margin:0}
.rs-steps{list-style:none;margin:10px 0 0;padding:0}
.rs-steps li{position:relative;padding:0 0 13px 32px;--c:#15232E}
.rs-steps li:last-child{padding-bottom:0}
.rs-steps .rs-free{--c:#1F7A54}
.rs-steps .rs-storage{--c:#D98A1F}
.rs-steps li::before{content:"";position:absolute;left:1px;top:3px;width:18px;height:18px;border-radius:50%;border:4.5px solid var(--c);background:#fff;z-index:1}
.rs-steps li:not(:last-child)::after{content:"";position:absolute;left:8px;top:19px;bottom:-5px;width:4px;background:var(--c)}
.rs-steps strong{display:block;font-size:18px;line-height:23px;font-weight:700}
.rs-steps span{display:block;font-size:15.5px;line-height:21px;color:#33424E}
.rs-terms{margin:14px 0 0;padding-top:12px;border-top:1px solid #D5DDE3;font-size:15.5px;line-height:21px}
.rs-terms dt{font-weight:700}
.rs-terms dd{margin:0 0 8px;color:#33424E}
.rs-doc{display:flex;justify-content:space-between;align-items:center;gap:12px;width:100%;min-height:52px;margin-top:4px;padding:0;background:none;border:solid #D5DDE3;border-width:1px 0;font-weight:600;color:#0A6E93;text-align:left}
.rs-before{display:flex;align-items:center;gap:10px;margin:18px 0 0;font-size:15px;line-height:20px;color:#14603F}
.rs-check{flex:none;width:24px;height:24px}
.rs-pad{position:relative;height:210px;margin-top:18px;border:1.5px solid #0A6E93;border-radius:14px;background:#fff;overflow:hidden}
.rs-pad.rs-call{box-shadow:0 0 0 4px rgb(10 110 147/.22)}
.rs-pad canvas{position:absolute;inset:0;width:100%;height:100%;touch-action:none;cursor:crosshair}
.rs-hint{position:absolute;left:0;right:0;top:68px;margin:0;text-align:center;font-size:17px;color:#5E6D78;pointer-events:none}
.rs-mouse{display:none}
@media (hover:hover) and (pointer:fine){.rs-touch{display:none}.rs-mouse{display:inline}}
.rs-pad.rs-inked .rs-hint{display:none}
.rs-line{position:absolute;left:18px;right:6px;bottom:0;display:flex;justify-content:space-between;align-items:center;gap:12px;pointer-events:none;font-size:14px;line-height:18px;color:#5E6D78}
.rs-line::before{content:"";position:absolute;left:0;right:12px;top:-2px;height:1px;background:#9FB0BC}
.rs-line button{pointer-events:auto;min-height:48px;padding:0 12px;background:none;border:0;font-size:15px;font-weight:600;color:#0A6E93}
.rs-err{margin:12px 0 0;font-weight:600;color:#B3261E}
.rs-sign{padding-bottom:84px}
.rs-bar{position:fixed;left:0;right:0;bottom:0;z-index:2;padding:12px 20px max(16px,env(safe-area-inset-bottom));background:#fff;border-top:1px solid #DDE5EB}
.rs-go{display:block;width:100%;min-height:54px;padding:0 20px;border:0;border-radius:12px;background:#0B3558;color:#fff;font-size:18px;line-height:22px;font-weight:700}
.rs-go:disabled{opacity:.6;cursor:progress}
.rs-soft{margin-top:16px;background:#E6EEF3;color:#15232E}
.rs-done{margin-top:18px;padding:16px 18px 18px;border-radius:14px;background:#EAF4EF}
.rs-done h2{display:flex;align-items:center;gap:10px;margin:0;font-size:21px;line-height:26px;color:#14603F;outline:0}
.rs-done p{margin:6px 0 0}
.rs-ink{margin-top:12px;padding:14px 18px;border-radius:10px;background:#fff}
.rs-ink svg{display:block;width:100%;height:96px}
.rs-done .rs-after{margin-top:14px}
.rs-notice{margin:18px 0 0;padding:18px;border-radius:14px;background:#F1F5F8}
.rs-notice h2{margin:0}
.rs-notice p{margin:6px 0 0}
.rs-notice .rs-go{margin-top:16px}
.rs-foot{margin:20px 0 0;padding:14px 0 18px;font-size:13px;line-height:18px;color:#5E6D78}
@media (min-width:860px){
.rs{padding:32px 32px 0}
.rs-title{font-size:40px;line-height:44px}
.rs-body{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,420px);gap:0 48px;align-items:start}
.rs-side{position:sticky;top:24px}
.rs-came{display:flex;align-items:center;gap:28px;margin-top:12px}
.rs-came>*{flex:1 1 0;margin-top:0}
.rs-bike{max-height:230px}
.rs-sign{padding-bottom:0}
.rs-bar{position:static;margin:16px 0 0;padding:0;border:0}
}
@media (max-width:859.98px){
html,body{height:100%;overflow:hidden;overscroll-behavior:none}
.rs{position:fixed;top:0;right:0;bottom:1px;left:0;overflow-y:auto;overscroll-behavior:contain}
}
@media (prefers-reduced-motion:no-preference){.rs-pad{transition:box-shadow .2s}}
''';
