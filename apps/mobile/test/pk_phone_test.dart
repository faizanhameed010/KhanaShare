import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/core/validation/pk_phone.dart';

void main() {
  test('normalizes valid Pakistani mobile numbers to E.164', () {
    expect(normalizePkMobile('03001234567'), '+923001234567');
    expect(normalizePkMobile('+923001234567'), '+923001234567');
    expect(normalizePkMobile('0300-123 4567'), '+923001234567');
  });

  test('rejects invalid or landline numbers', () {
    expect(normalizePkMobile('0511234567'), isNull);
    expect(normalizePkMobile('+14155551234'), isNull);
    expect(normalizePkMobile('0300123'), isNull);
  });
}
