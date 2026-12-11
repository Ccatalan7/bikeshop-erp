import 'package:flutter/material.dart';
import 'package:vinabike_public_core/public_store/models/public_business_hours.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';
import 'package:vinabike_public_core/public_store/utils/social_url.dart';

import 'website_block_content_presenters.dart';
import 'website_section_frame.dart';

/// The contact block on the editor's own canvas (Windows, iPhone), as the
/// store draws it: its title and subtitle in the middle, then a form beside
/// the store's data, its hours, its WhatsApp and its networks. What it says
/// of the store is the store's own ([siteContact], [setting]): what it has
/// none of is left out. Its texts are written where they are ([presenters]).
class WebsiteContactBlockContent extends StatelessWidget {
  const WebsiteContactBlockContent({
    super.key,
    required this.data,
    required this.primaryColor,
    this.headingFont,
    this.bodyFont,
    this.presenters,
    this.siteContact = const PublicWebsiteContactFacts(),
    this.setting = _noSetting,
    this.padding = const EdgeInsets.symmetric(vertical: 64, horizontal: 24),
  });

  static const frameKey = ValueKey<String>('website-contact-content-frame');
  static const titleKey = ValueKey<String>('website-contact-content-title');
  static const subtitleKey =
      ValueKey<String>('website-contact-content-subtitle');
  static const formKey = ValueKey<String>('website-contact-content-form');
  static const infoKey = ValueKey<String>('website-contact-content-info');
  static const hoursKey = ValueKey<String>('website-contact-content-hours');
  static const whatsappKey =
      ValueKey<String>('website-contact-content-whatsapp');
  static const socialKey = ValueKey<String>('website-contact-content-social');

  /// Where the form goes beside the cards.
  static const besideWidth = 852.0;

  final Map<String, dynamic> data;
  final Color primaryColor;
  final String? headingFont;
  final String? bodyFont;
  final WebsiteBlockContentPresenters? presenters;
  final PublicWebsiteContactFacts siteContact;
  final String Function(String key) setting;
  final EdgeInsetsGeometry padding;

  static String _noSetting(String key) => '';

  bool _shows(String key) => data[key] != false;

  double _size(String key, double design) => switch (data[key]) {
        final num value when value.isFinite => value.toDouble(),
        _ => design,
      };

