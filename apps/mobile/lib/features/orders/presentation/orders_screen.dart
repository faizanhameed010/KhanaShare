import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../auth/application/session_provider.dart';
import '../data/orders_repository.dart';
import '../domain/order_model.dart';

final myOrdersProvider = StreamProvider.autoDispose<List<OrderModel>>((ref) {
  final uid = ref.watch(sessionProvider).value?.profile?.uid;
  if (uid == null) return const Stream.empty();
  return ref.watch(ordersRepositoryProvider).watchBuyerOrders(uid);
});

class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    if (session == null || !session.isAuthenticated) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(KsSpacing.gutter),
          child: Text('Sign in to view and manage your food reservations.'),
        ),
      );
    }

    final ordersAsync = ref.watch(myOrdersProvider);
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const TabBar(
            labelColor: KsColors.green,
            indicatorColor: KsColors.green,
            tabs: [
              Tab(text: 'Active'),
              Tab(text: 'Completed'),
              Tab(text: 'Canceled'),
            ],
          ),
          Expanded(
            child: ordersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Failed to load orders: $e')),
              data: (orders) {
                final active = orders.where((o) => o.isActive).toList();
                final completed = orders.where((o) => o.isCompleted).toList();
                final canceled = orders.where((o) => o.isCanceled).toList();
                return TabBarView(
                  children: [
                    _OrderList(
                      items: active,
                      emptyText: 'No active reservations.',
                    ),
                    _OrderList(
                      items: completed,
                      emptyText: 'No completed orders yet.',
                    ),
                    _OrderList(
                      items: canceled,
                      emptyText: 'No canceled orders.',
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderList extends StatelessWidget {
  const _OrderList({required this.items, required this.emptyText});

  final List<OrderModel> items;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(child: Text(emptyText));
    }
    final fmt = DateFormat('dd MMM, HH:mm');
    return ListView.separated(
      padding: const EdgeInsets.all(KsSpacing.gutter),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final o = items[index];
        return Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(KsSpacing.radius),
            onTap: () => context.push('/order/${o.id}', extra: o),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${o.title} ×${o.qty}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      StatusPill.forStatus(o.status),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    o.orgName,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        '${o.paymentStatus == 'CASH_RECORDED' ? 'Paid' : 'Cash due'}: ${formatPaisaAsRs(o.totalPaisa)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: KsColors.green,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'By ${fmt.format(o.pickupEndAt.toLocal())}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
