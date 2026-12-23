// «Del mesón al celular», lo que se ve en el celular. Va aparte del computador
// porque el tema se arma una vez, con la letra de la primera plataforma.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/models/quick_review_sheet.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_guided_camera_page.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/phone_intake_page.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/quick_review_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_close_up.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_framing_eye.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_wheels.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/settings/pages/phone_link_accept_page.dart';
import 'package:vinabike_erp/modules/settings/widgets/open_alone_switch.dart';
import 'package:vinabike_erp/shared/services/device_identity.dart';
import 'package:vinabike_erp/shared/services/phone_links.dart';

import '../../support/fake_bike_intake.dart';
import '../../support/fake_phone_handoff.dart';
import '../../support/fake_phone_links.dart';
import '../../support/frame_capture.dart';
import '../../support/guide_screens.dart';
import '../../support/still_bike_camera.dart';
import 'historia.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('vincular el celular', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    DeviceIdentity.forget();
    final links = FakePhoneLinks();
    SupabasePhoneLinks.debugGateway = links;
    OpenAlonePermission.shared = _Allowed();
    addTearDown(() {
      SupabasePhoneLinks.debugGateway = null;
      OpenAlonePermission.shared = const OpenAlonePermission();
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.vinabike.erp/android_update'),
        (call) async =>
            call.method == 'getDeviceName' ? 'Galaxy S23 Ultra' : null);
    await links.offer('mac', 'iMac del taller');
    sizeTo(tester, const Size(412, 892));
    await tester.pumpWidget(app(const PhoneLinkAcceptPage(linkId: 'codigo-1')));
    await tester.pumpAndSettle();
    await guide.screen(tester, 'aceptar-vinculo', phone: true);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('la cámara dice qué hacer', (tester) async {
    sizeTo(tester, const Size(844, 390));
    final wide = await guidePhoto(tester, 'bici-camara.jpg');
    final photo = (await tester.runAsync(() async =>
        (await (await ui.instantiateImageCodec(wide)).getNextFrame()).image))!;
    final camera = StillBikeCamera(photo, tall: 3 / 4)..still = wide;
    const pair =
        WheelPair((x: .222, y: .522, r: .181), (x: .778, y: .522, r: .181), 4);
    await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<BikeCapture>(
                    builder: (_) => BikeGuidedCameraPage(
                        camera: camera,
                        eye: InlineFramingEye(),
                        look: (shot, jpeg) async =>
                            jpeg == null ? null : PartView.other,
                        wheelsIn: (Uint8List _) async => pair))),
            child: const Text('Abrir')))));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    var now = Duration.zero;
    Future<void> aim(double x, double y, double width, int frames) async {
      final w = photo.width.toDouble(), h = photo.height.toDouble();
      camera.look(Rect.fromCenter(
          center: Offset(x * w, y * h),
          width: width * w,
          height: width * w * .75));
      final frame = (await tester.runAsync(camera.luma))!;
      for (var i = 0; i < frames; i++) {
        now += const Duration(milliseconds: 100);
        camera.onFrame?.call(frame, now);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await aim(.5, .5, 1, 4);
    await guide.screen(tester, 'c-camara-bici', phone: true);
    await aim(.5, .5, 1, 10);
    await aim(.232, .745, .25, 12);
    await guide.screen(tester, 'c-camara-cambio', phone: true);
  });

  testWidgets('la ficha escrita sola', (tester) async {
    sizeTo(tester, const Size(390, 844));
    final photo = await guidePhoto(tester, 'bici.jpg');
    final server = FakePhoneHandoffs();
    final photos = FakeBikeIntake()..answer = (_) => readFromPhotos();
    final desk = PhoneHandoffSession(gateway: server);
    await desk.send(server.phones.first, bikeId: 'bici', canReview: true);
    await tester.pumpWidget(app(PhoneIntakePage(
        handoffId: desk.current!.id,
        includeWorkspaceShell: false,
        phone: PhoneHandoffSession(gateway: server),
        intake: BikeIntakeSession(gateway: photos, prepare: plainPhotos),
        camera: (_) async => BikeCapture.single(photo))));
    await tester.pumpAndSettle();
    await tester.runAsync(() => precacheImage(
        MemoryImage(photo), tester.element(find.byType(Scaffold).first)));
    await tester.pump(const Duration(milliseconds: 400));
    await guide.screen(tester, 'c-celular-lleno', phone: true);
    // La página cierra lo suyo; el del computador es de la prueba.
    await tester.pumpWidget(const SizedBox());
    desk.dispose();
  });

  testWidgets('diagnóstico rápido y su presupuesto', (tester) async {
    sizeTo(tester, const Size(390, 844));
    // La imagen de la bici llega por la red: sólo hace falta para la captura.
    HttpServer? images;
    if (frameCaptureDir != null) {
      final clean = await guidePhoto(tester, 'bici-catalogo.jpg');
      images = await tester.runAsync(() => HttpServer.bind('127.0.0.1', 0));
      images!.listen((request) => request.response
        ..headers.contentType = ContentType('image', 'jpeg')
        // Sin esto la conexión guardada deja un reloj andando en la prueba.
        ..persistentConnection = false
        ..add(clean)
        ..close());
      final before = HttpOverrides.current;
      HttpOverrides.global = _Loopback();
      addTearDown(() async {
        HttpOverrides.global = before;
        await images!.close(force: true);
      });
    }
    Finder by(String key) => find.byKey(ValueKey('quick-$key'));
    Future<void> tap(String key) async {
      await tester.ensureVisible(by(key));
      await tester.tap(by(key));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    Future<void> open(String part, String key) async {
      if (by(key).evaluate().isNotEmpty) return;
      await tester.ensureVisible(find.text(part).last);
      await tester.tap(find.text(part).last);
      await tester.pumpAndSettle();
    }

    final store = _Reviews(images == null
        ? null
        : 'http://127.0.0.1:${images.port}/bici-catalogo.jpg');
    await tester.pumpWidget(app(QuickReviewPage(
        jobBikeId: 'jb', store: store, includeWorkspaceShell: false)));
    await tester.pumpAndSettle();
    if (images != null) {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump();
      }
    }
    await tap('answer-drive--dry');
    await tap('answer-brake-front-clear');
    await tap('answer-brake-rear-low_power');
    Scrollable.of(tester.element(by('answer-brake-rear-low_power')))
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    await guide.screen(tester, 'c-revision-celular', phone: true);
    await open('Ruedas', 'answer-wheel-both-ok');
    await tap('answer-wheel-both-ok');
    await open('Neumáticos', 'answer-tire-both-ok');
    await tap('answer-tire-both-ok');
    await Scrollable.ensureVisible(
        find.byKey(const ValueKey('quote-kind-essential')).evaluate().first,
        alignment: .52);
    await tester.pumpAndSettle();
    await guide.screen(tester, 'c-tres-celular', phone: true);
    final pass = find.textContaining('Pasar al presupuesto');
    await tester.ensureVisible(pass.first);
    await tester.pumpAndSettle();
    await tester.tap(pass.first);
    await tester.pumpAndSettle();
    await guide.screen(tester, 'c-presupuesto-celular', phone: true);
  });
}

