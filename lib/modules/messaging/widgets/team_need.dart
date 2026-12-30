import 'package:flutter/material.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../ai_assistant/models/ai_assistant_reference.dart';
import '../../ai_assistant/services/ai_assistant_reference_picker.dart';
import '../../ai_assistant/utils/cited_records.dart';
import '../../bikeshop/services/job_parts_service.dart';
import '../../bikeshop/widgets/job_parts_forms.dart';
import '../../bikeshop/widgets/job_parts_panel.dart';
import '../../inventory/widgets/stock_count_parts.dart' show StockCountPhoto;
import '../../purchases/models/stock_need_copy.dart' show stockProductName;
import '../services/team_cards.dart';
import '../services/team_chats.dart';
import '../services/team_people.dart';
import '../utils/team_wants.dart';
import 'team_about_card.dart';

// «Hay que pedirle dos cámaras»: del mensaje a «Por pedir» de ese trabajo, y en
// el mensaje, en qué va.

/// Lo que quedó por pedir desde un mensaje. Se toca y abre los repuestos del
/// trabajo, donde se pide o se corrige.
class TeamNeedRow extends StatelessWidget {
  const TeamNeedRow({
    super.key,
    required this.need,
    required this.onOpen,
    this.sunken = false,
    this.now,
  });

  final TeamNeed need;
  final VoidCallback onOpen;

  /// Sobre algo del mismo color que la página: en lo que escribe el otro.
  final bool sunken;

  @visibleForTesting
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final name = stockProductName(need.name);
    final who = need.mine || need.step != TeamNeedStep.missing
        ? null
        : TeamPeople.shared.of(need.by)?.name;
    return _NeedLine(
      face: StockCountPhoto(url: need.photo),
      title: need.quantity > 1 ? '${need.quantity} × $name' : name,
      state: need.words(now: now ?? DateTime.now()),
      detail: who == null ? '' : ' · lo anotó $who',
      ink: switch (need.step) {
        TeamNeedStep.missing => roles.warning.accent,
        TeamNeedStep.ordered || TeamNeedStep.coming => roles.info.accent,
        _ => roles.success.accent,
      },
      sunken: sunken,
      onTap: onOpen,
    );
  }
}

/// El mensaje dice que hay que pedir algo y nadie lo ha anotado.
class TeamNeedOffer extends StatelessWidget {
  const TeamNeedOffer({
    super.key,
    required this.wanted,
    required this.onTap,
    this.sunken = false,
  });

  final TeamWanted wanted;
  final VoidCallback onTap;
  final bool sunken;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _NeedLine(
      face: Container(
        width: StockCountPhoto.size,
        height: StockCountPhoto.size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(Icons.add_shopping_cart_rounded,
            size: 22, color: scheme.onPrimaryContainer),
      ),
      title: wanted.title,
      state: 'Anotar por pedir',
      ink: scheme.primary,
      sunken: sunken,
      onTap: onTap,
    );
  }
}

class _NeedLine extends StatelessWidget {
  const _NeedLine({
    required this.face,
    required this.title,
    required this.state,
    required this.ink,
    required this.sunken,
    required this.onTap,
    this.detail = '',
  });

