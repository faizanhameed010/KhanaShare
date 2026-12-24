import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../auth/application/session_provider.dart';
import '../../auth/domain/auth_context.dart';
import '../../catalog/presentation/business_listings_screen.dart';
import '../../orders/presentation/order_dashboard_screen.dart';
import '../../orders/presentation/seller_orders_screen.dart';

/// Dedicated dashboard shown when the user switches to a Provider or Charity mode.
class ProviderDashboardScreen extends ConsumerWidget {
  const ProviderDashboardScreen({super.key, required this.org});

  final OrgMembership org;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCharity = org.orgType == 'CHARITY';
    final listingsAsync = isCharity
        ? null
        : ref.watch(orgListingsProvider(org.orgId));
    final ordersAsync = isCharity
        ? null
        : ref.watch(orgOrdersProvider(org.orgId));
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final listings = listingsAsync?.value ?? const <Map<String, dynamic>>[];
    final orders = ordersAsync?.value ?? const [];

    final activeListings = listings
        .where((l) => l['status'] == 'ACTIVE')
        .length;
    final totalAvailableQty = listings.fold<int>(
      0,
      (sum, l) => sum + ((l['availableQty'] as num?)?.toInt() ?? 0),
    );
    final pendingOrders = orders
        .where((o) => o.status == 'RESERVED' || o.status == 'READY')
        .toList();
    final collectedCount = orders.where((o) => o.status == 'COLLECTED').length;
    final cancelledCount = orders
        .where((o) => o.status == 'CANCELLED' || o.status == 'EXPIRED')
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // Provider hero card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [KsColors.greenDark, KsColors.green],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StatusPill(
                    label: isCharity ? 'CHARITY PARTNER' : org.orgType,
                    color: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    icon: isCharity
                        ? Icons.volunteer_activism_rounded
                        : Icons.storefront_rounded,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => ref
                        .read(dashboardSelectionProvider.notifier)
                        .select(const DashboardSelection.consumer()),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                    ),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                    label: const Text('Consumer Mode'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                org.orgName,
                style: textTheme.titleLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isCharity
                    ? 'Role: ${org.memberRole} · Accept & distribute community food donations'
                    : 'Role: ${org.memberRole} · Manage surplus listings, pickups & QR verification',
                style: textTheme.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        if (isCharity) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Welfare & Charity Operations',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Browse approved event donations, schedule collection, and record distribution to families.',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => context.push('/charity/${org.orgId}'),
                      icon: const Icon(Icons.volunteer_activism_rounded),
                      label: const Text('Open Charity Hub'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else ...[
          // Live metrics
          Row(
            children: [
              _MetricCard(
                label: 'Active Listings',
                value: '$activeListings',
                icon: Icons.inventory_2_outlined,
                color: KsColors.green,
              ),
              const SizedBox(width: 10),
              _MetricCard(
                label: 'Boxes Left',
                value: '$totalAvailableQty',
                icon: Icons.takeout_dining_outlined,
                color: const Color(0xFF0284C7),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _MetricCard(
                label: 'Current Orders',
                value: '${pendingOrders.length}',
                icon: Icons.qr_code_scanner_rounded,
                color: KsColors.amber,
              ),
              const SizedBox(width: 10),
              _MetricCard(
                label: 'Previous Orders',
                value: '$collectedCount',
                icon: Icons.check_circle_outline_rounded,
                color: const Color(0xFF0D9488),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _MetricCard(
                label: 'Cancelled Orders',
                value: '$cancelledCount',
                icon: Icons.cancel_outlined,
                color: KsColors.danger,
              ),
              const SizedBox(width: 10),
              _MetricCard(
                label: 'Total Orders',
                value: '${orders.length}',
                icon: Icons.receipt_long_rounded,
                color: scheme.primary,
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OrderDashboardScreen(
                    orgId: org.orgId,
                    orgName: org.orgName,
                  ),
                ),
              ),
              icon: const Icon(Icons.dashboard_outlined),
              label: const Text('Open Full Order Status Board'),
            ),
          ),

          const SizedBox(height: 18),

          // Quick actions
          Text(
            'Provider Actions',
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => context.push(
                    '/org/${org.orgId}/create-listing?type=${org.orgType}',
                  ),
                  icon: const Icon(Icons.add_box_outlined),
                  label: const Text('Add Surplus'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => context.push('/org/${org.orgId}/orders'),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Scan & Orders'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => context.push(
                '/org/${org.orgId}/listings?type=${org.orgType}',
              ),
              icon: const Icon(Icons.list_alt_rounded),
              label: const Text('Manage All Listings'),
            ),
          ),

          const SizedBox(height: 20),

          // Pending orders preview
          Row(
            children: [
              Text(
                'Upcoming Pickups',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => context.push('/org/${org.orgId}/orders'),
                child: const Text('See all'),
              ),
            ],
          ),
          if (pendingOrders.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No pending pickup orders right now.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            for (final o in pendingOrders.take(4))
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: KsColors.greenLight,
                    child: const Icon(
                      Icons.receipt_long_rounded,
                      color: KsColors.greenDark,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    o.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Qty ${o.qty} · ${formatPaisaAsRs(o.totalPaisa)}',
                  ),
                  trailing: StatusPill.forStatus(o.status),
                  onTap: () => context.push('/org/${org.orgId}/orders'),
                ),
              ),
        ],
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.14),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
