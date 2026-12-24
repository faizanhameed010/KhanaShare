import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../../shared/widgets/listing_photo.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../auth/application/session_provider.dart';
import '../data/catalog_repository.dart';
import '../domain/public_listing.dart';
import 'nearby_map_widget.dart';

class SelectedCityNotifier extends Notifier<String> {
  @override
  String build() =>
      ref.watch(sessionProvider).value?.profile?.cityId ?? 'islamabad';
  void select(String cityId) => state = cityId;
}

final selectedCityProvider = NotifierProvider<SelectedCityNotifier, String>(
  SelectedCityNotifier.new,
);

class SelectedCategoryNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void select(String? type) => state = type;
}

final selectedCategoryProvider =
    NotifierProvider<SelectedCategoryNotifier, String?>(
      SelectedCategoryNotifier.new,
    );

final publicListingsProvider = StreamProvider.autoDispose<List<PublicListing>>((
  ref,
) {
  final cityId = ref.watch(selectedCityProvider);
  final type = ref.watch(selectedCategoryProvider);
  return ref
      .watch(catalogRepositoryProvider)
      .watchPublicListings(cityId: cityId, type: type);
});

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key, this.showMapByDefault = true});

  final bool showMapByDefault;

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  String _query = '';
  late bool _showMap;
  String _sortBy = 'soon';

  @override
  void initState() {
    super.initState();
    _showMap = widget.showMapByDefault;
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final city = ref.watch(selectedCityProvider);
    final userArea =
        session?.profile?.areaId ?? (city == 'rawalpindi' ? 'saddar' : 'f10');
    final category = ref.watch(selectedCategoryProvider);
    final listingsAsync = ref.watch(publicListingsProvider);
    final timeFmt = DateFormat('dd MMM, HH:mm');

    return Column(
      children: [
        // Top button-style category filters (All, Restaurants, Groceries, Produce, Free Food)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            KsSpacing.gutter,
            10,
            KsSpacing.gutter,
            6,
          ),
          child: Row(
            children: [
              _FilterButton(
                label: 'All',
                icon: Icons.apps,
                selected: category == null,
                onPressed: () =>
                    ref.read(selectedCategoryProvider.notifier).select(null),
              ),
              const SizedBox(width: 8),
              _FilterButton(
                label: 'Restaurants',
                icon: Icons.restaurant,
                selected: category == 'PREPARED',
                onPressed: () => ref
                    .read(selectedCategoryProvider.notifier)
                    .select('PREPARED'),
              ),
              const SizedBox(width: 8),
              _FilterButton(
                label: 'Groceries',
                icon: Icons.local_grocery_store,
                selected: category == 'PACKAGED',
                onPressed: () => ref
                    .read(selectedCategoryProvider.notifier)
                    .select('PACKAGED'),
              ),
              const SizedBox(width: 8),
              _FilterButton(
                label: 'Produce',
                icon: Icons.eco,
                selected: category == 'PRODUCE',
                onPressed: () => ref
                    .read(selectedCategoryProvider.notifier)
                    .select('PRODUCE'),
              ),
              const SizedBox(width: 8),
              _FilterButton(
                label: 'Free Food',
                icon: Icons.volunteer_activism,
                selected: false,
                onPressed: () => context.push('/free-food'),
              ),
            ],
          ),
        ),
        // Location, search & Map/List toggle bar
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KsSpacing.gutter,
            4,
            KsSpacing.gutter,
            8,
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
                  border: Border.all(color: KsColors.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: city,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                    items: const [
                      DropdownMenuItem(
                        value: 'islamabad',
                        child: Text('Islamabad'),
                      ),
                      DropdownMenuItem(
                        value: 'rawalpindi',
                        child: Text('Rawalpindi'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        ref.read(selectedCityProvider.notifier).select(v);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search nearby…',
                    prefixIcon: Icon(Icons.search, size: 20),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: _showMap ? 'Hide Map' : 'Show Map',
                onPressed: () => setState(() => _showMap = !_showMap),
                icon: Icon(_showMap ? Icons.view_list : Icons.map_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: listingsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Failed to load catalog: $e')),
            data: (items) {
              final now = DateTime.now();
              final filtered = items.where((item) {
                if (item.effectiveCutoffAt.isBefore(now) ||
                    item.availableQty <= 0) {
                  return false;
                }
                if (_query.isEmpty) return true;
                return item.title.toLowerCase().contains(_query) ||
                    item.orgName.toLowerCase().contains(_query);
              }).toList();

              filtered.sort(
                (a, b) => switch (_sortBy) {
                  'price' => a.priceSalePaisa.compareTo(b.priceSalePaisa),
                  'discount' =>
                    discountPercent(
                      b.priceOriginalPaisa,
                      b.priceSalePaisa,
                    ).compareTo(
                      discountPercent(a.priceOriginalPaisa, a.priceSalePaisa),
                    ),
                  _ => a.effectiveCutoffAt.compareTo(b.effectiveCutoffAt),
                },
              );

              if (filtered.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(KsSpacing.gutter),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.no_meals_outlined,
                          size: 48,
                          color: KsColors.mutedInk,
                        ),
                        SizedBox(height: 10),
                        Text(
                          'No active surplus listings in this category right now.',
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView(
                padding: const EdgeInsets.only(bottom: KsSpacing.gutter),
                children: [
                  if (_showMap) ...[
                    NearbyPlacesMap(
                      cityId: city,
                      userAreaId: userArea,
                      listings: filtered,
                    ),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KsSpacing.gutter,
                      ),
                      child: Row(
                        children: [
                          Text(
                            'Nearby Places (${filtered.length})',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const Spacer(),
                          PopupMenuButton<String>(
                            initialValue: _sortBy,
                            onSelected: (v) => setState(() => _sortBy = v),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'soon',
                                child: Text('Ending Soon'),
                              ),
                              PopupMenuItem(
                                value: 'price',
                                child: Text('Lowest Price'),
                              ),
                              PopupMenuItem(
                                value: 'discount',
                                child: Text('Best Discount'),
                              ),
                            ],
                            child: Chip(
                              avatar: const Icon(Icons.sort_rounded, size: 16),
                              label: Text(switch (_sortBy) {
                                'price' => 'Lowest Price',
                                'discount' => 'Best Discount',
                                _ => 'Ending Soon',
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final item in filtered)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        KsSpacing.gutter,
                        0,
                        KsSpacing.gutter,
                        14,
                      ),
                      child: _ListingCard(item: item, timeFmt: timeFmt),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? KsColors.green : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? KsColors.green : KsColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : KsColors.green,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : KsColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ListingCard extends StatelessWidget {
  const _ListingCard({required this.item, required this.timeFmt});

  final PublicListing item;
  final DateFormat timeFmt;

  @override
  Widget build(BuildContext context) {
    final disc = discountPercent(item.priceOriginalPaisa, item.priceSalePaisa);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/listing/${item.listingId}', extra: item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ListingPhoto(
                  photoRefs: item.photoRefs,
                  type: item.type,
                  height: 164,
                ),
                if (disc > 0)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: StatusPill(
                      label: '-$disc%',
                      color: Colors.white,
                      backgroundColor: KsColors.green,
                    ),
                  ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: StatusPill(
                    label: '${item.availableQty} ${item.unitLabel} left',
                    color: Colors.white,
                    backgroundColor: KsColors.ink.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (item.orgLogoRef != null &&
                          item.orgLogoRef!.startsWith('assets/')) ...[
                        CircleAvatar(
                          radius: 13,
                          backgroundImage: AssetImage(item.orgLogoRef!),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          '${item.orgName} · ${item.areaId.toUpperCase()}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const Icon(
                        Icons.verified,
                        size: 16,
                        color: KsColors.green,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        formatPaisaAsRs(item.priceSalePaisa),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          color: KsColors.green,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatPaisaAsRs(item.priceOriginalPaisa),
                        style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: KsColors.mutedInk,
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      StatusPill(
                        label:
                            'Pickup ${timeFmt.format(item.pickupEndAt.toLocal())}',
                        color: KsColors.amber,
                        backgroundColor: KsColors.amberBg,
                        icon: Icons.schedule,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
