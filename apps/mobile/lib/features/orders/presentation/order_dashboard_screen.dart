import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../../shared/widgets/status_pill.dart';
import '../domain/order_model.dart';
import 'orders_screen.dart';
import 'seller_orders_screen.dart';

/// Order status dashboard for both Consumers (`orgId == null`) and Providers (`orgId != null`),
/// showing summary counts and top tabs for Current, Previous, and Cancelled orders.
class OrderDashboardScreen extends ConsumerWidget {
  const OrderDashboardScreen({super.key, this.orgId, this.orgName});

  final String? orgId;
  final String? orgName;

  bool get isProvider => orgId != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = isProvider
        ? ref.watch(orgOrdersProvider(orgId!))
        : ref.watch(myOrdersProvider);

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isProvider
                ? '${orgName ?? 'Provider'} Orders'
                : 'My Orders Dashboard',
          ),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Current'),
              Tab(text: 'Previous'),
              Tab(text: 'Cancelled'),
            ],
          ),
        ),
        body: ordersAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Could not load orders: $e'),
            ),
          ),
          data: (orders) {
            final current = orders
                .where((o) => o.status == 'RESERVED' || o.status == 'READY')
                .toList();
            final previous = orders
                .where((o) => o.status == 'COLLECTED')
                .toList();
            final cancelled = orders
                .where((o) => o.status == 'CANCELLED' || o.status == 'EXPIRED')
                .toList();

            return Column(
              children: [
                // Summary board
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      _CountChip(
                        label: 'Total',
                        count: orders.length,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      _CountChip(
                        label: 'Current',
                        count: current.length,
                        color: KsColors.amber,
                      ),
                      const SizedBox(width: 8),
                      _CountChip(
                        label: 'Previous',
                        count: previous.length,
                        color: KsColors.green,
                      ),
                      const SizedBox(width: 8),
                      _CountChip(
                        label: 'Cancelled',
                        count: cancelled.length,
                        color: KsColors.danger,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _OrderListTab(
                        orders: current,
                        emptyText: 'No current active orders.',
                        isProvider: isProvider,
                        orgId: orgId,
                      ),
                      _OrderListTab(
                        orders: previous,
                        emptyText: 'No previous completed orders yet.',
                        isProvider: isProvider,
                        orgId: orgId,
                      ),
                      _OrderListTab(
                        orders: cancelled,
                        emptyText: 'No cancelled or expired orders.',
                        isProvider: isProvider,
                        orgId: orgId,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w800),
            ),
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
    );
  }
}

class _OrderListTab extends StatelessWidget {
  const _OrderListTab({
    required this.orders,
    required this.emptyText,
    required this.isProvider,
    required this.orgId,
  });

  final List<OrderModel> orders;
  final String emptyText;
  final bool isProvider;
  final String? orgId;

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyText,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final fmt = DateFormat('dd MMM, HH:mm');
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: orders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final o = orders[index];
        return Card(
          child: ListTile(
            title: Text(
              o.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${o.orgName} · Qty ${o.qty} · ${formatPaisaAsRs(o.totalPaisa)}',
                ),
                Text(
                  'Pickup: ${fmt.format(o.pickupStartAt.toLocal())} – ${DateFormat('HH:mm').format(o.pickupEndAt.toLocal())}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (o.statusReason != null && o.statusReason!.isNotEmpty)
                  Text(
                    'Reason: ${o.statusReason}',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: KsColors.danger),
                  ),
              ],
            ),
            trailing: StatusPill.forStatus(o.status),
            onTap: () {
              if (isProvider && orgId != null) {
                context.push('/org/$orgId/orders');
              } else {
                context.push('/order/${o.id}', extra: o);
              }
            },
          ),
        );
      },
    );
  }
}
