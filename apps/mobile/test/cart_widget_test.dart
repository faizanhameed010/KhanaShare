import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/app/theme.dart';
import 'package:khana_share/features/auth/application/session_provider.dart';
import 'package:khana_share/features/auth/data/auth_repository.dart';
import 'package:khana_share/features/auth/domain/auth_context.dart';
import 'package:khana_share/features/catalog/domain/public_listing.dart';
import 'package:khana_share/features/orders/application/cart_provider.dart';
import 'package:khana_share/features/orders/data/orders_repository.dart';
import 'package:khana_share/features/orders/domain/order_model.dart';
import 'package:khana_share/features/orders/presentation/cart_screen.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAuthRepo implements AuthRepository {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  User? get currentUser => null;
  @override
  Future<AppSessionContext> bootstrapProfile({
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
    String? consentVersion,
  }) => throw UnimplementedError();
  @override
  Future<void> signOut() async {}
  @override
  Future<UserCredential> signInWithCredential(PhoneAuthCredential credential) =>
      throw UnimplementedError();
  @override
  Future<UserCredential> signInWithSmsCode(
    String verificationId,
    String smsCode,
  ) => throw UnimplementedError();
  @override
  Future<void> updateProfile({
    String? avatarId,
    String? address,
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
  }) async {}
  @override
  Future<void> verifyPhoneNumber({
    required String phoneE164,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(PhoneAuthCredential credential) onAutoVerified,
    required void Function(FirebaseAuthException error) onFailed,
    int? forceResendingToken,
  }) async {}
}

class _FixedSession extends SessionNotifier {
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

class _RecordingOrdersRepo implements OrdersRepository {
  final requestIds = <String?>[];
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
    requestIds.add(requestId);
    if (requestIds.length == 1) throw Exception("Lost response");
    reserved.add((listingId, qty));
    return 'ord-$listingId';
  }

  @override
  Stream<List<OrderModel>> watchBuyerOrders(String uid) => const Stream.empty();
  @override
  Stream<List<OrderModel>> watchOrgOrders(String orgId) => const Stream.empty();
}

void main() {
  testWidgets(
    'Cart groups items, updates cash due, and reserves each listing',
    (tester) async {
      final now = DateTime.now();
      final yogurt = PublicListing(
        listingId: 'l-yogurt',
        orgId: 'org-grocery',
        orgName: 'Demo Grocery (F-11)',
        type: 'PACKAGED',
        title: 'Sealed Plain Yogurt',
        description: 'Chilled yogurt',
        unitLabel: 'pack',
        availableQty: 8,
        priceOriginalPaisa: 18000,
        priceSalePaisa: 10000,
        pickupStartAt: now.add(const Duration(hours: 1)),
        pickupEndAt: now.add(const Duration(hours: 4)),
        effectiveCutoffAt: now.add(const Duration(hours: 4)),
        allergenStatus: 'KNOWN',
        allergenList: const ['Dairy'],
        storageType: 'CHILLED',
        storageDeclaration: '4C',
        cityId: 'islamabad',
        areaId: 'f11',
        status: 'ACTIVE',
        version: 1,
      );

      final ordersRepo = _RecordingOrdersRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
          sessionProvider.overrideWith(_FixedSession.new),
          ordersRepositoryProvider.overrideWithValue(ordersRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(sessionProvider.future);
      container.read(cartProvider.notifier).addItem(yogurt, 2);
      expect(container.read(cartProvider).single.lineTotalPaisa, 20000);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: buildKsTheme(), home: const CartScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Demo Grocery (F-11)'), findsOneWidget);
      expect(find.text('Rs. 200'), findsOneWidget);

      await tester.tap(find.text('Reserve All (Cash on Pickup)'));
      await tester.pumpAndSettle();

      expect(container.read(cartProvider), hasLength(1));
      await tester.tap(find.text('Reserve All (Cash on Pickup)'));
      await tester.pumpAndSettle();
      expect(ordersRepo.requestIds.first, isNotNull);
      expect(ordersRepo.requestIds, [
        ordersRepo.requestIds.first,
        ordersRepo.requestIds.first,
      ]);
      expect(ordersRepo.reserved, [('l-yogurt', 2)]);
      expect(container.read(cartProvider), isEmpty);

      container.read(cartProvider.notifier).addItem(yogurt, 1);
      await container.read(sessionProvider.notifier).signOut();
      expect(container.read(cartProvider), isEmpty);
    },
  );
}
