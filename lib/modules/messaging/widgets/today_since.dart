import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/app_activity.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../../ai_assistant/models/ai_assistant_reference.dart';
import '../../ai_assistant/utils/cited_records.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../services/team_desk.dart';
import '../services/team_people.dart';
import '../services/today_since.dart';

/// «Desde las 14:10» (dueño, 2026-12-29): arriba de «Hoy», lo que pasó mientras
/// no miraba. Una línea que se abre; si no pasó nada, no está.
class TodaySinceBlock extends StatefulWidget {
  const TodaySinceBlock({
    super.key,
    required this.touch,
    required this.clock,
    this.margin = const EdgeInsets.only(bottom: 10),
  });

  /// Sólo cuando hay algo que decir: sin nada no ocupa lugar.
  final EdgeInsets margin;
  final bool touch;
  final DateTime Function() clock;

  @override
  State<TodaySinceBlock> createState() => _TodaySinceBlockState();
}

class _TodaySinceBlockState extends State<TodaySinceBlock>
    with WidgetsBindingObserver {
  bool _open = false;

  /// Cuál se abrió: la de otra vez parte cerrada.
  DateTime? _to;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Mirar es usar la pantalla: un computador con «Hoy» abierto todo el día y
    // nadie delante no está mirando.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_used);
    TodayLooks.shared.addListener(_changed);
    TeamPeople.shared.addListener(_changed);
    TeamDesk.shared.addListener(_changed);
    // Un computador puede abrirse solo, de noche, al ponerse al día.
    if (_onPhone || AppActivity.instance.touched) _look();
  }

  static bool get _onPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_used);
    TodayLooks.shared.removeListener(_changed);
    TeamPeople.shared.removeListener(_changed);
    TeamDesk.shared.removeListener(_changed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _look();
  }

  void _used(PointerEvent event) {
    if (event is! PointerExitEvent && event is! PointerRemovedEvent) _look();
  }

  void _look() => unawaited(TodayLooks.shared.look());

  void _changed() {
    if (!mounted) return;
    // Recién se supo quién mira.
    if (_onPhone || AppActivity.instance.touched) _look();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final since = TodayLooks.shared.since;
    if (since == null) return const SizedBox.shrink();
    if (_to != since.to) {
      _to = since.to;
      _open = false;
    }
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: widget.margin,
      child: AISurface.rows(children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: const ValueKey('today-since'),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.touch ? 56 : 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AISurface.inset, vertical: 9),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          todaySinceTitle(since.from, now: widget.clock()),
                          style: TextStyle(
                            fontSize: 14.8,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        if (!_open)
                          Text(
                            todaySinceSummary(since),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.2,
                              height: 1.35,
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _open ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ]),
              ),
            ),
          ),
        ),
        if (_open) ..._rows(context, since),
      ]),
    );
  }

  List<Widget> _rows(BuildContext context, TodaySince since) {
    final roles = VinabikeThemeRoles.of(context);
    void openRecord(AIAssistantReferenceKind kind, String id, String label) =>
        context
            .read<WorkspaceManager>()
            .openRecord(AIAssistantReference(kind: kind, id: id, label: label));
    return [
      if (since.amount > 0)
        _Row(
          label: 'Entraron',
          value: jobStepMoney(since.amount.toDouble()),
          also: _count(since.sales, 'venta'),
          tone: roles.success.accent,
          touch: widget.touch,
        ),
      for (final one in since.finished)
        _Row(
          label: one.by == null ? 'Terminadas' : '${one.by} terminó',
          value: one.jobs.length == 1
              ? one.jobs.single.title
              : _count(one.bikes, 'bici'),
          detail: [
            if (one.jobs.length > 1)
              for (final job in one.jobs) job.title
          ],
          touch: widget.touch,
          onTap: one.jobs.length != 1
              ? null
              : () => openRecord(AIAssistantReferenceKind.workshopJob,
                  one.jobs.single.id, one.jobs.single.title),
        ),
      for (final box in since.boxes)
        _Row(
          label: 'Llegó',
          value: box.supplier,
          also: box.missing == 0
              ? 'completa'
              : box.missing == 1
                  ? 'falta 1'
                  : 'faltan ${box.missing}',
          alsoTone: box.missing == 0 ? null : roles.warning.accent,
          touch: widget.touch,
          onTap: () => openRecord(AIAssistantReferenceKind.purchaseInvoice,
              box.id, 'Compra a ${box.supplier}'),
        ),
      if (since.chats > 0)
        _Row(
          label: 'Claude contestó',
          value: _count(since.chats, 'chat'),
          touch: widget.touch,
        ),
      if (since.undone.isNotEmpty)
        _Row(
          label: 'No salió',
          value: since.undone.length == 1
              ? since.undone.single
              : _count(since.undone.length, 'cosa'),
          detail: since.undone.length == 1 ? const [] : since.undone,
          tone: roles.warning.accent,
          touch: widget.touch,
        ),
    ];
  }
}

/// «Desde las 14:10» · «Desde ayer 18:40» · «Desde el lun 18:40».
String todaySinceTitle(DateTime from, {required DateTime now}) {
  final words = changeSince(from, now: now);
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

/// La línea cerrada: «$72.000 · 2 bicis · 1 caja · 4 chats».
String todaySinceSummary(TodaySince since) {
  final bikes = since.finished.fold(0, (sum, one) => sum + one.bikes);
  return [
    if (since.amount > 0) jobStepMoney(since.amount.toDouble()),
    if (bikes > 0)
      '${_count(bikes, 'bici')} ${bikes == 1 ? 'lista' : 'listas'}',
    if (since.boxes.isNotEmpty) _count(since.boxes.length, 'caja'),
    if (since.chats > 0) _count(since.chats, 'chat'),
    if (since.undone.isNotEmpty) '${since.undone.length} sin hacer',
  ].join(' · ');
}

String _count(int count, String one) => '$count $one${count == 1 ? '' : 's'}';

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    required this.touch,
    this.also,
    this.detail = const [],
    this.tone,
    this.alsoTone,
    this.onTap,
  });

  final String label;
  final String value;
  final String? also;
  final List<String> detail;
  final Color? tone;
  final Color? alsoTone;
  final bool touch;
  final VoidCallback? onTap;

  static const _atSight = 3;

  List<String> get _first => detail.length <= _atSight + 1
      ? detail
      : [
          ...detail.take(_atSight),
          'y ${detail.length - _atSight} más',
        ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = ConstrainedBox(
      constraints: BoxConstraints(minHeight: touch ? 48 : 42),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset, vertical: 9),
        child: Row(children: [
          Text(
            label,
            style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text.rich(
                  TextSpan(
                    text: value,
                    children: [
                      if (also case final also?)
                        TextSpan(
                          text: ' · $also',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            color: alsoTone ?? scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 14.2,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: tone ?? scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                // Una por línea: un nombre partido no se lee.
                for (final one in _first)
                  Text(
                    one,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 12.8,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 19, color: scheme.onSurfaceVariant),
          ],
        ]),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AISurfaceRule.inner(),
        MergeSemantics(
          child: onTap == null ? body : InkWell(onTap: onTap, child: body),
        ),
      ],
    );
  }
}
