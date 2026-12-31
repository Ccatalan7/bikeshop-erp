import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/utils/shop_time.dart';
import '../../../shared/models/record_change.dart' show ChangeKind;
import '../../../shared/services/return_navigation.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../mail/work/mail_record_history.dart';
import '../models/expense.dart';
import '../models/expense_attachment.dart';
import '../models/expense_bank_row.dart';
import '../models/expense_link.dart';
import '../models/expense_page.dart';
import '../models/expense_payment.dart';
import '../services/expense_service.dart';
import '../widgets/expense_bank_movement.dart';
import '../widgets/expense_entry_strips.dart';
import '../widgets/expense_entry_view.dart' show expenseDocumentName;
import '../widgets/expense_facts.dart';
import '../widgets/expense_ownership.dart';
import '../widgets/expense_rows.dart';

const _list = '/accounting/expenses';

/// La ficha de un gasto (`/accounting/expenses/:id`): qué fue, cuánto y lo que
/// tiene, cada cosa una vez. Lo que no tiene no ocupa una línea.
///
/// Un sueldo se corrige en su nómina: desde aquí quedaría distinto de lo que dice
/// la semana, y la base no deja borrarlo. Uno que pagó un movimiento del banco se
/// corrige sin tocar el monto, el medio ni la fecha, y al eliminarlo su movimiento
/// vuelve como pregunta (R-269).
///
/// Sale con `company_settings.new_screens` = «gastos»; si no, la de siempre
/// (`ExpenseDetailPage`).
class ExpenseSheetPage extends StatefulWidget {
  const ExpenseSheetPage({super.key, required this.expenseId});

  final String expenseId;

  @override
  State<ExpenseSheetPage> createState() => _ExpenseSheetPageState();
}

class _ExpenseSheetPageState extends State<ExpenseSheetPage> {
  Expense? _expense;
  Map<String, String> _methods = const {};
  List<ExpenseLink> _purchases = const [];
  String? _payrollId;
  ExpenseBankRow? _bank;
  bool _isMine = false;

