import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/new_screens.dart';
import '../../../shared/services/payment_method_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/sales_models.dart';
import '../services/sales_service.dart';
import '../widgets/payment_form.dart' show PaymentForm, PaymentPrefill;

class InvoicePaymentPage extends StatefulWidget {
  const InvoicePaymentPage({
    super.key,
    required this.invoiceId,
    this.prefillQuery = const {},
  });

  final String invoiceId;

  /// `?amount=…&method=…&date=…&reference=…&note=…`: lo que trae el aviso de
  /// una transferencia (Correo que trabaja). Ver `PaymentPrefill`.
  final Map<String, String> prefillQuery;

  @override
  State<InvoicePaymentPage> createState() => _InvoicePaymentPageState();
}

class _InvoicePaymentPageState extends State<InvoicePaymentPage> {
  bool _isLoading = true;
  Invoice? _invoice;
  bool _isNew = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInvoice());
  }

  Future<void> _loadInvoice() async {
    final salesService = context.read<SalesService>();
    // The form asks for them once the sale is here; asked for now, both come
    // in the same trip.
    unawaited(context.read<PaymentMethodService>().loadPaymentMethods());
    final isNew = NewScreens.shared.isOn('cobrar');
    final invoice =
        await salesService.fetchInvoice(widget.invoiceId, refresh: true);
    final showsNew = await isNew;
    if (!mounted) return;
    setState(() {
      _invoice = invoice;
      _isNew = showsNew;
      _isLoading = false;
    });
  }

  void _returnToInvoice({bool refresh = false}) {
    if (refresh) {
      GoRouter.of(context).pop(true);
    } else {
      GoRouter.of(context).pop();
    }
  }

  double _effectiveBalance(Invoice invoice) {
    final calculated = invoice.amountDue;
    return calculated.abs() < 1 ? 0 : calculated;
  }

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      title: 'Cobrar',
      child: _isLoading
          ? const Center(child: BrandedLoading())
          : _invoice == null
              ? _buildNotFound()
              : _isNew
                  ? InvoiceChargeLayout(
                      invoice: _invoice!,
                      onBack: _returnToInvoice,
                      barSaysIt: ResponsiveViewport.usesCompactShell(context),
                      form: _effectiveBalance(_invoice!) <= 0.01
                          ? null
                          : PaymentForm(
                              invoice: _invoice!,
                              dismissOnSubmit: false,
                              prefill:
                                  PaymentPrefill.fromQuery(widget.prefillQuery),
                              onCompleted: () =>
                                  _returnToInvoice(refresh: true),
                            ),
                    )
                  : _buildContent(context, _invoice!),
    );
  }

  Widget _buildNotFound() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.receipt_long, size: 64),
          const SizedBox(height: 16),
          const Text('Factura no encontrada'),
          const SizedBox(height: 16),
          AppButton(
            text: 'Volver',
            onPressed: _returnToInvoice,
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context, Invoice invoice) {
    final theme = Theme.of(context);
    final effectiveBalance = _effectiveBalance(invoice);
    final isSettled = effectiveBalance <= 0.01;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final padding =
            isMobile ? const EdgeInsets.all(16) : const EdgeInsets.all(24);

        return SingleChildScrollView(
          padding: padding,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isMobile ? double.infinity : 560,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: _returnToInvoice,
                        icon: const Icon(Icons.arrow_back),
                        tooltip: 'Volver',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              invoice.invoiceNumber.isNotEmpty
                                  ? 'Factura ${invoice.invoiceNumber}'
                                  : 'Factura',
                              style: theme.textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              invoice.customerName ?? 'Cliente',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Card(
                    child: Padding(
                      padding: padding, // Use same padding logic
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Saldo pendiente: ${ChileanUtils.formatCurrency(effectiveBalance)}',
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Total factura: ${ChileanUtils.formatCurrency(invoice.total)}',
                            style: theme.textTheme.bodyMedium,
                          ),
                          if (invoice.dueDate != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Vence el ${ChileanUtils.formatDate(invoice.dueDate!)}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (isSettled)
                    Card(
                      color: theme.colorScheme.surfaceContainerLowest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Colors.green.shade600.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Padding(
                        padding: padding,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(
                              Icons.check_circle,
                              size: 48,
                              color: Colors.green.shade700,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Factura pagada',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'No hay saldo pendiente. El documento tributario y sus pagos ya están registrados.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 20),
                            AppButton(
                              text: 'Volver a la factura',
                              onPressed: _returnToInvoice,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    PaymentForm(
                      invoice: invoice,
                      dismissOnSubmit: false,
                      prefill: PaymentPrefill.fromQuery(widget.prefillQuery),
                      onCompleted: () => _returnToInvoice(refresh: true),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Cobrar a pantalla entera: a un lado cómo paga, al otro qué se está cobrando.
/// En el teléfono, lo cobrado va debajo del botón.
class InvoiceChargeLayout extends StatelessWidget {
  const InvoiceChargeLayout({
    super.key,
    required this.invoice,
    required this.onBack,
    required this.form,
    this.barSaysIt = false,
  });

  final Invoice invoice;
  final VoidCallback onBack;

  /// La barra del celular ya dice «Cobrar»: aquí va qué factura y de quién.
  final bool barSaysIt;

  /// `null`: ya no debe nada.
  final Widget? form;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final said = [
      if (!barSaysIt || invoice.invoiceNumber.isEmpty) 'Cobrar',
      if (invoice.invoiceNumber.isNotEmpty) invoice.invoiceNumber,
      if (invoice.customerName?.trim().isNotEmpty == true)
        invoice.customerName!.trim(),
    ];
    final who = said.skip(1).join(' · ');
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 860;
      final edge = box.maxWidth >= 600 ? 24.0 : 16.0;
      final charge = form ?? _settled(context);
      final lines = _ChargedLines(invoice: invoice);
      Widget card(Widget child) => Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: child,
          );
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(edge, 16, edge, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Volver',
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(said.first,
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    if (who.isNotEmpty)
                      Text(who,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 16),
            if (wide)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 5, child: card(charge)),
                const SizedBox(width: 20),
                Expanded(flex: 4, child: card(lines)),
              ])
            else ...[
              charge,
              const SizedBox(height: 28),
              lines,
            ],
          ],
        ),
      );
    });
  }

  Widget _settled(BuildContext context) {
    final theme = Theme.of(context);
    final tone = VinabikeThemeRoles.of(context).success;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(Icons.check_circle, color: tone.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Pagada · ${jobStepMoney(invoice.total)}',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 20),
        VbButton(label: 'Volver a la factura', expand: true, onPressed: onBack),
      ],
    );
  }
}

