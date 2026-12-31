import '../../../shared/models/product.dart';
import '../../../shared/services/inventory_service.dart';
import '../models/bikeshop_models.dart';
import '../models/job_quote_adjust.dart';
import 'bike_pending_work.dart';
import 'bike_product_compatibility_service.dart';
import 'bikeshop_service.dart';
import 'job_line_approvals.dart';
import 'job_line_edits.dart';
import 'job_line_save.dart';
import 'job_lines_editor.dart';
import 'job_quote_adjust_service.dart';
import 'part_bike_fact_change.dart';
import 'service_wizard_service.dart';

/// Las líneas de un trabajo contra la base, por los mismos comandos que el
/// formulario.
class JobLinesServerGateway extends JobLinesGateway {
  JobLinesServerGateway({
    required BikeshopService shop,
    required InventoryService inventory,
    this.label,
    JobQuoteAdjustService? quotes,
    BikePendingWorkService? pending,
  })  : _shop = shop,
        _inventory = inventory,
        _quotes = quotes ?? JobQuoteAdjustService.shared,
        _pending = pending ?? BikePendingWorkService.shared;

  final BikeshopService _shop;
  final InventoryService _inventory;
  final JobQuoteAdjustService _quotes;
  final BikePendingWorkService _pending;

  /// Cómo se nombra el trabajo si su guardado queda en la bandeja: `PG-00752`.
  final String? Function()? label;

  late final _approvals = JobLineApprovalService();
  late final _wizard = ServiceWizardService();
  late final _specs = BikeProductCompatibilityService();

  @override
  Future<List<MechanicJobItem>> read(String jobId) async => [
        ...?(await _shop.getJobItemsForJobs([jobId]))[jobId]
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Future<JobLineSaveResult> save({
    required String operationKey,
    required String jobId,
    required List<MechanicJobItem> seen,
    required List<MechanicJobItem> lines,
    required Set<String> added,
  }) =>
      _shop.saveJobLines(
        operationKey: operationKey,
        label: label?.call(),
        params: _shop.buildJobLineSaveParams(
          jobId: jobId,
          seenLines: [
            for (final line in seen)
              JobLineVersion(id: line.id!, version: line.version!),
          ],
          lines: [
            for (final line in lines)
              JobLineToSave(
                clientKey: line.id!,
                item: line,
                persisted: !added.contains(line.id),
              ),
          ],
          bikeFacts: const {},
          // La factura en borrador queda al día en la misma transacción.
          invoice: true,
        ),
      );

  /// Puede estar esperando detrás de otro del mismo trabajo: salen en orden.
  @override
  Future<JobLineSaveResult?> settle(String operationKey,
      {required String jobId}) async {
    await _shop.resumePendingBikeCommands(jobId: jobId);
    return _shop.settleJobLineSave(operationKey);
  }

  @override
  Future<bool> resume(String jobId) async =>
      (await _shop.resumePendingBikeCommands(jobId: jobId))
          .any((run) => run.outcome.wrote);

  @override
  Future<String?> decline(String lineId, {required String operationKey}) =>
      _approvals.decline(itemId: lineId, operationKey: operationKey);

  /// Por el mismo comando de «Ajustar presupuesto»: todo o nada, sin avisarle a
  /// nadie.
  @override
  Future<Map<String, String>> leave(String jobId, List<String> lineIds,
      {required String operationKey}) async {
    for (var times = 1;; times++) {
      final (:quote, :refusal) = await _quotes.load(jobId);
      if (quote == null) throw JobLinesRefused(_short(refusal));
      final result = await _quotes.apply(
        jobId: jobId,
        out: JobQuoteOut.lines(lineIds),
        seen: quote.message.seen,
        then: JobQuoteThen.save,
        operationKey: operationKey,
      );
      if (result.ok) break;
      // Alguien lo cambió recién, o no se supo si llegó: con la misma llave no se
      // hace dos veces.
      final again =
          result.changedMeanwhile || result.reason == 'outcome_unknown';
      if (!again || times == 3) {
        throw JobLinesRefused(again ? 'No se guardó' : _short(result.message));
      }
    }
    return {
      for (final work in await _pending.load(jobId: jobId))
        if (work.sameJob && lineIds.contains(work.itemId))
          if (work.declinedId case final id?) work.itemId: id,
    };
  }

  static String _short(String? message) =>
      message == null || message == JobQuoteAdjustResult.fallbackMessage
          ? 'No se guardó'
          : message.replaceFirst(RegExp(r'\.$'), '');

  @override
  Future<void> restore(String declinedId, {required String operationKey}) =>
      _approvals.restore(declinedId: declinedId, operationKey: operationKey);

  @override
  Future<Product?> product(String id) => _inventory.getProductById(id);

  @override
  Future<JobLineProducts> about(Iterable<MechanicJobItem> lines) async {
    final services = {
      for (final line in lines)
        if (line.serviceProductId case final id?) id,
    };
    final parts = {
      for (final line in lines)
        if (jobLineIsPart(line)) line.productId!,
    };
    final (profiles, links, specs) = await (
      services.isEmpty
          ? Future.value(const <String, ServiceWizardProfile?>{})
          : _wizard.getProfilesForProducts(services),
      parts.isEmpty
          ? Future.value(const <BikeFactSpecLink>[])
          : BikeFactSpecLinks.load(),
      _specs.specValuesOf(parts),
    ).wait;
    return JobLineProducts(
      services: {
        for (final id in services)
          id: ServiceWizardService.normalizeProfile(profiles[id]),
      },
      links: links ?? const [],
      specs: specs,
    );
  }

  @override
  Future<List<Product>> search(String text, {required bool onlyParts}) =>
      _inventory.searchProducts(
        text,
        // De más: lo archivado se saca después.
        limit: JobLinesEditor.offered * 3,
        productType: onlyParts ? ProductType.product : null,
      );
}
