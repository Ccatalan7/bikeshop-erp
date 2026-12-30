import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/models/payment_method.dart';
import '../../../shared/services/network/operation_identity.dart';
import '../../../shared/services/new_screens.dart';
import '../../../shared/models/tax_treatment.dart';
import '../../../shared/services/payment_method_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../models/job_invoice_difference.dart';
import '../models/payment_already_noted.dart';
import '../models/sales_models.dart';
import '../services/sales_service.dart';
import '../../../shared/widgets/save_failure_feedback.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import 'job_invoice_total_dialog.dart';
import 'payment_charge_view.dart';

/// Lo que trae el aviso de una transferencia, para no tipearlo de nuevo
/// (Correo que trabaja, 2026-11-06): el monto, el medio, la fecha y una nota
/// de dónde salió. El operador lo revisa y confirma; nada se registra solo.
@immutable
class PaymentPrefill {
  const PaymentPrefill({
    this.amount,
    this.methodCode,
    this.reference,
    this.date,
    this.note,
  });

  final double? amount;
  final String? methodCode;
  final String? reference;
  final DateTime? date;
  final String? note;

  /// Desde la dirección del cobro (`?amount=…&method=transfer&date=…`).
  static PaymentPrefill? fromQuery(Map<String, String> query) {
    String? text(String key) {
      final value = query[key]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    final amount = double.tryParse(text('amount') ?? '');
    final method = text('method');
    final reference = text('reference');
    final date = DateTime.tryParse(text('date') ?? '');
    final note = text('note');
    if (amount == null &&
        method == null &&
        reference == null &&
        date == null &&
        note == null) {
      return null;
    }
    return PaymentPrefill(
      amount: amount,
      methodCode: method,
      reference: reference,
      date: date,
      note: note,
    );
  }
}

class PaymentForm extends StatefulWidget {
  const PaymentForm({
    super.key,
    required this.invoice,
    this.onCompleted,
    this.dismissOnSubmit = true,
    this.prefill,
  });

  final Invoice invoice;
  final VoidCallback? onCompleted;
  final bool dismissOnSubmit;

  /// Ver [PaymentPrefill].
  final PaymentPrefill? prefill;

