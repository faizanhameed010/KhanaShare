import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/app/theme.dart';
import 'package:khana_share/features/auth/application/session_provider.dart';
import 'package:khana_share/features/auth/domain/auth_context.dart';
import 'package:khana_share/features/catalog/data/catalog_repository.dart';
import 'package:khana_share/features/catalog/domain/public_listing.dart';
import 'package:khana_share/features/catalog/presentation/explore_screen.dart';
import 'package:khana_share/features/catalog/presentation/nearby_map_widget.dart';
import 'package:material_ui/material_ui.dart';

class _FakeCatalogRepo implements CatalogRepository {
  _FakeCatalogRepo(this.items);
  final List<PublicListing> items;

  @override
  Future<String> createAndPublishListing({
    required String orgId,
    required String type,
    required Map<String, dynamic> listingFields,
  }) => throw UnimplementedError();

  @override
  Future<PublicListing?> fetchPublicListing(String listingId) async => null;

  @override
  Future<void> pauseListing(String listingId, int version) async {}

  @override
  Future<void> resumeListing(String listingId, int version) async {}

  @override
  Stream<List<Map<String, dynamic>>> watchOrgListings(String orgId) =>
      const Stream.empty();

  @override
  Stream<List<PublicListing>> watchPublicListings({
    required String cityId,
    String? type,
    int limit = 20,
  }) {
    final filtered = type == null
        ? items
        : items.where((i) => i.type == type).toList();
    return Stream.value(filtered);
  }
}

class _GuestSession extends SessionNotifier {
  @override
  Future<AppSessionContext?> build() async => const AppSessionContext(
    profile: null,
    memberships: [],
    adminAccess: AdminAccessState(active: false, capabilities: []),
    isGuest: true,
  );
}

void main() {
  testWidgets('Explore renders NearbyPlacesMap, pins, and button filters', (
    tester,
  ) async {
    final now = DateTime.now();
    final items = [
      PublicListing(
        listingId: 'l-rest',
        orgId: 'o1',
        orgName: 'Demo Restaurant',
        type: 'PREPARED',
        title: 'Biryani Box',
        description: 'Fresh biryani',
        unitLabel: 'box',
        availableQty: 5,
        priceOriginalPaisa: 65000,
        priceSalePaisa: 20000,
        pickupStartAt: now.add(const Duration(hours: 1)),
        pickupEndAt: now.add(const Duration(hours: 4)),
        effectiveCutoffAt: now.add(const Duration(hours: 4)),
        allergenStatus: 'KNOWN',
        allergenList: const ['Dairy'],
        storageType: 'AMBIENT_HOT',
        storageDeclaration: 'Hot',
        cityId: 'islamabad',
        areaId: 'g9',
        status: 'ACTIVE',
        version: 1,
      ),
      PublicListing(
        listingId: 'l-groc',
        orgId: 'o2',
        orgName: 'Demo Grocery',
        type: 'PACKAGED',
        title: 'Yogurt Pack',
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
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_GuestSession.new),
          catalogRepositoryProvider.overrideWithValue(_FakeCatalogRepo(items)),
        ],
        child: MaterialApp(
          theme: buildKsTheme(),
          home: const Scaffold(body: ExploreScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NearbyPlacesMap), findsOneWidget);
    expect(find.byKey(const Key('map_pin_l-rest')), findsOneWidget);
    expect(find.byKey(const Key('map_pin_l-groc')), findsOneWidget);
    expect(find.text('Nearby Places (2)'), findsOneWidget);

    // Tap Groceries filter button -> filters map & list to 1 item
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('map_pin_l-rest')), findsNothing);
    expect(find.byKey(const Key('map_pin_l-groc')), findsOneWidget);
    expect(find.text('Nearby Places (1)'), findsOneWidget);
  });
}
