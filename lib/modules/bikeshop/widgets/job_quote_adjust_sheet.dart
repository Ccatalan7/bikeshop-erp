import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../../shared/widgets/vb_skeleton.dart';
import '../models/job_phase.dart' show jobPhaseApprovalChannels;
import '../models/job_quote_adjust.dart';
import '../models/quote_kind.dart';
import '../services/chat_review_service.dart'
    show chatReviewClock, chatReviewMoney;
import '../services/job_approval_service.dart' show JobApprovalChannel;
import '../services/job_quote_adjust_service.dart';
import '../services/quick_review_service.dart' show partName, stockLeft;
import 'quote_kind_bar.dart';

/// Ajustar el presupuesto cuando el cliente duda: se apaga lo que queda para
/// después, se ve el total nuevo y el mensaje que le llega, y se envía o se
/// anota que ya aprobó.
///
/// Devuelve lo que quedó, o nulo si se cerró sin cambiar nada. Con
/// [conversationId], sale por ese chat.
Future<JobQuoteAdjustResult?> showJobQuoteAdjustSheet(
  BuildContext context, {
  required String jobId,
  String? jobNumber,
  String? conversationId,
  JobQuoteAdjustService? service,
}) {
  final touch = ResponsiveViewport.usesCompactShell(context);
  Widget sheet(BuildContext host) => JobQuoteAdjustSheet(
        jobId: jobId,
        jobNumber: jobNumber,
        conversationId: conversationId,
        service: service,
        touch: touch,
        onDone: (result) => Navigator.of(host).pop(result),
        onClose: () => Navigator.of(host).pop(),
      );
  if (touch) {
    return showModalBottomSheet<JobQuoteAdjustResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      builder: (host) => SizedBox(
        height: MediaQuery.sizeOf(host).height,
        // Al escribir el tope, el total queda sobre el teclado.
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(host).bottom),
          child: SafeArea(top: false, child: sheet(host)),
        ),
      ),
    );
  }
  return showDialog<JobQuoteAdjustResult>(
    context: context,
    builder: (host) {
      final height = MediaQuery.sizeOf(host).height;
      return Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: Theme.of(host).colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SizedBox(
          width: 960,
          height: math.min(740, height - 48),
          child: sheet(host),
        ),
      );
    },
  );
}

/// Lo que se dice al cerrar: `PG-00745 · Presupuesto enviado · $67.000`.
void showJobQuoteAdjustedSnackBar(
  ScaffoldMessengerState? messenger,
  JobQuoteAdjustResult result, {
  String? jobNumber,
}) {
  messenger?.showSnackBar(SnackBar(
    key: const ValueKey('job-quote-adjusted'),
    content: Text([
      jobNumber ?? 'Trabajo',
      switch (result.then) {
        JobQuoteThen.send => 'Presupuesto enviado',
        JobQuoteThen.approve => 'Aprobado',
        JobQuoteThen.save => 'Presupuesto guardado',
      },
      chatReviewMoney(result.total),
      if (result.laterTotal >= 1)
        '${chatReviewMoney(result.laterTotal)} para después',
    ].join(' · ')),
  ));
}

class JobQuoteAdjustSheet extends StatefulWidget {
  const JobQuoteAdjustSheet({
    super.key,
    required this.jobId,
    required this.onDone,
    required this.onClose,
    this.jobNumber,
    this.conversationId,
    this.service,
    this.touch = false,
  });

  final String jobId;
  final String? jobNumber;
  final String? conversationId;
  final JobQuoteAdjustService? service;

  /// En el teléfono: una columna, con el mensaje al final y el pie fijo.
  final bool touch;
  final ValueChanged<JobQuoteAdjustResult> onDone;
  final VoidCallback onClose;

  @override
  State<JobQuoteAdjustSheet> createState() => _JobQuoteAdjustSheetState();
}

