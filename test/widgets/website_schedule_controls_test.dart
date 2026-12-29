import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/modules/website/models/website_schedule.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_edit_section.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_chrome_geometry.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_panel.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// R-42 (2026-12-09): «En bici a Lo Vásquez» opened the home until the
/// morning after the ride, because the editor had nowhere to say until when.
/// A slide and a block carry «Cuándo se muestra»; these tests drive it as the
/// operator does, through the real inspector, and read what was written.
void main() {
  WebsiteEditModeProvider providerFor(
    String type,
    Map<String, dynamic> data,
  ) {
    return WebsiteEditModeProvider()
      ..enterEditMode(
        <Map<String, dynamic>>[
          {
            'id': 'block-1',
            'block_type': type,
            'block_data': data,
            'is_visible': true,
            'sort_order': 0,
          },
        ],
        const <String, dynamic>{},
      )
      ..selectBlock('block-1');
  }

  Map<String, dynamic> dataOf(WebsiteEditModeProvider provider) =>
      Map<String, dynamic>.from(provider.blocks.single['block_data'] as Map);

  Map<String, dynamic> slideOf(WebsiteEditModeProvider provider, int index) =>
      Map<String, dynamic>.from((dataOf(provider)['slides'] as List)[index] as Map);

  Future<void> settle(WidgetTester tester) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<WebsiteEditModeProvider> pumpInspector(
    WidgetTester tester, {
    required String type,
    required Map<String, dynamic> data,
    required WebsiteBlockEditSection section,
    double width = 1280,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 2600);
    addTearDown(tester.view.reset);

    final provider = providerFor(type, data);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.pacific,
          brightness: Brightness.dark,
        ),
        home: ChangeNotifierProvider<WebsiteEditModeProvider>.value(
          value: provider,
          child: WebsiteEditorChromeScope(
            editorWidth: width,
            canvasWidth: WebsiteEditorChromeGeometry.canvasWidthFor(width),
            child: Consumer<WebsiteEditModeProvider>(
              builder: (context, watched, _) => Scaffold(
                body: SizedBox(
                  width: width < 900 ? width : 360,
                  child: WebsiteBlockEditSurface(
                    editProvider: watched,
                    section: section,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    return provider;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  final now = DateTime.now();
  final shopToday = websiteScheduleShopTime(now);
  String dayKey(String prefix, DateTime shopDay) =>
      '$prefix-day-${shopDay.year}-${shopDay.month.toString().padLeft(2, '0')}'
      '-${shopDay.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> carousel({Map<String, String>? firstSchedule}) => {
        'slides': [
          {
            'id': 'slide-ride',
            'title': 'En bici a Lo Vásquez',
            'subtitle': 'Noche del 7 al 8 de diciembre',
            if (firstSchedule != null) 'schedule': firstSchedule,
          },
          {'id': 'slide-kids', 'title': 'Bicicletas para niños'},
        ],
      };

  testWidgets('a slide that ended says so on its chip and under its name',
      (tester) async {
    final ended = now.subtract(const Duration(days: 1));
    await pumpInspector(
      tester,
      type: 'carousel',
      data: carousel(firstSchedule: {'until': ended.toUtc().toIso8601String()}),
      section: WebsiteBlockEditSection.content,
    );

    final label = websiteScheduleLabel(WebsiteSchedule(until: ended), now)!;
    expect(label, startsWith('Terminó · '));
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('website-repeater-item-mark')))
          .data,
      label,
    );
    expect(
      find.byKey(const ValueKey('website-repeater-mark-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('website-repeater-mark-1')),
      findsNothing,
    );
    // Its dates are open, so what decides whether it shows is in sight.
    expect(find.text('Cuándo se muestra'), findsOneWidget);
    expect(
      find.text(websiteScheduleDay(ended, now: now)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Hasta» picked on the calendar ends that day at 23:59 of '
      'Chile, and its time and «Siempre» change it', (tester) async {
    final provider = await pumpInspector(
      tester,
      type: 'carousel',
      data: carousel(),
      section: WebsiteBlockEditSection.content,
    );

    // No dates yet: the section is closed and says nothing.
    await tap(tester, find.text('Cuándo se muestra'));
    await tap(tester, find.text('Con fechas'));
    expect(find.text('Sin término'), findsOneWidget);

    await tap(
      tester,
      find.byKey(const ValueKey('website-slide-schedule-until')),
    );
    await tap(
      tester,
      find.byKey(ValueKey(dayKey('website-slide-schedule', shopToday))),
    );
    final picked = WebsiteSchedule.of(slideOf(provider, 0));
    expect(picked.from, isNull);
    expect(
      picked.until,
      websiteScheduleShopInstant(
        shopToday.year,
        shopToday.month,
        shopToday.day,
        23,
        59,
      ),
    );
    // The other slide is untouched.
    expect(slideOf(provider, 1).containsKey(websiteScheduleKey), isFalse);

    // Its time, typed.
    final time = find.descendant(
      of: find.byKey(const ValueKey('website-slide-schedule-until-time')),
      matching: find.byType(TextField),
    );
    await tester.enterText(time, '18:30');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(
      WebsiteSchedule.of(slideOf(provider, 0)).until,
      websiteScheduleShopInstant(
        shopToday.year,
        shopToday.month,
        shopToday.day,
        18,
        30,
      ),
    );

    // Something that is not a time stays written and changes nothing.
    await tester.enterText(time, '25:00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.text('25:00'), findsOneWidget);
    expect(
      websiteScheduleClock(WebsiteSchedule.of(slideOf(provider, 0)).until!),
      '18:30',
    );

    // «Siempre» takes the dates away.
    await tap(tester, find.text('Siempre'));
    expect(WebsiteSchedule.of(slideOf(provider, 0)).isEmpty, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a whole block starts on a day, from «Diseño»', (tester) async {
    final provider = await pumpInspector(
      tester,
      type: 'hero',
      data: {'title': 'Navidad', 'subtitle': ''},
      section: WebsiteBlockEditSection.layout,
    );

    expect(
      find.byKey(const Key('website-block-schedule')),
      findsOneWidget,
    );
    await tap(tester, find.text('Con fechas'));
    await tap(
      tester,
      find.byKey(const ValueKey('website-block-schedule-from')),
    );
    // Next month's first day, through the calendar's own arrow.
    await tap(
      tester,
      find.byKey(const ValueKey('website-block-schedule-month-next')),
    );
    final next = DateTime(shopToday.year, shopToday.month + 1);
    await tap(
      tester,
      find.byKey(ValueKey(dayKey('website-block-schedule', next))),
    );
    final schedule = WebsiteSchedule.of(dataOf(provider));
    expect(
      schedule.from,
      websiteScheduleShopInstant(next.year, next.month, 1, 0, 0),
    );
    expect(schedule.until, isNull);
    expect(
      schedule.stateAt(DateTime.now()),
      WebsiteScheduleState.upcoming,
    );

    // The date goes away with its own control, and with no date left the
    // control says what the block does: «Siempre».
    await tap(
      tester,
      find.byKey(const ValueKey('website-block-schedule-clear-from')),
    );
    expect(WebsiteSchedule.of(dataOf(provider)).isEmpty, isTrue);
    expect(find.text('Sin inicio'), findsNothing);

    // Undo brings the date back, and the control with it.
    provider.undo();
    await settle(tester);
    expect(
      WebsiteSchedule.of(dataOf(provider)).from,
      websiteScheduleShopInstant(next.year, next.month, 1, 0, 0),
    );
    expect(find.text('Sin término'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a phone every part of it is a 48 px target',
      (tester) async {
    // The calendar opens on the month of this date. Three days from now was the
    // next month from the 29th on, without today in it (2026-12-29).
    final until = websiteScheduleShopInstant(
        shopToday.year, shopToday.month, shopToday.day, 23, 59);
    await pumpInspector(
      tester,
      type: 'hero',
      data: {
        'title': 'Navidad',
        'subtitle': '',
        'schedule': {'until': until.toUtc().toIso8601String()},
      },
      section: WebsiteBlockEditSection.layout,
      width: 390,
    );
    await tap(
      tester,
      find.byKey(const ValueKey('website-block-schedule-until')),
    );
    for (final key in [
      const ValueKey('website-block-schedule-from'),
      const ValueKey('website-block-schedule-until'),
      const ValueKey('website-block-schedule-clear-until'),
      const ValueKey('website-block-schedule-month-prev'),
      const ValueKey('website-block-schedule-month-next'),
      ValueKey(dayKey('website-block-schedule', shopToday)),
    ]) {
      final size = tester.getSize(find.byKey(key));
      expect(size.height, greaterThanOrEqualTo(48), reason: '$key alto');
      expect(size.width, greaterThanOrEqualTo(40), reason: '$key ancho');
    }
    expect(tester.takeException(), isNull);
  });
}
