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
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final city = ref.watch(selectedCityProvider);
    final category = ref.watch(selectedCategoryProvider);
    final listingsAsync = ref.watch(publicListingsProvider);
    final timeFmt = DateFormat('dd MMM, HH:mm');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KsSpacing.gutter,
            8,
            KsSpacing.gutter,
            4,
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
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search surplus food…',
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
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: KsSpacing.gutter,
            vertical: 8,
          ),
          child: Row(
            children: [
              _CatChip(
                label: 'All',
                selected: category == null,
                onTap: () =>
                    ref.read(selectedCategoryProvider.notifier).select(null),
              ),
              const SizedBox(width: 8),
              _CatChip(
                label: 'Restaurants & Bakeries',
                selected: category == 'PREPARED',
                onTap: () => ref
                    .read(selectedCategoryProvider.notifier)
                    .select('PREPARED'),
              ),
              const SizedBox(width: 8),
              _CatChip(
                label: 'Groceries',
                selected: category == 'PACKAGED',
                onTap: () => ref
                    .read(selectedCategoryProvider.notifier)
                    .select('PACKAGED'),
              ),
              const SizedBox(width: 8),
              _CatChip(
                label: 'Fresh Produce',
                selected: category == 'PRODUCE',
                onTap: () => ref
                    .read(selectedCategoryProvider.notifier)
                    .select('PRODUCE'),
              ),
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(
                  Icons.volunteer_activism,
                  size: 16,
                  color: KsColors.green,
                ),
                label: const Text('Free Food'),
                onPressed: () => context.push('/free-food'),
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

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  KsSpacing.gutter,
                  4,
                  KsSpacing.gutter,
                  KsSpacing.gutter,
                ),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 14),
                itemBuilder: (context, index) {
                  final item = filtered[index];
                  final disc = discountPercent(
                    item.priceOriginalPaisa,
                    item.priceSalePaisa,
                  );
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => context.push(
                        '/listing/${item.listingId}',
                        extra: item,
                      ),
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
                                  label:
                                      '${item.availableQty} ${item.unitLabel} left',
                                  color: Colors.white,
                                  backgroundColor: KsColors.ink.withValues(
                                    alpha: 0.78,
                                  ),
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
                                        item.orgLogoRef!.startsWith(
                                          'assets/',
                                        )) ...[
                                      CircleAvatar(
                                        radius: 13,
                                        backgroundImage: AssetImage(
                                          item.orgLogoRef!,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    Expanded(
                                      child: Text(
                                        '${item.orgName} · ${item.areaId.toUpperCase()}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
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
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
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
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CatChip extends StatelessWidget {
  const _CatChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}
