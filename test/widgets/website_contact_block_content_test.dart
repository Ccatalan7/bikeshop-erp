import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_block_registry.dart';
import 'package:vinabike_erp/modules/website/models/website_block_type.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_content_presenters.dart';
import 'package:vinabike_erp/modules/website/widgets/website_contact_block_content.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';

/// The contact block on the editor's own canvas (Windows, iPhone). The store
/// draws it with `ContactBlockView`.
const _site = PublicWebsiteContactFacts(
  phone: '+56 9 1111 2222',
  email: 'hola@taller.example',
  address: 'Alvarez 1, Viña del Mar',
  whatsapp: '+56 9 1111 2222',
  mapsUrl: 'https://maps.example/taller',
);

final _settings = <String, String>{
  'business_hours_json': jsonEncode({
    'periods': [
      for (var day = 1; day <= 5; day++)
        {
          'open': {'day': day, 'time': '1030'},
          'close': {'day': day, 'time': '1900'},
        },
    ],
  }),
  'instagram': 'taller.norte',
};

Map<String, dynamic> _data([Map<String, dynamic> over = const {}]) => {
      ...WebsiteBlockRegistry.definitionFor(WebsiteBlockType.contact)
          .defaultData,
      ...over,
    };

void main() {
  Future<void> pump(
    WidgetTester tester, {
    double width = 1440,
    Map<String, dynamic>? data,
    PublicWebsiteContactFacts site = _site,
    Map<String, String>? settings,
    WebsiteBlockContentPresenters? presenters,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final held = settings ?? _settings;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: SingleChildScrollView(
            child: WebsiteContactBlockContent(
              data: data ?? _data(),
              primaryColor: Colors.indigo,
              siteContact: site,
              setting: (key) => held[key] ?? '',
              presenters: presenters,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Rect rect(WidgetTester tester, Key key) => tester.getRect(find.byKey(key));

  testWidgets(
      'the form goes beside the cards where there is room, and under '
      'them where there is not', (tester) async {
    await pump(tester);
    final form = rect(tester, WebsiteContactBlockContent.formKey);
    final info = rect(tester, WebsiteContactBlockContent.infoKey);
    expect(form.top, info.top);
    expect(info.left - form.right, 48);
    expect(form.width / (form.width + info.width), closeTo(.6, .01));
    // Writing on WhatsApp is under the form, in its column.
    final whatsapp = rect(tester, WebsiteContactBlockContent.whatsappKey);
    expect(whatsapp.left, form.left);
    expect(whatsapp.top - form.bottom, 24);

    await pump(tester, width: 390);
    final below = rect(tester, WebsiteContactBlockContent.formKey);
    for (final key in [
      WebsiteContactBlockContent.socialKey,
      WebsiteContactBlockContent.whatsappKey,
    ]) {
      expect(below.top, greaterThan(rect(tester, key).bottom));
    }
  });

  testWidgets('its sizes are the block\'s', (tester) async {
    await pump(
      tester,
      data: _data({
        'contentWidth': 1000,
        'sideWidth': 50,
        'columnGap': 100,
        'itemGap': 10,
      }),
    );
    final form = rect(tester, WebsiteContactBlockContent.formKey);
    final info = rect(tester, WebsiteContactBlockContent.infoKey);
    final hours = rect(tester, WebsiteContactBlockContent.hoursKey);
    expect(info.right - form.left, 1000);
    expect(info.left - form.right, 100);
    expect(form.width, info.width);
    expect(hours.top - info.bottom, 10);
  });

  testWidgets('it says what the store has of it, and shows what it is told to',
      (tester) async {
    await pump(tester);
    for (final words in [
      'Alvarez 1, Viña del Mar',
      '+56 9 1111 2222',
      'hola@taller.example',
      'Lunes a Viernes',
      '10:30 - 19:00',
      'Instagram',
      'Nombre completo',
      'Dirección',
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.text('Facebook'), findsNothing);

    await pump(
      tester,
      data: _data({
        'showForm': false,
        'showHours': false,
        'showWhatsapp': false,
        'showSocial': false,
      }),
    );
    expect(find.byKey(WebsiteContactBlockContent.formKey), findsNothing);
    expect(find.byKey(WebsiteContactBlockContent.hoursKey), findsNothing);
    expect(find.byKey(WebsiteContactBlockContent.whatsappKey), findsNothing);
    expect(find.byKey(WebsiteContactBlockContent.socialKey), findsNothing);
    final info = rect(tester, WebsiteContactBlockContent.infoKey);
    expect(info.width, 520);
    expect(info.center.dx, 720);
  });

  testWidgets('what the store has none of is left out', (tester) async {
    await pump(
      tester,
      data: _data({'showForm': false, 'title': '', 'subtitle': ''}),
      site: const PublicWebsiteContactFacts(),
      settings: const {},
    );
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('the block\'s own data wins over the store\'s', (tester) async {
    await pump(tester, data: _data({'email': 'privacidad@taller.example'}));
    expect(find.text('privacidad@taller.example'), findsOneWidget);
    expect(find.text('hola@taller.example'), findsNothing);
  });

  testWidgets('each of its texts is written where it is, with its letters',
      (tester) async {
    final slots = <WebsiteInlineTextSlot>[];
    await pump(
      tester,
      data: _data({
        'subtitle': 'Te esperamos.',
        'formTitleFormatting': {'fontSize': 30},
      }),
      presenters: WebsiteBlockContentPresenters(
        text: (context, slot) {
          slots.add(slot);
          return Text(slot.value, style: slot.baseStyle);
        },
      ),
    );
    expect(
      {for (final slot in slots) slot.valueKeys.single},
      {
        for (final field
            in WebsiteBlockRegistry.definitionFor(WebsiteBlockType.contact)
                .fields)
          if (field.supportsFormatting) field.key,
      },
    );
    final title =
        slots.firstWhere((slot) => slot.valueKeys.single == 'formTitle');
    expect(title.formattingKeys, ['formTitleFormatting']);
    expect(title.formatting.fontSize, 30);
  });
}
