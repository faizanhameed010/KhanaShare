import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/config/app_env.dart';
import '../../auth/application/session_provider.dart';
import '../../auth/domain/auth_context.dart';
import '../../catalog/presentation/explore_screen.dart';
import '../../orders/presentation/orders_screen.dart';
import '../../profile/presentation/account_screen.dart';

class ConsumerShell extends ConsumerStatefulWidget {
  const ConsumerShell({super.key});

  @override
  ConsumerState<ConsumerShell> createState() => _ConsumerShellState();
}

class _ConsumerShellState extends ConsumerState<ConsumerShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final dash = ref.watch(dashboardSelectionProvider);

    final pages = [
      const ExploreScreen(),
      const ExploreScreen(),
      const OrdersScreen(),
      const _PlaceholderTab(
        title: 'Donate',
        subtitle: 'Wedding / Event Surplus (Direct or Charity)',
        note: 'Donation workflow arrives in Phase 4.',
      ),
      const AccountScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('KhanaShare'),
        actions: [
          if (AppEnv.isDemo)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: Chip(label: Text('DEMO')),
            ),
        ],
      ),
      body: Column(
        children: [
          if (dash.kind == DashboardKind.organization) ...[
            Builder(
              builder: (context) {
                final org = session?.memberships
                    .where((m) => m.orgId == dash.orgId)
                    .firstOrNull;
                return MaterialBanner(
                  content: Text(
                    'Active organization: ${org?.orgName ?? dash.orgId}',
                  ),
                  actions: [
                    if (org != null)
                      TextButton(
                        onPressed: () => context.push(
                          '/org/${org.orgId}/listings?type=${org.orgType}',
                        ),
                        child: const Text('Listings'),
                      ),
                    if (org != null)
                      TextButton(
                        onPressed: () =>
                            context.push('/org/${org.orgId}/orders'),
                        child: const Text('Orders'),
                      ),
                    TextButton(
                      onPressed: () => ref
                          .read(dashboardSelectionProvider.notifier)
                          .select(const DashboardSelection.consumer()),
                      child: const Text('Consumer Mode'),
                    ),
                  ],
                );
              },
            ),
          ],
          Expanded(child: pages[_index]),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: 'Explore',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Orders',
          ),
          NavigationDestination(
            icon: Icon(Icons.volunteer_activism_outlined),
            selectedIcon: Icon(Icons.volunteer_activism),
            label: 'Donate',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}

class _PlaceholderTab extends StatelessWidget {
  const _PlaceholderTab({
    required this.title,
    required this.subtitle,
    required this.note,
  });

  final String title;
  final String subtitle;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(KsSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(subtitle, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(note),
            ),
          ),
        ],
      ),
    );
  }
}
