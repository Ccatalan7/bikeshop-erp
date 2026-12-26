import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_overlay_surfaces.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/widgets/bike_module_style.dart';
import '../models/google_review.dart';
import '../services/google_reviews_service.dart';
import 'customer_picker.dart';

/// El día de una reseña con la exactitud que se tiene: «17 dic», «17 dic 2025»,
/// «jul 2026» o «2024».
String googleReviewDate(GoogleReview review, {required DateTime today}) {
  final at = review.reviewedAt;
  if (at == null) return '';
  return switch (review.precision) {
    GoogleReviewPrecision.time => bikeShortDate(at, today: today),
    GoogleReviewPrecision.month => bikeMonthYear(at),
    GoogleReviewPrecision.year => '${at.year}',
  };
}

String googleReviewStarsText(int stars) =>
    stars == 1 ? '1 estrella' : '$stars estrellas';

/// Lo que dice el chat donde se pide la reseña: a quien ya la dejó no se le
/// ofrece pedirla. Sin saberlo todavía ([state] null), se puede pedir.
({String title, String detail}) googleReviewRequestWords(
  CustomerReviewState? state, {
  required DateTime today,
}) {
  final review = state?.review;
  final asked = state?.askedAt;
  if (review == null) {
    return (
      title: 'Pedir reseña en Google',
      detail: asked == null
          ? 'Solicita una reseña con enlace a Google Maps'
          : 'Pedida el ${bikeShortDate(asked, today: today)}',
    );
  }
  final details = [
    if (review.stars case final stars?) googleReviewStarsText(stars),
    if (googleReviewDate(review, today: today) case final date
        when date.isNotEmpty)
      date,
  ];
  return (
    title: 'Ya dejó su reseña',
    detail: details.isEmpty ? 'Anotado por el equipo' : details.join(' · '),
  );
}

/// Lo que escribió, corrido y entre comillas, para una vista de pocas líneas.
String googleReviewQuote(String comment) =>
    '«${comment.replaceAll(RegExp(r'\s+'), ' ').trim()}»';

/// El fondo de lo que dijo un cliente: papel tibio, distinto del aviso.
Color googleReviewPaper(BuildContext context) => Color.alphaBlend(
      VinabikeThemeRoles.of(context).rating.withValues(alpha: 0.1),
      Theme.of(context).colorScheme.surface,
    );

Future<void> openGoogleReview(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// Las cinco estrellas de una reseña.
class GoogleStars extends StatelessWidget {
  const GoogleStars(this.stars, {super.key, this.size = 18});

  final int stars;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accent = VinabikeThemeRoles.of(context).rating;
    final off = Theme.of(context).colorScheme.outlineVariant;
    return Semantics(
      label: '$stars de 5 estrellas',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < 5; index++)
            Icon(Icons.star_rounded,
                size: size, color: index < stars ? accent : off),
        ],
      ),
    );
  }
}

/// «★ 5» junto al nombre de quien ya la dejó.
class GoogleReviewMark extends StatelessWidget {
  const GoogleReviewMark(this.review, {super.key, this.size = 15});

  final GoogleReview review;
  final double size;