class _JobQuoteAdjustSheetState extends State<JobQuoteAdjustSheet> {
  late final JobQuoteAdjustController _sheet = JobQuoteAdjustController(
    jobId: widget.jobId,
    conversationId: widget.conversationId,
    service: widget.service,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_sheet.load());
  }

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  Future<void> _apply(JobQuoteThen then, [JobApprovalChannel? channel]) async {
    final result = await _sheet.apply(then, channel: channel);
    if (result != null && mounted) widget.onDone(result);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _sheet,
      builder: (context, _) {
        final quote = _sheet.quote;
        final Widget body;
        if (quote == null) {
          body = _sheet.refusal == null
              ? const _Loading()
              : _Refusal(text: _sheet.refusal!);
        } else if (widget.touch) {
          body = ListView(
            children: [
              if (quote.said.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: _Said(
                    quote.said,
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  ),
                ),
              _Lines(sheet: _sheet, quote: quote, touch: true),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                ),
                child: _Outgoing(sheet: _sheet, quote: quote),
              ),
            ],
          );
        } else {
          body = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [_Lines(sheet: _sheet, quote: quote)],
                ),
              ),
              _ChatSide(sheet: _sheet, quote: quote),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              quote: quote,
              jobNumber: widget.jobNumber,
              touch: widget.touch,
              onClose: widget.onClose,
            ),
            Expanded(child: body),
            if (quote != null)
              _Footer(
                sheet: _sheet,
                quote: quote,
                touch: widget.touch,
                onApply: (then, [channel]) => unawaited(_apply(then, channel)),
              ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.quote,
    required this.jobNumber,
    required this.touch,
    required this.onClose,
  });

  final JobQuoteAdjustment? quote;
  final String? jobNumber;
  final bool touch;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final who = [
      if (quote?.customer case final name? when name != 'Hola') name,
      if (quote?.item case final item? when item != 'bicicleta') item,
      if (quote?.jobNumber ?? jobNumber case final number?) number,
    ].join(' · ');
    return Container(
      padding: EdgeInsets.fromLTRB(touch ? 18 : 22, 14, 10, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ajustar presupuesto',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.35,
                    height: 1.25,
                    color: scheme.onSurface,
                  ),
                ),
                if (who.isNotEmpty)
                  Text(
                    who,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13.4,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('job-quote-adjust-close'),
            tooltip: 'Cerrar',
            constraints: BoxConstraints.tight(const Size(48, 48)),
            icon: Icon(Icons.close, size: 21, color: scheme.onSurfaceVariant),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

/// Las líneas del presupuesto y, si lo hay, su descuento.
class _Lines extends StatelessWidget {
  const _Lines({required this.sheet, required this.quote, this.touch = false});

  final JobQuoteAdjustController sheet;
  final JobQuoteAdjustment quote;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (quote.kinds.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
                touch ? 18 : 22, touch ? 14 : 10, touch ? 18 : 22, 6),
            child: QuoteKindBar(
              kinds: [
                for (final (kind, out) in quote.kinds)
                  QuoteKindTotal(
                      kind, quote.totalWith(out.withParts(sheet.out.parts))),
              ],
              selected: sheet.cap != null
                  ? null
                  : quote.kinds
                      .where((one) => one.$2.leavesSame(sheet.out))
                      .firstOrNull
                      ?.$1,
              onSelected: sheet.applying == null ? sheet.useKind : null,
              cap: sheet.cap,
              onCap: quote.takesCap && sheet.applying == null
                  ? sheet.useCap
                  : null,
            ),
          ),
        if (sheet.proposed != null) _Proposal(sheet: sheet, touch: touch),
        for (final (index, line) in quote.lines.indexed)
          _Line(
            key: ValueKey('job-quote-line-${line.id}'),
            line: line,
            out: sheet.out,
            touch: touch,
            first: index == 0,
            enabled: sheet.applying == null,
            onKeep: () => sheet.keep(line),
            onLeave: () => sheet.leaveForLater(line),
            onKeepOnly: (side) => sheet.keepOnly(line, side),
            onPart: (part) => sheet.usePart(line, part),
          ),
        if (quote.discount >= 1)
          Container(
            margin: EdgeInsets.symmetric(horizontal: touch ? 18 : 22),
            constraints: const BoxConstraints(minHeight: 46),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Descuento',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                _Amount(text: chatReviewMoney(-quote.discount), muted: true),
                const SizedBox(width: 62),
              ],
            ),
          ),
      ],
    );
  }
}

