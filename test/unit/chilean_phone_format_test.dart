import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/chilean_utils.dart';

void main() {
  test('a Chilean phone reads the same however it was typed', () {
    expect(ChileanUtils.formatPhone('+56910042004'), '+56 9 1004 2004');
    expect(ChileanUtils.formatPhone('+569 10112011'), '+56 9 1011 2011');
    expect(ChileanUtils.formatPhone('56910092009'), '+56 9 1009 2009');
    expect(ChileanUtils.formatPhone('9 1013 2013'), '+56 9 1013 2013');
    expect(ChileanUtils.formatPhone('+56 2 2345 6789'), '+56 2 2345 6789');
  });

  test('what is not a Chilean number stays as written', () {
    expect(ChileanUtils.formatPhone(null), '');
    expect(ChileanUtils.formatPhone('  '), '');
    expect(ChileanUtils.formatPhone('+1 415 555 0100'), '+1 415 555 0100');
    expect(ChileanUtils.formatPhone('anexo 12'), 'anexo 12');
  });
}
