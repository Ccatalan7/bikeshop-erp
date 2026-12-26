import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/app_activity.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/services/web_release.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/web_update_prompt.dart';

/// La página que quedó abierta se pone al día sola, y nunca con algo a medias.
void main() {
  late DateTime now;
  late AppActivity activity;
  late _Release release;

  setUp(() {
    UnsavedWork.reset();
    now = DateTime(2030, 5, 6, 12);
    activity = AppActivity(now: () => now);
    release = _Release();
  });
  tearDown(UnsavedWork.reset);

  Future<void> open(WidgetTester tester, {Widget? page}) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: page ?? const SizedBox.shrink(),
        bottomNavigationBar: WebUpdatePrompt(
          release: release,
          activity: activity,
          now: () => now,
        ),
      ),
    ));
    await tester.pump();
  }

  /// Sale de la página, pasa [away] y vuelve.
  Future<void> comeBack(WidgetTester tester, Duration away) async {
    final binding = tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    now = now.add(away);
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('al volver a ella se recarga, una sola vez', (tester) async {
    await open(tester);
    await comeBack(tester, const Duration(hours: 2));
    expect(release.reloads, 0, reason: 'es la misma versión');

    release.live = 'nueva';
    await comeBack(tester, const Duration(hours: 2));
    expect(release.reloads, 1);

    // Si igual llegó la de antes, no se recarga en círculos: queda el aviso.
    await comeBack(tester, const Duration(hours: 2));
    expect(release.reloads, 1);
    expect(find.text('Versión nueva'), findsOneWidget);
  });

  testWidgets('a la vista espera, y si nadie la toca se recarga',
      (tester) async {
    await open(tester);
    release.live = 'nueva';
    activity.noteInput(pressed: true);
    await tester.pump(const Duration(minutes: 5));
    await tester.pump();
    expect(release.reloads, 0);
    expect(find.text('Versión nueva'), findsOneWidget);

    now = now.add(const Duration(minutes: 20));
    await tester.pump(const Duration(minutes: 5));
    await tester.pump();
    expect(release.reloads, 1);
  });

  testWidgets('con algo escrito o un diálogo abierto no se recarga sola',
      (tester) async {
    release.live = 'nueva';
    final note = TextEditingController(text: 'cambiar la cadena');
    addTearDown(note.dispose);
    await open(tester, page: TextField(controller: note));
    await comeBack(tester, const Duration(hours: 2));
    expect(release.reloads, 0);
    expect(find.text('Versión nueva'), findsOneWidget);

    note.clear();
    showDialog<void>(
      context: tester.element(find.byType(TextField)),
      builder: (_) => const AlertDialog(title: Text('Cobrar')),
    );
    await tester.pumpAndSettle();
    await comeBack(tester, const Duration(hours: 2));
    expect(release.reloads, 0);

    Navigator.of(tester.element(find.text('Cobrar'))).pop();
    await tester.pumpAndSettle();
    await comeBack(tester, const Duration(hours: 2));
    expect(release.reloads, 1);
  });

  testWidgets('«Actualizar» pregunta sólo si se pierde algo', (tester) async {
    release.live = 'nueva';
    final editor = Object();
    UnsavedWork.watch(editor, () => true);
    await open(tester);
    await comeBack(tester, const Duration(hours: 2));

    await tester.tap(find.text('Actualizar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();
    expect(release.reloads, 0);

    UnsavedWork.release(editor);
    await tester.tap(find.text('Actualizar'));
    await tester.pump();
    expect(release.reloads, 1);
  });

  testWidgets('fuera de la web no mira nada', (tester) async {
    release.running = '';
    release.live = 'nueva';
    await open(tester);
    await comeBack(tester, const Duration(hours: 2));
    expect(release.asked, 0);
  });

  test('sólo cuenta el release.json del ERP', () {
    expect(WebRelease.parse('{"commit":"abc","target":"erp"}'), 'abc');
    expect(WebRelease.parse('{"commit":"abc","target":"store"}'), isNull);
    expect(WebRelease.parse('<!DOCTYPE html><html></html>'), isNull);
    expect(WebRelease.parse('{"target":"erp"}'), isNull);
  });
}

class _Release implements WebRelease {
  @override
  String running = 'vieja';
  String live = 'vieja';
  int asked = 0;
  int reloads = 0;

  @override
  String? tried;

  @override
  Future<String?> published() async {
    asked++;
    return live;
  }

  @override
  void rememberTried(String commit) => tried = commit;

  @override
  void reload() => reloads++;
}
