import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../data/orders_repository.dart';
import '../domain/order_model.dart';

final orgOrdersProvider = StreamProvider.family
    .autoDispose<List<OrderModel>, String>(
      (ref, orgId) => ref.watch(ordersRepositoryProvider).watchOrgOrders(orgId),
    );

class SellerOrdersScreen extends ConsumerWidget {
  const SellerOrdersScreen({super.key, required this.orgId});

  final String orgId;

  Future<void> _confirmPickupDialog(
    BuildContext context,
    WidgetRef ref,
    OrderModel order,
  ) async {
    final codeCtrl = TextEditingController();
    bool cashConfirmed = false;

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('Confirm Pickup (${formatPaisaAsRs(order.totalPaisa)})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Buyer QR Token or Fallback Code',
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: cashConfirmed,
                onChanged: (v) => setState(() => cashConfirmed = v ?? false),
                title: Text(
                  'Received ${formatPaisaAsRs(order.totalPaisa)} cash',
                ),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: cashConfirmed && codeCtrl.text.trim().isNotEmpty
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Complete Pickup'),
            ),
          ],
        ),
      ),
    );

    if (submitted != true) return;
    try {
      await ref
          .read(ordersRepositoryProvider)
          .confirmPickup(
            orderId: order.id,
            token: codeCtrl.text.trim(),
            cashConfirmed: true,
            expectedVersion: order.version,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pickup verified and cash recorded.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Verification failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(orgOrdersProvider(orgId));
    return Scaffold(
      appBar: AppBar(title: const Text('Organization Orders')),
      body: ordersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (orders) {
          if (orders.isEmpty) {
            return const Center(child: Text('No orders yet.'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(KsSpacing.gutter),
            itemCount: orders.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final o = orders[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${o.title} x${o.qty} · ${o.status}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Cash due: ${formatPaisaAsRs(o.totalPaisa)} · ${o.paymentStatus}',
                      ),
                      if (o.isActive) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (o.status == 'RESERVED')
                              OutlinedButton(
                                onPressed: () => ref
                                    .read(ordersRepositoryProvider)
                                    .markReady(o.id, o.version),
                                child: const Text('Mark Ready'),
                              ),
                            FilledButton(
                              onPressed: () =>
                                  _confirmPickupDialog(context, ref, o),
                              child: const Text('Verify Pickup & Cash'),
                            ),
                          ],
                        ),
                      ],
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
