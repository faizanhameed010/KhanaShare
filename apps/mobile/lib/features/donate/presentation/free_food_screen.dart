import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../auth/application/session_provider.dart';
import '../../catalog/presentation/explore_screen.dart';
import '../data/donations_repository.dart';

final publicDonationsProvider =
    StreamProvider.autoDispose<List<PublicDonation>>((ref) {
      final cityId = ref.watch(selectedCityProvider);
      return ref
          .watch(donationsRepositoryProvider)
          .watchPublicDonations(cityId);
    });

class FreeFoodScreen extends ConsumerWidget {
  const FreeFoodScreen({super.key});

  Future<void> _claim(
    BuildContext context,
    WidgetRef ref,
    PublicDonation d,
  ) async {
    final session = ref.read(sessionProvider).value;
    if (session == null || !session.isAuthenticated) {
      context.push('/auth/phone');
      return;
    }

    int qty = 1;
    final max = d.availableQty < d.maxPerClaim ? d.availableQty : d.maxPerClaim;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('Reserve Free Portions · ${d.title}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Zero-cost community distribution. No cash due.'),
              const SizedBox(height: 8),
              Text('Point: ${d.designatedCollectionPoint}'),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Portions:'),
                  const Spacer(),
                  IconButton(
                    onPressed: qty > 1 ? () => setState(() => qty--) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Text('$qty'),
                  IconButton(
                    onPressed: qty < max ? () => setState(() => qty++) : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm Free Claim'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    try {
      await ref
          .read(donationsRepositoryProvider)
          .reserveDirectClaim(
            donationId: d.donationId,
            qty: qty,
            expectedVersion: d.version,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Free food claim confirmed!')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not claim: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicDonationsProvider);
    final fmt = DateFormat('dd MMM, HH:mm');

    return Scaffold(
      appBar: AppBar(title: const Text('Free Food (Direct Distribution)')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (items) {
          final now = DateTime.now();
          final valid = items
              .where(
                (d) => d.availableQty > 0 && d.effectiveCutoffAt.isAfter(now),
              )
              .toList();
          if (valid.isEmpty) {
            return const Center(
              child: Text('No active free food distributions right now.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(KsSpacing.gutter),
            itemCount: valid.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final d = valid[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              d.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          const Chip(label: Text('FREE')),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${d.areaId.toUpperCase()} · ${d.designatedCollectionPoint}',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${d.availableQty} portions left (max ${d.maxPerClaim}/person)',
                      ),
                      Text('Pickup by ${fmt.format(d.pickupEndAt.toLocal())}'),
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: () => _claim(context, ref, d),
                        child: const Text('Reserve Free Portions'),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
