import 'package:vinabike_erp/modules/purchases/models/ali_purchase_run.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_account_service.dart';

/// Responde como `aliexpress_connection_v1`, la función que abre AliExpress y
/// la que pide leer los precios.
class FakeAliAccountService implements AliAccountService {
  FakeAliAccountService(this.answer);

  Map<String, Object?>? answer;
  String? refusal;
  int starts = 0, loads = 0, reads = 0;

  /// Lo que contesta la base después de pedir una lectura.
  List<Map<String, Object?>> afterReading = [];

  @override
  Future<AliAccount> load() async {
    loads++;
    if (answer == null) throw StateError('sin red');
    final account = AliAccount.fromMap(answer);
    if (reads > 0 && afterReading.isNotEmpty) answer = afterReading.removeAt(0);
    return account;
  }

  @override
  Future<bool> readPrices() async {
    reads++;
    if (answer?['state'] != 'active') return false;
    if (afterReading.isNotEmpty) answer = afterReading.removeAt(0);
    return true;
  }

  /// Lo que contesta la base cada vez que se mira la compra: primero al traerla.
  List<Map<String, Object?>> purchases = [];
  final List<String> followed = [];

  AliPurchase _next() => AliPurchase.fromMap(
      purchases.length > 1 ? purchases.removeAt(0) : purchases.single);

  @override
  Future<AliPurchase> follow(String text, {bool byBrowser = false}) async {
    followed.add(text);
    if (refusal case final label?) throw AliAccountException(label);
    return _next();
  }

  @override
  Future<AliPurchase> purchase(String number) async => _next();

  @override
  Future<Uri> authorizationUrl() async {
    starts++;
    if (refusal case final label?) throw AliAccountException(label);
    return Uri.parse(
        'https://api-sg.aliexpress.com/oauth/authorize?state=ae_1');
  }

  /// De qué producto es cada opción que se llevó a la confirmación.
  final noted = <AliPurchaseStep>[];

  @override
  Future<void> noteCheckout(Iterable<AliPurchaseStep> steps) async =>
      noted.addAll(steps);
}