  final Widget face;
  final String title;
  final String state;
  final String detail;
  final Color ink;
  final bool sunken;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      label: '$title, $state$detail',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: sunken ? scheme.surfaceContainerHigh : scheme.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              face,
              const SizedBox(width: 11),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: state,
                          style: TextStyle(
                              color: ink, fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: detail),
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Los repuestos del trabajo de [need]: ahí se pide, se corrige o se saca.
Future<void> openTeamNeed(
  BuildContext context,
  String chatId,
  TeamNeed need,
  WorkspaceManager? workspaces,
) async {
  await showJobParts(
    context,
    jobId: need.jobId,
    onOpenJob: () => workspaces?.openRecord(AIAssistantReference(
      kind: AIAssistantReferenceKind.workshopJob,
      id: need.jobId,
      label: '',
    )),
  );
  TeamChats.shared.changed(chatId);
}

/// Anota en un trabajo lo que dice un mensaje: cuál trabajo, si no lo dice, y
/// qué repuesto del catálogo.
Future<void> showTeamNeed(
  BuildContext context, {
  required String chatId,
  required String messageId,
  AIAssistantReference? about,
  TeamWanted? wanted,
}) {
  final phone = ResponsiveViewport.usesCompactShell(context);
  final sheet = TeamNeedSheet(
    chatId: chatId,
    messageId: messageId,
    job: about?.kind == AIAssistantReferenceKind.workshopJob ? about : null,
    wanted: wanted,
    touch: phone,
  );
  return showDialog<void>(
    context: context,
    builder: (_) => phone
        ? Dialog.fullscreen(child: SafeArea(child: sheet))
        : Dialog(
            clipBehavior: Clip.antiAlias,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440, maxHeight: 640),
              child: sheet,
            ),
          ),
  );
}

class TeamNeedSheet extends StatefulWidget {
  const TeamNeedSheet({
    super.key,
    required this.chatId,
    required this.messageId,
    required this.touch,
    this.job,
    this.wanted,
    this.onSearch,
  });

  final String chatId;
  final String messageId;
  final bool touch;
  final AIAssistantReference? job;
  final TeamWanted? wanted;

  /// Costura de prueba.
  final JobPartsSearch? onSearch;

  @override
  State<TeamNeedSheet> createState() => _TeamNeedSheetState();
}

class _TeamNeedSheetState extends State<TeamNeedSheet> {
  late AIAssistantReference? _job = widget.job;
  late final AIAssistantReferencePicker _picker =
      AIAssistantReferencePicker(search: TeamCards.shared.findJobs);
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (_job == null) _picker.show('', open: const []);
  }

  @override
  void dispose() {
    _picker.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _save(String name, String? productId, double quantity) async {
    final job = _job!;
    await TeamChats.shared.note(
      widget.chatId,
      widget.messageId,
      jobId: job.id,
      name: name,
      productId: productId,
      quantity: quantity,
    );
    // La tabla y la ficha del trabajo lo muestran al tiro.
    await JobPartsService.shared.loadJob(job.id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = widget.touch ? 20.0 : 18.0;
    final job = _job;
    final wanted = widget.wanted;
    return Column(
      mainAxisSize: widget.touch ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, 10, 6, 6),
          child: Row(children: [
            Expanded(
              child: Text(
                'Por pedir',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Cerrar',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded),
            ),
          ]),
        ),
        if (job != null) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 10),
            child: TeamAboutCard(
              about: job,
              onRemove: () => setState(() {
                _job = null;
                _picker.show('', open: const []);
              }),
            ),
          ),
          Flexible(
            fit: widget.touch ? FlexFit.tight : FlexFit.loose,
            child: JobPartsNote(
              jobId: job.id,
              touch: widget.touch,
              initialText: wanted?.search ?? '',
              initialQuantity: wanted?.quantity ?? 1,
              actionLabel: 'Anotar',
              onSearch: widget.onSearch,
              onSave: _save,
              onNoted: () async {
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ),
        ] else ...[
          Padding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 6),
            child: VbSearchField(
              fieldKey: const ValueKey('team-need-job-search'),
              controller: _search,
              hint: 'Buscar el trabajo',
              height: widget.touch ? VbSearchField.touchHeight : 40,
              onChanged: (text) => _picker.show(text, open: const []),
              onClear: () {
                _search.clear();
                _picker.show('', open: const []);
              },
            ),
          ),
          Flexible(
            fit: widget.touch ? FlexFit.tight : FlexFit.loose,
            child: ListenableBuilder(
              listenable: _picker,
              builder: (context, _) => Align(
                alignment: Alignment.topCenter,
                heightFactor: widget.touch ? null : 1,
                child: TeamAboutRows(
                  picker: _picker,
                  touch: widget.touch,
                  onPick: (option) => setState(() {
                    _job = option.reference;
                    _picker.close();
                  }),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
