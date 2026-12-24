import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/app/theme.dart';
import 'package:khana_share/features/auth/application/session_provider.dart';
import 'package:khana_share/features/auth/domain/auth_context.dart';
import 'package:khana_share/features/catalog/domain/public_listing.dart';
import 'package:khana_share/features/orders/application/cart_provider.dart';
import 'package:khana_share/features/orders/data/orders_repository.dart';
import 'package:khana_share/features/orders/domain/order_model.dart';
import 'package:khana_share/features/orders/presentation/payment_screen.dart';
import 'package:material_ui/material_ui.dart';

class _TestSessionNotifier extends SessionNotifier {
  @override
  Future<AppSessionContext?> build() async => const AppSessionContext(
    profile: UserProfile(
      uid: 'u1',
      displayName: 'Buyer',
      cityId: 'islamabad',
      areaId: 'f10',
      locale: 'en',
      status: 'ACTIVE',
      consentVersion: 'v1',
    ),
    memberships: [],
    adminAccess: AdminAccessState(active: false, capabilities: []),
  );
}

class _FakeOrdersRepo implements OrdersRepository {
  final List<(String, int)> reserved = [];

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
  Future<PickupTokenBundle> issuePickupToken(String orderId) =>
      throw UnimplementedError();

  @override
  Future<void> markReady(String orderId, int version) async {}

  @override
  Future<String> reserveOrder({
    String? requestId,
    required String listingId,
    required int qty,
    required int expectedVersion,
    required int expectedPricePaisa,
  }) async {
    reserved.add((listingId, qty));
    return 'ord-$listingId';
  }

  @override
  Stream<List<OrderModel>> watchBuyerOrders(String uid) => const Stream.empty();

  @override
  Stream<List<OrderModel>> watchOrgOrders(String orgId) => const Stream.empty();
}

void main() {
  testWidgets('PaymentScreen selects payment method and reserves cart items', (
    tester,
  ) async {
    final now = DateTime.now();
    final repo = _FakeOrdersRepo();
    final listing = PublicListing(
      listingId: 'l-pastry',
      orgId: 'org-bakery',
      orgName: 'Demo Bakery',
      type: 'PREPARED',
      title: 'Surplus Pastry Box',
      description: 'Fresh pastries',
      unitLabel: 'box',
      availableQty: 5,
      priceOriginalPaisa: 100000,
      priceSalePaisa: 35000,
      pickupStartAt: now,
      pickupEndAt: now.add(const Duration(hours: 3)),
      effectiveCutoffAt: now.add(const Duration(hours: 3)),
      allergenStatus: 'KNOWN',
      allergenList: const ['Wheat'],
      storageType: 'AMBIENT',
      storageDeclaration: 'Clean display',
      cityId: 'islamabad',
      areaId: 'f10',
      status: 'ACTIVE',
      version: 1,
    );

    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(_TestSessionNotifier.new),
        ordersRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sessionProvider.future);
    container.read(cartProvider.notifier).addItem(listing, 2);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildKsTheme(), home: const PaymentScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Checkout & Payment'), findsOneWidget);
    expect(find.text('Rs. 700'), findsWidgets);

    await tester.ensureVisible(find.text('JazzCash'));
    await tester.tap(find.text('JazzCash'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('JazzCash Mobile Number'));
    expect(find.text('JazzCash Mobile Number'), findsOneWidget);

    await tester.tap(find.text('Confirm & Pay Rs. 700'));
    await tester.pumpAndSettle();

    expect(repo.reserved, [('l-pastry', 2)]);
    expect(find.text('Order Reserved!'), findsOneWidget);
  });
}
