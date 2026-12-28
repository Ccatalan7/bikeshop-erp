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

  @override
  Future<Uri> authorizationUrl() async {
    starts++;
    if (refusal case final label?) throw AliAccountException(label);
    return Uri.parse(
        'https://api-sg.aliexpress.com/oauth/authorize?state=ae_1');
  }
}
