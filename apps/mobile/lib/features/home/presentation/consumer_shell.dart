import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/config/app_env.dart';
import '../../auth/application/session_provider.dart';
import '../../auth/domain/auth_context.dart';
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
      _PlaceholderTab(
        title: 'Home',
        subtitle: session?.profile != null
            ? 'Welcome, ${session!.profile!.displayName} (${session.profile!.areaId})'
            : 'Browsing as guest',
        note: 'Catalog deals & categories arrive in Phase 2.',
      ),
      const _PlaceholderTab(
        title: 'Explore',
        subtitle: 'Restaurants · Bakeries · Groceries · Produce · Free Food',
        note: 'Search & filters arrive in Phase 2.',
      ),
      const _PlaceholderTab(
        title: 'Orders',
        subtitle: 'Active · Completed · Canceled',
        note: 'Reservations & QR pickup arrive in Phase 3.',
      ),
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
          if (dash.kind == DashboardKind.organization)
            MaterialBanner(
              content: Text('Active organization context: ${dash.orgId}'),
              actions: [
                TextButton(
                  onPressed: () => ref
                      .read(dashboardSelectionProvider.notifier)
                      .select(const DashboardSelection.consumer()),
                  child: const Text('Switch to Consumer'),
                ),
              ],
            ),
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