  /// La lista de donde se vino tiene que volver a leer.
  bool _hasChanged = false;
  bool _isWorking = false;
  ExpenseEntryNote? _failure;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final service = context.read<ExpenseService>();
    try {
      final (expense, methods, purchases, payrollId, bank) = await (
        service.getExpense(widget.expenseId),
        service.fetchPaymentMethods(),
        service.fetchLinksForExpense(widget.expenseId),
        service.payrollOf(widget.expenseId),
        service.bankRowOf(widget.expenseId),
      ).wait;
      if (!mounted) return;
      setState(() {
        _expense = expense;
        _methods = methods;
        _purchases = purchases;
        _payrollId = payrollId;
        _bank = payrollId == null ? bank : null;
        _isMine = expense != null && expenseIsMine(context, expense);
        if (expense == null) _error = 'Este gasto ya no está';
      });
    } catch (error) {
      debugPrint('expense read failed: $error');
      if (mounted) setState(() => _error = 'No se pudo leer el gasto');
    }
  }

  void _close() => ReturnNavigation.close(context,
      fallbackRoute: _list, result: _hasChanged);

  Future<void> _edit() async {
    final saved = await context.push<bool>('$_list/${widget.expenseId}/edit');
    if (saved != true || !mounted) return;
    _hasChanged = true;
    await _load();
  }

  Future<void> _post() => _work('No se pudo contabilizar', (service) async {
        await service.postExpense(widget.expenseId);
        _hasChanged = true;
        await _load();
      });

  Future<void> _delete() async {
    final expense = _expense!;
    if (await _confirmsDeletion(expense) != true || !mounted) return;
    final bank = _bank;
    await _work('No se pudo eliminar', (service) async {
      await service.deleteExpense(widget.expenseId);
      if (!mounted) return;
      final openMovement =
          bank == null ? null : opensBankMovement(context, bank);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          persist: false,
          content: Text([
            'Eliminado',
            jobStepMoney(expense.totalAmount),
            _item(expense).what,
            if (bank != null) 'movimiento por aclarar',
          ].join(' · ')),
          action: openMovement == null
              ? null
              : SnackBarAction(label: 'Ver', onPressed: openMovement),
        ));
      ReturnNavigation.close(context, fallbackRoute: _list, result: true);
    });
  }

  Future<void> _work(
      String failed, Future<void> Function(ExpenseService) command) async {
    setState(() {
      _isWorking = true;
      _failure = null;
    });
    try {
      await command(context.read<ExpenseService>());
    } catch (error) {
      if (mounted) {
        setState(() => _failure = expenseSaveFailure(error, failed: failed));
      }
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<bool?> _confirmsDeletion(Expense expense) => showDialog<bool>(
        context: context,
        builder: (context) {
          final quiet = Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
          final purchase = _purchases.firstOrNull;
          return AlertDialog(
            title: const Text('Eliminar gasto'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '${_item(expense).what} · '
                    '${jobStepMoney(expense.totalAmount)}',
                    style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 10),
                if (_bank case final bank?)
                  ExpenseBankRemoval(bank, style: quiet)
                else
                  Text(
                      'Se borra con su pago y su asiento. '
                      'No se puede deshacer.',
                      style: quiet),
                if (purchase != null) ...[
                  const SizedBox(height: 6),
                  Text(
                      'La compra ${_purchaseName(purchase)} queda sin este '
                      '${purchase.linkKind == 'delivery' ? 'flete' : 'gasto'}.',
                      style: quiet),
                ],
              ],
            ),
            actions: [
              VbButton(
                label: 'Cancelar',
                variant: VbButtonVariant.text,
                onPressed: () => Navigator.of(context).pop(false),
              ),
              VbButton(
                key: const ValueKey('expense-delete-confirm'),
                label: 'Eliminar',
                variant: VbButtonVariant.destructive,
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          );
        },
      );

  /// Un archivo es un enlace o un archivo guardado del taller (la foto de la
  /// boleta de un despacho), que se abre con un enlace que dura diez minutos.
  Future<void> _openFile(ExpenseAttachment file) async {
    try {
      final url = file.fileUrl;
      final link = url.startsWith('https://') || url.startsWith('http://')
          ? url
          : await Supabase.instance.client.storage
              .from('vinabike-files')
              .createSignedUrl(url, 10 * 60);
      await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    } catch (error) {
      debugPrint('expense file failed: $error');
      if (mounted) {
        setState(() => _failure = (
              text: 'No se pudo abrir el archivo',
              isProblem: true,
              isSafe: false,
            ));
      }
    }
  }

  // ───────────── Lo que dice ─────────────

  /// Con las mismas palabras de la lista.
  static ExpenseItem _item(Expense expense) => ExpenseItem(
        id: expense.id ?? '',
        number: expense.expenseNumber,
        total: expense.totalAmount,
        notes: _text(expense.notes),
        reference: _text(expense.reference),
        detail: _text(expense.lines.firstOrNull?.description),
        document: _text(expense.documentNumber),
        supplier: _text(expense.supplierName),
        kind: _text(expense.lines.firstOrNull?.accountName) ??
            _text(expense.category?.name),
        owes: expense.paymentStatus == ExpensePaymentStatus.voided ||
                expense.postingStatus == ExpensePostingStatus.voided
            ? 0
            : expense.totalAmount - expense.amountPaid,
        isVoid: expense.postingStatus == ExpensePostingStatus.voided,
        isDraft: expense.postingStatus == ExpensePostingStatus.draft,
      );

  static String? _text(String? text) {
    final said = text?.trim() ?? '';
    return said.isEmpty ? null : said;
  }

  static String _purchaseName(ExpenseLink link) {
    final said = [
      _text(link.purchaseInvoiceNumber),
      _text(link.purchaseSupplierName),
    ].nonNulls.join(' · ');
    return said.isEmpty ? 'ligada' : said;
  }

  static String _day(DateTime day, {required String pattern}) => DateFormat(
          day.year == shopNow().year ? pattern : "$pattern 'de' yyyy", 'es')
      .format(day)
      .replaceAll('.', '');

  /// «Efectivo», y sólo si no es lo normal, cuánto y cuándo.
  String _payment(ExpensePayment payment, Expense expense) {
    final day = expenseDayOf(payment.paymentDate);
    return [
      expenseMethodName(_methods[payment.paymentMethodId]),
      if (expense.payments.length > 1) jobStepMoney(payment.amount),
      if (day != expenseDayOf(expense.issueDate)) _day(day, pattern: 'd MMM'),
    ].join(' · ');
  }

  List<ExpenseFact> _facts(Expense expense, ExpenseItem item) {
    final number = item.document;
    final hasPaper = expense.documentType != ExpenseDocumentType.other;
    final isSalary = _payrollId != null;
    bool isNew(String? said) =>
        said != null && said != number && expenseSaid(said) != item.what;
    final supplierId = expense.supplierId;
    return [
      ExpenseFact('Fecha', [
        _day(expenseDayOf(expense.issueDate), pattern: "EEEE d 'de' MMMM"),
      ]),
      ExpenseFact(
          'Pagado con',
          expense.payments.isEmpty
              ? [expenseMethodName(_methods[expense.paymentMethodId])]
              : [
                  for (final payment in expense.payments)
                    _payment(payment, expense),
                ]),
      if (_bank case final bank? when bank.canCorrect)
        ExpenseFact('Banco', [bank.name],
            onTap: opensBankMovement(context, bank)),
      if (item.supplier != null && !isSalary)
        ExpenseFact('Proveedor', [expenseSaid(item.supplier!)],
            onTap: supplierId == null
                ? null
                : () => context.push('/purchases/suppliers/$supplierId')),
      if (item.kind != null) ExpenseFact('Categoría', [item.kind!]),
      if (!isSalary && (hasPaper || number != null))
        ExpenseFact('Documento', [
          [
            [
              hasPaper ? expenseDocumentName(expense.documentType) : 'N°',
              if (number != null) number,
            ].join(' '),
            if (expense.taxAmount > 0) 'IVA ${jobStepMoney(expense.taxAmount)}',
          ].join(' · '),
        ]),
      for (final purchase in _purchases)
        ExpenseFact('Compra', [_purchaseName(purchase)],
            onTap: () =>
                context.push('/purchases/${purchase.purchaseInvoiceId}')),
      if (!isSalary && isNew(item.detail))
        ExpenseFact('Detalle', [expenseSaid(item.detail!)]),
      if (isNew(item.reference) && item.reference != item.detail)
        ExpenseFact(isSalary ? 'Nómina' : 'Referencia', [item.reference!]),
      for (final file in expense.attachments)
        ExpenseFact('Archivo', [file.fileName], onTap: () => _openFile(file)),
    ];
  }

  // ───────────── La página ─────────────

  @override
  Widget build(BuildContext context) {
    final expense = _expense;
    return MainLayout(
      title: 'Gasto',
      onBackPressed: _close,
      body: SizedBox.expand(
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: _error != null
              ? ExpenseUnread(text: _error!, onRetry: _load)
              : expense == null
                  ? const Center(child: BrandedLoading())
                  : ChangeMarksScope(
                      kind: ChangeKind.expense,
                      ids: [widget.expenseId],
                      slots: const ['last'],
                      version: expense.updatedAt,
                      child: _sheet(context, expense),
                    ),
        ),
      ),
    );
  }

  Widget _sheet(BuildContext context, Expense expense) {
    final theme = Theme.of(context);
    final item = _item(expense);
    return LayoutBuilder(builder: (context, box) {
      final isPhone = box.maxWidth < 760;
      final edge = isPhone ? 16.0 : 24.0;
      final body = SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(edge, 12, edge, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isPhone)
              ExpensePageTitle(
                title: item.what,
                number: expense.expenseNumber,
                onBack: _close,
                actions: _actions(context, expense, isPhone: false),
              ),
            if (!isPhone && _failure != null) ...[
              ExpenseNoteStrip(_failure!),
              const SizedBox(height: 16),
            ],
            _amount(context, item),
            if (isPhone) ...[
              const SizedBox(height: 4),
              Text(item.what,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
              Text(expense.expenseNumber,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
            const SizedBox(height: 14),
            ExpenseFacts(
              facts: _facts(expense, item),
              columns: isPhone
                  ? 1
                  : box.maxWidth >= 1200
                      ? 3
                      : 2,
            ),
            // El correo en que llegó el documento (Correo que trabaja).
            MailRecordHistory(
              recordType: 'expense',
              recordId: widget.expenseId,
              maxRows: 2,
              padding: const EdgeInsets.only(top: 24),
            ),
          ],
        ),
      );
      if (!isPhone) return body;
      final actions = _actions(context, expense, isPhone: true);
      return Column(children: [
        Expanded(child: body),
        if (_failure != null) ExpenseNoteStrip(_failure!),
        if (actions.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              border: Border(
                  top: BorderSide(
                      color: VinabikeThemeRoles.of(context).hairline)),
            ),
            child: SafeArea(
              top: false,
              child: Row(children: [
                for (final (index, action) in actions.indexed) ...[
                  if (index > 0) const SizedBox(width: 8),
                  // El que resuelve toma lo que sobra.
                  if (index == actions.length - 1)
                    Expanded(child: action)
                  else
                    action,
                ],
              ]),
            ),
          ),
      ]);
    });
  }

  Widget _amount(BuildContext context, ExpenseItem item) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final amount = Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          jobStepMoney(item.total),
          style: theme.textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -.5,
            color: item.isVoid
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.onSurface,
            decoration: item.isVoid ? TextDecoration.lineThrough : null,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        // Sólo lo que no es normal: todos los demás están pagados.
        if (item.owes > 0)
          ExpenseMark('Falta ${jobStepMoney(item.owes)}', roles.warning),
        if (item.isVoid) ExpenseMark('Anulado', roles.neutral),
        if (item.isDraft) ExpenseMark('Borrador', roles.neutral),
      ],
    );
    return Row(children: [
      Expanded(child: amount),
      Builder(builder: _corrected),
    ]);
  }

  /// Quién lo corrigió, si no fue quien mira; si fue, su historia. Uno que nadie
  /// tocó no lleva nada.
  Widget _corrected(BuildContext context) {
    final last =
        ChangeMarksScope.maybeOf(context)?.of(widget.expenseId)['last'];
    if (last == null || last.aspect == 'created') {
      return const SizedBox.shrink();
    }
    return ChangeMark(
      recordId: widget.expenseId,
      slot: 'last',
      showWhat: true,
      fallback: ChangeHistoryButton(
        kind: ChangeKind.expense,
        recordId: widget.expenseId,
        title: _expense!.expenseNumber,
      ),
    );
  }

  /// Lo que se puede hacer, y al final lo que más se hace.
  List<Widget> _actions(BuildContext context, Expense expense,
      {required bool isPhone}) {
    final density = isPhone ? VbDensity.touch : null;
    VbButton button(
      String label,
      VoidCallback onTap, {
      required String key,
      VbButtonVariant variant = VbButtonVariant.primary,
    }) =>
        VbButton(
          key: ValueKey('expense-$key'),
          label: label,
          variant: variant,
          density: density,
          expand: isPhone && variant != VbButtonVariant.text,
          prominent: isPhone,
          onPressed: _isWorking ? null : onTap,
        );
    if (_payrollId case final payroll?) {
      return [
        button('Corregir en Nómina',
            () => context.push('/hr/payroll?voucher=$payroll'),
            key: 'payroll', variant: VbButtonVariant.secondary),
      ];
    }
    if (_bank case final bank? when !bank.canCorrect) {
      return [
        if (opensBankMovement(context, bank) case final open?)
          button('Ver en el banco', open,
              key: 'bank', variant: VbButtonVariant.secondary),
      ];
    }
    // Ya no vale: queda como respaldo de su movimiento.
    if (expense.postingStatus == ExpensePostingStatus.voided) return const [];
    if (!_isMine) {
      return [
        Text('Lo anotó otra persona',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ];
    }
    final isDraft = expense.postingStatus == ExpensePostingStatus.draft;
    return [
      if (_bank?.canRemove ?? true)
        button('Eliminar', _delete,
            key: 'delete', variant: VbButtonVariant.text),
      button('Corregir', _edit,
          key: 'edit', variant: VbButtonVariant.secondary),
      if (isDraft) button('Contabilizar', _post, key: 'post'),
    ];
  }
}
