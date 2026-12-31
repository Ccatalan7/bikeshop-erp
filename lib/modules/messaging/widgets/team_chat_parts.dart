import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../services/team_chats.dart';
import '../services/team_people.dart';

/// Una respuesta que falta: el mismo reloj ámbar bajo el mensaje, en la caja de
/// escribir y en la lista.
class TeamWaitsLabel extends StatelessWidget {
  const TeamWaitsLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).warning;
    return Container(
      constraints: const BoxConstraints(minHeight: 32),
      padding: EdgeInsets.fromLTRB(11, 5, trailing == null ? 13 : 8, 5),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.schedule_rounded, size: 16, color: tone.onContainer),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: tone.onContainer,
            ),
          ),
        ),
        if (trailing case final trailing?) ...[
          const SizedBox(width: 6),
          trailing
        ],
      ]),
    );
  }
}

/// Sobre la caja de escribir: el mensaje que sale espera respuesta. Un toque lo
/// saca; para ponerlo está el reloj de la caja.
class TeamWaitsSwitch extends StatelessWidget {
  const TeamWaitsSwitch({super.key, required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          toggled: true,
          child: InkWell(
            key: const ValueKey('team-waits-switch'),
            borderRadius: BorderRadius.circular(99),
            onTap: () => onChanged(false),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: kMinInteractiveDimension),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                child: TeamWaitsLabel(
                  'Espera respuesta',
                  trailing: Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: VinabikeThemeRoles.of(context).warning.onContainer,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Para decir que viene sin escribirlo. No contesta la pregunta: sigue
/// esperando, y deja de insistir.
class TeamQuickReplies extends StatelessWidget {
  const TeamQuickReplies({super.key, required this.onSend});

  final ValueChanged<String>? onSend;

  static const replies = ['Lo reviso', 'Estoy atendiendo'];

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final reply in replies)
        OutlinedButton(
          key: ValueKey('team-quick-$reply'),
          onPressed: onSend == null ? null : () => onSend!(reply),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, kMinInteractiveDimension),
            padding: const EdgeInsets.symmetric(horizontal: 17),
            shape: const StadiumBorder(),
            side: BorderSide(color: tone.border, width: 1.5),
            foregroundColor: tone.onContainer,
            textStyle: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          child: Text(reply),
        ),
    ]);
  }
}

/// Bajo un mensaje: si espera respuesta y, en lo que escribí, si se le avisó y
/// cuándo lo vio.
class TeamMessageFoot extends StatelessWidget {
  const TeamMessageFoot({
    super.key,
    required this.messageId,
    required this.mine,
    required this.chat,
    this.mate,
    this.onRingNow,
    this.now,
  });

  final String messageId;
  final bool mine;
  final TeamChatState chat;
  final TeamPerson? mate;

  /// Que le llegue ya, con el taller cerrado. `false` si no salió.
  final Future<bool> Function()? onRingNow;

