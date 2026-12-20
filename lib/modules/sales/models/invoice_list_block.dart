import '../../../shared/services/list_pager.dart';
import '../../../shared/utils/row_search.dart';
import 'sales_models.dart';

/// A single request owns its clock. The due dates on either side of a
/// boundary must be counted against the same instant, even in the fallback.
class InvoiceListQuery {
  const InvoiceListQuery({
    required this.now,
    this.search = '',
    this.status,
    this.sort = 'date',
    this.ascending = false,
  });

  static const size = 100;
  final DateTime now;
  final String search;
  final InvoiceStatus? status;
  final String sort;
  final bool ascending;

  Map<String, dynamic> toJson({int page = 1, int pageSize = size}) => {
        'page': page,
        'page_size': pageSize,
        'patterns': RowSearch(search).patterns,
        if (status != null) 'status': status!.name,
        'sort': sort,
        'ascending': ascending,
        'now': now.toUtc().toIso8601String(),
      };

  /// Compatibility with installations without sales_invoice_page_v1.
  /// This is also the reference for the row-by-row SQL comparison.
  InvoiceListBlock filter(Iterable<Invoice> all,
      {int page = 1, int pageSize = size}) {
    final text = RowSearch(search);
    final invoices = all.where((invoice) {
      final matchesStatus = status == null
          ? invoice.status != InvoiceStatus.cancelled
          : invoice.status == status;
      return matchesStatus &&
          text.matches([
            invoice.invoiceNumber,
            invoice.customerName,
            invoice.customerRut,
          ]);
    }).toList()
      ..sort((a, b) {
        final comparison = switch (sort) {
          'invoice_number' => a.invoiceNumber.compareTo(b.invoiceNumber),
          'customer' => (a.customerName ?? '').compareTo(b.customerName ?? ''),
          'status' => a.status.name.compareTo(b.status.name),
          'total' => a.total.compareTo(b.total),
          'balance' => a.balance.compareTo(b.balance),
          _ => a.date.compareTo(b.date),
        };
        if (comparison == 0) return (a.id ?? '').compareTo(b.id ?? '');
        return ascending ? comparison : -comparison;
      });

    // The filter "Vencidas" uses status. The cards use the due date and
    // positive balances across the whole filter, including sent invoices.
    final collectibleInvoices = invoices.where(
      (invoice) =>
          invoice.status != InvoiceStatus.draft &&
          invoice.status != InvoiceStatus.cancelled &&
          invoice.balance > 0,
    );
    final totalReceivable =
        collectibleInvoices.fold(0.0, (sum, inv) => sum + inv.balance);
    final end = now.add(const Duration(days: 30));
    var overdue = 0.0;
    var dueIn30Days = 0.0;
    var overdueCount = 0;
    for (final invoice in collectibleInvoices) {
      final due = invoice.dueDate;
      if (due == null) continue;
      if (due.isBefore(now)) {
        overdue += invoice.balance;
        overdueCount++;
      } else if (due.isAfter(now) && due.isBefore(end)) {
        dueIn30Days += invoice.balance;
      }
    }

    final last = invoices.isEmpty ? 1 : (invoices.length - 1) ~/ pageSize + 1;
    final current = page.clamp(1, last);
    return InvoiceListBlock(
      page: current,
      total: invoices.length,
      rows: invoices.skip((current - 1) * pageSize).take(pageSize).toList(),
      receivable: totalReceivable,
      overdue: overdue,
      dueIn30Days: dueIn30Days,
      overdueCount: overdueCount,
    );
  }
}

/// These are list projections only. Never place them in the full invoice
/// cache or open the document actions until the invoice has been read by id.
class InvoiceListBlock implements ListBlock<Invoice> {
  const InvoiceListBlock({
    required this.page,
    required this.total,
    required this.rows,
    required this.receivable,
    required this.overdue,
    required this.dueIn30Days,
    required this.overdueCount,
  });

  @override
  final int page;
  @override
  final int total;
  @override
  final List<Invoice> rows;
  final double receivable, overdue, dueIn30Days;
  final int overdueCount;

  factory InvoiceListBlock.fromJson(Map<String, dynamic> json) =>
      InvoiceListBlock(
        page: json['page'] as int,
        total: json['total'] as int,
        rows: (json['rows'] as List)
            .cast<Map<String, dynamic>>()
            .map(Invoice.fromJson)
            .toList(growable: false),
        receivable: (json['receivable'] as num).toDouble(),
        overdue: (json['overdue'] as num).toDouble(),
        dueIn30Days: (json['due_in_30_days'] as num).toDouble(),
        overdueCount: json['overdue_count'] as int,
      );
}
