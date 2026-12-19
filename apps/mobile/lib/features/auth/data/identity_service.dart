import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../app/firebase_bootstrap.dart';
import '../../../core/config/app_env.dart';

enum LoginMethod {
  google('Google', 'google.com'),
  apple('Apple', 'apple.com');

  const LoginMethod(this.label, this.id);
  final String label;
  final String id;

  static const enabled = [
    if (!AppEnv.isDemo && bool.fromEnvironment('ENABLE_GOOGLE_LOGIN')) google,
    if (!AppEnv.isDemo && bool.fromEnvironment('ENABLE_APPLE_LOGIN')) apple,
  ];
}

class IdentityService {
  static Future<void>? _googleSetup;

  static Future<UserCredential> authenticate(
    LoginMethod method, {
    User? linkTo,
  }) async {
    if (!LoginMethod.enabled.contains(method)) {
      throw StateError('Provider disabled');
    }
    if (method == LoginMethod.apple) {
      final apple = AppleAuthProvider()..addScope('email');
      return linkTo == null
          ? appAuth.signInWithProvider(apple)
          : linkTo.linkWithProvider(apple);
    }
    final google = GoogleSignIn.instance;
    await (_googleSetup ??= google.initialize());
    final account = await google.authenticate();
    final token = account.authentication.idToken;
    if (token == null) throw StateError('No Google ID token');
    final credential = GoogleAuthProvider.credential(idToken: token);
    return linkTo == null
        ? appAuth.signInWithCredential(credential)
        : linkTo.linkWithCredential(credential);
  }
}
