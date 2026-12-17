import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../domain/public_listing.dart';

class ListingDetailScreen extends ConsumerWidget {
  const ListingDetailScreen({super.key, required this.listing});

  final PublicListing listing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = DateFormat('EEE dd MMM, HH:mm');
    final isExpired =
        listing.effectiveCutoffAt.isBefore(DateTime.now()) ||
        listing.availableQty <= 0;

    return Scaffold(
      appBar: AppBar(title: Text(listing.title)),
      body: ListView(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        children: [
          Row(
            children: [
              const Icon(Icons.verified, color: KsColors.green, size: 18),
              const SizedBox(width: 6),
              Text('${listing.orgName} · Platform verified'),
            ],
          ),
          const SizedBox(height: 12),
          Text(listing.description),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        formatPaisaAsRs(listing.priceSalePaisa),
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(color: KsColors.green),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        formatPaisaAsRs(listing.priceOriginalPaisa),
                        style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                          color: Colors.grey,
                        ),
                      ),
                      const Spacer(),
                      Text('${listing.availableQty} ${listing.unitLabel} left'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text('Payment: Cash on pickup only (Rs. / PKR)'),
                  Text(
                    'Pickup window: ${fmt.format(listing.pickupStartAt.toLocal())} – ${fmt.format(listing.pickupEndAt.toLocal())}',
                  ),
                  Text(
                    'Safety cutoff: ${fmt.format(listing.effectiveCutoffAt.toLocal())}',
                    style: const TextStyle(
                      color: KsColors.amber,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Food Safety & Storage',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Storage: ${listing.storageType} — ${listing.storageDeclaration}',
                  ),
                  if (listing.markedDateType != null)
                    Text(
                      'Marked ${listing.markedDateType}: ${listing.markedDateRaw}',
                    ),
                  if (listing.produceCondition != null)
                    Text(
                      'Condition: ${listing.produceCondition} (${listing.packWeightGrams ?? 0}g/pack)',
                    ),
                  const SizedBox(height: 6),
                  Text(
                    listing.allergenStatus == 'KNOWN' &&
                            listing.allergenList.isNotEmpty
                        ? 'Allergens: ${listing.allergenList.join(', ')}'
                        : 'Allergens: Unknown — check with seller if you have allergies.',
                    style: TextStyle(
                      color: listing.allergenStatus == 'UNKNOWN'
                          ? KsColors.danger
                          : null,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: isExpired
                ? null
                : () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Order reservation flow activates in Phase 3.',
                        ),
                      ),
                    );
                  },
            child: Text(
              isExpired ? 'No longer available' : 'Reserve (Cash on Pickup)',
            ),
          ),
        ],
      ),
    );
  }
}
