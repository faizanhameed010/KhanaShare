import 'package:intl/intl.dart';

final _pkrIntFormat = NumberFormat('#,##0', 'en_US');

/// Formats integer PKR paisa into display currency (e.g. `35000` -> `Rs. 350`).
String formatPaisaAsRs(int paisa) {
  final rupees = paisa ~/ 100;
  return 'Rs. ${_pkrIntFormat.format(rupees)}';
}

int discountPercent(int originalPaisa, int salePaisa) {
  if (originalPaisa <= 0 || salePaisa >= originalPaisa) return 0;
  return (((originalPaisa - salePaisa) * 100) / originalPaisa).round();
}
