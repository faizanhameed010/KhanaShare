import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../orders/application/cart_provider.dart';
import '../data/auth_repository.dart';
import '../domain/auth_context.dart';

class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() => const Locale('en');
  void setLocale(Locale locale) => state = locale;
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(
  LocaleNotifier.new,
);

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return FirebaseAuthRepository();
});

class GuestModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void setGuest(bool value) => state = value;
}

final guestModeProvider = NotifierProvider<GuestModeNotifier, bool>(
  GuestModeNotifier.new,
);

class DashboardSelectionNotifier extends Notifier<DashboardSelection> {
  @override
  DashboardSelection build() => const DashboardSelection.consumer();
  void select(DashboardSelection selection) => state = selection;
}

final dashboardSelectionProvider =
    NotifierProvider<DashboardSelectionNotifier, DashboardSelection>(
      DashboardSelectionNotifier.new,
    );

final sessionProvider =
    AsyncNotifierProvider<SessionNotifier, AppSessionContext?>(
      SessionNotifier.new,
    );

class SessionNotifier extends AsyncNotifier<AppSessionContext?> {
  @override
  Future<AppSessionContext?> build() async {
    if (ref.watch(guestModeProvider)) {
      return const AppSessionContext(
        profile: null,
        memberships: [],
        adminAccess: AdminAccessState(active: false, capabilities: []),
        isGuest: true,
      );
    }
    final repo = ref.watch(authRepositoryProvider);
    final user = repo.currentUser;
    if (user == null) {
      return null;
    }
    return repo.bootstrapProfile();
  }

  Future<void> refreshSession() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final repo = ref.read(authRepositoryProvider);
      if (repo.currentUser == null) return null;
      final ctx = await repo.bootstrapProfile();
      final currentDash = ref.read(dashboardSelectionProvider);
      if (currentDash.kind == DashboardKind.admin && !ctx.isAdmin) {
        ref
            .read(dashboardSelectionProvider.notifier)
            .select(const DashboardSelection.consumer());
      } else if (currentDash.kind == DashboardKind.organization &&
          !ctx.memberships.any((m) => m.orgId == currentDash.orgId)) {
        ref
            .read(dashboardSelectionProvider.notifier)
            .select(const DashboardSelection.consumer());
      }
      return ctx;
    });
  }

  void enterGuestMode() {
    ref.read(guestModeProvider.notifier).setGuest(true);
    state = const AsyncData(
      AppSessionContext(
        profile: null,
        memberships: [],
        adminAccess: AdminAccessState(active: false, capabilities: []),
        isGuest: true,
      ),
    );
  }

  Future<void> signOut() async {
    ref.read(guestModeProvider.notifier).setGuest(false);
    ref
        .read(dashboardSelectionProvider.notifier)
        .select(const DashboardSelection.consumer());
    await ref.read(authRepositoryProvider).signOut();
    ref.invalidate(cartProvider);
    state = const AsyncData(null);
  }
}
