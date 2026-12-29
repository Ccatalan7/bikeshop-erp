import '../../../shared/services/workspace_manager.dart';
import '../models/ali_purchase_run.dart';
import '../models/ali_sale.dart';

/// La compra que se está haciendo en cada pestaña del navegador del ERP. Vive en
/// la pestaña: la página de AliExpress no la recibe.
final _runs = Expando<AliPurchaseRun>();

AliPurchaseRun? aliPurchaseRun(Workspace? workspace) =>
    workspace == null ? null : _runs[workspace];

/// Si el ERP puede acompañar la compra: en la web no tiene navegador propio.
bool canGuideAliPurchase(WorkspaceManager? spaces) =>
    spaces != null && spaces.openPageOutside == null;

/// Abre la primera publicación en el navegador del ERP. La misma compra a
/// medias sigue en su pestaña; si el carro cambió, lo que ya se agregó allá no
/// se vuelve a pedir. Falso si no se pudo abrir.
bool openAliPurchase(
  WorkspaceManager spaces,
  List<AliPurchaseStep> steps, {
  AliSale? sale,
  int missing = 0,
}) {
  if (steps.isEmpty) return false;
  final before = [
    for (final tab in spaces.workspaces)
      if (_runs[tab] case final run? when !run.ended) (tab: tab, run: run),
  ].lastOrNull;
  if (before != null &&
      before.run.isFresh(DateTime.now()) &&
      before.run.sameSteps(steps)) {
    spaces.switchToWorkspaceById(before.tab.id);
    return true;
  }
  final run =
      AliPurchaseRun(steps, sale: sale, missing: missing, after: before?.run);
  final id = spaces.openBrowserWorkspace(run.url.toString(),
      title: 'Compra en AliExpress');
  final tab = id == null ? null : spaces.workspaceById(id);
  if (tab == null) return false;
  before?.run.end();
  _runs[tab] = run;
  return true;
}
