import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../models/account.dart';
import '../models/journal_entry.dart';
import '../services/accounting_service.dart';

/// Un asiento escrito a mano: lo que ningún documento explica. Las ventas, las
/// compras y los gastos hacen el suyo solos.
class JournalEntryFormPage extends StatelessWidget {
  const JournalEntryFormPage({super.key});

  static void _close(BuildContext context) => ReturnNavigation.close(
        context,
        fallbackRoute: '/accounting/journal-entries',
      );

  @override
  Widget build(BuildContext context) {
    final accounting = context.read<AccountingService>();
    return MainLayout(
      title: 'Nuevo asiento',
      body: JournalEntryForm(
        loadAccounts: accounting.getAccounts,
        post: accounting.journalEntries.postManualEntry,
        onCancel: () => _close(context),
        onPosted: (number) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${number ?? 'El asiento'} quedó en el libro'),
            ),
          );
          _close(context);
        },
      ),
    );
  }
}

typedef PostManualEntry = Future<String?> Function({
  required String operationKey,
  required DateTime date,
  required JournalEntryType type,
  required String description,
  required List<JournalLine> lines,
  String? reason,
});

class JournalEntryForm extends StatefulWidget {
  const JournalEntryForm({
    super.key,
    required this.loadAccounts,
    required this.post,
    required this.onPosted,
    required this.onCancel,
  });

  final Future<List<Account>> Function() loadAccounts;
  final PostManualEntry post;

  /// El número que le dio la base.
  final ValueChanged<String?> onPosted;
  final VoidCallback onCancel;

  @override
  State<JournalEntryForm> createState() => _JournalEntryFormState();
}

class _JournalEntryFormState extends State<JournalEntryForm> {
  static const List<JournalEntryType> _writtenTypes = [
    JournalEntryType.manual,
    JournalEntryType.adjustment,
    JournalEntryType.opening,
    JournalEntryType.closing,
  ];

  final _description = TextEditingController();
  final _reason = TextEditingController();

  /// Una por formulario: si la respuesta se pierde y se guarda de nuevo, la
  /// base devuelve el asiento que ya hizo en vez de repetirlo.
  final String _operationKey = 'asiento-manual:${const Uuid().v4()}';

