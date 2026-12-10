import 'dart:convert';
import 'dart:io';

import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/public_store/models/portal_time_zone.dart';
import 'package:vinabike_storefront_html/src/editor_draft_reads.dart';
import 'package:vinabike_storefront_html/src/editor_draft_view.dart';
import 'package:vinabike_storefront_html/storefront_html.dart';

/// The editor's draft of a home page, drawn by this checkout's server code
/// with the store's public reads, as `POST /_html/editor/borrador` answers
/// it: the page and, before its end, the editor's marks and their script.
/// Local verification only: `index.html` of this folder plays the editor.
///
/// ```bash
/// cd services/storefront_html
/// SUPABASE_PUBLISHABLE_KEY=… STOREFRONT_ASSETS_DIR=<repo> \
///   dart run tool/draft_harness/render_draft.dart <blocks.json> <out.html>
/// ```
///
/// `<blocks.json>` is the page's rows (`id`, `block_type`, `block_data`,
/// `is_visible`, `order_index`), as a read of `website_blocks` gives them.
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('uso: render_draft.dart <blocks.json> <out.html>');
    exit(64);
  }
  Jaspr.initializeApp();
  usePortalTimeZone();
  final config = StorefrontConfig.fromEnvironment(Platform.environment);
  final blocks = (jsonDecode(File(args[0]).readAsStringSync()) as List)
      .cast<Map<Object?, Object?>>()
      .map(Map<String, dynamic>.from)
      .toList();
  final handler = storefrontHandler(
    config: config,
    reads: EditorDraftReads(
      SupabasePublicReads(config, strain: DatabaseStrain()),
      home: true,
      document: null,
      title: 'Inicio',
      blocks: blocks,
      settings: const {},
    ),
    draft: true,
    draftShowsHidden: true,
  );
  final page = await handler(
    Request('GET', Uri.parse('${config.storeOrigin}/_html/')),
  );
  stdout.writeln('status ${page.statusCode}');
  final html = await page.readAsString();
  final end = html.lastIndexOf('</body>');
  File(args[1])
      .writeAsStringSync(html.replaceRange(end, end, draftExtrasHtml));
  exit(0);
}
