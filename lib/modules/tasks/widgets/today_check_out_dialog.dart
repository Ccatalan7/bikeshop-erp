import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/today_turn.dart';
import '../services/today_handoff_service.dart';
import 'today_handoff_page.dart';
import 'today_handoff_parts.dart';

/// Al marcar la salida: primero queda la hora, y debajo lo de hoy con a quién
/// pasárselo. Es el momento seguro: la salida se marca siempre, y de cada 10
/// salidas la línea de «Hoy» no alcanza a verse en una o dos.
///
/// La salida ya está guardada cuando esto se abre. Si no hay a quién, o ya se
/// pasó todo, sólo confirma la hora.
class TodayCheckOutDialog extends StatefulWidget {
  const TodayCheckOutDialog({
    super.key,
    required this.employeeId,
    required this.name,
    this.at,
    this.clock = DateTime.now,
  });

  final String employeeId;
  final String name;

  /// La hora que quedó marcada.
  final DateTime? at;
  final DateTime Function() clock;

  /// ¿Hay algo que ofrecerle a [employeeId]? Apagado, o si no tiene cuenta, no.
  static bool isOffered(BuildContext context, String? employeeId) =>
      context.read<AgentTodayController?>()?.today?.team?.person(employeeId) !=
      null;

  @override
  State<TodayCheckOutDialog> createState() => _TodayCheckOutDialogState();
}

class _TodayCheckOutDialogState extends State<TodayCheckOutDialog> {
  late final DateTime _at = widget.at ?? widget.clock();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Vuelve a leer con la salida ya marcada. Una lectura que venía de antes
  /// todavía la cuenta adentro: se pide otra, y nunca se la deja esperando.
  Future<void> _load() async {
    final today = context.read<AgentTodayController>();
    try {
      await () async {
        for (var turn = 0; turn < 2; turn++) {
          await today.refresh(quiet: true);
          final person = today.today?.team?.person(widget.employeeId);
          if (person == null || !person.isHere) return;
        }
      }()
          .timeout(const Duration(seconds: 6));
    } on TimeoutException {
      // Con lo que ya se sabía.
    }
    if (mounted) setState(() => _loading = false);
  }

  bool _offers(AgentTodayController controller) {
    final today = controller.today;
    final giver = today?.team?.person(widget.employeeId);
    final next = today?.team?.person(giver?.nextId);
    if (today == null || next == null) return false;
    return TodayTurn.suggested(today, giver: giver)
        .any((card) => TodayTurn.canTake(next, card));
  }

  /// Se decide una vez: al pasarlo todo ya no queda qué ofrecer, y lo que se
  /// pasó tiene que seguir a la vista con su «Deshacer».
  bool? _shows;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    if (!_loading) _shows ??= _offers(controller);
    final shows = _shows ?? false;
    final screen = MediaQuery.sizeOf(context);
    final narrow = screen.width < 600;
    void close() => Navigator.of(context).pop();
    return Dialog(
      key: const ValueKey('today-check-out'),
      clipBehavior: Clip.antiAlias,
      insetPadding: narrow
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 16)
          : const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Clocked(
              name: widget.name,
              at: agentTodayClock(_at),
              onClose: shows ? close : null,
            ),
            if (_loading)
              const LinearProgressIndicator(minHeight: 2)
            else if (shows)
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.min(620, screen.height * 0.72),
                  ),
                  child: TodayHandoffPage(
                    shrinks: true,
                    giverId: widget.employeeId,
                    source: TodayHandoffSource.clock,
                    clock: widget.clock,
                    onClose: close,
                    closeLabel: 'Salir',
                  ),
                ),
              ),
            if (!shows)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: TodayBigButton(
                  key: const ValueKey('today-check-out-close'),
                  label: 'OK',
                  onPressed: close,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Quién salió y a qué hora.
class _Clocked extends StatelessWidget {
  const _Clocked({required this.name, required this.at, this.onClose});

  final String name;
  final String at;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = VinabikeThemeRoles.of(context).success;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 16),
      child: Row(
        children: [
          DecoratedBox(
            decoration:
                BoxDecoration(shape: BoxShape.circle, color: tone.container),
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Icon(Icons.check, size: 25, color: tone.accent),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Salida registrada',
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.35,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$name · $at',
                    style: TextStyle(
                      fontSize: 14.3,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onClose != null)
            AILink(
              key: const ValueKey('today-check-out-leave'),
              label: 'Salir',
              touch: true,
              color: scheme.onSurface,
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}
