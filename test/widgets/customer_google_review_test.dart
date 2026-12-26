import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/crm/models/google_review.dart';
import 'package:vinabike_erp/modules/crm/services/google_reviews_service.dart';
import 'package:vinabike_erp/modules/crm/widgets/google_review_widgets.dart';
import 'package:vinabike_erp/modules/settings/services/google_review_request_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/real_fonts.dart';

/// Quién ya dejó su reseña en Google (dueño, 2026-12-26). Todo es inventado.
class _Reviews implements GoogleReviewsService {
  _Reviews([this.loose = const []]);

  List<GoogleReview> loose;
  final calls = <String>[];
  bool fail = false;

  @override
  Future<List<GoogleReview>> withoutCustomer({String? customerId}) async {
    calls.add('withoutCustomer $customerId');
    if (fail) throw StateError('sin conexión');
    return loose;
  }

  @override
  Future<void> setCustomer(String reviewId, String? customerId) async {
    calls.add('setCustomer $reviewId $customerId');
    if (fail) throw StateError('sin conexión');
  }

  @override
  Future<void> markLeft(String customerId, {required bool left}) async {
    calls.add('markLeft $customerId $left');
    if (fail) throw StateError('sin conexión');
  }

  @override
  Future<CustomerReviewState?> ofCustomer(String customerId) async => null;
}

GoogleReview _review(String id, {int stars = 5, String? comment, int? after}) =>
    GoogleReview(
      id: id,
      stars: stars,
      comment: comment,
      authorName: 'Persona $id',
      authorUrl: Uri.parse('https://www.google.com/maps/contrib/$id/reviews'),
      reviewedAt: DateTime(2026, 12, 8, 10, 54),
      minutesAfterRead: after,
    );

