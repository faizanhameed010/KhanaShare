import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../auth/application/session_provider.dart';
import '../data/charity_repository.dart';
import 'collection_settings.dart';

final charityOffersProvider = StreamProvider.family
    .autoDispose<List<Map<String, dynamic>>, String>(
      (ref, orgId) => ref.watch(charityRepositoryProvider).watchOffers(orgId),
    );

final charityAllocationsProvider = StreamProvider.family
    .autoDispose<List<Map<String, dynamic>>, String>(
      (ref, orgId) =>
          ref.watch(charityRepositoryProvider).watchAllocations(orgId),
    );

class CharityDashboardScreen extends ConsumerWidget {
  const CharityDashboardScreen({super.key, required this.orgId});

  final String orgId;

  Future<void> _acceptDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> offer,
  ) async {
    final avail = (offer['availableQty'] as num?)?.toInt() ?? 0;
    final qtyCtrl = TextEditingController(text: '$avail');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Accept · ${offer['title']}'),
        content: TextField(
          controller: qtyCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Portions to collect (max $avail)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Accept'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) return;

    try {
      await ref
          .read(charityRepositoryProvider)
          .acceptDonation(
            donationId: offer['donationId'] as String,
            charityOrgId: orgId,
            qty: qty,
            eta: DateTime.now().add(const Duration(hours: 1)),
            expectedVersion: (offer['offerVersion'] as num?)?.toInt() ?? 1,
          );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Accept failed: $e')));
      }
    }
  }

  Future<void> _distributeDialog(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> alloc,
  ) async {
    final collected = (alloc['actualCollectedQty'] as num?)?.toInt() ?? 0;
    final distCtrl = TextEditingController(text: '$collected');
    final discCtrl = TextEditingController(text: '0');
    final areaCtrl = TextEditingController(text: '${alloc['areaId'] ?? 'G-9'}');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record Anonymized Distribution'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Collected: $collected portions. No beneficiary PII is recorded.',
            ),
            const SizedBox(height: 8),
            TextField(
              controller: distCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Distributed Portions',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: discCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Discarded Portions',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: areaCtrl,
              decoration: const InputDecoration(
                labelText: 'Coarse Distribution Area',
              ),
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
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await ref
          .read(charityRepositoryProvider)
          .recordDistribution(
            allocationId: alloc['id'] as String,
            distributedQty: int.tryParse(distCtrl.text.trim()) ?? 0,
            discardedQty: int.tryParse(discCtrl.text.trim()) ?? 0,
            coarseArea: areaCtrl.text.trim(),
            version: (alloc['version'] as num?)?.toInt() ?? 1,
          );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offersAsync = ref.watch(charityOffersProvider(orgId));
    final allocsAsync = ref.watch(charityAllocationsProvider(orgId));

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Charity Operations'),
          actions: [
            if (ref
                    .watch(sessionProvider)
                    .value
                    ?.memberships
                    .any(
                      (m) =>
                          m.orgId == orgId &&
                          (m.memberRole == 'OWNER' ||
                              m.permissions.contains('MANAGE_ORG')),
                    ) ??
                false)
              IconButton(
                tooltip: 'Collection settings',
                icon: const Icon(Icons.tune),
                onPressed: () => showCollectionSettings(context, orgId),
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Available Offers'),
              Tab(text: 'My Allocations'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            offersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (offers) {
                if (offers.isEmpty) {
                  return const Center(
                    child: Text('No eligible charity offers right now.'),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(KsSpacing.gutter),
                  itemCount: offers.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final o = offers[i];
                    return Card(
                      child: ListTile(
                        title: Text('${o['title']}'),
                        subtitle: Text(
                          '${o['areaId']} · ${o['availableQty']} portions',
                        ),
                        trailing: FilledButton(
                          onPressed: () => _acceptDialog(context, ref, o),
                          child: const Text('Accept'),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
            allocsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (allocs) {
                if (allocs.isEmpty) {
                  return const Center(child: Text('No allocations yet.'));
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(KsSpacing.gutter),
                  itemCount: allocs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final a = allocs[i];
                    final status = a['status'] as String? ?? '';
                    final id = a['id'] as String;
                    final version = (a['version'] as num?)?.toInt() ?? 1;
                    final committed = (a['committedQty'] as num?)?.toInt() ?? 0;
                    return Card(
                      child: ListTile(
                        title: Text('${a['title']} ($committed portions)'),
                        subtitle: Text(
                          'Status: $status · Collected: ${a['actualCollectedQty']} · Distributed: ${a['distributedQty']}',
                        ),
                        trailing:
                            (status == 'ACCEPTED' ||
                                status == 'COLLECTION_SCHEDULED')
                            ? TextButton(
                                onPressed: () => ref
                                    .read(charityRepositoryProvider)
                                    .confirmPickup(id, committed, version),
                                child: const Text('Confirm Pickup'),
                              )
                            : status == 'COLLECTED'
                            ? TextButton(
                                onPressed: () =>
                                    _distributeDialog(context, ref, a),
                                child: const Text('Record Distribution'),
                              )
                            : null,
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