/// Lo que se está cobrando, una línea por cosa.
class _ChargedLines extends StatelessWidget {
  const _ChargedLines({required this.invoice});

  final Invoice invoice;

  static String _count(double quantity) => quantity % 1 == 0
      ? quantity.toInt().toString()
      : quantity.toString().replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final figures = theme.textTheme.bodyLarge
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Widget row(String what, String much, {String? times, bool strong = false}) {
      final style = strong
          ? figures?.copyWith(fontWeight: FontWeight.w700)
          : theme.textTheme.bodyLarge;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: what, style: style),
              if (times != null)
                TextSpan(
                    text: '  ×$times',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant)),
            ])),
          ),
          const SizedBox(width: 16),
          Text(much, style: strong ? style : figures),
        ]),
      );
    }

    final paid = invoice.total - invoice.amountDue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in invoice.items) ...[
          row(
            (item.productName ?? item.description ?? 'Sin nombre').trim(),
            jobStepMoney(item.lineTotal),
            times: item.quantity == 1 ? null : _count(item.quantity),
          ),
          Divider(height: 1, color: hair),
        ],
        row('Total', jobStepMoney(invoice.total), strong: true),
        if (paid >= 1) row('Abonado', '−${jobStepMoney(paid)}'),
      ],
    );
  }
}
