import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/store_document_style.dart';
import 'package:vinabike_public_core/public_store/documents/workshop_paper.dart'
    show workshopPhone;

import '../../../shared/services/return_navigation.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/main_layout.dart';
import '../services/job_reception_service.dart';
import '../services/quick_review_service.dart';
import '../widgets/bike_arrival_sheet.dart';
import '../widgets/hand_signature_pad.dart';

String jobReceptionRoute(String jobId) =>
    '/taller/pegas/firma/${Uri.encodeComponent(jobId)}';

/// «Condiciones y firma» (lienzo «Documentos para el cliente»,
/// `FirmaEnElMeson`, dueño, 2026-12-23): los plazos que el cliente acepta al
/// dejar su bici, cómo llegó, y su firma con el dedo; o el envío por WhatsApp,
/// donde la acepta con un botón. Una vez aceptada, muestra con qué.
///
/// No detiene nada: el trabajo ya está recibido, y volver sin firmar lo deja
/// por aceptar.
class JobReceptionPage extends StatefulWidget {
  const JobReceptionPage({
    super.key,
    required this.jobId,
    this.store = const SupabaseJobReceptionStore(),
    this.pendingReviews,
    this.preview,
    this.includeWorkspaceShell = true,
  });

  final String jobId;
  final bool includeWorkspaceShell;

  /// Los reemplaza una prueba.
  final JobReceptionStore store;
  final Future<List<QuickReviewTask>> Function(String jobId)? pendingReviews;
  final Widget Function(JobReceptionPdfInput paper)? preview;

  @override
  State<JobReceptionPage> createState() => _JobReceptionPageState();
}

enum _Doing { sign, send, note }

class _JobReceptionPageState extends State<JobReceptionPage> {
  final _ink = HandSignatureController();

  JobReception? _now;
  List<BikeArrival> _arrivals = const [];
  String? _problem;

  _Doing? _doing;

  /// Lo último que pasó, sobre los botones: un aviso flotante los taparía.
  String? _notice;
  bool _noticeIsGood = false;

  /// Se mandó desde aquí: ya se puede salir.
  bool _sentHere = false;

  /// Las bicis de este trabajo con su diagnóstico por hacer, al terminar.
  List<QuickReviewTask> _toReview = const [];

