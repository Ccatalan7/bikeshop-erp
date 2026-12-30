import 'package:flutter/material.dart';

import '../../modules/bikeshop/models/bikeshop_models.dart';
import '../services/program_part.dart';
import '../services/right_toolbar_service.dart';
import '../utils/site_fonts.dart';
import 'program_part_view.dart';
import 'toolbar_panels_bundled.dart' deferred as panels;

/// Con las letras del sitio, que lleva la ficha de una bici abierta en un chat.
final _part = ProgramPart(
  'panels',
  () => Future.wait([panels.loadLibrary(), loadSiteFonts()]),
);

final List<ProgramPart> toolbarPanelParts = [_part];

Widget toolbarPanel(ToolbarTool tool) => ProgramPartView(
      part: _part,
      builder: (_) => panels.toolbarPanel(tool),
    );

Widget assistantToolbarPanel({
  required List<MechanicJob> jobs,
  bool jobsAreCurrentView = false,
  String? jobsScopeLabel,
}) =>
    ProgramPartView(
      part: _part,
      builder: (_) => panels.assistantToolbarPanel(
        jobs: jobs,
        jobsAreCurrentView: jobsAreCurrentView,
        jobsScopeLabel: jobsScopeLabel,
      ),
    );

Widget todaySheetTitle({TextStyle? style}) =>
    _inHeader((_) => panels.todaySheetTitle(style: style));

Widget todaySheetArrows() => _inHeader((_) => panels.todaySheetArrows());

Widget assistantHeaderActions({required double room}) =>
    _inHeader((_) => panels.assistantHeaderActions(room: room));

Widget compactInboxPanel(
  ToolbarTool tool, {
  required ValueChanged<bool> onConversationVisibilityChanged,
}) =>
    ProgramPartView(
      part: _part,
      builder: (_) => panels.compactInboxPanel(
        tool,
        onConversationVisibilityChanged: onConversationVisibilityChanged,
      ),
    );

Widget globalSearchPanel({TextEditingController? sharedText}) =>
    ProgramPartView(
      part: _part,
      // Encima de la página y su velo: sin fondo, el aviso no se leía.
      frame: (context, body) => Center(
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(width: 320, height: 240, child: body),
        ),
      ),
      builder: (_) => panels.globalSearchPanel(sharedText: sharedText),
    );

/// El encabezado no muestra la espera ni el aviso: ya los muestra el panel.
Widget _inHeader(WidgetBuilder builder) => ProgramPartView(
      part: _part,
      frame: (_, __) => const SizedBox.shrink(),
      builder: builder,
    );
