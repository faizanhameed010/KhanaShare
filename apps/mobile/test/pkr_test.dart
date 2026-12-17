import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/core/money/pkr.dart';

void main() {
  test('formats integer paisa to Rs. consistently', () {
    expect(formatPaisaAsRs(35000), 'Rs. 350');
    expect(formatPaisaAsRs(100000), 'Rs. 1,000');
    expect(discountPercent(100000, 35000), 65);
  });
}
