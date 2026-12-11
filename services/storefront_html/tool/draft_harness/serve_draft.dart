import 'dart:convert';
import 'dart:io';

import 'package:jaspr/server.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_definition.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';
import 'package:vinabike_public_core/public_store/models/portal_time_zone.dart';
import 'package:vinabike_storefront_html/storefront_html.dart';

/// The store's server of this checkout, on this machine only, that draws an
/// editor's draft (`POST /_html/editor/borrador`) for whoever asks: what
/// `editor.cjs` of this folder, which plays the editor in a browser, draws
/// its page with. It reads the store's public data and writes nothing.
///
/// ```bash
/// cd services/storefront_html
/// SUPABASE_PUBLISHABLE_KEY=… STOREFRONT_ASSETS_DIR=<repo> PORT=4327 \
///   dart run tool/draft_harness/serve_draft.dart
/// ```
Future<void> main() async {
  Jaspr.initializeApp();
  usePortalTimeZone();
  final config = StorefrontConfig.fromEnvironment(Platform.environment);
  final handler = storefrontHandler(
    config: config,
    reads: SupabasePublicReads(config, strain: DatabaseStrain()),
    editorReads: _AnyonesReads(
      config,
      strain: DatabaseStrain(),
      shellCheckEvery: const Duration(hours: 1),
      keepsAnswers: true,
    ),
  );
  final server = await shelf_io.serve(
    (request) => request.url.path == '__medidas'
        ? Response.ok(
            jsonEncode(_measures()),
            headers: {'content-type': 'application/json; charset=utf-8'},
          )
        : handler(request),
    InternetAddress.loopbackIPv4,
    int.parse(Platform.environment['PORT'] ?? '4327'),
  );
  stdout.writeln('Borradores en http://127.0.0.1:${server.port}/');
}

/// The sizes of each block's design a person drags on the page, and what a
/// new block of each type starts with, as the editor knows them.
Map<String, Object?> _measures() => {
  '__site': {
    for (final part in WebsiteSitePart.values)
      part.id: _sizes(websiteSitePartFields(part)),
  },
  for (final MapEntry(:key, :value) in websiteBaseBlockDefinitions.entries)
    key.name: {'fields': _sizes(value.fields), 'defaults': value.defaultData},
};

List<Map<String, Object?>> _sizes(List<WebsiteBlockFieldSchema> fields) => [
  for (final field in fields)
    if (field.measure case final measure?)
      {
        'key': field.key,
        'label': field.label,
        'var': measure.variable,
        'unit': measure.unit,
        'shown': measure.shownUnit,
        'min': field.min,
        'max': field.max,
        'step': field.step,
        'default': field.defaultValue,
        'when': field.appliesWhen == null
            ? null
            : {
                'key': field.appliesWhen!.key,
                'values': field.appliesWhen!.values.toList(),
              },
      },
];

/// Reads whose drafts are drawn without a session.
class _AnyonesReads extends SupabasePublicReads {
  _AnyonesReads(
    super.config, {
    super.strain,
    super.shellCheckEvery,
    super.keepsAnswers,
  });

  @override
  Future<bool> canEditSite(String accessToken) async => true;
}