/// Lo que apagó Claude por lo que leyó en el chat, y cómo volver al presupuesto
/// entero.
class _Proposal extends StatelessWidget {
  const _Proposal({required this.sheet, required this.touch});

  final JobQuoteAdjustController sheet;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final follows = sheet.followsProposal;
    final proposed = sheet.proposed;
    // Lo apagado suele quedar más abajo de lo que se ve.
    final without = jobQuoteWithout([
      for (final line in sheet.quote?.lines ?? const <JobQuoteAdjustLine>[])
        if (proposed?.isOff(line) ?? false) line.name,
    ]);
    final side = touch ? 18.0 : 22.0;
    final density = touch ? VbDensity.touch : VbDensity.compact;
    return Column(
      key: const ValueKey('job-quote-proposal'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: BoxConstraints(minHeight: touch ? 52 : 46),
          // Lo que calza con los interruptores es el texto del botón, no su
          // borde invisible.
          padding: EdgeInsets.fromLTRB(
              side, 8, side - VbButton.horizontalPadding(density), 8),
          child: Row(
            children: [
              Icon(Icons.auto_awesome_outlined,
                  size: 17, color: scheme.primary),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sheet.alreadyAgreed
                          ? 'Claude: aprobó lo demás'
                          : 'Propuesta de Claude',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13.6,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (without != null)
                      Text(
                        without[0].toUpperCase() + without.substring(1),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.4,
                          letterSpacing: 0,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              VbButton(
                key: const ValueKey('job-quote-proposal-toggle'),
                label: follows ? 'Dejar todo' : 'Aplicar',
                semanticLabel:
                    follows ? null : 'Aplicar la propuesta de Claude',
                variant: VbButtonVariant.text,
                density: density,
                onPressed: sheet.applying != null
                    ? null
                    : follows
                        ? sheet.keepAll
                        : sheet.useProposal,
              ),
            ],
          ),
        ),
        Container(
          height: 1,
          margin: EdgeInsets.symmetric(horizontal: side),
          color: VinabikeThemeRoles.of(context).hairline,
        ),
      ],
    );
  }
}

class _Line extends StatefulWidget {
  const _Line({
    super.key,
    required this.line,
    required this.out,
    required this.touch,
    required this.first,
    required this.enabled,
    required this.onKeep,
    required this.onLeave,
    required this.onKeepOnly,
    required this.onPart,
  });

  final JobQuoteAdjustLine line;
  final JobQuoteOut out;
  final bool touch;
  final bool first;
  final bool enabled;
  final VoidCallback onKeep;
  final VoidCallback onLeave;
  final ValueChanged<JobQuoteSide> onKeepOnly;
  final ValueChanged<JobQuotePart?> onPart;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  final MenuController _choices = MenuController();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final _Line(:line, :out, :touch, :first, :enabled, :onKeep, :onLeave) =
        widget;
    final off = out.isOff(line);
    final only = out.onlySide(line);
    final amount = off ? out.amountOf(line) : out.leftOf(line);
    final reason = only == null ? line.reason : line.sideReasons[only];
    // Sacar algo de seguridad no se frena: se ve.
    final unsafe = off && line.safety;