  Future<void> Function()? _silence;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(widget.store.listen(widget.jobId, _lookAgain).then((silence) {
      mounted ? _silence = silence : unawaited(silence());
    }, onError: (Object error) {
      debugPrint('Sin aviso en vivo de la recepción: $error');
    }));
  }

  @override
  void dispose() {
    if (_silence case final silence?) unawaited(silence());
    _ink.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _problem = null);
    try {
      final (reception, arrivals) = await (
        widget.store.open(widget.jobId),
        widget.store.arrivals(widget.jobId),
      ).wait;
      if (!mounted) return;
      setState(() {
        _now = reception;
        _arrivals = arrivals;
      });
    } on Object catch (error) {
      debugPrint('No se abrió la recepción: $error');
      if (mounted) setState(() => _problem = 'No se pudo abrir');
    }
  }

  /// Se aceptó por otro lado: con el botón del mensaje o en otro equipo.
  Future<void> _lookAgain() async {
    if (_reading || _doing != null || _now == null) return;
    _reading = true;
    try {
      final fresh = await widget.store.read(widget.jobId);
      if (!mounted) return;
      setState(() {
        // Ya aceptada, lo que se decía del envío quedó atrás.
        if (fresh.accepted && _now?.accepted != true) _notice = null;
        _now = fresh;
      });
    } on Object catch (error) {
      debugPrint('No se releyó la recepción: $error');
    } finally {
      _reading = false;
    }
  }

  /// Una cosa a la vez, y lo dibujado se queda si no resulta.
  Future<void> _do(_Doing what, Future<JobReception> Function() call) async {
    if (_doing != null) return;
    setState(() {
      _doing = what;
      _notice = null;
    });
    try {
      final fresh = await call();
      if (!mounted) return;
      setState(() => _now = fresh);
      _after(what, fresh);
    } on Object catch (error) {
      debugPrint('Recepción (${what.name}): $error');
      if (!mounted) return;
      _say(receptionProblem(error));
      // Cambió lo que se mostraba, o alguien la aceptó antes.
      unawaited(widget.store.open(widget.jobId).then((fresh) {
        if (mounted) setState(() => _now = fresh);
      }, onError: (Object _) {}));
    } finally {
      if (mounted) setState(() => _doing = null);
    }
  }

  void _after(_Doing what, JobReception fresh) {
    switch (what) {
      case _Doing.sign:
        unawaited(HapticFeedback.mediumImpact());
        _ink.clear();
        unawaited(_findReviews());
      case _Doing.send:
        final sent = fresh.sent == true;
        _sentHere = _sentHere || sent;
        _say(
            sent
                ? 'Enviada por WhatsApp'
                : receptionSendProblem(fresh.sendReason),
            good: sent || fresh.sendReason == 'waiting_template');
      case _Doing.note:
        break;
    }
  }

  void _say(String text, {bool good = false}) => setState(() {
        _notice = text;
        _noticeIsGood = good;
      });

  Future<void> _sign() async {
    final signature = _ink.value;
    final now = _now;
    if (signature == null || now?.paper == null) return;
    await _do(_Doing.sign, () => widget.store.sign(now!, signature));
  }

  Future<void> _send() =>
      _do(_Doing.send, () => widget.store.send(widget.jobId));

  Future<void> _note(BikeArrival arrival) async {
    final noted = await showBikeArrivalSheet(context, arrival);
    if (noted == null || !mounted) return;
    await _do(_Doing.note, () async {
      final fresh = await widget.store.note(widget.jobId, noted);
      _arrivals = [
        for (final one in _arrivals) one.bikeId == noted.bikeId ? noted : one,
      ];
      return fresh;
    });
  }

  Future<void> _findReviews() async {
    try {
      final find =
          widget.pendingReviews ?? QuickReviewService.shared.pendingForJob;
      final pending = await find(widget.jobId);
      if (mounted) setState(() => _toReview = pending);
    } on Object catch (error) {
      debugPrint('Diagnósticos por hacer: $error');
    }
  }

  void _review() => context.pushReplacement('/taller/pegas/revision/'
      '${Uri.encodeComponent(_toReview.first.jobBikeId)}');

  void _close() =>
      ReturnNavigation.close(context, fallbackRoute: '/taller/pegas');

  Widget _paper(JobReceptionPdfInput paper) =>
      widget.preview?.call(paper) ??
      PdfPreview(
        // Otra versión, o la misma ya aceptada, es otro papel.
        key: ValueKey('${paper.id}-${paper.acceptances.length}'),
        build: (_) => widget.store.draw(paper),
        pdfFileName: paper.fileName,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
      );

  Future<void> _showPaper(JobReceptionPdfInput paper) => showDialog<void>(
        context: context,
        builder: (dialog) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              title: Text('Recepción ${paper.jobNumber}'),
              leading: const CloseButton(),
            ),
            body: SafeArea(child: _paper(paper)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final paper = _now?.paper;
    final about = [
      if (paper?.item case final item?) item,
      if (paper?.customerName case final customer?) customer,
    ].join(' · ');
    final body = SafeArea(
      child: LayoutBuilder(
        builder: (context, box) => _body(context, box, about),
      ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: 'Condiciones y firma',
      onBackPressed: _close,
      compactHeader: MainLayoutCompactHeader(
        title: 'Condiciones y firma',
        contextLine: about.isEmpty ? null : about,
      ),
      body: body,
    );
  }

  Widget _body(BuildContext context, BoxConstraints box, String about) {
    final now = _now;
    if (now == null && _problem == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final paper = now?.paper;
    if (now == null || paper == null) {
      return _Nothing(
        text: _problem ?? 'Este ingreso no lleva condiciones',
        icon: _problem == null
            ? Icons.description_outlined
            : Icons.cloud_off_outlined,
        action: _problem == null ? 'Volver' : 'Reintentar',
        onAction: _problem == null ? _close : _load,
      );
    }

    final wide = box.maxWidth >= 900;
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Terms(
          reception: now,
          paper: paper,
          arrivals: _arrivals,
          busy: _doing != null,
          onNote: now.accepted ? null : _note,
          onPaper: wide ? null : () => _showPaper(paper),
        ),
        const SizedBox(height: 14),
        if (now.accepted)
          for (final said in paper.acceptances)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _Accepted(said),
            )
        else
          HandSignaturePad(
            controller: _ink,
            signer: paper.customerName,
            enabled: _doing == null,
          ),
      ],
    );
    final buttons = _Buttons(
      ink: _ink,
      accepted: now.accepted,
      doing: _doing,
      notice: _notice,
      noticeIsGood: _noticeIsGood,
      sentBefore: now.message?.isSent == true,
      sentHere: _sentHere,
      hasReview: _toReview.isNotEmpty,
      onSign: _sign,
      onSend: _send,
      onReview: _review,
      onClose: _close,
    );

    if (!wide) {
      return Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: side,
          ),
        ),
        Material(
          color: Theme.of(context).colorScheme.surface,
          elevation: 8,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: buttons,
          ),
        ),
      ]);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _WideHeader(about: about, onBack: _close),
        const SizedBox(height: 16),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: _paper(paper),
              ),
            ),
            const SizedBox(width: 20),
            SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [side, const SizedBox(height: 16), buttons],
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _WideHeader extends StatelessWidget {
  const _WideHeader({required this.about, required this.onBack});

  final String about;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(children: [
      IconButton(
        onPressed: onBack,
        tooltip: 'Volver',
        icon: const Icon(Icons.arrow_back),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Condiciones y firma',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800)),
          Text(about,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]),
      ),
    ]);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final hairline = VinabikeThemeRoles.of(context).hairline;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0) Divider(height: 1, thickness: 1, color: hairline),
          child,
        ],
      ]),
    );
  }
}

