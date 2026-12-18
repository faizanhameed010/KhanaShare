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

  Future<void> _openReserveSheet(BuildContext context, PublicDonation d) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _FreeFoodReserveSheet(donation: d),
    );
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
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _openReserveSheet(context, d),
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
                        Text(
                          'Pickup by ${fmt.format(d.pickupEndAt.toLocal())}',
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: () => _openReserveSheet(context, d),
                          child: const Text('Reserve Free Portions'),
                        ),
                      ],
                    ),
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

class _FreeFoodReserveSheet extends ConsumerStatefulWidget {
  const _FreeFoodReserveSheet({required this.donation});

  final PublicDonation donation;

  @override
  ConsumerState<_FreeFoodReserveSheet> createState() =>
      _FreeFoodReserveSheetState();
}

class _FreeFoodReserveSheetState extends ConsumerState<_FreeFoodReserveSheet> {
  int _qty = 1;
  bool _submitting = false;
  bool _confirmed = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(donationsRepositoryProvider)
          .reserveDirectClaim(
            donationId: widget.donation.donationId,
            qty: _qty,
            expectedVersion: widget.donation.version,
          );
      if (mounted) {
        setState(() {
          _submitting = false;
          _confirmed = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = 'Could not reserve: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.donation;
    final session = ref.watch(sessionProvider).value;
    final isAuthenticated = session?.isAuthenticated ?? false;
    final max = d.availableQty < d.maxPerClaim ? d.availableQty : d.maxPerClaim;
    final fmt = DateFormat('dd MMM, HH:mm');
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: _confirmed
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: scheme.primary,
                    size: 38,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Free Portions Reserved!',
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$_qty ${_qty == 1 ? 'portion' : 'portions'} of ${d.title}',
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pickup Point: ${d.designatedCollectionPoint}',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Area: ${d.areaId.toUpperCase()} · By ${fmt.format(d.pickupEndAt.toLocal())}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Total due: Rs. 0 (Community Distribution)',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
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
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'FREE · ZERO COST',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${d.availableQty} left',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  d.title,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '${d.areaId.toUpperCase()} · ${d.designatedCollectionPoint}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Pickup by ${fmt.format(d.pickupEndAt.toLocal())}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Portions to reserve',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Max $max per person',
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      IconButton.outlined(
                        onPressed: _qty > 1
                            ? () => setState(() => _qty--)
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          '$_qty',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton.outlined(
                        onPressed: _qty < max
                            ? () => setState(() => _qty++)
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total due at pickup',
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      'Rs. 0 (Free)',
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: textTheme.bodySmall?.copyWith(color: scheme.error),
                  ),
                ],
                if (!isAuthenticated) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Sign in with your phone number to confirm this free reservation.',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: _submitting
                        ? null
                        : isAuthenticated
                        ? _submit
                        : () {
                            Navigator.of(context).pop();
                            context.push('/auth/phone');
                          },
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            isAuthenticated
                                ? 'Confirm Free Reservation'
                                : 'Sign in with Phone to Reserve',
                          ),
                  ),
                ),
              ],
            ),
    );
  }
}
