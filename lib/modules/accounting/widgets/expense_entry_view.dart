import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../shared/utils/shop_time.dart';
import '../../../shared/models/payment_method.dart';
import '../../../shared/models/supplier.dart' show Supplier;
import '../../../shared/services/screen_opens.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../../shared/utils/row_search.dart';
import '../../../shared/widgets/payment_method_tile.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_more_menu.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/account.dart';
import '../models/expense.dart';
import '../models/expense_bank_row.dart';
import 'expense_rows.dart' show expenseMethodName;

/// Una compra a la que se le puede anotar el flete.
typedef ExpensePurchase = ({
  String id,
  String number,
  String supplier,
  DateTime day,
  double total,
});

/// De qué compra es el gasto.
@immutable
class ExpensePurchaseChoice {
  const ExpensePurchaseChoice({
    required this.chosen,
    required this.options,
    required this.onOpen,
    required this.onChosen,
    this.isWanted = false,
  });

  final ExpensePurchase? chosen;

  /// Alguien pidió ligarlo a una compra: se abre para elegirla.
  final bool isWanted;

  /// Las últimas; `null` mientras se leen.
  final List<ExpensePurchase>? options;

  /// Se leen sólo si alguien las quiere ver.
  final VoidCallback onOpen;
  final ValueChanged<ExpensePurchase?> onChosen;
}

/// Anotar un gasto, con lo que cambia de uno a otro a la vista (dueño,
/// 2026-12-29: «que esté a la vista lo que precisamente tiene que estar a la
/// vista»).
///
/// Medido en 150 días sobre los 50 que anotó una persona (los del banco nacen
/// solos): 49 fueron en efectivo, la mitad con la fecha de hoy, y mitad boletas y
/// mitad facturas; sólo las facturas llevan número e IVA. Por eso boleta o factura
/// se ve, y el medio, la fecha y la categoría vienen puestos en su línea, que se
/// abre. La categoría se propone sola (`expense_entry_check_v1`). El folio no se
/// pregunta.
///
/// Es la única forma de anotar un gasto: la usan «Gastos Rápidos» en la barra
/// derecha, `/accounting/expenses/new` y la corrección de uno que ya está. Sólo
/// dibuja: el estado, las reglas y el guardado son de quien la muestra.
class ExpenseEntryView extends StatefulWidget {
  const ExpenseEntryView({
    super.key,
    required this.amount,
    required this.what,
    required this.supplier,
    required this.document,
    required this.total,
    required this.iva,
    required this.documentType,
    required this.date,
    required this.methods,
    required this.method,
    required this.accounts,
    required this.account,
    required this.isAccountSure,
    required this.suppliers,
    required this.onSupplier,
    required this.onSupplierText,
    required this.onMethod,
    required this.onAccount,
    required this.onDate,
    required this.onDocumentType,
    required this.onSubmit,
    this.submitLabel = 'Registrar',
    this.showsTotalOnSubmit = true,
    this.isRepeated = false,
    this.note,
    this.purchase,
    this.bank,
    this.onBank,
    this.onRead,
    this.isReading = false,
    this.more = const [],
    this.above,
    this.wrapFields,
    this.footer,
    this.saved,
    this.isSaving = false,
    this.isLoading = false,
    this.startsOnAmount = true,
  });

  final TextEditingController amount;
  final TextEditingController what;
  final TextEditingController supplier;
  final TextEditingController document;

  /// Lo escrito en el monto, y el IVA que lleva adentro (cero: no lleva).
  final double total;
  final double iva;
  final ExpenseDocumentType documentType;
  final DateTime date;
  final List<PaymentMethod> methods;
  final PaymentMethod? method;

  /// Las categorías, que son las cuentas de gasto: las que más se usan, primero.
  final List<Account> accounts;
  final Account? account;

  /// Alguien la eligió o el gasto la dijo solo; si no, es la que queda por
  /// defecto y se ve apagada.
  final bool isAccountSure;

  /// Los que calzan con lo escrito en el proveedor, si todavía no se eligió uno.
  final List<Supplier> suppliers;
  final ValueChanged<Supplier> onSupplier;
  final ValueChanged<String> onSupplierText;
  final ValueChanged<PaymentMethod> onMethod;
  final ValueChanged<Account> onAccount;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<ExpenseDocumentType> onDocumentType;
  final VoidCallback onSubmit;
  final String submitLabel;
  final bool showsTotalOnSubmit;