    final quiet = theme.textTheme.bodySmall?.copyWith(
      fontSize: 13,
      height: 1.35,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    final facts = <Widget>[
      if (off)
        Text(
          'Para después',
          style: quiet?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      if (reason != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (unsafe) ...[
              Icon(
                Icons.warning_amber_rounded,
                size: 15,
                color: roles.danger.accent,
                semanticLabel: 'Seguridad',
              ),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(
                reason,
                style: quiet?.copyWith(
                  color: unsafe
                      ? roles.danger.accent
                      : off
                          ? null
                          : scheme.onSurface.withValues(alpha: 0.82),
                  fontWeight: off && !unsafe ? null : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      if (line.side case final side? when !line.hasSides)
        Text('${side[0].toUpperCase()}${side.substring(1)}', style: quiet),
      if (line.hasChoices && !off)
        _LineMenu(
          line: line,
          out: out,
          style: quiet,
          controller: _choices,
          enabled: enabled,
          onKeep: onKeep,
          onKeepOnly: widget.onKeepOnly,
          onPart: widget.onPart,
        ),
      if (!line.hasSides && !line.cleaning && line.quantity != 1)
        Text(
          '${_quantity(line.quantity)} × ${chatReviewMoney(out.priceOf(line))}',
          style: quiet,
        ),
    ];

    final body = Container(
      margin: EdgeInsets.symmetric(horizontal: touch ? 18 : 22),
      constraints: BoxConstraints(minHeight: touch ? 62 : 58),
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(
                top: BorderSide(color: roles.hairline),
              ),
            ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    height: 1.25,
                    letterSpacing: -0.1,
                    fontWeight: off ? FontWeight.w600 : FontWeight.w700,
                    color: off ? scheme.onSurfaceVariant : scheme.onSurface,
                  ),
                ),
                if (facts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Wrap(
                      spacing: 11,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final fact in facts)
                          _AfterDot(
                              color: scheme.onSurfaceVariant, child: fact),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _Amount(
            text: amount >= 1 ? chatReviewMoney(amount) : 'Sin costo',
            muted: off,
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 52,
            height: 48,
            child: Semantics(
              label: line.name,
              child: Switch(
                key: ValueKey('job-quote-keep-${line.id}'),
                value: !off,
                onChanged:
                    enabled ? (keep) => keep ? onKeep() : onLeave() : null,
              ),
            ),
          ),
        ],
      ),
    );
    return InkWell(
      excludeFromSemantics: true,
      canRequestFocus: false,
      onTap: !enabled
          ? null
          // Con el dedo, errarle al menú chico prendería o apagaría la línea.
          : touch && line.hasChoices && !off
              ? () => _choices.isOpen ? _choices.close() : _choices.open()
              : off
                  ? onKeep
                  : onLeave,
      child: body,
    );
  }
}

/// El punto que separa un dato del anterior, sólo si quedaron en el mismo
/// renglón: puesto como texto, colgaba al final cuando el siguiente bajaba.
class _AfterDot extends SingleChildRenderObjectWidget {
  const _AfterDot({required this.color, required super.child});

  final Color color;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAfterDot(color);

  @override
  void updateRenderObject(BuildContext context, _RenderAfterDot renderObject) =>
      renderObject.color = color;
}

class _RenderAfterDot extends RenderProxyBox {
  _RenderAfterDot(this._color);

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if ((parentData! as BoxParentData).offset.dx > 0) {
      context.canvas.drawCircle(
          offset + Offset(-5.5, size.height / 2), 1.4, Paint()..color = _color);
    }
    super.paint(context, offset);
  }
}

/// «Adelante y atrás · Shimano ▾»: lo que se elige en una línea además de
/// dejarla o sacarla. De lo que viene de a dos, un lado; de un repuesto, otro
/// de la bodega con que se hace lo mismo.
class _LineMenu extends StatelessWidget {
  const _LineMenu({
    required this.line,
    required this.out,
    required this.style,
    required this.controller,
    required this.enabled,
    required this.onKeep,
    required this.onKeepOnly,
    required this.onPart,
  });

