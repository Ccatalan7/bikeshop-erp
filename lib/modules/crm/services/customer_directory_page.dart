import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/list_pager.dart';
import '../../../shared/services/list_reader.dart';
import '../../../shared/utils/row_search.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../sales/models/sales_models.dart';
import '../models/crm_models.dart';
import '../models/google_review.dart';
import 'customer_directory.dart';

class CustomerDirectoryQuery {
  const CustomerDirectoryQuery({
    this.view = CustomerListView.active,
    this.search = '',
  });

  static const size = 50;
  final CustomerListView view;
  final String search;

  Map<String, dynamic> toJson(int page, {int pageSize = size}) => {
        'view': view.name,
        'page': page,
        'page_size': pageSize,
        if (search.trim().isNotEmpty) ...{
          'query': foldSearchText(search).trim(),
          'patterns': RowSearch(search).patterns
        },
      };

  /// Keep the relational scoring of the bike finder. Equal scores retain
  /// the order of this view, even at a page boundary.
  CustomerDirectoryPage filter(
      List<CustomerDirectoryEntry> all, List<Invoice> unassigned,
      {int page = 1, int pageSize = size, bool invoicesFailed = false}) {
    final rows = customerDirectoryView(all, view);
    var elsewhere = 0;
    if (search.trim().isNotEmpty) {
      final literal = RowSearch(search);
      final scores = {
        for (final row in all)
          row: customerDirectorySearchScore(row, search, literal: literal),
      };
      final order = {for (final (index, row) in rows.indexed) row: index};
      rows.removeWhere((row) => scores[row] == 0);
      rows.sort((a, b) {
        final cmp = scores[b]!.compareTo(scores[a]!);
        return cmp == 0 ? order[a]!.compareTo(order[b]!) : cmp;
      });
      elsewhere = scores.values.where((s) => s > 0).length - rows.length;
    }
    final current =
        rows.isEmpty ? 1 : page.clamp(1, (rows.length - 1) ~/ pageSize + 1);
    final owing = all.where((r) => r.owedInvoices.isNotEmpty);
    final invoices = [...owing.expand((r) => r.owedInvoices), ...unassigned];
    DateTime? oldest(List<Invoice> bills) => bills.isEmpty
        ? null
        : bills.map((i) => i.date).reduce((a, b) => a.isBefore(b) ? a : b);
    double amount(List<Invoice> bills) =>
        bills.fold(0.0, (sum, i) => sum + i.balance);
    return CustomerDirectoryPage(
      page: current,
      total: rows.length,
      elsewhere: elsewhere,
      rows: rows.skip((current - 1) * pageSize).take(pageSize).toList(),
      activeCount: all.where((row) => row.hasActivity).length,
      allCount: all.length,
      workshopCount: all.where((row) => row.inWorkshop).length,
      owedCount: owing.length,
      reviewedCount: all.where((row) => row.review != null).length,
      owedTotal: amount(invoices),
      owedInvoiceCount: invoices.length,
      oldestOwed: oldest(invoices),
      unassignedCount: unassigned.length,
      unassignedOldest: oldest(unassigned),
      unassignedTotal: amount(unassigned),
      unassignedNumbers: view == CustomerListView.owed && search.trim().isEmpty
          ? unassigned.map((i) => i.invoiceNumber).join(' · ')
          : '',
      invoicesFailed: invoicesFailed,
    );
  }
}

/// The totals and oldest invoice are for the entire directory. The footer
/// counts only matches in this view and, separately, in other views.
class CustomerDirectoryPage implements ListBlock<CustomerDirectoryEntry> {
  const CustomerDirectoryPage({
    required this.page,
    required this.total,
    required this.elsewhere,
    required this.rows,
    required this.activeCount,
    required this.allCount,
    required this.workshopCount,
    required this.owedCount,
    required this.owedTotal,
    required this.owedInvoiceCount,
    required this.oldestOwed,
    required this.unassignedCount,
    required this.unassignedTotal,
    required this.unassignedOldest,
    required this.unassignedNumbers,
    this.reviewedCount = 0,
    this.googleReviews,
    this.invoicesFailed = false,
  });

  @override
  final int page;
  @override
  final int total;
  @override
  final List<CustomerDirectoryEntry> rows;
  final int elsewhere,
      activeCount,
      allCount,
      workshopCount,
      owedCount,
      owedInvoiceCount,
      reviewedCount,
      unassignedCount;

  /// Las reseñas del local, con las que no se sabe de quién son.
  final GoogleReviewTotals? googleReviews;
  final DateTime? oldestOwed, unassignedOldest;
  final String unassignedNumbers;
  final double owedTotal, unassignedTotal;
  final bool invoicesFailed;

