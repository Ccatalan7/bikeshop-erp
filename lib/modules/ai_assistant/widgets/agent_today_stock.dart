import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../purchases/models/stock_need.dart';
import '../../purchases/widgets/stock_controls.dart';
import '../models/agent_today.dart';
import '../services/agent_today_controller.dart';

/// Los insumos que se miran en el estante: una piola o un parche se gasta sin
/// que nada lo descuente. La lista se queda quieta mientras se marca; lo mirado
/// sale cuando se vuelve a abrir.
class AgentTodayShelf extends StatefulWidget {
  const AgentTodayShelf({super.key, required this.needs});

  final List<AgentTodayNeed> needs;

  @override
  State<AgentTodayShelf> createState() => _AgentTodayShelfState();
}

class _AgentTodayShelfState extends State<AgentTodayShelf> {
  late final List<AgentTodayNeed> _needs = widget.needs;
  final Map<String, StockSeen> _seen = {};
  final Set<String> _failed = {};

  Future<void> _check(AgentTodayNeed need, StockSeen seen) async {
    final before = _seen[need.key];
    setState(() {
      _seen[need.key] = seen;
      _failed.remove(need.key);
    });
    try {
      await context.read<AgentTodayController>().checkShelf(need.key, seen);
    } catch (error) {
      debugPrint('[AgentToday] shelf failed: $error');
      if (!mounted) return;
      setState(() {
        if (before == null) {
          _seen.remove(need.key);
        } else {
          _seen[need.key] = before;
        }
        _failed.add(need.key);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Column(
      children: [
        for (final (index, need) in _needs.indexed)
          _StockLine(
            label: need.label,
            divider: index > 0,
            touch: touch,
            detail: _failed.contains(need.key) ? 'No se guardó' : null,
            trailing: StockSeenControl(
              value: _seen[need.key],
              label: need.label,
              touch: touch,
              onChanged: (seen) => _check(need, seen),
            ),
          ),
      ],
    );
  }
}

/// Lo que se está acabando, para no prometerlo.
class AgentTodayShortList extends StatelessWidget {
  const AgentTodayShortList({super.key, required this.needs});

  final List<AgentTodayNeed> needs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final (index, need) in needs.indexed)
          _StockLine(
            label: need.label,
            divider: index > 0,
            trailing: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: need.have <= 0 ? 'No queda' : 'Quedan ${need.have}',
                  style: need.have <= 0
                      ? TextStyle(
                          color: stockUrgentInk(context),
                          fontWeight: FontWeight.w700,
                        )
                      : null,
                ),
                if (need.coming > 0) TextSpan(text: ' · vienen ${need.coming}'),
              ]),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _StockLine extends StatelessWidget {
  const _StockLine({
    required this.label,
    required this.divider,
    required this.trailing,
    this.detail,
    this.touch = false,
  });

  final String label;
  final bool divider;
  final Widget trailing;
  final String? detail;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: BoxConstraints(minHeight: touch ? 58 : 42),
      decoration: divider
          ? BoxDecoration(
              border: Border(
                top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
              ),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: touch ? 14 : 13.2,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    style: TextStyle(
                      fontSize: 12.2,
                      color: stockUrgentInk(context),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );
  }
}
