import 'dart:convert';
import 'dart:io';

import '../../../app/firebase_bootstrap.dart';
import '../../../core/config/app_env.dart';

String? matchDemoCode(Object? payload, String phone, String verificationId) {
  if (payload is! Map || payload['verificationCodes'] is! List) return null;
  for (final entry in payload['verificationCodes'] as List) {
    if (entry is! Map ||
        entry['phoneNumber'] != phone ||
        entry['sessionInfo'] != verificationId) {
      continue;
    }
    final code = entry['code'];
    if (code is String && RegExp(r'^\d{6}$').hasMatch(code)) return code;
  }
  return null;
}

// Demo only. Firebase still verifies the credential through the normal SDK.
Future<String?> demoOtp(String phone, String verificationId) async {
  if (!AppEnv.isDemo) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final uri = Uri(
      scheme: 'http',
      host: emulatorHost(),
      port: 9099,
      path: '/emulator/v1/projects/${AppEnv.demoProjectId}/verificationCodes',
    );
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 3));
    if (response.statusCode != HttpStatus.ok) return null;
    final body = await utf8.decoder
        .bind(response)
        .join()
        .timeout(const Duration(seconds: 3));
    return matchDemoCode(jsonDecode(body), phone, verificationId);
  } on Exception {
    return null; // Manual entry remains available.
  } finally {
    client.close(force: true);
  }
}
