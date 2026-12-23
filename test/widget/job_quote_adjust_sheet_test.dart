import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_adjust.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_quote_adjust_sheet.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_button.dart';

import '../support/job_quote_adjust_fakes.dart';

// La hoja para ajustar el presupuesto, como en el lienzo «Cuando duda por el
// precio»: en escritorio a dos columnas, en el teléfono con el mensaje al
// final. Todo inventado.

typedef _Opened = ({
  FakeJobQuoteAdjustService service,
  List<JobQuoteAdjustResult?> closed,
});

Future<_Opened> _open(
  WidgetTester tester, {
  Map<String, dynamic>? json,
  Brightness brightness = Brightness.light,
  Size size = const Size(1200, 860),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final service = FakeJobQuoteAdjustService(json ?? jobQuoteAdjustJson());
  final closed = <JobQuoteAdjustResult?>[];
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      minScaleFactor: textScale,
      maxScaleFactor: textScale,
      child: child!,
    ),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async => closed.add(await showJobQuoteAdjustSheet(
            context,
            jobId: 'trabajo',
            jobNumber: 'PG-00901',
            service: service,
          )),
          child: const Text('abrir'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return (service: service, closed: closed);
}

Finder _toggle(String id) => find.byKey(ValueKey('job-quote-keep-$id'));

String _total(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('job-quote-total'))).data!;

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('se apaga lo de después y se envía (${brightness.name})',
        (tester) async {
      final opened = await _open(tester, brightness: brightness);
      expect(find.text('Ajustar presupuesto'), findsOneWidget);
      expect(find.text('Camila · Trek Marlin 7 · PG-00901'), findsOneWidget);
      expect(find.text('¿Qué le podríamos bajar?'), findsOneWidget);
      expect(_total(tester), r'$37.000');
      expect(find.textContaining('Enviado v1'), findsOneWidget);
      expect(find.text('Sí, apruebo'), findsOneWidget);
      // Una limpieza más larga no son tres.
      expect(find.textContaining('×'), findsNothing);

      await tester.tap(_toggle('cadena'));
      await tester.pump();
      expect(_total(tester), r'$21.000');
      expect(
          find.text(r'antes $37.000 · $16.000 para después'), findsOneWidget);
      expect(find.text('Para después'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('job-quote-message')))
            .data,
        contains(r'Total: $21.000'),
      );

      await tester.tap(find.text(r'Enviar por $21.000'));
      await tester.pumpAndSettle();
      expect(opened.service.applied.single.then, 'send');
      expect(opened.service.applied.single.out, [
        {'id': 'cadena'},
      ]);
      expect(opened.closed.single!.total, 21000);
      expect(find.text('Ajustar presupuesto'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(1200, 860), Size(390, 844)]) {
    testWidgets('un toque deja sólo lo esencial, a ${size.width}',
        (tester) async {
      const kinds = ['essential', 'recommended', 'complete'];
      final opened = await _open(tester,
          size: size,
          json: jobQuoteAdjustJson(lines: [
            for (final (index, line) in jobQuoteAdjustLines.indexed)
              {...line, 'kind': kinds[index]},
          ]));
      expect(find.text(r'$6.000'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('quote-kind-essential')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_total(tester), r'$6.000');
      expect(find.text('Para después'), findsNWidgets(2));

      // De ahí se vuelve a agregar lo que quiera.
      await tester.ensureVisible(_toggle('cadena'));
      await tester.pumpAndSettle();
      await tester.tap(_toggle('cadena'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_total(tester), r'$22.000');
      await tester.tap(find.text(r'Enviar por $22.000'));
      await tester.pumpAndSettle();
      expect(opened.service.applied.single.out, [
        {'id': 'limpieza'},
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(1200, 860), Size(390, 844)]) {
    testWidgets('se escribe el tope y se arma solo, a ${size.width}',
        (tester) async {
      const kinds = ['essential', 'recommended', 'complete'];
      final opened = await _open(tester,
          size: size,
          json: jobQuoteAdjustJson(lines: [
            for (final (index, line) in jobQuoteAdjustLines.indexed)
              {...line, 'kind': kinds[index], 'place': index + 1},
          ]));
      final cap = find.byKey(const ValueKey('quote-cap'));
      String written() => tester.widget<TextField>(cap).controller!.text;
      await tester.enterText(cap, '25000');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(written(), r'$25.000');
      expect(_total(tester), r'$22.000');

      // Corregirlo no borra lo escrito ni mueve el presupuesto.
      await tester.enterText(cap, '250');
      await tester.pumpAndSettle();
      expect(written(), r'$250');
      expect(_total(tester), r'$22.000');
      await tester.enterText(cap, '9000');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_total(tester), r'$6.000');

      // Mover una línea o elegir otro ya no es ese tope.
      await tester.ensureVisible(_toggle('limpieza'));
      await tester.pumpAndSettle();
      await tester.tap(_toggle('limpieza'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_total(tester), r'$21.000');
      await tester.ensureVisible(cap);
      expect(written(), '');
      await tester.enterText(cap, '25000');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quote-kind-complete')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(written(), '');
      expect(_total(tester), r'$37.000');
      expect(opened.service.applied, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('de lo que viene de a dos se deja un lado', (tester) async {
    final opened = await _open(tester);
    await tester.tap(find.byKey(const ValueKey('job-quote-side-patines')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sólo atrás'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(_total(tester), r'$34.000');
    expect(find.text('Sólo atrás'), findsOneWidget);
    // El motivo es el del lado que queda.
    expect(find.text('Frena poco'), findsOneWidget);
    expect(find.text('Gastados'), findsNothing);
    await tester.tap(find.text(r'Enviar por $34.000'));
    await tester.pumpAndSettle();
    expect(opened.service.applied.single.out, [
      {'id': 'patines', 'side': 'front'},
    ]);
  });

  // La letra de prueba es ancha: chica cabe en un renglón, normal baja.
  for (final (scale, sameLine) in const [(0.5, true), (1.0, false)]) {
    testWidgets(
        'el punto separa dos datos del mismo renglón y no cuelga '
        '(letra × $scale)', (tester) async {
      await _open(tester, textScale: scale);
      final side = find.byKey(const ValueKey('job-quote-side-patines'));
      final line = find.ancestor(of: side, matching: find.byType(Wrap)).first;
      expect(tester.getTopLeft(side).dx > tester.getTopLeft(line).dx, sameLine);
      expect(line, sameLine ? (paints..circle()) : isNot(paints..circle()));
    });
  }

  for (final size in const [Size(1200, 860), Size(390, 844)]) {
    testWidgets('se cambia la marca de un repuesto, a ${size.width}',
        (tester) async {
      final opened = await _open(tester,
          size: size,
          json: jobQuoteAdjustJson(lines: jobQuoteAdjustLinesWithParts));
      expect(find.text('Adelante y atrás · Saiguan'), findsOneWidget);
      expect(find.text('KMC'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('job-quote-side-patines')));
      await tester.pumpAndSettle();
      // Lo que costaría la línea, que son dos, y cuántos quedan.
      expect(find.text('Quedan 5'), findsOneWidget);
      expect(find.text('Queda 1 · Patin 70mm'), findsOneWidget);
      final option =
          find.byKey(const ValueKey('job-quote-part-patines-taiwan'));
      expect(find.descendant(of: option, matching: find.text(r'$7.000')),
          findsOneWidget);
      expect(tester.getSize(option).height, greaterThanOrEqualTo(48));
      await tester.tap(option);
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(find.text('Adelante y atrás · Taiwan'), findsOneWidget);
      expect(_total(tester), r'$38.000');
      // Sin nada para después no se dice «$0 para después».
      expect(find.text(r'antes $37.000'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('job-quote-side-cadena')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('job-quote-part-cadena-z8')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_total(tester), r'$35.600');

      // El que traía, de vuelta.
      await tester.tap(find.byKey(const ValueKey('job-quote-side-patines')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey('job-quote-part-patines-same')));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(find.text('Adelante y atrás · Saiguan'), findsOneWidget);
      await tester.tap(find.text(r'Enviar por $34.600'));
      await tester.pumpAndSettle();
      expect(opened.service.applied.single.out, [
        {'id': 'cadena', 'to': 'z8'},
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sacar los frenos no se frena: se ve', (tester) async {
    await _open(tester);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    await tester.tap(_toggle('cadena'));
    await tester.pump();
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    await tester.tap(_toggle('patines'));
    await tester.pump();
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text(r'Enviar por $15.000'), findsOneWidget);
    // Con todo apagado no queda nada que enviar.
    await tester.tap(_toggle('limpieza'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('job-quote-send')));
    await tester.tap(find.byKey(const ValueKey('job-quote-approved')));
    await tester.pumpAndSettle();
    expect(find.text('En persona'), findsNothing);
    expect(find.text('Ajustar presupuesto'), findsOneWidget);
  });

  testWidgets('ya aprobó: cómo, en el mismo paso', (tester) async {
    final opened = await _open(tester);
    await tester.tap(_toggle('cadena'));
    await tester.pump();
    await tester.tap(find.text('Ya aprobó'));
    await tester.pumpAndSettle();
    for (final way in const [
      'En persona',
      'Por teléfono',
      'Por WhatsApp',
      'Autoriza el taller',
      'Guardar sin enviar',
    ]) {
      expect(find.text(way), findsOneWidget);
    }
    await tester.tap(find.text('En persona'));
    await tester.pumpAndSettle();
    expect(opened.service.applied.single.then, 'approve');
    expect(opened.service.applied.single.channel, 'in_person');
    expect(opened.closed.single!.then, JobQuoteThen.approve);
  });

  testWidgets('guardar sin enviar, sólo si hay algo que guardar',
      (tester) async {
    final opened = await _open(tester);
    Future<void> save() async {
      await tester.tap(find.text('Ya aprobó'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar sin enviar'));
      await tester.pumpAndSettle();
    }

    await save();
    expect(opened.service.applied, isEmpty);
    await tester.tap(find.text('Ya aprobó'));
    await tester.pumpAndSettle();
    await tester.tap(_toggle('cadena'));
    await tester.pump();
    await save();
    expect(opened.service.applied.single.then, 'save');
  });

  testWidgets('abre con lo que propuso Claude, y se vuelve de un toque',
      (tester) async {
    final opened =
        await _open(tester, json: jobQuoteAdjustJson(leaves: ['cadena']));
    expect(find.text('Propuesta de Claude'), findsOneWidget);
    expect(find.text('Sin cadena'), findsOneWidget,
        reason: 'lo apagado puede quedar más abajo de lo que se ve');
    // El texto del botón calza con los interruptores de abajo.
    expect(
      tester.getRect(find.text('Dejar todo')).right,
      moreOrLessEquals(tester.getRect(_toggle('cadena')).right, epsilon: 2),
    );
    expect(tester.widget<Switch>(_toggle('cadena')).value, isFalse);
    expect(_total(tester), r'$21.000');
    expect(find.text(r'Enviar por $21.000'), findsOneWidget);
    await tester.tap(find.text('Dejar todo'));
    await tester.pumpAndSettle();
    expect(_total(tester), r'$37.000');
    expect(tester.widget<Switch>(_toggle('cadena')).value, isTrue);
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(_total(tester), r'$21.000');
    await tester.tap(find.byKey(const ValueKey('job-quote-send')));
    await tester.pumpAndSettle();
    expect(opened.service.applied.single.out, [
      {'id': 'cadena'},
    ]);
  });

  for (final size in const [Size(1200, 860), Size(390, 844)]) {
    testWidgets(
        'si ya aprobó lo demás, primero va anotarlo (${size.width.round()})',
        (tester) async {
      await _open(
        tester,
        json: jobQuoteAdjustJson(leaves: ['cadena'], agreed: true),
        size: size,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Claude: aprobó lo demás'), findsOneWidget);
      final approved = find.byKey(const ValueKey('job-quote-approved'));
      final send = find.byKey(const ValueKey('job-quote-send'));
      expect(
          tester.widget<VbButton>(approved).variant, VbButtonVariant.primary);
      expect(tester.widget<VbButton>(send).variant, VbButtonVariant.secondary);
      if (size.width > 700) {
        expect(tester.getRect(approved).left,
            greaterThan(tester.getRect(send).right));
      } else {
        expect(tester.getRect(send).top,
            greaterThan(tester.getRect(approved).bottom - 1));
      }
    });
  }

  testWidgets('sin mensajes hace más de un día va el PDF', (tester) async {
    await _open(tester, json: jobQuoteAdjustJson(via: 'pdf')..['said'] = []);
    expect(find.text('Más de 24 horas sin mensajes'), findsOneWidget);
    expect(find.text('Presupuesto PG-00901'), findsOneWidget);
    expect(find.text('Revisar y aprobar'), findsOneWidget);
    expect(find.text('Sí, apruebo'), findsNothing);
    await tester.tap(_toggle('cadena'));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text(r'PDF · $21.000'), findsOneWidget);
  });

  testWidgets('sin celular se anota el sí, y dice por qué no se envía',
      (tester) async {
    await _open(
      tester,
      json: jobQuoteAdjustJson(via: null)
        ..['refusal'] = {
          'message': 'El cliente no tiene un celular válido para WhatsApp.',
        },
    );
    expect(find.byKey(const ValueKey('job-quote-send')), findsNothing);
    expect(find.textContaining('celular válido'), findsOneWidget);
    await tester.tap(find.text('Ya aprobó'));
    await tester.pumpAndSettle();
    expect(find.text('Por teléfono'), findsOneWidget);
  });

  testWidgets('lo que no salió se dice y la hoja sigue abierta',
      (tester) async {
    final opened = await _open(tester);
    opened.service.answers = [
      const JobQuoteAdjustResult(
        ok: false,
        reason: 'send_failed',
        message: 'WhatsApp no aceptó el envío. Inténtalo de nuevo.',
      ),
    ];
    await tester.tap(_toggle('cadena'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('job-quote-send')));
    await tester.pumpAndSettle();
    expect(find.text('WhatsApp no aceptó el envío. Inténtalo de nuevo.'),
        findsOneWidget);
    expect(_total(tester), r'$21.000');
    expect(opened.closed, isEmpty);
  });

  testWidgets('el descuento se ve y se resta', (tester) async {
    await _open(tester, json: jobQuoteAdjustJson()..['discount'] = 2000);
    expect(find.text('Descuento'), findsOneWidget);
    expect(find.text(r'−$2.000'), findsOneWidget);
    expect(_total(tester), r'$35.000');
  });

  testWidgets('uno ya aprobado sólo dice eso', (tester) async {
    await _open(tester, json: {
      'ok': false,
      'reason': 'quote_approved',
      'message': 'El presupuesto ya está aprobado.',
    });
    expect(find.text('El presupuesto ya está aprobado.'), findsOneWidget);
    expect(find.byKey(const ValueKey('job-quote-send')), findsNothing);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Ajustar presupuesto'), findsNothing);
  });

  testWidgets('Escape la cierra sin cambiar nada', (tester) async {
    final opened = await _open(tester);
    await tester.tap(_toggle('cadena'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Ajustar presupuesto'), findsNothing);
    expect(opened.closed, [null]);
    expect(opened.service.applied, isEmpty);
  });

  for (final scale in const [1.0, 1.4]) {
    testWidgets('en el teléfono, con el pie fijo (letra × $scale)',
        (tester) async {
      final opened =
          await _open(tester, size: const Size(390, 844), textScale: scale);
      expect(tester.takeException(), isNull);
      final send = tester.getRect(find.byKey(const ValueKey('job-quote-send')));
      final approved =
          tester.getRect(find.byKey(const ValueKey('job-quote-approved')));
      expect(send.width, approved.width);
      expect(send.height, greaterThanOrEqualTo(48));
      expect(approved.top, greaterThan(send.bottom - 1));
      // Con el dedo, el texto de una línea de a dos abre sus lados en vez de
      // apagarla.
      await tester.tap(find.text('Patines de freno'));
      await tester.pumpAndSettle();
      expect(_total(tester), r'$37.000');
      await tester.tap(find.text('Sólo adelante'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_total(tester), r'$34.000');
      // Y el de una sola cosa la apaga.
      await tester.tap(find.text('Cadena'));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(_total(tester), r'$18.000');
      await tester.scrollUntilVisible(find.text('Tengo una consulta'), 200);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('job-quote-send')));
      await tester.pumpAndSettle();
      expect(opened.service.applied.single.out, [
        {'id': 'cadena'},
        {'id': 'patines', 'side': 'rear'},
      ]);
    });
  }

  testWidgets('lo que se dice al cerrar', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showJobQuoteAdjustedSnackBar(
              ScaffoldMessenger.maybeOf(context),
              const JobQuoteAdjustResult(
                ok: true,
                then: JobQuoteThen.send,
                total: 21000,
                laterTotal: 16000,
              ),
              jobNumber: 'PG-00901',
            ),
            child: const Text('decir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('decir'));
    await tester.pump();
    expect(
      find.text(r'PG-00901 · Presupuesto enviado · $21.000 · '
          r'$16.000 para después'),
      findsOneWidget,
    );
  });
}