  @override
  Widget build(BuildContext context) {
    final stars = review.stars;
    return Semantics(
      label: stars == null
          ? 'dejó su reseña'
          : 'dejó su reseña, ${googleReviewStarsText(stars)}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded,
              size: size, color: VinabikeThemeRoles.of(context).rating),
          if (stars != null) ...[
            const SizedBox(width: 2),
            Text(
              '$stars',
              style: TextStyle(
                fontSize: size * 0.9,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo que el cliente escribió en Google, al pie de su cabecera.
class GoogleReviewStrip extends StatelessWidget {
  const GoogleReviewStrip({
    super.key,
    required this.review,
    required this.narrow,
  });

  final GoogleReview review;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final url = review.authorUrl;
    final quote = Text(
      googleReviewQuote(review.comment!),
      maxLines: narrow ? 6 : 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w500,
        color: theme.colorScheme.onSurface,
      ),
    );
    final link = url == null
        ? null
        : VbButton(
            label: 'Ver en Google',
            trailingIcon: Icons.north_east,
            variant: VbButtonVariant.text,
            density: narrow ? null : VbDensity.comfortable,
            onPressed: () => unawaited(openGoogleReview(url)),
          );
    final stars = GoogleStars(review.stars ?? 0);
    return Container(
      key: const ValueKey('customer-google-review'),
      padding: narrow
          ? const EdgeInsets.fromLTRB(14, 8, 6, 14)
          : const EdgeInsets.fromLTRB(24, 14, 12, 14),
      decoration: BoxDecoration(
        color: googleReviewPaper(context),
        border: Border(top: BorderSide(color: roles.hairline)),
      ),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      stars,
                      const Spacer(),
                      if (link != null) link,
                    ],
                  ),
                ),
                Padding(padding: const EdgeInsets.only(right: 8), child: quote),
              ],
            )
          : Row(
              children: [
                stars,
                const SizedBox(width: 18),
                Expanded(child: quote),
                const SizedBox(width: 12),
                if (link != null) link,
              ],
            ),
    );
  }
}

/// Abre la reseña de un cliente: la que dejó, o las que podrían ser suyas.
/// Devuelve `true` si algo cambió.
Future<bool> showCustomerReviewPanel({
  required BuildContext anchorContext,
  required GoogleReviewsService service,
  required String customerId,
  required CustomerReviewState state,
}) async {
  final changed = await showVbSurface<bool>(
    anchorContext: anchorContext,
    title: 'Reseña en Google',
    minWidth: 420,
    maxWidth: 520,
    builder: (_) => CustomerReviewPanel(
      service: service,
      customerId: customerId,
      state: state,
    ),
  );
  return changed ?? false;
}

/// Las reseñas que no se sabe de qué cliente son, para decir de quién es cada
/// una. Devuelve `true` si algo cambió.
Future<bool> showReviewsWithoutCustomer({
  required BuildContext anchorContext,
  required GoogleReviewsService service,
}) async {
  var changed = false;
  await showVbSurface<void>(
    anchorContext: anchorContext,
    title: 'Reseñas sin cliente',
    minWidth: 420,
    maxWidth: 560,
    builder: (_) => ReviewsWithoutCustomerPanel(
      service: service,
      onChanged: () => changed = true,
    ),
  );
  return changed;
}

class CustomerReviewPanel extends StatefulWidget {
  const CustomerReviewPanel({
    super.key,
    required this.service,
    required this.customerId,
    required this.state,
  });

  final GoogleReviewsService service;
  final String customerId;
  final CustomerReviewState state;

  @override
  State<CustomerReviewPanel> createState() => _CustomerReviewPanelState();
}

class _CustomerReviewPanelState extends State<CustomerReviewPanel> {
  /// Los botones de la columna derecha, todos iguales.
  static const double _choiceWidth = 92;