  factory CustomerDirectoryPage.fromJson(Map<String, dynamic> json) {
    DateTime? date(Object? value) =>
        value == null ? null : DateTime.parse(value as String);
    CustomerDirectoryEntry entry(Map<String, dynamic> row) {
      final customer = Customer.fromJson({
        ...row['customer'] as Map<String, dynamic>,
        'tenant_id': row['tenant_id']
      });
      final bikes = (row['bikes'] as List)
          .cast<Map<String, dynamic>>()
          .map(Bike.fromJson)
          .toList();
      return CustomerDirectoryEntry(
        customer: customer,
        bikes: bikes,
        mainBike:
            bikes.where((bike) => bike.id == row['main_bike_id']).firstOrNull,
        workshopJob: row['workshop_job'] == null
            ? null
            : MechanicJob.fromJson(row['workshop_job'] as Map<String, dynamic>),
        lastVisitAt: date(row['last_visit_at']),
        paid: (row['paid'] as num).toDouble(),
        owedInvoices: (row['owed_invoices'] as List)
            .cast<Map<String, dynamic>>()
            .map(Invoice.fromJson)
            .toList(),
        hasActivity: row['has_activity'] as bool,
        review: row['review'] is Map
            ? GoogleReview.fromJson(
                Map<String, dynamic>.from(row['review'] as Map))
            : null,
      );
    }

    return CustomerDirectoryPage(
      page: json['page'] as int,
      total: json['total'] as int,
      elsewhere: json['elsewhere'] as int,
      rows: (json['rows'] as List)
          .cast<Map<String, dynamic>>()
          .map(entry)
          .toList(),
      activeCount: json['active_count'] as int,
      allCount: json['all_count'] as int,
      workshopCount: json['workshop_count'] as int,
      owedCount: json['owed_count'] as int,
      reviewedCount: json['reviewed_count'] as int? ?? 0,
      googleReviews: json['google_reviews'] is Map
          ? GoogleReviewTotals.fromJson(
              Map<String, dynamic>.from(json['google_reviews'] as Map))
          : null,
      owedTotal: (json['owed_total'] as num).toDouble(),
      owedInvoiceCount: json['owed_invoice_count'] as int,
      oldestOwed: date(json['oldest_owed']),
      unassignedCount: json['unassigned_count'] as int,
      unassignedTotal: (json['unassigned_total'] as num).toDouble(),
      unassignedOldest: date(json['unassigned_oldest']),
      unassignedNumbers: json['unassigned_numbers'] as String? ?? '',
    );
  }
}

class CustomerDirectoryReader {
  CustomerDirectoryReader(this.reader);
  final ListReader reader;

  void invalidate() => reader.invalidate();

  Stream<String> watch() => reader.watch(const {
        'customers',
        'bikes',
        'mechanic_job_bikes',
        'mechanic_jobs',
        'job_statuses',
        'sales_invoices',
      });

  Future<CustomerDirectoryPage> fetch(CustomerDirectoryQuery query, int page,
      {bool Function()? visible}) async {
    try {
      return CustomerDirectoryPage.fromJson(
        await reader.read('customer_directory_page_v1', query.toJson(page)),
      );
    } catch (error) {
      if (!ListReader.missing(error) || visible?.call() == false) rethrow;
    }

    // Older database only. A failed sales read must leave payments unknown.
    var invoicesFailed = false;
    Future<List<Map<String, dynamic>>> invoices() async {
      try {
        return await reader.readAll('sales_invoices',
            columns:
                'id,tenant_id,customer_id,invoice_number,date,status,total,paid_amount,balance');
      } on AuthorityScopeChangedException {
        rethrow;
      } catch (_) {
        invoicesFailed = true;
        return [];
      }
    }

    final [people, bikes, jobs, links, statuses, rawBills] = await Future.wait([
      reader.readAll('customers', columns: 'id,tenant_id,name,rut,email,phone'),
      reader.readAll('bikes',
          columns:
              'id,tenant_id,customer_id,brand,model,year,serial_number,color,bike_type,is_active,created_at'),
      reader.readAll('mechanic_jobs',
          columns:
              'id,tenant_id,customer_id,bike_id,job_number,arrival_date,completed_at,delivered_at,status,status_id,deleted_at,intake_kind,client_request,diagnosis,work_performed,notes'),
      reader.readAll('mechanic_job_bikes',
          columns: 'id,tenant_id,job_id,bike_id,order_index'),
      reader.readAll('job_statuses',
          columns: 'id,tenant_id,name,code,color,triggers_delivery'),
      invoices(),
    ]);
    final bills = rawBills.map(Invoice.fromJson).toList();
    final statusById = {for (final status in statuses) status['id']: status};
    final byJob = <String, List<MechanicJobBike>>{};
    final related = links.map(MechanicJobBike.fromJson).toList()
      ..sort((a, b) {
        final byOrder = a.orderIndex.compareTo(b.orderIndex);
        return byOrder != 0 ? byOrder : a.id!.compareTo(b.id!);
      });
    for (final row in related) {
      byJob.putIfAbsent(row.jobId, () => []).add(row);
    }
    final all = buildCustomerDirectory(
      customers: people.map(Customer.fromJson).toList(),
      bikes: bikes.map(Bike.fromJson).toList(),
      jobs: [
        for (final job in jobs)
          MechanicJob.fromJson(
              {...job, 'job_status': statusById[job['status_id']]})
      ],
      invoices: bills,
      jobBikesByJobId: byJob,
    );
    final ids = {for (final row in all) row.customer.id};
    final unassigned = bills
        .where((i) => invoiceIsOwed(i) && !ids.contains(i.customerId))
        .toList()
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : a.id!.compareTo(b.id!);
      });
    return query.filter(all, unassigned,
        page: page, invoicesFailed: invoicesFailed);
  }
}
