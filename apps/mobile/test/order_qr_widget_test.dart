import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/app/theme.dart';
import 'package:khana_share/features/orders/data/orders_repository.dart';
import 'package:khana_share/features/orders/domain/order_model.dart';
import 'package:khana_share/features/orders/presentation/order_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

class _FakeOrdersRepo implements OrdersRepository {
  @override
  Future<void> cancelOrder(String orderId, String reason, int version) async {}
  @override
  Future<void> confirmPickup({
    required String orderId,
    required String token,
    required bool cashConfirmed,
    required int expectedVersion,
  }) async {}
  @override
  Future<PickupTokenBundle> issuePickupToken(String orderId) async {
    return PickupTokenBundle(
      token: 'tok-abc123',
      fallbackCode: 'A1B2C3D4',
      expiresAt: DateTime.now().add(const Duration(minutes: 10)),
    );
  }

  @override
  Future<void> markReady(String orderId, int version) async {}
  @override
  Future<String> reserveOrder({
    String? requestId,
    required String listingId,
    required int qty,
    required int expectedVersion,
    required int expectedPricePaisa,
  }) async => 'ord-1';
  @override
  Stream<List<OrderModel>> watchBuyerOrders(String uid) => const Stream.empty();
  @override
  Stream<List<OrderModel>> watchOrgOrders(String orgId) => const Stream.empty();
}

void main() {
  testWidgets(
    'AT-11: OrderDetailScreen issues and renders QR + fallback code',
    (tester) async {
      final now = DateTime.now();
      final order = OrderModel(
        id: 'ord-12345678',
        buyerUid: 'u1',
        orgId: 'o1',
        listingId: 'l1',
        qty: 2,
        status: 'RESERVED',
        unitPricePaisa: 35000,
        referencePricePaisa: 100000,
        totalPaisa: 70000,
        paymentStatus: 'UNPAID',
        title: 'Pastry Box',
        unitLabel: 'box',
        orgName: 'Demo Bakery',
        pickupStartAt: now.add(const Duration(hours: 1)),
        pickupEndAt: now.add(const Duration(hours: 3)),
        effectiveCutoffAt: now.add(const Duration(hours: 3)),
        cancelCutoffAt: now.add(const Duration(hours: 1)),
        version: 1,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ordersRepositoryProvider.overrideWithValue(_FakeOrdersRepo()),
          ],
          child: MaterialApp(
            theme: buildKsTheme(),
            home: OrderDetailScreen(order: order),
          ),
        ),
      );

      expect(
        find.textContaining('Cash Due at Pickup: Rs. 700'),
        findsOneWidget,
      );
      await tester.tap(find.text('Show Pickup QR & Code'));
      await tester.pumpAndSettle();

      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Fallback Code: A1B2C3D4'), findsOneWidget);
    },
  );
}