  final JobQuoteAdjustLine line;
  final JobQuoteOut out;
  final TextStyle? style;
  final MenuController controller;
  final bool enabled;
  final VoidCallback onKeep;
  final ValueChanged<JobQuoteSide> onKeepOnly;
  final ValueChanged<JobQuotePart?> onPart;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final only = out.onlySide(line);
    final part = out.parts[line.id];
    final both = line.sides.contains(JobQuoteSide.left)
        ? 'Izquierda y derecha'
        : 'Adelante y atrás';
    final label = [
      if (line.hasSides) only?.onlyLabel ?? both,
      if (line.others.isNotEmpty) part?.label ?? line.partLabel,
    ].join(' · ');
    final changed = only != null || part != null;
    Widget option(Widget child, bool chosen, VoidCallback onPressed,
            {Key? key}) =>
        MenuItemButton(
          key: key,
          style: _menuItem,
          leadingIcon: Icon(
            Icons.check_rounded,
            size: 18,
            color: chosen ? scheme.primary : Colors.transparent,
          ),
          onPressed: onPressed,
          child: child,
        );
    // El que trae la línea y los otros, del más barato al más caro, con lo que
    // costaría la línea.
    final parts = [
      if (line.others.isNotEmpty)
        (null, line.partBrand, line.partName ?? line.name),
      for (final other in line.others) (other, other.brand, other.name),
    ].map((one) => (one, out.withPart(line, one.$1).leftOf(line))).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    return MenuAnchor(
      controller: controller,
      menuChildren: [
        if (line.hasSides) ...[
          option(Text(both), only == null, onKeep),
          for (final side in line.sides)
            option(Text(side.onlyLabel), only == side, () => onKeepOnly(side)),
        ],
        if (line.hasSides && parts.isNotEmpty)
          Divider(height: 9, color: scheme.outlineVariant),
        for (final ((other, brand, name), amount) in parts)
          option(
            key: ValueKey(
                'job-quote-part-${line.id}-${other?.productId ?? 'same'}'),
            _PartOption(
              brand: brand,
              name: partName(name),
              amount: amount,
              stock: other?.stock,
              style: style,
            ),
            other?.productId == part?.productId,
            () => onPart(other),
          ),
      ],
      builder: (context, controller, _) => Semantics(
        button: true,
        label: '${line.name}: $label',
        child: InkWell(
          key: ValueKey('job-quote-side-${line.id}'),
          borderRadius: BorderRadius.circular(5),
          onTap: !enabled
              ? null
              : () =>
                  controller.isOpen ? controller.close() : controller.open(),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        style: !changed
                            ? style
                            : style?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                      ),
                    ),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un repuesto del menú: la marca y lo que costaría, y debajo cuántos quedan y
/// cómo se llama en el catálogo.
class _PartOption extends StatelessWidget {
  const _PartOption({
    required this.brand,
    required this.name,
    required this.amount,
    required this.stock,
    required this.style,
  });

  final String? brand;
  final String name;
  final double amount;
  final int? stock;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final strong = style?.copyWith(
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurface,
    );
    final about = [
      if (stock case final stock?) stockLeft(stock),
      if (brand != null) name,
    ].join(' · ');
    return Container(
      width: 262,
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(brand ?? name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: strong),
              ),
              const SizedBox(width: 12),
              Text(chatReviewMoney(amount), style: strong),
            ],
          ),
          if (about.isNotEmpty)
            Text(about,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ],
      ),
    );
  }
}

final ButtonStyle _menuItem = MenuItemButton.styleFrom(
  padding: const EdgeInsets.fromLTRB(16, 0, 24, 0),
);

class _Amount extends StatelessWidget {
  const _Amount({required this.text, this.muted = false});

  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 70),
      child: Text(
        text,
        textAlign: TextAlign.right,
        style: theme.textTheme.bodyLarge?.copyWith(
          fontSize: 15,
          letterSpacing: 0,
          fontWeight: muted ? FontWeight.w600 : FontWeight.w700,
          color: muted
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// El chat a la derecha: lo que escribió y lo que le llegaría.
class _ChatSide extends StatelessWidget {
  const _ChatSide({required this.sheet, required this.quote});

  final JobQuoteAdjustController sheet;
  final JobQuoteAdjustment quote;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 420,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(left: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        children: [
          if (quote.said.isNotEmpty) ...[
            _Said(quote.said, color: scheme.surface),
            const SizedBox(height: 14),
          ],
          _Outgoing(sheet: sheet, quote: quote),
        ],
      ),
    );
  }
}

class _Said extends StatelessWidget {
  const _Said(this.said, {required this.color});