  /// Uno igual ya está anotado: el botón lo dice y deja de invitar.
  final bool isRepeated;

  /// Un gasto viejo con una nota distinta de lo que fue.
  final TextEditingController? note;

  /// Sólo en un flete, o si alguien lo pidió.
  final ExpensePurchaseChoice? purchase;

  /// Lo pagó un movimiento del banco: el monto, el medio y la fecha se leen y no
  /// se cambian. [onBank] lleva al movimiento.
  final ExpenseBankRow? bank;
  final VoidCallback? onBank;

  /// Leer la boleta de una foto o un archivo.
  final VoidCallback? onRead;
  final bool isReading;
  final List<VbMoreAction> more;
  final Widget? above;

  /// El borrador envuelve los campos y no el botón: su aviso lo tapaba.
  final Widget Function(Widget fields)? wrapFields;

  /// Lo que se dice justo sobre el botón: que ya está anotado, o el recién
  /// guardado.
  final Widget? footer;

  /// Lo último que se guardó: cuando cambia, la forma parte de nuevo.
  final Object? saved;
  final bool isSaving;

  /// Las categorías, los medios y los proveedores todavía no llegan. El monto y
  /// qué fue se pueden ir escribiendo.
  final bool isLoading;

  /// Con algo recuperado no: el campo con el cursor no recibe lo que se había
  /// escrito.
  final bool startsOnAmount;

  @override
  State<ExpenseEntryView> createState() => _ExpenseEntryViewState();
}

/// «Hoy», «Ayer», «lun 14 dic».
String expenseEntryDay(DateTime day, {DateTime? now}) {
  final today = DateUtils.dateOnly(now ?? shopNow());
  final days = today.difference(DateUtils.dateOnly(day)).inHours;
  if (DateUtils.isSameDay(day, today)) return 'Hoy';
  if (days > 0 && days < 36) return 'Ayer';
  return DateFormat(
          day.year == today.year ? 'EEE d MMM' : 'EEE d MMM yyyy', 'es')
      .format(day)
      .replaceAll('.', '');
}

String expenseDocumentName(ExpenseDocumentType type) => switch (type) {
      ExpenseDocumentType.receipt => 'Boleta',
      ExpenseDocumentType.invoice => 'Factura',
      ExpenseDocumentType.reimbursement => 'Reembolso',
      ExpenseDocumentType.ticket => 'Ticket',
      ExpenseDocumentType.other => 'Otro',
    };

enum _Part { date, method, kind, purchase }

class _ExpenseEntryViewState extends State<ExpenseEntryView> {
  /// La línea que está abierta; una a la vez.
  _Part? _open;
  final _openKey = GlobalKey();

  final _amountFocus = FocusNode(debugLabel: 'Monto del gasto');

  @override
  void initState() {
    super.initState();
    if (widget.startsOnAmount) _startOnAmount();
  }

