import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/admin/presentation/admin_review_screen.dart';
import '../features/auth/application/session_provider.dart';
import '../features/auth/presentation/onboarding_screen.dart';
import '../features/auth/presentation/phone_auth_screen.dart';
import '../features/auth/presentation/welcome_screen.dart';
import '../features/home/presentation/consumer_shell.dart';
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

      if (loc.startsWith('/admin') && !session.isAdmin) {
        return '/home';
      }

      if ((loc.startsWith('/account/') || loc == '/auth/onboarding') &&
          !session.isAuthenticated) {
        return '/welcome';
      }

      if (isAuthRoute && (session.isAuthenticated || session.isGuest)) {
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
      GoRoute(path: '/home', builder: (_, _) => const ConsumerShell()),
      GoRoute(
        path: '/account/applications',
        builder: (_, _) => const MyApplicationsScreen(),
      ),
      GoRoute(
        path: '/account/register-org',
        builder: (_, _) => const RegisterOrgScreen(),
      ),
      GoRoute(
        path: '/admin/review',
        builder: (_, _) => const AdminReviewScreen(),
      ),
    ],
  );
});