  final List<_JournalLineDraft> _lines = [];
  List<Account> _accounts = const [];
  DateTime _date = DateTime.now();
  JournalEntryType _type = JournalEntryType.adjustment;
  bool _loading = true;
  bool _saving = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _addLine();
    _addLine();
    _loadAccounts();
  }

  @override
  void dispose() {
    _description.dispose();
    _reason.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    setState(() {
      _loading = true;
      _failure = null;
    });
    try {
      final accounts = (await widget.loadAccounts())
          .where((account) => account.isActive && account.id != null)
          .toList()
        ..sort((a, b) => a.code.compareTo(b.code));
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failure = 'No se pudieron leer las cuentas: $error';
      });
    }
  }

  void _addLine() {
    final line = _JournalLineDraft();
    line.debit.addListener(_refresh);
    line.credit.addListener(_refresh);
    _lines.add(line);
  }

  void _removeLine(_JournalLineDraft line) {
    setState(() => _lines.remove(line));
    // Su campo todavía está montado en este cuadro.
    WidgetsBinding.instance.addPostFrameCallback((_) => line.dispose());
  }

  /// Al corregir algo, el motivo del rechazo anterior ya no dice nada.
  void _refresh() {
    if (mounted) setState(() => _failure = null);
  }

  int get _debit => _lines.fold(0, (sum, line) => sum + line.debitClp);
  int get _credit => _lines.fold(0, (sum, line) => sum + line.creditClp);
  List<_JournalLineDraft> get _written =>
      _lines.where((line) => !line.isEmpty).toList(growable: false);

  /// Lo que falta para poder contabilizar, o nulo si está listo.
  String? get _missing {
    if (_description.text.trim().isEmpty) return 'Falta la descripción';
    if (_written.length < 2) return 'Faltan líneas';
    if (_written.any((line) => line.account == null)) {
      return 'Falta la cuenta de una línea';
    }
    if (_written.any((line) => line.debitClp + line.creditClp == 0)) {
      return 'Falta el monto de una línea';
    }
    final apart = _debit - _credit;
    if (apart == 0) return null;
    return 'Falta ${_clp(apart.abs())} en el ${apart > 0 ? 'haber' : 'debe'}';
  }

  static final NumberFormat _thousands = NumberFormat('#,##0', 'es_CL');
  static String _clp(int amount) => '\$${_thousands.format(amount)}';

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      // La base no acepta más allá: una fecha lejana es un error de tipeo.
      lastDate: today.add(const Duration(days: 30)),
      locale: const Locale('es', 'CL'),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _post() async {
    if (_saving || _missing != null) return;
    setState(() {
      _saving = true;
      _failure = null;
    });
    try {
      final number = await widget.post(
        operationKey: _operationKey,
        date: _date,
        type: _type,
        description: _description.text,
        reason: _reason.text,
        lines: [
          for (final line in _written)
            JournalLine(
              accountId: line.account!.id!,
              accountCode: line.account!.code,
              accountName: line.account!.name,
              description: '',
              debitAmount: line.debitClp.toDouble(),
              creditAmount: line.creditClp.toDouble(),
            ),
        ],
      );
      if (mounted) widget.onPosted(number);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failure = _failureText(error);
      });
    }
  }

  static String _failureText(Object error) {
    final text = error.toString();
    if (text.contains('manual_journal_key_reused')) {
      return 'Este asiento ya se había guardado. Está en la lista.';
    }
    if (text.contains('manual_journal_account_unknown')) {
      return 'Una de las cuentas se apagó o ya no existe.';
    }
    if (text.contains('manual_journal_invalid')) {
      return 'La fecha o la descripción no sirven.';
    }
    if (text.contains('accounting_access_required')) {
      return 'Tu cuenta no puede contabilizar.';
    }
    return 'No se pudo guardar: $error';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: BrandedLoading());
    if (_accounts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_failure ?? 'No hay cuentas activas'),
            const SizedBox(height: 12),
            VbButton(label: 'Reintentar', onPressed: _loadAccounts),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) =>
          _form(context, wide: constraints.maxWidth >= 720),
    );
  }

  Widget _form(BuildContext context, {required bool wide}) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.all(wide ? 24 : 16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _head(wide: wide),
                      const SizedBox(height: 24),
                      for (final line in _lines) ...[
                        _line(context, line, wide: wide),
                        SizedBox(height: wide ? 12 : 20),
                      ],
                      Align(
                        alignment: Alignment.centerLeft,
                        child: VbButton(
                          label: 'Agregar línea',
                          icon: Icons.add,
                          variant: VbButtonVariant.text,
                          onPressed: _saving ? null : () => setState(_addLine),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Material(
          color: theme.cardColor,
          child: SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: theme.dividerColor)),
              ),
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 24 : 16,
                vertical: 12,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: _foot(context, wide: wide),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _head({required bool wide}) {
    final date = InkWell(
      key: const ValueKey('journal-entry-date'),
      onTap: _saving ? null : _pickDate,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Fecha',
          border: OutlineInputBorder(),
          suffixIcon: Icon(Icons.calendar_today_outlined),
        ),
        child: Text(ChileanUtils.dateFormat.format(_date)),
      ),
    );
    final type = DropdownButtonFormField<JournalEntryType>(
      initialValue: _type,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Tipo',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final type in _writtenTypes)
          DropdownMenuItem(value: type, child: Text(type.displayName)),
      ],
      onChanged:
          _saving ? null : (type) => setState(() => _type = type ?? _type),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: date),
            const SizedBox(width: 12),
            Expanded(child: type),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('journal-entry-description'),
          controller: _description,
          enabled: !_saving,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Descripción',
            border: OutlineInputBorder(),
            counterText: '',
          ),
          onChanged: (_) => _refresh(),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('journal-entry-reason'),
          controller: _reason,
          enabled: !_saving,
          maxLength: 2000,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Motivo',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
      ],
    );
  }

  Widget _line(
    BuildContext context,
    _JournalLineDraft line, {
    required bool wide,
  }) {
    final account = _AccountField(
      key: ObjectKey(line),
      accounts: _accounts,
      enabled: !_saving,
      onChanged: (account) {
        line.account = account;
        _refresh();
      },
    );
    final debit = _AmountField(
      label: 'Debe',
      controller: line.debit,
      enabled: !_saving,
      onTyped: line.credit.clear,
    );
    final credit = _AmountField(
      label: 'Haber',
      controller: line.credit,
      enabled: !_saving,
      onTyped: line.debit.clear,
    );
    final remove = IconButton(
      tooltip: 'Quitar línea',
      icon: const Icon(Icons.close),
      onPressed: _saving || _lines.length <= 2 ? null : () => _removeLine(line),
    );
    if (wide) {
      return Row(
        children: [
          Expanded(flex: 5, child: account),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: debit),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: credit),
          remove,
        ],
      );
    }
    return Column(
      children: [
        Row(children: [Expanded(child: account), remove]),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: debit),
            const SizedBox(width: 12),
            Expanded(child: credit),
          ],
        ),
      ],
    );
  }

  Widget _foot(BuildContext context, {required bool wide}) {
    final theme = Theme.of(context);
    final missing = _missing;
    final state = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Debe ${_clp(_debit)} · Haber ${_clp(_credit)}',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 2),
        Text(
          _failure ?? missing ?? 'Cuadra',
          key: const ValueKey('journal-entry-state'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: _failure != null
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final cancel = VbButton(
      label: 'Cancelar',
      variant: VbButtonVariant.secondary,
      onPressed: _saving ? null : widget.onCancel,
    );
    final post = VbButton(
      label: 'Contabilizar',
      busy: _saving,
      onPressed: missing == null ? _post : null,
    );
    if (wide) {
      return Row(
        children: [
          Expanded(child: state),
          cancel,
          const SizedBox(width: 12),
          post,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        state,
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: cancel),
            const SizedBox(width: 12),
            Expanded(child: post),
          ],
        ),
      ],
    );
  }
}

