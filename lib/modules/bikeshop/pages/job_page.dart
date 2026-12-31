import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/record_change.dart' show ChangeKind;
import '../../../shared/routes/route_exit_guard.dart';
import '../../../shared/services/inventory_service.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../messaging/services/conversation_jobs_service.dart'
    show ConversationJob;
import '../../messaging/widgets/conversation_job_actions.dart'
    show openConversationJobStatus, showConversationJobAccountQr;
import '../models/job_glance.dart';
import '../models/job_next_step.dart';
import '../models/job_page_reading.dart';
import '../services/bikeshop_service.dart';
import '../services/job_lines_editor.dart';
import '../services/job_lines_gateway.dart';
import '../services/job_page_controller.dart';
import '../services/job_status_service.dart';
import '../services/quick_review_controller.dart';
import '../services/quick_review_service.dart' show WorkshopQuickReviewStore;
import '../widgets/bike_photos_viewer.dart';
import '../widgets/customer_whatsapp_chat_button.dart';
import '../widgets/job_next_step_runner.dart';
import '../widgets/job_page_view.dart';
import '../widgets/job_stage_times.dart' show JobStageDetailLoader;
import '../widgets/quick_review_retry.dart' show askToLeaveQuickReview;

/// La página de un trabajo (`/taller/pegas/:id`), rehecha por partes (R-375).
///
/// Se mira entero, se mueve, se arma su presupuesto y se contesta el diagnóstico
/// de cada bici. Los datos (cliente, bici, plazo, descuento), las preguntas de un
/// servicio y el diagnóstico por sistemas se cambian todavía en el formulario de
/// siempre (`MechanicJobFormPage`), que se abre desde «⋯» y desde «Configurar»
/// con `?editar=1` o `?tab=`.
///
/// Sale con `company_settings.new_screens` = «trabajo»; si no, el formulario.
class JobPage extends StatefulWidget {
  const JobPage({super.key, required this.jobId, this.exitGuardScope});

  final String jobId;

  /// Con qué pregunta la ruta antes de salir ([RouteExitGuard]).
  final Object? exitGuardScope;

  @override
  State<JobPage> createState() => _JobPageState();
}

class _JobPageState extends State<JobPage> {
  late final BikeshopService _shop = context.read<BikeshopService>();
  late final JobLinesEditor _lines = JobLinesEditor(
    widget.jobId,
    JobLinesServerGateway(
      shop: _shop,
      inventory: context.read<InventoryService>(),
      label: () => _page.reading?.glance.number,
    ),
  );
  late final JobPageController _page = JobPageController(
    widget.jobId,
    lines: _lines,
    review: (jobBikeId) =>
        QuickReviewController(jobBikeId, WorkshopQuickReviewStore(_shop)),
  );
  late final AppLifecycleListener _life;
  final _view = GlobalKey<JobPageViewState>();
  Future<bool>? _asking;
  bool _isWorking = false;

  String get _route => '/taller/pegas/${Uri.encodeComponent(widget.jobId)}';

  @override
  void initState() {
    super.initState();
    // Al dejar la app, lo escrito sale: puede que no vuelva.
    _life = AppLifecycleListener(onHide: _page.flush);
    if (widget.exitGuardScope case final scope?) {
      RouteExitGuard.register(scope, this, _canLeave);
    }
    unawaited(_page.load());
    unawaited(_lines.resume());
    // La lista de estados parte con la página: al tocar el estado ya está.
    context.read<JobStatusService>();
  }

  @override
  void dispose() {
    if (widget.exitGuardScope case final scope?) {
      RouteExitGuard.unregister(scope, this);
    }
    _life.dispose();
    _page.dispose();
    super.dispose();
  }

  /// Las líneas salen solas al cerrar. Una respuesta del diagnóstico que la base
  /// rechazó no tiene quién la guarde: ahí se pregunta.
  Future<bool> _canLeave() async {
    if (await _page.canLeave()) return true;
    if (!mounted) return false;
    // Dos salidas a la vez son la misma pregunta.
    return _asking ??=
        askToLeaveQuickReview(context).whenComplete(() => _asking = null);
  }

