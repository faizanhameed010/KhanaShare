import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/app/router.dart';
import 'package:khana_share/app/theme.dart';
import 'package:khana_share/features/auth/application/session_provider.dart';
import 'package:khana_share/features/auth/data/auth_repository.dart';
import 'package:khana_share/features/auth/domain/auth_context.dart';
import 'package:khana_share/features/organizations/data/application_repository.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAuthRepo implements AuthRepository {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  User? get currentUser => null;
  @override
  Future<AppSessionContext> bootstrapProfile({
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
    String? consentVersion,
  }) => throw UnimplementedError();
  @override
  Future<void> signOut() async {}
  @override
  Future<UserCredential> signInWithCredential(PhoneAuthCredential credential) =>
      throw UnimplementedError();
  @override
  Future<UserCredential> signInWithSmsCode(
    String verificationId,
    String smsCode,
  ) => throw UnimplementedError();
  @override
  Future<void> updateProfile({
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
  }) async {}
  @override
  Future<void> verifyPhoneNumber({
    required String phoneE164,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(PhoneAuthCredential credential) onAutoVerified,
    required void Function(FirebaseAuthException error) onFailed,
    int? forceResendingToken,
  }) async {}
}

class _FakeAppRepo implements ApplicationRepository {
  @override
  Future<void> reviewApplication({
    required String appId,
    required String decision,
    required String reason,
    required int expectedVersion,
  }) async {}
  @override
  Future<String> submitApplication({
    required String requestedOrgType,
    required Map<String, dynamic> submittedFields,
    required List<String> evidenceIds,
  }) async => 'app1';
  @override
  Future<String> uploadEvidence({
    required String kind,
    required String mimeType,
    required Uint8List bytes,
  }) async => 'ev1';
  @override
  Stream<List<OrgApplicationSummary>> watchMyApplications(String uid) =>
      Stream.value(const []);
  @override
  Stream<List<OrgApplicationSummary>> watchPendingApplicationsForAdmin() =>
      Stream.value(const []);
  @override
  Future<void> withdrawApplication(String appId, int expectedVersion) async {}
}

class _FixedSessionNotifier extends SessionNotifier {
  _FixedSessionNotifier(this._ctx);
  final AppSessionContext? _ctx;
  @override
  Future<AppSessionContext?> build() async => _ctx;
}

void main() {
  testWidgets('AT-02: non-admin consumer cannot navigate to /admin/review', (
    tester,
  ) async {
    const consumerSession = AppSessionContext(
      profile: UserProfile(
        uid: 'u1',
        displayName: 'Consumer',
        cityId: 'islamabad',
        areaId: 'f10',
        locale: 'en',
        status: 'ACTIVE',
        consentVersion: 'v1',
      ),
      memberships: [],
      adminAccess: AdminAccessState(active: false, capabilities: []),
    );

    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
        sessionProvider.overrideWith(
          () => _FixedSessionNotifier(consumerSession),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(theme: buildKsTheme(), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    router.go('/admin/review');
    await tester.pumpAndSettle();

    expect(find.text('Admin · Review Queue'), findsNothing);
    expect(find.text('KhanaShare'), findsOneWidget);
  });

  testWidgets('AT-02: active admin can navigate to /admin/review', (
    tester,
  ) async {
    const adminSession = AppSessionContext(
      profile: UserProfile(
        uid: 'a1',
        displayName: 'Admin',
        cityId: 'islamabad',
        areaId: 'f10',
        locale: 'en',
        status: 'ACTIVE',
        consentVersion: 'v1',
      ),
      memberships: [],
      adminAccess: AdminAccessState(active: true, capabilities: ['REVIEWER']),
    );

    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(_FakeAuthRepo()),
        applicationRepositoryProvider.overrideWithValue(_FakeAppRepo()),
        sessionProvider.overrideWith(() => _FixedSessionNotifier(adminSession)),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(theme: buildKsTheme(), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    router.go('/admin/review');
    await tester.pumpAndSettle();
    expect(find.text('Admin · Review Queue'), findsOneWidget);
  });
}
