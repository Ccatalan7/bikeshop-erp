import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../models/account.dart';
import '../models/account_ledger.dart';
import '../../../shared/utils/error_words.dart';

class AccountLedgerPage extends StatefulWidget {
  final Account account;
  final bool isEmbedded;

  const AccountLedgerPage({
    super.key,
    required this.account,
    this.isEmbedded = false,
  });

  @override
  State<AccountLedgerPage> createState() => _AccountLedgerPageState();
}

class _AccountLedgerPageState extends State<AccountLedgerPage> {
  static const int _pageSize = 100;

  AccountLedger _ledger = const AccountLedger();
  bool _isLoading = true;
  bool _isLoadingMore = false;
  DateTime? _startDate;
  DateTime? _endDate;

  /// Una respuesta atrasada no pisa a la cuenta o las fechas pedidas después.
  int _loads = 0;

  @override
  void initState() {
    super.initState();
    _loadTransactions();
  }

  @override
  void didUpdateWidget(covariant AccountLedgerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account.id != widget.account.id) _loadTransactions();
  }

  Future<AccountLedger> _read({required int offset}) async {
    final accountId = widget.account.id;
    if (accountId == null || accountId.isEmpty) {
      throw Exception('Invalid account ID');
    }
    final answer = await context.read<DatabaseService>().rpc(
      'account_ledger_v1',
      params: {
        'p_account_id': accountId,
        'p_from': _day(_startDate),
        'p_to': _day(_endDate),
        'p_limit': _pageSize,
        'p_offset': offset,
      },
    );
    return AccountLedger.fromJson(Map<String, dynamic>.from(answer as Map));
  }

  static String? _day(DateTime? date) =>
      date == null ? null : DateFormat('yyyy-MM-dd').format(date);

  Future<void> _loadTransactions() async {
    final load = ++_loads;
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
    });
    try {
      final ledger = await _read(offset: 0);
      if (!mounted || load != _loads) return;
      setState(() {
        _ledger = ledger;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || load != _loads) return;
      // Sin respuesta no quedan a la vista las cifras de otra cuenta o fecha.
      setState(() {
        _ledger = const AccountLedger();
        _isLoading = false;
      });
      _showError(e);
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore) return;
    final load = _loads;
    setState(() => _isLoadingMore = true);
    try {
      final next = await _read(offset: _ledger.rows.length);
      if (!mounted || load != _loads) return;
      setState(() {
        _ledger = _ledger.followedBy(next);
        _isLoadingMore = false;
      });
    } catch (e) {
      if (!mounted || load != _loads) return;
      setState(() => _isLoadingMore = false);
      _showError(e);
    }
  }

  void _showError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Error cargando transacciones: ${errorWords(error)}'),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  Future<void> _selectDateRange() async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : null,
    );

    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
      });
      _loadTransactions();
    }
  }

  void _clearDateFilter() {
    setState(() {
      _startDate = null;
      _endDate = null;
    });
    _loadTransactions();
  }

  @override
  Widget build(BuildContext context) {
    final currencyFormat = ChileanUtils.currencyFormat;

    final body = Column(
      children: [
        // Header section (when embedded, simpler header)
        if (widget.isEmbedded)
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.account.name,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Código: ${widget.account.code} • ${widget.account.category.displayName}',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
        // Date filter section
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              ElevatedButton.icon(
                onPressed: _selectDateRange,
                icon: const Icon(Icons.date_range),
                label: Text(
                  _startDate != null && _endDate != null
                      ? '${DateFormat('dd/MM/yy').format(_startDate!)} - ${DateFormat('dd/MM/yy').format(_endDate!)}'
                      : 'Filtrar por fecha',
                ),
              ),
              if (_startDate != null || _endDate != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: _clearDateFilter,
                  tooltip: 'Limpiar filtro',
                ),
              ],
            ],
          ),
        ),

        // Summary cards
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Row(
            children: [
              Expanded(
                child: Card(
                  color: Colors.green[50],
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Débitos',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[700],
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            currencyFormat.format(_ledger.debit),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.green[800],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Card(
                  color: Colors.red[50],
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Créditos',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[700],
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            currencyFormat.format(_ledger.credit),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.red[800],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Card(
                  color: Colors.blue[50],
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Saldo',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[700],
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            currencyFormat.format(_ledger.balance),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue[800],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Transactions table
        Expanded(
          child: _isLoading
              ? const Center(child: BrandedLoading())
              : _ledger.rows.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.receipt_long_outlined,
                            size: 64,
                            color: Colors.grey[400],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'No hay transacciones',
                            style: TextStyle(
                              fontSize: 18,
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    )
                  : LayoutBuilder(builder: (context, constraints) {
                      if (constraints.maxWidth < 600) {
                        return ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          // Una fila extra al final: traer los que faltan.
                          itemCount: _ledger.rows.length + 1,
                          itemBuilder: (context, index) {
                            if (index == _ledger.rows.length) {
                              return _buildFooter();
                            }
                            return _buildMobileTransactionCard(
                              _ledger.rows[index],
                              currencyFormat,
                            );
                          },
                        );
                      }
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: ListView(
                          children: [
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                    minWidth: constraints.maxWidth - 32),
                                child: DataTable(
                                  columns: const [
                                    DataColumn(label: Text('Fecha')),
                                    DataColumn(label: Text('Asiento')),
                                    DataColumn(label: Text('Descripción')),
                                    DataColumn(
                                      label: Text('Débito'),
                                      numeric: true,
                                    ),
                                    DataColumn(
                                      label: Text('Crédito'),
                                      numeric: true,
                                    ),
                                  ],
                                  rows: _ledger.rows.map((row) {
                                    return DataRow(
                                      cells: [
                                        DataCell(
                                          Text(
                                            DateFormat('dd/MM/yyyy')
                                                .format(row.date),
                                          ),
                                        ),
                                        DataCell(Text(row.entryNumber)),
                                        DataCell(
                                          SizedBox(
                                            width: 300,
                                            child: Text(
                                              row.description,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                        DataCell(
                                          Text(
                                            row.debit > 0
                                                ? currencyFormat
                                                    .format(row.debit)
                                                : '',
                                            style: TextStyle(
                                              color: Colors.green[700],
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                        DataCell(
                                          Text(
                                            row.credit > 0
                                                ? currencyFormat
                                                    .format(row.credit)
                                                : '',
                                            style: TextStyle(
                                              color: Colors.red[700],
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                            _buildFooter(),
                          ],
                        ),
                      );
                    }),
        ),

        const SizedBox(height: 16),
      ],
    );

    // Return with or without Scaffold wrapper
    if (widget.isEmbedded) {
      return body;
    } else {
      return Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.account.name),
              Text(
                'Código: ${widget.account.code}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        body: body,
      );
    }
  }

  /// Cuántos movimientos hay y el control que trae los que faltan.
  Widget _buildFooter() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: _isLoadingMore
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            : _ledger.hasMore
                ? OutlinedButton.icon(
                    onPressed: _loadMore,
                    icon: const Icon(Icons.expand_more, size: 18),
                    label: Text(
                      'Ver más · ${_ledger.rows.length} de ${_ledger.total}',
                    ),
                  )
                : Text(
                    '${_ledger.total} movimientos',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
      ),
    );
  }

  Widget _buildMobileTransactionCard(
    AccountLedgerRow row,
    NumberFormat currencyFormat,
  ) {
    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  DateFormat('dd/MM/yy').format(row.date),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(row.entryNumber,
                    style: TextStyle(
                        fontFamily: 'monospace', color: Colors.grey[700])),
              ],
            ),
            const SizedBox(height: 8),
            Text(row.description, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (row.debit > 0)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('DÉBITO',
                          style: TextStyle(fontSize: 10, color: Colors.green)),
                      Text(currencyFormat.format(row.debit),
                          style: const TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.bold)),
                    ],
                  )
                else
                  const SizedBox(),
                if (row.credit > 0)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('CRÉDITO',
                          style: TextStyle(fontSize: 10, color: Colors.red)),
                      Text(currencyFormat.format(row.credit),
                          style: const TextStyle(
                              color: Colors.red, fontWeight: FontWeight.bold)),
                    ],
                  )
                else
                  const SizedBox(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