/// Lo que se acepta, en una línea cada cosa: el papel lo dice completo.
class _Terms extends StatelessWidget {
  const _Terms({
    required this.reception,
    required this.paper,
    required this.arrivals,
    required this.busy,
    required this.onNote,
    required this.onPaper,
  });

  final JobReception reception;
  final JobReceptionPdfInput paper;
  final List<BikeArrival> arrivals;
  final bool busy;

  /// Nulo cuando ya se aceptó: queda como se aceptó.
  final ValueChanged<BikeArrival>? onNote;

  /// Nulo donde el papel ya está al lado.
  final VoidCallback? onPaper;

  @override
  Widget build(BuildContext context) {
    final terms = reception.terms;
    final subject = paper.subject;
    final bikes = [
      for (final arrival in arrivals)
        if (arrival.bikeId != null) arrival,
    ];
    final message = reception.message;
    return _Card(children: [
      if (terms != null && terms.charges) ...[
        _Row('Retiro sin costo', terms.freeLabel),
        _Row('Bodegaje', terms.storageLabel),
      ] else
        const _Row('Retiro', 'Sin costo'),
      _Row(
        'Un año sin retiro',
        'Abandonad${subject.feminine ? 'a' : 'o'}${subject.plural ? 's' : ''} '
            '(Ley 19.496)',
      ),
      if (bikes.length == 1) ...[
        _noted('Estado al ingresar', _stateOf(0) ?? bikes.single.marks,
            bikes.single, 'reception-state'),
        _noted('Accesorios que quedan', bikes.single.stays, bikes.single,
            'reception-stays'),
      ] else
        for (final (index, bike) in bikes.indexed)
          _noted(
              bike.name ?? 'Bicicleta',
              [
                ...(_stateOf(index) ?? bike.marks),
                ...bike.stays,
              ],
              bike,
              'reception-bike-$index'),
      if (message != null)
        _Row(
          reception.accepted ? 'Copia por WhatsApp' : 'WhatsApp',
          switch (message) {
            ReceptionMessage(isSent: true, :final sentAt?) =>
              'Enviad${reception.accepted ? 'a' : 'o'} '
                  '${storeDocumentHour(sentAt)}',
            ReceptionMessage(isWaiting: true) => 'Por salir',
            _ => receptionSendProblem(message.reason),
          },
          strong: false,
        ),
      if (onPaper case final open?)
        _Row('Ver el documento', '',
            key: const ValueKey('reception-paper'), onTap: open),
    ]);
  }

  /// Lo anotado más lo que encontró el Diagnóstico rápido, como lo dice el papel.
  List<String>? _stateOf(int index) {
    if (index >= paper.bikes.length) return null;
    final state = paper.bikes[index].state;
    return state.isEmpty ? null : state;
  }

  Widget _noted(
          String label, List<String> said, BikeArrival arrival, String key) =>
      _Row(
        label,
        said.isEmpty
            ? (onNote == null ? 'Sin anotar' : 'Anotar')
            : said.join(', '),
        key: ValueKey(key),
        strong: said.isNotEmpty,
        inviting: said.isEmpty && onNote != null,
        onTap: onNote == null || busy ? null : () => onNote!(arrival),
      );
}

class _Row extends StatelessWidget {
  const _Row(
    this.label,
    this.value, {
    super.key,
    this.strong = true,
    this.inviting = false,
    this.onTap,
  });

