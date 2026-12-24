import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/app/theme.dart';
import 'package:khana_share/features/orders/domain/order_model.dart';
import 'package:khana_share/features/orders/presentation/order_dashboard_screen.dart';
import 'package:khana_share/features/orders/presentation/orders_screen.dart';
import 'package:khana_share/features/orders/presentation/seller_orders_screen.dart';
import 'package:material_ui/material_ui.dart';

OrderModel _order(String id, String status, String title) {
  final now = DateTime.now();
  return OrderModel(
    id: id,
    buyerUid: 'u1',
    orgId: 'org-1',
    listingId: 'l1',
    qty: 1,
    status: status,
    unitPricePaisa: 20000,
    referencePricePaisa: 60000,
    totalPaisa: 20000,
    paymentStatus: 'CASH_ON_PICKUP',
    title: title,
    unitLabel: 'box',
    orgName: 'Demo Bakery',
    pickupStartAt: now,
    pickupEndAt: now.add(const Duration(hours: 2)),
    effectiveCutoffAt: now.add(const Duration(hours: 2)),
    cancelCutoffAt: now.add(const Duration(hours: 1)),
    version: 1,
  );
}

void main() {
  testWidgets(
    'OrderDashboardScreen shows Current, Previous, and Cancelled tabs for Consumer',
    (tester) async {
      final orders = [
        _order('o1', 'RESERVED', 'Pastry Box'),
        _order('o2', 'COLLECTED', 'Biryani Box'),
        _order('o3', 'COLLECTED', 'Yogurt Pack'),
        _order('o4', 'CANCELLED', 'Bananas Pack'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myOrdersProvider.overrideWith((ref) => Stream.value(orders)),
          ],
          child: MaterialApp(
            theme: buildKsTheme(),
            home: const OrderDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('My Orders Dashboard'), findsOneWidget);
      expect(find.text('4'), findsOneWidget); // Total
      expect(find.text('Pastry Box'), findsOneWidget); // Current tab active

      await tester.tap(find.widgetWithText(Tab, 'Previous'));
      await tester.pumpAndSettle();
      expect(find.text('Biryani Box'), findsOneWidget);
      expect(find.text('Yogurt Pack'), findsOneWidget);

      await tester.tap(find.widgetWithText(Tab, 'Cancelled'));
      await tester.pumpAndSettle();
      expect(find.text('Bananas Pack'), findsOneWidget);
    },
  );

  testWidgets(
    'OrderDashboardScreen renders Provider orders when orgId is set',
    (tester) async {
      final orders = [_order('p1', 'READY', 'Karahi Combo')];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            orgOrdersProvider('org-1')
                .overrideWith((ref) => Stream.value(orders)),
          ],
          child: MaterialApp(
            theme: buildKsTheme(),
            home: const OrderDashboardScreen(
              orgId: 'org-1',
              orgName: 'Demo Bakery',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Demo Bakery Orders'), findsOneWidget);
      expect(find.text('Karahi Combo'), findsOneWidget);
    },
  );
}
