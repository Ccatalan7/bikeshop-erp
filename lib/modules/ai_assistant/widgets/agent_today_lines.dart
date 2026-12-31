part of 'agent_today_view.dart';

/// Una línea que se abre y dice qué trae adentro: «14 más · 5 en el taller»,
/// «10 hechas hoy · 12 automáticas». Sin espacio nombra menos, y nunca corta una
/// a la mitad. Sin [open], lleva a otra página.
class _OpensLine extends StatelessWidget {
  const _OpensLine({
    super.key,
    required this.title,
    required this.facts,
    required this.touch,
    required this.onToggle,
    this.open,
    this.icon,
    this.tone,
    this.below,
  });

  final String title;
  final List<String> facts;

  /// Lo que tiene que leerse aunque el panel sea angosto: va bajo el título.
  final String? below;
  final bool? open;
  final bool touch;
  final VoidCallback onToggle;
  final IconData? icon;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.3,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: touch ? 52 : 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AISurface.inset,
              vertical: 6,
            ),
            child: Row(children: [
              AgentTodayLineIcon(icon, color: tone),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AgentTodayWhole(
                      maxLines: 1,
                      style: quiet,
                      spans: [
                        TextSpan(
                          text: title,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        for (final fact in facts) TextSpan(text: fact),
                      ],
                    ),
                    if (below case final below?)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(below, style: quiet),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                switch (open) {
                  true => Icons.expand_less,
                  false => Icons.expand_more,
                  null => Icons.chevron_right,
                },
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Lo recién resuelto, en el lugar de su fila: en qué quedó y «Deshacer», donde
/// estaba su botón.
class _ReceiptRow extends StatefulWidget {
  const _ReceiptRow({
    super.key,
    required this.receipt,
    required this.title,
    required this.left,
    required this.touch,
    required this.sheet,
  });

  final AgentTodayReceipt receipt;
  final String title;

  /// Cuánto le queda a la vista.
  final Duration left;
  final bool touch;
  final AgentTodaySheet sheet;

  @override
  State<_ReceiptRow> createState() => _ReceiptRowState();
}

class _ReceiptRowState extends State<_ReceiptRow> {
  late final Timer _until = Timer(widget.left, () {
    // A medio deshacer, su lugar sigue siendo suyo.
    if (!_undoing) widget.sheet.forget(widget.receipt);
  });
  bool _undoing = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _until;
  }

  @override
  void dispose() {
    _until.cancel();
    super.dispose();
  }

  Future<void> _undo() async {
    if (_undoing) return;
    setState(() {
      _undoing = true;
      _problem = null;
    });
    String? problem;
    try {
      problem = await widget.receipt.outcome.undo!();
    } finally {
      if (mounted) {
        setState(() {
          _undoing = false;
          _problem = problem;
        });
      }
    }
    if (problem == null) widget.sheet.takeBack(widget.receipt.item.key);
  }

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    final outcome = widget.receipt.outcome;
    return Semantics(
      liveRegion: true,
      container: true,
      child: ColoredBox(
        color: tone.container,
        child: agentTodayRow(
          context,
          icon: Icons.check,
          iconColor: tone.accent,
          title: widget.title,
          facts: _problem == null
              ? [
                  AgentTodayFact(outcome.title, step: true),
                  if (outcome.detail case final detail?) AgentTodayFact(detail),
                ]
              : [AgentTodayFact(_problem!, urgent: true)],
          touch: widget.touch,
          showAllText: false,
          button: outcome.undo == null
              ? null
              : AIRowButton(
                  key: const ValueKey('agent-today-receipt-undo'),
                  label: 'Deshacer',
                  busy: _undoing,
                  touch: widget.touch,
                  width: agentTodayButtonWidth(touch: widget.touch),
                  background: Color.lerp(tone.container, tone.accent, .16),
                  foreground: tone.onContainer,
                  semanticLabel: 'Deshacer: ${widget.title}',
                  onPressed: () => unawaited(_undo()),
                ),
        ),
      ),
    );
  }
}