/// Lo que se va escribiendo en una línea.
class _JournalLineDraft {
  Account? account;
  final debit = TextEditingController();
  final credit = TextEditingController();

  int get debitClp => _clp(debit.text);
  int get creditClp => _clp(credit.text);
  bool get isEmpty => account == null && debitClp == 0 && creditClp == 0;

  /// El campo escribe los miles con punto: «1.500» son mil quinientos.
  static int _clp(String text) =>
      int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  void dispose() {
    debit.dispose();
    credit.dispose();
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.label,
    required this.controller,
    required this.enabled,
    required this.onTyped,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;

  /// Un monto va al debe o al haber: escribir en uno borra el otro.
  final VoidCallback onTyped;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        enabled: enabled,
        textAlign: TextAlign.right,
        keyboardType: TextInputType.number,
        inputFormatters: const [ClpAmountInputFormatter()],
        decoration: InputDecoration(
          labelText: label,
          prefixText: '\$ ',
          border: const OutlineInputBorder(),
        ),
        onChanged: (text) {
          if (text.isNotEmpty) onTyped();
        },
      );
}

/// La cuenta, buscada por su código o por cualquier palabra de su nombre.
class _AccountField extends StatelessWidget {
  const _AccountField({
    super.key,
    required this.accounts,
    required this.enabled,
    required this.onChanged,
  });

  final List<Account> accounts;
  final bool enabled;
  final ValueChanged<Account?> onChanged;

  static String _label(Account account) => '${account.code} · ${account.name}';

  static String _plain(String text) {
    const from = 'áéíóúüñ';
    const to = 'aeiouun';
    var plain = text.toLowerCase();
    for (var i = 0; i < from.length; i++) {
      plain = plain.replaceAll(from[i], to[i]);
    }
    return plain;
  }

  Iterable<Account> _matches(String typed) {
    final words =
        _plain(typed).split(RegExp(r'[\s·]+')).where((word) => word.isNotEmpty);
    return accounts.where((account) {
      final text = _plain(_label(account));
      return words.every(text.contains);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Autocomplete<Account>(
        displayStringForOption: _label,
        optionsBuilder: (value) => _matches(value.text),
        onSelected: onChanged,
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
            TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          decoration: const InputDecoration(
            labelText: 'Cuenta',
            border: OutlineInputBorder(),
          ),
          // Cambiar el texto después de elegir deja de ser esa cuenta.
          onChanged: (_) => onChanged(null),
          onSubmitted: (_) => onSubmitted(),
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: 280,
                maxWidth: constraints.maxWidth,
              ),
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                shrinkWrap: true,
                children: [
                  for (final account in options)
                    ListTile(
                      dense: true,
                      title: Text(_label(account)),
                      onTap: () => onSelected(account),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
