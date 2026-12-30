import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;

/// Con cuál total se cobra un trabajo cuya factura no suma lo mismo.
enum JobInvoiceTotal { invoice, job }

/// La factura confirmada y su trabajo no suman lo mismo. La base no registró el
/// pago y dice las dos cifras: la persona elige con cuál se cobra
/// (`charge_job_invoice_v1`, 20261231320000).
@immutable
class JobInvoiceDifference implements Exception {
  const JobInvoiceDifference({
    required this.invoiceNumber,
    required this.invoiceTotal,
    required this.jobNumber,
    required this.jobTotal,
    required this.paid,
    required this.canUpdate,
  });

  final String invoiceNumber;
  final int invoiceTotal;
  final String jobNumber;
  final int jobTotal;

  /// Lo ya pagado de esa factura.
  final int paid;

  /// Si la factura se puede poner al día desde el cobro. Con otras líneas se mueve
  /// stock, y eso se corrige en ella.
  final bool canUpdate;

  /// Nulo si la base se negó por otra cosa.
  static JobInvoiceDifference? fromRefusal(Object error) {
    if (error is! PostgrestException || error.hint != 'job_invoice_differs') {
      return null;
    }
    try {
      final raw = error.details;
      final said = (raw is Map ? raw : jsonDecode('$raw')) as Map;
      int pesos(String field) => (said[field] as num).round();
      return JobInvoiceDifference(
        invoiceNumber: '${said['invoice_number']}',
        invoiceTotal: pesos('invoice_total'),
        jobNumber: '${said['job_number']}',
        jobTotal: pesos('job_total'),
        paid: pesos('paid'),
        canUpdate: said['can_update'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  int totalFrom(JobInvoiceTotal from) => switch (from) {
        JobInvoiceTotal.invoice => invoiceTotal,
        JobInvoiceTotal.job => jobTotal,
      };

  /// Cuánto se cobra con ese total: lo escrito, o todo el saldo si eso era.
  int amountFrom(JobInvoiceTotal from, {required int typed}) {
    final due = totalFrom(from) - paid;
    return typed >= invoiceTotal - paid || typed > due ? due : typed;
  }

  @override
  String toString() => 'La factura $invoiceNumber suma '
      '${jobStepMoney(invoiceTotal.toDouble())} y el trabajo $jobNumber, '
      '${jobStepMoney(jobTotal.toDouble())}';
}