  @override
  State<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<PaymentForm> {
  final _formKey = GlobalKey<FormState>();
  final String _idempotencyKey = const Uuid().v4();
  late final TextEditingController _amountController;
  final TextEditingController _referenceController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  PaymentMethod? _selectedPaymentMethod;
  DateTime _paymentDate = DateTime.now();
  bool _isSaving = false;
  bool _isLoadingMethods = true;
  bool _includesIva = false;

  /// La pantalla rehecha (`PaymentChargeView`); `null` mientras no se sabe.
  bool? _isNew;

  /// Amount typed right now, used to show what this payment separates.
  double get _typedAmount =>
      (_parseWholePesoAmount(_amountController.text) ?? 0).toDouble();

  int? _parseWholePesoAmount(String value) {
    final normalized = value.trim().replaceAll(RegExp(r'[\s$]'), '');
    if (normalized.isEmpty || normalized.contains(',')) {
      return null;
    }
    if (normalized.contains('.')) {
      final thousandsPattern = RegExp(r'^\d{1,3}(\.\d{3})+$');
      if (!thousandsPattern.hasMatch(normalized)) {
        return null;
      }
      return int.tryParse(normalized.replaceAll('.', ''));
    }
    return int.tryParse(normalized);
  }

  /// Effective balance: always compute from the amounts for consistency.
  /// The raw DB `balance` field can be stale if the invoice total was changed
  /// after a payment was recorded, causing it to disagree with paid_amount.
  double get _effectiveBalance {
    final calculated = widget.invoice.amountDue;
    return calculated.abs() < 1 ? 0 : calculated;
  }

  @override
  void initState() {
    super.initState();
    // Mientras este formulario está abierto, todo intento del pago sale con
    // esta llave: la bandeja puede reenviarlo sola sin duplicarlo.
    StableOperationKeys.hold(_idempotencyKey);
    _includesIva = widget.invoice.taxTreatment == TaxTreatment.taxIncluded;
    final prefill = widget.prefill;
    final prefilledAmount = prefill?.amount;
    // Un monto del aviso mayor que el saldo no se propone: se cobra el saldo
    // y el operador decide qué hacer con el resto.
    final amount = prefilledAmount != null &&
            prefilledAmount > 0 &&
            prefilledAmount <= _effectiveBalance
        ? prefilledAmount
        : _effectiveBalance;
    _amountController = TextEditingController(
      text: jobStepMoney(amount).replaceAll('\$', ''),
    );
    if (prefill?.reference != null) {
      _referenceController.text = prefill!.reference!;
    }
    if (prefill?.note != null) _notesController.text = prefill!.note!;
    if (prefill?.date != null) _paymentDate = prefill!.date!;
    _amountController.addListener(_onAmountChanged);
    _loadPaymentMethods();
  }

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadPaymentMethods() async {
    final paymentMethodService = context.read<PaymentMethodService>();
    final isNew = NewScreens.shared.isOn('cobrar');
    await paymentMethodService.loadPaymentMethods();
    final showsNew = await isNew;
    if (mounted) {
      setState(() {
        _isLoadingMethods = false;
        _isNew = showsNew;
        // The one the prefill names (a transfer read from the bank's notice).
        // Without it the old screen picks the first one, usually cash; the new
        // one picks none, because three of every four payments are not cash.
        final methods = paymentMethodService.incomingPaymentMethods;
        final wanted = widget.prefill?.methodCode;
        final named = wanted == null
            ? null
            : methods.where((m) => m.code == wanted).firstOrNull;
        _selectedPaymentMethod =
            named ?? (showsNew ? null : methods.firstOrNull);
        final method = _selectedPaymentMethod;
        if (method != null) {
          _includesIva = method.defaultTaxTreatment == TaxTreatment.taxIncluded;
        }
      });
    }
  }

  void _pickMethod(PaymentMethod method) => setState(() {
        _selectedPaymentMethod = method;
        _includesIva = method.defaultTaxTreatment == TaxTreatment.taxIncluded;
      });

  @override
  void dispose() {
    StableOperationKeys.release(_idempotencyKey);
    _amountController.dispose();
    _referenceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _paymentDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _paymentDate = picked);
    }
  }

  /// Con cuál total se eligió cobrar. Si la respuesta se perdió, «Cobrar» otra vez
  /// es el mismo cobro: partir de cero mandaba otro monto con la misma llave, y la
  /// base lo rechazaba con el pago ya registrado.
  ({JobInvoiceDifference seen, JobInvoiceTotal total})? _chosen;

  /// Registra el pago. Si la factura y su trabajo no suman lo mismo, pregunta con
  /// cuál total y cobra con ése. Nulo si la persona lo deja.
  Future<({Payment payment, JobInvoiceTotal? total})?> _charge(
    SalesService sales,
    Payment payment,
  ) async {
    final tax = _includesIva ? TaxTreatment.taxIncluded : TaxTreatment.noTax;
    final typed = payment.amount.round();
    while (true) {
      final chosen = _chosen;
      try {
        final saved = await sales.registerPaymentWithInvoiceTax(
          chosen == null
              ? payment
              : payment.copyWith(
                  amount: chosen.seen
                      .amountFrom(chosen.total, typed: typed)
                      .toDouble()),
          tax,
          difference: chosen?.seen,
          total: chosen?.total ?? JobInvoiceTotal.invoice,
        );
        return (payment: saved, total: chosen?.total);
      } on JobInvoiceDifference catch (difference) {
        _chosen = null;
        if (!mounted) return null;
        final total =
            await askJobInvoiceTotal(context, difference, typed: typed);
        if (total == null) return null;
        _chosen = (seen: difference, total: total);
      }
    }
  }

