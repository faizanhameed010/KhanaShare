import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/pkr.dart';
import '../../../shared/widgets/listing_photo.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../catalog/domain/public_listing.dart';
import '../../catalog/presentation/explore_screen.dart';
import '../../orders/presentation/orders_screen.dart';

/// Dedicated Home discovery feed (no map — map lives on the Explore tab).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onExploreCategory});

  /// Switches to the Explore tab and optionally pre-selects a category key
  /// (`'PREPARED'`, `'PACKAGED'`, `'PRODUCE'`, `'FREE'`, or `null` for All).
  final ValueChanged<String?> onExploreCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final city = ref.watch(selectedCityProvider);
    final listingsAsync = ref.watch(publicListingsProvider);
    final orders = ref.watch(myOrdersProvider).value ?? const [];
    final activePickups = orders
        .where((o) => o.status == 'RESERVED' || o.status == 'READY')
        .toList();
    final collectedMeals = orders
        .where((o) => o.status == 'COLLECTED')
        .fold<int>(0, (sum, o) => sum + o.qty);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return listingsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not load home feed: $e'),
        ),
      ),
      data: (items) {
        final totalBoxes = items.fold<int>(0, (sum, l) => sum + l.availableQty);
        final pickupSoon = items.take(5).toList();
        final featured = items;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            // City quick-switch & hero summary card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    scheme.primary,
                    scheme.primary.withValues(alpha: 0.84),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '$totalBoxes surplus boxes available',
                          style: textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'islamabad', label: Text('ISB')),
                          ButtonSegment(
                            value: 'rawalpindi',
                            label: Text('RWP'),
                          ),
                        ],
                        selected: {city},
                        showSelectedIcon: false,
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.16),
                          ),
                          foregroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? scheme.primary
                                : Colors.white,
                          ),
                        ),
                        onSelectionChanged: (s) => ref
                            .read(selectedCityProvider.notifier)
                            .select(s.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Rescue fresh food near you',
                    style: textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Save up to 70% on surplus meals, bakery boxes, and groceries before pickup cutoff.',
                    style: textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.tonalIcon(
                    onPressed: () => onExploreCategory(null),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: scheme.primary,
                    ),
                    icon: const Icon(Icons.map_rounded, size: 18),
                    label: const Text('Open Explore Map'),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            if (activePickups.isNotEmpty || collectedMeals > 0) ...[
              Card(
                color: scheme.secondaryContainer.withValues(alpha: 0.45),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.qr_code_2_rounded,
                            color: scheme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            activePickups.isNotEmpty
                                ? 'Your Next Pickup (${activePickups.length} active)'
                                : 'Meals Rescued: $collectedMeals',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Spacer(),
                          if (collectedMeals > 0 && activePickups.isNotEmpty)
                            Text(
                              '$collectedMeals saved',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      if (activePickups.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          '${activePickups.first.title} · Qty ${activePickups.first.qty} (${formatPaisaAsRs(activePickups.first.totalPaisa)})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.tonalIcon(
                          onPressed: () => context.push(
                            '/order/${activePickups.first.id}',
                            extra: activePickups.first,
                          ),
                          icon: const Icon(Icons.qr_code_rounded, size: 16),
                          label: const Text('Show Pickup QR'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Quick category shortcuts
            Text(
              'Browse by category',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _QuickCategoryTile(
                  icon: Icons.restaurant_rounded,
                  label: 'Restaurants',
                  color: scheme.primary,
                  onTap: () => onExploreCategory('PREPARED'),
                ),
                const SizedBox(width: 8),
                _QuickCategoryTile(
                  icon: Icons.local_grocery_store_rounded,
                  label: 'Groceries',
                  color: const Color(0xFF0284C7),
                  onTap: () => onExploreCategory('PACKAGED'),
                ),
                const SizedBox(width: 8),
                _QuickCategoryTile(
                  icon: Icons.eco_rounded,
                  label: 'Produce',
                  color: const Color(0xFFEA580C),
                  onTap: () => onExploreCategory('PRODUCE'),
                ),
                const SizedBox(width: 8),
                _QuickCategoryTile(
                  icon: Icons.volunteer_activism_rounded,
                  label: 'Free Food',
                  color: const Color(0xFF0D9488),
                  onTap: () => onExploreCategory('FREE'),
                ),
              ],
            ),

            const SizedBox(height: 22),

            // Horizontal Pickup Soon rail
            Row(
              children: [
                Text(
                  'Pickup soon',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => onExploreCategory(null),
                  child: const Text('See map'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (pickupSoon.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  'No active surplus boxes in ${city == 'rawalpindi' ? 'Rawalpindi' : 'Islamabad'} right now.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              SizedBox(
                height: 205,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: pickupSoon.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) => _PickupSoonCard(
                    item: pickupSoon[index],
                    onTap: () => context.push(
                      '/listing/${pickupSoon[index].listingId}',
                      extra: pickupSoon[index],
                    ),
                  ),
                ),
              ),

            const SizedBox(height: 22),

            // Featured deals list
            Text(
              'Featured surplus deals',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            for (final item in featured) ...[
              _FeaturedDealTile(
                item: item,
                onTap: () =>
                    context.push('/listing/${item.listingId}', extra: item),
              ),
              const SizedBox(height: 10),
            ],
          ],
        );
      },
    );
  }
}

class _QuickCategoryTile extends StatelessWidget {
  const _QuickCategoryTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: color.withValues(alpha: 0.14),
                  child: Icon(icon, size: 18, color: color),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PickupSoonCard extends StatelessWidget {
  const _PickupSoonCard({required this.item, required this.onTap});

  final PublicListing item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pct = discountPercent(item.priceOriginalPaisa, item.priceSalePaisa);

    return SizedBox(
      width: 210,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  ListingPhoto(
                    photoRefs: item.photoRefs,
                    type: item.type,
                    height: 105,
                  ),
                  if (pct > 0)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: StatusPill(
                        label: '$pct% OFF',
                        backgroundColor: scheme.tertiaryContainer,
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.orgName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          formatPaisaAsRs(item.priceSalePaisa),
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const Spacer(),
                        Text(
                          '${item.availableQty} left',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeaturedDealTile extends StatelessWidget {
  const _FeaturedDealTile({required this.item, required this.onTap});

  final PublicListing item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 78,
                  height: 78,
                  child: ListingPhoto(
                    photoRefs: item.photoRefs,
                    type: item.type,
                    height: 78,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (item.orgLogoRef != null) ...[
                          CircleAvatar(
                            radius: 9,
                            backgroundImage: AssetImage(item.orgLogoRef!),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            item.orgName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          item.areaId.toUpperCase().replaceAll('_', ' '),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '• ${item.availableQty} ${item.unitLabel} left',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  formatPaisaAsRs(item.priceSalePaisa),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
