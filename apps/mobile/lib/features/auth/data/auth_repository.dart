import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';
import '../domain/auth_context.dart';

abstract class AuthRepository {
  Stream<User?> authStateChanges();
  User? get currentUser;
  Future<void> verifyPhoneNumber({
    required String phoneE164,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(PhoneAuthCredential credential) onAutoVerified,
    required void Function(FirebaseAuthException error) onFailed,
    int? forceResendingToken,
  });
  Future<UserCredential> signInWithCredential(PhoneAuthCredential credential);
  Future<UserCredential> signInWithSmsCode(
    String verificationId,
    String smsCode,
  );
  Future<AppSessionContext> bootstrapProfile({
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
    String? consentVersion,
  });
  Future<void> updateProfile({
    String? avatarId,
    String? address,
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
  });
  Future<void> signOut();
}

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({FirebaseAuth? auth, FirebaseFunctions? functions})
    : _auth = auth ?? appAuth,
      _functions = functions ?? appFunctions;

  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;
  static const _uuid = Uuid();

  @override
  Stream<User?> authStateChanges() => _auth.authStateChanges();

  @override
  User? get currentUser => _auth.currentUser;

  @override
  Future<void> verifyPhoneNumber({
    required String phoneE164,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(PhoneAuthCredential credential) onAutoVerified,
    required void Function(FirebaseAuthException error) onFailed,
    int? forceResendingToken,
  }) async {
    await _auth.verifyPhoneNumber(
      phoneNumber: phoneE164,
      forceResendingToken: forceResendingToken,
      timeout: const Duration(seconds: 60),
      verificationCompleted: onAutoVerified,
      verificationFailed: onFailed,
      codeSent: onCodeSent,
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  @override
  Future<UserCredential> signInWithCredential(PhoneAuthCredential credential) {
    final user = _auth.currentUser;
    if (user != null && user.phoneNumber == null) {
      return user.linkWithCredential(credential);
    }
    return _auth.signInWithCredential(credential);
  }

  @override
  Future<UserCredential> signInWithSmsCode(
    String verificationId,
    String smsCode,
  ) {
    final cred = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    return signInWithCredential(cred);
  }

  @override
  Future<AppSessionContext> bootstrapProfile({
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
    String? consentVersion,
  }) async {
    final res = await _functions
        .httpsCallable('bootstrapProfile')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'displayName': ?displayName,
          'cityId': ?cityId,
          'areaId': ?areaId,
          'locale': ?locale,
          'consentVersion': ?consentVersion,
        });
    final data = Map<String, dynamic>.from(res.data);
    final profile = UserProfile.fromMap(
      Map<String, dynamic>.from(data['profile'] as Map),
    );
    final memberships = (data['memberships'] as List? ?? const [])
        .map((e) => OrgMembership.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    final adminAccess = AdminAccessState.fromMap(
      data['adminAccess'] == null
          ? null
          : Map<String, dynamic>.from(data['adminAccess'] as Map),
    );
    return AppSessionContext(
      profile: profile,
      memberships: memberships,
      adminAccess: adminAccess,
    );
  }

  @override
  Future<void> updateProfile({
    String? avatarId,
    String? address,
    String? displayName,
    String? cityId,
    String? areaId,
    String? locale,
  }) async {
    await _functions.httpsCallable('updateProfile').call<Map<String, dynamic>>({
      'requestId': _uuid.v4(),
      'avatarId': ?avatarId,
      'address': ?address,
      'displayName': ?displayName,
      'cityId': ?cityId,
      'areaId': ?areaId,
      'locale': ?locale,
    });
  }

  @override
  Future<void> signOut() => _auth.signOut();
}