  Future<void> _submit() async {
    if (_isSaving) {
      return;
    }

    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_selectedPaymentMethod == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona un método de pago.')),
      );
      return;
    }

    final amountPesos = _parseWholePesoAmount(_amountController.text);
    if (amountPesos == null || amountPesos <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingresa un monto en pesos enteros.')),
      );
      return;
    }

    final balance = _effectiveBalance;
    final balancePesos = balance.round();
    if (amountPesos > balancePesos) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'El pago no puede exceder el saldo (${ChileanUtils.formatCurrency(balance)})')),
      );
      return;
    }

    final salesService = context.read<SalesService>();

    setState(() => _isSaving = true);
    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text(
                    'No se pudo: la sesión venció, hay que entrar de nuevo')),
          );
        }
        return;
      }

      final payment = Payment(
        tenantId: tenantId,
        invoiceId: widget.invoice.id!,
        invoiceReference: widget.invoice.invoiceNumber.isNotEmpty
            ? widget.invoice.invoiceNumber
            : null,
        paymentMethodId: _selectedPaymentMethod!.id,
        idempotencyKey: _idempotencyKey,
        amount: amountPesos.toDouble(),
        date: _paymentDate,
        reference: _referenceController.text.trim().isEmpty
            ? null
            : _referenceController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
        taxTreatment: _includesIva ? 'tax_included' : 'no_tax',
      );

      final charged = await _charge(salesService, payment);
      if (charged == null) return;
      widget.onCompleted?.call();
      if (mounted) {
        if (widget.dismissOnSubmit) {
          Navigator.of(context).pop(true);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text([
              _isNew == true
                  ? 'Cobrado ${jobStepMoney(charged.payment.amount)}'
                  : 'Pago registrado correctamente',
              if (charged.total == JobInvoiceTotal.job) 'factura al día',
            ].join(' · ')),
            backgroundColor: Colors.green,
          ),
        );
      }
    } on PaymentAlreadyNoted catch (noted) {
      // La venta está pagada: se cierra como si se hubiera cobrado aquí.
      widget.onCompleted?.call();
      if (!mounted) return;
      if (widget.dismissOnSubmit) Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(noted.words)));
    } catch (e) {
      if (!mounted) return;
      showSaveFailure(context, e, failed: 'No se pudo registrar el pago');
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoice = widget.invoice;
    final paymentMethodService = context.watch<PaymentMethodService>();
    if (_isNew != false) {
      return Form(
        key: _formKey,
        child: PaymentChargeView(
          balance: _effectiveBalance,
          total: invoice.total,
          amount: _parseWholePesoAmount(_amountController.text),
          amountController: _amountController,
          methods: paymentMethodService.incomingPaymentMethods,
          method: _selectedPaymentMethod,
          includesIva: _includesIva,
          date: _paymentDate,
          referenceController: _referenceController,
          note: _notesController.text,
          isSaving: _isSaving,
          isLoading: _isLoadingMethods,
          onMethod: _pickMethod,
          onIva: (value) => setState(() => _includesIva = value),
          onDate: _selectDate,
          onSubmit: _submit,
        ),
      );
    }

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pago y documento tributario',
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          Text(
            invoice.customerName ?? 'Cliente',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),

          // Invoice breakdown card
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBreakdownRow(
                    'Total factura:',
                    ChileanUtils.formatCurrency(invoice.total),
                    context,
                  ),
                  const Divider(height: 16),
                  const SizedBox(height: 4),
                  _buildBreakdownRow(
                    'Saldo pendiente:',
                    ChileanUtils.formatCurrency(_effectiveBalance),
                    context,
                    isBold: true,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _amountController,
            decoration: const InputDecoration(
              labelText: 'Monto',
              prefixText: '\$ ',
            ),
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Ingresa el monto del pago';
              }
              final parsed = _parseWholePesoAmount(value);
              if (parsed == null || parsed <= 0) {
                return 'Ingresa pesos enteros, sin decimales';
              }
              if (parsed > _effectiveBalance.round()) {
                return 'No puede superar el saldo';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          if (_isLoadingMethods)
            const LinearProgressIndicator()
          else if (paymentMethodService.incomingPaymentMethods.isEmpty)
            const Text(
              'No hay métodos de pago disponibles',
              style: TextStyle(color: Colors.red),
            )
          else
            DropdownButtonFormField<PaymentMethod>(
              initialValue: _selectedPaymentMethod,
              decoration: const InputDecoration(labelText: 'Medio de pago'),
              items: paymentMethodService.incomingPaymentMethods
                  .map((method) => DropdownMenuItem(
                        value: method,
                        child: Row(
                          children: [
                            if (method.icon != null) ...[
                              Icon(_getIconForPaymentMethod(method.icon!),
                                  size: 18),
                              const SizedBox(width: 8),
                            ],
                            Text(method.name),
                          ],
                        ),
                      ))
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedPaymentMethod = value;
                    // The tender decides the tax document: a card sale is
                    // documented and carries 19%, cash is not. Since
                    // 20260819180000 that classification belongs to this
                    // payment, so deriving it here no longer reclassifies the
                    // whole invoice. The operator can still override it.
                    _includesIva =
                        value.defaultTaxTreatment == TaxTreatment.taxIncluded;
                  });
                }
              },
              validator: (value) {
                if (value == null) {
                  return 'Selecciona un método de pago';
                }
                return null;
              },
            ),
          const SizedBox(height: 12),

          // Tax follows the tender, one payment at a time: a card payment is
          // documented and carries 19%, cash is not. An invoice settled with
          // both therefore carries both, and each payment posts its own IVA.
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Este pago lleva IVA (19%)'),
            subtitle: Text(
              _includesIva
                  ? 'Se documenta: del monto se separan neto e impuesto.'
                  : 'Sin documento tributario: el monto entra completo.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: _includesIva,
            onChanged: (value) => setState(() => _includesIva = value),
            secondary: Icon(
              _includesIva ? Icons.receipt_long : Icons.receipt_outlined,
              color:
                  _includesIva ? Theme.of(context).colorScheme.primary : null,
            ),
          ),

          // The breakdown is of THIS payment, not of the document: on a mixed
          // invoice the two no longer coincide.
          if (_includesIva) ...[
            Builder(builder: (context) {
              final paymentAmount = _typedAmount;
              final net = (paymentAmount / 1.19).roundToDouble();
              final iva = paymentAmount - net;
              return Card(
                color: Theme.of(context)
                    .colorScheme
                    .primaryContainer
                    .withValues(alpha: 0.3),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      _buildBreakdownRow(
                          'Neto:', ChileanUtils.formatCurrency(net), context),
                      const SizedBox(height: 4),
                      _buildBreakdownRow('IVA (19%):',
                          ChileanUtils.formatCurrency(iva), context),
                      const Divider(height: 12),
                      _buildBreakdownRow('Total de este pago:',
                          ChileanUtils.formatCurrency(paymentAmount), context,
                          isBold: true),
                    ],
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 12),
          InkWell(
            onTap: _selectDate,
            borderRadius: BorderRadius.circular(8),
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Fecha de pago',
                border: OutlineInputBorder(),
              ),
              child: Row(
                children: [
                  const Icon(Icons.event),
                  const SizedBox(width: 8),
                  Text(ChileanUtils.formatDate(_paymentDate)),
                  const Spacer(),
                  const Icon(Icons.keyboard_arrow_down),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_selectedPaymentMethod?.requiresReference == true) ...[
            TextFormField(
              controller: _referenceController,
              decoration: const InputDecoration(
                labelText: 'Referencia *',
                hintText: 'Número de transferencia, cheque, etc.',
              ),
              validator: (value) {
                if (_selectedPaymentMethod?.requiresReference == true &&
                    (value == null || value.trim().isEmpty)) {
                  return 'Este método de pago requiere una referencia';
                }
                return null;
              },
            ),
          ] else ...[
            TextFormField(
              controller: _referenceController,
              decoration: const InputDecoration(
                labelText: 'Referencia',
                hintText: 'Número de documento, comprobante, etc. (opcional)',
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _notesController,
            decoration: const InputDecoration(
              labelText: 'Notas internas',
            ),
            maxLines: 3,
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _isSaving ? null : _submit,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: const Text('Registrar pago'),
            ),
          ),
        ],
      ),
    );
  }

  IconData _getIconForPaymentMethod(String iconName) {
    switch (iconName.toLowerCase()) {
      case 'cash':
        return Icons.attach_money;
      case 'bank':
        return Icons.account_balance;
      case 'credit_card':
        return Icons.credit_card;
      case 'receipt':
        return Icons.receipt;
      default:
        return Icons.payment;
    }
  }

  Widget _buildBreakdownRow(
    String label,
    String value,
    BuildContext context, {
    bool isBold = false,
    Color? color,
  }) {
    final textStyle = isBold
        ? Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            )
        : Theme.of(context).textTheme.bodyLarge?.copyWith(color: color);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: textStyle),
        Text(value, style: textStyle),
      ],
    );
  }
}
