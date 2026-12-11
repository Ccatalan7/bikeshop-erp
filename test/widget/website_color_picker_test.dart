import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/widgets/website_color_panel.dart';
import 'package:vinabike_erp/modules/website/widgets/website_color_picker.dart';

void main() {
  test('parses and serializes the editor ARGB compatibility format', () {
    final color = parseWebsiteEditorColor('#8808100D');

    expect((websiteEditorColorOpacity(color) * 100).round(), 53);
    expect(serializeWebsiteEditorColor(color), '#8808100D');
    expect(serializeWebsiteEditorColor(color, includeAlpha: false), '#08100D');
  });

  group('the color is chosen by its field', () {
    var value = '#8808100D';
    setUp(() => value = '#8808100D');

    final field = find.byKey(
      const ValueKey('website_color_picker_Color de relleno'),
    );
    final panel = find.byType(WebsiteColorPanel);

    Future<void> open(WidgetTester tester, {Size? size}) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size ?? const Size(1200, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: 320,
                child: WebsiteColorPickerField(
                  label: 'Color de relleno',
                  value: value,
                  transactionIdentity: const ('test', 'fill-color'),
                  onChanged: (next) => setState(() => value = next),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('53 %'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('website_color_opacity_Color de relleno')),
        findsOneWidget,
        reason: 'how opaque it is has its own slider under the field',
      );
      expect(panel, findsNothing);
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
    }

    testWidgets('with the page in sight, and a touch outside keeps it',
        (tester) async {
      await open(tester);
      final barrier = tester.widgetList<ModalBarrier>(
        find.byType(ModalBarrier),
      );
      expect(barrier.map((barrier) => barrier.color).nonNulls, isEmpty,
          reason: 'nothing covers what is being coloured');
      expect(find.text('Aplicar'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('website_color_swatch_#F0642F')).first,
      );
      await tester.pump();
      await tester.tapAt(const Offset(1100, 850));
      await tester.pumpAndSettle();

      expect(panel, findsNothing);
      expect(value, '#88F0642F', reason: 'as opaque as it was');
    });

    testWidgets('Escape leaves it as it was', (tester) async {
      await open(tester);
      await tester.tap(
        find.byKey(const ValueKey('website_color_swatch_#F0642F')).first,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(panel, findsNothing);
      expect(value, '#8808100D');
    });

    testWidgets('its shades, its hue, its opacity and its code are the color',
        (tester) async {
      await open(tester);
      final shades = tester.getRect(
        find.byKey(const ValueKey('website_color_shades')),
      );
      final hue = tester.getRect(
        find.byKey(const ValueKey('website_color_hue')),
      );
      final opacity = tester.getRect(
        find.descendant(
          of: panel,
          matching: find.byKey(const ValueKey('website_color_opacity')),
        ),
      );
      TextField code() => tester.widget<TextField>(
            find.byKey(const ValueKey('website_color_code')),
          );

      // The purest of the red, at the corner; then the middle of the hues.
      await tester.tapAt(shades.topRight + const Offset(-1, 1));
      await tester.tapAt(hue.centerLeft + const Offset(1, 0));
      await tester.pump();
      expect(
          code().controller!.text, matches(RegExp(r'^#F[DEF]0[0-3]0[0-3]$')));
      await tester.tapAt(hue.center);
      await tester.pump();
      expect(
          code().controller!.text, matches(RegExp(r'^#0[0-3]F[DEF]F[DEF]$')));

      // A gray keeps the hue that was chosen.
      await tester.tapAt(shades.bottomLeft + const Offset(1, -1));
      await tester.pump();
      await tester.tapAt(shades.topRight + const Offset(-1, 1));
      await tester.pump();
      expect(
          code().controller!.text, matches(RegExp(r'^#0[0-3]F[DEF]F[DEF]$')));

      await tester.tapAt(opacity.centerRight - const Offset(1, 0));
      await tester.enterText(
        find.byKey(const ValueKey('website_color_code')),
        '#204060',
      );
      await tester.pump();
      await tester.tapAt(const Offset(1100, 850));
      await tester.pumpAndSettle();
      expect(value, '#204060');
    });

    testWidgets('on a phone it is at the foot, over the page', (tester) async {
      await open(tester, size: const Size(390, 844));
      final box = tester.getRect(panel);
      expect(box.bottom, greaterThan(700));
      // Dragging up and down the shades chooses one: the sheet stays.
      final shades = tester.getRect(
        find.byKey(const ValueKey('website_color_shades')),
      );
      await tester.dragFrom(
          shades.topRight + const Offset(-20, 20), const Offset(0, 90));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      await tester.tapAt(const Offset(200, 60));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(value, isNot('#8808100D'));
    });
  });

  testWidgets(
    'transactional slider keeps ticks local, commits once, and cancels A on B',
    (tester) async {
      var owner = 'A';
      final writesA = <double>[];
      final writesB = <double>[];
      final cancels = <String>[];
      late StateSetter rebuild;

      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                final renderedOwner = owner;
                return WebsiteTransactionalSlider(
                  key: const ValueKey('transaction-slider'),
                  value: 0.5,
                  min: 0,
                  max: 1,
                  transactionIdentity: renderedOwner,
                  onCancel: () => cancels.add(renderedOwner),
                  onCommit: renderedOwner == 'A' ? writesA.add : writesB.add,
                );
              },
            ),
          ),
        ),
      );

      var slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChangeStart!(0.5);
      slider.onChanged!(0.6);
      slider.onChanged!(0.7);
      slider.onChanged!(0.8);
      expect(writesA, isEmpty);
      expect(writesB, isEmpty);

      rebuild(() => owner = 'B');
      await tester.pump();
      expect(cancels, <String>['A']);
      expect(writesA, isEmpty);
      expect(writesB, isEmpty);

      slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChangeStart!(0.5);
      slider.onChanged!(0.55);
      slider.onChanged!(0.65);
      slider.onChanged!(0.75);
      expect(writesB, isEmpty);
      slider.onChangeEnd!(0.75);
      expect(writesA, isEmpty);
      expect(writesB, <double>[0.75]);

      slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChangeStart!(0.5);
      slider.onChanged!(0.9);
      final listener = tester.widget<Listener>(
        find.descendant(
          of: find.byKey(const ValueKey('transaction-slider')),
          matching: find.byWidgetPredicate(
            (widget) => widget is Listener && widget.onPointerCancel != null,
          ),
        ),
      );
      listener.onPointerCancel!(const PointerCancelEvent());
      expect(writesB, <double>[0.75]);
      expect(cancels, <String>['A', 'B']);
    },
  );

  testWidgets(
    'inline opacity persists once on end and never on pointer cancel',
    (tester) async {
      var value = '#FF08100D';
      final writes = <String>[];
      late StateSetter rebuild;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return WebsiteColorPickerField(
                  label: 'Opacidad transaccional',
                  value: value,
                  transactionIdentity: const ('test', 'opacity'),
                  onChanged: (next) {
                    writes.add(next);
                    rebuild(() => value = next);
                  },
                );
              },
            ),
          ),
        ),
      );

      final owner = find.byKey(
        const ValueKey('website_color_opacity_Opacidad transaccional'),
      );
      var slider = tester.widget<Slider>(
        find.descendant(of: owner, matching: find.byType(Slider)),
      );
      slider.onChangeStart!(1);
      slider.onChanged!(0.9);
      slider.onChanged!(0.8);
      slider.onChanged!(0.7);
      expect(writes, isEmpty);
      slider.onChangeEnd!(0.7);
      expect(writes, hasLength(1));

      await tester.pump();
      slider = tester.widget<Slider>(
        find.descendant(of: owner, matching: find.byType(Slider)),
      );
      slider.onChangeStart!(0.7);
      slider.onChanged!(0.4);
      final listener = tester.widget<Listener>(
        find.descendant(
          of: owner,
          matching: find.byWidgetPredicate(
            (widget) => widget is Listener && widget.onPointerCancel != null,
          ),
        ),
      );
      listener.onPointerCancel!(const PointerCancelEvent());
      expect(writes, hasLength(1));
    },
  );
}
