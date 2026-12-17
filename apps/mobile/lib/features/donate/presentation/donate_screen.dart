import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../auth/application/session_provider.dart';
import '../../organizations/data/application_repository.dart';
import '../data/donations_repository.dart';

final myDonationsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      final uid = ref.watch(sessionProvider).value?.profile?.uid;
      if (uid == null) return const Stream.empty();
      return ref.watch(donationsRepositoryProvider).watchMyDonations(uid);
    });

class DonateScreen extends ConsumerWidget {
  const DonateScreen({super.key});

  Future<void> _openCreateDialog(BuildContext context, WidgetRef ref) async {
    final titleCtrl = TextEditingController(text: 'Wedding Surplus Meal Boxes');
    final portionsCtrl = TextEditingController(text: '30');
    final venueCtrl = TextEditingController(text: 'Hall Sector F-10 (Demo)');
    final pointCtrl = TextEditingController(text: 'Service Gate A, F-10');
    String mode = 'DIRECT';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Donate Event Surplus'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: mode,
                  decoration: const InputDecoration(
                    labelText: 'Distribution Mode',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'DIRECT',
                      child: Text('Route A: Host Directly (Free)'),
                    ),
                    DropdownMenuItem(
                      value: 'CHARITY',
                      child: Text('Route B: Welfare / Charity'),
                    ),
                  ],
                  onChanged: (v) => setState(() => mode = v ?? mode),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Food Title'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: portionsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Estimated Portions',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: venueCtrl,
                  decoration: const InputDecoration(labelText: 'Private Venue'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: pointCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Designated Collection Point',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    try {
      // Upload minimal demo event proof PNG
      final pngBytes = Uint8List.fromList([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
        0,
        0,
        0,
        13,
        73,
        72,
        68,
        82,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        1,
        8,
        6,
        0,
        0,
        0,
        31,
        21,
        196,
        137,
        0,
        0,
        0,
        10,
        73,
        68,
        65,
        84,
        120,
        156,
        99,
        0,
        1,
        0,
        0,
        5,
        0,
        1,
        13,
        10,
        45,
        180,
        0,
        0,
        0,
        0,
        73,
        69,
        78,
        68,
        174,
        66,
        96,
        130,
      ]);
      final evId = await ref
          .read(applicationRepositoryProvider)
          .uploadEvidence(
            kind: 'EVENT_PROOF',
            mimeType: 'image/png',
            bytes: pngBytes,
          );
      final now = DateTime.now().toUtc();
      await ref
          .read(donationsRepositoryProvider)
          .createAndSubmitDonation(
            mode: mode,
            eventFields: {
              'eventType': 'WEDDING',
              'eventAt': now.add(const Duration(hours: 2)).toIso8601String(),
              'cityId': 'islamabad',
              'areaId': 'f10',
              'privateVenue': venueCtrl.text.trim(),
              'designatedCollectionPoint': pointCtrl.text.trim(),
              'contactName': 'Host',
              'crowdPlan': 'Organized token queue',
            },
            donationFields: {
              'title': titleCtrl.text.trim(),
              'foodType': 'PREPARED',
              'description': 'Unserved event food packed safely',
              'estimatedPortions': int.tryParse(portionsCtrl.text.trim()) ?? 20,
              'maxPerClaim': 4,
              'pickupStartAt': now
                  .add(const Duration(hours: 1))
                  .toIso8601String(),
              'pickupEndAt': now
                  .add(const Duration(hours: 5))
                  .toIso8601String(),
              'safeHandoverAt': now
                  .add(const Duration(hours: 5))
                  .toIso8601String(),
              'storageType': 'AMBIENT_HOT',
              'storageDeclaration': 'Hot insulated containers',
              'allergenStatus': 'UNKNOWN',
              'allergenList': <String>[],
              'edibleSafeDeclaration': true,
            },
            evidenceIds: [evId],
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Donation submitted for review.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Submission failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    if (session == null || !session.isAuthenticated) {
      return Padding(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'Sign in with your phone to donate wedding/event surplus food (no business needed).',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.push('/free-food'),
              child: const Text('Browse Free Food'),
            ),
          ],
        ),
      );
    }

    final donationsAsync = ref.watch(myDonationsProvider);
    return ListView(
      padding: const EdgeInsets.all(KsSpacing.gutter),
      children: [
        FilledButton.icon(
          onPressed: () => _openCreateDialog(context, ref),
          icon: const Icon(Icons.volunteer_activism),
          label: const Text('Donate Wedding / Event Surplus'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => context.push('/free-food'),
          icon: const Icon(Icons.restaurant),
          label: const Text('Browse Free Food (Direct Collection)'),
        ),
        const SizedBox(height: 16),
        Text('My Donations', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        donationsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Error: $e'),
          data: (items) {
            if (items.isEmpty) {
              return const Text('You have not submitted any donations yet.');
            }
            return Column(
              children: items.map((d) {
                final id = d['id'] as String;
                final status = d['status'] as String? ?? '';
                final version = (d['version'] as num?)?.toInt() ?? 1;
                final avail = (d['availableQty'] as num?)?.toInt() ?? 0;
                final total = (d['quantityTotal'] as num?)?.toInt() ?? 0;
                return Card(
                  child: ListTile(
                    title: Text('${d['title']} (${d['mode']})'),
                    subtitle: Text(
                      'Status: $status · $avail / $total portions available',
                    ),
                    trailing: status == 'APPROVED_SCHEDULED'
                        ? TextButton(
                            onPressed: () => ref
                                .read(donationsRepositoryProvider)
                                .confirmAndOpen(
                                  donationId: id,
                                  actualPortions: total,
                                  expectedVersion: version,
                                ),
                            child: const Text('Confirm & Open'),
                          )
                        : null,
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}
