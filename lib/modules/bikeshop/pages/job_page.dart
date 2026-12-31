import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/record_change.dart' show ChangeKind;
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
import '../services/job_page_controller.dart';
import '../services/job_status_service.dart';
import '../widgets/bike_photos_viewer.dart';
import '../widgets/customer_whatsapp_chat_button.dart';
import '../widgets/job_next_step_runner.dart';
import '../widgets/job_page_view.dart';
import '../widgets/job_stage_times.dart' show JobStageDetailLoader;
import 'quick_review_page.dart' show openQuickReview;

/// La página de un trabajo (`/taller/pegas/:id`), rehecha por partes (R-375).
///
/// Primera parte: mirarlo entero y moverlo. Las líneas y los datos se cambian
/// todavía en el formulario de siempre (`MechanicJobFormPage`), que se abre desde
/// cada una y desde «⋯» con `?editar=1` o `?tab=`.
///
/// Sale con `company_settings.new_screens` = «trabajo»; si no, el formulario.
class JobPage extends StatefulWidget {
  const JobPage({super.key, required this.jobId});

  final String jobId;

  @override
  State<JobPage> createState() => _JobPageState();
}

class _JobPageState extends State<JobPage> {
  late final JobPageController _page = JobPageController(widget.jobId);
  bool _isWorking = false;

  String get _route => '/taller/pegas/${Uri.encodeComponent(widget.jobId)}';

  @override
  void initState() {
    super.initState();
    unawaited(_page.load());
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  /// Lo que se abre puede cambiar el trabajo: al volver se lee otra vez.
  Future<Object?> _open(String route) async {
    final result = await context.push<Object?>(route);
    if (mounted) unawaited(_page.load());
    return result;
  }

  void _reload() {
    if (mounted) unawaited(_page.load());
  }

  Future<void> _step(JobStepOption option, BuildContext anchor) async {
    final plan = _page.plan;
    if (plan == null || _isWorking) return;
    setState(() => _isWorking = true);
    try {
      await runJobNextStep(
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
      );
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

  /// El diagnóstico que falta; si está hecho, la hoja completa.
  Future<void> _review(JobPageReading reading) async {
    final pending =
        reading.reviews.where((task) => task.missing > 0).firstOrNull;
    if (pending == null) {
      await _open('$_route?tab=diagnosis');
      return;
    }
    await openQuickReview(context, pending.jobBikeId);
    _reload();
  }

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
    final status =
        context.watch<JobStatusService>().getStatusById(plan?.statusId);
    final customer = glance.customer;
    final phone = customer?.phone;
    return ChangeMarksScope(
      kind: ChangeKind.job,
      ids: [widget.jobId],
      slots: const ['status'],
      version: '${plan?.statusId}|${glance.movedAt}',
      child: JobPageView(
        reading: reading,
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
        onStatus: (anchor) => unawaited(openConversationJobStatus(
          context: context,
          anchorContext: anchor,
          job: _asChatJob(glance),
          conversationId: null,
          onChanged: _reload,
        )),
        onStep: (option, anchor) => unawaited(_step(option, anchor)),
        onEdit: () => unawaited(_open('$_route?tab=products')),
        onAccepted: (id) => unawaited(_open('$_route?tab=products&claude=$id')),
        onCustomer: customer == null
            ? null
            : () => unawaited(_open('/clientes/${customer.id}')),
        onInvoice: plan?.invoiceId == null
            ? null
            : () => unawaited(_open('/sales/invoices/${plan!.invoiceId}')),
        onReview: () => unawaited(_review(reading)),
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