  final List<JobQuoteSaid> said;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, one) in said.indexed)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 6, right: 44),
            child: Container(
              padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(index == 0 ? 3 : 12),
                  topRight: const Radius.circular(12),
                  bottomLeft: const Radius.circular(12),
                  bottomRight: const Radius.circular(12),
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 10,
                children: [
                  Text(
                    one.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      height: 1.4,
                      letterSpacing: 0,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (one.at != null)
                    Text(
                      _when(one.at!),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Lo que le llegaría: el mensaje con sus botones, el PDF, o por qué no se
/// puede enviar.
class _Outgoing extends StatelessWidget {
  const _Outgoing({required this.sheet, required this.quote});

  final JobQuoteAdjustController sheet;
  final JobQuoteAdjustment quote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final ink = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      height: 1.42,
      letterSpacing: 0,
      color: roles.onSelectionContainer,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (quote.via == null) {
      return Row(
        key: const ValueKey('job-quote-cannot-send'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.speaker_notes_off_outlined,
              size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              quote.refusal ?? 'No se puede enviar por WhatsApp.',
              style: ink?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      );
    }

    final Widget content;
    final List<String> replies;
    final quiet = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.8,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    if (quote.via == JobQuoteVia.chat) {
      content = AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: sheet.messageStale ? 0.45 : 1,
        child: Text(
          sheet.message,
          key: const ValueKey('job-quote-message'),
          style: ink,
        ),
      );
      replies = const ['Sí, apruebo', 'Todavía no', 'Tengo una consulta'];
    } else {
      content = Row(
        key: const ValueKey('job-quote-pdf'),
        children: [
          Icon(Icons.picture_as_pdf_outlined,
              size: 26, color: roles.onSelectionContainer),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ['Presupuesto', if (quote.jobNumber != null) quote.jobNumber!]
                      .join(' '),
                  style: ink?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text('PDF · ${chatReviewMoney(sheet.total)}', style: ink),
              ],
            ),
          ),
        ],
      );
      replies = const ['Revisar y aprobar', 'Tengo una consulta'];
    }

    return Padding(
      padding: const EdgeInsets.only(left: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Por qué va el PDF y no escrito: WhatsApp sólo deja escribirle a
          // quien escribió hace menos de un día.
          if (quote.via == JobQuoteVia.pdf)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Text(
                'Más de 24 horas sin mensajes',
                textAlign: TextAlign.right,
                style: quiet,
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
            decoration: BoxDecoration(
              color: roles.selectionContainer,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(13),
                topRight: Radius.circular(3),
                bottomLeft: Radius.circular(13),
                bottomRight: Radius.circular(13),
              ),
            ),
            child: content,
          ),
          // Los botones que ve el cliente: aquí no se tocan.
          for (final reply in replies)
            Container(
              margin: const EdgeInsets.only(top: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              constraints: const BoxConstraints(minHeight: 36),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.reply_rounded,
                      size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      reply,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13.4,
                        height: 1.25,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.sheet,
    required this.quote,
    required this.touch,
    required this.onApply,
  });

  final JobQuoteAdjustController sheet;
  final JobQuoteAdjustment quote;
  final bool touch;
  final void Function(JobQuoteThen then, [JobApprovalChannel? channel]) onApply;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final total = chatReviewMoney(sheet.total);
    final canSendByWhatsApp = quote.via != null;
    final detail = sheet.out.isEmpty
        ? [
            if (quote.version != null) 'Enviado v${quote.version}',
            if (quote.sentAt != null) _when(quote.sentAt!),
          ].join(' · ')
        : [
            'antes ${chatReviewMoney(sheet.before)}',
            if (sheet.later >= 1)
              '${chatReviewMoney(sheet.later)} para después',
          ].join(' · ');

    final totals = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          total,
          key: const ValueKey('job-quote-total'),
          style: theme.textTheme.headlineSmall?.copyWith(
            fontSize: 23,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: scheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (detail.isNotEmpty)
          Text(
            detail,
            key: const ValueKey('job-quote-total-detail'),
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 13.2,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );

    // Si ya dijo que sí a lo demás, lo que toca es anotarlo.
    final agreedFirst = !canSendByWhatsApp || sheet.alreadyAgreed;
    final send = VbButton(
      key: const ValueKey('job-quote-send'),
      label: 'Enviar por $total',
      icon: Icons.send_outlined,
      variant:
          agreedFirst ? VbButtonVariant.secondary : VbButtonVariant.primary,
      density: touch ? VbDensity.touch : VbDensity.comfortable,
      expand: touch,
      busy: sheet.applying == JobQuoteThen.send,
      onPressed: sheet.canSend ? () => onApply(JobQuoteThen.send) : null,
    );
    final agreed = MenuAnchor(
      menuChildren: [
        for (final way in jobPhaseApprovalChannels)
          MenuItemButton(
            key: ValueKey('job-quote-approved-${way.channel.code}'),
            style: _menuItem,
            onPressed: () => onApply(JobQuoteThen.approve, way.channel),
            child: Text(way.label),
          ),
        const Divider(height: 9),
        MenuItemButton(
          key: const ValueKey('job-quote-save'),
          style: _menuItem,
          onPressed: sheet.canSave ? () => onApply(JobQuoteThen.save) : null,
          child: const Text('Guardar sin enviar'),
        ),
      ],
      builder: (context, controller, _) => VbButton(
        key: const ValueKey('job-quote-approved'),
        label: 'Ya aprobó',
        trailingIcon: Icons.expand_more_rounded,
        // Sin WhatsApp, anotar el sí es lo que se hace acá.
        variant:
            agreedFirst ? VbButtonVariant.primary : VbButtonVariant.secondary,
        density: touch ? VbDensity.touch : VbDensity.comfortable,
        expand: touch,
        busy: sheet.applying == JobQuoteThen.approve ||
            sheet.applying == JobQuoteThen.save,
        onPressed: !sheet.canAgree
            ? null
            : () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );

    return Container(
      padding: EdgeInsets.fromLTRB(touch ? 18 : 22, 12, touch ? 18 : 22, 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sheet.notice case final notice?)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline_rounded,
                        size: 17, color: roles.danger.accent),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        notice,
                        key: const ValueKey('job-quote-notice'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: roles.danger.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (touch) ...[
            totals,
            const SizedBox(height: 10),
            if (!agreedFirst) ...[send, const SizedBox(height: 8)],
            agreed,
            if (agreedFirst && canSendByWhatsApp) ...[
              const SizedBox(height: 8),
              send,
            ],
          ] else
            Row(
              children: [
                Expanded(child: totals),
                const SizedBox(width: 16),
                // Lo que toca, siempre al final de la fila.
                if (agreedFirst && canSendByWhatsApp) ...[
                  send,
                  const SizedBox(width: 10),
                ],
                agreed,
                if (!agreedFirst) ...[const SizedBox(width: 10), send],
              ],
            ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Cargando el presupuesto',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        children: [
          for (final width in const [210.0, 150.0, 240.0, 180.0, 200.0])
            Padding(
              padding: const EdgeInsets.only(bottom: 30),
              child: Row(
                children: [
                  VbSkeleton.bar(width: width, height: 13),
                  const Spacer(),
                  const VbSkeleton.bar(width: 64, height: 13),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Ya está aprobado, venció o no se pudo leer: no hay nada que ajustar.
class _Refusal extends StatelessWidget {
  const _Refusal({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          text,
          key: const ValueKey('job-quote-refusal'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

String _quantity(double quantity) => quantity == quantity.roundToDouble()
    ? quantity.toInt().toString()
    : quantity.toString().replaceAll('.', ',');

/// `16:52` si fue hoy; `15-12 16:52` si no, en la hora del taller.
String _when(DateTime at, {DateTime? now}) {
  final local = shopTime(at);
  final today = shopTime(now ?? DateTime.now());
  final clock = chatReviewClock(local);
  if (local.year == today.year &&
      local.month == today.month &&
      local.day == today.day) {
    return clock;
  }
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(local.day)}-${two(local.month)} $clock';
}