  @override
  void didUpdateWidget(ExpenseEntryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.startsOnAmount && !oldWidget.startsOnAmount) _startOnAmount();
    if (widget.saved != oldWidget.saved) _open = null;
    if ((widget.purchase?.isWanted ?? false) &&
        !(oldWidget.purchase?.isWanted ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open != _Part.purchase) _toggle(_Part.purchase);
      });
    }
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    super.dispose();
  }

  void _startOnAmount() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _amountFocus.requestFocus();
      });

  void _toggle(_Part part) {
    // En el teléfono el teclado tapaba lo que se abre.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _open = _open == part ? null : part);
    if (_open == null) return;
    ScreenOpens.shared.panel('gastos:${part.name}');
    if (_open == _Part.purchase) widget.purchase?.onOpen();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final opened = _openKey.currentContext;
      if (opened == null) return;
      unawaited(Scrollable.ensureVisible(
        opened,
        duration: MediaQuery.disableAnimationsOf(opened)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ));
    });
  }

  void _close() => setState(() => _open = null);

  bool get _canSubmit =>
      !widget.isSaving &&
      !widget.isLoading &&
      widget.total > 0 &&
      widget.account != null &&
      widget.method != null;

  void _submit() {
    if (_canSubmit) widget.onSubmit();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              _submit,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
        },
        child: LayoutBuilder(builder: (context, box) {
          // En el computador, lo que se escribe a un lado y lo que se elige al otro.
          final sides = box.maxWidth >= 840;
          final edge = sides ? 24.0 : 16.0;
          final written = [
            _amount(
              context,
              // Lo que ocupan ocho cifras y «Leer boleta», con la letra de cada uno.
              isNarrow: box.maxWidth <
                  384 * MediaQuery.textScalerOf(context).scale(36) / 36,
            ),
            const SizedBox(height: 14),
            _text(widget.what, 'Qué fue', key: 'what', lines: 3),
            const SizedBox(height: 12),
            ..._supplier(context),
            const SizedBox(height: 12),
            _document(context),
          ];
          final chosen = [
            ..._parts(context),
            if (widget.note != null) ...[
              const SizedBox(height: 14),
              _text(widget.note!, 'Nota', key: 'note', lines: 3),
            ],
          ];
          Widget column(List<Widget> children) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children);
          final fields = SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(edge, 12, edge, 20),
            child: column([
              if (widget.above != null) widget.above!,
              if (sides)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: column(written)),
                  const SizedBox(width: 40),
                  Expanded(
                    child: column([
                      ...chosen,
                      const SizedBox(height: 20),
                      if (widget.footer != null) widget.footer!,
                      _button(),
                    ]),
                  ),
                ])
              else ...[
                ...written,
                const SizedBox(height: 8),
                ...chosen,
              ],
            ]),
          );
          final body = widget.wrapFields?.call(fields) ?? fields;
          if (sides) return body;
          return Column(children: [
            Expanded(child: body),
            if (widget.footer != null) widget.footer!,
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                border: Border(
                    top: BorderSide(
                        color: widget.footer == null
                            ? VinabikeThemeRoles.of(context).hairline
                            : Colors.transparent)),
              ),
              child: SafeArea(top: false, child: _button()),
            ),
          ]);
        }),
      );

  Widget _button() => VbButton(
        key: const ValueKey('expense-entry-submit'),
        label: widget.isRepeated
            ? '${widget.submitLabel} igual'
            : widget.showsTotalOnSubmit && widget.total > 0
                ? '${widget.submitLabel} ${jobStepMoney(widget.total)}'
                : widget.submitLabel,
        variant: widget.isRepeated
            ? VbButtonVariant.secondary
            : VbButtonVariant.primary,
        density: VbDensity.touch,
        expand: true,
        prominent: true,
        busy: widget.isSaving,
        onPressed: _canSubmit ? _submit : null,
      );

  // ───────────── Cuánto y qué fue ─────────────

  /// Angosto (la barra derecha, un teléfono con letra grande), el monto va solo en
  /// su línea: con «Leer boleta» al lado se perdían números desde $100.000.
  Widget _amount(BuildContext context, {required bool isNarrow}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final big = theme.textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -.5,
        color: scheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()]);
    if (widget.bank != null) {
      return Semantics(
        key: const ValueKey('expense-entry-amount'),
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text('Monto',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: Text(jobStepMoney(widget.total), style: big),
            ),
          ],
        ),
      );
    }
    final label =
        theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant);
    // Un solo `Flex` en los dos anchos: al cambiar de tamaño, el campo sigue
    // siendo el mismo y no suelta el teclado.
    return Flex(
      direction: isNarrow ? Axis.vertical : Axis.horizontal,
      verticalDirection:
          isNarrow ? VerticalDirection.up : VerticalDirection.down,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          flex: isNarrow ? 0 : 1,
          fit: FlexFit.tight,
          child: Semantics(
            label: isNarrow ? 'Monto' : null,
            child: TextField(
              key: const ValueKey('expense-entry-amount'),
              controller: widget.amount,
              focusNode: _amountFocus,
              enabled: !widget.isSaving,
              keyboardType: TextInputType.number,
              inputFormatters: const [ClpAmountInputFormatter()],
              textInputAction: TextInputAction.next,
              style: big,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                labelText: isNarrow ? null : 'Monto',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                labelStyle: label,
                floatingLabelStyle: label,
                hintText: '0',
                hintStyle: big?.copyWith(color: scheme.outline),
                prefixText: '\$',
                prefixStyle: big,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: scheme.primary, width: 2)),
              ),
            ),
          ),
        ),
        Row(
          mainAxisSize: isNarrow ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (isNarrow)
              Expanded(
                child: ExcludeSemantics(
                  child: Text('Monto',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ),
              ),
            if (widget.onRead != null)
              VbButton(
                key: const ValueKey('expense-entry-read'),
                label: widget.isReading ? 'Leyendo…' : 'Leer boleta',
                icon: Icons.document_scanner_outlined,
                variant: VbButtonVariant.text,
                busy: widget.isReading,
                onPressed: widget.isSaving ? null : widget.onRead,
              ),
            if (widget.more.isNotEmpty)
              VbMoreMenu(
                key: const ValueKey('expense-entry-more'),
                actions: widget.more,
                enabled: !widget.isSaving,
              ),
          ],
        ),
      ],
    );
  }

  Widget _text(
    TextEditingController controller,
    String label, {
    required String key,
    int lines = 1,
    TextInputAction action = TextInputAction.next,
  }) =>
      TextField(
        key: ValueKey('expense-entry-$key'),
        controller: controller,
        enabled: !widget.isSaving,
        minLines: 1,
        maxLines: lines,
        keyboardType: lines > 1 ? TextInputType.text : null,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: action,
        decoration: InputDecoration(labelText: label),
      );

  List<Widget> _supplier(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return [
      TextField(
        key: const ValueKey('expense-entry-supplier'),
        controller: widget.supplier,
        enabled: !widget.isSaving,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        onChanged: widget.onSupplierText,
        decoration: InputDecoration(
          labelText: 'Proveedor',
          suffixIcon: widget.supplier.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Quitar proveedor',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    widget.supplier.clear();
                    widget.onSupplierText('');
                  },
                ),
        ),
      ),
      for (final supplier in widget.suppliers)
        InkWell(
          key: ValueKey('expense-entry-supplier-${supplier.id}'),
          onTap: widget.isSaving ? null : () => widget.onSupplier(supplier),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                Expanded(
                  child: Text(supplier.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge),
                ),
                if (supplier.rut?.trim() case final rut? when rut.isNotEmpty)
                  Text(rut, style: quiet),
              ]),
            ),
          ),
        ),
    ];
  }

  // ───────────── Con qué se pagó ─────────────

  static const _usual = ['cash', 'transfer', 'card'];

  /// Los de siempre a la vista. El que nadie usa (cheque) entra si caben, o si es
  /// el de este gasto.
  List<PaymentMethod> get _shown {
    final usual = [
      for (final code in _usual)
        ...widget.methods.where((m) => m.code == code).take(1),
    ];
    final others = widget.methods.where((m) => !usual.contains(m));
    return [...usual, ...others].take(4).toList();
  }

  Widget _methods(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.methods.isEmpty) {
      return Text('No hay medios de pago configurados',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.error));
    }
    var shown = _shown;
    final method = widget.method;
    if (method != null && !shown.contains(method)) {
      shown = [...shown.take(3), method];
    }
    return LayoutBuilder(builder: (context, box) {
      const gap = 10.0;
      final columns = box.maxWidth >= 560 ? 4 : 2;
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Semantics(
        container: true,
        label: 'Medio de pago',
        child: Wrap(
          key: const ValueKey('expense-entry-methods'),
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final one in shown)
              SizedBox(
                width: width,
                child: PaymentMethodTile(
                  tapKey: ValueKey('expense-entry-method-${one.code}'),
                  method: one,
                  label: expenseMethodName(one.name),
                  isChosen: one.id == method?.id,
                  onTap: widget.isSaving
                      ? null
                      : () {
                          _close();
                          widget.onMethod(one);
                        },
                ),
              ),
          ],
        ),
      );
    });
  }

  // ───────────── Lo que ya viene puesto ─────────────

  List<Widget> _parts(BuildContext context) {
    final purchase = widget.purchase;
    final bank = widget.bank;
    final nothing = widget.isLoading ? '…' : 'Elegir';
    return [
      if (bank != null)
        _line(null, 'Banco', bank.name,
            key: 'bank', onTap: widget.onBank, isFixed: widget.onBank == null),
      _line(
        _Part.date,
        'Fecha',
        expenseEntryDay(widget.date),
        isFixed: bank != null,
        child: (context) => CalendarDatePicker(
          key: const ValueKey('expense-entry-calendar'),
          initialDate: widget.date,
          firstDate: DateTime(2020),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          onDateChanged: (day) {
            _close();
            widget.onDate(day);
          },
        ),
      ),
      _line(
        _Part.method,
        'Pagado con',
        widget.method == null
            ? nothing
            : expenseMethodName(widget.method!.name),
        isQuiet: widget.method == null,
        isFixed: bank != null,
        child: _methods,
      ),
      _line(
        _Part.kind,
        'Categoría',
        widget.account?.name ?? nothing,
        isQuiet: !widget.isAccountSure,
        child: (context) => _AccountPicker(
          accounts: widget.accounts,
          chosen: widget.account,
          onChosen: (account) {
            _close();
            widget.onAccount(account);
          },
        ),
      ),
      if (purchase != null)
        _line(
          _Part.purchase,
          'Compra',
          purchase.chosen == null
              ? 'Elegir'
              : '${purchase.chosen!.number} · ${purchase.chosen!.supplier}',
          isQuiet: purchase.chosen == null,
          child: (context) => _PurchasePicker(
            choice: purchase,
            onChosen: (chosen) {
              _close();
              purchase.onChosen(chosen);
            },
          ),
        ),
    ];
  }

  /// Una cosa que ya viene puesta: se lee de un vistazo y se cambia tocándola,
  /// salvo que [isFixed]. Con [onTap], lleva a otra parte.
  Widget _line(
    _Part? part,
    String label,
    String value, {
    WidgetBuilder? child,
    String? key,
    VoidCallback? onTap,
    bool isQuiet = false,
    bool isFixed = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLink = onTap != null;
    final isOpen = part != null && _open == part;
    final action = isLink || isFixed || widget.isSaving || widget.isLoading
        ? onTap
        : () => _toggle(part!);
    return Column(
      key: isOpen ? _openKey : null,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: !isFixed,
            expanded: isFixed || isLink ? null : isOpen,
            child: InkWell(
              key: ValueKey('expense-entry-${key ?? part!.name}'),
              onTap: action,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(children: [
                  Text(label,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: isLink
                            ? scheme.primary
                            : isQuiet
                                ? scheme.onSurfaceVariant
                                : null,
                        fontWeight: isQuiet ? FontWeight.w400 : FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (!isFixed) ...[
                    const SizedBox(width: 4),
                    Icon(
                        isLink
                            ? Icons.chevron_right
                            : isOpen
                                ? Icons.keyboard_arrow_up
                                : Icons.keyboard_arrow_down,
                        size: isLink ? 20 : null,
                        color:
                            isLink ? scheme.primary : scheme.onSurfaceVariant),
                  ],
                ]),
              ),
            ),
          ),
        ),
        if (isOpen)
          Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Builder(builder: child!)),
        Divider(height: 1, color: VinabikeThemeRoles.of(context).hairline),
      ],
    );
  }

  Widget _document(BuildContext context) {
    final theme = Theme.of(context);
    final type = widget.documentType;
    final hasNumber = widget.document.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VbSegmented<ExpenseDocumentType>(
          key: const ValueKey('expense-entry-document-types'),
          groupLabel: 'Documento',
          density: VbDensity.touch,
          prominent: true,
          value: type,
          onChanged: widget.onDocumentType,
          options: [
            for (final one in {
              ExpenseDocumentType.receipt,
              ExpenseDocumentType.invoice,
              // Un reembolso se pide en «⋯»; un gasto viejo puede ser un ticket o
              // no tener papel.
              type,
            })
              VbSegmentedOption(value: one, label: expenseDocumentName(one)),
          ],
        ),
        // Una boleta se anota sin número: sale si la lectura lo trajo.
        if (type == ExpenseDocumentType.invoice || hasNumber) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: _text(
                widget.document,
                switch (type) {
                  ExpenseDocumentType.invoice => 'N° de factura',
                  ExpenseDocumentType.receipt => 'N° de boleta',
                  _ => 'N° de documento',
                },
                key: 'document-number',
                action: TextInputAction.done,
              ),
            ),
            if (widget.iva > 0) ...[
              const SizedBox(width: 16),
              Text('IVA ${jobStepMoney(widget.iva)}',
                  style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ]),
        ],
      ],
    );
  }
}