  /// Lo que se cambió tiene que estar en la base antes de mover el trabajo o de
  /// abrirlo en otra parte. Falso si no se pudo: ya se dijo por qué.
  Future<bool> _settle() async {
    if (!_page.isAhead) return true;
    setState(() => _isWorking = true);
    try {
      return await _page.settle();
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  /// Lo que se abre puede cambiar el trabajo: al volver se lee otra vez.
  Future<Object?> _open(String route) async {
    // Si no se pudo guardar se abre igual: puede que se arregle allá.
    await _settle();
    if (!mounted) return null;
    final result = await context.push<Object?>(route);
    if (mounted) unawaited(_page.load());
    return result;
  }

  void _reload() {
    if (mounted) unawaited(_page.load());
  }

  Future<void> _status(JobGlance glance, BuildContext anchor) async {
    if (_isWorking || !await _settle()) return;
    if (!mounted || !anchor.mounted) return;
    await openConversationJobStatus(
      context: context,
      anchorContext: anchor,
      job: _asChatJob(glance),
      conversationId: null,
      onChanged: _reload,
    );
  }

  Future<void> _step(JobStepOption asked, BuildContext anchor) async {
    if (_isWorking || !await _settle()) return;
    // Con lo recién guardado puede tocar otro paso, o cobrar otro monto.
    final plan = _page.plan;
    final option = plan?.optionFor(asked.step);
    if (plan == null || option == null) return;
    if (!mounted || !anchor.mounted) return;
    // El presupuesto se arma aquí mismo.
    if (option.step == JobStepCode.prepareQuote) {
      return _view.currentState?.startQuote();
    }
    setState(() => _isWorking = true);
    try {
      final hasMoved = await runJobNextStep(
        context,
        jobId: widget.jobId,
        jobNumber: _page.reading?.glance.number,
        plan: plan,
        option: option,
        // El botón es «Sigue»: pregunta lo mismo que en la tabla.
        fromTableNext: identical(option, plan.primary),
        anchorContext: anchor,
        navigate: _open,
        onChanged: _reload,
        // El diagnóstico que falta se contesta en esta página.
        pendingReviews: (_) async => const [],
      );
      if (hasMoved && option.step == JobStepCode.diagnose) {
        _view.currentState?.showReview();
      }
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  ConversationJob _asChatJob(JobGlance glance) => ConversationJob(
        jobId: widget.jobId,
        jobNumber: glance.number,
        customerId: glance.customer?.id,
        customerName: glance.customer?.name,
        customerPhone: glance.customer?.phone,
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _page,
        builder: (context, _) => MainLayout(
          // En el teléfono el número va con la bici: en la barra pedía otra
          // línea para él solo.
          title: ResponsiveViewport.usesCompactShell(context)
              ? null
              : _page.reading?.glance.number ?? 'Trabajo',
          onBackPressed: () =>
              ReturnNavigation.close(context, fallbackRoute: '/taller/pegas'),
          body: _body(context),
        ),
      );

  Widget _body(BuildContext context) {
    final reading = _page.reading;
    if (reading == null) {
      return _page.hasFailed
          ? _Unread(onRetry: () => unawaited(_page.load()))
          : const Center(child: BrandedLoading());
    }
    final glance = reading.glance;
    final plan = reading.plan;
    // El trabajo trae el suyo desde la primera lectura; la lista del taller, el
    // nombre y el color de hoy.
    final status = context
            .watch<JobStatusService>()
            .getStatusById(plan?.statusId ?? glance.status?.id) ??
        glance.status;
    final customer = glance.customer;
    final phone = customer?.phone;
    return ChangeMarksScope(
      kind: ChangeKind.job,
      ids: [widget.jobId],
      slots: const ['status'],
      version: '${plan?.statusId}|${glance.movedAt}',
      child: JobPageView(
        key: _view,
        reading: reading,
        lines: _lines,
        loadOptions: _page.optionsFor,
        onDismiss: (work, {found}) =>
            unawaited(_page.dismiss(work, found: found)),
        reviewOf: _page.reviewOf,
        status: status == null
            ? null
            : (name: _sentence(status.name), color: status.colorValue),
        photos: _page.photoCounts,
        busy: _isWorking,
        chat: customer == null || !CustomerWhatsAppChatButton.reaches(phone)
            ? null
            : CustomerWhatsAppChatButton(
                phone: phone!,
                customerName: customer.name,
                customerId: customer.id,
                jobId: widget.jobId,
              ),
        history: (context) => JobStageDetailLoader(
          jobId: widget.jobId,
          version: '${plan?.statusId}|${glance.movedAt}',
          builder: (context, detail) =>
              JobPageFacts(jobPageHistory(detail.events, now: reading.now)),
        ),
        onStatus: (anchor) => unawaited(_status(glance, anchor)),
        onStep: (option, anchor) => unawaited(_step(option, anchor)),
        onEdit: () => unawaited(_open('$_route?tab=products')),
        onAccepted: (id) => unawaited(_open('$_route?tab=products&claude=$id')),
        onCustomer: customer == null
            ? null
            : () => unawaited(_open('/clientes/${customer.id}')),
        onInvoice: plan?.invoiceId == null
            ? null
            : () => unawaited(_open('/sales/invoices/${plan!.invoiceId}')),
        onCorrect: plan?.invoiceId == null
            ? null
            : () => unawaited(_open('/sales/invoices/${plan!.invoiceId}/edit'
                '?referrer=job&jobId=${Uri.encodeComponent(widget.jobId)}')),
        onSheet: () => unawaited(_open('$_route?tab=diagnosis')),
        onOpenJob: (id) =>
            unawaited(_open('/taller/pegas/${Uri.encodeComponent(id)}')),
        onBike: (bike) =>
            unawaited(_open('/taller/bicicletas/${bike.bike!.id}')),
        onPhotos: (bike) => unawaited(BikePhotosViewer.show(
          context,
          bike: bike.bike!,
          sets: _page.photosOf(bike.bike!.id),
        )),
        onAccountCode: customer == null
            ? null
            : () => unawaited(
                showConversationJobAccountQr(context, _asChatJob(glance))),
      ),
    );
  }

  static String _sentence(String name) {
    final text = name.trim().toLowerCase();
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }
}

class _Unread extends StatelessWidget {
  const _Unread({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('No cargó el trabajo',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          VbButton(label: 'Reintentar', onPressed: onRetry),
        ]),
      );
}