  final String label, value;
  final bool strong;

  /// Falta escribirlo: se ve como algo que se toca.
  final bool inviting;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final link = value.isEmpty;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          // Lo que no cabe al lado del nombre va debajo: nada se corta.
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: link ? scheme.primary : scheme.onSurface,
                    fontWeight: link ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                if (!link)
                  Text(
                    value,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: inviting ? scheme.primary : scheme.onSurface,
                      fontWeight: strong || inviting
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 20, color: scheme.primary),
          ],
        ]),
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// Con qué se aceptó, y la firma si fue aquí.
class _Accepted extends StatelessWidget {
  const _Accepted(this.said);

  final ReceptionAcceptance said;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final good = VinabikeThemeRoles.of(context).success;
    final phone = said.phone;
    final facts = [
      '${storeDocumentShortDate(said.at)}, ${storeDocumentHour(said.at)}',
      if (phone != null) workshopPhone(phone),
      if (said.buttonText case final text?) '«$text»',
      if (said.code case final code?) code,
    ].join(' · ');
    return Container(
      key: const ValueKey('reception-accepted'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: good.container,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: good.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.check_circle, color: good.accent, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Text(said.way.title,
                style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700, color: good.onContainer)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(facts,
            style:
                theme.textTheme.bodyMedium?.copyWith(color: good.onContainer)),
        if (said.signature case final signature?) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: HandSignatureView(signature),
          ),
        ],
      ]),
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({
    required this.ink,
    required this.accepted,
    required this.doing,
    required this.notice,
    required this.noticeIsGood,
    required this.sentBefore,
    required this.sentHere,
    required this.hasReview,
    required this.onSign,
    required this.onSend,
    required this.onReview,
    required this.onClose,
  });

  final HandSignatureController ink;
  final bool accepted;
  final _Doing? doing;
  final String? notice;
  final bool noticeIsGood;
  final bool sentBefore;
  final bool sentHere;
  final bool hasReview;
  final VoidCallback onSign;
  final VoidCallback onSend;
  final VoidCallback onReview;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const size = Size(0, 54);
    final letters = theme.textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w700, fontSize: 17);
    Widget filled(String label, VoidCallback? onPressed,
            {required String key, bool busy = false}) =>
        FilledButton(
          key: ValueKey(key),
          style: FilledButton.styleFrom(
              minimumSize: size, shape: shape, textStyle: letters),
          onPressed: onPressed,
          child: busy
              ? SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.6, color: scheme.onSurfaceVariant))
              : Text(label),
        );
    Widget soft(String label, VoidCallback? onPressed,
            {required String key, bool busy = false}) =>
        FilledButton(
          key: ValueKey(key),
          style: FilledButton.styleFrom(
            minimumSize: size,
            shape: shape,
            textStyle: letters,
            backgroundColor: scheme.surfaceContainerHighest,
            foregroundColor: scheme.onSurface,
          ),
          onPressed: onPressed,
          child: busy
              ? SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.6, color: scheme.onSurfaceVariant))
              : Text(label),
        );
    final idle = doing == null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (notice case final notice?)
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              notice,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: noticeIsGood
                    ? VinabikeThemeRoles.of(context).success.onContainer
                    : scheme.error,
              ),
            ),
          ),
        ),
      if (accepted) ...[
        if (hasReview) ...[
          filled('Diagnóstico rápido', onReview, key: 'reception-review'),
          const SizedBox(height: 12),
          soft('Listo', onClose, key: 'reception-done'),
        ] else
          filled('Listo', onClose, key: 'reception-done'),
      ] else ...[
        ListenableBuilder(
          listenable: ink,
          builder: (context, _) => filled(
            'Firmar y recibir',
            idle && ink.isSigned ? onSign : null,
            key: 'reception-sign',
            busy: doing == _Doing.sign,
          ),
        ),
        const SizedBox(height: 12),
        if (sentHere)
          soft('Listo', onClose, key: 'reception-done')
        else
          soft(
            sentBefore ? 'Reenviar por WhatsApp' : 'Enviar por WhatsApp',
            idle ? onSend : null,
            key: 'reception-send',
            busy: doing == _Doing.send,
          ),
      ],
    ]);
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing({
    required this.text,
    required this.icon,
    required this.action,
    required this.onAction,
  });

  final String text, action;
  final IconData icon;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 44, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 14),
          Text(text,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 18),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(160, 52)),
            onPressed: onAction,
            child: Text(action),
          ),
        ]),
      ),
    );
  }
}
