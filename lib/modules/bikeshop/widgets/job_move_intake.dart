import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/utils/responsive_viewport.dart';
import '../models/bikeshop_models.dart';
import '../models/job_move.dart';
import '../models/job_next_step.dart';
import '../pages/bike_form_dialog.dart';
import '../services/bikeshop_service.dart';
import 'job_move_questions.dart';

Future<Map<String, dynamic>?> showJobIntake(
    BuildContext context, JobNextPlan plan,
    {required bool sale,
    BuildContext? anchorContext,
    JobMovePresenter? presenter}) async {
  final customer = plan.documents['customer_id'] as String?;
  if (customer == null || customer.isEmpty) {
    throw StateError('Falta el cliente');
  }
  final bikes = sale
      ? const <Bike>[]
      : await context.read<BikeshopService>().getBikes(customerId: customer);
  if (!context.mounted) return null;
  final response = await presentJobMove(
      context,
      (done) => JobIntakeOptions(
            bikes: bikes,
            sale: sale,
            plan: plan,
            onDone: done,
            create: () => showDialog<Bike>(
                context: context,
                builder: (_) => BikeFormDialog(customerId: customer)),
          ),
      anchorContext: anchorContext,
      presenter: presenter);
  return response?.intake;
}

/// El alta de una bici, si hace falta, pasa por su ficha habitual. La
/// recepción vincula un único objeto a la oferta que se estaba mirando.
class JobIntakeOptions extends StatefulWidget {
  const JobIntakeOptions(
      {super.key,
      required this.bikes,
      required this.plan,
      required this.sale,
      required this.onDone,
      required this.create});
  final JobNextPlan plan;
  final List<Bike> bikes;
  final bool sale;
  final ValueChanged<JobMoveAnswers?> onDone;
  final Future<Bike?> Function() create;

  @override
  State<JobIntakeOptions> createState() => _JobIntakeOptionsState();
}

class _JobIntakeOptionsState extends State<JobIntakeOptions> {
  bool _component = false;
  final _description = TextEditingController();
  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  void _receive(Map<String, dynamic> value) =>
      widget.onDone(JobMoveAnswers(intake: value));
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final touch = ResponsiveViewport.usesCompactShell(context);
    final title = widget.sale ? 'Pasar a venta' : 'Recibir';
    Widget choice(IconData icon, String label, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: touch ? 48 : 38),
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(children: [
                  Icon(icon,
                      size: 18, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(label, style: theme.textTheme.bodyMedium)),
                ]))));
    return SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (_component)
          IconButton(
              tooltip: 'Volver',
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => setState(() => _component = false))
        else
          const SizedBox(width: 16),
        Expanded(
            child: Text(
                '${_component ? 'Componente' : title} · ${widget.plan.documents['job_number'] ?? ''}',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600))),
        IconButton(
            tooltip: 'Cerrar',
            onPressed: () => widget.onDone(null),
            icon: const Icon(Icons.close_rounded)),
      ]),
      if (widget.sale)
        choice(
            Icons.receipt_long_outlined,
            'Facturar ${jobStepMoney(widget.plan.total)}',
            () => _receive({'kind': 'sale'}))
      else if (_component)
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(children: [
              TextField(
                  controller: _description,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Pieza'),
                  onChanged: (_) => setState(() {})),
              const SizedBox(height: 12),
              Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                      onPressed: _description.text.trim().isEmpty
                          ? null
                          : () => _receive({
                                'kind': 'component',
                                'description': _description.text.trim()
                              }),
                      child: const Text('Recibir'))),
            ]))
      else ...[
        for (final bike in widget.bikes)
          if (bike.id != null)
            choice(Icons.pedal_bike_rounded, bike.displayName,
                () => _receive({'kind': 'bike', 'bike_id': bike.id})),
        choice(Icons.add_rounded, 'Nueva bicicleta', () async {
          final bike = await widget.create();
          if (mounted && bike?.id != null) {
            _receive({'kind': 'bike', 'bike_id': bike!.id});
          }
        }),
        choice(Icons.settings_outlined, 'Componente',
            () => setState(() => _component = true)),
      ],
      const SizedBox(height: 8),
    ]));
  }
}