  @visibleForTesting
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final question = chat.question(messageId);
    final waits = question != null && question.open;
    final receipt =
        mine && (waits || chat.tells(messageId)) ? chat.sent[messageId] : null;
    final told = receipt == null ? null : _told(context, receipt);
    if (!waits && told == null) return const SizedBox.shrink();
    return Padding(
      key: ValueKey('team-foot-$messageId'),
      padding: const EdgeInsets.fromLTRB(4, 5, 4, 7),
      child: Wrap(
        spacing: 9,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: mine ? WrapAlignment.end : WrapAlignment.start,
        children: [
          if (waits)
            TeamWaitsLabel(mine ? 'Sin contestar' : 'Espera tu respuesta'),
          if (told != null) told,
          if (onRingNow case final ringNow?
              when told != null &&
                  receipt!.waits &&
                  receipt.rangAt == null &&
                  receipt.seenAt == null &&
                  chat.mayRingNow &&
                  mate?.rings == TeamRings.opening)
            _RingNow(onPressed: ringNow),
        ],
      ),
    );
  }

  Widget? _told(BuildContext context, TeamReceipt receipt) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final at = now ?? DateTime.now();
    final person = mate;
    final (icon, text, color) = switch (receipt) {
      TeamReceipt(:final seenAt?) => (
          Icons.done_all_rounded,
          'Visto ${changeWhen(seenAt, now: at)}',
          scheme.primary
        ),
      TeamReceipt(:final rangAt?) => (
          Icons.notifications_active_outlined,
          'Aviso enviado ${changeWhen(rangAt, now: at)}',
          scheme.onSurfaceVariant
        ),
      _ when person == null => (null, '', scheme.onSurfaceVariant),
      _ when person.rings == TeamRings.no => (
          Icons.notifications_off_outlined,
          'No le suena',
          roles.danger.accent
        ),
      // Llegó o acaba de escribir: sale en la próxima pasada.
      _ when receipt.waits && person.rings == TeamRings.now => (
          Icons.schedule_rounded,
          'Avisando',
          scheme.onSurfaceVariant
        ),
      _ when receipt.waits || person.rings == TeamRings.opening => (
          Icons.schedule_rounded,
          _capital(person.ringWords(now: at, short: true)),
          roles.warning.accent
        ),
      _ => (null, '', scheme.onSurfaceVariant),
    };
    if (icon == null) return null;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 17, color: color),
      const SizedBox(width: 5),
      Flexible(
        child: Text(text,
            style: TextStyle(
                fontSize: 13.5, fontWeight: FontWeight.w700, color: color)),
      ),
    ]);
  }

  static String _capital(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// «Avisar ahora»: queda «Avisando» hasta que el aviso sale, y entonces lo
/// reemplaza «Aviso enviado».
class _RingNow extends StatefulWidget {
  const _RingNow({required this.onPressed});

  final Future<bool> Function() onPressed;

  @override
  State<_RingNow> createState() => _RingNowState();
}

class _RingNowState extends State<_RingNow> {
  bool _busy = false;
  Timer? _again;

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  Future<void> _press() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    final told = await widget.onPressed();
    if (!told) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No se pudo avisar')));
    }
    if (!mounted) return;
    if (!told) {
      setState(() => _busy = false);
      return;
    }
    // Si su teléfono no contesta, se puede pedir otra vez.
    _again = Timer(const Duration(minutes: 1), () {
      if (mounted) setState(() => _busy = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      key: const ValueKey('team-ring-now'),
      onPressed: _busy ? null : _press,
      icon: const Icon(Icons.notifications_active_outlined, size: 17),
      label: Text(_busy ? 'Avisando' : 'Avisar ahora'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outline),
        foregroundColor: scheme.primary,
        textStyle: Theme.of(context)
            .textTheme
            .labelLarge
            ?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// En el computador del taller, con la cuenta de alguien que ya salió: lo que
/// le escriben está en su celular. Lo de atrás es un dibujo: aquí no se carga
/// ni una palabra.
class TeamCover extends StatelessWidget {
  const TeamCover({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget shape(double width, {required bool mine}) => Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: width,
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: mine
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
        );
    return Semantics(
      container: true,
      label: 'Sólo en su celular',
      child: ExcludeSemantics(
        child: ClipRect(
          key: const ValueKey('team-cover'),
          child: Stack(fit: StackFit.expand, children: [
            SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(18),
              child: Column(children: [
                for (final (width, mine) in const [
                  (.62, false),
                  (.54, true),
                  (.7, false),
                  (.48, true),
                  (.58, false),
                ]) ...[
                  shape(width, mine: mine),
                  const SizedBox(height: 16),
                ],
              ]),
            ),
            Center(
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                        color: scheme.inverseSurface, shape: BoxShape.circle),
                    child: Icon(Icons.lock_rounded,
                        size: 44, color: scheme.onInverseSurface),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 11),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.smartphone_rounded,
                          size: 22, color: scheme.onSurface),
                      const SizedBox(width: 9),
                      Text('Sólo en su celular',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface)),
                    ]),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
