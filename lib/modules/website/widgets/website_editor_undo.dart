import 'package:flutter/material.dart';

import '../providers/website_edit_mode_provider.dart';

/// Takes a section out of the page at once, from any place that offers it
/// (its bar, its key, the list of sections, the phone's dock), as the
/// editors people know do: what brings it back is «Deshacer».
void removeWebsiteBlock(
  BuildContext context, {
  required WebsiteEditModeProvider provider,
  required String blockId,
}) {
  final before = provider.blocks.length;
  provider.deleteBlock(blockId);
  if (provider.blocks.length == before) return;
  offerWebsiteUndo(context, provider, done: 'Sección eliminada');
}

/// Says what was [done] to the page and offers to take it back, while it is
/// the last thing done to it.
void offerWebsiteUndo(
  BuildContext context,
  WebsiteEditModeProvider provider, {
  required String done,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final epoch = provider.pageDocumentEpoch;
  final session = provider.documentSessionRevision;
  var offered = true;
  messenger.removeCurrentSnackBar();
  final shown = messenger.showSnackBar(
    SnackBar(
      content: Text(done),
      duration: const Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () {
          offered = false;
          provider.undo();
        },
      ),
    ),
  );
  // With another change «Deshacer» would take back that one instead.
  void changed() {
    if (!offered ||
        provider.pageDocumentEpoch == epoch &&
            provider.documentSessionRevision == session) {
      return;
    }
    offered = false;
    shown.close();
  }

  provider.addListener(changed);
  shown.closed.whenComplete(() {
    offered = false;
    provider.removeListener(changed);
  });
}