/// Las categorías, en su sitio: las que más se usan primero, y se buscan por su
/// nombre o su código.
class _AccountPicker extends StatefulWidget {
  const _AccountPicker({
    required this.accounts,
    required this.chosen,
    required this.onChosen,
  });

  final List<Account> accounts;
  final Account? chosen;
  final ValueChanged<Account> onChosen;

  @override
  State<_AccountPicker> createState() => _AccountPickerState();
}

class _AccountPickerState extends State<_AccountPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final search = RowSearch(_search.text);
    final found = [
      for (final account in widget.accounts)
        if (search.matches([account.name, account.code])) account,
    ];
    return _Options(
      search: _search,
      hint: 'Buscar categoría',
      onSearch: () => setState(() {}),
      empty: 'Ninguna calza',
      options: [
        for (final account in found)
          _Option(
            key: ValueKey('expense-entry-account-${account.code}'),
            label: account.name,
            isChosen: account.id == widget.chosen?.id,
            onTap: () => widget.onChosen(account),
          ),
      ],
    );
  }
}

class _PurchasePicker extends StatefulWidget {
  const _PurchasePicker({required this.choice, required this.onChosen});

  final ExpensePurchaseChoice choice;
  final ValueChanged<ExpensePurchase?> onChosen;

  @override
  State<_PurchasePicker> createState() => _PurchasePickerState();
}

