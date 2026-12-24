import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/config/app_env.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../auth/application/session_provider.dart';
import '../../auth/domain/auth_context.dart';
import '../../catalog/presentation/explore_screen.dart';
import '../../donate/presentation/donate_screen.dart';
import '../../orders/application/cart_provider.dart';
import '../../orders/presentation/orders_screen.dart';
import '../../organizations/presentation/provider_dashboard_screen.dart';
import '../../profile/presentation/account_screen.dart';
import '../../profile/presentation/profile_avatar.dart';
import 'home_screen.dart';

class ConsumerShell extends ConsumerStatefulWidget {
  const ConsumerShell({super.key});

  @override
  ConsumerState<ConsumerShell> createState() => _ConsumerShellState();
}

class _ConsumerShellState extends ConsumerState<ConsumerShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    ref.listen(dashboardSelectionProvider, (prev, next) {
      if (prev != next &&
          _index != 0 &&
          next.kind != DashboardKind.admin &&
          mounted) {
        setState(() => _index = 0);
      }
    });
    final session = ref.watch(sessionProvider).value;
    final dash = ref.watch(dashboardSelectionProvider);
    final l10n = AppLocalizations.of(context);
    final cartCount = ref.watch(cartProvider).fold<int>(0, (s, i) => s + i.qty);

    final profile = session?.profile;
    final avatar = profile == null
        ? null
        : ProfileAvatar.fromId(profile.avatarId).picture(radius: 13);
    final activeOrg = dash.kind == DashboardKind.organization
        ? session?.memberships.where((m) => m.orgId == dash.orgId).firstOrNull
        : null;

    final pages = [
      if (activeOrg != null)
        ProviderDashboardScreen(org: activeOrg)
      else
        HomeScreen(
          onExploreCategory: (cat) {
            ref.read(selectedCategoryProvider.notifier).select(cat);
            setState(() => _index = 1);
          },
        ),
      const ExploreScreen(),
      const OrdersScreen(),
      const DonateScreen(),
      const AccountScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(
              Icons.volunteer_activism,
              color: KsColors.green,
              size: 22,
            ),
            const SizedBox(width: 8),
            Text(l10n?.appTitle ?? 'KhanaShare'),
          ],
        ),
        actions: [
          if (AppEnv.isDemo)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: StatusPill(
                label: 'DEMO',
                color: KsColors.amber,
                backgroundColor: KsColors.amberBg,
              ),
            ),
          IconButton(
            tooltip: 'Cart',
            onPressed: () => context.push('/cart'),
            icon: Badge.count(
              count: cartCount,
              isLabelVisible: cartCount > 0,
              backgroundColor: KsColors.green,
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (dash.kind == DashboardKind.organization)
            Builder(
              builder: (context) {
                final org = session?.memberships
                    .where((m) => m.orgId == dash.orgId)
                    .firstOrNull;
                return Container(
                  margin: const EdgeInsets.fromLTRB(
                    KsSpacing.gutter,
                    4,
                    KsSpacing.gutter,
                    4,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: KsColors.greenLight,
                    borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.business,
                        color: KsColors.green,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          org?.orgName ?? dash.orgId ?? '',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: KsColors.greenDark,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (org != null && org.orgType == 'CHARITY')
                        TextButton(
                          onPressed: () =>
                              context.push('/charity/${org.orgId}'),
                          child: const Text('Charity Hub'),
                        )
                      else if (org != null) ...[
                        TextButton(
                          onPressed: () => context.push(
                            '/org/${org.orgId}/listings?type=${org.orgType}',
                          ),
                          child: const Text('Listings'),
                        ),
                        TextButton(
                          onPressed: () =>
                              context.push('/org/${org.orgId}/orders'),
                          child: const Text('Orders'),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          Expanded(child: pages[_index]),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: l10n?.navHome ?? 'Home',
          ),
          NavigationDestination(
            icon: const Icon(Icons.explore_outlined),
            selectedIcon: const Icon(Icons.explore),
            label: l10n?.navExplore ?? 'Explore',
          ),
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long),
            label: l10n?.navOrders ?? 'Orders',
          ),
          NavigationDestination(
            icon: const Icon(Icons.volunteer_activism_outlined),
            selectedIcon: const Icon(Icons.volunteer_activism),
            label: l10n?.navDonate ?? 'Donate',
          ),
          NavigationDestination(
            icon: avatar ?? const Icon(Icons.person_outline),
            selectedIcon: avatar ?? const Icon(Icons.person),
            label: l10n?.navAccount ?? 'Account',
          ),
        ],
      ),
    );
  }
}
