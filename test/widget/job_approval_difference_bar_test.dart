import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_approval_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_approval_difference_bar.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_button.dart';

// B3.2: «Aprobado · Actual · +$X» arriba de las líneas, con el sí al cambio
// en un toque. Claro, oscuro y teléfono.
// B3.3: «Pedir aprobación» y «Notificar» abren un campo bajo la barra con el
// mensaje que lee el cliente (tablero «Pedir aprobación o notificar, desde la
// barra»).

const _context = JobChangeContext(
  greeting: 'Camila',
  item: 'Oxford Merak',
  approvedTotal: 28000,
  total: 40000,
  approvalTemplateReady: true,
  noticeTemplateReady: true,
);

VbButtonVariant _variantOf(WidgetTester tester, String label) => tester
    .widget<VbButton>(find.ancestor(
      of: find.text(label),
      matching: find.byType(VbButton),
    ))
    .variant;

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 900,
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  ));
}

void main() {
  test('sólo aparece cuando lo de hoy supera lo aprobado', () {
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: 28000, currentTotal: 40000),
      isTrue,
    );
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: 28000, currentTotal: 28000),
      isFalse,
    );
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: 28000, currentTotal: 24000),
      isFalse,
    );
    expect(
      JobApprovalDifferenceBar.shows(approvedTotal: null, currentTotal: 40000),
      isFalse,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'dice lo aprobado, lo de hoy y cuánto sube (${brightness.name})',
        (tester) async {
      JobApprovalChannel? chosen;
      await _pump(
        tester,
        JobApprovalDifferenceBar(
          approvedTotal: 28000,
          currentTotal: 40000,
          onRegister: (channel) => chosen = channel,
        ),
        brightness: brightness,
      );
      expect(
        find.bySemanticsLabel(r'Aprobado $28.000 · Actual $40.000 · +$12.000'),
        findsOneWidget,
      );
      await tester.tap(find.text('Registrar aprobación'));
      await tester.pumpAndSettle();
      expect(find.text('Por teléfono'), findsOneWidget);
      expect(find.text('No aceptó…'), findsNothing);
      await tester.tap(find.text('Por teléfono'));
      await tester.pumpAndSettle();
      expect(chosen, JobApprovalChannel.phone);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cabe en un teléfono, con el botón de 48', (tester) async {
    await _pump(
      tester,
      JobApprovalDifferenceBar(
        approvedTotal: 1280000,
        currentTotal: 1452990,
        onRegister: (_) {},
      ),
      width: 360,
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(VbButton)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      find.bySemanticsLabel(
        r'Aprobado $1.280.000 · Actual $1.452.990 · +$172.990',
      ),
      findsOneWidget,
    );
  });

  testWidgets('sin quien registre, no ofrece el menú', (tester) async {
    await _pump(
      tester,
      const JobApprovalDifferenceBar(approvedTotal: 28000, currentTotal: 40000),
    );
    expect(find.text('Registrar aprobación'), findsNothing);
  });

  testWidgets('pedir aprobación: el campo muestra el mensaje que sale',
      (tester) async {
    final sent = <(JobChangeKind, String, String)>[];
    await _pump(
      tester,
      SingleChildScrollView(
        child: JobApprovalDifferenceBar(
          approvedTotal: 28000,
          currentTotal: 40000,
          onRegister: (_) {},
          changeContext: _context,
          pendingLines: const [(name: 'Eje trasero', total: 12000)],
          onSendChange: (kind, text, key) async {
            sent.add((kind, text, key));
            return const JobChangeResult(ok: true);
          },
        ),
      ),
      width: 1100,
    );
    // Sin historia con el cliente, va lleno pedir el sí.
    expect(_variantOf(tester, 'Pedir aprobación'), VbButtonVariant.primary);
    expect(_variantOf(tester, 'Notificar'), VbButtonVariant.secondary);
    expect(
        _variantOf(tester, 'Registrar aprobación'), VbButtonVariant.secondary);

    await tester.tap(find.text('Pedir aprobación'));
    await tester.pumpAndSettle();
    expect(find.text('Qué se encontró'), findsOneWidget);
    expect(find.text(r'Eje trasero · $12.000'), findsOneWidget);
    expect(find.text('WhatsApp a Camila'), findsOneWidget);

    final send = find.byKey(const ValueKey('job-change-send'));
    expect(tester.widget<VbButton>(send).onPressed, isNull,
        reason: 'menos de 3 letras no se manda');

    await tester.enterText(find.byKey(const ValueKey('job-change-description')),
        '  el eje   trasero quebrado ');
    await tester.pump();
    expect(
      find.text(
        r'Hola Camila, durante el servicio de tu Oxford Merak encontramos el eje trasero quebrado. Este cambio tiene un valor de $12.000 y necesitamos tu confirmación antes de hacerlo.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sí, háganlo'), findsOneWidget);
    expect(find.text('No, gracias'), findsOneWidget);

    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(sent.single.$1, JobChangeKind.request);
    expect(sent.single.$2, 'el eje trasero quebrado');
    expect(find.text('Qué se encontró'), findsNothing,
        reason: 'salió: el campo se cierra');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'si no sale, dice por qué, deja el texto y reintenta con la misma clave',
      (tester) async {
    final keys = <String>[];
    var answer = const JobChangeResult(
      ok: false,
      reason: 'send_failed',
      message: 'WhatsApp no aceptó el envío.',
    );
    await _pump(
      tester,
      SingleChildScrollView(
        child: JobApprovalDifferenceBar(
          approvedTotal: 28000,
          currentTotal: 40000,
          onRegister: (_) {},
          changeContext: _context,
          onSendChange: (kind, text, key) async {
            keys.add(key);
            return answer;
          },
        ),
      ),
      width: 1100,
    );
    await tester.tap(find.text('Notificar'));
    await tester.pumpAndSettle();
    expect(find.text('Qué se hizo'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('job-change-description')),
        'cambiamos el eje trasero');
    await tester.pump();
    expect(
      find.text(
        r'Hola Camila, hicimos un cambio en el servicio de tu Oxford Merak y te lo contamos: cambiamos el eje trasero. Con esto, el total queda en $40.000. Si tienes alguna duda, lo conversamos por aquí.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('job-change-send')));
    await tester.pumpAndSettle();
    expect(find.text('WhatsApp no aceptó el envío.'), findsOneWidget);
    expect(find.text('cambiamos el eje trasero'), findsOneWidget,
        reason: 'un error recuperable no borra lo escrito');

    answer = const JobChangeResult(ok: true);
    await tester.tap(find.byKey(const ValueKey('job-change-send')));
    await tester.pumpAndSettle();
    expect(keys, hasLength(2));
    expect(keys.first, keys.last,
        reason: 'el mismo texto reintenta con la misma clave');
  });

  testWidgets('va lleno el último camino con el cliente', (tester) async {
    await _pump(
      tester,
      JobApprovalDifferenceBar(
        approvedTotal: 28000,
        currentTotal: 40000,
        onRegister: (_) {},
        changeContext: const JobChangeContext(
          greeting: 'Camila',
          item: 'Oxford Merak',
          approvedTotal: 28000,
          total: 40000,
          approvalTemplateReady: true,
          noticeTemplateReady: true,
          lastChoice: JobChangeChoice.notify,
        ),
        onSendChange: (_, __, ___) async => const JobChangeResult(ok: true),
      ),
      width: 1100,
    );
    expect(_variantOf(tester, 'Notificar'), VbButtonVariant.primary);
    expect(_variantOf(tester, 'Pedir aprobación'), VbButtonVariant.secondary);
  });

  testWidgets('sin celular, no se puede escribir y registrar va lleno',
      (tester) async {
    await _pump(
      tester,
      JobApprovalDifferenceBar(
        approvedTotal: 28000,
        currentTotal: 40000,
        onRegister: (_) {},
        changeContext: const JobChangeContext(
          greeting: 'Camila',
          item: 'Oxford Merak',
          approvedTotal: 28000,
          total: 40000,
          blockedReason: 'no_mobile',
          approvalTemplateReady: true,
          noticeTemplateReady: true,
          lastChoice: JobChangeChoice.request,
        ),
        onSendChange: (_, __, ___) async => const JobChangeResult(ok: true),
      ),
      width: 1100,
    );
    final request = tester
        .widget<VbButton>(find.byKey(const ValueKey('job-change-approval')));
    expect(request.onPressed, isNull);
    expect(
      tester
          .widget<Tooltip>(find
              .ancestor(
                of: find.byKey(const ValueKey('job-change-approval')),
                matching: find.byType(Tooltip),
              )
              .first)
          .message,
      'Cliente sin celular para WhatsApp.',
    );
    expect(_variantOf(tester, 'Registrar aprobación'), VbButtonVariant.primary);
  });

  testWidgets('el pedido sin respuesta se ve en la barra', (tester) async {
    final now = DateTime.now();
    await _pump(
      tester,
      JobApprovalDifferenceBar(
        approvedTotal: 28000,
        currentTotal: 40000,
        onRegister: (_) {},
        changeContext: JobChangeContext(
          greeting: 'Camila',
          item: 'Oxford Merak',
          approvedTotal: 28000,
          total: 40000,
          approvalTemplateReady: true,
          noticeTemplateReady: true,
          pendingRequestAt: DateTime(now.year, now.month, now.day, 10, 42),
        ),
        onSendChange: (_, __, ___) async => const JobChangeResult(ok: true),
      ),
      width: 1100,
    );
    expect(find.text('Pedido por WhatsApp · 10:42 · sin respuesta'),
        findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('el campo abierto cabe en un teléfono (${brightness.name})',
        (tester) async {
      await _pump(
        tester,
        SingleChildScrollView(
          child: JobApprovalDifferenceBar(
            approvedTotal: 1280000,
            currentTotal: 1452990,
            onRegister: (_) {},
            changeContext: const JobChangeContext(
              greeting: 'Camila',
              item: 'Oxford Merak',
              approvedTotal: 1280000,
              total: 1452990,
              approvalTemplateReady: true,
              noticeTemplateReady: true,
            ),
            pendingLines: const [
              (name: 'Horquilla RockShox Recon', total: 172990),
            ],
            onSendChange: (_, __, ___) async => const JobChangeResult(ok: true),
          ),
        ),
        width: 360,
        brightness: brightness,
      );
      await tester.tap(find.text('Pedir aprobación'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('job-change-description')),
          'la horquilla con el retén roto');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(const ValueKey('job-change-send'))).height,
        greaterThanOrEqualTo(48),
      );
    });
  }

  /// CHANGE_SHOTS=<dir> con --update-goldens escribe los cuadros en PNG para
  /// mirarlos (producción no tiene hoy un cambio por aprobar); nunca se
  /// comparan en CI.
  final shotsDir = Platform.environment['CHANGE_SHOTS'];
  if (shotsDir != null) {
    setUpAll(() async {
      final loader = FontLoader('Roboto');
      for (final asset in const <String>[
        'assets/fonts/Barlow-Regular.ttf',
        'assets/fonts/Barlow-Medium.ttf',
        'assets/fonts/Barlow-SemiBold.ttf',
      ]) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
      final icons =
          File('${Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk'}'
              '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (icons.existsSync()) {
        final bytes = icons.readAsBytesSync();
        await (FontLoader('MaterialIcons')
              ..addFont(Future.value(ByteData.view(bytes.buffer))))
            .load();
      }
    });
    for (final width in const [1100.0, 390.0]) {
      for (final brightness in Brightness.values) {
        final label = '${width.toInt()}-${brightness.name}';
        testWidgets('captura del campo abierto $label', (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.resolve(
              preset: AppearancePresets.all.first,
              brightness: brightness,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: JobApprovalDifferenceBar(
                  approvedTotal: 43000,
                  currentTotal: 55000,
                  onRegister: (_) {},
                  changeContext: const JobChangeContext(
                    greeting: 'Alvaro',
                    item: 'Scott Aspect 960',
                    approvedTotal: 43000,
                    total: 55000,
                    approvalTemplateReady: true,
                    noticeTemplateReady: true,
                  ),
                  pendingLines: const [(name: 'Eje trasero', total: 12000)],
                  onSendChange: (_, __, ___) async =>
                      const JobChangeResult(ok: true),
                ),
              ),
            ),
          ));
          await tester.tap(find.text('Pedir aprobación'));
          await tester.pumpAndSettle();
          await tester.enterText(
              find.byKey(const ValueKey('job-change-description')),
              'el eje trasero quebrado');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
                Uri.file('$shotsDir/cambio-pedir-aprobacion-$label.png')),
          );
        });
      }
    }
  }
}
