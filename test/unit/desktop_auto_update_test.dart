import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/app_activity.dart';
import 'package:vinabike_erp/shared/services/desktop_auto_update.dart';

void main() {
  AutoUpdateWait? wait({
    bool enabled = true,
    bool failed = false,
    Duration? sinceInstalled = const Duration(days: 2),
    Duration? sinceTried,
    Duration openFor = const Duration(hours: 5),
    bool touched = true,
    Duration idleFor = Duration.zero,
    Duration? absence,
    bool isSaving = false,
    bool Function()? hasUnsavedWork,
  }) =>
      autoUpdateWait(AutoUpdateFacts(
        enabled: enabled,
        failed: failed,
        sinceInstalled: sinceInstalled,
        sinceTried: sinceTried,
        openFor: openFor,
        touched: touched,
        idleFor: idleFor,
        absence: absence,
        isSaving: isSaving,
        hasUnsavedWork: hasUnsavedWork ?? () => false,
      ));

  group('cuándo se instala sola', () {
    test('recién abierta y sin tocar', () {
      expect(
        wait(openFor: const Duration(seconds: 4), touched: false),
        isNull,
      );
      // Ya empezó a hacer algo: se espera una pausa.
      expect(
        wait(openFor: const Duration(seconds: 4), touched: true),
        AutoUpdateWait.inUse,
      );
      expect(
        wait(openFor: const Duration(minutes: 3), touched: false),
        AutoUpdateWait.inUse,
      );
    });

    test('tras una pausa larga, no tras una corta', () {
      expect(wait(idleFor: const Duration(minutes: 20)), AutoUpdateWait.inUse);
      expect(wait(idleFor: quietEnough), isNull);
    });

    test('con el primer toque de la mañana', () {
      expect(wait(absence: const Duration(hours: 15)), isNull);
      expect(wait(absence: const Duration(hours: 1)), AutoUpdateWait.inUse);
    });
  });

  group('cuándo espera', () {
    const night = Duration(hours: 10);

    test('con algo sin guardar o un guardado en camino', () {
      expect(
        wait(idleFor: night, hasUnsavedWork: () => true),
        AutoUpdateWait.unsaved,
      );
      expect(wait(idleFor: night, isSaving: true), AutoUpdateWait.saving);
    });

    test('sólo pregunta por lo escrito cuando todo lo demás dice que sí', () {
      var asked = 0;
      bool ask() {
        asked += 1;
        return false;
      }

      wait(idleFor: Duration.zero, hasUnsavedWork: ask);
      wait(idleFor: night, enabled: false, hasUnsavedWork: ask);
      expect(asked, 0);
      expect(wait(idleFor: night, hasUnsavedWork: ask), isNull);
      expect(asked, 1);
    });

    test('en un día con cinco versiones se reinicia una vez', () {
      expect(
        wait(idleFor: night, sinceInstalled: const Duration(hours: 3)),
        AutoUpdateWait.recent,
      );
      expect(wait(idleFor: night, sinceInstalled: betweenUpdates), isNull);
      expect(wait(idleFor: night, sinceInstalled: null), isNull);
    });

    test('una que no quedó no se intenta en círculos', () {
      expect(
        wait(idleFor: night, sinceTried: const Duration(minutes: 2)),
        AutoUpdateWait.tried,
      );
      expect(wait(idleFor: night, sinceTried: retryAfter), isNull);
      expect(wait(idleFor: night, failed: true), AutoUpdateWait.failed);
    });

    test('con el interruptor apagado', () {
      expect(wait(idleFor: night, enabled: false), AutoUpdateWait.off);
    });
  });

  test('la versión se nombra como la dice una persona', () {
    expect(plainVersion('macos-v1.0.106-735'), '1.0.106');
    expect(plainVersion('windows-v1.0.1_3-42'), '1.0.1');
    expect(plainVersion('otra cosa'), 'otra cosa');
  });

  group('la actividad', () {
    late DateTime now;
    late AppActivity activity;
    late List<Duration> returns;

    setUp(() {
      now = DateTime(2030, 5, 6, 19);
      activity = AppActivity(now: () => now);
      returns = [];
      activity.returns.listen(returns.add);
    });

    test('cuenta las horas que el computador durmió', () async {
      activity.noteInput(pressed: true);
      now = now.add(const Duration(hours: 15));

      expect(activity.idleFor, const Duration(hours: 15));
      activity.noteInput(pressed: false);
      await pumpEventQueue();

      expect(returns, [const Duration(hours: 15)]);
      expect(activity.idleFor, Duration.zero);
    });

    test('una pausa corta no es una vuelta', () async {
      now = now.add(const Duration(hours: 1));
      activity.noteInput(pressed: true);
      await pumpEventQueue();

      expect(returns, isEmpty);
    });

    test('mover el mouse es estar ahí, pero no es haber tocado algo', () {
      now = now.add(const Duration(minutes: 5));
      activity.noteInput(pressed: false);
      expect(activity.touched, isFalse);
      expect(activity.idleFor, Duration.zero);

      activity.noteInput(pressed: true);
      expect(activity.touched, isTrue);
    });
  });
}
