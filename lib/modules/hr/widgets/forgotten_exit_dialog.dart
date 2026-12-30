import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../tasks/widgets/today_handoff_parts.dart';
import '../models/staff_clock.dart';

/// Al marcar la entrada de quien no marcó su salida otro día: a qué hora se fue,
/// con una sugerida que se cambia ahí mismo. Las dos se marcan de una vez.
///
/// `leftAt` nulo es «sin la hora»: entra igual y esa jornada queda por revisar.
/// Una respuesta nula es que canceló, y no se marca nada.
Future<({DateTime? leftAt})?> askForgottenExit(
  BuildContext context, {
  required String name,
  required ForgottenExit forgot,
  DateTime Function() clock = DateTime.now,
}) =>
    showDialog<({DateTime? leftAt})>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          ForgottenExitDialog(name: name, forgot: forgot, clock: clock),
    );

class ForgottenExitDialog extends StatefulWidget {
  const ForgottenExitDialog({
    super.key,
    required this.name,
    required this.forgot,
    this.clock = DateTime.now,
  });

  final String name;
  final ForgottenExit forgot;
  final DateTime Function() clock;

  @override
  State<ForgottenExitDialog> createState() => _ForgottenExitDialogState();
}

class _ForgottenExitDialogState extends State<ForgottenExitDialog> {
  static const _quarter = Duration.millisecondsPerHour ~/ 4;

  late DateTime? _out = _forgot.out;

  /// La que se eligió es de antes de su entrada.
  bool _tooSoon = false;

  ForgottenExit get _forgot => widget.forgot;

  void _set(DateTime out) => setState(() {
        _tooSoon = !_forgot.fits(out);
        if (!_tooSoon) _out = out;
      });

  /// El cuarto de hora que sigue, o el de antes. Nulo si ya no es de esa jornada.
  DateTime? _next({required bool later}) {
    final from = (_out ?? _forgot.since).millisecondsSinceEpoch;
    final step = later ? from ~/ _quarter + 1 : (from - 1) ~/ _quarter;
    final out =
        DateTime.fromMillisecondsSinceEpoch(step * _quarter, isUtc: true);
    return _forgot.fits(out) ? out : null;
  }

  /// Desde la hora de ese momento: dos toques seguidos son dos pasos.
  VoidCallback? _step({required bool later}) => _next(later: later) == null
      ? null
      : () {
          if (_next(later: later) case final out?) _set(out);
        };

  Future<void> _pick() async {
    final from = shopTime(_out ?? _forgot.since);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: from.hour, minute: from.minute),
      initialEntryMode: todayTouch(context)
          ? TimePickerEntryMode.dial
          : TimePickerEntryMode.input,
      helpText: _forgot.title(widget.clock()),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      _set(_forgot.at(picked.hour, picked.minute));
    }
  }

  static String _hour(DateTime at) {
    final time = shopTime(at);
    return '${time.hour}:${time.minute.toString().padLeft(2, '0')}';
  }

  /// De dónde sale la hora, mientras nadie la cambie, y cuánto trabajó con ella.
  String get _under {
    if (_tooSoon) return 'Antes de su entrada';
    final out = _out;
    if (out == null) return 'Sin hora';
    final minutes = out.difference(_forgot.since).inMinutes;
    return [
      if (_forgot.out?.isAtSameMomentAs(out) ?? false)
        _forgot.isUsual
            ? 'Su hora de los ${_plural(_forgot.weekday)}'
            : 'Hora de cierre',
      [
        if (minutes >= 60) '${minutes ~/ 60} h',
        if (minutes % 60 > 0 || minutes == 0) '${minutes % 60} min',
      ].join(' '),
    ].join(' · ');
  }

  /// «los martes», «los sábados».
  static String _plural(String weekday) =>
      weekday.endsWith('s') ? weekday : '${weekday}s';

  void _answer(DateTime? leftAt) =>
      Navigator.of(context).pop<({DateTime? leftAt})>((leftAt: leftAt));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final out = _out;
    return Dialog(
      key: const ValueKey('forgotten-exit'),
      clipBehavior: Clip.antiAlias,
      insetPadding: narrow
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 16)
          : const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _forgot.title(widget.clock()),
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
                              '${widget.name} · entró a las '
                              '${_hour(_forgot.since)}',
                              style: TextStyle(
                                fontSize: 14.3,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('forgotten-exit-cancel'),
                      tooltip: 'Cancelar',
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      icon: const Icon(Icons.close_rounded),
                      color: scheme.onSurfaceVariant,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Row(
                  children: [
                    _Step(
                      key: const ValueKey('forgotten-exit-earlier'),
                      icon: Icons.remove_rounded,
                      tooltip: '15 minutos antes',
                      onPressed: _step(later: false),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Hour(
                        hour: out == null ? '--:--' : _hour(out),
                        onPressed: _pick,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _Step(
                      key: const ValueKey('forgotten-exit-later'),
                      icon: Icons.add_rounded,
                      tooltip: '15 minutos después',
                      onPressed: _step(later: true),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _under,
                    key: const ValueKey('forgotten-exit-under'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.3,
                      color: _tooSoon
                          ? roles.danger.accent
                          : scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: TodayBigButton(
                  key: const ValueKey('forgotten-exit-save'),
                  label: 'Guardar y entrar',
                  onPressed: out == null ? null : () => _answer(out),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: TodayBigButton(
                  key: const ValueKey('forgotten-exit-unknown'),
                  quiet: true,
                  label: 'Entrar sin la hora',
                  onPressed: () => _answer(null),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un cuarto de hora antes o después.
class _Step extends StatelessWidget {
  const _Step({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 26,
      constraints: const BoxConstraints.tightFor(width: 60, height: 68),
      style: IconButton.styleFrom(
        backgroundColor: scheme.surfaceContainerHigh,
        foregroundColor: scheme.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      icon: Icon(icon),
    );
  }
}

/// La hora. También se escribe: con el mismo fondo que los pasos se ve que se toca.
class _Hour extends StatelessWidget {
  const _Hour({required this.hour, required this.onPressed});

  final String hour;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Cambiar la hora',
      child: Semantics(
        button: true,
        liveRegion: true,
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: const ValueKey('forgotten-exit-hour'),
            onTap: onPressed,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              height: 68,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  hour,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 44,
                    height: 1.1,
                    letterSpacing: -1.2,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
