import 'package:flutter/material.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_edit_section.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_panel.dart';

/// A block's panel with «Contenido» over «Diseño», for the tests about what
/// a field does: which of the two tabs draws it is another matter (since
/// 2026-12-10 how a block is laid out is all in «Diseño»).
class WebsiteBlockPanel extends StatelessWidget {
  const WebsiteBlockPanel({
    super.key,
    required this.editProvider,
    this.design = true,
  });

  final WebsiteEditModeProvider editProvider;

  /// Whether «Diseño» is drawn too. Not where the test is about a block that
  /// offers nothing for one device alone: «Diseño» has what every block has
  /// (its height, the space after it), which does.
  final bool design;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (final section in [
            WebsiteBlockEditSection.content,
            if (design) WebsiteBlockEditSection.layout,
          ])
            Expanded(
              child: WebsiteBlockEditSurface(
                key: ValueKey(section),
                editProvider: editProvider,
                section: section,
              ),
            ),
        ],
      );
}
