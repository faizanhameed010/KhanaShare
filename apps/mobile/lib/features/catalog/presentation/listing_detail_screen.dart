import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../../shared/widgets/listing_photo.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../auth/application/session_provider.dart';
import '../../orders/application/cart_provider.dart';
import '../../orders/data/orders_repository.dart';
import '../domain/public_listing.dart';

class ListingDetailScreen extends ConsumerStatefulWidget {
  const ListingDetailScreen({super.key, required this.listing});

  final PublicListing listing;

  @override
  ConsumerState<ListingDetailScreen> createState() =>
      _ListingDetailScreenState();
}

class _ListingDetailScreenState extends ConsumerState<ListingDetailScreen> {
  int _qty = 1;
  bool _busy = false;
  String? _error;

  Future<void> _reserve() async {
    final session = ref.read(sessionProvider).value;
    if (session == null || !session.isAuthenticated) {
      context.push('/auth/phone');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(ordersRepositoryProvider)
          .reserveOrder(
            listingId: widget.listing.listingId,
            qty: _qty,
            expectedVersion: widget.listing.version,
            expectedPricePaisa: widget.listing.priceSalePaisa,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Reservation confirmed! Pay cash at pickup.'),
          ),
        );
        context.pop();
      }
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      final details = e.details is Map ? (e.details as Map)['reason'] : null;
      setState(() {
        _busy = false;
        _error = details == 'PRICE_CHANGED'
            ? 'Price or availability changed. Go back and refresh before reserving.'
            : (e.message ?? 'Reservation failed (${e.code}).');
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Reservation failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final listing = widget.listing;
    final fmt = DateFormat('EEE dd MMM, HH:mm');
    final isExpired =
        listing.effectiveCutoffAt.isBefore(DateTime.now()) ||
        listing.availableQty <= 0;
    final maxQty = listing.availableQty < 5 ? listing.availableQty : 5;
    final disc = discountPercent(
      listing.priceOriginalPaisa,
      listing.priceSalePaisa,
    );

    return Scaffold(
      appBar: AppBar(title: Text(listing.title)),
      body: ListView(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        children: [
          Stack(
            children: [
              ListingPhoto(
                photoRefs: listing.photoRefs,
                type: listing.type,
                height: 220,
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
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (listing.orgLogoRef != null &&
                  listing.orgLogoRef!.startsWith('assets/')) ...[
                CircleAvatar(
                  radius: 16,
                  backgroundImage: AssetImage(listing.orgLogoRef!),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  listing.orgName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const StatusPill(
                label: 'Verified',
                color: KsColors.green,
                backgroundColor: KsColors.greenLight,
                icon: Icons.verified,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            listing.description,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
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
                          color: KsColors.mutedInk,
                        ),
                      ),
                      const Spacer(),
                      StatusPill(
                        label:
                            '${listing.availableQty} ${listing.unitLabel} left',
                        color: KsColors.ink,
                        backgroundColor: KsColors.ivory,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Row(
                    children: [
                      Icon(
                        Icons.payments_outlined,
                        size: 18,
                        color: KsColors.mutedInk,
                      ),
                      SizedBox(width: 8),
                      Text('Cash on pickup only (PKR)'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.schedule,
                        size: 18,
                        color: KsColors.mutedInk,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${fmt.format(listing.pickupStartAt.toLocal())} – ${fmt.format(listing.pickupEndAt.toLocal())}',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.timer_outlined,
                        size: 18,
                        color: KsColors.amber,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Safety cutoff: ${fmt.format(listing.effectiveCutoffAt.toLocal())}',
                        style: const TextStyle(
                          color: KsColors.amber,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Food Safety & Storage',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Storage: ${listing.storageType} — ${listing.storageDeclaration}',
                  ),
                  if (listing.markedDateType != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Marked ${listing.markedDateType}: ${listing.markedDateRaw}',
                      ),
                    ),
                  if (listing.produceCondition != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Condition: ${listing.produceCondition} (${listing.packWeightGrams ?? 0}g/pack)',
                      ),
                    ),
                  if (listing.type != 'PRODUCE') ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: listing.allergenStatus == 'UNKNOWN'
                            ? KsColors.dangerBg
                            : KsColors.greenLight,
                        borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
                      ),
                      child: Text(
                        listing.allergenStatus == 'KNOWN' &&
                                listing.allergenList.isNotEmpty
                            ? 'Allergens: ${listing.allergenList.join(', ')}'
                            : 'Allergens: Unknown — check with seller if you have allergies.',
                        style: TextStyle(
                          color: listing.allergenStatus == 'UNKNOWN'
                              ? KsColors.danger
                              : KsColors.greenDark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!isExpired) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Quantity',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Cash due: ${formatPaisaAsRs(listing.priceSalePaisa * _qty)}',
                          style: const TextStyle(
                            color: KsColors.green,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      '$_qty',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    IconButton(
                      onPressed: _qty < maxQty
                          ? () => setState(() => _qty++)
                          : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: KsColors.danger)),
          ],
          const SizedBox(height: 16),
          if (!isExpired) ...[
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () {
                      ref.read(cartProvider.notifier).addItem(listing, _qty);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Added $_qty × ${listing.title} to cart',
                          ),
                        ),
                      );
                    },
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('Add to Cart'),
            ),
            const SizedBox(height: 10),
          ],
          FilledButton(
            onPressed: (isExpired || _busy) ? null : _reserve,
            child: Text(
              isExpired
                  ? 'No longer available'
                  : 'Reserve Now (Cash on Pickup)',
            ),
          ),
        ],
      ),
    );
  }
}
