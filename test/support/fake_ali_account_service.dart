import 'package:vinabike_erp/modules/purchases/services/ali_account_service.dart';

/// Responde como `aliexpress_connection_v1` y la función que abre AliExpress.
class FakeAliAccountService implements AliAccountService {
  FakeAliAccountService(this.answer);

  Map<String, Object?>? answer;
  String? refusal;
  int starts = 0;

  @override
  Future<AliAccount> load() async {
    if (answer == null) throw StateError('sin red');
    return AliAccount.fromMap(answer);
  }

  @override
  Future<Uri> authorizationUrl() async {
    starts++;
    if (refusal case final label?) throw AliAccountException(label);
    return Uri.parse(
        'https://api-sg.aliexpress.com/oauth/authorize?state=ae_1');
  }
}