class _Loopback extends HttpOverrides {}

class _Allowed extends OpenAlonePermission {
  @override
  Future<bool> granted() async => true;
}

/// El diagnóstico de Camila: la transmisión seca y el freno de atrás que frena
/// poco, con los tres presupuestos que dio la base (`quick_review_to_quote_v1`,
/// 2026-12-23) y los precios de ese día.
class _Reviews implements QuickReviewStore {
  _Reviews(this.imageUrl);
  final String? imageUrl;
  final _quotes =
      guideAnswer(folder, 'tres-presupuestos') as Map<String, dynamic>;
  QuickReviewSheet _saved = QuickReviewSheet({});
  bool _linked = false;
  String _kind = 'recommended';

  @override
  Future<QuickReviewData> read(String jobBikeId) async {
    final base = _quotes[_kind] as Map<String, dynamic>;
    final found = {
      'brake:brakes:rear': _saved.marks('brake', 'rear').contains('low_power'),
      'dirt:cleaning:none': _saved.marks('drive').contains('dry'),
    };
    return QuickReviewData({
      ...base,
      'job_id': 'trabajo',
      'job_bike_id': jobBikeId,
      'bike_id': 'bici',
      'bike_name': 'Specialized Carve Comp 29',
      'bike': {
        'id': 'bici',
        'tenant_id': '',
        'customer_id': 'c',
        'bike_type': 'mountain_hardtail',
        if (imageUrl != null) 'image_url': imageUrl,
      },
      'request': complaint,
      'progress': {
        'kind': 'routine',
        'parts': [
          for (final part in ['drive', 'brake', 'wheel', 'tire']) {'key': part}
        ]
      },
      'diagnosis_sheet_data': _saved.json,
      'status': _linked ? 'draft' : 'preview',
      'linked': _linked,
      'arrived_at': DateTime.now().toUtc().toIso8601String(),
      'items': [
        for (final item in base['items'] as List)
          if (found[item['slot']] ?? false) item
      ],
      'kinds':
          found.values.every((marked) => marked) ? base['kinds'] : const [],
      'covered': const <String>[],
      'removed': const <String>[],
      'lines': {
        if (_linked)
          for (final slot in found.keys) slot: slot
      },
    });
  }

  @override
  Future<Map<String, dynamic>> save(String key, QuickReviewData seen,
      QuickReviewSheet sheet, DateTime editedAt) async {
    _saved = sheet;
    return {'diagnosis_sheet_data': sheet.json};
  }

  @override
  Future<QuickReviewData> quote(QuickReviewData seen,
      {String? remove,
      String? restore,
      Map<String, String?>? choose,
      String? kind}) async {
    _linked = true;
    _kind = kind ?? _kind;
    return read(seen.jobBikeId);
  }

  @override
  Future<void> backUp(String key, QuickReviewData seen,
      {required (QuickReviewSheet, DateTime) sent,
      required QuickReviewSheet sheet}) async {}
  @override
  Future<ReviewParts> parts(
          QuickReviewData seen, ReviewProposalItem item) async =>
      ReviewParts.fromJson(const {'options': []});
  @override
  Future<void> sayDrivetrain(QuickReviewData seen, String config) async {}
}