  List<GoogleReview>? _candidates;
  bool _failed = false;
  bool _all = false;
  bool _saving = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    if (!widget.state.left) unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final rows =
          await widget.service.withoutCustomer(customerId: widget.customerId);
      if (mounted) setState(() => _candidates = rows);
    } catch (error) {
      debugPrint('No se leyeron las reseñas sin cliente: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _save(Future<void> Function() change) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await change();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      debugPrint('No se guardó de quién es la reseña: $error');
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final review = widget.state.review;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (review != null)
            ..._buildReview(context, review)
          else
            ..._buildCandidates(context),
          if (_saveFailed) const _PanelError('No se guardó.'),
        ],
      ),
    );
  }

  List<Widget> _buildReview(BuildContext context, GoogleReview review) {
    final muted = TextStyle(
        fontSize: 14, color: Theme.of(context).colorScheme.onSurfaceVariant);
    final url = review.authorUrl;
    final reviewId = review.id;
    final asked = widget.state.askedAt;
    return [
      if (review.stars case final stars?)
        Row(
          children: [
            GoogleStars(stars),
            const SizedBox(width: 10),
            Expanded(
              child: Text(googleReviewDate(review, today: DateTime.now()),
                  style: muted),
            ),
          ],
        ),
      if (review.comment case final comment?) ...[
        const SizedBox(height: 8),
        SelectableText('«$comment»',
            style: const TextStyle(fontSize: 15.5, height: 1.4)),
      ],
      const SizedBox(height: 8),
      Text(
        [
          if (review.toldByTeam)
            'Ya la dejó · anotado por el equipo'
          else ...[
            if (review.authorName != null) '${review.authorName} en Google',
            switch (review.basis) {
              'asked' when asked != null =>
                'pedida el ${bikeShortDate(asked, today: DateTime.now())}',
              'visit' => 'vino esos días',
              'name' => 'sólo por el nombre',
              'person' => 'anotado por el equipo',
              _ => null,
            },
          ],
        ].whereType<String>().join(' · '),
        style: muted,
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          if (url != null)
            VbButton(
              label: 'Ver en Google',
              trailingIcon: Icons.north_east,
              variant: VbButtonVariant.secondary,
              onPressed: () => unawaited(openGoogleReview(url)),
            ),
          VbButton(
            label: review.toldByTeam ? 'Quitar' : 'No es suya',
            variant: VbButtonVariant.text,
            busy: _saving,
            onPressed: review.toldByTeam
                ? () => _save(() =>
                    widget.service.markLeft(widget.customerId, left: false))
                : reviewId == null
                    ? null
                    : () =>
                        _save(() => widget.service.setCustomer(reviewId, null)),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildCandidates(BuildContext context) {
    final theme = Theme.of(context);
    final asked = widget.state.askedAt;
    final candidates = _candidates;
    final shown =
        _all ? candidates : candidates?.take(3).toList(growable: false);
    return [
      Text(
        asked == null
            ? 'Sin pedir'
            : 'Pedida el ${bikeShortDate(asked, today: DateTime.now())}'
                '${widget.state.askedRead ? ' · leída' : ''}',
        style:
            TextStyle(fontSize: 14, color: theme.colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: Text('RESEÑAS SIN CLIENTE',
                style: BikeModuleText.label(context)),
          ),
          if (candidates != null && candidates.length > 3 && !_all)
            VbButton(
              label: 'Ver las ${candidates.length}',
              variant: VbButtonVariant.text,
              onPressed: () => setState(() => _all = true),
            ),
        ],
      ),
      if (_failed)
        _PanelError('No se leyeron las reseñas.', onRetry: _load)
      else if (shown == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: LinearProgressIndicator(),
        )
      else if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text('Ninguna',
              style: TextStyle(
                  fontSize: 14, color: theme.colorScheme.onSurfaceVariant)),
        )
      else
        for (final review in shown)
          GoogleReviewChoice(
            review: review,
            actionLabel: 'Es suya',
            actionWidth: _choiceWidth,
            onPressed: _saving || review.id == null
                ? null
                : () => _save(() =>
                    widget.service.setCustomer(review.id!, widget.customerId)),
          ),
      _PanelDivider(
        child: Row(
          children: [
            const Expanded(
              child: Text('Dejó una que no aparece aquí',
                  style: TextStyle(fontSize: 14.5)),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: _choiceWidth,
              child: VbButton(
                label: 'Marcar',
                variant: VbButtonVariant.secondary,
                expand: true,
                onPressed: _saving
                    ? null
                    : () => _save(() =>
                        widget.service.markLeft(widget.customerId, left: true)),
              ),
            ),
          ],
        ),
      ),
    ];
  }
}

class ReviewsWithoutCustomerPanel extends StatefulWidget {
  const ReviewsWithoutCustomerPanel({
    super.key,
    required this.service,
    required this.onChanged,
  });

  final GoogleReviewsService service;
  final VoidCallback onChanged;

  @override
  State<ReviewsWithoutCustomerPanel> createState() =>
      _ReviewsWithoutCustomerPanelState();
}

class _ReviewsWithoutCustomerPanelState
    extends State<ReviewsWithoutCustomerPanel> {
  List<GoogleReview>? _reviews;
  bool _failed = false;
  bool _saveFailed = false;
  String? _savingId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final rows = await widget.service.withoutCustomer();
      if (mounted) setState(() => _reviews = rows);
    } catch (error) {
      debugPrint('No se leyeron las reseñas sin cliente: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _choose(GoogleReview review) async {
    final reviewId = review.id;
    if (reviewId == null || _savingId != null) return;
    final customer = await showCustomerPicker(context);
    final customerId = customer?.id;
    if (customerId == null || !mounted) return;
    setState(() {
      _savingId = reviewId;
      _saveFailed = false;
    });
    try {
      await widget.service.setCustomer(reviewId, customerId);
      widget.onChanged();
      if (!mounted) return;
      setState(() {
        _savingId = null;
        _reviews = [
          for (final row in _reviews ?? const <GoogleReview>[])
            if (row.id != reviewId) row,
        ];
      });
    } catch (error) {
      debugPrint('No se guardó de quién es la reseña: $error');
      if (mounted) {
        setState(() {
          _savingId = null;
          _saveFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reviews = _reviews;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_saveFailed) const _PanelError('No se guardó.'),
          if (_failed)
            _PanelError('No se leyeron las reseñas.', onRetry: _load)
          else if (reviews == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: LinearProgressIndicator(),
            )
          else if (reviews.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('Todas tienen su cliente',
                  style: TextStyle(fontSize: 14.5)),
            )
          else
            for (final review in reviews)
              GoogleReviewChoice(
                review: review,
                actionLabel: 'Elegir cliente',
                actionWidth: 126,
                busy: _savingId == review.id,
                onPressed: _savingId != null ? null : () => _choose(review),
              ),
        ],
      ),
    );
  }
}

/// Una reseña sin cliente, con lo que ayuda a saber de quién es.
class GoogleReviewChoice extends StatelessWidget {
  const GoogleReviewChoice({
    super.key,
    required this.review,
    required this.actionLabel,
    required this.actionWidth,
    required this.onPressed,
    this.busy = false,
  });

  final GoogleReview review;
  final String actionLabel;
  final double actionWidth;
  final VoidCallback? onPressed;
  final bool busy;

  static String _after(int minutes) => minutes < 60
      ? '$minutes min después de leer el mensaje'
      : '${(minutes / 60).round()} h después de leer el mensaje';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted =
        TextStyle(fontSize: 13.5, color: theme.colorScheme.onSurfaceVariant);
    final comment = review.comment;
    final minutes = review.minutesAfterRead;
    return _PanelDivider(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(review.authorName ?? 'Sin nombre',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    GoogleStars(review.stars ?? 0, size: 15),
                    Text(googleReviewDate(review, today: DateTime.now()),
                        style: muted),
                  ],
                ),
                if (minutes != null)
                  Text(_after(minutes),
                      style: muted.copyWith(fontWeight: FontWeight.w600)),
                if (comment != null)
                  Text(googleReviewQuote(comment),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: muted.copyWith(height: 1.35)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: actionWidth,
            child: VbButton(
              label: actionLabel,
              variant: VbButtonVariant.secondary,
              expand: true,
              busy: busy,
              semanticLabel:
                  '$actionLabel: ${review.authorName ?? 'sin nombre'}',
              onPressed: onPressed,
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelDivider extends StatelessWidget {
  const _PanelDivider({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(
              top: BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
        ),
        child: child,
      );
}

class _PanelError extends StatelessWidget {
  const _PanelError(this.message, {this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(message,
                    style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.error)),
              ),
              if (onRetry != null)
                VbButton(
                  label: 'Reintentar',
                  variant: VbButtonVariant.text,
                  onPressed: onRetry,
                ),
            ],
          ),
        ),
      );
}
