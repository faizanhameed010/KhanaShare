import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/admin/presentation/admin_review_screen.dart';
import '../features/auth/application/session_provider.dart';
import '../features/auth/presentation/onboarding_screen.dart';
import '../features/auth/presentation/phone_auth_screen.dart';
import '../features/auth/presentation/welcome_screen.dart';
import '../features/catalog/domain/public_listing.dart';
import '../features/catalog/presentation/business_listings_screen.dart';
import '../features/catalog/presentation/create_listing_screen.dart';
import '../features/catalog/presentation/listing_detail_screen.dart';
import '../features/charity/presentation/charity_dashboard_screen.dart';
import '../features/donate/presentation/free_food_screen.dart';
import '../features/home/presentation/consumer_shell.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/orders/domain/order_model.dart';
import '../features/orders/presentation/cart_screen.dart';
import '../features/orders/presentation/order_detail_screen.dart';
import '../features/orders/presentation/payment_screen.dart';
import '../features/orders/presentation/seller_orders_screen.dart';
import '../features/organizations/data/application_repository.dart';
import '../features/organizations/presentation/my_applications_screen.dart';
import '../features/organizations/presentation/register_org_screen.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final notifier = _RouterRefreshNotifier();
  ref.listen(sessionProvider, (_, _) => notifier.refresh());
  ref.onDispose(notifier.dispose);

  return GoRouter(
    initialLocation: '/welcome',
    refreshListenable: notifier,
    redirect: (context, state) {
      final sessionAsync = ref.read(sessionProvider);
      if (sessionAsync.isLoading && !sessionAsync.hasValue) {
        return null;
      }
      final session = sessionAsync.value;
      final loc = state.matchedLocation;
      final isAuthRoute = loc == '/welcome' || loc == '/auth/phone';

      if (session == null) {
        return isAuthRoute ? null : '/welcome';
      }

      final profile = session.profile;
      if ((loc.startsWith('/listing/') && state.extra is! PublicListing) ||
          (loc.startsWith('/order/') && state.extra is! OrderModel)) {
        return '/home';
      }
      if (profile != null && profile.status != 'ACTIVE') {
        return loc == '/account/status' ? null : '/account/status';
      }
      if (profile != null && !profile.profileCompleted) {
        return loc == '/auth/onboarding' ? null : '/auth/onboarding';
      }
      if (loc == '/account/status' ||
          (loc == '/auth/onboarding' && profile != null)) {
        return '/home';
      }
      if (loc.startsWith('/org/') || loc.startsWith('/charity/')) {
        final id = state.pathParameters['orgId'];
        final org = session.memberships.where((m) => m.orgId == id).firstOrNull;
        if (org == null ||
            (org.orgType == 'CHARITY') != loc.startsWith('/charity/')) {
          return '/home';
        }
      }
      if (loc.startsWith('/admin') && !session.isAdmin) {
        return '/home';
      }

      if ((loc.startsWith('/account/') || loc == '/auth/onboarding') &&
          !session.isAuthenticated) {
        return '/welcome';
      }

      if (loc == '/welcome' && (session.isAuthenticated || session.isGuest)) {
        return '/home';
      }

      if (loc == '/auth/phone' && session.isAuthenticated) {
        return '/home';
      }

      return null;
    },
    routes: [
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/auth/phone', builder: (_, _) => const PhoneAuthScreen()),
      GoRoute(
        path: '/auth/onboarding',
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/account/status',
        builder: (_, _) => const AccountStatusScreen(),
      ),
      GoRoute(
        path: '/account/phone',
        builder: (_, _) => const PhoneAuthScreen(changeNumber: true),
      ),
      GoRoute(
        path: '/account/edit',
        builder: (_, _) => const OnboardingScreen(editing: true),
      ),
      GoRoute(path: '/home', builder: (_, _) => const ConsumerShell()),
      GoRoute(
        path: '/account/applications',
        builder: (_, _) => const MyApplicationsScreen(),
      ),
      GoRoute(
        path: '/account/register-org',
        builder: (_, state) =>
            RegisterOrgScreen(revision: state.extra as OrgApplicationSummary?),
      ),
      GoRoute(
        path: '/admin/review',
        builder: (_, _) => const AdminReviewScreen(),
      ),
      GoRoute(
        path: '/listing/:id',
        builder: (_, state) {
          final listing = state.extra as PublicListing;
          return ListingDetailScreen(listing: listing);
        },
      ),
      GoRoute(
        path: '/org/:orgId/listings',
        builder: (_, state) {
          final orgId = state.pathParameters['orgId']!;
          final orgType = state.uri.queryParameters['type'] ?? 'RESTAURANT';
          return BusinessListingsScreen(orgId: orgId, orgType: orgType);
        },
      ),
      GoRoute(
        path: '/org/:orgId/create-listing',
        builder: (_, state) {
          final orgId = state.pathParameters['orgId']!;
          final orgType = state.uri.queryParameters['type'] ?? 'RESTAURANT';
          return CreateListingScreen(orgId: orgId, orgType: orgType);
        },
      ),
      GoRoute(
        path: '/order/:id',
        builder: (_, state) {
          final order = state.extra as OrderModel;
          return OrderDetailScreen(order: order);
        },
      ),
      GoRoute(
        path: '/org/:orgId/orders',
        builder: (_, state) {
          final orgId = state.pathParameters['orgId']!;
          return SellerOrdersScreen(orgId: orgId);
        },
      ),
      GoRoute(path: '/free-food', builder: (_, _) => const FreeFoodScreen()),
      GoRoute(
        path: '/charity/:orgId',
        builder: (_, state) =>
            CharityDashboardScreen(orgId: state.pathParameters['orgId']!),
      ),
      GoRoute(
        path: '/notifications',
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(path: '/cart', builder: (_, _) => const CartScreen()),
      GoRoute(path: '/checkout', builder: (_, _) => const PaymentScreen()),
    ],
  );
});