class _PurchasePickerState extends State<_PurchasePicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.choice.options;
    if (options == null) {
      return const SizedBox(
          height: 96, child: Center(child: CircularProgressIndicator()));
    }
    final search = RowSearch(_search.text);
    return _Options(
      search: _search,
      hint: 'Buscar por número, proveedor o monto',
      onSearch: () => setState(() {}),
      empty: 'Ninguna compra calza',
      options: [
        if (widget.choice.chosen != null)
          _Option(
            key: const ValueKey('expense-entry-purchase-none'),
            label: 'Ninguna',
            onTap: () => widget.onChosen(null),
          ),
        for (final purchase in options)
          if (search.matches([
            purchase.number,
            purchase.supplier,
            purchase.total.round(),
            jobStepMoney(purchase.total),
          ]))
            _Option(
              key: ValueKey('expense-entry-purchase-${purchase.id}'),
              label: '${purchase.supplier} · ${purchase.number}',
              detail: '${expenseEntryDay(purchase.day)} · '
                  '${jobStepMoney(purchase.total)}',
              isChosen: purchase.id == widget.choice.chosen?.id,
              onTap: () => widget.onChosen(purchase),
            ),
      ],
    );
  }
}

/// Un buscador y sus filas, abiertos en su sitio.
class _Options extends StatelessWidget {
  const _Options({
    required this.search,
    required this.hint,
    required this.onSearch,
    required this.options,
    required this.empty,
  });

  final TextEditingController search;
  final String hint;
  final VoidCallback onSearch;
  final List<Widget> options;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VbSearchField(
          fieldKey: const ValueKey('expense-entry-search'),
          controller: search,
          hint: hint,
          height: 44,
          onChanged: (_) => onSearch(),
          onClear: onSearch,
        ),
        const SizedBox(height: 4),
        if (options.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(empty,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          )
        else
          // Seis y media: se ve que hay más.
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 44 * 6.5),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: options,
            ),
          ),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.label,
    required this.onTap,
    this.detail,
    this.isChosen = false,
  });

  final String label;
  final String? detail;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: isChosen,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                        color: isChosen ? scheme.primary : null,
                        fontWeight: isChosen ? FontWeight.w700 : null)),
              ),
              if (detail != null) ...[
                const SizedBox(width: 10),
                Text(detail!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ],
              if (isChosen) ...[
                const SizedBox(width: 8),
                Icon(Icons.check, size: 18, color: scheme.primary),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
