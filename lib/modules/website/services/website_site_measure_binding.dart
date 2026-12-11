import 'package:vinabike_public_core/modules/website/models/website_block_definition.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measure.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';

import '../providers/website_edit_mode_provider.dart';

/// A size of the site's header or footer ([websiteSiteMeasures]) in the
/// editor's draft, the one the panel's «Medidas» and the handles on the page
/// both change: a setting of the site.
abstract final class WebsiteSiteMeasureBinding {
  /// The site's own value of [field], or `null` while it is the design's.
  static double? read(
    WebsiteEditModeProvider provider,
    WebsiteSitePart part,
    WebsiteBlockFieldSchema field,
  ) =>
      websiteBlockMeasureValue(field, {
        field.key: switch (part) {
          WebsiteSitePart.header =>
            provider.getEffectiveHeaderSetting(field.key, ''),
          WebsiteSitePart.footer =>
            provider.getEffectiveFooterSetting(field.key, ''),
        },
      });

  /// Writes [value] inside the field's range; `null` takes it back to the
  /// design's.
  static void write(
    WebsiteEditModeProvider provider,
    WebsiteSitePart part,
    WebsiteBlockFieldSchema field,
    double? value,
  ) {
    final low = field.min!.toDouble();
    final high = field.max!.toDouble();
    final settings = {
      field.key: value == null ? '' : '${value.clamp(low, high).round()}',
    };
    switch (part) {
      case WebsiteSitePart.header:
        provider.updateHeaderSettings(settings);
      case WebsiteSitePart.footer:
        provider.updateFooterSettings(settings);
    }
  }
}