void main() {
  setUpAll(loadRealFonts);

  Future<List<bool>> open(
    WidgetTester tester,
    _Reviews service,
    CustomerReviewState state, {
    double width = 1280,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final answers = <bool>[];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.all.first, brightness: Brightness.light),
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(showCustomerReviewPanel(
                anchorContext: context,
                service: service,
                customerId: 'cliente',
                state: state,
              ).then(answers.add)),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('sin reseña: cuándo se le pidió y las que podrían ser suyas',
      (tester) async {
    final service = _Reviews([
      _review('a', after: 11),
      _review('b', stars: 4, comment: 'Buen taller,\n\nhay que ir temprano.'),
      _review('c'),
      _review('d'),
    ]);
    final answers = await open(
      tester,
      service,
      CustomerReviewState(askedAt: DateTime(2026, 12, 8, 10), askedRead: true),
    );
    expect(find.textContaining('Pedida el 08 dic'), findsOneWidget);
    expect(find.textContaining('leída'), findsOneWidget);
    expect(find.text('11 min después de leer el mensaje'), findsOneWidget);
    expect(find.text('«Buen taller, hay que ir temprano.»'), findsOneWidget);
    // Tres al principio; el resto, si se piden.
    expect(find.text('Persona d'), findsNothing);
    await tester.tap(find.text('Ver las 4'));
    await tester.pumpAndSettle();
    expect(find.text('Persona d'), findsOneWidget);

    await tester.tap(find.text('Es suya').first);
    await tester.pumpAndSettle();
    expect(service.calls, ['withoutCustomer cliente', 'setCustomer a cliente']);
    expect(answers, [true]);
    expect(find.text('Reseña en Google'), findsNothing);
  });

  testWidgets('una falla al guardar se dice y no cierra nada', (tester) async {
    final service = _Reviews([_review('a')]);
    final answers = await open(tester, service, const CustomerReviewState());
    expect(find.text('Sin pedir'), findsOneWidget);
    service.fail = true;
    await tester.tap(find.text('Marcar'));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó.'), findsOneWidget);
    expect(answers, isEmpty);
    service.fail = false;
    await tester.tap(find.text('Marcar'));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'markLeft cliente true');
    expect(answers, [true]);
  });

  testWidgets('si no se leen las reseñas, se puede reintentar', (tester) async {
    final service = _Reviews([_review('a')])..fail = true;
    await open(tester, service, const CustomerReviewState());
    expect(find.text('No se leyeron las reseñas.'), findsOneWidget);
    service.fail = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Persona a'), findsOneWidget);
  });

  testWidgets('con reseña: lo que escribió, cómo se supo y «No es suya»',
      (tester) async {
    final service = _Reviews();
    final answers = await open(
      tester,
      service,
      CustomerReviewState(
        askedAt: DateTime(2026, 12, 7, 19, 50),
        review: GoogleReview(
          id: 'r',
          stars: 5,
          comment: 'Muy buen taller.',
          authorName: 'Pau',
          reviewedAt: DateTime(2026, 12, 8),
          basis: 'asked',
        ),
      ),
      width: 412,
    );
    expect(find.text('«Muy buen taller.»'), findsOneWidget);
    expect(find.textContaining('Pau en Google · pedida el 07 dic'),
        findsOneWidget);
    expect(find.text('Ver en Google'), findsNothing, reason: 'sin enlace');
    expect(service.calls, isEmpty, reason: 'no busca otras');
    await tester.tap(find.text('No es suya'));
    await tester.pumpAndSettle();
    expect(service.calls, ['setCustomer r null']);
    expect(answers, [true]);
  });

  testWidgets('lo que anotó el equipo se puede quitar', (tester) async {
    final service = _Reviews();
    await open(
      tester,
      service,
      const CustomerReviewState(
          review: GoogleReview(id: 'p', basis: 'person', toldByTeam: true)),
    );
    expect(find.text('Ya la dejó · anotado por el equipo'), findsOneWidget);
    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    expect(service.calls, ['markLeft cliente false']);
  });

  test('el día se dice con la exactitud que se tiene', () {
    final today = DateTime(2026, 12, 26);
    GoogleReview at(DateTime at, GoogleReviewPrecision precision) =>
        GoogleReview(stars: 5, reviewedAt: at, precision: precision);
    expect(
      [
        at(DateTime(2026, 12, 17), GoogleReviewPrecision.time),
        at(DateTime(2025, 11, 3), GoogleReviewPrecision.time),
        at(DateTime(2026, 7, 12), GoogleReviewPrecision.month),
        at(DateTime(2024, 6, 27), GoogleReviewPrecision.year),
      ].map((review) => googleReviewDate(review, today: today)),
      ['17 dic', '03 nov 2025', 'jul 2026', '2024'],
    );
  });

  test('en el chat, a quien ya la dejó no se le ofrece pedirla', () {
    final today = DateTime(2026, 12, 26);
    String words(CustomerReviewState? state) {
      final (:title, :detail) = googleReviewRequestWords(state, today: today);
      return '$title / $detail';
    }

    expect(words(null),
        'Pedir reseña en Google / Solicita una reseña con enlace a Google Maps');
    expect(words(CustomerReviewState(askedAt: DateTime(2026, 12, 18))),
        'Pedir reseña en Google / Pedida el 18 dic');
    expect(
        words(CustomerReviewState(
            review: GoogleReview(stars: 1, reviewedAt: DateTime(2026, 12, 17)),
            askedAt: DateTime(2026, 12, 17))),
        'Ya dejó su reseña / 1 estrella · 17 dic');
    expect(
        words(const CustomerReviewState(
            review: GoogleReview(toldByTeam: true, basis: 'person'))),
        'Ya dejó su reseña / Anotado por el equipo');
  });

  test('lo que llega de la base', () {
    final state = CustomerReviewState.fromJson(const {
      'review': {
        'id': 'r',
        'source': 'google',
        'author_name': 'Pau',
        'author_url': 'https://www.google.com/maps/contrib/1/reviews',
        'stars': 4,
        'comment': '  ',
        'reviewed_at': '2026-07-12T15:00:00+00:00',
        'reviewed_precision': 'month',
        'basis': 'visit',
      },
      'asked_at': null,
      'asked_read': false,
    });
    expect(state.left, isTrue);
    expect(state.review!.comment, isNull);
    expect(state.review!.precision, GoogleReviewPrecision.month);
    expect(state.review!.toldByTeam, isFalse);
    expect(state.askedAt, isNull);
    expect(const CustomerReviewState().left, isFalse);
  });

  test('por qué no salió un pedido se dice en palabras del taller', () {
    expect(GoogleReviewRequestService.skipReasonLabel('already_reviewed'),
        'ya dejó su reseña');
    expect(GoogleReviewRequestService.skipReasonLabel('open_complaint'),
        'con un reclamo abierto');
  });
}
