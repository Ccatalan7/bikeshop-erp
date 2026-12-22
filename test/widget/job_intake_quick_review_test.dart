import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_intake_quick_review.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/services/phone_links.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/phone_link_dialog.dart';
import 'package:vinabike_erp/shared/widgets/vb_button.dart';

import '../support/fake_phone_handoff.dart';
import '../support/fake_phone_links.dart';
import '../support/frame_capture.dart';

QuickReviewTask _task(
  String bike, {
  String job = 'alta',
  int missing = 2,
  int total = 6,
}) =>
    QuickReviewTask(
      jobId: job,
      jobBikeId: 'bici-$bike',
      bikeName: bike,
      arrivedAt: DateTime.utc(2026, 12, 20),
      missing: missing,
      total: total,
    );

Future<BuildContext> _intake(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  double width = 1024,
}) async {
  tester.view
    ..physicalSize = Size(width, 720)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: const Scaffold(body: Text('Recibido')),
  ));
  return tester.element(find.text('Recibido'));
}

void main() {
  setUpAll(prepareFrameCapture);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('en el celular', () {
    late FakePhoneHandoffs server;
    late PhoneHandoffSession phone;
    late Future<void> step;
    final opened = <String>[];
    setUp(() {
      server = FakePhoneHandoffs();
      opened.clear();
    });

    Future<void> offer(WidgetTester tester, List<QuickReviewTask> tasks,
        {Brightness brightness = Brightness.light}) async {
      final context = await _intake(tester, brightness: brightness);
      phone = PhoneHandoffSession(gateway: server);
      // Como el formulario del trabajo: termina el paso y nadie sigue preguntando.
      step = offerIntakeQuickReview(
        context,
        jobId: 'alta',
        pendingForJob: (_) async => tasks,
        open: (_, id) async => opened.add(id),
        phone: phone,
      ).whenComplete(phone.dispose);
      await tester.pumpAndSettle();
    }

    Finder button(String bike) =>
        find.byKey(ValueKey('intake-review-phone-bici-$bike'));

    Future<void> closeSent(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('phone-sent-close')));
      await tester.pumpAndSettle();
    }

    testWidgets('con uno solo, un toque: suena y aquí no se abre nada',
        (tester) async {
      server.phones = [server.phones.first];
      await offer(tester, [_task('Bianchi')]);
      await captureFrame('diagnostico-un-celular');
      await tester.tap(button('Bianchi'));
      await tester.pumpAndSettle();
      expect(server.sentTo, ['yo']);
      final sent = server.rows.values.single;
      expect(sent.jobBikeId, 'bici-Bianchi');
      expect(sent.isReview, isTrue);
      expect(find.text('Notificación enviada'), findsOneWidget);
      expect(find.text('Galaxy S23'), findsOneWidget);
      // Allá lo abrieron: el cuadro se cierra solo y aquí no queda nada.
      await server.move(sent.id, 'open');
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await step;
      expect(find.byType(Dialog), findsNothing);
      expect(opened, isEmpty);
    });

    testWidgets('si el único es el de quien vive afuera, hay que elegirlo',
        (tester) async {
      server.phones = const [
        PhoneTarget(userId: 'afuera', name: 'Claudia', mine: false, away: true)
      ];
      await offer(tester, [_task('Bianchi')]);
      await tester.tap(button('Bianchi'));
      await tester.pumpAndSettle();
      expect(server.sentTo, isEmpty, reason: 'un toque no lo hace sonar');
      await tester.tap(find.text('Celular de Claudia'));
      await tester.pumpAndSettle();
      expect(server.sentTo, ['afuera']);
      await closeSent(tester);
      await step;
    });

    testWidgets('con varios se elige, y la otra bici sigue pendiente',
        (tester) async {
      await offer(
          tester, [_task('Specialized Rockhopper Comp 29'), _task('Bianchi')],
          brightness: Brightness.dark);
      final buttons = [
        for (final element in find.byType(VbButton).evaluate())
          if ((element.widget as VbButton).variant != VbButtonVariant.text)
            element.size!
      ];
      expect({for (final size in buttons) size.width}, hasLength(1),
          reason: 'todos los botones del mismo ancho');
      await tester.tap(button('Bianchi'));
      await tester.pumpAndSettle();
      await captureFrame('diagnostico-varios-celulares');
      await tester.tap(find.text('Celular de Braulio'));
      await tester.pumpAndSettle();
      expect(server.sentTo, ['otro']);
      await closeSent(tester);
      expect(find.text('Bianchi'), findsNothing);
      expect(find.text('Specialized Rockhopper Comp 29'), findsOneWidget);
      await tester.tap(find.text('Hacer ahora'));
      await tester.pumpAndSettle();
      await step;
      expect(opened, ['bici-Specialized Rockhopper Comp 29']);
    });

    testWidgets('si no salió lo dice, y se puede hacer aquí', (tester) async {
      server
        ..phones = [server.phones.first]
        ..failure = StateError('sin red');
      await offer(tester, [_task('Bianchi')]);
      await tester.tap(button('Bianchi'));
      await tester.pumpAndSettle();
      expect(find.text('No se pudo enviar'), findsOneWidget);
      await closeSent(tester);
      expect(find.text('Bianchi'), findsOneWidget,
          reason: 'no salió: se ofrece otra vez');
      await tester.tap(button('Bianchi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seguir aquí'));
      await tester.pumpAndSettle();
      await step;
      expect(opened, ['bici-Bianchi']);
    });

    testWidgets('sin ninguno lo vincula ahí mismo, y sigue en él',
        (tester) async {
      final links = FakePhoneLinks();
      SupabasePhoneLinks.debugGateway = links;
      addTearDown(() => SupabasePhoneLinks.debugGateway = null);
      server.phones = const [];
      await offer(tester, [_task('Bianchi')]);
      await tester.tap(button('Bianchi'));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneLinkDialog), findsOneWidget);

      server.phones = [PhoneTarget.linked(links.known('codigo-1'))!];
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(server.sentTo, ['codigo-1']);
      expect(server.rows.values.single.jobBikeId, 'bici-Bianchi');
      expect(find.byType(PhoneLinkDialog), findsNothing);
      await closeSent(tester);
      await step;
      expect(opened, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('si no se supo de los celulares, sólo se hace aquí',
        (tester) async {
      server.blind = true;
      await offer(tester, [_task('Bianchi')]);
      expect(find.text('En el celular'), findsNothing);
      expect(find.text('Hacer ahora'), findsOneWidget);
      await tester.tap(find.text('Saltar'));
      await tester.pumpAndSettle();
      await step;
      expect(opened, isEmpty);
    });
  });

  for (final (width, desk) in [(1440.0, true), (390.0, false)]) {
    testWidgets('a $width px la bici queda junto a su botón', (tester) async {
      final context = await _intake(tester, width: width);
      final step = offerIntakeQuickReview(
        context,
        jobId: 'alta',
        pendingForJob: (_) async => [_task('Bianchi')],
        open: (_, __) async {},
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), desk ? findsOneWidget : findsNothing);
      expect(find.byType(BottomSheet), desk ? findsNothing : findsOneWidget);
      expect(find.text('Trabajo recibido'), findsOneWidget);
      final now = find.byKey(const ValueKey('intake-review-bici-Bianchi'));
      expect(
          tester.getTopRight(now).dx -
              tester.getTopLeft(find.text('Bianchi')).dx,
          lessThan(480));
      await tester.tap(find.text('Saltar'));
      await tester.pumpAndSettle();
      await step;
    });
  }

  testWidgets('sin tarea en la base, el pedido directo pasa de largo',
      (tester) async {
    final context = await _intake(tester);
    for (final tasks in [
      <QuickReviewTask>[],
      [_task('Bianchi', job: 'otra'), _task('Scott Aspect', missing: 0)],
    ]) {
      final opened = <String>[];
      final step = offerIntakeQuickReview(
        context,
        jobId: 'alta',
        pendingForJob: (_) async => tasks,
        open: (_, id) async => opened.add(id),
      );
      await tester.pumpAndSettle();
      expect(find.text('Diagnóstico rápido'), findsNothing);
      expect(opened, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Recibido'), findsOneWidget);
      await step;
    }
  });

  testWidgets('Saltar mantiene la rutina pendiente en Hoy, sin escribir',
      (tester) async {
    final context =
        await _intake(tester, width: 360, brightness: Brightness.dark);
    final today = [_task('Marlin 4', missing: 3, total: 3)];
    var reads = 0;
    final step = offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (jobId) async {
        expect(jobId, 'alta');
        reads++;
        return today;
      },
      open: (_, __) async => today.clear(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Diagnóstico rápido'), findsOneWidget);
    expect(find.text('Marlin 4'), findsOneWidget);
    expect(find.text('Faltan 3 de 3'), findsOneWidget);
    for (final button in find.byType(VbButton).evaluate()) {
      expect(button.size!.height, greaterThanOrEqualTo(48));
    }
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    await step;
    expect(reads, 1);
    expect(today.single.missing, 3);
    expect(find.text('Diagnóstico rápido'), findsNothing);
    expect(find.text('Recibido'), findsOneWidget);
  });

  testWidgets('un doble toque abre sólo la bici elegida de la recepción',
      (tester) async {
    final context = await _intake(tester);
    final opened = <String>[];
    final finished = Completer<void>();
    final step = offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (_) async => [
        _task('Bianchi', missing: 1, total: 2),
        _task('Scott Aspect'),
      ],
      open: (_, id) async {
        opened.add(id);
        await finished.future;
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Falta 1 de 2'), findsOneWidget);
    expect(find.text('Faltan 2 de 6'), findsOneWidget);
    final now = find.byKey(const ValueKey('intake-review-bici-Scott Aspect'));
    await tester.tap(now);
    await tester.tap(now, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(opened, ['bici-Scott Aspect']);
    finished.complete();
    await tester.pumpAndSettle();
    expect(find.text('Scott Aspect'), findsNothing);
    expect(find.text('Bianchi'), findsOneWidget);
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    await step;
    expect(opened, ['bici-Scott Aspect']);
  });

  testWidgets('un error de lectura mantiene el alta y no reenvía el comando',
      (tester) async {
    final context = await _intake(tester);
    var attempts = 0;
    final opened = <String>[];
    await offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (_) async {
        attempts++;
        throw StateError('sin conexión');
      },
      open: (_, id) async => opened.add(id),
    );
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(opened, isEmpty);
    expect(
        find.text('Trabajo recibido · Revisión no disponible'), findsOneWidget);
    expect(find.text('Recibido'), findsOneWidget);
  });

  testWidgets('sin aviso de otro taller si cambió la sesión al leer',
      (tester) async {
    final context = await _intake(tester);
    await offerIntakeQuickReview(
      context,
      jobId: 'alta',
      pendingForJob: (_) async => throw const AuthorityScopeChangedException(),
      open: (_, __) async => fail('La sesión ya terminó'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Diagnóstico rápido'), findsNothing);
  });
}
