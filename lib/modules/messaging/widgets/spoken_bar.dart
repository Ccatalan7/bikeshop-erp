import 'package:flutter/material.dart';

import '../services/spoken_draft.dart';
import 'chat_voice_recorder.dart';

/// En el lugar del campo mientras alguien habla o lo dicho se está escribiendo.
/// Sus botones los pone quien la muestra.
class SpokenBar extends StatelessWidget {
  const SpokenBar({super.key, required this.draft, this.minHeight = 68});

  final SpokenDraft draft;

  /// El del campo que reemplaza: así lo de abajo no salta.
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final recording = draft.stage == SpokenStage.recording;
    final failed = draft.stage == SpokenStage.failed;
    final words = TextStyle(
      fontSize: 15,
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      color: failed ? scheme.error : scheme.onSurface,
    );
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: recording || failed ? scheme.error : scheme.outlineVariant,
          width: recording ? 1.6 : 1,
        ),
      ),
      child: Row(children: [
        SizedBox.square(
          dimension: 20,
          child: Center(
            child: switch (draft.stage) {
              SpokenStage.failed =>
                Icon(Icons.cloud_off_outlined, size: 20, color: scheme.error),
              SpokenStage.writing => const Padding(
                  padding: EdgeInsets.all(2),
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              _ => Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: scheme.error,
                    shape: BoxShape.circle,
                  ),
                ),
            },
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          // Se avisa el cambio, no cada segundo del reloj.
          child: Semantics(
            liveRegion: true,
            child: Text(
              switch (draft.stage) {
                SpokenStage.failed => draft.problem ?? 'No se pudo escribir',
                SpokenStage.writing => 'Escribiendo',
                _ => 'Grabando',
              },
              style: words,
            ),
          ),
        ),
        const SizedBox(width: 8),
        ExcludeSemantics(
          child: Text(
            ChatVoiceRecordingBar.clock(draft.elapsed),
            style: words.copyWith(
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ]),
    );
  }
}