  Widget? _text(
    BuildContext context,
    String key,
    TextStyle style, {
    TextAlign align = TextAlign.start,
    Key? id,
  }) {
    final words = (data[key] ?? '').toString();
    if (words.trim().isEmpty) return null;
    return websiteSectionSlot(
      context,
      presenters,
      WebsiteInlineTextSlot(
        id: 'contact-$key',
        value: words,
        valueKeys: [key],
        baseStyle: style,
        formatting: websiteSectionFormatting(data['${key}Formatting']),
        formattingKeys: ['${key}Formatting'],
        textAlign: align,
        displayTransform: (value) => value.trim(),
      ),
      key: id,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: frameKey,
      padding: padding,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _size('contentWidth', 1100)),
          child: LayoutBuilder(builder: _content),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, BoxConstraints constraints) {
    final scheme = Theme.of(context).colorScheme;
    final width = constraints.maxWidth;
    final title = _text(
      context,
      'title',
      TextStyle(
        fontFamily: headingFont,
        fontSize: width >= 1088
            ? 40
            : width >= 552
                ? 34
                : 26,
        fontWeight: FontWeight.w700,
        height: 1.12,
        color: scheme.onSurface,
      ),
      align: TextAlign.center,
      id: titleKey,
    );
    final subtitle = _text(
      context,
      'subtitle',
      TextStyle(
        fontFamily: bodyFont,
        fontSize: 17,
        height: 1.45,
        color: scheme.onSurfaceVariant,
      ),
      align: TextAlign.center,
      id: subtitleKey,
    );
    final form = _shows('showForm') ? _form(context) : null;
    final gap = _size('itemGap', 24);
    Widget stack(List<Widget> cards) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, card) in cards.indexed) ...[
              if (index > 0) SizedBox(height: gap),
              card,
            ],
          ],
        );
    final info = _info(context);
    final hours = _hours(context);
    final whatsapp = _whatsapp(context);
    final social = _social(context);
    final others = [info, hours, social].whereType<Widget>().toList();
    // Writing on WhatsApp is under the form, in its column, so neither
    // column is left half empty.
    final under = form != null && others.isNotEmpty ? whatsapp : null;
    final cards = under != null
        ? others
        : [info, hours, whatsapp, social].whereType<Widget>().toList();
    final Widget? body;
    if (form == null || cards.isEmpty) {
      body = form ??
          (cards.isEmpty
              ? null
              : cards.length == 1
                  ? Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: cards.single,
                      ),
                    )
                  : stack(cards));
    } else if (width >= besideWidth) {
      final apart = _size('columnGap', 48);
      final share = _size('sideWidth', 60).round();
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: share,
            child: stack([form, if (under != null) under]),
          ),
          SizedBox(width: apart),
          Expanded(flex: 100 - share, child: stack(cards)),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          stack([...cards, if (under != null) under]),
          SizedBox(height: _size('columnGap', 48)),
          form,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) title,
        if (subtitle != null) ...[
          if (title != null) const SizedBox(height: 12),
          subtitle,
        ],
        if (body != null) ...[
          if (title != null || subtitle != null) const SizedBox(height: 36),
          body,
        ],
      ],
    );
  }

  TextStyle _line(BuildContext context, {Color? color, FontWeight? weight}) =>
      TextStyle(
        fontFamily: bodyFont,
        fontSize: 15,
        height: 1.5,
        fontWeight: weight,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      );

  Widget _card(
    BuildContext context, {
    required Key key,
    required List<Widget> children,
    Color? color,
    bool framed = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: key,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: framed ? scheme.surface : color ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: framed ? Border.all(color: scheme.outlineVariant) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _head(BuildContext context, IconData icon, String key, {Color? ink}) {
    final scheme = Theme.of(context).colorScheme;
    final title = _text(
      context,
      key,
      TextStyle(
        fontFamily: bodyFont,
        fontSize: 18,
        height: 1.5,
        fontWeight: FontWeight.w800,
        color: ink ?? scheme.onSurface,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        children: [
          Icon(icon, size: 24, color: ink ?? scheme.onSurface),
          const SizedBox(width: 14),
          if (title != null) Expanded(child: title),
        ],
      ),
    );
  }

  /// A button as it is seen; it goes nowhere while it is edited.
  Widget _action(
    BuildContext context, {
    required Widget? label,
    IconData? icon,
    required Color ground,
    Color? line,
    Color? ink,
  }) =>
      Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: ground,
          borderRadius: BorderRadius.circular(8),
          border: line == null ? null : Border.all(color: line),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: ink),
              const SizedBox(width: 8),
            ],
            if (label != null) Flexible(child: label),
          ],
        ),
      );

  Widget _form(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = _text(
      context,
      'formTitle',
      TextStyle(
        fontFamily: bodyFont,
        fontSize: 24,
        height: 1.5,
        fontWeight: FontWeight.w800,
        color: scheme.onSurface,
      ),
    );
    final lead = _text(context, 'formText', _line(context));
    Widget field(String key, {int lines = 1}) => Container(
          constraints: BoxConstraints(minHeight: lines > 1 ? 132 : 50),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: _text(context, key, _line(context)),
        );
    return _card(
      context,
      key: formKey,
      framed: true,
      children: [
        if (title != null) title,
        if (lead != null) ...[const SizedBox(height: 12), lead],
        if (title != null || lead != null) const SizedBox(height: 28),
        field('nameLabel'),
        const SizedBox(height: 16),
        field('emailLabel'),
        const SizedBox(height: 16),
        field('phoneLabel'),
        const SizedBox(height: 16),
        field('messageLabel', lines: 5),
        const SizedBox(height: 28),
        _action(
          context,
          ground: primaryColor,
          label: _text(
            context,
            'formLabel',
            _line(context, color: scheme.onPrimary, weight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget? _info(BuildContext context) {
    final facts = resolveWebsiteContactBlockFacts(data, site: siteContact);
    if (!_shows('showInfo') || !facts.hasAny) return null;
    final scheme = Theme.of(context).colorScheme;
    Widget? name(String key) => _text(
          context,
          key,
          _line(context, color: scheme.onSurface, weight: FontWeight.w600),
        );
    Widget detail(IconData icon, Widget? name, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (name != null) name,
                    Text(value, style: _line(context)),
                  ],
                ),
              ),
            ],
          ),
        );
    return _card(
      context,
      key: infoKey,
      children: [
        _head(context, Icons.location_on_outlined, 'infoTitle'),
        if (facts.address.isNotEmpty)
          detail(Icons.map_outlined, name('addressTitle'), facts.address),
        if (facts.phone.isNotEmpty)
          detail(Icons.phone_outlined, name('phoneTitle'), facts.phone),
        if (facts.email.isNotEmpty)
          detail(Icons.email_outlined, name('emailTitle'), facts.email),
      ],
    );
  }

  Widget? _hours(BuildContext context) {
    final rows = publicBusinessHourRows(
      const ['business_hours_json', 'google_business_regular_hours']
          .map((key) => setting(key).trim())
          .firstWhere((value) => value.isNotEmpty, orElse: () => ''),
    );
    final map = siteContact.mapsUrl.trim().isNotEmpty;
    if (!_shows('showHours') || (rows.isEmpty && !map)) return null;
    final scheme = Theme.of(context).colorScheme;
    return _card(
      context,
      key: hoursKey,
      children: [
        _head(context, Icons.access_time_rounded, 'hoursTitle'),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.days,
                    style: _line(
                      context,
                      color: scheme.onSurface,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  row.hours,
                  style: _line(
                    context,
                    color: row.open ? scheme.onSurface : null,
                    weight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        if (map) ...[
          const SizedBox(height: 16),
          _action(
            context,
            ground: scheme.surface,
            line: scheme.outlineVariant,
            icon: Icons.map_outlined,
            ink: scheme.onSurface,
            label: _text(
              context,
              'mapLabel',
              _line(context, color: scheme.onSurface, weight: FontWeight.w700),
            ),
          ),
        ],
      ],
    );
  }

  Widget? _whatsapp(BuildContext context) {
    if (!_shows('showWhatsapp') || siteContact.whatsappDigits.isEmpty) {
      return null;
    }
    final scheme = Theme.of(context).colorScheme;
    final words = _text(
      context,
      'whatsappText',
      _line(context, color: scheme.surface.withValues(alpha: 0.72)),
    );
    return _card(
      context,
      key: whatsappKey,
      color: scheme.onSurface,
      children: [
        _head(
          context,
          Icons.chat_bubble_outline_rounded,
          'whatsappTitle',
          ink: scheme.surface,
        ),
        if (words != null) ...[words, const SizedBox(height: 20)],
        _action(
          context,
          ground: scheme.surface,
          label: _text(
            context,
            'whatsappLabel',
            _line(context, color: scheme.onSurface, weight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget? _social(BuildContext context) {
    final networks = [
      if (normalizeSocialUrl(
            setting('instagram').trim(),
            'https://instagram.com/',
          ) !=
          null)
        ('Instagram', Icons.camera_alt_outlined, const Color(0xFFE4405F)),
      if (normalizeSocialUrl(
            setting('facebook').trim(),
            'https://facebook.com/',
          ) !=
          null)
        ('Facebook', Icons.facebook, const Color(0xFF1877F2)),
    ];
    if (!_shows('showSocial') || networks.isEmpty) return null;
    final scheme = Theme.of(context).colorScheme;
    final title = _text(
      context,
      'socialTitle',
      TextStyle(
        fontFamily: bodyFont,
        fontSize: 18,
        height: 1.5,
        fontWeight: FontWeight.w800,
        color: scheme.onSurface,
      ),
    );
    return _card(
      context,
      key: socialKey,
      children: [
        if (title != null) ...[title, const SizedBox(height: 16)],
        Row(
          children: [
            for (final (index, (name, icon, ink)) in networks.indexed) ...[
              if (index > 0) const SizedBox(width: 12),
              Expanded(
                child: _action(
                  context,
                  ground: scheme.surface,
                  line: scheme.outlineVariant,
                  icon: icon,
                  ink: ink,
                  label: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: _line(context, color: ink, weight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
